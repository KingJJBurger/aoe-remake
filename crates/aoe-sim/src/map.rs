//! Deterministic integer 2D Perlin Noise (fBm + Domain Warping) map generator
//! for all 7 classic AoE 1 MapTypes, fair randomized player spawns, coastal Dock placement,
//! and deterministic land & naval A* pathfinding.
//!
//! 100% float-free (`i64`/`i128` fixed-point math) for bit-exact x86_64 <-> ARM64 lockstep parity.

use std::cmp::Reverse;
use std::collections::{BTreeMap, BinaryHeap};

use aoe_protocol::lobby::{MapSize, MapType};
use aoe_protocol::sim_types::TileCoord;
use rand_chacha::ChaCha8Rng;
use rand_core::RngCore;
use serde::{Deserialize, Serialize};

use crate::ids::TileTypeId;

/// Maximum A* expanded nodes per search to guarantee bounded CPU on older hardware.
const MAX_ASTAR_NODES: usize = 2048;

/// Fixed-point unit scale for Perlin noise (`1024 == 1.0`).
const NOISE_SHIFT: u32 = 10;
const NOISE_ONE: i64 = 1 << NOISE_SHIFT;
const NOISE_MASK: i64 = NOISE_ONE - 1;

/// 16 isotropic unit gradient vectors scaled by 1024 (`round(1024 * cos/sin(k * 2pi/16))`).
const GRADS_16: [(i64, i64); 16] = [
    (1024, 0),
    (946, 392),
    (724, 724),
    (392, 946),
    (0, 1024),
    (-392, 946),
    (-724, 724),
    (-946, 392),
    (-1024, 0),
    (-946, -392),
    (-724, -724),
    (-392, -946),
    (0, -1024),
    (392, -946),
    (724, -724),
    (946, -392),
];

/// 8 symmetric angles on the unit circle (milli-cos, milli-sin) used for fair spawn spacing.
const ANGLES_8: [(i32, i32); 8] = [
    (1000, 0),
    (707, 707),
    (0, 1000),
    (-707, 707),
    (-1000, 0),
    (-707, -707),
    (0, -1000),
    (707, -707),
];

/// Cardinal = cost 10, Diagonal = cost 14
const ASTAR_DIRS: [(i32, i32, i32); 8] = [
    (0, -1, 10),
    (1, 0, 10),
    (0, 1, 10),
    (-1, 0, 10),
    (1, -1, 14),
    (1, 1, 14),
    (-1, 1, 14),
    (-1, -1, 14),
];

/// Pure-integer deterministic 2D Gradient Perlin Noise with quintic smoothstep interpolation.
#[derive(Debug, Clone)]
pub struct Perlin2D {
    perm: [u8; 512],
}

impl Perlin2D {
    /// Constructs a seeded permutation table using Fisher-Yates shuffle from `rng`.
    #[must_use]
    pub fn from_rng(rng: &mut ChaCha8Rng) -> Self {
        let mut p = [0u8; 256];
        for (i, slot) in p.iter_mut().enumerate() {
            *slot = i as u8;
        }
        for i in (1..256).rev() {
            let j = (rng.next_u32() as usize) % (i + 1);
            p.swap(i, j);
        }
        let mut perm = [0u8; 512];
        perm[..256].copy_from_slice(&p);
        perm[256..].copy_from_slice(&p);
        Self { perm }
    }

    /// Classic Ken Perlin quintic fade `6t^5 - 15t^4 + 10t^3` in fixed-point (`t in 0..=1024`).
    #[must_use]
    const fn fade(t: i64) -> i64 {
        let t128 = t as i128;
        let t2 = (t128 * t128) >> NOISE_SHIFT;
        let t3 = (t2 * t128) >> NOISE_SHIFT;
        let poly = 6 * t2 - 15 * t128 + 10 * (NOISE_ONE as i128);
        ((t3 * poly) >> NOISE_SHIFT) as i64
    }

    #[must_use]
    const fn lerp(a: i64, b: i64, t: i64) -> i64 {
        a + (((b - a) as i128 * (t as i128)) >> NOISE_SHIFT) as i64
    }

    #[must_use]
    fn grad_dot(&self, ix: i32, iy: i32, fx: i64, fy: i64) -> i64 {
        let h_x = (ix.rem_euclid(256)) as usize;
        let h_y = (iy.rem_euclid(256)) as usize;
        let hash = self.perm[usize::from(self.perm[h_x]) + h_y] & 15;
        let (gx, gy) = GRADS_16[usize::from(hash)];
        ((i128::from(gx) * i128::from(fx) + i128::from(gy) * i128::from(fy)) >> NOISE_SHIFT) as i64
    }

    /// Samples single-octave 2D Perlin noise at fixed-point coordinates `(x_fp, y_fp)` (`1024 == 1.0`).
    /// Output range is approximately `[-1024, 1024]`.
    #[must_use]
    pub fn sample_fp(&self, x_fp: i64, y_fp: i64) -> i64 {
        let xi = (x_fp >> NOISE_SHIFT) as i32;
        let yi = (y_fp >> NOISE_SHIFT) as i32;
        let xf = x_fp & NOISE_MASK;
        let yf = y_fp & NOISE_MASK;

        let u = Self::fade(xf);
        let v = Self::fade(yf);

        let aa = self.grad_dot(xi, yi, xf, yf);
        let ba = self.grad_dot(xi + 1, yi, xf - NOISE_ONE, yf);
        let ab = self.grad_dot(xi, yi + 1, xf, yf - NOISE_ONE);
        let bb = self.grad_dot(xi + 1, yi + 1, xf - NOISE_ONE, yf - NOISE_ONE);

        let x1 = Self::lerp(aa, ba, u);
        let x2 = Self::lerp(ab, bb, u);
        Self::lerp(x1, x2, v)
    }

    /// Multi-octave Fractal Brownian Motion (fBm) at tile `(x, y)` with `period_tiles` wavelength.
    /// Returns a deterministic value normalized cleanly to `[-1000, 1000]`.
    #[must_use]
    pub fn fbm(&self, x: i32, y: i32, period_tiles: i32, octaves: u8) -> i64 {
        let period = i64::from(period_tiles.max(2));
        let mut amp: i64 = 1000;
        let mut freq: i64 = 1;
        let mut total: i64 = 0;
        let mut norm: i64 = 0;

        for _ in 0..octaves.clamp(1, 6) {
            let x_fp = (i64::from(x) * freq * NOISE_ONE) / period;
            let y_fp = (i64::from(y) * freq * NOISE_ONE) / period;
            let n = self.sample_fp(x_fp, y_fp);
            total += (n * amp) >> NOISE_SHIFT;
            norm += amp;
            amp /= 2;
            freq *= 2;
        }
        if norm == 0 {
            0
        } else {
            ((total * 1000) / norm).clamp(-1000, 1000)
        }
    }
}

/// Isometric tile grid with Perlin-driven terrain, organic forest mask, spawns, and pathfinding.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IsoMap {
    pub width: u16,
    pub height: u16,
    pub map_type: MapType,
    pub tiles: Vec<TileTypeId>,
    /// Tiles temporarily blocked by buildings or resource nodes.
    pub blocked: Vec<bool>,
    /// Perlin-generated forest density (`0..=255`, >= 150 indicates organic woodland).
    #[serde(default)]
    pub forest_density: Vec<u8>,
    /// Per-seed coast orientation (`0=East, 1=West, 2=South, 3=North`) & spawn rotation offset.
    #[serde(default)]
    pub coast_side: u8,
    #[serde(default)]
    pub spawn_rotation: u8,
    /// Precomputed organic island centers (for `MapType::Islands`).
    #[serde(default)]
    pub island_anchors: Vec<TileCoord>,
}

impl IsoMap {
    /// Deterministically generates an organic Perlin-fBm isometric map from `map_size`, `map_type`, and `rng`.
    #[must_use]
    #[allow(clippy::too_many_lines)]
    pub fn generate(map_size: MapSize, map_type: MapType, rng: &mut ChaCha8Rng) -> Self {
        let (width, height) = map_size.dimensions();
        let total = usize::from(width) * usize::from(height);
        let mut tiles = vec![TileTypeId::Grass; total];
        let blocked = vec![false; total];
        let mut forest_density = vec![0u8; total];

        // Independent seeded Perlin layers for elevation, moisture, forests, and domain warping!
        let elev_noise = Perlin2D::from_rng(rng);
        let moist_noise = Perlin2D::from_rng(rng);
        let forest_noise = Perlin2D::from_rng(rng);
        let horiz_warp = Perlin2D::from_rng(rng);
        let vert_warp = Perlin2D::from_rng(rng);

        let coast_side = (rng.next_u32() % 4) as u8;
        let spawn_rotation = (rng.next_u32() % 8) as u8;

        let w = i32::from(width);
        let h = i32::from(height);
        let cx = w / 2;
        let cy = h / 2;

        // Precompute slightly jittered organic island anchors for `MapType::Islands`
        let rx = (w * 33) / 100;
        let ry = (h * 33) / 100;
        let mut island_anchors = Vec::with_capacity(8);
        for i in 0..8usize {
            let (cos_m, sin_m) = ANGLES_8[(i + usize::from(spawn_rotation)) % 8];
            let jx = ((rng.next_u32() % 7) as i32) - 3;
            let jy = ((rng.next_u32() % 7) as i32) - 3;
            let ix = (cx + (rx * cos_m) / 1000 + jx).clamp(10, w - 11);
            let iy = (cy + (ry * sin_m) / 1000 + jy).clamp(10, h - 11);
            island_anchors.push(TileCoord::new(ix, iy));
        }

        // Wavelengths scale proportionally with map size so tiny & XL maps both feel natural
        let macro_period = (w / 4).max(16);
        let detail_period = (w / 7).max(10);
        let warp_period = (w / 5).max(14);
        let warp_amp = (w / 14).max(4);

        let island_radius = (w / 7).max(9);
        let med_sea_radius = (w * 24) / 100;
        let cont_radius = (w * 42) / 100;

        // River curvature parameters for `MapType::Rivers`
        let river_mode = (rng.next_u32() % 2) as i32; // 0 = two crossing rivers, 1 = twin diagonal/parallel rivers
        let ford_jitter_a = ((rng.next_u32() % 9) as i32) - 4;
        let ford_jitter_b = ((rng.next_u32() % 9) as i32) - 4;

        for y in 0..h {
            for x in 0..w {
                let idx = (y as usize) * usize::from(width) + (x as usize);

                // Domain warping for organic coastlines, lakes, and biomes
                let wx = x
                    + ((horiz_warp.fbm(x, y, warp_period, 2) * i64::from(warp_amp)) / 1000) as i32;
                let wy =
                    y + ((vert_warp.fbm(x, y, warp_period, 2) * i64::from(warp_amp)) / 1000) as i32;

                let elev = elev_noise.fbm(wx, wy, macro_period, 4); // [-1000, 1000]
                let moist = moist_noise.fbm(x, y, detail_period, 3); // [-1000, 1000]
                let fval = forest_noise.fbm(wx, wy, detail_period, 3); // [-1000, 1000]

                // Map forest noise [-1000, 1000] -> [0, 255]
                let f_byte = (((fval + 1000) * 255) / 2000).clamp(0, 255) as u8;
                forest_density[idx] = f_byte;

                let dx = wx - cx;
                let dy = wy - cy;
                let dist_center = isqrt_i32(dx * dx + dy * dy);

                let biome_land = |moisture: i64, elevation: i64, f_b: u8| -> TileTypeId {
                    if f_b >= 166 {
                        TileTypeId::ForestFloor
                    } else if moisture < -240 || elevation > 420 {
                        TileTypeId::Dirt
                    } else if moisture < -480 {
                        TileTypeId::Sand
                    } else {
                        TileTypeId::Grass
                    }
                };

                let tile = match map_type {
                    MapType::Highland => {
                        // Organic central highland lake + scattered natural small ponds
                        let center_lake_r = (w / 13).max(4);
                        if dist_center <= center_lake_r || elev < -470 {
                            TileTypeId::Water
                        } else {
                            biome_land(moist, elev, f_byte)
                        }
                    }
                    MapType::Inland => {
                        // Expansive fertile plains & dense woodland ridges, rare tiny oases
                        if elev < -580 {
                            TileTypeId::Water
                        } else {
                            biome_land(moist + 60, elev, f_byte.saturating_add(12))
                        }
                    }
                    MapType::Coastal => {
                        // Organic domain-warped ocean on one side of the map
                        let sea_coord = match coast_side {
                            0 => wx,         // Ocean on East
                            1 => w - 1 - wx, // Ocean on West
                            2 => wy,         // Ocean on South
                            _ => h - 1 - wy, // Ocean on North
                        };
                        let sea_threshold =
                            (w * 63) / 100 + ((elev * i64::from(w / 14)) / 1000) as i32;
                        if sea_coord > sea_threshold {
                            TileTypeId::Water
                        } else {
                            biome_land(moist, elev, f_byte)
                        }
                    }
                    MapType::Continental => {
                        // One big organic landmass surrounded by navigable Mediterranean sea
                        let edge_r = cont_radius + ((elev * i64::from(w / 11)) / 1000) as i32;
                        if dist_center > edge_r {
                            TileTypeId::Water
                        } else {
                            biome_land(moist, elev, f_byte)
                        }
                    }
                    MapType::Mediterranean => {
                        // Large irregular inland sea in the center surrounded by all civilizations
                        let sea_r = med_sea_radius + ((elev * i64::from(w / 12)) / 1000) as i32;
                        if dist_center < sea_r {
                            TileTypeId::Water
                        } else {
                            biome_land(moist, elev, f_byte)
                        }
                    }
                    MapType::Islands => {
                        // Separate organic fBm island around each player + central artifact islet
                        let mut min_d = i32::MAX;
                        for anchor in &island_anchors {
                            let adx = x - anchor.x;
                            let ady = y - anchor.y;
                            let d = isqrt_i32(adx * adx + ady * ady);
                            if d < min_d {
                                min_d = d;
                            }
                        }
                        let raw_center_d = isqrt_i32((x - cx) * (x - cx) + (y - cy) * (y - cy));
                        let isl_r =
                            island_radius + ((elev * i64::from(island_radius)) / 2400) as i32;
                        let mid_r = (w / 12).max(5) + ((elev * 3) / 1000) as i32;
                        if min_d <= isl_r || raw_center_d <= mid_r || elev > 580 {
                            biome_land(moist, elev, f_byte)
                        } else {
                            TileTypeId::Water
                        }
                    }
                    MapType::Rivers => {
                        // Organic Perlin-meandering rivers with strategic sandy Shallows fords!
                        let meander_x = ((horiz_warp.fbm(x, y, macro_period, 3)
                            * i64::from(w / 10))
                            / 1000) as i32;
                        let meander_y = ((vert_warp.fbm(x, y, macro_period, 3) * i64::from(h / 10))
                            / 1000) as i32;
                        let river_half_w = (w / 42).clamp(2, 3);

                        let (in_river, is_ford) = if river_mode == 0 {
                            let v_riv = (x - (cx + meander_x)).abs() <= river_half_w;
                            let h_riv = (y - (cy + meander_y)).abs() <= river_half_w;
                            let ford = (v_riv
                                && ((y - (cy / 2 + ford_jitter_a)).abs() <= 2
                                    || (y - (cy + cy / 2 + ford_jitter_b)).abs() <= 2))
                                || (h_riv
                                    && ((x - (cx / 2 + ford_jitter_b)).abs() <= 2
                                        || (x - (cx + cx / 2 + ford_jitter_a)).abs() <= 2));
                            (v_riv || h_riv, ford)
                        } else {
                            // Two diagonal meandering rivers separating quadrants
                            let d1 = ((x + y) - (cx + cy + meander_x)).abs() <= river_half_w + 1;
                            let d2 = ((x - y) - meander_y).abs() <= river_half_w + 1;
                            let ford = (d1
                                && ((x - (cx / 2 + ford_jitter_a)).abs() <= 3
                                    || (x - (cx + cx / 2 + ford_jitter_b)).abs() <= 3))
                                || (d2
                                    && ((x - (cx / 2 + ford_jitter_b)).abs() <= 3
                                        || (x - (cx + cx / 2 + ford_jitter_a)).abs() <= 3));
                            (d1 || d2, ford)
                        };

                        if is_ford {
                            TileTypeId::Shallows
                        } else if in_river {
                            TileTypeId::Water
                        } else {
                            biome_land(moist, elev, f_byte)
                        }
                    }
                };
                tiles[idx] = tile;
            }
        }

        // Natural Shoreline Pass: paint organic sandy beaches along Water edges (1-2 tiles wide)
        let orig_tiles = tiles.clone();
        for y in 1..(h - 1) {
            for x in 1..(w - 1) {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                if matches!(orig_tiles[idx], TileTypeId::Water | TileTypeId::Shallows) {
                    continue;
                }
                let mut touches_water = false;
                for (ox, oy) in [
                    (-1, 0),
                    (1, 0),
                    (0, -1),
                    (0, 1),
                    (-1, -1),
                    (1, 1),
                    (-1, 1),
                    (1, -1),
                ] {
                    let n_idx = ((y + oy) as usize) * usize::from(width) + ((x + ox) as usize);
                    if orig_tiles[n_idx] == TileTypeId::Water {
                        touches_water = true;
                        break;
                    }
                }
                if touches_water {
                    tiles[idx] = TileTypeId::Sand;
                    forest_density[idx] = forest_density[idx].min(90);
                }
            }
        }

        Self {
            width,
            height,
            map_type,
            tiles,
            blocked,
            forest_density,
            coast_side,
            spawn_rotation,
            island_anchors,
        }
    }

    #[must_use]
    pub const fn in_bounds(&self, tile: TileCoord) -> bool {
        tile.x >= 0 && tile.y >= 0 && tile.x < self.width as i32 && tile.y < self.height as i32
    }

    #[must_use]
    pub fn index(&self, tile: TileCoord) -> Option<usize> {
        if self.in_bounds(tile) {
            Some((tile.y as usize) * usize::from(self.width) + (tile.x as usize))
        } else {
            None
        }
    }

    #[must_use]
    pub fn tile_at(&self, tile: TileCoord) -> Option<TileTypeId> {
        self.index(tile).map(|i| self.tiles[i])
    }

    #[must_use]
    pub fn forest_at(&self, tile: TileCoord) -> u8 {
        self.index(tile)
            .and_then(|i| self.forest_density.get(i).copied())
            .unwrap_or(0)
    }

    #[must_use]
    pub fn is_walkable(&self, tile: TileCoord) -> bool {
        self.index(tile)
            .is_some_and(|i| self.tiles[i].is_walkable() && !self.blocked[i])
    }

    #[must_use]
    pub fn is_navigable(&self, tile: TileCoord) -> bool {
        self.index(tile)
            .is_some_and(|i| self.tiles[i].is_navigable() && !self.blocked[i])
    }

    #[must_use]
    pub fn is_traversable(&self, tile: TileCoord, naval: bool) -> bool {
        if naval {
            self.is_navigable(tile)
        } else {
            self.is_walkable(tile)
        }
    }

    pub fn set_blocked(&mut self, tile: TileCoord, is_blocked: bool) {
        if let Some(idx) = self.index(tile) {
            self.blocked[idx] = is_blocked;
        }
    }

    /// Checks whether a coastal Dock (`footprint x footprint`) can be built at `tile`.
    #[must_use]
    pub fn can_place_dock(&self, tile: TileCoord, footprint: u8) -> bool {
        let fp = i32::from(footprint);
        let mut has_water = false;
        let mut has_land_near = false;
        for dy in 0..fp {
            for dx in 0..fp {
                let t = TileCoord::new(tile.x + dx, tile.y + dy);
                let Some(idx) = self.index(t) else {
                    return false;
                };
                if self.blocked[idx] {
                    return false;
                }
                if self.tiles[idx].is_navigable() {
                    has_water = true;
                }
                if self.tiles[idx].is_walkable() {
                    has_land_near = true;
                }
            }
        }
        if !has_water {
            return false;
        }
        if !has_land_near {
            for dy in -1..=fp {
                for dx in -1..=fp {
                    let t = TileCoord::new(tile.x + dx, tile.y + dy);
                    if self.tile_at(t).is_some_and(TileTypeId::is_walkable) {
                        has_land_near = true;
                        break;
                    }
                }
            }
        }
        has_water && has_land_near
    }

    /// Computes fair, evenly distributed spawn coordinates rotated deterministically per seed.
    #[must_use]
    pub fn player_spawn_points(&self, player_count: usize) -> Vec<TileCoord> {
        let count = player_count.clamp(1, 8);
        let w = i32::from(self.width);
        let h = i32::from(self.height);
        let cx = w / 2;
        let cy = h / 2;

        if self.map_type == MapType::Islands && self.island_anchors.len() >= count {
            // Space players evenly around the 8 island anchors
            return (0..count)
                .map(|i| {
                    let slot = (i * 8) / count;
                    self.island_anchors[slot % self.island_anchors.len()]
                })
                .collect();
        }

        if self.map_type == MapType::Coastal {
            let n = count as i32;
            let margin = 12;
            let span = (h - margin * 2).max(8);
            let land_depth = (w * 30) / 100;
            return (0..n)
                .map(|i| {
                    let along = if n == 1 {
                        cy
                    } else {
                        margin + (span * i) / (n - 1)
                    };
                    match self.coast_side {
                        0 => TileCoord::new(land_depth.clamp(8, w - 12), along.clamp(8, h - 12)),
                        1 => TileCoord::new(
                            (w - 1 - land_depth).clamp(8, w - 12),
                            along.clamp(8, h - 12),
                        ),
                        2 => TileCoord::new(along.clamp(8, w - 12), land_depth.clamp(8, h - 12)),
                        _ => TileCoord::new(
                            along.clamp(8, w - 12),
                            (h - 1 - land_depth).clamp(8, h - 12),
                        ),
                    }
                })
                .collect();
        }

        let rx = if self.map_type == MapType::Mediterranean {
            (w * 36) / 100
        } else {
            (w * 32) / 100
        };
        let ry = if self.map_type == MapType::Mediterranean {
            (h * 36) / 100
        } else {
            (h * 32) / 100
        };

        (0..count)
            .map(|i| {
                // Evenly distribute around the 8-point compass rotated by `spawn_rotation`
                let slot = ((i * 8) / count + usize::from(self.spawn_rotation)) % 8;
                let (cos_m, sin_m) = ANGLES_8[slot];
                let x = (cx + (rx * cos_m) / 1000).clamp(9, w - 10);
                let y = (cy + (ry * sin_m) / 1000).clamp(9, h - 10);
                TileCoord::new(x, y)
            })
            .collect()
    }

    /// Finds the closest traversable tile (`naval=false` land, `naval=true` water) using deterministic spiral search.
    #[must_use]
    pub fn nearest_traversable(
        &self,
        target: TileCoord,
        max_radius: i32,
        naval: bool,
    ) -> Option<TileCoord> {
        if self.is_traversable(target, naval) {
            return Some(target);
        }
        for r in 1..=max_radius {
            for dy in -r..=r {
                for dx in -r..=r {
                    if dx.abs() != r && dy.abs() != r {
                        continue;
                    }
                    let cand = TileCoord::new(target.x + dx, target.y + dy);
                    if self.is_traversable(cand, naval) {
                        return Some(cand);
                    }
                }
            }
        }
        None
    }

    #[must_use]
    pub fn nearest_walkable(&self, target: TileCoord, max_radius: i32) -> Option<TileCoord> {
        self.nearest_traversable(target, max_radius, false)
    }

    #[must_use]
    pub fn nearest_navigable(&self, target: TileCoord, max_radius: i32) -> Option<TileCoord> {
        self.nearest_traversable(target, max_radius, true)
    }

    /// 100% deterministic A* pathfinder for land (`naval = false`) or ships (`naval = true`).
    #[must_use]
    pub fn find_path_mode(
        &self,
        start: TileCoord,
        raw_goal: TileCoord,
        naval: bool,
    ) -> Vec<TileCoord> {
        let Some(goal) = self.nearest_traversable(raw_goal, 6, naval) else {
            return Vec::new();
        };
        if start == goal {
            return Vec::new();
        }

        let mut open: BinaryHeap<Reverse<(i32, i32, i32, i32)>> = BinaryHeap::new();
        let mut came_from: BTreeMap<TileCoord, TileCoord> = BTreeMap::new();
        let mut g_score: BTreeMap<TileCoord, i32> = BTreeMap::new();

        g_score.insert(start, 0);
        let h0 = octile_heuristic(start, goal);
        open.push(Reverse((h0, h0, start.y, start.x)));

        let mut best_tile = start;
        let mut best_h = h0;
        let mut expanded = 0usize;

        while let Some(Reverse((_, _, cy, cx))) = open.pop() {
            let current = TileCoord::new(cx, cy);
            if current == goal {
                best_tile = current;
                break;
            }
            expanded += 1;
            if expanded >= MAX_ASTAR_NODES {
                break;
            }

            let cur_g = g_score.get(&current).copied().unwrap_or(i32::MAX);
            for (dx, dy, step_cost) in ASTAR_DIRS {
                let next = TileCoord::new(current.x + dx, current.y + dy);
                if next != goal && !self.is_traversable(next, naval) {
                    continue;
                }
                if dx != 0
                    && dy != 0
                    && (!self.is_traversable(TileCoord::new(current.x + dx, current.y), naval)
                        || !self.is_traversable(TileCoord::new(current.x, current.y + dy), naval))
                {
                    continue;
                }

                let tentative_g = cur_g.saturating_add(step_cost);
                if tentative_g < g_score.get(&next).copied().unwrap_or(i32::MAX) {
                    came_from.insert(next, current);
                    g_score.insert(next, tentative_g);
                    let h = octile_heuristic(next, goal);
                    if h < best_h {
                        best_h = h;
                        best_tile = next;
                    }
                    open.push(Reverse((tentative_g + h, h, next.y, next.x)));
                }
            }
        }

        let mut path = Vec::new();
        let mut cursor = best_tile;
        while cursor != start {
            path.push(cursor);
            match came_from.get(&cursor) {
                Some(&prev) => cursor = prev,
                None => break,
            }
        }
        path.reverse();
        path
    }

    #[must_use]
    pub fn find_path(&self, start: TileCoord, raw_goal: TileCoord) -> Vec<TileCoord> {
        self.find_path_mode(start, raw_goal, false)
    }
}

/// Exact integer square root for non-negative `i32`.
#[must_use]
const fn isqrt_i32(n: i32) -> i32 {
    if n <= 0 {
        return 0;
    }
    let mut x = n as u32;
    let mut y = x.div_ceil(2);
    while y < x {
        x = y;
        y = u32::midpoint(x, (n as u32) / x);
    }
    x as i32
}

/// Octile distance scaled by 10 (10 cardinal, 14 diagonal) — pure integer heuristic.
#[must_use]
const fn octile_heuristic(a: TileCoord, b: TileCoord) -> i32 {
    let dx = (a.x - b.x).abs();
    let dy = (a.y - b.y).abs();
    let min = if dx < dy { dx } else { dy };
    let max = if dx > dy { dx } else { dy };
    14 * min + 10 * (max - min)
}

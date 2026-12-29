//! Minecraft-inspired Multi-Noise & Ridged Multifractal Map Generator for AoE 1.
//!
//! Architecture (100% pure-integer `i64`/`i128` fixed-point math for bit-exact lockstep parity):
//! - 6 independent seeded 2D Gradient Perlin Noise layers (with random coordinate offsets):
//!   1. `continental` (4-octave fBm): macro landmasses, seas, archipelagos, basins
//!   2. `erosion`     (3-octave fBm): flat river valleys vs rocky highland plateaus & river fords
//!   3. `river_a` / `river_b` (domain-warped zero-contour ridged noise): realistic meandering
//!      and branching river networks with zero geometric '+' or 'X' artifacts!
//!   4. `temperature` & `humidity` (3-octave climate fBm): authentic multi-biome transitions
//!      (Mediterranean grass, ochre dirt plateaus, golden arid sand, lush woodland floors)
//!   5. `warp_h` / `warp_v` (2-octave domain warping): organic bays, coves, peninsulas, meanders
//! - Greedy Max-Min Best-Candidate spawn placement for fair, non-repetitive 2..8-player starts.

use std::cmp::Reverse;
use std::collections::BinaryHeap;

use aoe_protocol::lobby::{MapGeneratorStyle, MapSize, MapType};
use aoe_protocol::sim_types::TileCoord;
use rand_chacha::ChaCha8Rng;
use rand_core::{RngCore, SeedableRng};
use serde::{Deserialize, Serialize};

use crate::ids::TileTypeId;

mod gen_modern;
mod gen_original;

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

/// Pure-integer deterministic 2D Gradient Perlin Noise with quintic smoothstep interpolation
/// and per-layer random domain offset so no two seeds ever share lattice alignment.
#[derive(Debug, Clone)]
pub struct Perlin2D {
    perm: [u8; 512],
    offset_x: i64,
    offset_y: i64,
}

impl Perlin2D {
    /// Constructs a seeded permutation table + random lattice offset from `rng`.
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
        let offset_x = i64::from(rng.next_u32() & 0xFFFF);
        let offset_y = i64::from(rng.next_u32() & 0xFFFF);
        Self {
            perm,
            offset_x,
            offset_y,
        }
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

    /// Multi-octave Fractal Brownian Motion (fBm) at tile `(x, y)` normalized to `[-1000, 1000]`.
    #[must_use]
    pub fn fbm(&self, x: i32, y: i32, period_tiles: i32, octaves: u8) -> i64 {
        let period = i64::from(period_tiles.max(2));
        let mut amp: i64 = 1000;
        let mut freq: i64 = 1;
        let mut total: i64 = 0;
        let mut norm: i64 = 0;

        for oct in 0..octaves.clamp(1, 6) {
            let ox = self.offset_x + i64::from(oct) * 317;
            let oy = self.offset_y + i64::from(oct) * 521;
            let x_fp = ((i64::from(x) * freq * NOISE_ONE) / period) + ox;
            let y_fp = ((i64::from(y) * freq * NOISE_ONE) / period) + oy;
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

/// Isometric tile grid with Minecraft-style multi-noise biomes, ridged rivers, organic spawns,
/// and deterministic land & naval A* pathfinding.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IsoMap {
    pub width: u16,
    pub height: u16,
    pub map_type: MapType,
    pub tiles: Vec<TileTypeId>,
    /// Tiles temporarily blocked by buildings or resource nodes.
    pub blocked: Vec<bool>,
    /// Perlin-generated forest density (`0..=255`, >= 165 indicates organic woodland).
    #[serde(default)]
    pub forest_density: Vec<u8>,
    /// Discrete AoE 1 terrain elevation (`0` = valley/waterline, `1..=3` = hills/plateaus).
    /// Adjacent tiles differ by at most 1 level so hills always form walkable sloped ramps.
    #[serde(default)]
    pub elevation: Vec<u8>,
    /// Precomputed organic, fair, max-min spaced candidate spawns (up to 8 players).
    #[serde(default)]
    pub spawn_candidates: Vec<TileCoord>,
    /// Impassable natural rock cliff formations (authentic AoE 1 tactical ridges!).
    #[serde(default)]
    pub cliffs: Vec<TileCoord>,
}

impl IsoMap {
    /// Deterministically generates a terrain map using the selected `MapGeneratorStyle`.
    #[must_use]
    pub fn generate_with_style(
        map_size: MapSize,
        map_type: MapType,
        style: MapGeneratorStyle,
        rng: &mut ChaCha8Rng,
    ) -> Self {
        match style {
            MapGeneratorStyle::Original1997 => {
                Self::generate_original_1997(map_size, map_type, rng)
            }
            MapGeneratorStyle::ModernNoise => Self::generate(map_size, map_type, rng),
        }
    }

    /// Clamps any arbitrary tile coordinate (e.g. from clicking outside unexplored fog) cleanly to the map border.
    #[must_use]
    pub fn clamp_tile(&self, tile: TileCoord) -> TileCoord {
        TileCoord::new(
            tile.x.clamp(0, i32::from(self.width).saturating_sub(1)),
            tile.y.clamp(0, i32::from(self.height).saturating_sub(1)),
        )
    }

    /// Generates short scenic impassable rock cliff ridges (`3..=4` tiles) well away from spawns
    /// so maps have authentic AoE 1 tactical terrain without ever walling off players.
    fn generate_cliffs(&mut self) {
        let mut seed_acc: u64 =
            0xC11F_5EED_2026_0001 ^ (u64::from(self.width) << 32) ^ u64::from(self.height);
        for (i, &t) in self.tiles.iter().enumerate().step_by(17) {
            seed_acc = seed_acc
                .wrapping_mul(6_364_136_223_846_793_005)
                .wrapping_add((t as u64) ^ (i as u64));
        }
        let mut cliff_rng = ChaCha8Rng::seed_from_u64(seed_acc);
        let rng = &mut cliff_rng;
        let w = i32::from(self.width);
        let h = i32::from(self.height);
        let ridge_goal = ((usize::from(self.width) * usize::from(self.height)) / 2200).clamp(2, 6);
        let dirs: [(i32, i32); 4] = [(1, 0), (0, 1), (1, 1), (1, -1)];
        let mut ridges_placed = 0usize;

        for _ in 0..(ridge_goal * 40) {
            if ridges_placed >= ridge_goal {
                break;
            }
            let cx = 10 + (rng.next_u32() % ((w - 20).max(1) as u32)) as i32;
            let cy = 10 + (rng.next_u32() % ((h - 20).max(1) as u32)) as i32;
            let (dx, dy) = dirs[(rng.next_u32() as usize) % dirs.len()];
            let len = 3 + (rng.next_u32() % 2) as i32;

            let mut seg: Vec<TileCoord> = Vec::with_capacity(len as usize);
            let mut ok = true;
            for step in 0..len {
                let t = TileCoord::new(cx + dx * step, cy + dy * step);
                if !self.is_walkable(t) {
                    ok = false;
                    break;
                }
                if self.tile_at(t) == Some(TileTypeId::ForestFloor) {
                    ok = false;
                    break;
                }
                let far_spawn = self.spawn_candidates.iter().all(|sp| {
                    let sdx = t.x - sp.x;
                    let sdy = t.y - sp.y;
                    sdx * sdx + sdy * sdy >= 14 * 14
                });
                let far_cliff = self.cliffs.iter().all(|cl| {
                    let cdx = t.x - cl.x;
                    let cdy = t.y - cl.y;
                    cdx * cdx + cdy * cdy >= 9 * 9
                });
                if !far_spawn || !far_cliff {
                    ok = false;
                    break;
                }
                seg.push(t);
            }
            if ok && !seg.is_empty() {
                for t in seg {
                    self.set_blocked(t, true);
                    self.cliffs.push(t);
                }
                ridges_placed += 1;
            }
        }
    }

    /// Picks up to `count` organic, fair, well-spaced walkable spawn positions using
    /// greedy Max-Min Best-Candidate sampling (far from map edges & deep water).
    fn compute_organic_spawns(&mut self, count: usize, rng: &mut ChaCha8Rng) -> Vec<TileCoord> {
        let w = i32::from(self.width);
        let h = i32::from(self.height);
        let margin = (w / 10).clamp(8, 16);

        let is_solid_land = |map: &Self, center: TileCoord, check_r: i32| -> bool {
            let mut land_tiles = 0;
            let mut total_tiles = 0;
            for dy in -check_r..=check_r {
                for dx in -check_r..=check_r {
                    let t = TileCoord::new(center.x + dx, center.y + dy);
                    total_tiles += 1;
                    if let Some(tt) = map.tile_at(t)
                        && tt != TileTypeId::Water
                        && tt != TileTypeId::Shallows
                    {
                        land_tiles += 1;
                    }
                }
            }
            land_tiles * 100 >= total_tiles * 80
        };

        // Gather all valid interior land candidates on a 3-tile stride
        let mut candidates: Vec<TileCoord> = Vec::new();
        for y in (margin..(h - margin)).step_by(3) {
            for x in (margin..(w - margin)).step_by(3) {
                let t = TileCoord::new(x, y);
                if is_solid_land(self, t, 3) {
                    candidates.push(t);
                }
            }
        }

        // If Islands map happened to be very watery on a rare seed, gently relax check radius
        if candidates.len() < count * 2 {
            for y in (margin..(h - margin)).step_by(3) {
                for x in (margin..(w - margin)).step_by(3) {
                    let t = TileCoord::new(x, y);
                    if self.tile_at(t).is_some_and(TileTypeId::is_walkable) {
                        candidates.push(t);
                    }
                }
            }
        }

        let mut chosen: Vec<TileCoord> = Vec::with_capacity(count);
        if !candidates.is_empty() {
            // Seed first spawn randomly from the outer-half candidates for balanced map flow
            let first_idx = (rng.next_u32() as usize) % candidates.len();
            chosen.push(candidates[first_idx]);

            while chosen.len() < count {
                // Sample up to 96 random candidates and pick the one maximizing minimum distance
                // to all already-chosen spawns (Mitchell's Best-Candidate!)
                let mut best: Option<(i64, TileCoord)> = None;
                let samples = candidates.len().min(96);
                for _ in 0..samples {
                    let cand = candidates[(rng.next_u32() as usize) % candidates.len()];
                    let min_d2 = chosen
                        .iter()
                        .map(|p| {
                            let dx = i64::from(cand.x - p.x);
                            let dy = i64::from(cand.y - p.y);
                            dx * dx + dy * dy
                        })
                        .min()
                        .unwrap_or(0);
                    if best.is_none_or(|(bd, _)| min_d2 > bd) {
                        best = Some((min_d2, cand));
                    }
                }
                if let Some((d2, pick)) = best
                    && d2 >= 144
                {
                    chosen.push(pick);
                } else {
                    break;
                }
            }
        }

        // Guarantee at least `count` spawns even on tiny extreme-water seeds by sculpting a small island
        while chosen.len() < count {
            let slot = chosen.len();
            let (cos_dir, sin_dir) = GRADS_16[(slot * 2) % 16];
            let rx = (w * 32) / 100;
            let ry = (h * 32) / 100;
            let sx = ((w / 2) + ((i64::from(rx) * cos_dir) >> NOISE_SHIFT) as i32).clamp(9, w - 10);
            let sy = ((h / 2) + ((i64::from(ry) * sin_dir) >> NOISE_SHIFT) as i32).clamp(9, h - 10);
            let anchor = TileCoord::new(sx, sy);
            // Sculpt a natural mini-island for this player if the spot fell in deep ocean
            for dy in -7..=7 {
                for dx in -7..=7 {
                    let d2 = dx * dx + dy * dy;
                    let tile = TileCoord::new(sx + dx, sy + dy);
                    if let Some(idx) = self.index(tile) {
                        if d2 <= 36 {
                            self.tiles[idx] = TileTypeId::Grass;
                        } else if d2 <= 49 && self.tiles[idx] == TileTypeId::Water {
                            self.tiles[idx] = TileTypeId::Sand;
                        }
                    }
                }
            }
            chosen.push(anchor);
        }

        chosen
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
    /// Allows placing on the shoreline edge (either clicking shallow water OR adjacent sand/grass)
    /// as long as there is navigable water AND walkable land inside or bordering the footprint.
    #[must_use]
    /// Authentic AoE 1 Dock placement: Dock sits predominantly IN water (`>= 3` of 4 tiles navigable,
    /// NEVER on grass/dirt/forest!) while hugging the shoreline (walkable coast adjacent so villagers
    /// can build it, and open water adjacent so ships spawn cleanly in water).
    pub fn can_place_dock(&self, tile: TileCoord, footprint: u8) -> bool {
        let fp = i32::from(footprint);
        let total = (fp * fp).max(1);
        let mut navigable_in_fp = 0_i32;
        let mut pure_water_in_fp = 0_i32;
        for dy in 0..fp {
            for dx in 0..fp {
                let t = TileCoord::new(tile.x + dx, tile.y + dy);
                let Some(idx) = self.index(t) else {
                    return false;
                };
                if self.blocked[idx] || self.elevation.get(idx).copied().unwrap_or(0) > 0 {
                    return false;
                }
                let tt = self.tiles[idx];
                match tt {
                    TileTypeId::Water => {
                        navigable_in_fp += 1;
                        pure_water_in_fp += 1;
                    }
                    TileTypeId::Shallows => {
                        navigable_in_fp += 1;
                    }
                    // At most 1 coastal beach/sand corner may touch the shore; never inland grass/dirt/forest!
                    TileTypeId::Sand => {}
                    TileTypeId::Grass | TileTypeId::Dirt | TileTypeId::ForestFloor => {
                        return false;
                    }
                }
            }
        }
        // Must sit deep enough in water (>= 3 of 4 tiles water/shallows for 2x2 dock)
        if navigable_in_fp < (total - 1).max(1) {
            return false;
        }
        let mut has_shore_adjacent = false;
        let mut has_open_water_exit = false;
        for dy in -1..=fp {
            for dx in -1..=fp {
                let inside = dx >= 0 && dx < fp && dy >= 0 && dy < fp;
                if inside {
                    continue;
                }
                let t = TileCoord::new(tile.x + dx, tile.y + dy);
                let Some(idx) = self.index(t) else {
                    continue;
                };
                let tt = self.tiles[idx];
                if tt.is_walkable() && !self.blocked[idx] {
                    has_shore_adjacent = true;
                }
                if tt == TileTypeId::Water && !self.blocked[idx] {
                    has_open_water_exit = true;
                }
            }
        }
        has_shore_adjacent && (has_open_water_exit || pure_water_in_fp > 0)
    }

    /// Returns `player_count` fair, organic, max-min spaced spawn coordinates.
    #[must_use]
    pub fn player_spawn_points(&self, player_count: usize) -> Vec<TileCoord> {
        let count = player_count.clamp(1, 8);
        self.spawn_candidates.iter().copied().take(count).collect()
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
    pub fn elevation_at(&self, tile: TileCoord) -> u8 {
        self.index(tile)
            .and_then(|i| self.elevation.get(i).copied())
            .unwrap_or(0)
    }

    /// Flattens a smooth terrace of radius `radius` around `center` so Town Centers and starting
    /// buildings sit on even ground, then re-enforces 1-step ramp continuity nearby.
    pub fn flatten_terrace(&mut self, center: TileCoord, radius: i32) {
        let target_e = self.elevation_at(center).min(1);
        for dy in -radius..=radius {
            for dx in -radius..=radius {
                let t = TileCoord::new(center.x + dx, center.y + dy);
                if let Some(idx) = self.index(t)
                    && !matches!(self.tiles[idx], TileTypeId::Water | TileTypeId::Shallows)
                {
                    self.elevation[idx] = target_e;
                }
            }
        }
        // Smooth ring outside the terrace so transitions remain <= 1 step
        let ring = radius + 3;
        for _ in 0..2 {
            for dy in -ring..=ring {
                for dx in -ring..=ring {
                    let t = TileCoord::new(center.x + dx, center.y + dy);
                    if let Some(idx) = self.index(t) {
                        let mut min_n = self.elevation[idx];
                        for (ox, oy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                            if let Some(ni) = self.index(TileCoord::new(t.x + ox, t.y + oy)) {
                                min_n = min_n.min(self.elevation[ni]);
                            }
                        }
                        if self.elevation[idx] > min_n.saturating_add(1) {
                            self.elevation[idx] = min_n.saturating_add(1);
                        }
                    }
                }
            }
        }
    }

    /// Checks whether a `footprint x footprint` building plot is flat (AoE 1 flat-ground rule).
    /// 1x1 walls and towers may be placed on hill slopes; larger structures need uniform elevation.
    #[must_use]
    pub fn is_flat_footprint(&self, tile: TileCoord, footprint: u8) -> bool {
        if footprint <= 1 {
            return true;
        }
        let base_e = self.elevation_at(tile);
        let fp = i32::from(footprint);
        for dy in 0..fp {
            for dx in 0..fp {
                if self.elevation_at(TileCoord::new(tile.x + dx, tile.y + dy)) != base_e {
                    return false;
                }
            }
        }
        true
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
        // The first traversable tile around a blocked resource or building
        // can be an isolated pocket. Search for any reachable approach on
        // the nearest ring, with normal corner and terrain rules.
        let radius = (goal.x - raw_goal.x).abs().max((goal.y - raw_goal.y).abs());
        let reached =
            |t: TileCoord| (t.x - raw_goal.x).abs() <= radius && (t.y - raw_goal.y).abs() <= radius;
        if reached(start) {
            return Vec::new();
        }

        let total = usize::from(self.width) * usize::from(self.height);
        let w = i32::from(self.width);
        let idx_of = |t: TileCoord| -> usize { (t.y * w + t.x) as usize };

        let mut open: BinaryHeap<Reverse<(i32, i32, i32, i32)>> = BinaryHeap::new();
        let mut came_from: Vec<u32> = vec![u32::MAX; total];
        let mut g_score: Vec<i32> = vec![i32::MAX; total];

        let start_idx = idx_of(start);
        g_score[start_idx] = 0;
        let h0 = octile_heuristic(start, raw_goal);
        open.push(Reverse((h0, h0, start.y, start.x)));

        let mut best_tile = start;
        let mut best_h = h0;
        let mut expanded = 0usize;

        while let Some(Reverse((popped_f, popped_h, cy, cx))) = open.pop() {
            let current = TileCoord::new(cx, cy);
            let cur_idx = idx_of(current);
            let cur_g = g_score[cur_idx];
            if popped_f - popped_h > cur_g {
                continue;
            }
            if reached(current) {
                best_tile = current;
                break;
            }
            expanded += 1;
            if expanded >= MAX_ASTAR_NODES {
                break;
            }

            for (dx, dy, step_cost) in ASTAR_DIRS {
                let next = TileCoord::new(current.x + dx, current.y + dy);
                if !self.is_traversable(next, naval) {
                    continue;
                }
                if dx != 0
                    && dy != 0
                    && (!self.is_traversable(TileCoord::new(current.x + dx, current.y), naval)
                        || !self.is_traversable(TileCoord::new(current.x, current.y + dy), naval))
                {
                    continue;
                }

                let mut move_cost = step_cost;
                if !naval {
                    let cur_e = self.elevation_at(current);
                    let nxt_e = self.elevation_at(next);
                    if nxt_e > cur_e {
                        move_cost += 5; // Climbing hills takes extra effort
                    } else if nxt_e < cur_e {
                        move_cost = (move_cost - 1).max(6);
                    }
                }
                let tentative_g = cur_g.saturating_add(move_cost);
                let next_idx = idx_of(next);
                if tentative_g < g_score[next_idx] {
                    came_from[next_idx] = cur_idx as u32;
                    g_score[next_idx] = tentative_g;
                    let h = octile_heuristic(next, raw_goal);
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
            let prev = came_from[idx_of(cursor)];
            if prev == u32::MAX {
                break;
            }
            let pi = prev as i32;
            cursor = TileCoord::new(pi % w, pi / w);
        }
        path.reverse();
        path
    }

    #[must_use]
    pub fn find_path(&self, start: TileCoord, raw_goal: TileCoord) -> Vec<TileCoord> {
        self.find_path_mode(start, raw_goal, false)
    }
}

/// Cellular-automata polish removing noisy 1-tile water puddles and isolated 1-tile land specks.
fn smooth_terrain(src: &[TileTypeId], width: u16, height: u16) -> Vec<TileTypeId> {
    let mut out = src.to_vec();
    let w = i32::from(width);
    let h = i32::from(height);
    for y in 1..(h - 1) {
        for x in 1..(w - 1) {
            let idx = (y as usize) * usize::from(width) + (x as usize);
            let cur = src[idx];
            if cur == TileTypeId::Shallows {
                continue;
            }
            let mut water_n = 0;
            for (ox, oy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                let n = src[((y + oy) as usize) * usize::from(width) + ((x + ox) as usize)];
                if matches!(n, TileTypeId::Water | TileTypeId::Shallows) {
                    water_n += 1;
                }
            }
            if cur == TileTypeId::Water && water_n == 0 {
                out[idx] = TileTypeId::Grass;
            } else if cur != TileTypeId::Water && water_n == 4 {
                out[idx] = TileTypeId::Water;
            }
        }
    }
    out
}

/// Ensures smooth AoE 1 hill slopes: water/shallows stay at 0, isolated 1-tile spikes are removed,
/// and no two adjacent tiles differ by more than 1 elevation level.
fn smooth_elevation(src: &[u8], tiles: &[TileTypeId], width: u16, height: u16) -> Vec<u8> {
    let mut cur = src.to_vec();
    let w = i32::from(width);
    let h = i32::from(height);
    // Pass 1: zero out water/shallows and smooth 1-tile spikes
    for y in 0..h {
        for x in 0..w {
            let idx = (y as usize) * usize::from(width) + (x as usize);
            if matches!(tiles[idx], TileTypeId::Water | TileTypeId::Shallows) {
                cur[idx] = 0;
            }
        }
    }
    let mut next = cur.clone();
    for y in 1..(h - 1) {
        for x in 1..(w - 1) {
            let idx = (y as usize) * usize::from(width) + (x as usize);
            if cur[idx] == 0 {
                continue;
            }
            let mut same_or_higher = 0;
            for (ox, oy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                let n = cur[((y + oy) as usize) * usize::from(width) + ((x + ox) as usize)];
                if n >= cur[idx] {
                    same_or_higher += 1;
                }
            }
            if same_or_higher <= 1 {
                next[idx] = cur[idx].saturating_sub(1);
            }
        }
    }
    cur = next;

    // Passes 2..5: clamp gradient to max 1 elevation step per tile (walkable ramps!)
    for _ in 0..4 {
        let snap = cur.clone();
        for y in 0..h {
            for x in 0..w {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                if matches!(tiles[idx], TileTypeId::Water | TileTypeId::Shallows) {
                    cur[idx] = 0;
                    continue;
                }
                let mut min_nb = snap[idx];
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
                    let nx = x + ox;
                    let ny = y + oy;
                    if nx >= 0 && ny >= 0 && nx < w && ny < h {
                        let n = snap[(ny as usize) * usize::from(width) + (nx as usize)];
                        if n < min_nb {
                            min_nb = n;
                        }
                    }
                }
                if cur[idx] > min_nb.saturating_add(1) {
                    cur[idx] = min_nb.saturating_add(1);
                }
            }
        }
    }
    cur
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

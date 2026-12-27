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

    /// Authentic 1997 Age of Empires Random Map Generator:
    /// Large open sandy/grassland regions (clean `BORDER.DRS` transitions), distinct round forest groves,
    /// smooth classic plateau hills, and classic 1997 coastal/sea/river shapes.
    #[must_use]
    #[allow(clippy::too_many_lines)]
    fn generate_original_1997(map_size: MapSize, map_type: MapType, rng: &mut ChaCha8Rng) -> Self {
        let (width, height) = map_size.dimensions();
        let total = usize::from(width) * usize::from(height);
        let mut tiles = vec![TileTypeId::Grass; total];
        let blocked = vec![false; total];
        let forest_density = vec![0u8; total];
        let mut elevation = vec![0u8; total];

        let base_n = Perlin2D::from_rng(rng);
        let hill_n = Perlin2D::from_rng(rng);
        let coast_n = Perlin2D::from_rng(rng);

        let w = i32::from(width);
        let h = i32::from(height);
        let cx = w / 2;
        let cy = h / 2;
        let macro_p = (w * 42 / 100).max(24);
        let hill_p = (w * 30 / 100).max(18);
        let coast_side = rng.next_u32() % 4;
        // Classic AoE 1 Mediterranean climate: ~50% open golden desert/sand plains + sunlit grass patches!
        let desert_bias: i64 = if rng.next_u32().is_multiple_of(2) {
            40
        } else {
            -30
        };

        for y in 0..h {
            for x in 0..w {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                let n = base_n.fbm(x, y, macro_p, 2);
                let cn = coast_n.fbm(x, y, (w / 3).max(16), 2);
                let hn = hill_n.fbm(x, y, hill_p, 2);

                let dx = x - cx;
                let dy = y - cy;
                let dist_sq = i64::from(dx) * i64::from(dx) + i64::from(dy) * i64::from(dy);
                let r_norm =
                    ((dist_sq * 1000) / i64::from((cx.max(1) * cx.max(1)).max(1))).min(2000);

                let is_water = match map_type {
                    MapType::Inland => n < -360 && r_norm < 700,
                    MapType::Highland | MapType::HillCountry => n < -420 && r_norm < 500,
                    MapType::Coastal => {
                        let edge_dist = match coast_side {
                            0 => x,
                            1 => w - 1 - x,
                            2 => y,
                            _ => h - 1 - y,
                        };
                        i64::from(edge_dist) * 1000 / i64::from(w.max(1)) + (cn / 5) < 280
                    }
                    MapType::Mediterranean => r_norm + (cn / 3) < 270,
                    MapType::Continental => r_norm + (cn / 3) > 740,
                    MapType::Islands => {
                        // Clean classic player islands on ring + small center island
                        let ring_r = i64::from(w) * 30 / 100;
                        let mut on_land = r_norm < 90;
                        for k in 0..8 {
                            let (gx, gy) = GRADS_16[(k * 2) % 16];
                            let ix = cx + ((ring_r * gx) >> 10) as i32;
                            let iy = cy + ((ring_r * gy) >> 10) as i32;
                            let d2 = i64::from(x - ix).pow(2) + i64::from(y - iy).pow(2);
                            let ir = i64::from((w / 8).max(7));
                            if d2 * 1000 < ir * ir * (1000 + cn / 2) {
                                on_land = true;
                                break;
                            }
                        }
                        !on_land
                    }
                    MapType::Rivers => {
                        let river_y = cy + ((cn * i64::from(h / 5)) / 1000) as i32;
                        (y - river_y).abs() <= (w / 28).clamp(2, 5)
                    }
                    MapType::Narrows => {
                        let strait_x = cx + ((cn * i64::from(w / 6)) / 1000) as i32;
                        let in_bridge = (y - cy).abs() <= (h / 12).clamp(4, 9);
                        (x - strait_x).abs() <= (w / 10).clamp(5, 11) && !in_bridge
                    }
                };

                if is_water {
                    tiles[idx] = TileTypeId::Water;
                } else {
                    // Clean large-area AoE 1 Sand vs Grass regions (like the iconic 1997 Egyptian/Greek look!)
                    tiles[idx] = if n + desert_bias < 10 {
                        TileTypeId::Sand
                    } else {
                        TileTypeId::Grass
                    };
                    // Classic smooth AoE 1 plateau hills
                    let hill_thresh = match map_type {
                        MapType::HillCountry => 80,
                        MapType::Highland => 120,
                        _ => 210,
                    };
                    if hn > hill_thresh + 170 {
                        elevation[idx] =
                            if matches!(map_type, MapType::HillCountry | MapType::Highland) {
                                3
                            } else {
                                2
                            };
                    } else if hn > hill_thresh + 60 {
                        elevation[idx] = 2;
                    } else if hn > hill_thresh {
                        elevation[idx] = 1;
                    }
                }
            }
        }

        // For Rivers: carve 3 clean Shallows crossing fords across the river!
        if map_type == MapType::Rivers {
            for frac in [22, 50, 78] {
                let fx = (w * frac) / 100;
                for y in 0..h {
                    for dx in -2..=2 {
                        let x = (fx + dx).clamp(0, w - 1);
                        let idx = (y as usize) * usize::from(width) + (x as usize);
                        if tiles[idx] == TileTypeId::Water {
                            tiles[idx] = TileTypeId::Shallows;
                        }
                    }
                }
            }
        } else if map_type == MapType::Narrows {
            // Original AoE 1 Narrows: carve a Shallows ford through the center strait so BOTH armies AND ships can pass!
            for y in 0..h {
                if (y - cy).abs() <= (h / 12).clamp(4, 9) {
                    let cn = coast_n.fbm(cx, y, (w / 3).max(16), 2);
                    let strait_x = cx + ((cn * i64::from(w / 6)) / 1000) as i32;
                    for dx in -2..=2 {
                        let x = (strait_x + dx).clamp(0, w - 1);
                        let idx = (y as usize) * usize::from(width) + (x as usize);
                        tiles[idx] = TileTypeId::Shallows;
                    }
                }
            }
        }

        // Smooth shorelines & paint classic 2-tile sandy beach rim along every water coastline
        let mut map = Self {
            width,
            height,
            map_type,
            tiles,
            blocked,
            forest_density,
            elevation,
            spawn_candidates: Vec::new(),
            cliffs: Vec::new(),
        };

        // Paint classic 2-tile sandy beach rim along every water coastline so BORDER 20000 waves look 1997-perfect!
        let mut beach_tiles = Vec::new();
        for y in 1..(h - 1) {
            for x in 1..(w - 1) {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                if map.tiles[idx] == TileTypeId::Water || map.tiles[idx] == TileTypeId::Shallows {
                    continue;
                }
                let mut near_water = false;
                for dy in -2..=2 {
                    for dx in -2..=2 {
                        let nx = (x + dx).clamp(0, w - 1);
                        let ny = (y + dy).clamp(0, h - 1);
                        let nt = map.tiles[(ny as usize) * usize::from(width) + (nx as usize)];
                        if nt == TileTypeId::Water || nt == TileTypeId::Shallows {
                            near_water = true;
                        }
                    }
                }
                if near_water {
                    beach_tiles.push(idx);
                }
            }
        }
        for idx in beach_tiles {
            map.tiles[idx] = TileTypeId::Sand;
            map.elevation[idx] = 0;
        }

        // Overlapping lobes create dense cores with a more irregular woodline.
        let grove_count = (w * h / 380).max(12);
        for _ in 0..grove_count {
            let gx = 4 + (rng.next_u32() % ((w - 8).max(1) as u32)) as i32;
            let gy = 4 + (rng.next_u32() % ((h - 8).max(1) as u32)) as i32;
            let mut center = TileCoord::new(gx, gy);
            for _ in 0..3 {
                let rad = 2 + (rng.next_u32() % 3) as i32;
                for dy in -rad..=rad {
                    for dx in -rad..=rad {
                        if dx * dx + dy * dy <= rad * rad + (rng.next_u32() % 3) as i32 {
                            let nx = center.x + dx;
                            let ny = center.y + dy;
                            if let Some(i) = map.index(TileCoord::new(nx, ny))
                                && map.tiles[i].is_walkable()
                                && map.tiles[i] != TileTypeId::Shallows
                            {
                                let depth = rad * rad - dx * dx - dy * dy;
                                let density = (184 + 60 * depth / (rad * rad)).clamp(0, 255) as u8;
                                map.forest_density[i] = map.forest_density[i].max(density);
                                if map.tiles[i] == TileTypeId::Grass {
                                    map.tiles[i] = TileTypeId::ForestFloor;
                                }
                            }
                        }
                    }
                }
                center.x += (rng.next_u32() % 7) as i32 - 3;
                center.y += (rng.next_u32() % 7) as i32 - 3;
            }
        }

        map.elevation = smooth_elevation(&map.elevation, &map.tiles, width, height);
        map.spawn_candidates = map.compute_organic_spawns(8, rng);
        let spawns_copy = map.spawn_candidates.clone();
        for sp in spawns_copy {
            map.flatten_terrace(sp, 4);
        }
        map.generate_cliffs();
        map
    }

    /// Deterministically generates a realistic multi-noise terrain map for `map_size` and `map_type`.
    #[must_use]
    #[allow(clippy::too_many_lines)]
    pub fn generate(map_size: MapSize, map_type: MapType, rng: &mut ChaCha8Rng) -> Self {
        let (width, height) = map_size.dimensions();
        let total = usize::from(width) * usize::from(height);
        let mut tiles = vec![TileTypeId::Grass; total];
        let blocked = vec![false; total];
        let mut forest_density = vec![0u8; total];
        let mut elevation = vec![0u8; total];

        // Minecraft-inspired Multi-Noise stack: 8 independent seeded Perlin fields!
        let continental = Perlin2D::from_rng(rng);
        let erosion = Perlin2D::from_rng(rng);
        let river_primary = Perlin2D::from_rng(rng);
        let river_branch = Perlin2D::from_rng(rng);
        let temperature = Perlin2D::from_rng(rng);
        let humidity = Perlin2D::from_rng(rng);
        let horiz_warp = Perlin2D::from_rng(rng);
        let vert_warp = Perlin2D::from_rng(rng);

        let w = i32::from(width);
        let h = i32::from(height);
        let cx = w / 2;
        let cy = h / 2;

        // Free 16-angle orientation for Coastal & Narrows so coastlines/straits vary in 360 deg!
        let angle_idx = (rng.next_u32() % 16) as usize;
        let (dir_cos, dir_sin) = GRADS_16[angle_idx]; // unit vector scaled by 1024

        // Per-seed organic basin center offset so Mediterranean/Continental are never dead-center circles!
        let shift_col = ((rng.next_u32() % ((w / 6).max(3) as u32)) as i32) - (w / 12);
        let shift_row = ((rng.next_u32() % ((h / 6).max(3) as u32)) as i32) - (h / 12);
        let hub_col = cx + shift_col;
        let hub_row = cy + shift_row;

        // Per-seed elliptical eccentricity for Mediterranean / Continental (aspect 75%..125%)
        let ecc_x = 80 + (rng.next_u32() % 41) as i32;
        let ecc_y = 80 + (rng.next_u32() % 41) as i32;

        // Scale-adaptive wavelengths (inspired by Minecraft's macro/meso/micro octaves)
        let macro_p = (w * 38 / 100).max(20);
        let river_p = (w * 66 / 100).max(28);
        let biome_p = (w * 26 / 100).max(14);
        let warp_p = (w * 32 / 100).max(16);
        let warp_amp = (w * 15 / 100).max(7);

        // Whether `Rivers` gets a secondary branching tributary river on this seed (60% chance)
        let has_tributary = (rng.next_u32() % 100) < 60;
        // Per-seed Narrows land-bridge offset along the strait
        let bridge_offset = ((rng.next_u32() % ((w / 4).max(5) as u32)) as i32) - (w / 8);

        for y in 0..h {
            for x in 0..w {
                let idx = (y as usize) * usize::from(width) + (x as usize);

                // Double-stage domain warping -> natural curving bays, oxbows, asymmetric islands
                let dwx = ((horiz_warp.fbm(x, y, warp_p, 2) * i64::from(warp_amp)) / 1000) as i32;
                let dwy = ((vert_warp.fbm(x, y, warp_p, 2) * i64::from(warp_amp)) / 1000) as i32;
                let wx = x + dwx;
                let wy = y + dwy;

                let cont = continental.fbm(wx, wy, macro_p, 4); // [-1000, 1000]
                let eros = erosion.fbm(x, y, biome_p, 3); // [-1000, 1000]
                let temp = temperature.fbm(x, y, biome_p, 3); // [-1000, 1000]
                let humid = humidity.fbm(wx, wy, biome_p, 3); // [-1000, 1000]

                // Forest density driven by humidity + mild continental elevation (Minecraft woodland biome!)
                // Normalized to true multi-octave fBm spread (~[-520, +520]) for rich organic woodlines.
                let raw_forest = humid + (cont / 4) - (temp / 3);
                let f_byte = (((raw_forest + 520) * 255) / 1040).clamp(0, 255) as u8;
                forest_density[idx] = f_byte;

                // Minecraft Multi-Noise Climate -> Land Biome Classifier
                let classify_land =
                    |c_v: i64, e_v: i64, t_v: i64, h_v: i64, fb: u8| -> TileTypeId {
                        if fb >= 166 && h_v > 20 {
                            TileTypeId::ForestFloor
                        } else if t_v > 220 && h_v < -110 {
                            TileTypeId::Sand // Sun-baked Mediterranean steppe / dune patch
                        } else if e_v > 240 || (t_v > 100 && h_v < -90) || c_v > 360 {
                            TileTypeId::Dirt // Rocky highland plateau / dry ochre hills
                        } else {
                            TileTypeId::Grass // Fertile Mediterranean meadow
                        }
                    };

                // Elliptical distance from offset basin center
                let edx = ((wx - hub_col) * ecc_x) / 100;
                let edy = ((wy - hub_row) * ecc_y) / 100;
                let dist_basin = isqrt_i32(edx * edx + edy * edy);

                let tile = match map_type {
                    MapType::Highland => {
                        // Rolling continental highlands with organic ridged lakes & forested valleys
                        let river_val = river_primary.fbm(wx, wy, river_p, 3).abs();
                        let is_lake = cont < -280 || (river_val < 18 && cont < -60);
                        if is_lake {
                            if eros > 160 && cont > -340 {
                                TileTypeId::Shallows
                            } else {
                                TileTypeId::Water
                            }
                        } else {
                            classify_land(cont, eros + 70, temp, humid, f_byte)
                        }
                    }
                    MapType::Inland => {
                        // Original AoE 1 "Binnenland": expansive fertile land, 1-2 small organic lakes, rich woods!
                        if cont < -325 {
                            TileTypeId::Water
                        } else {
                            classify_land(
                                cont,
                                eros,
                                temp - 35,
                                humid + 65,
                                f_byte.saturating_add(14),
                            )
                        }
                    }
                    MapType::HillCountry => {
                        // Original AoE 1 "Hügelland": dramatic dry ochre plateaus, lush green valleys, rare oases!
                        if cont < -400 && humid > 60 {
                            TileTypeId::Water
                        } else {
                            classify_land(cont + 90, eros + 145, temp + 95, humid - 45, f_byte)
                        }
                    }
                    MapType::Coastal => {
                        // Free 360-degree domain-warped coastline with bays, headlands & barrier islets
                        let proj = ((i64::from(wx - cx) * dir_cos + i64::from(wy - cy) * dir_sin)
                            >> NOISE_SHIFT) as i32;
                        let sea_line = (w / 7) + ((cont * i64::from(w / 5)) / 1000) as i32;
                        if proj > sea_line && cont < 380 {
                            TileTypeId::Water
                        } else {
                            classify_land(cont, eros, temp, humid, f_byte)
                        }
                    }
                    MapType::Continental => {
                        // Asymmetric domain-warped super-continent ringed by navigable sea + outer islets
                        let edge_r = (w * 39 / 100) + ((cont * i64::from(w / 6)) / 1000) as i32;
                        if (dist_basin > edge_r && cont < 420)
                            || (cont < -520 && dist_basin < edge_r / 2)
                        {
                            TileTypeId::Water
                        } else {
                            classify_land(cont, eros, temp, humid, f_byte)
                        }
                    }
                    MapType::Mediterranean => {
                        // Irregular inland sea with peninsulas, deep coves & rocky central islets!
                        let sea_r = (w * 24 / 100) + ((cont * i64::from(w / 8)) / 1000) as i32;
                        let inner_isle = dist_basin < (w / 10) && cont > 290;
                        if dist_basin < sea_r && !inner_isle {
                            TileTypeId::Water
                        } else {
                            classify_land(cont, eros, temp + 70, humid, f_byte)
                        }
                    }
                    MapType::Islands => {
                        // True Perlin Archipelago! Organic islands of varying sizes, bays & straits.
                        // Edge fade keeps ocean along borders so islands feel genuine and navigable.
                        let edge_dist = x.min(y).min(w - 1 - x).min(h - 1 - y);
                        let border_penalty = if edge_dist < 5 {
                            i64::from(5 - edge_dist) * 85
                        } else {
                            0
                        };
                        let arch_val = cont + (eros / 4) - border_penalty;
                        if arch_val > 12 {
                            classify_land(cont, eros, temp + 30, humid + 35, f_byte)
                        } else {
                            TileTypeId::Water
                        }
                    }
                    MapType::Rivers => {
                        // TRUE Minecraft-style Ridged Zero-Contour River Networks!
                        // Zero geometric '+' or 'X' — crisp, meandering rivers, forks & natural fords!
                        let r1 = river_primary.fbm(wx, wy, river_p, 3).abs();
                        let r2 = river_branch.fbm(wx, wy, (river_p * 82) / 100, 3).abs();

                        // River width breathes naturally between narrow rapids (4-6 tiles) and wider pools (8-10 tiles)
                        let main_w = 24 + ((eros + 500).clamp(0, 1000) * 18) / 1000;
                        let branch_w = 19;
                        let in_main = r1 < main_w;
                        let in_branch = has_tributary && r2 < branch_w && cont < 80;

                        if in_main || in_branch {
                            // Natural rocky/sandy Shallows fords where erosion hits crossing bands!
                            let is_ford =
                                (eros > 165 && eros < 255) || (eros < -175 && eros > -265);
                            if is_ford {
                                TileTypeId::Shallows
                            } else {
                                TileTypeId::Water
                            }
                        } else {
                            // Extra lush fertile riverbanks near water
                            let near_bank =
                                r1 < main_w + 35 || (has_tributary && r2 < branch_w + 28);
                            let h_boost = if near_bank { humid + 110 } else { humid };
                            classify_land(cont, eros, temp, h_boost, f_byte)
                        }
                    }
                    MapType::Narrows => {
                        // Original AoE 1 "Engpass": Two large continents divided by an angled Perlin sea strait
                        // with 2 well-separated narrow land/shallows chokepoint crossings!
                        let across = ((i64::from(wx - cx) * dir_cos + i64::from(wy - cy) * dir_sin)
                            >> NOISE_SHIFT) as i32;
                        let along = ((i64::from(wx - cx) * (-dir_sin)
                            + i64::from(wy - cy) * dir_cos)
                            >> NOISE_SHIFT) as i32;
                        let strait_half_w = (w / 10).max(5) + ((cont * 4) / 1000) as i32;
                        let bridge_a = bridge_offset - (w * 18 / 100);
                        let bridge_b = bridge_offset + (w * 20 / 100);
                        let on_bridge =
                            (along - bridge_a).abs() <= 3 || (along - bridge_b).abs() <= 2;
                        if across.abs() < strait_half_w {
                            if on_bridge {
                                if across.abs() <= 2 {
                                    TileTypeId::Shallows
                                } else {
                                    TileTypeId::Sand
                                }
                            } else {
                                TileTypeId::Water
                            }
                        } else {
                            classify_land(cont, eros, temp, humid, f_byte)
                        }
                    }
                };
                tiles[idx] = tile;

                // Discrete AoE 1 Hills & Plateaus (elevation 0..=3) driven by continental + erosion!
                if !matches!(tile, TileTypeId::Water | TileTypeId::Shallows) {
                    let hill_score = cont + (eros / 2);
                    let elev: u8 = match map_type {
                        MapType::HillCountry => {
                            if hill_score > 350 {
                                3
                            } else if hill_score > 165 {
                                2
                            } else {
                                u8::from(hill_score > -10)
                            }
                        }
                        MapType::Highland => {
                            if hill_score > 410 {
                                3
                            } else if hill_score > 220 {
                                2
                            } else {
                                u8::from(hill_score > 65)
                            }
                        }
                        MapType::Islands => u8::from(hill_score > 270),
                        _ => {
                            if hill_score > 440 {
                                3
                            } else if hill_score > 280 {
                                2
                            } else {
                                u8::from(hill_score > 135)
                            }
                        }
                    };
                    elevation[idx] = elev;
                }
            }
        }

        // Smooth isolated 1-tile water puddles & tiny 1-tile land specks (cellular automata polish!)
        let smoothed = smooth_terrain(&tiles, width, height);
        tiles = smoothed;

        // Natural Shoreline Pass: paint organic sandy beaches along Water edges
        let pre_beach = tiles.clone();
        for y in 1..(h - 1) {
            for x in 1..(w - 1) {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                if matches!(pre_beach[idx], TileTypeId::Water | TileTypeId::Shallows) {
                    elevation[idx] = 0;
                    continue;
                }
                let mut water_neighbors = 0;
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
                    if pre_beach[n_idx] == TileTypeId::Water {
                        water_neighbors += 1;
                    }
                }
                if water_neighbors >= 1 {
                    tiles[idx] = TileTypeId::Sand;
                    forest_density[idx] = forest_density[idx].min(90);
                    elevation[idx] = 0;
                }
            }
        }

        // Enforce AoE 1 smooth ramp continuity: |elev(a) - elev(b)| <= 1 across all neighbors,
        // and keep water/shallows strictly at 0.
        elevation = smooth_elevation(&elevation, &tiles, width, height);

        let mut map = Self {
            width,
            height,
            map_type,
            tiles,
            blocked,
            forest_density,
            elevation,
            spawn_candidates: Vec::new(),
            cliffs: Vec::new(),
        };

        // Compute fair, organic, well-spaced spawns using Max-Min Best-Candidate sampling!
        map.spawn_candidates = map.compute_organic_spawns(8, rng);
        // Flatten gentle buildable terraces around every candidate spawn
        let spawns_copy = map.spawn_candidates.clone();
        for sp in spawns_copy {
            map.flatten_terrace(sp, 4);
        }
        map.generate_cliffs();
        map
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

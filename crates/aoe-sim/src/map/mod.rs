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
use rand_core::RngCore;
use serde::{Deserialize, Serialize};

use crate::ids::TileTypeId;

mod gen_modern;
mod gen_original;
mod noise;
mod terrain;
use terrain::{smooth_elevation, smooth_terrain};

pub use noise::Perlin2D;
use noise::{GRADS_16, NOISE_SHIFT};

/// Maximum A* expanded nodes per search to guarantee bounded CPU on older hardware.
const MAX_ASTAR_NODES: usize = 2048;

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

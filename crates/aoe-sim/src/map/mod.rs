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
use terrain::{paint_deep_water, smooth_elevation, smooth_terrain};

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

/// Original 1997 Gaia Class 14 world decoration props (purely visual, walkable, buildable-over).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum DecorKind {
    GrassClump(u8),
    DesertClump(u8),
    Bush,
    Bones(u8),
    TerrainBones,
    Cactus(u8),
    Crack(u8),
    RockDesert(u8),
    RockGrass(u8),
    RockMountain(u8),
    RockShore(u8),
    TerrainRocks,
    DeadTree,
    PathStoneGrass(u8),
    PathDirt(u8),
    PathGrass(u8),
    PathStoneDirt(u8),
}

impl DecorKind {
    /// Maps an Original 1997 AoE 1 Gaia scenario object ID (Class 14) to its decoration kind.
    #[must_use]
    pub const fn from_classic_oid(oid: u16) -> Option<Self> {
        match oid {
            168 => Some(Self::GrassClump(1)),
            167 => Some(Self::GrassClump(2)),
            170..=177 => Some(Self::GrassClump((oid - 167) as u8)),
            178..=180 => Some(Self::DesertClump((oid - 177) as u8)),
            181..=183 => Some(Self::Bones((oid - 180) as u8)),
            106 => Some(Self::TerrainBones),
            164 => Some(Self::Cactus(1)),
            165 => Some(Self::Cactus(2)),
            166 => Some(Self::Cactus(3)),
            169 => Some(Self::Cactus(4)),
            191 => Some(Self::Crack(1)),
            187 => Some(Self::Crack(2)),
            188 => Some(Self::Crack(3)),
            189 => Some(Self::Crack(4)),
            190 => Some(Self::Crack(5)),
            186 => Some(Self::RockDesert(1)),
            304 => Some(Self::RockDesert(2)),
            305 => Some(Self::RockDesert(3)),
            306 => Some(Self::RockDesert(4)),
            307 => Some(Self::RockGrass(1)),
            184 => Some(Self::RockGrass(2)),
            308..=313 => Some(Self::RockGrass((oid - 305) as u8)),
            332..=334 => Some(Self::RockMountain((oid - 331) as u8)),
            314 => Some(Self::RockShore(1)),
            185 => Some(Self::RockShore(2)),
            318..=324 => Some(Self::RockShore((oid - 315) as u8)),
            315 => Some(Self::RockShore(10)),
            316 => Some(Self::RockShore(11)),
            317 => Some(Self::RockShore(12)),
            343 => Some(Self::DeadTree),
            340 => Some(Self::PathStoneGrass(1)),
            28 => Some(Self::PathStoneGrass(2)),
            54 => Some(Self::PathStoneGrass(3)),
            55 => Some(Self::PathStoneGrass(4)),
            26 => Some(Self::PathStoneGrass(5)),
            27 => Some(Self::PathStoneGrass(6)),
            29 => Some(Self::PathDirt(1)),
            30 => Some(Self::PathDirt(2)),
            344 => Some(Self::PathDirt(3)),
            31 => Some(Self::PathDirt(4)),
            32 => Some(Self::PathDirt(5)),
            47 => Some(Self::PathDirt(6)),
            348..=353 => Some(Self::PathGrass((oid - 347) as u8)),
            354..=359 => Some(Self::PathStoneDirt((oid - 353) as u8)),
            _ => None,
        }
    }

    /// Exact sprite stem in `godot-client/assets/themes/original/manifest.json`.
    #[must_use]
    pub const fn sprite_stem(self) -> &'static str {
        match self {
            Self::GrassClump(1) => "decor_grass_clump_1",
            Self::GrassClump(2) => "decor_grass_clump_2",
            Self::GrassClump(3) => "decor_grass_clump_3",
            Self::GrassClump(4) => "decor_grass_clump_4",
            Self::GrassClump(5) => "decor_grass_clump_5",
            Self::GrassClump(6) => "decor_grass_clump_6",
            Self::GrassClump(7) => "decor_grass_clump_7",
            Self::GrassClump(8) => "decor_grass_clump_8",
            Self::GrassClump(9) => "decor_grass_clump_9",
            Self::GrassClump(_) => "decor_grass_clump_10",
            Self::DesertClump(1) => "decor_desert_clump_1",
            Self::DesertClump(2) => "decor_desert_clump_2",
            Self::DesertClump(_) => "decor_desert_clump_3",
            Self::Bush => "decor_bush",
            Self::Bones(1) => "decor_bones_1",
            Self::Bones(2) => "decor_bones_2",
            Self::Bones(_) => "decor_bones_3",
            Self::TerrainBones => "decor_terrain_bones",
            Self::Cactus(1) => "decor_cactus_1",
            Self::Cactus(2) => "decor_cactus_2",
            Self::Cactus(3) => "decor_cactus_3",
            Self::Cactus(_) => "decor_cactus_4",
            Self::Crack(1) => "decor_crack_1",
            Self::Crack(2) => "decor_crack_2",
            Self::Crack(3) => "decor_crack_3",
            Self::Crack(4) => "decor_crack_4",
            Self::Crack(_) => "decor_crack_5",
            Self::RockDesert(1) => "decor_rock_d1",
            Self::RockDesert(2) => "decor_rock_d2",
            Self::RockDesert(3) => "decor_rock_d3",
            Self::RockDesert(_) => "decor_rock_d4",
            Self::RockGrass(1) => "decor_rock_g1",
            Self::RockGrass(2) => "decor_rock_g2",
            Self::RockGrass(3) => "decor_rock_g3",
            Self::RockGrass(4) => "decor_rock_g4",
            Self::RockGrass(5) => "decor_rock_g5",
            Self::RockGrass(6) => "decor_rock_g6",
            Self::RockGrass(7) => "decor_rock_g7",
            Self::RockGrass(_) => "decor_rock_g8",
            Self::RockMountain(1) => "decor_rock_m1",
            Self::RockMountain(2) => "decor_rock_m2",
            Self::RockMountain(_) => "decor_rock_m3",
            Self::RockShore(1) => "decor_rock_s1",
            Self::RockShore(2) => "decor_rock_s2",
            Self::RockShore(3) => "decor_rock_s3",
            Self::RockShore(4) => "decor_rock_s4",
            Self::RockShore(5) => "decor_rock_s5",
            Self::RockShore(6) => "decor_rock_s6",
            Self::RockShore(7) => "decor_rock_s7",
            Self::RockShore(8) => "decor_rock_s8",
            Self::RockShore(9) => "decor_rock_s9",
            Self::RockShore(10) => "decor_rock_s10",
            Self::RockShore(11) => "decor_rock_s11",
            Self::RockShore(_) => "decor_rock_s12",
            Self::TerrainRocks => "decor_terrain_rocks",
            Self::DeadTree => "decor_dead_tree",
            Self::PathStoneGrass(1) => "decor_path_stng_1",
            Self::PathStoneGrass(2) => "decor_path_stng_2",
            Self::PathStoneGrass(3) => "decor_path_stng_3",
            Self::PathStoneGrass(4) => "decor_path_stng_4",
            Self::PathStoneGrass(5) => "decor_path_stng_5",
            Self::PathStoneGrass(_) => "decor_path_stng_6",
            Self::PathDirt(1) => "decor_path_drt_1",
            Self::PathDirt(2) => "decor_path_drt_2",
            Self::PathDirt(3) => "decor_path_drt_3",
            Self::PathDirt(4) => "decor_path_drt_4",
            Self::PathDirt(5) => "decor_path_drt_5",
            Self::PathDirt(_) => "decor_path_drt_6",
            Self::PathGrass(1) => "decor_path_grs_1",
            Self::PathGrass(2) => "decor_path_grs_2",
            Self::PathGrass(3) => "decor_path_grs_3",
            Self::PathGrass(4) => "decor_path_grs_4",
            Self::PathGrass(5) => "decor_path_grs_5",
            Self::PathGrass(_) => "decor_path_grs_6",
            Self::PathStoneDirt(1) => "decor_path_stnd_1",
            Self::PathStoneDirt(2) => "decor_path_stnd_2",
            Self::PathStoneDirt(3) => "decor_path_stnd_3",
            Self::PathStoneDirt(4) => "decor_path_stnd_4",
            Self::PathStoneDirt(5) => "decor_path_stnd_5",
            Self::PathStoneDirt(_) => "decor_path_stnd_6",
        }
    }

    /// True for vertical props (cacti, dead trees) that Y-sort with units; false for ground decals.
    #[must_use]
    pub const fn is_tall(self) -> bool {
        matches!(self, Self::Cactus(_) | Self::DeadTree)
    }
}

/// Static visual map decoration (never blocks pathfinding or building placement).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct MapDecoration {
    pub tile: TileCoord,
    pub kind: DecorKind,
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
    /// Purely visual Original 1997 Gaia decorations (walkable & cleared when built over).
    #[serde(default)]
    pub decorations: Vec<MapDecoration>,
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

    /// Removes any visual decorations covered by `[tile.x..tile.x+fp, tile.y..tile.y+fp]`.
    pub fn clear_decorations_in_rect(&mut self, tile: TileCoord, footprint: u8) {
        if self.decorations.is_empty() {
            return;
        }
        let fp = i32::from(footprint.max(1));
        self.decorations.retain(|d| {
            !(d.tile.x >= tile.x
                && d.tile.x < tile.x + fp
                && d.tile.y >= tile.y
                && d.tile.y < tile.y + fp)
        });
    }

    /// Checks whether a coastal Dock (`footprint x footprint`) can be built at `tile`.
    /// Allows placing on the shoreline edge (either clicking shallow water OR adjacent sand/grass)
    /// as long as there is navigable water AND walkable land inside or bordering the footprint.
    #[must_use]
    /// Authentic AoE 1 Dock placement hugging the Beach/Sand shoreline:
    /// - 2x2 footprint must contain only `Water`/`DeepWater`/`Shallows`/`Sand` (flat, unblocked).
    /// - At least half (`>= 2` of 4 tiles) must be navigable water/shallows, and the footprint must
    ///   actually sit on the sandy beach rim (`sand_in_fp >= 1`, i.e. 2 Water/Shallows + 2 Sand or
    ///   3 Water/Shallows + 1 Sand) so the pier touches the shore rather than floating 1 tile out.
    ///   (On custom beachless maps where Grass/Dirt touches Water directly, adjacent walkable land
    ///   still allows shoreline placement.)
    /// - Must have both a walkable tile adjacent (for builders) and a navigable tile adjacent
    ///   (Water, DeepWater, or Shallows) so trained ships always launch cleanly.
    pub fn can_place_dock(&self, tile: TileCoord, footprint: u8) -> bool {
        let fp = i32::from(footprint);
        let mut navigable_in_fp = 0_i32;
        let mut sand_in_fp = 0_i32;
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
                    TileTypeId::Water | TileTypeId::DeepWater | TileTypeId::Shallows => {
                        navigable_in_fp += 1;
                    }
                    TileTypeId::Sand => {
                        sand_in_fp += 1;
                    }
                    TileTypeId::Grass | TileTypeId::Dirt | TileTypeId::ForestFloor => {
                        return false;
                    }
                }
            }
        }
        // Must have at least 2 navigable tiles (2 Water/Shallows + 2 Sand or 3 + 1)
        if navigable_in_fp < 2 {
            return false;
        }
        let mut has_shore_adjacent = false;
        let mut has_non_sand_land_adjacent = false;
        let mut has_navigable_exit = false;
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
                if self.blocked[idx] {
                    continue;
                }
                if tt.is_walkable() {
                    has_shore_adjacent = true;
                    if matches!(
                        tt,
                        TileTypeId::Grass | TileTypeId::Dirt | TileTypeId::ForestFloor
                    ) {
                        has_non_sand_land_adjacent = true;
                    }
                }
                if tt.is_navigable() {
                    has_navigable_exit = true;
                }
            }
        }
        let hugs_beach = sand_in_fp >= 1 || has_non_sand_land_adjacent;
        hugs_beach && has_shore_adjacent && has_navigable_exit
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
                    && !self.tiles[idx].is_navigable()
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

    /// Finds the closest navigable water/shallows tile to `target` (within `max_radius`)
    /// that borders at least one walkable land tile (Chebyshev distance <= 1),
    /// i.e. a genuine shoreline landing spot for a TransportShip.
    #[must_use]
    pub fn nearest_coastal_water(&self, target: TileCoord, max_radius: i32) -> Option<TileCoord> {
        let is_coastal_water = |t: TileCoord| -> bool {
            if !self.is_navigable(t) {
                return false;
            }
            for dy in -1..=1 {
                for dx in -1..=1 {
                    if dx == 0 && dy == 0 {
                        continue;
                    }
                    if self.is_walkable(TileCoord::new(t.x + dx, t.y + dy)) {
                        return true;
                    }
                }
            }
            false
        };
        let mut best: Option<(i32, TileCoord)> = None;
        for r in 0..=max_radius {
            for dy in -r..=r {
                for dx in -r..=r {
                    if dx.abs() != r && dy.abs() != r {
                        continue;
                    }
                    let cand = TileCoord::new(target.x + dx, target.y + dy);
                    if is_coastal_water(cand) {
                        let d2 = dx * dx + dy * dy;
                        if best.is_none_or(|(bd, bt)| {
                            d2 < bd || (d2 == bd && (cand.y, cand.x) < (bt.y, bt.x))
                        }) {
                            best = Some((d2, cand));
                        }
                    }
                }
            }
            if best.is_some() {
                break;
            }
        }
        best.map(|(_, t)| t)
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

//! Deterministic isometric tile map, symmetric 2..8-player spawns, and deterministic A* pathfinding.

use std::cmp::Reverse;
use std::collections::{BTreeMap, BinaryHeap};

use aoe_protocol::lobby::MapSize;
use aoe_protocol::sim_types::TileCoord;
use rand_chacha::ChaCha8Rng;
use rand_core::RngCore;
use serde::{Deserialize, Serialize};

use crate::ids::TileTypeId;

/// Maximum A* expanded nodes per search to guarantee bounded CPU on older hardware.
const MAX_ASTAR_NODES: usize = 2048;

/// Isometric tile grid with walkability and static obstacle flags.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IsoMap {
    pub width: u16,
    pub height: u16,
    pub tiles: Vec<TileTypeId>,
    /// Tiles temporarily blocked by buildings or resource nodes.
    pub blocked: Vec<bool>,
}

impl IsoMap {
    /// Deterministically generates an isometric map from `map_size` and `rng`.
    #[must_use]
    pub fn generate(map_size: MapSize, rng: &mut ChaCha8Rng) -> Self {
        let (width, height) = map_size.dimensions();
        let total = usize::from(width) * usize::from(height);
        let mut tiles = vec![TileTypeId::Grass; total];
        let blocked = vec![false; total];

        // Deterministic terrain variety (patches of dirt/sand and subtle water ponds away from ring)
        let w = i32::from(width);
        let h = i32::from(height);
        let cx = w / 2;
        let cy = h / 2;
        let center_pond_r_sq = (w / 14).max(3).pow(2);

        for y in 0..h {
            for x in 0..w {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                let dx = x - cx;
                let dy = y - cy;
                let dist_sq = dx * dx + dy * dy;

                if dist_sq <= center_pond_r_sq {
                    tiles[idx] = TileTypeId::Water;
                } else if dist_sq <= center_pond_r_sq + (w / 10) {
                    tiles[idx] = TileTypeId::Sand;
                } else {
                    let roll = rng.next_u32() % 100;
                    if roll < 12 {
                        tiles[idx] = TileTypeId::Dirt;
                    } else if roll < 16 {
                        tiles[idx] = TileTypeId::ForestFloor;
                    }
                }
            }
        }

        Self {
            width,
            height,
            tiles,
            blocked,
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
    pub fn is_walkable(&self, tile: TileCoord) -> bool {
        self.index(tile)
            .is_some_and(|i| self.tiles[i].is_walkable() && !self.blocked[i])
    }

    pub fn set_blocked(&mut self, tile: TileCoord, is_blocked: bool) {
        if let Some(idx) = self.index(tile) {
            self.blocked[idx] = is_blocked;
        }
    }

    /// Computes fair, evenly distributed spawn coordinates on a ring for `player_count` (1..=8).
    /// Pure integer trigonometry via precomputed 8-way compass offsets scaled to map radius.
    #[must_use]
    pub fn player_spawn_points(&self, player_count: usize) -> Vec<TileCoord> {
        let cx = i32::from(self.width) / 2;
        let cy = i32::from(self.height) / 2;
        let rx = (i32::from(self.width) * 33) / 100;
        let ry = (i32::from(self.height) * 33) / 100;

        // 8 symmetric points around the circle (milli-cos, milli-sin) for deterministic spacing.
        const ANGLES_8: [(i32, i32); 8] = [
            (1000, 0),
            (-1000, 0),
            (0, 1000),
            (0, -1000),
            (707, 707),
            (-707, -707),
            (707, -707),
            (-707, 707),
        ];

        (0..player_count.min(8))
            .map(|i| {
                let (cos_m, sin_m) = ANGLES_8[i];
                let x = (cx + (rx * cos_m) / 1000).clamp(6, i32::from(self.width) - 8);
                let y = (cy + (ry * sin_m) / 1000).clamp(6, i32::from(self.height) - 8);
                TileCoord::new(x, y)
            })
            .collect()
    }

    /// Finds the closest walkable tile to `target` using deterministic spiral search.
    #[must_use]
    pub fn nearest_walkable(&self, target: TileCoord, max_radius: i32) -> Option<TileCoord> {
        if self.is_walkable(target) {
            return Some(target);
        }
        for r in 1..=max_radius {
            for dy in -r..=r {
                for dx in -r..=r {
                    if dx.abs() != r && dy.abs() != r {
                        continue;
                    }
                    let cand = TileCoord::new(target.x + dx, target.y + dy);
                    if self.is_walkable(cand) {
                        return Some(cand);
                    }
                }
            }
        }
        None
    }

    /// 100% deterministic A* pathfinder (8-directional, octile heuristic, `BTreeMap` state,
    /// deterministic tie-breaking on `(f, h, y, x)`).
    #[must_use]
    pub fn find_path(&self, start: TileCoord, raw_goal: TileCoord) -> Vec<TileCoord> {
        let Some(goal) = self.nearest_walkable(raw_goal, 6) else {
            return Vec::new();
        };
        if start == goal {
            return Vec::new();
        }

        // Priority queue entry: Reverse((f_cost, h_cost, y, x))
        let mut open: BinaryHeap<Reverse<(i32, i32, i32, i32)>> = BinaryHeap::new();
        let mut came_from: BTreeMap<TileCoord, TileCoord> = BTreeMap::new();
        let mut g_score: BTreeMap<TileCoord, i32> = BTreeMap::new();

        g_score.insert(start, 0);
        let h0 = octile_heuristic(start, goal);
        open.push(Reverse((h0, h0, start.y, start.x)));

        let mut best_tile = start;
        let mut best_h = h0;
        let mut expanded = 0usize;

        // Cardinal = cost 10, Diagonal = cost 14
        const DIRS: [(i32, i32, i32); 8] = [
            (0, -1, 10),
            (1, 0, 10),
            (0, 1, 10),
            (-1, 0, 10),
            (1, -1, 14),
            (1, 1, 14),
            (-1, 1, 14),
            (-1, -1, 14),
        ];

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
            for (dx, dy, step_cost) in DIRS {
                let next = TileCoord::new(current.x + dx, current.y + dy);
                if next != goal && !self.is_walkable(next) {
                    continue;
                }
                // Prevent diagonal corner cutting through blocked orthogonal tiles
                if dx != 0
                    && dy != 0
                    && (!self.is_walkable(TileCoord::new(current.x + dx, current.y))
                        || !self.is_walkable(TileCoord::new(current.x, current.y + dy)))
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

        // Reconstruct path from start -> best_tile (excluding start)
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

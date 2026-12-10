//! Deterministic per-team 3-state Fog of War & Shroud system (`Unexplored`, `Explored`, `Visible`).
//!
//! Pure integer circle math (`dx*dx + dy*dy <= r*r`) and `BTreeMap` storage for 100% determinism.

use std::collections::BTreeMap;

use aoe_protocol::sim_types::TileCoord;
use serde::{Deserialize, Serialize};

/// Tile visibility values exported as compact bytes.
pub const FOG_UNEXPLORED: u8 = 0;
pub const FOG_EXPLORED: u8 = 1;
pub const FOG_VISIBLE: u8 = 2;

/// Per-team visibility grids covering `width * height` tiles.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FogOfWar {
    pub width: u16,
    pub height: u16,
    /// `team_id -> flat visibility buffer (0 = Unexplored, 1 = Explored, 2 = Visible)`
    teams: BTreeMap<u8, Vec<u8>>,
}

impl FogOfWar {
    #[must_use]
    pub fn new(width: u16, height: u16) -> Self {
        Self {
            width,
            height,
            teams: BTreeMap::new(),
        }
    }

    pub fn ensure_team(&mut self, team: u8) {
        let len = usize::from(self.width) * usize::from(self.height);
        self.teams
            .entry(team)
            .or_insert_with(|| vec![FOG_UNEXPLORED; len]);
    }

    /// Marks every tile on the map as at least `Explored` for `team` (`RevealMap::Explored`).
    pub fn mark_all_explored(&mut self, team: u8) {
        self.ensure_team(team);
        if let Some(grid) = self.teams.get_mut(&team) {
            for cell in grid.iter_mut() {
                if *cell == FOG_UNEXPLORED {
                    *cell = FOG_EXPLORED;
                }
            }
        }
    }

    /// Marks every tile on the map as `Visible` for `team` (`RevealMap::AllVisible`).
    pub fn mark_all_visible(&mut self, team: u8) {
        self.ensure_team(team);
        if let Some(grid) = self.teams.get_mut(&team) {
            grid.fill(FOG_VISIBLE);
        }
    }

    /// Downgrades all currently `Visible` tiles to `Explored` before stamping fresh line-of-sight.
    pub fn begin_frame(&mut self) {
        for grid in self.teams.values_mut() {
            for cell in grid.iter_mut() {
                if *cell == FOG_VISIBLE {
                    *cell = FOG_EXPLORED;
                }
            }
        }
    }

    /// Reveals a deterministic integer disk of radius `los` tiles around `center` for `team`.
    pub fn reveal_circle(&mut self, team: u8, center: TileCoord, los: u8) {
        self.ensure_team(team);
        let Some(grid) = self.teams.get_mut(&team) else {
            return;
        };
        let r = i32::from(los);
        let r_sq = r * r;
        let w = i32::from(self.width);
        let h = i32::from(self.height);

        let min_y = (center.y - r).max(0);
        let max_y = (center.y + r).min(h - 1);
        let min_x = (center.x - r).max(0);
        let max_x = (center.x + r).min(w - 1);

        for y in min_y..=max_y {
            let dy = y - center.y;
            let row = (y as usize) * usize::from(self.width);
            for x in min_x..=max_x {
                let dx = x - center.x;
                if dx * dx + dy * dy <= r_sq {
                    grid[row + (x as usize)] = FOG_VISIBLE;
                }
            }
        }
    }

    #[must_use]
    pub fn visibility_at(&self, team: u8, tile: TileCoord) -> u8 {
        if tile.x < 0
            || tile.y < 0
            || tile.x >= i32::from(self.width)
            || tile.y >= i32::from(self.height)
        {
            return FOG_UNEXPLORED;
        }
        let idx = (tile.y as usize) * usize::from(self.width) + (tile.x as usize);
        self.teams
            .get(&team)
            .and_then(|g| g.get(idx))
            .copied()
            .unwrap_or(FOG_UNEXPLORED)
    }

    #[must_use]
    pub fn team_grid(&self, team: u8) -> &[u8] {
        self.teams.get(&team).map_or(&[], Vec::as_slice)
    }
}

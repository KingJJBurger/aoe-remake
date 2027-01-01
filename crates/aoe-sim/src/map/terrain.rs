//! Shared terrain smoothing, cliff placement and spawn selection.

use super::{
    ChaCha8Rng, DecorKind, GRADS_16, IsoMap, MapDecoration, NOISE_SHIFT, RngCore, TileCoord,
    TileTypeId,
};
use rand_core::SeedableRng;

impl IsoMap {
    /// Generates short scenic impassable rock cliff ridges (`3..=4` tiles) well away from spawns
    /// so maps have authentic AoE 1 tactical terrain without ever walling off players.
    pub(super) fn generate_cliffs(&mut self) {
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

    /// Deterministically scatters biome-authentic Original 1997 decorations (grass clumps, bushes,
    /// desert cacti, skeletons, ground cracks, coastal/hill rocks) on open skirmish land tiles
    /// using an independent RNG stream so existing spawn/resource layouts never change.
    pub(super) fn generate_decorations(&mut self) {
        let mut seed_acc: u64 =
            0xDEC0_1997_A0E1_5EED ^ (u64::from(self.width) << 32) ^ u64::from(self.height);
        for (i, &t) in self.tiles.iter().enumerate().step_by(19) {
            seed_acc = seed_acc
                .wrapping_mul(6_364_136_223_846_793_005)
                .wrapping_add((t as u64) ^ (i as u64));
        }
        let mut rng = ChaCha8Rng::seed_from_u64(seed_acc);
        let w = i32::from(self.width);
        let h = i32::from(self.height);
        let mut occupied = vec![false; usize::from(self.width) * usize::from(self.height)];

        // Subtle organic cluster seeding (~3-5% of open land tiles) for crisp battlefield readability.
        let area = (usize::from(self.width) * usize::from(self.height)).max(1);
        let cluster_attempts = (area / 55).clamp(40, 650);

        for _ in 0..cluster_attempts {
            let cx = 2 + (rng.next_u32() % ((w - 4).max(1) as u32)) as i32;
            let cy = 2 + (rng.next_u32() % ((h - 4).max(1) as u32)) as i32;
            let center = TileCoord::new(cx, cy);
            let Some(c_idx) = self.index(center) else {
                continue;
            };
            if self.blocked[c_idx] {
                continue;
            }
            let biome = self.tiles[c_idx];
            if biome.is_navigable() || biome == TileTypeId::ForestFloor {
                continue;
            }
            let near_spawn = self.spawn_candidates.iter().any(|sp| {
                let dx = center.x - sp.x;
                let dy = center.y - sp.y;
                dx * dx + dy * dy < 5 * 5
            });
            if near_spawn {
                continue;
            }

            let near_water = [(-1, 0), (1, 0), (0, -1), (0, 1)].iter().any(|&(ox, oy)| {
                self.tile_at(TileCoord::new(cx + ox, cy + oy))
                    .is_some_and(TileTypeId::is_navigable)
            });
            let elev = self.elevation.get(c_idx).copied().unwrap_or(0);
            let cluster_size: usize = match biome {
                TileTypeId::Grass => 1 + (rng.next_u32() % 3) as usize,
                TileTypeId::Sand | TileTypeId::Dirt => 1 + (rng.next_u32() % 2) as usize,
                _ => 1,
            };

            for step in 0..cluster_size {
                let tx = if step == 0 {
                    cx
                } else {
                    (cx + (rng.next_u32() % 5) as i32 - 2).clamp(1, w - 2)
                };
                let ty = if step == 0 {
                    cy
                } else {
                    (cy + (rng.next_u32() % 5) as i32 - 2).clamp(1, h - 2)
                };
                let tile = TileCoord::new(tx, ty);
                let Some(idx) = self.index(tile) else {
                    continue;
                };
                if occupied[idx] || self.blocked[idx] {
                    continue;
                }
                let tt = self.tiles[idx];
                if tt.is_navigable() || tt == TileTypeId::ForestFloor {
                    continue;
                }
                let tile_near_spawn = self.spawn_candidates.iter().any(|sp| {
                    let dx = tile.x - sp.x;
                    let dy = tile.y - sp.y;
                    dx * dx + dy * dy < 5 * 5
                });
                if tile_near_spawn {
                    continue;
                }

                let roll = rng.next_u32() % 100;
                let kind = if near_water && roll < 42 {
                    if roll < 6 {
                        DecorKind::TerrainRocks
                    } else {
                        DecorKind::RockShore(1 + (rng.next_u32() % 12) as u8)
                    }
                } else {
                    match tt {
                        TileTypeId::Grass => {
                            if elev >= 1 && roll < 22 {
                                DecorKind::RockGrass(1 + (rng.next_u32() % 8) as u8)
                            } else if roll < 76 {
                                DecorKind::GrassClump(1 + (rng.next_u32() % 10) as u8)
                            } else if roll < 90 {
                                DecorKind::Bush
                            } else {
                                DecorKind::RockGrass(1 + (rng.next_u32() % 8) as u8)
                            }
                        }
                        TileTypeId::Sand => {
                            if roll < 28 {
                                DecorKind::DesertClump(1 + (rng.next_u32() % 3) as u8)
                            } else if roll < 52 {
                                DecorKind::Cactus(1 + (rng.next_u32() % 4) as u8)
                            } else if roll < 70 {
                                DecorKind::Crack(1 + (rng.next_u32() % 5) as u8)
                            } else if roll < 86 {
                                DecorKind::RockDesert(1 + (rng.next_u32() % 4) as u8)
                            } else if roll < 96 {
                                if roll == 95 {
                                    DecorKind::TerrainBones
                                } else {
                                    DecorKind::Bones(1 + (rng.next_u32() % 3) as u8)
                                }
                            } else {
                                DecorKind::DeadTree
                            }
                        }
                        TileTypeId::Dirt => {
                            if roll < 38 {
                                DecorKind::Crack(1 + (rng.next_u32() % 5) as u8)
                            } else if roll < 68 {
                                DecorKind::RockMountain(1 + (rng.next_u32() % 3) as u8)
                            } else if roll < 86 {
                                DecorKind::DesertClump(1 + (rng.next_u32() % 3) as u8)
                            } else {
                                DecorKind::Bones(1 + (rng.next_u32() % 3) as u8)
                            }
                        }
                        _ => continue,
                    }
                };
                occupied[idx] = true;
                self.decorations.push(MapDecoration { tile, kind });
            }
        }
    }

    /// Picks up to `count` organic, fair, well-spaced walkable spawn positions using
    /// greedy Max-Min Best-Candidate sampling (far from map edges & deep water).
    pub(super) fn compute_organic_spawns(
        &mut self,
        count: usize,
        rng: &mut ChaCha8Rng,
    ) -> Vec<TileCoord> {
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
                        && !tt.is_navigable()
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
            for dy in -8..=8 {
                for dx in -8..=8 {
                    let d2 = dx * dx + dy * dy;
                    let tile = TileCoord::new(sx + dx, sy + dy);
                    if let Some(idx) = self.index(tile) {
                        if d2 <= 25 {
                            self.tiles[idx] = TileTypeId::Grass;
                        } else if d2 <= 49 && self.tiles[idx].is_water() {
                            self.tiles[idx] = TileTypeId::Sand;
                        } else if d2 <= 64 && self.tiles[idx] == TileTypeId::DeepWater {
                            self.tiles[idx] = TileTypeId::Water;
                        }
                    }
                }
            }
            chosen.push(anchor);
        }

        chosen
    }
}

/// Upgrades open-ocean `Water` tiles at least 2 tiles away from any land or shallows to
/// `TileTypeId::DeepWater` so random skirmish maps match original 1997 coastal/deep-water bands.
pub(super) fn paint_deep_water(tiles: &mut [TileTypeId], width: u16, height: u16) {
    let w = i32::from(width);
    let h = i32::from(height);
    let snap = tiles.to_vec();
    for y in 0..h {
        for x in 0..w {
            let idx = (y as usize) * usize::from(width) + (x as usize);
            if snap[idx] != TileTypeId::Water {
                continue;
            }
            let mut is_deep = true;
            'check: for dy in -2..=2 {
                for dx in -2..=2 {
                    let nx = (x + dx).clamp(0, w - 1);
                    let ny = (y + dy).clamp(0, h - 1);
                    if !snap[(ny as usize) * usize::from(width) + (nx as usize)].is_water() {
                        is_deep = false;
                        break 'check;
                    }
                }
            }
            if is_deep {
                tiles[idx] = TileTypeId::DeepWater;
            }
        }
    }
}

/// Cellular-automata polish removing noisy 1-tile water puddles and isolated 1-tile land specks.
pub(super) fn smooth_terrain(src: &[TileTypeId], width: u16, height: u16) -> Vec<TileTypeId> {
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
                if n.is_navigable() {
                    water_n += 1;
                }
            }
            if cur.is_water() && water_n == 0 {
                out[idx] = TileTypeId::Grass;
            } else if !cur.is_water() && water_n == 4 {
                out[idx] = TileTypeId::Water;
            }
        }
    }
    out
}

/// Ensures smooth AoE 1 hill slopes: water/shallows stay at 0, isolated 1-tile spikes are removed,
/// and no two adjacent tiles differ by more than 1 elevation level.
pub(super) fn smooth_elevation(
    src: &[u8],
    tiles: &[TileTypeId],
    width: u16,
    height: u16,
) -> Vec<u8> {
    let mut cur = src.to_vec();
    let w = i32::from(width);
    let h = i32::from(height);
    // Pass 1: zero out water/shallows and smooth 1-tile spikes
    for y in 0..h {
        for x in 0..w {
            let idx = (y as usize) * usize::from(width) + (x as usize);
            if tiles[idx].is_navigable() {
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
                if tiles[idx].is_navigable() {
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

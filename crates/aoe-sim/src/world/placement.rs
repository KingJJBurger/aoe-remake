use super::{
    Artifact, BTreeSet, Building, BuildingKind, EntityId, Fixed, FixedVec2, MapGeneratorStyle,
    PlayerId, ResourceKind, ResourceNode, RngCore, Ruin, SimWorld, SpriteId, StartingResources,
    TileCoord, TileTypeId, Unit, UnitAnimState, UnitKind, UnitOrder, UnitStance, VictoryCondition,
    VillagerRole, angle_to_offset, building_stats, civ_building_cost,
};

impl SimWorld {
    /// Scatters 3 Nomad villagers across guaranteed open, walkable, non-forest, resource-free tiles
    /// spread across different regions of the map (never trapped inside forests!).
    pub(crate) fn spawn_nomad_villagers(&mut self, owner: PlayerId) {
        let w = i32::from(self.map.width);
        let h = i32::from(self.map.height);
        let mut chosen: Vec<TileCoord> = Vec::with_capacity(3);
        let occupied_res: BTreeSet<TileCoord> = self.resources.values().map(|r| r.tile).collect();
        let existing_units: Vec<TileCoord> = self.units.values().map(|u| u.pos.to_tile()).collect();

        let is_open_nomad_spot = |world: &Self, t: TileCoord| -> bool {
            if !world.map.is_walkable(t) {
                return false;
            }
            if matches!(
                world.map.tile_at(t),
                Some(
                    TileTypeId::ForestFloor
                        | TileTypeId::Water
                        | TileTypeId::DeepWater
                        | TileTypeId::Shallows
                ) | None
            ) {
                return false;
            }
            if occupied_res.contains(&t) {
                return false;
            }
            // Require at least 5 clear walkable non-forest neighbor tiles in 3x3 so the villager is never boxed in!
            let mut open_neighbors = 0u8;
            for dy in -1..=1 {
                for dx in -1..=1 {
                    if dx == 0 && dy == 0 {
                        continue;
                    }
                    let nt = TileCoord::new(t.x + dx, t.y + dy);
                    if world.map.is_walkable(nt) && !occupied_res.contains(&nt) {
                        open_neighbors += 1;
                    }
                }
            }
            open_neighbors >= 5
        };

        for v_idx in 0..3 {
            let mut best: Option<TileCoord> = None;
            let mut best_score: i64 = -1;
            let min_self_dist = (w.min(h) / 5).clamp(12, 26);
            for _ in 0..90 {
                let rx = 6 + (self.rng.next_u32() % ((w - 12).max(1) as u32)) as i32;
                let ry = 6 + (self.rng.next_u32() % ((h - 12).max(1) as u32)) as i32;
                let cand = TileCoord::new(rx, ry);
                if !is_open_nomad_spot(self, cand) {
                    continue;
                }
                // Score candidates so own 3 villagers spread across the map (classic Nomad feel!)
                // while also avoiding spawning right on top of other players' villagers.
                let min_own_d2 = chosen
                    .iter()
                    .map(|c| i64::from(cand.x - c.x).pow(2) + i64::from(cand.y - c.y).pow(2))
                    .min()
                    .unwrap_or(i64::from(min_self_dist * min_self_dist));
                let min_other_d2 = existing_units
                    .iter()
                    .map(|c| i64::from(cand.x - c.x).pow(2) + i64::from(cand.y - c.y).pow(2))
                    .min()
                    .unwrap_or(10_000);
                if v_idx > 0 && min_own_d2 < i64::from(min_self_dist * min_self_dist) / 2 {
                    continue;
                }
                let score = min_own_d2.min(1_600) + min_other_d2.min(900);
                if score > best_score {
                    best_score = score;
                    best = Some(cand);
                }
            }
            let spot = best.unwrap_or_else(|| {
                let fallback = TileCoord::new(
                    (w / 4 + (v_idx * w / 4)).clamp(4, w - 5),
                    (h / 4 + ((v_idx * 2 + 1) * h / 6)).clamp(4, h - 5),
                );
                self.map.nearest_walkable(fallback, 24).unwrap_or(fallback)
            });
            chosen.push(spot);
            self.spawn_unit(owner, UnitKind::Villager, spot);
        }
    }

    pub(super) fn spawn_starting_base(&mut self, owner: PlayerId, center: TileCoord) {
        // Only ensure immediate TC footprint is dry so coastlines remain authentic!
        for dy in -3..=3 {
            for dx in -3..=3 {
                let t = TileCoord::new(center.x + dx, center.y + dy);
                if let Some(idx) = self.map.index(t)
                    && self.map.tiles[idx].is_water()
                {
                    self.map.tiles[idx] = TileTypeId::Grass;
                }
            }
        }
        self.map.flatten_terrace(center, 4);

        // Town Center (3x3) — skipped in Nomad start mode so players settle freely with 3 villagers!
        if self.starting_resources != StartingResources::Nomad {
            let tc_tile = TileCoord::new(center.x - 1, center.y - 1);
            self.spawn_building(owner, BuildingKind::TownCenter, tc_tile, true);
        }

        // 3 Starting Villagers placed organically around the Town Center
        let v_angles: [i32; 3] = [
            (self.rng.next_u32() % 360) as i32,
            ((self.rng.next_u32() % 60) + 120) as i32,
            ((self.rng.next_u32() % 60) + 240) as i32,
        ];
        let base_ang = v_angles[0];
        for (i, off) in [0, 120, 240].iter().enumerate() {
            let deg = (base_ang + off + ((self.rng.next_u32() % 36) as i32) - 18).rem_euclid(360);
            let (dx, dy) = angle_to_offset(deg, 3 + (i as i32 % 2));
            let t = self
                .map
                .clamp_tile(TileCoord::new(center.x + dx, center.y + dy));
            self.spawn_unit(owner, UnitKind::Villager, t);
        }

        // Shuffle 5 angular sectors so NO two matches or players share the same resource layout!
        let mut sectors = [0usize, 1, 2, 3, 4];
        for i in (1..5).rev() {
            let j = (self.rng.next_u32() as usize) % (i + 1);
            sectors.swap(i, j);
        }
        let rot = (self.rng.next_u32() % 360) as i32;
        let pick_sector_origin =
            |w: &mut Self, sector_idx: usize, r_min: i32, r_max: i32| -> Option<TileCoord> {
                let jitter = (w.rng.next_u32() % 44) as i32 - 22;
                let deg = (rot + (sector_idx as i32) * 72 + jitter).rem_euclid(360);
                let dist = r_min + (w.rng.next_u32() % ((r_max - r_min + 1).max(1) as u32)) as i32;
                let (dx, dy) = angle_to_offset(deg, dist);
                let raw = w
                    .map
                    .clamp_tile(TileCoord::new(center.x + dx, center.y + dy));
                w.map.nearest_walkable(raw, 8)
            };
        let clump_offsets: [(i32, i32); 9] = [
            (0, 0),
            (1, 0),
            (0, 1),
            (-1, 0),
            (0, -1),
            (1, 1),
            (-1, 1),
            (1, -1),
            (-1, -1),
        ];

        // Berry patch (5..6 bushes in irregular cluster)
        if let Some(org) = pick_sector_origin(self, sectors[0], 5, 8) {
            let n = 5 + (self.rng.next_u32() % 2) as usize;
            let mut placed = 0usize;
            for &(ox, oy) in &clump_offsets {
                if placed >= n {
                    break;
                }
                let t = TileCoord::new(org.x + ox, org.y + oy);
                if self
                    .spawn_resource(
                        ResourceKind::Food,
                        SpriteId::ResourceBerryBush,
                        t,
                        150,
                        false,
                        None,
                    )
                    .is_some()
                {
                    placed += 1;
                }
            }
        }

        // Hunting herd (3..4 Gazelles loosely spaced)
        if let Some(org) = pick_sector_origin(self, sectors[1], 6, 10) {
            let n = 3 + (self.rng.next_u32() % 2) as usize;
            for k in 0..n {
                let ox = (self.rng.next_u32() % 5) as i32 - 2;
                let oy = (self.rng.next_u32() % 5) as i32 - 2;
                let t = self
                    .map
                    .clamp_tile(TileCoord::new(org.x + ox + (k as i32 % 2), org.y + oy));
                self.spawn_resource(
                    ResourceKind::Food,
                    SpriteId::ResourceGazelle,
                    t,
                    150,
                    true,
                    None,
                );
            }
        }

        // Organic straggler trees (5..7 trees scattered in 2 small natural pockets, NOT a rigid wall!)
        for pocket in 0..2 {
            let dist_lo = if pocket == 0 { 5 } else { 7 };
            let dist_hi = if pocket == 0 { 7 } else { 10 };
            if let Some(org) = pick_sector_origin(self, sectors[2], dist_lo, dist_hi) {
                let n = 3 + (self.rng.next_u32() % 2) as usize;
                let mut placed = 0usize;
                for &(ox, oy) in &clump_offsets {
                    if placed >= n {
                        break;
                    }
                    let jx = (self.rng.next_u32() % 2) as i32;
                    let t = TileCoord::new(org.x + ox + jx, org.y + oy);
                    if self
                        .spawn_resource(
                            ResourceKind::Wood,
                            SpriteId::ResourceTree,
                            t,
                            75,
                            false,
                            None,
                        )
                        .is_some()
                    {
                        placed += 1;
                    }
                }
            }
        }

        // Gold vein (4..5 tiles in natural blob)
        if let Some(org) = pick_sector_origin(self, sectors[3], 7, 11) {
            let n = 4 + (self.rng.next_u32() % 2) as usize;
            let mut placed = 0usize;
            for &(ox, oy) in &clump_offsets {
                if placed >= n {
                    break;
                }
                let t = TileCoord::new(org.x + ox, org.y + oy);
                if self
                    .spawn_resource(
                        ResourceKind::Gold,
                        SpriteId::ResourceGoldMine,
                        t,
                        400,
                        false,
                        None,
                    )
                    .is_some()
                {
                    placed += 1;
                }
            }
        }

        // Stone quarry (3..4 tiles in natural blob)
        if let Some(org) = pick_sector_origin(self, sectors[4], 7, 12) {
            let n = 3 + (self.rng.next_u32() % 2) as usize;
            let mut placed = 0usize;
            for &(ox, oy) in &clump_offsets {
                if placed >= n {
                    break;
                }
                let t = TileCoord::new(org.x + ox, org.y + oy);
                if self
                    .spawn_resource(
                        ResourceKind::Stone,
                        SpriteId::ResourceStoneMine,
                        t,
                        250,
                        false,
                        None,
                    )
                    .is_some()
                {
                    placed += 1;
                }
            }
        }
    }

    /// Scatters organic Perlin-driven woodlines, natural Gold/Stone veins, wild Berry patches,
    /// roaming Gazelle herds & Elephant packs, coastal/deep Fish shoals, and a contestable
    /// Ancient Artifact near the map center — 100% seeded via `self.rng`!
    pub(super) fn spawn_wild_resources_and_objectives(&mut self) {
        let w = i32::from(self.map.width);
        let h = i32::from(self.map.height);

        // Collect all Town Center positions to protect starting base clearings from dense forests
        let tc_centers: Vec<TileCoord> = self
            .buildings
            .values()
            .filter(|b| b.kind == BuildingKind::TownCenter)
            .map(|b| b.center().to_tile())
            .collect();

        let near_any_base = |t: TileCoord, min_r: i32| -> bool {
            let r2 = min_r * min_r;
            tc_centers.iter().any(|tc| {
                let dx = t.x - tc.x;
                let dy = t.y - tc.y;
                dx * dx + dy * dy <= r2
            })
        };

        // A broad dry biome may otherwise leave several starting areas
        // without a woodline. Anchor small stands at local humidity peaks.
        if self.map_generator == MapGeneratorStyle::ModernNoise {
            for y in (4..h - 4).step_by(32) {
                for x in (4..w - 4).step_by(32) {
                    let center = (y..(y + 32).min(h - 4))
                        .flat_map(|ty| {
                            (x..(x + 32).min(w - 4)).map(move |tx| TileCoord::new(tx, ty))
                        })
                        .filter(|&t| {
                            self.map.is_walkable(t)
                                && !near_any_base(t, 12)
                                && self.map.tile_at(t) != Some(TileTypeId::Shallows)
                        })
                        .max_by_key(|&t| self.map.forest_at(t));
                    let Some(c) = center else { continue };
                    if self.map.forest_at(c) >= 215 {
                        continue;
                    }
                    for dy in -3..=3 {
                        for dx in -3..=3 {
                            let t = TileCoord::new(c.x + dx, c.y + dy);
                            if let Some(i) = self.map.index(t) {
                                let density = (244 - 6 * (dx * dx + dy * dy)) as u8;
                                self.map.forest_density[i] =
                                    self.map.forest_density[i].max(density);
                            }
                        }
                    }
                }
            }
        }

        // Rank the whole map before applying the budget. A row-major cutoff
        // used to erase entire southern forests once the north filled the cap.
        let mut candidates = Vec::new();
        for y in 3..h - 3 {
            for x in 3..w - 3 {
                let t = TileCoord::new(x, y);
                let density = self.map.forest_at(t);
                if density < 168
                    || near_any_base(t, 9)
                    || !self.map.is_walkable(t)
                    || self.map.tile_at(t) == Some(TileTypeId::Shallows)
                {
                    continue;
                }
                let rank = u32::from(density) + self.rng.next_u32() % 36;
                if rank >= 190 {
                    candidates.push((rank, t));
                }
            }
        }
        candidates.sort_by_key(|&(rank, _)| std::cmp::Reverse(rank));
        let budget = (w * h / 9) as usize;
        for (_, tile) in candidates.into_iter().take(budget) {
            self.spawn_resource(
                ResourceKind::Wood,
                SpriteId::ResourceTree,
                tile,
                75,
                false,
                None,
            );
        }

        // 2. Seeded Organic Resource Clusters (Gold veins, Stone quarries, Wild Berries, Gazelle herds, Elephants)
        let area_scale = ((w * h) / (72 * 72)).clamp(1, 10) as usize;
        let gold_clusters = 4 + area_scale * 2;
        let stone_clusters = 3 + area_scale * 2;
        let berry_clusters = 2 + area_scale;
        let gazelle_herds = 3 + area_scale * 2;
        let elephant_packs = 2 + area_scale;

        let pick_open_land = |world: &mut Self, min_base_r: i32| -> Option<TileCoord> {
            for _ in 0..40 {
                let rx = 5 + (world.rng.next_u32() % ((w - 10).max(1) as u32)) as i32;
                let ry = 5 + (world.rng.next_u32() % ((h - 10).max(1) as u32)) as i32;
                let cand = TileCoord::new(rx, ry);
                if world.map.is_walkable(cand)
                    && world.map.tile_at(cand) != Some(TileTypeId::Shallows)
                    && !near_any_base(cand, min_base_r)
                {
                    return Some(cand);
                }
            }
            None
        };

        let cluster_offsets: [(i32, i32); 7] =
            [(0, 0), (1, 0), (0, 1), (-1, 0), (0, -1), (1, 1), (-1, 1)];

        // Gold Mine Veins (3..6 tiles clustered)
        for _ in 0..gold_clusters {
            if let Some(origin) = pick_open_land(self, 11) {
                let count = 3 + (self.rng.next_u32() % 4) as usize;
                for &(ox, oy) in cluster_offsets.iter().take(count) {
                    let t = TileCoord::new(origin.x + ox, origin.y + oy);
                    self.spawn_resource(
                        ResourceKind::Gold,
                        SpriteId::ResourceGoldMine,
                        t,
                        500,
                        false,
                        None,
                    );
                }
            }
        }

        // Stone Quarry Clusters (3..5 tiles clustered)
        for _ in 0..stone_clusters {
            if let Some(origin) = pick_open_land(self, 11) {
                let count = 3 + (self.rng.next_u32() % 3) as usize;
                for &(ox, oy) in cluster_offsets.iter().take(count) {
                    let t = TileCoord::new(origin.x + ox, origin.y + oy);
                    self.spawn_resource(
                        ResourceKind::Stone,
                        SpriteId::ResourceStoneMine,
                        t,
                        350,
                        false,
                        None,
                    );
                }
            }
        }

        // Wild Berry Bush Patches (4..6 bushes)
        for _ in 0..berry_clusters {
            if let Some(origin) = pick_open_land(self, 12) {
                let count = 4 + (self.rng.next_u32() % 3) as usize;
                for &(ox, oy) in cluster_offsets.iter().take(count) {
                    let t = TileCoord::new(origin.x + ox, origin.y + oy);
                    self.spawn_resource(
                        ResourceKind::Food,
                        SpriteId::ResourceBerryBush,
                        t,
                        150,
                        false,
                        None,
                    );
                }
            }
        }

        // Roaming Gazelle Herds (3..5 together)
        for _ in 0..gazelle_herds {
            if let Some(origin) = pick_open_land(self, 10) {
                let count = 3 + (self.rng.next_u32() % 3) as usize;
                for &(ox, oy) in cluster_offsets.iter().take(count) {
                    let t = TileCoord::new(origin.x + ox * 2, origin.y + oy * 2);
                    self.spawn_resource(
                        ResourceKind::Food,
                        SpriteId::ResourceGazelle,
                        t,
                        150,
                        true,
                        None,
                    );
                }
            }
        }

        // Wild Elephant Packs (2..3 together)
        for _ in 0..elephant_packs {
            if let Some(origin) = pick_open_land(self, 13) {
                let count = 2 + (self.rng.next_u32() % 2) as usize;
                for &(ox, oy) in cluster_offsets.iter().take(count) {
                    let t = TileCoord::new(origin.x + ox * 2, origin.y + oy * 2);
                    self.spawn_resource(
                        ResourceKind::Food,
                        SpriteId::ResourceElephant,
                        t,
                        300,
                        true,
                        None,
                    );
                }
            }
        }

        // 3. Coastal Shore Fish & Deep-Water Whales (seeded randomly along actual water!)
        let max_fish = (16 + area_scale * 6).min(48);
        let mut fish_count = 0usize;
        let mut whale_count = 0usize;
        let max_whales = (3 + area_scale).min(10);
        for _ in 0..(max_fish * 18) {
            if fish_count >= max_fish {
                break;
            }
            let fx = 3 + (self.rng.next_u32() % ((w - 6).max(1) as u32)) as i32;
            let fy = 3 + (self.rng.next_u32() % ((h - 6).max(1) as u32)) as i32;
            let t = TileCoord::new(fx, fy);
            if self.map.tile_at(t).is_some_and(TileTypeId::is_water)
                && !self.resources.values().any(|r| r.tile == t)
            {
                let is_deep_water = self.map.tile_at(t) == Some(TileTypeId::DeepWater)
                    || (-1..=1).all(|dy| {
                        (-1..=1).all(|dx| {
                            self.map
                                .tile_at(TileCoord::new(fx + dx, fy + dy))
                                .is_some_and(TileTypeId::is_water)
                        })
                    });
                let spawn_whale = is_deep_water
                    && whale_count < max_whales
                    && self.rng.next_u32().is_multiple_of(4);
                let id = self.alloc_id();
                self.resources.insert(
                    id,
                    ResourceNode {
                        id,
                        kind: ResourceKind::Food,
                        sprite: if spawn_whale {
                            SpriteId::ResourceWhale
                        } else {
                            SpriteId::ResourceFish
                        },
                        tile: t,
                        pos: FixedVec2::tile_center(t),
                        remaining: if spawn_whale { 350 } else { 250 },
                        is_huntable: false,
                        owner: None,
                        hp: 0,
                        max_hp: 0,
                        alive: false,
                        facing_dir: 1,
                        anim_state: 0,
                        flee_target: None,
                        aggro_unit_id: None,
                        action_timer: 0,
                        decay_milli_accum: 0,
                    },
                );
                if spawn_whale {
                    whale_count += 1;
                }
                fish_count += 1;
            }
        }

        // 3b. Wild Predators: Lions (inland, 20 HP, 100 meat per EMPIRES.DAT) & Crocodiles (coastal, 25 HP, 100 meat)
        let lion_count = (3 + area_scale * 2).min(12);
        for _ in 0..lion_count {
            if let Some(spot) = pick_open_land(self, 16) {
                self.spawn_resource(
                    ResourceKind::Food,
                    SpriteId::ResourceLion,
                    spot,
                    100,
                    true,
                    None,
                );
            }
        }
        let croc_goal = (2 + area_scale).min(8);
        let mut crocs_placed = 0usize;
        for _ in 0..(croc_goal * 40) {
            if crocs_placed >= croc_goal {
                break;
            }
            let cx = 6 + (self.rng.next_u32() % ((w - 12).max(1) as u32)) as i32;
            let cy = 6 + (self.rng.next_u32() % ((h - 12).max(1) as u32)) as i32;
            let spot = TileCoord::new(cx, cy);
            if !self.map.is_walkable(spot) {
                continue;
            }
            let near_water = (-3..=3).any(|dy| {
                (-3..=3).any(|dx| {
                    self.map
                        .tile_at(TileCoord::new(cx + dx, cy + dy))
                        .is_some_and(TileTypeId::is_navigable)
                })
            });
            let far_tc = tc_centers.iter().all(|tc| {
                let dx = spot.x - tc.x;
                let dy = spot.y - tc.y;
                dx * dx + dy * dy >= 15 * 15
            });
            if near_water && far_tc {
                self.spawn_resource(
                    ResourceKind::Food,
                    SpriteId::ResourceCrocodile,
                    spot,
                    100,
                    true,
                    None,
                );
                crocs_placed += 1;
            }
        }

        // 4. Spawn 5 Ancient Artifacts distributed across the map (Standard victory: must hold ALL 5!)
        if self.victory == VictoryCondition::Standard {
            let mut placed_tiles: Vec<TileCoord> = Vec::new();
            let target_artifacts = 5usize;
            for _ in 0..160 {
                if placed_tiles.len() >= target_artifacts {
                    break;
                }
                let ax = 8 + (self.rng.next_u32() % ((w - 16).max(1) as u32)) as i32;
                let ay = 8 + (self.rng.next_u32() % ((h - 16).max(1) as u32)) as i32;
                let cand = TileCoord::new(ax, ay);
                if !self.map.is_walkable(cand) {
                    continue;
                }
                let far_from_tc = tc_centers.iter().all(|tc| {
                    let dx = cand.x - tc.x;
                    let dy = cand.y - tc.y;
                    dx * dx + dy * dy >= 14 * 14
                });
                let far_from_art = placed_tiles.iter().all(|at| {
                    let dx = cand.x - at.x;
                    let dy = cand.y - at.y;
                    dx * dx + dy * dy >= 12 * 12
                });
                if far_from_tc && far_from_art {
                    placed_tiles.push(cand);
                }
            }
            if placed_tiles.is_empty()
                && let Some(center_spot) =
                    self.map.nearest_walkable(TileCoord::new(w / 2, h / 2), 32)
            {
                placed_tiles.push(center_spot);
            }
            for tile in placed_tiles {
                let aid = self.alloc_id();
                self.artifacts.insert(
                    aid,
                    Artifact {
                        id: aid,
                        tile,
                        pos: FixedVec2::tile_center(tile),
                        owner: None,
                        controller_team: None,
                        hold_ticks: 0,
                        path: Vec::new(),
                        target_tile: None,
                        board_transport_id: None,
                        aboard_transport_id: None,
                        facing_dir: 1,
                        moving: false,
                    },
                );
            }

            // 4b. Spawn 3 Ancient Ruins (AoE 1 Ruins 2000-year Victory!)
            let mut ruin_tiles: Vec<TileCoord> = Vec::new();
            for _ in 0..120 {
                if ruin_tiles.len() >= 3 {
                    break;
                }
                let rx = 8 + (self.rng.next_u32() % ((w - 16).max(1) as u32)) as i32;
                let ry = 8 + (self.rng.next_u32() % ((h - 16).max(1) as u32)) as i32;
                let cand = TileCoord::new(rx, ry);
                if !self.map.is_walkable(cand) {
                    continue;
                }
                let far_tc = tc_centers.iter().all(|tc| {
                    let dx = cand.x - tc.x;
                    let dy = cand.y - tc.y;
                    dx * dx + dy * dy >= 14 * 14
                });
                let far_ruin = ruin_tiles.iter().all(|rt| {
                    let dx = cand.x - rt.x;
                    let dy = cand.y - rt.y;
                    dx * dx + dy * dy >= 12 * 12
                });
                if far_tc && far_ruin {
                    ruin_tiles.push(cand);
                }
            }
            for tile in ruin_tiles {
                let rid = self.alloc_id();
                self.ruins.insert(
                    rid,
                    Ruin {
                        id: rid,
                        tile,
                        owner: None,
                        controller_team: None,
                        hold_ticks: 0,
                    },
                );
            }
        }
    }

    /// Picks a clean open-water tile strictly outside a Dock's footprint so trained ships always
    /// launch visibly floating in water rather than overlapping the beach or dock structure.
    pub(super) fn find_dock_ship_spawn(&self, dock_tile: TileCoord, footprint: u8) -> TileCoord {
        let fp = i32::from(footprint);
        let cx = dock_tile.x + fp / 2;
        let cy = dock_tile.y + fp / 2;
        let is_occupied =
            |t: TileCoord| -> bool { self.units.values().any(|u| u.pos.to_tile() == t) };
        let mut fallback_water: Option<TileCoord> = None;
        let mut fallback_shallows: Option<TileCoord> = None;
        for r in 1_i32..=6 {
            for dy in -r..(fp + r) {
                for dx in -r..(fp + r) {
                    let inside = dx >= 0 && dx < fp && dy >= 0 && dy < fp;
                    if inside {
                        continue;
                    }
                    let t = TileCoord::new(dock_tile.x + dx, dock_tile.y + dy);
                    if !self.map.is_navigable(t) {
                        continue;
                    }
                    let tt = self.map.tile_at(t);
                    if tt.is_some_and(TileTypeId::is_water) {
                        if !is_occupied(t) {
                            return t;
                        }
                        if fallback_water.is_none() {
                            fallback_water = Some(t);
                        }
                    } else if tt == Some(TileTypeId::Shallows) && fallback_shallows.is_none() {
                        fallback_shallows = Some(t);
                    }
                }
            }
            if let Some(w) = fallback_water {
                return w;
            }
        }
        fallback_shallows
            .or_else(|| {
                self.map
                    .nearest_traversable(TileCoord::new(cx, cy), 8, true)
            })
            .unwrap_or(TileCoord::new(cx, cy))
    }

    pub(crate) fn spawn_unit(
        &mut self,
        owner: PlayerId,
        kind: UnitKind,
        tile: TileCoord,
    ) -> EntityId {
        let id = self.alloc_id();
        let max_hp = self.effective_unit_max_hp(owner, kind);
        let spawn_tile = self
            .map
            .nearest_traversable(tile, 8, kind.is_naval())
            .unwrap_or(tile);
        let pos = FixedVec2::tile_center(spawn_tile);
        self.units.insert(
            id,
            Unit {
                id,
                owner,
                kind,
                pos,
                hp: max_hp,
                max_hp,
                order: UnitOrder::Idle,
                stance: UnitStance::Aggressive,
                guard_pos: pos,
                path: Vec::new(),
                carry_kind: None,
                carry_amount: 0,
                action_timer: 0,
                gather_remainder: 0,
                attack_windup_ticks: 0,
                attack_windup_total_ticks: 0,
                facing_left: false,
                facing_dir: 1,
                anim_state: UnitAnimState::Idle,
                villager_role: VillagerRole::Default,
                queued_orders: Vec::new(),
                passengers: Vec::new(),
                medusa_stage: 0,
                faith: 1_000,
                trade_resource: ResourceKind::Wood,
            },
        );
        id
    }

    pub(crate) fn spawn_building(
        &mut self,
        owner: PlayerId,
        kind: BuildingKind,
        tile: TileCoord,
        complete: bool,
    ) -> EntityId {
        let id = self.alloc_id();
        let stats = building_stats(kind);
        self.map.clear_decorations_in_rect(tile, stats.footprint);
        if !stats.walkable {
            let fp = i32::from(stats.footprint);
            for dy in 0..fp {
                for dx in 0..fp {
                    self.map
                        .set_blocked(TileCoord::new(tile.x + dx, tile.y + dy), true);
                }
            }
            // Clear any decorative tree stumps under the newly placed building footprint
            let stump_ids: Vec<EntityId> = self
                .resources
                .values()
                .filter(|r| {
                    r.sprite == SpriteId::ResourceTreeStump
                        && r.tile.x >= tile.x
                        && r.tile.x < tile.x + fp
                        && r.tile.y >= tile.y
                        && r.tile.y < tile.y + fp
                })
                .map(|r| r.id)
                .collect();
            for sid in stump_ids {
                self.resources.remove(&sid);
            }
            // Eject any land units standing inside the newly placed building footprint
            // so villagers can never become permanently trapped inside foundations.
            let trapped_ids: Vec<EntityId> = self
                .units
                .values()
                .filter(|u| {
                    if u.kind.is_naval() {
                        return false;
                    }
                    let ut = u.pos.to_tile();
                    ut.x >= tile.x && ut.x < tile.x + fp && ut.y >= tile.y && ut.y < tile.y + fp
                })
                .map(|u| u.id)
                .collect();
            for uid in trapped_ids {
                if let Some(ut) = self.units.get(&uid).map(|u| u.pos.to_tile())
                    && let Some(free) = self.map.nearest_traversable(ut, 6, false)
                    && let Some(u_mut) = self.units.get_mut(&uid)
                {
                    u_mut.pos = FixedVec2::tile_center(free);
                    u_mut.path.clear();
                }
            }
        }
        let max_hp = self.effective_building_max_hp(owner, kind);
        self.buildings.insert(
            id,
            Building {
                id,
                owner,
                kind,
                tile,
                footprint: stats.footprint,
                hp: if complete { max_hp } else { 15 },
                max_hp,
                build_progress: if complete { stats.build_ticks } else { 0 },
                build_required: stats.build_ticks,
                research: None,
                train_queue: Vec::new(),
                attack_timer: 0,
                rally_point: None,
            },
        );
        id
    }

    pub(crate) fn spawn_resource(
        &mut self,
        kind: ResourceKind,
        sprite: SpriteId,
        tile: TileCoord,
        amount: u32,
        is_huntable: bool,
        owner: Option<PlayerId>,
    ) -> Option<EntityId> {
        let is_farm = sprite == SpriteId::ResourceFarmPlot;
        let aquatic = matches!(sprite, SpriteId::ResourceFish | SpriteId::ResourceWhale);
        if aquatic && !self.map.is_navigable(tile) {
            return None;
        }
        if !aquatic && !is_farm && !self.map.is_walkable(tile) {
            return None;
        }
        let id = self.alloc_id();
        if !aquatic && !is_farm && !is_huntable {
            self.map.set_blocked(tile, true);
            self.map.clear_decorations_in_rect(tile, 1);
        }
        let (max_hp, alive) = if is_huntable {
            match sprite {
                SpriteId::ResourceElephant => (45, true),
                SpriteId::ResourceLion => (20, true),
                SpriteId::ResourceCrocodile => (25, true),
                _ => (8, true),
            }
        } else {
            (0, false)
        };
        let initial_dir = if is_huntable {
            (self.rng.next_u32() % 8) as u8
        } else {
            1
        };
        self.resources.insert(
            id,
            ResourceNode {
                id,
                kind,
                sprite,
                tile,
                pos: FixedVec2::tile_center(tile),
                remaining: amount,
                is_huntable,
                owner,
                hp: max_hp,
                max_hp,
                alive,
                facing_dir: initial_dir,
                anim_state: 0,
                flee_target: None,
                aggro_unit_id: None,
                action_timer: 0,
                decay_milli_accum: 0,
            },
        );
        Some(id)
    }

    /// Checks whether a square `footprint x footprint` land building can be placed at `tile`.
    #[must_use]
    pub fn can_place_building_footprint(&self, tile: TileCoord, footprint: u8) -> bool {
        if !self.map.is_flat_footprint(tile, footprint) {
            return false;
        }
        for dy in 0..i32::from(footprint) {
            for dx in 0..i32::from(footprint) {
                let t = TileCoord::new(tile.x + dx, tile.y + dy);
                if !self.map.is_walkable(t) {
                    return false;
                }
                if self.buildings.values().any(|b| {
                    t.x >= b.tile.x
                        && t.x < b.tile.x + i32::from(b.footprint)
                        && t.y >= b.tile.y
                        && t.y < b.tile.y + i32::from(b.footprint)
                }) {
                    return false;
                }
            }
        }
        true
    }

    /// Returns true if every tile in `[tile.x..tile.x+fp, tile.y..tile.y+fp]` has been
    /// explored (fog >= 1) by `player_id`'s team — prevents placing buildings in black shroud.
    #[must_use]
    pub fn footprint_explored_by_player(
        &self,
        player_id: PlayerId,
        tile: TileCoord,
        footprint: u8,
    ) -> bool {
        let Some(team) = self.players.get(&player_id).map(|p| p.team) else {
            return false;
        };
        let fp = i32::from(footprint.max(1));
        for dy in 0..fp {
            for dx in 0..fp {
                let t = TileCoord::new(tile.x + dx, tile.y + dy);
                if self.fog.visibility_at(team, t) == 0 {
                    return false;
                }
            }
        }
        true
    }

    /// Returns true if any living unit, wild animal (or unbutchered carcass), or unembarked
    /// artifact currently occupies the planned building footprint (temporarily blocking placement).
    #[must_use]
    pub fn has_actor_in_footprint(&self, tile: TileCoord, footprint: u8) -> bool {
        let fp = i64::from(footprint.max(1));
        let min_x = i64::from(tile.x) * 1_000 - 200;
        let max_x = (i64::from(tile.x) + fp) * 1_000 + 200;
        let min_y = i64::from(tile.y) * 1_000 - 200;
        let max_y = (i64::from(tile.y) + fp) * 1_000 + 200;
        let overlaps = |p: FixedVec2| -> bool {
            let x = p.x.raw();
            let y = p.y.raw();
            x >= min_x && x <= max_x && y >= min_y && y <= max_y
        };
        if self.units.values().any(|u| overlaps(u.pos)) {
            return true;
        }
        if self
            .resources
            .values()
            .any(|r| r.is_huntable && (r.alive || r.remaining > 0) && overlaps(r.pos))
        {
            return true;
        }
        if self
            .artifacts
            .values()
            .any(|a| a.aboard_transport_id.is_none() && overlaps(a.pos))
        {
            return true;
        }
        false
    }

    /// Checks whether `kind` (including coastal `Dock`!) can be placed at `tile` by `player_id`.
    #[must_use]
    pub fn can_place_building(
        &self,
        player_id: PlayerId,
        kind: BuildingKind,
        tile: TileCoord,
    ) -> bool {
        let stats = building_stats(kind);
        let footprint_ok = if stats.coastal {
            self.map.can_place_dock(tile, stats.footprint)
                && !self.buildings.values().any(|b| {
                    tile.x < b.tile.x + i32::from(b.footprint)
                        && tile.x + i32::from(stats.footprint) > b.tile.x
                        && tile.y < b.tile.y + i32::from(b.footprint)
                        && tile.y + i32::from(stats.footprint) > b.tile.y
                })
        } else {
            self.can_place_building_footprint(tile, stats.footprint)
        };
        if !footprint_ok
            || !self.footprint_explored_by_player(player_id, tile, stats.footprint)
            || self.has_actor_in_footprint(tile, stats.footprint)
        {
            return false;
        }
        self.missing_build_requirement(player_id, kind).is_none()
            && self.players.get(&player_id).is_some_and(|p| {
                !p.defeated
                    && p.age >= stats.required_age
                    && p.can_afford(civ_building_cost(p.civ, kind))
            })
    }

    pub(super) fn unblock_building(&mut self, b: &Building) {
        let stats = building_stats(b.kind);
        if !stats.walkable {
            for dy in 0..i32::from(b.footprint) {
                for dx in 0..i32::from(b.footprint) {
                    self.map
                        .set_blocked(TileCoord::new(b.tile.x + dx, b.tile.y + dy), false);
                }
            }
        }
    }

    /// Picks the closest reachable navigable perimeter tile adjacent to a Dock (`building_id`)
    /// relative to `from_tile` so fishing boats and trade boats dock alongside the pier without
    /// sailing through the Dock's blocked footprint.
    pub(super) fn dock_water_target_from(
        &self,
        building_id: EntityId,
        from_tile: TileCoord,
    ) -> Option<TileCoord> {
        let b = self.buildings.get(&building_id)?;
        let fp = i32::from(b.footprint.max(1));
        let reach = Fixed::from_milli(1_450);
        let mut cands: Vec<(i32, i32, TileCoord)> = Vec::new();
        for dy in -1..=fp {
            for dx in -1..=fp {
                if dx >= 0 && dx < fp && dy >= 0 && dy < fp {
                    continue;
                }
                let t = TileCoord::new(b.tile.x + dx, b.tile.y + dy);
                if self.map.is_navigable(t) {
                    let is_diag = i32::from((dx < 0 || dx >= fp) && (dy < 0 || dy >= fp));
                    let d2 = (t.x - from_tile.x).pow(2) + (t.y - from_tile.y).pow(2);
                    cands.push((d2 + is_diag * 2, is_diag, t));
                }
            }
        }
        cands.sort_by_key(|&(score, diag, t)| (score, diag, t.y, t.x));
        for &(_, _, cand) in cands.iter().take(8) {
            if cand == from_tile {
                return Some(cand);
            }
            let p = self.map.find_path_mode(from_tile, cand, true);
            if let Some(&end_t) = p.last()
                && Self::building_edge_distance(FixedVec2::tile_center(end_t), b.tile, b.footprint)
                    <= reach
            {
                return Some(cand);
            }
        }
        cands.first().map(|&(_, _, t)| t)
    }

    /// Euclidean distance from `pos` to the nearest point on a building's `[tile, tile+fp]` AABB.
    pub(crate) fn building_edge_distance(pos: FixedVec2, tile: TileCoord, footprint: u8) -> Fixed {
        let fp = i64::from(footprint.max(1));
        let min_x = i64::from(tile.x) * 1_000;
        let max_x = (i64::from(tile.x) + fp) * 1_000;
        let min_y = i64::from(tile.y) * 1_000;
        let max_y = (i64::from(tile.y) + fp) * 1_000;
        let clamped = FixedVec2 {
            x: Fixed::from_milli(pos.x.raw().clamp(min_x, max_x)),
            y: Fixed::from_milli(pos.y.raw().clamp(min_y, max_y)),
        };
        pos.distance(clamped)
    }

    /// Picks the closest reachable walkable perimeter tile adjacent to `building_id` relative to
    /// `from_tile` so builders walk directly up to the construction edge instead of stopping far away.
    pub(super) fn building_walk_target_from(
        &self,
        building_id: EntityId,
        from_tile: TileCoord,
    ) -> Option<TileCoord> {
        let b = self.buildings.get(&building_id)?;
        let fp = i32::from(b.footprint.max(1));
        let walkable_interior = building_stats(b.kind).walkable;
        let reach = if building_stats(b.kind).coastal {
            Fixed::from_milli(1_350)
        } else {
            Fixed::from_milli(1_050)
        };
        let mut cands: Vec<(i32, i32, TileCoord)> = Vec::new();
        for dy in -1..=fp {
            for dx in -1..=fp {
                if !walkable_interior && dx >= 0 && dx < fp && dy >= 0 && dy < fp {
                    continue;
                }
                let t = TileCoord::new(b.tile.x + dx, b.tile.y + dy);
                if self.map.is_walkable(t) {
                    let is_diag = i32::from((dx < 0 || dx >= fp) && (dy < 0 || dy >= fp));
                    let d2 = (t.x - from_tile.x).pow(2) + (t.y - from_tile.y).pow(2);
                    cands.push((d2 + is_diag * 2, is_diag, t));
                }
            }
        }
        cands.sort_by_key(|&(score, diag, t)| (score, diag, t.y, t.x));
        for &(_, _, cand) in cands.iter().take(8) {
            if cand == from_tile {
                return Some(cand);
            }
            let p = self.map.find_path(from_tile, cand);
            if let Some(&end_t) = p.last()
                && Self::building_edge_distance(FixedVec2::tile_center(end_t), b.tile, b.footprint)
                    <= reach
            {
                return Some(cand);
            }
        }
        cands
            .first()
            .map(|&(_, _, t)| t)
            .or_else(|| self.building_walk_target(building_id))
    }

    pub(super) fn building_walk_target(&self, building_id: EntityId) -> Option<TileCoord> {
        let b = self.buildings.get(&building_id)?;
        if building_stats(b.kind).coastal {
            let fp = i32::from(b.footprint);
            let mut best: Option<(i32, TileCoord)> = None;
            for dy in -1..=fp {
                for dx in -1..=fp {
                    let t = TileCoord::new(b.tile.x + dx, b.tile.y + dy);
                    if self.map.is_walkable(t) {
                        let d2 = (dx - fp / 2).pow(2) + (dy - fp / 2).pow(2);
                        if best.is_none_or(|(bd, _)| d2 < bd) {
                            best = Some((d2, t));
                        }
                    }
                }
            }
            best.map(|(_, t)| t).or_else(|| Some(b.center().to_tile()))
        } else {
            Some(b.center().to_tile())
        }
    }
}

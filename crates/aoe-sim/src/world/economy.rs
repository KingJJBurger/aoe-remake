use super::{
    AiDifficulty, BASE_GATHER_TICKS, Building, BuildingKind, CivilizationId, Corpse, EntityId,
    Fixed, FixedVec2, PlayerId, PlayerState, ProjectileKind, ResourceKind, RngCore, SimWorld,
    SoundId, SpriteId, TechId, TickEvents, TileCoord, Unit, UnitAnimState, UnitKind, UnitOrder,
    VillagerRole, accepts_dropoff, civ_building_cost, unit_accuracy_pct, unit_stats,
    unit_upgrade_bonuses,
};

impl SimWorld {
    pub(super) fn effective_transport_capacity(&self, owner: PlayerId, kind: UnitKind) -> usize {
        let base = unit_stats(kind).transport_capacity;
        let bonus = self
            .players
            .get(&owner)
            .map_or(0, |p| unit_upgrade_bonuses(kind, &p.techs).transport_bonus);
        usize::from(base.saturating_add(bonus))
    }

    pub(super) fn effective_carry_capacity(
        &self,
        owner: PlayerId,
        kind: UnitKind,
        resource: ResourceKind,
    ) -> u16 {
        let base = unit_stats(kind).carry_capacity;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let mut cap = base.saturating_add(unit_upgrade_bonuses(kind, &p.techs).carry_bonus);
        if kind == UnitKind::Villager {
            cap += match resource {
                ResourceKind::Wood => {
                    2 * [
                        TechId::Woodworking,
                        TechId::Artisanship,
                        TechId::Craftsmanship,
                    ]
                    .iter()
                    .filter(|&&id| p.has_tech(id))
                    .count() as u16
                }
                ResourceKind::Gold => {
                    3 * u16::from(p.has_tech(TechId::GoldMining))
                        + 2 * u16::from(p.civ == CivilizationId::Egyptian)
                }
                ResourceKind::Stone => {
                    3 * (u16::from(p.has_tech(TechId::StoneMining))
                        + u16::from(p.has_tech(TechId::Siegecraft))
                        + u16::from(p.civ == CivilizationId::Babylonian))
                }
                ResourceKind::Food => 3 * u16::from(p.civ == CivilizationId::Persian),
            };
            if p.has_tech(TechId::Jihad) {
                cap = cap.saturating_sub(8).max(1);
            }
        }
        cap
    }

    pub(super) const fn villager_role_for_resource(
        sprite: SpriteId,
        is_huntable: bool,
        alive: bool,
    ) -> VillagerRole {
        if is_huntable {
            if alive {
                VillagerRole::Hunter
            } else {
                VillagerRole::Butcher
            }
        } else {
            match sprite {
                SpriteId::ResourceTree => VillagerRole::Lumberjack,
                SpriteId::ResourceGoldMine | SpriteId::ResourceStoneMine => VillagerRole::Miner,
                SpriteId::ResourceFarmPlot => VillagerRole::Farmer,
                SpriteId::ResourceBerryBush => VillagerRole::Forager,
                _ => VillagerRole::Default,
            }
        }
    }

    pub(crate) fn nearest_dropoff(
        &self,
        owner: PlayerId,
        kind: ResourceKind,
        resource_sprite: Option<SpriteId>,
        from: FixedVec2,
        naval: bool,
    ) -> Option<EntityId> {
        self.buildings
            .values()
            .filter(|b| {
                if b.owner != owner || !b.is_complete() || !accepts_dropoff(b.kind, kind) {
                    return false;
                }
                if naval {
                    return b.kind == BuildingKind::Dock;
                }
                if b.kind == BuildingKind::Dock {
                    return false;
                }
                // Authentic 1997 AoE 1 Granary vs Storage Pit rule:
                // - Granary accepts ONLY Berries & Farms
                // - Storage Pit accepts Wood, Gold, Stone, Hunt & Fish (NOT Berries/Farms)
                // - Town Center accepts everything!
                if let Some(sp) = resource_sprite {
                    let is_berry_or_farm =
                        matches!(sp, SpriteId::ResourceBerryBush | SpriteId::ResourceFarmPlot);
                    match b.kind {
                        BuildingKind::Granary => is_berry_or_farm,
                        BuildingKind::StoragePit => !is_berry_or_farm,
                        _ => true,
                    }
                } else {
                    true
                }
            })
            .min_by_key(|b| (from.distance(b.center()), b.id))
            .map(|b| b.id)
    }

    /// Computes a path to the closest perimeter tile of a drop-off building for land villagers,
    /// or to the dock water approach for naval fishing boats.
    fn dropoff_path_to(
        &self,
        from: TileCoord,
        building_id: EntityId,
        is_naval: bool,
    ) -> Vec<TileCoord> {
        if !is_naval && let Some(target) = self.building_walk_target_from(building_id, from) {
            return self.map.find_path_mode(from, target, false);
        }
        self.buildings.get(&building_id).map_or_else(Vec::new, |b| {
            self.map
                .find_path_mode(from, b.center().to_tile(), is_naval)
        })
    }

    pub(super) fn farm_yield(p: &PlayerState) -> u32 {
        let amount = 250
            + 75 * u32::from(p.has_tech(TechId::Domestication))
            + 75 * u32::from(p.has_tech(TechId::Plow))
            + 75 * u32::from(p.has_tech(TechId::Irrigation));
        match p.civ {
            CivilizationId::Minoan => amount + 60,
            CivilizationId::Sumerian => amount + 250,
            CivilizationId::Persian => amount - 75,
            _ => amount,
        }
    }

    pub(crate) fn gather_ticks_for(
        &self,
        worker: &mut Unit,
        kind: ResourceKind,
        is_huntable: bool,
    ) -> u16 {
        let Some(p) = self.players.get(&worker.owner) else {
            return BASE_GATHER_TICKS;
        };
        let bonus = match kind {
            ResourceKind::Wood => {
                2 * [
                    TechId::Woodworking,
                    TechId::Artisanship,
                    TechId::Craftsmanship,
                ]
                .iter()
                .filter(|&&id| p.has_tech(id))
                .count() as u16
            }
            ResourceKind::Gold => {
                3 * u16::from(p.has_tech(TechId::GoldMining))
                    + 2 * u16::from(p.civ == CivilizationId::Egyptian)
            }
            ResourceKind::Stone => {
                3 * (u16::from(p.has_tech(TechId::StoneMining))
                    + u16::from(p.has_tech(TechId::Siegecraft)))
                    + 2 * u16::from(p.civ == CivilizationId::Babylonian)
            }
            ResourceKind::Food if is_huntable => {
                3 * u16::from(p.civ == CivilizationId::Persian || p.has_tech(TechId::HuntingDogs))
            }
            ResourceKind::Food => 0,
        };
        let mut ticks = (10 * BASE_GATHER_TICKS + u16::midpoint(10, bonus)) / (10 + bonus);
        // Divide by 1.15 or 1.20 without rounding every individual harvest.
        let rate = match (worker.kind, p.civ, kind) {
            (UnitKind::Villager, CivilizationId::Phoenician, ResourceKind::Wood) => 23,
            (UnitKind::Villager, CivilizationId::Palmyran, _) => 24,
            _ => 20,
        };
        if rate != 20 {
            let duration = ticks * 20 + worker.gather_remainder % rate;
            worker.gather_remainder = duration % rate;
            ticks = duration / rate;
        }
        if p.is_ai && p.ai_difficulty == AiDifficulty::Hardest {
            ticks = ticks.saturating_sub(1);
        }
        ticks.max(3)
    }

    pub(super) fn resolve_depletion(&mut self, depleted_resources: Vec<EntityId>) {
        // 5. Apply depleted resources (Modern QoL: Auto-Reseed Farms if allowed, enabled & affordable!)
        for rid in depleted_resources {
            let auto_reseeded = if self.auto_reseed_allowed
                && let Some(res) = self.resources.get(&rid)
                && res.sprite == SpriteId::ResourceFarmPlot
                && let Some(owner) = res.owner
                && let Some(p) = self.players.get(&owner)
                && p.auto_reseed_farms
            {
                let cost = civ_building_cost(p.civ, BuildingKind::Farm);
                let food_cap = Self::farm_yield(p);
                if let Some(p_mut) = self.players.get_mut(&owner)
                    && p_mut.deduct(cost)
                {
                    if let Some(res_mut) = self.resources.get_mut(&rid) {
                        res_mut.remaining = food_cap;
                    }
                    true
                } else {
                    false
                }
            } else {
                false
            };
            if auto_reseeded {
                continue;
            }
            // Authentic 1997 Tree Stumps: felled/depleted trees leave a walkable, buildable tree stump!
            let is_tree = self
                .resources
                .get(&rid)
                .is_some_and(|r| r.sprite == SpriteId::ResourceTree);
            if is_tree {
                if let Some(res_mut) = self.resources.get_mut(&rid) {
                    let tile = res_mut.tile;
                    res_mut.sprite = SpriteId::ResourceTreeStump;
                    res_mut.remaining = 0;
                    res_mut.alive = false;
                    self.map.set_blocked(tile, false);
                }
                continue;
            }
            if let Some(res) = self.resources.remove(&rid) {
                if res.is_huntable {
                    // Authentic AoE 1 animal skeleton remains briefly on the ground after all meat is harvested!
                    let cid = self.alloc_id();
                    self.corpses.insert(
                        cid,
                        Corpse {
                            id: cid,
                            owner: 0,
                            kind: UnitKind::Villager,
                            sprite: res.sprite,
                            pos: res.pos,
                            facing_left: res.facing_dir >= 4,
                            remaining_ticks: 200,
                            max_ticks: 200,
                        },
                    );
                } else if res.sprite != SpriteId::ResourceFarmPlot
                    && !matches!(res.sprite, SpriteId::ResourceFish | SpriteId::ResourceWhale)
                {
                    self.map.set_blocked(res.tile, false);
                }
                if res.sprite == SpriteId::ResourceFarmPlot {
                    let farm_bid = self
                        .buildings
                        .values()
                        .find(|b| b.kind == BuildingKind::Farm && b.center().to_tile() == res.tile)
                        .map(|b| b.id);
                    if let Some(bid) = farm_bid {
                        self.buildings.remove(&bid);
                    }
                }
            }
        }
    }

    pub(super) fn advance_trade(
        &mut self,
        mut next_unit: Unit,
        unit_speed: Fixed,
        events: &mut TickEvents,
    ) -> Unit {
        match next_unit.order.clone() {
            UnitOrder::TradeDock {
                home_dock_id,
                target_dock_id,
                carrying_gold,
                carrying_cargo,
                going_to_target,
            } => {
                let dest_id = if going_to_target {
                    target_dock_id
                } else {
                    home_dock_id
                };
                let Some((d_center, d_fp)) = self
                    .buildings
                    .get(&dest_id)
                    .map(|b| (b.center(), b.footprint))
                else {
                    next_unit.order = UnitOrder::Idle;
                    next_unit.anim_state = UnitAnimState::Idle;
                    return next_unit;
                };
                let reach = Fixed::from_milli(i64::from(d_fp) * 800 + 1_800);
                if next_unit.pos.distance(d_center) > reach {
                    if next_unit.path.is_empty() {
                        next_unit.path = self.map.find_path_mode(
                            next_unit.pos.to_tile(),
                            d_center.to_tile(),
                            true,
                        );
                    }
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = UnitAnimState::Walk;
                } else if going_to_target {
                    // Authentic AoE 1 Dock-to-Dock trade: exchange loaded cargo (20 Wood/Food/Stone)
                    // for distance-scaled Gold (MerchantShip +20%, Palmyran +100%)!
                    let home_pos = self
                        .buildings
                        .get(&home_dock_id)
                        .map_or(next_unit.pos, Building::center);
                    let dist_tiles = (home_pos.distance(d_center).raw() / 1000).clamp(6, 120);
                    let mut cargo = carrying_cargo;
                    if cargo == 0
                        && let Some(p) = self.players.get_mut(&next_unit.owner)
                    {
                        let stock = match next_unit.trade_resource {
                            ResourceKind::Food => &mut p.food,
                            ResourceKind::Stone => &mut p.stone,
                            ResourceKind::Wood | ResourceKind::Gold => &mut p.wood,
                        };
                        if *stock >= 20 {
                            *stock -= 20;
                            cargo = 20;
                        }
                    }
                    let mut gold_yield = if cargo > 0 {
                        (dist_tiles as u32 * 3 / 2 + 12).clamp(22, 145)
                    } else {
                        (dist_tiles as u32).clamp(10, 75)
                    };
                    if let Some(p) = self.players.get(&next_unit.owner) {
                        if p.has_tech(TechId::MerchantShip) {
                            gold_yield = (gold_yield * 120) / 100;
                        }
                        if p.civ == CivilizationId::Palmyran {
                            gold_yield *= 2;
                        }
                    }
                    next_unit.order = UnitOrder::TradeDock {
                        home_dock_id,
                        target_dock_id,
                        carrying_gold: gold_yield,
                        carrying_cargo: 0,
                        going_to_target: false,
                    };
                    next_unit.path =
                        self.map
                            .find_path_mode(next_unit.pos.to_tile(), home_pos.to_tile(), true);
                } else {
                    if carrying_gold > 0
                        && let Some(p) = self.players.get_mut(&next_unit.owner)
                    {
                        p.add_resource(ResourceKind::Gold, carrying_gold);
                        events.sound_events.push((
                            SoundId::MarketTrade,
                            d_center.to_tile(),
                            Some(next_unit.owner),
                        ));
                    }
                    // Load next outbound 20-unit cargo from home dock stockpile for the new leg
                    let mut next_cargo = 0u32;
                    if let Some(p) = self.players.get_mut(&next_unit.owner) {
                        let stock = match next_unit.trade_resource {
                            ResourceKind::Food => &mut p.food,
                            ResourceKind::Stone => &mut p.stone,
                            ResourceKind::Wood | ResourceKind::Gold => &mut p.wood,
                        };
                        if *stock >= 20 {
                            *stock -= 20;
                            next_cargo = 20;
                        }
                    }
                    let target_pos = self
                        .buildings
                        .get(&target_dock_id)
                        .map_or(next_unit.pos, Building::center);
                    next_unit.order = UnitOrder::TradeDock {
                        home_dock_id,
                        target_dock_id,
                        carrying_gold: 0,
                        carrying_cargo: next_cargo,
                        going_to_target: true,
                    };
                    next_unit.path = self.map.find_path_mode(
                        next_unit.pos.to_tile(),
                        target_pos.to_tile(),
                        true,
                    );
                }
            }

            _ => unreachable!("unexpected order in advance_trade"),
        }
        next_unit
    }
    pub(super) fn advance_gathering(
        &mut self,
        mut next_unit: Unit,
        unit_speed: Fixed,
        events: &mut TickEvents,
    ) -> Unit {
        let is_naval = next_unit.kind.is_naval();

        match next_unit.order.clone() {
            UnitOrder::Gather { resource_id } => {
                let Some((
                    res_tile,
                    res_pos,
                    res_sprite,
                    res_huntable,
                    res_alive,
                    res_kind,
                    res_remaining,
                )) = self
                    .resources
                    .get(&resource_id)
                    .filter(|r| r.sprite != SpriteId::ResourceTreeStump)
                    .map(|r| {
                        (
                            r.tile,
                            r.pos,
                            r.sprite,
                            r.is_huntable,
                            r.alive,
                            r.kind,
                            r.remaining,
                        )
                    })
                else {
                    // Continuous forest chopping / resource chaining (Lumberjacks scan 14 tiles for trees!)
                    let fallback_kind = match next_unit.villager_role {
                        VillagerRole::Lumberjack => Some(ResourceKind::Wood),
                        VillagerRole::Forager => Some(ResourceKind::Food),
                        VillagerRole::Miner => next_unit.carry_kind.or(Some(ResourceKind::Gold)),
                        _ => next_unit.carry_kind,
                    };
                    let search_rad = if fallback_kind == Some(ResourceKind::Wood)
                        || next_unit.villager_role == VillagerRole::Lumberjack
                    {
                        14
                    } else {
                        8
                    };
                    let next_res = fallback_kind.and_then(|rk| {
                        self.resources
                            .values()
                            .filter(|r| {
                                if r.kind != rk || r.remaining == 0 {
                                    return false;
                                }
                                if is_naval {
                                    return matches!(
                                        r.sprite,
                                        SpriteId::ResourceFish | SpriteId::ResourceWhale
                                    );
                                }
                                if next_unit.villager_role == VillagerRole::Lumberjack {
                                    return r.sprite == SpriteId::ResourceTree;
                                }
                                if next_unit.villager_role == VillagerRole::Forager {
                                    return r.sprite == SpriteId::ResourceBerryBush;
                                }
                                !r.is_huntable
                                    && !matches!(
                                        r.sprite,
                                        SpriteId::ResourceFish | SpriteId::ResourceWhale
                                    )
                                    && r.sprite != SpriteId::ResourceFarmPlot
                            })
                            .min_by_key(|r| (next_unit.pos.distance(r.pos), r.id))
                            .filter(|r| {
                                next_unit.pos.distance(r.pos) <= Fixed::from_int(search_rad)
                            })
                            .map(|r| (r.id, r.tile))
                    });
                    if let Some((next_rid, next_rtile)) = next_res {
                        next_unit.path =
                            self.map
                                .find_path_mode(next_unit.pos.to_tile(), next_rtile, is_naval);
                        next_unit.order = UnitOrder::Gather {
                            resource_id: next_rid,
                        };
                    } else if next_unit.carry_amount > 0
                        && let Some(ckind) = next_unit.carry_kind
                        && let Some(dropoff_id) = self.nearest_dropoff(
                            next_unit.owner,
                            ckind,
                            match next_unit.villager_role {
                                VillagerRole::Forager => Some(SpriteId::ResourceBerryBush),
                                VillagerRole::Farmer => Some(SpriteId::ResourceFarmPlot),
                                VillagerRole::Hunter | VillagerRole::Butcher => {
                                    Some(SpriteId::ResourceGazelle)
                                }
                                _ => None,
                            },
                            next_unit.pos,
                            is_naval,
                        )
                        && self.buildings.contains_key(&dropoff_id)
                    {
                        next_unit.path =
                            self.dropoff_path_to(next_unit.pos.to_tile(), dropoff_id, is_naval);
                        next_unit.order = UnitOrder::ReturnResource {
                            dropoff_building_id: dropoff_id,
                            last_resource_id: resource_id,
                        };
                    } else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        next_unit.path.clear();
                    }
                    return next_unit;
                };
                if next_unit.kind == UnitKind::Villager {
                    next_unit.villager_role =
                        Self::villager_role_for_resource(res_sprite, res_huntable, res_alive);
                }

                // Authentic AoE 1 Hunting: living Gazelles, Elephants & Lions must first be killed!
                if res_huntable && res_alive {
                    let hunt_range = Fixed::from_milli(2_700);
                    if next_unit.pos.distance(res_pos) > hunt_range {
                        if next_unit.path.is_empty() || self.tick.is_multiple_of(8) {
                            next_unit.path = self.map.find_path_mode(
                                next_unit.pos.to_tile(),
                                res_tile,
                                is_naval,
                            );
                        }
                        Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                        next_unit.anim_state = UnitAnimState::Walk;
                    } else {
                        next_unit.path.clear();
                        Self::face_toward(&mut next_unit, res_pos);
                        next_unit.anim_state = UnitAnimState::Attack;
                        if next_unit.action_timer == 0 {
                            let spear_dmg = if self.players.get(&next_unit.owner).is_some_and(|p| {
                                p.has_tech(TechId::HuntingDogs) || p.civ == CivilizationId::Persian
                            }) {
                                6
                            } else {
                                4
                            };
                            let hit_roll = self.rng.next_u32() % 100;
                            let hit = hit_roll < unit_accuracy_pct(UnitKind::Villager);
                            let aim_res_pos = if hit {
                                res_pos
                            } else {
                                let ox = i64::from(self.rng.next_u32() % 900) - 450;
                                let oy = i64::from(self.rng.next_u32() % 900) - 450;
                                FixedVec2::new(
                                    Fixed::from_milli(res_pos.x.raw() + ox),
                                    Fixed::from_milli(res_pos.y.raw() + oy),
                                )
                            };
                            events.projectile_spawns.push((
                                next_unit.owner,
                                UnitKind::Villager,
                                ProjectileKind::Spear,
                                next_unit.pos,
                                resource_id,
                                aim_res_pos,
                                if hit { spear_dmg } else { 0 },
                                0,
                            ));
                            next_unit.action_timer = 22;
                            events.sound_events.push((
                                SoundId::GatherHunt,
                                next_unit.pos.to_tile(),
                                Some(next_unit.owner),
                            ));
                        }
                    }
                    return next_unit;
                }

                // Dead carcasses that have fully rotted or been harvested (0 meat) cannot be gathered.
                if !res_alive && res_remaining == 0 {
                    if next_unit.carry_amount > 0
                        && let Some(ckind) = next_unit.carry_kind
                        && let Some(dropoff_id) = self.nearest_dropoff(
                            next_unit.owner,
                            ckind,
                            Some(res_sprite),
                            next_unit.pos,
                            is_naval,
                        )
                        && self.buildings.contains_key(&dropoff_id)
                    {
                        next_unit.path =
                            self.dropoff_path_to(next_unit.pos.to_tile(), dropoff_id, is_naval);
                        next_unit.order = UnitOrder::ReturnResource {
                            dropoff_building_id: dropoff_id,
                            last_resource_id: resource_id,
                        };
                    } else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        next_unit.path.clear();
                    }
                    return next_unit;
                }

                let reach = match res_sprite {
                    SpriteId::ResourceFish | SpriteId::ResourceWhale => Fixed::from_milli(2_400),
                    SpriteId::ResourceFarmPlot => Fixed::from_milli(750),
                    _ if res_huntable && !res_alive => Fixed::from_milli(850),
                    _ => {
                        // Blocked 1x1 land resources (Berry Bush, Tree, Gold/Stone Mine):
                        // walk right up to the adjacent tile (~1.0 cardinal) instead of stopping ~2 tiles away;
                        // allow diagonal corner distance (1.414) once the villager reached the end of its path.
                        if next_unit.path.is_empty() {
                            Fixed::from_milli(1_520)
                        } else {
                            Fixed::from_milli(1_120)
                        }
                    }
                };
                if next_unit.pos.distance(res_pos) > reach {
                    if next_unit.path.is_empty() {
                        next_unit.path =
                            self.map
                                .find_path_mode(next_unit.pos.to_tile(), res_tile, is_naval);
                    }
                    let prev_pos = next_unit.pos;
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = if next_unit.pos == prev_pos {
                        UnitAnimState::Idle
                    } else {
                        UnitAnimState::Walk
                    };
                } else {
                    Self::face_toward(&mut next_unit, res_pos);
                    next_unit.anim_state = UnitAnimState::Gather;
                    if next_unit.action_timer == 0 {
                        let gt = self.gather_ticks_for(&mut next_unit, res_kind, res_huntable);
                        let gathered_kind = if let Some(res) = self.resources.get_mut(&resource_id)
                        {
                            if res.remaining > 0 {
                                let kind = res.kind;
                                if next_unit.carry_kind != Some(kind) {
                                    next_unit.carry_kind = Some(kind);
                                    next_unit.carry_amount = 0;
                                }
                                res.remaining -= 1;
                                next_unit.carry_amount += 1;
                                next_unit.action_timer = gt;
                                if next_unit.carry_amount % 3 == 1
                                    && res_sprite != SpriteId::ResourceWhale
                                {
                                    let sfx = match res_sprite {
                                        SpriteId::ResourceFish | SpriteId::ResourceWhale => {
                                            SoundId::FishSplash
                                        }
                                        SpriteId::ResourceGoldMine
                                        | SpriteId::ResourceStoneMine => SoundId::GatherMine,
                                        SpriteId::ResourceBerryBush
                                        | SpriteId::ResourceFarmPlot => SoundId::GatherForage,
                                        SpriteId::ResourceGazelle
                                        | SpriteId::ResourceElephant
                                        | SpriteId::ResourceLion
                                        | SpriteId::ResourceCrocodile => SoundId::GatherButcher,
                                        _ => SoundId::GatherChop,
                                    };
                                    events.sound_events.push((
                                        sfx,
                                        res_tile,
                                        Some(next_unit.owner),
                                    ));
                                }
                                if res.remaining == 0 {
                                    events.depleted_resources.push(resource_id);
                                }
                                Some(kind)
                            } else {
                                None
                            }
                        } else {
                            None
                        };

                        if let Some(kind) = gathered_kind
                            && (next_unit.carry_amount
                                >= self.effective_carry_capacity(
                                    next_unit.owner,
                                    next_unit.kind,
                                    kind,
                                )
                                || (res_remaining == 1 && kind != ResourceKind::Wood))
                            && let Some(dropoff_id) = self.nearest_dropoff(
                                next_unit.owner,
                                kind,
                                Some(res_sprite),
                                next_unit.pos,
                                is_naval,
                            )
                            && self.buildings.contains_key(&dropoff_id)
                        {
                            next_unit.path =
                                self.dropoff_path_to(next_unit.pos.to_tile(), dropoff_id, is_naval);
                            next_unit.order = UnitOrder::ReturnResource {
                                dropoff_building_id: dropoff_id,
                                last_resource_id: resource_id,
                            };
                        }
                    }
                }
            }
            UnitOrder::ReturnResource {
                dropoff_building_id,
                last_resource_id,
            } => {
                let Some((b_tile, b_footprint)) = self
                    .buildings
                    .get(&dropoff_building_id)
                    .map(|b| (b.tile, b.footprint))
                else {
                    next_unit.order = UnitOrder::Idle;
                    next_unit.anim_state = UnitAnimState::Idle;
                    return next_unit;
                };
                // Measure distance to the actual building perimeter (not center) so villagers
                // walk right up to the Town Center / Granary / Storage Pit edge to drop off.
                let edge_dist = Self::building_edge_distance(next_unit.pos, b_tile, b_footprint);
                let dropoff_reach = if is_naval {
                    Fixed::from_milli(1_350)
                } else if next_unit.path.is_empty() {
                    Fixed::from_milli(950)
                } else {
                    Fixed::from_milli(680)
                };
                if edge_dist > dropoff_reach {
                    if next_unit.path.is_empty() {
                        next_unit.path = self.dropoff_path_to(
                            next_unit.pos.to_tile(),
                            dropoff_building_id,
                            is_naval,
                        );
                    }
                    let prev_pos = next_unit.pos;
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = if next_unit.pos == prev_pos {
                        UnitAnimState::Idle
                    } else {
                        UnitAnimState::Walk
                    };
                } else {
                    let carried_kind = next_unit.carry_kind;
                    if let Some(rk) = carried_kind
                        && let Some(p) = self.players.get_mut(&next_unit.owner)
                    {
                        p.add_resource(rk, u32::from(next_unit.carry_amount));
                    }
                    next_unit.carry_amount = 0;
                    if let Some(res_tile) = self
                        .resources
                        .get(&last_resource_id)
                        .filter(|r| r.remaining > 0 || r.alive)
                        .map(|r| r.tile)
                    {
                        next_unit.path =
                            self.map
                                .find_path_mode(next_unit.pos.to_tile(), res_tile, is_naval);
                        next_unit.order = UnitOrder::Gather {
                            resource_id: last_resource_id,
                        };
                    } else if let Some(rk) = carried_kind
                        && let Some(next_res) = self
                            .resources
                            .values()
                            .filter(|r| {
                                r.kind == rk
                                    && r.remaining > 0
                                    && (!r.is_huntable
                                        || !r.alive
                                        || r.sprite == SpriteId::ResourceGazelle)
                                    && (!is_naval
                                        || matches!(
                                            r.sprite,
                                            SpriteId::ResourceFish | SpriteId::ResourceWhale
                                        ))
                            })
                            .min_by_key(|r| {
                                (
                                    u8::from(r.is_huntable && r.alive),
                                    next_unit.pos.distance(FixedVec2::tile_center(r.tile)),
                                    r.id,
                                )
                            })
                            .filter(|r| {
                                let search_rad = if rk == ResourceKind::Wood { 14 } else { 9 };
                                next_unit.pos.distance(FixedVec2::tile_center(r.tile))
                                    <= Fixed::from_int(search_rad)
                            })
                            .map(|r| (r.id, r.tile))
                    {
                        next_unit.path =
                            self.map
                                .find_path_mode(next_unit.pos.to_tile(), next_res.1, is_naval);
                        next_unit.order = UnitOrder::Gather {
                            resource_id: next_res.0,
                        };
                    } else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    }
                }
            }

            _ => unreachable!("unexpected order in advance_gathering"),
        }
        next_unit
    }
}

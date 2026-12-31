use super::{
    Age, BTreeMap, BuildingKind, EntityId, Fixed, FixedVec2, PlayerId, Research, ResourceKind,
    SIM_TICKS_PER_SECOND, SimWorld, SoundEvent, SoundId, SpriteId, TechId, TickEvents, TileCoord,
    Unit, UnitAnimState, UnitKind, UnitOrder, VictoryCondition, VillagerRole, WONDER_VICTORY_TICKS,
    building_stats,
};

use crate::data::{can_train, civ_allows_unit, civ_unit_cost, replaced_unit, unit_stats};

fn population_cost(kind: UnitKind, logistics: bool) -> u32 {
    if logistics && can_train(BuildingKind::Barracks, kind) {
        1
    } else {
        2
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize)]
pub enum TrainingStatus {
    Unavailable,
    MissingAge,
    MissingTech,
    Busy,
    DifferentUnit,
    QueueFull,
    Population,
    Unaffordable,
    Ready,
}

impl SimWorld {
    #[must_use]
    pub(crate) fn unit_enabled(&self, civ: super::CivilizationId, kind: UnitKind) -> bool {
        (self.ror_techs || !crate::data::is_ror_unit(kind))
            && (self.full_tech_tree || civ_allows_unit(civ, kind))
    }

    /// Shared by the HUD and authoritative command handling. Resolve upgrades researched
    /// elsewhere without changing the original kind used for cancellation refunds.
    #[must_use]
    pub fn training_status(
        &self,
        owner: PlayerId,
        host: EntityId,
        kind: UnitKind,
    ) -> TrainingStatus {
        use TrainingStatus::{
            Busy, DifferentUnit, MissingAge, MissingTech, Population, QueueFull, Ready,
            Unaffordable, Unavailable,
        };
        let (Some(p), Some(b)) = (self.players.get(&owner), self.buildings.get(&host)) else {
            return Unavailable;
        };
        if p.defeated
            || b.owner != owner
            || !b.is_complete()
            || !can_train(b.kind, kind)
            || replaced_unit(kind, &p.techs).is_some()
            || !self.unit_enabled(p.civ, kind)
        {
            return Unavailable;
        }
        let stats = unit_stats(kind);
        if p.age < stats.required_age {
            MissingAge
        } else if stats.required_tech.is_some_and(|t| !p.has_tech(t)) {
            MissingTech
        } else if b.research.is_some() {
            Busy
        } else if b
            .train_queue
            .iter()
            .any(|item| replaced_unit(item.kind, &p.techs).unwrap_or(item.kind) != kind)
        {
            DifferentUnit
        } else if b.train_queue.len() >= usize::from(u8::MAX) {
            // Snapshot length and cancellation indices are bytes.
            QueueFull
        } else if self.population_halves(owner)
            + population_cost(kind, p.has_tech(TechId::Logistics))
            > 2 * u32::from(self.player_pop_capacity(owner))
        {
            Population
        } else if p.can_afford(civ_unit_cost(p.civ, kind)) {
            Ready
        } else {
            Unaffordable
        }
    }

    /// Rounded for display only. Orders and embarked units also reserve housing.
    #[must_use]
    pub fn player_population(&self, player_id: PlayerId) -> u16 {
        self.population_halves(player_id).div_ceil(2) as u16
    }

    fn population_halves(&self, player_id: PlayerId) -> u32 {
        let has_logistics = self
            .players
            .get(&player_id)
            .is_some_and(|p| p.has_tech(TechId::Logistics));
        let mut half_pop: u32 = 0;
        for u in self.units.values().filter(|u| u.owner == player_id) {
            half_pop += population_cost(u.kind, has_logistics);
            for pass in &u.passengers {
                half_pop += population_cost(pass.kind, has_logistics);
            }
        }
        for b in self.buildings.values().filter(|b| b.owner == player_id) {
            for item in &b.train_queue {
                half_pop += population_cost(item.kind, has_logistics);
            }
        }
        half_pop
    }

    /// Housing capacity currently provided by completed buildings for `player_id`, capped at `pop_limit`.
    #[must_use]
    pub fn player_pop_capacity(&self, player_id: PlayerId) -> u16 {
        let raw: u16 = self
            .buildings
            .values()
            .filter(|b| b.owner == player_id && b.is_complete())
            .map(|b| building_stats(b.kind).pop_provided)
            .sum();
        let bonus = self.players.get(&player_id).map_or(0, |p| p.pop_bonus);
        raw.saturating_add(bonus).min(self.pop_limit)
    }

    pub(super) fn finish_research(
        &mut self,
        player_id: PlayerId,
        target: Research,
    ) -> Option<SoundId> {
        let player = self.players.get_mut(&player_id)?;
        match target {
            Research::Advance(age) => {
                if player.age >= age {
                    return None;
                }
                player.age = age;
                let reached = match age {
                    Age::Tool => &mut player.tool_age_secs,
                    Age::Bronze => &mut player.bronze_age_secs,
                    Age::Iron => &mut player.iron_age_secs,
                    Age::Stone => return None,
                };
                *reached = Some((self.tick / SIM_TICKS_PER_SECOND) as u32);
                return Some(SoundId::AgeAdvance);
            }
            Research::Tech(id) => {
                if !player.techs.insert(id) {
                    return None;
                }
                for u in self.units.values_mut().filter(|u| u.owner == player_id) {
                    if let Some(to) = crate::data::replaced_unit(u.kind, &player.techs) {
                        u.kind = to;
                    }
                    for passenger in &mut u.passengers {
                        if let Some(to) = crate::data::replaced_unit(passenger.kind, &player.techs)
                        {
                            passenger.kind = to;
                        }
                    }
                }
            }
        }
        // Retroactively boost existing buildings & units (Mysticism / Architecture / Walls / Towers)
        let bids: Vec<EntityId> = self
            .buildings
            .values()
            .filter(|bl| bl.owner == player_id)
            .map(|bl| bl.id)
            .collect();
        for bid in bids {
            if let Some(kind) = self.buildings.get(&bid).map(|bl| bl.kind) {
                let new_max = self.effective_building_max_hp(player_id, kind);
                if let Some(bl) = self.buildings.get_mut(&bid)
                    && new_max > bl.max_hp
                {
                    let delta = new_max - bl.max_hp;
                    bl.max_hp = new_max;
                    bl.hp = (bl.hp + delta).min(new_max);
                }
            }
        }
        let uids: Vec<EntityId> = self
            .units
            .values()
            .filter(|u| u.owner == player_id)
            .map(|u| u.id)
            .collect();
        for uid in uids {
            if let Some(kind) = self.units.get(&uid).map(|u| u.kind) {
                let new_max = self.effective_unit_max_hp(player_id, kind);
                if let Some(u) = self.units.get_mut(&uid)
                    && new_max > u.max_hp
                {
                    let delta = new_max - u.max_hp;
                    u.max_hp = new_max;
                    u.hp = (u.hp + delta).min(new_max);
                }
            }
        }
        Some(SoundId::TechResearched)
    }

    /// Pops the next queued order for a builder villager, or auto-chains to a nearby unfinished
    /// friendly building within 8 tiles (authentic AoE 1 Arbeiterkette!).
    pub(super) fn assign_next_build_or_idle(
        &mut self,
        unit: &mut Unit,
        last_center: Option<FixedVec2>,
    ) {
        while let Some(next_ord) = unit.queued_orders.first().cloned() {
            unit.queued_orders.remove(0);
            let valid = match &next_ord {
                UnitOrder::Build { building_id } => self
                    .buildings
                    .get(building_id)
                    .is_some_and(|b| b.owner == unit.owner && !b.is_complete()),
                UnitOrder::Repair { building_id } => {
                    self.buildings.get(building_id).is_some_and(|b| {
                        b.owner == unit.owner && (b.hp < b.max_hp || !b.is_complete())
                    })
                }
                _ => true,
            };
            if valid {
                if let UnitOrder::Build { building_id } | UnitOrder::Repair { building_id } =
                    &next_ord
                    && let Some(target) =
                        self.building_walk_target_from(*building_id, unit.pos.to_tile())
                {
                    unit.path = self.map.find_path(unit.pos.to_tile(), target);
                }
                unit.order = next_ord;
                unit.anim_state = UnitAnimState::Walk;
                return;
            }
        }
        if unit.kind == UnitKind::Villager {
            let ref_pos = last_center.unwrap_or(unit.pos);
            let next_incomplete = self
                .buildings
                .values()
                .filter(|b| {
                    b.owner == unit.owner
                        && !b.is_complete()
                        && b.center().distance(ref_pos) <= Fixed::from_int(8)
                })
                .min_by_key(|b| (b.center().distance(ref_pos), b.id))
                .map(|b| b.id);
            if let Some(bid) = next_incomplete {
                let target = self
                    .building_walk_target(bid)
                    .unwrap_or_else(|| unit.pos.to_tile());
                unit.order = UnitOrder::Build { building_id: bid };
                unit.path = self.map.find_path(unit.pos.to_tile(), target);
                unit.anim_state = UnitAnimState::Walk;
                return;
            }
        }
        unit.order = UnitOrder::Idle;
        unit.anim_state = UnitAnimState::Idle;
    }

    fn extra_work_tick(&self, owner: PlayerId) -> bool {
        self.tick.is_multiple_of(5)
            && self
                .players
                .get(&owner)
                .is_some_and(|p| p.civ == super::CivilizationId::Palmyran)
    }

    pub(super) fn advance_construction(
        &mut self,
        build_progress_events: Vec<(EntityId, PlayerId, TileCoord, EntityId)>,
        repair_events: Vec<(EntityId, TileCoord)>,
        sound_events: &mut Vec<SoundEvent>,
    ) {
        // 6. Apply construction progress (authentic multi-builder speed: 1 builder = 1.0x, each extra = +0.5x!)
        let mut completed_farms: Vec<(PlayerId, TileCoord, EntityId)> = Vec::new();
        let mut builder_groups: BTreeMap<EntityId, (PlayerId, TileCoord, Vec<EntityId>)> =
            BTreeMap::new();
        for (bid, owner, btile, builder_uid) in build_progress_events {
            builder_groups
                .entry(bid)
                .or_insert_with(|| (owner, btile, Vec::new()))
                .2
                .push(builder_uid);
        }
        for (bid, (owner, btile, builders)) in builder_groups {
            let steroids = self.players.get(&owner).is_some_and(|p| p.steroids_mode);
            let n_builders = builders.len().max(1) as u16;
            // Authentic AoE 1 formula: 1 builder = +1, N builders = +1 + (N-1)/2 (plus alternating remainder tick)
            let base_gain = if steroids {
                15_000u16
            } else {
                let extra = n_builders.saturating_sub(1);
                let half_bonus = if self.tick.is_multiple_of(2) {
                    extra.div_ceil(2)
                } else {
                    extra / 2
                };
                1u16.saturating_add(half_bonus)
            };
            let speed_mult = if !steroids
                && self
                    .players
                    .get(&owner)
                    .is_some_and(|p| p.has_tech(TechId::Architecture))
            {
                base_gain + u16::midpoint(base_gain, u16::from(self.tick.is_multiple_of(2)))
            } else {
                base_gain
            };
            // Every fifth tick adds one extra tick of work, including any
            // multi-builder/Architecture progress earned on that tick.
            let speed_mult = if !steroids && self.extra_work_tick(owner) {
                speed_mult.saturating_mul(2)
            } else {
                speed_mult
            };
            if let Some(b) = self.buildings.get_mut(&bid)
                && !b.is_complete()
            {
                b.build_progress = b
                    .build_progress
                    .saturating_add(speed_mult)
                    .min(b.build_required);
                b.hp =
                    (b.max_hp * i32::from(b.build_progress) / i32::from(b.build_required)).max(15);
                if b.is_complete() {
                    let kind = b.kind;
                    let b_center_tile = b.center().to_tile();
                    if let Some(p) = self.players.get_mut(&owner) {
                        p.buildings_constructed = p.buildings_constructed.saturating_add(1);
                    }
                    sound_events.push((SoundId::BuildingComplete, btile, Some(owner)));
                    if kind == BuildingKind::Farm {
                        completed_farms.push((owner, b_center_tile, builders[0]));
                    } else if kind == BuildingKind::Wonder
                        && self.victory == VictoryCondition::Standard
                    {
                        self.wonder_timers.insert(bid, WONDER_VICTORY_TICKS);
                        sound_events.push((SoundId::WonderDone, btile, Some(owner)));
                    }
                }
            }
        }
        for (owner, center_tile, builder_uid) in completed_farms {
            let farm_food = Self::farm_yield(&self.players[&owner]);
            if let Some(res_id) = self.spawn_resource(
                ResourceKind::Food,
                SpriteId::ResourceFarmPlot,
                center_tile,
                farm_food,
                false,
                Some(owner),
            ) && let Some(v) = self.units.get_mut(&builder_uid)
            {
                v.order = UnitOrder::Gather {
                    resource_id: res_id,
                };
            }
        }

        // 7. Apply building repairs
        for (bid, _) in repair_events {
            if let Some(b) = self.buildings.get_mut(&bid) {
                b.hp = (b.hp + 2).min(b.max_hp);
            }
        }
    }

    pub(super) fn advance_queues(&mut self, sound_events: &mut Vec<SoundEvent>) {
        // 10. Advance unit training queues (with Rally Point dispatch for both Land & Naval!)
        #[allow(clippy::type_complexity)]
        let mut spawns: Vec<(
            PlayerId,
            UnitKind,
            TileCoord,
            Option<TileCoord>,
            Option<(TileCoord, u8)>,
        )> = Vec::new();
        let building_ids: Vec<EntityId> = self.buildings.keys().copied().collect();
        for bid in building_ids {
            if let Some(b) = self.buildings.get_mut(&bid)
                && let Some(order) = b.research.as_mut()
            {
                order.remaining = order.remaining.saturating_sub(1);
                if order.remaining == 0 {
                    let (owner, tile, target) = (b.owner, b.tile, order.target);
                    b.research = None;
                    if let Some(sound) = self.finish_research(owner, target) {
                        sound_events.push((sound, tile, Some(owner)));
                    }
                }
                continue;
            }
            if let Some(b) = self.buildings.get_mut(&bid)
                && b.is_complete()
                && let Some(front) = b.train_queue.first_mut()
            {
                if front.remaining_ticks <= 1 {
                    let kind = front.kind;
                    let owner = b.owner;
                    let rally = b.rally_point;
                    let b_tile = b.tile;
                    let b_fp = b.footprint;
                    let spawn_tile = if kind.is_naval() {
                        b.center().to_tile()
                    } else {
                        TileCoord::new(b.tile.x, b.tile.y + i32::from(b.footprint))
                    };
                    b.train_queue.remove(0);
                    spawns.push((
                        owner,
                        kind,
                        spawn_tile,
                        rally,
                        if kind.is_naval() {
                            Some((b_tile, b_fp))
                        } else {
                            None
                        },
                    ));
                    let trained_sfx = if kind == UnitKind::Villager {
                        SoundId::UnitTrained
                    } else {
                        SoundId::MilitaryTrained
                    };
                    sound_events.push((trained_sfx, spawn_tile, Some(owner)));
                } else {
                    front.remaining_ticks -= 1;
                }
            }
        }
        for (owner, kind, tile, rally, dock_rect) in spawns {
            let kind =
                crate::data::replaced_unit(kind, &self.players[&owner].techs).unwrap_or(kind);
            let final_tile = if let Some((dt, dfp)) = dock_rect {
                self.find_dock_ship_spawn(dt, dfp)
            } else {
                tile
            };
            let uid = self.spawn_unit(owner, kind, final_tile);
            if let Some(r_tile) = rally {
                let actual_start = self.units.get(&uid).map_or(final_tile, |u| u.pos.to_tile());
                let path = self
                    .map
                    .find_path_mode(actual_start, r_tile, kind.is_naval());
                if let Some(u) = self.units.get_mut(&uid) {
                    u.order = UnitOrder::MoveTo { target: r_tile };
                    u.path = path;
                }
            }
        }
    }

    pub(super) fn advance_builder(
        &mut self,
        mut next_unit: Unit,
        unit_speed: Fixed,
        events: &mut TickEvents,
    ) -> Unit {
        let uid = next_unit.id;

        match next_unit.order.clone() {
            UnitOrder::Build { building_id } => {
                if next_unit.kind == UnitKind::Villager {
                    next_unit.villager_role = VillagerRole::Builder;
                }
                let Some((b_tile, b_center, b_footprint, b_kind, complete)) = self
                    .buildings
                    .get(&building_id)
                    .map(|b| (b.tile, b.center(), b.footprint, b.kind, b.is_complete()))
                else {
                    self.assign_next_build_or_idle(&mut next_unit, None);
                    return next_unit;
                };
                let is_coastal = building_stats(b_kind).coastal;
                // Measure distance to the building footprint edge so builders walk right up
                // to the construction perimeter (~0.5–0.7 tiles) instead of stopping 2+ tiles away!
                let build_reach = if is_coastal {
                    Fixed::from_milli(1_350)
                } else {
                    Fixed::from_milli(1_050)
                };
                if complete {
                    self.assign_next_build_or_idle(&mut next_unit, Some(b_center));
                } else if Self::building_edge_distance(next_unit.pos, b_tile, b_footprint)
                    > build_reach
                {
                    if next_unit.path.is_empty() {
                        let target = self
                            .building_walk_target_from(building_id, next_unit.pos.to_tile())
                            .unwrap_or_else(|| b_center.to_tile());
                        next_unit.path = self.map.find_path(next_unit.pos.to_tile(), target);
                    }
                    let prev_pos = next_unit.pos;
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = if next_unit.pos == prev_pos {
                        UnitAnimState::Idle
                    } else {
                        UnitAnimState::Walk
                    };
                } else {
                    Self::face_toward(&mut next_unit, b_center);
                    next_unit.anim_state = UnitAnimState::Build;
                    events.build_progress_events.push((
                        building_id,
                        next_unit.owner,
                        b_center.to_tile(),
                        uid,
                    ));
                    if self.tick.is_multiple_of(18) {
                        events.sound_events.push((
                            SoundId::BuildHammer,
                            b_center.to_tile(),
                            Some(next_unit.owner),
                        ));
                    }
                }
            }
            UnitOrder::Repair { building_id } => {
                if next_unit.kind == UnitKind::Villager {
                    next_unit.villager_role = VillagerRole::Builder;
                }
                let Some((b_tile, b_center, b_footprint, b_kind, is_complete, needs_repair)) =
                    self.buildings.get(&building_id).map(|b| {
                        (
                            b.tile,
                            b.center(),
                            b.footprint,
                            b.kind,
                            b.is_complete(),
                            b.hp < b.max_hp,
                        )
                    })
                else {
                    self.assign_next_build_or_idle(&mut next_unit, None);
                    return next_unit;
                };
                // Weiterbau-Fix: if an unfinished building ever ended up with a Repair order,
                // immediately switch back to Build so progress reaches 100% and completes!
                if !is_complete {
                    next_unit.order = UnitOrder::Build { building_id };
                    return next_unit;
                }
                let reach = if building_stats(b_kind).coastal {
                    Fixed::from_milli(1_350)
                } else {
                    Fixed::from_milli(1_050)
                };
                if !needs_repair {
                    self.assign_next_build_or_idle(&mut next_unit, Some(b_center));
                } else if Self::building_edge_distance(next_unit.pos, b_tile, b_footprint) > reach {
                    if next_unit.path.is_empty() {
                        let target = self
                            .building_walk_target_from(building_id, next_unit.pos.to_tile())
                            .unwrap_or_else(|| b_center.to_tile());
                        next_unit.path = self.map.find_path(next_unit.pos.to_tile(), target);
                    }
                    let prev_pos = next_unit.pos;
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = if next_unit.pos == prev_pos {
                        UnitAnimState::Idle
                    } else {
                        UnitAnimState::Walk
                    };
                } else {
                    Self::face_toward(&mut next_unit, b_center);
                    next_unit.anim_state = UnitAnimState::Build;
                    events.repair_events.push((building_id, b_center.to_tile()));
                    if self.extra_work_tick(next_unit.owner) {
                        events.repair_events.push((building_id, b_center.to_tile()));
                    }
                    if self.tick.is_multiple_of(18) {
                        events.sound_events.push((
                            SoundId::BuildHammer,
                            b_center.to_tile(),
                            Some(next_unit.owner),
                        ));
                    }
                }
            }

            _ => unreachable!("unexpected order in advance_builder"),
        }
        next_unit
    }
}

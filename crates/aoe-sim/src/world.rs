//! Authoritative, 100% deterministic `SimWorld` and read-only `RenderSnapshot` DTO.

use std::collections::BTreeMap;

use aoe_protocol::lobby::MapSize;
use aoe_protocol::sim_types::{
    Age, BuildingKind, EntityId, MatchInit, MatchPlayerSummary, MatchSummary, PlayerCommand,
    PlayerId, ResourceKind, TileCoord, TurnCommand, TurnNumber, UnitKind,
};
use rand_chacha::ChaCha8Rng;
use rand_core::SeedableRng;
use serde::{Deserialize, Serialize};

use crate::data::{accepts_dropoff, building_stats, can_train, next_age, unit_stats};
use crate::entity::{Building, PlayerState, ResourceNode, TrainQueueItem, Unit, UnitOrder};
use crate::fixed::{Fixed, FixedVec2};
use crate::ids::{SpriteId, TileTypeId};
use crate::map::IsoMap;

/// Simulation ticks executed per second (20 Hz).
pub const SIM_TICKS_PER_SECOND: u64 = 20;

/// Ticks required for a villager to harvest 1 unit of resource.
const GATHER_TICKS_PER_UNIT: u16 = 8;

/// Read-only render record for a unit, consumed by `aoe-godot` or any future frontend.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderUnit {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: UnitKind,
    pub sprite: SpriteId,
    /// Fixed-point milli-tiles (`1000 == 1.0` tile).
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub hp: i32,
    pub max_hp: i32,
    pub carrying: Option<ResourceKind>,
}

/// Read-only render record for a building.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderBuilding {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: BuildingKind,
    pub sprite: SpriteId,
    pub tile: TileCoord,
    pub footprint: u8,
    pub hp: i32,
    pub max_hp: i32,
    pub build_percent: u8,
}

/// Read-only render record for a resource node.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderResource {
    pub id: EntityId,
    pub kind: ResourceKind,
    pub sprite: SpriteId,
    pub tile: TileCoord,
    pub remaining: u32,
}

/// Read-only player HUD summary.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderPlayerHud {
    pub player_id: PlayerId,
    pub username: String,
    pub color_rgb: [u8; 3],
    pub team: u8,
    pub age: Age,
    pub food: u32,
    pub wood: u32,
    pub gold: u32,
    pub stone: u32,
    pub pop_current: u16,
    pub pop_capacity: u16,
    pub pop_limit: u16,
    pub defeated: bool,
    pub score: u64,
}

/// Complete read-only render snapshot exported across the FFI/GDExtension boundary.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderSnapshot {
    pub tick: u64,
    pub turn: TurnNumber,
    pub map_width: u16,
    pub map_height: u16,
    pub state_hash: [u8; 32],
    pub finished: bool,
    pub winner_team: Option<u8>,
    pub players: Vec<RenderPlayerHud>,
    pub units: Vec<RenderUnit>,
    pub buildings: Vec<RenderBuilding>,
    pub resources: Vec<RenderResource>,
}

/// Deterministic RTS world state.
///
/// Uses exclusively `BTreeMap`, `Fixed` integer math, and `ChaCha8Rng` for cross-architecture parity.
#[derive(Debug, Clone)]
pub struct SimWorld {
    pub match_id: String,
    pub map_size: MapSize,
    pub pop_limit: u16,
    pub ticks_per_turn: u8,
    pub tick: u64,
    pub turn: TurnNumber,
    pub map: IsoMap,
    pub players: BTreeMap<PlayerId, PlayerState>,
    pub units: BTreeMap<EntityId, Unit>,
    pub buildings: BTreeMap<EntityId, Building>,
    pub resources: BTreeMap<EntityId, ResourceNode>,
    pub finished: bool,
    pub winner_team: Option<u8>,
    next_entity_id: EntityId,
    #[allow(dead_code)]
    rng: ChaCha8Rng,
}

impl SimWorld {
    /// Initializes a deterministic match world from a server-issued `MatchInit`.
    #[must_use]
    pub fn new(init: &MatchInit) -> Self {
        let mut rng = ChaCha8Rng::seed_from_u64(init.seed);
        let map = IsoMap::generate(init.map_size, &mut rng);

        let mut world = Self {
            match_id: init.match_id.clone(),
            map_size: init.map_size,
            pop_limit: init.pop_limit.clamp(25, 200),
            ticks_per_turn: init.ticks_per_turn.max(1),
            tick: 0,
            turn: 0,
            map,
            players: BTreeMap::new(),
            units: BTreeMap::new(),
            buildings: BTreeMap::new(),
            resources: BTreeMap::new(),
            finished: false,
            winner_team: None,
            next_entity_id: 1,
            rng,
        };

        let spawns = world.map.player_spawn_points(init.players.len());
        for (idx, cfg) in init.players.iter().enumerate() {
            // Classic AoE 1 starting resources: 200 Food, 200 Wood, 0 Gold, 150 Stone
            let pstate = PlayerState {
                player_id: cfg.player_id,
                user_id: cfg.user_id,
                username: cfg.username.clone(),
                color: cfg.color,
                team: cfg.team,
                civ: cfg.civ,
                age: Age::Stone,
                food: 200,
                wood: 200,
                gold: 0,
                stone: 150,
                defeated: false,
                units_killed: 0,
                units_lost: 0,
                resources_gathered: 0,
            };
            world.players.insert(cfg.player_id, pstate);

            if let Some(&spawn) = spawns.get(idx) {
                world.spawn_starting_base(cfg.player_id, spawn);
            }
        }

        world
    }

    fn alloc_id(&mut self) -> EntityId {
        let id = self.next_entity_id;
        self.next_entity_id += 1;
        id
    }

    fn spawn_starting_base(&mut self, owner: PlayerId, center: TileCoord) {
        // Clear water around starting town center so every player starts on fair ground
        for dy in -6..=6 {
            for dx in -6..=6 {
                let t = TileCoord::new(center.x + dx, center.y + dy);
                if let Some(idx) = self.map.index(t) {
                    if self.map.tiles[idx] == TileTypeId::Water {
                        self.map.tiles[idx] = TileTypeId::Grass;
                    }
                }
            }
        }

        // Town Center (3x3)
        let tc_tile = TileCoord::new(center.x - 1, center.y - 1);
        self.spawn_building(owner, BuildingKind::TownCenter, tc_tile, true);

        // 3 Classic starting Villagers
        let villager_offsets = [
            TileCoord::new(center.x - 2, center.y + 2),
            TileCoord::new(center.x, center.y + 3),
            TileCoord::new(center.x + 2, center.y + 2),
        ];
        for tile in villager_offsets {
            self.spawn_unit(owner, UnitKind::Villager, tile);
        }

        // Starting Berry Bushes (Food)
        for dx in 0..4 {
            self.spawn_resource(
                ResourceKind::Food,
                TileCoord::new(center.x - 5 + dx, center.y - 4),
                150,
            );
        }

        // Starting Trees (Wood)
        for dy in -2..=2 {
            self.spawn_resource(
                ResourceKind::Wood,
                TileCoord::new(center.x + 5, center.y + dy),
                75,
            );
        }

        // Starting Gold & Stone Mines
        for dx in 0..3 {
            self.spawn_resource(
                ResourceKind::Gold,
                TileCoord::new(center.x - 6, center.y + dx),
                400,
            );
            self.spawn_resource(
                ResourceKind::Stone,
                TileCoord::new(center.x + dx, center.y - 6),
                250,
            );
        }
    }

    fn spawn_unit(&mut self, owner: PlayerId, kind: UnitKind, tile: TileCoord) -> EntityId {
        let id = self.alloc_id();
        let stats = unit_stats(kind);
        let spawn_tile = self.map.nearest_walkable(tile, 6).unwrap_or(tile);
        self.units.insert(
            id,
            Unit {
                id,
                owner,
                kind,
                pos: FixedVec2::tile_center(spawn_tile),
                hp: stats.max_hp,
                max_hp: stats.max_hp,
                order: UnitOrder::Idle,
                path: Vec::new(),
                carry_kind: None,
                carry_amount: 0,
                action_timer: 0,
            },
        );
        id
    }

    fn spawn_building(
        &mut self,
        owner: PlayerId,
        kind: BuildingKind,
        tile: TileCoord,
        complete: bool,
    ) -> EntityId {
        let id = self.alloc_id();
        let stats = building_stats(kind);
        for dy in 0..i32::from(stats.footprint) {
            for dx in 0..i32::from(stats.footprint) {
                self.map
                    .set_blocked(TileCoord::new(tile.x + dx, tile.y + dy), true);
            }
        }
        self.buildings.insert(
            id,
            Building {
                id,
                owner,
                kind,
                tile,
                footprint: stats.footprint,
                hp: if complete { stats.max_hp } else { 10 },
                max_hp: stats.max_hp,
                build_progress: if complete { stats.build_ticks } else { 0 },
                build_required: stats.build_ticks,
                train_queue: Vec::new(),
            },
        );
        id
    }

    fn spawn_resource(&mut self, kind: ResourceKind, tile: TileCoord, amount: u32) -> Option<EntityId> {
        if !self.map.is_walkable(tile) {
            return None;
        }
        let id = self.alloc_id();
        self.map.set_blocked(tile, true);
        self.resources.insert(
            id,
            ResourceNode {
                id,
                kind,
                tile,
                remaining: amount,
            },
        );
        Some(id)
    }

    /// Population currently used by `player_id`.
    #[must_use]
    pub fn player_population(&self, player_id: PlayerId) -> u16 {
        let existing = self.units.values().filter(|u| u.owner == player_id).count() as u16;
        let queued: u16 = self
            .buildings
            .values()
            .filter(|b| b.owner == player_id)
            .map(|b| b.train_queue.len() as u16)
            .sum();
        existing.saturating_add(queued)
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
        raw.min(self.pop_limit)
    }

    /// Executes one authoritative lockstep turn: applies all validated commands, then advances
    /// `ticks_per_turn` simulation ticks.
    pub fn apply_turn(&mut self, commands: &[TurnCommand]) {
        if self.finished {
            return;
        }

        // Canonical deterministic order: sort by player_id while preserving per-player order.
        let mut sorted: Vec<&TurnCommand> = commands.iter().collect();
        sorted.sort_by_key(|tc| tc.player_id);

        for tc in sorted {
            self.execute_command(tc.player_id, &tc.command);
        }

        for _ in 0..self.ticks_per_turn {
            self.step_tick();
            if self.finished {
                break;
            }
        }
        self.turn += 1;
    }

    fn execute_command(&mut self, player_id: PlayerId, cmd: &PlayerCommand) {
        if self
            .players
            .get(&player_id)
            .is_none_or(|p| p.defeated)
        {
            return;
        }

        match cmd {
            PlayerCommand::MoveUnits { unit_ids, target } => {
                if !self.map.in_bounds(*target) {
                    return;
                }
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        let path = self.map.find_path(u.pos.to_tile(), *target);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::MoveTo { target: *target };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::GatherResource {
                unit_ids,
                resource_id,
            } => {
                let Some(res) = self.resources.get(resource_id) else {
                    return;
                };
                let res_tile = res.tile;
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id || u.kind != UnitKind::Villager {
                            continue;
                        }
                        let path = self.map.find_path(u.pos.to_tile(), res_tile);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Gather {
                                resource_id: *resource_id,
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::AttackTarget {
                unit_ids,
                target_id,
            } => {
                let Some(target_tile) = self.entity_tile(*target_id) else {
                    return;
                };
                for &uid in unit_ids {
                    if uid == *target_id {
                        continue;
                    }
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        let path = self.map.find_path(u.pos.to_tile(), target_tile);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Attack {
                                target_id: *target_id,
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::TrainUnit {
                building_id,
                unit_kind,
            } => {
                let Some(b) = self.buildings.get(building_id) else {
                    return;
                };
                if b.owner != player_id || !b.is_complete() || !can_train(b.kind, *unit_kind) {
                    return;
                }
                let u_stats = unit_stats(*unit_kind);
                let pop_now = self.player_population(player_id);
                let pop_cap = self.player_pop_capacity(player_id);
                if pop_now >= pop_cap {
                    return;
                }
                let Some(player) = self.players.get_mut(&player_id) else {
                    return;
                };
                if player.age < u_stats.required_age || !player.deduct(u_stats.cost) {
                    return;
                }
                if let Some(b_mut) = self.buildings.get_mut(building_id) {
                    b_mut.train_queue.push(TrainQueueItem {
                        kind: *unit_kind,
                        remaining_ticks: u_stats.train_ticks,
                    });
                }
            }
            PlayerCommand::ConstructBuilding {
                builder_ids,
                kind,
                tile,
            } => {
                let stats = building_stats(*kind);
                // Verify footprint is free & walkable
                for dy in 0..i32::from(stats.footprint) {
                    for dx in 0..i32::from(stats.footprint) {
                        if !self
                            .map
                            .is_walkable(TileCoord::new(tile.x + dx, tile.y + dy))
                        {
                            return;
                        }
                    }
                }
                let Some(player) = self.players.get_mut(&player_id) else {
                    return;
                };
                if player.age < stats.required_age || !player.deduct(stats.cost) {
                    return;
                }
                let bid = self.spawn_building(player_id, *kind, *tile, false);
                for &uid in builder_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id || u.kind != UnitKind::Villager {
                            continue;
                        }
                        let path = self.map.find_path(u.pos.to_tile(), *tile);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Build { building_id: bid };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::AdvanceAge { building_id } => {
                let Some(b) = self.buildings.get(building_id) else {
                    return;
                };
                if b.owner != player_id || !b.is_complete() || b.kind != BuildingKind::TownCenter {
                    return;
                }
                let Some(player) = self.players.get_mut(&player_id) else {
                    return;
                };
                if let Some((target_age, cost)) = next_age(player.age) {
                    if player.deduct(cost) {
                        player.age = target_age;
                    }
                }
            }
            PlayerCommand::StopUnits { unit_ids } => {
                for &uid in unit_ids {
                    if let Some(u) = self.units.get_mut(&uid) {
                        if u.owner == player_id {
                            u.order = UnitOrder::Idle;
                            u.path.clear();
                        }
                    }
                }
            }
            PlayerCommand::Resign => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.defeated = true;
                }
                self.check_victory();
            }
        }
    }

    fn entity_tile(&self, id: EntityId) -> Option<TileCoord> {
        if let Some(u) = self.units.get(&id) {
            return Some(u.pos.to_tile());
        }
        if let Some(b) = self.buildings.get(&id) {
            return Some(b.tile);
        }
        self.resources.get(&id).map(|r| r.tile)
    }

    fn entity_pos(&self, id: EntityId) -> Option<FixedVec2> {
        if let Some(u) = self.units.get(&id) {
            return Some(u.pos);
        }
        if let Some(b) = self.buildings.get(&id) {
            return Some(b.center());
        }
        self.resources
            .get(&id)
            .map(|r| FixedVec2::tile_center(r.tile))
    }

    fn nearest_dropoff(&self, owner: PlayerId, kind: ResourceKind, from: FixedVec2) -> Option<EntityId> {
        self.buildings
            .values()
            .filter(|b| b.owner == owner && b.is_complete() && accepts_dropoff(b.kind, kind))
            .min_by_key(|b| (from.distance(b.center()), b.id))
            .map(|b| b.id)
    }

    fn step_tick(&mut self) {
        self.tick += 1;

        // 1. Advance unit movement, gathering, building, and combat in deterministic EntityId order
        let unit_ids: Vec<EntityId> = self.units.keys().copied().collect();
        let mut damage_events: Vec<(EntityId, PlayerId, i32)> = Vec::new();
        let mut build_progress_events: Vec<EntityId> = Vec::new();
        let mut depleted_resources: Vec<EntityId> = Vec::new();

        for uid in unit_ids {
            let Some(unit) = self.units.get(&uid).cloned() else {
                continue;
            };
            let stats = unit_stats(unit.kind);
            let mut next_unit = unit;
            if next_unit.action_timer > 0 {
                next_unit.action_timer -= 1;
            }

            match next_unit.order.clone() {
                UnitOrder::Idle => {}
                UnitOrder::MoveTo { .. } => {
                    Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                    if next_unit.path.is_empty() {
                        next_unit.order = UnitOrder::Idle;
                    }
                }
                UnitOrder::Gather { resource_id } => {
                    let Some(res_tile) = self.resources.get(&resource_id).map(|r| r.tile) else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.path.clear();
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let dist = next_unit.pos.distance(FixedVec2::tile_center(res_tile));
                    if dist > Fixed::from_milli(1_800) {
                        if next_unit.path.is_empty() {
                            next_unit.path = self.map.find_path(next_unit.pos.to_tile(), res_tile);
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                    } else if next_unit.action_timer == 0 {
                        let gathered_kind = if let Some(res) = self.resources.get_mut(&resource_id) {
                            if res.remaining > 0 {
                                let kind = res.kind;
                                if next_unit.carry_kind != Some(kind) {
                                    next_unit.carry_kind = Some(kind);
                                    next_unit.carry_amount = 0;
                                }
                                res.remaining -= 1;
                                next_unit.carry_amount += 1;
                                next_unit.action_timer = GATHER_TICKS_PER_UNIT;
                                if res.remaining == 0 {
                                    depleted_resources.push(resource_id);
                                }
                                Some(kind)
                            } else {
                                None
                            }
                        } else {
                            None
                        };

                        if let Some(kind) = gathered_kind {
                            if next_unit.carry_amount >= stats.carry_capacity {
                                if let Some(dropoff_id) =
                                    self.nearest_dropoff(next_unit.owner, kind, next_unit.pos)
                                {
                                    if let Some(dcenter) =
                                        self.buildings.get(&dropoff_id).map(|b| b.center().to_tile())
                                    {
                                        next_unit.path =
                                            self.map.find_path(next_unit.pos.to_tile(), dcenter);
                                        next_unit.order = UnitOrder::ReturnResource {
                                            dropoff_building_id: dropoff_id,
                                            last_resource_id: resource_id,
                                        };
                                    }
                                }
                            }
                        }
                    }
                }
                UnitOrder::ReturnResource {
                    dropoff_building_id,
                    last_resource_id,
                } => {
                    let Some((b_center, b_footprint)) = self
                        .buildings
                        .get(&dropoff_building_id)
                        .map(|b| (b.center(), b.footprint))
                    else {
                        next_unit.order = UnitOrder::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let dropoff_reach =
                        Fixed::from_milli(i64::from(b_footprint) * 750 + 1_500);
                    if next_unit.pos.distance(b_center) > dropoff_reach {
                        if next_unit.path.is_empty() {
                            next_unit.path =
                                self.map.find_path(next_unit.pos.to_tile(), b_center.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                    } else {
                        if let Some(rk) = next_unit.carry_kind {
                            if let Some(p) = self.players.get_mut(&next_unit.owner) {
                                p.add_resource(rk, u32::from(next_unit.carry_amount));
                            }
                        }
                        next_unit.carry_amount = 0;
                        if let Some(res_tile) = self.resources.get(&last_resource_id).map(|r| r.tile) {
                            next_unit.path = self.map.find_path(next_unit.pos.to_tile(), res_tile);
                            next_unit.order = UnitOrder::Gather {
                                resource_id: last_resource_id,
                            };
                        } else {
                            next_unit.order = UnitOrder::Idle;
                        }
                    }
                }
                UnitOrder::Build { building_id } => {
                    let Some((b_center, b_footprint, complete)) = self
                        .buildings
                        .get(&building_id)
                        .map(|b| (b.center(), b.footprint, b.is_complete()))
                    else {
                        next_unit.order = UnitOrder::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let build_reach =
                        Fixed::from_milli(i64::from(b_footprint) * 750 + 1_500);
                    if complete {
                        next_unit.order = UnitOrder::Idle;
                    } else if next_unit.pos.distance(b_center) > build_reach {
                        if next_unit.path.is_empty() {
                            next_unit.path =
                                self.map.find_path(next_unit.pos.to_tile(), b_center.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                    } else {
                        build_progress_events.push(building_id);
                    }
                }
                UnitOrder::Attack { target_id } => {
                    let Some(target_pos) = self.entity_pos(target_id) else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.path.clear();
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    if next_unit.pos.distance(target_pos) <= stats.range {
                        next_unit.path.clear();
                        if next_unit.action_timer == 0 {
                            damage_events.push((target_id, next_unit.owner, stats.attack));
                            next_unit.action_timer = stats.attack_cooldown_ticks;
                        }
                    } else {
                        if next_unit.path.is_empty() {
                            next_unit.path =
                                self.map.find_path(next_unit.pos.to_tile(), target_pos.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                    }
                }
            }

            self.units.insert(uid, next_unit);
        }

        // 2. Apply depleted resources
        for rid in depleted_resources {
            if let Some(res) = self.resources.remove(&rid) {
                self.map.set_blocked(res.tile, false);
            }
        }

        // 3. Apply construction progress
        for bid in build_progress_events {
            if let Some(b) = self.buildings.get_mut(&bid) {
                if !b.is_complete() {
                    b.build_progress = (b.build_progress + 1).min(b.build_required);
                    b.hp = (b.max_hp * i32::from(b.build_progress) / i32::from(b.build_required))
                        .max(10);
                }
            }
        }

        // 4. Apply combat damage
        for (target_id, attacker_owner, raw_damage) in damage_events {
            if let Some(target_u) = self.units.get_mut(&target_id) {
                let armor = unit_stats(target_u.kind).armor;
                let dmg = (raw_damage - armor).max(1);
                target_u.hp -= dmg;
                if target_u.hp <= 0 {
                    let victim_owner = target_u.owner;
                    self.units.remove(&target_id);
                    if let Some(a) = self.players.get_mut(&attacker_owner) {
                        a.units_killed += 1;
                    }
                    if let Some(v) = self.players.get_mut(&victim_owner) {
                        v.units_lost += 1;
                    }
                }
            } else if let Some(target_b) = self.buildings.get_mut(&target_id) {
                target_b.hp -= raw_damage.max(1);
                if target_b.hp <= 0 {
                    let removed = self.buildings.remove(&target_id);
                    if let Some(b) = removed {
                        for dy in 0..i32::from(b.footprint) {
                            for dx in 0..i32::from(b.footprint) {
                                self.map
                                    .set_blocked(TileCoord::new(b.tile.x + dx, b.tile.y + dy), false);
                            }
                        }
                    }
                }
            }
        }

        // 5. Advance unit training queues
        let building_ids: Vec<EntityId> = self.buildings.keys().copied().collect();
        let mut spawns: Vec<(PlayerId, UnitKind, TileCoord)> = Vec::new();
        for bid in building_ids {
            if let Some(b) = self.buildings.get_mut(&bid) {
                if b.is_complete() {
                    if let Some(front) = b.train_queue.first_mut() {
                        if front.remaining_ticks <= 1 {
                            let kind = front.kind;
                            let owner = b.owner;
                            let spawn_tile =
                                TileCoord::new(b.tile.x, b.tile.y + i32::from(b.footprint));
                            b.train_queue.remove(0);
                            spawns.push((owner, kind, spawn_tile));
                        } else {
                            front.remaining_ticks -= 1;
                        }
                    }
                }
            }
        }
        for (owner, kind, tile) in spawns {
            self.spawn_unit(owner, kind, tile);
        }

        // 6. Check defeat / victory conditions
        self.check_victory();
    }

    fn advance_along_path(unit: &mut Unit, speed: Fixed) {
        if let Some(&next_tile) = unit.path.first() {
            let target_pos = FixedVec2::tile_center(next_tile);
            let (new_pos, arrived) = unit.pos.step_toward(target_pos, speed);
            unit.pos = new_pos;
            if arrived {
                unit.path.remove(0);
            }
        }
    }

    fn check_victory(&mut self) {
        if self.players.len() <= 1 {
            return;
        }
        let player_ids: Vec<PlayerId> = self.players.keys().copied().collect();
        for pid in player_ids {
            let has_units = self.units.values().any(|u| u.owner == pid);
            let has_buildings = self.buildings.values().any(|b| b.owner == pid);
            if !has_units && !has_buildings {
                if let Some(p) = self.players.get_mut(&pid) {
                    p.defeated = true;
                }
            }
        }

        let mut surviving_teams: Vec<u8> = self
            .players
            .values()
            .filter(|p| !p.defeated)
            .map(|p| p.team)
            .collect();
        surviving_teams.sort_unstable();
        surviving_teams.dedup();

        if surviving_teams.len() <= 1 {
            self.finished = true;
            self.winner_team = surviving_teams.first().copied();
        }
    }

    /// Computes a canonical 32-byte Blake3 hash of the entire simulation state.
    /// Used every lockstep turn to guarantee 0% desync across x86_64 and ARM64 clients.
    #[must_use]
    pub fn state_hash(&self) -> [u8; 32] {
        let mut hasher = blake3::Hasher::new();
        hasher.update(&self.tick.to_le_bytes());
        hasher.update(&self.turn.to_le_bytes());

        for p in self.players.values() {
            hasher.update(&[p.player_id, p.team, p.age as u8, u8::from(p.defeated)]);
            hasher.update(&p.food.to_le_bytes());
            hasher.update(&p.wood.to_le_bytes());
            hasher.update(&p.gold.to_le_bytes());
            hasher.update(&p.stone.to_le_bytes());
            hasher.update(&p.units_killed.to_le_bytes());
            hasher.update(&p.units_lost.to_le_bytes());
            hasher.update(&p.resources_gathered.to_le_bytes());
        }

        for u in self.units.values() {
            hasher.update(&u.id.to_le_bytes());
            hasher.update(&[u.owner, u.kind as u8]);
            hasher.update(&u.pos.x.raw().to_le_bytes());
            hasher.update(&u.pos.y.raw().to_le_bytes());
            hasher.update(&u.hp.to_le_bytes());
            hasher.update(&u.carry_amount.to_le_bytes());
        }

        for b in self.buildings.values() {
            hasher.update(&b.id.to_le_bytes());
            hasher.update(&[b.owner, b.kind as u8]);
            hasher.update(&b.tile.x.to_le_bytes());
            hasher.update(&b.tile.y.to_le_bytes());
            hasher.update(&b.hp.to_le_bytes());
            hasher.update(&b.build_progress.to_le_bytes());
        }

        for r in self.resources.values() {
            hasher.update(&r.id.to_le_bytes());
            hasher.update(&[r.kind as u8]);
            hasher.update(&r.remaining.to_le_bytes());
        }

        *hasher.finalize().as_bytes()
    }

    /// Exports a clean, immutable render snapshot for `aoe-godot` or any other frontend.
    #[must_use]
    pub fn render_snapshot(&self) -> RenderSnapshot {
        let players = self
            .players
            .values()
            .map(|p| RenderPlayerHud {
                player_id: p.player_id,
                username: p.username.clone(),
                color_rgb: p.color.rgb(),
                team: p.team,
                age: p.age,
                food: p.food,
                wood: p.wood,
                gold: p.gold,
                stone: p.stone,
                pop_current: self.player_population(p.player_id),
                pop_capacity: self.player_pop_capacity(p.player_id),
                pop_limit: self.pop_limit,
                defeated: p.defeated,
                score: p.score(),
            })
            .collect();

        let units = self
            .units
            .values()
            .map(|u| RenderUnit {
                id: u.id,
                owner: u.owner,
                kind: u.kind,
                sprite: SpriteId::from(u.kind),
                pos_x_milli: u.pos.x.raw(),
                pos_y_milli: u.pos.y.raw(),
                hp: u.hp,
                max_hp: u.max_hp,
                carrying: u.carry_kind,
            })
            .collect();

        let buildings = self
            .buildings
            .values()
            .map(|b| RenderBuilding {
                id: b.id,
                owner: b.owner,
                kind: b.kind,
                sprite: SpriteId::from(b.kind),
                tile: b.tile,
                footprint: b.footprint,
                hp: b.hp,
                max_hp: b.max_hp,
                build_percent: ((u32::from(b.build_progress) * 100)
                    / u32::from(b.build_required.max(1))) as u8,
            })
            .collect();

        let resources = self
            .resources
            .values()
            .map(|r| RenderResource {
                id: r.id,
                kind: r.kind,
                sprite: SpriteId::from(r.kind),
                tile: r.tile,
                remaining: r.remaining,
            })
            .collect();

        RenderSnapshot {
            tick: self.tick,
            turn: self.turn,
            map_width: self.map.width,
            map_height: self.map.height,
            state_hash: self.state_hash(),
            finished: self.finished,
            winner_team: self.winner_team,
            players,
            units,
            buildings,
            resources,
        }
    }

    /// Produces a final `MatchSummary` for SQLite persistence and client display.
    #[must_use]
    pub fn match_summary(&self) -> MatchSummary {
        let players = self
            .players
            .values()
            .map(|p| MatchPlayerSummary {
                player_id: p.player_id,
                user_id: p.user_id,
                username: p.username.clone(),
                team: p.team,
                civ: p.civ,
                won: self.winner_team.is_some_and(|w| w == p.team && !p.defeated),
                units_killed: p.units_killed,
                units_lost: p.units_lost,
                resources_gathered: p.resources_gathered,
                score: p.score(),
            })
            .collect();

        MatchSummary {
            match_id: self.match_id.clone(),
            map_size: self.map_size,
            duration_secs: self.tick / SIM_TICKS_PER_SECOND,
            winner_team: self.winner_team,
            players,
        }
    }
}

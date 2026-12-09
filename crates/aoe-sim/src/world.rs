//! Authoritative, 100% deterministic `SimWorld` and read-only `RenderSnapshot` DTO.

use std::collections::{BTreeMap, BTreeSet};

use aoe_protocol::lobby::MapSize;
use aoe_protocol::sim_types::{
    Age, BuildingKind, EntityId, MatchInit, MatchPlayerSummary, MatchSummary, PlayerCommand,
    PlayerId, ResourceKind, TileCoord, TurnCommand, TurnNumber, UnitKind,
};
use rand_chacha::ChaCha8Rng;
use rand_core::SeedableRng;
use serde::{Deserialize, Serialize};

use crate::ai::compute_ai_commands;
use crate::data::{accepts_dropoff, building_stats, can_train, next_age, unit_stats};
use crate::entity::{
    Building, PlayerState, Projectile, ResourceNode, SimEvent, TrainQueueItem, Unit, UnitOrder,
};
use crate::fixed::{Fixed, FixedVec2};
use crate::fog::{FOG_EXPLORED, FOG_VISIBLE, FogOfWar};
use crate::ids::{SoundId, SpriteId, TileTypeId, UnitAnimState};
use crate::map::IsoMap;

/// Simulation ticks executed per second (20 Hz).
pub const SIM_TICKS_PER_SECOND: u64 = 20;

/// Ticks required for a villager to harvest 1 unit of resource.
const GATHER_TICKS_PER_UNIT: u16 = 8;

/// Projectile flight speed in milli-tiles per simulation tick.
const PROJECTILE_SPEED_PER_TICK: Fixed = Fixed::from_milli(450);

/// Watch Tower automatic attack range in milli-tiles (6.5 tiles).
const WATCH_TOWER_RANGE: Fixed = Fixed::from_milli(6_500);

/// Watch Tower damage & cooldown.
const WATCH_TOWER_DAMAGE: i32 = 6;
const WATCH_TOWER_COOLDOWN: u16 = 28;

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
    pub facing_left: bool,
    pub anim_state: UnitAnimState,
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
    pub queue_len: u8,
    pub train_percent: u8,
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

/// Read-only render record for an in-flight projectile (arrow).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderProjectile {
    pub id: EntityId,
    pub owner: PlayerId,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub target_x_milli: i64,
    pub target_y_milli: i64,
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
    pub units_killed: u32,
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
    pub projectiles: Vec<RenderProjectile>,
    pub events: Vec<SimEvent>,
}

/// Deterministic RTS world state.
///
/// Uses exclusively `BTreeMap`/`BTreeSet`, `Fixed` integer math, and `ChaCha8Rng`.
#[derive(Debug, Clone)]
pub struct SimWorld {
    pub match_id: String,
    pub map_size: MapSize,
    pub pop_limit: u16,
    pub ticks_per_turn: u8,
    pub tick: u64,
    pub turn: TurnNumber,
    pub map: IsoMap,
    pub fog: FogOfWar,
    pub players: BTreeMap<PlayerId, PlayerState>,
    pub ai_players: BTreeSet<PlayerId>,
    pub units: BTreeMap<EntityId, Unit>,
    pub buildings: BTreeMap<EntityId, Building>,
    pub resources: BTreeMap<EntityId, ResourceNode>,
    pub projectiles: BTreeMap<EntityId, Projectile>,
    pub recent_events: Vec<SimEvent>,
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
        let fog = FogOfWar::new(map.width, map.height);

        let mut world = Self {
            match_id: init.match_id.clone(),
            map_size: init.map_size,
            pop_limit: init.pop_limit.clamp(25, 200),
            ticks_per_turn: init.ticks_per_turn.max(1),
            tick: 0,
            turn: 0,
            map,
            fog,
            players: BTreeMap::new(),
            ai_players: BTreeSet::new(),
            units: BTreeMap::new(),
            buildings: BTreeMap::new(),
            resources: BTreeMap::new(),
            projectiles: BTreeMap::new(),
            recent_events: Vec::new(),
            finished: false,
            winner_team: None,
            next_entity_id: 1,
            rng,
        };

        let spawns = world.map.player_spawn_points(init.players.len());
        for (idx, cfg) in init.players.iter().enumerate() {
            world.fog.ensure_team(cfg.team);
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

        world.spawn_wild_resources();
        world.refresh_fog_of_war();
        world
    }

    /// Enables deterministic skirmish AI for `player_id` (used in singleplayer sandbox).
    pub fn set_player_ai(&mut self, player_id: PlayerId, enabled: bool) {
        if enabled {
            self.ai_players.insert(player_id);
        } else {
            self.ai_players.remove(&player_id);
        }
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
                if let Some(idx) = self.map.index(t)
                    && self.map.tiles[idx] == TileTypeId::Water
                {
                    self.map.tiles[idx] = TileTypeId::Grass;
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

    /// Scatters deterministic forests and extra mines across the map to reward exploration.
    fn spawn_wild_resources(&mut self) {
        let w = i32::from(self.map.width);
        let h = i32::from(self.map.height);
        let step = (w / 7).max(10);

        for gy in (8..h - 8).step_by(step as usize) {
            for gx in (8..w - 8).step_by(step as usize) {
                let hash = ((gx as u64).wrapping_mul(73_856_093)
                    ^ (gy as u64).wrapping_mul(19_349_663))
                    % 100;
                if hash < 35 {
                    // Small forest grove
                    for dy in 0..2 {
                        for dx in 0..2 {
                            self.spawn_resource(
                                ResourceKind::Wood,
                                TileCoord::new(gx + dx, gy + dy),
                                75,
                            );
                        }
                    }
                } else if hash < 48 {
                    self.spawn_resource(ResourceKind::Gold, TileCoord::new(gx, gy), 500);
                } else if hash < 60 {
                    self.spawn_resource(ResourceKind::Stone, TileCoord::new(gx, gy), 350);
                }
            }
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
                facing_left: false,
                anim_state: UnitAnimState::Idle,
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
                attack_timer: 0,
            },
        );
        id
    }

    fn spawn_resource(
        &mut self,
        kind: ResourceKind,
        tile: TileCoord,
        amount: u32,
    ) -> Option<EntityId> {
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

    /// Checks whether a square `footprint x footprint` building can be placed at `tile`.
    #[must_use]
    pub fn can_place_building_footprint(&self, tile: TileCoord, footprint: u8) -> bool {
        for dy in 0..i32::from(footprint) {
            for dx in 0..i32::from(footprint) {
                if !self
                    .map
                    .is_walkable(TileCoord::new(tile.x + dx, tile.y + dy))
                {
                    return false;
                }
            }
        }
        true
    }

    /// Checks whether `kind` can be placed at `tile` by `player_id` (walkability + cost + age).
    #[must_use]
    pub fn can_place_building(
        &self,
        player_id: PlayerId,
        kind: BuildingKind,
        tile: TileCoord,
    ) -> bool {
        let stats = building_stats(kind);
        if !self.can_place_building_footprint(tile, stats.footprint) {
            return false;
        }
        self.players
            .get(&player_id)
            .is_some_and(|p| !p.defeated && p.age >= stats.required_age && p.can_afford(stats.cost))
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

    /// Executes one authoritative lockstep turn: applies all validated commands, runs optional
    /// deterministic AI, steps `ticks_per_turn` simulation ticks, and refreshes Fog of War.
    pub fn apply_turn(&mut self, commands: &[TurnCommand]) {
        if self.finished {
            return;
        }

        self.recent_events.clear();

        // Canonical deterministic order: sort by player_id while preserving per-player order.
        let mut sorted: Vec<TurnCommand> = commands.to_vec();

        // Run deterministic singleplayer skirmish AI every 10 turns (1s)
        if !self.ai_players.is_empty() && self.turn.is_multiple_of(10) {
            let ai_ids: Vec<PlayerId> = self.ai_players.iter().copied().collect();
            for pid in ai_ids {
                sorted.extend(compute_ai_commands(self, pid));
            }
        }

        sorted.sort_by_key(|tc| tc.player_id);

        for tc in &sorted {
            self.execute_command(tc.player_id, &tc.command);
        }

        for _ in 0..self.ticks_per_turn {
            self.step_tick();
            if self.finished {
                break;
            }
        }

        self.refresh_fog_of_war();
        self.turn += 1;
    }

    fn refresh_fog_of_war(&mut self) {
        self.fog.begin_frame();
        for b in self.buildings.values() {
            if let Some(team) = self.players.get(&b.owner).map(|p| p.team) {
                let los = building_stats(b.kind).line_of_sight;
                self.fog.reveal_circle(team, b.center().to_tile(), los);
            }
        }
        for u in self.units.values() {
            if let Some(team) = self.players.get(&u.owner).map(|p| p.team) {
                let los = unit_stats(u.kind).line_of_sight;
                self.fog.reveal_circle(team, u.pos.to_tile(), los);
            }
        }
    }

    fn emit_event(&mut self, sound: SoundId, tile: TileCoord, owner: Option<PlayerId>) {
        if self.recent_events.len() < 32 {
            self.recent_events.push(SimEvent { sound, tile, owner });
        }
    }

    fn execute_command(&mut self, player_id: PlayerId, cmd: &PlayerCommand) {
        if self.players.get(&player_id).is_none_or(|p| p.defeated) {
            return;
        }

        match cmd {
            PlayerCommand::MoveUnits { unit_ids, target } => {
                if !self.map.in_bounds(*target) {
                    return;
                }
                let mut moved = false;
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        let path = self.map.find_path(u.pos.to_tile(), *target);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::MoveTo { target: *target };
                            u_mut.path = path;
                            moved = true;
                        }
                    }
                }
                if moved {
                    self.emit_event(SoundId::UnitMove, *target, Some(player_id));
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
                        total_ticks: u_stats.train_ticks,
                    });
                }
            }
            PlayerCommand::ConstructBuilding {
                builder_ids,
                kind,
                tile,
            } => {
                let stats = building_stats(*kind);
                if !self.can_place_building_footprint(*tile, stats.footprint) {
                    return;
                }
                let Some(player) = self.players.get_mut(&player_id) else {
                    return;
                };
                if player.age < stats.required_age || !player.deduct(stats.cost) {
                    return;
                }
                let bid = self.spawn_building(player_id, *kind, *tile, false);
                let bcenter = self
                    .buildings
                    .get(&bid)
                    .map_or(*tile, |b| b.center().to_tile());
                for &uid in builder_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id || u.kind != UnitKind::Villager {
                            continue;
                        }
                        let path = self.map.find_path(u.pos.to_tile(), bcenter);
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
                let btile = b.tile;
                let advanced = if let Some(player) = self.players.get_mut(&player_id)
                    && let Some((target_age, cost)) = next_age(player.age)
                    && player.deduct(cost)
                {
                    player.age = target_age;
                    true
                } else {
                    false
                };
                if advanced {
                    self.emit_event(SoundId::AgeAdvance, btile, Some(player_id));
                }
            }
            PlayerCommand::StopUnits { unit_ids } => {
                for &uid in unit_ids {
                    if let Some(u) = self.units.get_mut(&uid)
                        && u.owner == player_id
                    {
                        u.order = UnitOrder::Idle;
                        u.anim_state = UnitAnimState::Idle;
                        u.path.clear();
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

    fn are_enemies(&self, p1: PlayerId, p2: PlayerId) -> bool {
        if p1 == p2 {
            return false;
        }
        match (self.players.get(&p1), self.players.get(&p2)) {
            (Some(a), Some(b)) => a.team != b.team && !b.defeated,
            _ => false,
        }
    }

    fn nearest_enemy_unit(
        &self,
        owner: PlayerId,
        from: FixedVec2,
        max_range: Fixed,
    ) -> Option<EntityId> {
        self.units
            .values()
            .filter(|u| self.are_enemies(owner, u.owner))
            .map(|u| (from.distance(u.pos), u.id))
            .filter(|(d, _)| *d <= max_range)
            .min_by_key(|&(d, id)| (d, id))
            .map(|(_, id)| id)
    }

    fn nearest_dropoff(
        &self,
        owner: PlayerId,
        kind: ResourceKind,
        from: FixedVec2,
    ) -> Option<EntityId> {
        self.buildings
            .values()
            .filter(|b| b.owner == owner && b.is_complete() && accepts_dropoff(b.kind, kind))
            .min_by_key(|b| (from.distance(b.center()), b.id))
            .map(|b| b.id)
    }

    fn step_tick(&mut self) {
        self.tick += 1;

        // 1. Advance unit movement, gathering, building, auto-aggro, and combat
        let unit_ids: Vec<EntityId> = self.units.keys().copied().collect();
        let mut melee_damage_events: Vec<(EntityId, PlayerId, i32, TileCoord)> = Vec::new();
        let mut projectile_spawns: Vec<(PlayerId, FixedVec2, EntityId, FixedVec2, i32)> =
            Vec::new();
        let mut build_progress_events: Vec<(EntityId, TileCoord)> = Vec::new();
        let mut depleted_resources: Vec<EntityId> = Vec::new();
        let mut sound_events: Vec<(SoundId, TileCoord, Option<PlayerId>)> = Vec::new();

        for uid in unit_ids {
            let Some(unit) = self.units.get(&uid).cloned() else {
                continue;
            };
            let stats = unit_stats(unit.kind);
            let mut next_unit = unit;
            if next_unit.action_timer > 0 {
                next_unit.action_timer -= 1;
            }

            // Auto-aggro: idle military units engage enemies entering their line of sight
            if matches!(next_unit.order, UnitOrder::Idle) && next_unit.kind != UnitKind::Villager {
                let aggro_range = Fixed::from_int(i32::from(stats.line_of_sight));
                if let Some(enemy_id) =
                    self.nearest_enemy_unit(next_unit.owner, next_unit.pos, aggro_range)
                {
                    next_unit.order = UnitOrder::Attack {
                        target_id: enemy_id,
                    };
                }
            }

            match next_unit.order.clone() {
                UnitOrder::Idle => {
                    next_unit.anim_state = UnitAnimState::Idle;
                }
                UnitOrder::MoveTo { .. } => {
                    Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                    next_unit.anim_state = UnitAnimState::Walk;
                    if next_unit.path.is_empty() {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    }
                }
                UnitOrder::Gather { resource_id } => {
                    let Some(res_tile) = self.resources.get(&resource_id).map(|r| r.tile) else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        next_unit.path.clear();
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let res_pos = FixedVec2::tile_center(res_tile);
                    let dist = next_unit.pos.distance(res_pos);
                    if dist > Fixed::from_milli(1_800) {
                        if next_unit.path.is_empty() {
                            next_unit.path = self.map.find_path(next_unit.pos.to_tile(), res_tile);
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                        next_unit.anim_state = UnitAnimState::Walk;
                    } else {
                        Self::face_toward(&mut next_unit, res_pos);
                        next_unit.anim_state = UnitAnimState::Gather;
                        if next_unit.action_timer == 0 {
                            let gathered_kind =
                                if let Some(res) = self.resources.get_mut(&resource_id) {
                                    if res.remaining > 0 {
                                        let kind = res.kind;
                                        if next_unit.carry_kind != Some(kind) {
                                            next_unit.carry_kind = Some(kind);
                                            next_unit.carry_amount = 0;
                                        }
                                        res.remaining -= 1;
                                        next_unit.carry_amount += 1;
                                        next_unit.action_timer = GATHER_TICKS_PER_UNIT;
                                        if next_unit.carry_amount % 3 == 1 {
                                            sound_events.push((
                                                SoundId::GatherChop,
                                                res_tile,
                                                Some(next_unit.owner),
                                            ));
                                        }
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

                            if let Some(kind) = gathered_kind
                                && next_unit.carry_amount >= stats.carry_capacity
                                && let Some(dropoff_id) =
                                    self.nearest_dropoff(next_unit.owner, kind, next_unit.pos)
                                && let Some(dcenter) = self
                                    .buildings
                                    .get(&dropoff_id)
                                    .map(|b| b.center().to_tile())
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
                        next_unit.anim_state = UnitAnimState::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let dropoff_reach = Fixed::from_milli(i64::from(b_footprint) * 750 + 1_500);
                    if next_unit.pos.distance(b_center) > dropoff_reach {
                        if next_unit.path.is_empty() {
                            next_unit.path = self
                                .map
                                .find_path(next_unit.pos.to_tile(), b_center.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                        next_unit.anim_state = UnitAnimState::Walk;
                    } else {
                        if let Some(rk) = next_unit.carry_kind
                            && let Some(p) = self.players.get_mut(&next_unit.owner)
                        {
                            p.add_resource(rk, u32::from(next_unit.carry_amount));
                        }
                        next_unit.carry_amount = 0;
                        if let Some(res_tile) =
                            self.resources.get(&last_resource_id).map(|r| r.tile)
                        {
                            next_unit.path = self.map.find_path(next_unit.pos.to_tile(), res_tile);
                            next_unit.order = UnitOrder::Gather {
                                resource_id: last_resource_id,
                            };
                        } else {
                            next_unit.order = UnitOrder::Idle;
                            next_unit.anim_state = UnitAnimState::Idle;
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
                        next_unit.anim_state = UnitAnimState::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let build_reach = Fixed::from_milli(i64::from(b_footprint) * 750 + 1_500);
                    if complete {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if next_unit.pos.distance(b_center) > build_reach {
                        if next_unit.path.is_empty() {
                            next_unit.path = self
                                .map
                                .find_path(next_unit.pos.to_tile(), b_center.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                        next_unit.anim_state = UnitAnimState::Walk;
                    } else {
                        Self::face_toward(&mut next_unit, b_center);
                        next_unit.anim_state = UnitAnimState::Build;
                        build_progress_events.push((building_id, b_center.to_tile()));
                        if self.tick.is_multiple_of(18) {
                            sound_events.push((
                                SoundId::BuildHammer,
                                b_center.to_tile(),
                                Some(next_unit.owner),
                            ));
                        }
                    }
                }
                UnitOrder::Attack { target_id } => {
                    let Some(target_pos) = self.entity_pos(target_id) else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        next_unit.path.clear();
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    // Account for building footprint reach so melee units can attack large buildings
                    let extra_reach = self.buildings.get(&target_id).map_or(Fixed::ZERO, |b| {
                        Fixed::from_milli(i64::from(b.footprint) * 700)
                    });
                    if next_unit.pos.distance(target_pos) <= stats.range + extra_reach {
                        next_unit.path.clear();
                        Self::face_toward(&mut next_unit, target_pos);
                        next_unit.anim_state = UnitAnimState::Attack;
                        if next_unit.action_timer == 0 {
                            if stats.range > Fixed::from_milli(2_000) {
                                // Ranged attack -> spawn flying arrow projectile!
                                projectile_spawns.push((
                                    next_unit.owner,
                                    next_unit.pos,
                                    target_id,
                                    target_pos,
                                    stats.attack,
                                ));
                                sound_events.push((
                                    SoundId::BowShoot,
                                    next_unit.pos.to_tile(),
                                    Some(next_unit.owner),
                                ));
                            } else {
                                // Melee strike
                                melee_damage_events.push((
                                    target_id,
                                    next_unit.owner,
                                    stats.attack,
                                    target_pos.to_tile(),
                                ));
                                sound_events.push((
                                    SoundId::AttackHit,
                                    target_pos.to_tile(),
                                    Some(next_unit.owner),
                                ));
                            }
                            next_unit.action_timer = stats.attack_cooldown_ticks;
                        }
                    } else {
                        if next_unit.path.is_empty() || self.tick.is_multiple_of(12) {
                            next_unit.path = self
                                .map
                                .find_path(next_unit.pos.to_tile(), target_pos.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                        next_unit.anim_state = UnitAnimState::Walk;
                    }
                }
            }

            self.units.insert(uid, next_unit);
        }

        // 2. Watch Tower automatic defense
        let tower_ids: Vec<EntityId> = self
            .buildings
            .values()
            .filter(|b| b.kind == BuildingKind::WatchTower && b.is_complete())
            .map(|b| b.id)
            .collect();

        for tid in tower_ids {
            let Some((owner, center, ready)) = self.buildings.get_mut(&tid).map(|b| {
                if b.attack_timer > 0 {
                    b.attack_timer -= 1;
                }
                (b.owner, b.center(), b.attack_timer == 0)
            }) else {
                continue;
            };
            if ready
                && let Some(enemy_id) = self.nearest_enemy_unit(owner, center, WATCH_TOWER_RANGE)
                && let Some(epos) = self.entity_pos(enemy_id)
            {
                if let Some(b) = self.buildings.get_mut(&tid) {
                    b.attack_timer = WATCH_TOWER_COOLDOWN;
                }
                projectile_spawns.push((owner, center, enemy_id, epos, WATCH_TOWER_DAMAGE));
                sound_events.push((SoundId::BowShoot, center.to_tile(), Some(owner)));
            }
        }

        // 3. Spawn new projectiles
        for (owner, start, target_id, target_pos, damage) in projectile_spawns {
            let pid = self.alloc_id();
            self.projectiles.insert(
                pid,
                Projectile {
                    id: pid,
                    owner,
                    start,
                    pos: start,
                    target_id,
                    target_pos,
                    damage,
                },
            );
        }

        // 4. Advance flying projectiles & apply impact damage
        let proj_ids: Vec<EntityId> = self.projectiles.keys().copied().collect();
        let mut proj_hits: Vec<(EntityId, PlayerId, i32, TileCoord)> = Vec::new();
        let mut finished_projs: Vec<EntityId> = Vec::new();
        for pid in proj_ids {
            let Some(mut proj) = self.projectiles.get(&pid).cloned() else {
                continue;
            };
            if let Some(live_pos) = self.entity_pos(proj.target_id) {
                proj.target_pos = live_pos;
            }
            let (next_pos, arrived) = proj
                .pos
                .step_toward(proj.target_pos, PROJECTILE_SPEED_PER_TICK);
            proj.pos = next_pos;
            if arrived {
                proj_hits.push((
                    proj.target_id,
                    proj.owner,
                    proj.damage,
                    proj.target_pos.to_tile(),
                ));
                finished_projs.push(pid);
            } else {
                self.projectiles.insert(pid, proj);
            }
        }
        for pid in finished_projs {
            self.projectiles.remove(&pid);
        }

        // 5. Apply depleted resources
        for rid in depleted_resources {
            if let Some(res) = self.resources.remove(&rid) {
                self.map.set_blocked(res.tile, false);
            }
        }

        // 6. Apply construction progress
        for (bid, btile) in build_progress_events {
            if let Some(b) = self.buildings.get_mut(&bid)
                && !b.is_complete()
            {
                b.build_progress = (b.build_progress + 1).min(b.build_required);
                b.hp =
                    (b.max_hp * i32::from(b.build_progress) / i32::from(b.build_required)).max(10);
                if b.is_complete() {
                    let owner = b.owner;
                    sound_events.push((SoundId::BuildingComplete, btile, Some(owner)));
                }
            }
        }

        // 7. Apply melee + projectile combat damage
        for (target_id, attacker_owner, raw_damage, hit_tile) in
            melee_damage_events.into_iter().chain(proj_hits)
        {
            if let Some(target_u) = self.units.get_mut(&target_id) {
                let armor = unit_stats(target_u.kind).armor;
                let dmg = (raw_damage - armor).max(1);
                target_u.hp -= dmg;
                if target_u.hp <= 0 {
                    let victim_owner = target_u.owner;
                    self.units.remove(&target_id);
                    sound_events.push((SoundId::UnitDeath, hit_tile, Some(victim_owner)));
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
                        sound_events.push((SoundId::UnitDeath, hit_tile, Some(b.owner)));
                        for dy in 0..i32::from(b.footprint) {
                            for dx in 0..i32::from(b.footprint) {
                                self.map.set_blocked(
                                    TileCoord::new(b.tile.x + dx, b.tile.y + dy),
                                    false,
                                );
                            }
                        }
                    }
                }
            }
        }

        // 8. Advance unit training queues
        let building_ids: Vec<EntityId> = self.buildings.keys().copied().collect();
        let mut spawns: Vec<(PlayerId, UnitKind, TileCoord)> = Vec::new();
        for bid in building_ids {
            if let Some(b) = self.buildings.get_mut(&bid)
                && b.is_complete()
                && let Some(front) = b.train_queue.first_mut()
            {
                if front.remaining_ticks <= 1 {
                    let kind = front.kind;
                    let owner = b.owner;
                    let spawn_tile = TileCoord::new(b.tile.x, b.tile.y + i32::from(b.footprint));
                    b.train_queue.remove(0);
                    spawns.push((owner, kind, spawn_tile));
                    sound_events.push((SoundId::UnitTrained, spawn_tile, Some(owner)));
                } else {
                    front.remaining_ticks -= 1;
                }
            }
        }
        for (owner, kind, tile) in spawns {
            self.spawn_unit(owner, kind, tile);
        }

        // 9. Record sound events
        for (sound, tile, owner) in sound_events {
            self.emit_event(sound, tile, owner);
        }

        // 10. Check defeat / victory conditions
        self.check_victory();
    }

    fn face_toward(unit: &mut Unit, target: FixedVec2) {
        // In isometric screen space: screen_x ~ (x - y)
        let dx = target.x.raw() - unit.pos.x.raw();
        let dy = target.y.raw() - unit.pos.y.raw();
        let iso_dx = dx - dy;
        if iso_dx < -5 {
            unit.facing_left = true;
        } else if iso_dx > 5 {
            unit.facing_left = false;
        }
    }

    fn advance_along_path(unit: &mut Unit, speed: Fixed) {
        if let Some(&next_tile) = unit.path.first() {
            let target_pos = FixedVec2::tile_center(next_tile);
            Self::face_toward(unit, target_pos);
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
            if !has_units
                && !has_buildings
                && let Some(p) = self.players.get_mut(&pid)
            {
                p.defeated = true;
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
            self.emit_event(SoundId::Victory, TileCoord::new(0, 0), None);
        }
    }

    /// Computes a canonical 32-byte Blake3 hash of the entire simulation state.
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

        for proj in self.projectiles.values() {
            hasher.update(&proj.id.to_le_bytes());
            hasher.update(&proj.pos.x.raw().to_le_bytes());
            hasher.update(&proj.pos.y.raw().to_le_bytes());
        }

        *hasher.finalize().as_bytes()
    }

    /// Returns the flat Fog of War visibility grid (`0 = Unexplored, 1 = Explored, 2 = Visible`)
    /// for `player_id`'s team.
    #[must_use]
    pub fn fog_for_player(&self, player_id: PlayerId) -> &[u8] {
        match self.players.get(&player_id) {
            Some(p) => self.fog.team_grid(p.team),
            None => &[],
        }
    }

    /// Exports an unfiltered omniscient snapshot (for spectators / replays).
    #[must_use]
    pub fn render_snapshot(&self) -> RenderSnapshot {
        self.render_snapshot_for(None)
    }

    /// Exports a clean, Fog-of-War-filtered render snapshot for `viewer` (hiding enemy units
    /// outside active vision and unexplored enemy buildings/resources).
    #[must_use]
    pub fn render_snapshot_for(&self, viewer: Option<PlayerId>) -> RenderSnapshot {
        let viewer_team = viewer.and_then(|pid| self.players.get(&pid).map(|p| p.team));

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
                units_killed: p.units_killed,
            })
            .collect();

        let units = self
            .units
            .values()
            .filter(|u| {
                let Some(vt) = viewer_team else {
                    return true;
                };
                if self.players.get(&u.owner).is_some_and(|p| p.team == vt) {
                    return true;
                }
                self.fog.visibility_at(vt, u.pos.to_tile()) == FOG_VISIBLE
            })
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
                facing_left: u.facing_left,
                anim_state: u.anim_state,
            })
            .collect();

        let buildings = self
            .buildings
            .values()
            .filter(|b| {
                let Some(vt) = viewer_team else {
                    return true;
                };
                if self.players.get(&b.owner).is_some_and(|p| p.team == vt) {
                    return true;
                }
                self.fog.visibility_at(vt, b.center().to_tile()) >= FOG_EXPLORED
            })
            .map(|b| {
                let train_percent = b.train_queue.first().map_or(0, |item| {
                    let done = item.total_ticks.saturating_sub(item.remaining_ticks);
                    ((u32::from(done) * 100) / u32::from(item.total_ticks.max(1))) as u8
                });
                RenderBuilding {
                    id: b.id,
                    owner: b.owner,
                    kind: b.kind,
                    sprite: SpriteId::from(b.kind),
                    tile: b.tile,
                    footprint: b.footprint,
                    hp: b.hp,
                    max_hp: b.max_hp,
                    build_percent: ((u32::from(b.build_progress) * 100)
                        / u32::from(b.build_required.max(1)))
                        as u8,
                    queue_len: b.train_queue.len().min(255) as u8,
                    train_percent,
                }
            })
            .collect();

        let resources = self
            .resources
            .values()
            .filter(|r| {
                let Some(vt) = viewer_team else {
                    return true;
                };
                self.fog.visibility_at(vt, r.tile) >= FOG_EXPLORED
            })
            .map(|r| RenderResource {
                id: r.id,
                kind: r.kind,
                sprite: SpriteId::from(r.kind),
                tile: r.tile,
                remaining: r.remaining,
            })
            .collect();

        let projectiles = self
            .projectiles
            .values()
            .filter(|proj| {
                let Some(vt) = viewer_team else {
                    return true;
                };
                self.fog.visibility_at(vt, proj.pos.to_tile()) == FOG_VISIBLE
            })
            .map(|proj| RenderProjectile {
                id: proj.id,
                owner: proj.owner,
                pos_x_milli: proj.pos.x.raw(),
                pos_y_milli: proj.pos.y.raw(),
                target_x_milli: proj.target_pos.x.raw(),
                target_y_milli: proj.target_pos.y.raw(),
            })
            .collect();

        let events = self
            .recent_events
            .iter()
            .filter(|ev| {
                let Some(vt) = viewer_team else {
                    return true;
                };
                ev.owner
                    .and_then(|o| self.players.get(&o))
                    .is_some_and(|p| p.team == vt)
                    || self.fog.visibility_at(vt, ev.tile) == FOG_VISIBLE
                    || matches!(ev.sound, SoundId::Victory | SoundId::AgeAdvance)
            })
            .cloned()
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
            projectiles,
            events,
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

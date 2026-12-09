//! Authoritative, 100% deterministic `SimWorld` and read-only `RenderSnapshot` DTO.

use std::collections::{BTreeMap, BTreeSet};

use aoe_protocol::lobby::MapSize;
use aoe_protocol::sim_types::{
    Age, BuildingKind, EntityId, MatchInit, MatchPlayerSummary, MatchSummary, PlayerCommand,
    PlayerId, ResourceKind, TechId, TileCoord, TurnCommand, TurnNumber, UnitKind,
};
use rand_chacha::ChaCha8Rng;
use rand_core::{RngCore, SeedableRng};
use serde::{Deserialize, Serialize};

use crate::ai::compute_ai_commands;
use crate::data::{
    accepts_dropoff, bonus_damage_vs_building, bonus_damage_vs_unit, building_stats, can_train,
    next_age, tech_stats, unit_stats,
};
use crate::entity::{
    Artifact, Building, PlayerState, Projectile, ResourceNode, SimEvent, TrainQueueItem, Unit,
    UnitOrder,
};
use crate::fixed::{Fixed, FixedVec2};
use crate::fog::{FOG_EXPLORED, FOG_VISIBLE, FogOfWar};
use crate::ids::{ProjectileKind, SoundId, SpriteId, TileTypeId, UnitAnimState};
use crate::map::IsoMap;

/// Simulation ticks executed per second (20 Hz).
pub const SIM_TICKS_PER_SECOND: u64 = 20;

/// Base ticks required for a villager to harvest 1 unit of resource.
const BASE_GATHER_TICKS: u16 = 8;

/// Projectile flight speed in milli-tiles per simulation tick.
const PROJECTILE_SPEED_PER_TICK: Fixed = Fixed::from_milli(440);

/// Watch Tower automatic attack range in milli-tiles (6.5 tiles).
const WATCH_TOWER_RANGE: Fixed = Fixed::from_milli(6_500);
const WATCH_TOWER_BASE_DAMAGE: i32 = 6;
const WATCH_TOWER_COOLDOWN: u16 = 28;

/// Hold duration for Wonder Victory (180s = 3600 ticks) & Artifact Victory (120s = 2400 ticks).
const WONDER_VICTORY_TICKS: u64 = 3600;
const ARTIFACT_VICTORY_TICKS: u64 = 2400;

/// Read-only render record for a unit, consumed by `aoe-godot` or any future frontend.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderUnit {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: UnitKind,
    pub sprite: SpriteId,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub hp: i32,
    pub max_hp: i32,
    pub carrying: Option<ResourceKind>,
    pub carry_amount: u16,
    pub facing_left: bool,
    pub anim_state: UnitAnimState,
    pub is_idle: bool,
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
    pub rally_point: Option<TileCoord>,
}

/// Read-only render record for a resource node (berries, trees, gold, stone, hunt, fish, farm).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderResource {
    pub id: EntityId,
    pub kind: ResourceKind,
    pub sprite: SpriteId,
    pub tile: TileCoord,
    pub remaining: u32,
    pub is_huntable: bool,
    pub owner: Option<PlayerId>,
}

/// Read-only render record for an in-flight projectile.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderProjectile {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: ProjectileKind,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub target_x_milli: i64,
    pub target_y_milli: i64,
}

/// Read-only render record for a map Artifact objective.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderArtifact {
    pub id: EntityId,
    pub tile: TileCoord,
    pub controller_team: Option<u8>,
    pub remaining_secs: u64,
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
    pub techs: Vec<TechId>,
    pub defeated: bool,
    pub score: u64,
    pub units_killed: u32,
    pub has_market: bool,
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
    pub wonder_countdown_team: Option<u8>,
    pub wonder_remaining_secs: u64,
    pub players: Vec<RenderPlayerHud>,
    pub units: Vec<RenderUnit>,
    pub buildings: Vec<RenderBuilding>,
    pub resources: Vec<RenderResource>,
    pub projectiles: Vec<RenderProjectile>,
    pub artifacts: Vec<RenderArtifact>,
    pub events: Vec<SimEvent>,
}

/// Deterministic RTS world state.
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
    pub artifacts: BTreeMap<EntityId, Artifact>,
    pub wonder_timers: BTreeMap<EntityId, u64>,
    pub recent_events: Vec<SimEvent>,
    pub finished: bool,
    pub winner_team: Option<u8>,
    next_entity_id: EntityId,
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
            artifacts: BTreeMap::new(),
            wonder_timers: BTreeMap::new(),
            recent_events: Vec::new(),
            finished: false,
            winner_team: None,
            next_entity_id: 1,
            rng,
        };

        let spawns = world.map.player_spawn_points(init.players.len());
        for (idx, cfg) in init.players.iter().enumerate() {
            world.fog.ensure_team(cfg.team);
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
                techs: BTreeSet::new(),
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

        world.spawn_wild_resources_and_objectives();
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

        // 6 Starting Berry Bushes (Food - Foraging)
        for dx in 0..6 {
            self.spawn_resource(
                ResourceKind::Food,
                SpriteId::ResourceBerryBush,
                TileCoord::new(center.x - 5 + dx, center.y - 4),
                150,
                false,
                None,
            );
        }

        // Nearby Hunting Herd: 3 Gazelles (150 Food each)
        for dx in 0..3 {
            self.spawn_resource(
                ResourceKind::Food,
                SpriteId::ResourceGazelle,
                TileCoord::new(center.x - 4 + dx * 2, center.y + 5),
                150,
                true,
                None,
            );
        }

        // Starting Trees (Wood)
        for dy in -2..=3 {
            self.spawn_resource(
                ResourceKind::Wood,
                SpriteId::ResourceTree,
                TileCoord::new(center.x + 5, center.y + dy),
                75,
                false,
                None,
            );
        }

        // Starting Gold & Stone Mines
        for dx in 0..3 {
            self.spawn_resource(
                ResourceKind::Gold,
                SpriteId::ResourceGoldMine,
                TileCoord::new(center.x - 6, center.y + dx),
                400,
                false,
                None,
            );
            self.spawn_resource(
                ResourceKind::Stone,
                SpriteId::ResourceStoneMine,
                TileCoord::new(center.x + dx, center.y - 6),
                250,
                false,
                None,
            );
        }
    }

    /// Scatters forests, extra mines, hunting herds (Gazelles & Elephants), coastal Shore Fish,
    /// and a contestable Ancient Artifact near the map center.
    fn spawn_wild_resources_and_objectives(&mut self) {
        let w = i32::from(self.map.width);
        let h = i32::from(self.map.height);
        let step = (w / 7).max(9);

        for gy in (8..h - 8).step_by(step as usize) {
            for gx in (8..w - 8).step_by(step as usize) {
                let hash = ((gx as u64).wrapping_mul(73_856_093)
                    ^ (gy as u64).wrapping_mul(19_349_663))
                    % 100;
                if hash < 30 {
                    for dy in 0..2 {
                        for dx in 0..2 {
                            self.spawn_resource(
                                ResourceKind::Wood,
                                SpriteId::ResourceTree,
                                TileCoord::new(gx + dx, gy + dy),
                                75,
                                false,
                                None,
                            );
                        }
                    }
                } else if hash < 45 {
                    self.spawn_resource(
                        ResourceKind::Food,
                        SpriteId::ResourceGazelle,
                        TileCoord::new(gx, gy),
                        150,
                        true,
                        None,
                    );
                } else if hash < 54 {
                    self.spawn_resource(
                        ResourceKind::Food,
                        SpriteId::ResourceElephant,
                        TileCoord::new(gx, gy),
                        300,
                        true,
                        None,
                    );
                } else if hash < 66 {
                    self.spawn_resource(
                        ResourceKind::Gold,
                        SpriteId::ResourceGoldMine,
                        TileCoord::new(gx, gy),
                        500,
                        false,
                        None,
                    );
                } else if hash < 76 {
                    self.spawn_resource(
                        ResourceKind::Stone,
                        SpriteId::ResourceStoneMine,
                        TileCoord::new(gx, gy),
                        350,
                        false,
                        None,
                    );
                }
            }
        }

        // Spawn coastal Shore Fish along the center pond's water edge (villagers can fish from land!)
        let mut fish_count = 0;
        for y in 4..(h - 4) {
            for x in 4..(w - 4) {
                if fish_count >= 12 {
                    break;
                }
                let t = TileCoord::new(x, y);
                if self.map.tile_at(t) == Some(TileTypeId::Water)
                    && self.map.is_walkable(TileCoord::new(x + 1, y))
                    && (x + y) % 3 == 0
                {
                    let id = self.alloc_id();
                    self.resources.insert(
                        id,
                        ResourceNode {
                            id,
                            kind: ResourceKind::Food,
                            sprite: SpriteId::ResourceFish,
                            tile: t,
                            remaining: 250,
                            is_huntable: false,
                            owner: None,
                        },
                    );
                    fish_count += 1;
                }
            }
        }

        // Spawn 1 Ancient Artifact on walkable sand/grass just outside the center pond
        let center_spot = self.map.nearest_walkable(TileCoord::new(w / 2, h / 2), 20);
        if let Some(tile) = center_spot {
            let aid = self.alloc_id();
            self.artifacts.insert(
                aid,
                Artifact {
                    id: aid,
                    tile,
                    controller_team: None,
                    hold_ticks: 0,
                },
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
                facing_left: false,
                anim_state: UnitAnimState::Idle,
            },
        );
        id
    }

    fn effective_building_max_hp(&self, owner: PlayerId, kind: BuildingKind) -> i32 {
        let mut hp = building_stats(kind).max_hp;
        if let Some(p) = self.players.get(&owner) {
            if kind == BuildingKind::WatchTower && p.has_tech(TechId::GuardTower) {
                hp += 120;
            }
            if kind == BuildingKind::StoneWall && p.has_tech(TechId::MediumWall) {
                hp += 180;
            }
            if p.has_tech(TechId::Architecture) {
                hp = (hp * 125) / 100;
            }
        }
        hp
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
        if !stats.walkable {
            for dy in 0..i32::from(stats.footprint) {
                for dx in 0..i32::from(stats.footprint) {
                    self.map
                        .set_blocked(TileCoord::new(tile.x + dx, tile.y + dy), true);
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
                train_queue: Vec::new(),
                attack_timer: 0,
                rally_point: None,
            },
        );
        id
    }

    fn spawn_resource(
        &mut self,
        kind: ResourceKind,
        sprite: SpriteId,
        tile: TileCoord,
        amount: u32,
        is_huntable: bool,
        owner: Option<PlayerId>,
    ) -> Option<EntityId> {
        let is_farm = sprite == SpriteId::ResourceFarmPlot;
        if !is_farm && !self.map.is_walkable(tile) {
            return None;
        }
        let id = self.alloc_id();
        if !is_farm && !is_huntable {
            self.map.set_blocked(tile, true);
        }
        self.resources.insert(
            id,
            ResourceNode {
                id,
                kind,
                sprite,
                tile,
                remaining: amount,
                is_huntable,
                owner,
            },
        );
        Some(id)
    }

    /// Checks whether a square `footprint x footprint` building can be placed at `tile`.
    #[must_use]
    pub fn can_place_building_footprint(&self, tile: TileCoord, footprint: u8) -> bool {
        for dy in 0..i32::from(footprint) {
            for dx in 0..i32::from(footprint) {
                let t = TileCoord::new(tile.x + dx, tile.y + dy);
                if !self.map.is_walkable(t) {
                    return false;
                }
                // Don't overlap existing walkable Farms either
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

    /// Checks whether `kind` can be placed at `tile` by `player_id`.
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

    /// Executes one authoritative lockstep turn.
    pub fn apply_turn(&mut self, commands: &[TurnCommand]) {
        if self.finished {
            return;
        }

        self.recent_events.clear();
        let mut sorted: Vec<TurnCommand> = commands.to_vec();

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
                        if u.kind == UnitKind::Priest {
                            let path = self.map.find_path(u.pos.to_tile(), target_tile);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.order = UnitOrder::Convert {
                                    target_id: *target_id,
                                    progress: 0,
                                };
                                u_mut.path = path;
                            }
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
            PlayerCommand::HealOrConvert {
                priest_ids,
                target_id,
            } => {
                let Some(target_u) = self.units.get(target_id).cloned() else {
                    return;
                };
                let is_enemy = self.are_enemies(player_id, target_u.owner);
                let target_tile = target_u.pos.to_tile();
                for &pid in priest_ids {
                    if let Some(u) = self.units.get(&pid)
                        && u.owner == player_id
                        && u.kind == UnitKind::Priest
                    {
                        let path = self.map.find_path(u.pos.to_tile(), target_tile);
                        if let Some(u_mut) = self.units.get_mut(&pid) {
                            u_mut.order = if is_enemy {
                                UnitOrder::Convert {
                                    target_id: *target_id,
                                    progress: 0,
                                }
                            } else {
                                UnitOrder::Heal {
                                    target_id: *target_id,
                                }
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
                if self.player_population(player_id) >= self.player_pop_capacity(player_id) {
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
            PlayerCommand::RepairBuilding {
                builder_ids,
                building_id,
            } => {
                let Some(b) = self.buildings.get(building_id) else {
                    return;
                };
                if b.owner != player_id || b.hp >= b.max_hp {
                    return;
                }
                let bcenter = b.center().to_tile();
                for &uid in builder_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                        && u.kind == UnitKind::Villager
                    {
                        let path = self.map.find_path(u.pos.to_tile(), bcenter);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Repair {
                                building_id: *building_id,
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::ResearchTech { building_id, tech } => {
                let Some(b) = self.buildings.get(building_id) else {
                    return;
                };
                let tstats = tech_stats(*tech);
                if b.owner != player_id || !b.is_complete() || b.kind != tstats.building {
                    return;
                }
                let btile = b.tile;
                let researched = if let Some(player) = self.players.get_mut(&player_id)
                    && !player.has_tech(*tech)
                    && player.age >= tstats.required_age
                    && player.deduct(tstats.cost)
                {
                    player.techs.insert(*tech);
                    true
                } else {
                    false
                };
                if researched {
                    // Retroactively boost existing buildings for Architecture / GuardTower / MediumWall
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
                    self.emit_event(SoundId::AgeAdvance, btile, Some(player_id));
                }
            }
            PlayerCommand::MarketTrade { sell, buy, amount } => {
                if sell == buy || *amount == 0 {
                    return;
                }
                let has_market = self.buildings.values().any(|b| {
                    b.owner == player_id && b.kind == BuildingKind::Market && b.is_complete()
                });
                if !has_market {
                    return;
                }
                let qty = (*amount).clamp(50, 500);
                let traded = if let Some(p) = self.players.get_mut(&player_id) {
                    // Classic AoE Market: Sell 100 resource -> 75 Gold | Buy 100 resource -> 125 Gold
                    let cost_needed = if *sell == ResourceKind::Gold {
                        (qty * 125) / 100
                    } else {
                        qty
                    };
                    let gain = if *buy == ResourceKind::Gold {
                        (qty * 75) / 100
                    } else {
                        qty
                    };
                    let avail = match sell {
                        ResourceKind::Food => &mut p.food,
                        ResourceKind::Wood => &mut p.wood,
                        ResourceKind::Gold => &mut p.gold,
                        ResourceKind::Stone => &mut p.stone,
                    };
                    if *avail >= cost_needed {
                        *avail -= cost_needed;
                        match buy {
                            ResourceKind::Food => p.food = p.food.saturating_add(gain),
                            ResourceKind::Wood => p.wood = p.wood.saturating_add(gain),
                            ResourceKind::Gold => p.gold = p.gold.saturating_add(gain),
                            ResourceKind::Stone => p.stone = p.stone.saturating_add(gain),
                        }
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };
                if traded {
                    self.emit_event(SoundId::MarketTrade, TileCoord::new(0, 0), Some(player_id));
                }
            }
            PlayerCommand::SetRallyPoint { building_id, tile } => {
                if self.map.in_bounds(*tile)
                    && let Some(b) = self.buildings.get_mut(building_id)
                    && b.owner == player_id
                {
                    b.rally_point = Some(*tile);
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

    fn nearest_injured_ally(
        &self,
        owner: PlayerId,
        self_id: EntityId,
        from: FixedVec2,
        max_range: Fixed,
    ) -> Option<EntityId> {
        let my_team = self.players.get(&owner)?.team;
        self.units
            .values()
            .filter(|u| {
                u.id != self_id
                    && u.hp < u.max_hp
                    && self
                        .players
                        .get(&u.owner)
                        .is_some_and(|p| p.team == my_team)
            })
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

    fn gather_ticks_for(&self, owner: PlayerId, kind: ResourceKind, is_huntable: bool) -> u16 {
        let Some(p) = self.players.get(&owner) else {
            return BASE_GATHER_TICKS;
        };
        let fast = (is_huntable && p.has_tech(TechId::HuntingDogs))
            || (kind == ResourceKind::Wood && p.has_tech(TechId::Woodworking))
            || (kind == ResourceKind::Gold && p.has_tech(TechId::GoldMining))
            || (kind == ResourceKind::Stone && p.has_tech(TechId::StoneMining));
        if fast { 5 } else { BASE_GATHER_TICKS }
    }

    fn effective_unit_attack(&self, owner: PlayerId, kind: UnitKind) -> i32 {
        let mut atk = unit_stats(kind).attack;
        if let Some(p) = self.players.get(&owner)
            && p.has_tech(TechId::Toolworking)
            && unit_stats(kind).projectile.is_none()
            && kind != UnitKind::Priest
        {
            atk += 2;
        }
        atk
    }

    fn effective_unit_armor(&self, owner: PlayerId, kind: UnitKind) -> i32 {
        let mut arm = unit_stats(kind).armor;
        if let Some(p) = self.players.get(&owner) {
            if p.has_tech(TechId::LeatherArmor) {
                arm += 2;
            }
            if p.has_tech(TechId::BronzeShield) {
                arm += 2;
            }
        }
        arm
    }

    fn effective_unit_range(&self, owner: PlayerId, kind: UnitKind) -> Fixed {
        let mut r = unit_stats(kind).range;
        if kind == UnitKind::Bowman
            && self
                .players
                .get(&owner)
                .is_some_and(|p| p.has_tech(TechId::Woodworking))
        {
            r += Fixed::ONE;
        }
        r
    }

    fn step_tick(&mut self) {
        self.tick += 1;

        // 0. Gentle deterministic roaming for untouched wild Gazelles/Elephants
        if self.tick.is_multiple_of(50) {
            let hunt_ids: Vec<EntityId> = self
                .resources
                .values()
                .filter(|r| r.is_huntable)
                .map(|r| r.id)
                .collect();
            for hid in hunt_ids {
                let being_hunted = self.units.values().any(
                    |u| matches!(u.order, UnitOrder::Gather { resource_id } if resource_id == hid),
                );
                if !being_hunted && let Some(cur_tile) = self.resources.get(&hid).map(|r| r.tile) {
                    let dir = (self.rng.next_u32() % 4) as i32;
                    let (dx, dy) = match dir {
                        0 => (1, 0),
                        1 => (-1, 0),
                        2 => (0, 1),
                        _ => (0, -1),
                    };
                    let cand = TileCoord::new(cur_tile.x + dx, cur_tile.y + dy);
                    if self.map.is_walkable(cand)
                        && let Some(r) = self.resources.get_mut(&hid)
                    {
                        r.tile = cand;
                    }
                }
            }
        }

        // 1. Advance units
        let unit_ids: Vec<EntityId> = self.units.keys().copied().collect();
        let mut melee_damage_events: Vec<(EntityId, PlayerId, UnitKind, i32, TileCoord)> =
            Vec::new();
        let mut projectile_spawns = Vec::new();
        let mut build_progress_events: Vec<(EntityId, PlayerId, TileCoord, EntityId)> = Vec::new();
        let mut repair_events: Vec<(EntityId, TileCoord)> = Vec::new();
        let mut heal_events: Vec<(EntityId, i32, TileCoord, PlayerId)> = Vec::new();
        let mut convert_events: Vec<(EntityId, PlayerId, TileCoord)> = Vec::new();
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

            // Auto-heal for idle Priests; Auto-aggro for idle military
            if matches!(next_unit.order, UnitOrder::Idle) {
                if next_unit.kind == UnitKind::Priest {
                    if let Some(ally_id) =
                        self.nearest_injured_ally(next_unit.owner, uid, next_unit.pos, stats.range)
                    {
                        next_unit.order = UnitOrder::Heal { target_id: ally_id };
                    }
                } else if next_unit.kind != UnitKind::Villager {
                    let aggro_range = Fixed::from_int(i32::from(stats.line_of_sight));
                    if let Some(enemy_id) =
                        self.nearest_enemy_unit(next_unit.owner, next_unit.pos, aggro_range)
                    {
                        next_unit.order = UnitOrder::Attack {
                            target_id: enemy_id,
                        };
                    }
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
                    let Some((res_tile, res_sprite, res_huntable)) = self
                        .resources
                        .get(&resource_id)
                        .map(|r| (r.tile, r.sprite, r.is_huntable))
                    else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        next_unit.path.clear();
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let res_pos = FixedVec2::tile_center(res_tile);
                    let reach = if res_sprite == SpriteId::ResourceFish {
                        Fixed::from_milli(2_200)
                    } else {
                        Fixed::from_milli(1_850)
                    };
                    if next_unit.pos.distance(res_pos) > reach {
                        if next_unit.path.is_empty() {
                            next_unit.path = self.map.find_path(next_unit.pos.to_tile(), res_tile);
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                        next_unit.anim_state = UnitAnimState::Walk;
                    } else {
                        Self::face_toward(&mut next_unit, res_pos);
                        next_unit.anim_state = UnitAnimState::Gather;
                        if next_unit.action_timer == 0 {
                            let gt = self.gather_ticks_for(
                                next_unit.owner,
                                self.resources
                                    .get(&resource_id)
                                    .map_or(ResourceKind::Food, |r| r.kind),
                                res_huntable,
                            );
                            let gathered_kind = if let Some(res) =
                                self.resources.get_mut(&resource_id)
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
                                    if next_unit.carry_amount % 3 == 1 {
                                        let sfx = if res_sprite == SpriteId::ResourceFish {
                                            SoundId::FishSplash
                                        } else {
                                            SoundId::GatherChop
                                        };
                                        sound_events.push((sfx, res_tile, Some(next_unit.owner)));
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
                        let carried_kind = next_unit.carry_kind;
                        if let Some(rk) = carried_kind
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
                        } else if let Some(rk) = carried_kind
                            && let Some(next_res) = self
                                .resources
                                .values()
                                .filter(|r| r.kind == rk)
                                .min_by_key(|r| {
                                    (next_unit.pos.distance(FixedVec2::tile_center(r.tile)), r.id)
                                })
                                .filter(|r| {
                                    next_unit.pos.distance(FixedVec2::tile_center(r.tile))
                                        <= Fixed::from_int(10)
                                })
                                .map(|r| (r.id, r.tile))
                        {
                            // Auto-continue to adjacent tree/bush/mine of the same resource!
                            next_unit.path =
                                self.map.find_path(next_unit.pos.to_tile(), next_res.1);
                            next_unit.order = UnitOrder::Gather {
                                resource_id: next_res.0,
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
                        build_progress_events.push((
                            building_id,
                            next_unit.owner,
                            b_center.to_tile(),
                            uid,
                        ));
                        if self.tick.is_multiple_of(18) {
                            sound_events.push((
                                SoundId::BuildHammer,
                                b_center.to_tile(),
                                Some(next_unit.owner),
                            ));
                        }
                    }
                }
                UnitOrder::Repair { building_id } => {
                    let Some((b_center, b_footprint, needs_repair)) = self
                        .buildings
                        .get(&building_id)
                        .map(|b| (b.center(), b.footprint, b.hp < b.max_hp))
                    else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let reach = Fixed::from_milli(i64::from(b_footprint) * 750 + 1_500);
                    if !needs_repair {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if next_unit.pos.distance(b_center) > reach {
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
                        repair_events.push((building_id, b_center.to_tile()));
                        if self.tick.is_multiple_of(18) {
                            sound_events.push((
                                SoundId::BuildHammer,
                                b_center.to_tile(),
                                Some(next_unit.owner),
                            ));
                        }
                    }
                }
                UnitOrder::Heal { target_id } => {
                    let Some((tpos, needs_heal)) =
                        self.units.get(&target_id).map(|t| (t.pos, t.hp < t.max_hp))
                    else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    if !needs_heal {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if next_unit.pos.distance(tpos) <= stats.range {
                        next_unit.path.clear();
                        Self::face_toward(&mut next_unit, tpos);
                        next_unit.anim_state = UnitAnimState::Heal;
                        if next_unit.action_timer == 0 {
                            let heal_amt = if self
                                .players
                                .get(&next_unit.owner)
                                .is_some_and(|p| p.has_tech(TechId::Medicine))
                            {
                                10
                            } else {
                                5
                            };
                            heal_events.push((
                                target_id,
                                heal_amt,
                                tpos.to_tile(),
                                next_unit.owner,
                            ));
                            next_unit.action_timer = 16;
                        }
                    } else {
                        if next_unit.path.is_empty() {
                            next_unit.path =
                                self.map.find_path(next_unit.pos.to_tile(), tpos.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                        next_unit.anim_state = UnitAnimState::Walk;
                    }
                }
                UnitOrder::Convert {
                    target_id,
                    mut progress,
                } => {
                    let Some((tpos, still_enemy)) = self
                        .units
                        .get(&target_id)
                        .map(|t| (t.pos, self.are_enemies(next_unit.owner, t.owner)))
                    else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    if !still_enemy {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if next_unit.pos.distance(tpos) <= stats.range {
                        next_unit.path.clear();
                        Self::face_toward(&mut next_unit, tpos);
                        next_unit.anim_state = UnitAnimState::Convert;
                        if progress == 0 || progress % 30 == 0 {
                            sound_events.push((
                                SoundId::PriestConvert,
                                next_unit.pos.to_tile(),
                                Some(next_unit.owner),
                            ));
                        }
                        progress += 1;
                        let threshold = if self
                            .players
                            .get(&next_unit.owner)
                            .is_some_and(|p| p.has_tech(TechId::Medicine))
                        {
                            55
                        } else {
                            80
                        };
                        if progress >= threshold {
                            convert_events.push((target_id, next_unit.owner, tpos.to_tile()));
                            next_unit.order = UnitOrder::Idle;
                            next_unit.anim_state = UnitAnimState::Idle;
                        } else {
                            next_unit.order = UnitOrder::Convert {
                                target_id,
                                progress,
                            };
                        }
                    } else {
                        if next_unit.path.is_empty() || self.tick.is_multiple_of(12) {
                            next_unit.path =
                                self.map.find_path(next_unit.pos.to_tile(), tpos.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, stats.speed_per_tick);
                        next_unit.anim_state = UnitAnimState::Walk;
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
                    let extra_reach = self.buildings.get(&target_id).map_or(Fixed::ZERO, |b| {
                        Fixed::from_milli(i64::from(b.footprint) * 700)
                    });
                    let eff_range = self.effective_unit_range(next_unit.owner, next_unit.kind);
                    if next_unit.pos.distance(target_pos) <= eff_range + extra_reach {
                        next_unit.path.clear();
                        Self::face_toward(&mut next_unit, target_pos);
                        next_unit.anim_state = UnitAnimState::Attack;
                        if next_unit.action_timer == 0 {
                            let atk = self.effective_unit_attack(next_unit.owner, next_unit.kind);
                            if let Some(pkind) = stats.projectile {
                                projectile_spawns.push((
                                    next_unit.owner,
                                    next_unit.kind,
                                    pkind,
                                    next_unit.pos,
                                    target_id,
                                    target_pos,
                                    atk,
                                    stats.splash_radius.raw(),
                                ));
                                sound_events.push((
                                    SoundId::BowShoot,
                                    next_unit.pos.to_tile(),
                                    Some(next_unit.owner),
                                ));
                            } else {
                                melee_damage_events.push((
                                    target_id,
                                    next_unit.owner,
                                    next_unit.kind,
                                    atk,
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
                let dmg = if self
                    .players
                    .get(&owner)
                    .is_some_and(|p| p.has_tech(TechId::GuardTower))
                {
                    WATCH_TOWER_BASE_DAMAGE + 4
                } else {
                    WATCH_TOWER_BASE_DAMAGE
                };
                projectile_spawns.push((
                    owner,
                    UnitKind::Bowman,
                    ProjectileKind::Arrow,
                    center,
                    enemy_id,
                    epos,
                    dmg,
                    0,
                ));
                sound_events.push((SoundId::BowShoot, center.to_tile(), Some(owner)));
            }
        }

        // 3. Spawn projectiles
        for (owner, attacker_kind, kind, start, target_id, target_pos, damage, splash_radius) in
            projectile_spawns
        {
            let pid = self.alloc_id();
            self.projectiles.insert(
                pid,
                Projectile {
                    id: pid,
                    owner,
                    attacker_kind,
                    kind,
                    start,
                    pos: start,
                    target_id,
                    target_pos,
                    damage,
                    splash_radius,
                },
            );
        }

        // 4. Advance flying projectiles & apply impact / splash damage
        let proj_ids: Vec<EntityId> = self.projectiles.keys().copied().collect();
        let mut proj_hits: Vec<(EntityId, PlayerId, UnitKind, i32, TileCoord)> = Vec::new();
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
                let impact_tile = proj.target_pos.to_tile();
                if proj.kind == ProjectileKind::Boulder {
                    sound_events.push((SoundId::CatapultHit, impact_tile, Some(proj.owner)));
                }
                if proj.splash_radius > 0 {
                    let radius = Fixed::from_milli(proj.splash_radius);
                    for u in self.units.values() {
                        if self.are_enemies(proj.owner, u.owner)
                            && u.pos.distance(proj.target_pos) <= radius
                        {
                            proj_hits.push((
                                u.id,
                                proj.owner,
                                proj.attacker_kind,
                                proj.damage,
                                impact_tile,
                            ));
                        }
                    }
                    for b in self.buildings.values() {
                        if self.are_enemies(proj.owner, b.owner)
                            && b.center().distance(proj.target_pos)
                                <= radius + Fixed::from_milli(i64::from(b.footprint) * 600)
                        {
                            proj_hits.push((
                                b.id,
                                proj.owner,
                                proj.attacker_kind,
                                proj.damage,
                                impact_tile,
                            ));
                        }
                    }
                } else {
                    proj_hits.push((
                        proj.target_id,
                        proj.owner,
                        proj.attacker_kind,
                        proj.damage,
                        impact_tile,
                    ));
                }
                finished_projs.push(pid);
            } else {
                self.projectiles.insert(pid, proj);
            }
        }
        for pid in finished_projs {
            self.projectiles.remove(&pid);
        }

        // 5. Apply depleted resources (and remove expired Farm building if a Farm plot ran dry)
        for rid in depleted_resources {
            if let Some(res) = self.resources.remove(&rid) {
                if !res.is_huntable && res.sprite != SpriteId::ResourceFarmPlot {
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

        // 6. Apply construction progress & auto-activate Farms + Wonders on completion!
        let mut completed_farms: Vec<(PlayerId, TileCoord, EntityId)> = Vec::new();
        for (bid, owner, btile, builder_uid) in build_progress_events {
            let speed_mult = if self
                .players
                .get(&owner)
                .is_some_and(|p| p.has_tech(TechId::Architecture))
            {
                2
            } else {
                1
            };
            if let Some(b) = self.buildings.get_mut(&bid)
                && !b.is_complete()
            {
                b.build_progress = (b.build_progress + speed_mult).min(b.build_required);
                b.hp =
                    (b.max_hp * i32::from(b.build_progress) / i32::from(b.build_required)).max(15);
                if b.is_complete() {
                    let kind = b.kind;
                    let b_center_tile = b.center().to_tile();
                    sound_events.push((SoundId::BuildingComplete, btile, Some(owner)));
                    if kind == BuildingKind::Farm {
                        completed_farms.push((owner, b_center_tile, builder_uid));
                    } else if kind == BuildingKind::Wonder {
                        self.wonder_timers.insert(bid, WONDER_VICTORY_TICKS);
                        sound_events.push((SoundId::AgeAdvance, btile, Some(owner)));
                    }
                }
            }
        }
        for (owner, center_tile, builder_uid) in completed_farms {
            let farm_food = if self
                .players
                .get(&owner)
                .is_some_and(|p| p.has_tech(TechId::Domestication))
            {
                375
            } else {
                250
            };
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

        // 8. Apply Priest healing & conversions
        for (tid, amt, tile, owner) in heal_events {
            if let Some(u) = self.units.get_mut(&tid) {
                u.hp = (u.hp + amt).min(u.max_hp);
                sound_events.push((SoundId::PriestHeal, tile, Some(owner)));
            }
        }
        for (tid, new_owner, tile) in convert_events {
            if let Some(u) = self.units.get_mut(&tid) {
                u.owner = new_owner;
                u.order = UnitOrder::Idle;
                u.path.clear();
                sound_events.push((SoundId::AgeAdvance, tile, Some(new_owner)));
            }
        }

        // 9. Apply melee + projectile combat damage with counter-system bonuses
        for (target_id, attacker_owner, attacker_kind, raw_damage, hit_tile) in
            melee_damage_events.into_iter().chain(proj_hits)
        {
            if let Some((victim_owner, victim_kind)) =
                self.units.get(&target_id).map(|u| (u.owner, u.kind))
            {
                let armor = self.effective_unit_armor(victim_owner, victim_kind);
                let bonus = bonus_damage_vs_unit(attacker_kind, victim_kind);
                let dmg = (raw_damage + bonus - armor).max(1);
                if let Some(target_u) = self.units.get_mut(&target_id) {
                    target_u.hp -= dmg;
                    if target_u.hp <= 0 {
                        self.units.remove(&target_id);
                        sound_events.push((SoundId::UnitDeath, hit_tile, Some(victim_owner)));
                        if let Some(a) = self.players.get_mut(&attacker_owner) {
                            a.units_killed += 1;
                        }
                        if let Some(v) = self.players.get_mut(&victim_owner) {
                            v.units_lost += 1;
                        }
                    }
                }
            } else if let Some(target_b) = self.buildings.get_mut(&target_id) {
                let bonus = bonus_damage_vs_building(attacker_kind);
                target_b.hp -= (raw_damage + bonus).max(1);
                if target_b.hp <= 0 {
                    self.wonder_timers.remove(&target_id);
                    if let Some(b) = self.buildings.remove(&target_id) {
                        sound_events.push((SoundId::UnitDeath, hit_tile, Some(b.owner)));
                        if !building_stats(b.kind).walkable {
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
        }

        // 10. Advance unit training queues (with Rally Point dispatch!)
        let building_ids: Vec<EntityId> = self.buildings.keys().copied().collect();
        let mut spawns: Vec<(PlayerId, UnitKind, TileCoord, Option<TileCoord>)> = Vec::new();
        for bid in building_ids {
            if let Some(b) = self.buildings.get_mut(&bid)
                && b.is_complete()
                && let Some(front) = b.train_queue.first_mut()
            {
                if front.remaining_ticks <= 1 {
                    let kind = front.kind;
                    let owner = b.owner;
                    let rally = b.rally_point;
                    let spawn_tile = TileCoord::new(b.tile.x, b.tile.y + i32::from(b.footprint));
                    b.train_queue.remove(0);
                    spawns.push((owner, kind, spawn_tile, rally));
                    sound_events.push((SoundId::UnitTrained, spawn_tile, Some(owner)));
                } else {
                    front.remaining_ticks -= 1;
                }
            }
        }
        for (owner, kind, tile, rally) in spawns {
            let uid = self.spawn_unit(owner, kind, tile);
            if let Some(r_tile) = rally {
                let path = self.map.find_path(tile, r_tile);
                if let Some(u) = self.units.get_mut(&uid) {
                    u.order = UnitOrder::MoveTo { target: r_tile };
                    u.path = path;
                }
            }
        }

        // 11. Tick Wonder & Artifact Victory timers
        let mut wonder_winner: Option<u8> = None;
        let w_ids: Vec<EntityId> = self.wonder_timers.keys().copied().collect();
        for wid in w_ids {
            if let Some(rem) = self.wonder_timers.get_mut(&wid) {
                if *rem <= 1 {
                    if let Some(owner) = self.buildings.get(&wid).map(|b| b.owner)
                        && let Some(team) = self.players.get(&owner).map(|p| p.team)
                    {
                        wonder_winner = Some(team);
                    }
                } else {
                    *rem -= 1;
                }
            }
        }

        let mut artifact_winner: Option<u8> = None;
        let a_ids: Vec<EntityId> = self.artifacts.keys().copied().collect();
        for aid in a_ids {
            let Some(art_tile) = self.artifacts.get(&aid).map(|a| a.tile) else {
                continue;
            };
            let art_pos = FixedVec2::tile_center(art_tile);
            let mut nearby_teams: BTreeSet<u8> = BTreeSet::new();
            for u in self.units.values() {
                if u.pos.distance(art_pos) <= Fixed::from_int(3)
                    && let Some(team) = self.players.get(&u.owner).map(|p| p.team)
                {
                    nearby_teams.insert(team);
                }
            }
            if let Some(art) = self.artifacts.get_mut(&aid) {
                if nearby_teams.len() == 1 {
                    let holder = *nearby_teams.iter().next().unwrap();
                    if art.controller_team == Some(holder) {
                        art.hold_ticks += 1;
                        if art.hold_ticks >= ARTIFACT_VICTORY_TICKS {
                            artifact_winner = Some(holder);
                        }
                    } else {
                        art.controller_team = Some(holder);
                        art.hold_ticks = 1;
                    }
                } else if nearby_teams.len() > 1 {
                    art.controller_team = None;
                    art.hold_ticks = 0;
                } else if art.controller_team.is_some() {
                    art.hold_ticks += 1;
                    if art.hold_ticks >= ARTIFACT_VICTORY_TICKS {
                        artifact_winner = art.controller_team;
                    }
                }
            }
        }

        for (sound, tile, owner) in sound_events {
            self.emit_event(sound, tile, owner);
        }

        if let Some(win_team) = wonder_winner.or(artifact_winner) {
            self.finished = true;
            self.winner_team = Some(win_team);
            self.emit_event(SoundId::Victory, TileCoord::new(0, 0), None);
        } else {
            self.check_victory();
        }
    }

    fn face_toward(unit: &mut Unit, target: FixedVec2) {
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
            for &t in &p.techs {
                hasher.update(&[t as u8]);
            }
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
            hasher.update(&r.tile.x.to_le_bytes());
            hasher.update(&r.tile.y.to_le_bytes());
            hasher.update(&r.remaining.to_le_bytes());
        }

        for proj in self.projectiles.values() {
            hasher.update(&proj.id.to_le_bytes());
            hasher.update(&proj.pos.x.raw().to_le_bytes());
            hasher.update(&proj.pos.y.raw().to_le_bytes());
        }

        *hasher.finalize().as_bytes()
    }

    #[must_use]
    pub fn fog_for_player(&self, player_id: PlayerId) -> &[u8] {
        match self.players.get(&player_id) {
            Some(p) => self.fog.team_grid(p.team),
            None => &[],
        }
    }

    #[must_use]
    pub fn render_snapshot(&self) -> RenderSnapshot {
        self.render_snapshot_for(None)
    }

    #[must_use]
    pub fn render_snapshot_for(&self, viewer: Option<PlayerId>) -> RenderSnapshot {
        let viewer_team = viewer.and_then(|pid| self.players.get(&pid).map(|p| p.team));

        let players = self
            .players
            .values()
            .map(|p| {
                let has_market = self.buildings.values().any(|b| {
                    b.owner == p.player_id && b.kind == BuildingKind::Market && b.is_complete()
                });
                RenderPlayerHud {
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
                    techs: p.techs.iter().copied().collect(),
                    defeated: p.defeated,
                    score: p.score(),
                    units_killed: p.units_killed,
                    has_market,
                }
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
                carry_amount: u.carry_amount,
                facing_left: u.facing_left,
                anim_state: u.anim_state,
                is_idle: matches!(u.order, UnitOrder::Idle),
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
                    rally_point: b.rally_point,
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
                if r.is_huntable {
                    self.fog.visibility_at(vt, r.tile) == FOG_VISIBLE
                } else {
                    self.fog.visibility_at(vt, r.tile) >= FOG_EXPLORED
                }
            })
            .map(|r| RenderResource {
                id: r.id,
                kind: r.kind,
                sprite: r.sprite,
                tile: r.tile,
                remaining: r.remaining,
                is_huntable: r.is_huntable,
                owner: r.owner,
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
                kind: proj.kind,
                pos_x_milli: proj.pos.x.raw(),
                pos_y_milli: proj.pos.y.raw(),
                target_x_milli: proj.target_pos.x.raw(),
                target_y_milli: proj.target_pos.y.raw(),
            })
            .collect();

        let artifacts = self
            .artifacts
            .values()
            .filter(|a| {
                viewer_team.is_none_or(|vt| self.fog.visibility_at(vt, a.tile) >= FOG_EXPLORED)
            })
            .map(|a| RenderArtifact {
                id: a.id,
                tile: a.tile,
                controller_team: a.controller_team,
                remaining_secs: ARTIFACT_VICTORY_TICKS.saturating_sub(a.hold_ticks)
                    / SIM_TICKS_PER_SECOND,
            })
            .collect();

        let (wonder_countdown_team, wonder_remaining_secs) = self
            .wonder_timers
            .iter()
            .min_by_key(|&(_, rem)| *rem)
            .map_or((None, 0), |(wid, rem)| {
                let team = self
                    .buildings
                    .get(wid)
                    .and_then(|b| self.players.get(&b.owner))
                    .map(|p| p.team);
                (team, *rem / SIM_TICKS_PER_SECOND)
            });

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
            wonder_countdown_team,
            wonder_remaining_secs,
            players,
            units,
            buildings,
            resources,
            projectiles,
            artifacts,
            events,
        }
    }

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

//! Authoritative, 100% deterministic `SimWorld` and read-only `RenderSnapshot` DTO.
//!
//! Full AoE 1 (1997 / Rise of Rome) simulation:
//! - Configurable `MapType` (7 classic maps), `StartingAge` (Stone..PostIron), `StartingResources`
//!   (Default..Deathmatch), `VictoryCondition` (Standard, Conquest, Score, TimeLimit), `RevealMap`,
//!   `GameSpeed`, and 5-tier `AiDifficulty`.
//! - All 16 Civilization bonuses, 22 land & naval units, 17 buildings (incl. coastal Dock),
//!   75 technologies, Unit Stances, Attack-Move, Patrol, Transport Ships, Dock Trade,
//!   Diplomacy & Tribute, Building Repair, Priest Heal/Convert (incl. Monotheism),
//!   Wonder/Artifact victory timers, and battlefield Corpse death animations.

use std::collections::{BTreeMap, BTreeSet};

use aoe_protocol::lobby::{
    AiDifficulty, CivilizationId, GameSpeed, MapGeneratorStyle, MapSize, MapType, RevealMap,
    StartingAge, StartingResources, VictoryCondition,
};
use aoe_protocol::sim_types::{
    Age, BuildingKind, CheatAuditEntry, DiplomaticStance, EntityId, MatchInit, MatchPlayerSummary,
    MatchSummary, PlayerCommand, PlayerId, PlayerTimelinePoint, ResourceKind, StatsSample, TechId,
    TileCoord, TurnCommand, TurnNumber, UnitKind, UnitStance,
};
use rand_chacha::ChaCha8Rng;
use rand_core::{RngCore, SeedableRng};
use serde::{Deserialize, Serialize};

use crate::ai::compute_ai_commands;
use crate::data::{
    accepts_dropoff, building_stats, can_train, civ_allows_unit, civ_attack_cooldown,
    civ_building_cost, civ_unit_cost, civ_unit_max_hp, civ_unit_speed, damage_vs_building,
    next_age, resolve_class_damage, unit_accuracy_pct, unit_armor_for_class, unit_attack_classes,
    unit_attack_frame_delay_ticks, unit_base_armor, unit_conversion_resistance, unit_display_name,
    unit_stats, unit_upgrade_bonuses,
};
use crate::entity::{
    Artifact, Building, Corpse, PlayerState, Projectile, ResourceNode, RubbleMarker, Ruin,
    SimEvent, TrainQueueItem, Unit, UnitOrder,
};
use crate::fixed::{Fixed, FixedVec2};
use crate::fog::{FOG_EXPLORED, FOG_VISIBLE, FogOfWar};
use crate::ids::{ProjectileKind, SoundId, SpriteId, TileTypeId, UnitAnimState, VillagerRole};
use crate::map::IsoMap;
use crate::research::Research;

/// Simulation ticks executed per second (20 Hz).
pub const SIM_TICKS_PER_SECOND: u64 = 20;

const fn default_world_tech_ext() -> bool {
    true
}

/// Base ticks required for a villager/fishing boat to harvest 1 unit of resource.
const BASE_GATHER_TICKS: u16 = 8;

/// Projectile flight speed in milli-tiles per simulation tick.
const PROJECTILE_SPEED_PER_TICK: Fixed = Fixed::from_milli(440);

/// (damage, range in tiles, cooldown in ticks, projectile) from DAT units 79/199/69/278.
fn tower_stats(player: &PlayerState) -> (i32, u8, u16, ProjectileKind) {
    let (mut damage, mut range, cooldown, projectile) = if player.has_tech(TechId::BallistaTower) {
        (20, 7, 60, ProjectileKind::Bolt)
    } else if player.has_tech(TechId::GuardTower) {
        (6, 7, 30, ProjectileKind::Arrow)
    } else if player.has_tech(TechId::SentryTower) {
        (4, 6, 30, ProjectileKind::Arrow)
    } else {
        (3, 5, 30, ProjectileKind::Arrow)
    };
    if player.has_tech(TechId::Alchemy) {
        damage += 1;
    }
    // EMPIRES.DAT effects 106/32/109: Woodworking, Artisanship, Craftsmanship each add +1 Range to all Towers!
    for t in [
        TechId::Woodworking,
        TechId::Artisanship,
        TechId::Craftsmanship,
    ] {
        if player.has_tech(t) {
            range += 1;
        }
    }
    if player.civ == CivilizationId::Choson {
        range += 2;
    }
    (damage, range, cooldown, projectile)
}

/// Hold duration for Wonder Victory & 5-Artifact Victory: authentic AoE 1 2000 years (600s = 12_000 ticks at 20 Hz).
const WONDER_VICTORY_TICKS: u64 = 12_000;
const ARTIFACT_VICTORY_TICKS: u64 = 12_000;
/// Timeline sampling interval for Post-Game Score Curves (30s = 600 ticks).
const TIMELINE_SAMPLE_TICKS: u64 = 600;
/// Classic AoE 1 German taunt transcripts (`1..=25`).
pub const TAUNT_TEXTS: [&str; 25] = [
    "Ja.",
    "Nein.",
    "Ich brauche Nahrung.",
    "Ich brauche Holz.",
    "Ich brauche Gold.",
    "Ich brauche Stein.",
    "Ahh!",
    "Alle mal herhören!",
    "Ooh!",
    "Ich bin zurück in der Steinzeit.",
    "Hahaha!",
    "Bereit zum Kampf!",
    "Ich greife einen Feind an.",
    "Startet das Spiel endlich!",
    "Lass uns Frieden schließen.",
    "Feind gesichtet!",
    "Es ist gut, der König zu sein.",
    "Ein Mönch! Ich brauche einen Mönch!",
    "Du hast schon lange verloren.",
    "Meine Oma kämpft besser!",
    "Schöner Ort.",
    "Hört auf, mich anzugreifen!",
    "Überfall!",
    "Das wird ein kurzes Spiel.",
    "Wololo!",
];

/// Score Victory target & TimeLimit duration (30 minutes = 36_000 ticks at 20 Hz).
const SCORE_VICTORY_TARGET: u64 = 4_000;
const TIME_LIMIT_VICTORY_TICKS: u64 = 30 * 60 * SIM_TICKS_PER_SECOND;

/// Corpse decay duration (360 ticks = 18.0 seconds: death anim + rotting-to-skeleton decay + fade).
const CORPSE_DECAY_TICKS: u16 = 360;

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
    pub attack: i32,
    pub armor: i32,
    pub ranged_armor: i32,
    pub carrying: Option<ResourceKind>,
    pub carry_amount: u16,
    pub facing_left: bool,
    pub facing_dir: u8,
    pub anim_state: UnitAnimState,
    pub villager_role: VillagerRole,
    pub stance: UnitStance,
    pub passengers: u8,
    pub is_idle: bool,
    #[serde(default)]
    pub is_returning: bool,
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub upgrade_tier: u8,
    #[serde(default)]
    pub faith: u16,
    /// Configured cargo resource for `TradeBoat` Dock-to-Dock routes.
    #[serde(default = "default_render_trade_res")]
    pub trade_resource: ResourceKind,
    /// Onboard gold currently carried back to home dock by a `TradeBoat`.
    #[serde(default)]
    pub trade_gold: u32,
    /// Milliseconds between attacks (`attack_cooldown_ticks * 50`).
    #[serde(default)]
    pub reload_ms: u32,
    /// Effective attack/heal/convert range in milli-tiles.
    #[serde(default)]
    pub range_milli: i64,
    /// Effective movement speed in milli-tiles per second (`speed_per_tick * 20`).
    #[serde(default)]
    pub speed_milli: i64,
    #[serde(default)]
    pub attack_elapsed_ms: u32,
    #[serde(default)]
    pub attack_cooldown_ms: u32,
    /// Effective walk speed relative to the unit's base speed (`1000` = `1.0x`), for `EMPIRES.DAT` `F61` stride scaling.
    #[serde(default = "default_walk_speed_ratio")]
    pub walk_speed_ratio_milli: u16,
}

const fn default_walk_speed_ratio() -> u16 {
    1_000
}

const fn default_render_trade_res() -> ResourceKind {
    ResourceKind::Wood
}

/// Read-only render record for a fading fallen unit playing its death animation.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderCorpse {
    pub elapsed_ms: u32,
    pub upgrade_tier: u8,
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: UnitKind,
    pub sprite: SpriteId,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub facing_left: bool,
    pub progress_pct: u8,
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
    #[serde(default)]
    pub train_queue: Vec<UnitKind>,
    #[serde(default)]
    pub research: Option<crate::research::ResearchOrder>,
    pub rally_point: Option<TileCoord>,
    pub owner_age: u8,
    #[serde(default)]
    pub upgrade_tier: u8,
}

/// Read-only render record for a resource node (berries, trees, gold, stone, hunt, fish, farm).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderResource {
    pub id: EntityId,
    pub kind: ResourceKind,
    pub sprite: SpriteId,
    pub tile: TileCoord,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub remaining: u32,
    pub is_huntable: bool,
    pub hp: i32,
    pub max_hp: i32,
    pub alive: bool,
    pub facing_dir: u8,
    pub anim_state: u8,
    pub owner: Option<PlayerId>,
}

/// Read-only render record for an in-flight projectile.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderProjectile {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: ProjectileKind,
    #[serde(default)]
    pub start_x_milli: i64,
    #[serde(default)]
    pub start_y_milli: i64,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub target_x_milli: i64,
    pub target_y_milli: i64,
    #[serde(default)]
    pub flaming: bool,
}

/// Read-only render record for a map Artifact objective.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderArtifact {
    pub id: EntityId,
    pub tile: TileCoord,
    #[serde(default)]
    pub pos_x_milli: i64,
    #[serde(default)]
    pub pos_y_milli: i64,
    #[serde(default)]
    pub owner: Option<PlayerId>,
    pub controller_team: Option<u8>,
    pub remaining_secs: u64,
    #[serde(default)]
    pub facing_dir: u8,
    #[serde(default)]
    pub moving: bool,
    #[serde(default)]
    pub aboard_transport_id: Option<EntityId>,
}

/// Read-only render record for a capturable Ancient Ruin objective.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderRuin {
    pub id: EntityId,
    pub tile: TileCoord,
    #[serde(default)]
    pub owner: Option<PlayerId>,
    pub controller_team: Option<u8>,
}

/// Read-only render record for walkable building debris (`Rubble_1x1/2x2/3x3`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderRubble {
    pub id: EntityId,
    pub tile: TileCoord,
    pub footprint: u8,
}

/// Read-only player HUD summary.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[allow(clippy::struct_excessive_bools)]
pub struct RenderPlayerHud {
    pub player_id: PlayerId,
    pub username: String,
    #[serde(default)]
    pub color_id: u8,
    pub color_rgb: [u8; 3],
    pub team: u8,
    pub civ: CivilizationId,
    pub is_ai: bool,
    pub ai_difficulty: AiDifficulty,
    pub age: Age,
    pub food: u32,
    pub wood: u32,
    pub gold: u32,
    pub stone: u32,
    pub pop_current: u16,
    pub pop_capacity: u16,
    pub pop_limit: u16,
    pub techs: Vec<TechId>,
    pub diplomacy: BTreeMap<PlayerId, DiplomaticStance>,
    pub defeated: bool,
    pub score: u64,
    pub units_killed: u32,
    pub has_market: bool,
    pub workers_food: u16,
    pub workers_wood: u16,
    pub workers_gold: u16,
    pub workers_stone: u16,
    pub workers_idle: u16,
    pub auto_reseed_farms: bool,
    pub cheats_count: u32,
    pub god_mode: bool,
    pub steroids_mode: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderFlare {
    pub player_id: PlayerId,
    pub tile: TileCoord,
    pub remaining_ticks: u16,
}

/// Complete read-only render snapshot exported across the FFI/GDExtension boundary.
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderSnapshot {
    #[serde(default)]
    pub scenario_goal: crate::skirmish::Goal,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub scenario_triggers: Vec<crate::skirmish::Trigger>,
    pub tick: u64,
    pub turn: TurnNumber,
    pub elapsed_secs: u64,
    pub map_width: u16,
    pub map_height: u16,
    pub map_type: MapType,
    pub victory: VictoryCondition,
    pub reveal_map: RevealMap,
    pub game_speed: GameSpeed,
    pub cheats_enabled: bool,
    pub auto_reseed_allowed: bool,
    pub map_generator: MapGeneratorStyle,
    #[serde(default)]
    pub fixed_positions: bool,
    #[serde(default = "default_world_tech_ext")]
    pub extended_techs: bool,
    #[serde(default = "default_world_tech_ext")]
    pub ror_techs: bool,
    #[serde(default = "default_world_tech_ext")]
    pub custom_techs: bool,
    pub speed_cheat_mult: u8,
    pub state_hash: [u8; 32],
    pub finished: bool,
    pub winner_team: Option<u8>,
    pub wonder_countdown_team: Option<u8>,
    pub wonder_remaining_secs: u64,
    #[serde(default)]
    pub artifact_victory_team: Option<u8>,
    #[serde(default)]
    pub artifact_remaining_secs: u64,
    #[serde(default)]
    pub artifact_total: u8,
    #[serde(default)]
    pub artifact_held_by_leader: u8,
    #[serde(default)]
    pub artifact_leader_team: Option<u8>,
    #[serde(default)]
    pub ruins_victory_team: Option<u8>,
    #[serde(default)]
    pub ruins_remaining_secs: u64,
    #[serde(default)]
    pub ruins_total: u8,
    #[serde(default)]
    pub full_tech_tree: bool,
    pub players: Vec<RenderPlayerHud>,
    pub units: Vec<RenderUnit>,
    pub corpses: Vec<RenderCorpse>,
    pub buildings: Vec<RenderBuilding>,
    pub resources: Vec<RenderResource>,
    pub projectiles: Vec<RenderProjectile>,
    pub artifacts: Vec<RenderArtifact>,
    #[serde(default)]
    pub ruins: Vec<RenderRuin>,
    #[serde(default)]
    pub rubble: Vec<RenderRubble>,
    #[serde(default)]
    pub cliffs: Vec<TileCoord>,
    #[serde(default)]
    pub flares: Vec<RenderFlare>,
    pub events: Vec<SimEvent>,
    pub cheat_log: Vec<CheatAuditEntry>,
    pub chat_feed: Vec<String>,
    pub recent_taunts: Vec<(PlayerId, u8)>,
    pub summary: Option<MatchSummary>,
}

/// Deterministic RTS world state.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[allow(clippy::struct_excessive_bools)]
pub struct SimWorld {
    #[serde(default)]
    pub scenario_goal: crate::skirmish::Goal,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub scenario_triggers: Vec<crate::skirmish::Trigger>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub controllers: BTreeMap<PlayerId, crate::skirmish::AiController>,
    pub match_id: String,
    pub map_size: MapSize,
    pub map_type: MapType,
    pub pop_limit: u16,
    pub starting_age: StartingAge,
    pub starting_resources: StartingResources,
    pub victory: VictoryCondition,
    pub reveal_map: RevealMap,
    pub game_speed: GameSpeed,
    pub full_tech_tree: bool,
    pub cheats_enabled: bool,
    pub auto_reseed_allowed: bool,
    pub map_generator: MapGeneratorStyle,
    #[serde(default)]
    pub fixed_positions: bool,
    #[serde(default = "default_world_tech_ext")]
    pub extended_techs: bool,
    #[serde(default = "default_world_tech_ext")]
    pub ror_techs: bool,
    #[serde(default = "default_world_tech_ext")]
    pub custom_techs: bool,
    pub speed_cheat_mult: u8,
    pub ticks_per_turn: u8,
    pub tick: u64,
    pub turn: TurnNumber,
    pub map: IsoMap,
    pub fog: FogOfWar,
    pub players: BTreeMap<PlayerId, PlayerState>,
    pub ai_players: BTreeSet<PlayerId>,
    pub units: BTreeMap<EntityId, Unit>,
    pub corpses: BTreeMap<EntityId, Corpse>,
    pub buildings: BTreeMap<EntityId, Building>,
    /// Authentic AoE 1 Fog-of-War building memory: per team, frozen last-seen `RenderBuilding`
    /// snapshots updated ONLY while a building's tiles are inside active vision (`vis == 2`).
    #[serde(default)]
    pub remembered_buildings: BTreeMap<u8, BTreeMap<EntityId, RenderBuilding>>,
    pub resources: BTreeMap<EntityId, ResourceNode>,
    pub projectiles: BTreeMap<EntityId, Projectile>,
    pub artifacts: BTreeMap<EntityId, Artifact>,
    #[serde(default)]
    pub ruins: BTreeMap<EntityId, Ruin>,
    #[serde(default)]
    pub rubble: Vec<RubbleMarker>,
    #[serde(default)]
    pub flares: Vec<RenderFlare>,
    #[serde(default)]
    last_under_attack_tick: BTreeMap<PlayerId, u64>,
    pub wonder_timers: BTreeMap<EntityId, u64>,
    #[serde(default)]
    pub artifact_victory_team: Option<u8>,
    #[serde(default)]
    pub artifact_victory_ticks: u64,
    #[serde(default)]
    pub ruins_victory_team: Option<u8>,
    #[serde(default)]
    pub ruins_victory_ticks: u64,
    #[serde(default)]
    pub timeline: Vec<StatsSample>,
    pub recent_events: Vec<SimEvent>,
    pub cheat_log: Vec<CheatAuditEntry>,
    pub chat_feed: Vec<String>,
    pub recent_taunts: Vec<(PlayerId, u8)>,
    pub finished: bool,
    pub winner_team: Option<u8>,
    next_entity_id: EntityId,
    #[serde(skip, default = "default_sim_rng")]
    rng: ChaCha8Rng,
}

fn default_sim_rng() -> ChaCha8Rng {
    ChaCha8Rng::seed_from_u64(1997)
}

impl SimWorld {
    /// Initializes a deterministic match world from a server-issued `MatchInit`.
    #[must_use]
    pub fn new(init: &MatchInit) -> Self {
        Self::new_local(init, &crate::skirmish::LocalSetup::default())
    }

    #[must_use]
    pub fn new_local(init: &MatchInit, setup: &crate::skirmish::LocalSetup) -> Self {
        let mut rng = ChaCha8Rng::seed_from_u64(init.seed);
        let scenario = setup
            .map
            .as_ref()
            .filter(|m| m.valid() && m.slots() >= init.players.len());
        let map = match scenario {
            Some(m) => m.terrain_map(init.map_type),
            None => IsoMap::generate_with_style(
                init.map_size,
                init.map_type,
                init.map_generator,
                &mut rng,
            ),
        };
        let fog = FogOfWar::new(map.width, map.height);

        let mut world = Self {
            scenario_goal: scenario.map_or(crate::skirmish::Goal::Standard, |m| m.goal),
            scenario_triggers: scenario.map_or_else(Vec::new, |m| m.triggers.clone()),
            controllers: setup.controllers.clone(),
            match_id: init.match_id.clone(),
            map_size: init.map_size,
            map_type: init.map_type,
            pop_limit: init.pop_limit.clamp(25, 200),
            starting_age: init.starting_age,
            starting_resources: init.starting_resources,
            victory: init.victory,
            reveal_map: init.reveal_map,
            game_speed: init.game_speed,
            full_tech_tree: init.full_tech_tree,
            cheats_enabled: init.cheats_enabled,
            auto_reseed_allowed: init.auto_reseed_allowed,
            map_generator: init.map_generator,
            fixed_positions: init.fixed_positions,
            extended_techs: init.ror_techs || init.custom_techs || init.extended_techs,
            ror_techs: init.ror_techs,
            custom_techs: init.custom_techs,
            speed_cheat_mult: 1,
            ticks_per_turn: init.ticks_per_turn.max(1),
            tick: 0,
            turn: 0,
            map,
            fog,
            players: BTreeMap::new(),
            ai_players: BTreeSet::new(),
            units: BTreeMap::new(),
            corpses: BTreeMap::new(),
            buildings: BTreeMap::new(),
            remembered_buildings: BTreeMap::new(),
            resources: BTreeMap::new(),
            projectiles: BTreeMap::new(),
            artifacts: BTreeMap::new(),
            ruins: BTreeMap::new(),
            rubble: Vec::new(),
            flares: Vec::new(),
            last_under_attack_tick: BTreeMap::new(),
            wonder_timers: BTreeMap::new(),
            artifact_victory_team: None,
            artifact_victory_ticks: 0,
            ruins_victory_team: None,
            ruins_victory_ticks: 0,
            timeline: Vec::new(),
            recent_events: Vec::new(),
            cheat_log: Vec::new(),
            chat_feed: Vec::new(),
            recent_taunts: Vec::new(),
            finished: false,
            winner_team: None,
            next_entity_id: 1,
            rng,
        };

        let (start_age, unlock_all_techs) = match init.starting_age {
            StartingAge::Stone | StartingAge::Nomad => (Age::Stone, false),
            StartingAge::Tool => (Age::Tool, false),
            StartingAge::Bronze => (Age::Bronze, false),
            StartingAge::Iron => (Age::Iron, false),
            StartingAge::PostIron => (Age::Iron, true),
        };
        let (food, mut wood, gold, stone) = init.starting_resources.amounts();
        if init.starting_age == StartingAge::Nomad {
            wood = wood.max(200);
        }

        let mut spawns = world.map.player_spawn_points(init.players.len());
        if !init.fixed_positions && spawns.len() > 1 {
            let mut spawn_rng = ChaCha8Rng::seed_from_u64(init.seed ^ 0x51A0_F1ED);
            for i in (1..spawns.len()).rev() {
                let j = (spawn_rng.next_u32() as usize) % (i + 1);
                spawns.swap(i, j);
            }
        }
        for cfg in &init.players {
            world.fog.ensure_team(cfg.team);
            let mut techs = BTreeSet::new();
            if unlock_all_techs {
                for &t in &TechId::ALL {
                    if init.full_tech_tree || crate::data::civ_allows_tech(cfg.civ, t) {
                        techs.insert(t);
                    }
                }
            }
            let mut diplomacy = BTreeMap::new();
            for other in &init.players {
                let stance = if other.player_id == cfg.player_id || other.team == cfg.team {
                    DiplomaticStance::Ally
                } else {
                    DiplomaticStance::Enemy
                };
                diplomacy.insert(other.player_id, stance);
            }
            let pstate = PlayerState {
                player_id: cfg.player_id,
                user_id: cfg.user_id,
                username: cfg.username.clone(),
                color: cfg.color,
                team: cfg.team,
                civ: cfg.civ,
                is_ai: cfg.is_ai,
                ai_difficulty: cfg.ai_difficulty,
                age: start_age,
                food,
                wood,
                gold,
                stone,
                techs,
                diplomacy,
                defeated: false,
                units_killed: 0,
                units_lost: 0,
                resources_gathered: 0,
                food_gathered: 0,
                wood_gathered: 0,
                gold_gathered: 0,
                stone_gathered: 0,
                buildings_constructed: 0,
                buildings_razed: 0,
                units_converted: 0,
                peak_villagers: 3,
                peak_army: 0,
                tribute_sent: 0,
                tool_age_secs: if start_age >= Age::Tool {
                    Some(0)
                } else {
                    None
                },
                bronze_age_secs: if start_age >= Age::Bronze {
                    Some(0)
                } else {
                    None
                },
                iron_age_secs: if start_age >= Age::Iron {
                    Some(0)
                } else {
                    None
                },
                cheats_count: 0,
                auto_reseed_farms: init.auto_reseed_allowed,
                pop_bonus: 0,
                god_mode: false,
                steroids_mode: false,
                hoyohoyo_active: false,
                big_bertha_active: false,
                icbm_active: false,
                flying_dutchman_active: false,
                jack_be_nimble_active: false,
                dark_rain_active: false,
                upsidflintmobile_active: false,
                black_rider_active: false,
                medusa_active: false,
                gaia_active: false,
            };
            if cfg.is_ai {
                world.ai_players.insert(cfg.player_id);
            }
            world.players.insert(cfg.player_id, pstate);
        }

        if let Some(template) = scenario {
            template.populate(
                &mut world,
                init.players.iter().map(|p| p.player_id),
                init.starting_resources == StartingResources::Default,
            );
        } else if world.is_nomad() {
            // Nomad mode: generate all wild resources FIRST so scattered villagers never spawn inside forests!
            world.spawn_wild_resources_and_objectives();
            for cfg in &init.players {
                world.spawn_nomad_villagers(cfg.player_id);
            }
        } else {
            for (idx, cfg) in init.players.iter().enumerate() {
                if let Some(&spawn) = spawns.get(idx) {
                    world.spawn_starting_base(cfg.player_id, spawn);
                }
            }
            world.spawn_wild_resources_and_objectives();
        }

        // Apply initial RevealMap setting (`Explored` / `AllVisible`)
        let teams: BTreeSet<u8> = world.players.values().map(|p| p.team).collect();
        match world.reveal_map {
            RevealMap::Normal => {}
            RevealMap::Explored => {
                for t in teams {
                    world.fog.mark_all_explored(t);
                }
            }
            RevealMap::AllVisible => {
                for t in teams {
                    world.fog.mark_all_visible(t);
                }
            }
        }
        world.refresh_fog_of_war();
        world.record_timeline_sample();
        world
    }

    /// Enables or disables deterministic skirmish AI for `player_id`.
    pub fn set_player_ai(&mut self, player_id: PlayerId, enabled: bool) {
        if let Some(p) = self.players.get_mut(&player_id) {
            p.is_ai = enabled;
        }
        if enabled {
            self.ai_players.insert(player_id);
        } else {
            self.ai_players.remove(&player_id);
        }
    }

    /// Updates AI difficulty for `player_id`.
    pub fn set_player_ai_difficulty(&mut self, player_id: PlayerId, diff: AiDifficulty) {
        if let Some(p) = self.players.get_mut(&player_id) {
            p.ai_difficulty = diff;
        }
    }

    /// True when the match starts in Nomad mode (no starting Town Center, 3 scattered villagers).
    #[must_use]
    pub fn is_nomad(&self) -> bool {
        self.starting_age == StartingAge::Nomad
            || self.starting_resources == StartingResources::Nomad
    }

    pub(crate) fn shuffle_indices(&mut self, slice: &mut [usize]) {
        for i in (1..slice.len()).rev() {
            let j = (self.rng.next_u32() as usize) % (i + 1);
            slice.swap(i, j);
        }
    }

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
                Some(TileTypeId::ForestFloor | TileTypeId::Water | TileTypeId::Shallows) | None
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

    pub(crate) fn alloc_id(&mut self) -> EntityId {
        let id = self.next_entity_id;
        self.next_entity_id += 1;
        id
    }

    fn spawn_starting_base(&mut self, owner: PlayerId, center: TileCoord) {
        // Only ensure immediate TC footprint is dry so coastlines remain authentic!
        for dy in -3..=3 {
            for dx in -3..=3 {
                let t = TileCoord::new(center.x + dx, center.y + dy);
                if let Some(idx) = self.map.index(t)
                    && self.map.tiles[idx] == TileTypeId::Water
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
    fn spawn_wild_resources_and_objectives(&mut self) {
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
            if self.map.tile_at(t) == Some(TileTypeId::Water)
                && !self.resources.values().any(|r| r.tile == t)
            {
                let is_deep_water = (-1..=1).all(|dy| {
                    (-1..=1).all(|dx| {
                        self.map.tile_at(TileCoord::new(fx + dx, fy + dy))
                            == Some(TileTypeId::Water)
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
                    matches!(
                        self.map.tile_at(TileCoord::new(cx + dx, cy + dy)),
                        Some(TileTypeId::Water | TileTypeId::Shallows)
                    )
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

    #[must_use]
    pub fn effective_unit_max_hp(&self, owner: PlayerId, kind: UnitKind) -> i32 {
        let base = unit_stats(kind).max_hp;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let upg = unit_upgrade_bonuses(kind, &p.techs);
        let mut hp = civ_unit_max_hp(p.civ, kind, base + upg.hp_bonus);
        if kind == UnitKind::Swordsman && p.civ == CivilizationId::Choson && upg.tier >= 2 {
            hp += 80;
        }
        if kind == UnitKind::Villager && p.has_tech(TechId::Jihad) {
            hp += 40;
        }
        if p.has_tech(TechId::Nobility)
            && matches!(
                kind,
                UnitKind::Scout
                    | UnitKind::Cavalry
                    | UnitKind::CamelRider
                    | UnitKind::Chariot
                    | UnitKind::ChariotArcher
                    | UnitKind::HorseArcher
            )
        {
            hp = (hp * 115) / 100;
        }
        if kind == UnitKind::Priest {
            if p.has_tech(TechId::Mysticism) {
                hp *= 2;
            }
            if p.hoyohoyo_active {
                hp = hp.max(600);
            }
        }
        hp
    }

    #[must_use]
    pub fn effective_unit_speed(&self, owner: PlayerId, kind: UnitKind) -> Fixed {
        let base = unit_stats(kind).speed_per_tick;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let upg = unit_upgrade_bonuses(kind, &p.techs);
        let with_upg = Fixed::from_milli(base.raw() + upg.speed_milli_bonus);
        let mut spd = civ_unit_speed(p.civ, kind, with_upg);
        if kind == UnitKind::Villager && p.has_tech(TechId::Wheel) {
            spd = Fixed::from_milli(spd.raw() + 35);
        }
        if kind == UnitKind::Villager && p.has_tech(TechId::Jihad) {
            spd = Fixed::from_milli(spd.raw() + 15);
        }
        if kind == UnitKind::Hoplite && p.has_tech(TechId::Aristocracy) {
            spd = Fixed::from_milli(spd.raw() + 13);
        }
        if kind == UnitKind::Priest && p.has_tech(TechId::Polytheism) {
            spd = Fixed::from_milli((spd.raw() * 140) / 100);
        }
        if kind == UnitKind::Priest && p.hoyohoyo_active {
            spd = Fixed::from_milli((spd.raw() * 300) / 100);
        }
        if kind == UnitKind::ChariotArcher && p.upsidflintmobile_active {
            spd = Fixed::from_milli((spd.raw() * 250) / 100);
        }
        spd
    }

    #[must_use]
    pub fn effective_unit_cooldown(&self, owner: PlayerId, kind: UnitKind) -> u16 {
        let base = unit_stats(kind).attack_cooldown_ticks;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let upgraded = unit_upgrade_bonuses(kind, &p.techs)
            .cooldown
            .unwrap_or(base);
        let mut cd = civ_attack_cooldown(p.civ, kind, upgraded).max(4);
        if kind == UnitKind::ChariotArcher && p.upsidflintmobile_active {
            cd = (cd / 2).max(4);
        }
        cd
    }

    fn effective_transport_capacity(&self, owner: PlayerId, kind: UnitKind) -> usize {
        let base = unit_stats(kind).transport_capacity;
        let bonus = self
            .players
            .get(&owner)
            .map_or(0, |p| unit_upgrade_bonuses(kind, &p.techs).transport_bonus);
        usize::from(base.saturating_add(bonus))
    }

    fn effective_carry_capacity(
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
                    3 * u16::from(p.civ == CivilizationId::Phoenician)
                        + 2 * [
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

    #[must_use]
    pub fn effective_unit_los(&self, owner: PlayerId, kind: UnitKind) -> u8 {
        let base = unit_stats(kind).line_of_sight;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let upgrade = unit_upgrade_bonuses(kind, &p.techs);
        let range_bonus = self.effective_unit_range(owner, kind).raw()
            - unit_stats(kind).range.raw()
            - upgrade.range_milli_bonus;
        let scout_age_los = if kind == UnitKind::Scout {
            // EMPIRES.DAT effects 95/96/97: Scout gets +2 LOS on Tool, Bronze, and Iron Age!
            (p.age as u8) * 2
        } else {
            0
        };
        base + upgrade.los_bonus
            + scout_age_los
            + (range_bonus.max(0) / 1000) as u8
            + if p.civ == CivilizationId::Macedonian {
                2
            } else {
                0
            }
    }

    /// Picks a clean open-water tile strictly outside a Dock's footprint so trained ships always
    /// launch visibly floating in water rather than overlapping the beach or dock structure.
    fn find_dock_ship_spawn(&self, dock_tile: TileCoord, footprint: u8) -> TileCoord {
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
                    if tt == Some(TileTypeId::Water) {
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

    fn effective_building_max_hp(&self, owner: PlayerId, kind: BuildingKind) -> i32 {
        let mut hp = building_stats(kind).max_hp;
        if let Some(p) = self.players.get(&owner) {
            if kind == BuildingKind::WatchTower {
                // EMPIRES.DAT units 79/199/69/278: Watch=100, Sentry=150, Guard/Ballista=200 (independent of Alchemy!)
                hp = if p.has_tech(TechId::BallistaTower) || p.has_tech(TechId::GuardTower) {
                    200
                } else if p.has_tech(TechId::SentryTower) {
                    150
                } else {
                    100
                };
                if p.civ == CivilizationId::Babylonian {
                    hp *= 2;
                }
            }
            if kind == BuildingKind::StoneWall {
                if p.has_tech(TechId::MediumWall) {
                    hp += 100;
                }
                if p.has_tech(TechId::FortifiedWall) {
                    hp += 100;
                }
                if matches!(p.civ, CivilizationId::Babylonian | CivilizationId::Shang) {
                    hp *= 2;
                }
            }
            if p.has_tech(TechId::Architecture) {
                hp = (hp * 120) / 100;
            }
        }
        hp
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
        if !stats.walkable && !stats.coastal {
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

    /// Population currently used by `player_id` (including units embarked inside transports).
    /// With `TechId::Logistics`, Barracks units each occupy only 0.5 population (authentic RoR!).
    #[must_use]
    pub fn player_population(&self, player_id: PlayerId) -> u16 {
        let has_logistics = self
            .players
            .get(&player_id)
            .is_some_and(|p| p.has_tech(TechId::Logistics));
        let pop_units = |k: UnitKind| -> u16 {
            if has_logistics
                && matches!(
                    k,
                    UnitKind::Clubman | UnitKind::Axeman | UnitKind::Slinger | UnitKind::Swordsman
                )
            {
                1 // 0.5 pop in half-pop units
            } else {
                2 // 1.0 pop in half-pop units
            }
        };
        let mut half_pop: u32 = 0;
        for u in self.units.values().filter(|u| u.owner == player_id) {
            half_pop += u32::from(pop_units(u.kind));
            for pass in &u.passengers {
                half_pop += u32::from(pop_units(pass.kind));
            }
        }
        for b in self.buildings.values().filter(|b| b.owner == player_id) {
            for item in &b.train_queue {
                half_pop += u32::from(pop_units(item.kind));
            }
        }
        half_pop.div_ceil(2) as u16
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

    /// Executes one authoritative lockstep turn.
    pub fn apply_turn(&mut self, commands: &[TurnCommand]) {
        if self.finished {
            return;
        }

        self.recent_events.clear();
        self.recent_taunts.clear();
        let mut sorted: Vec<TurnCommand> = commands.to_vec();

        if !self.ai_players.is_empty() {
            let ai_ids: Vec<PlayerId> = self.ai_players.iter().copied().collect();
            for pid in ai_ids {
                let orders = compute_ai_commands(self, pid);
                if let Some(crate::skirmish::AiController::Classic(plan)) =
                    self.controllers.get_mut(&pid)
                    && plan.personality.is_some()
                {
                    if orders.iter().any(|tc| {
                        matches!(tc.command, PlayerCommand::AttackTarget { target_id, .. } if self.buildings.contains_key(&target_id))
                    }) {
                        plan.last_attack = Some(self.tick);
                    }
                    if orders.iter().any(|tc| {
                        matches!(tc.command, PlayerCommand::AttackTarget { target_id, .. } if self.units.contains_key(&target_id))
                    }) {
                        plan.last_response = Some(self.tick);
                    }
                }
                sorted.extend(orders);
            }
        }

        sorted.sort_by_key(|tc| tc.player_id);

        for tc in &sorted {
            self.execute_command(tc.player_id, &tc.command);
        }

        let steps = u16::from(self.ticks_per_turn) * u16::from(self.speed_cheat_mult.max(1));
        for _ in 0..steps {
            self.step_tick();
            if self.finished {
                break;
            }
        }

        self.refresh_fog_of_war();
        self.turn += 1;
    }

    fn refresh_fog_of_war(&mut self) {
        if self.reveal_map == RevealMap::AllVisible {
            let teams: BTreeSet<u8> = self.players.values().map(|p| p.team).collect();
            for t in teams {
                self.fog.mark_all_visible(t);
            }
            return;
        }

        self.fog.begin_frame();

        // Collect teams that share vision via Writing tech with allied players (bidirectional!)
        let mut team_shares: BTreeMap<PlayerId, Vec<u8>> = BTreeMap::new();
        for p in self.players.values() {
            let mut dst_teams = vec![p.team];
            for other in self.players.values() {
                if other.player_id == p.player_id || dst_teams.contains(&other.team) {
                    continue;
                }
                let allied = p.stance_toward(other.player_id) == DiplomaticStance::Ally
                    || other.stance_toward(p.player_id) == DiplomaticStance::Ally;
                if allied && (p.has_tech(TechId::Writing) || other.has_tech(TechId::Writing)) {
                    dst_teams.push(other.team);
                }
            }
            team_shares.insert(p.player_id, dst_teams);
        }

        for b in self.buildings.values() {
            // Unfinished building foundations must NOT reveal fog of war until completed!
            if !b.is_complete() {
                continue;
            }
            if let Some(teams) = team_shares.get(&b.owner) {
                let btile = b.center().to_tile();
                let elev_bonus = u8::from(self.map.elevation_at(btile) >= 2);
                let los = if b.kind == BuildingKind::WatchTower {
                    tower_stats(&self.players[&b.owner]).1 + 3
                } else {
                    building_stats(b.kind).line_of_sight
                }
                .saturating_add(elev_bonus);
                for &team in teams {
                    self.fog.reveal_circle(team, btile, los);
                }
            }
        }
        for u in self.units.values() {
            if let Some(teams) = team_shares.get(&u.owner) {
                let utile = u.pos.to_tile();
                let elev_bonus = u8::from(self.map.elevation_at(utile) >= 2);
                let los = self
                    .effective_unit_los(u.owner, u.kind)
                    .saturating_add(elev_bonus);
                for &team in teams {
                    self.fog.reveal_circle(team, utile, los);
                }
            }
        }
        for a in self.artifacts.values() {
            if a.aboard_transport_id.is_none()
                && let Some(owner_pid) = a.owner
                && let Some(teams) = team_shares.get(&owner_pid)
            {
                for &team in teams {
                    self.fog.reveal_circle(team, a.tile, 4);
                }
            }
        }

        // Authentic AoE 1 Fog-of-War building memory:
        // Update each team's remembered building snapshots ONLY while a building's footprint
        // is inside active vision (`vis == 2`); remove destroyed buildings ONLY when scouted again!
        let active_teams: BTreeSet<u8> = self.players.values().map(|p| p.team).collect();
        for team in active_teams {
            let mut live_updates: Vec<RenderBuilding> = Vec::new();
            for b in self.buildings.values() {
                if self.players.get(&b.owner).is_some_and(|p| p.team == team) {
                    continue;
                }
                if self.building_visible_to_team(team, b.tile, b.footprint) {
                    live_updates.push(self.build_render_building(b));
                }
            }
            let to_purge: Vec<EntityId> =
                self.remembered_buildings
                    .get(&team)
                    .map_or_else(Vec::new, |mem| {
                        mem.iter()
                            .filter(|&(bid, rb)| {
                                !self.buildings.contains_key(bid)
                                    && self.building_visible_to_team(team, rb.tile, rb.footprint)
                            })
                            .map(|(&bid, _)| bid)
                            .collect()
                    });
            let mem = self.remembered_buildings.entry(team).or_default();
            for rb in live_updates {
                mem.insert(rb.id, rb);
            }
            for bid in to_purge {
                mem.remove(&bid);
            }
        }
    }

    fn building_visible_to_team(&self, team: u8, tile: TileCoord, footprint: u8) -> bool {
        let fp = i32::from(footprint.max(1));
        for dy in 0..fp {
            for dx in 0..fp {
                if self
                    .fog
                    .visibility_at(team, TileCoord::new(tile.x + dx, tile.y + dy))
                    == FOG_VISIBLE
                {
                    return true;
                }
            }
        }
        false
    }

    fn build_render_building(&self, b: &Building) -> RenderBuilding {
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
                / u32::from(b.build_required.max(1))) as u8,
            queue_len: b.train_queue.len().min(255) as u8,
            train_percent,
            research: b.research,
            train_queue: b.train_queue.iter().map(|it| it.kind).collect(),
            rally_point: b.rally_point,
            owner_age: self.players.get(&b.owner).map_or(0, |p| p.age as u8),
            upgrade_tier: self.players.get(&b.owner).map_or(0, |p| match b.kind {
                BuildingKind::WatchTower => {
                    if p.has_tech(TechId::BallistaTower) {
                        3
                    } else if p.has_tech(TechId::GuardTower) {
                        2
                    } else {
                        u8::from(p.has_tech(TechId::SentryTower))
                    }
                }
                BuildingKind::StoneWall => {
                    if p.has_tech(TechId::FortifiedWall) {
                        2
                    } else {
                        u8::from(p.has_tech(TechId::MediumWall))
                    }
                }
                _ => 0,
            }),
        }
    }

    fn emit_event(&mut self, sound: SoundId, tile: TileCoord, owner: Option<PlayerId>) {
        if self.recent_events.len() < 32 {
            self.recent_events.push(SimEvent { sound, tile, owner });
        }
    }

    #[allow(clippy::too_many_lines)]
    fn execute_command(&mut self, player_id: PlayerId, cmd: &PlayerCommand) {
        if self.players.get(&player_id).is_none_or(|p| p.defeated) {
            return;
        }

        match cmd {
            PlayerCommand::MoveUnits { unit_ids, target } => {
                let clamped = self.map.clamp_tile(*target);
                let mut moved = false;
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        let naval = u.kind.is_naval();
                        let dest = if self.map.is_traversable(clamped, naval) {
                            clamped
                        } else {
                            self.map
                                .nearest_traversable(clamped, 12, naval)
                                .unwrap_or(clamped)
                        };
                        let path = self.map.find_path_mode(u.pos.to_tile(), dest, naval);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::MoveTo { target: dest };
                            u_mut.guard_pos = FixedVec2::tile_center(dest);
                            u_mut.path = path;
                            if u_mut.kind == UnitKind::Villager && u_mut.carry_amount == 0 {
                                u_mut.villager_role = VillagerRole::Default;
                            }
                            moved = true;
                        }
                    } else if let Some(art) = self.artifacts.get(&uid)
                        && art.owner == Some(player_id)
                        && art.aboard_transport_id.is_none()
                    {
                        let dest = if self.map.is_traversable(clamped, false) {
                            clamped
                        } else {
                            self.map
                                .nearest_traversable(clamped, 12, false)
                                .unwrap_or(clamped)
                        };
                        let path = self.map.find_path_mode(art.pos.to_tile(), dest, false);
                        if let Some(art_mut) = self.artifacts.get_mut(&uid) {
                            art_mut.target_tile = Some(dest);
                            art_mut.path = path;
                            art_mut.board_transport_id = None;
                            moved = true;
                        }
                    }
                }
                if moved {
                    self.emit_event(SoundId::UnitMove, clamped, Some(player_id));
                }
            }
            PlayerCommand::AttackMove { unit_ids, target } => {
                let clamped = self.map.clamp_tile(*target);
                let mut moved = false;
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                    {
                        let naval = u.kind.is_naval();
                        let dest = if self.map.is_traversable(clamped, naval) {
                            clamped
                        } else {
                            self.map
                                .nearest_traversable(clamped, 12, naval)
                                .unwrap_or(clamped)
                        };
                        let path = self.map.find_path_mode(u.pos.to_tile(), dest, naval);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::AttackMove { target: dest };
                            u_mut.guard_pos = FixedVec2::tile_center(dest);
                            u_mut.path = path;
                            moved = true;
                        }
                    }
                }
                if moved {
                    self.emit_event(SoundId::UnitMove, clamped, Some(player_id));
                }
            }
            PlayerCommand::Patrol { unit_ids, target } => {
                let clamped = self.map.clamp_tile(*target);
                let mut moved = false;
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                    {
                        let naval = u.kind.is_naval();
                        let dest = if self.map.is_traversable(clamped, naval) {
                            clamped
                        } else {
                            self.map
                                .nearest_traversable(clamped, 12, naval)
                                .unwrap_or(clamped)
                        };
                        let origin = u.pos.to_tile();
                        let path = self.map.find_path_mode(origin, dest, naval);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Patrol {
                                origin,
                                target: dest,
                                going_to_target: true,
                            };
                            u_mut.path = path;
                            moved = true;
                        }
                    }
                }
                if moved {
                    self.emit_event(SoundId::UnitMove, clamped, Some(player_id));
                }
            }
            PlayerCommand::SetUnitStance { unit_ids, stance } => {
                for &uid in unit_ids {
                    if let Some(u) = self.units.get_mut(&uid)
                        && u.owner == player_id
                    {
                        u.stance = *stance;
                        u.guard_pos = u.pos;
                    }
                }
            }
            PlayerCommand::GatherResource {
                unit_ids,
                resource_id,
            } => {
                let Some((res_tile, res_sprite, res_remaining, res_alive, res_huntable)) = self
                    .resources
                    .get(resource_id)
                    .map(|r| (r.tile, r.sprite, r.remaining, r.alive, r.is_huntable))
                else {
                    return;
                };
                // Authentic 1997 rule: dead animals with 0 meat (e.g. Lions) cannot be harvested.
                if !res_alive && res_remaining == 0 {
                    return;
                }
                // Fog-of-war anti-leak: never allow auto-gathering a hidden resource in unexplored
                // black shroud (or an invisible wild animal in fog) — simply walk to the nearest
                // reachable tile instead!
                let is_ai = self.players.get(&player_id).is_some_and(|p| p.is_ai);
                let revealed = is_ai
                    || self.players.get(&player_id).is_some_and(|p| {
                        let vis = self.fog.visibility_at(p.team, res_tile);
                        if res_huntable && res_alive {
                            vis == FOG_VISIBLE
                                || unit_ids.iter().any(|uid| {
                                    self.units.get(uid).is_some_and(|u| {
                                        u.owner == player_id
                                            && u.pos.distance(FixedVec2::tile_center(res_tile))
                                                <= Fixed::from_int(4)
                                    })
                                })
                        } else {
                            vis >= FOG_EXPLORED
                        }
                    });
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        if !revealed {
                            let naval = u.kind.is_naval();
                            let dest = self
                                .map
                                .nearest_traversable(res_tile, 12, naval)
                                .unwrap_or(res_tile);
                            let path = self.map.find_path_mode(u.pos.to_tile(), dest, naval);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.order = UnitOrder::MoveTo { target: dest };
                                u_mut.guard_pos = FixedVec2::tile_center(dest);
                                u_mut.path = path;
                            }
                            continue;
                        }
                        let valid_gatherer = (u.kind == UnitKind::Villager
                            && res_sprite != SpriteId::ResourceWhale)
                            || (u.kind == UnitKind::FishingBoat
                                && matches!(
                                    res_sprite,
                                    SpriteId::ResourceFish | SpriteId::ResourceWhale
                                ));
                        if !valid_gatherer {
                            continue;
                        }
                        let path =
                            self.map
                                .find_path_mode(u.pos.to_tile(), res_tile, u.kind.is_naval());
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Gather {
                                resource_id: *resource_id,
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::TradeWithDock { boat_ids, dock_id } => {
                let Some((dock_tile, dock_owner)) = self
                    .buildings
                    .get(dock_id)
                    .filter(|b| b.kind == BuildingKind::Dock && b.is_complete())
                    .map(|b| (b.center().to_tile(), b.owner))
                else {
                    return;
                };
                // Must trade with another player's dock or a second friendly dock; pick the nearest own dock as home.
                let ref_pos = self
                    .buildings
                    .get(dock_id)
                    .map_or(FixedVec2::tile_center(dock_tile), Building::center);
                let home_dock = self
                    .buildings
                    .values()
                    .filter(|b| {
                        b.owner == player_id
                            && b.kind == BuildingKind::Dock
                            && b.is_complete()
                            && b.id != *dock_id
                    })
                    .min_by_key(|b| (b.center().distance(ref_pos), b.id))
                    .map(|b| b.id);
                let Some(home_id) = home_dock else {
                    if dock_owner == player_id {
                        return;
                    }
                    return;
                };
                for &bid in boat_ids {
                    if let Some(u) = self.units.get(&bid)
                        && u.owner == player_id
                        && u.kind == UnitKind::TradeBoat
                    {
                        let trade_res = u.trade_resource;
                        let mut loaded_cargo = 0u32;
                        if let Some(p) = self.players.get_mut(&player_id) {
                            let stock = match trade_res {
                                ResourceKind::Food => &mut p.food,
                                ResourceKind::Stone => &mut p.stone,
                                ResourceKind::Wood | ResourceKind::Gold => &mut p.wood,
                            };
                            if *stock >= 20 {
                                *stock -= 20;
                                loaded_cargo = 20;
                            }
                        }
                        let path = self.map.find_path_mode(u.pos.to_tile(), dock_tile, true);
                        if let Some(u_mut) = self.units.get_mut(&bid) {
                            u_mut.order = UnitOrder::TradeDock {
                                home_dock_id: home_id,
                                target_dock_id: *dock_id,
                                carrying_gold: 0,
                                carrying_cargo: loaded_cargo,
                                going_to_target: true,
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::SetTradeResource { boat_ids, resource } => {
                if *resource == ResourceKind::Gold {
                    return;
                }
                for &bid in boat_ids {
                    if let Some(u) = self.units.get_mut(&bid)
                        && u.owner == player_id
                        && u.kind == UnitKind::TradeBoat
                    {
                        u.trade_resource = *resource;
                    }
                }
            }
            PlayerCommand::LoadTransport {
                unit_ids,
                transport_id,
            } => {
                let Some(t_tile) = self
                    .units
                    .get(transport_id)
                    .filter(|t| t.owner == player_id && t.kind == UnitKind::TransportShip)
                    .map(|t| t.pos.to_tile())
                else {
                    return;
                };
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                        && !u.kind.is_naval()
                    {
                        let shore = if self.map.is_walkable(t_tile) {
                            t_tile
                        } else {
                            self.map.nearest_walkable(t_tile, 8).unwrap_or(t_tile)
                        };
                        let path = self.map.find_path(u.pos.to_tile(), shore);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::BoardTransport {
                                transport_id: *transport_id,
                            };
                            u_mut.path = path;
                        }
                    } else if let Some(art) = self.artifacts.get(&uid)
                        && art.owner == Some(player_id)
                        && art.aboard_transport_id.is_none()
                    {
                        let shore = if self.map.is_walkable(t_tile) {
                            t_tile
                        } else {
                            self.map.nearest_walkable(t_tile, 8).unwrap_or(t_tile)
                        };
                        let path = self.map.find_path(art.pos.to_tile(), shore);
                        if let Some(art_mut) = self.artifacts.get_mut(&uid) {
                            art_mut.board_transport_id = Some(*transport_id);
                            art_mut.target_tile = Some(shore);
                            art_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::UnloadTransport {
                transport_id,
                target,
            } => {
                let clamped = self.map.clamp_tile(*target);
                if let Some(t) = self.units.get(transport_id)
                    && t.owner == player_id
                    && t.kind == UnitKind::TransportShip
                {
                    let path = self.map.find_path_mode(t.pos.to_tile(), clamped, true);
                    if let Some(t_mut) = self.units.get_mut(transport_id) {
                        t_mut.order = UnitOrder::UnloadAt { target: clamped };
                        t_mut.path = path;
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
                let is_ai = self.players.get(&player_id).is_some_and(|p| p.is_ai);
                let revealed = is_ai
                    || self.players.get(&player_id).is_some_and(|p| {
                        let vis = self.fog.visibility_at(p.team, target_tile);
                        if self.buildings.contains_key(target_id) {
                            vis >= FOG_EXPLORED
                        } else {
                            vis == FOG_VISIBLE
                        }
                    });
                for &uid in unit_ids {
                    if uid == *target_id {
                        continue;
                    }
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        if !revealed {
                            let naval = u.kind.is_naval();
                            let dest = self
                                .map
                                .nearest_traversable(target_tile, 12, naval)
                                .unwrap_or(target_tile);
                            let path = self.map.find_path_mode(u.pos.to_tile(), dest, naval);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.order = UnitOrder::MoveTo { target: dest };
                                u_mut.guard_pos = FixedVec2::tile_center(dest);
                                u_mut.path = path;
                            }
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
                        let path = self.map.find_path_mode(
                            u.pos.to_tile(),
                            target_tile,
                            u.kind.is_naval(),
                        );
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
                let (is_enemy, target_tile) = if let Some(tu) = self.units.get(target_id) {
                    let enemy = self.are_enemies(player_id, tu.owner);
                    if enemy && tu.kind == UnitKind::Priest {
                        let has_mono = self
                            .players
                            .get(&player_id)
                            .is_some_and(|p| p.has_tech(TechId::Monotheism));
                        if !has_mono {
                            return;
                        }
                    }
                    (enemy, tu.pos.to_tile())
                } else if let Some(tb) = self.buildings.get(target_id) {
                    let has_mono = self
                        .players
                        .get(&player_id)
                        .is_some_and(|p| p.has_tech(TechId::Monotheism));
                    if !has_mono
                        || matches!(tb.kind, BuildingKind::TownCenter | BuildingKind::Wonder)
                    {
                        return;
                    }
                    (self.are_enemies(player_id, tb.owner), tb.center().to_tile())
                } else {
                    return;
                };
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
                if b.owner != player_id
                    || !b.is_complete()
                    || b.research.is_some()
                    || !can_train(b.kind, *unit_kind)
                {
                    return;
                }
                let u_stats = unit_stats(*unit_kind);
                if self.player_population(player_id) >= self.player_pop_capacity(player_id) {
                    return;
                }
                let Some(player) = self.players.get_mut(&player_id) else {
                    return;
                };
                if player.age < u_stats.required_age
                    || crate::data::replaced_unit(*unit_kind, &player.techs).is_some()
                {
                    return;
                }
                if !self.full_tech_tree && !civ_allows_unit(player.civ, *unit_kind) {
                    return;
                }
                if let Some(req_tech) = u_stats.required_tech
                    && !player.has_tech(req_tech)
                {
                    return;
                }
                let cost = civ_unit_cost(player.civ, *unit_kind);
                if !player.deduct(cost) {
                    return;
                }
                let t_ticks = if player.steroids_mode {
                    1
                } else {
                    u_stats.train_ticks
                };
                if let Some(b_mut) = self.buildings.get_mut(building_id) {
                    b_mut.train_queue.push(TrainQueueItem {
                        kind: *unit_kind,
                        remaining_ticks: t_ticks,
                        total_ticks: t_ticks,
                    });
                }
            }
            PlayerCommand::CancelTrain {
                building_id,
                queue_index,
            } => {
                let idx = usize::from(*queue_index);
                let removed = self.buildings.get_mut(building_id).and_then(|b| {
                    if b.owner == player_id && idx < b.train_queue.len() {
                        Some(b.train_queue.remove(idx).kind)
                    } else {
                        None
                    }
                });
                if let Some(kind) = removed
                    && let Some(p) = self.players.get_mut(&player_id)
                {
                    let refund = civ_unit_cost(p.civ, kind);
                    p.food = p.food.saturating_add(refund.food);
                    p.wood = p.wood.saturating_add(refund.wood);
                    p.gold = p.gold.saturating_add(refund.gold);
                    p.stone = p.stone.saturating_add(refund.stone);
                }
            }
            PlayerCommand::ConstructBuilding {
                builder_ids,
                kind,
                tile,
                append,
            } => {
                if !self.can_place_building(player_id, *kind, *tile) {
                    return;
                }
                let Some(player) = self.players.get_mut(&player_id) else {
                    return;
                };
                let cost = civ_building_cost(player.civ, *kind);
                if !player.deduct(cost) {
                    return;
                }
                let bid = self.spawn_building(player_id, *kind, *tile, false);
                for &uid in builder_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id || u.kind != UnitKind::Villager {
                            continue;
                        }
                        let busy = !matches!(u.order, UnitOrder::Idle);
                        if *append && busy {
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut
                                    .queued_orders
                                    .push(UnitOrder::Build { building_id: bid });
                            }
                        } else {
                            let from = u.pos.to_tile();
                            let btarget =
                                self.building_walk_target_from(bid, from).unwrap_or(*tile);
                            let path = self.map.find_path(from, btarget);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.queued_orders.clear();
                                u_mut.order = UnitOrder::Build { building_id: bid };
                                u_mut.path = path;
                            }
                        }
                    }
                }
            }
            PlayerCommand::RepairBuilding {
                builder_ids,
                building_id,
                append,
            } => {
                let Some((b_owner, is_complete, hp, max_hp)) = self
                    .buildings
                    .get(building_id)
                    .map(|b| (b.owner, b.is_complete(), b.hp, b.max_hp))
                else {
                    return;
                };
                if b_owner != player_id || (is_complete && hp >= max_hp) {
                    return;
                }
                let target_order = if is_complete {
                    UnitOrder::Repair {
                        building_id: *building_id,
                    }
                } else {
                    UnitOrder::Build {
                        building_id: *building_id,
                    }
                };
                for &uid in builder_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                        && u.kind == UnitKind::Villager
                    {
                        let busy = !matches!(u.order, UnitOrder::Idle);
                        if *append && busy {
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.queued_orders.push(target_order.clone());
                            }
                        } else {
                            let from = u.pos.to_tile();
                            let btarget = self
                                .building_walk_target_from(*building_id, from)
                                .unwrap_or(TileCoord::new(0, 0));
                            let path = self.map.find_path(from, btarget);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.queued_orders.clear();
                                u_mut.order = target_order.clone();
                                u_mut.path = path;
                            }
                        }
                    }
                }
            }
            PlayerCommand::ResearchTech { building_id, tech } => {
                self.begin_research(player_id, *building_id, Research::Tech(*tech));
            }
            PlayerCommand::CancelResearch { building_id } => {
                self.cancel_research(player_id, *building_id);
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
                    let has_coinage = p.has_tech(TechId::Coinage);
                    let buy_pct = if has_coinage { 115 } else { 125 };
                    let sell_pct = if has_coinage { 85 } else { 75 };
                    let cost_needed = if *sell == ResourceKind::Gold {
                        (qty * buy_pct) / 100
                    } else {
                        qty
                    };
                    let gain = if *buy == ResourceKind::Gold {
                        (qty * sell_pct) / 100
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
            PlayerCommand::SendTribute {
                target_player,
                resource,
                amount,
            } => {
                if *target_player == player_id || *amount == 0 {
                    return;
                }
                if self.players.get(target_player).is_none_or(|p| p.defeated) {
                    return;
                }
                let qty = (*amount).clamp(50, 2000);
                let (fee_pct, paid) = if let Some(sender) = self.players.get_mut(&player_id) {
                    // Authentic EMPIRES.DAT Coinage (eff=30 A=46 D=0): eliminates 25% tribute tax -> 0%!
                    let fee = if sender.civ == CivilizationId::Palmyran
                        || sender.has_tech(TechId::Coinage)
                    {
                        0
                    } else {
                        25
                    };
                    let total_cost = qty + (qty * fee) / 100;
                    let avail = match resource {
                        ResourceKind::Food => &mut sender.food,
                        ResourceKind::Wood => &mut sender.wood,
                        ResourceKind::Gold => &mut sender.gold,
                        ResourceKind::Stone => &mut sender.stone,
                    };
                    if *avail >= total_cost {
                        *avail -= total_cost;
                        sender.tribute_sent = sender.tribute_sent.saturating_add(u64::from(qty));
                        (fee, true)
                    } else {
                        (fee, false)
                    }
                } else {
                    (25, false)
                };
                let _ = fee_pct;
                if paid && let Some(recv) = self.players.get_mut(target_player) {
                    match resource {
                        ResourceKind::Food => recv.food = recv.food.saturating_add(qty),
                        ResourceKind::Wood => recv.wood = recv.wood.saturating_add(qty),
                        ResourceKind::Gold => recv.gold = recv.gold.saturating_add(qty),
                        ResourceKind::Stone => recv.stone = recv.stone.saturating_add(qty),
                    }
                    self.emit_event(SoundId::Tribute, TileCoord::new(0, 0), Some(*target_player));
                }
            }
            PlayerCommand::SetDiplomacy {
                target_player,
                stance,
            } => {
                if *target_player == player_id || !self.players.contains_key(target_player) {
                    return;
                }
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.diplomacy.insert(*target_player, *stance);
                }
            }
            PlayerCommand::SetRallyPoint { building_id, tile } => {
                let clamped = self.map.clamp_tile(*tile);
                if let Some(b) = self.buildings.get_mut(building_id)
                    && b.owner == player_id
                {
                    b.rally_point = Some(clamped);
                }
            }
            PlayerCommand::AdvanceAge { building_id } => {
                if let Some((age, _)) = self.players.get(&player_id).and_then(|p| next_age(p.age)) {
                    self.begin_research(player_id, *building_id, Research::Advance(age));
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
                    } else if let Some(art) = self.artifacts.get_mut(&uid)
                        && art.owner == Some(player_id)
                    {
                        art.path.clear();
                        art.target_tile = None;
                        art.board_transport_id = None;
                        art.moving = false;
                    }
                }
            }
            PlayerCommand::DeleteEntities { entity_ids } => {
                for &eid in entity_ids {
                    if let Some(u) = self.units.get(&eid)
                        && u.owner == player_id
                    {
                        if let Some(removed) = self.units.remove(&eid) {
                            self.spawn_corpse(&removed);
                        }
                    } else if let Some(b) = self.buildings.get(&eid)
                        && b.owner == player_id
                    {
                        self.wonder_timers.remove(&eid);
                        if let Some(removed) = self.buildings.remove(&eid) {
                            self.unblock_building(&removed);
                        }
                    }
                }
                self.check_victory();
            }
            PlayerCommand::TriggerCheat { code } => {
                self.execute_cheat(player_id, code);
            }
            PlayerCommand::SetAutoReseedFarms { enabled } => {
                if self.auto_reseed_allowed
                    && let Some(p) = self.players.get_mut(&player_id)
                {
                    p.auto_reseed_farms = *enabled;
                }
            }
            PlayerCommand::ChatMessage { text } => {
                let clean: String = text.trim().chars().take(180).collect();
                if !clean.is_empty() {
                    let pname = self
                        .players
                        .get(&player_id)
                        .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());
                    self.push_chat(format!("{pname}: {clean}"));
                }
            }
            PlayerCommand::SendTaunt { taunt_id } => {
                if (1..=25).contains(taunt_id) {
                    let pname = self
                        .players
                        .get(&player_id)
                        .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());
                    let phrase = TAUNT_TEXTS[usize::from(*taunt_id - 1)];
                    self.recent_taunts.push((player_id, *taunt_id));
                    self.push_chat(format!("{pname}: ({taunt_id}) {phrase}"));
                }
            }
            PlayerCommand::SendFlare { tile } => {
                let clamped = self.map.clamp_tile(*tile);
                self.flares.push(RenderFlare {
                    player_id,
                    tile: clamped,
                    remaining_ticks: 160,
                });
                if self.flares.len() > 16 {
                    self.flares.remove(0);
                }
                let pname = self
                    .players
                    .get(&player_id)
                    .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());
                self.push_chat(format!(
                    "[Signal] {pname} markiert Position ({}, {})",
                    clamped.x, clamped.y
                ));
                self.emit_event(SoundId::Flare, clamped, Some(player_id));
            }
            PlayerCommand::Resign => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.defeated = true;
                }
                self.check_victory();
            }
        }
    }

    fn push_chat(&mut self, msg: String) {
        self.chat_feed.push(msg);
        if self.chat_feed.len() > 24 {
            let excess = self.chat_feed.len() - 24;
            self.chat_feed.drain(0..excess);
        }
    }

    fn player_tc_or_spawn(&self, player_id: PlayerId) -> TileCoord {
        if let Some(b) = self
            .buildings
            .values()
            .find(|b| b.owner == player_id && b.kind == BuildingKind::TownCenter)
        {
            return TileCoord::new(b.tile.x, b.tile.y + i32::from(b.footprint));
        }
        if let Some(u) = self.units.values().find(|u| u.owner == player_id) {
            return u.pos.to_tile();
        }
        TileCoord::new(
            i32::from(self.map.width) / 2,
            i32::from(self.map.height) / 2,
        )
    }

    /// Executes an Original 1997 or Modern cheat code deterministically and appends an audit record.
    #[allow(clippy::too_many_lines)]
    fn execute_cheat(&mut self, player_id: PlayerId, raw_code: &str) {
        let trimmed = raw_code.trim();
        if trimmed.is_empty() {
            return;
        }
        // Numeric 1..=25 in chat acts as classic AoE 1 voice taunt!
        if let Ok(taunt_num) = trimmed.parse::<u8>()
            && (1..=25).contains(&taunt_num)
        {
            let pname = self
                .players
                .get(&player_id)
                .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());
            self.recent_taunts.push((player_id, taunt_num));
            self.push_chat(format!("[Taunt #{taunt_num}] {pname}"));
            return;
        }

        let norm = trimmed.to_uppercase();
        let pname = self
            .players
            .get(&player_id)
            .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());

        if !self.cheats_enabled {
            self.push_chat(format!(
                "[System] Cheats sind in diesem Gefecht deaktiviert ({pname}: {norm})."
            ));
            return;
        }

        let tc_spot = self.player_tc_or_spawn(player_id);
        let outcome: Option<(&'static str, String)> = match norm.as_str() {
            // --- ORIGINAL 1997 AGE OF EMPIRES CHEATS ---
            "PEPPERONI PIZZA" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Food, 1000);
                }
                Some(("Original 1997", "+1000 Nahrung".to_string()))
            }
            "WOODSTOCK" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Wood, 1000);
                }
                Some(("Original 1997", "+1000 Holz".to_string()))
            }
            "COINAGE" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Gold, 1000);
                }
                Some(("Original 1997", "+1000 Gold".to_string()))
            }
            "QUARRY" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Stone, 1000);
                }
                Some(("Original 1997", "+1000 Stein".to_string()))
            }
            "REVEAL MAP" => {
                if let Some(team) = self.players.get(&player_id).map(|p| p.team) {
                    self.fog.mark_all_explored(team);
                }
                Some(("Original 1997", "Gesamte Karte erkundet".to_string()))
            }
            "NO FOG" => {
                self.reveal_map = RevealMap::AllVisible;
                let teams: BTreeSet<u8> = self.players.values().map(|p| p.team).collect();
                for t in teams {
                    self.fog.mark_all_visible(t);
                }
                Some(("Original 1997", "Nebel des Krieges entfernt".to_string()))
            }
            "STEROIDS" => {
                let active = if let Some(p) = self.players.get_mut(&player_id) {
                    p.steroids_mode = !p.steroids_mode;
                    p.steroids_mode
                } else {
                    false
                };
                Some((
                    "Original 1997",
                    if active {
                        "Sofort-Bau & Sofort-Ausbildung AN".to_string()
                    } else {
                        "Sofort-Bau & Sofort-Ausbildung AUS".to_string()
                    },
                ))
            }
            "BIGDADDY" => {
                self.spawn_unit(player_id, UnitKind::BigDaddy, tc_spot);
                Some((
                    "Original 1997",
                    "Raketen-Sportwagen (Winsett's Z) gespawnt!".to_string(),
                ))
            }
            "BIG MOMMA" | "BIGMOMMA" => {
                self.spawn_unit(player_id, UnitKind::BigMomma, tc_spot);
                Some((
                    "Original 1997",
                    "Weißer Raketen-Sportwagen (Big Momma) gespawnt!".to_string(),
                ))
            }
            "PHOTON MAN" => {
                self.spawn_unit(player_id, UnitKind::PhotonMan, tc_spot);
                Some((
                    "Original 1997",
                    "Laser-Raumfahrer (Photon Man) gespawnt!".to_string(),
                ))
            }
            "E=MC2 TROOPER" => {
                self.spawn_unit(player_id, UnitKind::NukeTrooper, tc_spot);
                Some((
                    "Original 1997",
                    "Nuklear-Trooper (E=MC2) gespawnt!".to_string(),
                ))
            }
            "STORM BILLY" | "STORMBILLY" => {
                self.spawn_unit(player_id, UnitKind::Stormbilly, tc_spot);
                Some((
                    "Rise of Rome",
                    "Laser-Roboter (Stormbilly) gespawnt!".to_string(),
                ))
            }
            "POW" => {
                self.spawn_unit(player_id, UnitKind::Pow, tc_spot);
                Some((
                    "Rise of Rome",
                    "Baby-Dreirad (POW) mit Schrotflinte gespawnt!".to_string(),
                ))
            }
            "CONVERT THIS!" | "CONVERT THIS" => {
                self.spawn_unit(player_id, UnitKind::SaintFrancis, tc_spot);
                Some((
                    "Rise of Rome",
                    "Saint Francis (Blitz-Priester) gespawnt!".to_string(),
                ))
            }
            "KING ARTHUR" => {
                self.spawn_unit(player_id, UnitKind::DragonBird, tc_spot);
                self.spawn_unit(player_id, UnitKind::DragonBird, tc_spot);
                Some((
                    "Rise of Rome",
                    "2x Fliegender Feuer-Drachenvogel (King Arthur) gespawnt!".to_string(),
                ))
            }
            "GRANTLINKSPENCE" => {
                self.spawn_unit(player_id, UnitKind::LaserBear, tc_spot);
                self.spawn_unit(player_id, UnitKind::LaserBear, tc_spot);
                Some((
                    "Rise of Rome",
                    "2x Tierkönig (Grantlinkspence) gespawnt!".to_string(),
                ))
            }
            "GAIA" => {
                let mut tamed = 0usize;
                let near_animals: Vec<(EntityId, TileCoord)> = self
                    .resources
                    .values()
                    .filter(|r| r.is_huntable && r.alive)
                    .take(6)
                    .map(|r| (r.id, r.tile))
                    .collect();
                for (rid, rtile) in near_animals {
                    self.resources.remove(&rid);
                    self.spawn_unit(player_id, UnitKind::LaserBear, rtile);
                    tamed += 1;
                }
                if tamed == 0 {
                    self.spawn_unit(player_id, UnitKind::LaserBear, tc_spot);
                    tamed = 1;
                }
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.gaia_active = true;
                }
                Some((
                    "Original 1997",
                    format!("Gaia! {tamed} Wildtiere gezähmt und übernommen!"),
                ))
            }
            "MEDUSA" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.medusa_active = true;
                }
                Some((
                    "Original 1997",
                    "Medusa aktiv: Dorfbewohner werden beim Tod zu Reiter -> Katapult!".to_string(),
                ))
            }
            "DARK RAIN" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.dark_rain_active = true;
                }
                Some((
                    "Original 1997",
                    "Dark Rain: Kompositbogenschützen +50% Schaden & +3 Reichweite!".to_string(),
                ))
            }
            "UPSIDFLINTMOBILE" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.upsidflintmobile_active = true;
                }
                Some((
                    "Original 1997",
                    "Upsidflintmobile: Streitwagen-Bogenschützen 2.5x Tempo & 2x Feuerrate!"
                        .to_string(),
                ))
            }
            "BLACK RIDER" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.black_rider_active = true;
                }
                for u in self.units.values_mut() {
                    if u.owner == player_id && u.kind == UnitKind::HorseArcher {
                        u.max_hp = u.max_hp.saturating_mul(2);
                        u.hp = u.max_hp;
                    }
                }
                Some((
                    "Original 1997",
                    "Black Rider: Ber. Bogenschützen 2x HP & werden beim Tod zum Katapult!"
                        .to_string(),
                ))
            }
            "JACK BE NIMBLE" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.jack_be_nimble_active = true;
                }
                Some((
                    "Original 1997",
                    "Jack Be Nimble: Katapulte schleudern Extra-Flächenschaden (+30%)!".to_string(),
                ))
            }
            "HOYOHOYO" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.hoyohoyo_active = true;
                }
                for u in self.units.values_mut() {
                    if u.owner == player_id && u.kind == UnitKind::Priest {
                        u.max_hp = u.max_hp.max(600);
                        u.hp = u.max_hp;
                    }
                }
                Some((
                    "Original 1997",
                    "Turbo-Priester (600 HP + 3x Tempo)".to_string(),
                ))
            }
            "BIG BERTHA" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.big_bertha_active = true;
                }
                Some((
                    "Original 1997",
                    "Super-Katapulte (+80% Schaden, +6 Reichweite)".to_string(),
                ))
            }
            "ICBM" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.icbm_active = true;
                }
                Some((
                    "Original 1997",
                    "Langstrecken-Ballisten (+40 Reichweite)".to_string(),
                ))
            }
            "FLYING DUTCHMAN" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.flying_dutchman_active = true;
                }
                Some((
                    "Original 1997",
                    "Kriegsschiffe können an Land fahren!".to_string(),
                ))
            }
            "DIEDIEDIE" | "HOME RUN" | "HOMERUN" => {
                let my_team = self.players.get(&player_id).map(|p| p.team);
                for p in self.players.values_mut() {
                    if Some(p.team) != my_team {
                        p.defeated = true;
                    }
                }
                Some(("Original 1997", "Sofortsieg ausgelöst!".to_string()))
            }
            "HARI KARI" | "RESIGN" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.defeated = true;
                }
                Some(("Original 1997", "Selbstaufgabe".to_string()))
            }
            "KILL1" | "KILL2" | "KILL3" | "KILL4" | "KILL5" | "KILL6" | "KILL7" | "KILL8" => {
                let slot = norm.as_bytes()[4] - b'1';
                if let Some(target) = self.players.get_mut(&slot) {
                    target.defeated = true;
                    let tname = target.username.clone();
                    Some(("Original 1997", format!("Spieler {tname} besiegt")))
                } else {
                    None
                }
            }
            // --- MODERN CHEATS ---
            "AGEUP" | "FASTAGE" => {
                let new_age = if let Some(p) = self.players.get_mut(&player_id)
                    && let Some((next, _)) = next_age(p.age)
                {
                    p.age = next;
                    Some(next)
                } else {
                    None
                };
                new_age.map(|a| ("Modern", format!("Sofort-Aufstieg in Zeitalter {a:?}")))
            }
            "GIFTALL" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Food, 2500);
                    p.grant_cheat_resource(ResourceKind::Wood, 2500);
                    p.grant_cheat_resource(ResourceKind::Gold, 2500);
                    p.grant_cheat_resource(ResourceKind::Stone, 2500);
                }
                Some(("Modern", "+2500 von allen 4 Rohstoffen".to_string()))
            }
            "MAXPOP" => {
                self.pop_limit = 200;
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.pop_bonus = p.pop_bonus.saturating_add(50);
                }
                Some(("Modern", "Bev.-Limit auf 200 & +50 Wohnraum".to_string()))
            }
            "GODMODE" => {
                let active = if let Some(p) = self.players.get_mut(&player_id) {
                    p.god_mode = !p.god_mode;
                    p.god_mode
                } else {
                    false
                };
                Some((
                    "Modern",
                    if active {
                        "Unverwundbarkeit AN".to_string()
                    } else {
                        "Unverwundbarkeit AUS".to_string()
                    },
                ))
            }
            "SPAWNARMY" => {
                for kind in [
                    UnitKind::Hoplite,
                    UnitKind::Hoplite,
                    UnitKind::Hoplite,
                    UnitKind::Hoplite,
                    UnitKind::CompositeBowman,
                    UnitKind::CompositeBowman,
                    UnitKind::CompositeBowman,
                    UnitKind::CompositeBowman,
                    UnitKind::WarElephant,
                    UnitKind::WarElephant,
                    UnitKind::Catapult,
                    UnitKind::Catapult,
                    UnitKind::Priest,
                    UnitKind::Priest,
                ] {
                    self.spawn_unit(player_id, kind, tc_spot);
                }
                Some(("Modern", "Elite-Armee (14 Einheiten) gespawnt".to_string()))
            }
            "SPEEDX4" => {
                self.speed_cheat_mult = if self.speed_cheat_mult > 1 { 1 } else { 4 };
                Some((
                    "Modern",
                    if self.speed_cheat_mult > 1 {
                        "4x Turbo-Simulation AN".to_string()
                    } else {
                        "4x Turbo-Simulation AUS".to_string()
                    },
                ))
            }
            "PEACE" => {
                let all_ids: Vec<PlayerId> = self.players.keys().copied().collect();
                for other in all_ids {
                    if other != player_id {
                        if let Some(p) = self.players.get_mut(&player_id) {
                            p.diplomacy.insert(other, DiplomaticStance::Ally);
                        }
                        if let Some(o) = self.players.get_mut(&other) {
                            o.diplomacy.insert(player_id, DiplomaticStance::Ally);
                        }
                    }
                }
                Some(("Modern", "Weltfrieden (alle auf Verbündet)".to_string()))
            }
            _ => None,
        };

        if let Some((category, effect)) = outcome {
            let match_seconds = (self.tick / SIM_TICKS_PER_SECOND) as u32;
            if let Some(p) = self.players.get_mut(&player_id) {
                p.cheats_count = p.cheats_count.saturating_add(1);
            }
            self.cheat_log.push(CheatAuditEntry {
                tick: self.tick,
                match_seconds,
                player_id,
                player_name: pname.clone(),
                code: norm.clone(),
                category: category.to_string(),
                effect: effect.clone(),
            });
            let mins = match_seconds / 60;
            let secs = match_seconds % 60;
            self.push_chat(format!(
                "[{mins:02}:{secs:02}] CHEAT ({category}) {pname}: {norm} -> {effect}"
            ));
            self.emit_event(SoundId::CheatActivated, tc_spot, Some(player_id));
            self.check_victory();
        } else {
            // Treat unknown non-cheat string as normal chat message
            self.push_chat(format!("{pname}: {trimmed}"));
        }
    }

    fn spawn_corpse(&mut self, unit: &Unit) {
        let cid = self.alloc_id();
        let duration = if unit.kind.is_naval() {
            150
        } else {
            CORPSE_DECAY_TICKS
        };
        self.corpses.insert(
            cid,
            Corpse {
                id: cid,
                owner: unit.owner,
                kind: unit.kind,
                sprite: SpriteId::from(unit.kind),
                pos: unit.pos,
                facing_left: unit.facing_left,
                remaining_ticks: duration,
                max_ticks: duration,
            },
        );
    }

    fn unblock_building(&mut self, b: &Building) {
        let stats = building_stats(b.kind);
        if !stats.walkable && !stats.coastal {
            for dy in 0..i32::from(b.footprint) {
                for dx in 0..i32::from(b.footprint) {
                    self.map
                        .set_blocked(TileCoord::new(b.tile.x + dx, b.tile.y + dy), false);
                }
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
        self.resources.get(&id).map(|r| r.pos)
    }

    const fn villager_role_for_resource(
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

    #[must_use]
    pub fn are_enemies(&self, p1: PlayerId, p2: PlayerId) -> bool {
        if p1 == p2 {
            return false;
        }
        match (self.players.get(&p1), self.players.get(&p2)) {
            (Some(a), Some(b)) => !b.defeated && a.stance_toward(p2) == DiplomaticStance::Enemy,
            _ => false,
        }
    }

    fn are_allies(&self, p1: PlayerId, p2: PlayerId) -> bool {
        if p1 == p2 {
            return true;
        }
        self.players
            .get(&p1)
            .is_some_and(|a| a.stance_toward(p2) == DiplomaticStance::Ally)
    }

    fn nearest_enemy_unit(
        &self,
        owner: PlayerId,
        from: FixedVec2,
        max_range: Fixed,
    ) -> Option<EntityId> {
        self.nearest_enemy_unit_in_band(owner, from, Fixed::ZERO, max_range)
    }

    fn nearest_enemy_unit_in_band(
        &self,
        owner: PlayerId,
        from: FixedVec2,
        min_range: Fixed,
        max_range: Fixed,
    ) -> Option<EntityId> {
        self.units
            .values()
            .filter(|u| self.are_enemies(owner, u.owner))
            .map(|u| (from.distance(u.pos), u.id))
            .filter(|&(d, _)| d >= min_range && d <= max_range)
            .min_by_key(|&(d, id)| (d, id))
            .map(|(_, id)| id)
    }

    #[inline]
    fn unit_min_range(kind: UnitKind) -> Fixed {
        if matches!(kind, UnitKind::Catapult | UnitKind::CatapultTrireme) {
            Fixed::from_milli(2_000) // Authentic 1997 AoE 1 siege minimum range (2 tiles)
        } else {
            Fixed::ZERO
        }
    }

    fn nearest_injured_ally(
        &self,
        owner: PlayerId,
        self_id: EntityId,
        from: FixedVec2,
        max_range: Fixed,
    ) -> Option<EntityId> {
        self.units
            .values()
            .filter(|u| u.id != self_id && u.hp < u.max_hp && self.are_allies(owner, u.owner))
            .map(|u| (from.distance(u.pos), u.id))
            .filter(|(d, _)| *d <= max_range)
            .min_by_key(|&(d, id)| (d, id))
            .map(|(_, id)| id)
    }

    /// Euclidean distance from `pos` to the nearest point on a building's `[tile, tile+fp]` AABB.
    fn building_edge_distance(pos: FixedVec2, tile: TileCoord, footprint: u8) -> Fixed {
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
    fn building_walk_target_from(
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

    fn building_walk_target(&self, building_id: EntityId) -> Option<TileCoord> {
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

    fn finish_research(&mut self, player_id: PlayerId, target: Research) -> Option<SoundId> {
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

    fn farm_yield(p: &PlayerState) -> u32 {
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

    fn gather_ticks_for(&self, owner: PlayerId, kind: ResourceKind, is_huntable: bool) -> u16 {
        let Some(p) = self.players.get(&owner) else {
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
                    + 3 * u16::from(p.civ == CivilizationId::Phoenician)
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
        if p.civ == CivilizationId::Palmyran {
            ticks = ticks.saturating_sub(2);
        }
        if p.is_ai && p.ai_difficulty == AiDifficulty::Hardest {
            ticks = ticks.saturating_sub(1);
        }
        ticks.max(3)
    }

    #[must_use]
    pub fn effective_unit_attack(&self, owner: PlayerId, kind: UnitKind) -> i32 {
        let mut atk = unit_stats(kind).attack;
        let Some(p) = self.players.get(&owner) else {
            return atk;
        };
        let upg = unit_upgrade_bonuses(kind, &p.techs);
        atk += upg.attack_bonus;
        let is_melee = matches!(
            kind,
            UnitKind::Clubman
                | UnitKind::Axeman
                | UnitKind::Swordsman
                | UnitKind::Hoplite
                | UnitKind::Scout
                | UnitKind::Cavalry
                | UnitKind::Chariot
                | UnitKind::CamelRider
        );
        if is_melee {
            if p.has_tech(TechId::Toolworking) {
                atk += 2;
            }
            if p.has_tech(TechId::Metalworking) {
                atk += 2;
            }
            if p.has_tech(TechId::Metallurgy) {
                atk += 3;
            }
        }
        if kind == UnitKind::Villager && p.has_tech(TechId::Jihad) {
            atk += 7;
        }
        if p.has_tech(TechId::Alchemy)
            && (unit_stats(kind).projectile.is_some()
                || matches!(
                    kind,
                    UnitKind::WarGalley | UnitKind::Trireme | UnitKind::CatapultTrireme
                ))
        {
            atk += 1;
        }
        if p.civ == CivilizationId::Hittite
            && matches!(
                kind,
                UnitKind::Bowman
                    | UnitKind::CompositeBowman
                    | UnitKind::ChariotArcher
                    | UnitKind::HorseArcher
                    | UnitKind::ElephantArcher
            )
        {
            atk += 1;
        }
        if kind == UnitKind::Catapult && p.big_bertha_active {
            atk = (atk * 180) / 100;
        }
        if kind == UnitKind::Catapult && p.jack_be_nimble_active {
            atk = (atk * 130) / 100;
        }
        if kind == UnitKind::CompositeBowman && p.dark_rain_active {
            atk = (atk * 150) / 100;
        }
        atk
    }

    #[must_use]
    pub fn effective_unit_armor(&self, owner: PlayerId, kind: UnitKind, ranged: bool) -> i32 {
        use UnitKind::{
            Axeman, Bowman, CamelRider, Cavalry, Chariot, ChariotArcher, Clubman, CompositeBowman,
            ElephantArcher, Hoplite, HorseArcher, Scout, Slinger, Swordsman, WarElephant,
        };
        let mut arm = unit_stats(kind).armor;
        if let Some(p) = self.players.get(&owner) {
            let upgrade = unit_upgrade_bonuses(kind, &p.techs);
            arm += upgrade.armor_bonus;
            if ranged {
                // Class 3 is independent from melee armor (class 4).
                return match kind {
                    HorseArcher => 2,
                    Cavalry if upgrade.tier > 0 => 1,
                    Clubman | Axeman | Slinger | Swordsman | Hoplite => {
                        i32::from(p.has_tech(TechId::BronzeShield))
                            + i32::from(p.has_tech(TechId::IronShield))
                            + i32::from(p.has_tech(TechId::TowerShield))
                    }
                    _ => unit_base_armor(kind),
                };
            }
            let line = match kind {
                Clubman | Axeman | Slinger | Swordsman | Hoplite => {
                    Some([TechId::LeatherArmor, TechId::ScaleArmor, TechId::ChainMail])
                }
                Bowman | CompositeBowman | HorseArcher | ChariotArcher | ElephantArcher => Some([
                    TechId::LeatherArcher,
                    TechId::ScaleArcher,
                    TechId::ChainArcher,
                ]),
                Cavalry | Scout | Chariot | CamelRider | WarElephant => Some([
                    TechId::LeatherCavalry,
                    TechId::ScaleCavalry,
                    TechId::ChainCavalry,
                ]),
                _ => None,
            };
            if let Some(armor) = line {
                arm += 2 * armor.iter().filter(|&&id| p.has_tech(id)).count() as i32;
            }
            if p.civ == CivilizationId::Palmyran && kind == UnitKind::Villager {
                arm += 1;
            }
        }
        arm
    }

    #[must_use]
    pub fn effective_unit_range(&self, owner: PlayerId, kind: UnitKind) -> Fixed {
        let mut r = unit_stats(kind).range;
        let Some(p) = self.players.get(&owner) else {
            return r;
        };
        let upg = unit_upgrade_bonuses(kind, &p.techs);
        r += Fixed::from_milli(upg.range_milli_bonus);
        let is_wood_range_unit = matches!(
            kind,
            UnitKind::Bowman
                | UnitKind::CompositeBowman
                | UnitKind::ChariotArcher
                | UnitKind::HorseArcher
                | UnitKind::ElephantArcher
                | UnitKind::WarGalley
                | UnitKind::Trireme
        );
        if is_wood_range_unit {
            if p.has_tech(TechId::Woodworking) {
                r += Fixed::ONE;
            }
            if p.has_tech(TechId::Artisanship) {
                r += Fixed::ONE;
            }
            if p.has_tech(TechId::Craftsmanship) {
                r += Fixed::ONE;
            }
            if p.civ == CivilizationId::Minoan && kind == UnitKind::CompositeBowman {
                r += Fixed::from_int(2);
            }
        }
        if kind == UnitKind::Priest {
            if p.civ == CivilizationId::Egyptian {
                r += Fixed::from_int(3);
            }
            if p.has_tech(TechId::Afterlife) {
                r += Fixed::from_int(3);
            }
        }
        if p.civ == CivilizationId::Hittite
            && matches!(
                kind,
                UnitKind::WarGalley | UnitKind::Trireme | UnitKind::CatapultTrireme
            )
        {
            r += Fixed::from_int(4);
        }
        if p.has_tech(TechId::Engineering)
            && matches!(
                kind,
                UnitKind::Catapult | UnitKind::Ballista | UnitKind::CatapultTrireme
            )
        {
            r += Fixed::from_int(2);
        }
        if kind == UnitKind::Catapult && p.big_bertha_active {
            r += Fixed::from_int(6);
        }
        if kind == UnitKind::Ballista && p.icbm_active {
            r += Fixed::from_int(40);
        }
        if kind == UnitKind::CompositeBowman && p.dark_rain_active {
            r += Fixed::from_int(3);
        }
        r
    }

    #[allow(clippy::too_many_lines)]
    fn step_tick(&mut self) {
        self.tick += 1;

        // 0. Decay Corpses (death animations)
        let expired_corpses: Vec<EntityId> = self
            .corpses
            .iter_mut()
            .filter_map(|(&cid, c)| {
                if c.remaining_ticks <= 1 {
                    Some(cid)
                } else {
                    c.remaining_ticks -= 1;
                    None
                }
            })
            .collect();
        for cid in expired_corpses {
            self.corpses.remove(&cid);
        }

        // 0b. Live Wildlife AI: fleeing Gazelles, counter-attacking Elephants, gentle grazing
        let mut wildlife_damage_events: Vec<(EntityId, EntityId, i32, TileCoord)> = Vec::new();
        let mut wildlife_sound_events: Vec<(SoundId, TileCoord, Option<PlayerId>)> = Vec::new();
        let hunt_ids: Vec<EntityId> = self
            .resources
            .values()
            .filter(|r| r.is_huntable && r.alive)
            .map(|r| r.id)
            .collect();
        for hid in hunt_ids {
            let Some((sprite, cur_pos, cur_tile, hp, max_hp, flee_t, aggro_u, act_t)) =
                self.resources.get(&hid).map(|r| {
                    (
                        r.sprite,
                        r.pos,
                        r.tile,
                        r.hp,
                        r.max_hp,
                        r.flee_target,
                        r.aggro_unit_id,
                        r.action_timer,
                    )
                })
            else {
                continue;
            };
            if act_t > 0
                && let Some(r) = self.resources.get_mut(&hid)
            {
                r.action_timer -= 1;
            }

            // Lion & Crocodile proactive predator AI (scans 4 tiles for nearby land units & bites for 3 dmg)
            if matches!(sprite, SpriteId::ResourceLion | SpriteId::ResourceCrocodile) {
                let mut target_uid = aggro_u.filter(|id| {
                    self.units.get(id).is_some_and(|u| {
                        !u.kind.is_naval() && cur_pos.distance(u.pos) <= Fixed::from_int(7)
                    })
                });
                if target_uid.is_none() {
                    target_uid = self
                        .units
                        .values()
                        .filter(|u| {
                            !u.kind.is_naval() && cur_pos.distance(u.pos) <= Fixed::from_int(4)
                        })
                        .min_by_key(|u| (cur_pos.distance(u.pos), u.id))
                        .map(|u| u.id);
                    if let Some(tid) = target_uid
                        && let Some(r) = self.resources.get_mut(&hid)
                    {
                        r.aggro_unit_id = Some(tid);
                    }
                }
                if let Some(tuid) = target_uid
                    && let Some((tpos, ttile)) =
                        self.units.get(&tuid).map(|u| (u.pos, u.pos.to_tile()))
                {
                    let fdir = Self::iso_facing_dir(
                        tpos.x.raw() - cur_pos.x.raw(),
                        tpos.y.raw() - cur_pos.y.raw(),
                    );
                    if cur_pos.distance(tpos) <= Fixed::from_milli(1_350) {
                        if let Some(r) = self.resources.get_mut(&hid) {
                            r.facing_dir = fdir;
                            r.anim_state = 2;
                            if r.action_timer == 0 {
                                r.action_timer = 24;
                                wildlife_damage_events.push((hid, tuid, 3, ttile));
                                wildlife_sound_events.push((SoundId::LionAttack, ttile, None));
                            }
                        }
                    } else {
                        // Authentic EMPIRES.DAT speeds at 20 Hz:
                        // Alligator/Crocodile = 0.50 tiles/s (25 milli/tick — much slower than Villager 55!)
                        // Lion = 1.10 tiles/s (55 milli/tick — matches Villager speed)
                        let chase_spd = if sprite == SpriteId::ResourceCrocodile {
                            Fixed::from_milli(25)
                        } else {
                            Fixed::from_milli(55)
                        };
                        let (next_pos, _) = cur_pos.step_toward(tpos, chase_spd);
                        let next_tile = next_pos.to_tile();
                        if self.map.is_walkable(next_tile)
                            && let Some(r) = self.resources.get_mut(&hid)
                        {
                            r.pos = next_pos;
                            r.tile = next_tile;
                            r.facing_dir = fdir;
                            // Authentic 1997 Lion Run (`SLP 528 r_lion`, state 4) while chasing prey!
                            r.anim_state = if sprite == SpriteId::ResourceLion {
                                4
                            } else {
                                1
                            };
                        }
                    }
                    continue;
                }
            }

            // Elephant counter-attack against provoking hunter
            if sprite == SpriteId::ResourceElephant
                && let Some(target_uid) = aggro_u
            {
                let target_info = self
                    .units
                    .get(&target_uid)
                    .map(|u| (u.pos, u.pos.to_tile()));
                if let Some((tpos, ttile)) = target_info
                    && cur_pos.distance(tpos) <= Fixed::from_int(10)
                {
                    let fdir = Self::iso_facing_dir(
                        tpos.x.raw() - cur_pos.x.raw(),
                        tpos.y.raw() - cur_pos.y.raw(),
                    );
                    if cur_pos.distance(tpos) <= Fixed::from_milli(1_650) {
                        if let Some(r) = self.resources.get_mut(&hid) {
                            r.facing_dir = fdir;
                            r.anim_state = 2; // Attack swipe
                            if r.action_timer == 0 {
                                r.action_timer = 22;
                                wildlife_damage_events.push((hid, target_uid, 8, ttile));
                                wildlife_sound_events.push((SoundId::AttackHit, ttile, None));
                            }
                        }
                    } else {
                        // Authentic EMPIRES.DAT Elephant speed: 1.00 tiles/s -> 50 milli/tick at 20 Hz
                        let (next_pos, _) = cur_pos.step_toward(tpos, Fixed::from_milli(50));
                        let next_tile = next_pos.to_tile();
                        if self.map.is_walkable(next_tile)
                            && let Some(r) = self.resources.get_mut(&hid)
                        {
                            r.pos = next_pos;
                            r.tile = next_tile;
                            r.facing_dir = fdir;
                            // Authentic 1997 Lion Run (`SLP 528 r_lion`, state 4) while chasing prey!
                            r.anim_state = if sprite == SpriteId::ResourceLion {
                                4
                            } else {
                                1
                            };
                        }
                    }
                    continue;
                } else if let Some(r) = self.resources.get_mut(&hid) {
                    r.aggro_unit_id = None;
                    r.anim_state = 0;
                }
            }

            // Fleeing or calmly strolling toward flee_target
            if let Some(ft) = flee_t {
                let target_pos = FixedVec2::tile_center(ft);
                let spd = if hp < max_hp && sprite == SpriteId::ResourceGazelle {
                    Fixed::from_milli(55) // Authentic EMPIRES.DAT Gazelle: 1.10 tiles/s -> 55 milli/tick
                } else if sprite == SpriteId::ResourceCrocodile {
                    Fixed::from_milli(16) // Slow shoreline crawl
                } else {
                    Fixed::from_milli(22) // Calm grazing stroll
                };
                let fdir = Self::iso_facing_dir(
                    target_pos.x.raw() - cur_pos.x.raw(),
                    target_pos.y.raw() - cur_pos.y.raw(),
                );
                let (next_pos, arrived) = cur_pos.step_toward(target_pos, spd);
                let next_tile = next_pos.to_tile();
                if arrived || !self.map.is_walkable(next_tile) {
                    if let Some(r) = self.resources.get_mut(&hid) {
                        if self.map.is_walkable(next_tile) {
                            r.pos = next_pos;
                            r.tile = next_tile;
                        }
                        r.flee_target = None;
                        r.anim_state = 0;
                    }
                } else if let Some(r) = self.resources.get_mut(&hid) {
                    r.pos = next_pos;
                    r.tile = next_tile;
                    r.facing_dir = fdir;
                    // Authentic 1997 Gazelle Leap (`SLP 480`, state 4) when fleeing wounded; calm Walk (`SLP 478`/`680`, state 1) when strolling!
                    r.anim_state = if hp < max_hp && sprite == SpriteId::ResourceGazelle {
                        4
                    } else {
                        1
                    };
                }
            } else if (self.tick + u64::from(hid) * 7).is_multiple_of(110) {
                let being_hunted = self.units.values().any(
                    |u| matches!(u.order, UnitOrder::Gather { resource_id } if resource_id == hid),
                );
                if !being_hunted {
                    let dx = (self.rng.next_u32() % 5) as i32 - 2;
                    let dy = (self.rng.next_u32() % 5) as i32 - 2;
                    let cand = self
                        .map
                        .clamp_tile(TileCoord::new(cur_tile.x + dx, cur_tile.y + dy));
                    if (dx != 0 || dy != 0)
                        && self.map.is_walkable(cand)
                        && let Some(r) = self.resources.get_mut(&hid)
                    {
                        r.flee_target = Some(cand);
                    }
                }
            } else if let Some(r) = self.resources.get_mut(&hid) {
                r.anim_state = 0;
            }
        }

        // Apply wildlife attack damage & authentic AoE 1 auto-retaliation (villagers & idle soldiers fight back!)
        for (attacker_rid, target_uid, dmg, hit_tile) in wildlife_damage_events {
            if let Some(v_owner) = self.units.get(&target_uid).map(|u| u.owner) {
                if self.players.get(&v_owner).is_some_and(|p| p.god_mode) {
                    continue;
                }
                let killed = if let Some(tu) = self.units.get_mut(&target_uid) {
                    tu.hp -= dmg;
                    let dead = tu.hp <= 0;
                    if !dead {
                        if tu.kind == UnitKind::Villager
                            && !matches!(tu.order, UnitOrder::Gather { resource_id } if resource_id == attacker_rid)
                            && !matches!(tu.order, UnitOrder::Attack { target_id } if target_id == attacker_rid)
                        {
                            tu.order = UnitOrder::Gather {
                                resource_id: attacker_rid,
                            };
                            tu.path.clear();
                        } else if tu.kind != UnitKind::Villager
                            && tu.kind != UnitKind::Priest
                            && tu.stance != UnitStance::NoAttack
                            && matches!(tu.order, UnitOrder::Idle)
                        {
                            tu.order = UnitOrder::Attack {
                                target_id: attacker_rid,
                            };
                            tu.path.clear();
                        }
                    }
                    dead
                } else {
                    false
                };
                if killed && let Some(dead_u) = self.units.remove(&target_uid) {
                    self.spawn_corpse(&dead_u);
                    wildlife_sound_events.push((SoundId::UnitDeath, hit_tile, Some(v_owner)));
                    if let Some(v) = self.players.get_mut(&v_owner) {
                        v.units_lost += 1;
                    }
                }
            }
        }

        // 1. Advance units
        let unit_ids: Vec<EntityId> = self.units.keys().copied().collect();
        let mut melee_damage_events: Vec<(EntityId, PlayerId, UnitKind, i32, TileCoord, i64)> =
            Vec::new();
        let mut projectile_spawns = Vec::new();
        let mut build_progress_events: Vec<(EntityId, PlayerId, TileCoord, EntityId)> = Vec::new();
        let mut repair_events: Vec<(EntityId, TileCoord)> = Vec::new();
        let mut heal_events: Vec<(EntityId, i32, TileCoord, PlayerId)> = Vec::new();
        let mut convert_events: Vec<(EntityId, PlayerId, TileCoord)> = Vec::new();
        let mut board_events: Vec<(EntityId, EntityId)> = Vec::new();
        let mut unload_events: Vec<(EntityId, TileCoord)> = Vec::new();
        let mut depleted_resources: Vec<EntityId> = Vec::new();
        let mut sound_events: Vec<(SoundId, TileCoord, Option<PlayerId>)> = wildlife_sound_events;

        for uid in unit_ids {
            let Some(unit) = self.units.get(&uid).cloned() else {
                continue;
            };
            let stats = unit_stats(unit.kind);
            let unit_speed = self.effective_unit_speed(unit.owner, unit.kind);
            let is_naval = unit.kind.is_naval();
            let mut next_unit = unit;
            if next_unit.action_timer > 0 {
                next_unit.action_timer -= 1;
            }
            // Authentic AoE 1 Priest Faith regeneration (0..=1000: ~50s base; Babylonian +33% faster; Fanaticism 1.75x = 7/4)
            if next_unit.kind == UnitKind::Priest && next_unit.faith < 1_000 {
                let regen: u16 = self.players.get(&next_unit.owner).map_or(1, |p| {
                    let base = if p.has_tech(TechId::Fanaticism) {
                        1 + u16::from(!self.tick.is_multiple_of(4))
                    } else {
                        1
                    };
                    let bab = u16::from(
                        p.civ == CivilizationId::Babylonian && self.tick.is_multiple_of(3),
                    );
                    base + bab
                });
                next_unit.faith = next_unit.faith.saturating_add(regen).min(1_000);
            }

            // Auto-heal for idle Priests; Stance-aware Auto-aggro for idle military
            if matches!(next_unit.order, UnitOrder::Idle) {
                if next_unit.kind == UnitKind::Priest {
                    let prange = self.effective_unit_range(next_unit.owner, next_unit.kind);
                    if let Some(ally_id) =
                        self.nearest_injured_ally(next_unit.owner, uid, next_unit.pos, prange)
                    {
                        next_unit.order = UnitOrder::Heal { target_id: ally_id };
                    }
                } else if next_unit.kind != UnitKind::Villager
                    && stats.attack > 0
                    && next_unit.stance != UnitStance::NoAttack
                {
                    let eff_weapon_range =
                        self.effective_unit_range(next_unit.owner, next_unit.kind);
                    let scan_range = match next_unit.stance {
                        UnitStance::StandGround => eff_weapon_range,
                        UnitStance::Defensive => Fixed::from_int(i32::from(
                            self.effective_unit_los(next_unit.owner, next_unit.kind)
                                .min(6),
                        )),
                        UnitStance::Aggressive => Fixed::from_int(i32::from(
                            self.effective_unit_los(next_unit.owner, next_unit.kind),
                        )),
                        UnitStance::NoAttack => Fixed::ZERO,
                    };
                    let min_weapon_range = Self::unit_min_range(next_unit.kind);
                    if let Some(enemy_id) = self.nearest_enemy_unit_in_band(
                        next_unit.owner,
                        next_unit.pos,
                        min_weapon_range,
                        scan_range,
                    ) {
                        next_unit.order = UnitOrder::Attack {
                            target_id: enemy_id,
                        };
                    } else if let Some(b_id) = self
                        .buildings
                        .values()
                        .filter(|b| self.are_enemies(next_unit.owner, b.owner))
                        .map(|b| (next_unit.pos.distance(b.center()), b.id))
                        .filter(|&(d, _)| d <= scan_range.max(eff_weapon_range))
                        .min_by_key(|&(d, id)| (d, id))
                        .map(|(_, id)| id)
                    {
                        next_unit.order = UnitOrder::Attack { target_id: b_id };
                    } else if !is_naval
                        && let Some(pred_id) = self
                            .resources
                            .values()
                            .filter(|r| {
                                r.is_huntable
                                    && r.alive
                                    && (matches!(
                                        r.sprite,
                                        SpriteId::ResourceLion | SpriteId::ResourceCrocodile
                                    ) || r.aggro_unit_id.is_some_and(|aid| {
                                        self.units.get(&aid).is_some_and(|au| {
                                            self.are_allies(next_unit.owner, au.owner)
                                        })
                                    }))
                            })
                            .map(|r| (next_unit.pos.distance(r.pos), r.id))
                            .filter(|&(d, _)| d <= scan_range.min(Fixed::from_int(5)))
                            .min_by_key(|&(d, id)| (d, id))
                            .map(|(_, id)| id)
                    {
                        next_unit.order = UnitOrder::Attack { target_id: pred_id };
                    }
                }
            }

            match next_unit.order.clone() {
                UnitOrder::Idle => {
                    next_unit.anim_state = UnitAnimState::Idle;
                    if next_unit.kind == UnitKind::Villager && next_unit.carry_amount == 0 {
                        next_unit.villager_role = VillagerRole::Default;
                    }
                }
                UnitOrder::MoveTo { .. } => {
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = UnitAnimState::Walk;
                    if next_unit.path.is_empty() {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    }
                }
                UnitOrder::AttackMove { target } => {
                    let scan = Fixed::from_int(i32::from(
                        self.effective_unit_los(next_unit.owner, next_unit.kind),
                    ));
                    if stats.attack > 0
                        && let Some(enemy_id) =
                            self.nearest_enemy_unit(next_unit.owner, next_unit.pos, scan)
                    {
                        next_unit.order = UnitOrder::Attack {
                            target_id: enemy_id,
                        };
                    } else {
                        if next_unit.path.is_empty() && next_unit.pos.to_tile() != target {
                            next_unit.path =
                                self.map
                                    .find_path_mode(next_unit.pos.to_tile(), target, is_naval);
                        }
                        Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                        next_unit.anim_state = UnitAnimState::Walk;
                        if next_unit.path.is_empty() {
                            next_unit.order = UnitOrder::Idle;
                            next_unit.anim_state = UnitAnimState::Idle;
                        }
                    }
                }
                UnitOrder::Patrol {
                    origin,
                    target,
                    going_to_target,
                } => {
                    let scan = Fixed::from_int(i32::from(
                        self.effective_unit_los(next_unit.owner, next_unit.kind),
                    ));
                    if stats.attack > 0
                        && let Some(enemy_id) =
                            self.nearest_enemy_unit(next_unit.owner, next_unit.pos, scan)
                    {
                        next_unit.order = UnitOrder::Attack {
                            target_id: enemy_id,
                        };
                    } else {
                        let dest = if going_to_target { target } else { origin };
                        if next_unit.path.is_empty() {
                            let next_dir = !going_to_target;
                            let new_dest = if next_dir { target } else { origin };
                            next_unit.path = self.map.find_path_mode(
                                next_unit.pos.to_tile(),
                                new_dest,
                                is_naval,
                            );
                            next_unit.order = UnitOrder::Patrol {
                                origin,
                                target,
                                going_to_target: next_dir,
                            };
                        } else {
                            let _ = dest;
                            Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                        }
                        next_unit.anim_state = UnitAnimState::Walk;
                    }
                }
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
                        self.units.insert(uid, next_unit);
                        continue;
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
                        // for distance-scaled Gold (MerchantShip +20%, Palmyran +20%)!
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
                                gold_yield = (gold_yield * 120) / 100;
                            }
                        }
                        next_unit.order = UnitOrder::TradeDock {
                            home_dock_id,
                            target_dock_id,
                            carrying_gold: gold_yield,
                            carrying_cargo: 0,
                            going_to_target: false,
                        };
                        next_unit.path = self.map.find_path_mode(
                            next_unit.pos.to_tile(),
                            home_pos.to_tile(),
                            true,
                        );
                    } else {
                        if carrying_gold > 0
                            && let Some(p) = self.players.get_mut(&next_unit.owner)
                        {
                            p.add_resource(ResourceKind::Gold, carrying_gold);
                            sound_events.push((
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
                UnitOrder::BoardTransport { transport_id } => {
                    let Some((tpos, cap_ok)) = self.units.get(&transport_id).map(|t| {
                        (
                            t.pos,
                            t.kind == UnitKind::TransportShip
                                && t.passengers.len()
                                    < self.effective_transport_capacity(t.owner, t.kind),
                        )
                    }) else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    if !cap_ok {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if next_unit.pos.distance(tpos) <= Fixed::from_milli(2_600) {
                        board_events.push((uid, transport_id));
                    } else {
                        if next_unit.path.is_empty() {
                            next_unit.path =
                                self.map.find_path(next_unit.pos.to_tile(), tpos.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                        next_unit.anim_state = UnitAnimState::Walk;
                    }
                }
                UnitOrder::UnloadAt { target } => {
                    let tpos = FixedVec2::tile_center(target);
                    if next_unit.pos.distance(tpos) <= Fixed::from_milli(2_800)
                        || next_unit.path.is_empty()
                    {
                        unload_events.push((uid, target));
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else {
                        Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                        next_unit.anim_state = UnitAnimState::Walk;
                    }
                }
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
                            VillagerRole::Miner => {
                                next_unit.carry_kind.or(Some(ResourceKind::Gold))
                            }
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
                            next_unit.path = self.map.find_path_mode(
                                next_unit.pos.to_tile(),
                                next_rtile,
                                is_naval,
                            );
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
                            && let Some(dcenter) = self
                                .buildings
                                .get(&dropoff_id)
                                .map(|b| b.center().to_tile())
                        {
                            next_unit.path =
                                self.map
                                    .find_path_mode(next_unit.pos.to_tile(), dcenter, is_naval);
                            next_unit.order = UnitOrder::ReturnResource {
                                dropoff_building_id: dropoff_id,
                                last_resource_id: resource_id,
                            };
                        } else {
                            next_unit.order = UnitOrder::Idle;
                            next_unit.anim_state = UnitAnimState::Idle;
                            next_unit.path.clear();
                        }
                        self.units.insert(uid, next_unit);
                        continue;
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
                                let spear_dmg =
                                    if self.players.get(&next_unit.owner).is_some_and(|p| {
                                        p.has_tech(TechId::HuntingDogs)
                                            || p.civ == CivilizationId::Persian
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
                                projectile_spawns.push((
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
                                sound_events.push((
                                    SoundId::GatherHunt,
                                    next_unit.pos.to_tile(),
                                    Some(next_unit.owner),
                                ));
                            }
                        }
                        self.units.insert(uid, next_unit);
                        continue;
                    }

                    // Authentic 1997 rule: dead animals with 0 meat (Lions) cannot be gathered!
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
                            && let Some(dcenter) = self
                                .buildings
                                .get(&dropoff_id)
                                .map(|b| b.center().to_tile())
                        {
                            next_unit.path =
                                self.map
                                    .find_path_mode(next_unit.pos.to_tile(), dcenter, is_naval);
                            next_unit.order = UnitOrder::ReturnResource {
                                dropoff_building_id: dropoff_id,
                                last_resource_id: resource_id,
                            };
                        } else {
                            next_unit.order = UnitOrder::Idle;
                            next_unit.anim_state = UnitAnimState::Idle;
                            next_unit.path.clear();
                        }
                        self.units.insert(uid, next_unit);
                        continue;
                    }

                    let reach =
                        if matches!(res_sprite, SpriteId::ResourceFish | SpriteId::ResourceWhale) {
                            Fixed::from_milli(2_400)
                        } else {
                            Fixed::from_milli(1_850)
                        };
                    if next_unit.pos.distance(res_pos) > reach {
                        if next_unit.path.is_empty() {
                            next_unit.path = self.map.find_path_mode(
                                next_unit.pos.to_tile(),
                                res_tile,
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
                        Self::face_toward(&mut next_unit, res_pos);
                        next_unit.anim_state = UnitAnimState::Gather;
                        if next_unit.action_timer == 0 {
                            let gt = self.gather_ticks_for(next_unit.owner, res_kind, res_huntable);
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
                                && let Some(dcenter) = self
                                    .buildings
                                    .get(&dropoff_id)
                                    .map(|b| b.center().to_tile())
                            {
                                next_unit.path = self.map.find_path_mode(
                                    next_unit.pos.to_tile(),
                                    dcenter,
                                    is_naval,
                                );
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
                    let dropoff_reach = Fixed::from_milli(i64::from(b_footprint) * 750 + 1_600);
                    if next_unit.pos.distance(b_center) > dropoff_reach {
                        if next_unit.path.is_empty() {
                            next_unit.path = self.map.find_path_mode(
                                next_unit.pos.to_tile(),
                                b_center.to_tile(),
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
                            next_unit.path = self.map.find_path_mode(
                                next_unit.pos.to_tile(),
                                res_tile,
                                is_naval,
                            );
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
                                        && (!is_naval
                                            || matches!(
                                                r.sprite,
                                                SpriteId::ResourceFish | SpriteId::ResourceWhale
                                            ))
                                })
                                .min_by_key(|r| {
                                    (next_unit.pos.distance(FixedVec2::tile_center(r.tile)), r.id)
                                })
                                .filter(|r| {
                                    let search_rad = if rk == ResourceKind::Wood { 14 } else { 9 };
                                    next_unit.pos.distance(FixedVec2::tile_center(r.tile))
                                        <= Fixed::from_int(search_rad)
                                })
                                .map(|r| (r.id, r.tile))
                        {
                            next_unit.path = self.map.find_path_mode(
                                next_unit.pos.to_tile(),
                                next_res.1,
                                is_naval,
                            );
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
                    if next_unit.kind == UnitKind::Villager {
                        next_unit.villager_role = VillagerRole::Builder;
                    }
                    let Some((b_tile, b_center, b_footprint, b_kind, complete)) = self
                        .buildings
                        .get(&building_id)
                        .map(|b| (b.tile, b.center(), b.footprint, b.kind, b.is_complete()))
                    else {
                        self.assign_next_build_or_idle(&mut next_unit, None);
                        self.units.insert(uid, next_unit);
                        continue;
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
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    // Weiterbau-Fix: if an unfinished building ever ended up with a Repair order,
                    // immediately switch back to Build so progress reaches 100% and completes!
                    if !is_complete {
                        next_unit.order = UnitOrder::Build { building_id };
                        self.units.insert(uid, next_unit);
                        continue;
                    }
                    let reach = if building_stats(b_kind).coastal {
                        Fixed::from_milli(1_350)
                    } else {
                        Fixed::from_milli(1_050)
                    };
                    if !needs_repair {
                        self.assign_next_build_or_idle(&mut next_unit, Some(b_center));
                    } else if Self::building_edge_distance(next_unit.pos, b_tile, b_footprint)
                        > reach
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
                    let prange = self.effective_unit_range(next_unit.owner, next_unit.kind);
                    if !needs_heal {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if next_unit.pos.distance(tpos) <= prange {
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
                        Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                        next_unit.anim_state = UnitAnimState::Walk;
                    }
                }
                UnitOrder::Convert {
                    target_id,
                    mut progress,
                } => {
                    let target_info = if let Some(t) = self.units.get(&target_id) {
                        let has_mono = self
                            .players
                            .get(&next_unit.owner)
                            .is_some_and(|p| p.has_tech(TechId::Monotheism));
                        if t.kind == UnitKind::Priest && !has_mono {
                            None
                        } else {
                            let resistant = self
                                .players
                                .get(&t.owner)
                                .is_some_and(|p| p.civ == CivilizationId::Macedonian);
                            Some((
                                t.pos,
                                self.are_enemies(next_unit.owner, t.owner),
                                resistant,
                                unit_conversion_resistance(t.kind),
                            ))
                        }
                    } else if let Some(b) = self.buildings.get(&target_id) {
                        let has_mono = self
                            .players
                            .get(&next_unit.owner)
                            .is_some_and(|p| p.has_tech(TechId::Monotheism));
                        if has_mono
                            && !matches!(b.kind, BuildingKind::TownCenter | BuildingKind::Wonder)
                        {
                            Some((
                                b.center(),
                                self.are_enemies(next_unit.owner, b.owner),
                                false,
                                2,
                            ))
                        } else {
                            None
                        }
                    } else {
                        None
                    };
                    let Some((tpos, still_enemy, macedonian_resist, class_resist)) = target_info
                    else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let prange = self.effective_unit_range(next_unit.owner, next_unit.kind);
                    if !still_enemy {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if next_unit.pos.distance(tpos) <= prange {
                        next_unit.path.clear();
                        Self::face_toward(&mut next_unit, tpos);
                        next_unit.anim_state = UnitAnimState::Convert;
                        if next_unit.faith < 1_000 {
                            // Priest must recharge Faith to 100% before completing a new conversion
                            next_unit.anim_state = UnitAnimState::Idle;
                        } else {
                            if progress == 0 || progress % 30 == 0 {
                                sound_events.push((
                                    SoundId::PriestConvert,
                                    next_unit.pos.to_tile(),
                                    Some(next_unit.owner),
                                ));
                            }
                            progress += 1;
                            // Authentic 1997 AoE 1 Priest Conversion: per-class resistance + min/max stochastic window (33% roll / 20 ticks)!
                            let mut min_ticks: u32 = if self
                                .players
                                .get(&next_unit.owner)
                                .is_some_and(|p| p.has_tech(TechId::Medicine))
                            {
                                56
                            } else {
                                80
                            };
                            if self
                                .players
                                .get(&next_unit.owner)
                                .is_some_and(|p| p.has_tech(TechId::Astrology))
                            {
                                min_ticks = (min_ticks * 70 / 100).max(20);
                            }
                            min_ticks = min_ticks.saturating_mul(u32::from(class_resist.max(1)));
                            if macedonian_resist {
                                min_ticks = min_ticks.saturating_mul(4);
                            }
                            let min_t = min_ticks.min(600) as u16;
                            let max_t = ((u32::from(min_t) * 5) / 2).min(900) as u16;
                            let converted = progress >= max_t
                                || (progress >= min_t
                                    && (progress - min_t).is_multiple_of(20)
                                    && (self.rng.next_u32() % 100)
                                        < unit_accuracy_pct(UnitKind::Priest));
                            if converted {
                                convert_events.push((target_id, next_unit.owner, tpos.to_tile()));
                                next_unit.faith = 0;
                                next_unit.order = UnitOrder::Idle;
                                next_unit.anim_state = UnitAnimState::Idle;
                            } else {
                                next_unit.order = UnitOrder::Convert {
                                    target_id,
                                    progress,
                                };
                            }
                        }
                    } else {
                        if next_unit.path.is_empty() || self.tick.is_multiple_of(12) {
                            next_unit.path =
                                self.map.find_path(next_unit.pos.to_tile(), tpos.to_tile());
                        }
                        Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                        next_unit.anim_state = UnitAnimState::Walk;
                    }
                }
                UnitOrder::Attack { target_id } => {
                    let valid_target = if self.units.contains_key(&target_id)
                        || self.buildings.contains_key(&target_id)
                    {
                        true
                    } else {
                        self.resources
                            .get(&target_id)
                            .is_some_and(|r| r.is_huntable && r.alive)
                    };
                    let Some(target_pos) =
                        valid_target.then(|| self.entity_pos(target_id)).flatten()
                    else {
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                        next_unit.path.clear();
                        self.units.insert(uid, next_unit);
                        continue;
                    };
                    let is_building_target = self.buildings.contains_key(&target_id);
                    let extra_reach = self.buildings.get(&target_id).map_or(Fixed::ZERO, |b| {
                        Fixed::from_milli(i64::from(b.footprint) * 700)
                    });
                    let eff_range = self.effective_unit_range(next_unit.owner, next_unit.kind);
                    let min_range = Self::unit_min_range(next_unit.kind);
                    let dist_to_target = next_unit.pos.distance(target_pos);
                    if !is_building_target && min_range > Fixed::ZERO && dist_to_target < min_range
                    {
                        // Authentic 1997 AoE 1 Siege minimum range (2 tiles): cannot fire point-blank!
                        next_unit.path.clear();
                        next_unit.attack_windup_ticks = 0;
                        next_unit.attack_windup_total_ticks = 0;
                        Self::face_toward(&mut next_unit, target_pos);
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if dist_to_target <= eff_range + extra_reach {
                        next_unit.path.clear();
                        Self::face_toward(&mut next_unit, target_pos);
                        next_unit.anim_state = UnitAnimState::Attack;
                        let full_cd = self.effective_unit_cooldown(next_unit.owner, next_unit.kind);
                        let windup_cfg = unit_attack_frame_delay_ticks(next_unit.kind)
                            .min(full_cd.saturating_sub(1));
                        let mut should_fire = false;
                        if next_unit.attack_windup_ticks > 0 {
                            next_unit.attack_windup_ticks -= 1;
                            if next_unit.attack_windup_ticks == 0 {
                                should_fire = true;
                            }
                        } else if next_unit.action_timer == 0 {
                            if windup_cfg > 0 && stats.projectile.is_some() {
                                next_unit.attack_windup_ticks = windup_cfg;
                                next_unit.attack_windup_total_ticks = windup_cfg;
                            } else {
                                next_unit.attack_windup_total_ticks = 0;
                                should_fire = true;
                            }
                        }
                        if should_fire {
                            let mut atk =
                                self.effective_unit_attack(next_unit.owner, next_unit.kind);
                            // Authentic 1997 AoE 1 High-Ground Combat Multiplier (+50% downhill, -33% uphill!)
                            let att_elev = self.map.elevation_at(next_unit.pos.to_tile());
                            let def_elev = self.map.elevation_at(target_pos.to_tile());
                            if att_elev > def_elev {
                                atk = (atk * 3) / 2;
                            } else if att_elev < def_elev {
                                atk = ((atk * 2) / 3).max(1);
                            }
                            let upg_splash = self.players.get(&next_unit.owner).map_or(0, |p| {
                                unit_upgrade_bonuses(next_unit.kind, &p.techs).splash_milli_bonus
                            });
                            let mut splash_raw = stats.splash_radius.raw() + upg_splash;
                            if matches!(
                                next_unit.kind,
                                UnitKind::Catapult | UnitKind::CatapultTrireme
                            ) && self
                                .players
                                .get(&next_unit.owner)
                                .is_some_and(|p| p.big_bertha_active)
                            {
                                splash_raw += 2_000;
                            }
                            if let Some(pkind) = stats.projectile {
                                projectile_spawns.push((
                                    next_unit.owner,
                                    next_unit.kind,
                                    pkind,
                                    next_unit.pos,
                                    target_id,
                                    target_pos,
                                    atk,
                                    splash_raw,
                                ));
                                let shoot_sfx = match pkind {
                                    ProjectileKind::Bolt => SoundId::BallistaShoot,
                                    ProjectileKind::Boulder => SoundId::CatapultFire,
                                    _ => SoundId::BowShoot,
                                };
                                sound_events.push((
                                    shoot_sfx,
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
                                    splash_raw,
                                ));
                                sound_events.push((
                                    SoundId::AttackHit,
                                    target_pos.to_tile(),
                                    Some(next_unit.owner),
                                ));
                            }
                            next_unit.action_timer = full_cd
                                .saturating_sub(next_unit.attack_windup_total_ticks)
                                .max(1);
                        }
                    } else if next_unit.stance == UnitStance::StandGround {
                        next_unit.attack_windup_ticks = 0;
                        next_unit.attack_windup_total_ticks = 0;
                        next_unit.order = UnitOrder::Idle;
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else if next_unit.stance == UnitStance::Defensive
                        && next_unit.pos.distance(next_unit.guard_pos) > Fixed::from_int(7)
                    {
                        next_unit.attack_windup_ticks = 0;
                        next_unit.attack_windup_total_ticks = 0;
                        let gtile = next_unit.guard_pos.to_tile();
                        next_unit.path =
                            self.map
                                .find_path_mode(next_unit.pos.to_tile(), gtile, is_naval);
                        next_unit.order = UnitOrder::MoveTo { target: gtile };
                    } else {
                        next_unit.attack_windup_ticks = 0;
                        next_unit.attack_windup_total_ticks = 0;
                        if next_unit.path.is_empty() || self.tick.is_multiple_of(12) {
                            next_unit.path = self.map.find_path_mode(
                                next_unit.pos.to_tile(),
                                target_pos.to_tile(),
                                is_naval,
                            );
                        }
                        Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                        next_unit.anim_state = UnitAnimState::Walk;
                    }
                }
            }

            self.units.insert(uid, next_unit);
        }

        // 1b. Apply Transport Ship Boarding & Unloading
        for (uid, transport_id) in board_events {
            let aboard_arts = self
                .artifacts
                .values()
                .filter(|a| a.aboard_transport_id == Some(transport_id))
                .count();
            if let Some(t) = self.units.get(&transport_id)
                && t.passengers.len() + aboard_arts
                    < self.effective_transport_capacity(t.owner, t.kind)
                && let Some(mut passenger) = self.units.remove(&uid)
            {
                passenger.order = UnitOrder::Idle;
                passenger.path.clear();
                if let Some(t_mut) = self.units.get_mut(&transport_id) {
                    t_mut.passengers.push(passenger);
                }
            }
        }
        for (transport_id, target) in unload_events {
            let passengers = self
                .units
                .get_mut(&transport_id)
                .map_or_else(Vec::new, |t| std::mem::take(&mut t.passengers));
            for mut p_unit in passengers {
                let drop_tile = self.map.nearest_walkable(target, 6).unwrap_or(target);
                p_unit.pos = FixedVec2::tile_center(drop_tile);
                p_unit.guard_pos = p_unit.pos;
                p_unit.order = UnitOrder::Idle;
                p_unit.path.clear();
                self.units.insert(p_unit.id, p_unit);
            }
            // Also disembark any Ancient Artifacts embarked aboard this Transport Ship!
            let aboard_art_ids: Vec<EntityId> = self
                .artifacts
                .values()
                .filter(|a| a.aboard_transport_id == Some(transport_id))
                .map(|a| a.id)
                .collect();
            for aid in aboard_art_ids {
                let drop_tile = self.map.nearest_walkable(target, 6).unwrap_or(target);
                if let Some(art) = self.artifacts.get_mut(&aid) {
                    art.aboard_transport_id = None;
                    art.board_transport_id = None;
                    art.tile = drop_tile;
                    art.pos = FixedVec2::tile_center(drop_tile);
                    art.path.clear();
                    art.target_tile = None;
                    art.moving = false;
                }
            }
        }

        // 2. Watch Tower / Guard Tower / Ballista Tower automatic defense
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
            let (dmg, range, cooldown, proj_kind) = tower_stats(&self.players[&owner]);
            let tower_range = Fixed::from_int(i32::from(range));
            if ready
                && let Some(enemy_id) = self.nearest_enemy_unit(owner, center, tower_range)
                && let Some(epos) = self.entity_pos(enemy_id)
            {
                if let Some(b) = self.buildings.get_mut(&tid) {
                    b.attack_timer = cooldown;
                }
                projectile_spawns.push((
                    owner,
                    UnitKind::Bowman,
                    proj_kind,
                    center,
                    enemy_id,
                    epos,
                    dmg,
                    0,
                ));
                sound_events.push((SoundId::BowShoot, center.to_tile(), Some(owner)));
            }
        }

        // 3. Spawn projectiles (with authentic AoE 1 Ballistics one-shot velocity-leading vs fixed-point aim!)
        for (owner, attacker_kind, kind, start, target_id, target_pos, damage, splash_radius) in
            projectile_spawns
        {
            let has_ballistics = self
                .players
                .get(&owner)
                .is_some_and(|p| p.has_tech(TechId::Ballistics));
            let target_is_building = self.buildings.contains_key(&target_id);
            let is_guided_cheat = matches!(
                kind,
                ProjectileKind::Laser | ProjectileKind::Rocket | ProjectileKind::Nuke
            );
            // Authentic 1997 Ballistics: compute ONE intercept point at launch from target velocity
            // instead of permanent homing — units walking straight get hit, sharp micro turns can still dodge!
            let mut aim_pos = target_pos;
            if has_ballistics
                && !target_is_building
                && !is_guided_cheat
                && let Some(tu) = self.units.get(&target_id)
                && let Some(&next_wp) = tu.path.first()
            {
                let wp_center = FixedVec2::tile_center(next_wp);
                let dx = wp_center.x.raw() - tu.pos.x.raw();
                let dy = wp_center.y.raw() - tu.pos.y.raw();
                let seg_len = Fixed::from_milli(dx)
                    .raw()
                    .saturating_mul(dx)
                    .saturating_add(dy.saturating_mul(dy));
                let seg_dist = crate::fixed::isqrt_u128(seg_len.max(0) as u128) as i64;
                if seg_dist > 10 {
                    let t_speed = self.effective_unit_speed(tu.owner, tu.kind).raw();
                    let flight_dist = start.distance(target_pos).raw();
                    let proj_spd = PROJECTILE_SPEED_PER_TICK.raw().max(1);
                    let flight_ticks = (flight_dist / proj_spd).clamp(1, 30);
                    let lead_x = (dx * t_speed / seg_dist) * flight_ticks;
                    let lead_y = (dy * t_speed / seg_dist) * flight_ticks;
                    let max_x = i64::from(self.map.width) * 1000 - 100;
                    let max_y = i64::from(self.map.height) * 1000 - 100;
                    aim_pos = FixedVec2::new(
                        Fixed::from_milli((target_pos.x.raw() + lead_x).clamp(100, max_x)),
                        Fixed::from_milli((target_pos.y.raw() + lead_y).clamp(100, max_y)),
                    );
                }
            }
            // Authentic long-range dispersion for volleys (> 4 tiles) without Ballistics on moving/distant units
            if !target_is_building
                && !is_guided_cheat
                && matches!(
                    kind,
                    ProjectileKind::Arrow | ProjectileKind::Bolt | ProjectileKind::Boulder
                )
            {
                let dist_milli = start.distance(target_pos).raw();
                if dist_milli > 4_000 {
                    let spread_base = ((dist_milli - 4_000) / 25).min(360);
                    let spread = if has_ballistics {
                        spread_base / 3
                    } else {
                        spread_base
                    };
                    if spread > 10 {
                        let span = (spread * 2 + 1) as u32;
                        let jx = i64::from(self.rng.next_u32() % span) - spread;
                        let jy = i64::from(self.rng.next_u32() % span) - spread;
                        let max_x = i64::from(self.map.width) * 1000 - 100;
                        let max_y = i64::from(self.map.height) * 1000 - 100;
                        aim_pos = FixedVec2::new(
                            Fixed::from_milli((aim_pos.x.raw() + jx).clamp(100, max_x)),
                            Fixed::from_milli((aim_pos.y.raw() + jy).clamp(100, max_y)),
                        );
                    }
                }
            }
            let ballistic_aim = target_is_building || is_guided_cheat;
            let has_alchemy = self
                .players
                .get(&owner)
                .is_some_and(|p| p.has_tech(TechId::Alchemy));
            let flaming = has_alchemy
                && matches!(
                    kind,
                    ProjectileKind::Arrow | ProjectileKind::Bolt | ProjectileKind::Boulder
                );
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
                    target_pos: aim_pos,
                    damage,
                    splash_radius,
                    ballistic_aim,
                    flaming,
                },
            );
        }

        // 4. Advance flying projectiles & apply impact / splash damage (incl. Ballistics dodging & Catapult Friendly Fire!)
        let proj_ids: Vec<EntityId> = self.projectiles.keys().copied().collect();
        let mut proj_hits: Vec<(EntityId, PlayerId, UnitKind, i32, TileCoord)> = Vec::new();
        let mut finished_projs: Vec<EntityId> = Vec::new();
        for pid in proj_ids {
            let Some(mut proj) = self.projectiles.get(&pid).cloned() else {
                continue;
            };
            // With Ballistics (or static buildings/lasers), projectile tracks/leads target;
            // without Ballistics, arrows/boulders fly to the fired spot so fast moving units can dodge!
            if proj.ballistic_aim
                && let Some(live_pos) = self.entity_pos(proj.target_id)
            {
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
                    // Authentic AoE 1 Catapult Friendly Fire: boulder splash damages ALL units in blast radius!
                    let friendly_fire = proj.kind == ProjectileKind::Boulder;
                    for u in self.units.values() {
                        if (friendly_fire || self.are_enemies(proj.owner, u.owner))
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
                    // Non-ballistic shots miss if the target moved > 1.25 tiles away from impact point
                    let hit_ok = proj.ballistic_aim
                        || self.entity_pos(proj.target_id).is_none_or(|cur_p| {
                            cur_p.distance(proj.target_pos) <= Fixed::from_milli(1_250)
                        });
                    if hit_ok {
                        proj_hits.push((
                            proj.target_id,
                            proj.owner,
                            proj.attacker_kind,
                            proj.damage,
                            impact_tile,
                        ));
                    }
                }
                finished_projs.push(pid);
            } else {
                self.projectiles.insert(pid, proj);
            }
        }
        for pid in finished_projs {
            self.projectiles.remove(&pid);
        }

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

        // 8. Apply Priest healing & conversions (units + buildings with Monotheism)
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
                if let Some(p) = self.players.get_mut(&new_owner) {
                    p.units_converted = p.units_converted.saturating_add(1);
                }
                sound_events.push((SoundId::ConvertDone, tile, Some(new_owner)));
            } else if let Some(b) = self.buildings.get_mut(&tid) {
                b.owner = new_owner;
                b.train_queue.clear();
                b.research = None;
                if let Some(p) = self.players.get_mut(&new_owner) {
                    p.units_converted = p.units_converted.saturating_add(1);
                }
                sound_events.push((SoundId::ConvertDone, tile, Some(new_owner)));
            }
        }

        // 9. Expand melee splash (War Elephant / Scythe Chariot trample!) & apply all combat damage
        let mut all_hits: Vec<(EntityId, PlayerId, UnitKind, i32, TileCoord)> = proj_hits;
        for (target_id, attacker_owner, attacker_kind, raw_damage, hit_tile, splash_milli) in
            melee_damage_events
        {
            all_hits.push((
                target_id,
                attacker_owner,
                attacker_kind,
                raw_damage,
                hit_tile,
            ));
            if splash_milli > 0
                && let Some(epicenter) = self.entity_pos(target_id)
            {
                let rad = Fixed::from_milli(splash_milli);
                for u in self.units.values() {
                    if u.id != target_id
                        && self.are_enemies(attacker_owner, u.owner)
                        && u.pos.distance(epicenter) <= rad
                    {
                        all_hits.push((
                            u.id,
                            attacker_owner,
                            attacker_kind,
                            (raw_damage / 2).max(1),
                            hit_tile,
                        ));
                    }
                }
            }
        }

        for (target_id, attacker_owner, attacker_kind, raw_damage, hit_tile) in all_hits {
            if raw_damage <= 0 {
                continue;
            }
            if let Some((victim_owner, victim_kind)) =
                self.units.get(&target_id).map(|u| (u.owner, u.kind))
            {
                if self.players.get(&victim_owner).is_some_and(|p| p.god_mode) {
                    continue;
                }
                let siegecraft = self
                    .players
                    .get(&attacker_owner)
                    .is_some_and(|p| p.has_tech(TechId::Siegecraft));
                let melee_arm = self.effective_unit_armor(victim_owner, victim_kind, false);
                let pierce_arm = self.effective_unit_armor(victim_owner, victim_kind, true);
                let attacks = unit_attack_classes(attacker_kind, raw_damage, siegecraft);
                let dmg = resolve_class_damage(
                    attacks,
                    |cls| unit_armor_for_class(victim_kind, cls, melee_arm, pierce_arm),
                    1,
                    1,
                );
                if attacker_owner != victim_owner {
                    let should_alarm = self
                        .last_under_attack_tick
                        .get(&victim_owner)
                        .is_none_or(|&prev| self.tick.saturating_sub(prev) >= 160);
                    if should_alarm {
                        self.last_under_attack_tick.insert(victim_owner, self.tick);
                        sound_events.push((SoundId::UnderAttack, hit_tile, Some(victim_owner)));
                    }
                }
                let mut vil_retaliate_pos: Option<FixedVec2> = None;
                let killed = if let Some(target_u) = self.units.get_mut(&target_id) {
                    target_u.hp -= dmg;
                    let dead = target_u.hp <= 0;
                    if !dead
                        && target_u.kind == UnitKind::Villager
                        && matches!(target_u.order, UnitOrder::Idle | UnitOrder::Gather { .. })
                        && attacker_owner != target_u.owner
                    {
                        vil_retaliate_pos = Some(target_u.pos);
                    }
                    dead
                } else {
                    false
                };
                if let Some(vpos) = vil_retaliate_pos
                    && let Some(att_uid) = self
                        .units
                        .values()
                        .filter(|u| u.owner == attacker_owner)
                        .min_by_key(|u| u.pos.distance(vpos))
                        .map(|u| u.id)
                    && let Some(v_mut) = self.units.get_mut(&target_id)
                {
                    v_mut.order = UnitOrder::Attack { target_id: att_uid };
                }
                if killed && let Some(dead_u) = self.units.remove(&target_id) {
                    let dead_owner = dead_u.owner;
                    let dead_kind = dead_u.kind;
                    let dead_stage = dead_u.medusa_stage;
                    let dead_tile = dead_u.pos.to_tile();
                    // Authentic RoR Martyrdom: Priest killed mid-conversion converts the target instantly!
                    if dead_kind == UnitKind::Priest
                        && let UnitOrder::Convert {
                            target_id: ctid, ..
                        } = dead_u.order
                        && self
                            .players
                            .get(&dead_owner)
                            .is_some_and(|p| p.has_tech(TechId::Martyrdom))
                        && let Some(cu) = self.units.get_mut(&ctid)
                    {
                        cu.owner = dead_owner;
                        cu.order = UnitOrder::Idle;
                        cu.path.clear();
                        sound_events.push((
                            SoundId::ConvertDone,
                            cu.pos.to_tile(),
                            Some(dead_owner),
                        ));
                    }
                    self.spawn_corpse(&dead_u);
                    let die_sfx = if dead_kind.is_naval() {
                        SoundId::ShipSink
                    } else {
                        SoundId::UnitDeath
                    };
                    sound_events.push((die_sfx, hit_tile, Some(victim_owner)));
                    if let Some(a) = self.players.get_mut(&attacker_owner) {
                        a.units_killed += 1;
                    }
                    // MEDUSA & BLACK RIDER authentic 1997 reincarnation cheats!
                    if let Some(vp) = self.players.get(&dead_owner) {
                        if dead_kind == UnitKind::Villager && vp.medusa_active && dead_stage == 0 {
                            let new_id =
                                self.spawn_unit(dead_owner, UnitKind::HorseArcher, dead_tile);
                            if let Some(nu) = self.units.get_mut(&new_id) {
                                nu.medusa_stage = 1;
                            }
                        } else if dead_kind == UnitKind::HorseArcher
                            && (vp.black_rider_active || (vp.medusa_active && dead_stage == 1))
                        {
                            let new_id = self.spawn_unit(dead_owner, UnitKind::Catapult, dead_tile);
                            if let Some(nu) = self.units.get_mut(&new_id) {
                                nu.medusa_stage = 2;
                            }
                        }
                    }
                    if let Some(v) = self.players.get_mut(&victim_owner) {
                        v.units_lost += 1;
                    }
                }
            } else if let Some(b_owner) = self.buildings.get(&target_id).map(|b| b.owner) {
                if self.players.get(&b_owner).is_some_and(|p| p.god_mode) {
                    continue;
                }
                let siegecraft = self
                    .players
                    .get(&attacker_owner)
                    .is_some_and(|p| p.has_tech(TechId::Siegecraft));
                let razed = if let Some(target_b) = self.buildings.get_mut(&target_id) {
                    let upgraded =
                        self.players
                            .get(&b_owner)
                            .is_some_and(|p| match target_b.kind {
                                BuildingKind::WatchTower => p.has_tech(TechId::GuardTower),
                                BuildingKind::StoneWall => p.has_tech(TechId::MediumWall),
                                _ => false,
                            });
                    target_b.hp -= damage_vs_building(
                        attacker_kind,
                        target_b.kind,
                        raw_damage,
                        siegecraft,
                        upgraded,
                    );
                    target_b.hp <= 0
                } else {
                    false
                };
                if attacker_owner != b_owner {
                    let should_alarm = self
                        .last_under_attack_tick
                        .get(&b_owner)
                        .is_none_or(|&prev| self.tick.saturating_sub(prev) >= 160);
                    if should_alarm {
                        self.last_under_attack_tick.insert(b_owner, self.tick);
                        sound_events.push((SoundId::UnderAttack, hit_tile, Some(b_owner)));
                    }
                }
                if razed {
                    self.wonder_timers.remove(&target_id);
                    if let Some(b) = self.buildings.remove(&target_id) {
                        let raze_sfx = if b.kind == BuildingKind::Wonder {
                            SoundId::WonderKilled
                        } else {
                            SoundId::BuildingDestroyed
                        };
                        sound_events.push((raze_sfx, hit_tile, Some(b.owner)));
                        self.unblock_building(&b);
                        // Spawn authentic 1997 walkable Rubble debris (`Rubble_1x1/2x2/3x3`)!
                        if b.kind != BuildingKind::Farm {
                            let rid = self.alloc_id();
                            self.rubble.push(RubbleMarker {
                                id: rid,
                                tile: b.tile,
                                footprint: b.footprint,
                                remaining_ticks: 1_800, // 90s visual decay
                            });
                        }
                        if let Some(a) = self.players.get_mut(&attacker_owner) {
                            a.buildings_razed = a.buildings_razed.saturating_add(1);
                        }
                    }
                }
            } else if let Some((res_sprite, res_pos, is_alive)) = self
                .resources
                .get(&target_id)
                .filter(|r| r.is_huntable)
                .map(|r| (r.sprite, r.pos, r.alive))
                && is_alive
            {
                let killed = if let Some(res) = self.resources.get_mut(&target_id) {
                    res.hp -= raw_damage.max(1);
                    if res.hp <= 0 {
                        res.hp = 0;
                        res.alive = false;
                        res.anim_state = 3; // Dead carcass ready for butchering
                        res.flee_target = None;
                        res.aggro_unit_id = None;
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };
                if killed {
                    let death_sfx = if matches!(
                        res_sprite,
                        SpriteId::ResourceLion | SpriteId::ResourceCrocodile
                    ) {
                        SoundId::LionDeath
                    } else {
                        SoundId::UnitDeath
                    };
                    sound_events.push((death_sfx, hit_tile, None));
                } else {
                    // Nearest hunter from attacker_owner determines Gazelle flee vector or Elephant aggro
                    let nearest_hunter = self
                        .units
                        .values()
                        .filter(|u| u.owner == attacker_owner && u.kind == UnitKind::Villager)
                        .min_by_key(|u| (u.pos.distance(res_pos), u.id))
                        .map(|u| (u.id, u.pos));
                    if let Some((hunter_id, hunter_pos)) = nearest_hunter {
                        if res_sprite == SpriteId::ResourceGazelle {
                            let dx = res_pos.x.raw() - hunter_pos.x.raw();
                            let dy = res_pos.y.raw() - hunter_pos.y.raw();
                            let step_x = if dx > 200 {
                                6
                            } else if dx < -200 {
                                -6
                            } else {
                                ((self.rng.next_u32() % 5) as i32) - 2
                            };
                            let step_y = if dy > 200 {
                                6
                            } else if dy < -200 {
                                -6
                            } else {
                                ((self.rng.next_u32() % 5) as i32) - 2
                            };
                            let raw_flee = self.map.clamp_tile(TileCoord::new(
                                res_pos.to_tile().x + step_x,
                                res_pos.to_tile().y + step_y,
                            ));
                            let flee_tile =
                                self.map.nearest_walkable(raw_flee, 6).unwrap_or(raw_flee);
                            if let Some(res) = self.resources.get_mut(&target_id) {
                                res.flee_target = Some(flee_tile);
                                res.anim_state = 1;
                            }
                        } else if res_sprite == SpriteId::ResourceElephant
                            && let Some(res) = self.resources.get_mut(&target_id)
                        {
                            res.aggro_unit_id = Some(hunter_id);
                        }
                    }
                }
            }
        }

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

        // 10b. Tick Controllable Ancient Artifacts (Capture, Rolling Movement, Transport Embarkation!)
        let artifact_speed = Fixed::from_milli(50); // EMPIRES.DAT Artifact1: 1.00 tiles/s at 20 Hz
        let art_ids: Vec<EntityId> = self.artifacts.keys().copied().collect();
        for aid in art_ids {
            let Some(mut art) = self.artifacts.remove(&aid) else {
                continue;
            };
            // Backwards-compat sync if a test/loader mutated `art.tile` directly
            if art.aboard_transport_id.is_none()
                && ((art.pos.x == Fixed::ZERO && art.pos.y == Fixed::ZERO)
                    || (!art.moving && art.path.is_empty() && art.pos.to_tile() != art.tile))
            {
                art.pos = FixedVec2::tile_center(art.tile);
            }

            if let Some(tid) = art.aboard_transport_id {
                if let Some(ship) = self.units.get(&tid) {
                    art.pos = ship.pos;
                    art.tile = ship.pos.to_tile();
                    art.moving = false;
                } else {
                    // Ship sank/deleted -> safely wash artifact onto nearest walkable shore!
                    let drop_tile = self.map.nearest_walkable(art.tile, 20).unwrap_or(art.tile);
                    art.aboard_transport_id = None;
                    art.board_transport_id = None;
                    art.tile = drop_tile;
                    art.pos = FixedVec2::tile_center(drop_tile);
                    art.path.clear();
                    art.target_tile = None;
                    art.moving = false;
                }
                self.artifacts.insert(aid, art);
                continue;
            }

            // 1) Transport Ship boarding order
            if let Some(tid) = art.board_transport_id {
                let aboard_arts = self
                    .artifacts
                    .values()
                    .filter(|a| a.aboard_transport_id == Some(tid))
                    .count();
                let ship_info = self.units.get(&tid).and_then(|t| {
                    if t.kind == UnitKind::TransportShip && Some(t.owner) == art.owner {
                        let cap_ok = t.passengers.len() + aboard_arts
                            < self.effective_transport_capacity(t.owner, t.kind);
                        Some((t.pos, t.pos.to_tile(), cap_ok))
                    } else {
                        None
                    }
                });
                if let Some((tpos, ttile, cap_ok)) = ship_info {
                    if !cap_ok {
                        art.board_transport_id = None;
                        art.path.clear();
                        art.moving = false;
                    } else if art.pos.distance(tpos) <= Fixed::from_milli(2_800) {
                        art.aboard_transport_id = Some(tid);
                        art.board_transport_id = None;
                        art.path.clear();
                        art.target_tile = None;
                        art.moving = false;
                        art.pos = tpos;
                        art.tile = ttile;
                        self.artifacts.insert(aid, art);
                        continue;
                    } else if art.path.is_empty() {
                        let shore = if self.map.is_walkable(ttile) {
                            ttile
                        } else {
                            self.map.nearest_walkable(ttile, 8).unwrap_or(ttile)
                        };
                        art.path = self.map.find_path(art.pos.to_tile(), shore);
                    }
                } else {
                    art.board_transport_id = None;
                    art.path.clear();
                    art.moving = false;
                }
            }

            // 2) Autonomous rolling movement along path
            if let Some(&next_tile) = art.path.first() {
                let target_pos = FixedVec2::tile_center(next_tile);
                let dx = target_pos.x.raw() - art.pos.x.raw();
                let dy = target_pos.y.raw() - art.pos.y.raw();
                if (dx - dy).abs() > 5 || (dx + dy).abs() > 5 {
                    art.facing_dir = Self::iso_facing_dir(dx, dy);
                }
                let (new_pos, arrived) = art.pos.step_toward(target_pos, artifact_speed);
                art.pos = new_pos;
                art.tile = new_pos.to_tile();
                art.moving = true;
                if arrived {
                    art.path.remove(0);
                    if art.path.is_empty() {
                        art.moving = false;
                        art.target_tile = None;
                    }
                }
            } else {
                art.moving = false;
            }

            // 3) Authentic AoE 1 Artifact Capture: walk any own unit next to it to take ownership & player color!
            let mut nearby_teams: BTreeSet<u8> = BTreeSet::new();
            let mut closest_capturer: Option<(Fixed, PlayerId, u8)> = None;
            for u in self.units.values() {
                let d = u.pos.distance(art.pos);
                if d <= Fixed::from_int(3)
                    && let Some(team) = self.players.get(&u.owner).map(|p| p.team)
                {
                    nearby_teams.insert(team);
                    if closest_capturer.is_none_or(|(best_d, _, _)| d < best_d) {
                        closest_capturer = Some((d, u.owner, team));
                    }
                }
            }
            if nearby_teams.len() == 1
                && let Some((_, cap_pid, cap_team)) = closest_capturer
            {
                if art.controller_team != Some(cap_team) || art.owner.is_none() {
                    art.owner = Some(cap_pid);
                    art.controller_team = Some(cap_team);
                    art.hold_ticks = 0;
                    art.path.clear();
                    art.target_tile = None;
                    art.board_transport_id = None;
                    art.moving = false;
                    sound_events.push((SoundId::ArtifactHeld, art.tile, Some(cap_pid)));
                }
            } else if nearby_teams.len() > 1 {
                art.controller_team = None;
                art.hold_ticks = 0;
            }

            self.artifacts.insert(aid, art);
        }

        // 10c. Tick Ancient Ruins capture & decay Rubble markers
        let ruin_ids: Vec<EntityId> = self.ruins.keys().copied().collect();
        for rid in ruin_ids {
            let Some(mut ruin) = self.ruins.get(&rid).cloned() else {
                continue;
            };
            let rpos = FixedVec2::tile_center(ruin.tile);
            let mut nearby_teams: BTreeSet<u8> = BTreeSet::new();
            let mut closest: Option<(Fixed, PlayerId, u8)> = None;
            for u in self.units.values() {
                let d = u.pos.distance(rpos);
                if d <= Fixed::from_int(3)
                    && let Some(team) = self.players.get(&u.owner).map(|p| p.team)
                {
                    nearby_teams.insert(team);
                    if closest.is_none_or(|(bd, _, _)| d < bd) {
                        closest = Some((d, u.owner, team));
                    }
                }
            }
            if nearby_teams.len() == 1
                && let Some((_, cap_pid, cap_team)) = closest
            {
                if ruin.controller_team != Some(cap_team) || ruin.owner.is_none() {
                    ruin.owner = Some(cap_pid);
                    ruin.controller_team = Some(cap_team);
                    ruin.hold_ticks = 0;
                    sound_events.push((SoundId::ArtifactHeld, ruin.tile, Some(cap_pid)));
                }
            } else if nearby_teams.len() > 1 {
                ruin.controller_team = None;
                ruin.hold_ticks = 0;
            }
            self.ruins.insert(rid, ruin);
        }
        for rb in &mut self.rubble {
            rb.remaining_ticks = rb.remaining_ticks.saturating_sub(1);
        }
        self.rubble.retain(|rb| rb.remaining_ticks > 0);
        for fl in &mut self.flares {
            fl.remaining_ticks = fl.remaining_ticks.saturating_sub(1);
        }
        self.flares.retain(|fl| fl.remaining_ticks > 0);

        // 11. Tick Wonder, Artifact & Ruins Victory timers (Standard victory mode)
        let mut special_winner: Option<u8> = None;
        if self.victory == VictoryCondition::Standard {
            let w_ids: Vec<EntityId> = self.wonder_timers.keys().copied().collect();
            for wid in w_ids {
                if let Some(rem) = self.wonder_timers.get_mut(&wid) {
                    if *rem <= 1 {
                        if let Some(owner) = self.buildings.get(&wid).map(|b| b.owner)
                            && let Some(team) = self.players.get(&owner).map(|p| p.team)
                        {
                            special_winner = Some(team);
                        }
                    } else {
                        *rem -= 1;
                    }
                }
            }

            // Authentic AoE 1 Artifact Victory: ONE team must control ALL artifacts simultaneously
            // to start & maintain the 2000-year countdown!
            let total_arts = self.artifacts.len();
            if total_arts > 0 {
                let first_team = self
                    .artifacts
                    .values()
                    .next()
                    .and_then(|a| a.controller_team);
                let all_same_team = first_team.is_some()
                    && self
                        .artifacts
                        .values()
                        .all(|a| a.controller_team == first_team);
                if all_same_team {
                    if self.artifact_victory_team == first_team {
                        self.artifact_victory_ticks += 1;
                    } else {
                        self.artifact_victory_team = first_team;
                        self.artifact_victory_ticks = 1;
                    }
                    if self.artifact_victory_ticks >= ARTIFACT_VICTORY_TICKS {
                        special_winner = first_team;
                    }
                } else {
                    self.artifact_victory_team = None;
                    self.artifact_victory_ticks = 0;
                }
            }

            // Authentic AoE 1 Ruins Victory: ONE team controls ALL Ancient Ruins simultaneously!
            let total_ruins = self.ruins.len();
            if total_ruins > 0 {
                let first_rteam = self.ruins.values().next().and_then(|r| r.controller_team);
                let all_same_rteam = first_rteam.is_some()
                    && self
                        .ruins
                        .values()
                        .all(|r| r.controller_team == first_rteam);
                if all_same_rteam {
                    if self.ruins_victory_team == first_rteam {
                        self.ruins_victory_ticks += 1;
                    } else {
                        self.ruins_victory_team = first_rteam;
                        self.ruins_victory_ticks = 1;
                    }
                    if self.ruins_victory_ticks >= ARTIFACT_VICTORY_TICKS {
                        special_winner = first_rteam;
                    }
                } else {
                    self.ruins_victory_team = None;
                    self.ruins_victory_ticks = 0;
                }
            }
        } else if self.victory == VictoryCondition::Score {
            if let Some(winner) = self
                .players
                .values()
                .filter(|p| !p.defeated && p.score() >= SCORE_VICTORY_TARGET)
                .max_by_key(|p| (p.score(), p.player_id))
            {
                special_winner = Some(winner.team);
            }
        } else if self.victory == VictoryCondition::TimeLimit
            && self.tick >= TIME_LIMIT_VICTORY_TICKS
            && let Some(winner) = self
                .players
                .values()
                .filter(|p| !p.defeated)
                .max_by_key(|p| (p.score(), p.player_id))
        {
            special_winner = Some(winner.team);
        }

        // 11b. Natural soft unit separation (prevents stacking & keeps marching units moving smoothly!)
        self.apply_unit_separation();

        // 11c. Peak villager/army tracking & periodic StatsTimeline sampling (every 30s)
        let player_ids: Vec<PlayerId> = self.players.keys().copied().collect();
        for pid in player_ids {
            let mut vils: u16 = 0;
            let mut army: u16 = 0;
            for u in self.units.values() {
                if u.owner == pid {
                    if u.kind == UnitKind::Villager {
                        vils += 1;
                    } else {
                        army += 1;
                    }
                }
            }
            if let Some(p) = self.players.get_mut(&pid) {
                p.peak_villagers = p.peak_villagers.max(vils);
                p.peak_army = p.peak_army.max(army);
            }
        }
        if self.tick.is_multiple_of(TIMELINE_SAMPLE_TICKS) {
            self.record_timeline_sample();
        }

        for (sound, tile, owner) in sound_events {
            self.emit_event(sound, tile, owner);
        }

        if !self.scenario_triggers.is_empty() && special_winner.is_none() {
            let mut messages = Vec::new();
            'rules: for rule in &mut self.scenario_triggers {
                for player in self.players.values_mut() {
                    if let Some(message) = rule.apply(player, self.tick / SIM_TICKS_PER_SECOND) {
                        messages.push(message);
                        if rule.effect == crate::skirmish::Effect::Victory {
                            special_winner = Some(player.team);
                            break 'rules;
                        }
                    }
                }
            }
            for message in messages {
                self.push_chat(message);
            }
        }
        if let Some(win_team) = special_winner.or_else(|| self.scenario_goal.winner(self)) {
            self.finished = true;
            self.winner_team = Some(win_team);
            self.record_timeline_sample();
            self.emit_event(SoundId::Victory, TileCoord::new(0, 0), None);
        } else {
            self.check_victory();
            if self.finished {
                self.record_timeline_sample();
            }
        }
    }

    /// Pops the next queued order for a builder villager, or auto-chains to a nearby unfinished
    /// friendly building within 8 tiles (authentic AoE 1 Arbeiterkette!).
    fn assign_next_build_or_idle(&mut self, unit: &mut Unit, last_center: Option<FixedVec2>) {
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

    /// Deterministic O(N) fixed-point soft separation so units never stack invisibly on one pixel.
    /// Walking units only receive lateral separation (never pushed backward) so they never get stuck!
    fn apply_unit_separation(&mut self) {
        const MIN_SEP: i64 = 560; // ~0.56 tiles
        const MAX_PUSH: i64 = 26; // max milli-tiles per tick

        let mut grid: BTreeMap<(i32, i32), Vec<EntityId>> = BTreeMap::new();
        for u in self.units.values() {
            let t = u.pos.to_tile();
            grid.entry((t.x, t.y)).or_default().push(u.id);
        }

        let ids: Vec<EntityId> = self.units.keys().copied().collect();
        let mut nudges: Vec<(EntityId, i64, i64)> = Vec::new();
        for uid in ids {
            let Some(u) = self.units.get(&uid) else {
                continue;
            };
            let is_naval = u.kind.is_naval();
            let u_tile = u.pos.to_tile();
            let mut push_x: i64 = 0;
            let mut push_y: i64 = 0;

            for dy in -1..=1 {
                for dx in -1..=1 {
                    let Some(bucket) = grid.get(&(u_tile.x + dx, u_tile.y + dy)) else {
                        continue;
                    };
                    for &oid in bucket {
                        if oid == uid {
                            continue;
                        }
                        let Some(o) = self.units.get(&oid) else {
                            continue;
                        };
                        if o.kind.is_naval() != is_naval {
                            continue;
                        }
                        let mut rx = u.pos.x.raw() - o.pos.x.raw();
                        let mut ry = u.pos.y.raw() - o.pos.y.raw();
                        if rx == 0 && ry == 0 {
                            // Deterministic tie-breaker when two units spawned on exact same spot
                            let angle =
                                ((uid.wrapping_mul(73) ^ oid.wrapping_mul(31)) % 360) as i32;
                            let (ax, ay) = angle_to_offset(angle, 10);
                            rx = i64::from(ax) * 10;
                            ry = i64::from(ay) * 10;
                        }
                        let dist_sq = rx.saturating_mul(rx) + ry.saturating_mul(ry);
                        if dist_sq < MIN_SEP * MIN_SEP {
                            let dist = isqrt_i64(dist_sq).max(1);
                            let overlap = MIN_SEP - dist;
                            let strength = (overlap * 28) / MIN_SEP;
                            push_x += (rx * strength) / dist;
                            push_y += (ry * strength) / dist;
                        }
                    }
                }
            }

            if push_x == 0 && push_y == 0 {
                continue;
            }
            // Anti-stuck rule: walking units keep only the lateral component (never pushed backward!)
            if !u.path.is_empty()
                && let Some(&wp) = u.path.first()
            {
                let wp_pos = FixedVec2::tile_center(wp);
                let fx = wp_pos.x.raw() - u.pos.x.raw();
                let fy = wp_pos.y.raw() - u.pos.y.raw();
                let f_len_sq = fx * fx + fy * fy;
                if f_len_sq > 0 {
                    let dot = push_x * fx + push_y * fy;
                    if dot < 0 {
                        push_x -= (dot * fx) / f_len_sq;
                        push_y -= (dot * fy) / f_len_sq;
                    }
                }
                push_x /= 2;
                push_y /= 2;
            }
            let mag_sq = push_x * push_x + push_y * push_y;
            if mag_sq > MAX_PUSH * MAX_PUSH {
                let mag = isqrt_i64(mag_sq).max(1);
                push_x = (push_x * MAX_PUSH) / mag;
                push_y = (push_y * MAX_PUSH) / mag;
            }
            if push_x != 0 || push_y != 0 {
                nudges.push((uid, push_x, push_y));
            }
        }

        for (uid, dx, dy) in nudges {
            if let Some(u) = self.units.get(&uid) {
                let is_naval = u.kind.is_naval();
                let np = FixedVec2::new(
                    Fixed::from_milli(u.pos.x.raw() + dx),
                    Fixed::from_milli(u.pos.y.raw() + dy),
                );
                let nt = np.to_tile();
                if self.map.is_traversable(nt, is_naval)
                    && let Some(u_mut) = self.units.get_mut(&uid)
                {
                    u_mut.pos = np;
                }
            }
        }
    }

    fn record_timeline_sample(&mut self) {
        let time_secs = (self.tick / SIM_TICKS_PER_SECOND) as u32;
        if self
            .timeline
            .last()
            .is_some_and(|s| s.time_secs == time_secs)
        {
            self.timeline.pop();
        }
        let mut pts = Vec::with_capacity(self.players.len());
        for p in self.players.values() {
            let mut vils: u16 = 0;
            let mut mil: u16 = 0;
            for u in self.units.values() {
                if u.owner == p.player_id {
                    if u.kind == UnitKind::Villager {
                        vils += 1;
                    } else {
                        mil += 1;
                    }
                }
            }
            pts.push(PlayerTimelinePoint {
                player_id: p.player_id,
                score: p.score(),
                economy_score: p.economy_score(),
                military_score: p.military_score(),
                tech_score: p.tech_score(),
                population: vils + mil,
                villagers: vils,
                military_units: mil,
                resources_total: u64::from(p.food)
                    + u64::from(p.wood)
                    + u64::from(p.gold)
                    + u64::from(p.stone),
            });
        }
        self.timeline.push(StatsSample {
            time_secs,
            players: pts,
        });
        if self.timeline.len() > 240 {
            self.timeline.remove(1); // Keep t=0 and drop oldest interior sample if match runs >2h
        }
    }

    /// Deterministic 8-way isometric screen compass direction (`0=E, 1=SE, 2=S, 3=SW, 4=W, 5=NW, 6=N, 7=NE`).
    /// Accounts for the exact 2:1 isometric projection (`screen_x ∝ 2*(dx-dy)`, `screen_y ∝ dx+dy`)
    /// so every cardinal and diagonal tile step faces its true on-screen visual direction.
    fn iso_facing_dir(dx: i64, dy: i64) -> u8 {
        let horiz = (dx - dy) * 2;
        let vert = dx + dy;
        let abs_h = horiz.abs();
        let abs_v = vert.abs();
        if abs_h * 5 > abs_v * 12 {
            if horiz >= 0 { 0 } else { 4 }
        } else if abs_v * 5 > abs_h * 12 {
            if vert >= 0 { 2 } else { 6 }
        } else if horiz >= 0 {
            if vert >= 0 { 1 } else { 7 }
        } else if vert >= 0 {
            3
        } else {
            5
        }
    }

    fn face_toward(unit: &mut Unit, target: FixedVec2) {
        let dx = target.x.raw() - unit.pos.x.raw();
        let dy = target.y.raw() - unit.pos.y.raw();
        let horiz = dx - dy;
        let vert = dx + dy;
        if horiz < -5 {
            unit.facing_left = true;
        } else if horiz > 5 {
            unit.facing_left = false;
        }
        if horiz.abs() > 5 || vert.abs() > 5 {
            unit.facing_dir = Self::iso_facing_dir(dx, dy);
        }
    }

    fn advance_along_path(unit: &mut Unit, speed: Fixed, map: &IsoMap) {
        if let Some(&next_tile) = unit.path.first() {
            let target_pos = FixedVec2::tile_center(next_tile);
            Self::face_toward(unit, target_pos);
            // Authentic AoE 1 Hill Slope Movement: climbing uphill slows land units (~68%), downhill slightly faster (~112%).
            let eff_speed = if unit.kind.is_naval() {
                speed
            } else {
                let cur_e = map.elevation_at(unit.pos.to_tile());
                let nxt_e = map.elevation_at(next_tile);
                match nxt_e.cmp(&cur_e) {
                    std::cmp::Ordering::Greater => {
                        Fixed::from_milli(((speed.raw() * 68) / 100).max(18))
                    }
                    std::cmp::Ordering::Less => Fixed::from_milli((speed.raw() * 112) / 100),
                    std::cmp::Ordering::Equal => speed,
                }
            };
            let (new_pos, arrived) = unit.pos.step_toward(target_pos, eff_speed);
            unit.pos = new_pos;
            if arrived {
                unit.path.remove(0);
            }
        }
    }

    fn check_victory(&mut self) {
        if self.players.len() <= 1 || self.finished {
            return;
        }
        let player_ids: Vec<PlayerId> = self.players.keys().copied().collect();
        for pid in player_ids {
            let has_units = self.units.values().any(|u| u.owner == pid);
            // Authentic AoE 1 defeat rule: lone leftover Farms or Stone Walls do not keep an eliminated empire alive.
            let has_buildings = self.buildings.values().any(|b| {
                b.owner == pid && !matches!(b.kind, BuildingKind::Farm | BuildingKind::StoneWall)
            });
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

        // In singleplayer (or any match where human players participate), if ALL human players
        // have been defeated, end the match automatically instead of letting AIs fight forever!
        let has_any_human = self
            .players
            .keys()
            .any(|pid| !self.ai_players.contains(pid));
        let any_surviving_human = self
            .players
            .values()
            .any(|p| !p.defeated && !self.ai_players.contains(&p.player_id));

        if surviving_teams.len() <= 1 || (has_any_human && !any_surviving_human) {
            self.finished = true;
            self.winner_team = if surviving_teams.len() <= 1 {
                surviving_teams.first().copied()
            } else {
                // Pick the highest-scoring surviving team deterministically
                self.players
                    .values()
                    .filter(|p| !p.defeated)
                    .max_by_key(|p| (p.score(), std::cmp::Reverse(p.team)))
                    .map(|p| p.team)
            };
            self.emit_event(SoundId::Victory, TileCoord::new(0, 0), None);
        }
    }

    /// Computes a canonical 32-byte Blake3 hash of the entire simulation state.
    #[must_use]
    pub fn state_hash(&self) -> [u8; 32] {
        let mut hasher = blake3::Hasher::new();
        hasher.update(&self.tick.to_le_bytes());
        hasher.update(&self.turn.to_le_bytes());
        if self.scenario_goal != crate::skirmish::Goal::Standard {
            hasher.update(&[self.scenario_goal as u8]);
        }
        if !self.scenario_triggers.is_empty() {
            hasher.update(
                &serde_json::to_vec(&self.scenario_triggers).expect("serializable triggers"),
            );
        }
        if !self.controllers.is_empty() {
            hasher
                .update(&serde_json::to_vec(&self.controllers).expect("serializable build orders"));
        }

        for p in self.players.values() {
            hasher.update(&[
                p.player_id,
                p.team,
                p.civ as u8,
                p.age as u8,
                u8::from(p.defeated),
            ]);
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
            for (&other, &st) in &p.diplomacy {
                hasher.update(&[other, st as u8]);
            }
        }

        for u in self.units.values() {
            hasher.update(&u.id.to_le_bytes());
            hasher.update(&[u.owner, u.kind as u8, u.stance as u8, u.facing_dir]);
            hasher.update(&u.pos.x.raw().to_le_bytes());
            hasher.update(&u.pos.y.raw().to_le_bytes());
            hasher.update(&u.hp.to_le_bytes());
            hasher.update(&u.carry_amount.to_le_bytes());
            hasher.update(&[u.passengers.len() as u8]);
        }

        for b in self.buildings.values() {
            hasher.update(&b.id.to_le_bytes());
            hasher.update(&[b.owner, b.kind as u8]);
            hasher.update(&b.tile.x.to_le_bytes());
            hasher.update(&b.tile.y.to_le_bytes());
            hasher.update(&b.hp.to_le_bytes());
            hasher.update(&b.build_progress.to_le_bytes());
            if let Some(order) = b.research {
                match order.target {
                    Research::Advance(age) => hasher.update(&[1, age as u8]),
                    Research::Tech(id) => hasher.update(&[2, id as u8]),
                };
                hasher.update(&order.remaining.to_le_bytes());
            } else {
                hasher.update(&[0]);
            }
        }

        for r in self.resources.values() {
            hasher.update(&r.id.to_le_bytes());
            hasher.update(&[r.kind as u8, u8::from(r.alive), r.facing_dir]);
            hasher.update(&r.pos.x.raw().to_le_bytes());
            hasher.update(&r.pos.y.raw().to_le_bytes());
            hasher.update(&r.hp.to_le_bytes());
            hasher.update(&r.remaining.to_le_bytes());
        }

        for proj in self.projectiles.values() {
            hasher.update(&proj.id.to_le_bytes());
            hasher.update(&proj.pos.x.raw().to_le_bytes());
            hasher.update(&proj.pos.y.raw().to_le_bytes());
        }

        for a in self.artifacts.values() {
            hasher.update(&a.id.to_le_bytes());
            hasher.update(&a.pos.x.raw().to_le_bytes());
            hasher.update(&a.pos.y.raw().to_le_bytes());
            hasher.update(&[
                a.owner.unwrap_or(255),
                a.controller_team.unwrap_or(255),
                a.facing_dir,
                u8::from(a.aboard_transport_id.is_some()),
            ]);
        }

        hasher.update(&self.map.elevation);
        hasher.update(&(self.cheat_log.len() as u32).to_le_bytes());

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
                let mut food_workers: u16 = 0;
                let mut lumber_workers: u16 = 0;
                let mut gold_workers: u16 = 0;
                let mut stone_workers: u16 = 0;
                let mut idle_workers: u16 = 0;
                for u in self.units.values() {
                    if u.owner != p.player_id || u.kind != UnitKind::Villager {
                        continue;
                    }
                    match u.order {
                        UnitOrder::Idle => idle_workers = idle_workers.saturating_add(1),
                        UnitOrder::Gather { resource_id } => {
                            if let Some(rk) = self.resources.get(&resource_id).map(|r| r.kind) {
                                match rk {
                                    ResourceKind::Food => food_workers += 1,
                                    ResourceKind::Wood => lumber_workers += 1,
                                    ResourceKind::Gold => gold_workers += 1,
                                    ResourceKind::Stone => stone_workers += 1,
                                }
                            }
                        }
                        UnitOrder::ReturnResource { .. } => {
                            if let Some(rk) = u.carry_kind {
                                match rk {
                                    ResourceKind::Food => food_workers += 1,
                                    ResourceKind::Wood => lumber_workers += 1,
                                    ResourceKind::Gold => gold_workers += 1,
                                    ResourceKind::Stone => stone_workers += 1,
                                }
                            }
                        }
                        _ => {}
                    }
                }
                RenderPlayerHud {
                    player_id: p.player_id,
                    username: p.username.clone(),
                    color_id: p.color as u8,
                    color_rgb: p.color.rgb(),
                    team: p.team,
                    civ: p.civ,
                    is_ai: p.is_ai,
                    ai_difficulty: p.ai_difficulty,
                    age: p.age,
                    food: p.food,
                    wood: p.wood,
                    gold: p.gold,
                    stone: p.stone,
                    pop_current: self.player_population(p.player_id),
                    pop_capacity: self.player_pop_capacity(p.player_id),
                    pop_limit: self.pop_limit,
                    techs: p.techs.iter().copied().collect(),
                    diplomacy: p.diplomacy.clone(),
                    defeated: p.defeated,
                    score: p.score(),
                    units_killed: p.units_killed,
                    has_market,
                    workers_food: food_workers,
                    workers_wood: lumber_workers,
                    workers_gold: gold_workers,
                    workers_stone: stone_workers,
                    workers_idle: idle_workers,
                    auto_reseed_farms: p.auto_reseed_farms,
                    cheats_count: p.cheats_count,
                    god_mode: p.god_mode,
                    steroids_mode: p.steroids_mode,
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
            .map(|u| {
                let attack_cd_ticks = if u.anim_state == UnitAnimState::Attack {
                    if u.kind == UnitKind::Villager
                        && u.villager_role == VillagerRole::Hunter
                        && matches!(u.order, UnitOrder::Gather { .. })
                    {
                        22
                    } else {
                        self.effective_unit_cooldown(u.owner, u.kind)
                    }
                } else {
                    0
                };
                let attack_elapsed_ms = if attack_cd_ticks > 0 {
                    if u.attack_windup_ticks > 0 {
                        u32::from(
                            u.attack_windup_total_ticks
                                .saturating_sub(u.attack_windup_ticks),
                        ) * 50
                    } else if u.attack_windup_total_ticks > 0 {
                        let post_ticks =
                            attack_cd_ticks.saturating_sub(u.attack_windup_total_ticks);
                        u32::from(
                            u.attack_windup_total_ticks + post_ticks.saturating_sub(u.action_timer),
                        ) * 50
                    } else {
                        u32::from(attack_cd_ticks.saturating_sub(u.action_timer)) * 50
                    }
                } else {
                    0
                };
                let attack_cooldown_ms = u32::from(attack_cd_ticks) * 50;
                let base_spd_raw = unit_stats(u.kind).speed_per_tick.raw().max(1);
                let mut eff_spd_raw = self.effective_unit_speed(u.owner, u.kind).raw();
                if u.anim_state == UnitAnimState::Walk
                    && let Some(&next_tile) = u.path.first()
                {
                    let cur_e = self.map.elevation_at(u.pos.to_tile());
                    let nxt_e = self.map.elevation_at(next_tile);
                    if nxt_e > cur_e {
                        eff_spd_raw = (eff_spd_raw * 3) / 4;
                    } else if nxt_e < cur_e {
                        eff_spd_raw = (eff_spd_raw * 11) / 10;
                    }
                }
                let walk_speed_ratio_milli =
                    ((eff_spd_raw * 1_000) / base_spd_raw).clamp(400, 2_500) as u16;
                RenderUnit {
                    id: u.id,
                    owner: u.owner,
                    kind: u.kind,
                    sprite: SpriteId::from(u.kind),
                    pos_x_milli: u.pos.x.raw(),
                    pos_y_milli: u.pos.y.raw(),
                    hp: u.hp,
                    max_hp: u.max_hp,
                    attack: self.effective_unit_attack(u.owner, u.kind),
                    armor: self.effective_unit_armor(u.owner, u.kind, false),
                    ranged_armor: self.effective_unit_armor(u.owner, u.kind, true),
                    carrying: if u.carry_amount > 0 {
                        u.carry_kind
                    } else {
                        None
                    },
                    carry_amount: u.carry_amount,
                    facing_left: u.facing_left,
                    facing_dir: u.facing_dir,
                    anim_state: u.anim_state,
                    villager_role: u.villager_role,
                    stance: u.stance,
                    passengers: (u.passengers.len()
                        + self
                            .artifacts
                            .values()
                            .filter(|a| a.aboard_transport_id == Some(u.id))
                            .count()) as u8,
                    is_idle: matches!(u.order, UnitOrder::Idle),
                    is_returning: matches!(u.order, UnitOrder::ReturnResource { .. }),
                    display_name: self.players.get(&u.owner).map_or_else(
                        || format!("{:?}", u.kind),
                        |p| unit_display_name(u.kind, &p.techs).to_string(),
                    ),
                    upgrade_tier: self
                        .players
                        .get(&u.owner)
                        .map_or(0, |p| unit_upgrade_bonuses(u.kind, &p.techs).tier),
                    faith: u.faith,
                    trade_resource: u.trade_resource,
                    trade_gold: match u.order {
                        UnitOrder::TradeDock { carrying_gold, .. } => carrying_gold,
                        _ => 0,
                    },
                    reload_ms: u32::from(self.effective_unit_cooldown(u.owner, u.kind)) * 50,
                    range_milli: self.effective_unit_range(u.owner, u.kind).raw(),
                    speed_milli: self.effective_unit_speed(u.owner, u.kind).raw()
                        * SIM_TICKS_PER_SECOND as i64,
                    attack_elapsed_ms,
                    attack_cooldown_ms,
                    walk_speed_ratio_milli,
                }
            })
            .collect();

        let corpses = self
            .corpses
            .values()
            .filter(|c| {
                viewer_team
                    .is_none_or(|vt| self.fog.visibility_at(vt, c.pos.to_tile()) >= FOG_EXPLORED)
            })
            .map(|c| {
                let done = c.max_ticks.saturating_sub(c.remaining_ticks);
                let pct = ((u32::from(done) * 100) / u32::from(c.max_ticks.max(1))) as u8;
                RenderCorpse {
                    elapsed_ms: u32::from(done) * 50,
                    upgrade_tier: self
                        .players
                        .get(&c.owner)
                        .map_or(0, |p| unit_upgrade_bonuses(c.kind, &p.techs).tier),
                    id: c.id,
                    owner: c.owner,
                    kind: c.kind,
                    sprite: c.sprite,
                    pos_x_milli: c.pos.x.raw(),
                    pos_y_milli: c.pos.y.raw(),
                    facing_left: c.facing_left,
                    progress_pct: pct,
                }
            })
            .collect();

        let buildings: Vec<RenderBuilding> = if let Some(vt) = viewer_team
            && self.reveal_map != RevealMap::AllVisible
        {
            let mut out: Vec<RenderBuilding> = Vec::new();
            let mut seen_ids: BTreeSet<EntityId> = BTreeSet::new();
            for b in self.buildings.values() {
                let same_team = self.players.get(&b.owner).is_some_and(|p| p.team == vt);
                if same_team || self.building_visible_to_team(vt, b.tile, b.footprint) {
                    seen_ids.insert(b.id);
                    out.push(self.build_render_building(b));
                }
            }
            if let Some(mem) = self.remembered_buildings.get(&vt) {
                for rb in mem.values() {
                    if !seen_ids.contains(&rb.id)
                        && self.fog.visibility_at(vt, rb.tile) >= FOG_EXPLORED
                    {
                        out.push(rb.clone());
                    }
                }
            }
            out
        } else {
            self.buildings
                .values()
                .map(|b| self.build_render_building(b))
                .collect()
        };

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
                pos_x_milli: r.pos.x.raw(),
                pos_y_milli: r.pos.y.raw(),
                remaining: r.remaining,
                is_huntable: r.is_huntable,
                owner: r.owner,
                hp: r.hp,
                max_hp: r.max_hp,
                alive: r.alive,
                facing_dir: r.facing_dir,
                anim_state: r.anim_state,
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
                start_x_milli: proj.start.x.raw(),
                start_y_milli: proj.start.y.raw(),
                pos_x_milli: proj.pos.x.raw(),
                pos_y_milli: proj.pos.y.raw(),
                target_x_milli: proj.target_pos.x.raw(),
                target_y_milli: proj.target_pos.y.raw(),
                flaming: proj.flaming,
            })
            .collect();

        let artifacts = self
            .artifacts
            .values()
            .filter(|a| {
                if a.aboard_transport_id.is_some() {
                    return false;
                }
                if let Some(vt) = viewer_team {
                    if a.owner
                        .and_then(|o| self.players.get(&o))
                        .is_some_and(|p| p.team == vt)
                    {
                        return true;
                    }
                    if a.owner.is_some() {
                        // Moving enemy-owned Artifacts must only appear when directly visible!
                        self.fog.visibility_at(vt, a.tile) == FOG_VISIBLE
                    } else {
                        self.fog.visibility_at(vt, a.tile) >= FOG_EXPLORED
                    }
                } else {
                    true
                }
            })
            .map(|a| RenderArtifact {
                id: a.id,
                tile: a.tile,
                pos_x_milli: a.pos.x.raw(),
                pos_y_milli: a.pos.y.raw(),
                owner: a.owner,
                controller_team: a.controller_team,
                remaining_secs: ARTIFACT_VICTORY_TICKS.saturating_sub(a.hold_ticks)
                    / SIM_TICKS_PER_SECOND,
                facing_dir: a.facing_dir,
                moving: a.moving,
                aboard_transport_id: a.aboard_transport_id,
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

        let artifact_total = self.artifacts.len().min(255) as u8;
        let mut counts_by_team: BTreeMap<u8, u8> = BTreeMap::new();
        for a in self.artifacts.values() {
            if let Some(t) = a.controller_team {
                *counts_by_team.entry(t).or_default() += 1;
            }
        }
        let (artifact_leader_team, artifact_held_by_leader) = counts_by_team
            .into_iter()
            .max_by_key(|&(t, c)| (c, std::cmp::Reverse(t)))
            .map_or((None, 0), |(t, c)| (Some(t), c));
        let artifact_remaining_secs = if self.artifact_victory_team.is_some() {
            ARTIFACT_VICTORY_TICKS.saturating_sub(self.artifact_victory_ticks)
                / SIM_TICKS_PER_SECOND
        } else {
            ARTIFACT_VICTORY_TICKS / SIM_TICKS_PER_SECOND
        };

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
                    || matches!(
                        ev.sound,
                        SoundId::Victory
                            | SoundId::Defeat
                            | SoundId::AgeAdvance
                            | SoundId::WonderStart
                            | SoundId::WonderDone
                            | SoundId::WonderKilled
                            | SoundId::ArtifactHeld
                            | SoundId::ArtifactLost
                    )
            })
            .cloned()
            .collect();

        let ruins = self
            .ruins
            .values()
            .filter(|r| {
                viewer_team.is_none_or(|vt| self.fog.visibility_at(vt, r.tile) >= FOG_EXPLORED)
            })
            .map(|r| RenderRuin {
                id: r.id,
                tile: r.tile,
                owner: r.owner,
                controller_team: r.controller_team,
            })
            .collect();

        let rubble = self
            .rubble
            .iter()
            .filter(|rb| {
                viewer_team.is_none_or(|vt| self.fog.visibility_at(vt, rb.tile) >= FOG_EXPLORED)
            })
            .map(|rb| RenderRubble {
                id: rb.id,
                tile: rb.tile,
                footprint: rb.footprint,
            })
            .collect();

        let ruins_total = self.ruins.len().min(255) as u8;
        let ruins_remaining_secs = if self.ruins_victory_team.is_some() {
            ARTIFACT_VICTORY_TICKS.saturating_sub(self.ruins_victory_ticks) / SIM_TICKS_PER_SECOND
        } else {
            ARTIFACT_VICTORY_TICKS / SIM_TICKS_PER_SECOND
        };

        let summary = if self.finished {
            Some(self.match_summary())
        } else {
            None
        };

        let cliffs = self
            .map
            .cliffs
            .iter()
            .copied()
            .filter(|t| viewer_team.is_none_or(|vt| self.fog.visibility_at(vt, *t) >= FOG_EXPLORED))
            .collect();

        let flares = self
            .flares
            .iter()
            .filter(|fl| {
                let Some(vp_id) = viewer else {
                    return true;
                };
                if fl.player_id == vp_id {
                    return true;
                }
                let same_team = self.players.get(&fl.player_id).map(|p| p.team)
                    == self.players.get(&vp_id).map(|p| p.team);
                let allied = self
                    .players
                    .get(&vp_id)
                    .is_some_and(|p| p.stance_toward(fl.player_id) == DiplomaticStance::Ally);
                same_team || allied
            })
            .cloned()
            .collect();

        RenderSnapshot {
            scenario_goal: self.scenario_goal,
            scenario_triggers: self.scenario_triggers.clone(),
            tick: self.tick,
            turn: self.turn,
            elapsed_secs: self.tick / SIM_TICKS_PER_SECOND,
            map_width: self.map.width,
            map_height: self.map.height,
            map_type: self.map_type,
            victory: self.victory,
            reveal_map: self.reveal_map,
            game_speed: self.game_speed,
            cheats_enabled: self.cheats_enabled,
            auto_reseed_allowed: self.auto_reseed_allowed,
            map_generator: self.map_generator,
            fixed_positions: self.fixed_positions,
            extended_techs: self.ror_techs || self.custom_techs || self.extended_techs,
            ror_techs: self.ror_techs,
            custom_techs: self.custom_techs,
            speed_cheat_mult: self.speed_cheat_mult,
            state_hash: self.state_hash(),
            finished: self.finished,
            winner_team: self.winner_team,
            wonder_countdown_team,
            wonder_remaining_secs,
            artifact_victory_team: self.artifact_victory_team,
            artifact_remaining_secs,
            artifact_total,
            artifact_held_by_leader,
            artifact_leader_team,
            ruins_victory_team: self.ruins_victory_team,
            ruins_remaining_secs,
            ruins_total,
            full_tech_tree: self.full_tech_tree,
            players,
            units,
            corpses,
            buildings,
            resources,
            projectiles,
            artifacts,
            ruins,
            rubble,
            cliffs,
            flares,
            events,
            cheat_log: self.cheat_log.clone(),
            chat_feed: self.chat_feed.clone(),
            recent_taunts: self.recent_taunts.clone(),
            summary,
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
                economy_score: p.economy_score(),
                military_score: p.military_score(),
                tech_score: p.tech_score(),
                religion_score: p.religion_score(),
                units_converted: p.units_converted,
                peak_villagers: p.peak_villagers,
                peak_army: p.peak_army,
                tribute_sent: p.tribute_sent,
                tool_age_secs: p.tool_age_secs,
                bronze_age_secs: p.bronze_age_secs,
                iron_age_secs: p.iron_age_secs,
                food_gathered: p.food_gathered,
                wood_gathered: p.wood_gathered,
                gold_gathered: p.gold_gathered,
                stone_gathered: p.stone_gathered,
                buildings_constructed: p.buildings_constructed,
                buildings_razed: p.buildings_razed,
                techs_researched: p.techs.len() as u32,
                age_reached: p.age as u8,
                cheats_count: p.cheats_count,
            })
            .collect();

        MatchSummary {
            match_id: self.match_id.clone(),
            map_size: self.map_size,
            map_type: self.map_type,
            victory: self.victory,
            duration_secs: self.tick / SIM_TICKS_PER_SECOND,
            winner_team: self.winner_team,
            players,
            cheats_used: self.cheat_log.clone(),
            timeline: self.timeline.clone(),
        }
    }
}

/// Pure-integer deterministic `(dx, dy)` offset from angle in degrees (`0..360`) and radius `r`.
const fn angle_to_offset(deg: i32, r: i32) -> (i32, i32) {
    // 16-sector integer cos/sin table scaled by 1000
    const TABLE: [(i32, i32); 16] = [
        (1000, 0),
        (924, 383),
        (707, 707),
        (383, 924),
        (0, 1000),
        (-383, 924),
        (-707, 707),
        (-924, 383),
        (-1000, 0),
        (-924, -383),
        (-707, -707),
        (-383, -924),
        (0, -1000),
        (383, -924),
        (707, -707),
        (924, -383),
    ];
    let idx = (((deg.rem_euclid(360)) * 16 + 180) / 360) as usize % 16;
    let (cx, sy) = TABLE[idx];
    ((cx * r) / 1000, (sy * r) / 1000)
}

/// Pure-integer square root for non-negative `i64`.
const fn isqrt_i64(n: i64) -> i64 {
    if n <= 0 {
        return 0;
    }
    let mut x = n;
    let mut y = (x + 1) / 2;
    while y < x {
        x = y;
        y = i64::midpoint(x, n / x);
    }
    x
}

use serde::{Deserialize, Serialize};

use crate::lobby::{CivilizationId, MapSize, PlayerColor};

/// In-match player identifier (`0..8`).
pub type PlayerId = u8;

/// Deterministic entity identifier inside a match.
pub type EntityId = u32;

/// Lockstep turn number (increments monotonically from 0).
pub type TurnNumber = u64;

/// Discrete isometric tile coordinate.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct TileCoord {
    pub x: i32,
    pub y: i32,
}

impl TileCoord {
    #[must_use]
    pub const fn new(x: i32, y: i32) -> Self {
        Self { x, y }
    }
}

/// Age progression in AoE 1.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum Age {
    Stone = 0,
    Tool = 1,
    Bronze = 2,
    Iron = 3,
}

/// Resource categories in AoE 1.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum ResourceKind {
    Food = 0,
    Wood = 1,
    Gold = 2,
    Stone = 3,
}

/// Unit types faithful to AoE 1 + Rise of Rome roster.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum UnitKind {
    Villager = 0,
    Clubman = 1,
    Axeman = 2,
    Bowman = 3,
    Scout = 4,
    Swordsman = 5,
    Cavalry = 6,
    Slinger = 7,
    Hoplite = 8,
    Priest = 9,
    Catapult = 10,
    Ballista = 11,
}

/// Building types faithful to AoE 1 + Rise of Rome roster.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum BuildingKind {
    TownCenter = 0,
    House = 1,
    Granary = 2,
    StoragePit = 3,
    Barracks = 4,
    ArcheryRange = 5,
    Stable = 6,
    WatchTower = 7,
    Market = 8,
    Farm = 9,
    StoneWall = 10,
    Temple = 11,
    Academy = 12,
    SiegeWorkshop = 13,
    GovernmentCenter = 14,
    Wonder = 15,
}

/// Researchable technologies faithful to AoE 1 tech tree.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum TechId {
    Toolworking = 0,
    LeatherArmor = 1,
    BronzeShield = 2,
    HuntingDogs = 3,
    Woodworking = 4,
    Domestication = 5,
    GoldMining = 6,
    StoneMining = 7,
    GuardTower = 8,
    MediumWall = 9,
    Architecture = 10,
    Medicine = 11,
}

/// Commands a player can issue during a lockstep turn.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum PlayerCommand {
    /// Move selected units to a target tile.
    MoveUnits {
        unit_ids: Vec<EntityId>,
        target: TileCoord,
    },
    /// Order villagers to gather from a specific resource node (berries, trees, gold, stone, hunt, fish, farm).
    GatherResource {
        unit_ids: Vec<EntityId>,
        resource_id: EntityId,
    },
    /// Order units to attack a target unit or building.
    AttackTarget {
        unit_ids: Vec<EntityId>,
        target_id: EntityId,
    },
    /// Order Priests to heal a friendly unit or convert an enemy unit.
    HealOrConvert {
        priest_ids: Vec<EntityId>,
        target_id: EntityId,
    },
    /// Queue a new unit at a production building.
    TrainUnit {
        building_id: EntityId,
        unit_kind: UnitKind,
    },
    /// Place a new building foundation (or Farm/Wall) and assign builder villagers.
    ConstructBuilding {
        builder_ids: Vec<EntityId>,
        kind: BuildingKind,
        tile: TileCoord,
    },
    /// Order villagers to repair a damaged friendly building.
    RepairBuilding {
        builder_ids: Vec<EntityId>,
        building_id: EntityId,
    },
    /// Research a technology at a tech building.
    ResearchTech { building_id: EntityId, tech: TechId },
    /// Exchange resources at a completed Market.
    MarketTrade {
        sell: ResourceKind,
        buy: ResourceKind,
        amount: u32,
    },
    /// Set rally point for newly trained units at a production building.
    SetRallyPoint {
        building_id: EntityId,
        tile: TileCoord,
    },
    /// Research next Age at a Town Center.
    AdvanceAge { building_id: EntityId },
    /// Stop current orders for selected units.
    StopUnits { unit_ids: Vec<EntityId> },
    /// Voluntarily resign from the match.
    Resign,
}

/// A player command tagged with its authoritative owner.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TurnCommand {
    pub player_id: PlayerId,
    pub command: PlayerCommand,
}

/// Immutable per-player configuration delivered in `MatchInit`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MatchPlayerConfig {
    pub player_id: PlayerId,
    pub user_id: i64,
    pub username: String,
    pub color: PlayerColor,
    pub team: u8,
    pub civ: CivilizationId,
}

/// Deterministic match bootstrap payload sent by server to all clients on match start.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MatchInit {
    pub match_id: String,
    pub seed: u64,
    pub map_size: MapSize,
    pub pop_limit: u16,
    /// Number of simulation ticks per lockstep turn (e.g., 2 ticks @ 20Hz = 10 turns/sec).
    pub ticks_per_turn: u8,
    /// Lockstep command delay in turns (e.g., 2 turns = 200ms).
    pub turn_delay: u8,
    pub players: Vec<MatchPlayerConfig>,
}

/// Authoritative lockstep bundle broadcast by `aoe-server` once per turn.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TurnBundle {
    pub turn: TurnNumber,
    pub commands: Vec<TurnCommand>,
    /// 32-byte Blake3 hash of the server's headless `aoe-sim` world AFTER applying this turn.
    pub server_state_hash: [u8; 32],
}

/// Per-player statistics computed at the end of a match.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MatchPlayerSummary {
    pub player_id: PlayerId,
    pub user_id: i64,
    pub username: String,
    pub team: u8,
    pub civ: CivilizationId,
    pub won: bool,
    pub units_killed: u32,
    pub units_lost: u32,
    pub resources_gathered: u64,
    pub score: u64,
}

/// Match end summary broadcast to clients and persisted into SQLite.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MatchSummary {
    pub match_id: String,
    pub map_size: MapSize,
    pub duration_secs: u64,
    pub winner_team: Option<u8>,
    pub players: Vec<MatchPlayerSummary>,
}

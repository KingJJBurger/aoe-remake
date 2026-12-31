use serde::{Deserialize, Serialize};

use crate::lobby::{
    AiDifficulty, CivilizationId, GameSpeed, MapGeneratorStyle, MapSize, MapType, PlayerColor,
    RevealMap, StartingAge, StartingResources, VictoryCondition,
};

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

/// Unit combat stance (classic RTS micro control).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum UnitStance {
    /// Pursue and attack any enemy in Line of Sight (default).
    #[default]
    Aggressive = 0,
    /// Attack enemies in range, pursue briefly, then return to guard post.
    Defensive = 1,
    /// Hold exact position; only attack enemies already within weapon range.
    StandGround = 2,
    /// Never auto-attack enemies unless explicitly ordered.
    NoAttack = 3,
}

/// Diplomatic relation between two players.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum DiplomaticStance {
    Ally = 0,
    Neutral = 1,
    #[default]
    Enemy = 2,
}

/// Complete unit roster faithful to AoE 1 + Rise of Rome (17 Land + 5 Naval = 22 Units).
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
    CompositeBowman = 12,
    Chariot = 13,
    ChariotArcher = 14,
    HorseArcher = 15,
    WarElephant = 16,
    FishingBoat = 17,
    TradeBoat = 18,
    WarGalley = 19,
    Trireme = 20,
    TransportShip = 21,
    /// Iconic 1997 `BIGDADDY` / `BIGMOMMA` cheat rocket sports car (`Winsett's_Z`).
    BigDaddy = 22,
    /// Iconic 1997 `PHOTON MAN` cheat laser trooper (`Soldier_Laser`).
    PhotonMan = 23,
    /// Iconic 1997 `E=MC2 TROOPER` cheat nuclear splash trooper (`Soldier_Nuker`).
    NukeTrooper = 24,
    /// Iconic 1997 `BIG MOMMA` cheat white sports car (`Winsett's_Z` white).
    BigMomma = 25,
    /// Iconic Rise of Rome `STORMBILLY` cheat robot.
    Stormbilly = 26,
    /// Iconic Rise of Rome `POW` cheat baby on tricycle.
    Pow = 27,
    /// Iconic Rise of Rome `CONVERT THIS!` cheat Saint Francis priest.
    SaintFrancis = 28,
    /// Iconic Rise of Rome `KING ARTHUR` cheat flying dragon bird.
    DragonBird = 29,
    /// Iconic Rise of Rome `GRANTLINKSPENCE` cheat laser bear / animal king.
    LaserBear = 30,
    /// Authentic AoE 1 anti-cavalry Camel Rider (`Soldier-Cavalry4`, Stable, Bronze Age).
    CamelRider = 31,
    /// Authentic AoE 1 armored Elephant Archer (`Soldier-El_Archer`, Archery Range, Iron Age).
    ElephantArcher = 32,
    /// Authentic AoE 1 naval siege Catapult Trireme / Juggernaut (`Boat-War4/5`, Dock, Iron Age).
    CatapultTrireme = 33,
}

impl UnitKind {
    /// True for naval vessels trained at a Dock that navigate Water & Shallows tiles.
    #[must_use]
    pub const fn is_naval(self) -> bool {
        matches!(
            self,
            Self::FishingBoat
                | Self::TradeBoat
                | Self::WarGalley
                | Self::Trireme
                | Self::TransportShip
                | Self::CatapultTrireme
        )
    }

    /// True for special cheat-spawned units.
    #[must_use]
    pub const fn is_cheat_unit(self) -> bool {
        matches!(
            self,
            Self::BigDaddy
                | Self::BigMomma
                | Self::PhotonMan
                | Self::NukeTrooper
                | Self::Stormbilly
                | Self::Pow
                | Self::SaintFrancis
                | Self::DragonBird
                | Self::LaserBear
        )
    }
}

/// Complete building roster faithful to AoE 1 + Rise of Rome (17 Buildings incl. Dock).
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
    Dock = 16,
}

/// Complete researchable technology & unit-upgrade tree faithful to AoE 1 + Rise of Rome.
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
    Metalworking = 12,
    Metallurgy = 13,
    ScaleArmor = 14,
    ChainMail = 15,
    IronShield = 16,
    Wheel = 17,
    Plow = 18,
    Artisanship = 19,
    Coinage = 20,
    BallistaTower = 21,
    FortifiedWall = 22,
    Engineering = 23,
    Writing = 24,
    Mysticism = 25,
    Monotheism = 26,
    // --- Phase P1: Authentic Unit Upgrade Lines ---
    SentryTower = 27,
    ImprovedBowman = 28,
    BroadSwordsman = 29,
    LongSwordsman = 30,
    Legion = 31,
    HeavyCavalry = 32,
    Cataphract = 33,
    ScytheChariot = 34,
    ArmoredElephant = 35,
    Phalanx = 36,
    Centurion = 37,
    HeavyCatapult = 38,
    Helepolis = 39,
    HeavyHorseArcher = 40,
    FishingShip = 41,
    MerchantShip = 42,
    HeavyTransport = 43,
    Juggernaut = 44,
    // --- Phase P1: Missing Original Temple, GovCenter, Market & Shield Techs ---
    Astrology = 45,
    Polytheism = 46,
    Afterlife = 47,
    Fanaticism = 48,
    Jihad = 49,
    Martyrdom = 50,
    Nobility = 51,
    Alchemy = 52,
    Ballistics = 53,
    Aristocracy = 54,
    Siegecraft = 55,
    Logistics = 56,
    Irrigation = 57,
    Craftsmanship = 58,
    TowerShield = 59,
    SmallWall = 60,
    WatchTower = 61,
    LeatherArcher = 62,
    LeatherCavalry = 63,
    ScaleArcher = 64,
    ScaleCavalry = 65,
    ChainArcher = 66,
    ChainCavalry = 67,
    Axe = 68,
    ShortSword = 69,
    CompositeBow = 70,
    CatapultUpgrade = 71,
    WarGalleyUpgrade = 72,
    TriremeUpgrade = 73,
    CatapultTriremeUpgrade = 74,
}

impl TechId {
    pub const ALL: [Self; 75] = [
        Self::Toolworking,
        Self::LeatherArmor,
        Self::BronzeShield,
        Self::HuntingDogs,
        Self::Woodworking,
        Self::Domestication,
        Self::GoldMining,
        Self::StoneMining,
        Self::GuardTower,
        Self::MediumWall,
        Self::Architecture,
        Self::Medicine,
        Self::Metalworking,
        Self::Metallurgy,
        Self::ScaleArmor,
        Self::ChainMail,
        Self::IronShield,
        Self::Wheel,
        Self::Plow,
        Self::Artisanship,
        Self::Coinage,
        Self::BallistaTower,
        Self::FortifiedWall,
        Self::Engineering,
        Self::Writing,
        Self::Mysticism,
        Self::Monotheism,
        Self::SentryTower,
        Self::ImprovedBowman,
        Self::BroadSwordsman,
        Self::LongSwordsman,
        Self::Legion,
        Self::HeavyCavalry,
        Self::Cataphract,
        Self::ScytheChariot,
        Self::ArmoredElephant,
        Self::Phalanx,
        Self::Centurion,
        Self::HeavyCatapult,
        Self::Helepolis,
        Self::HeavyHorseArcher,
        Self::FishingShip,
        Self::MerchantShip,
        Self::HeavyTransport,
        Self::Juggernaut,
        Self::Astrology,
        Self::Polytheism,
        Self::Afterlife,
        Self::Fanaticism,
        Self::Jihad,
        Self::Martyrdom,
        Self::Nobility,
        Self::Alchemy,
        Self::Ballistics,
        Self::Aristocracy,
        Self::Siegecraft,
        Self::Logistics,
        Self::Irrigation,
        Self::Craftsmanship,
        Self::TowerShield,
        Self::SmallWall,
        Self::WatchTower,
        Self::LeatherArcher,
        Self::LeatherCavalry,
        Self::ScaleArcher,
        Self::ScaleCavalry,
        Self::ChainArcher,
        Self::ChainCavalry,
        Self::Axe,
        Self::ShortSword,
        Self::CompositeBow,
        Self::CatapultUpgrade,
        Self::WarGalleyUpgrade,
        Self::TriremeUpgrade,
        Self::CatapultTriremeUpgrade,
    ];
}

/// Commands a player can issue during a lockstep turn.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum PlayerCommand {
    /// Move selected units to a target tile.
    MoveUnits {
        unit_ids: Vec<EntityId>,
        target: TileCoord,
    },
    /// Attack-Move selected military units toward `target`, engaging enemies along the way.
    AttackMove {
        unit_ids: Vec<EntityId>,
        target: TileCoord,
    },
    /// Patrol between current location and `target`, engaging enemies encountered.
    Patrol {
        unit_ids: Vec<EntityId>,
        target: TileCoord,
    },
    /// Change unit combat stance (Aggressive, Defensive, Stand Ground, No Attack).
    SetUnitStance {
        unit_ids: Vec<EntityId>,
        stance: UnitStance,
    },
    /// Order villagers or fishing boats to gather from a specific resource node.
    GatherResource {
        unit_ids: Vec<EntityId>,
        resource_id: EntityId,
    },
    /// Order Trade Boats to run trade routes to another Dock.
    TradeWithDock {
        boat_ids: Vec<EntityId>,
        dock_id: EntityId,
    },
    /// Choose which cargo resource (`Wood`, `Food`, or `Stone`) selected Trade Boats exchange for Gold.
    SetTradeResource {
        boat_ids: Vec<EntityId>,
        resource: ResourceKind,
    },
    /// Order land units to board a friendly Transport Ship.
    LoadTransport {
        unit_ids: Vec<EntityId>,
        transport_id: EntityId,
    },
    /// Order a Transport Ship to disembark all passengers near `target`.
    UnloadTransport {
        transport_id: EntityId,
        target: TileCoord,
    },
    /// Order units to attack a target unit or building.
    AttackTarget {
        unit_ids: Vec<EntityId>,
        target_id: EntityId,
    },
    /// Order Priests to heal a friendly unit or convert an enemy unit (or building with Monotheism).
    HealOrConvert {
        priest_ids: Vec<EntityId>,
        target_id: EntityId,
    },
    /// Queue a new unit at a production building.
    TrainUnit {
        building_id: EntityId,
        unit_kind: UnitKind,
    },
    /// Cancel a queued unit in a production building and refund its cost.
    CancelTrain {
        building_id: EntityId,
        queue_index: u8,
    },
    /// Place a new building foundation (or Farm/Wall/Dock) and assign builder villagers.
    /// When `append` is true (Shift-queue), appends to each builder's `queued_orders`.
    ConstructBuilding {
        builder_ids: Vec<EntityId>,
        kind: BuildingKind,
        tile: TileCoord,
        #[serde(default)]
        append: bool,
    },
    /// Order villagers to repair a damaged (or continue an unfinished) friendly building.
    RepairBuilding {
        builder_ids: Vec<EntityId>,
        building_id: EntityId,
        #[serde(default)]
        append: bool,
    },
    /// Research a technology at a tech building.
    ResearchTech {
        building_id: EntityId,
        tech: TechId,
    },
    /// Exchange resources at a completed Market.
    MarketTrade {
        sell: ResourceKind,
        buy: ResourceKind,
        amount: u32,
    },
    /// Send resource tribute to another player (subject to tribute fee, reduced by Coinage).
    SendTribute {
        target_player: PlayerId,
        resource: ResourceKind,
        amount: u32,
    },
    /// Change diplomatic stance toward another player.
    SetDiplomacy {
        target_player: PlayerId,
        stance: DiplomaticStance,
    },
    /// Set rally point for newly trained units at a production building.
    SetRallyPoint {
        building_id: EntityId,
        tile: TileCoord,
    },
    /// Research next Age at a Town Center.
    AdvanceAge {
        building_id: EntityId,
    },
    /// Stop current orders for selected units.
    StopUnits {
        unit_ids: Vec<EntityId>,
    },
    /// Delete owned units or buildings (Del key).
    DeleteEntities {
        entity_ids: Vec<EntityId>,
    },
    /// Submit an original 1997 or modern cheat code (recorded in deterministic audit log).
    TriggerCheat {
        code: String,
    },
    /// Toggle modern QoL Auto-Reseed Farms for this player.
    SetAutoReseedFarms {
        enabled: bool,
    },
    /// Send a normal player chat message (broadcast to match chat log).
    ChatMessage {
        text: String,
    },
    /// Broadcast a classic AoE 1 voice taunt (`1..=25`).
    SendTaunt {
        taunt_id: u8,
    },
    /// Broadcast a Minimap/World signal flare to teammates and diplomatic allies.
    SendFlare {
        tile: TileCoord,
    },
    /// Voluntarily resign from the match.
    Resign,
    CancelResearch {
        building_id: EntityId,
    },
    /// Spend one priest to immediately convert a visible enemy unit in range.
    SacrificePriest {
        priest_id: EntityId,
        target_id: EntityId,
    },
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
    #[serde(default)]
    pub is_ai: bool,
    #[serde(default)]
    pub ai_difficulty: AiDifficulty,
}

/// Deterministic match bootstrap payload sent by server to all clients on match start.
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MatchInit {
    pub match_id: String,
    pub seed: u64,
    pub map_size: MapSize,
    #[serde(default)]
    pub map_type: MapType,
    pub pop_limit: u16,
    #[serde(default)]
    pub starting_age: StartingAge,
    #[serde(default)]
    pub starting_resources: StartingResources,
    #[serde(default)]
    pub victory: VictoryCondition,
    #[serde(default)]
    pub reveal_map: RevealMap,
    #[serde(default)]
    pub game_speed: GameSpeed,
    #[serde(default)]
    pub full_tech_tree: bool,
    #[serde(default = "default_match_cheats")]
    pub cheats_enabled: bool,
    #[serde(default = "default_match_auto_reseed")]
    pub auto_reseed_allowed: bool,
    #[serde(default)]
    pub map_generator: MapGeneratorStyle,
    #[serde(default)]
    pub fixed_positions: bool,
    /// Legacy combined flag (true when either `ror_techs` or `custom_techs` is enabled).
    #[serde(default = "default_match_tech_ext")]
    pub extended_techs: bool,
    /// Rise of Rome (1998) expansion technologies (Medicine, Logistics, Martyrdom, Tower Shield, Scythe Chariot, Armored Elephant). Default ON.
    #[serde(default = "default_match_tech_ext")]
    pub ror_techs: bool,
    /// Custom remake additions (Hunting Dogs). Default ON.
    #[serde(default = "default_match_tech_ext")]
    pub custom_techs: bool,
    /// Number of simulation ticks per lockstep turn (e.g., 2 ticks @ 20Hz = 10 turns/sec).
    pub ticks_per_turn: u8,
    /// Lockstep command delay in turns (e.g., 2 turns = 200ms).
    pub turn_delay: u8,
    pub players: Vec<MatchPlayerConfig>,
}

const fn default_match_cheats() -> bool {
    true
}

const fn default_match_auto_reseed() -> bool {
    true
}

const fn default_match_tech_ext() -> bool {
    true
}

/// Authoritative lockstep bundle broadcast by `aoe-server` once per turn.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TurnBundle {
    pub turn: TurnNumber,
    pub commands: Vec<TurnCommand>,
    /// 32-byte Blake3 hash of the server's headless `aoe-sim` world AFTER applying this turn.
    pub server_state_hash: [u8; 32],
}

/// Deterministic record of every cheat activated during a match (displayed in Post-Game Summary).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CheatAuditEntry {
    pub tick: u64,
    pub match_seconds: u32,
    pub player_id: PlayerId,
    pub player_name: String,
    pub code: String,
    pub category: String,
    pub effect: String,
}

/// Per-player telemetry snapshot sampled periodically for Post-Game Score Curves.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct PlayerTimelinePoint {
    pub player_id: PlayerId,
    pub score: u64,
    pub economy_score: u64,
    pub military_score: u64,
    pub tech_score: u64,
    pub population: u16,
    pub villagers: u16,
    pub military_units: u16,
    pub resources_total: u64,
}

/// Time-stamped sample across all players in a match.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct StatsSample {
    pub time_secs: u32,
    pub players: Vec<PlayerTimelinePoint>,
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
    #[serde(default)]
    pub economy_score: u64,
    #[serde(default)]
    pub military_score: u64,
    #[serde(default)]
    pub tech_score: u64,
    #[serde(default)]
    pub religion_score: u64,
    #[serde(default)]
    pub units_converted: u32,
    #[serde(default)]
    pub peak_villagers: u16,
    #[serde(default)]
    pub peak_army: u16,
    #[serde(default)]
    pub tribute_sent: u64,
    #[serde(default)]
    pub tool_age_secs: Option<u32>,
    #[serde(default)]
    pub bronze_age_secs: Option<u32>,
    #[serde(default)]
    pub iron_age_secs: Option<u32>,
    #[serde(default)]
    pub food_gathered: u64,
    #[serde(default)]
    pub wood_gathered: u64,
    #[serde(default)]
    pub gold_gathered: u64,
    #[serde(default)]
    pub stone_gathered: u64,
    #[serde(default)]
    pub buildings_constructed: u32,
    #[serde(default)]
    pub buildings_razed: u32,
    #[serde(default)]
    pub techs_researched: u32,
    #[serde(default)]
    pub age_reached: u8,
    #[serde(default)]
    pub cheats_count: u32,
}

/// Match end summary broadcast to clients and persisted into SQLite.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MatchSummary {
    pub match_id: String,
    pub map_size: MapSize,
    #[serde(default)]
    pub map_type: MapType,
    #[serde(default)]
    pub victory: VictoryCondition,
    pub duration_secs: u64,
    pub winner_team: Option<u8>,
    pub players: Vec<MatchPlayerSummary>,
    #[serde(default)]
    pub cheats_used: Vec<CheatAuditEntry>,
    #[serde(default)]
    pub timeline: Vec<StatsSample>,
}

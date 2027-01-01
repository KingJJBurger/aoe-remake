//! Abstract visual, animation, and audio identifiers.
//!
//! The simulation never references concrete file paths, textures, or shader names.
//! Renderers resolve these IDs via `ThemeProvider` / `AssetProvider` so 0 A.D., HQ, Pixel, and
//! Original CD themes work seamlessly in the same multiplayer match.

use aoe_protocol::sim_types::{BuildingKind, ResourceKind, UnitKind};
use serde::{Deserialize, Serialize};

/// Abstract tile terrain identifier.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u16)]
pub enum TileTypeId {
    Grass = 0,
    Dirt = 1,
    Sand = 2,
    Water = 3,
    ForestFloor = 4,
    /// Fordable shallow water: traversable by BOTH land units and naval vessels!
    Shallows = 5,
    /// Open-ocean deep water (original AoE 1 Terrain 22 `Water Dark`, SLP 15003).
    DeepWater = 6,
}

impl TileTypeId {
    #[must_use]
    pub const fn is_water(self) -> bool {
        matches!(self, Self::Water | Self::DeepWater)
    }

    #[must_use]
    pub const fn is_walkable(self) -> bool {
        !self.is_water()
    }

    #[must_use]
    pub const fn is_navigable(self) -> bool {
        matches!(self, Self::Water | Self::DeepWater | Self::Shallows)
    }
}

/// Deterministic high-level animation state for units.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum UnitAnimState {
    #[default]
    Idle = 0,
    Walk = 1,
    Gather = 2,
    Build = 3,
    Attack = 4,
    Heal = 5,
    Convert = 6,
    Death = 7,
}

/// Contextual visual role for Villagers (faithful to AoE 1 1997 loincloth villager -> hunter/lumberjack/miner/builder/butcher/farmer).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum VillagerRole {
    #[default]
    Default = 0,
    Builder = 1,
    Lumberjack = 2,
    Miner = 3,
    Forager = 4,
    Hunter = 5,
    Butcher = 6,
    Farmer = 7,
}

/// Abstract projectile visual type.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum ProjectileKind {
    Arrow = 0,
    Stone = 1,
    Boulder = 2,
    Bolt = 3,
    Laser = 4,
    Rocket = 5,
    Nuke = 6,
    Spear = 7,
}

/// Abstract sprite identifier for entities and props.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u16)]
pub enum SpriteId {
    // Units (100..121)
    UnitVillager = 100,
    UnitClubman = 101,
    UnitAxeman = 102,
    UnitBowman = 103,
    UnitScout = 104,
    UnitSwordsman = 105,
    UnitCavalry = 106,
    UnitSlinger = 107,
    UnitHoplite = 108,
    UnitPriest = 109,
    UnitCatapult = 110,
    UnitBallista = 111,
    UnitCompositeBowman = 112,
    UnitChariot = 113,
    UnitChariotArcher = 114,
    UnitHorseArcher = 115,
    UnitWarElephant = 116,
    UnitFishingBoat = 117,
    UnitTradeBoat = 118,
    UnitWarGalley = 119,
    UnitTrireme = 120,
    UnitTransportShip = 121,
    UnitBigDaddy = 122,
    UnitPhotonMan = 123,
    UnitNukeTrooper = 124,
    UnitBigMomma = 125,
    UnitStormbilly = 126,
    UnitPow = 127,
    UnitSaintFrancis = 128,
    UnitDragonBird = 129,
    UnitLaserBear = 130,
    UnitCamelRider = 131,
    UnitElephantArcher = 132,
    UnitCatapultTrireme = 133,

    // Buildings (200..216)
    BuildingTownCenter = 200,
    BuildingHouse = 201,
    BuildingGranary = 202,
    BuildingStoragePit = 203,
    BuildingBarracks = 204,
    BuildingArcheryRange = 205,
    BuildingStable = 206,
    BuildingWatchTower = 207,
    BuildingMarket = 208,
    BuildingFarm = 209,
    BuildingStoneWall = 210,
    BuildingTemple = 211,
    BuildingAcademy = 212,
    BuildingSiegeWorkshop = 213,
    BuildingGovernmentCenter = 214,
    BuildingWonder = 215,
    BuildingDock = 216,

    // Resources & Map Objectives (300..308)
    ResourceBerryBush = 300,
    ResourceTree = 301,
    ResourceGoldMine = 302,
    ResourceStoneMine = 303,
    ResourceGazelle = 304,
    ResourceElephant = 305,
    ResourceFish = 306,
    ResourceFarmPlot = 307,
    MapArtifact = 308,
    ResourceLion = 309,
    ResourceTreeStump = 310,
    MapRuin = 311,
    Rubble = 312,
    ResourceCrocodile = 313,
    ResourceWhale = 314,
}

impl From<UnitKind> for SpriteId {
    fn from(kind: UnitKind) -> Self {
        match kind {
            UnitKind::Villager => Self::UnitVillager,
            UnitKind::Clubman => Self::UnitClubman,
            UnitKind::Axeman => Self::UnitAxeman,
            UnitKind::Bowman => Self::UnitBowman,
            UnitKind::Scout => Self::UnitScout,
            UnitKind::Swordsman => Self::UnitSwordsman,
            UnitKind::Cavalry => Self::UnitCavalry,
            UnitKind::Slinger => Self::UnitSlinger,
            UnitKind::Hoplite => Self::UnitHoplite,
            UnitKind::Priest => Self::UnitPriest,
            UnitKind::Catapult => Self::UnitCatapult,
            UnitKind::Ballista => Self::UnitBallista,
            UnitKind::CompositeBowman => Self::UnitCompositeBowman,
            UnitKind::Chariot => Self::UnitChariot,
            UnitKind::ChariotArcher => Self::UnitChariotArcher,
            UnitKind::HorseArcher => Self::UnitHorseArcher,
            UnitKind::WarElephant => Self::UnitWarElephant,
            UnitKind::FishingBoat => Self::UnitFishingBoat,
            UnitKind::TradeBoat => Self::UnitTradeBoat,
            UnitKind::WarGalley => Self::UnitWarGalley,
            UnitKind::Trireme => Self::UnitTrireme,
            UnitKind::TransportShip => Self::UnitTransportShip,
            UnitKind::BigDaddy => Self::UnitBigDaddy,
            UnitKind::BigMomma => Self::UnitBigMomma,
            UnitKind::PhotonMan => Self::UnitPhotonMan,
            UnitKind::NukeTrooper => Self::UnitNukeTrooper,
            UnitKind::Stormbilly => Self::UnitStormbilly,
            UnitKind::Pow => Self::UnitPow,
            UnitKind::SaintFrancis => Self::UnitSaintFrancis,
            UnitKind::DragonBird => Self::UnitDragonBird,
            UnitKind::LaserBear => Self::UnitLaserBear,
            UnitKind::CamelRider => Self::UnitCamelRider,
            UnitKind::ElephantArcher => Self::UnitElephantArcher,
            UnitKind::CatapultTrireme => Self::UnitCatapultTrireme,
        }
    }
}

impl From<BuildingKind> for SpriteId {
    fn from(kind: BuildingKind) -> Self {
        match kind {
            BuildingKind::TownCenter => Self::BuildingTownCenter,
            BuildingKind::House => Self::BuildingHouse,
            BuildingKind::Granary => Self::BuildingGranary,
            BuildingKind::StoragePit => Self::BuildingStoragePit,
            BuildingKind::Barracks => Self::BuildingBarracks,
            BuildingKind::ArcheryRange => Self::BuildingArcheryRange,
            BuildingKind::Stable => Self::BuildingStable,
            BuildingKind::WatchTower => Self::BuildingWatchTower,
            BuildingKind::Market => Self::BuildingMarket,
            BuildingKind::Farm => Self::BuildingFarm,
            BuildingKind::StoneWall => Self::BuildingStoneWall,
            BuildingKind::Temple => Self::BuildingTemple,
            BuildingKind::Academy => Self::BuildingAcademy,
            BuildingKind::SiegeWorkshop => Self::BuildingSiegeWorkshop,
            BuildingKind::GovernmentCenter => Self::BuildingGovernmentCenter,
            BuildingKind::Wonder => Self::BuildingWonder,
            BuildingKind::Dock => Self::BuildingDock,
        }
    }
}

impl From<ResourceKind> for SpriteId {
    fn from(kind: ResourceKind) -> Self {
        match kind {
            ResourceKind::Food => Self::ResourceBerryBush,
            ResourceKind::Wood => Self::ResourceTree,
            ResourceKind::Gold => Self::ResourceGoldMine,
            ResourceKind::Stone => Self::ResourceStoneMine,
        }
    }
}

/// Abstract audio cue identifier resolved by the client's audio manager.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u16)]
pub enum SoundId {
    UnitSelect = 1,
    UnitMove = 2,
    GatherChop = 3,
    BuildHammer = 4,
    AttackHit = 5,
    BowShoot = 6,
    BuildingComplete = 7,
    UnitTrained = 8,
    AgeAdvance = 9,
    UnitDeath = 10,
    Victory = 11,
    CatapultHit = 12,
    PriestHeal = 13,
    PriestConvert = 14,
    FishSplash = 15,
    MarketTrade = 16,
    TechResearched = 17,
    Tribute = 18,
    CheatActivated = 19,
    LionAttack = 20,
    LionDeath = 21,
    GatherMine = 22,
    GatherForage = 23,
    GatherHunt = 24,
    BallistaShoot = 25,
    CatapultFire = 26,
    BuildingDestroyed = 27,
    MilitaryTrained = 28,
    ConvertDone = 29,
    ArtifactHeld = 30,
    ArtifactLost = 31,
    WonderStart = 32,
    WonderDone = 33,
    WonderKilled = 34,
    ShipSink = 35,
    Defeat = 36,
    UnderAttack = 37,
    Flare = 38,
    GatherButcher = 39,
    CavalryDeath = 40,
    ScoutDeath = 41,
    ChariotDeath = 42,
    SiegeDeath = 43,
    ElephantDeath = 44,
    PreyDeath = 45,
    AlligatorDeath = 46,
}

impl SoundId {
    /// Returns the authentic death sound for a killed unit kind.
    #[must_use]
    pub const fn death_for_unit(kind: UnitKind) -> Self {
        if kind.is_naval() {
            return Self::ShipSink;
        }
        match kind {
            UnitKind::Scout => Self::ScoutDeath,
            UnitKind::Cavalry | UnitKind::HorseArcher | UnitKind::CamelRider => Self::CavalryDeath,
            UnitKind::Chariot | UnitKind::ChariotArcher => Self::ChariotDeath,
            UnitKind::Catapult
            | UnitKind::Ballista
            | UnitKind::BigDaddy
            | UnitKind::BigMomma
            | UnitKind::Stormbilly => Self::SiegeDeath,
            UnitKind::WarElephant | UnitKind::ElephantArcher => Self::ElephantDeath,
            UnitKind::LaserBear | UnitKind::DragonBird => Self::LionDeath,
            _ => Self::UnitDeath,
        }
    }

    /// Returns the authentic death sound for a killed wild animal sprite.
    #[must_use]
    pub const fn death_for_animal(sprite: SpriteId) -> Self {
        match sprite {
            SpriteId::ResourceLion => Self::LionDeath,
            SpriteId::ResourceCrocodile => Self::AlligatorDeath,
            SpriteId::ResourceElephant => Self::ElephantDeath,
            _ => Self::PreyDeath,
        }
    }
}

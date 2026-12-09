//! Abstract visual, animation, and audio identifiers.
//!
//! The simulation never references concrete file paths, textures, or shader names.
//! Renderers resolve these IDs via `ThemeProvider` / `AssetProvider` so HQ, Pixel, and future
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
}

impl TileTypeId {
    #[must_use]
    pub const fn is_walkable(self) -> bool {
        !matches!(self, Self::Water)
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
}

/// Abstract sprite identifier for entities and props.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u16)]
pub enum SpriteId {
    // Units
    UnitVillager = 100,
    UnitClubman = 101,
    UnitAxeman = 102,
    UnitBowman = 103,
    UnitScout = 104,
    UnitSwordsman = 105,
    UnitCavalry = 106,

    // Buildings
    BuildingTownCenter = 200,
    BuildingHouse = 201,
    BuildingGranary = 202,
    BuildingStoragePit = 203,
    BuildingBarracks = 204,
    BuildingArcheryRange = 205,
    BuildingStable = 206,
    BuildingWatchTower = 207,

    // Resources
    ResourceBerryBush = 300,
    ResourceTree = 301,
    ResourceGoldMine = 302,
    ResourceStoneMine = 303,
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
}

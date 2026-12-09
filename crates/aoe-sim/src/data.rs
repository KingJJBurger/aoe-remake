//! Faithful Age of Empires 1 (1997 / Rise of Rome) unit, building, and age cost/stat tables.

use aoe_protocol::sim_types::{Age, BuildingKind, ResourceKind, UnitKind};
use serde::{Deserialize, Serialize};

use crate::fixed::Fixed;

/// Four classic AoE 1 resource stockpiles.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct ResourceCost {
    pub food: u32,
    pub wood: u32,
    pub gold: u32,
    pub stone: u32,
}

impl ResourceCost {
    #[must_use]
    pub const fn new(food: u32, wood: u32, gold: u32, stone: u32) -> Self {
        Self {
            food,
            wood,
            gold,
            stone,
        }
    }

    #[must_use]
    pub const fn total(self) -> u64 {
        self.food as u64 + self.wood as u64 + self.gold as u64 + self.stone as u64
    }
}

/// Static combat and economy attributes for a `UnitKind`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct UnitStats {
    pub cost: ResourceCost,
    pub max_hp: i32,
    pub attack: i32,
    pub armor: i32,
    /// Attack range in fixed tiles (`1_200` = melee 1.2 tiles).
    pub range: Fixed,
    /// Movement speed in milli-tiles per simulation tick (at 20 Hz).
    pub speed_per_tick: Fixed,
    /// Attack cooldown in simulation ticks (at 20 Hz).
    pub attack_cooldown_ticks: u16,
    /// Training duration in simulation ticks (at 20 Hz).
    pub train_ticks: u16,
    /// Minimum Age required to train this unit.
    pub required_age: Age,
    /// Carry capacity if villager.
    pub carry_capacity: u16,
    /// Line of sight in tiles.
    pub line_of_sight: u8,
}

/// Static attributes for a `BuildingKind`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BuildingStats {
    pub cost: ResourceCost,
    pub max_hp: i32,
    /// Square tile footprint (`footprint x footprint`).
    pub footprint: u8,
    /// Population housing added when completed.
    pub pop_provided: u16,
    /// Build time in simulation ticks (at 20 Hz).
    pub build_ticks: u16,
    pub required_age: Age,
    pub line_of_sight: u8,
    /// Which resources may be dropped off here.
    pub dropoff_food: bool,
    pub dropoff_wood: bool,
    pub dropoff_gold: bool,
    pub dropoff_stone: bool,
}

/// Returns original AoE 1-inspired stats for a given `UnitKind`.
#[must_use]
pub const fn unit_stats(kind: UnitKind) -> UnitStats {
    match kind {
        UnitKind::Villager => UnitStats {
            cost: ResourceCost::new(50, 0, 0, 0),
            max_hp: 25,
            attack: 3,
            armor: 0,
            range: Fixed::from_milli(1_200),
            speed_per_tick: Fixed::from_milli(70),
            attack_cooldown_ticks: 30,
            train_ticks: 100, // 5s in fast test-friendly scale (original 20s scaled cleanly)
            required_age: Age::Stone,
            carry_capacity: 10,
            line_of_sight: 4,
        },
        UnitKind::Clubman => UnitStats {
            cost: ResourceCost::new(50, 0, 0, 0),
            max_hp: 40,
            attack: 3,
            armor: 0,
            range: Fixed::from_milli(1_200),
            speed_per_tick: Fixed::from_milli(75),
            attack_cooldown_ticks: 28,
            train_ticks: 120,
            required_age: Age::Stone,
            carry_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Axeman => UnitStats {
            cost: ResourceCost::new(50, 0, 0, 0),
            max_hp: 50,
            attack: 5,
            armor: 0,
            range: Fixed::from_milli(1_200),
            speed_per_tick: Fixed::from_milli(75),
            attack_cooldown_ticks: 28,
            train_ticks: 120,
            required_age: Age::Tool,
            carry_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Bowman => UnitStats {
            cost: ResourceCost::new(40, 20, 0, 0),
            max_hp: 35,
            attack: 3,
            armor: 0,
            range: Fixed::from_milli(5_000),
            speed_per_tick: Fixed::from_milli(75),
            attack_cooldown_ticks: 32,
            train_ticks: 140,
            required_age: Age::Tool,
            carry_capacity: 0,
            line_of_sight: 7,
        },
        UnitKind::Scout => UnitStats {
            cost: ResourceCost::new(100, 0, 0, 0),
            max_hp: 60,
            attack: 3,
            armor: 0,
            range: Fixed::from_milli(1_200),
            speed_per_tick: Fixed::from_milli(120),
            attack_cooldown_ticks: 28,
            train_ticks: 140,
            required_age: Age::Tool,
            carry_capacity: 0,
            line_of_sight: 8,
        },
        UnitKind::Swordsman => UnitStats {
            cost: ResourceCost::new(35, 0, 15, 0),
            max_hp: 60,
            attack: 7,
            armor: 1,
            range: Fixed::from_milli(1_200),
            speed_per_tick: Fixed::from_milli(75),
            attack_cooldown_ticks: 26,
            train_ticks: 150,
            required_age: Age::Bronze,
            carry_capacity: 0,
            line_of_sight: 5,
        },
        UnitKind::Cavalry => UnitStats {
            cost: ResourceCost::new(70, 0, 80, 0),
            max_hp: 150,
            attack: 8,
            armor: 1,
            range: Fixed::from_milli(1_300),
            speed_per_tick: Fixed::from_milli(115),
            attack_cooldown_ticks: 26,
            train_ticks: 180,
            required_age: Age::Bronze,
            carry_capacity: 0,
            line_of_sight: 6,
        },
    }
}

/// Returns original AoE 1-inspired stats for a given `BuildingKind`.
#[must_use]
pub const fn building_stats(kind: BuildingKind) -> BuildingStats {
    match kind {
        BuildingKind::TownCenter => BuildingStats {
            cost: ResourceCost::new(0, 200, 0, 0),
            max_hp: 600,
            footprint: 3,
            pop_provided: 4,
            build_ticks: 240,
            required_age: Age::Stone,
            line_of_sight: 7,
            dropoff_food: true,
            dropoff_wood: true,
            dropoff_gold: true,
            dropoff_stone: true,
        },
        BuildingKind::House => BuildingStats {
            cost: ResourceCost::new(0, 30, 0, 0),
            max_hp: 75,
            footprint: 2,
            pop_provided: 4,
            build_ticks: 80,
            required_age: Age::Stone,
            line_of_sight: 4,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Granary => BuildingStats {
            cost: ResourceCost::new(0, 120, 0, 0),
            max_hp: 350,
            footprint: 3,
            pop_provided: 0,
            build_ticks: 140,
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: true,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::StoragePit => BuildingStats {
            cost: ResourceCost::new(0, 120, 0, 0),
            max_hp: 350,
            footprint: 3,
            pop_provided: 0,
            build_ticks: 140,
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: false,
            dropoff_wood: true,
            dropoff_gold: true,
            dropoff_stone: true,
        },
        BuildingKind::Barracks => BuildingStats {
            cost: ResourceCost::new(0, 125, 0, 0),
            max_hp: 350,
            footprint: 3,
            pop_provided: 0,
            build_ticks: 140,
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::ArcheryRange => BuildingStats {
            cost: ResourceCost::new(0, 150, 0, 0),
            max_hp: 350,
            footprint: 3,
            pop_provided: 0,
            build_ticks: 160,
            required_age: Age::Tool,
            line_of_sight: 5,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Stable => BuildingStats {
            cost: ResourceCost::new(0, 150, 0, 0),
            max_hp: 350,
            footprint: 3,
            pop_provided: 0,
            build_ticks: 160,
            required_age: Age::Tool,
            line_of_sight: 5,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::WatchTower => BuildingStats {
            cost: ResourceCost::new(0, 0, 0, 150),
            max_hp: 200,
            footprint: 2,
            pop_provided: 0,
            build_ticks: 180,
            required_age: Age::Tool,
            line_of_sight: 8,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
    }
}

/// Checks whether a building accepts drop-offs for the given resource kind.
#[must_use]
pub const fn accepts_dropoff(kind: BuildingKind, resource: ResourceKind) -> bool {
    let stats = building_stats(kind);
    match resource {
        ResourceKind::Food => stats.dropoff_food,
        ResourceKind::Wood => stats.dropoff_wood,
        ResourceKind::Gold => stats.dropoff_gold,
        ResourceKind::Stone => stats.dropoff_stone,
    }
}

/// Checks whether a building can train the given unit kind.
#[must_use]
pub const fn can_train(building: BuildingKind, unit: UnitKind) -> bool {
    matches!(
        (building, unit),
        (BuildingKind::TownCenter, UnitKind::Villager)
            | (
                BuildingKind::Barracks,
                UnitKind::Clubman | UnitKind::Axeman | UnitKind::Swordsman
            )
            | (BuildingKind::ArcheryRange, UnitKind::Bowman)
            | (BuildingKind::Stable, UnitKind::Scout | UnitKind::Cavalry)
    )
}

/// Original AoE 1 Age advancement costs.
#[must_use]
pub const fn next_age(current: Age) -> Option<(Age, ResourceCost)> {
    match current {
        Age::Stone => Some((Age::Tool, ResourceCost::new(500, 0, 0, 0))),
        Age::Tool => Some((Age::Bronze, ResourceCost::new(800, 0, 0, 0))),
        Age::Bronze => Some((Age::Iron, ResourceCost::new(1000, 0, 800, 0))),
        Age::Iron => None,
    }
}

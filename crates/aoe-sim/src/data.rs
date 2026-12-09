//! Faithful Age of Empires 1 (1997 / Rise of Rome) unit, building, tech, and counter-bonus tables.

use aoe_protocol::sim_types::{Age, BuildingKind, ResourceKind, TechId, UnitKind};
use serde::{Deserialize, Serialize};

use crate::fixed::Fixed;
use crate::ids::ProjectileKind;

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
    /// Optional splash damage radius in milli-tiles (Catapult = 1_800).
    pub splash_radius: Fixed,
    /// Projectile type when ranged.
    pub projectile: Option<ProjectileKind>,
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
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BuildingStats {
    pub cost: ResourceCost,
    pub max_hp: i32,
    /// Square tile footprint (`footprint x footprint`).
    pub footprint: u8,
    /// Whether units may walk over this structure (true for Farms).
    pub walkable: bool,
    /// Population housing added when completed.
    pub pop_provided: u16,
    /// Build time in simulation ticks (at 20 Hz).
    pub build_ticks: u16,
    pub required_age: Age,
    pub line_of_sight: u8,
    pub dropoff_food: bool,
    pub dropoff_wood: bool,
    pub dropoff_gold: bool,
    pub dropoff_stone: bool,
}

/// Static attributes for a researchable `TechId`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TechStats {
    pub cost: ResourceCost,
    pub required_age: Age,
    pub building: BuildingKind,
}

/// Returns original AoE 1 + Rise of Rome unit stats.
#[must_use]
pub const fn unit_stats(kind: UnitKind) -> UnitStats {
    match kind {
        UnitKind::Villager => UnitStats {
            cost: ResourceCost::new(50, 0, 0, 0),
            max_hp: 25,
            attack: 3,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(74),
            attack_cooldown_ticks: 28,
            train_ticks: 90,
            required_age: Age::Stone,
            carry_capacity: 10,
            line_of_sight: 4,
        },
        UnitKind::Clubman => UnitStats {
            cost: ResourceCost::new(50, 0, 0, 0),
            max_hp: 40,
            attack: 4,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(78),
            attack_cooldown_ticks: 26,
            train_ticks: 100,
            required_age: Age::Stone,
            carry_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Axeman => UnitStats {
            cost: ResourceCost::new(50, 0, 0, 0),
            max_hp: 55,
            attack: 6,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(78),
            attack_cooldown_ticks: 26,
            train_ticks: 110,
            required_age: Age::Tool,
            carry_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Slinger => UnitStats {
            cost: ResourceCost::new(30, 30, 0, 0),
            max_hp: 30,
            attack: 3,
            armor: 1,
            range: Fixed::from_milli(4_500),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Stone),
            speed_per_tick: Fixed::from_milli(78),
            attack_cooldown_ticks: 28,
            train_ticks: 110,
            required_age: Age::Tool,
            carry_capacity: 0,
            line_of_sight: 6,
        },
        UnitKind::Bowman => UnitStats {
            cost: ResourceCost::new(40, 20, 0, 0),
            max_hp: 35,
            attack: 4,
            armor: 0,
            range: Fixed::from_milli(5_500),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(76),
            attack_cooldown_ticks: 30,
            train_ticks: 120,
            required_age: Age::Tool,
            carry_capacity: 0,
            line_of_sight: 7,
        },
        UnitKind::Scout => UnitStats {
            cost: ResourceCost::new(80, 0, 0, 0),
            max_hp: 65,
            attack: 4,
            armor: 0,
            range: Fixed::from_milli(1_250),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(125),
            attack_cooldown_ticks: 26,
            train_ticks: 120,
            required_age: Age::Tool,
            carry_capacity: 0,
            line_of_sight: 9,
        },
        UnitKind::Swordsman => UnitStats {
            cost: ResourceCost::new(35, 0, 15, 0),
            max_hp: 75,
            attack: 8,
            armor: 2,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(78),
            attack_cooldown_ticks: 24,
            train_ticks: 130,
            required_age: Age::Bronze,
            carry_capacity: 0,
            line_of_sight: 5,
        },
        UnitKind::Cavalry => UnitStats {
            cost: ResourceCost::new(70, 0, 80, 0),
            max_hp: 150,
            attack: 9,
            armor: 2,
            range: Fixed::from_milli(1_300),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(118),
            attack_cooldown_ticks: 25,
            train_ticks: 150,
            required_age: Age::Bronze,
            carry_capacity: 0,
            line_of_sight: 6,
        },
        UnitKind::Hoplite => UnitStats {
            cost: ResourceCost::new(35, 0, 30, 0),
            max_hp: 120,
            attack: 12,
            armor: 4,
            range: Fixed::from_milli(1_250),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(64),
            attack_cooldown_ticks: 28,
            train_ticks: 140,
            required_age: Age::Bronze,
            carry_capacity: 0,
            line_of_sight: 5,
        },
        UnitKind::Priest => UnitStats {
            cost: ResourceCost::new(0, 0, 125, 0),
            max_hp: 30,
            attack: 0,
            armor: 0,
            range: Fixed::from_milli(6_500),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(62),
            attack_cooldown_ticks: 22,
            train_ticks: 160,
            required_age: Age::Bronze,
            carry_capacity: 0,
            line_of_sight: 8,
        },
        UnitKind::Catapult => UnitStats {
            cost: ResourceCost::new(0, 180, 80, 0),
            max_hp: 75,
            attack: 45,
            armor: 0,
            range: Fixed::from_milli(9_000),
            splash_radius: Fixed::from_milli(1_800),
            projectile: Some(ProjectileKind::Boulder),
            speed_per_tick: Fixed::from_milli(44),
            attack_cooldown_ticks: 70,
            train_ticks: 200,
            required_age: Age::Bronze,
            carry_capacity: 0,
            line_of_sight: 10,
        },
        UnitKind::Ballista => UnitStats {
            cost: ResourceCost::new(0, 150, 80, 0),
            max_hp: 60,
            attack: 26,
            armor: 0,
            range: Fixed::from_milli(8_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Bolt),
            speed_per_tick: Fixed::from_milli(48),
            attack_cooldown_ticks: 44,
            train_ticks: 180,
            required_age: Age::Bronze,
            carry_capacity: 0,
            line_of_sight: 9,
        },
    }
}

/// Counter-system bonus damage against specific enemy unit types (classic AoE 1 rock-paper-scissors).
#[must_use]
pub const fn bonus_damage_vs_unit(attacker: UnitKind, defender: UnitKind) -> i32 {
    match (attacker, defender) {
        (UnitKind::Hoplite, UnitKind::Scout | UnitKind::Cavalry) => 10,
        (UnitKind::Slinger, UnitKind::Bowman | UnitKind::Slinger) => 4,
        (
            UnitKind::Cavalry | UnitKind::Scout,
            UnitKind::Bowman | UnitKind::Catapult | UnitKind::Ballista | UnitKind::Priest,
        ) => 5,
        (UnitKind::Ballista, UnitKind::Hoplite | UnitKind::Swordsman | UnitKind::Axeman) => 8,
        _ => 0,
    }
}

/// Bonus damage against buildings (Siege melts walls & towers!).
#[must_use]
pub const fn bonus_damage_vs_building(attacker: UnitKind) -> i32 {
    match attacker {
        UnitKind::Catapult => 40,
        UnitKind::Ballista => 14,
        _ => 0,
    }
}

/// Returns original AoE 1 + Rise of Rome building stats.
#[must_use]
pub const fn building_stats(kind: BuildingKind) -> BuildingStats {
    match kind {
        BuildingKind::TownCenter => BuildingStats {
            cost: ResourceCost::new(0, 200, 0, 0),
            max_hp: 600,
            footprint: 3,
            walkable: false,
            pop_provided: 4,
            build_ticks: 220,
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
            walkable: false,
            pop_provided: 4,
            build_ticks: 70,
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
            walkable: false,
            pop_provided: 0,
            build_ticks: 120,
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
            walkable: false,
            pop_provided: 0,
            build_ticks: 120,
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: true,
            dropoff_wood: true,
            dropoff_gold: true,
            dropoff_stone: true,
        },
        BuildingKind::Barracks => BuildingStats {
            cost: ResourceCost::new(0, 125, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            pop_provided: 0,
            build_ticks: 120,
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::ArcheryRange | BuildingKind::Stable | BuildingKind::Market => BuildingStats {
            cost: ResourceCost::new(0, 150, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            pop_provided: 0,
            build_ticks: 140,
            required_age: Age::Tool,
            line_of_sight: 5,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Farm => BuildingStats {
            cost: ResourceCost::new(0, 75, 0, 0),
            max_hp: 50,
            footprint: 2,
            walkable: true,
            pop_provided: 0,
            build_ticks: 55,
            required_age: Age::Stone,
            line_of_sight: 3,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::StoneWall => BuildingStats {
            cost: ResourceCost::new(0, 0, 0, 5),
            max_hp: 220,
            footprint: 1,
            walkable: false,
            pop_provided: 0,
            build_ticks: 35,
            required_age: Age::Tool,
            line_of_sight: 3,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::WatchTower => BuildingStats {
            cost: ResourceCost::new(0, 0, 0, 150),
            max_hp: 200,
            footprint: 2,
            walkable: false,
            pop_provided: 0,
            build_ticks: 150,
            required_age: Age::Tool,
            line_of_sight: 8,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Temple | BuildingKind::Academy | BuildingKind::SiegeWorkshop => {
            BuildingStats {
                cost: ResourceCost::new(0, 200, 0, 0),
                max_hp: 380,
                footprint: 3,
                walkable: false,
                pop_provided: 0,
                build_ticks: 160,
                required_age: Age::Bronze,
                line_of_sight: 5,
                dropoff_food: false,
                dropoff_wood: false,
                dropoff_gold: false,
                dropoff_stone: false,
            }
        }
        BuildingKind::GovernmentCenter => BuildingStats {
            cost: ResourceCost::new(0, 175, 0, 0),
            max_hp: 400,
            footprint: 3,
            walkable: false,
            pop_provided: 0,
            build_ticks: 160,
            required_age: Age::Bronze,
            line_of_sight: 6,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Wonder => BuildingStats {
            cost: ResourceCost::new(0, 1000, 1000, 1000),
            max_hp: 1500,
            footprint: 4,
            walkable: false,
            pop_provided: 0,
            build_ticks: 400,
            required_age: Age::Iron,
            line_of_sight: 9,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
    }
}

/// Returns cost, required age, and host building for each `TechId`.
#[must_use]
pub const fn tech_stats(tech: TechId) -> TechStats {
    match tech {
        TechId::HuntingDogs => TechStats {
            cost: ResourceCost::new(75, 0, 0, 0),
            required_age: Age::Stone,
            building: BuildingKind::StoragePit,
        },
        TechId::Toolworking => TechStats {
            cost: ResourceCost::new(120, 0, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::StoragePit,
        },
        TechId::LeatherArmor => TechStats {
            cost: ResourceCost::new(100, 0, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::StoragePit,
        },
        TechId::BronzeShield => TechStats {
            cost: ResourceCost::new(150, 0, 80, 0),
            required_age: Age::Bronze,
            building: BuildingKind::StoragePit,
        },
        TechId::Woodworking => TechStats {
            cost: ResourceCost::new(120, 75, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::Market,
        },
        TechId::Domestication => TechStats {
            cost: ResourceCost::new(200, 50, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::Market,
        },
        TechId::GoldMining | TechId::StoneMining => TechStats {
            cost: ResourceCost::new(120, 100, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::Market,
        },
        TechId::GuardTower => TechStats {
            cost: ResourceCost::new(200, 0, 0, 100),
            required_age: Age::Bronze,
            building: BuildingKind::Granary,
        },
        TechId::MediumWall => TechStats {
            cost: ResourceCost::new(180, 0, 0, 100),
            required_age: Age::Bronze,
            building: BuildingKind::Granary,
        },
        TechId::Architecture => TechStats {
            cost: ResourceCost::new(150, 175, 0, 0),
            required_age: Age::Bronze,
            building: BuildingKind::GovernmentCenter,
        },
        TechId::Medicine => TechStats {
            cost: ResourceCost::new(0, 0, 150, 0),
            required_age: Age::Bronze,
            building: BuildingKind::Temple,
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
                UnitKind::Clubman | UnitKind::Axeman | UnitKind::Slinger | UnitKind::Swordsman
            )
            | (BuildingKind::ArcheryRange, UnitKind::Bowman)
            | (BuildingKind::Stable, UnitKind::Scout | UnitKind::Cavalry)
            | (BuildingKind::Academy, UnitKind::Hoplite)
            | (BuildingKind::Temple, UnitKind::Priest)
            | (
                BuildingKind::SiegeWorkshop,
                UnitKind::Catapult | UnitKind::Ballista
            )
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

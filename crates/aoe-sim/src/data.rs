//! Faithful Age of Empires 1 (1997 / Rise of Rome) unit, building, tech,
//! counter-bonus, and all 16 Civilization bonus tables.

use aoe_protocol::lobby::CivilizationId;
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

    #[must_use]
    pub const fn scaled_pct(self, pct: u32) -> Self {
        Self {
            food: (self.food * pct) / 100,
            wood: (self.wood * pct) / 100,
            gold: (self.gold * pct) / 100,
            stone: (self.stone * pct) / 100,
        }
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
    /// Optional splash damage radius in milli-tiles (Catapult = 1_800, WarElephant = 1_100).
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
    /// Optional prerequisite technology (e.g. `Wheel` for Chariots).
    pub required_tech: Option<TechId>,
    /// Carry capacity if villager or fishing boat.
    pub carry_capacity: u16,
    /// Transport capacity if TransportShip.
    pub transport_capacity: u8,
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
    /// True for coastal buildings (`Dock`).
    pub coastal: bool,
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

/// Returns original AoE 1 + Rise of Rome unit stats (all 22 land & naval units).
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
            speed_per_tick: Fixed::from_milli(55), // EMPIRES.DAT: 1.10 tiles/s
            attack_cooldown_ticks: 28,
            train_ticks: 90,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 10,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(60), // EMPIRES.DAT Soldier-Inf1: 1.20 tiles/s
            attack_cooldown_ticks: 26,
            train_ticks: 100,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(60), // EMPIRES.DAT Soldier-Inf2: 1.20 tiles/s
            attack_cooldown_ticks: 26,
            train_ticks: 110,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(60), // RoR Slinger: 1.20 tiles/s
            attack_cooldown_ticks: 28,
            train_ticks: 110,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(60), // EMPIRES.DAT Soldier-Archer1: 1.20 tiles/s
            attack_cooldown_ticks: 30,
            train_ticks: 120,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 7,
        },
        UnitKind::CompositeBowman => UnitStats {
            cost: ResourceCost::new(40, 20, 15, 0),
            max_hp: 48,
            attack: 6,
            armor: 1,
            range: Fixed::from_milli(7_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(60), // EMPIRES.DAT Soldier-Archer3: 1.20 tiles/s
            attack_cooldown_ticks: 27,
            train_ticks: 130,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 8,
        },
        UnitKind::Scout => UnitStats {
            cost: ResourceCost::new(80, 0, 0, 0),
            max_hp: 65,
            attack: 4,
            armor: 0,
            range: Fixed::from_milli(1_250),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Soldier-Scout: 2.00 tiles/s
            attack_cooldown_ticks: 26,
            train_ticks: 120,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(60), // EMPIRES.DAT Soldier-Inf3..6: 1.20 tiles/s
            attack_cooldown_ticks: 24,
            train_ticks: 130,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Soldier-Cavalry1..3: 2.00 tiles/s
            attack_cooldown_ticks: 25,
            train_ticks: 150,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 6,
        },
        UnitKind::Chariot => UnitStats {
            cost: ResourceCost::new(40, 60, 0, 0),
            max_hp: 105,
            attack: 8,
            armor: 1,
            range: Fixed::from_milli(1_350),
            splash_radius: Fixed::from_milli(900),
            projectile: None,
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Soldier-Chariot1: 2.00 tiles/s
            attack_cooldown_ticks: 25,
            train_ticks: 145,
            required_age: Age::Bronze,
            required_tech: Some(TechId::Wheel),
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 7,
        },
        UnitKind::ChariotArcher => UnitStats {
            cost: ResourceCost::new(40, 70, 0, 0),
            max_hp: 75,
            attack: 5,
            armor: 0,
            range: Fixed::from_milli(6_800),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Soldier-Chariot2: 2.00 tiles/s
            attack_cooldown_ticks: 27,
            train_ticks: 145,
            required_age: Age::Bronze,
            required_tech: Some(TechId::Wheel),
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 8,
        },
        UnitKind::HorseArcher => UnitStats {
            cost: ResourceCost::new(50, 0, 70, 0),
            max_hp: 70,
            attack: 7,
            armor: 1,
            range: Fixed::from_milli(6_500),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(110), // EMPIRES.DAT Soldier-Cavalry3_Arch: 2.20 tiles/s
            attack_cooldown_ticks: 26,
            train_ticks: 150,
            required_age: Age::Iron,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 8,
        },
        UnitKind::WarElephant => UnitStats {
            cost: ResourceCost::new(170, 0, 40, 0),
            max_hp: 600,
            attack: 16,
            armor: 3,
            range: Fixed::from_milli(1_450),
            splash_radius: Fixed::from_milli(1_250),
            projectile: None,
            speed_per_tick: Fixed::from_milli(45), // EMPIRES.DAT Soldier-Elephant: 0.90 tiles/s
            attack_cooldown_ticks: 30,
            train_ticks: 195,
            required_age: Age::Iron,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(45), // EMPIRES.DAT Soldier-Phal1..3: 0.90 tiles/s
            attack_cooldown_ticks: 28,
            train_ticks: 140,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(40), // EMPIRES.DAT Priest: 0.80 tiles/s
            attack_cooldown_ticks: 22,
            train_ticks: 160,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(40), // EMPIRES.DAT Soldier-Catapult1..3: 0.80 tiles/s
            attack_cooldown_ticks: 70,
            train_ticks: 200,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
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
            speed_per_tick: Fixed::from_milli(40), // EMPIRES.DAT Soldier-Balista1..2: 0.80 tiles/s
            attack_cooldown_ticks: 44,
            train_ticks: 180,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 9,
        },
        UnitKind::FishingBoat => UnitStats {
            cost: ResourceCost::new(0, 50, 0, 0),
            max_hp: 45,
            attack: 0,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(70), // EMPIRES.DAT Boat-Fishing1: 1.40 tiles/s
            attack_cooldown_ticks: 30,
            train_ticks: 110,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 15,
            transport_capacity: 0,
            line_of_sight: 6,
        },
        UnitKind::TradeBoat => UnitStats {
            cost: ResourceCost::new(0, 100, 0, 0),
            max_hp: 100,
            attack: 0,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Boat-Trade1: 2.00 tiles/s
            attack_cooldown_ticks: 30,
            train_ticks: 130,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 25,
            transport_capacity: 0,
            line_of_sight: 6,
        },
        UnitKind::WarGalley => UnitStats {
            cost: ResourceCost::new(0, 135, 0, 0),
            max_hp: 140,
            attack: 8,
            armor: 1,
            range: Fixed::from_milli(6_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(88), // EMPIRES.DAT Boat-War2: 1.75 tiles/s
            attack_cooldown_ticks: 30,
            train_ticks: 150,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 8,
        },
        UnitKind::Trireme => UnitStats {
            cost: ResourceCost::new(0, 135, 50, 0),
            max_hp: 220,
            attack: 14,
            armor: 3,
            range: Fixed::from_milli(7_200),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Bolt),
            speed_per_tick: Fixed::from_milli(88), // EMPIRES.DAT Boat-War3: 1.75 tiles/s
            attack_cooldown_ticks: 26,
            train_ticks: 170,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 9,
        },
        UnitKind::TransportShip => UnitStats {
            cost: ResourceCost::new(0, 150, 0, 0),
            max_hp: 150,
            attack: 0,
            armor: 1,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(70), // EMPIRES.DAT Boat-Transport1: 1.40 tiles/s
            attack_cooldown_ticks: 30,
            train_ticks: 150,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 5,
            line_of_sight: 7,
        },
        UnitKind::BigDaddy => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 500,
            attack: 300,
            armor: 20,
            range: Fixed::from_milli(12_000),
            splash_radius: Fixed::from_milli(3_200),
            projectile: Some(ProjectileKind::Rocket),
            speed_per_tick: Fixed::from_milli(400), // EMPIRES.DAT Winsett's_Z: 8.00 tiles/s
            attack_cooldown_ticks: 18,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 16,
        },
        UnitKind::PhotonMan => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 100,
            attack: 120,
            armor: 6,
            range: Fixed::from_milli(12_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Laser),
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Soldier_Laser: 2.00 tiles/s
            attack_cooldown_ticks: 8,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 15,
        },
        UnitKind::NukeTrooper => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 100,
            attack: 300,
            armor: 6,
            range: Fixed::from_milli(13_000),
            splash_radius: Fixed::from_milli(4_000),
            projectile: Some(ProjectileKind::Nuke),
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Soldier_Nuker: 2.00 tiles/s
            attack_cooldown_ticks: 26,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 15,
        },
        UnitKind::BigMomma => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 600,
            attack: 350,
            armor: 12,
            range: Fixed::from_milli(11_000),
            splash_radius: Fixed::from_milli(3_000),
            projectile: Some(ProjectileKind::Boulder),
            speed_per_tick: Fixed::from_milli(200), // RoR Big Momma: 4.00 tiles/s
            attack_cooldown_ticks: 14,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 14,
        },
        UnitKind::Stormbilly => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 250,
            attack: 60,
            armor: 8,
            range: Fixed::from_milli(12_000),
            splash_radius: Fixed::from_milli(1_500),
            projectile: Some(ProjectileKind::Laser),
            speed_per_tick: Fixed::from_milli(100), // RoR Stormbilly: 2.00 tiles/s
            attack_cooldown_ticks: 10,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 14,
        },
        UnitKind::Pow => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 120,
            attack: 45,
            armor: 4,
            range: Fixed::from_milli(8_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(175), // RoR POW: 3.50 tiles/s
            attack_cooldown_ticks: 8,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 12,
        },
        UnitKind::SaintFrancis => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 150,
            attack: 120,
            armor: 6,
            range: Fixed::from_milli(10_000),
            splash_radius: Fixed::from_milli(2_000),
            projectile: Some(ProjectileKind::Laser),
            speed_per_tick: Fixed::from_milli(100), // RoR Saint Francis: 2.00 tiles/s
            attack_cooldown_ticks: 16,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 14,
        },
        UnitKind::DragonBird => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 999,
            attack: 120,
            armor: 20,
            range: Fixed::from_milli(9_000),
            splash_radius: Fixed::from_milli(2_500),
            projectile: Some(ProjectileKind::Nuke),
            speed_per_tick: Fixed::from_milli(200), // RoR Dragon Bird: 4.00 tiles/s
            attack_cooldown_ticks: 14,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 16,
        },
        UnitKind::LaserBear => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 300,
            attack: 80,
            armor: 8,
            range: Fixed::from_milli(1_500),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(125), // RoR Animal King: 2.50 tiles/s
            attack_cooldown_ticks: 12,
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 12,
        },
    }
}

/// Applies civilization-specific cost discounts for units (faithful AoE 1 bonuses).
#[must_use]
pub const fn civ_unit_cost(civ: CivilizationId, kind: UnitKind) -> ResourceCost {
    let base = unit_stats(kind).cost;
    match (civ, kind) {
        (CivilizationId::Shang, UnitKind::Villager)
        | (CivilizationId::Choson, UnitKind::Priest) => base.scaled_pct(70),
        (CivilizationId::Phoenician, UnitKind::WarElephant) => base.scaled_pct(75),
        (CivilizationId::Yamato, UnitKind::Scout | UnitKind::Cavalry | UnitKind::HorseArcher) => {
            base.scaled_pct(75)
        }
        (CivilizationId::Macedonian, UnitKind::Catapult | UnitKind::Ballista) => {
            base.scaled_pct(50)
        }
        (CivilizationId::Minoan, u) if u.is_naval() => base.scaled_pct(70),
        _ => base,
    }
}

/// Applies civilization-specific cost discounts for buildings (Roman -15% building cost).
#[must_use]
pub const fn civ_building_cost(civ: CivilizationId, kind: BuildingKind) -> ResourceCost {
    let base = building_stats(kind).cost;
    if matches!(civ, CivilizationId::Roman) && !matches!(kind, BuildingKind::Wonder) {
        base.scaled_pct(85)
    } else {
        base
    }
}

/// Applies civilization-specific max HP bonuses to units.
#[must_use]
pub const fn civ_unit_max_hp(civ: CivilizationId, kind: UnitKind, base_hp: i32) -> i32 {
    match (civ, kind) {
        (CivilizationId::Sumerian, UnitKind::Villager) => base_hp + 15,
        (CivilizationId::Egyptian, UnitKind::Chariot | UnitKind::ChariotArcher) => {
            (base_hp * 133) / 100
        }
        (CivilizationId::Choson, UnitKind::Swordsman) => base_hp + 60,
        (CivilizationId::Hittite, UnitKind::Catapult | UnitKind::Ballista) => (base_hp * 150) / 100,
        (CivilizationId::Carthaginian, UnitKind::WarElephant | UnitKind::Hoplite) => {
            (base_hp * 125) / 100
        }
        _ => base_hp,
    }
}

/// Applies civilization-specific movement speed bonuses to units.
#[must_use]
pub const fn civ_unit_speed(civ: CivilizationId, kind: UnitKind, base_speed: Fixed) -> Fixed {
    let pct: i64 = match (civ, kind) {
        (CivilizationId::Greek, UnitKind::Hoplite | UnitKind::WarGalley | UnitKind::Trireme)
        | (CivilizationId::Yamato | CivilizationId::Assyrian, UnitKind::Villager)
        | (CivilizationId::Carthaginian, UnitKind::TransportShip) => 130,
        (CivilizationId::Persian, UnitKind::WarElephant) => 150,
        _ => 100,
    };
    Fixed::from_milli((base_speed.raw() * pct) / 100)
}

/// Applies civilization-specific attack cooldown bonuses (lower = faster fire/swing rate).
#[must_use]
pub const fn civ_attack_cooldown(civ: CivilizationId, kind: UnitKind, base_cd: u16) -> u16 {
    match (civ, kind) {
        (
            CivilizationId::Assyrian,
            UnitKind::Bowman
            | UnitKind::CompositeBowman
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher,
        )
        | (CivilizationId::Roman, UnitKind::Swordsman) => ((base_cd as u32 * 75) / 100) as u16,
        (CivilizationId::Sumerian, UnitKind::Catapult) => ((base_cd as u32 * 67) / 100) as u16,
        _ => base_cd,
    }
}

/// Counter-system bonus damage against specific enemy unit types (classic AoE 1 rock-paper-scissors).
#[must_use]
pub const fn bonus_damage_vs_unit(attacker: UnitKind, defender: UnitKind) -> i32 {
    match (attacker, defender) {
        (
            UnitKind::Hoplite,
            UnitKind::Scout
            | UnitKind::Cavalry
            | UnitKind::Chariot
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher
            | UnitKind::WarElephant,
        ) => 10,
        (
            UnitKind::Slinger,
            UnitKind::Bowman
            | UnitKind::CompositeBowman
            | UnitKind::Slinger
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher,
        ) => 4,
        (
            UnitKind::Cavalry | UnitKind::Scout | UnitKind::Chariot,
            UnitKind::Bowman
            | UnitKind::CompositeBowman
            | UnitKind::Catapult
            | UnitKind::Ballista
            | UnitKind::Priest,
        ) => 5,
        (UnitKind::Ballista, UnitKind::Hoplite | UnitKind::Swordsman | UnitKind::Axeman) => 8,
        (
            UnitKind::Trireme,
            UnitKind::WarGalley | UnitKind::FishingBoat | UnitKind::TransportShip,
        ) => 6,
        _ => 0,
    }
}

/// Bonus damage against buildings (Siege & War Elephants melt walls & towers!).
#[must_use]
pub const fn bonus_damage_vs_building(attacker: UnitKind) -> i32 {
    match attacker {
        UnitKind::Catapult => 40,
        UnitKind::Ballista => 14,
        UnitKind::WarElephant => 25,
        UnitKind::Trireme => 12,
        _ => 0,
    }
}

/// Returns original AoE 1 + Rise of Rome building stats (all 17 buildings including Dock).
#[must_use]
pub const fn building_stats(kind: BuildingKind) -> BuildingStats {
    match kind {
        BuildingKind::TownCenter => BuildingStats {
            cost: ResourceCost::new(0, 200, 0, 0),
            max_hp: 600,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 4,
            build_ticks: 1200, // 60s solo (authentic AoE 1)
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
            coastal: false,
            pop_provided: 4,
            build_ticks: 400, // 20s solo (authentic AoE 1)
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
            coastal: false,
            pop_provided: 0,
            build_ticks: 600, // 30s solo (authentic AoE 1)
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
            coastal: false,
            pop_provided: 0,
            build_ticks: 600, // 30s solo (authentic AoE 1)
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
            coastal: false,
            pop_provided: 0,
            build_ticks: 600, // 30s solo (authentic AoE 1)
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Dock => BuildingStats {
            cost: ResourceCost::new(0, 100, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: true,
            pop_provided: 0,
            build_ticks: 1000, // 50s solo (authentic AoE 1)
            required_age: Age::Stone,
            line_of_sight: 7,
            dropoff_food: true,
            dropoff_wood: false,
            dropoff_gold: true,
            dropoff_stone: false,
        },
        BuildingKind::ArcheryRange | BuildingKind::Stable | BuildingKind::Market => BuildingStats {
            cost: ResourceCost::new(0, 150, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 800, // 40s solo (authentic AoE 1)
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
            coastal: false,
            pop_provided: 0,
            build_ticks: 300, // 15s solo (authentic AoE 1)
            required_age: Age::Tool,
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
            coastal: false,
            pop_provided: 0,
            build_ticks: 140, // 7s solo (authentic AoE 1)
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
            coastal: false,
            pop_provided: 0,
            build_ticks: 1200, // 60s solo (authentic AoE 1)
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
                coastal: false,
                pop_provided: 0,
                build_ticks: 800, // 40s solo (authentic AoE 1)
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
            coastal: false,
            pop_provided: 0,
            build_ticks: 800, // 40s solo (authentic AoE 1)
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
            coastal: false,
            pop_provided: 0,
            build_ticks: 15_000, // 750s solo / ~200s with 8 builders (authentic AoE 1 monumental Wonder!)
            required_age: Age::Iron,
            line_of_sight: 9,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
    }
}

/// Returns cost, required age, and host building for all 27 technologies.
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
        TechId::Metalworking => TechStats {
            cost: ResourceCost::new(200, 0, 120, 0),
            required_age: Age::Bronze,
            building: BuildingKind::StoragePit,
        },
        TechId::Metallurgy => TechStats {
            cost: ResourceCost::new(300, 0, 180, 0),
            required_age: Age::Iron,
            building: BuildingKind::StoragePit,
        },
        TechId::LeatherArmor => TechStats {
            cost: ResourceCost::new(100, 0, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::StoragePit,
        },
        TechId::ScaleArmor | TechId::BronzeShield => TechStats {
            cost: ResourceCost::new(150, 0, 80, 0),
            required_age: Age::Bronze,
            building: BuildingKind::StoragePit,
        },
        TechId::ChainMail => TechStats {
            cost: ResourceCost::new(220, 0, 140, 0),
            required_age: Age::Iron,
            building: BuildingKind::StoragePit,
        },
        TechId::IronShield => TechStats {
            cost: ResourceCost::new(220, 0, 160, 0),
            required_age: Age::Iron,
            building: BuildingKind::StoragePit,
        },
        TechId::Woodworking => TechStats {
            cost: ResourceCost::new(120, 75, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::Market,
        },
        TechId::Artisanship => TechStats {
            cost: ResourceCost::new(170, 150, 0, 0),
            required_age: Age::Bronze,
            building: BuildingKind::Market,
        },
        TechId::Domestication => TechStats {
            cost: ResourceCost::new(200, 50, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::Market,
        },
        TechId::Plow => TechStats {
            cost: ResourceCost::new(250, 75, 0, 0),
            required_age: Age::Bronze,
            building: BuildingKind::Market,
        },
        TechId::GoldMining | TechId::StoneMining => TechStats {
            cost: ResourceCost::new(120, 100, 0, 0),
            required_age: Age::Tool,
            building: BuildingKind::Market,
        },
        TechId::Wheel => TechStats {
            cost: ResourceCost::new(175, 75, 0, 0),
            required_age: Age::Bronze,
            building: BuildingKind::Market,
        },
        TechId::Coinage => TechStats {
            cost: ResourceCost::new(100, 0, 100, 0),
            required_age: Age::Bronze,
            building: BuildingKind::Market,
        },
        TechId::GuardTower => TechStats {
            cost: ResourceCost::new(200, 0, 0, 100),
            required_age: Age::Bronze,
            building: BuildingKind::Granary,
        },
        TechId::BallistaTower => TechStats {
            cost: ResourceCost::new(300, 0, 0, 200),
            required_age: Age::Iron,
            building: BuildingKind::Granary,
        },
        TechId::MediumWall => TechStats {
            cost: ResourceCost::new(180, 0, 0, 100),
            required_age: Age::Bronze,
            building: BuildingKind::Granary,
        },
        TechId::FortifiedWall => TechStats {
            cost: ResourceCost::new(300, 0, 0, 175),
            required_age: Age::Iron,
            building: BuildingKind::Granary,
        },
        TechId::Architecture => TechStats {
            cost: ResourceCost::new(150, 175, 0, 0),
            required_age: Age::Bronze,
            building: BuildingKind::GovernmentCenter,
        },
        TechId::Writing => TechStats {
            cost: ResourceCost::new(200, 0, 0, 0),
            required_age: Age::Bronze,
            building: BuildingKind::GovernmentCenter,
        },
        TechId::Engineering => TechStats {
            cost: ResourceCost::new(200, 120, 0, 0),
            required_age: Age::Iron,
            building: BuildingKind::GovernmentCenter,
        },
        TechId::Medicine => TechStats {
            cost: ResourceCost::new(0, 0, 150, 0),
            required_age: Age::Bronze,
            building: BuildingKind::Temple,
        },
        TechId::Mysticism => TechStats {
            cost: ResourceCost::new(0, 0, 120, 0),
            required_age: Age::Bronze,
            building: BuildingKind::Temple,
        },
        TechId::Monotheism => TechStats {
            cost: ResourceCost::new(0, 0, 350, 0),
            required_age: Age::Iron,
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
            | (
                BuildingKind::ArcheryRange,
                UnitKind::Bowman
                    | UnitKind::CompositeBowman
                    | UnitKind::ChariotArcher
                    | UnitKind::HorseArcher
            )
            | (
                BuildingKind::Stable,
                UnitKind::Scout | UnitKind::Cavalry | UnitKind::Chariot | UnitKind::WarElephant
            )
            | (BuildingKind::Academy, UnitKind::Hoplite)
            | (BuildingKind::Temple, UnitKind::Priest)
            | (
                BuildingKind::SiegeWorkshop,
                UnitKind::Catapult | UnitKind::Ballista
            )
            | (
                BuildingKind::Dock,
                UnitKind::FishingBoat
                    | UnitKind::TradeBoat
                    | UnitKind::WarGalley
                    | UnitKind::Trireme
                    | UnitKind::TransportShip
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

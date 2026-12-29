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
    pub name: &'static str,
    pub seconds: u16,
    pub icon: Option<u8>,
    pub requires: &'static [TechId],
    pub cost: ResourceCost,
    pub required_age: Age,
    pub building: BuildingKind,
}

/// Authentic `EMPIRES.DAT` (VER 3.7) ranged attack wind-up delay (`frame_delay * frame_ms`)
/// quantized to 20 Hz simulation ticks (50 ms/tick).
/// Projectiles launch and firing SFX play at the exact release frame of the attack sprite
/// rather than frame 0, while total reload period (`attack_cooldown_ticks`) remains unchanged.
#[must_use]
pub const fn unit_attack_frame_delay_ticks(kind: UnitKind) -> u16 {
    match kind {
        // EMPIRES.DAT IDs 4/5/6 (a_archr1/2, a_lngbow): frame_delay=5 * 70ms = 350ms
        UnitKind::Bowman | UnitKind::CompositeBowman => 7,
        // EMPIRES.DAT ID 41 (a_2char): frame_delay=6 * 80ms = 480ms
        UnitKind::ChariotArcher => 10,
        // EMPIRES.DAT IDs 39/281 (a_cav_a): frame_delay=7 * 90ms = 630ms
        UnitKind::HorseArcher => 13,
        // EMPIRES.DAT ID 25 (a_elarch): frame_delay=5 * 80ms = 400ms
        UnitKind::ElephantArcher => 8,
        // EMPIRES.DAT Catapult (2*100ms=200ms), Ballista (6*30ms=180ms), CatapultTrireme (1*200ms)
        UnitKind::Catapult | UnitKind::Ballista | UnitKind::CatapultTrireme => 4,
        // EMPIRES.DAT WarGalley (1*100ms), BigDaddy (1*100ms)
        UnitKind::WarGalley | UnitKind::BigDaddy => 2,
        // EMPIRES.DAT Trireme (1*150ms)
        UnitKind::Trireme => 3,
        _ => 0,
    }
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
            speed_per_tick: Fixed::from_milli(55),
            attack_cooldown_ticks: 30,
            train_ticks: 20 * 20,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 10,
            transport_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Clubman => UnitStats {
            cost: ResourceCost::new(50, 0, 0, 0),
            max_hp: 40,
            attack: 3,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(60),
            attack_cooldown_ticks: 30,
            train_ticks: 26 * 20,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Axeman => UnitStats {
            cost: ResourceCost::new(50, 0, 0, 0),
            max_hp: 50,
            attack: 5,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(60),
            attack_cooldown_ticks: 30,
            train_ticks: 26 * 20,
            required_age: Age::Tool,
            required_tech: Some(TechId::Axe),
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
            attack: 3,
            armor: 0,
            range: Fixed::from_milli(5_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(60),
            attack_cooldown_ticks: 28,
            train_ticks: 30 * 20,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 7,
        },
        UnitKind::CompositeBowman => UnitStats {
            cost: ResourceCost::new(40, 0, 20, 0),
            max_hp: 45,
            attack: 5,
            armor: 0,
            range: Fixed::from_milli(7_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(60),
            attack_cooldown_ticks: 28,
            train_ticks: 30 * 20,
            required_age: Age::Bronze,
            required_tech: Some(TechId::CompositeBow),
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 9,
        },
        UnitKind::Scout => UnitStats {
            cost: ResourceCost::new(100, 0, 0, 0),
            max_hp: 60,
            attack: 3,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(100),
            attack_cooldown_ticks: 30,
            train_ticks: 30 * 20,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 8,
        },
        UnitKind::Swordsman => UnitStats {
            cost: ResourceCost::new(35, 0, 15, 0),
            max_hp: 60,
            attack: 7,
            armor: 1,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(60),
            attack_cooldown_ticks: 30,
            train_ticks: 26 * 20,
            required_age: Age::Bronze,
            required_tech: Some(TechId::ShortSword),
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Cavalry => UnitStats {
            cost: ResourceCost::new(70, 0, 80, 0),
            max_hp: 150,
            attack: 8,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(100),
            attack_cooldown_ticks: 30,
            train_ticks: 40 * 20,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Chariot => UnitStats {
            cost: ResourceCost::new(40, 60, 0, 0),
            max_hp: 100,
            attack: 7,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(100),
            attack_cooldown_ticks: 30,
            train_ticks: 40 * 20,
            required_age: Age::Bronze,
            required_tech: Some(TechId::Wheel),
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::ChariotArcher => UnitStats {
            cost: ResourceCost::new(40, 70, 0, 0),
            max_hp: 70,
            attack: 4,
            armor: 0,
            range: Fixed::from_milli(7_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(100),
            attack_cooldown_ticks: 30,
            train_ticks: 40 * 20,
            required_age: Age::Bronze,
            required_tech: Some(TechId::Wheel),
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 9,
        },
        UnitKind::HorseArcher => UnitStats {
            cost: ResourceCost::new(50, 0, 70, 0),
            max_hp: 60,
            attack: 7,
            armor: 0,
            range: Fixed::from_milli(7_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(110),
            attack_cooldown_ticks: 30,
            train_ticks: 40 * 20,
            required_age: Age::Iron,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 9,
        },
        UnitKind::WarElephant => UnitStats {
            cost: ResourceCost::new(170, 0, 40, 0),
            max_hp: 600,
            attack: 15,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::from_milli(2_000),
            projectile: None,
            speed_per_tick: Fixed::from_milli(45),
            attack_cooldown_ticks: 30,
            train_ticks: 50 * 20,
            required_age: Age::Iron,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 5,
        },
        UnitKind::Hoplite => UnitStats {
            cost: ResourceCost::new(60, 0, 40, 0),
            max_hp: 120,
            attack: 17,
            armor: 5,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(45),
            attack_cooldown_ticks: 30,
            train_ticks: 36 * 20,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::Priest => UnitStats {
            cost: ResourceCost::new(0, 0, 125, 0),
            max_hp: 25,
            attack: 0,
            armor: 0,
            range: Fixed::from_milli(10_000),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(40),
            attack_cooldown_ticks: 30,
            train_ticks: 50 * 20,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 12,
        },
        UnitKind::Catapult => UnitStats {
            cost: ResourceCost::new(0, 180, 80, 0),
            max_hp: 75,
            attack: 50,
            armor: 0,
            range: Fixed::from_milli(10_000),
            splash_radius: Fixed::from_milli(500),
            projectile: Some(ProjectileKind::Boulder),
            speed_per_tick: Fixed::from_milli(40),
            attack_cooldown_ticks: 100,
            train_ticks: 60 * 20,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 13,
        },
        UnitKind::Ballista => UnitStats {
            cost: ResourceCost::new(0, 100, 80, 0),
            max_hp: 55,
            attack: 40,
            armor: 0,
            range: Fixed::from_milli(9_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Bolt),
            speed_per_tick: Fixed::from_milli(40),
            attack_cooldown_ticks: 60,
            train_ticks: 50 * 20,
            required_age: Age::Iron,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 11,
        },
        UnitKind::FishingBoat => UnitStats {
            cost: ResourceCost::new(0, 50, 0, 0),
            max_hp: 45,
            attack: 0,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(70),
            attack_cooldown_ticks: 0,
            train_ticks: 40 * 20,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 15,
            transport_capacity: 0,
            line_of_sight: 6,
        },
        UnitKind::TradeBoat => UnitStats {
            cost: ResourceCost::new(0, 100, 0, 0),
            max_hp: 200,
            attack: 0,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(100),
            attack_cooldown_ticks: 0,
            train_ticks: 50 * 20,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 25,
            transport_capacity: 0,
            line_of_sight: 4,
        },
        UnitKind::WarGalley => UnitStats {
            cost: ResourceCost::new(0, 135, 0, 0),
            max_hp: 120,
            attack: 5,
            armor: 0,
            range: Fixed::from_milli(5_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(88),
            attack_cooldown_ticks: 30,
            train_ticks: 60 * 20,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 7,
        },
        UnitKind::Trireme => UnitStats {
            cost: ResourceCost::new(0, 135, 0, 0),
            max_hp: 200,
            attack: 12,
            armor: 0,
            range: Fixed::from_milli(7_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Bolt),
            speed_per_tick: Fixed::from_milli(88),
            attack_cooldown_ticks: 36,
            train_ticks: 60 * 20,
            required_age: Age::Iron,
            required_tech: Some(TechId::TriremeUpgrade),
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 10,
        },
        UnitKind::TransportShip => UnitStats {
            cost: ResourceCost::new(0, 150, 0, 0),
            max_hp: 150,
            attack: 0,
            armor: 0,
            range: Fixed::from_milli(1_200),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(70),
            attack_cooldown_ticks: 0,
            train_ticks: 75 * 20,
            required_age: Age::Tool,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 5,
            line_of_sight: 4,
        },
        UnitKind::BigDaddy | UnitKind::BigMomma => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 500,
            attack: 300,
            armor: 10, // Authentic EMPIRES.DAT Winsett's_Z (id=372)
            range: Fixed::from_milli(15_000),
            splash_radius: Fixed::from_milli(2_500),
            projectile: Some(ProjectileKind::Rocket),
            speed_per_tick: Fixed::from_milli(400), // EMPIRES.DAT Winsett's_Z: 8.00 tiles/s
            attack_cooldown_ticks: 60,              // Authentic 3.00s reload (was 0.9s!)
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 17,
        },
        UnitKind::PhotonMan => UnitStats {
            cost: ResourceCost::new(0, 0, 0, 0),
            max_hp: 100,
            attack: 15, // EMPIRES.DAT Soldier_Laser (id=274): 15 dmg every 0.20s!
            armor: 10,  // EMPIRES.DAT base armor byte = 10
            range: Fixed::from_milli(15_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Laser),
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Soldier_Laser: 2.00 tiles/s
            attack_cooldown_ticks: 4,               // EMPIRES.DAT 0.20s rapid-fire laser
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
            armor: 10, // EMPIRES.DAT Soldier_Nuker (id=248): base armor byte = 10
            range: Fixed::from_milli(15_000),
            splash_radius: Fixed::from_milli(2_500), // EMPIRES.DAT blast radius 2.5
            projectile: Some(ProjectileKind::Nuke),
            speed_per_tick: Fixed::from_milli(100), // EMPIRES.DAT Soldier_Nuker: 2.00 tiles/s
            attack_cooldown_ticks: 180,             // EMPIRES.DAT 9.00s reload
            train_ticks: 1,
            required_age: Age::Stone,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 15,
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
        UnitKind::CamelRider => UnitStats {
            cost: ResourceCost::new(70, 0, 60, 0),
            max_hp: 125,
            attack: 6,
            armor: 0,
            range: Fixed::from_milli(1_300),
            splash_radius: Fixed::ZERO,
            projectile: None,
            speed_per_tick: Fixed::from_milli(125), // EMPIRES.DAT Soldier-Cavalry4: 2.50 tiles/s
            attack_cooldown_ticks: 24,
            train_ticks: 140,
            required_age: Age::Bronze,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 6,
        },
        UnitKind::ElephantArcher => UnitStats {
            cost: ResourceCost::new(180, 0, 60, 0),
            max_hp: 600,
            attack: 5,
            armor: 0,
            range: Fixed::from_milli(7_000),
            splash_radius: Fixed::ZERO,
            projectile: Some(ProjectileKind::Arrow),
            speed_per_tick: Fixed::from_milli(45),
            attack_cooldown_ticks: 30,
            train_ticks: 50 * 20,
            required_age: Age::Iron,
            required_tech: None,
            carry_capacity: 0,
            transport_capacity: 0,
            line_of_sight: 8,
        },
        UnitKind::CatapultTrireme => UnitStats {
            cost: ResourceCost::new(0, 135, 75, 0),
            max_hp: 120,
            attack: 35,
            armor: 0,
            range: Fixed::from_milli(9_000),
            splash_radius: Fixed::from_milli(1_000),
            projectile: Some(ProjectileKind::Boulder),
            speed_per_tick: Fixed::from_milli(68),
            attack_cooldown_ticks: 100,
            train_ticks: 90 * 20,
            required_age: Age::Iron,
            required_tech: Some(TechId::CatapultTriremeUpgrade),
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
        (CivilizationId::Shang, UnitKind::Villager) => base.scaled_pct(70),
        (CivilizationId::Choson, UnitKind::Priest) => base.scaled_pct(68),
        (CivilizationId::Phoenician, UnitKind::WarElephant | UnitKind::ElephantArcher)
        | (CivilizationId::Yamato, UnitKind::Scout | UnitKind::Cavalry | UnitKind::HorseArcher) => {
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
        (CivilizationId::Yamato, UnitKind::FishingBoat) => base_hp * 133 / 100,
        (CivilizationId::Yamato, u) if u.is_naval() => base_hp * 130 / 100,
        (CivilizationId::Hittite, UnitKind::Catapult | UnitKind::Ballista) => base_hp * 2,
        (CivilizationId::Carthaginian, UnitKind::WarElephant | UnitKind::Hoplite) => {
            (base_hp * 125) / 100
        }
        _ => base_hp,
    }
}

/// Applies civilization-specific movement speed bonuses to units.
#[must_use]
pub const fn civ_unit_speed(civ: CivilizationId, kind: UnitKind, base_speed: Fixed) -> Fixed {
    let bonus = match (civ, kind) {
        (
            CivilizationId::Greek,
            UnitKind::Hoplite | UnitKind::WarGalley | UnitKind::Trireme | UnitKind::CatapultTrireme,
        ) => 15,
        (CivilizationId::Yamato | CivilizationId::Assyrian, UnitKind::Villager) => 20,
        (CivilizationId::Persian, UnitKind::WarElephant | UnitKind::ElephantArcher) => 25,
        (CivilizationId::Carthaginian, UnitKind::TransportShip) => base_speed.raw() * 30 / 100,
        _ => 0,
    };
    Fixed::from_milli(base_speed.raw() + bonus)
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
        ) => 22,
        (CivilizationId::Roman, UnitKind::Swordsman) => ((base_cd as u32 * 75) / 100) as u16,
        (CivilizationId::Sumerian, UnitKind::Catapult | UnitKind::Ballista) => {
            if base_cd > 70 {
                70
            } else {
                base_cd
            }
        }
        (CivilizationId::Phoenician, UnitKind::CatapultTrireme) => 58,
        (CivilizationId::Persian, UnitKind::Trireme) => 26,
        _ => base_cd,
    }
}

/// Authentic `EMPIRES.DAT VER 3.7` (`docs/cd/engine.md` §3.3 & `objekte.md`) attack & armor classes.
pub const CLASS_ANTI_TOWER: u8 = 0;
pub const CLASS_ENERGY: u8 = 2;
pub const CLASS_PIERCE: u8 = 3;
pub const CLASS_MELEE: u8 = 4;
pub const CLASS_SIEGE: u8 = 6;
pub const CLASS_ANTI_PRIEST: u8 = 7;
pub const CLASS_ANTI_INFANTRY: u8 = 9;
pub const CLASS_VILLAGER_SIEGE: u8 = 10;
pub const CLASS_ANTI_ARCHER: u8 = 11;
pub const CLASS_ANTI_CAVALRY: u8 = 12;
const CLASS_NONE: u8 = u8::MAX;

/// Base armor byte (`D+100`) used by `Abwehr(D, klasse)` for unlisted armor classes.
#[must_use]
pub const fn unit_base_armor(kind: UnitKind) -> i32 {
    match kind {
        UnitKind::BigDaddy | UnitKind::PhotonMan | UnitKind::NukeTrooper => 10,
        _ => 0,
    }
}

/// Exact `EMPIRES.DAT VER 3.7` hit accuracy percentage (`R+16` in `docs/cd/kampf.md`).
#[must_use]
pub const fn unit_accuracy_pct(kind: UnitKind) -> u32 {
    match kind {
        UnitKind::Villager => 80, // Hunter (id=122): 80% accuracy
        UnitKind::Priest => 33,   // Priest (id=125): 33% conversion roll
        _ => 100,
    }
}

/// Authentic AoE 1 per-unit conversion resistance multiplier (Chariot/ChariotArcher 4x, Priest 2x).
#[must_use]
pub const fn unit_conversion_resistance(kind: UnitKind) -> u16 {
    match kind {
        UnitKind::Chariot | UnitKind::ChariotArcher => 4,
        UnitKind::Priest => 2,
        _ => 1,
    }
}

/// Returns up to 3 `(class, value)` attack pairs matching `EMPIRES.DAT VER 3.7` (`docs/cd/objekte.md`).
#[must_use]
pub const fn unit_attack_classes(
    attacker: UnitKind,
    primary_atk: i32,
    siegecraft: bool,
) -> [(u8, i32); 3] {
    match attacker {
        UnitKind::PhotonMan => [
            (CLASS_ENERGY, primary_atk),
            (CLASS_NONE, 0),
            (CLASS_NONE, 0),
        ],
        UnitKind::NukeTrooper => [
            (CLASS_SIEGE, primary_atk),
            (CLASS_ENERGY, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::Catapult => [
            (CLASS_SIEGE, 0),
            (CLASS_MELEE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::CatapultTrireme => [
            (CLASS_SIEGE, primary_atk),
            (CLASS_MELEE, 0),
            (CLASS_NONE, 0),
        ],
        UnitKind::Ballista => [
            (CLASS_ANTI_TOWER, 0),
            (CLASS_PIERCE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::Cavalry => [
            (CLASS_ANTI_INFANTRY, 0),
            (CLASS_MELEE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::Chariot => [
            (CLASS_ANTI_PRIEST, 0),
            (CLASS_MELEE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::ChariotArcher => [
            (CLASS_ANTI_PRIEST, 0),
            (CLASS_PIERCE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::Slinger => [
            (CLASS_ANTI_ARCHER, 4),
            (CLASS_PIERCE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::CamelRider => [
            (CLASS_ANTI_CAVALRY, 8),
            (CLASS_MELEE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::Villager if siegecraft => [
            (CLASS_MELEE, primary_atk),
            (CLASS_VILLAGER_SIEGE, 0),
            (CLASS_NONE, 0),
        ],
        _ if unit_stats(attacker).projectile.is_some() => [
            (CLASS_PIERCE, primary_atk),
            (CLASS_NONE, 0),
            (CLASS_NONE, 0),
        ],
        _ => [(CLASS_MELEE, primary_atk), (CLASS_NONE, 0), (CLASS_NONE, 0)],
    }
}

/// Exact Genie Engine `Abwehr(D, klasse)` lookup (`0x52b0c6`) for a defending unit.
#[must_use]
pub const fn unit_armor_for_class(
    defender: UnitKind,
    cls: u8,
    melee_armor: i32,
    pierce_armor: i32,
) -> i32 {
    let base = unit_base_armor(defender);
    match cls {
        CLASS_MELEE => melee_armor,
        CLASS_PIERCE => pierce_armor,
        CLASS_ANTI_INFANTRY => match defender {
            UnitKind::Clubman | UnitKind::Axeman | UnitKind::Swordsman => -5,
            _ => base,
        },
        CLASS_ANTI_PRIEST => match defender {
            UnitKind::Priest => -7,
            _ => base,
        },
        CLASS_ANTI_ARCHER => match defender {
            UnitKind::Bowman
            | UnitKind::CompositeBowman
            | UnitKind::Slinger
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher => 0,
            _ => 100,
        },
        CLASS_ANTI_CAVALRY => match defender {
            UnitKind::Scout
            | UnitKind::Cavalry
            | UnitKind::Chariot
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher => 0,
            _ => 100,
        },
        _ => base,
    }
}

/// Exact Genie Engine `Abwehr(D, klasse)` lookup (`0x52b0c6`) for a defending building.
#[must_use]
pub const fn building_armor_for_class(kind: BuildingKind, cls: u8, upgraded: bool) -> i32 {
    let tower = matches!(kind, BuildingKind::WatchTower);
    let wall = matches!(kind, BuildingKind::StoneWall);
    match cls {
        CLASS_SIEGE => {
            if tower {
                -50
            } else {
                -140
            }
        }
        CLASS_PIERCE => {
            if tower || wall {
                if upgraded { 4 } else { 3 }
            } else {
                0
            }
        }
        CLASS_VILLAGER_SIEGE => {
            if tower {
                -40
            } else if wall {
                -80
            } else {
                0
            }
        }
        CLASS_ANTI_TOWER | CLASS_MELEE | CLASS_ENERGY => 0,
        _ => 100,
    }
}

/// Exact Genie Engine `Schaden` (`0x52b060`) multi-class damage evaluator with elevation multiplier.
#[must_use]
pub fn resolve_class_damage(
    attacks: [(u8, i32); 3],
    armor_of: impl Fn(u8) -> i32,
    elev_num: i32,
    elev_den: i32,
) -> i32 {
    let mut sum = 0i32;
    for (cls, val) in attacks {
        if cls == CLASS_NONE {
            continue;
        }
        let d = val - armor_of(cls);
        if d > 0 {
            sum += d;
        }
    }
    let scaled = (sum * elev_num) / elev_den.max(1);
    if scaled < 1 { 1 } else { scaled }
}

/// DAT secondary damage classes. Cavalry attacks class 9, infantry has −5
/// armor in that class. Both kinds of chariot attack priest class 7 (−7).
#[must_use]
pub const fn bonus_damage_vs_unit(attacker: UnitKind, defender: UnitKind) -> i32 {
    match (attacker, defender) {
        (UnitKind::Cavalry, UnitKind::Clubman | UnitKind::Axeman | UnitKind::Swordsman) => 5,
        (UnitKind::Chariot | UnitKind::ChariotArcher, UnitKind::Priest) => 7,
        (
            UnitKind::Slinger,
            UnitKind::Bowman
            | UnitKind::CompositeBowman
            | UnitKind::Slinger
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher,
        ) => 4,
        (
            UnitKind::CamelRider,
            UnitKind::Scout
            | UnitKind::Cavalry
            | UnitKind::Chariot
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher,
        ) => 8,
        _ => 0,
    }
}

/// Class 6 (siege), 10 (siegecraft), 2 (energy) and 3 (piercing) against structures via `0x52b060`.
#[must_use]
pub fn damage_vs_building(
    attacker: UnitKind,
    kind: BuildingKind,
    raw: i32,
    siegecraft: bool,
    upgraded: bool,
) -> i32 {
    let attacks = unit_attack_classes(attacker, raw, siegecraft);
    resolve_class_damage(
        attacks,
        |cls| building_armor_for_class(kind, cls, upgraded),
        1,
        1,
    )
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
            line_of_sight: 3,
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
            line_of_sight: 4,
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
            line_of_sight: 5,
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
            line_of_sight: if matches!(kind, BuildingKind::Market) {
                5
            } else {
                4
            },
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
            build_ticks: 30 * 20,
            required_age: Age::Tool,
            line_of_sight: 4,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::StoneWall => BuildingStats {
            cost: ResourceCost::new(0, 0, 0, 5),
            max_hp: 200,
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
            max_hp: 100,
            footprint: 2,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 80 * 20,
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
                max_hp: 350,
                footprint: 3,
                walkable: false,
                coastal: false,
                pop_provided: 0,
                build_ticks: 60 * 20,
                required_age: Age::Bronze,
                line_of_sight: if matches!(kind, BuildingKind::Temple) {
                    4
                } else {
                    6
                },
                dropoff_food: false,
                dropoff_wood: false,
                dropoff_gold: false,
                dropoff_stone: false,
            }
        }
        BuildingKind::GovernmentCenter => BuildingStats {
            cost: ResourceCost::new(0, 175, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 60 * 20,
            required_age: Age::Bronze,
            line_of_sight: 6,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Wonder => BuildingStats {
            cost: ResourceCost::new(0, 1000, 1000, 1000),
            max_hp: 500, // EMPIRES.DAT Wonder (id=276): 500 HP, LOS 4
            footprint: 4,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 8_000, // EMPIRES.DAT Wonder work=8000 (~400s solo / ~105s with 8 builders)
            required_age: Age::Iron,
            line_of_sight: 4,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
    }
}

/// EMPIRES.DAT VER 3.7. Columns are building, age, food/wood/gold/stone,
/// game seconds, INTERFAC 50729 frame, prerequisite technologies and name.
/// None marks extensions absent from the base CD, with estimated research times.
#[must_use]
#[allow(clippy::enum_glob_use)]
#[rustfmt::skip]
pub const fn tech_stats(tech: TechId) -> TechStats {
    use TechId::*;
    let (building, required_age, f, w, g, s, seconds, icon, requires, name):
        (_, _, _, _, _, _, _, _, &'static [TechId], _) = match tech {
        Toolworking => (BuildingKind::StoragePit, Age::Tool, 100, 0, 0, 0, 40, Some(69), &[], "Werkzeugherstellung"),
        LeatherArmor => (BuildingKind::StoragePit, Age::Tool, 75, 0, 0, 0, 30, Some(37), &[], "Leder · Infanterie"),
        BronzeShield => (BuildingKind::StoragePit, Age::Bronze, 150, 0, 180, 0, 50, Some(19), &[], "Bronzeschild"),
        HuntingDogs => (BuildingKind::StoragePit, Age::Stone, 75, 0, 0, 0, 30, None, &[], "Jagdhunde"),
        Woodworking => (BuildingKind::Market, Age::Tool, 120, 75, 0, 0, 60, Some(76), &[], "Holzverarbeitung"),
        Domestication => (BuildingKind::Market, Age::Tool, 200, 50, 0, 0, 40, Some(90), &[], "Domestizierung"),
        GoldMining => (BuildingKind::Market, Age::Tool, 120, 100, 0, 0, 50, Some(74), &[], "Goldabbau"),
        StoneMining => (BuildingKind::Market, Age::Tool, 100, 0, 0, 50, 30, Some(17), &[], "Steinabbau"),
        GuardTower => (BuildingKind::Granary, Age::Iron, 300, 0, 0, 100, 75, Some(77), &[SentryTower], "Wachturm"),
        MediumWall => (BuildingKind::Granary, Age::Bronze, 180, 0, 0, 100, 60, Some(31), &[SmallWall], "Mittlerer Wall"),
        Architecture => (BuildingKind::GovernmentCenter, Age::Bronze, 150, 175, 0, 0, 50, Some(75), &[], "Architektur"),
        Medicine => (BuildingKind::Temple, Age::Bronze, 0, 0, 150, 0, 60, None, &[], "Medizin"),
        Metalworking => (BuildingKind::StoragePit, Age::Bronze, 200, 0, 120, 0, 75, Some(33), &[Toolworking], "Metallverarbeitung"),
        Metallurgy => (BuildingKind::StoragePit, Age::Iron, 300, 0, 180, 0, 100, Some(36), &[Metalworking], "Metallurgie"),
        ScaleArmor => (BuildingKind::StoragePit, Age::Bronze, 100, 0, 50, 0, 60, Some(40), &[LeatherArmor], "Schuppen · Infanterie"),
        ChainMail => (BuildingKind::StoragePit, Age::Iron, 125, 0, 100, 0, 75, Some(43), &[ScaleArmor], "Kette · Infanterie"),
        IronShield => (BuildingKind::StoragePit, Age::Iron, 200, 0, 320, 0, 75, Some(58), &[BronzeShield], "Eisenschild"),
        Wheel => (BuildingKind::Market, Age::Bronze, 175, 75, 0, 0, 75, Some(14), &[], "Rad"),
        Plow => (BuildingKind::Market, Age::Bronze, 250, 75, 0, 0, 75, Some(32), &[Domestication], "Pflug"),
        Artisanship => (BuildingKind::Market, Age::Bronze, 170, 150, 0, 0, 80, Some(72), &[Woodworking], "Handwerk"),
        Coinage => (BuildingKind::Market, Age::Iron, 200, 0, 100, 0, 60, Some(16), &[GoldMining], "Münzprägung"),
        BallistaTower => (BuildingKind::Granary, Age::Iron, 1800, 0, 0, 750, 150, Some(89), &[GuardTower, Ballistics], "Geschützturm"),
        FortifiedWall => (BuildingKind::Granary, Age::Iron, 300, 0, 0, 175, 75, Some(35), &[MediumWall], "Befestigungsanlage"),
        Engineering => (BuildingKind::GovernmentCenter, Age::Iron, 200, 100, 0, 0, 70, Some(5), &[], "Technik"),
        Writing => (BuildingKind::GovernmentCenter, Age::Bronze, 200, 0, 75, 0, 60, Some(4), &[], "Schrift"),
        Mysticism => (BuildingKind::Temple, Age::Bronze, 0, 0, 120, 0, 50, Some(15), &[], "Mystik"),
        Monotheism => (BuildingKind::Temple, Age::Iron, 0, 0, 350, 0, 75, Some(63), &[], "Monotheismus"),
        SentryTower => (BuildingKind::Granary, Age::Bronze, 120, 0, 0, 50, 30, Some(49), &[WatchTower], "Abwehrturm"),
        ImprovedBowman => (BuildingKind::ArcheryRange, Age::Bronze, 140, 80, 0, 0, 60, Some(51), &[], "Verbesserter Bogen"),
        BroadSwordsman => (BuildingKind::Barracks, Age::Bronze, 140, 0, 50, 0, 80, Some(47), &[ShortSword], "Breitschwert"),
        LongSwordsman => (BuildingKind::Barracks, Age::Iron, 160, 0, 50, 0, 90, Some(48), &[BroadSwordsman], "Langschwert"),
        Legion => (BuildingKind::Barracks, Age::Iron, 1400, 0, 600, 0, 150, Some(80), &[LongSwordsman, Fanaticism], "Legionär"),
        HeavyCavalry => (BuildingKind::Stable, Age::Iron, 350, 0, 125, 0, 90, Some(57), &[], "Schwere Kavallerie"),
        Cataphract => (BuildingKind::Stable, Age::Iron, 2000, 0, 850, 0, 150, Some(85), &[HeavyCavalry, Metallurgy], "Kataphrakt"),
        ScytheChariot => (BuildingKind::Stable, Age::Iron, 400, 0, 400, 0, 90, None, &[Wheel], "Sichelstreitwagen"),
        ArmoredElephant => (BuildingKind::Stable, Age::Iron, 1000, 0, 1200, 0, 90, None, &[], "Gepanzerter Elefant"),
        Phalanx => (BuildingKind::Academy, Age::Iron, 300, 0, 100, 0, 90, Some(61), &[], "Phalanx"),
        Centurion => (BuildingKind::Academy, Age::Iron, 1800, 0, 700, 0, 150, Some(81), &[Phalanx, Aristocracy], "Zenturio"),
        HeavyCatapult => (BuildingKind::SiegeWorkshop, Age::Iron, 1800, 900, 0, 0, 150, Some(82), &[CatapultUpgrade, Siegecraft], "Schweres Katapult"),
        Helepolis => (BuildingKind::SiegeWorkshop, Age::Iron, 1500, 1000, 0, 0, 150, Some(84), &[Craftsmanship], "Helepolis"),
        HeavyHorseArcher => (BuildingKind::ArcheryRange, Age::Iron, 1750, 0, 800, 0, 150, Some(79), &[ChainArcher], "Schwerer berittener Bogenschütze"),
        FishingShip => (BuildingKind::Dock, Age::Bronze, 50, 100, 0, 0, 30, Some(20), &[], "Fischereischiff"),
        MerchantShip => (BuildingKind::Dock, Age::Bronze, 200, 75, 0, 0, 60, Some(23), &[], "Handelsschiff"),
        HeavyTransport => (BuildingKind::Dock, Age::Iron, 150, 125, 0, 0, 75, Some(25), &[], "Schwerer Transporter"),
        Juggernaut => (BuildingKind::Dock, Age::Iron, 2000, 900, 0, 0, 180, Some(83), &[CatapultTriremeUpgrade, Engineering], "Juggernaut"),
        Astrology => (BuildingKind::Temple, Age::Bronze, 0, 0, 150, 0, 50, Some(62), &[], "Astrologie"),
        Polytheism => (BuildingKind::Temple, Age::Bronze, 0, 0, 120, 0, 50, Some(64), &[], "Polytheismus"),
        Afterlife => (BuildingKind::Temple, Age::Iron, 0, 0, 275, 0, 75, Some(10), &[], "Jenseits"),
        Fanaticism => (BuildingKind::Temple, Age::Iron, 0, 0, 150, 0, 60, Some(8), &[], "Fanatismus"),
        Jihad => (BuildingKind::Temple, Age::Iron, 0, 0, 120, 0, 60, Some(13), &[], "Dschihad"),
        Martyrdom => (BuildingKind::Temple, Age::Iron, 0, 0, 600, 0, 90, None, &[], "Märtyrertum"),
        Nobility => (BuildingKind::GovernmentCenter, Age::Bronze, 175, 0, 120, 0, 70, Some(3), &[], "Hochadel"),
        Alchemy => (BuildingKind::GovernmentCenter, Age::Iron, 250, 0, 200, 0, 100, Some(9), &[], "Alchemie"),
        Ballistics => (BuildingKind::GovernmentCenter, Age::Iron, 200, 0, 50, 0, 60, Some(53), &[], "Ballistik"),
        Aristocracy => (BuildingKind::GovernmentCenter, Age::Iron, 175, 0, 150, 0, 60, Some(71), &[], "Aristokratie"),
        Siegecraft => (BuildingKind::Market, Age::Iron, 190, 0, 0, 100, 60, Some(60), &[StoneMining], "Belagerungskunst"),
        Logistics => (BuildingKind::GovernmentCenter, Age::Bronze, 180, 120, 0, 0, 60, None, &[], "Logistik"),
        Irrigation => (BuildingKind::Market, Age::Iron, 300, 100, 0, 0, 100, Some(91), &[Plow], "Bewässerung"),
        Craftsmanship => (BuildingKind::Market, Age::Iron, 240, 200, 0, 0, 100, Some(73), &[Artisanship], "Handwerkskunst"),
        TowerShield => (BuildingKind::StoragePit, Age::Iron, 200, 0, 180, 0, 90, None, &[IronShield], "Turmschild"),
        SmallWall => (BuildingKind::Granary, Age::Tool, 50, 0, 0, 0, 10, Some(29), &[], "Kleiner Wall"),
        WatchTower => (BuildingKind::Granary, Age::Tool, 50, 0, 0, 0, 10, Some(34), &[], "Beobachtungsturm"),
        LeatherArcher => (BuildingKind::StoragePit, Age::Tool, 100, 0, 0, 0, 30, Some(38), &[], "Leder · Bogenschützen"),
        LeatherCavalry => (BuildingKind::StoragePit, Age::Tool, 125, 0, 0, 0, 30, Some(39), &[], "Leder · Kavallerie"),
        ScaleArcher => (BuildingKind::StoragePit, Age::Bronze, 125, 0, 50, 0, 60, Some(41), &[LeatherArcher], "Schuppen · Bogenschützen"),
        ScaleCavalry => (BuildingKind::StoragePit, Age::Bronze, 150, 0, 50, 0, 60, Some(42), &[LeatherCavalry], "Schuppen · Kavallerie"),
        ChainArcher => (BuildingKind::StoragePit, Age::Iron, 150, 0, 100, 0, 75, Some(44), &[ScaleArcher], "Kette · Bogenschützen"),
        ChainCavalry => (BuildingKind::StoragePit, Age::Iron, 175, 0, 100, 0, 75, Some(28), &[ScaleCavalry], "Kette · Kavallerie"),
        Axe => (BuildingKind::Barracks, Age::Tool, 100, 0, 0, 0, 40, Some(45), &[], "Axtkämpfer"),
        ShortSword => (BuildingKind::Barracks, Age::Bronze, 120, 0, 50, 0, 50, Some(46), &[Axe], "Kurzschwert"),
        CompositeBow => (BuildingKind::ArcheryRange, Age::Bronze, 180, 100, 0, 0, 100, Some(52), &[ImprovedBowman], "Kompositbogen"),
        CatapultUpgrade => (BuildingKind::SiegeWorkshop, Age::Iron, 300, 250, 0, 0, 100, Some(59), &[], "Katapult"),
        WarGalleyUpgrade => (BuildingKind::Dock, Age::Bronze, 150, 75, 0, 0, 75, Some(24), &[], "Kriegsgaleere"),
        TriremeUpgrade => (BuildingKind::Dock, Age::Iron, 250, 100, 0, 0, 100, Some(26), &[WarGalleyUpgrade], "Trireme"),
        CatapultTriremeUpgrade => (BuildingKind::Dock, Age::Iron, 300, 100, 0, 0, 100, Some(27), &[TriremeUpgrade], "Katapult-Trireme"),
    };
    TechStats { name, seconds, building, required_age, icon, requires, cost: ResourceCost::new(f, w, g, s) }
}

#[must_use]
pub const fn age_buildings(age: Age) -> &'static [BuildingKind] {
    use BuildingKind::{
        Academy, ArcheryRange, Barracks, Dock, GovernmentCenter, Granary, Market, SiegeWorkshop,
        Stable, StoragePit, Temple,
    };
    match age {
        Age::Stone => &[Granary, StoragePit, Barracks, Dock],
        Age::Tool => &[Market, ArcheryRange, Stable],
        Age::Bronze => &[Temple, GovernmentCenter, SiegeWorkshop, Academy],
        Age::Iron => &[],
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
                    | UnitKind::ElephantArcher
            )
            | (
                BuildingKind::Stable,
                UnitKind::Scout
                    | UnitKind::Cavalry
                    | UnitKind::CamelRider
                    | UnitKind::Chariot
                    | UnitKind::WarElephant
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
                    | UnitKind::CatapultTrireme
            )
    )
}

/// Authentic AoE 1 + Rise of Rome Civilization unit availability (when `full_tech_tree == false`).
#[must_use]
pub const fn civ_allows_unit(civ: CivilizationId, unit: UnitKind) -> bool {
    let bit = 1 << (unit as u8);
    if crate::classic::CD_UNITS & bit != 0
        && let Some(tree) = crate::classic::restrictions(civ)
    {
        return tree.1 & bit == 0;
    }
    if unit.is_cheat_unit() {
        return true;
    }
    match (civ, unit) {
        // Greeks, Minoans, Yamato, Choson: no Chariots, no Elephants, no CamelRider (Minoans/Choson also no HorseArcher)
        (
            CivilizationId::Greek | CivilizationId::Yamato,
            UnitKind::Chariot
            | UnitKind::ChariotArcher
            | UnitKind::WarElephant
            | UnitKind::ElephantArcher
            | UnitKind::CamelRider,
        )
        | (
            CivilizationId::Minoan | CivilizationId::Choson,
            UnitKind::Chariot
            | UnitKind::ChariotArcher
            | UnitKind::WarElephant
            | UnitKind::ElephantArcher
            | UnitKind::HorseArcher
            | UnitKind::CamelRider,
        )
        // Egyptians: no Hoplites, no HorseArcher
        | (CivilizationId::Egyptian, UnitKind::Hoplite | UnitKind::HorseArcher)
        // Babylonians, Assyrians, Shang, Palmyrans: no Elephants, no Hoplites
        | (
            CivilizationId::Babylonian
            | CivilizationId::Assyrian
            | CivilizationId::Shang
            | CivilizationId::Palmyran,
            UnitKind::WarElephant | UnitKind::ElephantArcher | UnitKind::Hoplite,
        )
        // Hittites: no Hoplites, no CamelRider
        | (CivilizationId::Hittite, UnitKind::Hoplite | UnitKind::CamelRider)
        // Phoenicians: no Chariots, no HorseArcher, no CamelRider
        | (
            CivilizationId::Phoenician,
            UnitKind::Chariot
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher
            | UnitKind::CamelRider,
        )
        // Sumerians: no Elephants, no HorseArcher
        | (
            CivilizationId::Sumerian,
            UnitKind::WarElephant | UnitKind::ElephantArcher | UnitKind::HorseArcher,
        )
        // Persians: no Chariots, no Ballista, no Hoplites
        | (
            CivilizationId::Persian,
            UnitKind::Chariot | UnitKind::ChariotArcher | UnitKind::Ballista | UnitKind::Hoplite,
        )
        // Romans: no Elephants, no HorseArcher, no CamelRider
        | (
            CivilizationId::Roman,
            UnitKind::WarElephant
            | UnitKind::ElephantArcher
            | UnitKind::HorseArcher
            | UnitKind::CamelRider,
        )
        // Carthaginians: no Chariots, no HorseArcher
        | (
            CivilizationId::Carthaginian,
            UnitKind::Chariot | UnitKind::ChariotArcher | UnitKind::HorseArcher,
        )
        // Macedonians: famously NO Priests (and no Chariots / Elephants)
        | (
            CivilizationId::Macedonian,
            UnitKind::Priest
            | UnitKind::Chariot
            | UnitKind::ChariotArcher
            | UnitKind::ElephantArcher,
        ) => false,
        _ => true,
    }
}

/// Authentic AoE 1 + Rise of Rome Civilization technology restrictions (when `full_tech_tree == false`).
#[must_use]
pub const fn civ_allows_tech(civ: CivilizationId, tech: TechId) -> bool {
    let bit = 1 << (tech as u8);
    if crate::classic::CD_TECHS & bit != 0
        && let Some(tree) = crate::classic::restrictions(civ)
    {
        return tree.0 & bit == 0;
    }
    match (civ, tech) {
        // Macedonians: no Temple technologies!
        (
            CivilizationId::Macedonian,
            TechId::Medicine
            | TechId::Mysticism
            | TechId::Monotheism
            | TechId::Astrology
            | TechId::Polytheism
            | TechId::Afterlife
            | TechId::Fanaticism
            | TechId::Jihad
            | TechId::Martyrdom,
        )
        // Greeks: no Scythe Chariot, Armored Elephant, Monotheism
        | (
            CivilizationId::Greek,
            TechId::ScytheChariot | TechId::ArmoredElephant | TechId::Monotheism | TechId::Jihad,
        )
        // Egyptians: no Phalanx, Centurion, Cataphract, Metallurgy
        | (
            CivilizationId::Egyptian,
            TechId::Phalanx | TechId::Centurion | TechId::Cataphract | TechId::ArmoredElephant,
        )
        // Persians: no LongSwordsman, Legion, Helepolis, BallistaTower, Centurion
        | (
            CivilizationId::Persian,
            TechId::LongSwordsman
            | TechId::Legion
            | TechId::Helepolis
            | TechId::BallistaTower
            | TechId::Centurion
            | TechId::ScytheChariot,
        )
        // Shang: no Centurion, Helepolis, ArmoredElephant, HeavyCatapult
        | (
            CivilizationId::Shang,
            TechId::Centurion | TechId::Helepolis | TechId::ArmoredElephant | TechId::HeavyCatapult,
        )
        // Yamato: no HeavyCatapult, Helepolis, ScytheChariot, ArmoredElephant, Monotheism
        | (
            CivilizationId::Yamato,
            TechId::HeavyCatapult
            | TechId::Helepolis
            | TechId::ScytheChariot
            | TechId::ArmoredElephant
            | TechId::Monotheism,
        )
        // Assyrians: no Centurion, Cataphract, HeavyCatapult, ArmoredElephant
        | (
            CivilizationId::Assyrian,
            TechId::Centurion | TechId::Cataphract | TechId::HeavyCatapult | TechId::ArmoredElephant,
        )
        // Romans: no Cataphract, ArmoredElephant, HeavyHorseArcher, Juggernaut
        | (
            CivilizationId::Roman,
            TechId::Cataphract
            | TechId::ArmoredElephant
            | TechId::HeavyHorseArcher
            | TechId::Juggernaut,
        )
        // Choson: no Cataphract, ScytheChariot, ArmoredElephant, HeavyHorseArcher, Metallurgy
        | (
            CivilizationId::Choson,
            TechId::Cataphract
            | TechId::ScytheChariot
            | TechId::ArmoredElephant
            | TechId::HeavyHorseArcher,
        ) => false,
        _ => true,
    }
}

/// Returns true if a technology exists on the original 1997 base CD (`EMPIRES.DAT VER 3.7`).
#[must_use]
pub const fn is_original_cd_tech(tech: TechId) -> bool {
    (crate::classic::CD_TECHS & (1u128 << (tech as u8))) != 0
}

/// Returns true if a technology was introduced in the 1998 *The Rise of Rome* (RoR) expansion.
#[must_use]
pub const fn is_ror_tech(tech: TechId) -> bool {
    matches!(
        tech,
        TechId::Medicine
            | TechId::ScytheChariot
            | TechId::ArmoredElephant
            | TechId::Martyrdom
            | TechId::Logistics
    )
}

/// Returns true if a technology is a custom remake addition (not on 1997 CD or RoR).
#[must_use]
pub const fn is_custom_tech(tech: TechId) -> bool {
    matches!(tech, TechId::HuntingDogs)
}

/// Returns true for redundant non-original technologies permanently excluded because they
/// duplicate existing original upgrade tiers (`TowerShield` duplicates `BronzeShield`/`IronShield`).
#[must_use]
pub const fn is_removed_redundant_tech(tech: TechId) -> bool {
    matches!(tech, TechId::TowerShield)
}

/// Unit types superseded by an upgrade, including queued and embarked units.
#[must_use]
pub fn replaced_unit(
    kind: UnitKind,
    techs: &std::collections::BTreeSet<TechId>,
) -> Option<UnitKind> {
    match kind {
        UnitKind::Clubman if techs.contains(&TechId::Axe) => Some(UnitKind::Axeman),
        UnitKind::Bowman if techs.contains(&TechId::CompositeBow) => {
            Some(UnitKind::CompositeBowman)
        }
        UnitKind::WarGalley if techs.contains(&TechId::TriremeUpgrade) => Some(UnitKind::Trireme),
        _ => None,
    }
}

/// Stat deltas unlocked by AoE 1 unit-upgrade lines (`TechId`).
#[derive(Debug, Clone, Copy, Default)]
pub struct UnitUpgradeBonus {
    pub los_bonus: u8,
    pub cooldown: Option<u16>,
    pub hp_bonus: i32,
    pub attack_bonus: i32,
    pub armor_bonus: i32,
    pub range_milli_bonus: i64,
    pub speed_milli_bonus: i64,
    pub splash_milli_bonus: i64,
    pub carry_bonus: u16,
    pub transport_bonus: u8,
    pub tier: u8,
}

/// Computes cumulative unit-upgrade bonuses from researched upgrade technologies.
#[must_use]
pub fn unit_upgrade_bonuses(
    kind: UnitKind,
    techs: &std::collections::BTreeSet<TechId>,
) -> UnitUpgradeBonus {
    let mut b = UnitUpgradeBonus::default();
    match kind {
        UnitKind::Chariot => {
            if techs.contains(&TechId::ScytheChariot) {
                b.hp_bonus = 20;
                b.attack_bonus = 2;
                b.armor_bonus = 1;
                b.splash_milli_bonus = 400;
                b.tier = 1;
            }
        }
        UnitKind::WarElephant => {
            if techs.contains(&TechId::ArmoredElephant) {
                b.hp_bonus = 100;
                b.attack_bonus = 2;
                b.armor_bonus = 2;
                b.tier = 1;
            }
        }
        _ => return crate::classic::upgrade(kind, techs),
    }
    b
}

/// Returns the authentic German/AoE1 upgraded display name for a unit given its owner's researched techs.
#[must_use]
pub fn unit_display_name(
    kind: UnitKind,
    techs: &std::collections::BTreeSet<TechId>,
) -> &'static str {
    match kind {
        UnitKind::Swordsman => {
            if techs.contains(&TechId::Legion) {
                "Legionär"
            } else if techs.contains(&TechId::LongSwordsman) {
                "Langschwertkämpfer"
            } else if techs.contains(&TechId::BroadSwordsman) {
                "Breitschwertkämpfer"
            } else {
                "Kurzschwertkämpfer"
            }
        }
        UnitKind::Bowman => {
            if techs.contains(&TechId::ImprovedBowman) {
                "Verb. Bogenschütze"
            } else {
                "Bogenschütze"
            }
        }
        UnitKind::Cavalry => {
            if techs.contains(&TechId::Cataphract) {
                "Kataphrakt"
            } else if techs.contains(&TechId::HeavyCavalry) {
                "Schwere Kavallerie"
            } else {
                "Kavallerie"
            }
        }
        UnitKind::Chariot => {
            if techs.contains(&TechId::ScytheChariot) {
                "Sichelstreitwagen"
            } else {
                "Streitwagen"
            }
        }
        UnitKind::WarElephant => {
            if techs.contains(&TechId::ArmoredElephant) {
                "Gepanzerter Elefant"
            } else {
                "Kriegselefant"
            }
        }
        UnitKind::Hoplite => {
            if techs.contains(&TechId::Centurion) {
                "Zenturio"
            } else if techs.contains(&TechId::Phalanx) {
                "Phalanx"
            } else {
                "Hoplit"
            }
        }
        UnitKind::Catapult => {
            if techs.contains(&TechId::HeavyCatapult) {
                "Schweres Katapult"
            } else if techs.contains(&TechId::CatapultUpgrade) {
                "Katapult"
            } else {
                "Steinschleuder"
            }
        }
        UnitKind::Ballista => {
            if techs.contains(&TechId::Helepolis) {
                "Helepolis"
            } else {
                "Balliste"
            }
        }
        UnitKind::HorseArcher => {
            if techs.contains(&TechId::HeavyHorseArcher) {
                "Schw. Ber. Bogenschütze"
            } else {
                "Ber. Bogenschütze"
            }
        }
        UnitKind::FishingBoat => {
            if techs.contains(&TechId::FishingShip) {
                "Fischereischiff"
            } else {
                "Fischerboot"
            }
        }
        UnitKind::TradeBoat => {
            if techs.contains(&TechId::MerchantShip) {
                "Handelsschiff"
            } else {
                "Handelsboot"
            }
        }
        UnitKind::TransportShip => {
            if techs.contains(&TechId::HeavyTransport) {
                "Schwerer Transporter"
            } else {
                "Transportschiff"
            }
        }
        UnitKind::CatapultTrireme => {
            if techs.contains(&TechId::Juggernaut) {
                "Juggernaut"
            } else {
                "Katapult-Trireme"
            }
        }
        UnitKind::CamelRider => "Kamelreiter",
        UnitKind::ElephantArcher => "Elefantenbogenschütze",
        UnitKind::Villager => "Dorfbewohner",
        UnitKind::Clubman => "Keulenträger",
        UnitKind::Axeman => "Axtkämpfer",
        UnitKind::Slinger => "Schleuderer",
        UnitKind::CompositeBowman => "Kompositbogenschütze",
        UnitKind::Scout => "Kundschafter",
        UnitKind::ChariotArcher => "Streitwagen-Bog.",
        UnitKind::Priest => "Priester",
        UnitKind::WarGalley if techs.contains(&TechId::WarGalleyUpgrade) => "Kriegsgaleere",
        UnitKind::WarGalley => "Spähschiff",
        UnitKind::Trireme => "Trireme",
        UnitKind::BigDaddy => "Big Daddy",
        UnitKind::BigMomma => "Big Momma",
        UnitKind::PhotonMan => "Photon Man",
        UnitKind::NukeTrooper => "E=MC2 Trooper",
        UnitKind::Stormbilly => "Stormbilly",
        UnitKind::Pow => "POW",
        UnitKind::SaintFrancis => "Saint Francis",
        UnitKind::DragonBird => "Feuer-Drachenvogel",
        UnitKind::LaserBear => "Tierkönig",
    }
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

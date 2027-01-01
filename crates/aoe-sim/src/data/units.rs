use super::{
    Age, Fixed, ProjectileKind, ResourceCost, TechId, UnitKind, UnitStats, UnitUpgradeBonus,
};

/// Standalone expansion units. Upgraded units keep their base kind and use the technology filter.
#[must_use]
pub const fn is_ror_unit(kind: UnitKind) -> bool {
    matches!(kind, UnitKind::Slinger | UnitKind::CamelRider)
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
            cost: ResourceCost::new(40, 0, 0, 10),
            max_hp: 25,
            attack: 2,
            armor: 0,
            range: Fixed::from_milli(4_000),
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
                b.attack_bonus = 3;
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

/// Returns a locale-independent semantic translation key for a unit and its current upgrade tier.
#[must_use]
pub fn unit_tier_key(kind: UnitKind, techs: &std::collections::BTreeSet<TechId>) -> &'static str {
    match kind {
        UnitKind::Swordsman => {
            if techs.contains(&TechId::Legion) {
                "unit.swordsman.legion"
            } else if techs.contains(&TechId::LongSwordsman) {
                "unit.swordsman.long"
            } else if techs.contains(&TechId::BroadSwordsman) {
                "unit.swordsman.broad"
            } else {
                "unit.swordsman.short"
            }
        }
        UnitKind::Bowman => {
            if techs.contains(&TechId::ImprovedBowman) {
                "unit.bowman.improved"
            } else {
                "unit.bowman"
            }
        }
        UnitKind::Cavalry => {
            if techs.contains(&TechId::Cataphract) {
                "unit.cavalry.cataphract"
            } else if techs.contains(&TechId::HeavyCavalry) {
                "unit.cavalry.heavy"
            } else {
                "unit.cavalry"
            }
        }
        UnitKind::Chariot => {
            if techs.contains(&TechId::ScytheChariot) {
                "unit.chariot.scythe"
            } else {
                "unit.chariot"
            }
        }
        UnitKind::WarElephant => {
            if techs.contains(&TechId::ArmoredElephant) {
                "unit.war_elephant.armored"
            } else {
                "unit.war_elephant"
            }
        }
        UnitKind::Hoplite => {
            if techs.contains(&TechId::Centurion) {
                "unit.hoplite.centurion"
            } else if techs.contains(&TechId::Phalanx) {
                "unit.hoplite.phalanx"
            } else {
                "unit.hoplite"
            }
        }
        UnitKind::Catapult => {
            if techs.contains(&TechId::HeavyCatapult) {
                "unit.catapult.heavy"
            } else if techs.contains(&TechId::CatapultUpgrade) {
                "unit.catapult"
            } else {
                "unit.catapult.stone_thrower"
            }
        }
        UnitKind::Ballista => {
            if techs.contains(&TechId::Helepolis) {
                "unit.ballista.helepolis"
            } else {
                "unit.ballista"
            }
        }
        UnitKind::HorseArcher => {
            if techs.contains(&TechId::HeavyHorseArcher) {
                "unit.horse_archer.heavy"
            } else {
                "unit.horse_archer"
            }
        }
        UnitKind::FishingBoat => {
            if techs.contains(&TechId::FishingShip) {
                "unit.fishing_boat.ship"
            } else {
                "unit.fishing_boat"
            }
        }
        UnitKind::TradeBoat => {
            if techs.contains(&TechId::MerchantShip) {
                "unit.trade_boat.merchant"
            } else {
                "unit.trade_boat"
            }
        }
        UnitKind::TransportShip => {
            if techs.contains(&TechId::HeavyTransport) {
                "unit.transport_ship.heavy"
            } else {
                "unit.transport_ship"
            }
        }
        UnitKind::CatapultTrireme => {
            if techs.contains(&TechId::Juggernaut) {
                "unit.catapult_trireme.juggernaut"
            } else {
                "unit.catapult_trireme"
            }
        }
        UnitKind::CamelRider => "unit.camel_rider",
        UnitKind::ElephantArcher => "unit.elephant_archer",
        UnitKind::Villager => "unit.villager",
        UnitKind::Clubman => "unit.clubman",
        UnitKind::Axeman => "unit.axeman",
        UnitKind::Slinger => "unit.slinger",
        UnitKind::CompositeBowman => "unit.composite_bowman",
        UnitKind::Scout => "unit.scout",
        UnitKind::ChariotArcher => "unit.chariot_archer",
        UnitKind::Priest => "unit.priest",
        UnitKind::WarGalley if techs.contains(&TechId::WarGalleyUpgrade) => "unit.war_galley",
        UnitKind::WarGalley => "unit.war_galley.scout",
        UnitKind::Trireme => "unit.trireme",
        UnitKind::BigDaddy => "unit.big_daddy",
        UnitKind::BigMomma => "unit.big_momma",
        UnitKind::PhotonMan => "unit.photon_man",
        UnitKind::NukeTrooper => "unit.nuke_trooper",
        UnitKind::Stormbilly => "unit.stormbilly",
        UnitKind::Pow => "unit.pow",
        UnitKind::SaintFrancis => "unit.saint_francis",
        UnitKind::DragonBird => "unit.dragon_bird",
        UnitKind::LaserBear => "unit.laser_bear",
    }
}

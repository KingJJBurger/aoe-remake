use super::{
    BuildingKind, CivilizationId, Fixed, ResourceCost, TechId, UnitKind, building_stats, unit_stats,
};

/// Applies civilization-specific cost discounts for units (faithful AoE 1 bonuses).
#[must_use]
pub const fn civ_unit_cost(civ: CivilizationId, kind: UnitKind) -> ResourceCost {
    let base = unit_stats(kind).cost;
    match (civ, kind) {
        (CivilizationId::Shang, UnitKind::Villager) => base.scaled_pct(80),
        (CivilizationId::Palmyran, UnitKind::Villager) => base.scaled_pct(150),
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
    match (civ, kind) {
        (CivilizationId::Roman, BuildingKind::WatchTower) => base.scaled_pct(50),
        (CivilizationId::Roman, BuildingKind::Wonder | BuildingKind::StoneWall) => base,
        (CivilizationId::Roman, _) => base.scaled_pct(85),
        _ => base,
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
        (
            CivilizationId::Carthaginian,
            UnitKind::WarElephant | UnitKind::ElephantArcher | UnitKind::Hoplite,
        ) => (base_hp * 125) / 100,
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
        (CivilizationId::Palmyran, UnitKind::CamelRider) => base_speed.raw() / 4,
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
        (CivilizationId::Assyrian | CivilizationId::Hittite, UnitKind::Slinger)
        | (CivilizationId::Carthaginian | CivilizationId::Palmyran, UnitKind::CatapultTrireme)
        // Greeks, Minoans, Yamato, Choson: no Chariots, no Elephants, no CamelRider (Minoans/Choson also no HorseArcher)
        | (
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
        | (
            CivilizationId::Roman,
            UnitKind::CompositeBowman
            | UnitKind::ChariotArcher
            | UnitKind::WarElephant
            | UnitKind::ElephantArcher
            | UnitKind::HorseArcher
            | UnitKind::CamelRider,
        )
        // Carthaginians: no Chariots, no HorseArcher
        | (
            CivilizationId::Carthaginian,
            UnitKind::Chariot | UnitKind::ChariotArcher | UnitKind::HorseArcher,
        )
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
        // Macedonians: no Temple technologies, Wheel or advanced catapults.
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
            | TechId::Martyrdom
            | TechId::Wheel | TechId::ScytheChariot | TechId::Juggernaut
            | TechId::FortifiedWall | TechId::CatapultUpgrade | TechId::HeavyCatapult
            | TechId::Helepolis | TechId::Legion,
        )
        | (CivilizationId::Carthaginian, TechId::CatapultTriremeUpgrade | TechId::Juggernaut
            | TechId::FortifiedWall | TechId::ChainMail | TechId::Metallurgy | TechId::Cataphract
            | TechId::ScytheChariot | TechId::Legion | TechId::HeavyCatapult | TechId::HeavyHorseArcher)
        | (CivilizationId::Palmyran, TechId::Plow | TechId::Irrigation | TechId::Logistics
            | TechId::TowerShield | TechId::Centurion | TechId::Cataphract | TechId::Legion
            | TechId::Helepolis | TechId::CatapultTriremeUpgrade | TechId::Juggernaut
            | TechId::Monotheism | TechId::Medicine | TechId::Martyrdom | TechId::ArmoredElephant)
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
        | (
            CivilizationId::Roman,
            TechId::GuardTower | TechId::BallistaTower | TechId::Alchemy | TechId::Irrigation
            | TechId::CompositeBow | TechId::HeavyCavalry | TechId::Cataphract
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

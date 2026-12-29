//! Faithful Age of Empires 1 (1997 / Rise of Rome) unit, building, tech,
//! counter-bonus, and all 16 Civilization bonus tables.

use aoe_protocol::lobby::CivilizationId;
use aoe_protocol::sim_types::{Age, BuildingKind, ResourceKind, TechId, UnitKind};
use serde::{Deserialize, Serialize};

use crate::fixed::Fixed;
use crate::ids::ProjectileKind;

mod units;
pub use units::{
    replaced_unit, unit_attack_frame_delay_ticks, unit_display_name, unit_stats,
    unit_upgrade_bonuses,
};
mod buildings;
pub use buildings::{accepts_dropoff, building_stats, can_train};
mod techs;
pub use techs::{
    age_buildings, is_custom_tech, is_original_cd_tech, is_removed_redundant_tech, is_ror_tech,
    next_age, tech_stats,
};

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

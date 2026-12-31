use super::{BuildingKind, UnitKind, unit_stats};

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
            (CLASS_ANTI_ARCHER, 2),
            (CLASS_PIERCE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::CamelRider => [
            (CLASS_ANTI_CAVALRY, 8),
            (CLASS_MELEE, primary_atk),
            (CLASS_NONE, 0),
        ],
        UnitKind::Villager | UnitKind::WarElephant if siegecraft => [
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
            | UnitKind::ElephantArcher
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher => 0,
            _ => 100,
        },
        CLASS_ANTI_CAVALRY => match defender {
            UnitKind::Scout | UnitKind::Cavalry | UnitKind::HorseArcher => 0,
            UnitKind::Chariot | UnitKind::ChariotArcher => 4,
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
            | UnitKind::ElephantArcher
            | UnitKind::ChariotArcher
            | UnitKind::HorseArcher,
        ) => 2,
        (UnitKind::CamelRider, UnitKind::Scout | UnitKind::Cavalry | UnitKind::HorseArcher) => 8,
        (UnitKind::CamelRider, UnitKind::Chariot | UnitKind::ChariotArcher) => 4,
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
    // Apply the RoR attack bonus before subtracting the structure's pierce armor.
    let raw = if attacker == UnitKind::Slinger
        && matches!(kind, BuildingKind::WatchTower | BuildingKind::StoneWall)
    {
        raw + 7
    } else {
        raw
    };
    let attacks = unit_attack_classes(attacker, raw, siegecraft);
    resolve_class_damage(
        attacks,
        |cls| building_armor_for_class(kind, cls, upgraded),
        1,
        1,
    )
}

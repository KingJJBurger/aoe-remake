//! Generated with tools/read_classic_rules.py --write (German VER 3.7).
#![allow(clippy::unreadable_literal)]
use crate::data::UnitUpgradeBonus;
use aoe_protocol::{
    lobby::CivilizationId,
    sim_types::{TechId, UnitKind},
};

pub const fn restrictions(civ: CivilizationId) -> Option<(u128, u64)> {
    Some(match civ {
        CivilizationId::Egyptian => (0x80008001f3e0110004, 0x8840),
        CivilizationId::Greek => (0x4000020102f4002000, 0x10001f000),
        CivilizationId::Babylonian => (0x60c000019b30001a000, 0x300110800),
        CivilizationId::Assyrian => (0x44c0058193010818404, 0x300011000),
        CivilizationId::Minoan => (0x3a10386600100, 0x10001e000),
        CivilizationId::Hittite => (0x6400003da83d6000000, 0x200101800),
        CivilizationId::Phoenician => (0x8c008001c30000a400, 0x8800),
        CivilizationId::Sumerian => (0x4400403bc8394112000, 0x300001840),
        CivilizationId::Persian => (0x6e000f0003e0000, 0x6900),
        CivilizationId::Shang => (0x60000f01870c0b00000, 0x300110000),
        CivilizationId::Yamato => (0x80000320c0e6600100, 0x100016800),
        CivilizationId::Choson => (0x4cc0058197000818000, 0x300017000),
        _ => return None,
    })
}

pub const CD_TECHS: u128 = 0x7fff6fbfff3fffff7f7;
pub const CD_UNITS: u64 = 0x3003fff7f;

pub fn upgrade(kind: UnitKind, techs: &std::collections::BTreeSet<TechId>) -> UnitUpgradeBonus {
    match kind {
        UnitKind::Swordsman if techs.contains(&TechId::Legion) => UnitUpgradeBonus {
            tier: 3,
            hp_bonus: 100,
            attack_bonus: 6,
            armor_bonus: 1,
            ..Default::default()
        },
        UnitKind::Swordsman if techs.contains(&TechId::LongSwordsman) => UnitUpgradeBonus {
            tier: 2,
            hp_bonus: 20,
            attack_bonus: 4,
            armor_bonus: 1,
            ..Default::default()
        },
        UnitKind::Swordsman if techs.contains(&TechId::BroadSwordsman) => UnitUpgradeBonus {
            tier: 1,
            hp_bonus: 10,
            attack_bonus: 2,
            ..Default::default()
        },
        UnitKind::Cavalry if techs.contains(&TechId::Cataphract) => UnitUpgradeBonus {
            tier: 2,
            hp_bonus: 30,
            attack_bonus: 4,
            armor_bonus: 3,
            ..Default::default()
        },
        UnitKind::Cavalry if techs.contains(&TechId::HeavyCavalry) => UnitUpgradeBonus {
            tier: 1,
            attack_bonus: 2,
            armor_bonus: 1,
            ..Default::default()
        },
        UnitKind::Hoplite if techs.contains(&TechId::Centurion) => UnitUpgradeBonus {
            tier: 2,
            hp_bonus: 40,
            attack_bonus: 13,
            armor_bonus: 3,
            ..Default::default()
        },
        UnitKind::Hoplite if techs.contains(&TechId::Phalanx) => UnitUpgradeBonus {
            tier: 1,
            attack_bonus: 3,
            armor_bonus: 2,
            ..Default::default()
        },
        UnitKind::Catapult if techs.contains(&TechId::HeavyCatapult) => UnitUpgradeBonus {
            tier: 2,
            hp_bonus: 75,
            attack_bonus: 10,
            range_milli_bonus: 3_000,
            splash_milli_bonus: 1_000,
            los_bonus: 3,
            ..Default::default()
        },
        UnitKind::Catapult if techs.contains(&TechId::CatapultUpgrade) => UnitUpgradeBonus {
            tier: 1,
            attack_bonus: 10,
            range_milli_bonus: 2_000,
            splash_milli_bonus: 1_000,
            los_bonus: 2,
            ..Default::default()
        },
        UnitKind::Bowman if techs.contains(&TechId::ImprovedBowman) => UnitUpgradeBonus {
            tier: 1,
            hp_bonus: 5,
            attack_bonus: 1,
            range_milli_bonus: 1_000,
            los_bonus: 1,
            ..Default::default()
        },
        UnitKind::Ballista if techs.contains(&TechId::Helepolis) => UnitUpgradeBonus {
            tier: 1,
            range_milli_bonus: 1_000,
            los_bonus: 1,
            cooldown: Some(30),
            ..Default::default()
        },
        UnitKind::FishingBoat if techs.contains(&TechId::FishingShip) => UnitUpgradeBonus {
            tier: 1,
            hp_bonus: 30,
            speed_milli_bonus: 30,
            carry_bonus: 10,
            ..Default::default()
        },
        UnitKind::TradeBoat if techs.contains(&TechId::MerchantShip) => UnitUpgradeBonus {
            tier: 1,
            hp_bonus: 50,
            speed_milli_bonus: 25,
            carry_bonus: 15,
            ..Default::default()
        },
        UnitKind::TransportShip if techs.contains(&TechId::HeavyTransport) => UnitUpgradeBonus {
            tier: 1,
            hp_bonus: 50,
            speed_milli_bonus: 18,
            los_bonus: 1,
            transport_bonus: 5,
            ..Default::default()
        },
        UnitKind::WarGalley if techs.contains(&TechId::WarGalleyUpgrade) => UnitUpgradeBonus {
            tier: 1,
            hp_bonus: 40,
            attack_bonus: 3,
            range_milli_bonus: 1_000,
            los_bonus: 2,
            cooldown: Some(34),
            ..Default::default()
        },
        UnitKind::HorseArcher if techs.contains(&TechId::HeavyHorseArcher) => UnitUpgradeBonus {
            tier: 1,
            hp_bonus: 30,
            attack_bonus: 1,
            speed_milli_bonus: 15,
            ..Default::default()
        },
        UnitKind::CatapultTrireme if techs.contains(&TechId::Juggernaut) => UnitUpgradeBonus {
            tier: 1,
            hp_bonus: 80,
            range_milli_bonus: 1_000,
            splash_milli_bonus: 500,
            los_bonus: 1,
            ..Default::default()
        },
        _ => UnitUpgradeBonus::default(),
    }
}

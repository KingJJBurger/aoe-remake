use super::{Age, BuildingKind, ResourceCost, TechId, TechStats};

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

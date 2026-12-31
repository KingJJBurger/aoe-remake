use super::*;
use crate::data::{
    ResourceCost, bonus_damage_vs_unit, building_stats, civ_allows_tech, civ_allows_unit,
    civ_building_cost, civ_unit_cost, damage_vs_building, resolve_class_damage, tech_stats,
    unit_armor_for_class, unit_attack_classes, unit_stats,
};
use crate::entity::UnitOrder;
use crate::research::{Research, ResearchStatus};
use crate::world::TrainingStatus;
use CivilizationId::{Carthaginian, Macedonian, Palmyran, Phoenician, Roman, Shang};
use UnitKind::{CamelRider, Chariot, Hoplite, Priest, Slinger, Villager, WarElephant};

#[test]
fn slinger_uses_stone_and_shields_but_not_infantry_or_archer_armor() {
    let mut w = research_world();
    let stats = unit_stats(Slinger);
    assert_eq!(stats.cost, ResourceCost::new(40, 0, 0, 10));
    assert_eq!(stats.max_hp, 25);
    for (steps, tech) in [None, Some(TechId::StoneMining), Some(TechId::Siegecraft)]
        .into_iter()
        .enumerate()
    {
        w.players.get_mut(&0).unwrap().techs.extend(tech);
        assert_eq!(w.effective_unit_attack(0, Slinger), 2 + steps as i32);
        assert_eq!(
            w.effective_unit_range(0, Slinger),
            Fixed::from_int(4 + steps as i32)
        );
    }
    assert_eq!(w.effective_unit_armor(0, Slinger, true), 2);
    w.players.get_mut(&0).unwrap().techs.extend(TechId::ALL);
    assert_eq!(w.effective_unit_attack(0, Slinger), 5);
    assert_eq!(w.effective_unit_armor(0, Slinger, true), 5);
    assert_eq!(w.effective_unit_armor(0, Slinger, false), 0);
    for civ in CivilizationId::ALL {
        assert_eq!(
            civ_allows_unit(civ, Slinger),
            !matches!(civ, CivilizationId::Assyrian | CivilizationId::Hittite)
        );
    }
}

#[test]
fn slinger_gets_seven_attack_only_against_walls_and_towers_before_armor() {
    for kind in [BuildingKind::WatchTower, BuildingKind::StoneWall] {
        assert_eq!(damage_vs_building(Slinger, kind, 2, false, false), 6);
        assert_eq!(damage_vs_building(Slinger, kind, 2, false, true), 5);
        assert_eq!(damage_vs_building(Slinger, kind, 5, true, true), 8);
        assert_eq!(
            damage_vs_building(UnitKind::Bowman, kind, 3, false, false),
            1
        );
    }
    assert_eq!(
        damage_vs_building(Slinger, BuildingKind::House, 2, false, false),
        2
    );
}

#[test]
fn counter_bonuses_match_damage_classes() {
    use UnitKind::{Bowman, Cavalry, ChariotArcher, ElephantArcher, HorseArcher, Scout, Swordsman};
    for (attacker, defender, bonus) in [
        (Slinger, Bowman, 2),
        (Slinger, ElephantArcher, 2),
        (Slinger, Slinger, 0),
        (CamelRider, Scout, 8),
        (CamelRider, Cavalry, 8),
        (CamelRider, HorseArcher, 8),
        (CamelRider, Chariot, 4),
        (CamelRider, ChariotArcher, 4),
        (CamelRider, Swordsman, 0),
        (Chariot, Priest, 7),
    ] {
        let raw = unit_stats(attacker).attack;
        let damage = resolve_class_damage(
            unit_attack_classes(attacker, raw, false),
            |cls| unit_armor_for_class(defender, cls, 0, 0),
            1,
            1,
        );
        assert_eq!(damage, raw + bonus, "{attacker:?} vs {defender:?}");
        assert_eq!(bonus_damage_vs_unit(attacker, defender), bonus);
    }
}

#[test]
fn iron_upgrades_obey_costs_prerequisites_and_switch() {
    let mut w = research_world();
    w.players.get_mut(&0).unwrap().age = Age::Iron;
    add_host(&mut w, BuildingKind::Stable, 90001);
    add_host(&mut w, BuildingKind::StoragePit, 90002);
    for (id, cost, prereqs) in [
        (
            TechId::ScytheChariot,
            ResourceCost::new(0, 1200, 800, 0),
            vec![TechId::Wheel, TechId::Nobility],
        ),
        (
            TechId::ArmoredElephant,
            ResourceCost::new(1000, 0, 1200, 0),
            vec![TechId::IronShield],
        ),
        (
            TechId::TowerShield,
            ResourceCost::new(250, 0, 400, 0),
            vec![TechId::IronShield],
        ),
    ] {
        let target = Research::Tech(id);
        assert_eq!(tech_stats(id).cost, cost);
        w.players.get_mut(&0).unwrap().techs.clear();
        for prerequisite in prereqs {
            assert_eq!(
                w.research_status(0, None, target),
                ResearchStatus::MissingTech
            );
            w.players.get_mut(&0).unwrap().techs.insert(prerequisite);
        }
        assert_eq!(w.research_status(0, None, target), ResearchStatus::Ready);
        w.ror_techs = false;
        assert_eq!(
            w.research_status(0, None, target),
            ResearchStatus::Unavailable
        );
        w.ror_techs = true;
    }
    w.players.get_mut(&0).unwrap().techs.extend([
        TechId::Wheel,
        TechId::Nobility,
        TechId::ScytheChariot,
        TechId::ArmoredElephant,
    ]);
    assert_eq!(w.effective_unit_max_hp(0, Chariot), 120);
    assert_eq!(w.effective_unit_attack(0, Chariot), 9);
    w.players.get_mut(&0).unwrap().techs.extend(TechId::ALL);
    assert_eq!(w.effective_unit_max_hp(0, WarElephant), 600);
    assert_eq!(w.effective_unit_attack(0, WarElephant), 18);
    assert_eq!(w.effective_unit_armor(0, WarElephant, false), 8);
    assert_eq!(w.effective_unit_armor(0, WarElephant, true), 1);
    assert_eq!(w.effective_unit_armor(0, Hoplite, true), 3);
    assert_eq!(w.effective_unit_armor(0, UnitKind::Bowman, true), 0);
    assert_eq!(
        damage_vs_building(WarElephant, BuildingKind::StoneWall, 18, true, false),
        98
    );
}

#[test]
fn expansion_civ_restrictions_and_full_tree() {
    for (civ, tech) in [
        (Roman, TechId::GuardTower),
        (Roman, TechId::Alchemy),
        (Roman, TechId::HeavyCavalry),
        (Carthaginian, TechId::Metallurgy),
        (Carthaginian, TechId::ScytheChariot),
        (Macedonian, TechId::Wheel),
        (Macedonian, TechId::Martyrdom),
        (Palmyran, TechId::Plow),
        (Palmyran, TechId::Logistics),
        (Palmyran, TechId::TowerShield),
    ] {
        assert!(!civ_allows_tech(civ, tech), "{civ:?} should lack {tech:?}");
    }
    assert!(civ_allows_tech(Roman, TechId::ScytheChariot));
    assert!(!civ_allows_unit(Roman, UnitKind::ChariotArcher));
    assert!(!civ_allows_unit(Carthaginian, UnitKind::CatapultTrireme));
    let mut w = research_world();
    add_host(&mut w, BuildingKind::Market, 90001);
    add_host(&mut w, BuildingKind::Temple, 90002);
    let p = w.players.get_mut(&0).unwrap();
    p.civ = Macedonian;
    p.age = Age::Iron;
    w.full_tech_tree = false;
    assert!(
        w.missing_build_requirement(0, BuildingKind::Temple)
            .is_some()
    );
    assert_eq!(
        w.training_status(0, 90002, Priest),
        TrainingStatus::Unavailable
    );
    w.full_tech_tree = true;
    assert_eq!(w.missing_build_requirement(0, BuildingKind::Temple), None);
    assert_eq!(w.training_status(0, 90002, Priest), TrainingStatus::Ready);
}

#[test]
fn civ_costs_stats_and_work_rates() {
    for (kind, percent) in [
        (BuildingKind::House, 85),
        (BuildingKind::WatchTower, 50),
        (BuildingKind::StoneWall, 100),
        (BuildingKind::Wonder, 100),
    ] {
        assert_eq!(
            civ_building_cost(Roman, kind),
            building_stats(kind).cost.scaled_pct(percent)
        );
    }
    assert_eq!(civ_unit_cost(Palmyran, Villager).food, 75);
    assert_eq!(civ_unit_cost(Shang, Villager).food, 40);
    let mut w = research_world();
    w.players.get_mut(&0).unwrap().civ = Carthaginian;
    for kind in [Hoplite, WarElephant, UnitKind::ElephantArcher] {
        assert_eq!(
            w.effective_unit_max_hp(0, kind),
            unit_stats(kind).max_hp * 125 / 100
        );
    }
    w.players.get_mut(&0).unwrap().civ = Macedonian;
    assert_eq!(w.effective_unit_armor(0, Hoplite, true), 2);
    assert_eq!(
        w.effective_unit_los(0, Villager),
        unit_stats(Villager).line_of_sight + 2
    );
    assert_eq!(
        w.effective_unit_los(0, Slinger),
        unit_stats(Slinger).line_of_sight
    );
    let mut worker = w.units.values().find(|u| u.owner == 0).unwrap().clone();
    for (civ, harvests) in [(Phoenician, 23), (Palmyran, 24)] {
        w.players.get_mut(&0).unwrap().civ = civ;
        let ticks: u16 = (0..harvests)
            .map(|_| w.gather_ticks_for(&mut worker, ResourceKind::Wood, false))
            .sum();
        assert_eq!(ticks, 20 * 8);
        assert_eq!(worker.gather_remainder, 0);
    }
    assert_eq!(w.effective_unit_speed(0, CamelRider).raw(), 156);
    assert_eq!(w.effective_unit_armor(0, Villager, false), 1);
}

#[test]
fn patched_shang_start_and_tribute_fee() {
    for expansion in [false, true] {
        let mut init = sample_8_player_init(1997, MapSize::Tiny);
        init.players.truncate(2);
        init.players[0].civ = Shang;
        init.ror_techs = expansion;
        let w = SimWorld::new(&init);
        assert_eq!(w.players[&0].food + 40, w.players[&1].food);
    }
    let mut w = research_world();
    w.players.get_mut(&0).unwrap().civ = Palmyran;
    let tribute = TurnCommand {
        player_id: 0,
        command: PlayerCommand::SendTribute {
            target_player: 1,
            resource: ResourceKind::Gold,
            amount: 100,
        },
    };
    let market = w.spawn_building(0, BuildingKind::Market, TileCoord::new(8, 8), false);
    let initial = w.players[&0].gold;
    w.apply_turn(std::slice::from_ref(&tribute));
    assert_eq!(w.players[&0].gold, initial);
    let market = w.buildings.get_mut(&market).unwrap();
    market.build_progress = market.build_required;
    for (full, expected) in [(false, 100), (true, 125)] {
        w.full_tech_tree = full;
        let before = w.players[&0].gold;
        w.apply_turn(std::slice::from_ref(&tribute));
        assert_eq!(before - w.players[&0].gold, expected);
    }
}

#[test]
fn sacrifice_revalidates_target_and_spends_only_one_priest() {
    let mut w = research_world();
    let worker = w.units.values().find(|u| u.owner == 0).unwrap();
    let (own, tile) = (worker.id, worker.pos.to_tile());
    let far = w.units.values().find(|u| u.owner == 1).unwrap().id;
    let priest = w.spawn_unit(0, Priest, tile);
    let spare = w.spawn_unit(0, Priest, tile);
    let enemy_priest = w.spawn_unit(1, Priest, tile);
    let target = w.spawn_unit(1, Villager, tile);
    let building = w.spawn_building(1, BuildingKind::House, tile, true);
    assert!(!w.can_sacrifice(0, priest, target));
    w.players
        .get_mut(&0)
        .unwrap()
        .techs
        .extend([TechId::Martyrdom, TechId::Monotheism]);
    w.ror_techs = false;
    assert!(!w.can_sacrifice(0, priest, target));
    w.ror_techs = true;
    for invalid in [enemy_priest, own, far, building, u32::MAX] {
        assert!(!w.can_sacrifice(0, priest, invalid));
    }
    assert!(!w.can_sacrifice(0, enemy_priest, target));
    assert!(!w.can_sacrifice(0, own, target));
    assert!(w.can_sacrifice(0, priest, target));
    w.apply_turn(&[priest, spare].map(|priest_id| TurnCommand {
        player_id: 0,
        command: PlayerCommand::SacrificePriest {
            priest_id,
            target_id: target,
        },
    }));
    assert!(!w.units.contains_key(&priest));
    assert!(w.units.contains_key(&spare));
    assert_eq!(w.units[&target].owner, 0);
    assert_eq!(w.players[&0].units_converted, 1);
    assert_eq!(w.players[&0].units_lost, 1);
}

#[test]
fn death_during_conversion_does_not_trigger_martyrdom() {
    let mut w = research_world();
    w.players
        .get_mut(&0)
        .unwrap()
        .techs
        .insert(TechId::Martyrdom);
    let tile = w
        .units
        .values()
        .find(|u| u.owner == 0)
        .unwrap()
        .pos
        .to_tile();
    let priest = w.spawn_unit(0, Priest, tile);
    let target_id = w.spawn_unit(1, Villager, tile);
    let attacker = w.spawn_unit(1, UnitKind::Clubman, tile);
    let source = w.units.get_mut(&priest).unwrap();
    source.hp = 1;
    source.order = UnitOrder::Convert {
        target_id,
        progress: 10,
    };
    let pos = source.pos;
    let attacker = w.units.get_mut(&attacker).unwrap();
    attacker.pos = pos;
    attacker.order = UnitOrder::Attack { target_id: priest };
    w.apply_turn(&[]);
    assert!(!w.units.contains_key(&priest));
    assert_eq!(w.units[&target_id].owner, 1);
}

#[test]
fn medicine_only_accelerates_healing() {
    let mut times = Vec::new();
    for medicine in [false, true] {
        let mut w = research_world();
        if medicine {
            w.players
                .get_mut(&0)
                .unwrap()
                .techs
                .insert(TechId::Medicine);
        }
        let worker = w.units.values().find(|u| u.owner == 0).unwrap();
        let (target_id, tile) = (worker.id, worker.pos.to_tile());
        let priest = w.spawn_unit(0, Priest, tile);
        w.units.get_mut(&target_id).unwrap().hp = 1;
        w.units.get_mut(&priest).unwrap().order = UnitOrder::Heal { target_id };
        w.apply_turn(&[]);
        assert_eq!(w.units[&target_id].hp, if medicine { 11 } else { 6 });
        let target_id = w.spawn_unit(1, Villager, tile);
        w.units.get_mut(&priest).unwrap().order = UnitOrder::Convert {
            target_id,
            progress: 0,
        };
        let duration = (1..=200)
            .find(|_| {
                w.apply_turn(&[]);
                w.units[&target_id].owner == 0
            })
            .unwrap();
        assert!(duration >= 80);
        times.push(duration);
    }
    assert_eq!(times[0], times[1]);
}

#[test]
fn palmyran_trade_doubles_return_cargo() {
    let yields = [CivilizationId::Greek, Palmyran].map(|civ| {
        let mut w = research_world();
        w.players.get_mut(&0).unwrap().civ = civ;
        let home_dock_id = w.spawn_building(0, BuildingKind::Dock, TileCoord::new(5, 5), true);
        let target_dock_id = w.spawn_building(1, BuildingKind::Dock, TileCoord::new(35, 5), true);
        let dest = w.buildings[&target_dock_id].center();
        let ship = w.spawn_unit(0, UnitKind::TradeBoat, dest.to_tile());
        let boat = w.units.get_mut(&ship).unwrap();
        boat.pos = dest;
        boat.order = UnitOrder::TradeDock {
            home_dock_id,
            target_dock_id,
            carrying_gold: 0,
            carrying_cargo: 20,
            going_to_target: true,
        };
        w.apply_turn(&[]);
        let UnitOrder::TradeDock {
            carrying_gold,
            going_to_target: false,
            ..
        } = w.units[&ship].order
        else {
            panic!("expected return trip")
        };
        carrying_gold
    });
    assert!(yields[0] > 0);
    assert_eq!(yields[1], 2 * yields[0]);
}

use super::*;

#[test]
fn age_requires_distinct_completed_types_and_finishes_on_last_tick() {
    use crate::ids::SoundId;
    use crate::research::{Research, ResearchStatus};
    let mut w = research_world();
    let tc = w.buildings.values().find(|b| b.owner == 0).unwrap().id;
    add_host(&mut w, BuildingKind::Granary, 90001);
    add_host(&mut w, BuildingKind::Granary, 90002);
    let advance = TurnCommand {
        player_id: 0,
        command: PlayerCommand::AdvanceAge { building_id: tc },
    };
    w.apply_turn(std::slice::from_ref(&advance));
    assert_eq!(w.players[&0].food, 5000);
    let second = w.buildings.get_mut(&90002).unwrap();
    second.kind = BuildingKind::Dock;
    second.build_progress = 0;
    assert!(!w.has_age_prereq_buildings(0, Age::Stone));
    let dock = w.buildings.get_mut(&90002).unwrap();
    dock.build_progress = dock.build_required;
    add_host(&mut w, BuildingKind::TownCenter, 90003);
    w.apply_turn(&[
        advance.clone(),
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::AdvanceAge { building_id: 90003 },
        },
    ]);
    assert_eq!(w.players[&0].food, 4500);
    assert!(w.buildings[&90003].research.is_none());
    assert_eq!(w.buildings[&tc].research.unwrap().remaining, 2399);
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::TrainUnit {
            building_id: tc,
            unit_kind: UnitKind::Villager,
        },
    }]);
    assert_eq!(w.buildings[&tc].train_queue, Vec::new());
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::CancelResearch { building_id: tc },
    }]);
    assert_eq!(w.players[&0].food, 5000);
    w.apply_turn(&[advance]);
    let mut w: SimWorld = serde_json::from_slice(&serde_json::to_vec(&w).unwrap()).unwrap();
    for _ in 0..2398 {
        w.apply_turn(&[]);
    }
    assert_eq!(w.players[&0].age, Age::Stone);
    assert_eq!(w.buildings[&tc].research.unwrap().remaining, 1);
    w.apply_turn(&[]);
    assert_eq!(w.players[&0].age, Age::Tool);
    assert_eq!(w.players[&0].tool_age_secs, Some(120));
    assert_eq!(
        w.recent_events
            .iter()
            .filter(|e| e.sound == SoundId::AgeAdvance)
            .count(),
        1
    );
    add_host(&mut w, BuildingKind::Market, 90004);
    add_host(&mut w, BuildingKind::WatchTower, 90005);
    assert!(!w.has_age_prereq_buildings(0, Age::Tool));
    add_host(&mut w, BuildingKind::Stable, 90006);
    assert_eq!(
        w.research_status(0, Some(tc), Research::Advance(Age::Bronze)),
        ResearchStatus::Ready
    );
    assert_eq!(Research::Advance(Age::Bronze).stats().seconds, 140);
    assert_eq!(Research::Advance(Age::Iron).stats().seconds, 160);
}

#[test]
fn research_deducts_once_obeys_chains_and_unlocks_construction() {
    use crate::research::{Research, ResearchStatus};
    let mut w = research_world();
    w.players.get_mut(&0).unwrap().age = Age::Iron;
    for id in [90001, 90002] {
        add_host(&mut w, BuildingKind::Granary, id);
    }
    let research = |building_id, tech| TurnCommand {
        player_id: 0,
        command: PlayerCommand::ResearchTech { building_id, tech },
    };
    w.apply_turn(&[
        research(90001, TechId::GuardTower),
        research(90001, TechId::WatchTower),
        research(90002, TechId::WatchTower),
        research(90001, TechId::SmallWall),
    ]);
    assert_eq!(w.players[&0].food, 4950);
    assert!(!w.players[&0].has_tech(TechId::GuardTower));
    assert!(
        w.missing_build_requirement(0, BuildingKind::WatchTower)
            .is_some()
    );
    assert_eq!(
        w.research_status(0, Some(90002), Research::Tech(TechId::WatchTower)),
        ResearchStatus::Running
    );
    for _ in 0..199 {
        w.apply_turn(&[]);
    }
    assert!(
        w.missing_build_requirement(0, BuildingKind::WatchTower)
            .is_none()
    );
    assert!(
        w.missing_build_requirement(0, BuildingKind::StoneWall)
            .is_some()
    );
    assert_eq!(
        w.research_status(0, Some(90001), Research::Tech(TechId::SentryTower)),
        ResearchStatus::Ready
    );
    for (i, &tech) in TechId::ALL.iter().enumerate() {
        let stats = crate::data::tech_stats(tech);
        assert_eq!(tech as usize, i);
        assert!(stats.seconds > 0 && stats.cost.total() > 0);
        for &req in stats.requires {
            assert!(crate::data::tech_stats(req).required_age <= stats.required_age);
        }
    }
}

#[test]
fn civilization_locks_and_full_tree_setting_are_independent() {
    use crate::data::{civ_allows_tech, civ_allows_unit, civ_unit_cost};
    use CivilizationId::*;
    assert!(!civ_allows_unit(Persian, UnitKind::Hoplite));
    assert!(!civ_allows_unit(Egyptian, UnitKind::Cavalry));
    assert!(civ_allows_unit(Egyptian, UnitKind::Chariot));
    assert!(!civ_allows_tech(Greek, TechId::Metallurgy));
    assert!(civ_allows_tech(Greek, TechId::Centurion));
    assert_eq!(civ_unit_cost(Choson, UnitKind::Priest).gold, 85);
    let mut init = sample_8_player_init(1997, MapSize::Tiny);
    init.players.truncate(2);
    init.starting_age = StartingAge::PostIron;
    init.full_tech_tree = true;
    let world = SimWorld::new(&init);
    assert_eq!(world.players[&0].techs.len(), TechId::ALL.len());
}

#[test]
fn phase_p1_unit_upgrades_civ_tech_tree_logistics_ruins_and_rubble() {
    let mut init = sample_8_player_init(1997, MapSize::Small);
    init.players.truncate(2);
    init.players[0].civ = CivilizationId::Macedonian;
    init.players[1].civ = CivilizationId::Roman;
    init.full_tech_tree = false;
    let mut world = SimWorld::new(&init);

    // 1. Ruins spawned on Standard map
    assert!(
        !world.ruins.is_empty(),
        "Standard map must spawn capturable Ancient Ruins"
    );

    // 2. Authentic 2-building Age-Up prerequisite: 0 Stone buildings -> AdvanceAge rejected!
    let tc0 = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .unwrap()
        .id;
    world.players.get_mut(&0).unwrap().food = 5000;
    world.players.get_mut(&0).unwrap().wood = 5000;
    world.players.get_mut(&0).unwrap().gold = 5000;
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::AdvanceAge { building_id: tc0 },
    }]);
    assert_eq!(
        world.players[&0].age,
        Age::Stone,
        "Advancing to Tool Age must require 2 completed Stone Age buildings!"
    );

    // 3. Civ tech-tree restriction: Macedonians cannot research Temple techs when full_tech_tree=false
    world.players.get_mut(&0).unwrap().age = Age::Iron;
    let p0_tile = world.buildings[&tc0].tile;
    let temple_id = 999_801;
    let mut temple = world.buildings[&tc0].clone();
    temple.id = temple_id;
    temple.kind = BuildingKind::Temple;
    temple.tile = TileCoord::new(p0_tile.x + 4, p0_tile.y);
    world.buildings.insert(temple_id, temple);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ResearchTech {
            building_id: temple_id,
            tech: TechId::Monotheism,
        },
    }]);
    assert!(
        !world.players[&0].has_tech(TechId::Monotheism),
        "Macedonians must be blocked from Temple techs when full_tech_tree=false!"
    );

    // 4. Unit Upgrade Line: Roman Swordsman -> Broad -> Long -> Legion retroactively boosts HP & display name!
    let p1 = world.players.get_mut(&1).unwrap();
    p1.age = Age::Iron;
    p1.techs.extend([
        TechId::Axe,
        TechId::ShortSword,
        TechId::BroadSwordsman,
        TechId::LongSwordsman,
        TechId::Fanaticism,
    ]);
    p1.food = 5000;
    p1.gold = 5000;
    p1.wood = 5000;
    let tc1 = world
        .buildings
        .values()
        .find(|b| b.owner == 1 && b.kind == BuildingKind::TownCenter)
        .unwrap()
        .clone();
    let mut bar1 = tc1.clone();
    bar1.id = 999_802;
    bar1.kind = BuildingKind::Barracks;
    bar1.tile = TileCoord::new(tc1.tile.x + 4, tc1.tile.y);
    world.buildings.insert(bar1.id, bar1.clone());
    let mut gov1 = tc1.clone();
    gov1.id = 999_803;
    gov1.kind = BuildingKind::GovernmentCenter;
    gov1.tile = TileCoord::new(tc1.tile.x - 4, tc1.tile.y);
    world.buildings.insert(gov1.id, gov1.clone());

    let base_pop = world.player_population(1);
    world.apply_turn(&[
        TurnCommand {
            player_id: 1,
            command: PlayerCommand::TrainUnit {
                building_id: bar1.id,
                unit_kind: UnitKind::Swordsman,
            },
        },
        TurnCommand {
            player_id: 1,
            command: PlayerCommand::TrainUnit {
                building_id: bar1.id,
                unit_kind: UnitKind::Swordsman,
            },
        },
    ]);
    // Research Logistics (requires extended_techs=true) -> 2 barracks units should only cost 1 pop!
    world.extended_techs = true;
    world.apply_turn(&[TurnCommand {
        player_id: 1,
        command: PlayerCommand::ResearchTech {
            building_id: gov1.id,
            tech: TechId::Logistics,
        },
    }]);
    for _ in 0..(crate::data::tech_stats(TechId::Logistics).seconds * 20
        / u16::from(world.ticks_per_turn))
    {
        world.apply_turn(&[]);
    }
    assert_eq!(
        world.player_population(1),
        base_pop + 1,
        "Logistics must make 2 Barracks units occupy only 1 population!"
    );

    // Research Legion -> Swordsman upgrades retroactively to Legion (160 HP, display_name = Legionär)!
    let sw_id = 999_805;
    let mut sw = world.units.values().find(|u| u.owner == 1).unwrap().clone();
    sw.id = sw_id;
    sw.kind = UnitKind::Swordsman;
    sw.hp = 75;
    sw.max_hp = 75;
    world.units.insert(sw_id, sw);
    world.apply_turn(&[TurnCommand {
        player_id: 1,
        command: PlayerCommand::ResearchTech {
            building_id: bar1.id,
            tech: TechId::Legion,
        },
    }]);
    for _ in
        0..(crate::data::tech_stats(TechId::Legion).seconds * 20 / u16::from(world.ticks_per_turn))
    {
        world.apply_turn(&[]);
    }
    assert!(
        world.units[&sw_id].max_hp >= 160,
        "Researching Legion must retroactively upgrade Swordsman max_hp to 160!"
    );
    let snap = world.render_snapshot();
    let sw_snap = snap.units.iter().find(|u| u.id == sw_id).unwrap();
    assert_eq!(sw_snap.display_name, "Legionär");
    assert_eq!(sw_snap.unit_tier_key, "unit.swordsman.legion");
    assert_eq!(sw_snap.upgrade_tier, 3);
    // Semantic building prerequisite keys stay locale-independent.
    let fresh = research_world();
    assert_eq!(
        fresh.missing_build_requirement_key(0, BuildingKind::WatchTower),
        Some("tech:WatchTower")
    );
    assert_eq!(
        fresh.missing_build_requirement_key(0, BuildingKind::StoneWall),
        Some("tech:SmallWall")
    );
    assert_eq!(
        fresh.missing_build_requirement_key(0, BuildingKind::Market),
        Some("bldg:Granary")
    );
}

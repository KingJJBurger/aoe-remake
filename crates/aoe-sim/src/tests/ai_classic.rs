use super::*;

#[test]
fn classic_personalities_respect_garrison_limits_and_spacing() {
    use crate::skirmish::{BuildOrder, Personality};
    let mut order = BuildOrder {
        name: "profile-test".into(),
        sites: vec![],
        personality: Some(Personality {
            attack_groups: 2,
            attack_min: 4,
            attack_max: 7,
            separation: 30,
            defend_groups: 1,
            defend_min: 3,
            ..Default::default()
        }),
        last_attack: None,
        buildings: vec![],
        units: vec![],
        techs: vec![],
        ..Default::default()
    };
    assert_eq!(order.raid_size(6, 0, 0, 4), 0);
    assert_eq!(order.raid_size(7, 0, 0, 4), 4);
    assert_eq!(order.raid_size(22, 0, 0, 4), 7);
    assert_eq!(order.raid_size(22, 11, 0, 4), 0);
    order.last_attack = Some(20);
    assert_eq!(order.raid_size(22, 0, 619, 4), 0);
    assert_eq!(order.raid_size(22, 0, 620, 4), 7);
    order.personality.as_mut().unwrap().attack_groups = 0;
    assert_eq!(order.raid_size(22, 0, 900, 4), 0);
}

#[test]
#[ignore = "requires the local CD extraction and simulates 30 game minutes"]
fn classic_cd_economy_playtest() {
    use crate::skirmish::{AiController, LocalSetup, OrderCatalog};
    let file = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../godot-client/assets/themes/original/classic/orders.json");
    let catalog: OrderCatalog = serde_json::from_slice(&std::fs::read(file).unwrap()).unwrap();
    let mut init = sample_8_player_init(1997, MapSize::Tiny);
    init.players.truncate(2);
    init.map_generator = MapGeneratorStyle::Original1997;
    init.players[1].civ = CivilizationId::Egyptian;
    init.players[1].is_ai = true;
    init.players[1].ai_difficulty = AiDifficulty::Hard;
    let mut setup = LocalSetup::default();
    let mut plan = catalog[&CivilizationId::Egyptian][0].clone();
    plan.personality = Some(crate::skirmish::Personality::default());
    assert_eq!(plan.sites.len(), 125);
    setup.controllers.insert(1, AiController::Classic(plan));
    let mut world = SimWorld::new_local(&init, &setup);
    for minute in 1..=30 {
        for _ in 0..600 {
            world.apply_turn(&[]);
        }
        let p = &world.players[&1];
        if minute % 5 == 0 {
            println!(
                "{minute} min: {:?}, food={}, wood={}, gold={}, pop={}",
                p.age,
                p.food,
                p.wood,
                p.gold,
                world.player_population(1)
            );
        }
    }
    assert_eq!(world.players[&1].age, Age::Iron);
}

#[test]
fn replacement_builder_resumes_abandoned_construction_once() {
    let mut world = research_world();
    world.set_player_ai(0, true);
    add_host(&mut world, BuildingKind::House, 90004);
    world.buildings.get_mut(&90004).unwrap().build_progress = 0;
    let repair = |world: &SimWorld| {
        crate::ai::compute_ai_commands(world, 0)
            .into_iter()
            .find(|cmd| {
                matches!(
                    cmd.command,
                    PlayerCommand::RepairBuilding {
                        building_id: 90004,
                        ..
                    }
                )
            })
    };
    let command = repair(&world).expect("A villager must resume the abandoned house");
    if let PlayerCommand::RepairBuilding {
        builder_ids,
        building_id,
        ..
    } = command.command
    {
        assert_eq!(builder_ids.len(), 1);
        world.units.get_mut(&builder_ids[0]).unwrap().order =
            crate::entity::UnitOrder::Build { building_id };
    }
    assert!(repair(&world).is_none());
}

#[test]
fn classic_plan_drives_production_and_survives_save_restore() {
    use crate::skirmish::{AiController, BuildOrder};
    let mut world = research_world();
    world.set_player_ai(0, true);
    let mut plan = BuildOrder {
        name: "test".into(),
        sites: vec![],
        personality: None,
        last_attack: None,
        buildings: vec![(0, BuildingKind::Barracks, 1)],
        units: vec![(0, BuildingKind::Barracks, UnitKind::Clubman, 2)],
        techs: vec![],
        ..Default::default()
    };
    add_host(&mut world, BuildingKind::Barracks, 90004);
    let before = world.state_hash();
    world
        .controllers
        .insert(0, AiController::Classic(plan.clone()));
    assert_ne!(before, world.state_hash());
    let commands = crate::ai::compute_ai_commands(&world, 0);
    assert!(commands.iter().any(|c| matches!(
        c.command,
        PlayerCommand::TrainUnit {
            building_id: 90004,
            unit_kind: UnitKind::Clubman
        }
    )));
    plan.units[0].0 = 3;
    world.controllers.insert(0, AiController::Classic(plan));
    let loaded: SimWorld = serde_json::from_slice(&serde_json::to_vec(&world).unwrap()).unwrap();
    assert_eq!(world.state_hash(), loaded.state_hash());
    assert!(
        !crate::ai::compute_ai_commands(&loaded, 0)
            .iter()
            .any(|c| matches!(
                c.command,
                PlayerCommand::TrainUnit {
                    building_id: 90004,
                    ..
                }
            ))
    );
}

#[test]
fn skirmish_ai_gathers_builds_and_trains_deterministically() {
    let init = MatchInit {
        match_id: "ai-test".to_string(),
        seed: 999,
        map_size: MapSize::Tiny,
        map_type: MapType::Highland,
        pop_limit: 50,
        starting_age: StartingAge::Stone,
        starting_resources: StartingResources::Default,
        victory: VictoryCondition::Standard,
        reveal_map: RevealMap::Normal,
        game_speed: GameSpeed::Normal,
        full_tech_tree: false,
        cheats_enabled: true,
        auto_reseed_allowed: true,
        map_generator: MapGeneratorStyle::ModernNoise,
        fixed_positions: false,
        extended_techs: true,
        ror_techs: true,
        custom_techs: true,
        ticks_per_turn: 2,
        turn_delay: 0,
        players: vec![
            MatchPlayerConfig {
                player_id: 0,
                user_id: 1,
                username: "Human".to_string(),
                color: PlayerColor::Blue,
                team: 1,
                civ: CivilizationId::Roman,
                is_ai: false,
                ai_difficulty: AiDifficulty::Moderate,
            },
            MatchPlayerConfig {
                player_id: 1,
                user_id: 2,
                username: "AI_Bot".to_string(),
                color: PlayerColor::Red,
                team: 2,
                civ: CivilizationId::Greek,
                is_ai: true,
                ai_difficulty: AiDifficulty::Hard,
            },
        ],
    };

    let mut world = SimWorld::new(&init);
    for _ in 0..300 {
        world.apply_turn(&[]);
    }

    assert!(world.players[&1].resources_gathered > 0);
    let ai_buildings = world.buildings.values().filter(|b| b.owner == 1).count();
    assert!(
        ai_buildings >= 2,
        "expected AI to construct buildings, got {ai_buildings}"
    );
}

#[test]
fn easiest_ai_respects_early_grace_period() {
    let mut init = sample_8_player_init(9001, MapSize::Small);
    init.players.truncate(2);
    init.players[1].is_ai = true;
    init.players[1].ai_difficulty = AiDifficulty::Easiest;
    let mut world = SimWorld::new(&init);

    // Simulate 1000 turns (~100 game seconds, well below Easiest's 4-min Barracks grace period)
    for _ in 0..1000 {
        world.apply_turn(&[]);
    }
    let ai_barracks = world
        .buildings
        .values()
        .filter(|b| b.owner == 1 && b.kind == BuildingKind::Barracks)
        .count();
    assert_eq!(
        ai_barracks, 0,
        "Easiest AI should not rush Barracks in the first 100 seconds!"
    );
    // Should still have gathered resources peacefully
    assert!(world.players[&1].resources_gathered > 0);
}

#[test]
fn phase_p2_wildlife_cliffs_and_civ_ai_personalities() {
    let mut init = sample_8_player_init(77_002, MapSize::Medium);
    init.map_type = MapType::Coastal;
    init.players.truncate(2);
    init.players[0].civ = CivilizationId::Egyptian;
    init.players[0].is_ai = true;
    init.players[0].ai_difficulty = AiDifficulty::Hard;
    init.players[1].civ = CivilizationId::Greek;
    init.players[1].is_ai = true;
    init.players[1].ai_difficulty = AiDifficulty::Hard;
    let mut world = SimWorld::new(&init);
    // 1. Impassable cliffs generated & marked blocked
    assert!(
        !world.map.cliffs.is_empty(),
        "Map should generate impassable tactical cliff formations"
    );
    for &ct in &world.map.cliffs {
        assert!(
            !world.map.is_walkable(ct),
            "Cliff tile {ct:?} must be impassable!"
        );
    }

    // 2. Crocodile predator aggros nearby unit & deals damage
    let u0_id = world.units.values().find(|u| u.owner == 0).unwrap().id;
    let u0_tile = world.units[&u0_id].pos.to_tile();
    let croc_tile = world
        .map
        .nearest_walkable(TileCoord::new(u0_tile.x + 2, u0_tile.y), 6)
        .unwrap();
    let croc_id = world
        .spawn_resource(
            ResourceKind::Food,
            crate::ids::SpriteId::ResourceCrocodile,
            croc_tile,
            0,
            true,
            None,
        )
        .expect("spawn crocodile");
    assert_eq!(world.resources[&croc_id].max_hp, 25);
    assert!(world.resources[&croc_id].alive);
    let hp_before = world.units[&u0_id].hp;
    for _ in 0..45 {
        world.apply_turn(&[]);
    }
    let injured_or_killed = world.units.get(&u0_id).is_none_or(|u| u.hp < hp_before);
    assert!(
        injured_or_killed,
        "Coastal Crocodile must proactively hunt & bite nearby units!"
    );

    // 3. Snapshot exposes cliffs & distinct civs (for 4 architecture styles)
    let snap = world.render_snapshot();
    assert_ne!(snap.cliffs, Vec::new());
    assert_eq!(snap.players[0].civ, CivilizationId::Egyptian);
    assert_eq!(snap.players[1].civ, CivilizationId::Greek);
}

#[test]
fn full_per_parameters_and_ai_batch_steps_work_deterministically() {
    use crate::skirmish::{AiController, BuildOrder, BuildStep, Personality};

    let aggres2 = Personality {
        name: "AGGRES_2".into(),
        cap_civ_builders: Some(2),
        attack_groups: 2,
        attack_min: 4,
        attack_max: 7,
        separation: 30,
        enemy_sighted_response_pct: Some(50),
        enemy_sighted_response_dist: Some(75),
        attack_response_separation: Some(30),
        lock_attack_and_response: Some(1),
        unit_health_retreat_pct: Some(90),
        target_eval_distance: Some(1),
        target_eval_hp: Some(1),
        target_eval_damage: Some(10),
        scaling_frequency: Some(5),
        scale_min_attack: Some(1),
        scale_max_attack: Some(2),
        ..Default::default()
    };
    assert_eq!(aggres2.builder_cap(), 2);
    assert_eq!(aggres2.unit_retreat_remaining_hp_pct(0), Some(10));
    assert_eq!(aggres2.effective_attack_bounds(0), (4, 7));
    // After 10 minutes (2 scaling steps of 5 min): min 4+2=6, max 7+4=11
    assert_eq!(aggres2.effective_attack_bounds(10 * 60 * 20), (6, 11));
    assert_eq!(aggres2.sighted_response_count(10, 40, 1000, None, None), 5);
    assert_eq!(aggres2.sighted_response_count(10, 90, 1000, None, None), 0);
    // Lock attack & response blocks response within separation window
    assert_eq!(
        aggres2.sighted_response_count(10, 40, 1000, None, Some(800)),
        0
    );
    // High damage target beats low damage target at similar distance when SN 79 = 10
    let high_dmg = aggres2.score_target(20, 100, 100, 12, 5, 0, 100, 1);
    let low_dmg = aggres2.score_target(20, 100, 100, 0, 0, 0, 100, 2);
    assert!(high_dmg > low_dmg);

    // Verify `.AI` `T` batch training (`batch = 2`) queues across 2 Barracks in a single AI turn
    let mut world = research_world();
    world.set_player_ai(0, true);
    add_host(&mut world, BuildingKind::Barracks, 91001);
    add_host(&mut world, BuildingKind::Barracks, 91002);
    let plan = BuildOrder {
        name: "batch-test".into(),
        personality: Some(aggres2),
        steps: vec![BuildStep::Train {
            phase: 0,
            building: BuildingKind::Barracks,
            unit: UnitKind::Clubman,
            target: 4,
            batch: 2,
        }],
        ..Default::default()
    };
    world.controllers.insert(0, AiController::Classic(plan));
    let cmds = crate::ai::compute_ai_commands(&world, 0);
    let trained = cmds
        .iter()
        .filter(|tc| {
            matches!(
                tc.command,
                PlayerCommand::TrainUnit {
                    unit_kind: UnitKind::Clubman,
                    ..
                }
            )
        })
        .count();
    assert_eq!(
        trained, 2,
        "T-step with batch=2 should train from both idle Barracks"
    );
}

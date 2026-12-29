mod ai_classic;
mod combat;
mod economy;
mod fog_placement;
mod research;
use aoe_protocol::lobby::{
    AiDifficulty, CivilizationId, GameSpeed, MapGeneratorStyle, MapSize, MapType, PlayerColor,
    RevealMap, StartingAge, StartingResources, VictoryCondition,
};
use aoe_protocol::sim_types::{
    Age, BuildingKind, DiplomaticStance, MatchInit, MatchPlayerConfig, PlayerCommand, ResourceKind,
    TechId, TileCoord, TurnCommand, UnitKind, UnitStance,
};

use crate::fixed::{Fixed, FixedVec2, isqrt_u128};
use crate::fog::{FOG_EXPLORED, FOG_UNEXPLORED, FOG_VISIBLE};
use crate::world::SimWorld;

fn sample_8_player_init(seed: u64, map_size: MapSize) -> MatchInit {
    let players = (0u8..8)
        .map(|i| MatchPlayerConfig {
            player_id: i,
            user_id: i64::from(i) + 1,
            username: format!("Player{}", i + 1),
            color: PlayerColor::ALL[usize::from(i)],
            team: i + 1,
            civ: CivilizationId::Greek,
            is_ai: false,
            ai_difficulty: AiDifficulty::Moderate,
        })
        .collect();

    MatchInit {
        match_id: "test-match-8p".to_string(),
        seed,
        map_size,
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
        turn_delay: 2,
        players,
    }
}

fn research_world() -> SimWorld {
    let mut init = sample_8_player_init(1997, MapSize::Tiny);
    init.players.truncate(2);
    init.ticks_per_turn = 1;
    init.full_tech_tree = true;
    let mut world = SimWorld::new(&init);
    let player = world.players.get_mut(&0).unwrap();
    player.food = 5000;
    player.gold = 5000;
    player.wood = 5000;
    player.stone = 5000;
    world
}

fn add_host(w: &mut SimWorld, kind: BuildingKind, id: u32) {
    let mut host = w.buildings.values().find(|b| b.owner == 0).unwrap().clone();
    host.id = id;
    host.kind = kind;
    host.research = None;
    host.tile = TileCoord::new(8, 8);
    w.buildings.insert(id, host);
}

#[test]
fn scenario_rules_fire_once_per_player_and_keep_progress_on_load() {
    use crate::skirmish::{Condition, Effect, Trigger};
    let mut world = research_world();
    let initial_hash = world.state_hash();
    let bonus = Trigger {
        slot: 0,
        condition: Condition::Seconds,
        threshold: 1,
        effect: Effect::Wood,
        amount: 123,
        fired: 0,
    };
    world.scenario_triggers.push(bonus);
    world.scenario_triggers.push(Trigger {
        slot: 2,
        condition: Condition::Wood,
        threshold: 10,
        effect: Effect::Victory,
        ..bonus
    });
    assert_ne!(world.state_hash(), initial_hash);
    let start = world.players[&1].wood;
    world.tick = 18;
    world.apply_turn(&[]);
    assert_eq!(world.players[&1].wood, start);
    world.apply_turn(&[]);
    assert_eq!(world.players[&1].wood, start + 123);
    assert_eq!(world.players[&0].wood, 5123);
    assert_eq!(world.scenario_triggers[0].fired, 3);
    assert!(!world.finished);
    let mut saved: SimWorld = serde_json::from_slice(&serde_json::to_vec(&world).unwrap()).unwrap();
    assert_eq!(saved.state_hash(), world.state_hash());
    saved.players.get_mut(&0).unwrap().wood_gathered = 10;
    saved.apply_turn(&[]);
    assert!(!saved.finished);
    assert_eq!(saved.players[&1].wood, start + 123);
    saved.players.get_mut(&1).unwrap().wood_gathered = 10;
    saved.apply_turn(&[]);
    assert_eq!(saved.winner_team, Some(2));
}

#[test]
fn scenario_goal_counts_only_gathered_stock_and_survives_saves() {
    use crate::skirmish::Goal;
    let mut world = research_world();
    world.scenario_goal = Goal::Gold;
    assert_eq!(world.scenario_goal.winner(&world), None);
    world.players.get_mut(&1).unwrap().gold_gathered = 2000;
    let mut restored: SimWorld =
        serde_json::from_slice(&serde_json::to_vec(&world).unwrap()).unwrap();
    restored.apply_turn(&[]);
    assert!(restored.finished);
    assert_eq!(restored.winner_team, Some(2));
    restored.players.get_mut(&1).unwrap().defeated = true;
    assert_eq!(restored.scenario_goal.winner(&restored), None);
}

#[test]
fn forests_are_distributed_across_the_map() {
    use crate::ids::SpriteId;
    for style in [
        MapGeneratorStyle::Original1997,
        MapGeneratorStyle::ModernNoise,
    ] {
        for seed in [1997, 42, 9191] {
            let mut init = sample_8_player_init(seed, MapSize::XlArena);
            init.map_generator = style;
            init.map_type = MapType::HillCountry;
            init.players.truncate(2);
            let world = SimWorld::new(&init);
            let mut quadrants = [0; 4];
            for tree in world
                .resources
                .values()
                .filter(|r| r.sprite == SpriteId::ResourceTree)
            {
                let right = tree.tile.x >= i32::from(world.map.width) / 2;
                let bottom = tree.tile.y >= i32::from(world.map.height) / 2;
                quadrants[usize::from(right) + 2 * usize::from(bottom)] += 1;
            }
            println!("{style:?} seed {seed}: {quadrants:?}");
            assert!(
                quadrants.iter().all(|&n| n > 100),
                "{style:?}: {quadrants:?}"
            );
        }
    }
}

#[test]
fn fixed_point_and_isqrt_accuracy() {
    assert_eq!(isqrt_u128(0), 0);
    assert_eq!(isqrt_u128(1_000_000), 1000);
    let a = FixedVec2::tile_center(TileCoord::new(0, 0));
    let b = FixedVec2::tile_center(TileCoord::new(3, 4));
    assert_eq!(a.distance(b), Fixed::from_int(5));
}

#[test]
fn eight_player_xl_map_determinism_lockstep_parity() {
    let init = sample_8_player_init(0xDEAD_BEEF_1997, MapSize::XlArena);
    let mut world_a = SimWorld::new(&init);
    let mut world_b = SimWorld::new(&init);

    assert_eq!(world_a.map.width, 256);
    assert_eq!(world_a.map.height, 256);
    assert_eq!(world_a.players.len(), 8);
    assert_eq!(world_a.state_hash(), world_b.state_hash());

    let mut p0_units: Vec<u32> = world_a
        .units
        .values()
        .filter(|u| u.owner == 0)
        .map(|u| u.id)
        .collect();
    let first_food_id = world_a
        .resources
        .values()
        .find(|r| r.kind == ResourceKind::Food)
        .expect("food node")
        .id;

    let p0_v0 = p0_units.remove(0);
    let turn0_cmds = vec![
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::GatherResource {
                unit_ids: vec![p0_v0],
                resource_id: first_food_id,
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::MoveUnits {
                unit_ids: p0_units,
                target: TileCoord::new(128, 110),
            },
        },
    ];

    world_a.apply_turn(&turn0_cmds);
    world_b.apply_turn(&turn0_cmds);
    assert_eq!(world_a.state_hash(), world_b.state_hash());

    for _ in 0..200 {
        world_a.apply_turn(&[]);
        world_b.apply_turn(&[]);
        assert_eq!(world_a.state_hash(), world_b.state_hash());
    }

    assert!(world_a.players[&0].resources_gathered >= 10);
}

#[test]
fn custom_match_settings_post_iron_deathmatch_all_map_types() {
    for map_type in [
        MapType::Highland,
        MapType::Inland,
        MapType::Coastal,
        MapType::Continental,
        MapType::Mediterranean,
        MapType::Islands,
        MapType::Rivers,
        MapType::HillCountry,
        MapType::Narrows,
    ] {
        let mut init = sample_8_player_init(1997, MapSize::Tiny);
        init.map_type = map_type;
        init.starting_age = StartingAge::PostIron;
        init.starting_resources = StartingResources::Deathmatch;
        let world = SimWorld::new(&init);
        assert_eq!(world.players[&0].age, Age::Iron);
        assert_eq!(world.players[&0].food, 20_000);
        for tech in TechId::ALL {
            let player = &world.players[&0];
            assert_eq!(
                player.has_tech(tech),
                init.full_tech_tree || crate::data::civ_allows_tech(player.civ, tech)
            );
        }
    }

    // Verify multi-noise + ridged river generator produces genuinely distinct maps for
    // different seeds while remaining 100% deterministic for identical seeds.
    let mut init_a = sample_8_player_init(1001, MapSize::Small);
    init_a.map_type = MapType::Rivers;
    let mut init_b = sample_8_player_init(2002, MapSize::Small);
    init_b.map_type = MapType::Rivers;
    let wa1 = SimWorld::new(&init_a);
    let wa2 = SimWorld::new(&init_a);
    let wb = SimWorld::new(&init_b);
    assert_eq!(wa1.state_hash(), wa2.state_hash());
    assert_ne!(wa1.map.tiles, wb.map.tiles);
    assert_ne!(wa1.state_hash(), wb.state_hash());
    assert!(
        wa1.map.tiles.contains(&crate::ids::TileTypeId::Water),
        "Rivers map should contain water channels"
    );
    assert!(
        wa1.map.tiles.contains(&crate::ids::TileTypeId::Shallows),
        "Rivers map should contain natural Shallows fords"
    );

    // Verify Binnenland (Inland) is predominantly walkable land with occasional small ponds.
    let mut init_inland = sample_8_player_init(3003, MapSize::Small);
    init_inland.map_type = MapType::Inland;
    let w_inland = SimWorld::new(&init_inland);
    let walkable = w_inland
        .map
        .tiles
        .iter()
        .filter(|t| t.is_walkable())
        .count();
    assert!(
        walkable * 100 / w_inland.map.tiles.len() >= 85,
        "Binnenland should be predominantly walkable land, got {}%",
        walkable * 100 / w_inland.map.tiles.len()
    );
}

#[test]
fn civ_bonuses_diplomacy_tribute_and_stances_work() {
    let mut init = sample_8_player_init(555, MapSize::Tiny);
    init.players.truncate(2);
    init.players[0].civ = CivilizationId::Shang;
    init.players[1].civ = CivilizationId::Roman;
    init.starting_resources = StartingResources::High;
    let mut world = SimWorld::new(&init);

    // Shang villager discount: 35 Food instead of 50!
    let tc_id = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .expect("tc")
        .id;
    let food_before = world.players[&0].food;
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::TrainUnit {
            building_id: tc_id,
            unit_kind: UnitKind::Villager,
        },
    }]);
    assert_eq!(food_before - world.players[&0].food, 35);

    // Cancel training refunds 35 Food cleanly
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::CancelTrain {
            building_id: tc_id,
            queue_index: 0,
        },
    }]);
    assert_eq!(world.players[&0].food, food_before);

    // Diplomacy & Tribute
    assert!(world.are_enemies(0, 1));
    let p1_gold_before = world.players[&1].gold;
    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::SetDiplomacy {
                target_player: 1,
                stance: DiplomaticStance::Ally,
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::SendTribute {
                target_player: 1,
                resource: ResourceKind::Gold,
                amount: 200,
            },
        },
    ]);
    assert!(!world.are_enemies(0, 1));
    assert_eq!(world.players[&1].gold, p1_gold_before + 200);

    // Stance change & DeleteEntities (spawns decaying Corpse!)
    let uid = world.units.values().find(|u| u.owner == 0).unwrap().id;
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::SetUnitStance {
            unit_ids: vec![uid],
            stance: UnitStance::StandGround,
        },
    }]);
    assert_eq!(world.units[&uid].stance, UnitStance::StandGround);

    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::DeleteEntities {
            entity_ids: vec![uid],
        },
    }]);
    assert!(!world.units.contains_key(&uid));
    assert_eq!(world.corpses.len(), 1);
}

#[test]
fn resign_ends_two_player_match_and_produces_summary() {
    let init = MatchInit {
        match_id: "duel-1".to_string(),
        seed: 7,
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
        turn_delay: 2,
        players: vec![
            MatchPlayerConfig {
                player_id: 0,
                user_id: 10,
                username: "Alice".to_string(),
                color: PlayerColor::Blue,
                team: 1,
                civ: CivilizationId::Roman,
                is_ai: false,
                ai_difficulty: AiDifficulty::Moderate,
            },
            MatchPlayerConfig {
                player_id: 1,
                user_id: 20,
                username: "Bob".to_string(),
                color: PlayerColor::Red,
                team: 2,
                civ: CivilizationId::Greek,
                is_ai: false,
                ai_difficulty: AiDifficulty::Moderate,
            },
        ],
    };

    let mut world = SimWorld::new(&init);
    assert!(!world.finished);

    world.apply_turn(&[TurnCommand {
        player_id: 1,
        command: PlayerCommand::Resign,
    }]);

    assert!(world.finished);
    assert_eq!(world.winner_team, Some(1));
    let summary = world.match_summary();
    assert_eq!(summary.winner_team, Some(1));
    assert!(
        summary
            .players
            .iter()
            .find(|p| p.player_id == 0)
            .unwrap()
            .won
    );
    assert!(
        !summary
            .players
            .iter()
            .find(|p| p.player_id == 1)
            .unwrap()
            .won
    );
}

#[test]
fn original_and_modern_cheats_work_and_record_audit_log_in_summary() {
    let mut init = sample_8_player_init(1997, MapSize::Tiny);
    init.players.truncate(2);
    init.cheats_enabled = true;
    let mut world = SimWorld::new(&init);

    let food_before = world.players[&0].food;
    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TriggerCheat {
                code: "pepperoni pizza".to_string(),
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TriggerCheat {
                code: "BIGDADDY".to_string(),
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TriggerCheat {
                code: "PHOTON MAN".to_string(),
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TriggerCheat {
                code: "AGEUP".to_string(),
            },
        },
    ]);

    assert_eq!(world.players[&0].food, food_before + 1000);
    assert_eq!(world.players[&0].age, Age::Tool);
    assert!(world.units.values().any(|u| u.kind == UnitKind::BigDaddy));
    assert!(world.units.values().any(|u| u.kind == UnitKind::PhotonMan));

    let summary = world.match_summary();
    assert_eq!(summary.cheats_used.len(), 4);
    assert_eq!(summary.cheats_used[0].code, "PEPPERONI PIZZA");
    assert_eq!(summary.cheats_used[0].category, "Original 1997");
    assert_eq!(summary.cheats_used[3].code, "AGEUP");
    assert_eq!(summary.cheats_used[3].category, "Modern");
    assert_eq!(summary.players[0].cheats_count, 4);
}

#[test]
fn full_match_playtest_economy_auto_farm_ageup_ai_cheats_and_conquest() {
    let mut init = sample_8_player_init(202_603, MapSize::Small);
    init.map_type = MapType::HillCountry;
    init.players.truncate(2);
    init.players[1].is_ai = true;
    init.players[1].ai_difficulty = AiDifficulty::Moderate;
    init.cheats_enabled = true;
    let mut world = SimWorld::new(&init);

    let tc0 = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .expect("p0 TC")
        .clone();
    let vils0: Vec<u32> = world
        .units
        .values()
        .filter(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .map(|u| u.id)
        .collect();
    assert_eq!(vils0.len(), 3);

    // Find nearby berries, trees, and valid building tiles
    let find_nearest_res = |w: &SimWorld, kind: ResourceKind| -> u32 {
        w.resources
            .values()
            .filter(|r| r.kind == kind && r.remaining > 0)
            .min_by_key(|r| (r.tile.x - tc0.tile.x).abs() + (r.tile.y - tc0.tile.y).abs())
            .expect("resource near base")
            .id
    };
    let find_build_tile = |w: &SimWorld, kind: BuildingKind| -> TileCoord {
        for radius in 2..=14 {
            for dy in -radius..=radius {
                for dx in -radius..=radius {
                    let cand = TileCoord::new(tc0.tile.x + dx, tc0.tile.y + dy);
                    if w.can_place_building(0, kind, cand) {
                        return cand;
                    }
                }
            }
        }
        panic!("could not find valid placement for {kind:?}");
    };

    let berry_id = find_nearest_res(&world, ResourceKind::Food);
    let tree_id = find_nearest_res(&world, ResourceKind::Wood);
    let house_tile = find_build_tile(&world, BuildingKind::House);

    // Phase 1: Assign Villager 0 -> Berries, Villager 1 -> Wood, Villager 2 -> Build House
    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::GatherResource {
                unit_ids: vec![vils0[0]],
                resource_id: berry_id,
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::GatherResource {
                unit_ids: vec![vils0[1]],
                resource_id: tree_id,
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: vec![vils0[2]],
                kind: BuildingKind::House,
                tile: house_tile,
                append: false,
            },
        },
    ]);

    // Run 400 turns (~800 ticks = 40s game time): house completes, villagers gather & drop off!
    for _ in 0..400 {
        world.apply_turn(&[]);
    }

    let snap_mid = world.render_snapshot_for(Some(0));
    let p0_hud = &snap_mid.players[0];
    assert!(
        p0_hud.pop_capacity >= 8,
        "House should finish & raise pop cap to >= 8, got {}",
        p0_hud.pop_capacity
    );
    assert!(
        world.players[&0].food_gathered > 0 && world.players[&0].wood_gathered > 0,
        "Villagers must gather both food & wood (food={}, wood={})",
        world.players[&0].food_gathered,
        world.players[&0].wood_gathered
    );
    assert!(
        p0_hud.workers_food >= 1 || p0_hud.workers_wood >= 1,
        "HUD worker-per-resource counters must track active workers"
    );

    // Phase 2: Build Granary + Market in Tool Age, then a Farm with Villager 2 & verify Auto-Reseed!
    world.players.get_mut(&0).unwrap().age = Age::Tool;
    world.players.get_mut(&0).unwrap().wood += 500;
    let gran_tile = find_build_tile(&world, BuildingKind::Granary);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vils0[2]],
            kind: BuildingKind::Granary,
            tile: gran_tile,
            append: false,
        },
    }]);
    for _ in 0..900 {
        world.apply_turn(&[]);
        if world
            .buildings
            .values()
            .any(|b| b.owner == 0 && b.kind == BuildingKind::Granary && b.is_complete())
        {
            break;
        }
    }
    assert!(
        world
            .buildings
            .values()
            .any(|b| b.owner == 0 && b.kind == BuildingKind::Granary && b.is_complete()),
        "Granary must complete"
    );
    let market_tile = find_build_tile(&world, BuildingKind::Market);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vils0[2]],
            kind: BuildingKind::Market,
            tile: market_tile,
            append: false,
        },
    }]);
    for _ in 0..1000 {
        world.apply_turn(&[]);
        if world
            .buildings
            .values()
            .any(|b| b.owner == 0 && b.kind == BuildingKind::Market && b.is_complete())
        {
            break;
        }
    }
    assert!(
        world
            .buildings
            .values()
            .any(|b| b.owner == 0 && b.kind == BuildingKind::Market && b.is_complete()),
        "Market must complete"
    );
    let farm_tile = find_build_tile(&world, BuildingKind::Farm);
    world.players.get_mut(&0).unwrap().wood += 200; // ensure wood for auto-reseed
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vils0[2]],
            kind: BuildingKind::Farm,
            tile: farm_tile,
            append: false,
        },
    }]);
    for _ in 0..700 {
        world.apply_turn(&[]);
        if world
            .resources
            .values()
            .any(|r| r.owner == Some(0) && r.kind == ResourceKind::Food)
        {
            break;
        }
    }
    let farm_res = world
        .resources
        .values_mut()
        .find(|r| r.owner == Some(0) && r.kind == ResourceKind::Food)
        .expect("completed farm resource plot");
    // Set farm almost empty so villager finishes harvesting it and triggers Auto-Reseed!
    farm_res.remaining = 2;
    let wood_before_reseed = world.players[&0].wood;
    let mut reseeded = false;
    for _ in 0..160 {
        world.apply_turn(&[]);
        if let Some(fr) = world
            .resources
            .values()
            .find(|r| r.owner == Some(0) && r.kind == ResourceKind::Food)
            && fr.remaining >= 200
            && world.players[&0].wood < wood_before_reseed
        {
            reseeded = true;
            break;
        }
    }
    assert!(
        reseeded,
        "Auto-Reseed Farm must automatically replant depleted farm & deduct 75 wood!"
    );

    // Phase 3: Train Villager, build Barracks & StoragePit, advance to Tool Age naturally!
    world.players.get_mut(&0).unwrap().age = Age::Stone;
    world.players.get_mut(&0).unwrap().food += 700;
    world.players.get_mut(&0).unwrap().wood += 400;
    let barracks_tile = find_build_tile(&world, BuildingKind::Barracks);
    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TrainUnit {
                building_id: tc0.id,
                unit_kind: UnitKind::Villager,
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: vec![vils0[0]],
                kind: BuildingKind::Barracks,
                tile: barracks_tile,
                append: false,
            },
        },
    ]);
    let sp_tile = find_build_tile(&world, BuildingKind::StoragePit);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vils0[1]],
            kind: BuildingKind::StoragePit,
            tile: sp_tile,
            append: false,
        },
    }]);
    for _ in 0..450 {
        world.apply_turn(&[]);
    }
    // Advance TC to Tool Age & train Clubman
    let barracks_id = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::Barracks && b.is_complete())
        .expect("completed Barracks")
        .id;
    let sp_id = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::StoragePit && b.is_complete())
        .expect("completed StoragePit")
        .id;
    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::AdvanceAge {
                building_id: tc0.id,
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TrainUnit {
                building_id: barracks_id,
                unit_kind: UnitKind::Clubman,
            },
        },
    ]);
    for _ in 0..1200 {
        world.apply_turn(&[]);
    }
    assert_eq!(
        world.players[&0].age,
        Age::Tool,
        "Player 0 should naturally advance to Tool Age"
    );
    // Research Toolworking (+2 attack) at StoragePit!
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ResearchTech {
            building_id: sp_id,
            tech: TechId::Toolworking,
        },
    }]);
    for _ in 0..400 {
        world.apply_turn(&[]);
    }
    assert!(
        world.players[&0].has_tech(TechId::Toolworking),
        "Toolworking tech should complete in Tool Age StoragePit"
    );
    let snap_tool = world.render_snapshot_for(Some(0));
    assert!(
        snap_tool
            .buildings
            .iter()
            .any(|b| b.owner == 0 && b.owner_age == 1),
        "Buildings must report owner_age=1 for Tool Age visuals"
    );
    // Verify AI player 1 actually played (gathered resources & trained/built)
    assert!(
        world.players[&1].resources_gathered > 0,
        "Moderate AI must actively gather resources during the match"
    );

    // Phase 4: Spawn BIGDADDY & PHOTON MAN via Cheats and conquer Enemy Player 1!
    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TriggerCheat {
                code: "BIGDADDY".to_string(),
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TriggerCheat {
                code: "PHOTON MAN".to_string(),
            },
        },
    ]);
    let cheat_army: Vec<u32> = world
        .units
        .values()
        .filter(|u| {
            u.owner == 0
                && matches!(
                    u.kind,
                    UnitKind::BigDaddy | UnitKind::PhotonMan | UnitKind::Clubman
                )
        })
        .map(|u| u.id)
        .collect();
    assert!(
        world
            .units
            .values()
            .any(|u| u.owner == 0 && u.kind == UnitKind::BigDaddy)
            && world
                .units
                .values()
                .any(|u| u.owner == 0 && u.kind == UnitKind::PhotonMan),
        "Both BIGDADDY and PHOTON MAN must spawn"
    );
    assert!(cheat_army.len() >= 2);

    // Hunt down every enemy unit & building via AttackMove / AttackTarget until Conquest Victory!
    for step in 0..1200 {
        if world.finished {
            break;
        }
        if step % 30 == 0
            && let Some(target_id) = world
                .buildings
                .values()
                .find(|b| b.owner == 1)
                .map(|b| b.id)
                .or_else(|| world.units.values().find(|u| u.owner == 1).map(|u| u.id))
        {
            world.apply_turn(&[TurnCommand {
                player_id: 0,
                command: PlayerCommand::AttackTarget {
                    unit_ids: cheat_army.clone(),
                    target_id,
                },
            }]);
            continue;
        }
        world.apply_turn(&[]);
    }

    assert!(
        world.finished,
        "Conquest with BIGDADDY + PHOTON MAN should finish the match!"
    );
    assert_eq!(world.winner_team, Some(1), "Player 0 (team 1) should win!");
    let final_summary = world.match_summary();
    assert!(final_summary.players[0].won);
    assert!(final_summary.players[0].buildings_razed >= 1);
    assert!(final_summary.players[0].buildings_constructed >= 4);
    assert_eq!(final_summary.cheats_used.len(), 2);
    assert_eq!(final_summary.cheats_used[0].code, "BIGDADDY");
    assert_eq!(final_summary.cheats_used[1].code, "PHOTON MAN");
}

#[test]
fn five_artifacts_required_for_countdown() {
    let mut init = sample_8_player_init(5050, MapSize::Small);
    init.players.truncate(2);
    init.victory = VictoryCondition::Standard;
    let mut world = SimWorld::new(&init);

    assert_eq!(
        world.artifacts.len(),
        5,
        "Standard map must spawn 5 authentic AoE 1 artifacts"
    );
    let p0_unit = world
        .units
        .values()
        .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .map(|u| TileCoord::new(u.pos.x.floor_int(), u.pos.y.floor_int()))
        .expect("p0 vil");
    let art_ids: Vec<u32> = world.artifacts.keys().copied().collect();
    // Give team 1 only ONE artifact: countdown must NOT start.
    world.artifacts.get_mut(&art_ids[0]).unwrap().tile = p0_unit;
    for _ in 0..5 {
        world.apply_turn(&[]);
    }
    assert_eq!(world.artifact_victory_team, None);
    assert_eq!(world.artifact_victory_ticks, 0);
    assert!(!world.finished);

    // Give team 1 ALL FIVE artifacts: 2000-year countdown starts!
    for aid in &art_ids {
        world.artifacts.get_mut(aid).unwrap().tile = p0_unit;
    }
    for _ in 0..5 {
        world.apply_turn(&[]);
    }
    assert_eq!(world.artifact_victory_team, Some(1));
    assert!(world.artifact_victory_ticks > 0);
    assert!(!world.finished);
}

#[test]
fn dead_lion_zero_meat_cannot_be_gathered_and_all_new_cheats_work() {
    let mut init = sample_8_player_init(8080, MapSize::Tiny);
    init.players.truncate(2);
    init.cheats_enabled = true;
    let mut world = SimWorld::new(&init);

    // Find or place a dead Lion (0 meat) and ensure GatherResource ignores it
    let vil_id = world
        .units
        .values()
        .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .unwrap()
        .id;
    let vil_tile = {
        let u = &world.units[&vil_id];
        TileCoord::new(u.pos.x.floor_int(), u.pos.y.floor_int())
    };
    let lion_id = 888_001;
    let mut dead_lion = world.resources.values().next().unwrap().clone();
    dead_lion.id = lion_id;
    dead_lion.sprite = crate::ids::SpriteId::ResourceLion;
    dead_lion.kind = ResourceKind::Food;
    dead_lion.tile = vil_tile;
    dead_lion.is_huntable = true;
    dead_lion.alive = false;
    dead_lion.hp = 0;
    dead_lion.remaining = 0;
    world.resources.insert(lion_id, dead_lion);

    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::GatherResource {
            unit_ids: vec![vil_id],
            resource_id: lion_id,
        },
    }]);
    assert!(
        matches!(world.units[&vil_id].order, crate::entity::UnitOrder::Idle),
        "Villager must not attempt to gather meat from a 0-meat dead Lion"
    );

    // Verify all new original 1997 + Rise of Rome cheats execute & log cleanly
    let codes = [
        "BIG MOMMA",
        "STORMBILLY",
        "POW",
        "CONVERT THIS!",
        "KING ARTHUR",
        "GRANTLINKSPENCE",
        "GAIA",
        "MEDUSA",
        "DARK RAIN",
        "UPSIDFLINTMOBILE",
        "BLACK RIDER",
        "JACK BE NIMBLE",
    ];
    let cmds: Vec<TurnCommand> = codes
        .iter()
        .map(|c| TurnCommand {
            player_id: 0,
            command: PlayerCommand::TriggerCheat {
                code: (*c).to_string(),
            },
        })
        .collect();
    world.apply_turn(&cmds);

    let p0_kinds: Vec<UnitKind> = world
        .units
        .values()
        .filter(|u| u.owner == 0)
        .map(|u| u.kind)
        .collect();
    for expected in [
        UnitKind::BigMomma,
        UnitKind::Stormbilly,
        UnitKind::Pow,
        UnitKind::SaintFrancis,
        UnitKind::DragonBird,
        UnitKind::LaserBear,
    ] {
        assert!(
            p0_kinds.contains(&expected),
            "Cheat unit {expected:?} must spawn!"
        );
    }
    assert!(world.players[&0].medusa_active);
    assert!(world.players[&0].dark_rain_active);
    assert!(world.players[&0].upsidflintmobile_active);
    assert!(world.players[&0].black_rider_active);
    assert!(world.players[&0].jack_be_nimble_active);
    assert_eq!(world.match_summary().cheats_used.len(), codes.len());
}

#[test]
fn ancient_artifact_capture_roll_and_transport_ship() {
    let mut init = sample_8_player_init(404, MapSize::Tiny);
    init.players.truncate(2);
    let mut world = SimWorld::new(&init);
    let aid = *world.artifacts.keys().next().unwrap();
    let u_pos = world
        .units
        .values()
        .find(|u| u.owner == 0)
        .unwrap()
        .pos
        .to_tile();

    // 1. Capture: place artifact next to player 0 unit -> takes ownership!
    {
        let art = world.artifacts.get_mut(&aid).unwrap();
        art.tile = u_pos;
        art.pos = FixedVec2::tile_center(u_pos);
    }
    world.apply_turn(&[]);
    assert_eq!(
        world.artifacts[&aid].owner,
        Some(0),
        "Approaching artifact with own unit must capture ownership"
    );

    // 2. Direct control: order artifact to roll to a nearby walkable tile!
    let dest = world
        .map
        .nearest_walkable(TileCoord::new(u_pos.x + 5, u_pos.y + 2), 6)
        .unwrap();
    let start_pos = world.artifacts[&aid].pos;
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::MoveUnits {
            unit_ids: vec![aid],
            target: dest,
        },
    }]);
    for _ in 0..80 {
        world.apply_turn(&[]);
    }
    assert_ne!(
        world.artifacts[&aid].pos, start_pos,
        "Controlled artifact must roll autonomously on wheels toward target!"
    );

    // 3. Transport Ship embark & unload: place a friendly TransportShip right next to artifact!
    let art_tile = world.artifacts[&aid].tile;
    let ship_id = 999_202;
    let template_unit = world.units.values().next().unwrap().clone();
    let mut ship = template_unit;
    ship.id = ship_id;
    ship.owner = 0;
    ship.kind = UnitKind::TransportShip;
    ship.pos = FixedVec2::tile_center(art_tile);
    ship.order = crate::entity::UnitOrder::Idle;
    ship.path.clear();
    ship.passengers.clear();
    world.units.insert(ship_id, ship);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::LoadTransport {
            unit_ids: vec![aid],
            transport_id: ship_id,
        },
    }]);
    for _ in 0..20 {
        world.apply_turn(&[]);
    }
    assert_eq!(
        world.artifacts[&aid].aboard_transport_id,
        Some(ship_id),
        "Artifact must embark aboard friendly TransportShip!"
    );
    // Snapshot hides embarked artifact on land and counts it in transport passengers
    let snap = world.render_snapshot();
    assert!(
        !snap.artifacts.iter().any(|a| a.id == aid),
        "Embarked artifact should not draw on ground while inside transport"
    );
    assert_eq!(
        snap.units
            .iter()
            .find(|u| u.id == ship_id)
            .unwrap()
            .passengers,
        1
    );

    // Unload transport -> artifact returns to land!
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::UnloadTransport {
            transport_id: ship_id,
            target: art_tile,
        },
    }]);
    for _ in 0..10 {
        world.apply_turn(&[]);
    }
    assert_eq!(
        world.artifacts[&aid].aboard_transport_id, None,
        "Unloading transport must disembark the artifact onto land!"
    );
}

#[test]
fn singleplayer_four_player_auto_defeat_when_human_wiped_out() {
    let mut init = sample_8_player_init(42, MapSize::Small);
    init.players.truncate(4);
    for (i, p) in init.players.iter_mut().enumerate() {
        p.is_ai = i > 0;
    }
    let mut world = SimWorld::new(&init);

    // Leave a Farm for Player 0, remove all Player 0 units and non-farm buildings
    let tc = world
        .buildings
        .values()
        .find(|b| b.owner == 0)
        .unwrap()
        .clone();
    let mut leftover_farm = tc;
    leftover_farm.id = 999_301;
    leftover_farm.kind = BuildingKind::Farm;
    world.buildings.retain(|_, b| b.owner != 0);
    world.buildings.insert(leftover_farm.id, leftover_farm);
    world.units.retain(|_, u| u.owner != 0);

    world.apply_turn(&[]);
    assert!(
        world.players[&0].defeated,
        "Human player with 0 units and only a leftover Farm must be marked defeated!"
    );
    assert!(
        world.finished,
        "4-player singleplayer match must automatically finish once the sole human is defeated!"
    );
    assert!(
        world.winner_team.is_some() && world.winner_team != Some(world.players[&0].team),
        "An AI team must be crowned winner when the human is defeated"
    );
}

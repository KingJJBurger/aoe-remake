use super::*;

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

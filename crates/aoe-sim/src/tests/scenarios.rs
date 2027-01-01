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

#[test]
fn phase6_decorations_biome_spawning_overbuild_and_save_compat() {
    use crate::map::{DecorKind, IsoMap, MapDecoration};

    // 1. Classic AoE 1 Gaia Class 14 OID mapping covers all major decor categories.
    assert_eq!(
        DecorKind::from_classic_oid(168),
        Some(DecorKind::GrassClump(1))
    );
    assert_eq!(
        DecorKind::from_classic_oid(167),
        Some(DecorKind::GrassClump(2))
    );
    assert_eq!(
        DecorKind::from_classic_oid(177),
        Some(DecorKind::GrassClump(10))
    );
    assert_eq!(
        DecorKind::from_classic_oid(178),
        Some(DecorKind::DesertClump(1))
    );
    assert_eq!(DecorKind::from_classic_oid(181), Some(DecorKind::Bones(1)));
    assert_eq!(
        DecorKind::from_classic_oid(106),
        Some(DecorKind::TerrainBones)
    );
    assert_eq!(DecorKind::from_classic_oid(164), Some(DecorKind::Cactus(1)));
    assert_eq!(DecorKind::from_classic_oid(169), Some(DecorKind::Cactus(4)));
    assert_eq!(DecorKind::from_classic_oid(191), Some(DecorKind::Crack(1)));
    assert_eq!(
        DecorKind::from_classic_oid(186),
        Some(DecorKind::RockDesert(1))
    );
    assert_eq!(
        DecorKind::from_classic_oid(307),
        Some(DecorKind::RockGrass(1))
    );
    assert_eq!(
        DecorKind::from_classic_oid(332),
        Some(DecorKind::RockMountain(1))
    );
    assert_eq!(
        DecorKind::from_classic_oid(314),
        Some(DecorKind::RockShore(1))
    );
    assert_eq!(DecorKind::from_classic_oid(343), Some(DecorKind::DeadTree));
    assert_eq!(
        DecorKind::from_classic_oid(340),
        Some(DecorKind::PathStoneGrass(1))
    );
    assert_eq!(
        DecorKind::from_classic_oid(29),
        Some(DecorKind::PathDirt(1))
    );
    assert_eq!(
        DecorKind::from_classic_oid(348),
        Some(DecorKind::PathGrass(1))
    );
    assert_eq!(
        DecorKind::from_classic_oid(354),
        Some(DecorKind::PathStoneDirt(1))
    );
    assert_eq!(
        DecorKind::GrassClump(1).sprite_stem(),
        "decor_grass_clump_1"
    );
    assert!(DecorKind::Cactus(2).is_tall());
    assert!(!DecorKind::Crack(1).is_tall());

    // 2. Deterministic skirmish biome decorations stay outside spawns and never block walkability.
    let init = sample_8_player_init(4242, MapSize::Small);
    let mut w1 = SimWorld::new(&init);
    let w2 = SimWorld::new(&init);
    assert_eq!(w1.map.decorations, w2.map.decorations);
    assert!(
        !w1.map.decorations.is_empty(),
        "Skirmish map should spawn biome decorations"
    );
    for d in &w1.map.decorations {
        assert!(
            w1.map.is_walkable(d.tile),
            "Decoration at {:?} must stay walkable",
            d.tile
        );
        let tt = w1.map.tile_at(d.tile).unwrap();
        assert!(
            !matches!(
                tt,
                crate::ids::TileTypeId::Water
                    | crate::ids::TileTypeId::DeepWater
                    | crate::ids::TileTypeId::Shallows
                    | crate::ids::TileTypeId::ForestFloor
            ),
            "Decoration spawned on forbidden tile type {tt:?}"
        );
        for sp in &w1.map.spawn_candidates {
            let dx = d.tile.x - sp.x;
            let dy = d.tile.y - sp.y;
            assert!(
                dx * dx + dy * dy >= 5 * 5,
                "Decoration {:?} too close to spawn {:?}",
                d.tile,
                sp
            );
        }
    }

    // 3. Building placement automatically clears covered decorations and leaves outside ones intact.
    let target = w1.map.decorations[0].tile;
    let keep = TileCoord::new(target.x + 10, target.y + 10);
    w1.map.decorations.push(MapDecoration {
        tile: keep,
        kind: DecorKind::Bush,
    });
    let before_len = w1.map.decorations.len();
    w1.spawn_building(0, BuildingKind::House, target, false);
    assert!(
        w1.map.decorations.len() < before_len,
        "Placing a building over a decorated tile must remove covered decorations"
    );
    assert!(
        w1.map.decorations.iter().all(|d| d.tile != target),
        "Covered tile decoration must be cleared"
    );
    assert!(
        w1.map.decorations.iter().any(|d| d.tile == keep),
        "Unrelated decoration outside building footprint must remain"
    );

    // 4. Backward-compatible save/load: legacy IsoMap JSON without `decorations` loads cleanly.
    let mut map_val = serde_json::to_value(&w2.map).unwrap();
    map_val.as_object_mut().unwrap().remove("decorations");
    let legacy_map: IsoMap = serde_json::from_value(map_val).unwrap();
    assert_eq!(legacy_map.decorations, Vec::new());
}

#[test]
fn scn_terrain_22_maps_to_deep_water_and_ships_cannot_enter_beach() {
    use crate::ids::TileTypeId;
    use crate::skirmish::Scenario;

    // 48x48 synthetic classic SCN with Grass (0), Beach (2), Water (1), and Water Dark / Deep Water (22)
    let side: u16 = 48;
    let mut terrain = vec![0u8; usize::from(side) * usize::from(side)];
    for y in 0..usize::from(side) {
        for x in 0..usize::from(side) {
            terrain[y * usize::from(side) + x] = if x >= 32 {
                22 // Water Dark (Deep Water)
            } else if x >= 24 {
                1 // Coastal Water
            } else if x >= 22 {
                2 // Beach
            } else {
                0 // Grass
            };
        }
    }
    let scn: Scenario = serde_json::from_value(serde_json::json!({
        "side": side,
        "terrain": terrain,
        "height": vec![0u8; usize::from(side) * usize::from(side)],
        "gaia": [],
        "players": [[[109, 6, 20]], [[109, 6, 36]]],
        "triggers": [],
    }))
    .expect("valid synthetic SCN");
    assert!(scn.valid());
    let map = scn.terrain_map(MapType::Coastal);

    let deep_tile = TileCoord::new(36, 24);
    let coastal_tile = TileCoord::new(26, 24);
    let beach_tile = TileCoord::new(22, 24);
    let grass_tile = TileCoord::new(10, 24);

    assert_eq!(map.tile_at(deep_tile), Some(TileTypeId::DeepWater));
    assert_eq!(map.tile_at(coastal_tile), Some(TileTypeId::Water));
    assert_eq!(map.tile_at(beach_tile), Some(TileTypeId::Sand));
    assert_eq!(map.tile_at(grass_tile), Some(TileTypeId::Grass));

    // Ships can navigate both Water & DeepWater, but NEVER Beach/Sand tiles!
    assert!(map.is_navigable(deep_tile));
    assert!(map.is_navigable(coastal_tile));
    assert!(!map.is_navigable(beach_tile));
    assert!(!map.is_walkable(deep_tile));
    assert!(map.is_walkable(beach_tile));

    // Random skirmish maps (Islands / Original1997) also generate DeepWater in open ocean!
    let mut init = sample_8_player_init(202_699, MapSize::Medium);
    init.map_type = MapType::Islands;
    init.map_generator = MapGeneratorStyle::Original1997;
    init.players.truncate(2);
    let w = SimWorld::new(&init);
    assert!(
        w.map.tiles.contains(&TileTypeId::DeepWater),
        "Islands map should paint open-ocean DeepWater tiles"
    );
    assert!(
        w.map.tiles.contains(&TileTypeId::Water),
        "Islands map should keep coastal Water band around shores"
    );
}

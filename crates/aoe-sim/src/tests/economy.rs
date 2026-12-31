use super::*;

#[test]
fn food_dropoff_is_specific_to_worker_and_source() {
    use crate::ids::SpriteId::*;
    let mut w = research_world();
    add_host(&mut w, BuildingKind::Dock, 90001);
    add_host(&mut w, BuildingKind::Granary, 90002);
    add_host(&mut w, BuildingKind::StoragePit, 90003);
    let origin = w.buildings[&90001].center();
    let drop =
        |sprite, naval| w.nearest_dropoff(0, ResourceKind::Food, Some(sprite), origin, naval);
    for sprite in [ResourceBerryBush, ResourceFarmPlot] {
        assert_eq!(drop(sprite, false), Some(90002));
    }
    for sprite in [ResourceFish, ResourceGazelle, ResourceElephant] {
        assert_eq!(drop(sprite, false), Some(90003));
    }
    assert_eq!(drop(ResourceFish, true), Some(90001));
    assert_eq!(
        w.nearest_dropoff(0, ResourceKind::Wood, Some(ResourceTree), origin, false),
        Some(90003)
    );
}

#[test]
fn train_unit_respects_pop_cap_and_builds_house() {
    let init = sample_8_player_init(12345, MapSize::Tiny);
    let mut world = SimWorld::new(&init);

    let tc_id = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .expect("tc")
        .id;
    assert_eq!(world.player_population(0), 3);
    assert_eq!(world.player_pop_capacity(0), 4);

    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TrainUnit {
                building_id: tc_id,
                unit_kind: UnitKind::Villager,
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::TrainUnit {
                building_id: tc_id,
                unit_kind: UnitKind::Villager,
            },
        },
    ]);

    assert_eq!(world.buildings[&tc_id].train_queue.len(), 1);
    assert_eq!(world.player_population(0), 4);

    for _ in 0..199 {
        world.apply_turn(&[]);
    }
    assert_eq!(world.units.values().filter(|u| u.owner == 0).count(), 4);
}

#[test]
fn farm_construction_auto_gathers_food_and_market_trade_works() {
    let init = sample_8_player_init(777, MapSize::Tiny);
    let mut world = SimWorld::new(&init);
    let tc = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .expect("tc")
        .tile;
    let vil_id = world.units.values().find(|u| u.owner == 0).expect("vil").id;
    world.players.get_mut(&0).unwrap().wood += 300;
    let find_near = |w: &SimWorld, kind: BuildingKind| -> TileCoord {
        for r in 2..14 {
            for dy in -r..=r {
                for dx in -r..=r {
                    let t = TileCoord::new(tc.x + dx, tc.y + dy);
                    if w.can_place_building(0, kind, t) {
                        return t;
                    }
                }
            }
        }
        panic!("no build tile near TC for {kind:?}");
    };

    // Authentic 1997 prerequisite: Farm requires Tool Age + completed Granary + Market.
    world.players.get_mut(&0).unwrap().age = Age::Tool;
    let gran_spot = find_near(&world, BuildingKind::Granary);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vil_id],
            kind: BuildingKind::Granary,
            tile: gran_spot,
            append: false,
        },
    }]);
    for _ in 0..400 {
        world.apply_turn(&[]);
    }
    let mkt_spot = find_near(&world, BuildingKind::Market);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vil_id],
            kind: BuildingKind::Market,
            tile: mkt_spot,
            append: false,
        },
    }]);
    for _ in 0..500 {
        world.apply_turn(&[]);
    }

    let farm_spot = find_near(&world, BuildingKind::Farm);
    assert!(world.can_place_building(0, BuildingKind::Farm, farm_spot));
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vil_id],
            kind: BuildingKind::Farm,
            tile: farm_spot,
            append: false,
        },
    }]);

    let food_before = world.players[&0].food;
    // 30 seconds to build plus approach, harvesting and the first delivery.
    for _ in 0..550 {
        world.apply_turn(&[]);
    }
    assert!(
        world.players[&0].food > food_before,
        "expected Farm auto-harvest to increase Food"
    );
}

#[test]
fn authentic_hunting_gazelle_flees_elephant_fights_and_carcass_butchered() {
    let mut init = sample_8_player_init(4242, MapSize::Small);
    init.players.truncate(1);
    init.starting_resources = StartingResources::Default;
    let mut world = SimWorld::new(&init);

    // 1. Pick a Gazelle and send 1 Villager so first spear wounds (8 -> 4 HP) & triggers flee!
    let gazelle_id = world
        .resources
        .values()
        .find(|r| r.sprite == crate::ids::SpriteId::ResourceGazelle && r.alive)
        .expect("gazelle")
        .id;
    let gtile = world.resources[&gazelle_id].tile;
    assert_eq!(world.resources[&gazelle_id].hp, 8);
    assert!(world.resources[&gazelle_id].alive);

    let vils: Vec<u32> = world
        .units
        .values()
        .filter(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .take(2)
        .map(|u| u.id)
        .collect();
    let hunter1 = vils[0];
    let hunt_spot = world
        .map
        .nearest_walkable(TileCoord::new(gtile.x + 2, gtile.y), 4)
        .unwrap_or(gtile);
    if let Some(u) = world.units.get_mut(&hunter1) {
        u.pos = FixedVec2::tile_center(hunt_spot);
    }

    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::GatherResource {
            unit_ids: vec![hunter1],
            resource_id: gazelle_id,
        },
    }]);

    let mut saw_hunter_role = false;
    let mut saw_spear = false;
    let mut saw_flee_or_damage = false;
    let mut saw_butcher_after_kill = false;
    let initial_remaining = world.resources[&gazelle_id].remaining;
    for _ in 0..220 {
        world.apply_turn(&[]);
        if world
            .units
            .get(&hunter1)
            .is_some_and(|u| u.villager_role == crate::ids::VillagerRole::Hunter)
        {
            saw_hunter_role = true;
        }
        if world
            .projectiles
            .values()
            .any(|p| p.kind == crate::ids::ProjectileKind::Spear)
        {
            saw_spear = true;
        }
        if let Some(g) = world.resources.get(&gazelle_id) {
            if g.alive && (g.hp < g.max_hp || g.flee_target.is_some()) {
                saw_flee_or_damage = true;
                // Cannot harvest meat while animal is still alive!
                assert_eq!(g.remaining, initial_remaining);
            }
            if !g.alive
                && world
                    .units
                    .get(&hunter1)
                    .is_some_and(|u| u.villager_role == crate::ids::VillagerRole::Butcher)
            {
                saw_butcher_after_kill = true;
            }
        }
    }
    assert!(saw_hunter_role, "Villager should take Hunter role");
    assert!(saw_spear, "Hunter should throw Spears at live Gazelle");
    assert!(saw_flee_or_damage, "Gazelle should take damage and flee");
    assert!(
        saw_butcher_after_kill,
        "Villager should become Butcher once Gazelle is killed"
    );
    assert!(
        !world.resources.get(&gazelle_id).is_some_and(|g| g.alive),
        "Gazelle must be dead"
    );
    assert!(
        world
            .resources
            .get(&gazelle_id)
            .is_none_or(|g| g.remaining < initial_remaining),
        "Meat must be butchered after death"
    );

    // 2. Verify wild Elephant fights back when hunted!
    if let Some(ele_id) = world
        .resources
        .values()
        .find(|r| r.sprite == crate::ids::SpriteId::ResourceElephant && r.alive)
        .map(|r| r.id)
    {
        let etile = world.resources[&ele_id].tile;
        let hunter2 = vils[1];
        let ehunt = world
            .map
            .nearest_walkable(TileCoord::new(etile.x + 2, etile.y), 4)
            .unwrap_or(etile);
        if let Some(u) = world.units.get_mut(&hunter2) {
            u.pos = FixedVec2::tile_center(ehunt);
        }
        let h2_hp_before = world.units[&hunter2].hp;
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::GatherResource {
                unit_ids: vec![hunter2],
                resource_id: ele_id,
            },
        }]);
        for _ in 0..80 {
            world.apply_turn(&[]);
        }
        let h2_injured_or_dead = world
            .units
            .get(&hunter2)
            .is_none_or(|u| u.hp < h2_hp_before);
        assert!(
            h2_injured_or_dead,
            "Provoked wild Elephant must fight back and wound the hunter"
        );
    }
}

#[test]
fn out_of_bounds_move_clamps_to_edge_and_auto_reseed_flag_enforced() {
    let mut init = sample_8_player_init(1337, MapSize::Tiny);
    init.players.truncate(2);
    init.auto_reseed_allowed = false;
    init.map_generator = MapGeneratorStyle::Original1997;
    let mut world = SimWorld::new(&init);

    // Verify Original1997 generator produced deterministic map and exposes setting
    assert_eq!(world.map_generator, MapGeneratorStyle::Original1997);
    assert!(!world.auto_reseed_allowed);
    assert!(!world.players[&0].auto_reseed_farms);

    // Attempting to enable auto-reseed when disallowed must be ignored!
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::SetAutoReseedFarms { enabled: true },
    }]);
    assert!(!world.players[&0].auto_reseed_farms);

    // Move unit to out-of-bounds negative/overflow coordinates -> must clamp and walk toward edge!
    let uid = world.units.values().find(|u| u.owner == 0).expect("vil").id;
    let start_pos = world.units[&uid].pos;
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::MoveUnits {
            unit_ids: vec![uid],
            target: TileCoord::new(-25, -25),
        },
    }]);
    for _ in 0..40 {
        world.apply_turn(&[]);
    }
    assert_ne!(
        world.units[&uid].pos, start_pos,
        "Clicking outside map bounds must still march unit toward the map border"
    );
}

#[test]
fn builder_queue_and_weiterbau_complete_buildings() {
    let mut init = sample_8_player_init(6060, MapSize::Tiny);
    init.players.truncate(2);
    let mut world = SimWorld::new(&init);
    world.players.get_mut(&0).unwrap().wood += 400;
    let tc = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .expect("tc")
        .tile;
    let vils: Vec<u32> = world
        .units
        .values()
        .filter(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .map(|u| u.id)
        .collect();
    let find_near = |w: &SimWorld, kind: BuildingKind| -> TileCoord {
        for r in 2..14 {
            for dy in -r..=r {
                for dx in -r..=r {
                    let t = TileCoord::new(tc.x + dx, tc.y + dy);
                    if w.can_place_building(0, kind, t) {
                        return t;
                    }
                }
            }
        }
        panic!("no build tile");
    };
    let h1 = find_near(&world, BuildingKind::House);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vils[0]],
            kind: BuildingKind::House,
            tile: h1,
            append: false,
        },
    }]);
    let h2 = find_near(&world, BuildingKind::House);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vils[0]],
            kind: BuildingKind::House,
            tile: h2,
            append: true,
        },
    }]);
    // Stop partway through h1, then resume with RepairBuilding (Weiterbau-Bug check!)
    for _ in 0..80 {
        world.apply_turn(&[]);
    }
    let h1_id = *world
        .buildings
        .iter()
        .find(|(_, b)| b.owner == 0 && b.kind == BuildingKind::House && b.tile == h1)
        .unwrap()
        .0;
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::StopUnits {
            unit_ids: vec![vils[0]],
        },
    }]);
    let h2_id = *world
        .buildings
        .iter()
        .find(|(_, b)| b.owner == 0 && b.kind == BuildingKind::House && b.tile == h2)
        .unwrap()
        .0;
    assert!(!world.buildings[&h1_id].is_complete());
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::RepairBuilding {
            builder_ids: vec![vils[0]],
            building_id: h1_id,
            append: false,
        },
    }]);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::RepairBuilding {
            builder_ids: vec![vils[0]],
            building_id: h2_id,
            append: true,
        },
    }]);
    for _ in 0..900 {
        world.apply_turn(&[]);
        if world.buildings[&h1_id].is_complete() && world.buildings[&h2_id].is_complete() {
            break;
        }
    }
    assert!(
        world.buildings[&h1_id].is_complete(),
        "Weiterbau must finish paused building (not stop at full HP)"
    );
    assert!(
        world.buildings[&h2_id].is_complete(),
        "Queued Arbeiterkette second building must also complete"
    );
}

#[test]
fn lumberjack_chops_adjacent_trees_and_save_load_roundtrips() {
    let mut init = sample_8_player_init(7070, MapSize::Tiny);
    init.players.truncate(2);
    let mut world = SimWorld::new(&init);

    // Find two adjacent trees and place villager next to them
    let tree_pair: Vec<u32> = world
        .resources
        .values()
        .filter(|r| r.kind == ResourceKind::Wood && r.remaining > 0)
        .take(1)
        .map(|r| r.id)
        .collect();
    let t1_id = tree_pair[0];
    let t1_tile = world.resources[&t1_id].tile;
    // Spawn a guaranteed adjacent second tree
    let t2_tile = TileCoord::new(t1_tile.x + 1, t1_tile.y);
    let mut t2_res = world.resources[&t1_id].clone();
    t2_res.id = 999_001;
    t2_res.tile = t2_tile;
    t2_res.remaining = 40;
    world.resources.insert(t2_res.id, t2_res);
    world.resources.get_mut(&t1_id).unwrap().remaining = 2;

    let vil_id = world
        .units
        .values()
        .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .unwrap()
        .id;
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::GatherResource {
            unit_ids: vec![vil_id],
            resource_id: t1_id,
        },
    }]);
    for _ in 0..400 {
        world.apply_turn(&[]);
    }
    assert!(
        !world.resources.contains_key(&t1_id) || world.resources[&t1_id].remaining == 0,
        "first tree should be chopped"
    );
    assert!(
        world
            .resources
            .get(&999_001)
            .is_none_or(|r| r.remaining < 40),
        "lumberjack must automatically continue chopping adjacent tree"
    );

    // Verify local Save/Load JSON roundtrip preserves exact world state
    let json = serde_json::to_vec(&world).expect("serialize SimWorld");
    let loaded: SimWorld = serde_json::from_slice(&json).expect("deserialize SimWorld");
    assert_eq!(loaded.tick, world.tick);
    assert_eq!(loaded.buildings.len(), world.buildings.len());
    assert_eq!(loaded.units.len(), world.units.len());
}

#[test]
fn tree_leaves_stump_and_villager_carry_distinguishes_return_vs_walk() {
    let mut init = sample_8_player_init(303, MapSize::Tiny);
    init.players.truncate(2);
    let mut world = SimWorld::new(&init);
    let v_id = world
        .units
        .values()
        .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .unwrap()
        .id;
    let tc = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .unwrap()
        .center()
        .to_tile();
    // Place a small 12-wood tree nearby so villager fills carry (10), returns (carrying=Wood), drops off (carrying=None), and fells tree to stump!
    let tree_tile = world
        .map
        .nearest_walkable(TileCoord::new(tc.x + 6, tc.y), 6)
        .unwrap();
    let tree_id = 999_101;
    world.resources.insert(
        tree_id,
        crate::entity::ResourceNode {
            id: tree_id,
            kind: ResourceKind::Wood,
            sprite: crate::ids::SpriteId::ResourceTree,
            tile: tree_tile,
            pos: FixedVec2::tile_center(tree_tile),
            remaining: 12,
            is_huntable: false,
            hp: 0,
            max_hp: 0,
            alive: false,
            facing_dir: 0,
            anim_state: 0,
            flee_target: None,
            aggro_unit_id: None,
            action_timer: 0,
            owner: None,
        },
    );
    world.map.set_blocked(tree_tile, true);

    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::GatherResource {
            unit_ids: vec![v_id],
            resource_id: tree_id,
        },
    }]);

    let mut saw_returning_with_wood = false;
    let mut saw_walking_back_empty = false;
    let mut saw_stump = false;
    for _ in 0..450 {
        world.apply_turn(&[]);
        let snap = world.render_snapshot();
        if let Some(ru) = snap.units.iter().find(|u| u.id == v_id) {
            if ru.is_returning && ru.carrying == Some(ResourceKind::Wood) && ru.carry_amount > 0 {
                saw_returning_with_wood = true;
            }
            if saw_returning_with_wood
                && !ru.is_returning
                && ru.carrying.is_none()
                && ru.carry_amount == 0
            {
                saw_walking_back_empty = true;
            }
        }
        if world.resources.get(&tree_id).is_some_and(|r| {
            r.sprite == crate::ids::SpriteId::ResourceTreeStump && r.remaining == 0
        }) {
            saw_stump = true;
            break;
        }
    }
    assert!(
        saw_returning_with_wood,
        "Villager must visibly carry Wood while returning to dropoff"
    );
    assert!(
        saw_walking_back_empty,
        "Villager must have carrying=None & carry_amount=0 when walking back to resource!"
    );
    assert!(
        saw_stump,
        "Depleted tree must transform into a walkable ResourceTreeStump"
    );
    assert!(
        world.map.is_walkable(tree_tile),
        "Tree stump tile must be walkable (unblocked)"
    );
}

fn train(building_id: u32, unit_kind: UnitKind) -> TurnCommand {
    TurnCommand {
        player_id: 0,
        command: PlayerCommand::TrainUnit {
            building_id,
            unit_kind,
        },
    }
}

#[test]
fn training_queue_charges_once_preserves_progress_and_runs_serially() {
    use crate::world::TrainingStatus;
    for enabled in [false, true] {
        let mut w = research_world();
        w.ror_techs = enabled;
        let tc = w.buildings.values().find(|b| b.owner == 0).unwrap().id;
        add_host(&mut w, BuildingKind::House, 90001);
        add_host(&mut w, BuildingKind::Granary, 90002);
        add_host(&mut w, BuildingKind::Barracks, 90003);
        w.players.get_mut(&0).unwrap().food = 150;
        let order = train(tc, UnitKind::Villager);
        w.apply_turn(&[order.clone(), order.clone(), order.clone(), order]);
        assert_eq!(w.players[&0].food, 0);
        assert_eq!(
            w.training_status(0, tc, UnitKind::Villager),
            TrainingStatus::Unaffordable
        );
        assert_eq!(w.player_population(0), 6);
        let queue = &w.buildings[&tc].train_queue;
        assert_eq!(queue.len(), 3);
        let duration = queue[0].total_ticks;
        assert_eq!(queue[0].remaining_ticks, duration - 1);
        assert_eq!(queue[1].remaining_ticks, duration);

        let cancel = TurnCommand {
            player_id: 0,
            command: PlayerCommand::CancelTrain {
                building_id: tc,
                queue_index: 2,
            },
        };
        w.apply_turn(&[
            TurnCommand {
                player_id: 1,
                ..cancel.clone()
            },
            cancel.clone(),
            cancel,
        ]);
        assert_eq!(w.players[&0].food, 50);
        assert_eq!(w.player_population(0), 5);
        assert_eq!(
            w.buildings[&tc].train_queue[0].remaining_ticks,
            duration - 2
        );
        w.players.get_mut(&0).unwrap().food = 500;
        w.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::AdvanceAge { building_id: tc },
        }]);
        assert!(w.buildings[&tc].research.is_none());

        let mut w: SimWorld = serde_json::from_slice(&serde_json::to_vec(&w).unwrap()).unwrap();
        for _ in 3..duration {
            w.apply_turn(&[]);
        }
        assert_eq!(w.buildings[&tc].train_queue.len(), 1);
        assert_eq!(w.buildings[&tc].train_queue[0].remaining_ticks, duration);
        assert_eq!(w.units.values().filter(|u| u.owner == 0).count(), 4);
        for _ in 0..duration {
            w.apply_turn(&[]);
        }
        assert_eq!(w.buildings[&tc].train_queue, Vec::new());
        assert_eq!(w.units.values().filter(|u| u.owner == 0).count(), 5);
        assert_eq!(w.players[&0].food, 500);
    }
}

#[test]
fn training_queue_is_per_building_and_respects_content_switch() {
    use crate::world::TrainingStatus;
    for enabled in [false, true] {
        let mut w = research_world();
        w.ror_techs = enabled;
        w.players.get_mut(&0).unwrap().age = Age::Bronze;
        add_host(&mut w, BuildingKind::House, 90000);
        add_host(&mut w, BuildingKind::Barracks, 90001);
        add_host(&mut w, BuildingKind::Barracks, 90002);
        add_host(&mut w, BuildingKind::Stable, 90003);
        w.apply_turn(&[
            train(90001, UnitKind::Clubman),
            train(90001, UnitKind::Slinger),
            train(90002, UnitKind::Slinger),
            train(90003, UnitKind::CamelRider),
        ]);
        assert_eq!(w.buildings[&90001].train_queue.len(), 1);
        assert_eq!(
            w.training_status(0, 90001, UnitKind::Slinger),
            if enabled {
                TrainingStatus::DifferentUnit
            } else {
                TrainingStatus::Unavailable
            }
        );
        for id in [90002, 90003] {
            assert_eq!(w.buildings[&id].train_queue.len(), usize::from(enabled));
        }
        assert_eq!(w.players[&0].food, if enabled { 4840 } else { 4950 });
    }
}

#[test]
fn logistics_can_reserve_both_halves_of_last_space() {
    let mut w = research_world();
    w.players
        .get_mut(&0)
        .unwrap()
        .techs
        .insert(TechId::Logistics);
    add_host(&mut w, BuildingKind::Barracks, 90001);
    let order = train(90001, UnitKind::Clubman);
    w.apply_turn(&[order.clone(), order.clone(), order]);
    assert_eq!(w.buildings[&90001].train_queue.len(), 2);
    assert_eq!(w.player_population(0), 4);
    assert_eq!(w.players[&0].food, 4900);
}

#[test]
fn post_iron_respects_disabled_expansion_even_with_full_tree() {
    let mut init = sample_8_player_init(1997, MapSize::Tiny);
    init.starting_age = StartingAge::PostIron;
    init.full_tech_tree = true;
    init.ror_techs = false;
    let w = SimWorld::new(&init);
    let p = &w.players[&0];
    assert!(p.has_tech(TechId::Axe));
    assert!(p.has_tech(TechId::HuntingDogs));
    assert!(!p.has_tech(TechId::TowerShield));
    assert!(!p.techs.iter().copied().any(crate::data::is_ror_tech));
}

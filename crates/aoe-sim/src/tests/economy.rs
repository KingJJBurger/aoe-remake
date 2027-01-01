use super::*;
use crate::ids::SpriteId;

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
            decay_milli_accum: 0,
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

#[test]
fn carcass_meat_decays_at_empires_dat_rates_and_leaves_skeleton() {
    let mut init = sample_8_player_init(4242, MapSize::Tiny);
    init.players.truncate(2);
    let mut world = SimWorld::new(&init);

    let spawn_carcass = |w: &mut SimWorld, id: u32, sprite: SpriteId, amount: u32, alive: bool| {
        w.resources.insert(
            id,
            crate::entity::ResourceNode {
                id,
                kind: ResourceKind::Food,
                sprite,
                tile: TileCoord::new(5, 5),
                pos: FixedVec2::tile_center(TileCoord::new(5, 5)),
                remaining: amount,
                is_huntable: sprite != SpriteId::ResourceBerryBush,
                hp: if alive { 8 } else { 0 },
                max_hp: 8,
                alive,
                facing_dir: 1,
                anim_state: if alive { 0 } else { 3 },
                flee_target: None,
                aggro_unit_id: None,
                action_timer: 0,
                decay_milli_accum: 0,
                owner: None,
            },
        );
    };

    spawn_carcass(&mut world, 950_001, SpriteId::ResourceGazelle, 150, false);
    spawn_carcass(&mut world, 950_002, SpriteId::ResourceElephant, 300, false);
    spawn_carcass(&mut world, 950_003, SpriteId::ResourceLion, 100, false);
    spawn_carcass(&mut world, 950_004, SpriteId::ResourceCrocodile, 100, false);
    spawn_carcass(&mut world, 950_005, SpriteId::ResourceGazelle, 150, true);
    spawn_carcass(&mut world, 950_006, SpriteId::ResourceBerryBush, 150, false);

    // 100 turns = 200 ticks = 10 game seconds @ 20 Hz:
    // Gazelle: 0.30/s -> -3 (147), Elephant: 0.20/s -> -2 (298), Lion/Croc: 1.00/s -> -10 (90)
    // Living gazelle & berry bush remain untouched at 150.
    for _ in 0..100 {
        world.apply_turn(&[]);
    }
    assert_eq!(world.resources[&950_001].remaining, 147);
    assert_eq!(world.resources[&950_002].remaining, 298);
    assert_eq!(world.resources[&950_003].remaining, 90);
    assert_eq!(world.resources[&950_004].remaining, 90);
    assert_eq!(world.resources[&950_005].remaining, 150);
    assert_eq!(world.resources[&950_006].remaining, 150);

    // Advance remaining 90 seconds (900 turns = 1800 ticks) -> Lion & Crocodile rot completely to skeletons!
    let corpses_before = world.corpses.len();
    for _ in 0..900 {
        world.apply_turn(&[]);
    }
    assert!(!world.resources.contains_key(&950_003));
    assert!(!world.resources.contains_key(&950_004));
    assert!(world.corpses.len() >= corpses_before + 2);
}

#[test]
fn delete_building_follows_classic_aoe1_refund_rubble_and_farm_cleanup() {
    let mut w = research_world();
    w.players.get_mut(&0).unwrap().age = Age::Tool;

    // 1a) Completed Barracks with queued unit -> 0% building refund, 100% train_queue refund + rubble + sound
    add_host(&mut w, BuildingKind::Barracks, 91_001);
    w.apply_turn(&[train(91_001, UnitKind::Clubman)]);
    assert_eq!(w.buildings[&91_001].train_queue.len(), 1);
    let food_before_del = w.players[&0].food;
    let wood_before_del = w.players[&0].wood;
    let rubble_before = w.rubble.len();
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::DeleteEntities {
            entity_ids: vec![91_001],
        },
    }]);
    assert!(!w.buildings.contains_key(&91_001));
    // Clubman (50F) refunded; completed Barracks (125W) refunds 0W!
    assert_eq!(w.players[&0].food, food_before_del + 50);
    assert_eq!(w.players[&0].wood, wood_before_del);
    assert_eq!(w.rubble.len(), rubble_before + 1);
    assert!(
        w.recent_events
            .iter()
            .any(|e| e.sound == crate::ids::SoundId::BuildingDestroyed)
    );

    // 1b) Completed Barracks with active research (Tool Age -> Axe 100F) -> 100% research refund
    add_host(&mut w, BuildingKind::Barracks, 91_002);
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ResearchTech {
            building_id: 91_002,
            tech: TechId::Axe,
        },
    }]);
    assert!(w.buildings[&91_002].research.is_some());
    let food_before_res_del = w.players[&0].food;
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::DeleteEntities {
            entity_ids: vec![91_002],
        },
    }]);
    assert_eq!(w.players[&0].food, food_before_res_del + 100);

    // 2) Unfinished foundation at 50% progress -> 50% wood refund
    let found_tile = TileCoord::new(14, 14);
    let bid_half = w.spawn_building(0, BuildingKind::House, found_tile, false);
    if let Some(b) = w.buildings.get_mut(&bid_half) {
        b.build_required = 100;
        b.build_progress = 50;
    }
    let house_cost = crate::data::civ_building_cost(w.players[&0].civ, BuildingKind::House);
    let wood_before_half = w.players[&0].wood;
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::DeleteEntities {
            entity_ids: vec![bid_half],
        },
    }]);
    assert_eq!(w.players[&0].wood, wood_before_half + house_cost.wood / 2);

    // 3) Deleting a Farm also cleans up its ResourceFarmPlot
    let farm_tile = TileCoord::new(18, 14);
    let farm_id = w.spawn_building(0, BuildingKind::Farm, farm_tile, true);
    let farm_center = w.buildings[&farm_id].center().to_tile();
    w.spawn_resource(
        ResourceKind::Food,
        SpriteId::ResourceFarmPlot,
        farm_center,
        250,
        false,
        Some(0),
    );
    assert!(
        w.resources
            .values()
            .any(|r| r.sprite == SpriteId::ResourceFarmPlot && r.tile == farm_center)
    );
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::DeleteEntities {
            entity_ids: vec![farm_id],
        },
    }]);
    assert!(
        !w.resources
            .values()
            .any(|r| r.sprite == SpriteId::ResourceFarmPlot && r.tile == farm_center)
    );
}

#[test]
fn villager_stands_close_for_berry_gathering_and_tc_dropoff() {
    use crate::ids::{TileTypeId, UnitAnimState};
    let mut w = research_world();
    w.map.tiles.fill(TileTypeId::Grass);
    w.map.blocked.fill(false);
    w.map.elevation.fill(0);
    w.resources.clear();
    w.buildings.clear();
    w.units.clear();

    let tc_tile = TileCoord::new(10, 10);
    let _tc_id = w.spawn_building(0, BuildingKind::TownCenter, tc_tile, true);
    let _enemy_tc = w.spawn_building(1, BuildingKind::TownCenter, TileCoord::new(40, 40), true);
    let berry_tile = TileCoord::new(17, 11);
    let berry_id = w
        .spawn_resource(
            ResourceKind::Food,
            SpriteId::ResourceBerryBush,
            berry_tile,
            150,
            false,
            None,
        )
        .unwrap();
    let vil_id = w.spawn_unit(0, UnitKind::Villager, TileCoord::new(14, 11));
    w.apply_turn(&[]);
    let food_start = w.players[&0].food;

    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::GatherResource {
            unit_ids: vec![vil_id],
            resource_id: berry_id,
        },
    }]);

    let berry_pos = w.resources[&berry_id].pos;
    let mut saw_gather = false;
    let mut dropoff_edge_dist = None;
    for _ in 0..400 {
        let prev_food = w.players[&0].food;
        let prev_pos = w.units[&vil_id].pos;
        w.apply_turn(&[]);
        let u = &w.units[&vil_id];
        if u.anim_state == UnitAnimState::Gather && !saw_gather {
            saw_gather = true;
            assert!(
                u.pos.distance(berry_pos) <= Fixed::from_milli(1_200),
                "Villager must walk right up to berry bush before gathering (dist={})",
                u.pos.distance(berry_pos).raw()
            );
        }
        if w.players[&0].food > prev_food {
            dropoff_edge_dist = Some(SimWorld::building_edge_distance(prev_pos, tc_tile, 3));
            break;
        }
    }
    assert!(saw_gather, "Villager should gather from the berry bush");
    let edge = dropoff_edge_dist.expect("Villager should drop off food at Town Center");
    assert!(
        edge <= Fixed::from_milli(1_000),
        "Villager must walk up to Town Center edge to drop off (edge_dist={})",
        edge.raw()
    );
    assert!(w.players[&0].food > food_start);
}

#[test]
fn transport_ship_sails_to_shore_and_never_teleports_passengers() {
    use crate::ids::TileTypeId;
    let mut w = research_world();
    let width = usize::from(w.map.width);
    let height = usize::from(w.map.height);
    for y in 0..height {
        for x in 0..width {
            w.map.tiles[y * width + x] = if (10..=18).contains(&x) {
                TileTypeId::Water
            } else {
                TileTypeId::Grass
            };
        }
    }
    w.map.blocked.fill(false);
    w.map.elevation.fill(0);
    w.resources.clear();
    w.buildings.clear();
    w.units.clear();
    let _p0_tc = w.spawn_building(0, BuildingKind::TownCenter, TileCoord::new(3, 3), true);
    let _p1_tc = w.spawn_building(1, BuildingKind::TownCenter, TileCoord::new(40, 40), true);

    // Place a TransportShip in the channel at (12, 12) with 1 passenger aboard.
    let ship_id = w.spawn_unit(0, UnitKind::TransportShip, TileCoord::new(12, 12));
    let pass_id = w.spawn_unit(0, UnitKind::Clubman, TileCoord::new(8, 12));
    let passenger = w.units.remove(&pass_id).unwrap();
    w.units
        .get_mut(&ship_id)
        .unwrap()
        .passengers
        .push(passenger);

    // Order unload deep inland on the eastern continent at (28, 12) — 16 tiles away!
    let inland_target = TileCoord::new(28, 12);
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::UnloadTransport {
            transport_id: ship_id,
            target: inland_target,
        },
    }]);

    // Immediately after issuing the command: passenger MUST NOT have teleported!
    assert!(
        !w.units.contains_key(&pass_id),
        "Passenger must stay aboard while ship sails to the shore"
    );
    assert_eq!(w.units[&ship_id].passengers.len(), 1);

    // Sail across the channel until disembarkation occurs.
    let mut disembark_pos = None;
    for _ in 0..200 {
        w.apply_turn(&[]);
        if let Some(u) = w.units.get(&pass_id) {
            disembark_pos = Some((
                u.pos.to_tile(),
                w.units[&ship_id].pos.to_tile(),
                u.order.clone(),
            ));
            break;
        }
    }
    let (drop_tile, ship_tile_at_drop, order_at_drop) =
        disembark_pos.expect("Transport should sail to eastern coast and unload passenger");
    let cheb = (drop_tile.x - ship_tile_at_drop.x)
        .abs()
        .max((drop_tile.y - ship_tile_at_drop.y).abs());
    assert!(
        cheb <= 2,
        "Passenger must disembark right next to the ship (drop={drop_tile:?}, ship={ship_tile_at_drop:?})"
    );
    assert!(
        drop_tile.x <= 21,
        "Passenger must land on the eastern shoreline, not teleport inland to (28, 12) (got {drop_tile:?})"
    );
    assert!(
        matches!(order_at_drop, crate::entity::UnitOrder::MoveTo { target } if target == inland_target),
        "Passenger clicked inland should walk from the shore to the inland target"
    );

    // Second check: ship in open ocean with NO shore nearby refuses mid-sea unload.
    let ocean_ship_id = w.spawn_unit(0, UnitKind::TransportShip, TileCoord::new(14, 14));
    let ocean_unit_id = w.spawn_unit(0, UnitKind::Clubman, TileCoord::new(8, 14));
    let ocean_passenger = w.units.remove(&ocean_unit_id).unwrap();
    w.units
        .get_mut(&ocean_ship_id)
        .unwrap()
        .passengers
        .push(ocean_passenger);
    // Block the entire eastern & western shore so no coastal water exists anywhere.
    for y in 0..height {
        for x in 0..width {
            if !(10..=18).contains(&x) {
                w.map.blocked[y * width + x] = true;
            }
        }
    }
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::UnloadTransport {
            transport_id: ocean_ship_id,
            target: TileCoord::new(25, 14),
        },
    }]);
    for _ in 0..20 {
        w.apply_turn(&[]);
    }
    assert!(
        !w.units.contains_key(&ocean_unit_id),
        "Ship with no reachable walkable shore must never teleport passengers"
    );
    assert_eq!(w.units[&ocean_ship_id].passengers.len(), 1);
}

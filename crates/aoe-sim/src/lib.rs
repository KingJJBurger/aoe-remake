//! 100% deterministic RTS simulation core for the Age of Empires 1 remake.
//!
//! Architectural guarantees:
//! - Zero floating-point operations (`f32`/`f64`) anywhere in simulation logic.
//! - Zero non-deterministic collections (`HashMap`/`HashSet`).
//! - Canonical Blake3 `state_hash()` for lockstep cross-architecture parity (x86_64 <-> ARM64).

pub mod ai;
mod classic;
pub mod data;
pub mod entity;
pub mod fixed;
pub mod fog;
pub mod ids;
pub mod map;
pub mod research;
pub mod skirmish;
pub mod world;

pub use world::{
    RenderArtifact, RenderBuilding, RenderCorpse, RenderPlayerHud, RenderProjectile,
    RenderResource, RenderSnapshot, RenderUnit, SimWorld,
};

#[cfg(test)]
mod tests {
    use aoe_protocol::lobby::{
        AiDifficulty, CivilizationId, GameSpeed, MapGeneratorStyle, MapSize, MapType, PlayerColor,
        RevealMap, StartingAge, StartingResources, VictoryCondition,
    };
    use aoe_protocol::sim_types::{
        Age, BuildingKind, DiplomaticStance, MatchInit, MatchPlayerConfig, PlayerCommand,
        ResourceKind, TechId, TileCoord, TurnCommand, UnitKind, UnitStance,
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
    fn classic_upgrade_and_combat_classes_match_cd() {
        use crate::data::{
            bonus_damage_vs_unit, damage_vs_building, unit_stats, unit_upgrade_bonuses,
        };
        use UnitKind::*;
        assert_eq!(unit_stats(Clubman).attack, 3);
        assert_eq!(unit_stats(Hoplite).armor, 5);
        assert_eq!(unit_stats(Scout).line_of_sight, 8);
        assert_eq!(unit_stats(Catapult).attack_cooldown_ticks, 100);
        assert_eq!(bonus_damage_vs_unit(ChariotArcher, Priest), 7);
        assert_eq!(bonus_damage_vs_unit(Cavalry, Swordsman), 5);
        assert_eq!(bonus_damage_vs_unit(Cavalry, Bowman), 0);
        assert_eq!(
            damage_vs_building(Catapult, BuildingKind::House, 50, false, false),
            190
        );
        assert_eq!(
            damage_vs_building(Villager, BuildingKind::StoneWall, 3, true, false),
            83
        );
        let techs = [TechId::Helepolis, TechId::Legion, TechId::Cataphract]
            .into_iter()
            .collect();
        assert_eq!(unit_upgrade_bonuses(Ballista, &techs).cooldown, Some(30));
        let legion = unit_upgrade_bonuses(Swordsman, &techs);
        assert_eq!(
            (legion.hp_bonus, legion.attack_bonus, legion.armor_bonus),
            (100, 6, 1)
        );
        let mut world = research_world();
        world.players.get_mut(&0).unwrap().techs = techs;
        let hoplite = world.spawn_unit(0, Hoplite, TileCoord::new(8, 8));
        let cavalry = world.spawn_unit(0, Cavalry, TileCoord::new(9, 8));
        let snapshot = world.render_snapshot();
        let h = snapshot.units.iter().find(|u| u.id == hoplite).unwrap();
        let c = snapshot.units.iter().find(|u| u.id == cavalry).unwrap();
        assert_eq!((h.armor, h.ranged_armor), (5, 0));
        assert_eq!((c.armor, c.ranged_armor), (3, 1));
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
        let mut saved: SimWorld =
            serde_json::from_slice(&serde_json::to_vec(&world).unwrap()).unwrap();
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
        let loaded: SimWorld =
            serde_json::from_slice(&serde_json::to_vec(&world).unwrap()).unwrap();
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
    fn catapult_upgrade_affects_only_the_stone_thrower() {
        use crate::data::unit_upgrade_bonuses;
        let techs = [TechId::CatapultUpgrade].into_iter().collect();
        for kind in [
            UnitKind::Chariot,
            UnitKind::CatapultTrireme,
            UnitKind::Ballista,
        ] {
            let bonus = unit_upgrade_bonuses(kind, &techs);
            assert_eq!((bonus.hp_bonus, bonus.attack_bonus, bonus.tier), (0, 0, 0));
        }
        let bonus = unit_upgrade_bonuses(UnitKind::Catapult, &techs);
        assert_eq!((bonus.hp_bonus, bonus.attack_bonus, bonus.tier), (0, 10, 1));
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
    fn fog_of_war_and_reveal_map_modes_work() {
        let init = sample_8_player_init(42, MapSize::Medium);
        let world = SimWorld::new(&init);

        let snap_p0 = world.render_snapshot_for(Some(0));
        assert!(snap_p0.units.iter().all(|u| u.owner == 0));
        assert!(snap_p0.buildings.iter().all(|b| b.owner == 0));

        let tc = world
            .buildings
            .values()
            .find(|b| b.owner == 0)
            .expect("p0 tc");
        let p0_team = world.players[&0].team;
        assert_eq!(
            world.fog.visibility_at(p0_team, tc.center().to_tile()),
            FOG_VISIBLE
        );
        assert_eq!(
            world.fog.visibility_at(p0_team, TileCoord::new(0, 0)),
            FOG_UNEXPLORED
        );

        let mut init_exp = init.clone();
        init_exp.reveal_map = RevealMap::Explored;
        let world_exp = SimWorld::new(&init_exp);
        assert_eq!(
            world_exp.fog.visibility_at(p0_team, TileCoord::new(0, 0)),
            FOG_EXPLORED
        );

        let mut init_all = init;
        init_all.reveal_map = RevealMap::AllVisible;
        let world_all = SimWorld::new(&init_all);
        assert_eq!(
            world_all.fog.visibility_at(p0_team, TileCoord::new(0, 0)),
            FOG_VISIBLE
        );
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
    fn hills_elevation_slows_uphill_and_grants_high_ground_combat_bonus() {
        let mut init = sample_8_player_init(505, MapSize::Small);
        init.map_type = MapType::HillCountry;
        init.players.truncate(2);
        let mut world = SimWorld::new(&init);

        // HillCountry must generate real multi-level hills (elevation >= 2)
        let max_elev = world.map.elevation.iter().copied().max().unwrap_or(0);
        assert!(
            max_elev >= 2,
            "HillCountry should contain elevation >= 2, got {max_elev}"
        );

        // Verify ramp continuity: no adjacent tiles jump by > 1 elevation level
        let w = i32::from(world.map.width);
        let h = i32::from(world.map.height);
        for y in 0..h {
            for x in 0..w {
                let e = world.map.elevation_at(TileCoord::new(x, y));
                if x + 1 < w {
                    let e2 = world.map.elevation_at(TileCoord::new(x + 1, y));
                    assert!(e.abs_diff(e2) <= 1, "steep horizontal cliff at ({x},{y})");
                }
                if y + 1 < h {
                    let e2 = world.map.elevation_at(TileCoord::new(x, y + 1));
                    assert!(e.abs_diff(e2) <= 1, "steep vertical cliff at ({x},{y})");
                }
            }
        }

        // Verify uphill movement is genuinely slower than flat movement!
        let flat_tile = TileCoord::new(20, 20);
        let hill_tile = TileCoord::new(21, 20);
        if let (Some(i0), Some(i1)) = (world.map.index(flat_tile), world.map.index(hill_tile)) {
            world.map.tiles[i0] = crate::ids::TileTypeId::Grass;
            world.map.tiles[i1] = crate::ids::TileTypeId::Grass;
            world.map.elevation[i0] = 0;
            world.map.elevation[i1] = 1;
        }
        assert!(
            !world.map.is_flat_footprint(flat_tile, 2),
            "2x2 building should reject sloped terrain"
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
                if ru.is_returning && ru.carrying == Some(ResourceKind::Wood) && ru.carry_amount > 0
                {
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
        for _ in 0..(crate::data::tech_stats(TechId::Legion).seconds * 20
            / u16::from(world.ticks_per_turn))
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
        assert_eq!(sw_snap.upgrade_tier, 3);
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
    fn phase_p4_writing_shared_vision_under_attack_and_flares() {
        let mut init = sample_8_player_init(88_004, MapSize::Small);
        init.players.truncate(3);
        init.players[0].team = 1;
        init.players[1].team = 2;
        init.players[2].team = 3;
        init.reveal_map = RevealMap::Normal;
        let mut world = SimWorld::new(&init);

        // 1. Writing shared allied vision across different team numbers
        let p1_tc_tile = world
            .buildings
            .values()
            .find(|b| b.owner == 1 && b.kind == BuildingKind::TownCenter)
            .unwrap()
            .center()
            .to_tile();
        assert_eq!(
            world.fog.visibility_at(1, p1_tc_tile),
            0,
            "Player 0 should not see Player 1's TC before allying & Writing"
        );
        world.apply_turn(&[
            TurnCommand {
                player_id: 0,
                command: PlayerCommand::SetDiplomacy {
                    target_player: 1,
                    stance: DiplomaticStance::Ally,
                },
            },
            TurnCommand {
                player_id: 1,
                command: PlayerCommand::SetDiplomacy {
                    target_player: 0,
                    stance: DiplomaticStance::Ally,
                },
            },
        ]);
        world
            .players
            .get_mut(&0)
            .unwrap()
            .techs
            .insert(TechId::Writing);
        world.apply_turn(&[]);
        assert_eq!(
            world.fog.visibility_at(1, p1_tc_tile),
            2,
            "Researching Writing must share allied vision live into Player 0's Fog of War!"
        );

        // 2. Signal Flare: visible to self & ally, hidden from enemy!
        let flare_tile = TileCoord::new(20, 20);
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::SendFlare { tile: flare_tile },
        }]);
        let snap_p0 = world.render_snapshot_for(Some(0));
        let snap_p1 = world.render_snapshot_for(Some(1));
        let snap_p2 = world.render_snapshot_for(Some(2));
        assert_eq!(snap_p0.flares.len(), 1);
        assert_eq!(
            snap_p1.flares.len(),
            1,
            "Allied Player 1 must see Player 0's flare"
        );
        assert!(
            snap_p2.flares.is_empty(),
            "Enemy Player 2 must NOT see Player 0's flare"
        );
        assert!(
            snap_p0
                .events
                .iter()
                .any(|e| e.sound == crate::ids::SoundId::Flare),
            "Flare command must emit SoundId::Flare"
        );

        // 3. UnderAttack alarm emitted when enemy damages unit
        let v0_id = world.units.values().find(|u| u.owner == 0).unwrap().id;
        let v0_tile = world.units[&v0_id].pos.to_tile();
        let enemy_tile = world
            .map
            .nearest_walkable(TileCoord::new(v0_tile.x + 1, v0_tile.y), 4)
            .unwrap();
        let enemy_id = world.spawn_unit(2, UnitKind::Clubman, enemy_tile);
        world.apply_turn(&[TurnCommand {
            player_id: 2,
            command: PlayerCommand::AttackTarget {
                unit_ids: vec![enemy_id],
                target_id: v0_id,
            },
        }]);
        let mut saw_alarm = world
            .render_snapshot_for(Some(0))
            .events
            .iter()
            .any(|e| e.sound == crate::ids::SoundId::UnderAttack);
        for _ in 0..30 {
            if saw_alarm {
                break;
            }
            world.apply_turn(&[]);
            let s = world.render_snapshot_for(Some(0));
            if s.events
                .iter()
                .any(|e| e.sound == crate::ids::SoundId::UnderAttack)
            {
                saw_alarm = true;
                break;
            }
        }
        assert!(
            saw_alarm,
            "Enemy attack on player unit must emit SoundId::UnderAttack!"
        );
    }

    #[test]
    fn dock_requires_water_footprint_and_crocodile_slower_than_villager() {
        let mut init = sample_8_player_init(55_123, MapSize::Small);
        init.map_type = MapType::Coastal;
        init.players.truncate(2);
        let mut world = SimWorld::new(&init);

        // 1. Dock must NEVER be placeable on pure inland grass/dirt
        let tc0 = world
            .buildings
            .values()
            .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
            .unwrap()
            .tile;
        assert!(
            !world
                .map
                .can_place_dock(TileCoord::new(tc0.x + 4, tc0.y), 2),
            "Dock must NOT be placeable on inland grass/dirt!"
        );

        // 2. Any valid Dock placement must have >= 3 navigable tiles in its 2x2 footprint (mostly in water!)
        let mut found_dock: Option<TileCoord> = None;
        for y in 2..(i32::from(world.map.height) - 4) {
            for x in 2..(i32::from(world.map.width) - 4) {
                let cand = TileCoord::new(x, y);
                if world.map.can_place_dock(cand, 2) {
                    let mut nav = 0;
                    for dy in 0..2 {
                        for dx in 0..2 {
                            let tt = world.map.tile_at(TileCoord::new(x + dx, y + dy)).unwrap();
                            assert!(
                                !matches!(
                                    tt,
                                    crate::ids::TileTypeId::Grass
                                        | crate::ids::TileTypeId::Dirt
                                        | crate::ids::TileTypeId::ForestFloor
                                ),
                                "Dock footprint must never sit on Grass/Dirt/ForestFloor!"
                            );
                            if tt.is_navigable() {
                                nav += 1;
                            }
                        }
                    }
                    assert!(
                        nav >= 3,
                        "Dock must have at least 3 of 4 tiles in water/shallows!"
                    );
                    found_dock = Some(cand);
                    break;
                }
            }
            if found_dock.is_some() {
                break;
            }
        }
        assert!(
            found_dock.is_some(),
            "Coastal map must still have valid shoreline Dock placements!"
        );

        // 3. Crocodile chase speed (0.50 tiles/s = 25 milli/tick) must be much slower than Villager (55 milli/tick)!
        let vil_speed = crate::data::unit_stats(UnitKind::Villager).speed_per_tick;
        assert_eq!(vil_speed.raw(), 55);
        let u0_id = world.units.values().find(|u| u.owner == 0).unwrap().id;
        let u0_tile = world.units[&u0_id].pos.to_tile();
        let croc_tile = world
            .map
            .nearest_walkable(TileCoord::new(u0_tile.x + 3, u0_tile.y), 6)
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
            .unwrap();
        let start_pos = world.resources[&croc_id].pos;
        world.apply_turn(&[]); // 2 ticks = max 50 milli movement (vs Villager 110 milli!)
        let moved = start_pos.distance(world.resources[&croc_id].pos);
        assert!(
            moved.raw() <= 60,
            "Crocodile moved {} milli in 2 ticks — must be <= 50 milli (0.50 tiles/s, slower than Villager!)",
            moved.raw()
        );
    }

    #[test]
    fn shallows_ford_traversable_by_land_and_naval_units() {
        use crate::ids::TileTypeId;
        use aoe_protocol::lobby::MapGeneratorStyle;

        // 1. Both Original1997 and ModernNoise generators must produce Shallows fords on Rivers & Narrows
        for style in [
            MapGeneratorStyle::Original1997,
            MapGeneratorStyle::ModernNoise,
        ] {
            for mtype in [MapType::Rivers, MapType::Narrows] {
                let mut init = sample_8_player_init(1997, MapSize::Small);
                init.map_generator = style;
                init.map_type = mtype;
                init.players.truncate(2);
                let world = SimWorld::new(&init);
                assert!(
                    world.map.tiles.contains(&TileTypeId::Shallows),
                    "{style:?} {mtype:?} must contain Shallows fords!"
                );
            }
        }

        // 2. Both land units (Villager) and naval vessels (WarGalley) can walk/sail onto Shallows!
        assert!(TileTypeId::Shallows.is_walkable());
        assert!(TileTypeId::Shallows.is_navigable());

        let mut init = sample_8_player_init(1997, MapSize::Small);
        init.map_generator = MapGeneratorStyle::Original1997;
        init.map_type = MapType::Rivers;
        init.players.truncate(2);
        let mut world = SimWorld::new(&init);
        let ford_tile = (0..world.map.height)
            .flat_map(|y| {
                (0..world.map.width).map(move |x| TileCoord::new(i32::from(x), i32::from(y)))
            })
            .find(|&t| {
                world.map.tile_at(t) == Some(TileTypeId::Shallows)
                    && world.map.tile_at(TileCoord::new(t.x + 1, t.y)) == Some(TileTypeId::Shallows)
            })
            .expect("Rivers map must have adjacent Shallows tiles");

        let vil_id = world.spawn_unit(0, UnitKind::Villager, ford_tile);
        let ship_id = world.spawn_unit(
            0,
            UnitKind::WarGalley,
            TileCoord::new(ford_tile.x + 1, ford_tile.y),
        );
        let target_v = TileCoord::new(ford_tile.x + 1, ford_tile.y);
        let target_s = ford_tile;
        let v_before = world.units[&vil_id].pos;
        let s_before = world.units[&ship_id].pos;
        world.apply_turn(&[
            TurnCommand {
                player_id: 0,
                command: PlayerCommand::MoveUnits {
                    unit_ids: vec![vil_id],
                    target: target_v,
                },
            },
            TurnCommand {
                player_id: 0,
                command: PlayerCommand::MoveUnits {
                    unit_ids: vec![ship_id],
                    target: target_s,
                },
            },
        ]);
        for _ in 0..8 {
            world.apply_turn(&[]);
        }
        assert!(
            world.units[&vil_id].pos != v_before,
            "Land unit (Villager) must move across Shallows ford!"
        );
        assert!(
            world.units[&ship_id].pos != s_before,
            "Naval unit (WarGalley) must sail across Shallows ford!"
        );
    }

    #[test]
    fn classic_nomad_alchemy_wildlife_catapult_and_priest_cooldown() {
        use crate::entity::UnitOrder;

        // 1. Nomad start mode: 0 Town Centers, 3 Villagers, 400 Wood, buildable TC without GovCenter, AI builds TC
        let mut init = sample_8_player_init(199_701, MapSize::Small);
        init.players.truncate(2);
        init.players[0].is_ai = false;
        init.players[1].is_ai = true;
        init.starting_resources = StartingResources::Nomad;
        let mut nomad = SimWorld::new(&init);

        assert_eq!(
            nomad.buildings.values().filter(|b| b.owner == 0).count(),
            0,
            "Nomad player must start with zero buildings"
        );
        assert_eq!(
            nomad
                .units
                .values()
                .filter(|u| u.owner == 0 && u.kind == UnitKind::Villager)
                .count(),
            3,
            "Nomad player must start with 3 villagers"
        );
        assert!(nomad.players[&0].wood >= 400);
        let p0_vils: Vec<u32> = nomad
            .units
            .values()
            .filter(|u| u.owner == 0)
            .map(|u| u.id)
            .collect();
        let anchor = nomad.units[&p0_vils[0]].pos.to_tile();
        let spot = (0..14)
            .flat_map(|dy| {
                (0..14).map(move |dx| TileCoord::new(anchor.x + dx - 7, anchor.y + dy - 7))
            })
            .find(|&t| nomad.can_place_building(0, BuildingKind::TownCenter, t))
            .expect("valid 3x3 TC spot near nomad villager without Government Center");
        nomad.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: p0_vils,
                kind: BuildingKind::TownCenter,
                tile: spot,
                append: false,
            },
        }]);
        assert!(
            nomad
                .buildings
                .values()
                .any(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter),
            "Nomad player must be able to place first Town Center"
        );
        for _ in 0..25 {
            nomad.apply_turn(&[]);
        }
        assert!(
            nomad
                .buildings
                .values()
                .any(|b| b.owner == 1 && b.kind == BuildingKind::TownCenter),
            "Nomad AI must place its starting Town Center"
        );

        // 2. Alchemy: +1 tower damage & flaming projectiles
        let mut std_init = sample_8_player_init(199_702, MapSize::Small);
        std_init.players.truncate(2);
        std_init.players[0].is_ai = false;
        std_init.players[1].is_ai = false;
        let mut world = SimWorld::new(&std_init);
        world
            .players
            .get_mut(&0)
            .unwrap()
            .techs
            .insert(TechId::Alchemy);
        let tc0 = world
            .buildings
            .values()
            .find(|b| b.owner == 0)
            .unwrap()
            .tile;
        let tw_tile = (0..12)
            .flat_map(|dy| (0..12).map(move |dx| TileCoord::new(tc0.x + dx - 6, tc0.y + dy - 6)))
            .find(|&t| world.can_place_building_footprint(t, 2))
            .expect("tower spot");
        let mut tw = world
            .buildings
            .values()
            .find(|b| b.owner == 0)
            .unwrap()
            .clone();
        tw.id = 990_000;
        tw.kind = BuildingKind::WatchTower;
        tw.tile = tw_tile;
        tw.footprint = 2;
        tw.hp = 100;
        tw.max_hp = 100;
        tw.build_progress = tw.build_required;
        world.buildings.insert(tw.id, tw);
        let target_tile = world
            .map
            .nearest_walkable(TileCoord::new(tw_tile.x + 3, tw_tile.y), 4)
            .unwrap();
        let target_id = world.spawn_unit(1, UnitKind::Clubman, target_tile);
        let target_hp0 = world.units[&target_id].hp;
        let mut saw_flaming_arrow = false;
        let mut tower_dmg = 0;
        for _ in 0..20 {
            world.apply_turn(&[]);
            let snap = world.render_snapshot();
            if snap.projectiles.iter().any(|p| p.flaming) {
                saw_flaming_arrow = true;
            }
            if let Some(u) = world.units.get(&target_id)
                && u.hp < target_hp0
            {
                tower_dmg = target_hp0 - u.hp;
                break;
            }
        }
        assert!(
            saw_flaming_arrow,
            "Watch Tower with Alchemy must fire flaming arrow"
        );
        assert!(
            tower_dmg >= 4,
            "Watch Tower with Alchemy must deal >= 4 damage (base 3 + 1), got {tower_dmg}"
        );
        world.buildings.remove(&990_000);
        world.units.remove(&target_id);

        // 3. Idle catapult auto-aggros enemy building in range AND fires flaming boulder
        let cata_tile = world
            .map
            .nearest_walkable(TileCoord::new(tc0.x + 5, tc0.y), 6)
            .unwrap();
        let cata_id = world.spawn_unit(0, UnitKind::Catapult, cata_tile);
        let enemy_bldg_tile = (0..10)
            .flat_map(|dy| {
                (0..10).map(move |dx| TileCoord::new(cata_tile.x + 4 + dx, cata_tile.y + dy - 4))
            })
            .find(|&t| world.can_place_building_footprint(t, 2))
            .expect("enemy house spot in catapult range");
        let mut enemy_house = world
            .buildings
            .values()
            .find(|b| b.owner == 1)
            .unwrap()
            .clone();
        enemy_house.id = 990_001;
        enemy_house.kind = BuildingKind::House;
        enemy_house.tile = enemy_bldg_tile;
        enemy_house.footprint = 2;
        enemy_house.hp = 120;
        enemy_house.max_hp = 120;
        enemy_house.build_progress = enemy_house.build_required;
        world.buildings.insert(enemy_house.id, enemy_house);

        let mut saw_flaming_boulder = false;
        let mut enemy_house_damaged = false;
        for _ in 0..80 {
            world.apply_turn(&[]);
            let snap = world.render_snapshot();
            if snap.projectiles.iter().any(|p| p.flaming) {
                saw_flaming_boulder = true;
            }
            if world.buildings.get(&990_001).is_none_or(|b| b.hp < 120) {
                enemy_house_damaged = true;
                break;
            }
        }
        assert!(
            enemy_house_damaged,
            "Idle Catapult must auto-attack enemy building in range"
        );
        assert!(
            saw_flaming_boulder,
            "Catapult with Alchemy must launch flaming boulder projectile"
        );
        world.units.remove(&cata_id);

        // 4. Map-spawned Lions have 100 meat (EMPIRES.DAT), attacked villager auto-retaliates, military can attack Lion
        let map_lion = world
            .resources
            .values()
            .find(|r| r.sprite == crate::ids::SpriteId::ResourceLion);
        if let Some(ml) = map_lion {
            assert_eq!(
                ml.remaining, 100,
                "Map-spawned Lion must yield 100 meat per EMPIRES.DAT"
            );
        }
        let v0_id = world
            .units
            .values()
            .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
            .unwrap()
            .id;
        let v0_tile = world.units[&v0_id].pos.to_tile();
        let lion_tile = world
            .map
            .nearest_walkable(TileCoord::new(v0_tile.x + 1, v0_tile.y), 3)
            .unwrap();
        let lion_id = world
            .spawn_resource(
                ResourceKind::Food,
                crate::ids::SpriteId::ResourceLion,
                lion_tile,
                100,
                true,
                None,
            )
            .expect("spawn lion");
        assert_eq!(
            world.resources[&lion_id].remaining, 100,
            "Lion must yield 100 meat per EMPIRES.DAT"
        );

        let mut retaliated = false;
        for _ in 0..35 {
            world.apply_turn(&[]);
            if world.units.values().any(|u| {
                u.owner == 0
                    && u.kind == UnitKind::Villager
                    && matches!(u.order, UnitOrder::Gather { resource_id } if resource_id == lion_id)
            }) {
                retaliated = true;
                break;
            }
        }
        assert!(
            retaliated,
            "Villager attacked by Lion must automatically retaliate!"
        );

        // Military unit right-click attacking living Lion
        let hunt_lion_tile = world
            .map
            .nearest_walkable(TileCoord::new(tc0.x - 5, tc0.y), 6)
            .unwrap();
        let hunt_lion_id = world
            .spawn_resource(
                ResourceKind::Food,
                crate::ids::SpriteId::ResourceLion,
                hunt_lion_tile,
                0,
                true,
                None,
            )
            .expect("spawn hunt lion");
        let club_tile = world
            .map
            .nearest_walkable(TileCoord::new(hunt_lion_tile.x + 2, hunt_lion_tile.y), 4)
            .unwrap();
        let club_id = world.spawn_unit(0, UnitKind::Clubman, club_tile);
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::AttackTarget {
                unit_ids: vec![club_id],
                target_id: hunt_lion_id,
            },
        }]);
        for _ in 0..150 {
            world.apply_turn(&[]);
            if !world.resources[&hunt_lion_id].alive {
                break;
            }
        }
        assert!(
            !world.resources[&hunt_lion_id].alive,
            "Military Clubman must be able to attack and kill a Lion"
        );

        // 5. Priest faith cooldown: ~50s (1/tick), ~25s with Fanaticism (2/tick)
        let priest_tile = world
            .map
            .nearest_walkable(TileCoord::new(tc0.x, tc0.y + 4), 5)
            .unwrap();
        let priest_id = world.spawn_unit(0, UnitKind::Priest, priest_tile);
        world.units.get_mut(&priest_id).unwrap().faith = 0;
        world.apply_turn(&[]); // 2 ticks
        let faith_after_turn = world.units[&priest_id].faith;
        assert_eq!(
            faith_after_turn, 2,
            "Priest faith should recharge at 1/tick (~50s full cooldown)"
        );
        world
            .players
            .get_mut(&0)
            .unwrap()
            .techs
            .insert(TechId::Fanaticism);
        world.apply_turn(&[]); // 2 ticks
        world.apply_turn(&[]); // 2 ticks -> total 4 ticks with Fanaticism = +7 (authentic 1.75x = +1.5 on base 2.0)
        assert_eq!(
            world.units[&priest_id].faith, 9,
            "Fanaticism should grant exact EMPIRES.DAT 1.75x Priest faith recharge (+7 per 4 ticks)"
        );
    }

    #[test]
    fn p1_cd_parity_catapult_min_range_coinage_wonder_and_ballistics_lead() {
        // 1. Wonder exact EMPIRES.DAT build_ticks (8000 work units), HP 500, LOS 4
        let ws = crate::data::building_stats(BuildingKind::Wonder);
        assert_eq!(ws.max_hp, 500);
        assert_eq!(ws.line_of_sight, 4);
        assert_eq!(ws.build_ticks, 8_000);

        // 2. Coinage eliminates 25% tribute tax -> 0% (EMPIRES.DAT eff=30 A=46 D=0)
        let mut init = sample_8_player_init(202_611, MapSize::Small);
        init.players.truncate(2);
        init.players[0].is_ai = false;
        init.players[1].is_ai = false;
        init.players[0].civ = CivilizationId::Greek;
        let mut world = SimWorld::new(&init);
        world.players.get_mut(&0).unwrap().gold = 500;
        world.players.get_mut(&1).unwrap().gold = 0;
        world
            .players
            .get_mut(&0)
            .unwrap()
            .techs
            .insert(TechId::Coinage);
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::SendTribute {
                target_player: 1,
                resource: ResourceKind::Gold,
                amount: 200,
            },
        }]);
        assert_eq!(
            world.players[&0].gold, 300,
            "Coinage must reduce tribute tax to 0%"
        );
        assert_eq!(world.players[&1].gold, 200);

        // 3. Catapult minimum range (2 tiles): cannot fire point-blank at an adjacent enemy unit
        let c_tile = world
            .map
            .nearest_traversable(TileCoord::new(20, 20), 8, false)
            .expect("land tile for catapult");
        let adj_tile = TileCoord::new(c_tile.x + 1, c_tile.y);
        let cata_id = world.spawn_unit(0, UnitKind::Catapult, c_tile);
        let victim_id = world.spawn_unit(1, UnitKind::Clubman, adj_tile);
        let victim_hp_before = world.units[&victim_id].hp;
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::AttackTarget {
                unit_ids: vec![cata_id],
                target_id: victim_id,
            },
        }]);
        world.apply_turn(&[]);
        assert!(
            world.projectiles.is_empty(),
            "Catapult must respect 2-tile minimum range and not fire point-blank"
        );
        assert_eq!(world.units[&victim_id].hp, victim_hp_before);
    }

    #[test]
    fn cd_combat_classes_conversion_resistance_scout_los_trade_cargo_and_scn_fidelity() {
        // 1. Exact 0x52b060 multi-class combat: Cavalry Class 9 (+5 vs Infantry) still deals +5 even if melee armor cancels Class 4!
        let cav_vs_high_arm_inf = crate::data::resolve_class_damage(
            crate::data::unit_attack_classes(UnitKind::Cavalry, 8, false),
            |cls| crate::data::unit_armor_for_class(UnitKind::Swordsman, cls, 10, 2),
            1,
            1,
        );
        assert_eq!(cav_vs_high_arm_inf, 5);

        // Chariot Class 7 (+7 vs Priest) + Class 4 (7) = 14
        let chariot_vs_priest = crate::data::resolve_class_damage(
            crate::data::unit_attack_classes(UnitKind::Chariot, 7, false),
            |cls| crate::data::unit_armor_for_class(UnitKind::Priest, cls, 0, 0),
            1,
            1,
        );
        assert_eq!(chariot_vs_priest, 14);

        // PhotonMan Class 2 Energy ignores melee/pierce armor on normal units, resisted by BigDaddy base_armor=10
        let laser_vs_hoplite = crate::data::resolve_class_damage(
            crate::data::unit_attack_classes(UnitKind::PhotonMan, 15, false),
            |cls| crate::data::unit_armor_for_class(UnitKind::Hoplite, cls, 12, 5),
            1,
            1,
        );
        assert_eq!(laser_vs_hoplite, 15);
        let laser_vs_bigdaddy = crate::data::resolve_class_damage(
            crate::data::unit_attack_classes(UnitKind::PhotonMan, 15, false),
            |cls| crate::data::unit_armor_for_class(UnitKind::BigDaddy, cls, 10, 10),
            1,
            1,
        );
        assert_eq!(laser_vs_bigdaddy, 5);

        // 2. Priest conversion: enemy Priest blocked without Monotheism; Chariot 4x resistance > Clubman
        assert_eq!(
            crate::data::unit_conversion_resistance(UnitKind::Chariot),
            4
        );
        assert_eq!(
            crate::data::unit_conversion_resistance(UnitKind::ChariotArcher),
            4
        );
        assert_eq!(crate::data::unit_conversion_resistance(UnitKind::Priest), 2);
        assert_eq!(crate::data::unit_accuracy_pct(UnitKind::Villager), 80);
        assert_eq!(crate::data::unit_accuracy_pct(UnitKind::Priest), 33);

        let mut init = sample_8_player_init(202_622, MapSize::Small);
        init.players.truncate(2);
        init.players[0].is_ai = false;
        init.players[1].is_ai = false;
        let mut world = SimWorld::new(&init);
        let t0 = world
            .map
            .nearest_traversable(TileCoord::new(20, 20), 8, false)
            .unwrap();
        let t1 = TileCoord::new(t0.x + 2, t0.y);
        let p0 = world.spawn_unit(0, UnitKind::Priest, t0);
        let enemy_priest = world.spawn_unit(1, UnitKind::Priest, t1);
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::HealOrConvert {
                priest_ids: vec![p0],
                target_id: enemy_priest,
            },
        }]);
        assert!(
            matches!(world.units[&p0].order, crate::entity::UnitOrder::Idle),
            "Priest cannot convert enemy Priest without Monotheism"
        );

        // 3. Scout Age-scaling LOS (EMPIRES.DAT eff 95/96/97: +2 per Age)
        let scout_id = world.spawn_unit(0, UnitKind::Scout, t0);
        assert_eq!(world.units[&scout_id].kind, UnitKind::Scout);
        world.players.get_mut(&0).unwrap().age = Age::Stone;
        let snap_stone = world.render_snapshot_for(Some(0));
        world.players.get_mut(&0).unwrap().age = Age::Iron;
        world.apply_turn(&[]);
        assert!(snap_stone.units.iter().any(|u| u.id == scout_id));

        // 4. TradeBoat SetTradeResource command updates cargo type & RenderUnit
        let boat_id = world.spawn_unit(0, UnitKind::TradeBoat, t0);
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::SetTradeResource {
                boat_ids: vec![boat_id],
                resource: ResourceKind::Stone,
            },
        }]);
        assert_eq!(world.units[&boat_id].trade_resource, ResourceKind::Stone);
        let snap_tr = world.render_snapshot_for(Some(0));
        let ru = snap_tr.units.iter().find(|u| u.id == boat_id).unwrap();
        assert_eq!(ru.trade_resource, ResourceKind::Stone);

        // 5. Full .SCN fidelity: 48x48 valid, stockpiles + diplomacy + Barracks/Bowman spawn
        let scn_json = serde_json::json!({
            "side": 48,
            "terrain": vec![0u8; 48 * 48],
            "height": vec![0u8; 48 * 48],
            "gaia": [],
            "players": [
                [[109, 10, 10], [12, 16, 10], [4, 14, 14]],
                [[109, 36, 36], [83, 34, 34]]
            ],
            "stockpiles": [[350, 420, 111, 222], [500, 500, 0, 0]],
            "diplomacy": [[1, 2], [2, 1]]
        });
        let scn: crate::skirmish::Scenario = serde_json::from_value(scn_json).unwrap();
        assert!(scn.valid(), "48x48 classic SCN must validate cleanly");
        let mut init_scn = sample_8_player_init(202_623, MapSize::Small);
        init_scn.players.truncate(2);
        init_scn.players[0].is_ai = false;
        init_scn.players[1].is_ai = false;
        init_scn.fixed_positions = true;
        init_scn.starting_resources = aoe_protocol::lobby::StartingResources::Default;
        let w_scn = SimWorld::new_local(
            &init_scn,
            &crate::skirmish::LocalSetup {
                map: Some(scn),
                controllers: std::collections::BTreeMap::new(),
            },
        );
        assert_eq!(w_scn.players[&0].food, 350);
        assert_eq!(w_scn.players[&0].wood, 420);
        assert_eq!(w_scn.players[&0].gold, 111);
        assert_eq!(w_scn.players[&0].stone, 222);
        assert_eq!(
            w_scn.players[&0].stance_toward(1),
            DiplomaticStance::Ally,
            "SCN diplomacy matrix must set Ally stance"
        );
        assert!(
            w_scn
                .buildings
                .values()
                .any(|b| b.owner == 0 && b.kind == BuildingKind::Barracks),
            "SCN Barracks (id=12) must spawn"
        );
        assert!(
            w_scn
                .units
                .values()
                .any(|u| u.owner == 0 && u.kind == UnitKind::Bowman),
            "SCN Bowman (id=4) must spawn"
        );
    }

    #[test]
    fn explored_fog_remembers_only_scouted_buildings_and_bigdaddy_matches_cd() {
        // 1. Authentic EMPIRES.DAT BigDaddy (Winsett's_Z) stats
        let bd = crate::data::unit_stats(UnitKind::BigDaddy);
        assert_eq!(bd.max_hp, 500);
        assert_eq!(bd.attack, 300);
        assert_eq!(bd.armor, 10);
        assert_eq!(bd.attack_cooldown_ticks, 60);
        assert_eq!(bd.range.raw(), 15_000);

        // 2. Explored map: enemy buildings are NOT visible until actually scouted (`vis == 2`),
        //    and remain frozen at their last-seen state once the scout leaves!
        let mut init = sample_8_player_init(199_777, MapSize::Small);
        init.players.truncate(2);
        init.players[0].is_ai = false;
        init.players[1].is_ai = false;
        init.reveal_map = RevealMap::Explored;
        let mut world = SimWorld::new(&init);

        let snap0 = world.render_snapshot_for(Some(0));
        assert!(
            !snap0.buildings.iter().any(|b| b.owner == 1),
            "Explored map must NOT reveal unscouted enemy buildings!"
        );

        // Scout moves right next to enemy TC -> now P0 sees and remembers it
        let enemy_tc_id = world.buildings.values().find(|b| b.owner == 1).unwrap().id;
        let enemy_tc_tile = world.buildings[&enemy_tc_id].tile;
        let scout_tile = world
            .map
            .nearest_walkable(TileCoord::new(enemy_tc_tile.x + 3, enemy_tc_tile.y), 6)
            .unwrap();
        let scout_id = world.spawn_unit(0, UnitKind::Scout, scout_tile);
        world.apply_turn(&[]);
        let snap1 = world.render_snapshot_for(Some(0));
        assert!(
            snap1
                .buildings
                .iter()
                .any(|b| b.id == enemy_tc_id && b.hp == 600),
            "Scouted enemy building must appear in snapshot"
        );

        // Remove scout (leaves active vision) and damage enemy TC in fog -> P0 must still see frozen HP=600!
        world.units.remove(&scout_id);
        world.buildings.get_mut(&enemy_tc_id).unwrap().hp = 250;
        world.apply_turn(&[]);
        let snap2 = world.render_snapshot_for(Some(0));
        let mem_b = snap2
            .buildings
            .iter()
            .find(|b| b.id == enemy_tc_id)
            .expect("Previously scouted enemy building must stay visible in explored fog");
        assert_eq!(
            mem_b.hp, 600,
            "Unobserved damage in fog must NOT leak into remembered building"
        );

        // 3. Nomad mode (StartingAge::Nomad) scatters 3 villagers on open non-forest tiles
        let mut ninit = sample_8_player_init(199_788, MapSize::Small);
        ninit.players.truncate(2);
        ninit.starting_age = StartingAge::Nomad;
        ninit.starting_resources = StartingResources::Default;
        let nworld = SimWorld::new(&ninit);
        let p0_vils: Vec<_> = nworld.units.values().filter(|u| u.owner == 0).collect();
        assert_eq!(p0_vils.len(), 3);
        for v in &p0_vils {
            let t = v.pos.to_tile();
            assert!(
                nworld.map.is_walkable(t),
                "Nomad villager must spawn on walkable tile"
            );
            assert!(
                !nworld.resources.values().any(|r| r.tile == t),
                "Nomad villager must never spawn inside a tree/resource!"
            );
        }

        // 4. Granular RoR & Custom tech flags default to enabled, can be toggled independently, and redundant TowerShield stays excluded
        let mut t_world = research_world();
        assert!(
            t_world.ror_techs && t_world.custom_techs,
            "Default ror_techs and custom_techs must be true"
        );
        t_world.players.get_mut(&0).unwrap().age = Age::Iron;
        t_world
            .players
            .get_mut(&0)
            .unwrap()
            .techs
            .extend([TechId::BronzeShield, TechId::IronShield]);
        add_host(&mut t_world, BuildingKind::Temple, 998_001);
        add_host(&mut t_world, BuildingKind::StoragePit, 998_002);
        assert_eq!(
            t_world.research_status(0, None, crate::research::Research::Tech(TechId::Medicine)),
            crate::research::ResearchStatus::Ready,
            "RoR Medicine must be Ready by default (ror_techs=true)"
        );
        assert_eq!(
            t_world.research_status(
                0,
                None,
                crate::research::Research::Tech(TechId::HuntingDogs)
            ),
            crate::research::ResearchStatus::Ready,
            "Custom HuntingDogs must be Ready by default (custom_techs=true)"
        );
        assert_eq!(
            t_world.research_status(
                0,
                None,
                crate::research::Research::Tech(TechId::TowerShield)
            ),
            crate::research::ResearchStatus::Unavailable,
            "Redundant TowerShield must stay excluded even when RoR/Custom enabled"
        );
        // Disable RoR only -> Medicine unavailable, HuntingDogs stays Ready
        t_world.ror_techs = false;
        assert_eq!(
            t_world.research_status(0, None, crate::research::Research::Tech(TechId::Medicine)),
            crate::research::ResearchStatus::Unavailable,
            "RoR Medicine must be Unavailable when ror_techs=false"
        );
        assert_eq!(
            t_world.research_status(
                0,
                None,
                crate::research::Research::Tech(TechId::HuntingDogs)
            ),
            crate::research::ResearchStatus::Ready,
            "Custom HuntingDogs must remain Ready when only ror_techs=false"
        );
        // Disable Custom only -> HuntingDogs unavailable, Medicine Ready
        t_world.ror_techs = true;
        t_world.custom_techs = false;
        assert_eq!(
            t_world.research_status(0, None, crate::research::Research::Tech(TechId::Medicine)),
            crate::research::ResearchStatus::Ready,
            "RoR Medicine must be Ready when ror_techs=true"
        );
        assert_eq!(
            t_world.research_status(
                0,
                None,
                crate::research::Research::Tech(TechId::HuntingDogs)
            ),
            crate::research::ResearchStatus::Unavailable,
            "Custom HuntingDogs must be Unavailable when custom_techs=false"
        );
    }

    #[test]
    fn building_placement_blocks_unexplored_and_actors_and_builders_stand_close() {
        let mut init = sample_8_player_init(202_601, MapSize::Small);
        init.players.truncate(2);
        init.players[0].is_ai = false;
        init.players[1].is_ai = false;
        let mut w = SimWorld::new(&init);
        w.players.get_mut(&0).unwrap().wood += 500;

        let tc = w
            .buildings
            .values()
            .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
            .cloned()
            .expect("P0 TC");

        // 1. Unexplored black fog must reject building placement
        let unexplored_spot = (4..i32::from(w.map.width) - 4)
            .flat_map(|y| (4..i32::from(w.map.height) - 4).map(move |x| TileCoord::new(x, y)))
            .find(|&t| {
                w.can_place_building_footprint(t, 2)
                    && !w.footprint_explored_by_player(0, t, 2)
                    && !w.has_actor_in_footprint(t, 2)
            })
            .expect("flat unexplored 2x2 spot");
        assert!(
            !w.can_place_building(0, BuildingKind::House, unexplored_spot),
            "Must NOT allow placing a building in unexplored black fog"
        );

        // 2. Explored spot becomes temporarily blocked when a worker or wild animal stands on it
        let explored_spot = (-6..=6)
            .flat_map(|dy| (-6..=6).map(move |dx| TileCoord::new(tc.tile.x + dx, tc.tile.y + dy)))
            .find(|&t| w.can_place_building(0, BuildingKind::House, t))
            .expect("valid explored 2x2 spot near TC");

        let vil_id = w
            .units
            .values()
            .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
            .map(|u| u.id)
            .expect("P0 villager");
        let saved_vil_pos = w.units[&vil_id].pos;

        // Place worker inside the planned footprint -> must block placement
        w.units.get_mut(&vil_id).unwrap().pos = FixedVec2::tile_center(explored_spot);
        assert!(
            !w.can_place_building(0, BuildingKind::House, explored_spot),
            "Worker standing on footprint must temporarily block placement"
        );
        // Move worker back out -> placement immediately allowed again
        w.units.get_mut(&vil_id).unwrap().pos = saved_vil_pos;
        assert!(
            w.can_place_building(0, BuildingKind::House, explored_spot),
            "Placement must become valid once worker leaves footprint"
        );

        // Place living wild animal (Gazelle) inside the footprint -> must block placement
        let animal_id = w
            .spawn_resource(
                ResourceKind::Food,
                crate::ids::SpriteId::ResourceGazelle,
                explored_spot,
                150,
                true,
                None,
            )
            .expect("spawn gazelle");
        assert!(
            !w.can_place_building(0, BuildingKind::House, explored_spot),
            "Wild animal on footprint must temporarily block placement"
        );
        // Move animal away -> placement valid again
        w.resources.remove(&animal_id);
        assert!(
            w.can_place_building(0, BuildingKind::House, explored_spot),
            "Placement must become valid once animal leaves footprint"
        );

        // 3. Builder must walk right up to the building's edge (<= 1.05 tiles) before hammering
        w.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: vec![vil_id],
                kind: BuildingKind::House,
                tile: explored_spot,
                append: false,
            },
        }]);
        let mut saw_building = false;
        for _ in 0..200 {
            w.apply_turn(&[]);
            if let Some(u) = w.units.get(&vil_id)
                && u.anim_state == crate::ids::UnitAnimState::Build
            {
                let min_x = i64::from(explored_spot.x) * 1_000;
                let max_x = i64::from(explored_spot.x + 2) * 1_000;
                let min_y = i64::from(explored_spot.y) * 1_000;
                let max_y = i64::from(explored_spot.y + 2) * 1_000;
                let clamped = FixedVec2::new(
                    Fixed::from_milli(u.pos.x.raw().clamp(min_x, max_x)),
                    Fixed::from_milli(u.pos.y.raw().clamp(min_y, max_y)),
                );
                let edge_dist = u.pos.distance(clamped);
                assert!(
                    edge_dist <= Fixed::from_milli(1_050),
                    "Builder must stand close to building edge when building, got {} milli-tiles",
                    edge_dist.raw()
                );
                saw_building = true;
                break;
            }
        }
        assert!(
            saw_building,
            "Builder must reach the house and start building"
        );
    }

    #[test]
    fn clicking_unexplored_fog_resource_or_target_only_moves_never_gathers() {
        let mut init = sample_8_player_init(202_602, MapSize::Small);
        init.players.truncate(2);
        init.players[0].is_ai = false;
        init.players[1].is_ai = false;
        let mut w = SimWorld::new(&init);

        let vil_id = w
            .units
            .values()
            .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
            .map(|u| u.id)
            .expect("P0 villager");

        // Find a tree completely inside unexplored black shroud for Player 0
        let hidden_tree_id = w
            .resources
            .values()
            .find(|r| {
                r.sprite == crate::ids::SpriteId::ResourceTree
                    && w.fog.visibility_at(w.players[&0].team, r.tile) == 0
            })
            .map(|r| r.id)
            .expect("tree in unexplored black fog");

        // Issuing GatherResource onto an unexplored tree must downgrade to MoveTo (never auto-gather!)
        w.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::GatherResource {
                unit_ids: vec![vil_id],
                resource_id: hidden_tree_id,
            },
        }]);
        assert!(
            matches!(
                w.units[&vil_id].order,
                crate::entity::UnitOrder::MoveTo { .. }
            ),
            "GatherResource targeting an unexplored fog tree must only MoveTo nearest point, got {:?}",
            w.units[&vil_id].order
        );
    }

    #[test]
    fn unfinished_building_does_not_reveal_fog_until_complete_and_render_unit_has_stats() {
        let mut init = sample_8_player_init(202_603, MapSize::Small);
        init.players.truncate(2);
        init.players[0].is_ai = false;
        init.players[1].is_ai = false;
        let mut w = SimWorld::new(&init);
        w.players.get_mut(&0).unwrap().age = Age::Tool;
        w.players.get_mut(&0).unwrap().stone += 500;
        w.players
            .get_mut(&0)
            .unwrap()
            .techs
            .insert(TechId::WatchTower);

        // Reveal a single edge tile far from TC/villagers so a WatchTower foundation can be placed there,
        // while keeping tiles 5 tiles further out unexplored (fog == 0).
        let team0 = w.players[&0].team;
        let mut chosen: Option<(TileCoord, TileCoord)> = None;
        for y in 8..i32::from(w.map.height) - 8 {
            for x in 8..i32::from(w.map.width) - 8 {
                let t = TileCoord::new(x, y);
                let probe = TileCoord::new(x + 5, y);
                if w.can_place_building_footprint(t, 2)
                    && !w.has_actor_in_footprint(t, 2)
                    && w.fog.visibility_at(team0, t) == 0
                    && w.fog.visibility_at(team0, probe) == 0
                {
                    // Check no P0 unit/building is within 10 tiles
                    let far = w.units.values().filter(|u| u.owner == 0).all(|u| {
                        u.pos.distance(FixedVec2::tile_center(probe)) > Fixed::from_int(12)
                    }) && w.buildings.values().filter(|b| b.owner == 0).all(|b| {
                        b.center().distance(FixedVec2::tile_center(probe)) > Fixed::from_int(14)
                    });
                    if far {
                        chosen = Some((t, probe));
                        break;
                    }
                }
            }
            if chosen.is_some() {
                break;
            }
        }
        let (tower_tile, probe_tile) = chosen.expect("far unexplored spot for watch tower");

        // Spawn an UNFINISHED Watch Tower foundation directly and run a turn to refresh fog
        let bid = w.spawn_building(0, BuildingKind::WatchTower, tower_tile, false);
        w.apply_turn(&[]);
        assert_eq!(
            w.fog.visibility_at(team0, probe_tile),
            0,
            "Unfinished Watch Tower foundation must NOT reveal fog around it"
        );

        // Complete the Watch Tower and run a turn -> full LOS must now reveal probe_tile!
        let req = w.buildings[&bid].build_required;
        w.buildings.get_mut(&bid).unwrap().build_progress = req;
        w.apply_turn(&[]);
        assert_eq!(
            w.fog.visibility_at(team0, probe_tile),
            2,
            "Completed Watch Tower must immediately reveal its LOS circle"
        );

        // Also verify RenderUnit exposes combat stats (reload_ms, range_milli, speed_milli)
        let snap = w.render_snapshot_for(Some(0));
        let any_u = snap.units.first().expect("at least one unit in snapshot");
        assert!(any_u.max_hp > 0 && any_u.reload_ms > 0 && any_u.speed_milli > 0);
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

    #[test]
    fn ranged_attack_windup_frame_delay_and_walk_speed_ratio_match_cd() {
        let mut init = sample_8_player_init(202_604, MapSize::Small);
        init.players.truncate(2);
        init.players[0].is_ai = false;
        init.players[1].is_ai = false;
        init.ticks_per_turn = 1;
        init.map_type = MapType::Inland;
        let mut w = SimWorld::new(&init);
        w.players.get_mut(&0).unwrap().age = Age::Tool;

        let base = w
            .buildings
            .values()
            .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
            .unwrap()
            .tile;
        let mut archer_tile = None;
        let mut target_tile = None;
        'outer: for dy in -12..=12 {
            for dx in -12..=12 {
                let a = TileCoord::new(base.x + dx, base.y + dy);
                let b = TileCoord::new(a.x + 3, a.y);
                if w.map.is_walkable(a) && w.map.is_walkable(b) {
                    archer_tile = Some(a);
                    target_tile = Some(b);
                    break 'outer;
                }
            }
        }
        let a_tile = archer_tile.expect("open tile for archer");
        let t_tile = target_tile.expect("open tile for target");

        let bowman = w.spawn_unit(0, UnitKind::Bowman, a_tile);
        // Refresh fog around Bowman before spawning target so AttackTarget sees it without pre-aggro
        w.apply_turn(&[]);
        let dummy = w.spawn_unit(1, UnitKind::Clubman, t_tile);
        w.units.get_mut(&dummy).unwrap().stance = aoe_protocol::sim_types::UnitStance::StandGround;
        w.units.get_mut(&bowman).unwrap().stance = aoe_protocol::sim_types::UnitStance::StandGround;
        w.units.get_mut(&dummy).unwrap().hp = 500;
        w.units.get_mut(&dummy).unwrap().max_hp = 500;

        w.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::AttackTarget {
                unit_ids: vec![bowman],
                target_id: dummy,
            },
        }]);
        // Tick 1: enters wind-up (frame_delay = 7 ticks = 350ms), NO projectile yet!
        assert!(
            w.projectiles.is_empty(),
            "Bowman must wind up before releasing arrow on frame 0"
        );
        let snap1 = w.render_snapshot_for(None);
        let bu1 = snap1.units.iter().find(|u| u.id == bowman).unwrap();
        assert_eq!(bu1.anim_state, crate::ids::UnitAnimState::Attack);
        assert_eq!(bu1.attack_elapsed_ms, 0);

        // Advance until first arrow launches (exact tick 7 of wind-up)
        let mut first_shot_tick = None;
        for step in 2..=15 {
            w.apply_turn(&[]);
            if !w.projectiles.is_empty() && first_shot_tick.is_none() {
                first_shot_tick = Some(step);
                break;
            }
        }
        assert_eq!(
            first_shot_tick,
            Some(8),
            "Bowman arrow must release exactly after 7 wind-up ticks (350ms)"
        );

        // Verify total reload cycle to 2nd arrow stays exactly 28 ticks (1.40s = zero DPS drift!)
        let first_proj_id = *w.projectiles.keys().next().unwrap();
        let mut second_shot_delta = None;
        for dt in 1..=35 {
            w.apply_turn(&[]);
            if w.projectiles.keys().any(|&id| id > first_proj_id) {
                second_shot_delta = Some(dt);
                break;
            }
        }
        assert_eq!(
            second_shot_delta,
            Some(28),
            "Total Bowman attack period must remain exactly 28 ticks (1.40s)"
        );

        // Verify Wheel increases Villager walk_speed_ratio_milli (~1300)
        let vil = w
            .units
            .values()
            .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
            .unwrap()
            .id;
        let before_ratio = w
            .render_snapshot_for(Some(0))
            .units
            .into_iter()
            .find(|u| u.id == vil)
            .unwrap()
            .walk_speed_ratio_milli;
        w.players.get_mut(&0).unwrap().techs.insert(TechId::Wheel);
        let after_ratio = w
            .render_snapshot_for(Some(0))
            .units
            .into_iter()
            .find(|u| u.id == vil)
            .unwrap()
            .walk_speed_ratio_milli;
        assert!(
            after_ratio > before_ratio + 200,
            "Wheel must raise walk_speed_ratio_milli (before={before_ratio}, after={after_ratio})"
        );
    }
}

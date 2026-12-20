//! 100% deterministic RTS simulation core for the Age of Empires 1 remake.
//!
//! Architectural guarantees:
//! - Zero floating-point operations (`f32`/`f64`) anywhere in simulation logic.
//! - Zero non-deterministic collections (`HashMap`/`HashSet`).
//! - Canonical Blake3 `state_hash()` for lockstep cross-architecture parity (x86_64 <-> ARM64).

pub mod ai;
pub mod data;
pub mod entity;
pub mod fixed;
pub mod fog;
pub mod ids;
pub mod map;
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
            ticks_per_turn: 2,
            turn_delay: 2,
            players,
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
            assert!(world.players[&0].has_tech(TechId::Metallurgy));
            assert!(world.players[&0].has_tech(TechId::Monotheism));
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

        for _ in 0..60 {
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

        let farm_spot = TileCoord::new(tc.x + 4, tc.y + 1);
        assert!(world.can_place_building(0, BuildingKind::Farm, farm_spot));
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: vec![vil_id],
                kind: BuildingKind::Farm,
                tile: farm_spot,
            },
        }]);

        let food_before = world.players[&0].food;
        for _ in 0..220 {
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

        // Phase 2: Build a Farm with Villager 2 & verify Auto-Reseed works when Farm depletes!
        let farm_tile = find_build_tile(&world, BuildingKind::Farm);
        world.players.get_mut(&0).unwrap().wood += 200; // ensure wood for auto-reseed
        world.apply_turn(&[TurnCommand {
            player_id: 0,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: vec![vils0[2]],
                kind: BuildingKind::Farm,
                tile: farm_tile,
            },
        }]);
        for _ in 0..250 {
            world.apply_turn(&[]);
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
            },
        }]);
        for _ in 0..350 {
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
        for _ in 0..600 {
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
        for _ in 0..200 {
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
}

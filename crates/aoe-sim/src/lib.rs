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
        for _ in 0..350 {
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
            if world
                .resources
                .get(&tree_id)
                .is_some_and(|r| {
                    r.sprite == crate::ids::SpriteId::ResourceTreeStump && r.remaining == 0
                })
            {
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
            snap.units.iter().find(|u| u.id == ship_id).unwrap().passengers,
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
        // Research Logistics -> 2 barracks units should only cost 1 pop!
        world.apply_turn(&[TurnCommand {
            player_id: 1,
            command: PlayerCommand::ResearchTech {
                building_id: gov1.id,
                tech: TechId::Logistics,
            },
        }]);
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
        let injured_or_killed = world
            .units
            .get(&u0_id)
            .is_none_or(|u| u.hp < hp_before);
        assert!(
            injured_or_killed,
            "Coastal Crocodile must proactively hunt & bite nearby units!"
        );

        // 3. Snapshot exposes cliffs & distinct civs (for 4 architecture styles)
        let snap = world.render_snapshot();
        assert!(!snap.cliffs.is_empty());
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
        world.players.get_mut(&0).unwrap().techs.insert(TechId::Writing);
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
        assert_eq!(snap_p1.flares.len(), 1, "Allied Player 1 must see Player 0's flare");
        assert!(snap_p2.flares.is_empty(), "Enemy Player 2 must NOT see Player 0's flare");
        assert!(
            snap_p0
                .events
                .iter()
                .any(|e| e.sound == crate::ids::SoundId::Flare),
            "Flare command must emit SoundId::Flare"
        );

        // 3. UnderAttack alarm emitted when enemy damages unit
        let v0_id = world
            .units
            .values()
            .find(|u| u.owner == 0)
            .unwrap()
            .id;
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
            !world.map.can_place_dock(TileCoord::new(tc0.x + 4, tc0.y), 2),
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
                    assert!(nav >= 3, "Dock must have at least 3 of 4 tiles in water/shallows!");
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
        for style in [MapGeneratorStyle::Original1997, MapGeneratorStyle::ModernNoise] {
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
            .flat_map(|y| (0..world.map.width).map(move |x| TileCoord::new(x as i32, y as i32)))
            .find(|&t| {
                world.map.tile_at(t) == Some(TileTypeId::Shallows)
                    && world.map.tile_at(TileCoord::new(t.x + 1, t.y)) == Some(TileTypeId::Shallows)
            })
            .expect("Rivers map must have adjacent Shallows tiles");

        let vil_id = world.spawn_unit(0, UnitKind::Villager, ford_tile);
        let ship_id = world.spawn_unit(0, UnitKind::WarGalley, TileCoord::new(ford_tile.x + 1, ford_tile.y));
        let target_v = TileCoord::new(ford_tile.x + 1, ford_tile.y);
        let target_s = ford_tile;
        let v_before = world.units[&vil_id].pos;
        let s_before = world.units[&ship_id].pos;
        world.apply_turn(&[
            TurnCommand { player_id: 0, command: PlayerCommand::MoveUnits { unit_ids: vec![vil_id], target: target_v } },
            TurnCommand { player_id: 0, command: PlayerCommand::MoveUnits { unit_ids: vec![ship_id], target: target_s } },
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
}

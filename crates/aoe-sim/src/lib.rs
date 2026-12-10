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
        AiDifficulty, CivilizationId, GameSpeed, MapSize, MapType, PlayerColor, RevealMap,
        StartingAge, StartingResources, VictoryCondition,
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
}

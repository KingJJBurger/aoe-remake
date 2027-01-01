//! Generate the map, create players and starting objects, then reveal initial terrain.

use super::{
    Age, BTreeMap, BTreeSet, ChaCha8Rng, DiplomaticStance, FogOfWar, IsoMap, MatchInit,
    PlayerState, RevealMap, RngCore, SeedableRng, SimWorld, StartingAge, StartingResources, TechId,
};

impl SimWorld {
    pub(super) fn initialize_match(init: &MatchInit, setup: &crate::skirmish::LocalSetup) -> Self {
        let mut rng = ChaCha8Rng::seed_from_u64(init.seed);
        let scenario = setup
            .map
            .as_ref()
            .filter(|m| m.valid() && m.slots() >= init.players.len());
        let map = match scenario {
            Some(m) => m.terrain_map(init.map_type),
            None => IsoMap::generate_with_style(
                init.map_size,
                init.map_type,
                init.map_generator,
                &mut rng,
            ),
        };
        let fog = FogOfWar::new(map.width, map.height);

        let mut world = Self {
            scenario_goal: scenario.map_or(crate::skirmish::Goal::Standard, |m| m.goal),
            scenario_triggers: scenario.map_or_else(Vec::new, |m| m.triggers.clone()),
            controllers: setup.controllers.clone(),
            match_id: init.match_id.clone(),
            map_size: init.map_size,
            map_type: init.map_type,
            pop_limit: init.pop_limit.clamp(25, 200),
            starting_age: init.starting_age,
            starting_resources: init.starting_resources,
            victory: init.victory,
            reveal_map: init.reveal_map,
            game_speed: init.game_speed,
            full_tech_tree: init.full_tech_tree,
            cheats_enabled: init.cheats_enabled,
            auto_reseed_allowed: init.auto_reseed_allowed,
            map_generator: init.map_generator,
            fixed_positions: init.fixed_positions,
            extended_techs: init.ror_techs || init.custom_techs || init.extended_techs,
            ror_techs: init.ror_techs,
            custom_techs: init.custom_techs,
            speed_cheat_mult: 1,
            ticks_per_turn: init.ticks_per_turn.max(1),
            tick: 0,
            turn: 0,
            map,
            fog,
            players: BTreeMap::new(),
            ai_players: BTreeSet::new(),
            units: BTreeMap::new(),
            corpses: BTreeMap::new(),
            buildings: BTreeMap::new(),
            remembered_buildings: BTreeMap::new(),
            resources: BTreeMap::new(),
            projectiles: BTreeMap::new(),
            artifacts: BTreeMap::new(),
            ruins: BTreeMap::new(),
            rubble: Vec::new(),
            flares: Vec::new(),
            last_under_attack_tick: BTreeMap::new(),
            wonder_timers: BTreeMap::new(),
            artifact_victory_team: None,
            artifact_victory_ticks: 0,
            ruins_victory_team: None,
            ruins_victory_ticks: 0,
            timeline: Vec::new(),
            recent_events: Vec::new(),
            cheat_log: Vec::new(),
            chat_feed: Vec::new(),
            chat_seq: 0,
            recent_taunts: Vec::new(),
            finished: false,
            winner_team: None,
            next_entity_id: 1,
            rng,
        };

        let (start_age, unlock_all_techs) = match init.starting_age {
            StartingAge::Stone | StartingAge::Nomad => (Age::Stone, false),
            StartingAge::Tool => (Age::Tool, false),
            StartingAge::Bronze => (Age::Bronze, false),
            StartingAge::Iron => (Age::Iron, false),
            StartingAge::PostIron => (Age::Iron, true),
        };
        let (food, mut wood, gold, stone) = init.starting_resources.amounts();
        if init.starting_age == StartingAge::Nomad {
            wood = wood.max(200);
        }

        let mut spawns = world.map.player_spawn_points(init.players.len());
        if !init.fixed_positions && spawns.len() > 1 {
            let mut spawn_rng = ChaCha8Rng::seed_from_u64(init.seed ^ 0x51A0_F1ED);
            for i in (1..spawns.len()).rev() {
                let j = (spawn_rng.next_u32() as usize) % (i + 1);
                spawns.swap(i, j);
            }
        }
        for cfg in &init.players {
            world.fog.ensure_team(cfg.team);
            let mut techs = BTreeSet::new();
            if unlock_all_techs {
                for &t in &TechId::ALL {
                    if (init.ror_techs || !crate::data::is_ror_tech(t))
                        && (init.custom_techs || !crate::data::is_custom_tech(t))
                        && (init.full_tech_tree || crate::data::civ_allows_tech(cfg.civ, t))
                    {
                        techs.insert(t);
                    }
                }
            }
            let mut diplomacy = BTreeMap::new();
            for other in &init.players {
                let stance = if other.player_id == cfg.player_id || other.team == cfg.team {
                    DiplomaticStance::Ally
                } else {
                    DiplomaticStance::Enemy
                };
                diplomacy.insert(other.player_id, stance);
            }
            let pstate = PlayerState {
                player_id: cfg.player_id,
                user_id: cfg.user_id,
                username: cfg.username.clone(),
                color: cfg.color,
                team: cfg.team,
                civ: cfg.civ,
                is_ai: cfg.is_ai,
                ai_difficulty: cfg.ai_difficulty,
                age: start_age,
                food: if cfg.civ == super::CivilizationId::Shang {
                    food.saturating_sub(40)
                } else {
                    food
                },
                wood,
                gold,
                stone,
                techs,
                diplomacy,
                defeated: false,
                units_killed: 0,
                units_lost: 0,
                resources_gathered: 0,
                food_gathered: 0,
                wood_gathered: 0,
                gold_gathered: 0,
                stone_gathered: 0,
                buildings_constructed: 0,
                buildings_razed: 0,
                units_converted: 0,
                peak_villagers: 3,
                peak_army: 0,
                tribute_sent: 0,
                tool_age_secs: if start_age >= Age::Tool {
                    Some(0)
                } else {
                    None
                },
                bronze_age_secs: if start_age >= Age::Bronze {
                    Some(0)
                } else {
                    None
                },
                iron_age_secs: if start_age >= Age::Iron {
                    Some(0)
                } else {
                    None
                },
                cheats_count: 0,
                auto_reseed_farms: init.auto_reseed_allowed,
                pop_bonus: 0,
                god_mode: false,
                steroids_mode: false,
                hoyohoyo_active: false,
                big_bertha_active: false,
                icbm_active: false,
                flying_dutchman_active: false,
                jack_be_nimble_active: false,
                dark_rain_active: false,
                upsidflintmobile_active: false,
                black_rider_active: false,
                medusa_active: false,
                gaia_active: false,
            };
            if cfg.is_ai {
                world.ai_players.insert(cfg.player_id);
            }
            world.players.insert(cfg.player_id, pstate);
        }

        if let Some(template) = scenario {
            template.populate(
                &mut world,
                init.players.iter().map(|p| p.player_id),
                init.starting_resources == StartingResources::Default,
            );
        } else if world.is_nomad() {
            // Nomad mode: generate all wild resources FIRST so scattered villagers never spawn inside forests!
            world.spawn_wild_resources_and_objectives();
            for cfg in &init.players {
                world.spawn_nomad_villagers(cfg.player_id);
            }
        } else {
            for (idx, cfg) in init.players.iter().enumerate() {
                if let Some(&spawn) = spawns.get(idx) {
                    world.spawn_starting_base(cfg.player_id, spawn);
                }
            }
            world.spawn_wild_resources_and_objectives();
        }

        // Apply initial RevealMap setting (`Explored` / `AllVisible`)
        let teams: BTreeSet<u8> = world.players.values().map(|p| p.team).collect();
        match world.reveal_map {
            RevealMap::Normal => {}
            RevealMap::Explored => {
                for t in teams {
                    world.fog.mark_all_explored(t);
                }
            }
            RevealMap::AllVisible => {
                for t in teams {
                    world.fog.mark_all_visible(t);
                }
            }
        }
        world.refresh_fog_of_war();
        world.record_timeline_sample();
        world
    }
}

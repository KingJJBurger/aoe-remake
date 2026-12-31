use super::*;

#[derive(serde::Deserialize)]
pub(super) struct SkirmishSetupJson {
    #[serde(default)]
    pub(super) template_json: String,
    #[serde(default)]
    pub(super) orders_json: String,
    #[serde(default)]
    pub(super) personality: Option<aoe_sim::skirmish::Personality>,
    #[serde(default = "default_map_size")]
    pub(super) map_size: i32,
    #[serde(default)]
    pub(super) map_type: i32,
    #[serde(default = "default_players")]
    pub(super) player_count: i32,
    #[serde(default)]
    pub(super) player_civ: i32,
    #[serde(default)]
    pub(super) player_color: i32,
    #[serde(default = "default_ai_diff")]
    pub(super) ai_difficulty: i32,
    #[serde(default)]
    pub(super) starting_age: i32,
    #[serde(default)]
    pub(super) starting_resources: i32,
    #[serde(default)]
    pub(super) victory: i32,
    #[serde(default)]
    pub(super) reveal_map: i32,
    #[serde(default = "default_game_speed")]
    pub(super) game_speed: i32,
    #[serde(default = "default_pop_limit")]
    pub(super) pop_limit: i32,
    #[serde(default)]
    pub(super) teams_mode: i32, // 0 = FFA, 1 = 2 Teams (even vs odd), 2 = Humans vs AI
    #[serde(default = "default_seed")]
    pub(super) seed: u64,
    #[serde(default)]
    pub(super) full_tech_tree: bool,
    #[serde(default = "default_cheats_enabled")]
    pub(super) cheats_enabled: bool,
    #[serde(default = "default_auto_reseed_allowed")]
    pub(super) auto_reseed_allowed: bool,
    #[serde(default = "default_map_generator")]
    pub(super) map_generator: i32, // 0 = Original1997, 1 = ModernNoise
    #[serde(default)]
    pub(super) fill_with_ai: bool,
    #[serde(default)]
    pub(super) fixed_positions: bool,
    #[serde(default)]
    pub(super) extended_techs: Option<bool>,
    #[serde(default)]
    pub(super) ror_techs: Option<bool>,
    #[serde(default)]
    pub(super) custom_techs: Option<bool>,
}

const fn default_cheats_enabled() -> bool {
    true
}
const fn default_auto_reseed_allowed() -> bool {
    true
}
const fn default_map_generator() -> i32 {
    1
}

const fn default_map_size() -> i32 {
    1
}
const fn default_players() -> i32 {
    4
}
const fn default_ai_diff() -> i32 {
    2
}
const fn default_game_speed() -> i32 {
    1
}
const fn default_pop_limit() -> i32 {
    75
}
const fn default_seed() -> u64 {
    1997
}

pub(super) fn map_size_from_index(idx: i32) -> MapSize {
    match idx {
        0 => MapSize::Tiny,
        1 => MapSize::Small,
        2 => MapSize::Medium,
        3 => MapSize::Large,
        4 => MapSize::Huge,
        5 => MapSize::Gigantic,
        _ => MapSize::XlArena,
    }
}

pub(super) fn map_type_from_index(idx: i32) -> MapType {
    match idx {
        1 => MapType::Inland,
        2 => MapType::Coastal,
        3 => MapType::Continental,
        4 => MapType::Mediterranean,
        5 => MapType::Islands,
        6 => MapType::Rivers,
        7 => MapType::HillCountry,
        8 => MapType::Narrows,
        _ => MapType::Highland,
    }
}

pub(super) fn starting_age_from_index(idx: i32) -> StartingAge {
    match idx {
        1 => StartingAge::Tool,
        2 => StartingAge::Bronze,
        3 => StartingAge::Iron,
        4 => StartingAge::PostIron,
        5 => StartingAge::Nomad,
        _ => StartingAge::Stone,
    }
}

pub(super) fn starting_resources_from_index(idx: i32) -> StartingResources {
    match idx {
        1 => StartingResources::Medium,
        2 => StartingResources::High,
        3 => StartingResources::Deathmatch,
        4 => StartingResources::Nomad,
        _ => StartingResources::Default,
    }
}

pub(super) fn ai_difficulty_from_index(idx: i32) -> AiDifficulty {
    match idx {
        0 => AiDifficulty::Easiest,
        1 => AiDifficulty::Easy,
        3 => AiDifficulty::Hard,
        4 => AiDifficulty::Hardest,
        _ => AiDifficulty::Moderate,
    }
}

pub(super) fn victory_from_index(idx: i32) -> VictoryCondition {
    match idx {
        1 => VictoryCondition::Conquest,
        2 => VictoryCondition::Score,
        3 => VictoryCondition::TimeLimit,
        _ => VictoryCondition::Standard,
    }
}

pub(super) fn reveal_map_from_index(idx: i32) -> RevealMap {
    match idx {
        1 => RevealMap::Explored,
        2 => RevealMap::AllVisible,
        _ => RevealMap::Normal,
    }
}

pub(super) fn game_speed_from_index(idx: i32) -> GameSpeed {
    match idx {
        0 => GameSpeed::Slow,
        2 => GameSpeed::Fast,
        _ => GameSpeed::Normal,
    }
}

pub(super) fn civ_from_index(idx: i32) -> CivilizationId {
    let i = idx.clamp(0, 15) as usize;
    CivilizationId::ALL[i]
}

pub(super) fn unit_kind_from_index(idx: i32) -> UnitKind {
    match idx {
        1 => UnitKind::Clubman,
        2 => UnitKind::Axeman,
        3 => UnitKind::Bowman,
        4 => UnitKind::Scout,
        5 => UnitKind::Swordsman,
        6 => UnitKind::Cavalry,
        7 => UnitKind::Slinger,
        8 => UnitKind::Hoplite,
        9 => UnitKind::Priest,
        10 => UnitKind::Catapult,
        11 => UnitKind::Ballista,
        12 => UnitKind::CompositeBowman,
        13 => UnitKind::Chariot,
        14 => UnitKind::ChariotArcher,
        15 => UnitKind::HorseArcher,
        16 => UnitKind::WarElephant,
        17 => UnitKind::FishingBoat,
        18 => UnitKind::TradeBoat,
        19 => UnitKind::WarGalley,
        20 => UnitKind::Trireme,
        21 => UnitKind::TransportShip,
        22 => UnitKind::CamelRider,
        23 => UnitKind::ElephantArcher,
        24 => UnitKind::CatapultTrireme,
        _ => UnitKind::Villager,
    }
}

pub(super) fn building_kind_from_index(idx: i32) -> BuildingKind {
    match idx {
        0 => BuildingKind::TownCenter,
        1 => BuildingKind::House,
        2 => BuildingKind::Granary,
        3 => BuildingKind::StoragePit,
        4 => BuildingKind::Barracks,
        5 => BuildingKind::ArcheryRange,
        6 => BuildingKind::Stable,
        7 => BuildingKind::WatchTower,
        8 => BuildingKind::Market,
        9 => BuildingKind::Farm,
        10 => BuildingKind::StoneWall,
        11 => BuildingKind::Temple,
        12 => BuildingKind::Academy,
        13 => BuildingKind::SiegeWorkshop,
        14 => BuildingKind::GovernmentCenter,
        15 => BuildingKind::Wonder,
        16 => BuildingKind::Dock,
        _ => BuildingKind::House,
    }
}

pub(super) fn resource_from_index(idx: i32) -> ResourceKind {
    match idx {
        1 => ResourceKind::Wood,
        2 => ResourceKind::Gold,
        3 => ResourceKind::Stone,
        _ => ResourceKind::Food,
    }
}

pub(super) fn map_generator_from_index(idx: i32) -> MapGeneratorStyle {
    match idx {
        0 => MapGeneratorStyle::Original1997,
        _ => MapGeneratorStyle::ModernNoise,
    }
}

impl AoeGameBridge {
    pub(super) fn start_local_sandbox_impl(
        &mut self,
        map_size_idx: i32,
        player_count: i32,
        seed: i64,
    ) {
        let cfg = serde_json::json!({
            "map_size": map_size_idx,
            "player_count": player_count,
            "seed": seed.unsigned_abs(),
        });
        self.start_skirmish_json(GString::from(&cfg.to_string()));
    }

    pub(super) fn start_skirmish_json_impl(&mut self, config_json: GString) {
        let cfg: SkirmishSetupJson =
            serde_json::from_str(&config_json.to_string()).unwrap_or(SkirmishSetupJson {
                template_json: String::new(),
                orders_json: String::new(),
                personality: None,
                map_size: 1,
                map_type: 0,
                player_count: 4,
                player_civ: 0,
                player_color: 0,
                ai_difficulty: 2,
                starting_age: 0,
                starting_resources: 0,
                victory: 0,
                reveal_map: 0,
                game_speed: 1,
                pop_limit: 75,
                teams_mode: 0,
                seed: 1997,
                full_tech_tree: false,
                cheats_enabled: true,
                auto_reseed_allowed: true,
                map_generator: 1,
                fill_with_ai: false,
                fixed_positions: false,
                extended_techs: Some(true),
                ror_techs: Some(true),
                custom_techs: Some(true),
            });

        use aoe_sim::skirmish::{AiController, LocalSetup, OrderCatalog, Scenario};
        let template = serde_json::from_str::<Scenario>(&cfg.template_json)
            .ok()
            .filter(Scenario::valid);
        let catalog = serde_json::from_str::<OrderCatalog>(&cfg.orders_json).unwrap_or_default();
        let limit = template.as_ref().map_or(8, Scenario::slots);
        let map_size = match template.as_ref().map(|m| m.side) {
            Some(48 | 72) => MapSize::Tiny,
            Some(96) => MapSize::Small,
            Some(120) => MapSize::Medium,
            Some(144) => MapSize::Large,
            Some(200) => MapSize::Huge,
            _ => map_size_from_index(cfg.map_size),
        };
        let map_type = map_type_from_index(cfg.map_type);
        let count = cfg.player_count.clamp(1, limit as i32) as u8;
        let ai_diff = ai_difficulty_from_index(cfg.ai_difficulty);
        let ror_enabled = cfg
            .ror_techs
            .unwrap_or_else(|| cfg.extended_techs.unwrap_or(true));
        let player_civ = civ_from_index(cfg.player_civ).clamp_for_rules(ror_enabled);
        let player_color_idx = (cfg.player_color.clamp(0, 7)) as usize;

        // Build distinct color order starting with the player's chosen color
        let mut color_order = Vec::with_capacity(8);
        color_order.push(PlayerColor::ALL[player_color_idx]);
        for (ci, &col) in PlayerColor::ALL.iter().enumerate() {
            if ci != player_color_idx {
                color_order.push(col);
            }
        }

        let ai_civs_ror = [
            CivilizationId::Roman,
            CivilizationId::Egyptian,
            CivilizationId::Persian,
            CivilizationId::Carthaginian,
            CivilizationId::Babylonian,
            CivilizationId::Macedonian,
            CivilizationId::Hittite,
            CivilizationId::Assyrian,
        ];
        let ai_civs_classic = [
            CivilizationId::Egyptian,
            CivilizationId::Babylonian,
            CivilizationId::Persian,
            CivilizationId::Hittite,
            CivilizationId::Assyrian,
            CivilizationId::Sumerian,
            CivilizationId::Minoan,
            CivilizationId::Phoenician,
        ];
        let ai_civs: &[CivilizationId] = if ror_enabled {
            &ai_civs_ror
        } else {
            &ai_civs_classic
        };

        let players = (0..count)
            .map(|i| {
                let is_ai = i > 0;
                let team = match cfg.teams_mode {
                    1 => (i % 2) + 1, // Even vs Odd teams (2v2, 3v3, 4v4)
                    2 => {
                        if i == 0 {
                            1
                        } else {
                            2
                        }
                    } // Player vs allied AI
                    _ => i + 1,       // Free for All
                };
                let civ = if i == 0 {
                    player_civ
                } else if !catalog.is_empty() {
                    CivilizationId::ALL[(player_civ as usize + usize::from(i)) % 12]
                } else {
                    ai_civs[usize::from(i - 1) % ai_civs.len()]
                };
                let name = if i == 0 {
                    format!("Du ({})", civ.label())
                } else {
                    format!("KI {} ({}, {})", i, civ.label(), ai_diff.label())
                };
                MatchPlayerConfig {
                    player_id: i,
                    user_id: i64::from(i) + 1,
                    username: name,
                    color: color_order[usize::from(i)],
                    team,
                    civ,
                    is_ai,
                    ai_difficulty: ai_diff,
                }
            })
            .collect();

        let init = MatchInit {
            match_id: "local-skirmish".to_string(),
            seed: if cfg.seed == 0 { 1997 } else { cfg.seed },
            map_size,
            map_type,
            pop_limit: cfg.pop_limit.clamp(25, 200) as u16,
            starting_age: starting_age_from_index(cfg.starting_age),
            starting_resources: starting_resources_from_index(cfg.starting_resources),
            victory: victory_from_index(cfg.victory),
            reveal_map: reveal_map_from_index(cfg.reveal_map),
            game_speed: game_speed_from_index(cfg.game_speed),
            full_tech_tree: cfg.full_tech_tree,
            cheats_enabled: cfg.cheats_enabled,
            auto_reseed_allowed: cfg.auto_reseed_allowed,
            map_generator: map_generator_from_index(cfg.map_generator),
            fixed_positions: cfg.fixed_positions,
            extended_techs: cfg.ror_techs.unwrap_or(cfg.extended_techs.unwrap_or(true))
                || cfg
                    .custom_techs
                    .unwrap_or(cfg.extended_techs.unwrap_or(true)),
            ror_techs: cfg.ror_techs.unwrap_or(cfg.extended_techs.unwrap_or(true)),
            custom_techs: cfg
                .custom_techs
                .unwrap_or(cfg.extended_techs.unwrap_or(true)),
            ticks_per_turn: 2,
            turn_delay: 0,
            players,
        };

        let mut local = LocalSetup {
            map: template,
            ..Default::default()
        };
        for player in init.players.iter().filter(|p| p.is_ai) {
            if let Some(orders) = catalog.get(&player.civ).filter(|v| !v.is_empty()) {
                let index =
                    init.seed.wrapping_add(u64::from(player.player_id)) % orders.len() as u64;
                let mut order = orders[index as usize].clone();
                order.personality.clone_from(&cfg.personality);
                local
                    .controllers
                    .insert(player.player_id, AiController::Classic(order));
            }
        }
        let world = SimWorld::new_local(&init, &local);
        self.replay_local = local;
        self.world = Some(world);
        self.local_player_id = 0;
        self.is_multiplayer = false;
        self.lockstep = LockstepBuffer::new();
        self.replay_init = Some(init);
        self.replay_recorded.clear();
        self.replay_mode = false;
        self.replay_playback_init = None;
        self.replay_playback_local = Default::default();
        self.replay_playback.clear();
        self.replay_keyframes.clear();
        self.replay_cursor = 0;
    }

    pub(super) fn get_civ_restrictions_json_impl(
        &self,
        civ_name: GString,
        full_tech_tree: bool,
    ) -> GString {
        let name_s = civ_name.to_string();
        let civ = CivilizationId::ALL
            .iter()
            .copied()
            .find(|c| {
                format!("{c:?}").eq_ignore_ascii_case(&name_s)
                    || c.label().eq_ignore_ascii_case(&name_s)
            })
            .unwrap_or(CivilizationId::Greek);
        let mut locked_units: Vec<String> = Vec::new();
        let mut locked_techs: Vec<String> = Vec::new();
        if !full_tech_tree {
            let ror = self.world.as_ref().is_none_or(|w| w.ror_techs);
            for u in [
                UnitKind::Clubman,
                UnitKind::Axeman,
                UnitKind::Slinger,
                UnitKind::Swordsman,
                UnitKind::Bowman,
                UnitKind::CompositeBowman,
                UnitKind::ChariotArcher,
                UnitKind::HorseArcher,
                UnitKind::ElephantArcher,
                UnitKind::Scout,
                UnitKind::Cavalry,
                UnitKind::Chariot,
                UnitKind::CamelRider,
                UnitKind::WarElephant,
                UnitKind::Hoplite,
                UnitKind::Priest,
                UnitKind::Catapult,
                UnitKind::Ballista,
                UnitKind::WarGalley,
                UnitKind::Trireme,
                UnitKind::CatapultTrireme,
            ] {
                if (ror || !aoe_sim::data::is_ror_unit(u))
                    && !aoe_sim::data::civ_allows_unit(civ, u)
                {
                    locked_units.push(format!("{u:?}"));
                }
            }
            for t in TechId::ALL {
                if (ror || !aoe_sim::data::is_ror_tech(t))
                    && !aoe_sim::data::civ_allows_tech(civ, t)
                {
                    locked_techs.push(format!("{t:?}"));
                }
            }
        }
        GString::from(
            &serde_json::json!({
                "civ": format!("{civ:?}"),
                "full_tech_tree": full_tech_tree,
                "locked_units": locked_units,
                "locked_techs": locked_techs,
            })
            .to_string(),
        )
    }

    pub(super) fn get_civ_list_json_impl(&self) -> GString {
        let rows: Vec<serde_json::Value> = CivilizationId::ALL
            .iter()
            .enumerate()
            .map(|(i, &c)| {
                serde_json::json!({
                    "id": i,
                    "enum_name": format!("{c:?}"),
                    "name": c.label(),
                    "bonus": c.bonus_summary(),
                    "is_ror": c.is_ror(),
                })
            })
            .collect();
        GString::from(&serde_json::to_string(&rows).unwrap_or_default())
    }

    pub(super) fn step_local_sandbox_impl(&mut self) {
        if self.replay_mode {
            return;
        }
        if !self.is_multiplayer
            && let Some(world) = &mut self.world
        {
            let turn = world.turn;
            world.apply_turn(&[]);
            if self.replay_init.is_some() && self.replay_recorded.len() < 40_000 {
                self.replay_recorded.push(TurnBundle {
                    turn,
                    commands: Vec::new(),
                    server_state_hash: [0u8; 32],
                });
            }
        }
    }
}

//! Thin `godot-rust` (`gdext`) GDExtension bridge connecting Godot 4.4 to `aoe-sim`, `aoe-net`, and `aoe-assets`.

use aoe_assets::{AssetProvider, DummyPixelProvider, SpriteSurface};
use aoe_net::{LockstepBuffer, NetEvent, ThreadedNetClient};
use aoe_protocol::auth::{LoginRequest, RegisterRequest};
use aoe_protocol::lobby::{
    AiDifficulty, CivilizationId, GameSpeed, LobbyConfig, MapGeneratorStyle, MapSize, MapType,
    PlayerColor, RevealMap, StartingAge, StartingResources, VictoryCondition,
};
use aoe_protocol::messages::{ClientMessage, ServerMessage};
use aoe_protocol::sim_types::{
    BuildingKind, DiplomaticStance, MatchInit, MatchPlayerConfig, PlayerCommand, PlayerId,
    ResourceKind, TechId, TileCoord, TurnBundle, TurnCommand, UnitKind, UnitStance,
};
use aoe_sim::SimWorld;
use aoe_sim::ids::{SpriteId, TileTypeId};
use godot::prelude::*;

struct AoeExtension;

#[gdextension]
unsafe impl ExtensionLibrary for AoeExtension {}

#[derive(serde::Deserialize)]
struct SkirmishSetupJson {
    #[serde(default)]
    template_json: String,
    #[serde(default)]
    orders_json: String,
    #[serde(default)]
    personality: Option<aoe_sim::skirmish::Personality>,
    #[serde(default = "default_map_size")]
    map_size: i32,
    #[serde(default)]
    map_type: i32,
    #[serde(default = "default_players")]
    player_count: i32,
    #[serde(default)]
    player_civ: i32,
    #[serde(default)]
    player_color: i32,
    #[serde(default = "default_ai_diff")]
    ai_difficulty: i32,
    #[serde(default)]
    starting_age: i32,
    #[serde(default)]
    starting_resources: i32,
    #[serde(default)]
    victory: i32,
    #[serde(default)]
    reveal_map: i32,
    #[serde(default = "default_game_speed")]
    game_speed: i32,
    #[serde(default = "default_pop_limit")]
    pop_limit: i32,
    #[serde(default)]
    teams_mode: i32, // 0 = FFA, 1 = 2 Teams (even vs odd), 2 = Humans vs AI
    #[serde(default = "default_seed")]
    seed: u64,
    #[serde(default)]
    full_tech_tree: bool,
    #[serde(default = "default_cheats_enabled")]
    cheats_enabled: bool,
    #[serde(default = "default_auto_reseed_allowed")]
    auto_reseed_allowed: bool,
    #[serde(default = "default_map_generator")]
    map_generator: i32, // 0 = Original1997, 1 = ModernNoise
    #[serde(default)]
    fill_with_ai: bool,
    #[serde(default)]
    fixed_positions: bool,
    #[serde(default)]
    extended_techs: Option<bool>,
    #[serde(default)]
    ror_techs: Option<bool>,
    #[serde(default)]
    custom_techs: Option<bool>,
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

const REPLAY_KEYFRAME_STRIDE: usize = 120;
const REPLAY_MAX_KEYFRAMES: usize = 64;

#[derive(Clone, Debug, Default)]
struct ZipExtractState {
    stage: String, // "idle", "extract", "done", "error"
    done: usize,
    total: usize,
    bytes_done: u64,
    cur_file: String,
    error: String,
}

#[derive(serde::Serialize, serde::Deserialize, Clone)]
struct LocalReplayFile {
    #[serde(default)]
    local: aoe_sim::skirmish::LocalSetup,
    init: MatchInit,
    turns: Vec<TurnBundle>,
}

#[derive(GodotClass)]
#[class(base=Node)]
pub struct AoeGameBridge {
    base: Base<Node>,
    world: Option<SimWorld>,
    local_player_id: PlayerId,
    local_user_id: Option<i64>,
    is_multiplayer: bool,
    turn_delay: u64,
    net: Option<ThreadedNetClient>,
    lockstep: LockstepBuffer,
    assets: DummyPixelProvider,
    replay_local: aoe_sim::skirmish::LocalSetup,
    replay_init: Option<MatchInit>,
    replay_recorded: Vec<TurnBundle>,
    replay_mode: bool,
    replay_playback_local: aoe_sim::skirmish::LocalSetup,
    replay_playback_init: Option<MatchInit>,
    replay_playback: Vec<TurnBundle>,
    replay_keyframes: Vec<(usize, SimWorld)>,
    replay_cursor: usize,
    zip_state: std::sync::Arc<std::sync::Mutex<ZipExtractState>>,
    zip_cancel: std::sync::Arc<std::sync::atomic::AtomicBool>,
}

#[godot_api]
impl INode for AoeGameBridge {
    fn init(base: Base<Node>) -> Self {
        Self {
            base,
            world: None,
            local_player_id: 0,
            local_user_id: None,
            is_multiplayer: false,
            turn_delay: 2,
            net: None,
            lockstep: LockstepBuffer::new(),
            assets: DummyPixelProvider::new(),
            replay_local: Default::default(),
            replay_init: None,
            replay_recorded: Vec::new(),
            replay_mode: false,
            replay_playback_local: Default::default(),
            replay_playback_init: None,
            replay_playback: Vec::new(),
            replay_keyframes: Vec::new(),
            replay_cursor: 0,
            zip_state: std::sync::Arc::new(std::sync::Mutex::new(ZipExtractState {
                stage: "idle".to_string(),
                ..Default::default()
            })),
            zip_cancel: std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false)),
        }
    }
}

#[godot_api]
impl AoeGameBridge {
    /// Returns the exact compiled workspace version from `Cargo.toml` so client & updater never drift.
    #[func]
    fn get_app_version(&self) -> GString {
        GString::from(env!("CARGO_PKG_VERSION"))
    }

    /// Starts a fast single-pass O(N) buffered ZIP extraction on a background Rust thread.
    /// Eliminates Godot ZIPReader's O(N^2) `unzLocateFile` scan that stalls for 30+ minutes on Android FUSE.
    #[func]
    fn start_zip_extract(
        &mut self,
        zip_path: GString,
        dest_orig: GString,
        dest_hd: GString,
    ) -> bool {
        let zip_p = std::path::PathBuf::from(zip_path.to_string());
        let orig_dir = std::path::PathBuf::from(dest_orig.to_string());
        let hd_dir = std::path::PathBuf::from(dest_hd.to_string());
        if !zip_p.exists() {
            if let Ok(mut st) = self.zip_state.lock() {
                st.stage = "error".to_string();
                st.error = format!("ZIP-Datei nicht gefunden: {}", zip_p.display());
            }
            return false;
        }
        self.zip_cancel
            .store(false, std::sync::atomic::Ordering::SeqCst);
        if let Ok(mut st) = self.zip_state.lock() {
            *st = ZipExtractState {
                stage: "extract".to_string(),
                done: 0,
                total: 0,
                bytes_done: 0,
                cur_file: zip_p
                    .file_name()
                    .map(|n| n.to_string_lossy().into_owned())
                    .unwrap_or_default(),
                error: String::new(),
            };
        }

        let state = std::sync::Arc::clone(&self.zip_state);
        let cancel = std::sync::Arc::clone(&self.zip_cancel);
        std::thread::spawn(move || {
            let run = || -> Result<usize, String> {
                use std::collections::HashSet;
                use std::io::{BufReader, BufWriter, Read, Write};

                let f = std::fs::File::open(&zip_p)
                    .map_err(|e| format!("ZIP konnte nicht geöffnet werden: {e}"))?;
                let reader = BufReader::with_capacity(256 * 1024, f);
                let mut archive = zip::ZipArchive::new(reader)
                    .map_err(|e| format!("Ungültiges ZIP-Archiv: {e}"))?;

                let total_entries = archive.len();
                let mut file_indices = Vec::with_capacity(total_entries);
                for i in 0..total_entries {
                    if let Ok(entry) = archive.by_index_raw(i) {
                        let name = entry.name();
                        if !name.ends_with('/') && !name.contains("..") {
                            file_indices.push(i);
                        }
                    }
                }
                let total = file_indices.len();
                if total == 0 {
                    return Err("Keine Dateien im ZIP-Archiv gefunden.".to_string());
                }
                if let Ok(mut st) = state.lock() {
                    st.total = total;
                }

                std::fs::create_dir_all(&orig_dir)
                    .map_err(|e| format!("Zielordner konnte nicht erstellt werden: {e}"))?;
                let mut created_dirs: HashSet<std::path::PathBuf> = HashSet::new();
                created_dirs.insert(orig_dir.clone());

                let mut buf = vec![0u8; 64 * 1024];
                let mut extracted = 0usize;
                let mut bytes_done = 0u64;

                for (pos, idx) in file_indices.into_iter().enumerate() {
                    if cancel.load(std::sync::atomic::Ordering::SeqCst) {
                        return Err("Import abgebrochen.".to_string());
                    }
                    let mut entry = archive
                        .by_index(idx)
                        .map_err(|e| format!("Fehler beim Lesen von Eintrag #{idx}: {e}"))?;
                    let norm = entry.name().replace('\\', "/");
                    let out_path = if let Some(rest) = norm.strip_prefix("original_assets_hd/") {
                        hd_dir.join(rest)
                    } else {
                        let rel = norm.strip_prefix("original_assets/").unwrap_or(&norm);
                        orig_dir.join(rel)
                    };
                    if let Some(parent) = out_path.parent()
                        && !created_dirs.contains(parent)
                    {
                        std::fs::create_dir_all(parent)
                            .map_err(|e| format!("Ordnerfehler {}: {e}", parent.display()))?;
                        created_dirs.insert(parent.to_path_buf());
                    }
                    let out_f = std::fs::File::create(&out_path)
                        .map_err(|e| format!("Schreibfehler {}: {e}", out_path.display()))?;
                    let mut writer = BufWriter::with_capacity(64 * 1024, out_f);
                    loop {
                        let n = entry
                            .read(&mut buf)
                            .map_err(|e| format!("Entpackfehler {norm}: {e}"))?;
                        if n == 0 {
                            break;
                        }
                        writer
                            .write_all(&buf[..n])
                            .map_err(|e| format!("Schreibfehler {norm}: {e}"))?;
                        bytes_done += n as u64;
                    }
                    writer
                        .flush()
                        .map_err(|e| format!("Flush-Fehler {norm}: {e}"))?;
                    extracted += 1;

                    if ((pos & 3) == 0 || pos + 1 == total)
                        && let Ok(mut st) = state.lock()
                    {
                        st.done = extracted;
                        st.bytes_done = bytes_done;
                        st.cur_file = norm
                            .strip_prefix("original_assets/")
                            .unwrap_or(&norm)
                            .to_string();
                    }
                }
                Ok(extracted)
            };

            match run() {
                Ok(extracted) => {
                    if let Ok(mut st) = state.lock() {
                        st.done = extracted;
                        st.stage = "done".to_string();
                    }
                }
                Err(msg) => {
                    if let Ok(mut st) = state.lock() {
                        st.stage = "error".to_string();
                        st.error = msg;
                    }
                }
            }
        });
        true
    }

    /// Polls progress of the native Rust background ZIP extractor.
    #[func]
    fn get_zip_extract_status_json(&self) -> GString {
        let st = self.zip_state.lock().map(|g| g.clone()).unwrap_or_default();
        GString::from(
            &serde_json::json!({
                "stage": st.stage,
                "done": st.done,
                "total": st.total,
                "bytes_done": st.bytes_done,
                "cur_file": st.cur_file,
                "error": st.error,
            })
            .to_string(),
        )
    }

    /// Cancels an active Rust background ZIP extraction.
    #[func]
    fn cancel_zip_extract(&mut self) {
        self.zip_cancel
            .store(true, std::sync::atomic::Ordering::SeqCst);
    }

    #[func]
    fn start_local_sandbox(&mut self, map_size_idx: i32, player_count: i32, seed: i64) {
        let cfg = serde_json::json!({
            "map_size": map_size_idx,
            "player_count": player_count,
            "seed": seed.unsigned_abs(),
        });
        self.start_skirmish_json(GString::from(&cfg.to_string()));
    }

    #[func]
    fn start_skirmish_json(&mut self, config_json: GString) {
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

    #[func]
    fn get_civ_restrictions_json(&self, civ_name: GString, full_tech_tree: bool) -> GString {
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
                if !aoe_sim::data::civ_allows_unit(civ, u) {
                    locked_units.push(format!("{u:?}"));
                }
            }
            for t in TechId::ALL {
                if !aoe_sim::data::civ_allows_tech(civ, t) {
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

    #[func]
    fn get_civ_list_json(&self) -> GString {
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

    #[func]
    fn step_local_sandbox(&mut self) {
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

    #[func]
    fn connect_server(&mut self, ws_url: GString) -> bool {
        if let Some(old) = self.net.take() {
            old.shutdown();
        }
        self.local_user_id = None;
        match ThreadedNetClient::connect_nonblocking(ws_url.to_string()) {
            Ok(client) => {
                self.net = Some(client);
                true
            }
            Err(_) => false,
        }
    }

    #[func]
    fn disconnect_server(&mut self) {
        if let Some(old) = self.net.take() {
            old.shutdown();
        }
        self.local_user_id = None;
    }

    #[func]
    fn is_server_connected(&self) -> bool {
        self.net.is_some()
    }

    #[func]
    fn register_user(&self, username: GString, password: GString) -> bool {
        self.send_net(ClientMessage::Register(RegisterRequest {
            username: username.to_string(),
            password: password.to_string(),
        }))
    }

    #[func]
    fn login_user(&self, username: GString, password: GString) -> bool {
        self.send_net(ClientMessage::Login(LoginRequest {
            username: username.to_string(),
            password: password.to_string(),
        }))
    }

    #[func]
    fn request_lobbies(&self) -> bool {
        self.send_net(ClientMessage::ListLobbies)
    }

    #[func]
    fn request_leaderboard(&self, limit: i32) -> bool {
        self.send_net(ClientMessage::GetLeaderboard {
            limit: limit.clamp(1, 100) as u32,
        })
    }

    #[func]
    fn create_lobby(
        &self,
        name: GString,
        map_size_idx: i32,
        max_players: i32,
        pop_limit: i32,
    ) -> bool {
        self.send_net(ClientMessage::CreateLobby {
            config: LobbyConfig {
                name: name.to_string(),
                map_size: map_size_from_index(map_size_idx),
                max_players: max_players.clamp(2, 8) as u8,
                pop_limit: pop_limit.clamp(25, 200) as u16,
                map_seed: None,
                ..LobbyConfig::default()
            },
        })
    }

    #[func]
    fn create_lobby_json(&self, name: GString, config_json: GString) -> bool {
        let cfg: SkirmishSetupJson =
            serde_json::from_str(&config_json.to_string()).unwrap_or(SkirmishSetupJson {
                template_json: String::new(),
                orders_json: String::new(),
                personality: None,
                map_size: 2,
                map_type: 0,
                player_count: 8,
                player_civ: 0,
                player_color: 0,
                ai_difficulty: 2,
                starting_age: 0,
                starting_resources: 0,
                victory: 0,
                reveal_map: 0,
                game_speed: 1,
                pop_limit: 100,
                teams_mode: 0,
                seed: 0,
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
        self.send_net(ClientMessage::CreateLobby {
            config: LobbyConfig {
                name: name.to_string(),
                map_size: map_size_from_index(cfg.map_size),
                map_type: map_type_from_index(cfg.map_type),
                max_players: cfg.player_count.clamp(2, 8) as u8,
                pop_limit: cfg.pop_limit.clamp(25, 200) as u16,
                map_seed: if cfg.seed == 0 { None } else { Some(cfg.seed) },
                starting_age: starting_age_from_index(cfg.starting_age),
                starting_resources: starting_resources_from_index(cfg.starting_resources),
                victory: victory_from_index(cfg.victory),
                reveal_map: reveal_map_from_index(cfg.reveal_map),
                ai_difficulty: ai_difficulty_from_index(cfg.ai_difficulty),
                game_speed: game_speed_from_index(cfg.game_speed),
                full_tech_tree: cfg.full_tech_tree,
                cheats_enabled: cfg.cheats_enabled,
                auto_reseed_allowed: cfg.auto_reseed_allowed,
                map_generator: map_generator_from_index(cfg.map_generator),
                fill_with_ai: cfg.fill_with_ai,
                fixed_positions: cfg.fixed_positions,
                extended_techs: cfg.ror_techs.unwrap_or(cfg.extended_techs.unwrap_or(true))
                    || cfg
                        .custom_techs
                        .unwrap_or(cfg.extended_techs.unwrap_or(true)),
                ror_techs: cfg.ror_techs.unwrap_or(cfg.extended_techs.unwrap_or(true)),
                custom_techs: cfg
                    .custom_techs
                    .unwrap_or(cfg.extended_techs.unwrap_or(true)),
            },
        })
    }

    #[func]
    fn join_lobby(&self, lobby_id: GString) -> bool {
        self.send_net(ClientMessage::JoinLobby {
            lobby_id: lobby_id.to_string(),
        })
    }

    #[func]
    fn leave_lobby(&self) -> bool {
        self.send_net(ClientMessage::LeaveLobby)
    }

    #[func]
    fn set_ready(&self, ready: bool) -> bool {
        self.send_net(ClientMessage::UpdateLobbySlot {
            color: None,
            team: None,
            civ: None,
            ready: Some(ready),
        })
    }

    #[func]
    fn update_lobby_slot(&self, civ_idx: i32, color_idx: i32, team: i32, ready: bool) -> bool {
        let civ = if civ_idx >= 0 {
            Some(civ_from_index(civ_idx))
        } else {
            None
        };
        let color = if (0..8).contains(&color_idx) {
            Some(PlayerColor::ALL[color_idx as usize])
        } else {
            None
        };
        let team_opt = if (1..=8).contains(&team) {
            Some(team as u8)
        } else {
            None
        };
        self.send_net(ClientMessage::UpdateLobbySlot {
            color,
            team: team_opt,
            civ,
            ready: Some(ready),
        })
    }

    #[func]
    fn add_lobby_bot(&self, diff_idx: i32, civ_idx: i32, team: i32) -> bool {
        let civ = if civ_idx >= 0 {
            Some(civ_from_index(civ_idx))
        } else {
            None
        };
        let team_opt = if (1..=8).contains(&team) {
            Some(team as u8)
        } else {
            None
        };
        self.send_net(ClientMessage::AddLobbyBot {
            difficulty: ai_difficulty_from_index(diff_idx),
            civ,
            team: team_opt,
        })
    }

    #[func]
    fn remove_lobby_bot(&self, slot_index: i32) -> bool {
        self.send_net(ClientMessage::RemoveLobbyBot {
            slot_index: slot_index.clamp(0, 7) as u8,
        })
    }

    #[func]
    fn change_password(&self, current_pwd: GString, new_pwd: GString) -> bool {
        self.send_net(ClientMessage::ChangePassword {
            current_password: current_pwd.to_string(),
            new_password: new_pwd.to_string(),
        })
    }

    #[func]
    fn request_match_history(&self, limit: i32) -> bool {
        self.send_net(ClientMessage::GetMatchHistory {
            limit: limit.clamp(1, 50) as u32,
        })
    }

    #[func]
    fn sync_offline_stats_json(&self, json: GString) -> bool {
        let Ok(mig) =
            serde_json::from_str::<aoe_protocol::auth::OfflineStatsMigration>(&json.to_string())
        else {
            return false;
        };
        self.send_net(ClientMessage::SyncOfflineStats(mig))
    }

    #[func]
    fn report_playtime(&self, delta_secs: i64) -> bool {
        if delta_secs <= 0 {
            return false;
        }
        self.send_net(ClientMessage::ReportPlaytime {
            delta_secs: delta_secs.min(600) as u64,
        })
    }

    #[func]
    fn return_to_lobby(&mut self) -> bool {
        self.is_multiplayer = false;
        self.send_net(ClientMessage::ReturnToLobby)
    }

    #[func]
    fn is_multiplayer_active(&self) -> bool {
        self.is_multiplayer
    }

    #[func]
    fn start_match(&self) -> bool {
        self.send_net(ClientMessage::StartMatch)
    }

    #[func]
    fn poll_network(&mut self) -> PackedStringArray {
        let mut out = PackedStringArray::new();
        let events = match &mut self.net {
            Some(client) => client.poll(),
            None => return out,
        };

        for ev in events {
            match ev {
                NetEvent::Connected => {
                    out.push(r#"{"event":"connected"}"#);
                }
                NetEvent::Disconnected(reason) => {
                    self.net = None;
                    self.local_user_id = None;
                    let json = serde_json::json!({ "event": "disconnected", "reason": reason });
                    out.push(&json.to_string());
                }
                NetEvent::Message(msg) => {
                    match &msg {
                        ServerMessage::AuthOk(auth) => {
                            self.local_user_id = Some(auth.profile.user_id);
                        }
                        ServerMessage::MatchStarted(init) => {
                            self.world = Some(SimWorld::new(init));
                            self.lockstep = LockstepBuffer::new();
                            self.is_multiplayer = true;
                            self.turn_delay = u64::from(init.turn_delay);
                            self.replay_local = Default::default();
                            self.replay_init = Some(init.clone());
                            self.replay_recorded.clear();
                            self.replay_mode = false;
                            self.replay_playback_init = None;
                            self.replay_playback_local = Default::default();
                            self.replay_playback.clear();
                            self.replay_keyframes.clear();
                            self.replay_cursor = 0;
                            if let Some(uid) = self.local_user_id
                                && let Some(p) = init.players.iter().find(|p| p.user_id == uid)
                            {
                                self.local_player_id = p.player_id;
                            }
                        }
                        ServerMessage::Turn(bundle) => {
                            if self.replay_init.is_some() && self.replay_recorded.len() < 40_000 {
                                self.replay_recorded.push(bundle.clone());
                            }
                            self.lockstep.push_bundle(bundle.clone());
                            if let Some(world) = &mut self.world {
                                let (_, desync) = self.lockstep.drain_into(world);
                                if let Some(d) = desync {
                                    let _ = self.send_net(ClientMessage::ReportDesync {
                                        turn: d.turn,
                                        client_state_hash: d.local_hash,
                                    });
                                    out.push(r#"{"event":"desync_detected"}"#);
                                }
                            }
                            continue;
                        }
                        _ => {}
                    }
                    if let Ok(json) = aoe_protocol::encode_json(&msg) {
                        out.push(&json);
                    }
                }
            }
        }

        out
    }

    #[func]
    fn issue_move_units(&mut self, unit_ids: PackedInt32Array, tile_x: i32, tile_y: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::MoveUnits {
            unit_ids: ids,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn issue_attack_move(&mut self, unit_ids: PackedInt32Array, tile_x: i32, tile_y: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::AttackMove {
            unit_ids: ids,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn issue_patrol(&mut self, unit_ids: PackedInt32Array, tile_x: i32, tile_y: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::Patrol {
            unit_ids: ids,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn issue_set_stance(&mut self, unit_ids: PackedInt32Array, stance_idx: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        let stance = match stance_idx {
            1 => UnitStance::Defensive,
            2 => UnitStance::StandGround,
            3 => UnitStance::NoAttack,
            _ => UnitStance::Aggressive,
        };
        self.dispatch_command(PlayerCommand::SetUnitStance {
            unit_ids: ids,
            stance,
        });
    }

    #[func]
    fn issue_gather_resource(&mut self, unit_ids: PackedInt32Array, resource_id: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::GatherResource {
            unit_ids: ids,
            resource_id: resource_id as u32,
        });
    }

    #[func]
    fn issue_trade_dock(&mut self, boat_ids: PackedInt32Array, dock_id: i32) {
        let ids: Vec<u32> = boat_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::TradeWithDock {
            boat_ids: ids,
            dock_id: dock_id as u32,
        });
    }

    #[func]
    fn issue_set_trade_resource(&mut self, boat_ids: PackedInt32Array, resource_idx: i32) {
        let ids: Vec<u32> = boat_ids.as_slice().iter().map(|&v| v as u32).collect();
        let resource = match resource_idx {
            0 => ResourceKind::Food,
            2 => ResourceKind::Stone,
            _ => ResourceKind::Wood,
        };
        self.dispatch_command(PlayerCommand::SetTradeResource {
            boat_ids: ids,
            resource,
        });
    }

    #[func]
    fn issue_load_transport(&mut self, unit_ids: PackedInt32Array, transport_id: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::LoadTransport {
            unit_ids: ids,
            transport_id: transport_id as u32,
        });
    }

    #[func]
    fn issue_unload_transport(&mut self, transport_id: i32, tile_x: i32, tile_y: i32) {
        self.dispatch_command(PlayerCommand::UnloadTransport {
            transport_id: transport_id as u32,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn issue_attack_target(&mut self, unit_ids: PackedInt32Array, target_id: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::AttackTarget {
            unit_ids: ids,
            target_id: target_id as u32,
        });
    }

    #[func]
    fn issue_heal_or_convert(&mut self, priest_ids: PackedInt32Array, target_id: i32) {
        let ids: Vec<u32> = priest_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::HealOrConvert {
            priest_ids: ids,
            target_id: target_id as u32,
        });
    }

    #[func]
    fn issue_construct_building(
        &mut self,
        builder_ids: PackedInt32Array,
        building_kind_idx: i32,
        tile_x: i32,
        tile_y: i32,
    ) {
        self.issue_construct_building_queued(builder_ids, building_kind_idx, tile_x, tile_y, false);
    }

    #[func]
    fn issue_construct_building_queued(
        &mut self,
        builder_ids: PackedInt32Array,
        building_kind_idx: i32,
        tile_x: i32,
        tile_y: i32,
        append: bool,
    ) {
        let ids: Vec<u32> = builder_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::ConstructBuilding {
            builder_ids: ids,
            kind: building_kind_from_index(building_kind_idx),
            tile: TileCoord::new(tile_x, tile_y),
            append,
        });
    }

    #[func]
    fn issue_repair_building(&mut self, builder_ids: PackedInt32Array, building_id: i32) {
        self.issue_repair_building_queued(builder_ids, building_id, false);
    }

    #[func]
    fn issue_repair_building_queued(
        &mut self,
        builder_ids: PackedInt32Array,
        building_id: i32,
        append: bool,
    ) {
        let ids: Vec<u32> = builder_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::RepairBuilding {
            builder_ids: ids,
            building_id: building_id as u32,
            append,
        });
    }

    #[func]
    fn issue_train_unit(&mut self, building_id: i32, unit_kind_idx: i32) {
        self.dispatch_command(PlayerCommand::TrainUnit {
            building_id: building_id as u32,
            unit_kind: unit_kind_from_index(unit_kind_idx),
        });
    }

    #[func]
    fn issue_cancel_train(&mut self, building_id: i32, queue_index: i32) {
        self.dispatch_command(PlayerCommand::CancelTrain {
            building_id: building_id as u32,
            queue_index: queue_index.clamp(0, 255) as u8,
        });
    }

    #[func]
    fn issue_research_tech(&mut self, building_id: i32, tech_idx: i32) {
        if let Some(&tech) = TechId::ALL.get(tech_idx as usize) {
            self.dispatch_command(PlayerCommand::ResearchTech {
                building_id: building_id as u32,
                tech,
            });
        }
    }

    #[func]
    fn issue_cancel_research(&mut self, building_id: i32) {
        self.dispatch_command(PlayerCommand::CancelResearch {
            building_id: building_id as u32,
        });
    }

    /// A negative building ID requests the complete technology overview.
    #[func]
    fn get_production_json(&self, building_id: i32) -> GString {
        use aoe_protocol::sim_types::Age;
        use aoe_sim::data::{
            age_buildings, can_train, civ_allows_unit, civ_unit_cost, tech_stats,
            unit_display_name, unit_stats,
        };
        use aoe_sim::research::Research;
        use serde_json::json;
        let pid = self.local_player_id;
        let Some(w) = &self.world else {
            return "[]".into();
        };
        let Some(p) = w.players.get(&pid) else {
            return "[]".into();
        };
        let host = u32::try_from(building_id).ok();
        let building = host.and_then(|id| w.buildings.get(&id));
        if host.is_some() && building.is_none_or(|b| b.owner != pid || !b.is_complete()) {
            return "[]".into();
        }
        let mut rows = Vec::new();
        if let Some(b) = building {
            for index in 0..=24 {
                let unit = unit_kind_from_index(index);
                if !can_train(b.kind, unit)
                    || aoe_sim::data::replaced_unit(unit, &p.techs).is_some()
                {
                    continue;
                }
                let stats = unit_stats(unit);
                let cost = civ_unit_cost(p.civ, unit);
                let required = stats
                    .required_tech
                    .filter(|&t| !p.has_tech(t))
                    .map(|t| tech_stats(t).name);
                let status = if !w.full_tech_tree && !civ_allows_unit(p.civ, unit) {
                    "Unavailable"
                } else if p.age < stats.required_age {
                    "MissingAge"
                } else if required.is_some() {
                    "MissingTech"
                } else if b.research.is_some() {
                    "Busy"
                } else if w.player_population(pid) >= w.player_pop_capacity(pid) {
                    "Population"
                } else if !p.can_afford(cost) {
                    "Unaffordable"
                } else {
                    "Ready"
                };
                rows.push(json!({
                    "unit": unit, "index": index, "name": unit_display_name(unit, &p.techs),
                    "cost": cost, "age": stats.required_age, "status": status,
                    "seconds": if p.steroids_mode { 0.05 } else { f64::from(stats.train_ticks) / 20.0 },
                    "missing": required.into_iter().collect::<Vec<_>>(),
                    "hp": w.effective_unit_max_hp(pid, unit),
                    "attack": w.effective_unit_attack(pid, unit),
                    "armor": w.effective_unit_armor(pid, unit, false),
                    "ranged_armor": w.effective_unit_armor(pid, unit, true),
                    "reload_ms": u32::from(w.effective_unit_cooldown(pid, unit)) * 50,
                    "range_milli": w.effective_unit_range(pid, unit).raw(),
                    "speed_milli": w.effective_unit_speed(pid, unit).raw() * 20,
                    "los": w.effective_unit_los(pid, unit),
                }));
            }
        }
        let targets = [Age::Tool, Age::Bronze, Age::Iron]
            .into_iter()
            .map(Research::Advance)
            .chain(TechId::ALL.into_iter().map(Research::Tech));
        for target in targets {
            let stats = target.stats();
            if building.is_some_and(|b| b.kind != stats.building) {
                continue;
            }
            let (index, tech) = match target {
                Research::Tech(t) => (t as i32, Some(t)),
                Research::Advance(_) => {
                    if building.is_some() && stats.required_age != p.age {
                        continue;
                    }
                    (-1, None)
                }
            };
            let missing: Vec<_> = stats
                .requires
                .iter()
                .filter(|&&id| !p.has_tech(id))
                .map(|&id| tech_stats(id).name)
                .collect();
            let choices = if tech.is_none() {
                age_buildings(stats.required_age)
            } else {
                &[]
            };
            let built: Vec<_> = choices.iter().filter(|&&k| w.completed(pid, k)).collect();
            let active = w
                .buildings
                .values()
                .find(|b| b.owner == pid && b.research.is_some_and(|r| r.target == target));
            rows.push(json!({
                "tech": tech, "index": index, "name": stats.name, "building": stats.building,
                "cost": stats.cost, "seconds": if p.steroids_mode { 0.05 } else { f64::from(stats.seconds) },
                "age": stats.required_age, "icon": stats.icon.map(|i| format!("tech_{i}")).unwrap_or_default(),
                "status": w.research_status(pid, host, target), "missing": missing,
                "choices": choices, "built": built, "active": active.map(|b| b.id),
                "original": tech.is_none_or(aoe_sim::data::is_original_cd_tech),
                "ror": tech.is_some_and(aoe_sim::data::is_ror_tech),
                "custom": tech.is_some_and(aoe_sim::data::is_custom_tech),
                "removed": tech.is_some_and(aoe_sim::data::is_removed_redundant_tech),
            }));
        }
        GString::from(&json!(rows).to_string())
    }

    #[func]
    fn issue_market_trade(&mut self, sell_idx: i32, buy_idx: i32, amount: i32) {
        self.dispatch_command(PlayerCommand::MarketTrade {
            sell: resource_from_index(sell_idx),
            buy: resource_from_index(buy_idx),
            amount: amount.max(0) as u32,
        });
    }

    #[func]
    fn issue_send_tribute(&mut self, target_player: i32, resource_idx: i32, amount: i32) {
        self.dispatch_command(PlayerCommand::SendTribute {
            target_player: target_player.clamp(0, 7) as u8,
            resource: resource_from_index(resource_idx),
            amount: amount.max(0) as u32,
        });
    }

    #[func]
    fn issue_set_diplomacy(&mut self, target_player: i32, stance_idx: i32) {
        let stance = match stance_idx {
            0 => DiplomaticStance::Ally,
            1 => DiplomaticStance::Neutral,
            _ => DiplomaticStance::Enemy,
        };
        self.dispatch_command(PlayerCommand::SetDiplomacy {
            target_player: target_player.clamp(0, 7) as u8,
            stance,
        });
    }

    #[func]
    fn issue_set_rally_point(&mut self, building_id: i32, tile_x: i32, tile_y: i32) {
        self.dispatch_command(PlayerCommand::SetRallyPoint {
            building_id: building_id as u32,
            tile: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn issue_advance_age(&mut self, building_id: i32) {
        self.dispatch_command(PlayerCommand::AdvanceAge {
            building_id: building_id as u32,
        });
    }

    #[func]
    fn issue_stop_units(&mut self, unit_ids: PackedInt32Array) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::StopUnits { unit_ids: ids });
    }

    #[func]
    fn issue_delete_entities(&mut self, entity_ids: PackedInt32Array) {
        let ids: Vec<u32> = entity_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::DeleteEntities { entity_ids: ids });
    }

    #[func]
    fn issue_resign(&mut self) {
        self.dispatch_command(PlayerCommand::Resign);
    }

    #[func]
    fn can_place_building(&self, building_kind_idx: i32, tile_x: i32, tile_y: i32) -> bool {
        self.world.as_ref().is_some_and(|w| {
            w.can_place_building(
                self.local_player_id,
                building_kind_from_index(building_kind_idx),
                TileCoord::new(tile_x, tile_y),
            )
        })
    }

    #[func]
    fn get_building_status_json(&self, building_kind_idx: i32) -> GString {
        let Some(w) = &self.world else {
            return GString::from("{}");
        };
        let Some(p) = w.players.get(&self.local_player_id) else {
            return GString::from("{}");
        };
        let kind = building_kind_from_index(building_kind_idx);
        let stats = aoe_sim::data::building_stats(kind);
        let cost = aoe_sim::data::civ_building_cost(p.civ, kind);
        let age_name = |a: aoe_protocol::sim_types::Age| -> &'static str {
            match a {
                aoe_protocol::sim_types::Age::Stone => "Altsteinzeit",
                aoe_protocol::sim_types::Age::Tool => "Jungsteinzeit",
                aoe_protocol::sim_types::Age::Bronze => "Bronzezeit",
                aoe_protocol::sim_types::Age::Iron => "Eisenzeit",
            }
        };
        let locked_age = p.age < stats.required_age;
        let missing_prereq = w
            .missing_build_requirement(self.local_player_id, kind)
            .unwrap_or("");
        let locked_prereq = !missing_prereq.is_empty();
        let mut missing_res: Vec<String> = Vec::new();
        if p.food < cost.food {
            missing_res.push(format!("{}N", cost.food - p.food));
        }
        if p.wood < cost.wood {
            missing_res.push(format!("{}H", cost.wood - p.wood));
        }
        if p.gold < cost.gold {
            missing_res.push(format!("{}G", cost.gold - p.gold));
        }
        if p.stone < cost.stone {
            missing_res.push(format!("{}S", cost.stone - p.stone));
        }
        let affordable = missing_res.is_empty();
        let can_build = !p.defeated && !locked_age && !locked_prereq && affordable;
        let mut reasons: Vec<String> = Vec::new();
        if locked_age {
            reasons.push(format!("Ab {}", age_name(stats.required_age)));
        }
        if locked_prereq {
            reasons.push(format!("Benötigt {}", missing_prereq));
        }
        if !affordable {
            reasons.push(format!("Es fehlt: {}", missing_res.join(" ")));
        }
        let out = serde_json::json!({
            "can_build": can_build,
            "cost": cost,
            "locked_age": locked_age,
            "required_age": age_name(stats.required_age),
            "locked_prereq": locked_prereq,
            "missing_prereq": missing_prereq,
            "affordable": affordable,
            "missing_resources": missing_res.join(" "),
            "reason": reasons.join(" · "),
        });
        GString::from(&out.to_string())
    }

    #[func]
    fn has_active_world(&self) -> bool {
        self.world.is_some()
    }

    #[func]
    fn get_local_player_id(&self) -> i32 {
        i32::from(self.local_player_id)
    }

    #[func]
    fn get_map_width(&self) -> i32 {
        self.world.as_ref().map_or(0, |w| i32::from(w.map.width))
    }

    #[func]
    fn get_map_height(&self) -> i32 {
        self.world.as_ref().map_or(0, |w| i32::from(w.map.height))
    }

    #[func]
    fn get_map_tiles(&self) -> PackedByteArray {
        match &self.world {
            Some(w) => {
                let bytes: Vec<u8> = w.map.tiles.iter().map(|t| *t as u8).collect();
                PackedByteArray::from(bytes.as_slice())
            }
            None => PackedByteArray::new(),
        }
    }

    #[func]
    fn get_map_elevation(&self) -> PackedByteArray {
        match &self.world {
            Some(w) => PackedByteArray::from(w.map.elevation.as_slice()),
            None => PackedByteArray::new(),
        }
    }

    #[func]
    fn get_tile_elevation(&self, x: i32, y: i32) -> i32 {
        self.world
            .as_ref()
            .map_or(0, |w| i32::from(w.map.elevation_at(TileCoord::new(x, y))))
    }

    #[func]
    fn issue_trigger_cheat(&mut self, code: GString) {
        self.dispatch_command(PlayerCommand::TriggerCheat {
            code: code.to_string(),
        });
    }

    #[func]
    fn issue_set_auto_reseed_farms(&mut self, enabled: bool) {
        self.dispatch_command(PlayerCommand::SetAutoReseedFarms { enabled });
    }

    #[func]
    fn issue_chat_message(&mut self, text: GString) {
        self.dispatch_command(PlayerCommand::ChatMessage {
            text: text.to_string(),
        });
    }

    #[func]
    fn save_local_game(&self, abs_path: GString) -> bool {
        if self.is_multiplayer {
            return false;
        }
        let Some(world) = &self.world else {
            return false;
        };
        let Ok(json) = serde_json::to_vec(world) else {
            return false;
        };
        let p = std::path::PathBuf::from(abs_path.to_string());
        if let Some(parent) = p.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        std::fs::write(p, json).is_ok()
    }

    #[func]
    fn load_local_game(&mut self, abs_path: GString) -> bool {
        let Ok(bytes) = std::fs::read(abs_path.to_string()) else {
            return false;
        };
        let Ok(world) = serde_json::from_slice::<SimWorld>(&bytes) else {
            return false;
        };
        self.world = Some(world);
        self.replay_init = None;
        self.replay_local = Default::default();
        self.replay_mode = false;
        self.replay_playback_init = None;
        self.replay_playback_local = Default::default();
        self.replay_playback.clear();
        self.replay_keyframes.clear();
        self.replay_recorded.clear();
        self.replay_cursor = 0;
        self.local_player_id = 0;
        self.is_multiplayer = false;
        self.lockstep = LockstepBuffer::new();
        true
    }

    #[func]
    fn issue_send_taunt(&mut self, taunt_id: i32) {
        if (1..=25).contains(&taunt_id) {
            self.dispatch_command(PlayerCommand::SendTaunt {
                taunt_id: taunt_id as u8,
            });
        }
    }

    #[func]
    fn issue_send_flare(&mut self, tile_x: i32, tile_y: i32) {
        self.dispatch_command(PlayerCommand::SendFlare {
            tile: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn save_replay_file(&self, abs_path: GString) -> bool {
        let Some(init) = &self.replay_init else {
            return false;
        };
        if self.replay_recorded.is_empty() {
            return false;
        }
        let file = LocalReplayFile {
            local: self.replay_local.clone(),
            init: init.clone(),
            turns: self.replay_recorded.clone(),
        };
        let Ok(bytes) = serde_json::to_vec(&file) else {
            return false;
        };
        let p = std::path::PathBuf::from(abs_path.to_string());
        if let Some(parent) = p.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        std::fs::write(p, bytes).is_ok()
    }

    #[func]
    fn start_replay_file(&mut self, abs_path: GString) -> bool {
        let Ok(bytes) = std::fs::read(abs_path.to_string()) else {
            return false;
        };
        let Ok(rep) = serde_json::from_slice::<LocalReplayFile>(&bytes) else {
            return false;
        };
        let mut world = SimWorld::new_local(&rep.init, &rep.local);
        world.reveal_map = RevealMap::AllVisible;
        let kf0 = world.clone();
        self.world = Some(world);
        self.local_player_id = 0;
        self.is_multiplayer = false;
        self.replay_mode = true;
        self.replay_playback_init = Some(rep.init);
        self.replay_playback_local = rep.local;
        self.replay_playback = rep.turns;
        self.replay_keyframes = vec![(0, kf0)];
        self.replay_cursor = 0;
        true
    }

    #[func]
    fn step_replay_turn(&mut self, steps: i32) -> bool {
        if !self.replay_mode {
            return false;
        }
        let Some(world) = &mut self.world else {
            return false;
        };
        let n = steps.clamp(1, 16) as usize;
        for _ in 0..n {
            if self.replay_cursor >= self.replay_playback.len() {
                return false;
            }
            let bundle = &self.replay_playback[self.replay_cursor];
            world.apply_turn(&bundle.commands);
            self.replay_cursor += 1;
            if self.replay_cursor.is_multiple_of(REPLAY_KEYFRAME_STRIDE)
                && self.replay_keyframes.len() < REPLAY_MAX_KEYFRAMES
                && !self
                    .replay_keyframes
                    .iter()
                    .any(|(t, _)| *t == self.replay_cursor)
            {
                self.replay_keyframes
                    .push((self.replay_cursor, world.clone()));
            }
        }
        self.replay_cursor < self.replay_playback.len()
    }

    /// Jumps instantaneously (forward or backward) to any turn in the loaded replay using cached keyframes.
    #[func]
    fn seek_replay_turn(&mut self, target_turn: i32) -> bool {
        if !self.replay_mode {
            return false;
        }
        let Some(init) = self.replay_playback_init.clone() else {
            return false;
        };
        let target = usize::try_from(target_turn.max(0))
            .unwrap_or(0)
            .min(self.replay_playback.len());
        if target == self.replay_cursor {
            return true;
        }

        let mut world = if target > self.replay_cursor {
            match self.world.take() {
                Some(w) => w,
                None => {
                    let mut w = SimWorld::new_local(&init, &self.replay_playback_local);
                    w.reveal_map = RevealMap::AllVisible;
                    self.replay_cursor = 0;
                    w
                }
            }
        } else if let Some((kf_turn, kf_world)) = self
            .replay_keyframes
            .iter()
            .filter(|(t, _)| *t <= target)
            .max_by_key(|(t, _)| *t)
        {
            self.replay_cursor = *kf_turn;
            kf_world.clone()
        } else {
            let mut w = SimWorld::new_local(&init, &self.replay_playback_local);
            w.reveal_map = RevealMap::AllVisible;
            self.replay_cursor = 0;
            w
        };

        let jumped_many = target.abs_diff(self.replay_cursor) > 1;
        while self.replay_cursor < target {
            let bundle = &self.replay_playback[self.replay_cursor];
            world.apply_turn(&bundle.commands);
            self.replay_cursor += 1;
            if self.replay_cursor.is_multiple_of(REPLAY_KEYFRAME_STRIDE)
                && self.replay_keyframes.len() < REPLAY_MAX_KEYFRAMES
                && !self
                    .replay_keyframes
                    .iter()
                    .any(|(t, _)| *t == self.replay_cursor)
            {
                self.replay_keyframes
                    .push((self.replay_cursor, world.clone()));
            }
        }
        world.reveal_map = RevealMap::AllVisible;
        if jumped_many {
            world.recent_events.clear();
            world.recent_taunts.clear();
        }
        self.world = Some(world);
        true
    }

    #[func]
    fn stop_replay_mode(&mut self) {
        self.replay_mode = false;
        self.replay_playback_init = None;
        self.replay_playback_local = Default::default();
        self.replay_playback.clear();
        self.replay_keyframes.clear();
        self.replay_cursor = 0;
    }

    #[func]
    fn is_replay_active(&self) -> bool {
        self.replay_mode
    }

    #[func]
    fn get_replay_progress_json(&self) -> GString {
        let ticks_per_turn = self
            .replay_playback_init
            .as_ref()
            .map_or(4u64, |i| u64::from(i.ticks_per_turn.max(1)));
        let tps = aoe_sim::world::SIM_TICKS_PER_SECOND.max(1);
        let elapsed_secs = self
            .world
            .as_ref()
            .map_or((self.replay_cursor as u64 * ticks_per_turn) / tps, |w| {
                w.tick / tps
            });
        let total_secs = (self.replay_playback.len() as u64 * ticks_per_turn) / tps;
        GString::from(
            &serde_json::json!({
                "active": self.replay_mode,
                "turn": self.replay_cursor,
                "total": self.replay_playback.len(),
                "elapsed_secs": elapsed_secs,
                "total_secs": total_secs,
                "ticks_per_turn": ticks_per_turn,
                "ticks_per_sec": tps,
                "done": self.replay_mode && self.replay_cursor >= self.replay_playback.len(),
            })
            .to_string(),
        )
    }

    #[func]
    fn has_recorded_replay(&self) -> bool {
        self.replay_init.is_some() && !self.replay_recorded.is_empty()
    }

    #[func]
    fn get_match_summary_json(&self) -> GString {
        match &self.world {
            Some(w) => {
                let summary = w.match_summary();
                GString::from(&serde_json::to_string(&summary).unwrap_or_default())
            }
            None => GString::new(),
        }
    }

    #[func]
    fn get_fog_of_war(&self) -> PackedByteArray {
        match &self.world {
            Some(w) if self.replay_mode => {
                let len = usize::from(w.map.width) * usize::from(w.map.height);
                PackedByteArray::from(vec![2u8; len].as_slice())
            }
            Some(w) => PackedByteArray::from(w.fog_for_player(self.local_player_id)),
            None => PackedByteArray::new(),
        }
    }

    #[func]
    fn get_sim_tick(&self) -> i64 {
        self.world.as_ref().map_or(-1, |w| w.tick as i64)
    }

    #[func]
    fn get_render_snapshot_json(&self) -> GString {
        match &self.world {
            Some(w) => {
                let viewer = if self.replay_mode {
                    None
                } else {
                    Some(self.local_player_id)
                };
                let snap = w.render_snapshot_for(viewer);
                let json = serde_json::to_string(&snap).unwrap_or_default();
                GString::from(&json)
            }
            None => GString::new(),
        }
    }

    /// High-performance split snapshot: excludes static trees/mines/berries & cliffs
    /// (which rarely change) so per-tick JSON serialization/parsing drops by ~95% on large maps!
    #[func]
    fn get_dynamic_snapshot_json(&self) -> GString {
        match &self.world {
            Some(w) => {
                let viewer = if self.replay_mode {
                    None
                } else {
                    Some(self.local_player_id)
                };
                let mut snap = w.render_snapshot_for(viewer);
                snap.resources.retain(|r| {
                    r.is_huntable
                        || matches!(
                            r.sprite,
                            SpriteId::ResourceWhale
                                | SpriteId::ResourceFish
                                | SpriteId::ResourceFarmPlot
                        )
                });
                snap.cliffs.clear();
                let json = serde_json::to_string(&snap).unwrap_or_default();
                GString::from(&json)
            }
            None => GString::new(),
        }
    }

    /// Fast O(N) Rust signature over static resources + cliffs (fog masking happens client-side,
    /// so scouting new tiles NEVER triggers expensive multi-megabyte JSON re-serializations!).
    #[func]
    fn get_static_world_signature(&self) -> i64 {
        let Some(w) = &self.world else {
            return -1;
        };
        let mut h: u64 = 0xcbf29ce484222325;
        let mut count: u64 = 0;
        for r in w.resources.values() {
            if r.is_huntable
                || matches!(
                    r.sprite,
                    SpriteId::ResourceWhale | SpriteId::ResourceFish | SpriteId::ResourceFarmPlot
                )
            {
                continue;
            }
            count += 1;
            let key = (u64::from(r.id) << 16) | u64::from(r.sprite as u16);
            h ^= key;
            h = h.wrapping_mul(0x100000001b3);
        }
        h ^= (count << 32) ^ (w.map.cliffs.len() as u64);
        (h & 0x7FFF_FFFF_FFFF_FFFF) as i64
    }

    #[func]
    fn get_static_world_json(&self) -> GString {
        let Some(w) = &self.world else {
            return GString::new();
        };
        let static_res: Vec<_> = w
            .resources
            .values()
            .filter(|r| {
                !r.is_huntable
                    && !matches!(
                        r.sprite,
                        SpriteId::ResourceWhale
                            | SpriteId::ResourceFish
                            | SpriteId::ResourceFarmPlot
                    )
            })
            .map(|r| {
                serde_json::json!({
                    "id": r.id,
                    "kind": r.kind,
                    "sprite": r.sprite,
                    "tile": r.tile,
                    "pos_x_milli": r.pos.x.raw(),
                    "pos_y_milli": r.pos.y.raw(),
                    "remaining": r.remaining,
                    "is_huntable": false,
                    "alive": false,
                })
            })
            .collect();
        let payload = serde_json::json!({
            "resources": static_res,
            "cliffs": w.map.cliffs,
        });
        GString::from(&payload.to_string())
    }

    #[func]
    fn get_resource_remaining(&self, resource_id: i32) -> i32 {
        let Some(w) = &self.world else {
            return -1;
        };
        if resource_id < 0 {
            return -1;
        }
        w.resources
            .get(&(resource_id as u32))
            .map_or(-1, |r| r.remaining as i32)
    }

    #[func]
    fn get_active_theme_name(&self) -> GString {
        self.assets.provider_name().into()
    }

    #[func]
    fn get_tile_surface(&self, tile_type_id: i32) -> VarDictionary {
        let tile = match tile_type_id {
            1 => TileTypeId::Dirt,
            2 => TileTypeId::Sand,
            3 => TileTypeId::Water,
            4 => TileTypeId::ForestFloor,
            5 => TileTypeId::Shallows,
            _ => TileTypeId::Grass,
        };
        match self.assets.load_tile(tile) {
            Ok(surface) => surface_to_dict(&surface),
            Err(_) => VarDictionary::new(),
        }
    }

    #[func]
    fn get_sprite_surface(&self, sprite_id: i32, r: i32, g: i32, b: i32) -> VarDictionary {
        let sprite = match sprite_id {
            100 => SpriteId::UnitVillager,
            101 => SpriteId::UnitClubman,
            102 => SpriteId::UnitAxeman,
            103 => SpriteId::UnitBowman,
            104 => SpriteId::UnitScout,
            105 => SpriteId::UnitSwordsman,
            106 => SpriteId::UnitCavalry,
            107 => SpriteId::UnitSlinger,
            108 => SpriteId::UnitHoplite,
            109 => SpriteId::UnitPriest,
            110 => SpriteId::UnitCatapult,
            111 => SpriteId::UnitBallista,
            112 => SpriteId::UnitCompositeBowman,
            113 => SpriteId::UnitChariot,
            114 => SpriteId::UnitChariotArcher,
            115 => SpriteId::UnitHorseArcher,
            116 => SpriteId::UnitWarElephant,
            117 => SpriteId::UnitFishingBoat,
            118 => SpriteId::UnitTradeBoat,
            119 => SpriteId::UnitWarGalley,
            120 => SpriteId::UnitTrireme,
            121 => SpriteId::UnitTransportShip,
            122 => SpriteId::UnitBigDaddy,
            123 => SpriteId::UnitPhotonMan,
            124 => SpriteId::UnitNukeTrooper,
            125 => SpriteId::UnitBigMomma,
            126 => SpriteId::UnitStormbilly,
            127 => SpriteId::UnitPow,
            128 => SpriteId::UnitSaintFrancis,
            129 => SpriteId::UnitDragonBird,
            130 => SpriteId::UnitLaserBear,
            131 => SpriteId::UnitCamelRider,
            132 => SpriteId::UnitElephantArcher,
            133 => SpriteId::UnitCatapultTrireme,
            200 => SpriteId::BuildingTownCenter,
            201 => SpriteId::BuildingHouse,
            202 => SpriteId::BuildingGranary,
            203 => SpriteId::BuildingStoragePit,
            204 => SpriteId::BuildingBarracks,
            205 => SpriteId::BuildingArcheryRange,
            206 => SpriteId::BuildingStable,
            207 => SpriteId::BuildingWatchTower,
            208 => SpriteId::BuildingMarket,
            209 => SpriteId::BuildingFarm,
            210 => SpriteId::BuildingStoneWall,
            211 => SpriteId::BuildingTemple,
            212 => SpriteId::BuildingAcademy,
            213 => SpriteId::BuildingSiegeWorkshop,
            214 => SpriteId::BuildingGovernmentCenter,
            215 => SpriteId::BuildingWonder,
            216 => SpriteId::BuildingDock,
            300 => SpriteId::ResourceBerryBush,
            301 => SpriteId::ResourceTree,
            302 => SpriteId::ResourceGoldMine,
            303 => SpriteId::ResourceStoneMine,
            304 => SpriteId::ResourceGazelle,
            305 => SpriteId::ResourceElephant,
            306 => SpriteId::ResourceFish,
            307 => SpriteId::ResourceFarmPlot,
            308 => SpriteId::MapArtifact,
            309 => SpriteId::ResourceLion,
            310 => SpriteId::ResourceTreeStump,
            311 => SpriteId::MapRuin,
            312 => SpriteId::Rubble,
            313 => SpriteId::ResourceCrocodile,
            314 => SpriteId::ResourceWhale,
            _ => SpriteId::UnitVillager,
        };
        let team = Some([r as u8, g as u8, b as u8]);
        match self.assets.load_sprite(sprite, team) {
            Ok(surface) => surface_to_dict(&surface),
            Err(_) => VarDictionary::new(),
        }
    }
}

impl AoeGameBridge {
    fn send_net(&self, msg: ClientMessage) -> bool {
        self.net.as_ref().is_some_and(|c| c.send(msg).is_ok())
    }

    fn dispatch_command(&mut self, command: PlayerCommand) {
        if self.replay_mode {
            return;
        }
        if self.is_multiplayer {
            let current_turn = self.world.as_ref().map_or(0, |w| w.turn);
            let _ = self.send_net(ClientMessage::SubmitCommand {
                target_turn: current_turn + self.turn_delay,
                command,
            });
        } else if let Some(world) = &mut self.world {
            let turn = world.turn;
            let tc = TurnCommand {
                player_id: self.local_player_id,
                command,
            };
            world.apply_turn(std::slice::from_ref(&tc));
            if self.replay_init.is_some() && self.replay_recorded.len() < 40_000 {
                self.replay_recorded.push(TurnBundle {
                    turn,
                    commands: vec![tc],
                    server_state_hash: [0u8; 32],
                });
            }
        }
    }
}

fn map_size_from_index(idx: i32) -> MapSize {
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

fn map_type_from_index(idx: i32) -> MapType {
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

fn starting_age_from_index(idx: i32) -> StartingAge {
    match idx {
        1 => StartingAge::Tool,
        2 => StartingAge::Bronze,
        3 => StartingAge::Iron,
        4 => StartingAge::PostIron,
        5 => StartingAge::Nomad,
        _ => StartingAge::Stone,
    }
}

fn starting_resources_from_index(idx: i32) -> StartingResources {
    match idx {
        1 => StartingResources::Medium,
        2 => StartingResources::High,
        3 => StartingResources::Deathmatch,
        4 => StartingResources::Nomad,
        _ => StartingResources::Default,
    }
}

fn ai_difficulty_from_index(idx: i32) -> AiDifficulty {
    match idx {
        0 => AiDifficulty::Easiest,
        1 => AiDifficulty::Easy,
        3 => AiDifficulty::Hard,
        4 => AiDifficulty::Hardest,
        _ => AiDifficulty::Moderate,
    }
}

fn victory_from_index(idx: i32) -> VictoryCondition {
    match idx {
        1 => VictoryCondition::Conquest,
        2 => VictoryCondition::Score,
        3 => VictoryCondition::TimeLimit,
        _ => VictoryCondition::Standard,
    }
}

fn reveal_map_from_index(idx: i32) -> RevealMap {
    match idx {
        1 => RevealMap::Explored,
        2 => RevealMap::AllVisible,
        _ => RevealMap::Normal,
    }
}

fn game_speed_from_index(idx: i32) -> GameSpeed {
    match idx {
        0 => GameSpeed::Slow,
        2 => GameSpeed::Fast,
        _ => GameSpeed::Normal,
    }
}

fn civ_from_index(idx: i32) -> CivilizationId {
    let i = idx.clamp(0, 15) as usize;
    CivilizationId::ALL[i]
}

fn unit_kind_from_index(idx: i32) -> UnitKind {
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

fn building_kind_from_index(idx: i32) -> BuildingKind {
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

fn resource_from_index(idx: i32) -> ResourceKind {
    match idx {
        1 => ResourceKind::Wood,
        2 => ResourceKind::Gold,
        3 => ResourceKind::Stone,
        _ => ResourceKind::Food,
    }
}

fn map_generator_from_index(idx: i32) -> MapGeneratorStyle {
    match idx {
        0 => MapGeneratorStyle::Original1997,
        _ => MapGeneratorStyle::ModernNoise,
    }
}

fn surface_to_dict(s: &SpriteSurface) -> VarDictionary {
    let mut dict = VarDictionary::new();
    dict.set("width", s.width as i32);
    dict.set("height", s.height as i32);
    dict.set("pivot_x", s.pivot_x);
    dict.set("pivot_y", s.pivot_y);
    dict.set("rgba", PackedByteArray::from(s.rgba.as_slice()));
    dict
}

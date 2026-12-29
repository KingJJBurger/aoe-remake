use super::*;

impl AoeGameBridge {
    pub(super) fn send_net(&self, msg: ClientMessage) -> bool {
        self.net.as_ref().is_some_and(|c| c.send(msg).is_ok())
    }
    pub(super) fn connect_server_impl(&mut self, ws_url: GString) -> bool {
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

    pub(super) fn disconnect_server_impl(&mut self) {
        if let Some(old) = self.net.take() {
            old.shutdown();
        }
        self.local_user_id = None;
    }

    pub(super) fn is_server_connected_impl(&self) -> bool {
        self.net.is_some()
    }

    pub(super) fn register_user_impl(&self, username: GString, password: GString) -> bool {
        self.send_net(ClientMessage::Register(RegisterRequest {
            username: username.to_string(),
            password: password.to_string(),
        }))
    }

    pub(super) fn login_user_impl(&self, username: GString, password: GString) -> bool {
        self.send_net(ClientMessage::Login(LoginRequest {
            username: username.to_string(),
            password: password.to_string(),
        }))
    }

    pub(super) fn request_lobbies_impl(&self) -> bool {
        self.send_net(ClientMessage::ListLobbies)
    }

    pub(super) fn request_leaderboard_impl(&self, limit: i32) -> bool {
        self.send_net(ClientMessage::GetLeaderboard {
            limit: limit.clamp(1, 100) as u32,
        })
    }

    pub(super) fn create_lobby_impl(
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

    pub(super) fn create_lobby_json_impl(&self, name: GString, config_json: GString) -> bool {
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

    pub(super) fn join_lobby_impl(&self, lobby_id: GString) -> bool {
        self.send_net(ClientMessage::JoinLobby {
            lobby_id: lobby_id.to_string(),
        })
    }

    pub(super) fn leave_lobby_impl(&self) -> bool {
        self.send_net(ClientMessage::LeaveLobby)
    }

    pub(super) fn set_ready_impl(&self, ready: bool) -> bool {
        self.send_net(ClientMessage::UpdateLobbySlot {
            color: None,
            team: None,
            civ: None,
            ready: Some(ready),
        })
    }

    pub(super) fn update_lobby_slot_impl(
        &self,
        civ_idx: i32,
        color_idx: i32,
        team: i32,
        ready: bool,
    ) -> bool {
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

    pub(super) fn add_lobby_bot_impl(&self, diff_idx: i32, civ_idx: i32, team: i32) -> bool {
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

    pub(super) fn remove_lobby_bot_impl(&self, slot_index: i32) -> bool {
        self.send_net(ClientMessage::RemoveLobbyBot {
            slot_index: slot_index.clamp(0, 7) as u8,
        })
    }

    pub(super) fn change_password_impl(&self, current_pwd: GString, new_pwd: GString) -> bool {
        self.send_net(ClientMessage::ChangePassword {
            current_password: current_pwd.to_string(),
            new_password: new_pwd.to_string(),
        })
    }

    pub(super) fn request_match_history_impl(&self, limit: i32) -> bool {
        self.send_net(ClientMessage::GetMatchHistory {
            limit: limit.clamp(1, 50) as u32,
        })
    }

    pub(super) fn sync_offline_stats_json_impl(&self, json: GString) -> bool {
        let Ok(mig) =
            serde_json::from_str::<aoe_protocol::auth::OfflineStatsMigration>(&json.to_string())
        else {
            return false;
        };
        self.send_net(ClientMessage::SyncOfflineStats(mig))
    }

    pub(super) fn report_playtime_impl(&self, delta_secs: i64) -> bool {
        if delta_secs <= 0 {
            return false;
        }
        self.send_net(ClientMessage::ReportPlaytime {
            delta_secs: delta_secs.min(600) as u64,
        })
    }

    pub(super) fn return_to_lobby_impl(&mut self) -> bool {
        self.is_multiplayer = false;
        self.send_net(ClientMessage::ReturnToLobby)
    }

    pub(super) fn is_multiplayer_active_impl(&self) -> bool {
        self.is_multiplayer
    }

    pub(super) fn start_match_impl(&self) -> bool {
        self.send_net(ClientMessage::StartMatch)
    }

    pub(super) fn poll_network_impl(&mut self) -> PackedStringArray {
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
}

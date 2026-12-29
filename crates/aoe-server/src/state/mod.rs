//! Shared in-memory server coordinator: connections, 8-player lobbies, and active matches.

mod lobby;

use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::Instant;

use aoe_protocol::lobby::{
    AiDifficulty, CivilizationId, LobbyConfig, LobbySlot, LobbyState, LobbySummary, PlayerColor,
};
use aoe_protocol::messages::ServerMessage;
use aoe_protocol::sim_types::{MatchInit, MatchPlayerConfig, PlayerCommand, TurnNumber};
use rand::RngCore;
use tokio::sync::{Mutex, mpsc};
use uuid::Uuid;

use crate::config::ServerConfig;
use crate::db::Database;
use crate::match_runner::{MatchHandle, MatchInput, spawn_match};

pub type ConnectionId = u64;

/// Authenticated session attached to a WebSocket connection.
#[derive(Debug, Clone)]
pub struct SessionIdentity {
    pub user_id: i64,
    pub username: String,
}

struct ClientConn {
    tx: mpsc::UnboundedSender<ServerMessage>,
    identity: Option<SessionIdentity>,
    lobby_id: Option<String>,
    match_id: Option<String>,
}

struct LobbyRoom {
    state: LobbyState,
    /// `user_id -> connection_id`
    members: BTreeMap<i64, ConnectionId>,
}

struct Coordinator {
    next_conn_id: ConnectionId,
    connections: BTreeMap<ConnectionId, ClientConn>,
    lobbies: BTreeMap<String, LobbyRoom>,
    matches: BTreeMap<String, MatchHandle>,
}

impl Coordinator {
    fn new() -> Self {
        Self {
            next_conn_id: 1,
            connections: BTreeMap::new(),
            lobbies: BTreeMap::new(),
            matches: BTreeMap::new(),
        }
    }
}

/// Top-level shared state cloned into Axum handlers.
#[derive(Clone)]
pub struct AppState {
    pub config: ServerConfig,
    pub db: Database,
    pub started_at: Instant,
    coord: Arc<Mutex<Coordinator>>,
}

/// Snapshot exposed at `GET /api/v1/status`.
#[derive(Debug, serde::Serialize)]
pub struct ServerStatusSnapshot {
    pub service: &'static str,
    pub version: &'static str,
    pub protocol_version: u32,
    pub uptime_secs: u64,
    pub online_connections: usize,
    pub open_lobbies: usize,
    pub active_matches: usize,
    pub db_ready: bool,
}

impl AppState {
    #[must_use]
    pub fn new(config: ServerConfig, db: Database) -> Self {
        Self {
            config,
            db,
            started_at: Instant::now(),
            coord: Arc::new(Mutex::new(Coordinator::new())),
        }
    }

    pub async fn status_snapshot(&self) -> ServerStatusSnapshot {
        let db_ready = self.db.ping().await;
        let guard = self.coord.lock().await;
        ServerStatusSnapshot {
            service: "aoe-server",
            version: env!("CARGO_PKG_VERSION"),
            protocol_version: aoe_protocol::PROTOCOL_VERSION,
            uptime_secs: self.started_at.elapsed().as_secs(),
            online_connections: guard.connections.len(),
            open_lobbies: guard.lobbies.len(),
            active_matches: guard.matches.len(),
            db_ready,
        }
    }

    pub async fn register_connection(
        &self,
        tx: mpsc::UnboundedSender<ServerMessage>,
    ) -> ConnectionId {
        let mut g = self.coord.lock().await;
        let id = g.next_conn_id;
        g.next_conn_id += 1;
        g.connections.insert(
            id,
            ClientConn {
                tx,
                identity: None,
                lobby_id: None,
                match_id: None,
            },
        );
        id
    }

    pub async fn set_identity(&self, conn_id: ConnectionId, identity: SessionIdentity) {
        let mut g = self.coord.lock().await;
        if let Some(c) = g.connections.get_mut(&conn_id) {
            c.identity = Some(identity);
        }
    }

    pub async fn get_identity(&self, conn_id: ConnectionId) -> Option<SessionIdentity> {
        let g = self.coord.lock().await;
        g.connections.get(&conn_id).and_then(|c| c.identity.clone())
    }

    fn detach_from_active_match_locked(g: &mut Coordinator, conn_id: ConnectionId) {
        let (maybe_user_id, maybe_match_id) = match g.connections.get_mut(&conn_id) {
            Some(c) => (c.identity.as_ref().map(|i| i.user_id), c.match_id.take()),
            None => return,
        };
        if let (Some(user_id), Some(match_id)) = (maybe_user_id, maybe_match_id)
            && let Some(handle) = g.matches.get(&match_id)
            && let Some(&player_id) = handle.user_to_player.get(&user_id)
        {
            let _ = handle.tx.send(MatchInput::PlayerDisconnected { player_id });
        }
    }

    /// Re-sends the current lobby state to a player returning from a completed match.
    pub async fn return_to_lobby(&self, conn_id: ConnectionId) {
        let g = self.coord.lock().await;
        if let Some(c) = g.connections.get(&conn_id)
            && let Some(lid) = &c.lobby_id
            && let Some(room) = g.lobbies.get(lid)
        {
            let _ = c.tx.send(ServerMessage::LobbyUpdated(room.state.clone()));
        } else if let Some(c) = g.connections.get(&conn_id) {
            let _ =
                c.tx.send(ServerMessage::LobbyList(Self::open_lobbies_locked(&g)));
        }
    }

    pub async fn admin_kick_user(&self, user_id: i64, reason: &str) -> usize {
        let mut g = self.coord.lock().await;
        let targets: Vec<ConnectionId> = g
            .connections
            .iter()
            .filter(|(_, c)| c.identity.as_ref().is_some_and(|id| id.user_id == user_id))
            .map(|(&cid, _)| cid)
            .collect();
        for cid in &targets {
            if let Some(c) = g.connections.get(cid) {
                let _ = c.tx.send(ServerMessage::Kicked {
                    reason: reason.to_string(),
                });
            }
            Self::detach_from_active_match_locked(&mut g, *cid);
            Self::remove_from_lobby_locked(&mut g, *cid);
            g.connections.remove(cid);
        }
        if !targets.is_empty() {
            Self::broadcast_lobby_list_locked(&g);
        }
        targets.len()
    }

    pub async fn admin_close_lobby(&self, lobby_id: &str) -> bool {
        let mut g = self.coord.lock().await;
        let Some(room) = g.lobbies.remove(lobby_id) else {
            return false;
        };
        for cid in room.members.values() {
            if let Some(c) = g.connections.get_mut(cid) {
                c.lobby_id = None;
                let _ = c.tx.send(ServerMessage::LobbyLeft);
                let _ = c.tx.send(ServerMessage::ServerNotice {
                    message: "Die Lobby wurde von einem Administrator geschlossen.".to_string(),
                });
            }
        }
        Self::broadcast_lobby_list_locked(&g);
        true
    }

    pub async fn admin_broadcast_notice(&self, message: &str) -> usize {
        let g = self.coord.lock().await;
        let mut sent = 0usize;
        for c in g.connections.values() {
            if c.tx
                .send(ServerMessage::ServerNotice {
                    message: message.to_string(),
                })
                .is_ok()
            {
                sent += 1;
            }
        }
        sent
    }

    pub async fn admin_overview_json(&self) -> serde_json::Value {
        let g = self.coord.lock().await;
        let online_users: Vec<serde_json::Value> = g
            .connections
            .iter()
            .filter_map(|(&cid, c)| {
                c.identity.as_ref().map(|id| {
                    serde_json::json!({
                        "conn_id": cid,
                        "user_id": id.user_id,
                        "username": id.username,
                        "lobby_id": c.lobby_id,
                        "in_match": c.match_id.is_some(),
                    })
                })
            })
            .collect();
        let lobbies: Vec<serde_json::Value> = g
            .lobbies
            .values()
            .map(|r| {
                serde_json::json!({
                    "lobby_id": r.state.lobby_id,
                    "name": r.state.config.name,
                    "players": r.state.slots.len(),
                    "max_players": r.state.config.max_players,
                    "in_progress": r.state.in_progress,
                    "map_size": r.state.config.map_size.label(),
                })
            })
            .collect();
        serde_json::json!({
            "version": env!("CARGO_PKG_VERSION"),
            "protocol_version": aoe_protocol::PROTOCOL_VERSION,
            "uptime_secs": self.started_at.elapsed().as_secs(),
            "online_connections": g.connections.len(),
            "active_matches": g.matches.len(),
            "online_users": online_users,
            "lobbies": lobbies,
        })
    }

    pub async fn start_match(&self, conn_id: ConnectionId) -> Result<(), String> {
        let mut g = self.coord.lock().await;
        let (user_id, lobby_id) = {
            let c = g
                .connections
                .get(&conn_id)
                .ok_or_else(|| "connection not found".to_string())?;
            let id = c
                .identity
                .as_ref()
                .ok_or_else(|| "authentication required".to_string())?
                .user_id;
            let lid = c
                .lobby_id
                .clone()
                .ok_or_else(|| "not inside a lobby".to_string())?;
            (id, lid)
        };

        let room = g
            .lobbies
            .get_mut(&lobby_id)
            .ok_or_else(|| "lobby not found".to_string())?;

        if room.state.host_user_id != user_id {
            return Err("Nur der Lobby-Host kann das Match starten.".to_string());
        }
        if room.state.in_progress {
            return Err("Match läuft bereits.".to_string());
        }
        if room.state.slots.len() < 2 && !room.state.config.fill_with_ai {
            return Err(
                "Mindestens 2 Spieler erforderlich — warte bis ein Mitspieler beitritt (oder aktiviere 'Mit KI auffüllen')."
                    .to_string(),
            );
        }
        if !room.state.slots.iter().all(|s| s.ready) {
            return Err("Alle Mitspieler müssen zuerst auf 'Bereit' klicken.".to_string());
        }

        room.state.in_progress = true;
        let match_id = Uuid::new_v4().to_string();
        let seed = room
            .state
            .config
            .map_seed
            .unwrap_or_else(|| rand::rngs::OsRng.next_u64());

        let ror_on = room.state.config.ror_techs;
        let mut players: Vec<MatchPlayerConfig> = room
            .state
            .slots
            .iter()
            .enumerate()
            .map(|(idx, slot)| MatchPlayerConfig {
                player_id: idx as u8,
                user_id: slot.user_id,
                username: slot.username.clone(),
                color: slot.color,
                team: slot.team,
                civ: slot.civ.clamp_for_rules(ror_on),
                is_ai: slot.is_ai,
                ai_difficulty: if slot.is_ai {
                    slot.ai_difficulty
                } else {
                    room.state.config.ai_difficulty
                },
            })
            .collect();

        // Optionally populate empty lobby seats with AI opponents (e.g. 2v2 Co-op vs AI!)
        if room.state.config.fill_with_ai {
            let target_count = usize::from(room.state.config.max_players.clamp(2, 8));
            let ai_civs_ror = [
                CivilizationId::Egyptian,
                CivilizationId::Babylonian,
                CivilizationId::Persian,
                CivilizationId::Carthaginian,
                CivilizationId::Macedonian,
                CivilizationId::Hittite,
                CivilizationId::Assyrian,
                CivilizationId::Sumerian,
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
            let ai_civs: &[CivilizationId] = if ror_on {
                &ai_civs_ror
            } else {
                &ai_civs_classic
            };
            let all_humans_same_team =
                players.len() >= 2 && players.iter().all(|p| p.team == players[0].team);
            let ai_coop_team = if all_humans_same_team {
                if players[0].team == 1 { 2 } else { 1 }
            } else {
                0
            };
            let mut ai_idx = 0usize;
            while players.len() < target_count {
                let pid = players.len() as u8;
                let used_colors: Vec<PlayerColor> = players.iter().map(|p| p.color).collect();
                let color = PlayerColor::ALL
                    .into_iter()
                    .find(|c| !used_colors.contains(c))
                    .unwrap_or(PlayerColor::ALL[usize::from(pid) % PlayerColor::ALL.len()]);
                let civ = ai_civs[ai_idx % ai_civs.len()];
                ai_idx += 1;
                let team = if ai_coop_team > 0 {
                    ai_coop_team
                } else {
                    pid + 1
                };
                players.push(MatchPlayerConfig {
                    player_id: pid,
                    user_id: -i64::from(pid + 1),
                    username: format!(
                        "KI {} ({}, {})",
                        ai_idx,
                        civ.label(),
                        room.state.config.ai_difficulty.label()
                    ),
                    color,
                    team,
                    civ,
                    is_ai: true,
                    ai_difficulty: room.state.config.ai_difficulty,
                });
            }
        }

        let init = MatchInit {
            match_id: match_id.clone(),
            seed,
            map_size: room.state.config.map_size,
            map_type: room.state.config.map_type,
            pop_limit: room.state.config.pop_limit,
            starting_age: room.state.config.starting_age,
            starting_resources: room.state.config.starting_resources,
            victory: room.state.config.victory,
            reveal_map: room.state.config.reveal_map,
            game_speed: room.state.config.game_speed,
            full_tech_tree: room.state.config.full_tech_tree,
            cheats_enabled: room.state.config.cheats_enabled,
            auto_reseed_allowed: room.state.config.auto_reseed_allowed,
            map_generator: room.state.config.map_generator,
            fixed_positions: room.state.config.fixed_positions,
            extended_techs: room.state.config.ror_techs
                || room.state.config.custom_techs
                || room.state.config.extended_techs,
            ror_techs: room.state.config.ror_techs,
            custom_techs: room.state.config.custom_techs,
            ticks_per_turn: 2,
            turn_delay: 2,
            players: players.clone(),
        };

        let member_conns: Vec<(i64, ConnectionId)> =
            room.members.iter().map(|(&uid, &cid)| (uid, cid)).collect();

        let mut player_senders = BTreeMap::new();
        for p in &players {
            if let Some((_, cid)) = member_conns.iter().find(|(uid, _)| *uid == p.user_id)
                && let Some(c) = g.connections.get_mut(cid)
            {
                c.match_id = Some(match_id.clone());
                player_senders.insert(p.player_id, c.tx.clone());
            }
        }

        let (done_tx, done_rx) = tokio::sync::oneshot::channel::<String>();
        let handle = spawn_match(
            init,
            player_senders,
            self.db.clone(),
            self.config.replay_dir.clone(),
            self.config.turn_interval_ms,
            done_tx,
        );
        g.matches.insert(match_id, handle);
        Self::broadcast_lobby_list_locked(&g);

        // Post-match lobby persistence: keep remaining connected players INSIDE the lobby
        // so the host can immediately adjust settings & start the next match!
        let coord_clone = Arc::clone(&self.coord);
        let finished_lobby_id = lobby_id.clone();
        tokio::spawn(async move {
            if let Ok(ended_id) = done_rx.await {
                let mut g = coord_clone.lock().await;
                g.matches.remove(&ended_id);
                for c in g.connections.values_mut() {
                    if c.match_id.as_deref() == Some(ended_id.as_str()) {
                        c.match_id = None;
                    }
                }
                let mut remove_empty = false;
                let mut notify_state: Option<(LobbyState, Vec<ConnectionId>)> = None;
                let alive_conns: Vec<ConnectionId> = g.connections.keys().copied().collect();
                if let Some(room) = g.lobbies.get_mut(&finished_lobby_id) {
                    room.state.in_progress = false;
                    // Drop disconnected humans while preserving AI bot slots
                    let dropped_uids: Vec<i64> = room
                        .members
                        .iter()
                        .filter(|(_, cid)| !alive_conns.contains(cid))
                        .map(|(&uid, _)| uid)
                        .collect();
                    for uid in dropped_uids {
                        room.members.remove(&uid);
                        room.state.slots.retain(|s| s.user_id != uid);
                    }
                    if room.members.is_empty() {
                        remove_empty = true;
                    } else {
                        // Ensure a connected human is host
                        if !room
                            .state
                            .slots
                            .iter()
                            .any(|s| !s.is_ai && s.user_id == room.state.host_user_id)
                            && let Some(first_human) = room
                                .state
                                .slots
                                .iter()
                                .find(|s| !s.is_ai)
                                .map(|s| s.user_id)
                        {
                            room.state.host_user_id = first_human;
                        }
                        for (i, s) in room.state.slots.iter_mut().enumerate() {
                            s.slot_index = i as u8;
                            s.is_host = !s.is_ai && s.user_id == room.state.host_user_id;
                            s.ready = s.is_ai || s.is_host;
                        }
                        let conns: Vec<ConnectionId> = room.members.values().copied().collect();
                        notify_state = Some((room.state.clone(), conns));
                    }
                }
                if remove_empty {
                    g.lobbies.remove(&finished_lobby_id);
                } else if let Some((st, conns)) = notify_state {
                    for cid in conns {
                        if let Some(c) = g.connections.get(&cid) {
                            let _ = c.tx.send(ServerMessage::LobbyUpdated(st.clone()));
                        }
                    }
                }
                Self::broadcast_lobby_list_locked(&g);
            }
        });

        Ok(())
    }

    pub async fn submit_command(
        &self,
        conn_id: ConnectionId,
        target_turn: TurnNumber,
        command: PlayerCommand,
    ) -> Result<(), String> {
        let g = self.coord.lock().await;
        let conn = g
            .connections
            .get(&conn_id)
            .ok_or_else(|| "connection not found".to_string())?;
        let user_id = conn
            .identity
            .as_ref()
            .ok_or_else(|| "authentication required".to_string())?
            .user_id;
        let match_id = conn
            .match_id
            .as_ref()
            .ok_or_else(|| "not in an active match".to_string())?;
        let handle = g
            .matches
            .get(match_id)
            .ok_or_else(|| "match no longer active".to_string())?;
        let &player_id = handle
            .user_to_player
            .get(&user_id)
            .ok_or_else(|| "player not part of match".to_string())?;

        handle
            .tx
            .send(MatchInput::SubmitCommand {
                player_id,
                target_turn,
                command,
            })
            .map_err(|_| "match loop closed".to_string())
    }

    pub async fn report_desync(
        &self,
        conn_id: ConnectionId,
        turn: TurnNumber,
        client_hash: [u8; 32],
    ) {
        let g = self.coord.lock().await;
        if let Some(conn) = g.connections.get(&conn_id)
            && let (Some(id), Some(mid)) = (&conn.identity, &conn.match_id)
            && let Some(handle) = g.matches.get(mid)
            && let Some(&player_id) = handle.user_to_player.get(&id.user_id)
        {
            let _ = handle.tx.send(MatchInput::ReportDesync {
                player_id,
                turn,
                client_hash,
            });
        }
    }

    pub async fn disconnect(&self, conn_id: ConnectionId) {
        let mut g = self.coord.lock().await;
        Self::remove_from_lobby_locked(&mut g, conn_id);
        if let Some(conn) = g.connections.remove(&conn_id)
            && let (Some(id), Some(mid)) = (conn.identity, conn.match_id)
            && let Some(handle) = g.matches.get(&mid)
            && let Some(&player_id) = handle.user_to_player.get(&id.user_id)
        {
            let _ = handle.tx.send(MatchInput::PlayerDisconnected { player_id });
        }
        Self::broadcast_lobby_list_locked(&g);
    }
}

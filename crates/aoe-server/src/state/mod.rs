//! Shared in-memory server coordinator: connections, 8-player lobbies, and active matches.

mod lobby;

mod match_lifecycle;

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

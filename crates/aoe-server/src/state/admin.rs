use super::{AppState, ConnectionId, ServerMessage};

impl AppState {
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
}

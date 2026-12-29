use super::{
    AiDifficulty, AppState, BTreeMap, CivilizationId, ConnectionId, Coordinator, LobbyConfig,
    LobbyRoom, LobbySlot, LobbyState, LobbySummary, PlayerColor, ServerMessage, Uuid,
};

impl AppState {
    pub async fn list_lobbies(&self) -> Vec<LobbySummary> {
        let g = self.coord.lock().await;
        Self::open_lobbies_locked(&g)
    }

    pub(super) fn open_lobbies_locked(g: &Coordinator) -> Vec<LobbySummary> {
        g.lobbies
            .values()
            .filter(|room| !room.state.in_progress)
            .map(|room| {
                let host_username = room
                    .state
                    .slots
                    .iter()
                    .find(|s| s.is_host)
                    .map_or_else(|| "Unknown".to_string(), |s| s.username.clone());
                LobbySummary {
                    lobby_id: room.state.lobby_id.clone(),
                    name: room.state.config.name.clone(),
                    host_username,
                    map_size: room.state.config.map_size,
                    map_type: room.state.config.map_type,
                    current_players: room.state.slots.len() as u8,
                    max_players: room.state.config.max_players,
                    pop_limit: room.state.config.pop_limit,
                    in_progress: room.state.in_progress,
                }
            })
            .collect()
    }

    pub(super) fn broadcast_lobby_list_locked(g: &Coordinator) {
        let list = Self::open_lobbies_locked(g);
        for c in g.connections.values() {
            if c.identity.is_some() && c.match_id.is_none() {
                let _ = c.tx.send(ServerMessage::LobbyList(list.clone()));
            }
        }
    }

    pub async fn create_lobby(
        &self,
        conn_id: ConnectionId,
        raw_config: LobbyConfig,
    ) -> Result<LobbyState, String> {
        let mut g = self.coord.lock().await;
        let identity = g
            .connections
            .get(&conn_id)
            .and_then(|c| c.identity.clone())
            .ok_or_else(|| "Anmeldung erforderlich (erst einloggen)".to_string())?;

        // Cleanly leave any previous lobby or finished/abandoned match
        Self::detach_from_active_match_locked(&mut g, conn_id);
        Self::remove_from_lobby_locked(&mut g, conn_id);

        let mut config = raw_config.sanitized();
        if config.name == "AoE 1 Custom Match" || config.name == "AoE 1 Match" {
            config.name = format!("Gefecht von {}", identity.username);
        }
        let lobby_id = Uuid::new_v4().to_string()[..8].to_string();

        let host_slot = LobbySlot {
            slot_index: 0,
            user_id: identity.user_id,
            username: identity.username,
            color: PlayerColor::Blue,
            team: 1,
            civ: CivilizationId::Greek,
            ready: true,
            is_host: true,
            is_ai: false,
            ai_difficulty: config.ai_difficulty,
        };

        let state = LobbyState {
            lobby_id: lobby_id.clone(),
            config,
            host_user_id: identity.user_id,
            slots: vec![host_slot],
            in_progress: false,
        };

        let mut members = BTreeMap::new();
        members.insert(identity.user_id, conn_id);

        g.lobbies.insert(
            lobby_id.clone(),
            LobbyRoom {
                state: state.clone(),
                members,
            },
        );
        if let Some(c) = g.connections.get_mut(&conn_id) {
            c.lobby_id = Some(lobby_id);
            let _ = c.tx.send(ServerMessage::LobbyUpdated(state.clone()));
        }

        Self::broadcast_lobby_list_locked(&g);
        Ok(state)
    }

    pub async fn join_lobby(
        &self,
        conn_id: ConnectionId,
        raw_lobby_id: &str,
    ) -> Result<LobbyState, String> {
        let mut g = self.coord.lock().await;
        let identity = g
            .connections
            .get(&conn_id)
            .and_then(|c| c.identity.clone())
            .ok_or_else(|| "Anmeldung erforderlich (erst einloggen)".to_string())?;

        let needle = raw_lobby_id.trim();
        let resolved_id = g
            .lobbies
            .keys()
            .find(|k| k.eq_ignore_ascii_case(needle))
            .cloned()
            .ok_or_else(|| format!("Lobby `{needle}` wurde nicht gefunden (evtl. geschlossen)."))?;

        // If the player is already inside this exact lobby, simply return its state instead of
        // removing them first (which would destroy a 1-player lobby before re-joining!).
        let already_here = g
            .connections
            .get(&conn_id)
            .and_then(|c| c.lobby_id.as_deref())
            == Some(resolved_id.as_str());
        if already_here && let Some(room) = g.lobbies.get(&resolved_id) {
            let state = room.state.clone();
            if let Some(c) = g.connections.get(&conn_id) {
                let _ = c.tx.send(ServerMessage::LobbyUpdated(state.clone()));
            }
            return Ok(state);
        }

        // Validate target room BEFORE leaving the current lobby so a failed join doesn't strand the user.
        {
            let room = g
                .lobbies
                .get(&resolved_id)
                .ok_or_else(|| format!("Lobby `{needle}` nicht gefunden."))?;
            if room.state.in_progress {
                return Err("Match läuft bereits — bitte eine offene Lobby wählen.".to_string());
            }
            if !room.members.contains_key(&identity.user_id)
                && room.state.slots.len() >= usize::from(room.state.config.max_players)
            {
                return Err("Lobby ist bereits voll.".to_string());
            }
        }

        Self::detach_from_active_match_locked(&mut g, conn_id);
        Self::remove_from_lobby_locked(&mut g, conn_id);

        let room = g
            .lobbies
            .get_mut(&resolved_id)
            .ok_or_else(|| format!("Lobby `{needle}` wurde gerade geschlossen."))?;

        if let std::collections::btree_map::Entry::Occupied(mut entry) =
            room.members.entry(identity.user_id)
        {
            entry.insert(conn_id);
            let updated = room.state.clone();
            if let Some(c) = g.connections.get_mut(&conn_id) {
                c.lobby_id = Some(resolved_id);
                let _ = c.tx.send(ServerMessage::LobbyUpdated(updated.clone()));
            }
            return Ok(updated);
        }

        let used_colors: Vec<PlayerColor> = room.state.slots.iter().map(|s| s.color).collect();
        let next_color = PlayerColor::ALL
            .into_iter()
            .find(|c| !used_colors.contains(c))
            .unwrap_or(PlayerColor::Blue);
        let slot_index = room.state.slots.len() as u8;

        let join_pool: &[CivilizationId] = if room.state.config.ror_techs {
            &CivilizationId::ALL
        } else {
            &CivilizationId::CLASSIC_1997
        };
        let default_join_civ = join_pool[usize::from(slot_index) % join_pool.len()];

        room.state.slots.push(LobbySlot {
            slot_index,
            user_id: identity.user_id,
            username: identity.username,
            color: next_color,
            team: slot_index + 1,
            civ: default_join_civ,
            ready: false,
            is_host: false,
            is_ai: false,
            ai_difficulty: room.state.config.ai_difficulty,
        });
        room.members.insert(identity.user_id, conn_id);

        let updated = room.state.clone();
        let recipient_conns: Vec<ConnectionId> = room.members.values().copied().collect();

        if let Some(c) = g.connections.get_mut(&conn_id) {
            c.lobby_id = Some(resolved_id);
        }

        for cid in recipient_conns {
            if let Some(c) = g.connections.get(&cid) {
                let _ = c.tx.send(ServerMessage::LobbyUpdated(updated.clone()));
            }
        }

        Self::broadcast_lobby_list_locked(&g);
        Ok(updated)
    }

    pub async fn leave_lobby(&self, conn_id: ConnectionId) {
        let mut g = self.coord.lock().await;
        Self::remove_from_lobby_locked(&mut g, conn_id);
        Self::broadcast_lobby_list_locked(&g);
    }

    /// Adds an AI bot into a dedicated lobby slot (host only).
    pub async fn add_lobby_bot(
        &self,
        conn_id: ConnectionId,
        difficulty: AiDifficulty,
        civ: Option<CivilizationId>,
        team: Option<u8>,
    ) -> Result<(), String> {
        let mut g = self.coord.lock().await;
        let (user_id, lobby_id) = {
            let c = g
                .connections
                .get(&conn_id)
                .ok_or_else(|| "Verbindung nicht gefunden".to_string())?;
            let id = c
                .identity
                .as_ref()
                .ok_or_else(|| "Anmeldung erforderlich".to_string())?
                .user_id;
            let lid = c
                .lobby_id
                .clone()
                .ok_or_else(|| "Nicht in einer Lobby".to_string())?;
            (id, lid)
        };
        let room = g
            .lobbies
            .get_mut(&lobby_id)
            .ok_or_else(|| "Lobby existiert nicht mehr".to_string())?;
        if room.state.host_user_id != user_id {
            return Err("Nur der Host darf Bots hinzufügen.".to_string());
        }
        if room.state.in_progress {
            return Err("Match läuft bereits.".to_string());
        }
        if room.state.slots.len() >= usize::from(room.state.config.max_players) {
            return Err("Lobby ist bereits voll.".to_string());
        }
        let used_colors: Vec<PlayerColor> = room.state.slots.iter().map(|s| s.color).collect();
        let color = PlayerColor::ALL
            .into_iter()
            .find(|c| !used_colors.contains(c))
            .unwrap_or(PlayerColor::Red);
        let slot_index = room.state.slots.len() as u8;
        let bot_num = room.state.slots.iter().filter(|s| s.is_ai).count() + 1;
        let ror_on = room.state.config.ror_techs;
        if let Some(req_civ) = civ
            && !ror_on
            && req_civ.is_ror()
        {
            return Err("Rise-of-Rome-Völker sind in dieser Lobby deaktiviert.".to_string());
        }
        let bot_pool: &[CivilizationId] = if ror_on {
            &CivilizationId::ALL
        } else {
            &CivilizationId::CLASSIC_1997
        };
        let bot_civ = civ.unwrap_or(bot_pool[(bot_num + 2) % bot_pool.len()]);
        let min_uid = room
            .state
            .slots
            .iter()
            .map(|s| s.user_id)
            .min()
            .unwrap_or(0)
            .min(0);
        room.state.slots.push(LobbySlot {
            slot_index,
            user_id: min_uid - 1,
            username: format!("KI-Bot {bot_num} ({})", difficulty.label()),
            color,
            team: team.unwrap_or(slot_index + 1).clamp(1, 8),
            civ: bot_civ,
            ready: true,
            is_host: false,
            is_ai: true,
            ai_difficulty: difficulty,
        });
        let updated = room.state.clone();
        let recipients: Vec<ConnectionId> = room.members.values().copied().collect();
        for cid in recipients {
            if let Some(c) = g.connections.get(&cid) {
                let _ = c.tx.send(ServerMessage::LobbyUpdated(updated.clone()));
            }
        }
        Self::broadcast_lobby_list_locked(&g);
        Ok(())
    }

    /// Removes an AI bot slot from the lobby (host only).
    pub async fn remove_lobby_bot(
        &self,
        conn_id: ConnectionId,
        slot_index: u8,
    ) -> Result<(), String> {
        let mut g = self.coord.lock().await;
        let (user_id, lobby_id) = {
            let c = g
                .connections
                .get(&conn_id)
                .ok_or_else(|| "Verbindung nicht gefunden".to_string())?;
            let id = c
                .identity
                .as_ref()
                .ok_or_else(|| "Anmeldung erforderlich".to_string())?
                .user_id;
            let lid = c
                .lobby_id
                .clone()
                .ok_or_else(|| "Nicht in einer Lobby".to_string())?;
            (id, lid)
        };
        let room = g
            .lobbies
            .get_mut(&lobby_id)
            .ok_or_else(|| "Lobby existiert nicht mehr".to_string())?;
        if room.state.host_user_id != user_id {
            return Err("Nur der Host darf Bots entfernen.".to_string());
        }
        if room.state.in_progress {
            return Err("Match läuft bereits.".to_string());
        }
        let idx = usize::from(slot_index);
        if idx >= room.state.slots.len() || !room.state.slots[idx].is_ai {
            return Err("Ungültiger Bot-Platz.".to_string());
        }
        room.state.slots.remove(idx);
        for (i, s) in room.state.slots.iter_mut().enumerate() {
            s.slot_index = i as u8;
        }
        let updated = room.state.clone();
        let recipients: Vec<ConnectionId> = room.members.values().copied().collect();
        for cid in recipients {
            if let Some(c) = g.connections.get(&cid) {
                let _ = c.tx.send(ServerMessage::LobbyUpdated(updated.clone()));
            }
        }
        Self::broadcast_lobby_list_locked(&g);
        Ok(())
    }

    pub async fn update_lobby_slot(
        &self,
        conn_id: ConnectionId,
        color: Option<PlayerColor>,
        team: Option<u8>,
        civ: Option<CivilizationId>,
        ready: Option<bool>,
    ) -> Result<(), String> {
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
            .ok_or_else(|| "lobby no longer exists".to_string())?;

        if let Some(cv) = civ
            && !room.state.config.ror_techs
            && cv.is_ror()
        {
            return Err(
                "Rise-of-Rome-Völker sind nur verfügbar, wenn RoR in dieser Lobby aktiviert ist."
                    .to_string(),
            );
        }

        if let Some(slot) = room.state.slots.iter_mut().find(|s| s.user_id == user_id) {
            if let Some(c) = color {
                slot.color = c;
            }
            if let Some(t) = team {
                slot.team = t.clamp(1, 8);
            }
            if let Some(cv) = civ {
                slot.civ = cv;
            }
            if let Some(r) = ready {
                slot.ready = r;
            }
        }

        let updated = room.state.clone();
        let recipient_conns: Vec<ConnectionId> = room.members.values().copied().collect();
        for cid in recipient_conns {
            if let Some(c) = g.connections.get(&cid) {
                let _ = c.tx.send(ServerMessage::LobbyUpdated(updated.clone()));
            }
        }
        Ok(())
    }

    pub(super) fn remove_from_lobby_locked(g: &mut Coordinator, conn_id: ConnectionId) {
        let (maybe_user_id, maybe_lobby_id) = match g.connections.get_mut(&conn_id) {
            Some(c) => (c.identity.as_ref().map(|i| i.user_id), c.lobby_id.take()),
            None => return,
        };

        let (Some(user_id), Some(lobby_id)) = (maybe_user_id, maybe_lobby_id) else {
            return;
        };

        let mut remove_empty = false;
        let mut broadcast_update: Option<(LobbyState, Vec<ConnectionId>)> = None;

        if let Some(room) = g.lobbies.get_mut(&lobby_id)
            && !room.state.in_progress
        {
            room.members.remove(&user_id);
            room.state.slots.retain(|s| s.user_id != user_id);
            for (i, slot) in room.state.slots.iter_mut().enumerate() {
                slot.slot_index = i as u8;
            }
            if room.state.slots.is_empty() {
                remove_empty = true;
            } else {
                // Promote new host if original host left
                if !room.state.slots.iter().any(|s| s.is_host) {
                    room.state.slots[0].is_host = true;
                    room.state.host_user_id = room.state.slots[0].user_id;
                }
                let conns = room.members.values().copied().collect();
                broadcast_update = Some((room.state.clone(), conns));
            }
        }

        if remove_empty {
            g.lobbies.remove(&lobby_id);
        } else if let Some((state, conns)) = broadcast_update {
            for cid in conns {
                if let Some(c) = g.connections.get(&cid) {
                    let _ = c.tx.send(ServerMessage::LobbyUpdated(state.clone()));
                }
            }
        }
    }
}

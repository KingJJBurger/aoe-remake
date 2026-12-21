//! WebSocket session handler supporting binary `postcard` and JSON wire framing.

use std::time::{SystemTime, UNIX_EPOCH};

use aoe_protocol::messages::{ClientMessage, ServerMessage};
use aoe_protocol::{decode_binary, decode_json, encode_binary, encode_json};
use axum::extract::ws::{Message, WebSocket};
use futures_util::{SinkExt, StreamExt};
use tokio::sync::mpsc;

use crate::state::{AppState, ConnectionId, SessionIdentity};

pub async fn handle_socket(socket: WebSocket, state: AppState) {
    let (mut ws_tx, mut ws_rx) = socket.split();
    let (out_tx, mut out_rx) = mpsc::unbounded_channel::<ServerMessage>();

    let conn_id = state.register_connection(out_tx.clone()).await;
    tracing::info!(conn_id, "client connected via websocket");

    // Default to binary framing; switch to JSON if client speaks JSON text frames.
    let mode = std::sync::Arc::new(std::sync::atomic::AtomicU8::new(0));
    let writer_mode = std::sync::Arc::clone(&mode);

    let writer = tokio::spawn(async move {
        while let Some(msg) = out_rx.recv().await {
            let frame = if writer_mode.load(std::sync::atomic::Ordering::Relaxed) == 1 {
                match encode_json(&msg) {
                    Ok(s) => Message::Text(s.into()),
                    Err(_) => continue,
                }
            } else {
                match encode_binary(&msg) {
                    Ok(b) => Message::Binary(b.into()),
                    Err(_) => continue,
                }
            };
            if ws_tx.send(frame).await.is_err() {
                break;
            }
        }
    });

    while let Some(Ok(frame)) = ws_rx.next().await {
        let parsed = match frame {
            Message::Binary(bytes) => {
                mode.store(0, std::sync::atomic::Ordering::Relaxed);
                decode_binary::<ClientMessage>(&bytes)
            }
            Message::Text(text) => {
                mode.store(1, std::sync::atomic::Ordering::Relaxed);
                decode_json::<ClientMessage>(&text)
            }
            Message::Close(_) => break,
            _ => continue,
        };

        match parsed {
            Ok(msg) => {
                process_client_message(&state, conn_id, &out_tx, msg).await;
            }
            Err(e) => {
                let _ = out_tx.send(ServerMessage::Error {
                    code: "BAD_FRAME".to_string(),
                    message: format!("malformed protocol message: {e}"),
                });
            }
        }
    }

    state.disconnect(conn_id).await;
    writer.abort();
    tracing::info!(conn_id, "client disconnected");
}

async fn process_client_message(
    state: &AppState,
    conn_id: ConnectionId,
    tx: &mpsc::UnboundedSender<ServerMessage>,
    msg: ClientMessage,
) {
    match msg {
        ClientMessage::Ping { client_time_ms } => {
            let server_time_ms = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map_or(0, |d| d.as_millis() as u64);
            let _ = tx.send(ServerMessage::Pong {
                client_time_ms,
                server_time_ms,
            });
        }
        ClientMessage::Register(req) => {
            match state.db.register_user(&req.username, &req.password).await {
                Ok(auth) => {
                    state
                        .set_identity(
                            conn_id,
                            SessionIdentity {
                                user_id: auth.profile.user_id,
                                username: auth.profile.username.clone(),
                            },
                        )
                        .await;
                    let _ = tx.send(ServerMessage::AuthOk(auth));
                    let _ = tx.send(ServerMessage::LobbyList(state.list_lobbies().await));
                }
                Err(e) => send_error(tx, "REGISTER_FAILED", e.to_string()),
            }
        }
        ClientMessage::Login(req) => {
            match state.db.login_user(&req.username, &req.password).await {
                Ok(auth) => {
                    state
                        .set_identity(
                            conn_id,
                            SessionIdentity {
                                user_id: auth.profile.user_id,
                                username: auth.profile.username.clone(),
                            },
                        )
                        .await;
                    let _ = tx.send(ServerMessage::AuthOk(auth));
                    let _ = tx.send(ServerMessage::LobbyList(state.list_lobbies().await));
                }
                Err(e) => send_error(tx, "LOGIN_FAILED", e.to_string()),
            }
        }
        ClientMessage::ResumeSession { session_token } => {
            match state.db.resolve_session(&session_token).await {
                Ok((profile, must_change_password)) => {
                    state
                        .set_identity(
                            conn_id,
                            SessionIdentity {
                                user_id: profile.user_id,
                                username: profile.username.clone(),
                            },
                        )
                        .await;
                    let _ = tx.send(ServerMessage::AuthOk(aoe_protocol::auth::AuthSuccess {
                        session_token,
                        profile,
                        must_change_password,
                    }));
                    let _ = tx.send(ServerMessage::LobbyList(state.list_lobbies().await));
                }
                Err(e) => send_error(tx, "SESSION_INVALID", e.to_string()),
            }
        }
        ClientMessage::GetProfile => {
            if let Some(id) = state.get_identity(conn_id).await {
                match state.db.get_player_stats(id.user_id).await {
                    Ok(profile) => {
                        let _ = tx.send(ServerMessage::Profile(profile));
                    }
                    Err(e) => send_error(tx, "PROFILE_ERROR", e.to_string()),
                }
            } else {
                send_error(tx, "UNAUTHORIZED", "login required");
            }
        }
        ClientMessage::GetLeaderboard { limit } => match state.db.get_leaderboard(limit).await {
            Ok(rows) => {
                let _ = tx.send(ServerMessage::Leaderboard(rows));
            }
            Err(e) => send_error(tx, "LEADERBOARD_ERROR", e.to_string()),
        },
        ClientMessage::ListLobbies => {
            let list = state.list_lobbies().await;
            let _ = tx.send(ServerMessage::LobbyList(list));
        }
        ClientMessage::CreateLobby { config } => {
            if let Err(e) = state.create_lobby(conn_id, config).await {
                send_error(tx, "CREATE_LOBBY_FAILED", e);
            }
        }
        ClientMessage::JoinLobby { lobby_id } => {
            if let Err(e) = state.join_lobby(conn_id, &lobby_id).await {
                send_error(tx, "JOIN_LOBBY_FAILED", e);
            }
        }
        ClientMessage::LeaveLobby => {
            state.leave_lobby(conn_id).await;
            let _ = tx.send(ServerMessage::LobbyLeft);
            let _ = tx.send(ServerMessage::LobbyList(state.list_lobbies().await));
        }
        ClientMessage::UpdateLobbySlot {
            color,
            team,
            civ,
            ready,
        } => {
            if let Err(e) = state
                .update_lobby_slot(conn_id, color, team, civ, ready)
                .await
            {
                send_error(tx, "UPDATE_SLOT_FAILED", e);
            }
        }
        ClientMessage::AddLobbyBot {
            difficulty,
            civ,
            team,
        } => {
            if let Err(e) = state.add_lobby_bot(conn_id, difficulty, civ, team).await {
                send_error(tx, "ADD_BOT_FAILED", e);
            }
        }
        ClientMessage::RemoveLobbyBot { slot_index } => {
            if let Err(e) = state.remove_lobby_bot(conn_id, slot_index).await {
                send_error(tx, "REMOVE_BOT_FAILED", e);
            }
        }
        ClientMessage::ChangePassword {
            current_password,
            new_password,
        } => {
            if let Some(id) = state.get_identity(conn_id).await {
                match state
                    .db
                    .change_password(id.user_id, &current_password, &new_password)
                    .await
                {
                    Ok(()) => {
                        let _ = tx.send(ServerMessage::PasswordChanged);
                    }
                    Err(e) => send_error(tx, "PASSWORD_CHANGE_FAILED", e.to_string()),
                }
            } else {
                send_error(tx, "UNAUTHORIZED", "Anmeldung erforderlich");
            }
        }
        ClientMessage::GetMatchHistory { limit } => {
            let uid_filter = state.get_identity(conn_id).await.map(|i| i.user_id);
            match state.db.get_match_history(uid_filter, limit).await {
                Ok(rows) => {
                    let _ = tx.send(ServerMessage::MatchHistory(rows));
                }
                Err(e) => send_error(tx, "HISTORY_ERROR", e.to_string()),
            }
        }
        ClientMessage::SyncOfflineStats(mig) => {
            if let Some(id) = state.get_identity(conn_id).await {
                match state.db.sync_offline_stats(id.user_id, &mig).await {
                    Ok(updated_profile) => {
                        let _ = tx.send(ServerMessage::OfflineStatsSynced(updated_profile));
                    }
                    Err(e) => send_error(tx, "MIGRATION_ERROR", e.to_string()),
                }
            }
        }
        ClientMessage::ReportPlaytime { delta_secs } => {
            if let Some(id) = state.get_identity(conn_id).await {
                let _ = state.db.add_playtime(id.user_id, delta_secs).await;
            }
        }
        ClientMessage::ReturnToLobby => {
            state.return_to_lobby(conn_id).await;
        }
        ClientMessage::StartMatch => {
            if let Err(e) = state.start_match(conn_id).await {
                send_error(tx, "START_MATCH_FAILED", e);
            }
        }
        ClientMessage::SubmitCommand {
            target_turn,
            command,
        } => {
            if let Err(e) = state.submit_command(conn_id, target_turn, command).await {
                send_error(tx, "COMMAND_REJECTED", e);
            }
        }
        ClientMessage::ReportDesync {
            turn,
            client_state_hash,
        } => {
            state.report_desync(conn_id, turn, client_state_hash).await;
        }
    }
}

fn send_error(tx: &mpsc::UnboundedSender<ServerMessage>, code: &str, message: impl Into<String>) {
    let _ = tx.send(ServerMessage::Error {
        code: code.to_string(),
        message: message.into(),
    });
}

//! Authoritative lockstep match runner with headless `aoe-sim` verification and replay recording.

use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;
use std::time::Duration;

use aoe_protocol::messages::ServerMessage;
use aoe_protocol::sim_types::{
    MatchInit, PlayerCommand, PlayerId, TurnBundle, TurnCommand, TurnNumber,
};
use aoe_sim::SimWorld;
use chrono::Utc;
use serde::{Deserialize, Serialize};
use tokio::sync::mpsc;

use crate::db::Database;

/// Recorded replay persisted to `AOE_REPLAY_DIR/<match_id>.replay.json`.
#[derive(Debug, Serialize, Deserialize)]
pub struct MatchReplay {
    pub init: MatchInit,
    pub turns: Vec<TurnBundle>,
}

/// Control messages sent from client WebSocket tasks into a running match task.
pub enum MatchInput {
    SubmitCommand {
        player_id: PlayerId,
        target_turn: TurnNumber,
        command: PlayerCommand,
    },
    PlayerDisconnected {
        player_id: PlayerId,
    },
    ReportDesync {
        player_id: PlayerId,
        turn: TurnNumber,
        client_hash: [u8; 32],
    },
}

/// Handle stored in `AppState` to route client match messages to the authoritative match task.
#[derive(Clone)]
pub struct MatchHandle {
    pub match_id: String,
    pub tx: mpsc::UnboundedSender<MatchInput>,
    pub user_to_player: BTreeMap<i64, PlayerId>,
}

/// Spawns an authoritative headless match loop on Tokio.
#[allow(clippy::too_many_arguments)]
#[must_use]
pub fn spawn_match(
    init: MatchInit,
    player_senders: BTreeMap<PlayerId, mpsc::UnboundedSender<ServerMessage>>,
    db: Database,
    replay_dir: PathBuf,
    turn_interval_ms: u64,
    on_finish: tokio::sync::oneshot::Sender<String>,
) -> MatchHandle {
    let (tx, mut rx) = mpsc::unbounded_channel::<MatchInput>();
    let user_to_player: BTreeMap<i64, PlayerId> = init
        .players
        .iter()
        .map(|p| (p.user_id, p.player_id))
        .collect();
    let match_id = init.match_id.clone();

    tokio::spawn(async move {
        let started_at = Utc::now().to_rfc3339();
        let mut world = SimWorld::new(&init);
        let mut pending_cmds: BTreeMap<TurnNumber, Vec<TurnCommand>> = BTreeMap::new();
        let mut recorded_turns: Vec<TurnBundle> = Vec::new();
        let mut hash_history: BTreeMap<TurnNumber, [u8; 32]> = BTreeMap::new();
        let mut connected_humans: BTreeSet<PlayerId> = init
            .players
            .iter()
            .filter(|p| !p.is_ai)
            .map(|p| p.player_id)
            .collect();

        // Broadcast MatchInit to all participants
        for sender in player_senders.values() {
            let _ = sender.send(ServerMessage::MatchStarted(init.clone()));
        }

        let mut ticker = tokio::time::interval(Duration::from_millis(turn_interval_ms));
        ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);

        let mut current_turn: TurnNumber = 0;

        loop {
            tokio::select! {
                _ = ticker.tick() => {
                    let cmds = pending_cmds.remove(&current_turn).unwrap_or_default();
                    world.apply_turn(&cmds);
                    let state_hash = world.state_hash();
                    hash_history.insert(current_turn, state_hash);

                    let bundle = TurnBundle {
                        turn: current_turn,
                        commands: cmds,
                        server_state_hash: state_hash,
                    };
                    recorded_turns.push(bundle.clone());

                    for sender in player_senders.values() {
                        let _ = sender.send(ServerMessage::Turn(bundle.clone()));
                    }

                    current_turn += 1;

                    // Prevent zombie matches if all human players have disconnected/left.
                    let all_channels_closed = player_senders.values().all(mpsc::UnboundedSender::is_closed);
                    if world.finished || connected_humans.is_empty() || all_channels_closed {
                        if world.finished {
                            let summary = world.match_summary();
                            if let Err(e) = db.save_match_summary(&started_at, &summary).await {
                                tracing::error!(match_id = %init.match_id, "failed to save match summary: {e}");
                            }
                            let _ = save_replay(&replay_dir, &init, recorded_turns).await;
                            for sender in player_senders.values() {
                                let _ = sender.send(ServerMessage::MatchEnded(summary.clone()));
                            }
                        } else {
                            tracing::info!(match_id = %init.match_id, "ending abandoned match (no connected human players left)");
                        }
                        break;
                    }
                }
                maybe_input = rx.recv() => {
                    match maybe_input {
                        Some(MatchInput::SubmitCommand { player_id, target_turn, command }) => {
                            // Snap past-due commands to the current turn so no command is silently lost
                            let scheduled_turn = target_turn.max(current_turn);
                            pending_cmds
                                .entry(scheduled_turn)
                                .or_default()
                                .push(TurnCommand { player_id, command });
                        }
                        Some(MatchInput::PlayerDisconnected { player_id }) => {
                            connected_humans.remove(&player_id);
                            pending_cmds
                                .entry(current_turn)
                                .or_default()
                                .push(TurnCommand {
                                    player_id,
                                    command: PlayerCommand::Resign,
                                });
                            if connected_humans.is_empty() {
                                tracing::info!(match_id = %init.match_id, "all human players left — cleaning up match");
                                break;
                            }
                        }
                        Some(MatchInput::ReportDesync { player_id, turn, client_hash }) => {
                            if let Some(&expected_hash) = hash_history.get(&turn)
                                && expected_hash != client_hash {
                                    tracing::warn!(
                                        match_id = %init.match_id,
                                        player_id,
                                        turn,
                                        "LOCKSTEP DESYNC REPORTED"
                                    );
                                    for sender in player_senders.values() {
                                        let _ = sender.send(ServerMessage::DesyncDetected {
                                            turn,
                                            expected_hash,
                                            reported_hash: client_hash,
                                        });
                                    }
                                }
                        }
                        None => break,
                    }
                }
            }
        }

        let _ = on_finish.send(init.match_id);
    });

    MatchHandle {
        match_id,
        tx,
        user_to_player,
    }
}

async fn save_replay(
    replay_dir: &PathBuf,
    init: &MatchInit,
    turns: Vec<TurnBundle>,
) -> std::io::Result<()> {
    tokio::fs::create_dir_all(replay_dir).await?;
    let replay = MatchReplay {
        init: init.clone(),
        turns,
    };
    let path = replay_dir.join(format!("{}.replay.json", init.match_id));
    let bytes = serde_json::to_vec_pretty(&replay).map_err(std::io::Error::other)?;
    tokio::fs::write(path, bytes).await
}

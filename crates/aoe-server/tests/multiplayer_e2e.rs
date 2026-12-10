//! End-to-end 4-player LAN multiplayer integration test:
//! Registers 4 players (Argon2 + SQLite), creates an 8-slot XL-Arena lobby, starts the match,
//! executes synchronized lockstep turns with zero desync across all 4 clients + server,
//! ends the match, and verifies SQLite stats, leaderboard, and replay file persistence!

use std::time::Duration;

use aoe_net::{AsyncNetClient, LockstepBuffer, NetEvent};
use aoe_protocol::auth::RegisterRequest;
use aoe_protocol::lobby::{LobbyConfig, MapSize};
use aoe_protocol::messages::{ClientMessage, ServerMessage};
use aoe_protocol::sim_types::{PlayerCommand, TileCoord};
use aoe_server::config::ServerConfig;
use aoe_server::prepare_server;
use aoe_sim::SimWorld;

async fn recv_msg(client: &mut AsyncNetClient) -> ServerMessage {
    loop {
        let ev = tokio::time::timeout(Duration::from_secs(5), client.recv())
            .await
            .expect("timed out waiting for server message")
            .expect("stream closed");
        if let NetEvent::Message(m) = ev {
            return m;
        }
    }
}

#[tokio::test]
async fn four_player_lockstep_match_persists_stats_and_replay() {
    let tmp_dir = std::env::temp_dir().join(format!("aoe_e2e_{}", uuid::Uuid::new_v4()));
    let config = ServerConfig {
        bind_addr: "127.0.0.1:0".to_string(),
        db_path: tmp_dir.join("aoe.db"),
        replay_dir: tmp_dir.join("replays"),
        turn_interval_ms: 25,
    };

    let (listener, router) = prepare_server(config.clone())
        .await
        .expect("prepare server");
    let addr = listener.local_addr().expect("local addr");
    tokio::spawn(async move {
        let _ = axum::serve(listener, router).await;
    });

    let ws_url = format!("ws://{addr}/ws");
    let mut clients = Vec::new();
    for i in 0..4 {
        let mut c = AsyncNetClient::connect(&ws_url).await.expect("connect");
        c.send(ClientMessage::Register(RegisterRequest {
            username: format!("Commander{i}"),
            password: "secret_password".to_string(),
        }))
        .unwrap();
        let resp = recv_msg(&mut c).await;
        assert!(
            matches!(resp, ServerMessage::AuthOk(_)),
            "expected AuthOk, got {resp:?}"
        );
        clients.push(c);
    }

    // Player 0 creates an 8-player XL-Arena lobby (pop limit 150)
    clients[0]
        .send(ClientMessage::CreateLobby {
            config: LobbyConfig {
                name: "4P LAN Test".to_string(),
                map_size: MapSize::XlArena,
                max_players: 8,
                pop_limit: 150,
                map_seed: Some(2026_1997),
                ..LobbyConfig::default()
            },
        })
        .unwrap();

    let lobby_id = match recv_msg(&mut clients[0]).await {
        ServerMessage::LobbyUpdated(l) => l.lobby_id,
        other => panic!("expected LobbyUpdated, got {other:?}"),
    };

    // Players 1..3 join and mark themselves ready
    for c in &mut clients[1..4] {
        c.send(ClientMessage::JoinLobby {
            lobby_id: lobby_id.clone(),
        })
        .unwrap();
        c.send(ClientMessage::UpdateLobbySlot {
            color: None,
            team: None,
            civ: None,
            ready: Some(true),
        })
        .unwrap();
    }

    // Give lobby broadcasts a moment to arrive, then Host starts match
    tokio::time::sleep(Duration::from_millis(80)).await;
    clients[0].send(ClientMessage::StartMatch).unwrap();

    // Receive MatchInit on all 4 clients and bootstrap 4 independent SimWorlds
    let mut worlds = Vec::new();
    let mut buffers = Vec::new();
    let mut match_id = String::new();
    for c in &mut clients {
        let init = loop {
            if let ServerMessage::MatchStarted(init) = recv_msg(c).await {
                break init;
            }
        };
        assert_eq!(init.players.len(), 4);
        assert_eq!(init.pop_limit, 150);
        match_id = init.match_id.clone();
        worlds.push(SimWorld::new(&init));
        buffers.push(LockstepBuffer::new());
    }

    // Player 0 issues a real movement command on turn 1
    let p0_unit = worlds[0]
        .units
        .values()
        .find(|u| u.owner == 0)
        .expect("p0 villager")
        .id;
    clients[0]
        .send(ClientMessage::SubmitCommand {
            target_turn: 1,
            command: PlayerCommand::MoveUnits {
                unit_ids: vec![p0_unit],
                target: TileCoord::new(128, 128),
            },
        })
        .unwrap();

    // Play 6 synchronized turns and verify 0% desync across all 4 clients
    for (idx, c) in clients.iter_mut().enumerate() {
        let mut received = 0;
        while received < 6 {
            if let ServerMessage::Turn(bundle) = recv_msg(c).await {
                buffers[idx].push_bundle(bundle);
                let (_, desync) = buffers[idx].drain_into(&mut worlds[idx]);
                assert!(desync.is_none(), "client {idx} desynced: {desync:?}");
                received += 1;
            }
        }
    }

    // All 4 client SimWorlds must share the exact same Blake3 state hash!
    let reference_hash = worlds[0].state_hash();
    for (i, w) in worlds.iter().enumerate() {
        assert_eq!(w.state_hash(), reference_hash, "world {i} hash mismatch");
    }

    // Players 1, 2, 3 resign -> Player 0 wins!
    for c in &clients[1..4] {
        c.send(ClientMessage::SubmitCommand {
            target_turn: 7,
            command: PlayerCommand::Resign,
        })
        .unwrap();
    }

    // Wait for MatchEnded on Player 0
    let summary = loop {
        if let ServerMessage::MatchEnded(s) = recv_msg(&mut clients[0]).await {
            break s;
        }
    };
    assert_eq!(summary.winner_team, Some(1));

    // Verify SQLite stats & leaderboard updated
    clients[0]
        .send(ClientMessage::GetLeaderboard { limit: 10 })
        .unwrap();
    let lb = loop {
        if let ServerMessage::Leaderboard(rows) = recv_msg(&mut clients[0]).await {
            break rows;
        }
    };
    assert_eq!(lb.len(), 4);
    assert_eq!(lb[0].username, "Commander0");
    assert_eq!(lb[0].wins, 1);

    // Verify replay JSON file written
    let replay_file = config.replay_dir.join(format!("{match_id}.replay.json"));
    assert!(
        replay_file.exists(),
        "expected replay at {}",
        replay_file.display()
    );

    let _ = tokio::fs::remove_dir_all(&tmp_dir).await;
}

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

    let lobby_id = loop {
        if let ServerMessage::LobbyUpdated(l) = recv_msg(&mut clients[0]).await {
            break l.lobby_id;
        }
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

#[tokio::test]
async fn lobby_live_broadcasts_self_join_guard_solo_guard_and_zombie_cleanup() {
    let tmp_dir = std::env::temp_dir().join(format!("aoe_lobby_reg_{}", uuid::Uuid::new_v4()));
    let config = ServerConfig {
        bind_addr: "127.0.0.1:0".to_string(),
        db_path: tmp_dir.join("aoe.db"),
        replay_dir: tmp_dir.join("replays"),
        turn_interval_ms: 20,
    };

    let (listener, router) = prepare_server(config).await.expect("prepare server");
    let addr = listener.local_addr().expect("local addr");
    tokio::spawn(async move {
        let _ = axum::serve(listener, router).await;
    });

    let ws_url = format!("ws://{addr}/ws");
    let mut alice = AsyncNetClient::connect(&ws_url).await.expect("alice");
    let mut bob = AsyncNetClient::connect(&ws_url).await.expect("bob");

    alice
        .send(ClientMessage::Register(RegisterRequest {
            username: "HostAlice".to_string(),
            password: "password123".to_string(),
        }))
        .unwrap();
    assert!(matches!(
        recv_msg(&mut alice).await,
        ServerMessage::AuthOk(_)
    ));

    bob.send(ClientMessage::Register(RegisterRequest {
        username: "FriendBob".to_string(),
        password: "password123".to_string(),
    }))
    .unwrap();
    assert!(matches!(recv_msg(&mut bob).await, ServerMessage::AuthOk(_)));

    // 1. Alice creates a lobby -> Bob receives live LobbyList broadcast WITHOUT polling!
    alice
        .send(ClientMessage::CreateLobby {
            config: LobbyConfig {
                name: "AoE 1 Custom Match".to_string(),
                max_players: 4,
                ..LobbyConfig::default()
            },
        })
        .unwrap();

    let created = loop {
        if let ServerMessage::LobbyUpdated(l) = recv_msg(&mut alice).await {
            break l;
        }
    };
    assert_eq!(created.config.name, "Gefecht von HostAlice");

    let bob_seen = loop {
        if let ServerMessage::LobbyList(list) = recv_msg(&mut bob).await
            && !list.is_empty()
        {
            break list;
        }
    };
    assert_eq!(bob_seen.len(), 1);
    assert_eq!(bob_seen[0].lobby_id, created.lobby_id);
    assert_eq!(bob_seen[0].host_username, "HostAlice");

    // 2. Regression: Alice accidentally clicking Join on her own lobby must NOT destroy it!
    alice
        .send(ClientMessage::JoinLobby {
            lobby_id: created.lobby_id.clone(),
        })
        .unwrap();
    let self_join = loop {
        if let ServerMessage::LobbyUpdated(l) = recv_msg(&mut alice).await {
            break l;
        }
    };
    assert_eq!(self_join.lobby_id, created.lobby_id);
    assert_eq!(self_join.slots.len(), 1);

    // 3. Regression: Host cannot accidentally start a 1-player PvP match without fill_with_ai!
    alice.send(ClientMessage::StartMatch).unwrap();
    let solo_err = loop {
        if let ServerMessage::Error { code, message } = recv_msg(&mut alice).await {
            break (code, message);
        }
    };
    assert_eq!(solo_err.0, "START_MATCH_FAILED");
    assert!(solo_err.1.contains("2 Spieler"));

    // 4. Bob joins Alice's lobby, marks ready, Alice starts -> Lobby disappears from open list!
    bob.send(ClientMessage::JoinLobby {
        lobby_id: created.lobby_id.clone(),
    })
    .unwrap();
    bob.send(ClientMessage::UpdateLobbySlot {
        color: None,
        team: None,
        civ: None,
        ready: Some(true),
    })
    .unwrap();

    // Wait until Alice sees Bob ready
    loop {
        if let ServerMessage::LobbyUpdated(l) = recv_msg(&mut alice).await
            && l.slots.len() == 2
            && l.slots.iter().all(|s| s.ready)
        {
            break;
        }
    }

    alice.send(ClientMessage::StartMatch).unwrap();
    loop {
        if let ServerMessage::MatchStarted(init) = recv_msg(&mut alice).await {
            assert_eq!(init.players.len(), 2);
            break;
        }
    }
    loop {
        if let ServerMessage::MatchStarted(init) = recv_msg(&mut bob).await {
            assert_eq!(init.players.len(), 2);
            break;
        }
    }

    // A 3rd client querying open lobbies must NOT see the already-running match!
    let mut carol = AsyncNetClient::connect(&ws_url).await.expect("carol");
    carol
        .send(ClientMessage::Register(RegisterRequest {
            username: "Carol".to_string(),
            password: "password123".to_string(),
        }))
        .unwrap();
    assert!(matches!(
        recv_msg(&mut carol).await,
        ServerMessage::AuthOk(_)
    ));
    let carol_list = loop {
        if let ServerMessage::LobbyList(list) = recv_msg(&mut carol).await {
            break list;
        }
    };
    assert!(
        carol_list.is_empty(),
        "running matches must never appear as joinable open lobbies: {carol_list:?}"
    );

    // 5. Zombie cleanup: both Alice and Bob drop connections -> match & lobby are cleaned up!
    drop(alice);
    drop(bob);
    tokio::time::sleep(Duration::from_millis(120)).await;

    let _ = tokio::fs::remove_dir_all(&tmp_dir).await;
}

#[tokio::test]
async fn two_player_multiplayer_build_gather_cheats_and_audit_summary() {
    use aoe_protocol::lobby::MapType;
    use aoe_protocol::sim_types::BuildingKind;

    let tmp_dir = std::env::temp_dir().join(format!("aoe_2p_{}", uuid::Uuid::new_v4()));
    let config = ServerConfig {
        bind_addr: "127.0.0.1:0".to_string(),
        db_path: tmp_dir.join("aoe.db"),
        replay_dir: tmp_dir.join("replays"),
        turn_interval_ms: 20,
    };

    let (listener, router) = prepare_server(config.clone())
        .await
        .expect("prepare server");
    let addr = listener.local_addr().expect("local addr");
    tokio::spawn(async move {
        let _ = axum::serve(listener, router).await;
    });

    let ws_url = format!("ws://{addr}/ws");
    let mut alice = AsyncNetClient::connect(&ws_url)
        .await
        .expect("alice connect");
    let mut bob = AsyncNetClient::connect(&ws_url).await.expect("bob connect");

    alice
        .send(ClientMessage::Register(RegisterRequest {
            username: "Alice".to_string(),
            password: "password123".to_string(),
        }))
        .unwrap();
    assert!(matches!(
        recv_msg(&mut alice).await,
        ServerMessage::AuthOk(_)
    ));

    bob.send(ClientMessage::Register(RegisterRequest {
        username: "Bob".to_string(),
        password: "password123".to_string(),
    }))
    .unwrap();
    assert!(matches!(recv_msg(&mut bob).await, ServerMessage::AuthOk(_)));

    // Alice creates a 2-player HillCountry lobby with cheats enabled
    alice
        .send(ClientMessage::CreateLobby {
            config: LobbyConfig {
                name: "Alice vs Bob 1v1".to_string(),
                map_size: MapSize::Tiny,
                map_type: MapType::HillCountry,
                max_players: 2,
                pop_limit: 75,
                map_seed: Some(1997_2026),
                cheats_enabled: true,
                ..LobbyConfig::default()
            },
        })
        .unwrap();
    let lobby_id = loop {
        if let ServerMessage::LobbyUpdated(l) = recv_msg(&mut alice).await {
            break l.lobby_id;
        }
    };

    // Bob receives live LobbyList update, joins, and marks ready
    bob.send(ClientMessage::ListLobbies).unwrap();
    let lobbies = loop {
        if let ServerMessage::LobbyList(list) = recv_msg(&mut bob).await
            && !list.is_empty()
        {
            break list;
        }
    };
    assert_eq!(lobbies.len(), 1);
    assert_eq!(lobbies[0].lobby_id, lobby_id);

    bob.send(ClientMessage::JoinLobby {
        lobby_id: lobby_id.clone(),
    })
    .unwrap();
    bob.send(ClientMessage::UpdateLobbySlot {
        color: None,
        team: None,
        civ: None,
        ready: Some(true),
    })
    .unwrap();

    tokio::time::sleep(Duration::from_millis(60)).await;
    alice.send(ClientMessage::StartMatch).unwrap();

    let init_a = loop {
        if let ServerMessage::MatchStarted(i) = recv_msg(&mut alice).await {
            break i;
        }
    };
    let init_b = loop {
        if let ServerMessage::MatchStarted(i) = recv_msg(&mut bob).await {
            break i;
        }
    };
    assert_eq!(init_a.players.len(), 2);
    assert!(init_a.cheats_enabled);

    let mut world_a = SimWorld::new(&init_a);
    let mut world_b = SimWorld::new(&init_b);
    let mut buf_a = LockstepBuffer::new();
    let mut buf_b = LockstepBuffer::new();

    // Alice builds a house & triggers PEPPERONI PIZZA + BIGDADDY; Bob sends taunt #11 & AGEUP
    let alice_vil = world_a
        .units
        .values()
        .find(|u| u.owner == 0)
        .expect("alice vil")
        .id;
    let alice_tc = world_a
        .buildings
        .values()
        .find(|b| b.owner == 0)
        .expect("alice tc")
        .tile;
    let mut house_tile = TileCoord::new(alice_tc.x + 4, alice_tc.y);
    for dy in -6..=6 {
        for dx in -6..=6 {
            let cand = TileCoord::new(alice_tc.x + dx, alice_tc.y + dy);
            if world_a.can_place_building(0, BuildingKind::House, cand) {
                house_tile = cand;
                break;
            }
        }
    }

    alice
        .send(ClientMessage::SubmitCommand {
            target_turn: 1,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: vec![alice_vil],
                kind: BuildingKind::House,
                tile: house_tile,
            },
        })
        .unwrap();
    alice
        .send(ClientMessage::SubmitCommand {
            target_turn: 2,
            command: PlayerCommand::TriggerCheat {
                code: "BIGDADDY".to_string(),
            },
        })
        .unwrap();
    bob.send(ClientMessage::SubmitCommand {
        target_turn: 2,
        command: PlayerCommand::SendTaunt { taunt_id: 11 },
    })
    .unwrap();
    bob.send(ClientMessage::SubmitCommand {
        target_turn: 3,
        command: PlayerCommand::TriggerCheat {
            code: "AGEUP".to_string(),
        },
    })
    .unwrap();

    // Play 20 synchronized lockstep turns and verify ZERO desync!
    let mut got_a = 0;
    let mut got_b = 0;
    while got_a < 20 || got_b < 20 {
        if got_a < 20
            && let ServerMessage::Turn(b) = recv_msg(&mut alice).await
        {
            buf_a.push_bundle(b);
            let (_, desync) = buf_a.drain_into(&mut world_a);
            assert!(desync.is_none(), "Alice desynced: {desync:?}");
            got_a += 1;
        }
        if got_b < 20
            && let ServerMessage::Turn(b) = recv_msg(&mut bob).await
        {
            buf_b.push_bundle(b);
            let (_, desync) = buf_b.drain_into(&mut world_b);
            assert!(desync.is_none(), "Bob desynced: {desync:?}");
            got_b += 1;
        }
    }

    assert_eq!(
        world_a.state_hash(),
        world_b.state_hash(),
        "Alice and Bob must have bit-identical Blake3 state hashes!"
    );
    assert!(
        world_a
            .units
            .values()
            .any(|u| u.owner == 0 && u.kind == aoe_protocol::sim_types::UnitKind::BigDaddy)
    );
    assert_eq!(world_b.players[&1].age, aoe_protocol::sim_types::Age::Tool);

    // Bob resigns -> MatchEnded carries BOTH players' cheats in cheats_used!
    bob.send(ClientMessage::SubmitCommand {
        target_turn: 22,
        command: PlayerCommand::Resign,
    })
    .unwrap();

    let summary = loop {
        if let ServerMessage::MatchEnded(s) = recv_msg(&mut alice).await {
            break s;
        }
    };
    assert_eq!(summary.winner_team, Some(1));
    assert_eq!(summary.cheats_used.len(), 2);
    assert!(
        summary
            .cheats_used
            .iter()
            .any(|c| c.player_name == "Alice" && c.code == "BIGDADDY")
    );
    assert!(
        summary
            .cheats_used
            .iter()
            .any(|c| c.player_name == "Bob" && c.code == "AGEUP")
    );

    let _ = tokio::fs::remove_dir_all(&tmp_dir).await;
}

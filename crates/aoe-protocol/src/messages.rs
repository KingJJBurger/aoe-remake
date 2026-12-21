use serde::{Deserialize, Serialize};

use crate::auth::{
    AuthSuccess, LeaderboardEntry, LoginRequest, MatchHistoryEntry, OfflineStatsMigration,
    PlayerStats, RegisterRequest,
};
use crate::lobby::{
    AiDifficulty, CivilizationId, LobbyConfig, LobbyState, LobbySummary, PlayerColor,
};
use crate::sim_types::{MatchInit, MatchSummary, PlayerCommand, TurnBundle, TurnNumber};

/// Messages sent from a client to `aoe-server`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum ClientMessage {
    Ping {
        client_time_ms: u64,
    },
    Register(RegisterRequest),
    Login(LoginRequest),
    ResumeSession {
        session_token: String,
    },
    GetProfile,
    GetLeaderboard {
        limit: u32,
    },
    ListLobbies,
    CreateLobby {
        config: LobbyConfig,
    },
    JoinLobby {
        lobby_id: String,
    },
    LeaveLobby,
    UpdateLobbySlot {
        color: Option<PlayerColor>,
        team: Option<u8>,
        civ: Option<CivilizationId>,
        ready: Option<bool>,
    },
    AddLobbyBot {
        difficulty: AiDifficulty,
        civ: Option<CivilizationId>,
        team: Option<u8>,
    },
    RemoveLobbyBot {
        slot_index: u8,
    },
    ChangePassword {
        current_password: String,
        new_password: String,
    },
    GetMatchHistory {
        limit: u32,
    },
    SyncOfflineStats(OfflineStatsMigration),
    ReportPlaytime {
        delta_secs: u64,
    },
    ReturnToLobby,
    StartMatch,
    SubmitCommand {
        target_turn: TurnNumber,
        command: PlayerCommand,
    },
    ReportDesync {
        turn: TurnNumber,
        client_state_hash: [u8; 32],
    },
}

/// Messages sent from `aoe-server` to a client.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum ServerMessage {
    Pong {
        client_time_ms: u64,
        server_time_ms: u64,
    },
    Error {
        code: String,
        message: String,
    },
    AuthOk(AuthSuccess),
    Profile(PlayerStats),
    Leaderboard(Vec<LeaderboardEntry>),
    LobbyList(Vec<LobbySummary>),
    LobbyUpdated(LobbyState),
    LobbyLeft,
    MatchStarted(MatchInit),
    Turn(TurnBundle),
    DesyncDetected {
        turn: TurnNumber,
        expected_hash: [u8; 32],
        reported_hash: [u8; 32],
    },
    MatchEnded(MatchSummary),
    PasswordChanged,
    MatchHistory(Vec<MatchHistoryEntry>),
    OfflineStatsSynced(PlayerStats),
    Kicked {
        reason: String,
    },
    ServerNotice {
        message: String,
    },
}

use serde::{Deserialize, Serialize};

/// Registration request for lightweight username/password accounts.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RegisterRequest {
    pub username: String,
    pub password: String,
}

/// Login request for existing players.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LoginRequest {
    pub username: String,
    pub password: String,
}

/// Persistent player profile and aggregate statistics stored in SQLite.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayerStats {
    pub user_id: i64,
    pub username: String,
    pub matches_played: u32,
    pub wins: u32,
    pub losses: u32,
    pub total_playtime_secs: u64,
    pub total_resources_gathered: u64,
    pub total_units_killed: u64,
    pub total_units_lost: u64,
    pub total_score: u64,
}

/// Returned on successful login or registration.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AuthSuccess {
    pub session_token: String,
    pub profile: PlayerStats,
}

/// Leaderboard row for the lobby stats panel.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LeaderboardEntry {
    pub rank: u32,
    pub username: String,
    pub wins: u32,
    pub losses: u32,
    pub total_score: u64,
    pub total_units_killed: u64,
}

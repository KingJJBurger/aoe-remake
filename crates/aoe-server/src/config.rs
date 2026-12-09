//! Environment-driven configuration for `aoe-server` (Docker & Portainer ready).

use std::env;
use std::path::PathBuf;

/// Runtime configuration loaded from `AOE_*` environment variables.
#[derive(Debug, Clone)]
pub struct ServerConfig {
    pub bind_addr: String,
    pub db_path: PathBuf,
    pub replay_dir: PathBuf,
    /// Authoritative lockstep turn interval in milliseconds (default 100ms = 10 turns/sec).
    pub turn_interval_ms: u64,
}

impl Default for ServerConfig {
    fn default() -> Self {
        Self {
            bind_addr: "0.0.0.0:7777".to_string(),
            db_path: PathBuf::from("./data/aoe.db"),
            replay_dir: PathBuf::from("./data/replays"),
            turn_interval_ms: 100,
        }
    }
}

impl ServerConfig {
    #[must_use]
    pub fn from_env() -> Self {
        let defaults = Self::default();
        let bind_addr = env::var("AOE_BIND_ADDR").unwrap_or(defaults.bind_addr);
        let db_path = env::var("AOE_DB_PATH")
            .map(PathBuf::from)
            .unwrap_or(defaults.db_path);
        let replay_dir = env::var("AOE_REPLAY_DIR")
            .map(PathBuf::from)
            .unwrap_or(defaults.replay_dir);
        let turn_interval_ms = env::var("AOE_TURN_INTERVAL_MS")
            .ok()
            .and_then(|v| v.parse::<u64>().ok())
            .filter(|&ms| (20..=1000).contains(&ms))
            .unwrap_or(defaults.turn_interval_ms);

        Self {
            bind_addr,
            db_path,
            replay_dir,
            turn_interval_ms,
        }
    }
}

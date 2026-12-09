//! Standalone dedicated multiplayer server for the Age of Empires 1 remake.

pub mod config;
pub mod db;
pub mod http;
pub mod match_runner;
pub mod state;
pub mod ws;

use anyhow::Result;
use tokio::net::TcpListener;

use crate::config::ServerConfig;
use crate::db::Database;
use crate::http::build_router;
use crate::state::AppState;

/// Binds a listener and returns `(bound_addr, router)` so both `main` and integration tests
/// can run identical server code.
pub async fn prepare_server(config: ServerConfig) -> Result<(TcpListener, axum::Router)> {
    tokio::fs::create_dir_all(&config.replay_dir).await?;
    let db = Database::connect(&config.db_path).await?;
    let state = AppState::new(config.clone(), db);
    let router = build_router(state);
    let listener = TcpListener::bind(&config.bind_addr).await?;
    Ok((listener, router))
}

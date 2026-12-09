//! Axum HTTP + WebSocket router for `aoe-server`.

use axum::extract::{Query, State, WebSocketUpgrade};
use axum::http::StatusCode;
use axum::response::IntoResponse;
use axum::routing::get;
use axum::{Json, Router};
use serde::{Deserialize, Serialize};
use tower_http::cors::CorsLayer;
use tower_http::trace::TraceLayer;

use crate::state::AppState;
use crate::ws::handle_socket;

#[derive(Serialize)]
struct HealthResponse {
    status: &'static str,
    service: &'static str,
    version: &'static str,
    protocol_version: u32,
}

#[derive(Deserialize)]
struct LeaderboardQuery {
    limit: Option<u32>,
}

/// Builds the full HTTP + WebSocket Axum router.
pub fn build_router(state: AppState) -> Router {
    Router::new()
        .route("/health", get(health_handler))
        .route("/api/v1/status", get(status_handler))
        .route("/api/v1/leaderboard", get(leaderboard_handler))
        .route("/api/v1/lobbies", get(lobbies_handler))
        .route("/ws", get(ws_upgrade_handler))
        .layer(CorsLayer::permissive())
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

async fn health_handler() -> Json<HealthResponse> {
    Json(HealthResponse {
        status: "ok",
        service: "aoe-server",
        version: env!("CARGO_PKG_VERSION"),
        protocol_version: aoe_protocol::PROTOCOL_VERSION,
    })
}

async fn status_handler(State(state): State<AppState>) -> impl IntoResponse {
    let snapshot = state.status_snapshot().await;
    let code = if snapshot.db_ready {
        StatusCode::OK
    } else {
        StatusCode::SERVICE_UNAVAILABLE
    };
    (code, Json(snapshot))
}

async fn leaderboard_handler(
    State(state): State<AppState>,
    Query(q): Query<LeaderboardQuery>,
) -> impl IntoResponse {
    match state.db.get_leaderboard(q.limit.unwrap_or(20)).await {
        Ok(entries) => (StatusCode::OK, Json(entries)).into_response(),
        Err(e) => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(serde_json::json!({ "error": e.to_string() })),
        )
            .into_response(),
    }
}

async fn lobbies_handler(State(state): State<AppState>) -> impl IntoResponse {
    Json(state.list_lobbies().await)
}

async fn ws_upgrade_handler(
    ws: WebSocketUpgrade,
    State(state): State<AppState>,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_socket(socket, state))
}

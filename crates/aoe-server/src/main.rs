use anyhow::Result;
use aoe_server::config::ServerConfig;
use aoe_server::prepare_server;
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(
            EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| EnvFilter::new("aoe_server=info,tower_http=info")),
        )
        .init();

    let config = ServerConfig::from_env();
    tracing::info!(
        bind_addr = %config.bind_addr,
        db_path = %config.db_path.display(),
        replay_dir = %config.replay_dir.display(),
        turn_interval_ms = config.turn_interval_ms,
        "starting aoe-server"
    );

    let (listener, router) = prepare_server(config).await?;
    let local_addr = listener.local_addr()?;
    tracing::info!("aoe-server listening on http://{local_addr} (ws://{local_addr}/ws)");

    axum::serve(listener, router).await?;
    Ok(())
}

//! Reusable WebSocket transport client for `aoe-server` (supports LAN `ws://` and future TLS `wss://`).

use aoe_protocol::messages::{ClientMessage, ServerMessage};
use aoe_protocol::{decode_binary, encode_binary};
use futures_util::{SinkExt, StreamExt};
use thiserror::Error;
use tokio::sync::mpsc;
use tokio_tungstenite::connect_async;
use tokio_tungstenite::tungstenite::Message;

/// Errors returned by the client networking layer.
#[derive(Debug, Error)]
pub enum NetError {
    #[error("invalid server url: {0}")]
    InvalidUrl(#[from] url::ParseError),
    #[error("websocket connection failed: {0}")]
    WebSocket(#[from] tokio_tungstenite::tungstenite::Error),
    #[error("protocol serialization error: {0}")]
    Protocol(#[from] aoe_protocol::ProtocolError),
    #[error("network channel closed")]
    ChannelClosed,
}

/// Events emitted from the background network task to the frontend.
#[derive(Debug, Clone)]
pub enum NetEvent {
    Connected,
    Message(ServerMessage),
    Disconnected(String),
}

/// Async WebSocket handle used by tests, headless bots, and `ThreadedNetClient`.
pub struct AsyncNetClient {
    tx: mpsc::UnboundedSender<ClientMessage>,
    rx: mpsc::UnboundedReceiver<NetEvent>,
}

impl AsyncNetClient {
    /// Connects to an `aoe-server` WebSocket endpoint (e.g. `ws://127.0.0.1:7777/ws`).
    pub async fn connect(ws_url: &str) -> Result<Self, NetError> {
        let _parsed = url::Url::parse(ws_url)?;
        let (ws_stream, _) = connect_async(ws_url).await?;
        let (mut ws_sink, mut ws_read) = ws_stream.split();

        let (out_tx, mut out_rx) = mpsc::unbounded_channel::<ClientMessage>();
        let (in_tx, in_rx) = mpsc::unbounded_channel::<NetEvent>();

        let _ = in_tx.send(NetEvent::Connected);

        // Writer task
        tokio::spawn(async move {
            while let Some(msg) = out_rx.recv().await {
                match encode_binary(&msg) {
                    Ok(bytes) => {
                        if ws_sink.send(Message::Binary(bytes.into())).await.is_err() {
                            break;
                        }
                    }
                    Err(e) => {
                        tracing::error!("failed to encode client message: {e}");
                    }
                }
            }
            let _ = ws_sink.close().await;
        });

        // Reader task
        tokio::spawn(async move {
            while let Some(frame) = ws_read.next().await {
                match frame {
                    Ok(Message::Binary(data)) => match decode_binary::<ServerMessage>(&data) {
                        Ok(server_msg) => {
                            if in_tx.send(NetEvent::Message(server_msg)).is_err() {
                                break;
                            }
                        }
                        Err(e) => {
                            tracing::warn!("ignoring malformed server binary frame: {e}");
                        }
                    },
                    Ok(Message::Text(text)) => {
                        match aoe_protocol::decode_json::<ServerMessage>(&text) {
                            Ok(server_msg) => {
                                if in_tx.send(NetEvent::Message(server_msg)).is_err() {
                                    break;
                                }
                            }
                            Err(e) => {
                                tracing::warn!("ignoring malformed server text frame: {e}");
                            }
                        }
                    }
                    Ok(Message::Close(frame)) => {
                        let reason = frame
                            .map(|f| f.reason.to_string())
                            .unwrap_or_else(|| "server closed connection".to_string());
                        let _ = in_tx.send(NetEvent::Disconnected(reason));
                        return;
                    }
                    Ok(_) => {}
                    Err(e) => {
                        let _ = in_tx.send(NetEvent::Disconnected(e.to_string()));
                        return;
                    }
                }
            }
            let _ = in_tx.send(NetEvent::Disconnected("connection ended".to_string()));
        });

        Ok(Self {
            tx: out_tx,
            rx: in_rx,
        })
    }

    pub fn send(&self, msg: ClientMessage) -> Result<(), NetError> {
        self.tx.send(msg).map_err(|_| NetError::ChannelClosed)
    }

    pub async fn recv(&mut self) -> Option<NetEvent> {
        self.rx.recv().await
    }

    pub fn try_recv(&mut self) -> Option<NetEvent> {
        self.rx.try_recv().ok()
    }
}

/// Non-blocking polling client owning a lightweight background Tokio runtime.
/// Ideal for synchronous game loops such as Godot 4 (`aoe-godot`) or SDL3/macroquad.
pub struct ThreadedNetClient {
    runtime: tokio::runtime::Runtime,
    tx: mpsc::UnboundedSender<ClientMessage>,
    rx: mpsc::UnboundedReceiver<NetEvent>,
}

impl ThreadedNetClient {
    /// Starts a background connection to `ws_url` without blocking the caller's render loop.
    pub fn connect_nonblocking(ws_url: String) -> Result<Self, NetError> {
        let _parsed = url::Url::parse(&ws_url)?;
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .map_err(|_| NetError::ChannelClosed)?;

        let (out_tx, mut out_rx) = mpsc::unbounded_channel::<ClientMessage>();
        let (in_tx, in_rx) = mpsc::unbounded_channel::<NetEvent>();

        runtime.spawn(async move {
            match AsyncNetClient::connect(&ws_url).await {
                Ok(mut client) => {
                    loop {
                        tokio::select! {
                            Some(cmd) = out_rx.recv() => {
                                if client.send(cmd).is_err() {
                                    break;
                                }
                            }
                            ev = client.recv() => {
                                match ev {
                                    Some(event) => {
                                        let done = matches!(event, NetEvent::Disconnected(_));
                                        let _ = in_tx.send(event);
                                        if done {
                                            break;
                                        }
                                    }
                                    None => {
                                        let _ = in_tx.send(NetEvent::Disconnected("EOF".to_string()));
                                        break;
                                    }
                                }
                            }
                        }
                    }
                }
                Err(e) => {
                    let _ = in_tx.send(NetEvent::Disconnected(e.to_string()));
                }
            }
        });

        Ok(Self {
            runtime,
            tx: out_tx,
            rx: in_rx,
        })
    }

    pub fn send(&self, msg: ClientMessage) -> Result<(), NetError> {
        self.tx.send(msg).map_err(|_| NetError::ChannelClosed)
    }

    pub fn poll(&mut self) -> Vec<NetEvent> {
        let mut events = Vec::new();
        while let Ok(ev) = self.rx.try_recv() {
            events.push(ev);
        }
        events
    }

    /// Explicitly shuts down the internal networking runtime.
    pub fn shutdown(self) {
        self.runtime.shutdown_background();
    }
}

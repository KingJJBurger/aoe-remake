# AoE 1 Cross-Platform Multiplayer Remake

A high-performance, strictly deterministic, cross-platform remake in the spirit of **Age of Empires 1 (1997 / Rise of Rome)** built with a decoupled **Rust core** and an interchangeable **Godot 4 (Compatibility / OpenGL 3)** pixel-art frontend.

## Architecture Overview

```text
aoe-remake/
├── Cargo.toml                  # Rust Workspace Root
├── Dockerfile                  # Multi-stage Linux container for aoe-server
├── docker-compose.yml          # Portainer-ready deployment with persistent SQLite & replay volumes
├── crates/
│   ├── aoe-sim/                # 100% deterministic RTS simulation (fixed-point, no floats, no I/O)
│   ├── aoe-protocol/           # Shared wire types (Auth, Stats, Lobby, Lockstep Commands, TurnBundles)
│   ├── aoe-assets/             # AssetProvider & ThemePack abstraction (DummyPixelProvider + future genie-rs)
│   ├── aoe-net/                # Reusable client networking stack (WebSockets, Auth, Lobby, Lockstep buffer)
│   ├── aoe-server/             # Standalone Dedicated Server (Axum WS/HTTP, Argon2, SQLite, Lockstep referee)
│   └── aoe-godot/              # Thin godot-rust (gdext) GDExtension bridge for Godot 4
└── godot-client/               # Godot 4 project (OpenGL 3 Compatibility renderer, zoom, input, ThemeLoader)
```

## Quick Start

### Run tests
```bash
cargo test --workspace
```

### Run Dedicated Server locally
```bash
AOE_BIND_ADDR=0.0.0.0:7777 AOE_DB_PATH=./data/aoe.db AOE_REPLAY_DIR=./data/replays cargo run -p aoe-server
```

### Deploy via Docker / Portainer
```bash
docker compose up -d
```

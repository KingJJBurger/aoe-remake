# Architecture Overview

## Strict Decoupling (Rust Core + Swappable Frontend)

```mermaid
flowchart LR
    subgraph Frontend["Godot 4.4 Client (Swappable)"]
        UI["Main UI / Lobby / HUD"]
        CAM["CameraController (Stepless Zoom)"]
        ISO["IsoRenderer (OpenGL 3 / Nearest-Neighbor)"]
        THM["ThemeLoader (PixelClassic | Enhanced M6)"]
    end

    subgraph Bridge["aoe-godot (Thin GDExtension)"]
        BR["AoeGameBridge"]
    end

    subgraph RustCore["100% Platform-Independent Rust Core"]
        SIM["aoe-sim (Fixed-Point, BTreeMap, ChaCha8Rng, Blake3)"]
        NET["aoe-net (WebSocket + LockstepBuffer)"]
        AST["aoe-assets (AssetProvider / DummyPixel / M4 genie-rs)"]
        PRO["aoe-protocol (postcard + JSON wire types)"]
    end

    subgraph Server["aoe-server (Docker / Portainer)"]
        AX["Axum HTTP + WS (/ws, /health, /api/v1/*)"]
        DB["SQLite (Argon2 Auth, Matches, Leaderboard)"]
        REF["Authoritative Lockstep Referee (Headless aoe-sim)"]
        REP["Replay Recorder (/data/replays)"]
    end

    UI --> BR
    ISO --> BR
    THM --> BR
    BR --> SIM
    BR --> NET
    BR --> AST
    NET <-->|WebSocket Binary/JSON| AX
    AX --> DB
    AX --> REF
    REF --> SIM
    REF --> REP
    SIM --- PRO
    NET --- PRO
    AX --- PRO
```

## Module Responsibilities

| Crate / Folder | Responsibility | Hard Guardrails |
|---|---|---|
| `crates/aoe-protocol` | Shared wire messages (`Auth`, `Lobby`, `MatchInit`, `TurnBundle`, `MatchSummary`) | Zero UI/IO deps; binary (`postcard`) & JSON roundtrip |
| `crates/aoe-sim` | Deterministic RTS simulation (map gen, A*, economy, training, combat, victory) | Zero `f32`/`f64`, zero `HashMap`/`HashSet`, Blake3 `state_hash()` |
| `crates/aoe-assets` | `AssetProvider` & `ThemeId` abstraction, `DummyPixelProvider`, `GenieAssetProviderStub` | No copyrighted CD files; M4 `genie-rs` & M6 Enhanced drop-in ready |
| `crates/aoe-net` | Reusable client WebSocket stack (`AsyncNetClient`, `ThreadedNetClient`, `LockstepBuffer`) | Zero Godot dependency; reusable by SDL3/macroquad/CLI bots |
| `crates/aoe-server` | Dedicated server (Axum, Argon2id, SQLite, 8P Lobby, Lockstep Referee, Replays) | Multi-stage Docker image, non-root runtime, `/data` persistence |
| `crates/aoe-godot` | Thin `godot-rust` (`gdext`) GDExtension `cdylib` | Only crate permitting macro `unsafe_code`; zero game logic |
| `godot-client/` | Godot 4.4 Compatibility Renderer (OpenGL 3 / GLES3) pixel client | Nearest-Neighbor scaling, frustum culling, zero game logic |

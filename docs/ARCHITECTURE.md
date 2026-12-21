# Architecture Overview

> **Verwandte Dokumente:** [README.md](../README.md) · [ORIGINAL_VS_REMAKE.md](ORIGINAL_VS_REMAKE.md) · [ORIGINAL_AOE_ANALYSIS.md](ORIGINAL_AOE_ANALYSIS.md) · [ROADMAP.md](ROADMAP.md) · [CHEATS.md](CHEATS.md)

## Strict Decoupling (Rust Core + Swappable Frontend)

```mermaid
flowchart LR
    subgraph Frontend["Godot 4.4 Client (Swappable)"]
        UI["Main UI / Setup / Tech Tree / Replay Player"]
        CAM["CameraController (Stepless Zoom)"]
        ISO["IsoRenderer (OpenGL 3 / 3D Hills / PAL Shader)"]
        MIN["Minimap (Isometric Diamond / Pings / Flares)"]
        AUD["AudioManager (161 SFX / 21 Ambient / CD Playlist)"]
        THM["ThemeLoader (Original 1997 | 0 A.D. | HQ | Pixel)"]
    end

    subgraph Bridge["aoe-godot (Thin GDExtension)"]
        BR["AoeGameBridge (Sim, Net & Lockstep Replay Recorder/Player)"]
    end

    subgraph RustCore["100% Platform-Independent Rust Core"]
        SIM["aoe-sim (Fixed-Point, BTreeMap, ChaCha8Rng, Blake3)"]
        NET["aoe-net (WebSocket + LockstepBuffer)"]
        AST["aoe-assets (AssetProvider / DummyPixel / Theme Abstraction)"]
        PRO["aoe-protocol (postcard + JSON wire types)"]
    end

    subgraph Server["aoe-server (Docker / Portainer)"]
        AX["Axum HTTP + WS (/ws, /health, /admin, /api/v1/*)"]
        DB["SQLite (Argon2id Auth, Matches, Leaderboard)"]
        REF["Authoritative Lockstep Referee (Headless aoe-sim)"]
        REP["Replay Recorder (/data/replays)"]
    end

    UI --> BR
    ISO --> BR
    MIN --> BR
    THM --> BR
    UI --> AUD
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
| `crates/aoe-protocol` | Shared wire messages (`Auth`, `Lobby`, `MatchInit`, `PlayerCommand`, `TurnBundle`, `MatchSummary`) | Zero UI/IO deps; binary (`postcard`) & JSON roundtrip |
| `crates/aoe-sim` | Deterministic 20 Hz RTS simulation (map gen, cliffs, hills, A*, economy, 34 units, 60 techs, 16 civs, 5 AI personalities, victory, flares) | Zero `f32`/`f64`, zero `HashMap`/`HashSet`, Blake3 `state_hash()` |
| `crates/aoe-assets` | `AssetProvider` & `ThemeId` abstraction, `DummyPixelProvider`, BYOA boundary | Zero copyrighted CD files committed to repository |
| `crates/aoe-net` | Reusable client WebSocket stack (`AsyncNetClient`, `ThreadedNetClient`, `LockstepBuffer`) | Zero Godot dependency; reusable by headless CLI bots & tests |
| `crates/aoe-server` | Dedicated server (Axum, Argon2id, SQLite, 8P Lobby, Bots, Lockstep Referee, Replays, `/admin` panel) | Multi-stage Docker image (`amd64`/`arm64`), non-root runtime, `/data` persistence |
| `crates/aoe-godot` | Thin `godot-rust` (`gdext`) GDExtension `cdylib` + local Lockstep Replay recorder/player | Only crate permitting macro `unsafe_code`; zero game logic |
| `godot-client/` | Godot 4.4 Compatibility Renderer (OpenGL 3 / GLES3), 4 live themes, 1997 Sandstone & Dark HUDs, Touch/Desktop UI | Nearest-Neighbor pixel crispness, frustum culling, viewport-scoped SFX |
| `tools/` | Local BYOA asset extractor (`extract_original_aoe.py`) & packaging/installer helpers | Strictly user-local CD extraction; outputs gitignored |

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-09

### Added
- **Repository & Engineering Standards**: Cargo workspace (`edition = "2024"`, `unsafe_code = "forbid"` on core crates), `.editorconfig`, `rustfmt.toml`, `CONTRIBUTING.md`, `docs/ARCHITECTURE.md`, and BYOA `.gitignore` guardrails preventing copyrighted AoE 1 CD files from ever being committed.
- **`aoe-protocol`**: Shared deterministic wire protocol (`postcard` binary + JSON) covering Auth, SQLite Player Stats & Leaderboard, 2–8 player Lobbies (Original AoE 1 map sizes + XL 256×256 8-Player Arena, 50–200 pop limit), and Lockstep `TurnBundle`s.
- **`aoe-sim`**: 100% deterministic, float-free RTS simulation core (`Fixed` milli-tile math, `BTreeMap`, `ChaCha8Rng` map & symmetric 8-player spawn generator, deterministic A* pathfinding, faithful AoE 1 unit/building/age tables, gathering, building, unit training, combat, Blake3 `state_hash`, and `RenderSnapshot` DTO).
- **`aoe-assets`**: `AssetProvider` trait, `ThemeId` (`PixelClassic` + future `Enhanced` slot), `DummyPixelProvider` procedural pixel-art sprites & isometric tiles, and `GenieAssetProviderStub` BYOA CD detection interface prepared for Milestone 4.
- **`aoe-net`**: Reusable frontend-agnostic WebSocket client (`AsyncNetClient`, non-blocking `ThreadedNetClient`) and `LockstepBuffer` with per-turn `ServerStateHash` desync detection.
- **`aoe-server`**: Standalone dedicated server (Axum HTTP + WebSocket on `/ws`, `/health`, `/api/v1/status`, `/api/v1/leaderboard`, `/api/v1/lobbies`) with Argon2id auth, SQLite persistence (`users`, `sessions`, `matches`, `match_players`), 8-player Lobby coordinator, authoritative headless `aoe-sim` Lockstep referee, replay export, and 4-player end-to-end integration test.
- **`aoe-godot` & `godot-client`**: Godot 4.4 GDExtension bridge (`godot-rust` `api-4-4`) and thin Compatibility Renderer (OpenGL 3 / GLES3) pixel-art client featuring Nearest-Neighbor scaling, frustum-culled isometric rendering, stepless smooth zoom & pan, box-select, right-click move/gather, `ThemeLoader`, and Multiplayer Login/Lobby UI.
- **Docker, Portainer & CI/CD**: Multi-stage non-root `Dockerfile`, Portainer-ready `docker-compose.yml` with persistent `/data` volume and healthcheck, GitHub Actions CI (`ci.yml`: determinism & BYOA guardrails, fmt, clippy, workspace tests, Linux/Windows `aoe-godot` builds) and CD (`release-docker.yml`: multi-arch `amd64`/`arm64` GHCR publishing).

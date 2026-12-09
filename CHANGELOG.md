# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Initial repository scaffold, Cargo workspace configuration, coding standards, and BYOA asset guardrails.
- `aoe-protocol`: Shared deterministic wire protocol (`postcard` binary + JSON) covering Auth, SQLite Player Stats & Leaderboard, 2–8 player Lobbies (Original AoE 1 map sizes + XL 256×256 Arena, 50–200 pop limit), and Lockstep TurnBundles.
- `aoe-sim`: 100% deterministic float-free RTS simulation core (`Fixed` milli-tile math, `BTreeMap` collections, `ChaCha8Rng` map & spawn generator, deterministic A* pathfinding, AoE 1 unit/building/age tables, gathering, training, combat, Blake3 `state_hash`, and `RenderSnapshot` DTO).
- `aoe-assets`: `AssetProvider` trait, `ThemeId` (`PixelClassic` + future `Enhanced` slot), `DummyPixelProvider` procedural pixel-art sprites & isometric tiles, and `GenieAssetProviderStub` BYOA CD detection interface for Milestone 4.
- `aoe-net`: Reusable frontend-agnostic WebSocket client (`AsyncNetClient`, non-blocking `ThreadedNetClient`) and `LockstepBuffer` with per-turn `ServerStateHash` desync detection.
- `aoe-server`: Standalone dedicated server (Axum HTTP + WebSocket on `/ws`, `/health`, `/api/v1/status`, `/api/v1/leaderboard`, `/api/v1/lobbies`) with Argon2id auth, SQLite persistence (`users`, `sessions`, `matches`, `match_players`), 8-player Lobby coordinator, authoritative headless `aoe-sim` Lockstep referee, replay export, and 4-player end-to-end integration test.
- `aoe-godot` & `godot-client`: Godot 4.4 GDExtension bridge (`godot-rust` `api-4-4`) and thin Compatibility Renderer (OpenGL 3 / GLES3) pixel-art client featuring Nearest-Neighbor scaling, frustum-culled isometric rendering, stepless smooth zoom & pan, box-select, right-click move/gather, `ThemeLoader` (PixelClassic active, Enhanced M6 extension point), and Multiplayer Login/Lobby UI.

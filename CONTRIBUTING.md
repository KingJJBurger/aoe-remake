# Contributing & Development Standards

## Git Workflow
- `main` is always releasable, formatted, clippy-clean, and passing all tests.
- All work is developed on short-lived feature branches:
  - `feat/<topic>` for new capabilities
  - `fix/<topic>` for bug fixes
  - `ci/<topic>` for CI/CD and infrastructure
  - `docs/<topic>` for documentation
- Use [Conventional Commits](https://www.conventionalcommits.org/):
  - `feat(sim): add deterministic A* pathfinding`
  - `fix(server): validate turn bounds in lockstep coordinator`
  - `ci(docker): add multi-arch GHCR release workflow`
- Update `CHANGELOG.md` under `[Unreleased]` for every user-visible or architectural change.

## Architectural Guardrails
1. **Zero game logic in GDScript:** `godot-client` renders snapshots from `aoe-godot` and submits player commands only.
2. **100% deterministic simulation in `aoe-sim`:** No `f32`/`f64`, no `HashMap`/`HashSet` iteration, no system clock or OS RNG. Always use `Fixed` integer math, `BTreeMap`/`BTreeSet`, and `ChaCha8Rng`.
3. **Theme abstraction:** Core references abstract `SpriteId`/`TileTypeId`/`SoundId`. Pixel theme first; Enhanced theme remains a clean drop-in extension point.
4. **BYOA legal hygiene:** Never commit copyrighted original AoE 1 CD assets (`.drs`, `.slp`, `.dat`).

## Local Verification
```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
```

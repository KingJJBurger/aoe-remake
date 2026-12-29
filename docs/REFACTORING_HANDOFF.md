# Agent Handoff — Repository-Wide Modular Refactoring (`aoe-remake`)

> **Erstellt am:** 2026-12-30  
> **Workspace:** `/home/jj/Dokumente/AoE`  
> **Ziel:** Saubere, verhaltensneutrale Modularisierung des gesamten Repositories (Godot 4 Client, Rust Simulation/Bridge/Server und Python-Werkzeuge) ohne Funktionsregressionen, ohne Desync-Risiko und ohne Bruch bestehender Spielstände/Replays/Smoke-Tests.

---

## 0. Aktueller Repository- & Git-Stand (Stand bei Übergabe)

- **Branch:** `main` (aktuell 1 Commit vor `origin/main` + uncommittete Änderungen)
  - Letztes veröffentlichtes Release-Tag: `v0.6.5` (`6ecfd4b`)
  - Auf `origin/main`: `19676f1` (`feat(android): persistent release keystore from GitHub Secrets & direct browser APK update`)
  - Lokal auf `main`: `4ac3a4d` (`feat(ui,mp): add centralized light/dark UiThemeProvider and fix MP civ sync & RoR filtering`)
  - **Lokal noch uncommittet (vollständig verifiziert & grün!):** Vollständige `.AI`/`.PER`-SN-Parameter-Auswertung (`skirmish.rs`, `ai.rs`, `world.rs`, `extract_classic.py`, `main.gd`) + `EMPIRES.DAT` `frame_delay`-Aushol-Timing & `F61` Lauf-Schrittfrequenz (`data.rs`, `entity.rs`, `world.rs`, `extract_original_aoe.py`, `theme_loader.gd`, `iso_renderer.gd`).
- **ERSTER PFLICHTSCHRITT (Phase 0):**
  1. Uncommitteten, bereits verifizierten Paritäts-Stand als eigenen sauberen Commit sichern (z. B. `feat(parity): full .AI/.PER parameter evaluation and EMPIRES.DAT animation/windup timing`).
  2. Eigenen Refactoring-Branch anlegen: `git checkout -b refactor/modular-architecture`.
  3. **Niemals** Feature-Änderungen und Struktur-Refactoring im selben Commit vermischen! Jeder Refactoring-Commit muss **strictly behavior-preserving** sein und alle Verification-Gates bestehen.

---

## 1. Harte Invarianten & CI-Guardrails (NIEMALS verletzen!)

Diese Regeln werden durch `.github/workflows/ci.yml` und Tests erzwungen:

1. **Determinismus-Guardrail in `crates/aoe-sim/src/`:**
   - **NULL** `f32`, `f64`, `HashMap`, `HashSet` irgendwo in `crates/aoe-sim/src/**/*.rs` (auch nicht in Submodulen oder Tests!).
   - Prüfung:
     ```bash
     find crates/aoe-sim/src -name '*.rs' -exec sh -c 'grep -nE "\b(f32|f64|HashMap|HashSet)\b" "$1" | grep -vE "^[0-9]+:\s*//"' _ {} \;
     ```
     Muss **leer** bleiben! Immer `Fixed` / `i64` / `BTreeMap` / `BTreeSet` nutzen.
   - `SimWorld::state_hash()` und Lockstep-Replays müssen vor und nach jedem Rust-Refactoring bit-identisch bleiben.
2. **BYOA-Hygiene-Guardrail:**
   - **Keine** urheberrechtlich geschützten Original-CD-Dateien (`*.drs`, `*.slp`, `*.dat`, `godot-client/assets/themes/original/**`, `*.keystore`) committen.
3. **Rust Lint & Workspace-Standards (`Cargo.toml`):**
   - `unsafe_code = "forbid"`
   - `cargo fmt --all -- --check` muss grün sein.
   - `cargo clippy --workspace --all-targets -- -D warnings` (inkl. `pedantic`!) muss **ohne eine einzige Warnung** bestehen.
4. **Serde-Kompatibilität (Saves, Replays & Netzwerkprotokoll):**
   - Keine Feldumbenennungen oder strukturelle Änderungen an `Serialize`/`Deserialize`-Typen in `aoe-protocol` oder `SimWorld`/`Unit`/`Building`/`BuildOrder`/`Personality`/`Scenario`, da bestehende `.aoesave`-, `.aoerep`- und `.json`-Dateien geladen werden müssen.
   - In Rust sind `impl SimWorld { ... }`-Blöcke über beliebige Dateien innerhalb eines `world/`-Submoduls **100 % serde- und API-transparent**.
5. **Godot 4 `preload()` vs. `class_name`-Falle:**
   - Neue GDScript-Dateien stehen im Headless-Modus **nicht** automatisch im globalen `class_name`-Cache, bis `godot --headless --path godot-client --import` lief.
   - Deshalb **immer** explizit `const FooScript := preload("res://scripts/...")` verwenden (wie bei `UiThemeManagerScript`, `UiThemeProviderScript`, `StatsChartScript`), und **keine** zirkulären `class_name`-Typannotationen erzeugen.
   - Nach dem Anlegen neuer `.gd`-Dateien einmal `godot --headless --path godot-client --import` ausführen und erzeugte `.gd.uid`-Dateien sauber mitcommitten.
6. **Light/Dark-Theme-System (`UiThemeProvider`):**
   - Jedes extrahierte UI-Panel erhält `ui_theme_provider` und nutzt `ui_theme_provider.bind_label(lbl, UiThemeProviderScript.ROLE_*)` statt hardcodierter `Color(...)`-Werte für Schriftfarben.
   - Jedes Modal muss in `_all_modals` registriert bleiben (für `_apply_unified_ui_theme()`, `_close_all_modals()`, Scrim und Android-Back-Button).
7. **Smoke-Test-Vertrag (kritisch für `main.gd`-Refactoring!):**
   - Die drei Headless-Smoke-Tests greifen direkt auf interne Felder/Methoden von `Main.tscn` (`main.gd`) und `IsoRenderer` zu:
     - `tools/smoke_research.gd`: `game.bridge`, `game.renderer`, `game.theme_loader`, `game.action_grid`, `game.hover_panel`, `game.hover_label`, `game._is_touch_ui`, `game._touch_toast_lbl`, `game._tech_tabs`, `game._current_setup`, `game._paused`, `game._sandbox_accum`, `game._start_skirmish_from_setup()`, `game._fetch_snapshot()`, `game._rebuild_action_panel(true)`, `game._update_hover_tooltip()`, `game._production_rows(bid)`, `game._production_tip(row)`, `game._on_tech_tree_pressed()`
     - `tools/smoke_classic.gd`: `game._classic_maps`, `game._setup_opts`, `game._setup_panel`, `game._set_profile_enabled(idx)`, `game._select_template(idx)`, `game._read_setup_from_ui()`, `game._local_config()`, `renderer._clip_frame(...)`
     - `tools/smoke_editor.gd`: `game._setup_panel`, `game._setup_opts`, `game._select_template(...)`, `game._open_editor()`, `game._scenario_editor`, `game._read_setup_from_ui()`, `game._handle_android_back_button()`, `game._local_config()`
   - **Regel:** Entweder dünne Delegations-Properties/-Methoden auf `main.gd` belassen (empfohlen!) oder die Smoke-Tests erst im allerletzten Cleanup-Schritt gezielt anpassen.

---

## 2. Ist-Bestandsaufnahme (LOC-Inventar — Gesamt: 54.492 Zeilen)

### Größte Monolithen (Priorität nach Wartbarkeitsgewinn)
| Bereich | Datei | Aktuelle LOC | Ziel-LOC (Root) |
|---|---|---:|---:|
| **Godot Client** | `godot-client/scripts/main.gd` | **12.723** | ~700–1.000 |
| **Rust Sim** | `crates/aoe-sim/src/world.rs` | **7.855** | ~600 (`world/mod.rs`) |
| **Rust Sim Tests** | `crates/aoe-sim/src/lib.rs` | **3.900** | ~80 (Tests nach `tests/`) |
| **Godot Renderer** | `godot-client/scripts/iso_renderer.gd` | **2.986** | ~600 |
| **Rust GDExt** | `crates/aoe-godot/src/lib.rs` | **2.205** | ~350 |
| **Godot Assets** | `godot-client/scripts/theme_loader.gd` | **1.874** | ~600 |
| **Python Tooling** | `tools/extract_original_aoe.py` | **1.863** | ~150 (CLI) |
| **Rust Sim Data** | `crates/aoe-sim/src/data.rs` | **1.826** | ~200 (`data/mod.rs`) |
| **Godot Editor** | `godot-client/scripts/scenario_editor.gd` | **1.686** | ~500 |
| **Rust Sim AI** | `crates/aoe-sim/src/ai.rs` | **1.489** | ~300 (`ai/mod.rs`) |
| **Rust Sim Map** | `crates/aoe-sim/src/map.rs` | **1.433** | ~400 (`map/mod.rs`) |
| **Python Tooling** | `tools/build_0ad_theme.py` | **1.219** | optional |
| **Rust Server** | `crates/aoe-server/src/state.rs` | **1.074** | ~300 |

---

## 3. Phasenweiser Refactoring-Plan (Reihenfolge: niedrigstes Risiko zuerst)

Jede Phase endet mit einem eigenen Commit (oder 1 Commit pro extrahiertem Modul) + vollständigem Verification-Gate (siehe Abschnitt 4).

### Phase 0 — Baseline sichern
1. Aktuellen uncommitteten Paritäts-Stand auf `main` committen (alle Tests sind bereits grün).
2. Branch `refactor/modular-architecture` erstellen.
3. Optional vorher `git status` & vollständige Baseline-Tests ausführen.

---

### Phase 1 — Rust `crates/aoe-sim` modularisieren (sicher durch Typsystem & 49 Tests)

1. **`crates/aoe-sim/src/world.rs` (7.855 LOC) → `crates/aoe-sim/src/world/`**
   Rust erlaubt beliebig viele `impl SimWorld`-Blöcke in Submodulen — **null API- oder Serde-Änderung!**
   - `world/mod.rs`: `SimWorld`-Struct, Konstruktoren (`new`, `new_local`), `apply_turn`, `step_tick`, `state_hash`, `save/load` (~600–800 LOC)
   - `world/snapshot.rs`: `RenderUnit`, `RenderBuilding`, `RenderCorpse`, `RenderResource`, `RenderProjectile`, `RenderPlayerHud`, `RenderSnapshot` + `render_snapshot_for()` (~600 LOC)
   - `world/commands.rs`: `execute_command()` für alle `PlayerCommand`-Varianten + Fog-of-War-Anti-Leak-Prüfungen (~900 LOC)
   - `world/placement.rs`: `can_place_building*`, `footprint_explored_by_player`, `has_actor_in_footprint`, `building_walk_target_from`, `spawn_unit`, `spawn_building`, `spawn_resource` (~650 LOC)
   - `world/combat.rs`: Nahkampf, Fernkampf-Wind-up (`frame_delay`), Projektile, Ballistik-Vorhalt, Katapult-Splash/Friendly-Fire, Türme, Priester-Heilung & Bekehrung, Kadaver/Trümmer (~1.100 LOC)
   - `world/economy.rs`: Sammeln, Abgabe-Suche, Felder/Auto-Feld, Handelsschiffe (`TradeBoat`), Fischerei, Ressourcen-Verfall (~850 LOC)
   - `world/production.rs`: Gebäude-Bau/Reparatur, Trainings-Queue, Forschung & Zeitalter-Aufstieg (`research_status`, `production_rows`) (~850 LOC)
   - `world/wildlife.rs`: Gazellen-Flucht, Löwen-/Krokodil-Aggro, Elefanten-Gegenwehr, Kadaver-Verwesung (~450 LOC)
   - `world/diplomacy_victory.rs`: Diplomatie, Tribut, Artefakte, Ruinen, Weltwunder-Countdown, Sieg-/Niederlagen-Prüfung, Match-Summary & Timeline (~700 LOC)
   - `world/cheats.rs`: Alle Original-1997- & Modern-Cheats + Audit-Log (~450 LOC)

2. **`crates/aoe-sim/src/data.rs` (1.826 LOC) → `crates/aoe-sim/src/data/`**
   - `data/mod.rs`: Re-Exports + gemeinsame Typen (`ResourceCost`, `UnitStats`, `BuildingStats`, `TechStats`, `UnitUpgradeBonus`)
   - `data/units.rs`: `unit_stats()`, `unit_attack_frame_delay_ticks()`, `unit_display_name()`, `unit_upgrade_bonuses()`, `replaced_unit()`
   - `data/buildings.rs`: `building_stats()`, `can_train()`, `accepts_dropoff()`
   - `data/techs.rs`: `tech_stats()`, `next_age()`, `age_requirements()`
   - `data/civs.rs`: `civ_allows_tech()`, `civ_allows_unit()`, `civ_building_cost()`, `civ_unit_cost()`, `civ_*` Boni
   - `data/combat_matrix.rs`: `unit_attack_classes()`, `unit_armor_for_class()`, `resolve_class_damage()`, `damage_vs_building()`, `unit_accuracy_pct()`, `unit_conversion_resistance()`

3. **`crates/aoe-sim/src/ai.rs` (1.489 LOC) → `crates/aoe-sim/src/ai/`**
   - `ai/mod.rs`: `AiStrategy`, `AiProfile`, `compute_ai_commands()` Orchestrierung
   - `ai/economy.rs`: Arbeiter-Verteilung, Dropoffs (`SN 86/87`), Bau-Reihenfolge, Forschung, Zeitalter, Produktion (inkl. `.AI` `BuildStep` Batch-Training)
   - `ai/military.rs`: Basis-/Prioritäts-Verteidigung (`SN 50..57`), Sicht-Reaktion (`SN 19..20, 48, 71`), Zielbewertung (`SN 77..90`), Raids & Rückzug (`SN 30..31, 49, 91`)
   - `ai/naval.rs`: Hafen-Suche, Kriegsschiff-Angriff, Hafen-Verteidigung & Wasser-Erkundung (`SN 58..70`)
   - `ai/placement.rs`: `find_dropoff_spot`, `find_build_spot*`, `find_dock_spot`, `find_explore_tile`

4. **`crates/aoe-sim/src/map.rs` (1.433 LOC) → `crates/aoe-sim/src/map/`**
   - `map/mod.rs`: `IsoMap`, Passierbarkeit, Elevation, A*-Pathfinding
   - `map/gen_modern.rs`: Multi-Noise- & Ridged-River-Generator
   - `map/gen_original.rs`: Klassischer 1997-Karten-Generator

5. **`crates/aoe-sim/src/lib.rs` (3.900 LOC) → Tests in domänengetrennte Module**
   - `crates/aoe-sim/src/lib.rs` auf reine Modul-Deklarationen + Re-Exports (~40 LOC) reduzieren.
   - Die 49 Tests aus `mod tests` (viele nutzen `pub(crate)`-Interna!) in `crates/aoe-sim/src/tests/` aufteilen (`mod.rs`, `economy.rs`, `combat.rs`, `research.rs`, `ai_classic.rs`, `fog_placement.rs`, `scenarios.rs`, `cheats_victory.rs`), eingebunden via `#[cfg(test)] mod tests;`.

---

### Phase 2 — Rust `crates/aoe-godot` & `crates/aoe-server` modularisieren

1. **`crates/aoe-godot/src/lib.rs` (2.205 LOC):**
   - `src/lib.rs`: `#[derive(GodotClass)] struct AoeGameBridge` + Godot-`#[godot_api]`-Methoden (dünne Delegation)
   - `src/skirmish.rs`: `SkirmishConfigJson`, `start_skirmish_json`, `civ_from_index`, Enum-Konverter
   - `src/multiplayer.rs`: WebSocket-Event-Polling, Lobby-/Auth-/Match-Aufrufe
   - `src/replay_save.rs`: Save/Load, Replay-Aufzeichnung, Playback & Scrubbing
   - `src/assets_zip.rs`: Nativer O(N) Single-Pass Rust-ZIP-Entpacker (Android/Desktop BYOA)

2. **`crates/aoe-server/src/state.rs` (1.074 LOC):**
   - `src/state/mod.rs`: `AppState`, `Coordinator`, Verbindungen, Status-Snapshot
   - `src/state/lobby.rs`: `create_lobby`, `join_lobby`, `leave_lobby`, `update_lobby_slot`, `add_lobby_bot`, `remove_lobby_bot`
   - `src/state/match_lifecycle.rs`: `start_match`, `detach_from_active_match_locked`, `return_to_lobby`
   - `src/state/admin.rs`: `admin_kick_user`, `admin_close_lobby`, `admin_broadcast_notice`, `admin_overview_json`

---

### Phase 3 — Godot `main.gd` UI-Modals extrahieren (`godot-client/scripts/ui/`)

**Empfohlenes Schnittstellenmuster für jedes Panel:**
- Erbt von `PanelContainer` (oder `RefCounted` Controller, der ein `PanelContainer` baut & verwaltet — `PanelContainer` als Node-Skript ist in Godot am saubersten!).
- Bekommt Abhängigkeiten via `setup(ctx: Dictionary)` oder expliziter `init(bridge, theme_loader, ui_theme_provider, audio_mgr, ...)`-Methode.
- Sendet Events über typisierte Godot-`signal`s zurück an `main.gd` (z. B. `signal close_requested`, `signal start_skirmish_requested(cfg)`, `signal assets_reloaded`, `signal settings_changed`).
- Registriert sich über `main.gd` weiterhin in `_all_modals`, sodass `_apply_unified_ui_theme()` und `ui_theme_provider.apply_to_tree(modal)` automatisch greifen.

**Empfohlene Extraktions-Reihenfolge (von unabhängig zu stärker gekoppelt):**
1. **`ui/assets_importer_panel.gd`** (~700 LOC): Kompletter BYOA-ZIP-Importer, Android-SAF-Chunk-Copy, Rust-ZIP-Thread-Polling, Progress-Card, LAN-URL-Download. Signal: `assets_imported`.
2. **`ui/password_panel.gd`** & **`ui/save_load_panel.gd`** & **`ui/history_panel.gd`** (~550 LOC zusammen): Sehr isolierte Dialoge mit kaum Querverbindungen.
3. **`ui/cheat_panel.gd`** (~220 LOC) & **`ui/diplomacy_panel.gd`** (~160 LOC) & **`ui/tech_tree_panel.gd`** (~330 LOC):
   - Hinweis `smoke_research.gd`: `game._tech_tabs` über Property/Getter auf `main.gd` erhalten!
4. **`ui/summary_replay_panel.gd`** (~850 LOC): Postgame-Leiste, Gefechts-Statistik (13-Spalten-Tabelle + `StatsChart` + Cheat-Log) sowie Replay-Steuerung & Timeline-Scrubbing.
5. **`ui/multiplayer_lobby_panel.gd`** (~1.150 LOC): 3-Schritt-MP-UI (Auth, Lobby-Browser, Warteraum, KI-Bots, verschlüsselte Credentials, `handle_net_event_json`, Völker-/RoR-Sync).
6. **`ui/skirmish_setup_panel.gd`** (~600 LOC): Gefecht-einrichten-Dialog, 24 CD-Karten, CD-KI-Profile, Volksboni, RoR-Völker-Filter, `_local_config()`.
   - Hinweis `smoke_classic.gd` & `smoke_editor.gd`: dünne Delegation auf `main.gd` für `_setup_panel`, `_setup_opts`, `_classic_maps`, `_select_template`, `_set_profile_enabled`, `_read_setup_from_ui`, `_local_config` beibehalten!
7. **`ui/settings_panel.gd`** + **`ui/github_updater.gd`** (~1.250 LOC): 5-Tab-Einstellungen, Keybinding-Remapper, verschlüsseltes Settings-Save/Load, GitHub-Release-Check & Plattform-Download (inkl. Android Browser-Download & Windows MSI-Validierung).
8. **`ui/main_menu_screens.gd`** (~550 LOC): Intro-Video, Ladebildschirm mit Tipps, Startscreen inkl. Parallax & Ecken-Buttons.

---

### Phase 4 — Godot `main.gd` In-Game-HUD, Mobile-UI & Input extrahieren

1. **`ui/hud_controller.gd`** (~1.400 LOC): TopBar (Ressourcen, 1-/2-zeilig), BottomBar (Portrait-Karte mit `HFlowContainer`-Einheitenwerten, ActionGrid, Queue-Badges), Shift-Karten-Tooltips & RichText-Icon-Tooltips, Chat-Leiste, Scoreboard-Overlay, Debug-Overlay, Theme-Schnellmenü, Desktop-Toast.
   - Hinweis `smoke_research.gd`: Delegation für `action_grid`, `hover_panel`, `hover_label`, `_rebuild_action_panel`, `_update_hover_tooltip`, `_production_rows`, `_production_tip`.
2. **`ui/mobile_hud_controller.gd`** (~650 LOC): Touch-Rail, Touch-Bau-Bestätigungsleiste, Mobile-Menü-Drawer, Safe-Area-Layout, Android-Back-Button-Handler.
3. **`input_controller.gd`** (~1.200 LOC): Maus-/Touch-Auswahl, Auswahlrahmen, Rechtsklick-Kontextbefehle (inkl. Fog-of-War-Anti-Leak & 3×3-Farm-Hit-Test), Bauvorschau, Linien-Mauerbau, Steuerungsgruppen `Strg+1..9`, Hotkeys.
4. **Ergebnis:** `godot-client/scripts/main.gd` schrumpft von **12.723 LOC → ~700–900 LOC** (reiner Lifecycle-, Snapshot-, Audio- & Signal-Koordinator).

---

### Phase 5 — Godot Renderer, ThemeLoader & ScenarioEditor aufräumen

1. **`godot-client/scripts/iso_renderer.gd` (2.986 LOC) → `godot-client/scripts/renderer/`:**
   - `renderer/terrain_chunks.gd`: 16×16-Chunk-Rasterung, 16 originale `TERRAIN.DRS`-Hang-Frames (`ELEV_STEP = 16.0`), Höhen-8-Margin, Wasseranimation & Klippen.
   - `renderer/fog_renderer.gd`: 47-Mask-TILEEDGE-Nebel & Shroud-Polygone.
   - `renderer/entity_renderer.gd`: Y-sortierte Einheiten, Gebäude (4 Altersstufen + 4 Kulturstile + Turmstufen), Ressourcen, Kadaver/Skelette, `F61`-Walk-Phase & Attack-Frame-Sync.
   - `renderer/vfx_renderer.gd`: Projektile (Pfeile, Bolzen, Felsbrocken, brennende Alchemie-Projektile), Explosionen, Brände/Rauch, Kommandopfeile, Flares, Bauvorschau-Ghost.
2. **`godot-client/scripts/theme_loader.gd` (1.874 LOC) → `godot-client/scripts/theme/`:**
   - `theme/procedural_icons.gd`: Prozedurale Stat-Icons (`stat_hp`, `stat_speed`, `stat_los`, Fallbacks) & Civ/Age-HUD-Kompositions-Icons.
   - `theme/original_manifest.gd`: Laden & Normalisieren von `original_assets/` & `original_assets_hd/` inkl. Defensiv-Cropping der 50×50-Tech-Icons.
3. **`godot-client/scripts/scenario_editor.gd` (1.686 LOC):**
   - **Bekannter vorbestehender Bug zum Mitbeheben:** In `scenario_editor.gd:1437` wirft `tools/smoke_editor.gd` aktuell `Invalid access to property or key 'elev_delta' on a base object of type 'Dictionary'` (in `paint()` sicher via `int(brush_def.get("elev_delta", 0))` abfragen!).
   - Optional aufteilen in `editor/scn_codec.gd` (SCN-1.11-Export/Import) und `editor/editor_canvas.gd` (Isometrische Vorschau & Pinsel).

---

### Phase 6 — Python-Werkzeuge (`tools/`) aufräumen

1. **`tools/extract_original_aoe.py` (1.863 LOC) → `tools/aoe_extract/` Package:**
   - `tools/aoe_extract/drs.py` (DRS-Archiv-Reader)
   - `tools/aoe_extract/slp.py` (SLP-Decoder & Palette-Remap)
   - `tools/aoe_extract/dat.py` (`EMPIRES.DAT` VER 3.7 Parser inkl. `read_animation_timings`)
   - `tools/aoe_extract/sprites.py` (Einheiten-/Tier-/Kadaver-Atlanten)
   - `tools/aoe_extract/buildings.py` (Gebäude + `*c`-Playercolor-Overlays + Baustellen)
   - `tools/aoe_extract/icons_ui.py` (Tech-Icons, Stat-Icons inkl. `stat_range`, HUDs, Cursor)
   - `tools/aoe_extract/audio_video.py` (SFX, Taunts, Nature-Ambients, CD-Audio, Intro-AVI)
   - `tools/extract_original_aoe.py` bleibt als dünner CLI-Einstiegspunkt erhalten (alle bestehenden Flags wie `--sheets-only` unverändert!).

---

## 4. Pflicht-Verifikationsmatrix (nach JEDER Phase ausführen!)

```bash
# 1. Determinismus & BYOA-Hygiene (identisch zu .github/workflows/ci.yml)
if find crates/aoe-sim/src -name '*.rs' -exec sh -c 'grep -nE "\b(f32|f64|HashMap|HashSet)\b" "$1" | grep -vE "^[0-9]+:\s*//"' _ {} \; | grep -q .; then
  echo "DETERMINISM FAIL"; exit 1
fi
if git ls-files | grep -iE '\.(drs|slp|dat|keystore|jks)$'; then
  echo "HYGIENE FAIL"; exit 1
fi

# 2. Rust Format, Clippy (pedantic, -D warnings) & alle Unit- + E2E-Tests
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace --locked

# 3. 30-Minuten-CD-KI-Playtest (nach Rust-Sim-Phasen)
cargo test -p aoe-sim --locked classic_cd_economy_playtest -- --ignored --nocapture

# 4. GDExtension neu bauen & Godot-Klassen-Cache aktualisieren
cargo build -p aoe-godot
godot --headless --path godot-client --import

# 5. Godot Headless Smoke-Tests (mit Timeout gegen Hänger bei Parse-Fehlern!)
timeout 60 godot --headless --path godot-client --script ../tools/smoke_research.gd
timeout 60 godot --headless --path godot-client --script ../tools/smoke_classic.gd
# Nach Fix von scenario_editor.gd:1437 (Phase 5):
XDG_DATA_HOME="$(mktemp -d)" timeout 60 godot --headless --path godot-client --script ../tools/smoke_editor.gd

# 6. Python-Werkzeug-Sanity (nach Phase 6)
python3 -m py_compile tools/extract_original_aoe.py tools/extract_classic.py tools/export_assets_zip.py
python3 tools/extract_classic.py
```

---

## 5. Bekannte Fallstricke (aus der bisherigen Entwicklung)

- **Godot-Exit-Leak-Warnungen:** `smoke_classic.gd` gibt am Ende auch bei bestandenem Test (`CLASSIC TEST OK`, Exit-Code 0) eine vorbestehende Godot-Cleanup-Warnung (`ObjectDB instances leaked at exit`) aus — das ist normal und kein Fehler.
- **Android SAF / GL-Surface:** Im Asset-Importer (`_import_original_assets_zip`) MUSS der Callback aus dem Android-Dateidialog per `call_deferred(...)` laufen, sonst bleibt der GL-Screen auf Android schwarz.
- **Android Updater & Keystore:** In `settings_panel`/`github_updater` auf Android niemals die APK in `user://updates/` laden, sondern direkt `OS.shell_open(_latest_asset_url)` aufrufen. Der persistente Keystore ist in GitHub Secrets hinterlegt (`ANDROID_KEYSTORE_*`).
- **Windows MSI-Updater:** `msiexec.exe` benötigt zwingend Windows-Backslashes (`\`) und das vorherige Freigeben von `_update_dl_http.download_file = ""` vor dem Prozessstart.
- **Lokale Original-Assets (`dist/original_assets/`):** Nach Abschluss aller Refactorings kann bei Bedarf wieder sauber mit `python3 tools/export_assets_zip.py --copy-to dist` gepackt und mit `unzip -tq` verifiziert werden.

---

## 6. Empfohlener Start-Prompt für den nächsten Agenten

> Lies [docs/REFACTORING_HANDOFF.md](docs/REFACTORING_HANDOFF.md) vollständig. Führe zuerst Phase 0 aus (aktuellen verifizierten Paritäts-Stand sauber committen und Branch `refactor/modular-architecture` anlegen). Arbeite danach Phase 1 bis Phase 6 streng schrittweise ab — maximal ein Modul pro Commit, verhaltensneutral, und führe nach jeder Phase alle Pflicht-Checks aus Abschnitt 4 aus. Halte die Smoke-Test-Verträge und alle CI-Guardrails (0 Floats/`HashMap` in `aoe-sim`, `clippy -D warnings`, `preload()` statt unimportierter `class_name`-Abhängigkeiten) strikt ein.

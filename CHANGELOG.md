# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.3.0] - 2026-12-20 (Local Build)

### Added
- **Original 1997 AoE CD Asset Extractor & Reverse-Engineering Tool (`tools/extract_original_aoe.py`, BYOA, strictly `.gitignore`d)**:
  - Full DRS v1.00 archive reader, JASC-PAL palette parser, Genie Engine SLP v2.0N decoder, Red Book CDDA BIN/CUE ripper, and FFmpeg Theora/Vorbis converter.
  - Extracts 6 isometric terrain tiles, 3 iconic 1024×768 UI backdrops (War Elephant title screen, Stone Age sunset loading screen, victory hall), 31 static sprites, 10 multi-age architecture sets (`_age0.._age3`: Stone, Tool, Bronze, Iron), 20 animated 4×4 sprite sheets (incl. `BIGDADDY` rocket car, `PHOTON MAN`, `E=MC2 TROOPER`), 15 original SFX (incl. *Wololo!*), all 25 voice taunts (`taunt_01..25.ogg`), 13 Stephen Rippy CD music tracks, and the skippable 3m03s Original Intro Video (`intro_original.ogv`).
  - Reverse-engineered `EMPIRES.DAT` (`VER 3.7`) & German `LANGUAGE.DLL` into `docs/ORIGINAL_AOE_ANALYSIS.md` and `docs/ROADMAP.md`.
- **3D Isometric Hills & Elevation Mechanics (`aoe-sim`, `aoe-godot`, `iso_renderer.gd`, `minimap.gd`)**:
  - Added deterministic per-tile elevation (`0..=3`) with multi-noise hill generation (dramatic on `Hügelland`/`Hochland`), smooth ±1 elevation ramps, flat spawn terraces, and flat-ground checks for ≥2×2 buildings.
  - Authentic AoE 1 elevation gameplay: land units move slower uphill (68% speed) and faster downhill (112% speed), slope-weighted A* pathfinding, **+50% downhill combat damage bonus** / -15% uphill penalty, and +1 LOS bonus on high ground.
  - 3D isometric rendering with vertical `ELEV_STEP` offsets, sunlit/shaded slope facets & cliff skirts, exact top-down elevation-aware picking (`iso_to_tile_elevated`), elevation hover tooltips, and topographic minimap shading.
- **Full Game Lifecycle & Authentic UX Flow (`main.gd`)**:
  - Skippable Original Intro Video (`INTRO_VIDEO`) → short skippable atmospheric Loading Screen (`LOADING`, with rotating gameplay tips) → Main Menu (`MAIN_MENU`) → Original-style Match Setup (never drops straight into a live game on launch!) → Live Game → Modern Post-Game Statistics & Cheat Audit Log.
- **Original 1997 + Modern Cheats, Voice Taunts & Cheat Audit Log (`aoe-protocol`, `aoe-sim`, `aoe-godot`, `main.gd`)**:
  - All iconic 1997 cheats (`PEPPERONI PIZZA`, `WOODSTOCK`, `COINAGE`, `QUARRY`, `REVEAL MAP`, `NO FOG`, `STEROIDS`, `BIGDADDY`/`BIGMOMMA`, `PHOTON MAN`, `E=MC2 TROOPER`, `HOYOHOYO`, `BIG BERTHA`, `ICBM`, `FLYING DUTCHMAN`, `DIEDIEDIE`/`HOME RUN`, `HARI KARI`/`RESIGN`, `KILL1..8`) plus modern QoL/fun cheats (`AGEUP`/`FASTAGE`, `GIFTALL`, `MAXPOP`, `GODMODE`, `SPAWNARMY`, `SPEEDX4`, `PEACE`) and classic voice taunts `1..=25`, accessible via `[Enter]` chat/cheat modal or 1-click desktop/touch buttons.
  - Deterministic `CheatAuditEntry` logging into `SimWorld::cheat_log` & `MatchSummary::cheats_used`, prominently displayed in the Post-Game Summary (`Cheat-Protokoll`) with `[MM:SS]`, player name, category (`Original 1997` / `Modern`), code, and effect (or green `✓ Fair-Play` badge when no cheats were used).
- **Modern HUD QoL & Architecture Polish**:
  - Worker-per-resource HUD counters (`N:x(w) H:x(w) G:x(w) S:x(w)`), Auto-Reseed Farms toggle (`Auto-Feld`), Settings dialog (Music/SFX volume sliders, live 4-theme switcher, Auto-Farm, Intro replay, Surrender & Summary, Main Menu), live fading Chat/Cheat feed, and 4-Age evolving building graphics.
- **Enhanced HQ Assets (Nano Banana, 12/47 generated + checkpointed in `tools/enhanced_assets_checkpoint.json`)**:
  - Generated & alpha-processed `menu_bg`, `loading_bg`, `summary_bg`, `tile_shallows`, `building_dock`, `building_foundation`, `unit_bigdaddy`, `unit_photon_man`, `unit_nuke_trooper`, `unit_composite_bowman`, `unit_chariot_archer`, and `unit_war_elephant`.
- **Multi-ABI Android Support (`arm64-v8a` + `x86_64`)**:
  - Enabled dual-ABI Android builds in `aoe_godot.gdextension` and `export_presets.cfg` for native execution on both ARM64 phones and x86_64 Android Emulators.

## [0.2.0] - 2026-12-10

### Fixed & Improved
- **Minecraft-Inspired Multi-Noise & Ridged-River Map Generator + Original German Map Types (`Binnenland`, `Hügelland`, `Engpass`)**:
  - Fixed `IsoRenderer._fog_at` / `Minimap` out-of-bounds crash when switching to a larger map size mid-session by clearing stale `fog_grid`/`snapshot` on `set_map_data`, immediately syncing fresh fog & snapshot in `_sync_map_from_bridge`, and adding strict bounds checks.
  - Overhauled `aoe-sim/src/map.rs` into a **Minecraft 1.18+-inspired 8-layer pure-integer Multi-Noise & Ridged Multifractal generator** (`continental`, `erosion`, `river_primary`, `river_branch`, `temperature`, `humidity`, `horiz_warp`, `vert_warp`, each with random per-seed lattice offsets):
    - Replaced cross-shaped rivers with **domain-warped zero-contour ridged river networks** (`|fbm(wx, wy)| < width`) featuring meandering channels, optional branching tributaries, oxbows, and natural erosion-driven `Shallows` fords (zero geometric `+`/`X` artifacts).
    - Added multi-biome climate classification (Mediterranean grass, ochre dirt plateaus, golden sand steppes, lush woodland `ForestFloor`), cellular-automata shoreline smoothing, 360° free-angle `Coastal`/`Narrows`, asymmetric offset `Mediterranean`/`Continental` basins, true Perlin archipelago `Islands`, and **Mitchell's Best-Candidate Max-Min organic spawn placement**.
    - Added original German AoE 1 Random Map presets across protocol, sim, AI, GDExtension, and Godot Setup UI: **`Binnenland`** (`MapType::Inland`, default), **`Hügelland`** (`MapType::HillCountry`), and **`Engpass`** (`MapType::Narrows`), bringing total map types to 9.

### Added
- **Authentic 0 A.D. Ancient Theme Pack (`godot-client/assets/themes/0ad/`, CC-BY-SA 3.0) & Blender Isometric Pipeline (`tools/build_0ad_theme.py`)**:
  - Pre-rendered **18 buildings** (incl. coastal `Dock` & `Construction Foundation` scaffolding), **5 naval ships** (`FishingBoat`, `TradeBoat`, `WarGalley`, `Trireme`, `TransportShip`), **8 resources/wildlife/artifact**, **6 supersampled Mediterranean isometric terrain tiles** (incl. `Shallows` river fords), and **17 full 4×4 animated unit sprite sheets** (`Idle`, `Walk`, `Action/Attack/Gather`, `Death`) directly from Wildfire Games' 0 A.D. COLLADA meshes & skeletal animations via Blender 5.3.
  - Bundled **12 genuine 0 A.D. CC-BY-SA `.ogg` audio tracks & SFX** (`Mediterranean_Waves.ogg`, `Forging_a_City-State.ogg`, weapon/siege/gather/build/UI sounds) with live runtime theme cycling (`0 A.D. Ancient` ↔ `HQ Art` ↔ `Classic Pixel`).
  - Added battlefield **Corpse death animations** (playing row 3 death frames + fade-out), **damaged building Fire & Smoke VFX**, **construction scaffolding**, and **naval ship water wake & transport passenger badges**.
- **Complete Original AoE 1 + Rise of Rome Match Settings & Setup UI**:
  - Added full Random Map / Skirmish & Multiplayer Lobby settings across `aoe-protocol`, `aoe-sim`, `aoe-server`, `aoe-godot`, and Godot's new **Setup Dialog (`[F10]`)**: **Starting Age** (`Stone`, `Tool`, `Bronze`, `Iron`, `Post-Iron [All Techs]`), **5-Tier AI Difficulty** (`Easiest`, `Easy`, `Moderate`, `Hard`, `Hardest`), **7 Map Types** (`Highland`, `Inland`, `Coastal`, `Continental`, `Mediterranean`, `Islands`, `Rivers`), **7 Map Sizes** (`72×72`..`256×256`), **Starting Resources** (`Default`, `Medium`, `High`, `Deathmatch 20k`), **Victory Conditions** (`Standard`, `Conquest`, `Score 4000`, `TimeLimit 30m`), **Reveal Map** (`Normal`, `Explored`, `AllVisible`), **Game Speed** (`1.0x`, `1.5x`, `2.0x`), **Pop Limit** (`25..200`), **Teams** (`FFA`, `2 Teams`, `vs AI Alliance`), **Player Color**, and **all 16 Civilizations with active gameplay bonuses**.
- **Complete AoE 1 Gameplay Mechanics (`22 Units`, `17 Buildings`, `27 Technologies`)**:
  - Implemented all **16 unique AoE 1 + Rise of Rome Civilization bonuses** inside `aoe-sim`.
  - Added **Naval Gameplay** (coastal `Dock`, `FishingBoat`, `TradeBoat` Dock-to-Dock gold routes, `WarGalley`, `Trireme`, `TransportShip` boarding & coastal unloading, plus navigable `Water` & fordable `Shallows` A* pathfinding) and **5 iconic land units** (`CompositeBowman`, `Chariot`, `ChariotArcher`, `HorseArcher`, `WarElephant` with melee trample splash).
  - Expanded to **27 Technologies** (`Metalworking`, `Metallurgy`, `ScaleArmor`, `ChainMail`, `IronShield`, `Wheel`, `Plow`, `Artisanship`, `Coinage`, `BallistaTower`, `FortifiedWall`, `Engineering`, `Writing` shared ally vision, `Mysticism`, `Monotheism` building conversion), plus **Unit Stances** (`Aggressive`, `Defensive`, `StandGround`, `NoAttack`), **Attack-Move (`A`)**, **Patrol (`P`)**, **Control Groups (`Ctrl+1..9`)**, **Delete (`Del`)**, **Cancel Queue (with refund)**, **Diplomacy & Tribute Dialog**, **Tech Tree Overlay (`[T]`)**, and **Pause (`[F3]`)**.
- **Full AoE 1 Gameplay Parity (`aoe-protocol`, `aoe-sim`, `aoe-godot`)**:
  - **All 4 Classic Food Sources**: 6 Berry Bushes near base, roaming huntable Gazelles (150F) & Elephants (300F), coastal Shore Fish (250F), and walkable 2×2 Farms (`75W -> 250F`, `375F` with Domestication) that auto-assign the builder Villager to harvest upon completion.
  - **Complete Tech & Roster Expansion (16 Buildings, 12 Units, 12 Technologies)**: Added `Farm`, `Market`, `StoneWall`, `Temple`, `Academy`, `SiegeWorkshop`, `GovernmentCenter`, and `Wonder`; added `Slinger` (anti-archer/wall), `Hoplite` (anti-cavalry phalanx), `Priest` (auto-heal allies + Wololo conversion), `Catapult` (AoE splash boulders + anti-building bonus), and `Ballista` (high-velocity piercing bolts); added 12 researchable technologies across Storage Pit, Market, Granary, Temple, and Government Center.
  - **Classic AoE 1 Mechanics**: 3-state Fog of War & Shroud (`Unexplored`, `Explored`, `Visible`) with permanent base/worker vision and viewer-filtered snapshots, Market resource trading, Villager building repairs, per-building Rally Points, Wonder & Ancient Artifact capture countdown victories, counter-unit bonus damage, automatic Watch Tower defense, and Skirmish AI v2.
- **41 HQ Visual Sprites & 14 Higgsfield Audio Clips**: Expanded the switchable `HQ Art` theme (`HQ Art` ↔ `Classic Pixel`, preserving the M4 `Original CD` slot) to 41 transparent Mediterranean RTS sprites & supersampled isometric terrain tiles, paired with a custom Higgsfield Mediterranean soundtrack (`elevenlabs_music_v2_5`) and 13 trimmed studio SFX clips (`sfx_catapult`, `sfx_heal`, `sfx_convert`, `sfx_fish`, `sfx_trade`, combat, gathering, UI).
- **Complete RTS Client UI (`godot-client`)**: Interactive Hover Tooltips showing exact resource types/amounts/HP/unit classes, Idle Villager cycle button (`Frei: N [.]`), 2-page 15-building Villager construction menu (`Wirtschaft & Felder` + `Militär & Verteidigung`) with `Shift+Click` wall placement, Market Trade & Tech Research panels with researched checkmarks, Priest Heal/Convert & Building Repair right-click context actions, Rally Point flags, Wonder/Artifact victory timer banner, Fog-of-War Minimap, and polyphonic `AudioManager`.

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

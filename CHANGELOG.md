# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.6.9] - 2027-01-01

### Added
- Smooth entity movement interpolation and continuous sprite animation clock between deterministic 2-tick simulation turns, eliminating 5 FPS motion judder.
- Full German & English localization (`TranslationServer` + `L10n`) across HUD, settings, skirmish setup, diplomacy, save/load, lobby, cheats, scenario editor, tooltips, and loading tips.
- 80 authentic 1997 world decorations (grass clumps, desert shrubs, cacti, skeletons, ground cracks, rocks, dead trees, paths), 7 Gold & 7 Stone mine variants, Cliffs 5–10, Alligator (`OID 1`), and Scenario Editor decoration & Deep Water brushes.
- Dedicated WASD / Arrow camera scroll speed slider (`200–2400 px/s`, persisted in `settings.enc`) and raised edge-scroll ceiling to `2400 px/s`.
- Authentic `TileTypeId::DeepWater` (`TERRAIN.DRS 15003` + transparent `BORDER.DRS 20006` transitions), transparent `BORDER.DRS 20002` Sand-on-Grass overlays, and subtle GPU coastal surf animation on `BORDER.DRS 20000`.

### Changed
- Overhauled Android Touch HUD & UX: PC-style bottom action cards, double-tap+hold drag-box selection, contextual Deselect button, tappable attack-jump notification banner, dedicated touch Chat button, native finger scrolling in all menus, removed zoom buttons, and HUD-scaled score overlay.
- Replaced per-pixel CPU fog rasterizer and slow minimap rebuilds with GPU `ArrayMesh` fog chunks + TILEEDGE regions, fast `PackedByteArray` minimap updates, lean singleplayer snapshots with incremental static resource deltas, and zero-churn HUD updates.
- Moved `BORDER.DRS 20000` shoreline transitions onto Beach/Sand tiles so navigable Water stays 100% blue and ships never visually sail over sand; adjusted Dock placement to hug the Beach/Sand rim (`>= 2` water/shallows + beach contact, including Shallows bays).

### Fixed
- Fixed classic `.SCN` maps (e.g., *Halsabschneider*) mapping original Terrain `22` (`Water Dark` / Deep Water) to `ForestFloor` instead of `DeepWater`, eliminating jagged green-on-water ocean artifacts and 3/4-edge coastal cutoff half-moons.
- Fixed ships sailing through Docks by blocking Dock footprints and routing Fishing Boats & Trade Boats to the nearest pier-adjacent water tile.
- Fixed Transport Ship unloading so ships always sail to a reachable coastal shore and disembark passengers at the beach (walking inland afterward) instead of teleporting across the map.
- Tightened Villager resource gathering and building drop-off distances so workers stand directly next to berry bushes and drop-off building edges.
- Fixed white-on-light-tan `ItemList` hover contrast in Saved Games and Multiplayer Lobby across both themes (WCAG AA >= 7.27:1), fixed `video_fast_slopes` & `video_show_shadows` toggles, and eliminated English unit/building name leaks in production queues.

## [0.6.8] - 2027-01-01

### Added
- Authentic AoE 1 (1997 `EMPIRES.DAT`) animal carcass meat decay: Gazelles (`0.30/s`), Elephants (`0.20/s`), and Lions/Crocodiles (`1.00/s`) rot upon death until transitioning into skeletons.
- Clickable demolish/delete button (`cmd_delete`) with 2-click confirmation on the PC HUD alongside Android; follows classic AoE 1 rules (0% refund on completed buildings, proportional refund on unfinished foundations, 100% refund on queued units & active research, rubble debris, collapse/death sounds, and Farm plot cleanup).
- Differentiated authentic 1997 death sounds for cavalry, scouts, chariots, siege engines, elephants, gazelles, and crocodiles.
- Ruins are now drawn on the minimap, shaded with player colors when captured, and included in lockstep `state_hash()`.

### Changed
- Lobby-selected game speed (`1.0x / 1.5x / 2.0x`) now controls the authoritative multiplayer server turn interval, is displayed in the MP waiting room, synced on match start, and locked during active multiplayer matches.
- Removed the Play/Pause button on PC & Android (`ESC` and opening the Menu/Settings still pause singleplayer automatically; pausing is strictly disabled in multiplayer).
- Replaced the Menu button label with a compact monochrome icon on PC & Android, removed `[.]` hotkey brackets from the idle-worker button (moved dynamic hotkey into tooltip), and moved Auto-Farm exclusively to Settings with persistent storage.
- Updated GitHub Release & Docker workflows to Node 24 actions (`actions/setup-java@v5`, `actions/download-artifact@v8`, Docker v4/v6/v7) and fixed Linux AppImage AppStream metadata filename (`com.kingjjburger.aoeremake.appdata.xml`).

### Fixed
- Fixed hunting butcher audio playing spear-throw (`hunt.wav`) instead of authentic skinning (`skin.wav`), and fixed missing building destruction sound path.
- Fixed off-by-one icon extraction mapping where `res_artifact.png` showed the stone ruin monolith (`#43`) instead of the rolling artifact cart (`#42`), and fixed the Artifact victory HUD countdown reading static values instead of live snapshot timers.
- Fixed chat auto-scroll across all edge cases (opening full history, >24-message ring buffer via monotonic `chat_seq`, per-tick overwrites, and sticky-bottom scrolling).

## [0.6.7] - 2026-12-31

### Added
- Double-click or double-tap to select matching units on screen. Home cycles through recent events. The idle-worker shortcut includes fishing boats.
- Production icons show the active and queued units. Repeated clicks queue more of the same type. Cancelling the last order refunds the full cost.
- Priests can use Martyrdom to convert one visible enemy unit in range. Enemy priests and buildings are immune.

### Changed
- The RoR switch controls expansion content across training, research, AI and post-Iron starts. Controls stay available in every match.
- Updated Slinger (+7 attack against walls and towers), Camel Rider, Scythe Chariot, Armored Elephant, Tower Shield, Logistics and Medicine.
- Adjusted the four expansion civilizations, Shang starting food and villager cost, Phoenician woodcutting and tribute rules. Tribute requires a finished market.
- Multiplayer uses protocol 4. Update server and clients together. Older replays may diverge.

## [0.6.0] - 2026-12-25

### Classic 1997 Gameplay Parity, Performance & UX Overhaul
- **CD-Parity Research Tree, Scenarios & Scenario Editor (`aoe-sim`, `aoe-godot`, `scenario_editor.gd`, `tools/`)**:
  - Added authentic 1997 timed research queues on buildings (full 71-entry CD verification via `tools/read_classic_research.py`), prerequisite checks (2 distinct buildings per age), full resource refund on cancel, and clear visual readiness/deficit indicators.
  - Added support for all 24 classic multiplayer scenarios (`tools/extract_classic.py`), authentic German 1997 age names (*Nomade → Altsteinzeit → Jungsteinzeit → Bronzezeit → Eisenzeit → Nach-Eisenzeit*), Farthest-Point slot spreading when playing fewer players on 8-player maps, `fixed_positions`, and a built-in Scenario Editor (`scenario_editor.gd`).
- **Nomad Start Mode (`aoe-sim`, `main.gd`)**:
  - Added full `StartingAge::Nomad` and `StartingResources::Nomad` support: spawns 3 scattered villagers on walkable non-forest tiles, unlocks Town Center construction without Government Center, and lets AI players bootstrap their starting Town Center.
- **Combat, Wildlife, Projectiles & Construction Polish (`aoe-sim`, `iso_renderer.gd`, `audio_manager.gd`)**:
  - Watch Tower *Alchemy* +1 damage, flaming arrows/bolts/boulders, catapult impact explosions (`SLP 409`), catapult auto-aggro against buildings, and authentic Priest faith recharge cooldown (50 s / 25 s with *Fanaticism*).
  - Authentic `BigDaddy` (*Winsett's_Z*: 3.0 s reload, 10 armor, 15 range, 2.5 splash), villager auto-retaliation against predators, military attacking/defending against wildlife, Lions/Crocodiles yielding 100 meat, authentic carcass-to-skeleton & soldier rotting-to-skeleton decay, `GatherButcher` sound, 5-angle soaring Eagles (`SLP 404`), centered building footprints, and 4-stage construction sites (`SLP 256/258/261/489/356`).
- **Authentic Explored Fog-of-War Building Memory (`aoe-sim`)**:
  - In `Explored` mode, enemy buildings remain hidden until scouted and freeze at their last-observed state when leaving line of sight, updating only when re-scouted.
- **Major Performance Boost & Video Settings (`aoe-sim`, `iso_renderer.gd`, `main.gd`)**:
  - Eliminated large-map frame drops (e.g. *Am Scheideweg*) via O(1) spatial static resource lookup (`find_nearest_static_resource()`), fog-independent static world caching, and configurable Video & Performance settings (VSync, FPS cap, water animation, soaring birds, fast slopes, chunk budget).
- **HUD Zoom up to 200 %, Wall Line-Dragging & QoL (`main.gd`, `classic_slider.gd`, `stats_chart.gd`, `camera_controller.gd`)**:
  - Re-baselined default HUD zoom (`150 %` → new `100 %`) and expanded the HUD & Cursor Zoom slider to **`60 % – 200 %`** with adaptive 2-row TopBar, uncapped ActionGrid/building tiles, scaled corner badges, sliders, tooltips, chat, debug overlay, and mouse cursors (including authentic white-cross artifact cursor `SLP 51000`).
  - Added Clash-of-Clans-style continuous wall line dragging with corner clicks (stays active until `ESC`/right-click), 5-tab categorized Settings, edge-scroll speed & zoom-to-cursor options, instant loading screen, minimap scoreboard toggle with 4 s hover afterglow, dynamic chat placement above the bottom HUD, multiplayer auto-login, and full world settings in MP lobbies.
- **Documentation & Reverse-Engineering**:
  - Added generic Linux/Wine setup guide (`docs/LINUX_WINE_ORIGINAL_AOE.md`) and original CD reverse-engineering reference documentation (`docs/cd/`).

## [0.5.1] - 2026-12-22

### Visual, UX & Android/GrapheneOS Polish
- **Clean Full-Screen Intros (`main.gd`)**: Removed the bottom HUD bar from all intro videos and hardened in-game HUD hiding.
- **Universal HUD Zoom & ≥16 px Baseline Typography (`ui_theme_manager.gd`, `stats_chart.gd`, `classic_slider.gd`, `main.gd`)**:
  - Raised baseline UI font size across all HUDs, modals, popups, and Startscreen to at least the size of *Spielstand laden* / *Letztes Replay*.
  - Enlarged the Startscreen top-right bar by ~30%, widened center CTAs, and enlarged *EINZELSPIELER* / *MEHRSPIELER* by ~30%.
  - Fixed HUD zoom coverage for Tech Tree (headers, age pills, building/tech cards & icons), Music Track labels, Multiplayer status/descriptions, Statistics charts (`StatsChart.set_ui_scale`), detailed 13-column table, and sliders.
- **Uniform 1997 Bottom HUD Scaling (`main.gd`)**: Pharaoh relief tiles now scale uniformly at the exact same aspect-preserving scale factor (`s = bot_h / 126.0`) as the Minimap.
- **Modular Text Toggles Everywhere (`ui_theme_manager.gd`, `main.gd`)**: Unified all Settings, Playlist, and Multiplayer toggles onto `UiThemeManager.create_toggle_button()` (`"AN"` / `"AUS"` text style across all themes).
- **4-Zone Top Game HUD & Fixed-Width Buttons (`main.gd`)**: Visually separated Resources, Age, Clock/Score, and Action buttons across all themes, with deterministic max-width buttons and extra horizontal padding.
- **Android & GrapheneOS Improvements (`project.godot`, `export_presets.cfg`, `main.gd`)**:
  - Enabled +50% global app zoom on Android (`window/stretch/scale.android=1.5`) and wired `_hud_zoom` into Android top/bottom HUDs & touch rail.
  - Upgraded the Original 1997 Assets Importer with native OS/Android SAF file picker (`DisplayServer.file_dialog_show`), storage permission request & GrapheneOS Storage Scopes guidance, and dynamic `.zip` scanning across Downloads and `user://`.

## [0.5.0] - 2026-12-21

### Added & Fixed (Full Originality + Modernization Overhaul)
- **Water Black-Triangle Artifact Fix & Animated Waves (`iso_renderer.gd`)**: Fixed slope-frame indexing on flat water/shallows tiles and added frustum-culled animated water shimmer waves.
- **Authentic 1997 Building Timers & 2000-Year Victory Rules (`aoe-sim`)**:
  - Updated all building `build_ticks` to authentic 1997 proportions (incl. `Wonder` = 15,000 ticks / 750s solo).
  - Both Wonder & Artifact victory now use the authentic 2000-year countdown (12,000 ticks / 10 min) and require controlling **all 5 artifacts** simultaneously.
- **Arbeiterkette, Multi-Builder Speed, Weiterbau & Trapped-Builder Fix (`aoe-sim`, `main.gd`)**:
  - Shift-click chains multiple building orders sequentially (`queued_orders`).
  - Multiple builders speed up construction (+50% per extra builder).
  - Unfinished buildings always resume to 100% completion instead of stalling at full HP.
  - Placing a building foundation now ejects land units standing inside it so villagers never get permanently trapped.
- **Lumberjack Continuous Forest Chopping (`aoe-sim`)**: Automatically scans up to 14 tiles for the next tree in contiguous forests.
- **Natural Unit Separation (`aoe-sim`)**: O(N) soft spatial-grid separation prevents invisible unit stacking; walking units slide laterally only and never deadlock.
- **Lions (`ResourceLion = 309`)**: Extracted authentic 1997 SLPs from `EMPIRES.DAT` (`497, 528, 222, 336, 397`) with proactive predator aggro AI.
- **Dock Placement & Naval Spawning (`aoe-sim`, `main.gd`)**: Accepts coastal land or water clicks, sends builders to beach-adjacent land, and spawns ships on adjacent water with helpful placement toast.
- **Authentic Granary vs Storage Pit & Prerequisites (`aoe-sim`)**: Split dropoffs authentically; `Market`/`WatchTower`/`StoneWall` require completed `Granary`, `Farm` requires `Market`.
- **Organic 5-Sector Starting Resources & Hidden Full-HP Wildlife Bars (`aoe-sim`, `iso_renderer.gd`)**: Randomized angular resource sectors and HP bars only shown when damaged.
- **HQ Intro Video & App Icon (`intro_hq.ogv`, `icon.png`)**: Integrated user-provided enhanced HQ intro video (automatically selected by active theme) and 256×256 icon.
- **UI, Modal Scrim, Chat & TopBar Polish (`main.gd`, `theme_loader.gd`, `audio_manager.gd`)**:
  - Darkened scrim + hidden main menu card eliminate all modal overlap; removed `(LAN / Dedicated Server)` and `↻ Aktualisieren` clutter.
  - Independent Grafik / SFX / Musik / HUD dropdown (`▾`) next to Theme button with `⏮`/`⏯`/`⏭` track controls.
  - Single-click color-coded German Diplomacy buttons (`Verbündet`/`Neutral`/`Feindlich`).
  - Chat removes cheat hints & `?` button, adds Taunt 1–25 live preview + text, auto-hides after 8s, expands to scrollable history on `[Enter]`.
  - Grouped Training Queue chips (`3x Bewohner (64%)`).
  - Hidden `Setup`/`MP` buttons during active MP matches; dedicated SP/MP actions in `Menü ⚙`.
- **Save/Load, Encrypted Persistence & Rich Statistics (`aoe-sim`, `aoe-godot`, `stats_chart.gd`, `main.gd`)**:
  - Local singleplayer Save/Load (`user://saves/*.aoesave`).
  - Encrypted local settings, credentials (optional remember-me), and offline profile stats (`FileAccess.open_encrypted_with_pass`).
  - 3-Tab Post-Game Summary (`Verlaufskurven` interactive chart, `Detaillierte Tabelle` with 4-category scores & Age-up times, `Cheat-Protokoll`) + Server Match History viewer + offline→online idempotent migration & playtime tracking.
- **Multiplayer Bots, Post-Match Lobby Persistence & Admin Web Panel (`aoe-protocol`, `aoe-server`)**:
  - Protocol bumped to `3`; lobbies persist post-match (`ReturnToLobby`) and support host per-slot AI bots (`AddLobbyBot`/`RemoveLobbyBot`).
  - Added `/admin` token-protected SPA + `/api/v1/admin/*` API for kick, ban/unban, password reset (forces change on next login via `must_change_password`), user delete, lobby close, broadcast notice, and match history.
- **Installers & Documentation**:
  - Added Linux installer (`installer/install-linux.sh`), Windows GUI installer (`installer/Install-AoE-Remake.{bat,ps1}`), Inno Setup script (`installer/aoe-remake.iss`).
  - Added `docs/NANO_BANANA_PROMPTS.md` and `docs/ORIGINAL_VS_REMAKE.md`.

## [0.4.1] - 2026-12-20

### Fixed & Improved
- **Multiplayer Server Connection, Lobby Joining & Intuitive 3-Step UI (`aoe-protocol`, `aoe-server`, `aoe-godot`, `main.gd`)**:
  - **Fixed `match already in progress` & `lobby not found` bugs**:
    - `list_lobbies()` now returns only open joinable lobbies (never already-running matches).
    - Server now auto-broadcasts live `LobbyList` updates to all connected clients on login, lobby create, join, leave, start, disconnect, and match end.
    - Fixed self-join bug where clicking Join on your own 1-player lobby deleted the lobby before re-joining.
    - Added ≥2-player start guard so hosts can no longer accidentally start a 1-player match when trying to mark themselves ready.
    - Added automatic zombie-match cleanup in `match_runner.rs` when all human players disconnect/leave.
    - Added optional **`fill_with_ai`** lobby rule so friends can play Co-op (e.g. 2v2 vs AI) on the dedicated server.
  - **Redesigned Multiplayer Panel into a crisp 3-Step Flow**:
    - Step 1: 1-Click `Verbinden & Einloggen` / `Neu registrieren & Verbinden` (remembers server URL & username in `user://mp_prefs.json`).
    - Step 2: Live-updating open lobby browser showing host, map type/size, player count & ID, double-click join, auto-join when 1 open lobby exists, plus inline Lobby Creator.
    - Step 3: Dedicated Lobby Waiting Room with live player list, Civ/Color/Team pickers, separate `Ich bin bereit!` toggle for guests, guarded `Match jetzt starten` button for host, and `Lobby verlassen`.
- **External BYOA `original_assets/` Runtime Loader (`theme_loader.gd`, `audio_manager.gd`, `main.gd`, `export_presets.cfg`)**:
  - Compact clean builds (`Linux`, `Windows`, `Android`) now exclude copyrighted 1997 assets at export time and automatically detect & load an external `original_assets/` folder at runtime:
    - Next to the binary (`./original_assets/` on Windows & Linux)
    - CLI override (`--original-assets=/path/to/dir`)
    - Godot user data dir (`user://original_assets/`)
    - Android USB-accessible app files dir (`/sdcard/Android/data/com.kingjjburger.aoeremake/files/original_assets/`)
  - Loads all 1997 PNG sprites, 5-angle sheets, 4-Age buildings, `TERRAIN.DRS`/`BORDER.DRS` atlases, 68 HUD icons, OGG SFX/taunts/Stephen Rippy CD music tracks, and `video/intro_original.ogv` natively without re-importing or rebuilding binaries.
  - Added clean text resource labels (`H:`, `N:`, `G:`, `S:`, `Bev:`) and hidden empty portrait frame when running without `original_assets/`.

## [0.4.0] - 2026-12-20 (Local Build)

### Fixed & Improved
- **Intro Video Stutter Completely Eliminated (`tools/extract_original_aoe.py`, `intro_original.ogv`)**:
  - Diagnosed FFmpeg `indeo4` B-frame decode-order reversals in `INTRO.AVI` (15-frame GOPs), implemented deterministic display-order GOP reordering (`[0,1,2, 4,5,3, 7,8,6, 10,11,9, blend(9,13), 13,14]`), and re-encoded `intro_original.ogv` at 640×480 15.000 fps with 0 reversals and exact A/V sync.
- **Full 8-Direction Isometric Unit Facing & 7 Contextual Villager Roles (`aoe-sim`, `extract_original_aoe.py`, `iso_renderer.gd`)**:
  - Corrected 2:1 isometric compass facing (`iso_facing_dir`) and upgraded extractor to export all **5 Genie Engine angles** (`S, SW, W, NW, N` + mirrored `SE, E, NE`) across 34 animated sheets (all 17 land units, 5 ships, 3 cheat units, Gazelle, Elephant, and all 7 contextual Villager roles: bare-chested default Stone Age Villager, Builder, Lumberjack, Miner, Forager, Spear-Throwing Hunter, Kneeling Butcher, Farmer).
- **Authentic 1997 Hunting Mechanics (`aoe-sim`, `iso_renderer.gd`)**:
  - Living Gazelles (8 HP) and Elephants (45 HP) render with live HP bars; Villagers hunt them with thrown spears (`ProjectileKind::Spear`), wounded Gazelles flee, provoked Elephants fight back, and meat can only be butchered & carried after the animal is slain.
- **60+ FPS Chunked Terrain Rendering, Authentic 1997 `BORDER.DRS` Transitions & Debug Insights (`F11`)**:
  - Replaced per-tile frame loops with lazy 16×16 GPU-baked terrain chunks and dirty-checked fog chunks + tick-gated snapshot caching (`get_sim_tick()`), cutting draw times to ~1.5–7 ms even on revealed maps.
  - Integrated authentic 1997 `TERRAIN.DRS` 3×3 seamless variations, `BORDER.DRS` curved ocean waves (`20000`), feathered grass-to-sand (`20001`), grass-to-dirt (`20003`), shallows-to-sand (`20004`), real SLP `240` Berry Bushes, and textured 3D hill slopes.
  - Added toggleable Performance/Debug Insights overlay (`F11` or Settings) showing FPS, Frame/Draw/Snapshot ms, chunks, visible entities, sim tick, zoom, and RAM.
- **Original-Inspired Sandstone Icon HUD, 45° Diamond Minimap & Discreet `[Enter]` Chat/Cheats (`main.gd`, `minimap.gd`)**:
  - Redesigned TopBar with real 1997 resource icons (Wood, Food, Gold, Stone, Pop), clear game-speed tooltip (`1.0x/1.5x/2.0x`), and removed the loud TopBar Cheats button in favor of a classic slim `[Enter]` command/chat bar (with optional `?` reference drawer).
  - Redesigned BottomBar with a framed unit/building Portrait + HP bar, 50×50 visual icon buttons for all buildings/units/techs/commands, and an authentic **45° Isometric Diamond Minimap (Raute)**.
- **Exclusive Modals, Scroll/Input Lock, Out-of-Bounds Clamping, Dual World Generator, AI Rebalancing & Zero Godot Errors**:
  - All modals are mutually exclusive; opening any modal or chat bar locks camera zoom/pan/WASD so scrolling past modal limits never zooms the game map.
  - Clicking outside unexplored map borders clamps cleanly to the nearest map edge so units march there and stop at the border.
  - Added selectable **World Generator** (`Original AoE (1997)` vs `Modern (Multi-Noise)`) and **Auto-Farm Rule** (`Auto-Feld erlauben` enforced authoritatively in Skirmish & Multiplayer).
  - Rebalanced all 5 AI difficulties with authentic build-up peace windows (`Easiest` no longer rushes immediately).
  - Enabled `window/subwindows/embed_subwindows=true` and clean `_exit_tree()` teardown, eliminating Godot 4.4 Linux X11 `focus_entered`/`tree_exited` error spam and leak warnings.
- **Enhanced HQ Assets (Nano Banana, 20/47 done, checkpointed in `tools/enhanced_assets_checkpoint.json`)**:
  - Completed 100% of Batch 1 & Batch 2 (`unit_chariot`, `unit_horse_archer`, `unit_fishing_boat`, `unit_trade_boat`, `unit_war_galley`, `unit_trireme`, `unit_transport_ship`) plus `building_town_center_age0`.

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

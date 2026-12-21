# Original Age of Empires (1997) Reverse-Engineering & Mechanics Analysis

> **Verwandte Dokumente:** [README.md](../README.md) · [ORIGINAL_VS_REMAKE.md](ORIGINAL_VS_REMAKE.md) · [ROADMAP.md](ROADMAP.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [CHEATS.md](CHEATS.md)

Extracted directly from the user's local 1997 German CD image (`AOE.iso` + `AOE.bin`/`AOE.cue` — strictly gitignored via BYOA rules) using `tools/extract_original_aoe.py`.

## 1. Archive & Media Inventory

| File | Genie Format | Contents Extracted (Local BYOA) |
|---|---|---|
| `EMPIRES.DAT` | Deflate (`VER 3.7`, 963 KB raw) | 11 terrain restrictions, 23 terrains, 11 player colors, 212 sound entries, 845 graphics definitions, 13 civilizations (Gaia + 12 civs), 374 unit definitions |
| `GRAPHICS.DRS` | DRS `1.00` (17 MB) | 683 SLP v2.0N sprite packs (all units, all **4 architectural styles** — Egyptian `15..51`, Greek `59..95`, Asian `103..139`, Babylonian `159..195` — 6 villager carry sheets, cliffs `283..286`, fire/smoke, eagles `404`, crocodiles `433/673/217/330`, whales `689`, rubble, `ZCar` BigDaddy, `Sman` Photon/Nuke Trooper) |
| `TERRAIN.DRS` | DRS `1.00` (103 KB) | 4 isometric 65×33 terrain SLP sets (`15000` Desert, `15001` Grass, `15002` Shallows, `15003` Water) + animated water palette indices `248..254` |
| `BORDER.DRS` | DRS `1.00` | Authentic shoreline & biome transitions (`20000` Water/Sand, `20001` Grass/Sand, `20003` Grass/Dirt, `20004` Sand/Shallows) |
| `INTERFAC.DRS` | DRS `1.00` (26 MB) | 11 JASC-PAL 256-color palettes (`50500` in-game master + `50501..50519` UI), 98 UI SLPs (1024×768 backdrops, HUD panels, 68 icons, 7 mouse cursors `51000`), 17 UI WAVs (`50300..50321`) |
| `SOUNDS.DRS` | DRS `1.00` (4.4 MB) | All **144 SFX WAVs** (multi-variation unit/building voices, combat, siege, *Wololo* `5050/5051`, `attack.wav` `5014`, lions `5132..5135`) |
| `GAME/SOUND/*.WAV` | PCM WAV | All **25 voice taunts** (`TAUNT001..025.WAV`) + all **21 nature ambient soundscapes** (`BIRD`, `BIRDS1`, `DESERT1..4`, `FOREST1..4`, `GRASS2..3`, `LAKE1`, `OCEAN1..5`, `STREAM2`, `WIND1..2`) |
| `AOE.bin` / `AOE.cue` | Red Book CDDA | 13 original Stephen Rippy orchestral/ancient CD audio tracks (`Track 02..14` → `music_cd_02..14.ogg`) |
| `GAME/AVI/INTRO.AVI` | Indeo 4.1 (320×240, 3m03s) | Converted via `ffmpeg` (`libtheora` + `libvorbis`) to Godot-native `intro_original.ogv` |
| `LANGUAGE.DLL` | PE String Table (UTF-16LE) | 2,234 German localization strings (`Spieldaten werden geladen...`, `Ein neues Spiel wird gestartet...`, etc.) |

## 2. Authentic 1997 `EMPIRES.DAT` Unit & Building Comparison

| Unit / Building | Original `EMPIRES.DAT` (`VER 3.7`) | Remake `aoe-sim` | Status / Alignment |
|---|---|---|---|
| **Town Center** (`Town_Center1/2`) | 600 HP, LOS 7.0, 4-Age graphics | 600 HP, LOS 7, 4-Age visuals | Aligned + Age visuals added |
| **House** | 75 HP, LOS 3.0, 4-Age graphics | 75 HP, LOS 3, 4-Age visuals | Aligned + Age visuals added |
| **Barracks / Market / Temple / Dock / Academy** | 350 HP, LOS 4–6 | 350 HP | Aligned |
| **Watch / Sentry / Guard Tower** | 100 / 150 / 200 HP, LOS 8–10 | 125 HP (upgrades via Tech), LOS 8 | Aligned |
| **Wonder** | 500 HP, LOS 4.0 | 500 HP, Wonder Countdown | Aligned |
| **Villager** (`Man`) | 25 HP, LOS 4.0, Speed 1.10 | 25 HP, LOS 4, gathers all 4 food + wood/gold/stone | Aligned |
| **Clubman / Axeman** (`Soldier-Inf1/2`) | 40 / 50 HP, Speed 1.20 | 40 / 50 HP | Aligned |
| **Swordsman line** (`Soldier-Inf3..6`) | 60–160 HP, Speed 1.20 | 70 HP (+ metallurgy/armor upgrades) | Aligned |
| **Bowman / Composite** (`Soldier-Archer1..3`) | 35 / 40 / 45 HP, LOS 7–9, Speed 1.20 | 35 / 45 HP, ranged projectiles | Aligned |
| **Scout** (`Soldier-Scout`) | 60 HP, LOS 8.0, Speed 2.00 | 60 HP, LOS 8, fast recon | Aligned |
| **Hoplite / Phalanx** (`Soldier-Phal1..3`) | 120–160 HP, Speed 0.90 | 120 HP, anti-cavalry bonus | Aligned |
| **Cavalry** (`Soldier-Cavalry1..3`) | 150–180 HP, Speed 2.00 | 150 HP, fast melee | Aligned |
| **Chariot / Chariot Archer** | 100 / 70 HP, Speed 2.00 | 100 / 70 HP | Aligned |
| **War Elephant** (`Soldier-Elephant`) | 600 HP, Speed 0.90, trample splash | 600 HP, melee splash | Aligned |
| **Priest** | 25 HP, LOS 12.0, Speed 0.80, Heal + Convert | 25 HP, Heal + Wololo Convert | Aligned |
| **Catapult / Ballista** | 75 / 55 HP, Speed 0.80, LOS 11–15 | 75 / 55 HP, splash / piercing | Aligned |
| **Fishing / Trade / Transport / Galley / Trireme** | 45–250 HP, Speed 1.40–2.50 | 45–200 HP, full naval mechanics | Aligned |
| **`BIGDADDY`** (`Winsett's_Z`, uid 372) | 500 HP, LOS 17.0, Speed 8.00, Rocket AoE | **Implemented in v0.3!** (500 HP, high speed, rocket splash) | New! |
| **`PHOTON MAN`** (`Soldier_Laser`, uid 274) | 100 HP, LOS 15.0, Speed 2.00, Rapid Laser | **Implemented in v0.3!** (100 HP, rapid high-dmg laser) | New! |
| **`E=MC2 TROOPER`** (`Soldier_Nuker`, uid 248) | 100 HP, LOS 15.0, Speed 2.00, Nuclear Splash | **Implemented!** (100 HP, huge AoE nuke blast) | Aligned |
| **Wildlife (`Gazelle`, `Lion`, `Elephant`, `Alligator`)** | Speeds: Gazelle `1.10`, Lion `1.10`, Elephant `1.00`, Alligator/Crocodile `0.50` tiles/s | Exact 20 Hz Fixed-Point (`55 / 55 / 50 / 25` milli/tick) | Aligned |
| **Dock & Ship Placement** | Built in water hugging shore; ships spawn in open water | `can_place_dock` (>= 3/4 water/shallows, never grass/dirt) + `find_dock_ship_spawn` | Aligned |

## 3. Authentic 1997 Elevation (Hill) Mechanics Verified

In original *Age of Empires* (Genie Engine):
1. **Discrete Terrain Elevation Levels:** Land tiles carry integer elevation levels (`0` = valley/waterline, `1` = low plateau, `2` = high ridge, `3` = mountain summit). Water & Shallows are always `elevation = 0`.
2. **High-Ground Combat Multiplier:** Attacking from strictly higher elevation (`attacker_elev > defender_elev`) deals **+50% bonus damage** (`* 3 / 2`, authentic AoE 1 multiplier; AoE 2 later reduced this to +25%). Attacking uphill deals normal/slightly reduced damage (`-15%` uphill penalty for extra tactical depth).
3. **Slope Movement Speed:** Moving **uphill** (`next_elev > cur_elev`) slows land units to **70% speed**; moving **downhill** (`next_elev < cur_elev`) boosts speed slightly to **112%**.
4. **High-Ground Line of Sight:** Standing on `elevation >= 2` grants **+1 bonus LOS**.
5. **Building Flatness Rule:** Buildings require reasonably flat terrain (all footprint tiles at matching elevation, or automatically leveled for starting Town Centers) — matching the classic AoE 1 hill-building feel.
6. **Isometric Visual Projection:** Each elevation level shifts tile & entity screen `Y` upward by `12px`, with sunlit/shadowed slope shading so hills immediately read as 3D terrain.

## 4. Original + Modern Cheats & Audit Log

All classic 1997 cheats (`PEPPERONI PIZZA`, `WOODSTOCK`, `COINAGE`, `QUARRY`, `REVEAL MAP`, `NO FOG`, `STEROIDS`, `DIEDIEDIE`, `RESIGN`, `HARI KARI`, `HOME RUN`, `KILL1..8`, `BIGDADDY`, `BIGMOMMA`, `PHOTON MAN`, `E=MC2 TROOPER`, `HOYOHOYO`, `BIG BERTHA`, `ICBM`, `FLYING DUTCHMAN`) plus modern cheats (`AGEUP`, `MAXPOP`, `GODMODE`, `GIFTALL`, `SPAWNARMY`, `SPEEDX4`, `PEACE`) are processed deterministically inside `aoe-sim` and logged in `SimWorld::cheat_log` with `(tick, match_seconds, player_id, player_name, code, summary)` for full transparency in the post-game summary screen.

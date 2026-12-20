# Roadmap — Age of Empires 1 Remake

## Completed Milestones
- [x] **M1–M3**: Deterministic float-free Rust core (`aoe-sim`, `aoe-protocol`, `aoe-net`, `aoe-server`), 2–8 player Lockstep multiplayer, SQLite leaderboard, Docker multi-arch image (`amd64`/`arm64`).
- [x] **M4 (v0.2.0)**: Full AoE 1 + Rise of Rome mechanics (22 units, 17 buildings, 27 techs, 16 civ bonuses, 5-tier AI), 0 A.D. Ancient theme, Minecraft-inspired Multi-Noise & Ridged-River generator (9 map types incl. `Binnenland`, `Hügelland`, `Engpass`), Linux/Windows/Android releases.
- [x] **M5 (v0.3.0 — Local Full-Game Overhaul)**:
  - BYOA Original 1997 ISO/CD extractor (`tools/extract_original_aoe.py`: DRS/SLP, 4-Age buildings, 20 animated sheets, 25 Taunts, 13 CDDA music tracks, `INTRO.AVI` → `.ogv`).
  - 3D-rendered **Hills & Elevation** (slope movement speed, +50% high-ground combat bonus, LOS bonus, flat-ground building rule).
  - Complete **Game Flow**: Skippable Intro Video → Skippable Loading Screen → Main Menu → Match Setup → Live Game → Modern Post-Game Statistics & **Cheat Audit Log**.
  - **Original + Modern Cheats** (incl. `BIGDADDY`, `PHOTON MAN`, `E=MC2 TROOPER`, `HOYOHOYO`, `STEROIDS`, `AGEUP`, `GODMODE`, etc.) with exact per-player timestamped audit trail.
  - Modern QoL HUD (worker count per resource, Auto-Reseed Farms, Settings dialog, Age-evolving buildings) + Nano Banana Enhanced Theme expansion.

## Planned Future Milestones
- [ ] **Enhanced Cinematic Intro Video**: Generate an AI-animated Enhanced intro video (e.g. via Gemini Veo / Omni Flash or Higgsfield once video credits / API key are available) as a modern counterpart to the extracted original 1997 `INTRO.AVI`.
- [ ] **Campaign & Scenario Editor**: Parse original `.CPN`/`.SCN` campaigns from BYOA CDs and add a built-in isometric map & trigger editor.
- [ ] **Unit Upgrade Tiers & Predator Wildlife**: Multi-tier unit upgrades (Short/Broad/Long Swordsman → Legion, Guard/Ballista Tower visuals) + roaming Lions & Crocodiles.
- [ ] **Save & Load Skirmish Matches**: Full deterministic `SimWorld` snapshot save/load slots in singleplayer and multiplayer resume.
- [ ] **Full 4-Civilization Architecture Sets in Enhanced Theme**: Separate Egyptian, Greek, Babylonian, and Asian building sets across all 4 Ages.

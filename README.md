# Age of Empires 1 Remake (1997 Classic & Rise of Rome)

Ein hochperformantes, strikt deterministisches Cross-Platform-RTS-Remake im Geist von **Age of Empires (1997)** und **The Rise of Rome**, aufgebaut auf einem plattformunabhängigen **Rust-Simulationskern** (`20 Hz` Fixed-Point-Lockstep) und einem austauschbaren **Godot 4.4 (Compatibility / OpenGL 3)**-Frontend für **Linux**, **Windows** und **Android**.

---

## Stand der Neuimplementierung

Freie Partien sind spielbar. Der [Abgleich mit der deutschen CD](docs/CLASSIC_PARITY.md) beschreibt die geprüften Regeln, die Bedienung und offene Abweichungen. Die vollständige Übereinstimmung aller Spielmechaniken, Kampagnen und Medien mit dem Original ist noch offen.

Im lokalen Gefecht stehen mit dem Originalpaket 24 Kartenvorlagen, 20 Baupläne und sieben optionale Verhaltensprofile zur Verfügung. Die vorhandene Gegnersteuerung verwendet ausgewählte Vorgaben der CD. [Karten bearbeiten, SCN-Dateien importieren und lokale Pakete bauen](docs/CLASSIC_PARITY.md#karteneditor-und-szenarioimport)

## Highlights & Features

- **Simulationskern für AoE 1 mit Rise-of-Rome-Erweiterungen:**
  - **16 Zivilisationen** mit authentischen Völker-Boni & historischen **Ziv-Techbaum-Einschränkungen** (optional via *Alle Techs* abschaltbar).
  - **34 Einheiten** (25 reguläre Land-/See-Einheiten inkl. *Kamelreiter*, *Elefantenbogenschütze*, *Katapult-Trireme* + **9 klassische Cheat-Einheiten**), **17 Gebäude** & **75 Technologien** inkl. aller Upgrade-Linien (*Kurz-/Breit-/Langschwert → Legionär*, *Schwere Kavallerie → Kataphrakt*, *Sichelstreitwagen*, *Gepanzerter Elefant*, *Phalanx → Zenturio*, *Schweres Katapult*, *Helepolis*, *Juggernaut*, *Späh-/Wach-/Ballistaturm*).
  - **Kampf- & Spielmechaniken** mit übernommenen `EMPIRES.DAT`-Bewegungsgeschwindigkeiten (alle Einheiten & Wildtiere), weiche **3D-Hügelschrägen** (+50 % Bergab-Schaden, +1 Sichtweite), Ballistik-Vorhalte-Zielen, Katapult-Eigenbeschuss, Priester-Glaubensleiste & *Wololo*-Bekehrung, begehbare Gebäude-Trümmer, steuer- & verschiffbare **Antike Artefakte**, **Ruinen-Siegbedingung**, Küsten-Häfen im Wasser & **5 Ziv-spezifische KI-Persönlichkeiten**.
- **BYOA Original-1997-Unterstützung & 4 Live-Themes:**
  - Laufzeit-Umschaltung zwischen **Original AoE (1997 BYOA)**, **0 A.D. Ancient**, **Enhanced HQ** und **Classic Pixel**.
  - Lokaler Extraktor (`tools/extract_original_aoe.py`) für legal erworbene 1997-CD-Images (strikt außerhalb von Git): alle **4 Original-Architekturstile** (*Ägyptisch, Griechisch, Asiatisch, Babylonisch*), **64 animierte 5-Richtungs-Spritesheets** (inkl. aller 6 Dorfbewohner-Trage-Animationen & Baumstümpfe), GPU-Wasseranimation & 8×10-PAL-50500-Spielerfarben-Shader, alle **161 SFX**, **21 Natur-Ambient-Soundscapes**, **25 Sprach-Taunts**, **13 CD-Audio-Tracks**, HUD-Icons und **95 Forschungssymbole**, **7 Mauszeiger** & **Original-Intro**.
- **RTS-Komfort & Multiplayer:**
  - **2–8-Spieler-Lockstep-Multiplayer** mit Blake3-Desync-Prüfung, SQLite-Rangliste, Match-Historie & **Web-Admin-Panel (`/admin`)**.
  - **Client-Replay-Player** (freie Beobachter-Sicht, 1x–8x Vorspulen), **„Unter Angriff!“-Alarm + `Leertaste`-Sprung**, **Signal-Flares (`Alt+F` / `Alt+Klick` auf Minimap)**, **Verbündeten-Sicht (*Schrift*)**, **Steuerungsgruppen (`Strg+1..9` / Doppel-Druck)**, **HUD-Zoom**, **Rot-Grün-Schwäche-Modus**, frei belegbare Tasten, **Musik-Playlist** & **GitHub-Auto-Updater**.
  - **Pakete & Installer:** Windows `.msi` & Portable `.zip`, Linux `AppImage`, `Flatpak` & Installer, Android `.apk`, Multi-Arch-Docker-Image (`amd64`/`arm64`).

---

## Dokumentation

| Dokument | Inhalt |
|---|---|
| [docs/ROR_GAP.md](docs/ROR_GAP.md) | Rise of Rome im Code, offene Unterschiede und Bedienung von Auswahl, Warteschlange und Ereignisnavigation |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Crate-Architektur, strikte Entkopplung (Rust-Core ↔ Godot-Frontend), Lockstep-Datenfluss & Server-Aufbau |
| [docs/ORIGINAL_VS_REMAKE.md](docs/ORIGINAL_VS_REMAKE.md) | Vollständiger Vergleich **Original Age of Empires (1997 / RoR) vs. Remake** (Features, Modernisierungen & Vision) |
| [docs/ORIGINAL_AOE_ANALYSIS.md](docs/ORIGINAL_AOE_ANALYSIS.md) | Technische Reverse-Engineering-Analyse von `EMPIRES.DAT`, `GRAPHICS.DRS`, `TERRAIN.DRS`, `BORDER.DRS`, `INTERFAC.DRS` & `SOUNDS.DRS` |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Abgeschlossene Meilensteine (**M1–M5, P1, P2, P4**) und Zukunfts-Vision (**P3**: Kampagnen & Szenario-Editor) |
| [docs/CHEATS.md](docs/CHEATS.md) | Alle Original-1997-, Rise-of-Rome- & Remake-Cheats sowie sämtliche **25 Sprach-Taunts** |
| [docs/NANO_BANANA_PROMPTS.md](docs/NANO_BANANA_PROMPTS.md) | Prompt-Sammlung für das optionale *Enhanced HQ*-Grafikpaket |

---

## Projektstruktur

```text
aoe-remake/
├── Cargo.toml                  # Rust Workspace Root
├── Dockerfile                  # Multi-Stage-Container für aoe-server (amd64/arm64)
├── docker-compose.yml          # Portainer-ready Deployment mit persistentem SQLite- & Replay-Volume
├── crates/
│   ├── aoe-sim/                # 100 % deterministische RTS-Simulation (Fixed-Point, BTreeMap, Blake3)
│   ├── aoe-protocol/           # Geteilte Wire-Typen (Auth, Lobby, Lockstep Commands, TurnBundles)
│   ├── aoe-assets/             # AssetProvider & ThemePack-Abstraktion (DummyPixelProvider + BYOA)
│   ├── aoe-net/                # Wiederverwendbarer WebSocket- & LockstepBuffer-Client
│   ├── aoe-server/             # Dedizierter Multiplayer-Server (Axum, Argon2id, SQLite, /admin)
│   └── aoe-godot/              # Dünne godot-rust (gdext) GDExtension-Brücke für Godot 4.4
├── godot-client/               # Godot 4.4 Client (IsoRenderer, ThemeLoader, AudioManager, Minimap, UI)
├── tools/
│   └── extract_original_aoe.py # Lokaler BYOA-1997-CD-Extraktor (DRS/SLP/WAV/CDDA/AVI -> PNG/OGG/OGV)
└── docs/                       # Vollständige Architektur-, Vergleichs-, Cheat- & Roadmap-Dokumentation
```

---

## Schnellstart (Lokal & Server)

### 1. Rust-Tests ausführen
```bash
cargo test --workspace
```

### 2. GDExtension bauen & Godot-Client lokal starten
```bash
cargo build -p aoe-godot && godot --path godot-client
```

### 3. Optional: Original-1997-CD-Assets lokal extrahieren (BYOA)
Lege dein lokal entpacktes 1997-CD-Image unter `assets/original/cd_extract/` (plus optional `AOE/AOE.bin` & `AOE/AOE.cue` für CD-Audio) ab — diese Pfade sind strikt per `.gitignore` geschützt — und führe aus:
```bash
python3 tools/extract_original_aoe.py
```

Mit einem aktuellen Originalpaket stehen im lokalen Gefecht 24 Kartenvorlagen, ein Karteneditor und die volksspezifischen Baupläne der CD zur Wahl. Die bisherige Gegnersteuerung bleibt auswählbar. Bei einem vorhandenen Paket lassen sich die Vorlagen über `python3 tools/extract_classic.py` und die Animationen über `python3 tools/extract_original_aoe.py --sheets-only` aktualisieren. Details und Grenzen beschreibt [der CD-Abgleich](docs/CLASSIC_PARITY.md).

### 4. Dedizierten Multiplayer-Server starten
```bash
AOE_BIND_ADDR=0.0.0.0:7777 AOE_DB_PATH=./data/aoe.db AOE_REPLAY_DIR=./data/replays cargo run -p aoe-server
```

### 5. Deployment per Docker / Portainer
```bash
docker compose up -d
```

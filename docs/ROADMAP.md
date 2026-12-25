# Roadmap — Age of Empires 1 Remake

> **Verwandte Dokumente:** [README.md](../README.md) · [ORIGINAL_VS_REMAKE.md](ORIGINAL_VS_REMAKE.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [ORIGINAL_AOE_ANALYSIS.md](ORIGINAL_AOE_ANALYSIS.md) · [CHEATS.md](CHEATS.md)

## Completed Milestones
- [x] **M1–M3**: Deterministischer Fixed-Point-Rust-Kern (`aoe-sim`, `aoe-protocol`, `aoe-net`, `aoe-server`), 2–8-Spieler-Lockstep-Multiplayer, SQLite-Rangliste, Multi-Arch-Docker-Image (`amd64`/`arm64`).
- [x] **M4 (v0.2.0)**: AoE 1 + Rise of Rome Kernmechaniken (22 Einheiten, 17 Gebäude, 27 Techs, 16 Ziv-Boni, 5-Stufen-KI), 0 A.D. Ancient Theme, Multi-Noise- & Ridged-River-Generator (9 Kartentypen inkl. *Binnenland*, *Hügelland*, *Engpass*), Linux/Windows/Android-Releases.
- [x] **M5 (v0.3.0–v0.5.0 — Vollständiges 1997-BYOA- & UI-Overhaul)**:
  - Vollständiger BYOA-1997-CD-Extraktor (`tools/extract_original_aoe.py`: alle 161 SFX aus `SOUNDS.DRS` & `INTERFAC.DRS`, 25 Taunts, 13 CD-Audio-Tracks, `INTRO.AVI`, 50 5-Richtungs-Spritesheets inkl. aller 6 Dorfbewohner-Trage-Animationen & Baumstümpfe, GPU-Wasseranimation & 8×10 PAL-50500-Spielerfarben-Shader, 68 HUD-Icons, 7 Mauszeiger).
  - Authentische `EMPIRES.DAT`-Bewegungsgeschwindigkeiten für alle 31 Einheiten & das steuer-/verschiffbare Antike Artefakt.
  - Kontinuierliche, weiche 3D-Hügelschrägen mit Höhenvorteil (+50 % Bergab-Bonus) und leckfreiem Fog of War.
  - Vollständiger Spielfluss (Intro → Ladebildschirm → Hauptmenü → Setup/MP-Lobby → Gefecht → Statistik-Verlaufskurven & Cheat-Protokoll), Save/Load, frei belegbare Tasten, HUD-Zoom, Rot-Grün-Schwäche-Modus, Musik-Playlist, GitHub-Updater, Windows `.msi`, Linux `AppImage` + `Flatpak`.

---

## Aktive Roadmap (Reihenfolge: P1 → P2 → P4)

### Phase P1 — Kern-Gameplay, Einheiten-Upgrades & Ziv-Tiefe
- [x] **Echte Einheiten-Upgrade-Linien & fehlende Original-Einheiten:**
  - Kaserne: *Kurzschwert → Breitschwert → Langschwert → Legionär*
  - Schießanlage: *Verbesserter Bogenschütze*, *Elefantenbogenschütze*, *Schwerer Ber. Bogenschütze*
  - Stall: *Schwere Kavallerie → Kataphrakt*, *Kamelreiter* (Anti-Kavallerie), *Sichelstreitwagen*, *Gepanzerter Elefant*
  - Akademie: *Hoplit → Phalanx → Zenturio*
  - Belagerung: *Steinschleuder → Katapult → Schweres Katapult*, *Balliste → Helepolis*
  - Hafen: *Kundschafterschiff*, *Fischereischiff*, *Handelsschiff*, *Schwerer Transporter* (10 Plätze), *Katapult-Trireme → Juggernaut*
  - Türme & Mauern: *Spähturm (Sentry Tower)* + echte Stufen-Upgrades & visuelle Stufen
- [x] **Fehlende Original-Technologien (~22 Techs):**
  - Tempel (*Astrologie*, *Polytheismus*, *Jenseits/Afterlife*, *Fanatismus*, *Dschihad*, *Märtyrertum*)
  - Regierungszentrum (*Adel/Nobility*, *Alchemie*, *Ballistik*, *Aristokratie*, *Belagerungskunst/Siegecraft*, *Logistik*)
  - Marktplatz (*Bewässerung/Irrigation*, *Handwerkskunst/Craftsmanship*) & Lagergrube (*Turmschild*)
- [x] **Zivilisations-Techbaum-Einschränkungen:** Authentische Ziv-Sperren aktivieren (abschaltbar via `full_tech_tree`).
- [x] **Original-Kampf- & Spielmechaniken:** Ballistik-Vorhalte-Zielen & Ausweichen, Katapult-Eigenbeschuss (Friendly Fire), Priester-Glaubensleiste (Faith), Ruinen-Siegbedingung (`Artifact_Ruins`), 2-Gebäude-Zeitalter-Voraussetzung, Dorfbewohner-Gegenwehr & Gebäude-Trümmerfelder (`Rubble`).

### Phase P2 — Optik, 4 Architekturstile & Lebendige Atmosphäre
- [x] **Alle 4 Original-1997-Architekturstile (`GRAPHICS.DRS`):** Separate Gebäudesets (inkl. Weltwunder) für **Ägyptisch**, **Griechisch**, **Babylonisch** und **Asiatisch** je nach gewählter Zivilisation.
- [x] **Natur, Gelände & Tierwelt:** Unpassierbare **Klippen** (`Cliffs`), **Tiefwasser** vs. Küstenwasser, biom-spezifische Baumarten (Palmen, Kiefern, Eichen), **Krokodile**, **Wale** und fliegende Vögel.
- [x] **Original-Umgebungs-Soundscape (`GAME/SOUND/`):** Die 19+ originalen Natur-Ambient-WAVs (Vögel, Wind, Wald, Wüste, Meer, Bach) kamerapositionsabhängig abspielen.
- [x] **Ziv-spezifische KI-Persönlichkeiten:** Unterschiedliche Strategie-Profile (z. B. Streitwagen-Rush, Hopliten-Push, Bogenschützen, Kavallerie-Raid, Infanterie-Legion, Marine/Transporter).

### Phase P4 — RTS-Komfort, Feedback & Feinschliff
- [x] **Dynamische Gebäude-Brände & Rauch:** Beschädigte Gebäude zeigen automatisch `fx_fire_small/med/large/xl` & `fx_smoke` je nach HP-Zustand.
- [x] **Verbündeten-Sicht teilen (*Schrift / Writing*):** Live-Fog-of-War-Teilung mit Verbündeten nach Erforschung von *Schrift*.
- [x] **„Unter Angriff!“-Alarm & `Leertaste`-Sprung:** Automatisches `attack.wav`-Alarmsignal, Minimap-Ping und Kamerasprung per `Leertaste` zum letzten Ereignis.
- [x] **Minimap-Signal-Flares (`Flare`):** Team-Pings auf Karte & Minimap für Verbündete.
- [x] **Steuerungsgruppen (`Strg+1..9` / `1..9`):** Gruppen belegen, auswählen und per Doppel-Druck zentrieren.
- [x] **Client-Replay-Player:** Abspielen gespeicherter Lockstep-Replays inkl. Vorspulen & freier Beobachter-Sicht.
- [x] **Ziv-Techbaum-Sperranzeige:** Gesperrte Einheiten/Techs der gewählten Zivilisation direkt im visuellen Technologiebaum markieren.

---

## Vision (Spätere Ausbaustufe)

### Vision P3 — Einzelspieler-Kampagnen & Szenario-Editor
- [x] Die 24 Mehrspieler-Szenarien der Basis-CD sind als Vorlagen für freie lokale Gefechte verfügbar.
- [x] Isometrischer Karteneditor mit Geländepinseln, Rohstoffen, Rückgängig-Funktion, lokalen Kopien, fünf zusätzlichen Siegzielen und SCN-Export. [Prüfumfang](CLASSIC_PARITY.md)
- [x] Startobjekte versetzen und beim Export erhalten. Lokale SCN-Dateien der Version 1.11 in drei Kartengrößen per Werkzeug importieren.
- [x] 20 Baupläne, sieben Verhaltensprofile und Stadtgrundriss der Basis-CD für die vorhandene Gegnersteuerung einlesen.
- [x] Eigene Szenarioregeln mit Spielerwahl, zehn Bedingungen, Schwellenwerten, Rohstoffbonus oder Teamsieg und Speicherung in Spielständen und Replays.
- [ ] Verkettete Ereignisse, weitere Szenarioformate, vollständige Auswertung der KI-Vorgaben und Kompatibilitätstests mit der Original-EXE.
- [ ] Kampagnen, Missionsfilme und Helden bleiben vorerst ausgeklammert.
- [ ] **Enhanced Cinematic Intro Video:** KI-generiertes modernes Gegenstück zum originalen 1997-Intro.

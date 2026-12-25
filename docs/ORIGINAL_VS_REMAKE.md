# Age of Empires (1997 / Rise of Rome) vs. AoE 1 Remake (v0.5.0)

Vollständiger Überblick darüber, **was originalgetreu nachgebildet wurde**, **was gezielt modernisiert/verbessert wurde** und **welche Vision-Bausteine (P3) bewusst für später vorgemerkt sind**.

> **Verwandte Dokumente:** [README.md](../README.md) · [ROADMAP.md](ROADMAP.md) · [ORIGINAL_AOE_ANALYSIS.md](ORIGINAL_AOE_ANALYSIS.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [CHEATS.md](CHEATS.md)

---

## 1. Originalgetreu implementiert (1997 Classic & Rise of Rome)

| Bereich | Status im Remake |
|---|---|
| **Völker & Ziv-Techbäume** | Alle **16 Zivilisationen** mit ihren historischen Boni **und** authentischen Ziv-Techbaum-Einschränkungen (im visuellen Technologiebaum markiert; optional per *Alle Techs* freischaltbar) |
| **Zeitalter & 4 Architekturstile** | Alle **4 Zeitalter** (Stein-, Werkzeug-, Bronze-, Eisenzeit) + Post-Eisenzeit; 2-Gebäude-Zeitalter-Voraussetzung; alle **4 originalen 1997-Architekturstile** (**Ägyptisch, Griechisch, Asiatisch, Babylonisch**) inkl. Weltwundern aus `GRAPHICS.DRS` |
| **Einheiten & Upgrade-Linien** | **25 reguläre Land- & Marineeinheiten** (inkl. *Kamelreiter*, *Elefantenbogenschütze*, *Katapult-Trireme*) + **9 klassische Cheat-Einheiten** + vollständige Upgrade-Linien (*Breit-/Langschwert/Legionär*, *Verb. Bogenschütze*, *Schwere Kavallerie/Kataphrakt*, *Sichelstreitwagen*, *Gepanzerter Elefant*, *Phalanx/Zenturio*, *Schweres Katapult*, *Helepolis*, *Schwerer Ber. Bogenschütze*, *Fischerei-/Handelsschiff*, *Schwerer Transporter* [10 Plätze], *Juggernaut*) |
| **Gebäude, Häfen & Trümmer** | Alle **17 Gebäude** inkl. Original-Ketten (Kornspeicher → Marktplatz → Feld; Kornspeicher → Mauer/Turm), korrekter Abgabe-Regeln, **Hafen-Platzierung im Wasser** mit Freiwasser-Schiffsspawn, dynamischen **Gebäude-Bränden & Rauch** (`fire_small/med/large/xl`, `smoke`) sowie begehbaren **Trümmerfeldern** (`rubble_1x1/2x2/3x3`) |
| **60 Technologien** | Alle Lagergrube-, Marktplatz-, Kornspeicher-, Tempel- (*Astrologie, Polytheismus, Jenseits, Fanatismus, Dschihad, Märtyrertum*), Regierungszentrum- (*Adel, Alchemie, Ballistik, Aristokratie, Belagerungskunst, Logistik, Schrift, Architektur, Ingenieurwesen*) & Einheiten-Upgrade-Techs |
| **Kampf- & Spielmechaniken** | Exakte `EMPIRES.DAT`-Bewegungsgeschwindigkeiten für alle 34 Einheiten + Wildtiere, **Ballistik-Vorhalte-Zielen**, **Katapult-Eigenbeschuss (Friendly Fire)**, **Priester-Glaubensleiste (0–100 %)** & *Wololo*-Bekehrung, **Dorfbewohner-Gegenwehr**, **Verbündeten-Sicht (*Schrift*)**, steuer- & verschiffbare **Antike Artefakte** (5-Artefakt-Sieg), **Ruinen-Siegbedingung** & **Weltwunder-Countdown (2000 Jahre)** |
| **Gelände, Hügel & Natur** | Kontinuierliche weiche **3D-Hügelschrägen** (+50 % Bergab-Schaden, Bergauf-Verlangsamung, +1 Sichtweite), unpassierbare **Klippen**, **Tiefwasser** vs. Küstenwasser, biom-spezifische Bäume (Eichen, Palmen, Kiefern) & **Baumstümpfe**, **Gazellen**, **Elefanten**, **Löwen**, **Krokodile**, **Wale** und fliegende **Adler** |
| **Audio, SFX & Musik (1997)** | Alle **161 Original-SFX** (`SOUNDS.DRS` + `INTERFAC.DRS`) mit authentischen Multi-Variations-Pools & **Viewport-begrenztem Fokus** (wie im Original: Welt-SFX nur im Kamerabereich, globale Alarme überall), **„Unter Angriff!“-Alarm (`attack.wav`) + `Leertaste`-Sprung**, **21 Natur-Ambient-Soundscapes (`GAME/SOUND/`)**, **25 Sprach-Taunts** & **13 Red-Book-CD-Audio-Tracks** |
| **BYOA Original-Grafik & FX** | 54 animierte 5-Richtungs-Spritesheets (inkl. aller 6 Dorfbewohner-Trage-Animationen hin vs. zurück!), GPU-Wasser-Palettenanimation, 8×10-PAL-50500-Spielerfarben-Shader, 68 HUD-Icons, 7 Mauszeiger, Signal-Flares & Original-Intro (`INTRO.AVI` → `intro_original.ogv`) |

---

## 2. Gezielt modernisiert & verbessert (QoL / Technik / UX)

- **Deterministischer Rust-Core (20 Hz):** Plattformunabhängiger Fixed-Point-Lockstep (Linux, Windows, Android) mit Blake3-Desync-Prüfung und 36 automatisierten Unit- & Multiplayer-E2E-Tests.
- **Chunked GPU-Terrain-Renderer:** 16×16-Chunks, nahtloser Fog of War (null Lecks, null 1px-Gitterlinien), frei skalierbare Kamera & `F11`-Debug-Insights.
- **Zweiter Weltgenerator (`ModernNoise`):** Multi-Noise-Biome, gewundene Flüsse und organische Inseln/Pässe zusätzlich zum Original-1997-Generator.
- **RTS-Komfort:** Optionale Auto-Feld-Nachsaat (`Auto-Reseed`), gruppierte Ausbildungs-Warteschlange mit 100 % Erstattung, Steuerungsgruppen (`Strg+1..9` / Doppel-Druck), Signal-Flares (`Alt+F` / `Alt+Klick` auf Minimap), **Client-Replay-Player** (1x–8x, freie Beobachter-Sicht), frei belegbare Tasten, HUD-Zoom & **Rot-Grün-Schwäche-Modus**.
- **Audio & Themes:** Getrennte Live-Auswahl für Grafik, SFX, Musik-Playlist (1997 + Pixel + 0 A.D. frei mischbar) und HUD-Stil.
- **Multiplayer, Statistik & Admin:** 2–8-Spieler-Lobby mit KI-Bots, interaktive Statistik-Verlaufskurven & 13-Spalten-Tabelle, Cheat-Audit-Log, **Web-Admin-Panel (`/admin`)**, verschlüsselte lokale Persistenz, GitHub-Auto-Updater sowie Installer (`.msi`, `AppImage`, `Flatpak`, `.apk`, Docker).

---

## 3. Bewusste Vision (Spätere Ausbaustufe — P3)

1. **Einzelspieler-Kampagnen** bleiben vorerst ausgeklammert. Die 24 Mehrspieler-Karten der deutschen Basis-CD stehen als Vorlagen für lokale Gefechte zur Verfügung.
2. **Szenario-Editor** unterstützt die Bearbeitung dieser Vorlagen, versetzbare Startobjekte, fünf zusätzliche Siegziele, eigene Regeln, lokale Kopien und den SCN-Export. Ein frei programmierbarer Trigger-Editor und die vollständige Kompatibilitätsprüfung stehen noch aus. Siehe [CD-Abgleich](CLASSIC_PARITY.md).
3. **Enhanced-HQ-Ergänzungen & Android Release-Signing:** Optionale zusätzliche HQ-Gebäude-Sprites ([NANO_BANANA_PROMPTS.md](NANO_BANANA_PROMPTS.md)) & produktives Android-Store-Signing.

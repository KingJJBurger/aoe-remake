# Age of Empires (1997 / Rise of Rome) vs. AoE 1 Remake (v0.5.0)

Kompakter Überblick darüber, **was originalgetreu nachgebildet wurde**, **was gezielt modernisiert/verbessert wurde** und **welche Original-Features noch offen sind**.

---

## 1. Originalgetreu (1997 Classic & Rise of Rome)

| Bereich | Status im Remake |
| --- | --- |
| **Völker & Boni** | Alle **16 Zivilisationen** (Griechen, Römer, Ägypter, Babylonier, Assyrer, Minoer, Hethiter, Phönizier, Sumerer, Perser, Shang, Yamato, Choson, Makedonen, Karthager, Palmyra) mit ihren Boni |
| **Zeitalter** | Alle **4 Zeitalter** (Stein-, Werkzeug-, Bronze-, Eisenzeit) + Post-Eisenzeit; Gebäude verändern ihr Aussehen sichtbar pro Zeitalter |
| **Einheiten** | **22 Land- & Marineeinheiten** (inkl. Streitwagen, Elefanten, Hoplit, Priester, Katapult, Ballista, 5 Schiffe) + **3 Cheat-Einheiten** (`BIGDADDY`, `PHOTON MAN`, `E=MC2 TROOPER`) |
| **Gebäude & Tech-Tree-Ketten** | Alle **17 Gebäude** (inkl. Küsten-Hafen). **Original-Ketten:** Kornspeicher → Marktplatz → Feld; Kornspeicher → Mauer/Turm. **Abgabe:** Kornspeicher (Beeren/Feld), Lagergrube (Holz/Gold/Stein/Jagd/Fisch), Dorfzentrum (alles) |
| **Bau- & Siegzeiten** | Originale Verhältnisse (Mauer 7s, Haus 20s, Kaserne 30s, Dorfzentrum/Turm 60s, Weltwunder 750s solo). Multi-Builder-Tempo (+50% pro weiterem Arbeiter). **2000 Jahre (10 Min)** Countdown für Weltwunder **und** nur wenn **alle 5 Artefakte** gleichzeitig gehalten werden! |
| **Jagd & Wildtiere** | Gazellen (fliehen, 8 HP), Elefanten (wehren sich, 45 HP), **Löwen** (greifen proaktiv an, 25 HP, kein Fleisch). Dorfbewohner werfen erst Speere; geschlachtet wird erst nach dem Tod |
| **3D-Hügel** | Langsamer bergauf, schneller bergab, **+50% Bergab-Schadensbonus**, +1 Sichtweite, flaches Bau-Grundstücksgebot |
| **Holzfäller & Arbeiterkette** | Holzfäller roden zusammenhängende Wälder automatisch weiter; Bauarbeiter ketten Bauaufträge (`Shift`-Queue + automatisches Weiterbauen naheliegender Baustellen) |
| **Weltgenerator (Original-Modus)** | Auswählbarer Original-1997-Generator mit Strandrändern, runden Wäldern und `BORDER.DRS`-Übergängen; organisch gemischte Start-Ressourcen ohne starres Muster |
| **Cheats & Sprach-Taunts** | Alle klassischen 1997-Cheats + alle **25 Sprach-Taunts** inkl. Chat-Transkript & Vorschau |
| **BYOA Original-Assets** | Externer `original_assets/`-Ordner schaltet automatisch 1997-SLPs (5 Blickwinkel = 8 Richtungen), 7 Dorfbewohner-Rollen, Terrain-/Border-Atlanten, 68 HUD-Icons, SFX, 13 CD-Tracks und Original-Intro frei |

---

## 2. Modernisiert & Verbessert (QoL / Technik / UX)

- **Deterministischer Rust-Core (20 Hz):** Bit-exakter Lockstep mit Blake3-Desync-Prüfung, plattformunabhängig für Linux, Windows & Android.
- **Chunked GPU-Terrain-Renderer + `F11` Insights:** 16×16 gebackene Chunks, Dirty-Checked Fog-of-War, animierte Wasserwellen & Live-FPS-/Speicher-Overlay.
- **Weiche Einheiten-Separation:** Verhindert unsichtbares Aufeinanderstehen ohne Hängenbleiben beim Marschieren.
- **Zweiter Weltgenerator (`ModernNoise`):** Minecraft-inspirierte Multi-Noise-Biome, gewundene Flüsse und organische Inseln/Pässe.
- **Optionale Auto-Feld-Regel (Auto-Reseed):** Im Einzel- und Mehrspieler pro Match ein- oder abschaltbar.
- **Gruppierte Ausbildungswarteschlange & Lokales Speichern/Laden:** Stapelanzeige (`3x Bewohner`) mit Klick-Storno (100% Rückerstattung); lokale Spielstände speicherbar.
- **Moderne Cheats & Cheat-Protokoll:** Zusätzliche Spaß-/Test-Cheats + vollständiges Audit-Log mit Zeitstempel in der Endabrechnung (oder Fair-Play-Abzeichen).
- **Statistik-Verlaufskurven & Match-Historie:** Interaktive Mehrspieler-Kurven (Gesamt, Wirtschaft, Militär, Tech, Bevölkerung, Ressourcen), 4-Kategorien-Punkte, Zeitalter-Zeiten & dauerhafter Server-Verlauf + Offline-Spielzeit-Migration.
- **Getrennte Theme-/Audio-/Musik-/HUD-Steuerung:** Dropdown direkt neben dem Theme-Button mit Titelwechsel (`⏮ ⏯ ⏭`).
- **Multiplayer-Lobby & Server Admin Panel (`/admin`):** 3-Schritte-Flow, Live-Lobby-Updates, Bots pro Slot wählbar, Verbleib in der Lobby nach Spielende, **Web-Admin-Interface** (Kicken, Bannen, Passwort-Reset mit Wechselzwang, Löschen, Systemmeldungen).
- **Verschlüsselte lokale Persistenz & Installer:** Zugangsdaten, Einstellungen und Offline-Statistiken lokal verschlüsselt gespeichert; saubere User-/Global-Installer (Linux & Windows) + Portable ZIP + Android APK.
- **HQ-Intro-Video:** Eigenes generiertes HQ-Intro (`intro_hq.ogv`) für den Nicht-Original-Modus.

---

## 3. Noch nicht aus dem Original implementiert (Offene Roadmap)

1. **Kampagnen & Szenario-Editor:** Historische Kampagnen (Ägypten, Griechenland, Babylon, Yamato, Rom) sowie eigener Karten-/Trigger-Editor fehlen noch.
2. **4 unterschiedliche Baustile pro Gebäude:** Im Original besitzen Ägypten/Griechenland/Babylon/Asien jeweils eigene Gebäude-Grafiken; aktuell nutzt jedes Volk dasselbe 4-Zeitalter-Set pro Theme.
3. **Alle Einheiten-Upgrade-Stufen (Namen/Grafiken):** z. B. *Broad/Long/Legion Swordsman*, *Heavy Cavalry/Cataphract*, *Helepolis*, *Fire Galley*, *Catapult Trireme / Juggernaught*, *Camel Rider* und *Armored Elephant*.
4. **Ruinen-Siegbedingung:** Im Original zählen sowohl Artefakte als auch Ruinen (separat); aktuell ist der 5-Artefakt-Sieg implementiert.
5. **Land-Handelskarren & Mauertore:** Im Remake läuft Handel über Marktplatz-Tausch & Hafen-Handelsboote.
6. **Vollständiger Tempel-/Akademie-/Hafen-Techbaum:** Einige Spezial-Techs (*Fanaticism*, *Afterlife*, *Astrology*, *Aristocracy*, *Ballistics*, *Alchemy*, *Martyrdom*, *Zealotry*, *Jihad*, *Logistics*, *Phalanx*, *Centurion*, *Towers/Walls*-Upgrades im vollen Umfang) sind noch vereinfacht.
7. **KI-Diplomatie & Chat-Antworten:** KI reagiert noch nicht mit eigenen Tribut-Forderungen oder diplomatischen Nachrichten im Chat.
8. **Räumliches Stereo-Audio & Umgebungsgeräusche:** Aktuell globale SFX mit Cooldown statt 2D-Panorama/Zoom-Abstand.
9. **27 fehlende Enhanced-HQ-Gebäude-Sprites + Löwe:** Prompts liegen bereit in [NANO_BANANA_PROMPTS.md](NANO_BANANA_PROMPTS.md).
10. **Android Release-Signing & Store-Build:** Lokal wird aktuell mit Debug-Keystore signiert.

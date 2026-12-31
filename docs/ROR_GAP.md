# Rise of Rome – Abgleich mit dem Projekt

Ausgangsstand `3c1e5a3`. Maßstab ist die lokale Projektvorlage `ROR_Upgrade.md`, Abschnitte 1–7 (1998/99). Die Demo und die Neuauflagen aus Abschnitt 8 sind ausgeklammert. Der Abgleich prüft den Code gegen die Vorgaben im Dokument. Die historischen Zahlen wurden nicht unabhängig verifiziert.

**Schalterregel** — Die Bedienung gilt in jeder Partie. `ror_techs` steuert Erweiterungsinhalte. „Alle Technologien“ hebt Volksbeschränkungen auf, ohne abgeschaltete Inhalte freizugeben. Bestehende Komfortfunktionen wie die Schaltfläche für freie Arbeiter bleiben erhalten.

## Umgesetzt im ersten Schritt

| Funktion | Bedienung und Grenzen |
|---|---|
| Doppelklick und Doppeltippen | Wählt eigene Einheiten desselben Typs im sichtbaren Kartenausschnitt. Maßgeblich ist der projizierte Standort der Einheit. Obere und untere HUD-Leisten sowie Touch-Leisten sind ausgenommen. Ein gezogener Rahmen bleibt eine Bereichsauswahl. |
| Warteschlange | Wiederholte Klicks auf das Ausbildungssymbol reihen weitere Einheiten ein. Die Zahl am Symbol umfasst den laufenden Auftrag und alle wartenden. Der Tooltip trennt beide Werte. Der Fortschritt steht beim Gebäude. Die separate Stopptaste storniert den letzten Auftrag mit voller Erstattung. |
| Belegung | Ein Einheitentyp je Gebäude, keine gleichzeitige Forschung oder Altersstufe im selben Gebäude. Das ist die hier gewählte Auslegung der Mischbeschränkung. Bezahlung und Platzreservierung erfolgen bei Annahme. Bei drei Dorfbewohnern und vier Wohnplätzen ist zunächst nur ein Auftrag möglich. Logistik nutzt jetzt auch den letzten halben Platz. |
| Ereignisnavigation | Pos1 durchläuft bis zu acht jüngste Meldungsorte. Direkt aufeinanderfolgende Meldungen am gleichen Ort belegen einen Eintrag. Leertaste springt weiterhin zum neuesten Ort. Punkt und HUD berücksichtigen auch freie Fischerboote. |
| Erweiterung | Schleuderer und Kamelreiter sind bei abgeschaltetem RoR in der Ausbildung und für die KI gesperrt. Der Start nach der Eisenzeit berücksichtigt die Inhaltsfilter auch mit vollem Baum. Turmschild zählt zu RoR und ist seit RoR-2 regulär erforschbar. |

Die Prüfung der Ausbildung liegt gemeinsam für Godot und Simulation in `SimWorld::training_status`. Die geänderten Spielregeln erfordern denselben Stand bei Server und Clients. Gemischte Warteschlangen aus älteren Spielständen werden weiter abgearbeitet. Ältere Replays mit nun gesperrten Aufträgen können abweichen.

**Tests** — `crates/aoe-sim/src/tests/economy.rs` prüft Kosten, Serienausbildung, Erstattung, Speicherstand, unabhängige Gebäude, Logistik und Inhaltsfilter. `tools/smoke_controls.gd` prüft die Auswahl über Eingabeereignisse, zwei Klicks an derselben HUD-Position, Zähler, Abbruch und Navigation. Für beide Layouts mit und ohne `--no-ror` ausführen.

```sh
cargo build -p aoe-godot
godot --headless --path godot-client --script ../tools/smoke_controls.gd -- --skip-intro --desktop
godot --headless --path godot-client --script ../tools/smoke_controls.gd -- --skip-intro --touch --no-ror
```

## RoR-2 und RoR-3 – aktueller Stand

Zielwerte aus der Projektvorlage für 1999. Die Tabellen weiter unten beschreiben den Ausgangsstand. Wo die Vorlage keine Werte nennt, gelten die nachstehenden Annahmen.

| Bereich | Umgesetzt |
|---|---|
| Schleuderer | 40 Nahrung, 10 Stein, 25 LP, Angriff 2, Reichweite 4, Geschossrüstung 2. Laut [RoR-Änderungshistorie](https://ageofempires.fandom.com/wiki/Slinger_(Age_of_Empires)#Changelog) +2 gegen Bogenschützen und +7 gegen Mauern und Türme. Die Simulation zieht anschließend die Geschossrüstung ab. Steinabbau und Belagerungskunst geben jeweils +1 Angriff und Reichweite. Alchemie und Schilde wirken, Leder bis Kettenhemd entfallen. Gesperrt für Assyrer und Hethiter. |
| Kamelreiter | 70 Nahrung, 60 Gold, 125 LP, Angriff 6. +8 gegen Kundschafter, Kavallerie und berittene Bogenschützen, +4 gegen beide Streitwagenarten. Kein Infanteriebonus. |
| Sichelstreitwagen | Rad und Hochadel, 1200 Holz und 800 Gold. Ausbildung für 40 Nahrung und 60 Holz. 120 LP einschließlich Hochadel, Grundangriff 9, Flächenschaden, +7 gegen Priester. |
| Gepanzerter Elefant | Eisenschild, 1000 Nahrung und 1200 Gold. Ausbildung für 170 Nahrung und 40 Gold. 600 LP, fester Angriff 18, +1 Geschossrüstung, bis zu 8 Nahkampfrüstung. Verwendet die vorhandene Belagerungskunst gegen Mauern und Türme. |
| Logistik und Turmschild | Halber Platz je Kaserneneinheit einschließlich Ausbildung und Transport. Turmschild folgt auf Eisenschild in der Lagergrube für 250 Nahrung und 400 Gold. +1 Geschossrüstung für Infanterie einschließlich Schleuderern sowie Akademieeinheiten. |
| Medizin und Märtyrertum | Medizin heilt 10 statt 5 LP je Heilvorgang. Die Bekehrungsdauer bleibt gleich. Märtyrertum kostet 600 Gold. Nach der Forschung „Priester opfern“ wählen und eine sichtbare feindliche Einheit in Reichweite anklicken oder antippen. Gebäude und Priester sind ausgeschlossen. Der Befehl verbraucht bei Erfolg genau einen Priester. Tod im Kampf löst keine Bekehrung aus. |
| Rom und Karthago | Rom zahlt die Hälfte für Türme und den Normalpreis für Mauern und Weltwunder. Übrige Gebäude kosten 15 % weniger. Karthagos LP-Bonus von 25 % gilt für Akademieeinheiten und beide Elefantenarten. |
| Makedonien und Palmyra | Makedonien erhält +2 Geschossrüstung für Akademieeinheiten und +2 Sicht für Nahkämpfer und Arbeiter. Tempel und Rad sind gesperrt. Palmyras Dorfbewohner kosten 75 Nahrung, haben +1 Rüstung und arbeiten 20 % schneller. Kamele sind 25 % schneller, Handel bringt doppeltes Gold. Die vier Volksbäume berücksichtigen die in Abschnitt 4 genannten Sperren für bestehende Inhalte. |
| Tribut und Startwirtschaft | Tribut verlangt einen fertigen Markt. Palmyras Gebühr entfällt nur bei regulärem Volksbaum, Münzprägung wirkt weiterhin für alle. In beiden Schalterstellungen kosten Shang-Arbeiter 40 Nahrung und die Startnahrung sinkt um 40 bis mindestens null. Explizite Szenariovorräte haben Vorrang. Phönizische Holzfäller sammeln 15 % schneller. Die Sammelraten gelten während der Arbeit, ohne Laufwege. |

**Auslegungen** — Die Kosten von Medizin (150 Gold) und Logistik (180 Nahrung, 120 Holz) sowie die verdoppelte Heilung stammen aus dem Projekt. Für die Opferung ist kein voller Glaubensvorrat erforderlich. Bei Rom folgt die Turmsperre dem erläuternden Text in Abschnitt 4 (Guard Tower und Ballistaturm). Die Feuergaleere samt Volksboni bleibt für RoR-4 offen.

**Kompatibilität** — Der neue Befehl `SacrificePriest` verwendet Protokollversion 4. Server und Clients gemeinsam aktualisieren. Die geänderten Wirtschafts- und Kampfregeln können bei alten Replays zu Abweichungen führen.

**Prüfung** — `crates/aoe-sim/src/tests/ror.rs` deckt Kosten, Voraussetzungen, Schaden, Volksboni, Handel, Tribut, Heilung und Opferung ab. Der Protokolltest prüft die Binärübertragung. `tools/smoke_research.gd` prüft die Opferung mit und ohne Erweiterung im selben Lauf.

```sh
cargo test -p aoe-sim --lib tests::ror
cargo build -p aoe-godot
godot --headless --path godot-client --script ../tools/smoke_research.gd -- --skip-intro --desktop
godot --headless --path godot-client --script ../tools/smoke_research.gd -- --skip-intro --touch
```

## 1. Bedienung und Gefecht vor der Änderung

| Bereich | Befund | Fundstelle |
|---|---|---|
| Auswahl | Teilweise. Doppeltippen vorhanden, Maus behandelt den zweiten Klick als Einzelklick. Sichtprüfung schätzt den Ausschnitt aus Kameraziel und Zoom, einschließlich verdeckter HUD-Flächen. | `input_controller.gd` → `_select_in_rect`, `_select_all_visible_units_of_kind` |
| Ausbildung | Teilweise. Sofortzahlung, Platzreservierung, sequentielle Ausbildung, Abbruch und Erstattung vorhanden. Forschung belegt das Gebäude exklusiv. Unterschiedliche Einheitentypen lassen sich mischen. Abbruch erscheint vor der Ausbildung und verschiebt die Tasten. Zähler fehlt am Ausbildungssymbol. | `world/commands.rs`, `world/production.rs`, `research.rs`, `ui/action_panel.gd` |
| Ereignisse und Leerlauf | Teilweise. Leertaste springt zur letzten Meldung. Pos1 und Verlauf fehlen. Punkt und HUD zählen nur Dorfbewohner. | `ui/event_feedback.gd`, `input_controller.gd`, `ui/hud_controller.gd` |
| Gefecht | Limit bis 200 vorhanden. Zufallsvolk in der Lobby vorgesehen, lokal mit `include_random=false` deaktiviert. Keine entsprechende vollständige Ingame-Parameteransicht gefunden. | `ui/skirmish_setup_panel.gd`, `ui/multiplayer_lobby_panel.gd` |
| Verbündete | Abweichend. Sicht wird pro Team geführt, weitere Freigabe über Schrift. Damit keine reine Dorfzentrum-Sicht zu Beginn innerhalb desselben Teams. Chat ist als Broadcast angelegt. | `world/fog.rs`, `aoe-protocol/src/sim_types.rs` |
| Bewegung und Abwehr | Teilweise. Wegsuche und Haltungen vorhanden. Keine wählbare Suchtiefe gefunden. Standhaft sucht auch für Belagerungswaffen Ziele. Gruppen in Engpässen und Alarmreaktion im Zweifeldradius brauchen eigene Verhaltenstests. | `map/mod.rs` → `find_path_mode`, `world/mod.rs` → `step_tick` |
| Erweiterungsfilter | Teilweise. Völker und normale Forschung gefiltert. Schleuderer und Kamelreiter umgehen den Schalter in Ausbildung und KI. Start nach der Eisenzeit vergibt Technologien unabhängig vom Schalter. | `aoe-godot/src/production.rs`, `ai/economy.rs`, `world/commands.rs`, `world/initialization.rs` |

## 2–4. Inhalte und Regeln vor der Änderung

Pfade im Simulationskern sind relativ zu `crates/aoe-sim/src`. Die folgenden Befunde nennen konkrete Unterschiede, keine vollständige Freigabe aller Werte.

| Inhalt | Stand und offene Punkte |
|---|---|
| Schleuderer | `data/units.rs` hat 30 Nahrung und 30 Holz, 30 LP, Angriff 3, Reichweite 4,5. Soll laut Vorlage 40 Nahrung und 10 Stein, 25 LP, Angriff 2, Reichweite 4. `world/combat.rs` zählt ihn zur Infanterierüstung. Stein-Technologien, Konter und Ausschlüsse prüfen. |
| Kamelreiter | Kosten 70 Nahrung und 60 Gold, 125 LP, Angriff 6 vorhanden. `data/combat_matrix.rs` enthält +8 gegen Kavallerie. Eigener +4-Wert für Streitwagen fehlt in der Angreifertabelle. |
| Sichelstreitwagen | Upgrade mit Flächenschaden vorhanden. `data/techs.rs` verlangt Rad und 400 Nahrung sowie 400 Gold. Vorlage nennt Adel, 1200 Holz und 800 Gold. |
| Gepanzerter Elefant | Upgrade und Kosten vorhanden, Eisenschild fehlt als Voraussetzung. Rüstungsarten, Gebäudeschaden und feste Angriffsstärke prüfen. |
| Feuergaleere | Fehlt als `UnitKind`, damit auch Hafenproduktion, Sonderboni und Ausnahme bei vollem Technologiebaum. |
| Logistik und Medizin | Halbe Bevölkerung für Kaserneneinheiten einschließlich Passagieren und Aufträgen in `world/production.rs`. Aufrundung beim Kapazitätsvergleich kann den letzten halben Platz sperren. Medizin verbessert in `world/combat.rs` die Heilung und senkt zusätzlich die Mindestzeit für Bekehrungen von 80 auf 56 Ticks. Dieser zweite Effekt steht nicht in der Vorlage. |
| Märtyrertum und Turmschild | Tod während der Bekehrung löst den Effekt aus. Aktive Opferung fehlt. Turmschild in `data/techs.rs` als redundant gesperrt, 200 Nahrung und 180 Gold statt 250 und 400. |
| Rom | Schwertkämpfer schneller. `data/civs.rs` rabattiert auch Mauern und Türme pauschal um 15 %. Turm-Sonderpreis und mehrere Technologiesperren fehlen. |
| Karthago | Schnellere Transporte und LP-Bonus für Hoplit und Kriegselefant vorhanden. Elefantenbogenschütze fehlt im Bonus, Feuerbonus setzt Feuergaleere voraus. |
| Makedonien | Halbe Belagerungskosten, vierfache Mindestzeit für Bekehrung vor Deckelung und Priestersperre vorhanden. +2 Sicht gilt auch für Fernkämpfer. In `research.rs` fehlt die Tempelsperre und in `data/civs.rs` die Radsperre. |
| Palmyra | Arbeiterboni und Gratistribut vorhanden. Arbeiter kosten regulär 50 statt 75 Nahrung. Kameltempo fehlt. Handel gibt +20 % statt +100 %, siehe `data/civs.rs` und `world/economy.rs`. |
| Gebäude | Vier neue Völker wählbar. `theme_loader.gd` nutzt bestehende Stile. Gemeinsames fünftes Architekturset fehlt. |

## 5–7. Karten, Medien und Patchstand vor der Änderung

- **Karten** — Gigantisch (240 × 240) und alle vier Kartentypen vorhanden. Siehe `aoe-protocol/src/lobby.rs`, `map/gen_original.rs`, `map/gen_modern.rs` und `tests/scenarios.rs`. Die historische Verteilung der Landschaften ist ungeprüft.
- **Szenarien** — Editor und Import vorhanden. Keine vollständig spielbare Reihe der vier Kampagnen mit 19 Missionen, keine sieben eigenen Heldentypen und kein Spiegelturm im Typenkatalog gefunden.
- **Audio** — `ui/game_session.gd` bietet CD 1997, weitere Musikmodi und Playlists. Kein separates RoR-Musikprofil gefunden.
- **Cheats** — Alle sieben Hauptcodes in `world/cheats.rs`. KING ARTHUR und GRANTLINKSPENCE erzeugen je zwei Einheiten, statt vorhandene Tiere zu verwandeln. UPSIDFLINTMOBILE nennt doppelte Feuerrate statt dreifacher.
- **Balance und Fehlerfälle** — Shang zahlt in `data/civs.rs` 70 % (35 statt 40 Nahrung). In `world/initialization.rs` fehlt der Abzug von 40 Startnahrung. Für phönizische Holzfäller ergibt `gather_ticks_for` ohne Forschung 6 statt 8 Ticks je Einheit Holz, dazu kommen 3 mehr Traglast. Die Rate inklusive Laufwegen ist ungeprüft. Gebäudeprüfung vor Ausbildung vorhanden. `SendTribute` prüft keinen fertigen Markt und erlässt Palmyra auch bei vollem Baum die Gebühr. Mehrfaches Löschen von Gebäuden, diagonale Mauern, Transport, Hafenwechsel, Farmen, Editor-Untiefen und Mehrspieler-Cheats jeweils mit isolierten Tests absichern.

## Nächste Schritte

1. RoR-4 – Feuergaleere mit Hafenproduktion, Kontern, Volksregeln und Ausnahme beim vollen Technologiebaum.
2. Restliche Gefechtsoptionen, Teamsicht, Chat, Bewegung und Abwehr mit reproduzierbaren Szenarien prüfen.
3. Übrige Patchfälle, Architektur, Editor, Kampagnen und lokale Medien separat verfolgen.

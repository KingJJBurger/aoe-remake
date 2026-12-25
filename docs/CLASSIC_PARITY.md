# Abgleich mit der deutschen CD von 1997

Das Projekt ist eine spielbare Neuimplementierung für freie Partien. Diese Prüfung deckt ausgewählte Regeln, Daten und Oberflächen ab. Die Aussagen zur Originaltreue in älteren Projektberichten gehen teilweise über den verifizierten Stand hinaus.

## Wirtschaft

| Arbeit | Abgabe an Land |
|---|---|
| Beeren und Felder | Kornspeicher oder Dorfzentrum |
| Jagd und Fischfang vom Ufer | Lagergrube oder Dorfzentrum |
| Holz, Gold und Stein | Lagergrube oder Dorfzentrum |

Fischerboote bringen Nahrung zum Hafen. Wale sind für Boote vorgesehen. Entscheidend für die Unterscheidung bei Nahrung ist die Herkunft. In den Arbeitsrollen der CD stehen die Gebäude-IDs 109 für Dorfzentrum, 68 für Kornspeicher und 103 für Lagergrube. Die Simulation sucht das nächste passende eigene, fertiggestellte Gebäude. Ein kürzerer Weg zum Dorfzentrum kann daher auch bei vorhandener Lagergrube sinnvoll sein. Die Auswahl nach Entfernung garantiert keinen kürzesten Laufweg um Hindernisse.

## Zeitalter und Forschung

| Ziel | Kosten | Spielzeit | Zwei verschiedene fertige Gebäudetypen aus dieser Liste |
|---|---|---:|---|
| Werkzeugzeit | 500 Nahrung | 120 s | Kornspeicher, Lagergrube, Kaserne, Hafen |
| Bronzezeit | 800 Nahrung | 140 s | Marktplatz, Schießanlage, Stall |
| Eisenzeit | 1.000 Nahrung, 800 Gold | 160 s | Tempel, Regierungszentrum, Belagerungswerkstatt, Akademie |

Die CD definiert diese Gruppen in den Datensätzen 74–76 und die drei Aufträge in 101–103. Ein zweites Gebäude desselben Typs zählt einmal. Türme zählen für den Bronzeaufstieg nicht. Der Aufstieg belegt das Dorfzentrum und kann dort mit **U** oder über das Symbol gestartet werden. Ein belegtes Gebäude kann keine Forschung beginnen. Die Kosten fallen bei Auftragserteilung an. Der Abbruch am laufenden Auftrag erstattet den Betrag. Effekte werden bei Abschluss aktiv. Die angezeigte Zeit ist Spielzeit. Bei 1,5-fachem Tempo entsprechen 120 Spielsekunden etwa 80 Sekunden ohne Pause.

- Ein Pfeil und eine farbige Umrandung markieren verfügbare Forschungen. Ein Ausrufezeichen weist auf fehlende Rohstoffe hin. Das Kreuz am laufenden Auftrag dient zum Abbrechen.
- Die Maus über einer Aktion lassen oder auf Touchgeräten eine halbe Sekunde gedrückt halten. Die Vorschau zeigt Kosten, Voraussetzungen und Wirkung. Im Technologiebaum stehen auch spätere Stufen.
- Der Kornspeicher schaltet Mauern und Türme frei. In der Lagergrube gibt es getrennte Rüstungsreihen für Infanterie, Bogenschützen und Reiterei. Wirtschaftsverbesserungen liegen am Marktplatz.
- Jagdhunde, Medizin, Sichelstreitwagen, gepanzerter Elefant, Märtyrertum, Logistik und Turmschild sind Erweiterungen des Projekts oder stammen aus späteren Versionen. Ihre Zeiten sind Schätzungen. Die vorliegende Basis-CD enthält keine Referenzwerte dafür.

## Grafik, Ton und Karten

Der Datensatz Fish-Whale liefert 34 Bilder zu 90 ms und eine Wiederholungsverzögerung von 15 s. Die Neuimplementierung interpretiert die Pause als zusätzliche Wartezeit. Damit beginnt ein Sprung etwa alle 18,06 Spielsekunden pro Wal. Tonereignis 192 verwendet Bildindex 3 und die lokalen Samples 5210 und 5211. Die Startphasen sind versetzt. Außerhalb des Sichtfelds oder im Nebel bleibt der Wal stumm. Zwischen zwei Walgeräuschen gelten zusätzlich mindestens 3,5 reale Sekunden. Diese Begrenzung ist eine Entscheidung für das Remake.

Die maximale Baumzahl wurde früher in Zeilenreihenfolge ausgeschöpft. Das konnte südliche Wälder verdrängen. Die Platzierung berücksichtigt jetzt die Dichte auf der gesamten Karte. Zusammenhängende Gruppen und zusätzliche kleine Bestände in holzarmen Bereichen des modernen Generators sollen große Lücken vermeiden. Die beiden Generatoren sind Annäherungen. Ein Startwert erzeugt keine garantierte Kopie der Karte der Original-EXE.

## Einheiten und Völker

Die lokalen Daten aus `EMPIRES.DAT` liefern die Grundwerte von 23 trainierbaren Einheitentypen sowie 17 Ausbaustufen. Der Prüfer liest unter anderem Kosten, Ausbildungszeit, Bewegung, Lebenspunkte, Angriff, Rüstung, Reichweite, Sichtweite und Nachladezeit. Er erzeugt aus den deaktivierten Forschungen der zwölf Grundspiel-Völker und deren Abhängigkeiten auch die Sperren für Einheiten und Forschungen. Die Option **Technologiebaum → Alle Technologien** hebt diese Sperren im freien Gefecht auf. Ein normaler Start in der Post-Eisenzeit respektiert sie.

| Änderung | Werte ohne Volks- und weitere Forschungsboni |
|---|---|
| Steinschleuder → Katapult | LP bleiben bei 75, Angriff 50 → 60, Reichweite 10 → 12, Streuradius 0,5 → 1,5 |
| Katapult → schweres Katapult | LP 75 → 150, Reichweite 12 → 13 |
| Balliste → Helepolis | Reichweite 9 → 10, Nachladezeit 3 → 1,5 s |
| Turmstufen | 100 / 150 / 200 / 200 LP, Angriff 3 / 4 / 6 / 20, Reichweite 5 / 6 / 7 / 7 |
| Mauern | 200 / 300 / 400 LP |
| Feld | 250 Nahrung, je 75 zusätzlich durch Domestikation, Pflug und Bewässerung |

Der Nahkampf verwendet weiterhin einen modellierten Kontaktradius. Die Behandlung der Schadensklassen deckt ausgewählte Kombinationen ab. Die Simulation rundet Bewegungen und Arbeitsgeschwindigkeiten auf ihr festes Zeitraster. Die vier zusätzlichen Völker und spätere Einheiten verwenden weiter die Projektwerte.

## Freie Gefechte mit der CD

Unter **Gefecht einrichten** stehen bei eingebundenem Originalpaket die 24 Vorlagen aus `GAME/SCENARIO` bereit. Die Zahl der verfügbaren Spieler richtet sich nach der deutschen Szenariobeschreibung. Der Import liest die 1.11-Dateien einschließlich Höhen, Gelände, der neun Objektlisten und der Startpositionen. Die Neuimplementierung übersetzt Gelände und unterstützte Ressourcen in ihre eigenen Typen. Sie ergänzt bei fehlendem Dorfzentrum einen Startplatz und verwendet die gewählten Gefechtseinstellungen. Dekoration, historische Sonderregeln, Skripte und die ursprünglichen Diplomatievorgaben sind nicht durchgängig übernommen. Die Vorlagen sind lokal verfügbar. Eine Netzwerk-Lobby verwendet weiterhin den gemeinsamen Kartengenerator.

### Steuerung der Gegner

Unter **KI-Bauplan** stehen die bisherige Steuerung und **CD-Baupläne (1997)** zur Wahl. Die CD-Variante verwendet Bau-, Ausbildungs- und Forschungsvorgaben der 20 `.AI`-Pläne für die zwölf Völker des Grundspiels. `DEFAULT.CTY` liefert 125 mögliche Bauplätze relativ zum Dorfzentrum. Sind die bevorzugten Bauplätze belegt oder ungeeignet, sucht die Engine im Umkreis nach freiem Gelände. Verliert eine Baustelle ihren Arbeiter, übernimmt ein anderer.

**CD-Verhalten** bietet die Standardeinstellung und sieben Profile. Die beiden passiven Profile starten keine geplanten Angriffswellen. „Angriff mit Reserve“ behält drei Soldaten zur Verteidigung zurück. „Schnelle Angriffswellen“ lässt die zusätzliche Pause zwischen Wellen weg. Die Engine verwendet ausgewählte `.PER`-Parameter für Gruppengrößen, Reserve, Wachradius und Angriffsabstand. Die leere `DEFAULT.PER` lässt die bisherigen Schwierigkeitsregeln aktiv.

Die Auswahl ist in `AiController` gekapselt. Eine moderne KI wurde nicht implementiert. Die CD-Dateien liefern Vorgaben für die vorhandene Steuerung. Rohstoffsuche, Wegfindung, Zielwahl und die Interpretation der Zeitangaben können vom Original abweichen. Die Auswahl gilt für das lokale Gefecht. Lokale Spielstände behalten die Pläne und den Zeitpunkt des letzten Angriffs. Wiedergaben enthalten auch die Karte.

### Karteneditor und Szenarioimport

**Karte bearbeiten** öffnet die gewählte Vorlage als isometrische Übersicht. Gelände und Ressourcen lassen sich mit drei Pinselgrößen bearbeiten. Im Werkzeugmenü lassen sich einzelne Dorfzentren, Häuser, Arbeiter, Späher und Transporter auswählen und auf freie Felder versetzen. Ein weißer Ring markiert das gewählte Objekt. Die Umgebung der Startobjekte ist vor Geländepinseln geschützt. Bis zu 25 Änderungen lassen sich zurücknehmen.

**Kopie speichern und auswählen** legt eine neue Karte unter `user://scenarios/` an. Im Remake stehen fünf zusätzliche Siegziele zur Wahl. Sammelziele beziehen sich auf die seit Spielbeginn gesammelte Menge. Das Startguthaben zählt nicht. Ein erreichtes Ziel gewinnt für das Team.

**Eigene Regeln** erlaubt bis zu 24 zusätzliche Bedingungen pro Karte. Wähle einen bestimmten Spieler oder „Alle Spieler einzeln“. Stelle dann eine Bedingung, ihren Mindestwert und die Folge ein. Mit **Regel hinzufügen** wird die Regel in die Liste übernommen. Das Kreuz entfernt sie. So bekommt jeder Spieler einen Holzbonus nach drei fertiggestellten Gebäuden.

1. „Alle Spieler einzeln“ und „Gebäude errichtet“ wählen.
2. Als Mindestwert 3 eintragen und unter „Dann gewähren“ Holz mit der Menge 100 auswählen.
3. **Regel hinzufügen** und anschließend **Kopie speichern und auswählen** drücken.

Die zehn Bedingungen prüfen Spielsekunden, eines der vier Sammelergebnisse, besiegte oder bekehrte Einheiten, gebaute oder zerstörte Gebäude oder das Zeitalter (1 bis 4). Als Folge sind ein Teamsieg oder eine der vier Rohstoffgutschriften möglich. Jede Regel gilt einmal je betroffenem Spieler. Alle Regeln werden unabhängig voneinander in Listenreihenfolge geprüft. Im HUD steht jeweils die erste offene eigene Regel. Ein Bonus erhöht den Vorrat, ohne für Sammelziele mitzuzählen. Ein Spielstand speichert, wer den Bonus schon erhalten hat. Eine Regel für einen unbesetzten Spieler bleibt inaktiv.

**SCN exportieren** erzeugt im selben Ordner eine neue Datei mit dem bearbeiteten Gelände, der neuen Gaia-Objektliste und den verschobenen Startobjekten. Kennungen, Blickrichtungen und Positionen innerhalb der Felder bleiben erhalten. Die ursprüngliche Szenariobeschreibung bleibt im Dateikopf. Die zusätzlichen Siegziele und eigenen Regeln stehen nur in der JSON-Kopie. Ein Rücklesetest verifiziert die Karte mit dem hiesigen Parser. Das Laden in der Original-EXE ist unbestätigt.

Weitere lokale Gefechtsszenarien lassen sich mit dem folgenden Befehl importieren. Unterstützt sind SCN 1.11 mit 120, 144 oder 200 Feldern Kantenlänge und zwei bis acht belegten Startplätzen. Der Import übernimmt die vom Remake unterstützten Elemente. Fremde Skripte führt er nicht aus.

```sh
python3 tools/extract_classic.py --import-scn "/pfad/zur/Karte.scn"
```

Danach zeigt das Gefechtsmenü die Karte unter **Kartenvorlage → Eigene** an. Unter Linux ist das Standardziel `~/.local/share/godot/app_userdata/AoE 1 Remake/scenarios/` bzw. das entsprechende Verzeichnis unter `XDG_DATA_HOME`. Mit `--output-dir` lässt es sich ändern. Die zugehörige Datei mit der Endung `.scn-source` wird für einen erneuten SCN-Export benötigt.

## Animationen

Der Extraktor schreibt für die lokale CD 64 Atlanten. Er übernimmt die Länge der einzelnen Bewegungen einschließlich der Pausen aus den Grafikdaten, soweit vorhanden. Der Weg ohne Last des Arbeiters verwendet beispielsweise 15 Bilder zu je 70 ms. Die Engine spiegelt fünf Blickrichtungen für acht Richtungen. Gleiche Bilder teilen sich Speicher. Im Spiel werden die Bildausschnitte über die ursprünglichen Ankerpunkte positioniert. Die Wiedergabe folgt der Simulationszeit. Die Zuordnung von Aktionen zu Bildern, Zieltreffern und Geräuschen ist noch nicht für alle Einheiten mit einer Originalpartie verglichen.

## Nachprüfen

Die Tests nutzen die lokale entpackte Datei `assets/original/cd_extract/GAME/DATA/EMPIRES.DAT` mit der Kennung VER 3.7. Für den HUD-Test werden Godot 4.4.1 und eine gebaute Debug-Erweiterung benötigt. Die Projektdateien müssen einmal in Godot importiert worden sein.

```sh
cargo test --locked --workspace -- --test-threads=1
cargo build --locked -p aoe-godot
python3 tools/read_classic_rules.py
python3 tools/extract_classic.py
cargo test --locked -p aoe-sim classic_cd_economy_playtest -- --ignored --nocapture
python3 tools/extract_original_aoe.py --sheets-only
godot --headless --path godot-client --script ../tools/smoke_classic.gd -- --desktop --skip-intro --theme=original
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path godot-client --script ../tools/smoke_editor.gd -- --desktop --skip-intro --theme=original
godot --headless --path godot-client --script ../tools/smoke_research.gd -- --desktop --skip-intro --theme=original --dump-production
python3 tools/read_classic_research.py --check-hud /tmp/aoe-production.json
godot --headless --path godot-client --script ../tools/smoke_research.gd -- --touch --skip-intro --theme=pixel
```

Der Abgleich prüft alle 71 zeitgesteuerten Forschungsaufträge mit festem Forschungsgebäude gegen die von Rust gelieferten HUD-Daten. Er prüft Kosten, Zeit, Gebäude, Symbolindex, direkte Technologievoraussetzungen, explizite Altersvorgaben und die drei Gebäudegruppen. Der Test misst weder jeden Kampfeffekt noch Animationen in einer laufenden Originalpartie.

Der gesonderte Spieltest simuliert 30 Spielminuten mit dem ersten ägyptischen Bauplan, schwerem Gegner, passivem Angriffsprofil, Kartengröße „Winzig“ und Startwert 1997. Nach 15 Minuten war der Gegner in der Bronzezeit, nach 20 Minuten in der Eisenzeit. Das ist ein Regressionstest für einen bestimmten Kartenstart.

## Lokale Pakete erzeugen

Die folgenden Schritte setzen einen Linux-x64-Rechner mit Godot 4.4.1 samt Exportvorlagen, den lokal verfügbaren Cargo-Abhängigkeiten, Rust-Zielen für Windows GNULLVM und Android ARM64 und x86_64, LLVM-MinGW, JDK 17, Android-SDK, Debug-Keystore und NDK 28.2 voraus. `ANDROID_NDK_HOME` kann die Standardversion überschreiben. Die CD-Daten müssen vorher lokal extrahiert sein, wenn sie in die zusätzlichen Pakete sollen.

```sh
bash tools/build_local.sh
python3 tools/package_local.py --include-local-cd
```

Ohne `--include-local-cd` entstehen ausschließlich die kleineren Pakete. Bereits vorhandene lokale CD-Pakete bleiben erhalten. Der Export arbeitet mit temporären Projektkopien. Er vergleicht die nativen Bibliotheken mit dem aktuellen Build und prüft Signaturen und CD-Daten der APKs. Das Ausgabeziel ist `dist/gefecht/`. Die CD-Pakete bleiben lokal und gehören nicht in öffentliche Releases.

## Grenzen

Die Einzelspieler-Kampagnen bleiben ausgeklammert. Der Editor unterstützt lokale Vorlagen und Regeln mit einer Bedingung und einer Folge. Skripte und verkettete Ereignisse, vollständige KI- und Kampfparität, ein alternatives modernes Intro und produktive Android-Store-Signaturen bleiben offen. Der Prüfumfang umfasst keine komplette Partie auf jedem Gerät. Für Mehrspieler sollten Server und Clients aus demselben Build stammen. Frühere Replays können durch geänderte Karten, Wegfindung und Auftragszeiten abweichen. Alte Spielstände können sich durch neue Voraussetzungen anders verhalten.

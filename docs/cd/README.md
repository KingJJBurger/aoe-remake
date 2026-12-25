# Age of Empires · Technische Spezifikation der vorliegenden CD

**Stand der Beweislage** — Die Datensätze der Spielobjekte und Forschungen sind bis zum Dateiende erfasst. Für die Simulation liegen statisch geprüfte Teilabläufe vor. Die offenen Bereiche verhindern derzeit eine nachweislich verhaltensgleiche 1:1-Reimplementierung. Es gab weder einen Laufzeitvergleich mit dem Original noch ein organisatorisch getrenntes Clean-Room-Verfahren.

## 1 · Datenträger und Formate

[Kapitel 1](formate.md) · [Dateibaum und Prüfsummen](inventar.md) · [DRS-Index](archive.md) · [Szenarien](szenarien.md) · [Spielersätze](spieler.md)

Die Quellen liegen in `AOE/` im Projektstamm. Der Vergleich von AOE.bin mit AOE.iso bestätigt alle 137810 Nutzsektoren. [AOE.cue und die beiden Abbilder](medium.md) sind einzeln mit SHA-256 erfasst. Das ISO enthält 1496 Dateien in 24 Verzeichnissen einschließlich der Wurzel. Die Kennungen belegen die vorliegende Fassung. Eine unabhängige Bestätigung der Herkunft oder eines bestimmten Presswerks fehlt.

| Quelle | Offset dezimal | Typ | Befund |
| --- | --- | --- | --- |
| AOE.iso | 32808 | 32 Bytes ASCII | AOE mit Leerzeichen aufgefüllt |
| AOE.iso | 33581 | 16 Bytes ASCII, ein Byte | 1997092501000000, 0x04 |
| /GAME/EMPIRES.EXE | 1527844 | PE-Ressource Typ 16, ID 1, Sprache 1033 | 752 Bytes |
| dieselbe Datei | 1528112 | UTF-16LE, NUL | Age of Empires |
| dieselbe Datei | 1528176 | UTF-16LE, NUL | Dateiversion 00.08.68.0917 |
| dieselbe Datei | 1528520 | UTF-16LE, NUL | Produktversion 1.0 |
| /GAME/DATA/EMPIRES.DAT | entpackt 0 | 8 Bytes | VER 3.7 und NUL |

Die fünf DRS-Archive enthalten 1012 Einträge. Der Parser prüft die Befehlsbreiten der 13819 Frames aus 791 SLPs. Von 60 Szenarien liegen 36 in vier Kampagnen. Die Suche nach dem Raster liefert jeweils genau einen Kandidaten. Die nachfolgenden Datensätze reichen bis zum Streamende.

## 2 · Spielwerte und Abhängigkeiten

[Kapitel 2](datenmodell.md) · [Zivilisationen](voelker.md) · [Objekte](objekte.md) · [Basisfelder](basis.md) · [Aktionen](aktionen.md) · [Technologien](technologien.md) · [Effekte](effekte.md) · [Sperren](sperren.md) · [Terrain](terrain.md)

Die entpackte DAT umfasst 963580 Bytes. Jede Objektzeile ist durch **Zivilisation und Slot-ID** bestimmt. Die 2399 belegten Plätze verteilen sich auf Gaia und zwölf weitere Zivilisationen. Darin enthalten sind 1047 Sätze des Typs 70 und 414 des Typs 80. Die 118 Forschungsdefinitionen und 140 Effektgruppen verwenden getrennte Nummernräume.

Ein Beispiel zeigt, wie die Tabellen und Codebelege zusammenspielen. Zivilisation 1, Objekt 4 beginnt bei DAT 224777. Die HP stehen bei 224795 als int16 LE mit Wert 35. Bei 225159 liegt das Basisbyte, bei 225160 der Angriffszähler 1 und bei 225162 das Paar 3/3. Das Ziel 73 hat für Klasse 3 den Rüstungswert 0. Bei beiden Faktoren 1 ergibt die Schadenssumme in 0x52b060 den Wert 3. Der vorgeschaltete Trefferentscheid und die tatsächlichen Faktoren sind eigene Schritte.

## 3 · Statische Analyse

[Kapitel 3 mit Pseudocode](engine.md) · [C-Strukturen](layouts.h) · [PE-Sektionen](pe.md) · [Codeintervalle und Hashes](belege.md) · [KI-Verweise](strategien.md) · [PER-Profile](profile.md)

Die Untersuchung verwendet die lokalen PE32-Module. `EMPIRES.EXE` beginnt bei ISO-Offset 22702080 und umfasst 1605632 Bytes. Die Adresse 0x503390 ist eine virtuelle Adresse beim bevorzugten Ladeort. Über die Sektion .text ergibt sich der EXE-Offset 1058704, also ISO-Offset 23760784. Im Kapitel 3 sind Feldadressen hexadezimal, in den Dateitabellen ohne 0x dezimal. Endadressen sind exklusiv. Gleitkommawerte sind binary32, sofern kein anderer Typ genannt ist. LE ist die Voreinstellung. Bei ISO-Doppelfeldern ist die BE-Kopie gekennzeichnet.

Der Weltschritt enthält eine Freigabe und unterschiedliche Zeitpfade. Eine feste globale Tickrate ist daraus nicht belegt. Auch beim Kampf unterscheiden sich die Klassenbewertung und die skalierte Schadenssumme. Nur die erste der beiden untersuchten Routinen erzwingt einen Mindestwert von 1.

## 4 · Bild, Ton und Bedienung

[Kapitel 4](darstellung.md) · [Sprungtabellen](spruenge.md) · [Kanten](kanten.md) · [Masken](masken.md) · [Paletten](paletten.md) · [Audio](audio.md) · [UI-Felder](ui.md) · [Sprachindex](sprache.md)

Dokumentiert sind unter anderem die 17 Hangfunktionen, die Reduktion von 256 Nachbarschaftsmustern auf 47 Fälle, 1581 Kantenlisten, ausgewählte Pixeloperationen, 2816 Palettenwerte und drei Größenvarianten der Spielansicht. Die Analyse gibt keine Audiospuren wieder.

## 5 · Grenzen der Spezifikation

`UNKNOWN` bezeichnet einen ungesicherten Inhalt oder Ablauf. U mit Offset, F mit Offset und Fragezeichen kennzeichnen Rohfelder oder Interpretationen mit ungeklärter Semantik. Ein formal eingelesener Wert kann weiterhin UNKNOWN sein. Die C-Strukturen bilden die dokumentierten Bereiche ab. Ihre Größe gibt bei partiellen Speicheransichten keine Allokationsgröße vor. Für Dateien ohne eigenen Decoder bleibt der Inhalt im Intervall [0,Dateilänge) laut Inventar UNKNOWN. Ebenso bleiben nicht beschriebene Instruktionen und Zweige innerhalb der PE-Sektionen UNKNOWN. Die Hashintervalle dienen zum Auffinden der Befunde und messen keine semantische Abdeckung.

| Gebiet | Abgrenzung der offenen Arbeit |
| --- | --- |
| SCN und Kampagnen | UNKNOWN je Stream [8,Karte), innere Regeln der Zusatzbereiche ab Spielersatz+80, Bedeutung der Platzierungsfelder |
| Datenbank | UNKNOWN u. a. [101196,106308), [116388,127912), Restfelder pro Terrain, Grafik und Aktion gemäß Kapitel 2 |
| Wegsuche und Kollision | UNKNOWN ab den Rasterzugriffen 0x4c0870 und 0x4c0980. Kein Beleg für A*, Kostenfunktion oder Gleichstandsregeln der Wegsuche |
| Kampf und Wirtschaft | UNKNOWN Faktor aus Slot +e8 vor 0x52afde, vollständige Ablagebuchung ab 0x4515fc, weitere Instanzwirkungen ab 0x518134 |
| KI und Netzwerk | UNKNOWN Planzweig 0x472f11, vollständige PER-Zuordnung, Zeitüberschreitungen ab 0x5080f0 und Befehlsreihenfolge |
| Bild, Ton und UI | UNKNOWN ab 0x4b938a für weitere Kantenmischung, nach der Audioinitialisierung 0x44c6eb für Prioritäten und ab 0x43b156 für weitere UI-Elemente |

## 6 · Reproduktion

Die Skripte lesen die Abbilder direkt. Es sind keine installierten Spieldateien und keine Python-Fremdpakete erforderlich. Der folgende Aufruf aus dem Projektstamm benötigt Python ab 3.9 ohne Optimierungsmodus sowie GCC und G++.

```sh
python3 docs/cd/verify.py
```

[verify.py](verify.py) prüft 49 Typgrößen und 53 Feldpositionen in C11 und C++17, kontrolliert lokale Markdown-Links und Tabellenspalten und erzeugt die 39 Tabellen in einem temporären Verzeichnis neu. Der abschließende Vergleich ist byteweise. Die Prüfschritte bestätigen die Reproduzierbarkeit der Extraktion. Die Interpretation des Maschinencodes erfordert eine getrennte Prüfung.

Zur gezielten Kontrolle eines Codebelegs verwendet [evidence.py](evidence.py) GNU objdump mit Intel-Syntax. Die EXE wird temporär aus dem ISO gelesen und nicht ausgeführt. Start und Ende stammen aus der [Belegtabelle](belege.md). Der erste Aufruf zeigt den Weltschritt, der zweite die Forschungsprüfung.

```sh
python3 docs/cd/evidence.py 0x503390 0x5035ad
python3 docs/cd/evidence.py 0x51a730 0x51a89d
```

Zum bewussten Aktualisieren der generierten Tabellen dienen in Reihenfolge [disc.py](disc.py), [formats.py](formats.py), [database.py](database.py), [engine.py](engine.py) und [display.py](display.py). Diese Einzelaufrufe überschreiben jeweils die zugehörigen Tabellen in diesem Verzeichnis.

# 2 · EMPIRES.DAT, VER 3.7

## 2.1 · Bezugsraum und Evidenz

[Python-Parser](database.py) · [C-Layouts](layouts.h) · [ISO-Quelle](inventar.md)

GAME/DATA/EMPIRES.DAT liegt bei ISO 166516736, Länge 181610. Raw DEFLATE ohne Wrapper ab Byte 0 liefert 963580 Bytes, SHA-256 `04a7f18f317d596045c061d90c0e2df4d23ba7310a31b4349b5839268c2055a2`. Alle folgenden Offsets gelten im entpackten Strom. Datentypen sind gepackt, LE, float = IEEE-754 binary32. Dezimalausgaben zeigen die exakten in Python eingelesenen Floatwerte. U und F mit Zahl bezeichnen UNKNOWN am jeweiligen relativen Offset.

Die Grenzen sind durch Zähler, übereinstimmende IDs, redundante Tabellen und EOF überprüft. Die Feldnamen zu Spielwerten bezeichnen die Interpretation aus den Wertereihen, Namen und Querverweisen. Die Datei enthält keine Typdeklarationen. Wo positive Werte allein kein Vorzeichen beweisen, gibt der C-Typ die verwendete Lesart an. Zeitbasis, Laufzeiteffekte und Einheiten bleiben ohne Maschinencodebeleg UNKNOWN.

## 2.2 · Globaler Aufbau

| Intervall | Aufbau |
| --- | --- |
| [0,56) | DatHeader, ab 12 elf u32 UNKNOWN |
| [56,1068) | [11 × 23 float](matrix.md), zeilenweise |
| [1068,1466) | u16 = 11, dann [Color](farben.md) × 11 |
| [1466,9953) | u16 = 212, je [Sound](tonindex.md) gefolgt von count × Sample |
| [9953,91672) | u16 = 847, dann 847 u32-Slots, ab 13343 die 845 [Graphic](grafiken.md) in Slotreihenfolge für Werte ≠ 0. Nach jedem Kopf extra × 16 UNKNOWN und bei flag ≠ 0 zusätzlich angles × 12 UNKNOWN |
| [91672,91812) | 24 UNKNOWN, [19 Tripel aus int16](geometrie.md), 2 UNKNOWN |
| [91812,101196) | 23 [Terrain](terrain.md) à 408, je Surface und UNKNOWN [45,408) |
| [101196,106308) | UNKNOWN |
| [106308,116388) | 7 [Grenzen](grenzen.md) à 1440, je Surface und UNKNOWN [45,1440) |
| [116388,127912) | UNKNOWN |
| [127912,127976) | u16 23 und 7, UNKNOWN [127916,127918), fünf int16 bei 127918 mit 64,32,16,32,16, dann UNKNOWN ab 127928 |
| [127976,134860) | [Kartenvorlagen](karten.md) gemäß 2.3 |
| [134860,147272) | u32 = 140, dann je EffectGroup und count × [Effect](effekte.md) |
| [147272,955671) | u16 = 13, dann [Zivilisationsblöcke](voelker.md) |
| [955671,963580) | u16 = 118, dann je [Research](technologien.md) und length Namensbytes |

Bei den Oberflächen ergibt ID 6 der Grenztabelle SLP 20006. In BORDER.DRS liegen nur 20000–20005. Das Verhalten bei fehlender Zuordnung ist UNKNOWN.

## 2.3 · Kartenvorlagen

u32 Anzahl 5, u32 UNKNOWN, Index ab 127984. Je 72 Bytes mit u32 ID bei +0, neun int32 bei +4, vier Paaren (u32 Anzahl, u32 UNKNOWN) bei +40. Die Detailfolge ab 128344 wiederholt pro Vorlage die neun Worte und die vier Paare bytegleich. Unmittelbar nach jedem Paar stehen Anzahl Sätze mit den Breiten 44, 24, 44 und UNKNOWN. Die letzte Anzahl ist immer null. Ausgegeben sind int32-Rohwörter, ihre Unterteilung und Bedeutung sind UNKNOWN.

## 2.4 · Zivilisationen, Einheiten und Gebäude

[2399 Objekte](objekte.md) · [2823 Aktionen](aktionen.md) · [Kampfwerte](kampf.md) · [weitere Basisfelder](basis.md)

Civ bei C, 56 float ab C+25, u8 bei C+249, u16 Slotzahl 374 bei C+250. Die u32 bei C+252+4i werden nur als Belegungsmerker benutzt. Die erste Objektposition ist C+1748. Jedes gelesene Objekt hat bei P+3 und E dieselbe ID wie der belegte Slot. Gaia enthält 299 Sätze, die anderen zwölf Zivilisationen je 175. Nächster Block direkt nach dem letzten Satz.

1. P beginnt mit ObjectPrefix. Ab +138 folgen count × 5 UNKNOWN und 6 UNKNOWN. Der Name beginnt bei P+144+5·count und belegt len Bytes inklusive Null. E folgt direkt.
2. Typ 10 und 90 enden bei E+2, Typ 20 und 25 bei E+6, Typ 30 bei E+23. Sie verwenden jeweils den Anfang von ActionPrefix. Typen 40, 60, 70, 80 verwenden den gesamten Kopf und ab E+45 je tasks × Task. Typ 40 endet hier.
3. K folgt auf die Aufgaben. Bei K steht ein u8-Basiswert. Ab K+1 je ein u16-Zähler und entsprechend viele ClassValue, zuerst Angriff, dann Rüstung. Die Werte sind vorzeichenbehaftet. Leere Listen haben weiterhin ein Zählwort.
4. R folgt auf die zweite Liste. Combat belegt 52 Bytes. Typ 60 hat neun weitere UNKNOWN und endet. Für 70 und 80 folgt Q = R+52 mit Production. Typ 70 endet bei Q+25, Typ 80 nach weiteren 16 UNKNOWN bei Q+41.

### 2.4.1 · Beispiel mit Querverweisen

| Ziv 1 | ID | P | HP | Sicht | Angriff | Rüstung | Kosten mit Flag 1 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Soldier-Archer1 | 4 | 224777 | 35 | 7 | 3/3 | 4/0 | 0/40, 1/20 |
| Soldier-Inf1 | 73 | 241072 | 40 | 4 | 4/3 | 9/−5, 4/0, 3/0 | 0/50 |
| Town_Center1 | 109 | 249494 | 600 | 7 | leer | 6/−140, 4/0 | 1/200 |

Bei ID 4 ist E = 224937, K = 225159, R = 225172 und Q = 225224. Der dritte Kostensatz 4/1/0 bleibt in der Volltabelle erhalten. Reduktion der Klassen auf eine einzelne Zahl würde etwa bei ID 73 den negativen Eintrag verlieren.

## 2.5 · Forschung und Effekte

Die vier Vorgängerslots in Research sind int16, −1 markiert freie Plätze. Der Mindestwert steht bei +23. Die drei Kostenblöcke haben hier jeweils fünf Bytes, bei Objekten sechs. Die Effekt-ID bei +33 verweist auf die Gruppennummer, −1 tritt ebenfalls auf. Die Tabellen führen Einzelbefehle in Dateireihenfolge und trennen Effekt-ID und Forschungs-ID. Der D-Operand von Op 102 steht zusätzlich pro Zivilisation in der Übersicht. Die [Sperrtabelle](sperren.md) trennt direkte und über die Mindestzahl abgeleitete Einschränkungen.

| Forschung | Offset | Vorgänger | Minimum | Ort | Effekt |
| --- | --- | --- | --- | --- | --- |
| 74 | 960609 | 0, 10, 39, 62 | 2 | −1 | −1 |
| 101 Tool Age | 962452 | 74, 100 | 2 | 109 | 95 |
| 102 Bronze Age | 962515 | 75, 101 | 2 | 109 | 96 |
| 103 Iron Age | 962580 | 76, 102 | 2 | 109 | 97 |

Die vollständigen [Forschungszeilen](technologien.md) enthalten auch Sätze ohne Dauer und ohne Forschungsort. Die Verweise bilden den gespeicherten Graphen. Die ausführbaren Prüfungen für Vorgänger, Kosten und Sperren stehen in [Abschnitt 3.9](engine.md).

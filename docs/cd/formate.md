# 1 · Datenträger und Formate

## 1.1 · Ausgangspunkt

[Prüfsummen](medium.md) · [CUE](spuren.md) · [ISO-Baum](inventar.md) · [Suffixe](typen.md) · [gepackte C-Typen](layouts.h)

Alle Intervalle sind halboffen, alle Zahlen ohne Präfix dezimal. Mehrbytezahlen sind Little Endian, außer Feldern mit Suffix `_be`. Bei Textfeldern mit fester Breite endet der gelesene Name am ersten NUL. Verbleibende Bytes sind UNKNOWN, teils ungleich null, etwa in VOICES_1.CPN ab 24. ISO-Dateinamen werden ohne Versionssuffix ;1 angezeigt.

AOE.cue benennt Track 01 als MODE1/2352 und Tracks 02–14 als AUDIO. Für ISO-Byte i gilt BIN-Offset `2352*(i div 2048)+16+(i mod 2048)`. Pro Rohsektor liegen vor der Nutzlast 16 Bytes einschließlich Modus 1 bei +15 und danach 288 weitere Bytes, deren Einzelprüfung UNKNOWN bleibt. Ab Sektor 137810 bis INDEX 00 von Track 02 bei 137960 liegen 150 zusätzliche Sektoren außerhalb des ISO. Keine Interpretation als ISO-Dateien. Die sechs CWBAUDIO.BIN liegen nur unter DIRECTX/DRIVERS, ihr Inhalt ist jeweils UNKNOWN [0,8225). DRS-Tag bina ist davon unabhängig.

ISO-Deskriptor ab 32768, Kennung CD001 bei +1, Datenträgername bei +40 (32 Bytes), Sektorzahl bei +80 u32 LE und +84 BE, Blockgröße bei +128 u16 LE und +130 BE. Wurzelrecord bei +156. IsoDir folgt ein Name ab +33. Länge 0 springt zum nächsten Sektor. Flags & 2 bedeutet Verzeichnis. Einbyte-Namen 00 und 01 sind Rückverweise. Der Baum umfasst 1496 Dateien und 24 Verzeichnisse inklusive Wurzel. Die Hashes der Verzeichnisse beziehen sich auf die Record-Bytes des jeweiligen Extents.

## 1.2 · DRS und SLP

[Alle 1012 Einträge](archive.md) · [13819 Frames](frames.md) · [Opcode-Zählung](opcodes.md)

Alle fünf Archive haben Version 1.00 und Familie tribe. DrsTable i beginnt bei 64+12i. Das umgekehrte und getrimmte Tag liefert den Typ, etwa 20 70 6c 73 → slp. DrsFile j beginnt bei table.offset+12j. Beide Offsets beziehen sich auf den Archivanfang. Die fünf Indexbereiche gehen jeweils lückenlos in den Datenbereich über. Alle Nutzdaten enden exakt am jeweiligen EOF. Die zehn shp-Einträge mit Signatur 1.10 bleiben ab +4 UNKNOWN.

791 SLPs mit 2.0N. Basis ist der Anfang des Eintrags. Frame i liegt bei 32+32i. Pro Zeile y steht Edge bei edges+4y und der u32-Start des Befehlsstroms bei commands+4y. Ein Randwert 0x8000 kennzeichnet eine leere Zeile. Für alle 570722 übrigen Zeilen bestätigt der Parser das Breiteninvariant. Folgender Pseudocode spezifiziert den Lesealgorithmus, die Gruppen sind nach dem Zahlenwert von k benannt.

```text
x = left
wiederhole
    c = read_u8()
    k = c & 15
    falls k == 15: beende Zeile
    falls (c & 3) in {0,1}:
        k = c & 3
        n = c >> 2
    sonst falls k in {2,3}: n = ((c & 240) << 4) + read_u8()
    sonst falls k in {6,7,10,11}:
        n = c >> 4
        falls n == 0: n = read_u8()
    sonst: UNKNOWN am Opcode, abbrechen
    0,2 oder 6: lies n Indizes (6 als Sonderfarbe)
    7 oder 10: lies einen Index für n Pixel (10 als Sonderfarbe)
    1,3 oder 11: keine weiteren Bytes (11 als Schattenkandidat)
    x = x + n
prüfe x + right == w
```

Endnibble E wurde auf dieser CD nicht beobachtet. Der Parser meldet in diesem Fall UNKNOWN mit Byteoffset. Die Zuordnung zu den Zeichenroutinen folgt in [Phase 4](darstellung.md).

## 1.3 · RIFF und Paletten

[243 WAVE-Dateien und Einträge](audio.md) bestehen aus Chunk bei 0 mit RIFF, WAVE bei 8 und Folgechunks ab 12. Nächster Header bei p+8+bytes+(bytes mod 2), Ende bei 8+RIFF.bytes. WaveFmt steht bei fmt-Header+8. Alle vorgefundenen Formatwörter sind 1, alle Kanalzahlen 1. data-Nutzlänge in Bytes durch Blockgröße ergibt die Samplezahl. Vier LIST-Längen überschreiten das Ende (SOUNDS 5012, 5057, 5063, 5112, jeweils UNKNOWN-Offset+4). Bei 5084 folgt LIST bereits bei 1773 direkt nach 1729 Datenbytes, ohne das im Scanner angenommene Padding. Keine Verlängerung der Audiodaten.

INTERFAC.DRS enthält elf JASC-PAL-Texte mit Tag bina. Ab +0 steht JASC-PAL, ab +10 die Version 0100, ab +16 die Zahl 256, ab +21 folgen dezimale RGB-Tripel mit variabler Zeilenlänge. 50900–50911 enthalten jeweils 256 dezimale Zeilen. 50800 ist bytegleich mit GAME/DATA/TILEEDGE.DAT. 50401 und 50402 beginnen mit BM.

## 1.4 · Kampagnen und Szenarien

[Alle 60 SCN-Streams](szenarien.md). CPN 1.00 beginnt mit Campaign, dann Mission i bei 264+520i. Die SCN-Segmente liegen ab 264+520·count unmittelbar hintereinander. Alle 36 Grenzen wurden bis EOF geprüft.

SCN 1.11 beginnt mit Scenario. Es folgen L Textbytes ab +20 und zwei u32 UNKNOWN bei +20+L und +24+L. header_size ist L+20. Raw DEFLATE beginnt bei +8+header_size. Alle 60 Decoder erreichen genau das Streamende. Die Offsets Karte, Rasterende und Schluss ab gelten ab dem **entpackten** Byte 0.

u32 bei +0 ist für alle beobachteten vorzeichenbehafteten Instanznummern eine strikte Obergrenze. Bedeutung UNKNOWN. Bei +4 steht immer 0x3f933333, als float 1.149999976158142. [8,Karte) bleibt UNKNOWN. Der Scanner testet gleiche aufeinanderfolgende u32-Werte N zwischen 32 und 255. Ab Karte+8 folgen N² Cell-Tripel. Am Rasterende E muss u32 9 stehen, danach acht Gruppen zu vier float ab E+4, Bedeutung UNKNOWN. Bei E+132 beginnen neun Folgen aus einem u32-Zähler und entsprechend vielen Placement-Sätzen von je 23 Bytes. Anschließend muss erneut u32 9 stehen. Die Kombination liefert für jeden Stream genau einen Treffer. Alle 217783 gelesenen Sätze haben bei +16 einen u16-Wert < 374. Die int32-Lesart bei +12 ergibt 233 negative Werte. Alle ersten Rasterbytes pro Zelle sind kleiner als 23. Die Lesarten der Koordinaten, Instanznummern und Zellfelder sind Strukturhypothesen. Die Suche ersetzt keinen vollständigen Präfixparser.

### 1.4.1 · Schlussblöcke bis EOF

[480 Spielersätze](spieler.md). Bei Schluss ab steht u32 9, danach folgen **acht** Sätze. Jeder beginnt mit ScenarioPlayer, Länge 80. Das u16-Längenwort 10 wird von Spieler 1 bis Spieler 8 mit jeweils einem NUL abgeschlossen. Bei +25 steht u16 9, gefolgt von neun Bytes bei +27 und neun int32 bei +36. Bedeutung UNKNOWN. Der u32-Zähler bei +76 bestimmt die Satzlänge 89+44·extra. Für alle 60 Streams gilt ab +80 ein Abschnitt UNKNOWN der Länge 44·extra und dann neun Nullbytes. Die Unterteilung innerhalb des Abschnitts ist UNKNOWN. Insgesamt ergibt sich eine Summe der Zähler von 120. Der achte Satz endet jeweils exakt am entpackten EOF.

## 1.5 · Abweichende LIST-Grenzen in SOUNDS.DRS

Die folgenden Offsets gelten ab dem RIFF-Header. Der Scanner bricht bei unvereinbaren Größen ab. Beim Eintrag 5084 ist der rohe LIST-Header um ein Byte gegenüber dem ausgerichteten Cursor verschoben.

| ID | LIST ab | u32 bei LIST+4 | Verfügbare Bytes nach Header |
| --- | --- | --- | --- |
| 5012 | 14500 | 4026531886 | 84 |
| 5057 | 41026 | 2637180971 | 84 |
| 5063 | 24998 | 2684354593 | 84 |
| 5084 | 1773 | 24 | 24 |
| 5112 | 42808 | 4026531874 | 24 |

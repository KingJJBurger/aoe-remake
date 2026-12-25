# 4 · Projektion, Bildausgabe, Ton und UI

## 4.1 · Lokale Projektion

Die Schreibstellen 0x423c4a–0x423c8e legen zwei int16-Dimensionen bei Map+0x8d96 und +0x8d98 ab. Die vorzeichenbehafteten Hälften mit Abschneiden gegen null stehen in umgekehrter Reihenfolge bei +0x8d9a und +0x8d9c. Bei 0x4b67a2–0x4b67c5 übernimmt die Ansicht die halbe Breite, halbe Höhe und eine dritte Größe nach +0x10c, +0x10e, +0x110. Die DAT-Werte bei 127918 lauten 64,32,16,32,16. Daraus folgen für diese Konfiguration 32 und 16 als Halbachsen.

### 4.1.1 · Position im Feld, 0x415bf0

Der Zweig mit P(Objekt+0x20) ≠ 0 gibt bei 0x415c12 null zurück. Für die andere Verzweigung folgen die arithmetischen Operationen bei endlichen Eingaben. Die Umbuchung zwischen Zelllisten bei 0x415d09 und die virtuellen Benachrichtigungen sind hier ausgelassen.

```text
X = max(0,X)
Y = max(0,Y)
falls X >= Breite: X = F32(Breite - F(0x54a4ec))
falls Y >= Höhe:   Y = F32(Höhe - F(0x54a4ec))
i,j = trunc(X), trunc(Y)
u,v = F32(X-i), F32(Y-j)
Zelle = P(P(Map+0x8d8c)+4*j) + 24*i
Form = U8(Zelle+4)
h,k = Tabelle(Form,u,v)
Boden = F32((U8(P(Objekt+0x1c)+5) >> 5) + F32(h))
Modus = U8(P(Objekt+8)+0x68)
falls Modus == 0 oder (Modus == 1 und Z < Boden): Z = Boden
I16(Objekt+0x28) = i16(trunc(F32(v+u)*I16(Map+0x8d9c)))
I16(Objekt+0x2a) = i16(trunc((v-Z-u+k+1)*I16(Map+0x8d9a)))
```

0x54a4ec ist der float mit Bits 0x3a83126f, 0x54a4bc ist 1.0, 0x54a4c0 ist 0. Die Bruchteile stehen nach 0x415cd7 bei ESP+0x1c für u und ESP+0x18 für v. Die Zelle speichert in Byte +5 die Höhe in den oberen drei Bits. Die unteren fünf Bits sieht auch der Schadenspfad bei 0x52b0a5. Ausgabe +0x2c/+0x2e dupliziert bei Modus 0 das Paar. Bei Modus 1 verwendet die zweite Projektion den Boden, mit der Operationsfolge v−u−Boden+k+1. Andere Modi überspringen diese zweite Ausgabe. Die Präzision der Zwischenergebnisse richtet sich nach x87.

### 4.1.2 · Hangfunktionen

[Sprungtabelle bei 0x416150](spruenge.md), Index U8(Zelle+4). Die Formeln geben die Verzweigungen für u,v im Einheitsquadrat wieder. Bei 9–12 wird die Differenz bzw. Summe vor der Weiterverarbeitung als float gespeichert. Der zusätzliche Wert k wird bei 0x415d9e initialisiert und bei 0x416038 gesetzt.

| Form | Ziel-VA | h | k |
| --- | --- | --- | --- |
| 0 | 0x415dbb | 0 | 0 |
| 1 | 0x415dc8 | min(v,1−u) | 0 |
| 2 | 0x415dfd | min(u,1−v) | 1 |
| 3 | 0x415e2e | 1−max(u,v) | 0 |
| 4 | 0x415e5d | min(u,v) | 0 |
| 5 | 0x415e86 | 1−u | 0 |
| 6 | 0x415e99 | 1−v | 1 |
| 7 | 0x415ea8 | v | 0 |
| 8 | 0x415eb5 | u | 1 |
| 9 | 0x415ec2 | max(0,v−u) | 0 |
| 10 | 0x415ef7 | max(0,u−v) | 1 |
| 11 | 0x415f2a | max(0,1−u−v) | 0 |
| 12 | 0x415f63 | max(0,u+v−1) | 0 |
| 13 | 0x415f9c | max(v,1−u) | 0 |
| 14 | 0x415fcb | max(u,1−v) | 1 |
| 15 | 0x415ff6 | max(u,v) | 1 |
| 16 | 0x416015 | 1−min(u,v) | 1 |

Bei Form >16 springt 0x415dae direkt nach 0x416040. Für diesen Pfad ist h UNKNOWN. Die Ganzzahlprojektion der Ansicht bei 0x4b7885 ist separat belegt. Mit a=SI und b=DI setzt sie int16 bei Ansicht+0x11e auf (a+b)·Halbbreite + I16(ESP+0x10), bei +0x120 auf (a−b)·Halbhöhe + I16(ESP+0x12). Die Multiplikationen behalten das untere Wort. Globale Zuordnung zum finalen Bildschirmpixel einschließlich Clipping und inverser Mausprojektion UNKNOWN.

## 4.2 · Sichtgrenzen und TILEEDGE.DAT

[Kantenlisten](kanten.md) · [256 Zuordnungen](masken.md) · [C-Strukturen](layouts.h)

Die 147304 Bytes liegen auch in INTERFAC.DRS #50800. Der Code bei 0x4b5ed4–0x4b5f2e addiert die Dateibasis zu 17 u32 bei 4·Form und zu allen von null verschiedenen Folgeoffsets. Der innere Zähler 0x2f und der Schritt 8 belegen 47 EdgePair je Form. Jeder Teil zeigt relativ zum Dateianfang auf eine Folge von Byte-Tripeln bis FF FF FF. Teil 1 von Paar 0 ist jeweils null. Alle 1581 belegten Listen haben eine Länge, die durch drei teilbar ist, und die Endmarkierung direkt vor der nächsten Grenze. Die Lesart y/links/rechts ergibt für die erste Liste ab 444 bei y=0 die Grenzen 32/32, bei y=16 die Grenzen 0/64 und bei y=32 wieder 32/32. Inklusivität der rechten Pixelgrenze UNKNOWN.

0x4ba7a0 bildet für vorhandene Nachbarn ohne Überschneidung zwischen Sichtwort und Prüfmaske die folgenden Bits. Das betrifft Feldgrenzen der Sichtmaske. Die Koordinaten beziehen sich auf das Kartenraster.

| dy / dx | −1 | 0 | +1 |
| --- | --- | --- | --- |
| −1 | 1 | 128 | 8 |
| 0 | 16 | – | 64 |
| +1 | 2 | 32 | 4 |

```text
reduziere(m):                                  // 0x4b6055–0x4b60d7
    falls m & 128: m &= ~9
    falls m & 64:  m &= ~12
    falls m & 32:  m &= ~6
    falls m & 16:  m &= ~3
    return m
gültig = alle m in 0..255 mit reduziere(m)==m, aufsteigend
index[m] = Rang von reduziere(m) in gültig, ab 0
```

Die erste Schleife 0x4b5f4c–0x4b603a nummeriert die 47 gültigen Fälle. Die zweite füllt die übrigen Positionen. 0x4ba923 liefert U8(Ansicht+0x19c+m). Bei 0x4b9345 und 0x4b934c werden die beiden Verweise mit Schritt 8 gelesen. Der Sonderfall BL=0x80 bei 0x4b9354 ersetzt den zweiten Verweis. Weitere Mischlogik ab 0x4b938a UNKNOWN.

## 4.3 · Sprites und Palette

### 4.3.1 · SLP-Operationen

0x42c386 multipliziert den Frameindex mit 32. 0x42c38c–0x42c39d subtrahiert die Hotspots bei SLP+0x38+32i und SLP+0x3c+32i von den Zielkoordinaten. 0x42c3b8 ruft 0x5489a0. Die [Zeilenregeln](formate.md) beschreiben den Datenverbrauch. In THIS_COD isoliert 0x548bf3 das untere Nibble und verzweigt bei 0x548bfc über 0x547400. Die zweite Tabelle beginnt bei 0x547440.

| Gruppe | Ziel in erster Tabelle | Befund |
| --- | --- | --- |
| 0,4,8,C | 0x548c80 | kurze Kopie, Einzelbyte-Pfad 0x53f006 |
| 1,5,9,D | 0x548d20 | Ziel um c >> 2 erhöhen |
| 2,3 | 0x548c85, 0x548d31 | lange Kopie bzw. Überspringen |
| 6 | 0x548d60 | Sonderfarbe, Maske bei 0x704040 |
| 7,A | 0x548e00, 0x548ea0 | Füllung mit Masken |
| B | 0x548f40 | Transformation des bisherigen Zielindex |
| E | 0x548c60 | [Untertabelle](spruenge.md), im Bestand nicht beobachtet |
| F | 0x5492e0 | Abschluss |

```text
Einzelpixel im geprüften Vorwärtspfad:
    normale Kopie: dst = src                              // 0x53f006
    Sonderfarbe:   dst = src OR U8(0x704040)              // 0x5403fd
    Schatten:      dst = U8(P(0x70401c)+dst)              // 0x5411bf
    Füllung:       dst = (src AND U8(0x70402c)) OR U8(0x704030)  // 0x548e68
    Sonderfüllung: dst = (src AND U8(0x70402c)) OR U8(0x704034)  // 0x549205
```

Bei 0x45355f wird (I16(Farbobjekt+0x26)+1) << 4 an 0x548760 übergeben. Die Funktion repliziert das niederwertige Byte viermal. 0x5487a0 setzt den Tabellenzeiger für die Zielumsetzung. INTERFAC.DRS #50909 ist bytegleich mit GAME/DATA/SHADOW.COL. Eine direkte Bindung an diesen Zeiger in sämtlichen Zeichenmodi bleibt UNKNOWN. Ebenfalls UNKNOWN sind sämtliche Varianten von Spiegelung, überlappender Verdeckung und die vollständige Sortierung. Ein Teil der Reihenfolge ist bei 0x4ba25a belegt. Dort laufen die Listenoffsets von 0x18 bis 0xa0 einschließlich in Schritten von 4, innerhalb einer Liste folgt der Code dem Zeiger bei +4.

### 4.3.2 · Farbänderung

[2816 RGB-Einträge](paletten.md). 0x4d5355 übergibt 0xc544 = 50500, 0x4d5374 speichert das Ergebnis. 0x4dc846 und 0x4dc859 rufen ResizePalette und SetPaletteEntries für 256 Plätze auf. Der Pfad 0x401f88–0x402021 baut sieben PaletteEntry-Werte auf und schreibt ab Index 248 über die IAT bei 0x7025d4. Index 255 ist von diesem Aufruf nicht betroffen. Die zeitliche Rotation bleibt UNKNOWN.

| Index | R | G | B | Flags |
| --- | --- | --- | --- | --- |
| 248 | 23 | 39 | 124 | 0 |
| 249 | 39 | 63 | 144 | 0 |
| 250 | 63 | 95 | 159 | 0 |
| 251 | 87 | 123 | 180 | 0 |
| 252 | 63 | 95 | 160 | 0 |
| 253 | 39 | 63 | 145 | 0 |
| 254 | 23 | 39 | 123 | 0 |

## 4.4 · Audio und Grafikgeräte

Die [Importtabelle](importe.md) enthält DirectSoundCreate, DirectDrawCreate und mciSendCommandA. 0x44c6eb ruft über 0x530fd6 die IAT-Zelle 0x702568 mit (0,this+8,0) auf. Der Rückgabewert steht bei this+0x10, bei Fehler folgt der Sprung nach 0x44c848. 0x49923c fordert bei leerem Feld +0x18 über 0x530fdc und 0x702550 ein DirectDraw-Objekt an. 0x4fb055 übergibt an 0x7028f4 die Gerätekennung aus +0x118, Befehl 0x807, Flags 0xa und einen Parameterzeiger. Mischkurve, Priorisierung, genaue Zuordnung von Tracks und Schleifen bleiben UNKNOWN. Die [WAVE-Grenzen](audio.md) und [Tonreferenzen](tonindex.md) erlauben die Zuordnung einzelner Samples nach ID. Die Audiospuren wurden nicht ausgegeben.

## 4.5 · UI und Sprachressourcen

[408 UI-Zeilen mit Byteoffsets](ui.md) · [Textindex mit 2276 Einträgen](sprache.md)

0x4394ef und 0x4394fa übergeben 0xc388 = 50056 und den String scr6 an den Aufruf bei 0x43951d. Dieser Datensatz verweist auf Palette 50500 und Cursor 51000. Die 24 Textdatensätze enthalten 17 Schlüssel pro Eintrag. Layoutauswahl über Breite I32(S+0x14) und Höhe I32(S+0x18) ab 0x43b0d3. Die vier Argumente des virtuellen Aufrufs +0x1c sind als x,y,Breite,Höhe interpretiert. Schalter A ist U32(P(S+0x574)+0x6c) ≠ 0.

| Bedingung in Prüfungsreihenfolge | +0x4b4 bei A=0 | +0x4b4 bei A=1 | +0x4b8 | Aufrufstellen |
| --- | --- | --- | --- | --- |
| ≥1024 und ≥768 | 0,20,1024,622 | 0,50,1024,592 | 795,648,220,114 | 0x43b137, 0x43b153 |
| ≥800 und ≥600 | 0,20,800,454 | 0,50,800,424 | 571,480,220,114 | 0x43b34e, 0x43b36a |
| sonst | 0,20,640,334 | 0,50,640,304 | 411,362,220,114 | 0x43b54c, 0x43b568 |

Bei A=1 erhält +0x574 ein Rechteck ab (0,20), Höhe 30, mit der gewählten Breite. Die weiteren Elemente und Ereignisbehandlung sind UNKNOWN ab 0x43b156, 0x43b36d und 0x43b56b.

In LANGUAGE.DLL besteht ein Resource-Block vom Typ 6 aus 16 Einträgen mit u16 Länge in UTF-16LE-Codeeinheiten, dann 2·L Bytes. ID = 16·(Block−1)+Slot. Die Text-ID 5170 von Objekt 4 führt bei Dateioffset 61968 zum einfachen Bogenschützen, 5183 bei 62348 zum Knüppelschläger, 5131 bei 61010 zum Dorfbewohner. Die Ressourcenfolgen 4301–4304 und 10251–10254 nennen Nahrung, Holz, Steine, Gold. Diese Reihenfolge stützt die Interpretation der Kostenarten 0–3. Direkte Indexarithmetik des Kostenfensters bleibt UNKNOWN.

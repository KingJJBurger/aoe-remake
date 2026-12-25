# 3 · Statische Analyse der Spielmodule

## 3.1 · Bezugsraum

[PE-Sektionen](pe.md) · [Importadressen](importe.md) · [Exporte](exporte.md) · [Prüfsummen der Codeabschnitte](belege.md) · [Speicheransichten](layouts.h)

Alle Funktionsadressen sind bevorzugte VA der lokalen GAME/EMPIRES.EXE, ImageBase 0x400000, Einstieg 0x535670. Keine ASLR-Laufzeitbeobachtung. Die C-Strukturen sind partielle Ansichten, kein Beleg für die gesamte Objektgröße. **Alle Feldadressen in diesem Kapitel sind hexadezimal**, auch in der Schreibweise W+84. Zahlen ohne Präfix im Pseudocode außerhalb von Adressen sind dezimal. P liest einen 32-Bit-Zeiger, I16/I32 lesen vorzeichenbehaftete Werte, U8/U16/U32 vorzeichenlose, F einen float. vcall(o,k) liest den Funktionszeiger bei P(o)+k und setzt ECX=o. Namen sind lokale Bezeichnungen. F32 markiert eine Speicherung als binary32. Zwischenwerte folgen x87, die Kontrollwortkonfiguration aller Aufrufer bleibt UNKNOWN.

PE-Offset p = u32 bei Datei+0x3c. Signatur PE 00 00 bei p. Maschinenwort 0x14c bei p+4, Sektionszahl u16 bei +6, Größe des optionalen Kopfs u16 bei +0x14. PE32-Magic 0x10b bei +0x18. Entry-RVA bei +0x28 und ImageBase bei +0x34 je u32. Sektionsrecords von 40 Bytes ab p+0x18+Kopfgröße, Name [0,8), VirtualSize, RVA, RawSize, RawOffset als u32 ab +8. Datei = RawOffset + VA − ImageBase − RVA, nur für Differenzen in [0,RawSize). Im Codebereich .text entspricht dies VA − 0x400c00. Die Adresse 0x569e28 liegt außerhalb der initialisierten Daten und ist erst im Speicher nutzbar.

GAME/AELAUNCH.DLL exportiert ActivateTribeGame. GAME/AOEHLP.DLL hat neun benannte Exporte für Hilfe und Medien. Die Ressourcen von LANGUAGE.DLL tragen Sprach-ID 1031. Der Exportsatz allein belegt keine Zuständigkeit für Simulation. Der Parser erfasst auch DATA/CLOSEDPW.EXE. Weitere Routinen dieser Module bleiben UNKNOWN ab den jeweiligen Einstiegspunkten in der PE-Tabelle.

## 3.2 · Nachrichten und Weltzeit

### 3.2.1 · Ereignisschleife 0x4d4950

Der Schreibzugriff bei 0x4011fd setzt die Tabelle 0x54a000. Slot +4 enthält 0x4d4950, +0xb8 enthält 0x408470. Die IAT-Zellen 0x70282c, 0x702830, 0x702834, 0x702838 sind GetMessageA, DispatchMessageA, TranslateMessage und PeekMessageA.

```text
wiederhole ab 0x4d496b:
    aktiv = U32(G+18) != 0 und U32(G+1b0) == 4
    falls aktiv und P(G+18c) != 0:
        aktiv = (call_50c840(P(G+18c)) == 0)
    falls aktiv:
        falls PeekMessageA(&m,0,0,0,1) == 0:
            vcall(G,0xb8)
            weiter
        falls m.message == 0x12: verlasse Schleife
        falls vcall(G,0xb4,&m) == 0: weiter
    sonst:
        falls GetMessageA(&m,0,0,0) == 0: verlasse Schleife
    TranslateMessage(&m)
    DispatchMessageA(&m)
gib m.wParam zurück
```

0x408470 ruft 0x4d74e0. Bei Erfolg und freiem Sperrfeld G+119c wird dieses gesetzt und bei 0x408716 gelöscht. Im Zustand 4, 5 oder 6 gelangt der Pfad bei 0x4086fe über P(G+bdc) zu 0x43bc90, sofern U32(0x564560)=0 und der Zeiger belegt ist. Dort sperrt 0x43bcb7 den Eintritt bei unsigned(timeGetTime()−U32(this+5ac)) < U32(this+5a8). Die Schwelle stammt bei 0x439357 aus einer weiteren Struktur. Diese Prüfung allein belegt keine Simulationsfrequenz. Bei 0x439343 wird W aus dem Feld +3f4 des übergebenen Kontexts nach this+5a4 übernommen.

0x43bde4 setzt in einem Zweig die Schleifenzahl auf 1. 0x43bdf5 überspringt den Schleifenkörper bei einer Zahl ≤ 0. Für U32(0x55f524)=0 und U32(this+7a4)=0 ruft 0x43be38 den Slot +bc von W auf. Sowohl die Tabelle 0x54d938 (Schreibstelle 0x46223d) als auch 0x551e48 (0x500989) enthalten dort 0x503390. Bei AL=1 setzt 0x43be4b das Sperrfeld this+7a4 auf 1. Die vollständige Bestimmung der Schleifenzahl ab 0x43bcd3 und der alternative Pfad 0x43be0c bleiben UNKNOWN.

### 3.2.2 · Weltschritt 0x503390

Die IAT-Zelle 0x7028f0 liefert timeGetTime. Der Faktor bei 0x551e20 ist float mit Bits 0x3a83126f, also 0.0010000000474974513. Funktion 0x532e78 setzt vor FISTP temporär die Rundungsbits auf Abschneiden und stellt das Kontrollwort wieder her. Folgender Ausschnitt abstrahiert Zeitmessungen und die internen Effekte der benannten Aufrufe.

```text
U32(W+f8) = U32(W+f4)
N = P(P(W+58)+14)
s = call_507f30(N,U32(W+4))
falls s == 0:
    U32(W+c) = 0
    gib U8(W+1d) zurück
seed(U32(W+78))
t = timeGetTime()
call_503320(W,t)
call_503350(W,t)
initial = falsch
falls s == 0xffffffff:
    initial = U32(W+14) == 0
    ms = 0 falls initial sonst min(100,u32(t-U32(W+14)))
sonst: ms = u32(s)
U32(W+14) = t
U32(W+8) = U32(W+4)
falls U8(W+1c) == 0 oder s != 0xffffffff:
    U32(W+4) = u32(U32(W+4) + trunc(ms * F(W+18)))
U8(W+1c) = 0
U32(W+c) = u32(U32(W+4) - U32(W+8))
falls U32(W+c) != 0 oder initial:
    call_41f0b0(P(W+58))
    call_45f360(P(W+5c))
    F(W+84) = F32(U32(W+c) * F(0x551e20))
    U32(0x6ff200) += 1
    für i von 0 bis I16(W+3c)-1 mit belegtem Spieler p = P(P(W+40)+4*i):
        U32(W+b4+4*i) += U32(W+c)
        vcall(p,0x7c)
        call_519670(p+58)
    r = next15()
    für jeden belegten Spieler in gleicher Reihenfolge: vcall(p,0x80)
    seed(r)
    U32(W+b4+4*U32(W+b0)) = 0
    U32(W+b0) += 1
    falls I32(W+b0) >= I16(W+3c): U32(W+b0) = 0
    vcall(W,0xc4)
U32(W+78) = next15()
call_507f10(N,U32(W+78))
```

Nach 0x5035ad folgen weitere Pfade, UNKNOWN. Der Zweig mit s = −1 begrenzt die Zeit **vor** Multiplikation. Eine pauschale Rate von 20 Hz lässt sich aus diesem Code nicht ableiten.

### 3.2.3 · Pseudozufall 0x532a70 und 0x532a80

```text
seed(x): U32(0x5684c0) = x
next15():
    x = u32(214013 * U32(0x5684c0) + 0x269ec3)
    U32(0x5684c0) = x
    return (x >> 16) & 0x7fff
```

Der Multiplikator ergibt sich aus 1+4·(256·(1+8·26)−1). Bei 0x503557 wird nur der zuvor zurückgegebene 15-Bit-Wert als neuer Zustand gesetzt. Das ist für reproduzierbare Züge relevant.

## 3.3 · Kampf

### 3.3.1 · Serialisierung und Klassen

0x4a8f30 ruft 0x46e2d0, danach folgen bei 0x4a8f5e bis 0x4a8fc7 Aufrufe von 0x465750 mit Basisbyte +100, Angriffszähler +108 und vier Bytes pro Eintrag aus +10c, anschließend Rüstungszähler +102 und Einträge aus +104. Das entspricht K im [DAT-Schema](datenmodell.md). Die Felder +110, +114, +118, +120, +124, +126 werden mit 2,4,4,4,2,2 Bytes in dieser Reihenfolge übergeben und entsprechen R+0, +2, +6, +10, +14, +16 dezimal. Der Typ von R+0 wird durch 0x52b069 als vorzeichenbehafteter Tabellenindex gestützt.

```text
Abwehr(D,klasse):                              // 0x4a9144 und 0x52b0c6
    v = U8(D+100)
    für i von 0 bis I16(D+102)-1:
        p = P(D+104) + 4*i
        falls I16(p) == klasse: v = I16(p+2)
    return v
Klassenwert(D,A):                              // 0x4a9120
    summe = 0
    für i von 0 bis I16(A+108)-1:
        p = P(A+10c) + 4*i
        d = I16(p+2) - Abwehr(D,I16(p))
        falls d > 0: summe = F32(summe + F32(d))
    return trunc(max(1,summe))
```

Bei doppelten Verteidigungsklassen gewinnt der letzte Treffer. Die Konstante bei 0x54f080 ist double 0. Der Mindestwert wird bei 0x4a91b6 als 0x3f800000 verglichen. Die Rolle des Werts bei der Auswahl von Angriffszielen bleibt UNKNOWN.

### 3.3.2 · Trefferzweig und tatsächlicher Abzug

In den Tabellen 0x552c90 und 0x550e88 verweisen +68 und +6c auf 0x52aff0 und 0x52b060. Andere Tabellen können abweichen. 0x52af91 erzeugt nach einem Ereignisaufruf den ganzzahligen Testwert `trunc(100*next15()/32767)`. Bei I16(P(Angreifer+8)+126) < Testwert überspringt 0x52afae den Aufruf am Ziel. Sonst liefert Angreifer-Slot +e8 einen Faktor, der vor dem Aufruf bei 0x52afde als float gespeichert wird. Die Berechnung dieses Faktors ist UNKNOWN.

```text
Schaden(Z,n,angriffe,faktor,arg4,arg5):          // 0x52b060
    D = P(Z+8)
    j = I16(D+110)
    m = 1
    falls j >= 0 und P(Z+1c) != 0:
        W = P(P(Z+c)+3c)
        zeile = P(P(W+54)+4*j)
        m = F(zeile + 4*(U8(P(Z+1c)+5) & 31))
    summe = 0
    für i von 0 bis n-1:
        p = angriffe + 4*i
        d = (I16(p+2)-Abwehr(D,I16(p))) * faktor * m
        falls d > 0: summe = F32(summe + F32(d))
    return summe
Abzug(Z,args):                                 // 0x52aff0
    F(Z+30) = F32(F(Z+30) - vcall(Z,0x6c,args))
    falls arg5 != 0: vcall(Z,0x140,...)         // Nebenwirkungen UNKNOWN bei 0x52b040
    falls I32(Z+30) < 0x3f800000: F(Z+30) = 0
```

0x552ed0 enthält double 0. Der zweite Pfad setzt keine Untergrenze von 1 auf die Summe. Die Schwelle bezieht sich bei 0x52b049 auf die verbleibenden Trefferpunkte. Testfall mit DAT Ziv 1, ID 4 gegen 73, beide Faktoren 1 ergibt Klasse 3 mit 3−0 = 3. Ein leerer Angriff ergibt im ersten Pfad 1, im zweiten 0.

### 3.3.3 · Klassenboni

0x4a8bf0 liest den Selektor als u8. Die Sprungtabelle 0x4a8db4 ist ab Selektor 6 indiziert. 8 führt zu 0x4a8c38, 9 zu 0x4a8cad.

```text
w = u16(trunc(wert))
liste = Verteidigung falls selektor == 8 sonst Angriff bei selektor == 9
für eintrag in liste:
    falls eintrag.klasse == (w >> 8):
        eintrag.wert = i16(eintrag.wert + (w & 255))
        abbrechen
```

Hier gewinnt der erste Treffer. Beispiel DAT 137526, Op 4, C=8, D=1026.0 ergibt mit diesem Decoder Klasse 4 und Betrag 2. Die Anbindung an Op 4 steht in Abschnitt 3.9.3. Der direkte Schreibpfad 0x4a8b0e verwendet das hohe Byte dagegen als Listenindex.

## 3.4 · Raster, Erreichbarkeit und Kollision

0x417e00 liefert bei negativen Koordinaten 0. Ist I32(obj+7c) gleich −1, ruft der Code 0x4c0870 mit einer über I16(P(obj+8)+66) gewählten Zeile auf. Andernfalls ruft er 0x4c0980. Bei ausbleibender Tabelle folgt 0. 0x4c0350 liest aus einer vorhandenen Tabelle das Byte U8(P(P(T+408)+4·y)+x).

```text
Umkreis(T,id,x,y,r):                         // 0x4c03b0, gültiger endlicher Radius
    n = trunc(r)
    m = P(T+518)
    für a von max(0,x-n) bis min(I32(m+8)-1,x+n):
        für b von max(0,y-n) bis min(I32(m+c)-1,y+n):
            falls sqrt((x-a)^2+(y-b)^2) <= r und Raster(T,a,b) == id: return 1
    return 0
```

0x4c0370 nimmt die Vergleichs-ID aus der Startzelle. Das belegt einen Umkreistest auf Raster-IDs. A*, Heuristik, Kosten, Auflösung gleichwertiger Pfade und dynamische Kollisionen sind UNKNOWN. Offene Anschlussstellen sind 0x4c0870 und 0x4c0980. Eine eindeutige Adresse des eigentlichen Wegsuchers ist UNKNOWN.

## 3.5 · Ressourcen und Zielwahl

### 3.5.1 · Mengenübertragung bei 0x451a76

Serialisierung 0x46e316–0x46e368 legt die Verbindung von E+29, E+33 und E+35 dezimal zu Prototyp+e4, +e8 und +ea nahe. E+29 ist der Arbeitsfaktor. Bei Ziv 1 stehen für Forager, Hunter und Miner-Stone jeweils 0.44999998807907104, für Lumberjack 0.550000011920929. Die tatsächliche Rate hängt von weiteren Feldern ab.

```text
O = P(Aktion+8)
D = P(O+8)
Spieler = P(O+c)
W = P(Spieler+3c)
T = P(Aktion+30)
falls U32(P(0x564570)+9a8) != 0: roh = F(Quelle+44)
sonst: roh = F32(F(W+84)*F(D+e4)*F(T+1c))
roh = min(roh,F(Quelle+44))
k = I16(T+16)
m = 1 falls k == -1 sonst F(P(Spieler+50)+4*k)
gut = F32(m*roh)
limit = F32(I16(D+7c)*m)
falls limit-F(O+44) < gut:
    rest = F32(limit-F(O+44))
    über = gut-rest
    gut = F32(gut-über)
    roh = F32(roh-über/m)
vcall(Quelle,0x7c,-roh,1,1)
vcall(O,0x7c,gut,1,0)
```

Die Quelle ist der eingehende EDX-Zeiger. Sonderfälle bei m=0 und die Bedeutung aller Zustandswechsel ab 0x451b76 sind UNKNOWN. Die Identität der virtuellen Buchungsfunktionen ist objektabhängig.

### 3.5.2 · Ablagekandidaten bei 0x4515c8 und 0x49d0e0

Forager hat 109/68, Lumberjack 109/103. Das entspricht Town_Center1, Granary und Storage_Pit1. 0x4515f2 übergibt den Arbeiter als siebten Parameter, 0x451625 übergibt null. Für gültige nichtnegative Koordinaten gilt im untersuchten Zweig

```text
beste = null
zone = -1 falls Arbeiter == null sonst call_417e00(Arbeiter,trunc(x),trunc(y))
für jeden Knoten ab P(Liste+4), nächster = P(Knoten+4):
    Z = P(Knoten)
    falls I16(P(Z+8)+10) weder ID1 noch ID2: weiter
    falls U8(Z+48) != 2: weiter
    falls zone >= 0 und call_417e00(Arbeiter,trunc(F(Z+38)),trunc(F(Z+3c))) != zone: weiter
    d = F32((x-F(Z+38))²+(y-F(Z+3c))²)
    falls beste == null oder d < bestwert: beste = Z, bestwert = d
return beste
```

Der Statusfilter ist im Aufrufer eingeschaltet. Bei gleichem Abstand bleibt der frühere Listeneintrag erhalten. Die Sonderkoordinaten −1/−1 nehmen ab 0x49d191 einen direkten Rückgabepfad. Vollständiger Weg zur Gutschrift auf das Spielerkonto UNKNOWN ab Zielübergabe 0x4515fc.

## 3.6 · Sicht und Erkundung

[34 vollständige Masken](sicht.md). 0x40a150 und 0x40a340 verarbeiten für nichtnegative Indizes maximal Index 16, Basis 0x55e8f0 oder bei gesetzter Variante 0x55e938. Ein u32-Zeiger je Index zeigt auf int32-Tripel dy, links, rechts. Ende bei dy=999. Die globale Tabelle 0x569e28 enthält 32-Bit-Zeilenzeiger. Die lokale Tabelle hat ein Byte je Zelle.

```text
für (dy,l,r) in Maske:                            // 0x40a1f9
    y = cy+dy
    falls y < 0 oder y >= I32(V+18): weiter
    für x von max(0,cx+l) bis min(I32(V+14)-1,cx+r):
        c = Adresse des lokalen Zählers U8(P(P(V)+4*y)+x)
        g = Adresse der Maske U32(P(0x569e28+4*y)+4*x)
        n = u8(*c + 1)
        falls n == 0:
            U32(V+1c) += 1
            registriere (x,y) via 0x5195d0, optional auch für zweite Liste
            n = 1
            *g |= U32(V+2c)
        falls n == 1:
            falls Markierung aktiv: U8(Zelle+9) = 15
            *g |= U32(V+24)
        *c = 249 falls n == 250 sonst n
```

Bei 0x40a401–0x40a421 wird n = u8(*c−1) berechnet, Ergebnis 255 durch 0 ersetzt. Bei n=0 erhält die optionale Zellmarkierung 128 und die Maske wird mit U32(V+28) UND-verknüpft. Dann wird n gespeichert. Das ergibt verschiedene Pfade für neu erkundete und wieder sichtbare Zellen. Verhalten bei anderen globalen Modi, Verdeckung durch Hindernisse und Auswahl der Variante pro Objekt bleiben UNKNOWN bei 0x40a150.

## 3.7 · KI

[3521 AI-Zeilen](strategien.md) · [510 PER-Zeilen](profile.md). Byteoffsets zählen ab Dateibeginn einschließlich CRLF. Der Scanner überspringt leere Zeilen und den Teil ab // und trennt an Leerraum. Die AI-Tabelle lässt das zweite Token, den Namen, aus. B, U, R, C, T stehen direkt vor der dezimalen ID. Beobachtet wurden 870 B, 1125 U, 1055 R, 162 C und 309 T. Zwei T haben kein fünftes Feld, fünf U und ein R haben eines. ARCHER_1.AI verknüpft B109 mit Town_Center1 und C101 mit Tool_Age. Die PER-Dateien enthalten 490 Zahlenpaare, acht END, sechs DEFAULT und sechs VC-Anweisungen. AGGRES_1.PER nennt 36, 16, 26 in Kommentaren als Gruppenanzahl, Minimum und Maximum mit Werten 2, 3, 7. PASSIV_1.PER setzt alle drei auf 0.

Der Angriffszweig lässt sich über Diagnoseadressen 0x5621ec, 0x5621cc, 0x5621a8 und 0x562164 identifizieren. Der Ausschnitt gilt nach den vorgelagerten Filtern, ohne die Nebenwirkungen der Protokollierung.

```text
ziel = I32(Gruppe+184)                             // 0x472a45
plan = I32(Gruppe+1d0)                             // 0x472a92
falls plan != -1: gehe zum Planzweig 0x472f11      // UNKNOWN
falls U32(ESP+44) != 0: gehe zu 0x472bd8           // ESP bei 0x472b8a
falls call_4f13b0(call_417d60(EBX)) != 600: gehe zu 0x472bd8
falls call_4f13e0(call_417d60(EBX)) == 27: gehe zu 0x472bd8
protokolliere belegten Angreifer und springe zu 0x472f11
```

Das ist ein Teil der Angriffsauswahl. Vollständige Prioritäten, Trigger, Bedeutung der optionalen Felder und die Bindung der PER-Nummern an Entscheidungspfade bleiben UNKNOWN.

## 3.8 · Netzwerk und Rundenfreigabe

DPLAYX.dll wird über Ordinal 1, 2 und 4 importiert. Ein direkter Nachweis für eine rundenweise Barriere liegt bei 0x50a590 vor. Slotstatus prüft 0x50cc40.

```text
bereit(N):
    falls U32(N+1028c)==0 oder U32(N+10448)!=0 oder I32(N+1060c)==4: return 0
    für i von U16(N+107c6) bis U16(N+107c4) einschließlich:
        falls i < 1 oder i > U16(N+10478): weiter
        falls U32(N+10788+4*i) nicht in {2,5}: weiter
        falls U32(N+107d4+4*i) < U32(N+10270): return 0
    return 1
```

Bei 0x509105 wird im Zweig mit I32(N+1060c)<5 oder U32(N+10270)<6 ein kleineres U32(Paket+4) als Regression verworfen. Bei Annahme setzt 0x509151 den Slotstand auf u32(U32(Paket+4)−U8(N+10644)). 0x507fac und 0x508044 bilden die Gegenrichtung mit Runde plus Verzögerung.

1. Bei U32(N+1028c)=0 liefert 0x507f43 im Modus 4 den Wert 0, sonst −1. Bei aktivem Zweig sperrt 0x507f70 einen Index oberhalb des Limits.
2. Vor der Barriere gibt es weitere Rückgaben, etwa 0x5080b9 bei verbleibenden Teilschritten und Runde >6. 0x4fa053 vergleicht U32(T+134)+U32(T+228) gegen (U32(T+11c)−U32(T+124))·U32(T+12c), jeweils modulo 2³². Bei Unterschreitung folgt 0, sonst wird T+124 dekrementiert und T+12c zurückgegeben. T=P(N+10588).
3. Bei erfolgreicher Barriere und Modus 5 setzt 0x4f9faf den Restzähler T+124 aus T+11c. 0x508364 erhöht N+10270, 0x50836c ruft 0x5093a0 mit der neuen Runde auf. 0x4f9ee0 setzt T+23c auf 1 und liefert T+12c. Dieselben Felder T+11c und T+12c werden bei 0x4fa284 für die protokollierte Rundendauer multipliziert.
4. 0x4adae2 prüft die Rundenkennung +4 vor dem Weltzeitvergleich +0. Diagnosezweige bei 0x4adb45, 0x4adbaa, 0x4adbff, 0x4adc54, 0x4adca9 und 0x4adcfe ordnen den weiteren Wörtern von Sync32 Zufall, Sicht, Prüfsumme, Position, Aktionen und Hindernisse zu. 0x507f10 übergibt den nächsten Zufallswert an 0x4ad960.

Die Befunde stützen eine Lockstep-Barriere. Paketformat jenseits der lokal verfolgten Felder, vollständige Zeitüberschreitungen ab 0x5080f0, Reihenfolge simultaner Befehle und Wiederherstellung nach Abweichung sind UNKNOWN.

## 3.9 · Forschung, Kosten und Effekte

### 3.9.1 · Zustände und Abhängigkeiten

L = P(Spieler+25c), S[i] = ResearchState32 bei P(L)+8·i, D[i] = Research32 bei P(P(L+8))+0x3c·i. P(L+c) ist der Spieler. Die Serialisierungsaufrufe bei 0x519d08–0x519e7f erklären den Unterschied zwischen 54 Bytes Dateikopf und 60 Bytes im Speicher. Beispielsweise werden die drei Kostentripel auf die Arrays +e, +14 und +1a verteilt. Die Mindestzahl landet bei +c und der Ort bei +28. Siehe [C-Ansichten](layouts.h) und [Datensätze](technologien.md).

| I16(S+4) | Beobachtete Wirkung | Beleg |
| --- | --- | --- |
| −1 | gesperrt | 0x51ab05 |
| 0 | nicht freigegeben | 0x51a83e |
| 1 | Kostenprüfung zulässig | 0x51a4b2 |
| 2 | Fortschritt wird addiert | 0x51a1b5 |
| 3 | als erfüllter Vorgänger gezählt | 0x51a7bc |

Für gültige IDs und endliche Fortschrittswerte gilt der folgende Ablauf. Der rekursive Aufruf findet vor den Sonderbehandlungen der drei Zeitalter statt.

```text
Prüfe(L):                                             // 0x51a730
    offen = 0
    für i von 0 bis I16(L+4)-1:
        falls S[i].state == 2:
            offen += 1
            weiter
        falls S[i].state nicht in {0,1}: weiter
        offen += 1
        treffer = 0
        für j in D[i].prerequisites in Slotreihenfolge:
            falls j >= 0 und S[j].state == 3: treffer += 1
        falls treffer < D[i].minimum: S[i].state = 0
        sonst falls D[i].duration <= S[i].progress:
            Abschluss(L,i)                           // 0x51a818
            offen -= 1
        sonst: S[i].state = 1
    r = P(P(L+c)+50)+9c
    falls offen == 0 und (U32(r) & 0x7fffffff) == 0: F(r) = 1
    return 1

Abschluss(L,i):                                      // 0x51a100
    falls S[i].state nicht in {0,1,2}: return 0
    S[i].state = 3
    falls D[i].effect >= 0:                          // 0x519c40
        vcall(P(P(P(L+8)+8)+4c),0x8,D[i].effect,P(L+c))
    Prüfe(L)                                         // 0x51a135
    falls i in {101,102,103}: call_4ef9f0(P(P(L+c)+878),i-101)
    return 1

Fortschritt(L,i,dt):                                 // 0x51a1a0
    falls S[i].state != 2: return 0
    S[i].progress = F32(S[i].progress + dt)
    falls D[i].duration > S[i].progress: return 1
    Abschluss(L,i)
    return 0
```

Der Aufrufer bei 0x4ac521 verwendet die ID I16(Aktion+40). Für O=P(Aktion+8) und W=P(P(O+c)+3c) setzt 0x4ac4ef den Wert dt auf F32(F(W+84)·F(P(O+8)+e4)). Bei U32(P(0x564570)+9a8) ≠ 0 setzt 0x4ac4e5 dt auf 1000.0. Bedeutung des Abschlussmerkers bei 0x51a88d und aller Folgeereignisse von 0x4ef9f0 UNKNOWN.

### 3.9.2 · Finanzierbarkeit und Buchung

R[k] bezeichnet F(P(Spieler+50)+4·k). Die Kostenfolge durchläuft j=0,1,2 und liefert nur (resource[j],amount[j]) mit resource[j] ≥ 0 und flags[j] ≠ 0. Die Prüfung hinterlegt im optionalen Ausgabewort die erste scheiternde Ressourcen-ID oder −1 bei falschem Status. Die Schwelle bei 0x552480 ist float 0. Der Zugriff auf Slot 29 vergleicht die Bits als int32.

```text
Start(i,buchen):                                     // 0x51a590, Prüfung 0x51a470
    falls S[i].state != 1: Fehler(-1), return 0
    ersatz = I32(P(Spieler+50)+74) >= 0x3f800000
    reserve = R[3] falls ersatz sonst 0
    für (k,betrag) in Kostenfolge(D[i]):
        falls ersatz und k == 3:
            x = reserve - betrag
            reserve = F32(x)
            falls x < 0: Fehler(k), return 0
        falls R[k] < betrag:
            falls R[k]+reserve < betrag: Fehler(k), return 0
            reserve = F32(reserve - (betrag-R[k]))
    falls buchen == 0: return 1
    für (k,betrag) in Kostenfolge(D[i]):              // 0x51a5df
        falls betrag <= R[k]: R[k] = F32(R[k]-betrag)
        sonst:
            R[3] = F32(R[3]-(betrag-R[k]))
            R[k] = 0
    S[i].state = 2                                   // 0x51a64a
    return 1
```

Die Prüfung ändert allein die lokale Reserve. Das Konto 3 wird erst im Buchungsdurchlauf verändert. Die Herkunft der Freigabe in Slot 29 ist UNKNOWN ab 0x51a49a.

### 3.9.3 · Effektgruppen und Zielauswahl

Die Tabelle 0x54a948, gesetzt bei 0x41dce3, enthält bei +8 den Einstieg 0x41dd90. Für gültige Gruppennummer g im Objekt E gilt G=P(E+4)+0x2c·g. Die Schleife liest I16(G+24) Befehle Effect32 bei P(G+28)+0xc·j. Gegenüber den [11 Dateibytes](effekte.md) sind die Operanden bei +2,+4,+6,+8 ausgerichtet. +1 bleibt UNKNOWN.

```text
für op in G:                                         // 0x41ddbe
    falls op.code == 102:
        i = i16(trunc(op.d))                         // 0x41ddd1
        für j in (alle IDs falls i < 0 sonst nur i): // 0x4c99f0 → 0x51aac0
            falls S[j].state != 3: S[j].state = -1
für op in G:                                         // 0x41ddf8 → 0x455b10
    falls op.code <= 5: verteile gemäß Tabelle
```

0x51ab10 setzt bei umgekehrtem Schalter nur −1 auf 0. Die [Sperrtabelle](sperren.md) betrachtet die Zivilisationsgruppen isoliert. Beispiel Gruppe 83 sperrt 47. Forschung 117 bei DAT 963514 verlangt 103 und 47 bei Minimum 2. Die fehlende Voraussetzung erzeugt im Prüfpfad Status 0, sofern der Satz zuvor Status 0 oder 1 hatte.

| Op | VA laut 0x455c4c | Aufruf im Spielerobjekt |
| --- | --- | --- |
| 0 | 0x455b6e | 0x517fc0(A,B,D,C) |
| 1 | 0x455b91 | bei A≥0 und B=0 0x517880(A,D), bei A≥0 und B≠0 Slot +78(A,D,0) |
| 2 | 0x455bcb | bei A≥0 0x5178d0(A,B) |
| 3 | 0x455be4 | 0x518320(A,B) |
| 4 | 0x455bf7 | 0x5180e0(A,B,D,C) |
| 5 | 0x455c17 | 0x518200(A,B,D,C) |

Die sechs Fälle und Op 102 decken alle 708 gespeicherten Befehle ab. Bei Op 1 mit B=0 schreibt 0x51789a D nach R[A], falls 0 ≤ A < I16(Spieler+4c). Bei Op 2 und belegtem T=P(P(Spieler+24)+4·A) setzt 0x459fa4 U8(T+52)=u8(B). 38 dieser Befehle setzen 1, einer setzt 0. Bei Op 3 und belegten Prototypen A und B ruft 0x518370 auf allen Instanzen von A den Slot +58 mit dem Zeiger auf B auf. Danach ruft 0x518386 Slot +4 auf A mit B auf. Die Auflösung dieser beiden virtuellen Aufrufe, der alternative Ressourcenpfad bei 0x455bc6 sowie die vollständigen Wirkungen von Op 0 und 5 sind UNKNOWN.

```text
Op4(Spieler,A,B,D,C):                                 // 0x5180e0
    falls A >= 0: IDs = [A]
    sonst falls B >= 0: IDs = 0 bis I16(Spieler+22)-1
    sonst: return
    für i in IDs:
        T = P(P(Spieler+24)+4*i)
        falls T == 0 oder (A < 0 und I16(T+14) != B): weiter
        falls P(Spieler+28) != 0:
            für K ab P(P(Spieler+28)+4) bis null, nächster P(K+4):
                falls P(P(K)+8) == T: vcall(P(K),0x4c,D,u8(C))
        vcall(T,0xc,D,u8(C))
```

Bei Tabelle 0x54f038 (0x4a7e27) führt Slot +c nach 0x4a8bf0. Hier gilt die folgende Teilzuordnung. Die Anpassungen der Instanzen bei 0x518134 und 0x5181c3 sind UNKNOWN.

| Selektor | Änderung an T | VA |
| --- | --- | --- |
| 0 | int16 +26 addiere trunc(D) | 0x45912d |
| 1 | float +28 addiere D | 0x45913e |
| 2 | uint8 +2c addiere trunc(D) | 0x45914c |
| 3 | float +30 addiere D | 0x45915c |
| 4 | float +34 addiere D | 0x45916a |
| 5 | float +b8 addiere D | 0x4f091b |
| 6 | float +c4 addiere D | 0x4a8c21 |
| 8,9 | Klassenwert gemäß 3.3.3 | 0x4a8c38, 0x4a8cad |
| 10 | float +120 addiere D | 0x4a8d22 |
| 11 | int16 +126 addiere trunc(D) | 0x4a8d39 |
| 12 | float +114 addiere D | 0x4a8d50 |
| 13 | float +e4 addiere D | 0x46e28b |
| 14 | int16 +7c addiere trunc(D) | 0x459178 |
| 15 | uint8 +100 addiere trunc(D) | 0x4a8d67 |
| 16 | int16 +124 addiere trunc(D) | 0x4a8d85 |
| 18 | int16 +110 ersetze durch trunc(D) | 0x4a8d9c |

Ganzzahlergebnisse werden auf die Feldbreite gekürzt. Die Serialisierung bei 0x4f0960 nach dem Aufruf von 0x4592b0 verbindet +b8 mit E+2 im DAT. 0x452956 ruft 0x4a8f30 und übergibt anschließend dreimal sechs Bytes ab +148, dann je zwei Bytes ab +15a und +15c. Dies entspricht Q+0, Q+18 und Q+20 dezimal. Die Basisfunktion 0x459110 verwendet die zwei Tabellen 0x4591a8 und 0x45918c. Andere Selektoren erreichen dort das Ende bei 0x459185 ohne Änderung. Abweichungen für andere virtuelle Tabellen sind UNKNOWN.

### 3.9.4 · Querverweise zum Objektkopf

Die Schleifen bei 0x4592b0–0x4597ac erlauben folgende Zuordnung. P ist hier der Objektanfang in der Datei. T bezeichnet den Prototyp. Die [Basiswerte](basis.md) sind für alle 2399 Sätze ausgelesen.

| P relativ dezimal | T relativ hex | Bytes | VA der Übergabe |
| --- | --- | --- | --- |
| 3, 5, 7, 9 | 10, c, e, 14 | je 2 | 0x45938b–0x4593b8 |
| 18, 20 | 26, 28 | 2, 4 | 0x459406, 0x459415 |
| 24, 25, 29, 33 | 2c, 30, 34, 38 | 1, 4, 4, 4 | 0x459424–0x459451 |
| 48 | 52 | 1 | 0x4594ca |
| 67, 70 | 66, 7c | je 2 | 0x459551, 0x45956f |
| 116+7j, 118+7j, 122+7j für j=0..2 | 6a+2j, 70+4j, 88+j | 2, 4, 1 | 0x4596f1, 0x459704, 0x45971a |
| 137 | 93 | 1 | 0x459732 |
| E+0 nach dem Namen | 12 | 2 | 0x459812 |

Die fünf Bytes pro Eintrag ab P+138 sind ungewöhnlich. Für q=P(T+94)+8·j wird zuerst ein Wort aus dem referenzierten Objekt bei P(q)+72 übergeben. Dann folgen ein Wort aus q+4 und ein Byte aus q+5. Diese beiden Speicherquellen überlappen sich bei 0x45977e und 0x459795. Die Bedeutung bleibt UNKNOWN.

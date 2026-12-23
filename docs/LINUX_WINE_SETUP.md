# Original *Age of Empires (1997)* unter Linux mit Wine starten

Diese Anleitung beschreibt einen reproduzierbaren, distributionsunabhängigen Weg, das Original-Spiel **Age of Empires (1997, v1.0)** von einer Original-CD bzw. einem `.iso`-Image unter Linux mit **Wine** (inkl. modernem Wine 10 WoW64 und Wayland/Xwayland) stabil zum Laufen zu bringen.

Alle Daten werden sauber im Benutzerverzeichnis unter `$HOME/.local/share/aoe-wine` abgelegt — es sind **keine Root-/sudo-Rechte** für das Mounten oder Starten nötig.

---

## Voraussetzungen

* Original-CD-Image als `.iso` (hier als `$AOE_ISO` bezeichnet)
* Installierte Pakete:
  * `wine` (getestet mit Wine 10.0 WoW64)
  * `xorriso` (zum Entpacken des ISO-Images ohne `sudo mount`)
  * `python3` (zum Auslesen der exakten Dateizuordnung aus `AOESETUP.EXE` / `SETUPENU.DLL`)
  * `curl` (zum Herunterladen von `cnc-ddraw`)
  * Optional: `icoutils` (`icotool`) für das Desktop-Icon aus `EMPIRES.ICO`

Beispiel (Debian/Ubuntu):
```bash
sudo apt install wine xorriso python3 curl icoutils
```

---

## Variablen festlegen

Für alle folgenden Schritte:

```bash
export AOE_ISO="/pfad/zur/AOE.iso"
export AOE_BASE="$HOME/.local/share/aoe-wine"
export WINEPREFIX="$AOE_BASE/prefix"
export AOE_CD="$AOE_BASE/cdrom"
export AOE_DIR="$WINEPREFIX/drive_c/AoE"
```

---

## Schritt 1: CD-Image entpacken

Statt das ISO nach jedem Neustart neu zu mounten, wird es einmalig entpackt:

```bash
mkdir -p "$AOE_CD"
xorriso -osirrox on -indev "$AOE_ISO" -extract / "$AOE_CD"
chmod -R u+w "$AOE_CD"
```

---

## Schritt 2: Wine-Prefix & virtuelles CD-Laufwerk `D:` einrichten

1. Prefix initialisieren (ohne Mono/Gecko-Dialoge):
   ```bash
   WINEDLLOVERRIDES="mscoree,mshtml=" wineboot --init
   ```

2. Entpackten CD-Ordner als Laufwerk `D:` einhängen und als CD-ROM mit dem exakten Volume-Label **`AOE`** markieren:
   ```bash
   ln -sfn "$AOE_CD" "$WINEPREFIX/dosdevices/d:"
   printf 'AOE\n' > "$AOE_CD/.windows-label"
   wine reg add 'HKLM\Software\Wine\Drives' /v 'd:' /t REG_SZ /d 'cdrom' /f
   ```
   > **Warum `.windows-label`?** `Empires.exe` prüft beim Spielstart per `GetVolumeInformationA` das Volume-Label der CD (`AOE`). Ohne diese Datei fragt das Spiel nach der CD.
   > Prüfung: `wine cmd /c "vol d:"` sollte `AOE` anzeigen.

3. Windows-XP-Kompatibilitätsmodus für `Empires.exe` setzen und Original-Schriftarten von der CD kopieren:
   ```bash
   wine reg add 'HKCU\Software\Wine\AppDefaults\Empires.exe' /v 'Version' /t REG_SZ /d 'winxp' /f
   cp -a "$AOE_CD/SYSTEM/FONTS/." "$WINEPREFIX/drive_c/windows/Fonts/" 2>/dev/null || true
   ```

---

## Schritt 3: Spieldateien mit korrekten lokalisierten Dateinamen installieren

> **Wichtigste Fehlerquelle (Endlosschleife im Singleplayer-Ladescreen):**
> Die Original-CD verwendet reines ISO-9660 mit kurzen 8.3-Dateinamen (z. B. `CAVALR_1.AI`, `PRIEST_1.AI`, `ASCENT_1.CPN`). Bei lokalisierten Versionen (z. B. Deutsch) erwartet `Empires.exe` jedoch die langen Dateinamen (z. B. `Data\Kavallerie Bronze.ai`), die eigentlich erst `AOESETUP.EXE` anhand der String-Tabelle in `SETUPENU.DLL` vergibt.
> Da der 1997er-Installer `AOESETUP.EXE` auf modernen Systemen (> 2 GB freier Speicher) oft sofort beendet, ohne Dateien zu kopieren, liest das folgende Skript die originale `COMMANDDATA`-Tabelle direkt aus `AOESETUP.EXE` und `SETUPENU.DLL` aus, kopiert alle Dateien mit ihren exakten Namen und bereinigt Groß-/Kleinschreibungs-Duplikate für Linux-Dateisysteme.

```bash
python3 - <<'EOF'
import os, re, shutil, struct

CD = os.environ["AOE_CD"]
DST = os.environ["AOE_DIR"]

def get_rsrc(path):
    with open(path, "rb") as f:
        d = f.read()
    pe_off = struct.unpack_from("<I", d, 0x3C)[0]
    nsec = struct.unpack_from("<H", d, pe_off + 6)[0]
    opt_sz = struct.unpack_from("<H", d, pe_off + 20)[0]
    rsrc_rva, _ = struct.unpack_from("<II", d, pe_off + 24 + 96 + 2 * 8)
    secs = []
    sec_off = pe_off + 24 + opt_sz
    for i in range(nsec):
        _, vsz, va, rsz, roff = struct.unpack_from("<8sIIII", d, sec_off + i * 40)
        secs.append((va, vsz, roff, rsz))

    def rva2off(rva):
        for va, vsz, roff, rsz in secs:
            if va <= rva < va + max(vsz, rsz):
                return roff + (rva - va)
        return None

    rsrc_off = rva2off(rsrc_rva)
    items = []

    def walk(off, ids):
        n_named, n_id = struct.unpack_from("<HH", d, off + 12)
        for i in range(n_named + n_id):
            name_id, data_off = struct.unpack_from("<II", d, off + 16 + i * 8)
            is_dir = bool(data_off & 0x80000000)
            sub_off = rsrc_off + (data_off & 0x7FFFFFFF)
            if name_id & 0x80000000:
                noff = rsrc_off + (name_id & 0x7FFFFFFF)
                nlen = struct.unpack_from("<H", d, noff)[0]
                label = d[noff + 2 : noff + 2 + nlen * 2].decode("utf-16le", errors="ignore")
            else:
                label = str(name_id)
            if is_dir:
                walk(sub_off, ids + [label])
            else:
                drva, dsz = struct.unpack_from("<II", d, sub_off)
                doff = rva2off(drva)
                items.append((ids, d[doff : doff + dsz]))

    walk(rsrc_off, [])
    return items

# 1. String-Tabelle (RT_STRING = 6) aus SETUPENU.DLL laden
strings = {}
for ids, blob in get_rsrc(os.path.join(CD, "SETUPENU.DLL")):
    if ids[0] == "6":
        block_id = int(ids[1])
        pos = 0
        for idx in range(16):
            if pos + 2 > len(blob):
                break
            slen = struct.unpack_from("<H", blob, pos)[0]
            pos += 2
            if slen:
                strings[(block_id - 1) * 16 + idx] = blob[pos : pos + slen * 2].decode(
                    "utf-16le", errors="replace"
                )
                pos += slen * 2

def resolve_str(s):
    return re.sub(r"%STRING(\d+)", lambda m: strings[500 + int(m.group(1))], s)

# 2. Basis-Dateien aus GAME/ kopieren
os.makedirs(DST, exist_ok=True)
shutil.copytree(os.path.join(CD, "GAME"), DST, dirs_exist_ok=True)

# 3. Case-insensitive Index aller CD-Dateien
cd_map = {}
for root, _, files in os.walk(CD):
    for fn in files:
        full = os.path.join(root, fn)
        rel = os.path.relpath(full, CD).replace("/", "\\").upper()
        cd_map[rel] = full

# 4. Exakte Kopier-/Umbenennungsliste aus AOESETUP.EXE anwenden
copied = renamed = 0
for ids, blob in get_rsrc(os.path.join(CD, "AOESETUP.EXE")):
    if ids[0] == "COMMANDDATA":
        m = re.search(rb"(GAME\\[^\x00]+)\x00([^\x00]+)\x00", blob)
        if not m:
            continue
        src_rel = m.group(1).decode("latin1")
        dst_res = resolve_str(m.group(2).decode("latin1"))
        dst_rel = dst_res[len("%APPPATH\\"):] if dst_res.upper().startswith("%APPPATH\\") else dst_res
        src_path = cd_map.get(src_rel.upper())
        if not src_path:
            continue
        dst_path = os.path.join(DST, dst_rel.replace("\\", "/"))
        os.makedirs(os.path.dirname(dst_path), exist_ok=True)
        shutil.copy2(src_path, dst_path)
        copied += 1
        if os.path.basename(src_path).lower() != os.path.basename(dst_path).lower():
            renamed += 1

# 5. Doppelte Groß-/Kleinschreibungs-Ordner unter Linux zusammenführen
for canonical, upper in [
    ("Data", "DATA"), ("Campaign", "CAMPAIGN"), ("Scenario", "SCENARIO"),
    ("Avi", "AVI"), ("Sound", "SOUND"), ("help", "HELP"),
    ("Learn", "LEARN"), ("SaveGame", "SAVEGAME"),
]:
    lp, up = os.path.join(DST, canonical), os.path.join(DST, upper)
    if os.path.isdir(lp) and os.path.isdir(up):
        for fn in os.listdir(up):
            s, t = os.path.join(up, fn), os.path.join(lp, fn)
            if not os.path.exists(t):
                shutil.move(s, t)
        shutil.rmtree(up)

print(f"Installiert: {copied} Dateien ({renamed} lokalisiert umbenannt)")
EOF
```

Anschließend die benötigten Registry-Einträge (32-Bit-View `/reg:32`) setzen:

```bash
wine reg add 'HKLM\Software\Microsoft\Games\Age of Empires\1.00' /v 'CDPath' /t REG_SZ /d 'D:\' /reg:32 /f
wine reg add 'HKLM\Software\Microsoft\Games\Age of Empires\1.00' /v 'InstallationDirectory' /t REG_SZ /d 'C:\AoE' /reg:32 /f
wine reg add 'HKLM\Software\Microsoft\Games\Age of Empires\1.00' /v 'EXE Path' /t REG_SZ /d 'C:\AoE' /reg:32 /f
```

---

## Schritt 4: Natives DirectPlay von der CD installieren

Auch für Singleplayer-Partien initialisiert `Empires.exe` DirectPlay. Die Original-DLLs liegen direkt im `DIRECTX/`-Ordner der CD:

```bash
SYS32="$WINEPREFIX/drive_c/windows/syswow64"
[ -d "$SYS32" ] || SYS32="$WINEPREFIX/drive_c/windows/system32"

for f in DPLAYX.DLL DPLAY.DLL DPMODEMX.DLL DPWSOCKX.DLL DPWSOCK.DLL DPSERIAL.DLL DPLAYSVR.EXE; do
  cp "$AOE_CD/DIRECTX/$f" "$SYS32/$(echo "$f" | tr 'A-Z' 'a-z')"
done

for dll in dplayx dplay dpmodemx dpwsockx dpwsock dpserial dplaysvr.exe; do
  wine reg add 'HKCU\Software\Wine\DllOverrides' /v "$dll" /t REG_SZ /d 'native' /f
done

wine 'C:\windows\syswow64\rundll32.exe' setupapi,InstallHinfSection DefaultInstall 128 'D:\DIRECTX\DPLAY.INF' 2>/dev/null \
  || wine rundll32.exe setupapi,InstallHinfSection DefaultInstall 128 'D:\DIRECTX\DPLAY.INF'
```

---

## Schritt 5: `cnc-ddraw` (DirectDraw-Wrapper) einrichten

Das Original nutzt 8-Bit-DirectDraw, was unter modernen Desktops (Wayland/Xwayland) oft zu Farbfehlern, kaputter Vollbild-Skalierung oder Abstürzen führt. [`cnc-ddraw`](https://github.com/FunkyFr3sh/cnc-ddraw) bringt ein fertiges `[empires]`-Profil inkl. Single-CPU-Pinning und Borderless-Fullscreen mit:

```bash
mkdir -p "$AOE_BASE/cnc-ddraw"
URL=$(curl -fsSL https://api.github.com/repos/FunkyFr3sh/cnc-ddraw/releases/latest \
  | grep -o 'https://[^"]*cnc-ddraw\.zip' | head -n 1)
curl -fsSL "$URL" -o "$AOE_BASE/cnc-ddraw/cnc-ddraw.zip"
python3 -c "import zipfile, os; zipfile.ZipFile(os.environ['AOE_BASE'] + '/cnc-ddraw/cnc-ddraw.zip').extractall(os.environ['AOE_BASE'] + '/cnc-ddraw')"

cp "$AOE_BASE/cnc-ddraw/ddraw.dll" "$AOE_BASE/cnc-ddraw/ddraw.ini" "$AOE_DIR/"

# Stabile Standard-Einstellungen für Linux/Wayland:
# - Fenstermodus beim Start, per Alt+Enter randloses Vollbild im korrekten Seitenverhältnis
# - GDI-Renderer (vermeidet OpenGL/Vulkan-Stub-Probleme unter Wine)
sed -i 's/^windowed=false/windowed=true/; s/^renderer=auto/renderer=gdi/; s/^maintas=false/maintas=true/; s/^toggle_borderless=false/toggle_borderless=true/' "$AOE_DIR/ddraw.ini"
```

---

## Schritt 6: Startskript & `.desktop`-Eintrag anlegen

### Startskript (`$AOE_BASE/start-aoe.sh`)

```bash
cat > "$AOE_BASE/start-aoe.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

export WINEPREFIX="$HOME/.local/share/aoe-wine/prefix"
export WINEDLLOVERRIDES="ddraw=n,b"
cd "$WINEPREFIX/drive_c/AoE"
exec wine Empires.exe NoMusic NoStartup "$@"
EOF
chmod +x "$AOE_BASE/start-aoe.sh"
```

* **`NoMusic`**: Verhindert Hänger durch fehlende CD-Audio-Tracks beim entpackten ISO.
* **`NoStartup`**: Überspringt die alten Indeo-AVI-Introvideos.
* **`cd` in den Spielordner**: Pflicht, da `Empires.exe` relative Pfade (`Data\`, `Campaign\`, `Sound\`) nutzt.

### Optional: Icon & `.desktop`-Datei für das App-Menü

```bash
# Icon aus EMPIRES.ICO extrahieren (falls icotool installiert)
if command -v icotool >/dev/null; then
  icotool -x -o "$AOE_BASE/" "$AOE_CD/EMPIRES.ICO"
  cp "$(ls -S "$AOE_BASE"/EMPIRES_*.png | head -n 1)" "$AOE_BASE/aoe-icon.png"
  rm -f "$AOE_BASE"/EMPIRES_*.png
fi

mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/age-of-empires.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Age of Empires (1997)
Comment=Original Age of Empires via Wine + cnc-ddraw
Exec=$AOE_BASE/start-aoe.sh
Path=$AOE_DIR
Icon=$AOE_BASE/aoe-icon.png
Terminal=false
Categories=Game;StrategyGame;
StartupWMClass=empires.exe
EOF
chmod +x "$HOME/.local/share/applications/age-of-empires.desktop"
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
```

---

## Bedienung & `cnc-ddraw`-Hotkeys

| Tastenkombination | Funktion |
| :--- | :--- |
| **`Alt + Enter`** | Zwischen Fenstermodus und randlosem Vollbild (Borderless Fullscreen) umschalten |
| **`Alt + Bild↓`** | Fenster maximieren |
| **`Strg + Tab`** | Gefangenen Mauszeiger aus dem Fenster freigeben |
| **`AltGr + Strg (rechts)`** | Alternative zum Freigeben des Mauszeigers |
| **`Druck`** | Screenshot in `C:\AoE\Screenshots\` speichern |

Weitere nützliche Optionen in `C:\AoE\ddraw.ini`:
* Direkt im randlosen Vollbild starten: `fullscreen=true` (bei `windowed=true`).
* Mauszeiger nie fangen: `devmode=true` *(Hinweis: Edge-Scrolling am Kartenrand funktioniert dann eingeschränkt)*.
* Im Spiel selbst lässt sich die interne Auflösung unter *Optionen → Bildschirmauflösung* auf bis zu `1024×768` stellen.

---

## Troubleshooting

| Problem | Ursache | Lösung |
| :--- | :--- | :--- |
| **Spiel fragt nach der CD** | Fehlendes Volume-Label oder `CDPath` | Prüfen, ob `$AOE_CD/.windows-label` den Inhalt `AOE` hat und `wine cmd /c "vol d:"` `AOE` ausgibt; Registry-Key `CDPath = D:\` unter `/reg:32` prüfen. |
| **Endloses Laden beim Start einer Singleplayer-Partie** | Fehlende lokalisierte `.ai`-Dateinamen oder doppelte Ordner (`DATA/` vs. `Data/`) | Schritt 3 (Python-Skript mit `AOESETUP.EXE` + `SETUPENU.DLL`) ausführen und prüfen, dass z. B. `Data/Kavallerie Bronze.ai` existiert und keine doppelten Case-Ordner vorliegen. |
| **Hänger bei Spielstart trotz richtiger Dateinamen** | MCI CD-Audio blockiert | Sicherstellen, dass `Empires.exe` mit `NoMusic` gestartet wird. |
| **Schwarzes Bild / kaputte Farben / Auflösung hängt** | Wine-DirectDraw oder OpenGL-Blitter | Sicherstellen, dass `WINEDLLOVERRIDES="ddraw=n,b"` gesetzt ist und `ddraw.ini` auf `renderer=gdi` steht. |
| **Debuggen bei unbekanntem Hänger** | Unbekannter Datei- oder DLL-Fehler | Mit `WINEDEBUG=+file,+loaddll "$AOE_BASE/start-aoe.sh" > /tmp/aoe.log 2>&1` starten und das Ende von `/tmp/aoe.log` prüfen. |

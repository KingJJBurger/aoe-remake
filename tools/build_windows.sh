#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/.local/llvm-mingw/bin:$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
if [[ -n "${SSL_CERT_FILE:-}" ]]; then
  export CARGO_HTTP_CAINFO="$SSL_CERT_FILE"
fi

echo "==> [1/3] Building Windows release GDExtension (aoe_godot.dll)..."
CC_x86_64_pc_windows_gnullvm="x86_64-w64-mingw32-clang" \
AR_x86_64_pc_windows_gnullvm="x86_64-w64-mingw32-ar" \
CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_LINKER="x86_64-w64-mingw32-clang" \
cargo build --release -p aoe-godot --target x86_64-pc-windows-gnullvm

mkdir -p "$ROOT_DIR/target/release" "$ROOT_DIR/dist/windows"
cp "$ROOT_DIR/target/x86_64-pc-windows-gnullvm/release/aoe_godot.dll" \
   "$ROOT_DIR/target/release/aoe_godot.dll"

echo "==> [2/3] Exporting Windows Desktop executable via Godot 4.4..."
godot4 --headless --path "$ROOT_DIR/godot-client" \
  --export-release "Windows Desktop" "$ROOT_DIR/dist/windows/AoE-Remake.exe"

echo "==> [3/3] Packaging portable Windows ZIP..."
cat > "$ROOT_DIR/dist/windows/README-Windows.txt" <<'TXT'
Age of Empires 1 Remake (Windows x64)
=====================================

Start:
  Doppelklick auf "AoE-Remake.exe".
  Wichtig: "aoe_godot.dll" muss im selben Ordner wie "AoE-Remake.exe" liegen!

Steuerung:
  - Linksklick / Rahmenziehen: Einheiten oder Gebaeude auswaehlen
  - Rechtsklick: Bewegen, Sammeln (Beeren, Gazellen/Elefanten, Kuestenfisch, Holz, Gold, Stein),
                 Angreifen, Reparieren, Heilen/Bekehren (Priester) oder Sammelpunkt setzen
  - Hotkeys: [.] Freier Arbeiter, [H] Basis, [F] Feld/Farm, [Q] Haus, [B] Kaserne,
             [G] Kornspeicher, [E] Lagergrube, [M] Marktplatz, [R] Schiessanlage,
             [T] Stall, [W] Wachturm, [X] Mauer (Shift+Klick fuer Reihen),
             [V] Dorfbewohner, [U] Zeitalter-Aufstieg, [S] Stopp, [Tab] Multiplayer
  - Kamera: WASD / Pfeiltasten + Mausrad Zoom
TXT

python3 - <<PY
import os, zipfile
root = "$ROOT_DIR/dist/windows"
out_zip = "$ROOT_DIR/dist/AoE-Remake-Windows-x64.zip"
with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
    for fn in ("AoE-Remake.exe", "aoe_godot.dll", "README-Windows.txt"):
        zf.write(os.path.join(root, fn), arcname=f"AoE-Remake/{fn}")
print(f"Created {out_zip} ({os.path.getsize(out_zip) / (1024*1024):.1f} MiB)")
PY

ls -lh "$ROOT_DIR/dist/windows" "$ROOT_DIR/dist/AoE-Remake-Windows-x64.zip"

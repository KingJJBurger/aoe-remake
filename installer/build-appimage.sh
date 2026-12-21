#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${1:-$ROOT_DIR/dist/AoE-Remake-Linux-x86_64}"
OUT_FILE="${2:-$ROOT_DIR/dist/AoE-Remake-Linux-x86_64.AppImage}"
WORK_DIR="$ROOT_DIR/dist/AppDir"

if [ ! -f "$SRC_DIR/AoE-Remake.x86_64" ]; then
  if [ -f "$ROOT_DIR/dist/linux/aoe-remake.x86_64" ]; then
    SRC_DIR="$ROOT_DIR/dist/linux"
  else
    echo "ERROR: Exported Linux binary not found in $SRC_DIR" >&2
    exit 1
  fi
fi

BIN_NAME="AoE-Remake.x86_64"
[ -f "$SRC_DIR/$BIN_NAME" ] || BIN_NAME="aoe-remake.x86_64"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR/usr/bin" \
         "$WORK_DIR/usr/share/applications" \
         "$WORK_DIR/usr/share/metainfo" \
         "$WORK_DIR/usr/share/icons/hicolor/256x256/apps"

cp -f "$SRC_DIR/$BIN_NAME" "$WORK_DIR/usr/bin/aoe-remake"
chmod +x "$WORK_DIR/usr/bin/aoe-remake"
[ -f "$SRC_DIR/libaoe_godot.so" ] && cp -f "$SRC_DIR/libaoe_godot.so" "$WORK_DIR/usr/bin/libaoe_godot.so"
[ -f "$SRC_DIR/AoE-Remake.pck" ] && cp -f "$SRC_DIR/AoE-Remake.pck" "$WORK_DIR/usr/bin/aoe-remake.pck"
[ -f "$SRC_DIR/CREDITS-0AD.md" ] && cp -f "$SRC_DIR/CREDITS-0AD.md" "$WORK_DIR/usr/bin/CREDITS-0AD.md"

cp -f "$ROOT_DIR/installer/linux/com.kingjjburger.aoeremake.desktop" "$WORK_DIR/com.kingjjburger.aoeremake.desktop"
cp -f "$ROOT_DIR/installer/linux/com.kingjjburger.aoeremake.desktop" "$WORK_DIR/usr/share/applications/com.kingjjburger.aoeremake.desktop"
cp -f "$ROOT_DIR/installer/linux/com.kingjjburger.aoeremake.metainfo.xml" "$WORK_DIR/usr/share/metainfo/com.kingjjburger.aoeremake.metainfo.xml"
cp -f "$ROOT_DIR/godot-client/assets/icon.png" "$WORK_DIR/com.kingjjburger.aoeremake.png"
cp -f "$ROOT_DIR/godot-client/assets/icon.png" "$WORK_DIR/usr/share/icons/hicolor/256x256/apps/com.kingjjburger.aoeremake.png"

cat > "$WORK_DIR/AppRun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(dirname "$(readlink -f "$0")")"
export LD_LIBRARY_PATH="$HERE/usr/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
EXTRA_ARGS=()
if [ -n "${APPIMAGE:-}" ]; then
  APPIMAGE_DIR="$(dirname "$(readlink -f "$APPIMAGE")")"
  if [ -f "$APPIMAGE_DIR/original_assets/manifest.json" ]; then
    EXTRA_ARGS+=("--original-assets=$APPIMAGE_DIR/original_assets")
  fi
fi
exec "$HERE/usr/bin/aoe-remake" "${EXTRA_ARGS[@]}" "$@"
EOF
chmod +x "$WORK_DIR/AppRun"

APPIMAGETOOL="${APPIMAGETOOL:-$(command -v appimagetool || true)}"
if [ -z "$APPIMAGETOOL" ]; then
  APPIMAGETOOL="$ROOT_DIR/dist/appimagetool-x86_64.AppImage"
  if [ ! -x "$APPIMAGETOOL" ]; then
    echo "Downloading appimagetool..."
    curl -fSL -o "$APPIMAGETOOL" "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
    chmod +x "$APPIMAGETOOL"
  fi
fi

mkdir -p "$(dirname "$OUT_FILE")"
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$APPIMAGETOOL" "$WORK_DIR" "$OUT_FILE"
chmod +x "$OUT_FILE"
ls -lh "$OUT_FILE"

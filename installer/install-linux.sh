#!/usr/bin/env bash
set -euo pipefail

# Age of Empires 1 Remake — Interactive Linux Installer (User or Global + .desktop + Desktop Icon)
APP_ID="aoe-remake"
APP_NAME="AoE 1 Remake"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -f "$SCRIPT_DIR/AoE-Remake.x86_64" ]]; then
  SRC_DIR="$SCRIPT_DIR"
elif [[ -f "$SCRIPT_DIR/../dist/linux/AoE-Remake.x86_64" ]]; then
  SRC_DIR="$(cd "$SCRIPT_DIR/../dist/linux" && pwd)"
else
  echo "Fehler: AoE-Remake.x86_64 wurde neben dem Installer nicht gefunden." >&2
  exit 1
fi

MODE="user"
TARGET_DIR="$HOME/.local/opt/$APP_ID"
MAKE_MENU=1
MAKE_DESKTOP=1
COPY_ORIG=0

if [[ "${1:-}" == "--cli" ]] || ! command -v zenity >/dev/null 2>&1 || [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
  echo "=== $APP_NAME — Linux Setup ==="
  echo "1) Nur für aktuellen Benutzer ($HOME/.local/opt/$APP_ID)"
  echo "2) Global für alle Benutzer (/opt/$APP_ID — benötigt sudo)"
  echo "3) Eigenen Zielordner wählen"
  read -r -p "Auswahl [1]: " CHOICE
  case "${CHOICE:-1}" in
    2) MODE="global"; TARGET_DIR="/opt/$APP_ID" ;;
    3) read -r -p "Zielordner: " CUSTOM_DIR; TARGET_DIR="${CUSTOM_DIR:-$TARGET_DIR}" ;;
  esac
  read -r -p "Anwendungsmenü-Eintrag (.desktop) anlegen? [J/n]: " ANS
  [[ "${ANS:-j}" =~ ^[nN] ]] && MAKE_MENU=0
  read -r -p "Desktop-Verknüpfung anlegen? [J/n]: " ANS
  [[ "${ANS:-j}" =~ ^[nN] ]] && MAKE_DESKTOP=0
else
  PICK="$(zenity --list --radiolist --title="$APP_NAME Setup" \
    --text="Installationsart wählen:" \
    --column="Wahl" --column="Typ" --column="Beschreibung" \
    TRUE "user" "Nur für mich ($HOME/.local/opt/$APP_ID)" \
    FALSE "global" "Global für alle Benutzer (/opt/$APP_ID)" \
    FALSE "custom" "Eigenen Ordner wählen" \
    --width=480 --height=230)" || exit 0
  if [[ "$PICK" == "global" ]]; then
    MODE="global"
    TARGET_DIR="/opt/$APP_ID"
  elif [[ "$PICK" == "custom" ]]; then
    TARGET_DIR="$(zenity --file-selection --directory --title="Zielordner wählen")" || exit 0
    TARGET_DIR="$TARGET_DIR/$APP_ID"
  fi
fi

if [[ -d "$SRC_DIR/original_assets" ]]; then
  COPY_ORIG=1
fi

run_priv() {
  if [[ "$MODE" == "global" && "$(id -u)" -ne 0 ]]; then
    sudo "$@"
  else
    "$@"
  fi
}

echo "==> Installiere $APP_NAME nach: $TARGET_DIR"
run_priv mkdir -p "$TARGET_DIR"
run_priv cp -f "$SRC_DIR/AoE-Remake.x86_64" "$SRC_DIR/libaoe_godot.so" "$TARGET_DIR/"
run_priv chmod +x "$TARGET_DIR/AoE-Remake.x86_64"
[[ -f "$SRC_DIR/aoe-server" ]] && run_priv cp -f "$SRC_DIR/aoe-server" "$TARGET_DIR/" && run_priv chmod +x "$TARGET_DIR/aoe-server"
[[ -f "$SRC_DIR/icon.png" ]] && run_priv cp -f "$SRC_DIR/icon.png" "$TARGET_DIR/icon.png"
if [[ "$COPY_ORIG" -eq 1 && ! -e "$TARGET_DIR/original_assets" ]]; then
  echo "==> Kopiere externes original_assets/-Paket..."
  run_priv cp -r "$SRC_DIR/original_assets" "$TARGET_DIR/original_assets"
fi

# Uninstall script inside install folder
cat <<EOF | run_priv tee "$TARGET_DIR/uninstall.sh" >/dev/null
#!/usr/bin/env bash
set -euo pipefail
rm -f "\$HOME/.local/share/applications/$APP_ID.desktop" "\$HOME/Desktop/$APP_NAME.desktop" "\$HOME/.local/bin/$APP_ID"
$( [[ "$MODE" == "global" ]] && echo "sudo rm -rf '$TARGET_DIR' '/usr/share/applications/$APP_ID.desktop' '/usr/local/bin/$APP_ID'" || echo "rm -rf '$TARGET_DIR'" )
echo "$APP_NAME wurde deinstalliert."
EOF
run_priv chmod +x "$TARGET_DIR/uninstall.sh"

# Launcher wrapper
if [[ "$MODE" == "global" ]]; then
  printf '#!/usr/bin/env bash\nexec "%s/AoE-Remake.x86_64" "$@"\n' "$TARGET_DIR" | run_priv tee "/usr/local/bin/$APP_ID" >/dev/null
  run_priv chmod +x "/usr/local/bin/$APP_ID"
else
  mkdir -p "$HOME/.local/bin"
  printf '#!/usr/bin/env bash\nexec "%s/AoE-Remake.x86_64" "$@"\n' "$TARGET_DIR" > "$HOME/.local/bin/$APP_ID"
  chmod +x "$HOME/.local/bin/$APP_ID"
fi

DESKTOP_CONTENT="[Desktop Entry]
Type=Application
Name=$APP_NAME
Comment=Age of Empires 1 Remake (Rust + Godot 4)
Exec=$TARGET_DIR/AoE-Remake.x86_64
Icon=$TARGET_DIR/icon.png
Terminal=false
Categories=Game;StrategyGame;
"

if [[ "$MAKE_MENU" -eq 1 ]]; then
  if [[ "$MODE" == "global" ]]; then
    printf "%s" "$DESKTOP_CONTENT" | run_priv tee "/usr/share/applications/$APP_ID.desktop" >/dev/null
  else
    mkdir -p "$HOME/.local/share/applications"
    printf "%s" "$DESKTOP_CONTENT" > "$HOME/.local/share/applications/$APP_ID.desktop"
  fi
fi

if [[ "$MAKE_DESKTOP" -eq 1 && -d "$HOME/Desktop" ]]; then
  printf "%s" "$DESKTOP_CONTENT" > "$HOME/Desktop/$APP_NAME.desktop"
  chmod +x "$HOME/Desktop/$APP_NAME.desktop"
fi

echo "✓ Installation abgeschlossen! Starte mit: $APP_ID"

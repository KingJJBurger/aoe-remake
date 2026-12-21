#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_FILE="${1:-$ROOT_DIR/dist/AoE-Remake-Linux-x86_64.flatpak}"
BUILD_DIR="$ROOT_DIR/dist/flatpak-build"
REPO_DIR="$ROOT_DIR/dist/flatpak-repo"

if [ ! -f "$ROOT_DIR/dist/AoE-Remake-Linux-x86_64/AoE-Remake.x86_64" ]; then
  echo "ERROR: Export Linux client to dist/AoE-Remake-Linux-x86_64/ first!" >&2
  exit 1
fi

flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak --user install -y --noninteractive flathub org.freedesktop.Platform//24.08 org.freedesktop.Sdk//24.08

rm -rf "$BUILD_DIR" "$REPO_DIR"
flatpak-builder --user --force-clean --repo="$REPO_DIR" "$BUILD_DIR" \
  "$ROOT_DIR/installer/flatpak/com.kingjjburger.aoeremake.yml"

mkdir -p "$(dirname "$OUT_FILE")"
flatpak build-bundle "$REPO_DIR" "$OUT_FILE" com.kingjjburger.aoeremake
ls -lh "$OUT_FILE"

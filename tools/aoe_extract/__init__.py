"""Shared repository paths for local BYOA extraction."""

from __future__ import annotations

from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
ISO_DIR = ROOT / "AOE"
EXTRACT_DIR = ROOT / "assets" / "original" / "cd_extract"
OUT_THEME = ROOT / "godot-client" / "assets" / "themes" / "original"
OUT_AUDIO = OUT_THEME / "audio"
OUT_VIDEO = ROOT / "godot-client" / "assets" / "video"

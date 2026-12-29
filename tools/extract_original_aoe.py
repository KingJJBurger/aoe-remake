#!/usr/bin/env python3
"""
BYOA Original Age of Empires (1997) Asset Extractor & Reverse-Engineering Tool.

Reads a user's legally owned AoE 1 (1997) CD / ISO + BIN/CUE image (never committed to Git!)
and converts DRS/SLP sprites, JASC-PAL palettes, TERRAIN tiles, SOUNDS WAVs, TAUNT WAVs,
Red Book CDDA music tracks, and INTRO.AVI into Godot 4-native PNG/OGG/OGV assets inside
`godot-client/assets/themes/original/` and `godot-client/assets/video/intro_original.ogv`.

Also parses `EMPIRES.DAT` (Genie Engine VER 3.7) to verify original unit/building/elevation
mechanics and writes a summary report to `docs/ORIGINAL_AOE_ANALYSIS.md`.
"""

from __future__ import annotations

import json
import sys
from typing import Any

if __package__:
    from .aoe_extract import ROOT, ISO_DIR, EXTRACT_DIR, OUT_THEME, OUT_AUDIO, OUT_VIDEO
    from .aoe_extract.drs import DrsArchive
    from .aoe_extract.slp import (
        parse_jasc_pal,
        WATER_CYCLE_DEFAULT_RGB,
        GOLD_GLINT_RGB,
        decode_slp_frames,
        composite_preserve_pcol,
        slp_frame_count,
        pick_angle_frames,
        save_slp_atlas,
        save_fx_strip,
        tint_image,
        save_single_slp,
    )
    from .aoe_extract.dat import read_animation_timings
    from .aoe_extract.buildings import save_building_slp, extract_buildings
    from .aoe_extract.sprites import (
        build_unit_sheet,
        extract_sheets,
        build_5dir_strip_sheet,
        extract_extra_visuals,
        extract_map_sprites,
    )
    from .aoe_extract.icons_ui import extract_hud_icons, extract_interface
    from .aoe_extract.audio_video import (
        convert_wav_bytes_to_ogg,
        extract_cdda_tracks,
        convert_intro_video,
        extract_all_original_sfx,
        extract_audio_video,
    )
    from .aoe_extract.terrain import extract_terrain
else:
    from aoe_extract import ROOT, ISO_DIR, EXTRACT_DIR, OUT_THEME, OUT_AUDIO, OUT_VIDEO
    from aoe_extract.drs import DrsArchive
    from aoe_extract.slp import (
        parse_jasc_pal,
        WATER_CYCLE_DEFAULT_RGB,
        GOLD_GLINT_RGB,
        decode_slp_frames,
        composite_preserve_pcol,
        slp_frame_count,
        pick_angle_frames,
        save_slp_atlas,
        save_fx_strip,
        tint_image,
        save_single_slp,
    )
    from aoe_extract.dat import read_animation_timings
    from aoe_extract.buildings import save_building_slp, extract_buildings
    from aoe_extract.sprites import (
        build_unit_sheet,
        extract_sheets,
        build_5dir_strip_sheet,
        extract_extra_visuals,
        extract_map_sprites,
    )
    from aoe_extract.icons_ui import extract_hud_icons, extract_interface
    from aoe_extract.audio_video import (
        convert_wav_bytes_to_ogg,
        extract_cdda_tracks,
        convert_intro_video,
        extract_all_original_sfx,
        extract_audio_video,
    )
    from aoe_extract.terrain import extract_terrain


def main() -> None:
    audio_only = "--audio-only" in sys.argv
    data_dir = EXTRACT_DIR / "GAME" / "DATA"
    sound_dir = EXTRACT_DIR / "GAME" / "SOUND"
    if not data_dir.exists():
        print(f"ERROR: Extracted CD data not found at {data_dir}", file=sys.stderr)
        sys.exit(1)

    OUT_THEME.mkdir(parents=True, exist_ok=True)
    OUT_AUDIO.mkdir(parents=True, exist_ok=True)

    print("==> Loading DRS archives...")
    interfac = DrsArchive(data_dir / "INTERFAC.DRS")
    sounds = DrsArchive(data_dir / "SOUNDS.DRS")

    if audio_only:
        print("==> Audio-only mode: extracting ALL original 1997 SFX (SOUNDS.DRS + INTERFAC.DRS)...")
        extract_all_original_sfx(interfac, sounds)
        return

    terrain = DrsArchive(data_dir / "TERRAIN.DRS")
    border = DrsArchive(data_dir / "BORDER.DRS")
    graphics = DrsArchive(data_dir / "GRAPHICS.DRS")

    pal_game = parse_jasc_pal(interfac.get(50500))  # Master in-game palette
    if "--sheets-only" in sys.argv:
        path = OUT_THEME / "manifest.json"
        manifest = json.loads(path.read_text())
        extract_sheets(graphics, pal_game, manifest)
        extract_extra_visuals(graphics, pal_game, manifest)
        path.write_text(json.dumps(manifest, indent=2))
        return
    if "--extras-only" in sys.argv:
        path = OUT_THEME / "manifest.json"
        manifest = json.loads(path.read_text())
        extract_extra_visuals(graphics, pal_game, manifest)
        path.write_text(json.dumps(manifest, indent=2))
        print(
            f"DONE extras! {len(manifest.get('decay', {}))} decay sheets, "
            f"eagle_5dir={'eagle_5dir' in manifest.get('fx', {})}, "
            f"explosion_cata={'explosion_cata' in manifest.get('fx', {})}."
        )
        return
    pal_menu = parse_jasc_pal(interfac.get(50501))  # Main menu screen palette

    # Export exact 1997 PAL 50500 8-player x 10-shade color ramps for GPU shader remapping
    player_palettes: list[list[list[int]]] = []
    for p_idx in range(8):
        base = 16 + p_idx * 16
        player_palettes.append([[pal_game[base + s][0], pal_game[base + s][1], pal_game[base + s][2]] for s in range(10)])

    manifest: dict[str, Any] = {
        "theme": "original_1997",
        "source": "Age of Empires (1997) BYOA Local CD Extraction",
        "player_palettes": player_palettes,
        "sheets": {},
        "sprites": {},
        "age_buildings": {},
        "arch_buildings": {},
        "terrain_atlases": {},
        "terrain_anim_atlases": {},
        "border_atlases": {},
        "border_anim_atlases": {},
        "fx": {},
        "cursors": {},
        "icons": {},
    }

    extract_terrain(terrain, border, graphics, pal_game, manifest)

    extract_interface(interfac, pal_game, pal_menu, manifest)

    extract_buildings(graphics, pal_game, manifest)

    extract_map_sprites(graphics, interfac, pal_game, manifest)

    # 5. All Animated 5-Direction (8-Way) Units, Villager Roles, 6 Villager Carry Sheets, 5 Naval Ships, Wildlife & Rolling Artifacts!
    print("==> Extracting full 5-direction (8-way) animated sprite sheets (incl. Villager Roles, 6 Carry Sheets, Wildlife & Rolling Artifacts)...")
    # Format: stem -> (idle_slp, walk_slp, act_slp, die_slp, tint_or_None)
    extract_sheets(graphics, pal_game, manifest)
    extract_extra_visuals(graphics, pal_game, manifest)

    from extract_classic import extract
    extract()

    has_intro = extract_audio_video(interfac, sounds, sound_dir, manifest)

    (OUT_THEME / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(
        f"DONE! Extracted original 1997 theme to {OUT_THEME}: "
        f"{len(manifest['sprites'])} sprites, {len(manifest['sheets'])} 5-dir sheets, "
        f"{len(manifest['icons'])} HUD icons, {len(manifest['terrain_atlases'])} terrain atlases, "
        f"{len(manifest['border_atlases'])} border atlases, intro_video={has_intro}."
    )


if __name__ == "__main__":
    main()

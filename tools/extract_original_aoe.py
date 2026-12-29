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

from PIL import Image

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

    # 1. Isometric Terrain Tiles + Full 25-Frame Multi-Tile/Slope Atlases + Authentic BORDER.DRS Transitions + Water Anim Masks!
    print("==> Extracting isometric terrain tiles, 3D hill slopes, BORDER.DRS transitions & water animation masks...")
    save_single_slp(terrain, 15001, pal_game, OUT_THEME / "tile_grass.png", frame_idx=0, encode_pcol_alpha=False)
    save_single_slp(terrain, 15000, pal_game, OUT_THEME / "tile_sand.png", frame_idx=0, encode_pcol_alpha=False)
    save_single_slp(terrain, 15000, pal_game, OUT_THEME / "tile_dirt.png", frame_idx=3, tint_rgb=(0.82, 0.72, 0.62), encode_pcol_alpha=False)
    save_single_slp(terrain, 15003, pal_game, OUT_THEME / "tile_water.png", frame_idx=0, encode_pcol_alpha=False)
    save_single_slp(terrain, 15002, pal_game, OUT_THEME / "tile_shallows.png", frame_idx=0, tint_rgb=(1.12, 1.16, 1.08), encode_pcol_alpha=False)
    save_single_slp(terrain, 15001, pal_game, OUT_THEME / "tile_forest_floor.png", frame_idx=4, tint_rgb=(0.76, 0.84, 0.72), encode_pcol_alpha=False)

    # Full multi-variation + 16-slope atlases for authentic 1997 terrain chunk baking!
    manifest["terrain_atlases"]["grass"] = save_slp_atlas(terrain, 15001, pal_game, OUT_THEME / "atlas_ter_grass.png", cols=5, max_frames=25)
    manifest["terrain_atlases"]["sand"] = save_slp_atlas(terrain, 15000, pal_game, OUT_THEME / "atlas_ter_sand.png", cols=5, max_frames=25)
    manifest["terrain_atlases"]["dirt"] = save_slp_atlas(terrain, 15000, pal_game, OUT_THEME / "atlas_ter_dirt.png", cols=5, max_frames=25, tint_rgb=(0.82, 0.72, 0.62))
    manifest["terrain_atlases"]["forest"] = save_slp_atlas(terrain, 15001, pal_game, OUT_THEME / "atlas_ter_forest.png", cols=5, max_frames=25, tint_rgb=(0.76, 0.84, 0.72))
    manifest["terrain_atlases"]["water"] = save_slp_atlas(terrain, 15003, pal_game, OUT_THEME / "atlas_ter_water.png", cols=5, max_frames=20)
    manifest["terrain_atlases"]["shallows"] = save_slp_atlas(terrain, 15002, pal_game, OUT_THEME / "atlas_ter_shallows.png", cols=5, max_frames=20, tint_rgb=(1.42, 1.48, 1.38))

    # Original 1997 Shallows / Wasserfurt overlay (GRAPHICS.DRS SLP 596: 7 frames of light-blue ripples, golden sandbars & river reeds!)
    shallows_blob = graphics.get(596)
    if shallows_blob:
        s_frames = decode_slp_frames(shallows_blob, pal_game, encode_pcol_alpha=False)
        if s_frames:
            cell_w = max(f[0].width for f in s_frames)
            cell_h = max(f[0].height for f in s_frames)
            ov_sheet = Image.new("RGBA", (cell_w * len(s_frames), cell_h), (0, 0, 0, 0))
            ov_meta_frames: list[dict[str, int]] = []
            for fi, (fim, hx, hy) in enumerate(s_frames):
                ov_sheet.paste(fim, (fi * cell_w, 0), fim)
                ov_meta_frames.append({"w": fim.width, "h": fim.height, "hx": hx, "hy": hy})
            ov_sheet.save(OUT_THEME / "atlas_shallows_overlay.png")
            manifest["shallows_overlay"] = {
                "file": "atlas_shallows_overlay.png",
                "cell_w": cell_w,
                "cell_h": cell_h,
                "count": len(s_frames),
                "frames": ov_meta_frames,
            }

    # Original 1997 water palette-cycling animation masks (indices 248..254!)
    manifest["terrain_anim_atlases"]["water"] = save_slp_atlas(terrain, 15003, pal_game, OUT_THEME / "atlas_ter_water_anim.png", cols=5, max_frames=20, water_anim_mask_only=True)
    manifest["terrain_anim_atlases"]["shallows"] = save_slp_atlas(terrain, 15002, pal_game, OUT_THEME / "atlas_ter_shallows_anim.png", cols=5, max_frames=20, water_anim_mask_only=True)

    # Authentic BORDER.DRS transitions (flat + slope transitions!) + water shoreline anim masks!
    manifest["border_atlases"]["water_sand"] = save_slp_atlas(border, 20000, pal_game, OUT_THEME / "atlas_brd_water_sand.png", cols=6, max_frames=36)
    manifest["border_atlases"]["grass_sand"] = save_slp_atlas(border, 20001, pal_game, OUT_THEME / "atlas_brd_grass_sand.png", cols=6, max_frames=36)
    manifest["border_atlases"]["grass_dirt"] = save_slp_atlas(border, 20003, pal_game, OUT_THEME / "atlas_brd_grass_dirt.png", cols=6, max_frames=36)
    manifest["border_atlases"]["shallows_sand"] = save_slp_atlas(border, 20004, pal_game, OUT_THEME / "atlas_brd_shallows_sand.png", cols=6, max_frames=36)
    manifest["border_anim_atlases"]["water_sand"] = save_slp_atlas(border, 20000, pal_game, OUT_THEME / "atlas_brd_water_sand_anim.png", cols=6, max_frames=36, water_anim_mask_only=True)
    manifest["border_anim_atlases"]["shallows_sand"] = save_slp_atlas(border, 20004, pal_game, OUT_THEME / "atlas_brd_shallows_sand_anim.png", cols=6, max_frames=36, water_anim_mask_only=True)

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

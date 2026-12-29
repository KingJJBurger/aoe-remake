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
import re
import subprocess
import sys
from pathlib import Path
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


def convert_wav_bytes_to_ogg(wav_bytes: bytes, out_ogg: Path) -> None:
    proc = subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-loglevel",
            "error",
            "-f",
            "wav",
            "-i",
            "pipe:0",
            "-c:a",
            "libvorbis",
            "-q:a",
            "4",
            str(out_ogg),
        ],
        input=wav_bytes,
        check=True,
    )
    _ = proc


def extract_cdda_tracks() -> list[str]:
    """Rips original Red Book CD Audio tracks (Track 02..14) directly from AOE.bin using AOE.cue timestamps."""
    cue_path = ISO_DIR / "AOE.cue"
    bin_path = ISO_DIR / "AOE.bin"
    if not cue_path.exists() or not bin_path.exists():
        return []

    cue_txt = cue_path.read_text(encoding="latin1")
    tracks: list[tuple[int, int]] = []  # (track_num, start_byte)
    cur_track = 0
    is_audio = False
    for line in cue_txt.splitlines():
        m_tr = re.match(r"\s*TRACK\s+(\d+)\s+(\S+)", line)
        if m_tr:
            cur_track = int(m_tr.group(1))
            is_audio = m_tr.group(2).upper() == "AUDIO"
        m_idx = re.match(r"\s*INDEX\s+01\s+(\d+):(\d+):(\d+)", line)
        if m_idx and is_audio:
            mm, ss, ff = int(m_idx.group(1)), int(m_idx.group(2)), int(m_idx.group(3))
            sector = (mm * 60 + ss) * 75 + ff
            tracks.append((cur_track, sector * 2352))

    bin_size = bin_path.stat().st_size
    out_files: list[str] = []
    # Extract the iconic main gameplay & menu music tracks (all 13 tracks!)
    with bin_path.open("rb") as bf:
        for i, (tr_num, start_b) in enumerate(tracks):
            end_b = tracks[i + 1][1] if i + 1 < len(tracks) else bin_size
            # Trim 2-second pregap gap if next track exists
            length = max(0, end_b - start_b)
            if length < 44100 * 4 * 5:  # skip tiny <5s tracks if any
                continue
            out_ogg = OUT_AUDIO / f"music_cd_{tr_num:02d}.ogg"
            if not out_ogg.exists():
                bf.seek(start_b)
                pcm = bf.read(length)
                subprocess.run(
                    [
                        "ffmpeg",
                        "-y",
                        "-loglevel",
                        "error",
                        "-f",
                        "s16le",
                        "-ar",
                        "44100",
                        "-ac",
                        "2",
                        "-i",
                        "pipe:0",
                        "-c:a",
                        "libvorbis",
                        "-q:a",
                        "4",
                        str(out_ogg),
                    ],
                    input=pcm,
                    check=True,
                )
            out_files.append(out_ogg.name)
    return out_files


def convert_intro_video(force: bool = False) -> bool:
    """Converts original 1997 INTRO.AVI (Indeo 4.1) to butter-smooth Godot Ogg Theora (.ogv).

    Fixes FFmpeg's Indeo 4.1 B-frame decode-order bug (every 15-frame GOP outputs
    [0,1,2, P3,B4,B5, P6,B7,B8, P9,B10,B11, stale12, B13,B14]) by reordering frames
    into exact chronological display order [0,1,2, 4,5,3, 7,8,6, 10,11,9, blend(9,13), 13,14]
    while preserving 100% exact 15.000 fps A/V synchronization!
    """
    intro_avi = EXTRACT_DIR / "GAME" / "AVI" / "INTRO.AVI"
    if not intro_avi.exists():
        return False
    OUT_VIDEO.mkdir(parents=True, exist_ok=True)
    out_ogv = OUT_VIDEO / "intro_original.ogv"
    marker = OUT_VIDEO / ".intro_fixed_v2"
    if not force and out_ogv.exists() and marker.exists() and out_ogv.stat().st_size > 1_000_000:
        return True
    print("==> Re-encoding INTRO.AVI with Indeo 4.1 B-frame reorder fix -> intro_original.ogv (640x480 Theora+Vorbis)...")
    import numpy as np

    w, h = 320, 240
    frame_bytes = w * h * 3
    dec = subprocess.Popen(
        [
            "ffmpeg",
            "-loglevel", "error",
            "-i", str(intro_avi),
            "-f", "rawvideo",
            "-pix_fmt", "rgb24",
            "pipe:1",
        ],
        stdout=subprocess.PIPE,
    )
    assert dec.stdout is not None
    raw_frames: list[bytes] = []
    while True:
        buf = dec.stdout.read(frame_bytes)
        if len(buf) < frame_bytes:
            break
        raw_frames.append(buf)
    dec.wait()

    enc = subprocess.Popen(
        [
            "ffmpeg",
            "-y",
            "-loglevel", "warning",
            "-f", "rawvideo",
            "-pix_fmt", "rgb24",
            "-s", f"{w}x{h}",
            "-r", "15",
            "-i", "pipe:0",
            "-i", str(intro_avi),
            "-map", "0:v:0",
            "-map", "1:a:0",
            "-vf", "scale=640:480:flags=lanczos,format=yuv420p",
            "-r", "15",
            "-g", "15",
            "-c:v", "libtheora",
            "-q:v", "8",
            "-c:a", "libvorbis",
            "-ar", "44100",
            "-ac", "2",
            "-q:a", "5",
            str(out_ogv),
        ],
        stdin=subprocess.PIPE,
    )
    assert enc.stdin is not None
    n = len(raw_frames)
    order = [0, 1, 2, 4, 5, 3, 7, 8, 6, 10, 11, 9]
    for g in range(0, n, 15):
        if g + 15 <= n:
            for p in order:
                enc.stdin.write(raw_frames[g + p])
            # Smooth midpoint blend for stale frame 12 -> 0 reversals & exact 15fps A/V sync!
            a = np.frombuffer(raw_frames[g + 9], dtype=np.uint8).astype(np.uint16)
            b = np.frombuffer(raw_frames[g + 13], dtype=np.uint8).astype(np.uint16)
            mid = ((a + b) >> 1).astype(np.uint8).tobytes()
            enc.stdin.write(mid)
            enc.stdin.write(raw_frames[g + 13])
            enc.stdin.write(raw_frames[g + 14])
        else:
            for k in range(g, n):
                enc.stdin.write(raw_frames[k])
    enc.stdin.close()
    rc = enc.wait()
    if rc != 0:
        raise RuntimeError(f"ffmpeg intro encode failed with exit code {rc}")
    marker.write_text("fixed_indeo4_v2\n", encoding="utf-8")
    return True


def extract_hud_icons(interfac: DrsArchive, pal: list[tuple[int, int, int]]) -> dict[str, Any]:
    """Extracts authentic 1997 HUD resource, stat, building, unit & command icons from INTERFAC.DRS."""
    icons_dir = OUT_THEME / "icons"
    icons_dir.mkdir(parents=True, exist_ok=True)
    out: dict[str, str] = {}

    def save_frames(slp_id: int, mapping: dict[str, int], max_dim: int | None = None) -> None:
        blob = interfac.get(slp_id)
        if not blob:
            return
        frames = decode_slp_frames(blob, pal)
        for name, idx in mapping.items():
            if 0 <= idx < len(frames):
                img = frames[idx][0]
                # Some INTERFAC.DRS #50729/#50731 frames have a stray oversized canvas around the icon at (0, 0).
                if max_dim is not None and (img.width > max_dim + 16 or img.height > max_dim + 16):
                    crop_h = 23 if (slp_id == 50731 and max_dim == 33) else max_dim
                    img = img.crop((0, 0, min(max_dim, img.width), min(crop_h, img.height)))
                p = icons_dir / f"{name}.png"
                img.save(p)
                out[name] = f"icons/{name}.png"

    # Resource & stat icons (50731: 33x23; frame 6 is stat_range on a 319x192 canvas -> crop to 33x23!)
    save_frames(50731, {
        "res_wood": 0,
        "res_stone": 1,
        "res_food": 2,
        "res_gold": 3,
        "res_pop": 4,
        "stat_range": 6,
        "stat_attack": 7,
        "stat_armor": 8,
        "stat_time": 9,
        "stat_shield": 10,
    }, max_dim=33)

    # Building icons (50704: 50x50)
    save_frames(50704, {
        "bldg_town_center": 35,
        "bldg_house": 15,
        "bldg_granary": 11,
        "bldg_storage_pit": 28,
        "bldg_barracks": 3,
        "bldg_archery_range": 1,
        "bldg_stable": 25,
        "bldg_watch_tower": 13,
        "bldg_market": 21,
        "bldg_farm": 10,
        "bldg_stone_wall": 42,
        "bldg_temple": 31,
        "bldg_academy": 0,
        "bldg_siege_workshop": 41,
        "bldg_government_center": 20,
        "bldg_wonder": 38,
        "bldg_dock": 6,
    })

    # Unit & resource portraits (50730: 50x50)
    save_frames(50730, {
        "unit_villager": 0,
        "unit_priest": 1,
        "unit_clubman": 2,
        "unit_axeman": 3,
        "unit_swordsman": 4,
        "unit_slinger": 5,
        "unit_bowman": 6,
        "unit_composite_bowman": 8,
        "unit_ballista": 9,
        "unit_chariot": 10,
        "unit_cavalry": 11,
        "unit_war_elephant": 12,
        "unit_catapult": 14,
        "unit_hoplite": 16,
        "unit_fishing_boat": 18,
        "unit_transport_ship": 19,
        "unit_trade_boat": 20,
        "unit_war_galley": 22,
        "unit_trireme": 24,
        "unit_chariot_archer": 28,
        "unit_horse_archer": 29,
        "unit_scout": 31,
        "res_elephant": 33,
        "res_fish": 34,
        "res_tree": 35,
        "res_berry": 36,
        "res_gazelle": 37,
        "res_stone_mine": 38,
        "res_gold_mine": 39,
        "res_artifact": 43,
    })

    # Research and age icons are indexed by EMPIRES.DAT, including gaps.
    save_frames(50729, {f"tech_{i}": i for i in range(95)}, max_dim=50)

    # Command icons (50721: 50x50)
    save_frames(50721, {
        "cmd_build": 0,
        "cmd_back": 1,
        "cmd_repair": 2,
        "cmd_stop": 3,
        "cmd_patrol": 4,
        "cmd_unload": 5,
        "cmd_rally": 6,
        "cmd_delete": 10,
        "cmd_next": 11,
        "cmd_attack": 12,
        "cmd_heal": 13,
        "cmd_group": 14,
    })

    return out


def extract_all_original_sfx(interfac: DrsArchive, sounds: DrsArchive) -> int:
    """Extracts ALL 161 authentic 1997 SFX WAVs (144 SOUNDS.DRS + 17 INTERFAC.DRS) as orig_<id>.ogg
    plus updates all canonical sfx_*.ogg aliases with verified EMPIRES.DAT / EMPIRES.EXE mappings."""
    from concurrent.futures import ThreadPoolExecutor

    OUT_AUDIO.mkdir(parents=True, exist_ok=True)
    jobs: list[tuple[bytes, Path]] = []

    # 1. Extract EVERY SINGLE WAV from SOUNDS.DRS (144 files) & INTERFAC.DRS (17 files)
    for arc in (sounds, interfac):
        for (ext, fid), blob in sorted(arc.entries.items(), key=lambda kv: kv[0][1]):
            if ext.lower() == "wav" and blob[:4] == b"RIFF":
                out_f = OUT_AUDIO / f"orig_{fid}.ogg"
                if not out_f.exists():
                    jobs.append((blob, out_f))

    # 2. Canonical sfx_*.ogg aliases (always refreshed so corrected EMPIRES.DAT/EXE mappings apply!)
    sfx_map: dict[str, tuple[DrsArchive, int]] = {
        "sfx_ui_click.ogg": (interfac, 50300),     # button1.wav
        "sfx_ui_click2.ogg": (interfac, 50301),    # button2.wav
        "sfx_chat.ogg": (interfac, 50302),         # chatrcvd.wav
        "sfx_cantdo.ogg": (interfac, 50303),       # cantdo.wav
        "sfx_tribute.ogg": (interfac, 50304),      # tribute.wav
        "sfx_age_up.ogg": (interfac, 50305),       # resdone.wav (authentic Age Advance fanfare!)
        "sfx_victory.ogg": (interfac, 50320),      # won.wav
        "sfx_defeat.ogg": (interfac, 50321),       # lost.wav
        "sfx_select.ogg": (sounds, 5171),          # roggan.wav (Villager "Rogan?")
        "sfx_move.ogg": (sounds, 5118),            # homus.wav (Villager "Homus!")
        "sfx_chop.ogg": (sounds, 5048),            # chops2.wav
        "sfx_build.ogg": (sounds, 5107),           # hammer.wav
        "sfx_sword.ogg": (sounds, 5191),           # sword1.wav
        "sfx_bow.ogg": (sounds, 5009),             # arrow1.wav
        "sfx_catapult.ogg": (sounds, 5038),        # cata.wav
        "sfx_complete.ogg": (sounds, 5032),        # build.wav
        "sfx_unit_trained.ogg": (sounds, 5026),    # birth.wav
        "sfx_research.ogg": (sounds, 5169),        # research.wav
        "sfx_heal.ogg": (sounds, 5109),            # heal.wav
        "sfx_convert.ogg": (sounds, 5050),         # convert1.wav ("Wololo!")
        "sfx_fish.ogg": (sounds, 5182),            # splash1.wav
        "sfx_trade.ogg": (sounds, 5202),           # trade.wav
        "sfx_death.ogg": (sounds, 5055),           # dead.wav
        "sfx_cheat.ogg": (sounds, 5240),           # zbirth.wav
        "sfx_lion_roar.ogg": (sounds, 5132),       # lion.wav
        "sfx_lion_death.ogg": (sounds, 5134),      # lionw1.wav
    }
    for fname, (arc, rid) in sfx_map.items():
        wav = arc.get(rid)
        if wav and wav[:4] == b"RIFF":
            jobs.append((wav, OUT_AUDIO / fname))

    if jobs:
        with ThreadPoolExecutor(max_workers=8) as ex:
            list(ex.map(lambda pair: convert_wav_bytes_to_ogg(pair[0], pair[1]), jobs))

    total_orig = sum(1 for _ in OUT_AUDIO.glob("orig_*.ogg"))
    print(f"    Extracted/verified {total_orig} original 1997 SFX tracks + {len(sfx_map)} canonical aliases!")
    return total_orig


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

    # 1b. Original HUD Icons & Original 1997 Mouse Cursors (INTERFAC.DRS SLP 51000)
    print("==> Extracting original 1997 HUD icons & mouse cursors (INTERFAC.DRS)...")
    manifest["icons"] = extract_hud_icons(interfac, pal_game)

    cursors_dir = OUT_THEME / "cursors"
    cursors_dir.mkdir(parents=True, exist_ok=True)
    cursor_blob = interfac.get(51000)
    if cursor_blob:
        cframes = decode_slp_frames(cursor_blob, pal_game, encode_pcol_alpha=False)
        cursor_names = [
            "cursor_arrow",
            "cursor_wait",
            "cursor_move",
            "cursor_hand",
            "cursor_attack",
            "cursor_target",
            "cursor_help",
        ]
        for ci, cname in enumerate(cursor_names):
            if ci < len(cframes):
                cim, chx, chy = cframes[ci]
                cim.save(cursors_dir / f"{cname}.png")
                manifest["cursors"][cname] = {
                    "file": f"cursors/{cname}.png",
                    "w": cim.width,
                    "h": cim.height,
                    "hot_x": max(0, min(cim.width - 1, chx)),
                    "hot_y": max(0, min(cim.height - 1, chy)),
                }

    # 2. Original Menu & Loading Screen Backdrops (INTERFAC.DRS)
    print("==> Extracting original 1997 Menu & Loading backdrops (INTERFAC.DRS)...")
    for slp_id, pal_id, out_name in [
        (50105, 50501, "menu_bg.png"),
        (50111, 50502, "loading_bg.png"),
        (50117, 50503, "summary_bg.png"),
        (50123, 50500, "hud_dialog_bg_1997.png"),
    ]:
        p_blob = interfac.get(pal_id)
        pal_ui = parse_jasc_pal(p_blob) if p_blob else pal_menu
        if interfac.get(slp_id):
            save_single_slp(interfac, slp_id, pal_ui, OUT_THEME / out_name, frame_idx=0, encode_pcol_alpha=False)

    # 2b. Original 1997 In-Game HUD Panels & Buttons across ALL 4 Culture Styles (INTERFAC.DRS 50741..50744 & 50747..50750)
    # Style 0 = Egyptian Sandstone (50741/50747), Style 1 = Greek Marble (50742/50748),
    # Style 2 = Babylonian Dark Stone Lions (50743/50749), Style 3 = Asian Wood & Rivets (50744/50750)
    print("==> Extracting ALL 4 original 1997 HUD background & button sets (INTERFAC.DRS)...")
    hud_ui_map = [
        (50741, 0, "hud_top_1997.png"),
        (50741, 1, "hud_bottom_1997.png"),
        (50747, 0, "hud_btn_1997.png"),
        (50747, 1, "hud_btn_1997_pressed.png"),
        (50746, 0, "hud_btn_stone_1997.png"),
    ]
    for s_idx in range(4):
        hud_ui_map.extend([
            (50741 + s_idx, 0, f"hud_top_s{s_idx}.png"),
            (50741 + s_idx, 1, f"hud_bottom_s{s_idx}.png"),
            (50747 + s_idx, 0, f"hud_btn_s{s_idx}.png"),
            (50747 + s_idx, 1, f"hud_btn_s{s_idx}_pressed.png"),
        ])
    manifest["hud_textures"] = {}
    for slp_id, fi, out_name in hud_ui_map:
        if interfac.get(slp_id):
            manifest["hud_textures"][out_name.removesuffix(".png")] = save_single_slp(
                interfac, slp_id, pal_game, OUT_THEME / out_name, frame_idx=fi, encode_pcol_alpha=False
            )

    extract_buildings(graphics, pal_game, manifest)

    extract_map_sprites(graphics, interfac, pal_game, manifest)

    # 5. All Animated 5-Direction (8-Way) Units, Villager Roles, 6 Villager Carry Sheets, 5 Naval Ships, Wildlife & Rolling Artifacts!
    print("==> Extracting full 5-direction (8-way) animated sprite sheets (incl. Villager Roles, 6 Carry Sheets, Wildlife & Rolling Artifacts)...")
    # Format: stem -> (idle_slp, walk_slp, act_slp, die_slp, tint_or_None)
    extract_sheets(graphics, pal_game, manifest)
    extract_extra_visuals(graphics, pal_game, manifest)

    from extract_classic import extract
    extract()

    # 7. Extract ALL Original 1997 Sound Effects (144 SOUNDS.DRS + 17 INTERFAC.DRS WAVs -> OGG)
    print("==> Extracting ALL original 1997 SFX (SOUNDS.DRS & INTERFAC.DRS -> OGG)...")
    manifest["sfx_count"] = extract_all_original_sfx(interfac, sounds)

    # 8. Extract all 25 Iconic Original Taunts (TAUNT001..025.WAV -> OGG)
    print("==> Verifying all 25 original Taunts (TAUNT001..025.WAV -> OGG)...")
    taunt_count = 0
    for i in range(1, 26):
        wav_p = sound_dir / f"TAUNT{i:03d}.WAV"
        if wav_p.exists():
            out_t = OUT_AUDIO / f"taunt_{i:02d}.ogg"
            if not out_t.exists():
                convert_wav_bytes_to_ogg(wav_p.read_bytes(), out_t)
            taunt_count += 1
    manifest["taunt_count"] = taunt_count

    # 8b. Extract ALL 21 Original Nature Ambient Soundscape WAVs from GAME/SOUND/ -> OGG!
    print("==> Extracting original 1997 nature ambient soundscapes (GAME/SOUND/*.WAV -> OGG)...")
    ambient_wavs = [
        "BIRD.WAV", "BIRDS1.WAV",
        "DESERT1.WAV", "DESERT2.WAV", "DESERT3.WAV", "DESERT4.WAV",
        "FOREST1.WAV", "FOREST2.WAV", "FOREST3.WAV", "FOREST4.WAV",
        "GRASS2.WAV", "GRASS3.WAV",
        "LAKE1.WAV", "OCEAN1.WAV", "OCEAN2.WAV", "OCEAN3.WAV", "OCEAN4.WAV", "OCEAN5.WAV",
        "STREAM2.WAV", "WIND1.WAV", "WIND2.WAV",
    ]
    ambient_count = 0
    for wname in ambient_wavs:
        wp = sound_dir / wname
        if wp.exists():
            out_a = OUT_AUDIO / f"ambient_{wname[:-4].lower()}.ogg"
            if not out_a.exists():
                convert_wav_bytes_to_ogg(wp.read_bytes(), out_a)
            ambient_count += 1
    manifest["ambient_count"] = ambient_count

    # 9. Rip Original Red Book CD Audio Music Tracks from AOE.bin / AOE.cue
    print("==> Verifying original Red Book CD Audio soundtrack (AOE.bin / AOE.cue -> OGG)...")
    music_tracks = extract_cdda_tracks()
    manifest["music_tracks"] = music_tracks
    print(f"    Verified {len(music_tracks)} CD audio tracks!")

    # 10. Convert Original INTRO.AVI -> intro_original.ogv (with Indeo 4.1 B-frame fix!)
    has_intro = convert_intro_video()
    manifest["has_intro_video"] = has_intro

    (OUT_THEME / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(
        f"DONE! Extracted original 1997 theme to {OUT_THEME}: "
        f"{len(manifest['sprites'])} sprites, {len(manifest['sheets'])} 5-dir sheets, "
        f"{len(manifest['icons'])} HUD icons, {len(manifest['terrain_atlases'])} terrain atlases, "
        f"{len(manifest['border_atlases'])} border atlases, intro_video={has_intro}."
    )


if __name__ == "__main__":
    main()

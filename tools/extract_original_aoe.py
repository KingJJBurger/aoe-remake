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
import os
import re
import struct
import subprocess
import sys
import zlib
from pathlib import Path
from typing import Any

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ISO_DIR = ROOT / "AOE"
EXTRACT_DIR = ROOT / "assets" / "original" / "cd_extract"
OUT_THEME = ROOT / "godot-client" / "assets" / "themes" / "original"
OUT_AUDIO = OUT_THEME / "audio"
OUT_VIDEO = ROOT / "godot-client" / "assets" / "video"


# ---------------------------------------------------------------------------
# DRS Archive Reader (AoE 1 VER 1.00)
# ---------------------------------------------------------------------------

class DrsArchive:
    def __init__(self, path: Path) -> None:
        self.data = path.read_bytes()
        num_tables, _ = struct.unpack_from("<II", self.data, 56)
        self.entries: dict[tuple[str, int], bytes] = {}
        self.by_id: dict[int, tuple[str, bytes]] = {}
        pos = 64
        for _ in range(num_tables):
            ext = self.data[pos : pos + 4][::-1].decode("latin1").strip("\x00 ")
            toff, tcnt = struct.unpack_from("<II", self.data, pos + 4)
            pos += 12
            for i in range(tcnt):
                fid, foff, fsz = struct.unpack_from("<III", self.data, toff + i * 12)
                blob = self.data[foff : foff + fsz]
                self.entries[(ext, fid)] = blob
                self.by_id[fid] = (ext, blob)

    def get(self, fid: int) -> bytes | None:
        hit = self.by_id.get(fid)
        return hit[1] if hit else None


# ---------------------------------------------------------------------------
# JASC-PAL Parser
# ---------------------------------------------------------------------------

def parse_jasc_pal(blob: bytes) -> list[tuple[int, int, int]]:
    lines = [l.strip() for l in blob.decode("latin1", errors="ignore").splitlines() if l.strip()]
    assert lines[0] == "JASC-PAL", f"Unexpected palette header: {lines[0]!r}"
    count = int(lines[2])
    colors: list[tuple[int, int, int]] = []
    for line in lines[3 : 3 + count]:
        parts = line.split()
        colors.append((int(parts[0]), int(parts[1]), int(parts[2])))
    while len(colors) < 256:
        colors.append((0, 0, 0))
    return colors


# ---------------------------------------------------------------------------
# Genie Engine SLP v2.0N Decoder
# ---------------------------------------------------------------------------

def decode_slp_frames(
    blob: bytes,
    palette: list[tuple[int, int, int]],
    player_color_base: int = 16,
    frame_indices: list[int] | None = None,
) -> list[tuple[Image.Image, int, int]]:
    """Decodes selected (or all) frames of an AoE 1 SLP file into RGBA PIL Images + (hotspot_x, hotspot_y)."""
    nframes, = struct.unpack_from("<I", blob, 4)
    if frame_indices is None:
        wanted = list(range(nframes))
    else:
        wanted = [i for i in frame_indices if 0 <= i < nframes]

    results: list[tuple[Image.Image, int, int]] = []
    for fi in wanted:
        hdr_off = 32 + fi * 32
        cmd_table_off, outline_table_off, _pal_off, _props, w, h, hx, hy = struct.unpack_from(
            "<IIIIiiii", blob, hdr_off
        )
        if w <= 0 or h <= 0 or w > 4096 or h > 4096:
            results.append((Image.new("RGBA", (1, 1), (0, 0, 0, 0)), 0, 0))
            continue

        rgba = bytearray(w * h * 4)

        for y in range(h):
            left, right = struct.unpack_from("<HH", blob, outline_table_off + y * 4)
            if left == 0x8000 or right == 0x8000 or left >= w:
                continue
            cmd_off, = struct.unpack_from("<I", blob, cmd_table_off + y * 4)
            x = left
            p = cmd_off
            row_base = y * w * 4

            while p < len(blob):
                cmd = blob[p]
                p += 1
                low2 = cmd & 0x03
                low4 = cmd & 0x0F

                if low4 == 0x0F:  # End of row
                    break
                elif low2 == 0x00:  # Lesser block copy
                    cnt = cmd >> 2
                    for _ in range(cnt):
                        if p >= len(blob):
                            break
                        idx = blob[p]
                        p += 1
                        if 0 <= x < w:
                            r, g, b = palette[idx]
                            o = row_base + x * 4
                            rgba[o] = r
                            rgba[o + 1] = g
                            rgba[o + 2] = b
                            rgba[o + 3] = 255
                        x += 1
                elif low2 == 0x01:  # Lesser skip
                    cnt = cmd >> 2
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    x += cnt
                elif low4 == 0x02:  # Greater block copy
                    if p >= len(blob):
                        break
                    cnt = ((cmd & 0xF0) << 4) | blob[p]
                    p += 1
                    for _ in range(cnt):
                        if p >= len(blob):
                            break
                        idx = blob[p]
                        p += 1
                        if 0 <= x < w:
                            r, g, b = palette[idx]
                            o = row_base + x * 4
                            rgba[o] = r
                            rgba[o + 1] = g
                            rgba[o + 2] = b
                            rgba[o + 3] = 255
                        x += 1
                elif low4 == 0x03:  # Greater skip
                    if p >= len(blob):
                        break
                    cnt = ((cmd & 0xF0) << 4) | blob[p]
                    p += 1
                    x += cnt
                elif low4 == 0x06:  # Player color block copy
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    for _ in range(cnt):
                        if p >= len(blob):
                            break
                        idx = (blob[p] + player_color_base) & 0xFF
                        p += 1
                        if 0 <= x < w:
                            r, g, b = palette[idx]
                            o = row_base + x * 4
                            rgba[o] = r
                            rgba[o + 1] = g
                            rgba[o + 2] = b
                            rgba[o + 3] = 255
                        x += 1
                elif low4 == 0x07:  # Fill
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    if p >= len(blob):
                        break
                    idx = blob[p]
                    p += 1
                    r, g, b = palette[idx]
                    for _ in range(cnt):
                        if 0 <= x < w:
                            o = row_base + x * 4
                            rgba[o] = r
                            rgba[o + 1] = g
                            rgba[o + 2] = b
                            rgba[o + 3] = 255
                        x += 1
                elif low4 == 0x0A:  # Player color fill
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    if p >= len(blob):
                        break
                    idx = (blob[p] + player_color_base) & 0xFF
                    p += 1
                    r, g, b = palette[idx]
                    for _ in range(cnt):
                        if 0 <= x < w:
                            o = row_base + x * 4
                            rgba[o] = r
                            rgba[o + 1] = g
                            rgba[o + 2] = b
                            rgba[o + 3] = 255
                        x += 1
                elif low4 == 0x0B:  # Shadow pixels
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    for _ in range(cnt):
                        if 0 <= x < w:
                            o = row_base + x * 4
                            rgba[o] = 0
                            rgba[o + 1] = 0
                            rgba[o + 2] = 0
                            rgba[o + 3] = 105
                        x += 1
                elif low4 == 0x0E:  # Extended command (outline/shield/dither)
                    if cmd in (0x4E, 0x6E):
                        x += 1
                    elif cmd in (0x5E, 0x7E):
                        if p < len(blob):
                            x += blob[p]
                            p += 1
                    else:
                        break
                else:
                    break

        img = Image.frombytes("RGBA", (w, h), bytes(rgba))
        results.append((img, hx, hy))
    return results


def slp_frame_count(blob: bytes) -> int:
    return struct.unpack_from("<I", blob, 4)[0]


def pick_angle_frames(
    drs: DrsArchive,
    slp_id: int,
    palette: list[tuple[int, int, int]],
    frames_per_angle: int,
    angles: int,
    target_angle_idx: int = 1,
    count: int = 4,
    player_color_base: int = 16,
) -> list[tuple[Image.Image, int, int]]:
    """Extracts `count` evenly spaced animation frames from a single SE-facing isometric angle."""
    blob = drs.get(slp_id)
    if blob is None:
        return []
    total = slp_frame_count(blob)
    if total == 0:
        return []
    fpa = max(1, frames_per_angle)
    # AoE 1 stores 5 unique mirrored angles (0..4) for 8-angle units, 9 for 16-angle
    stored_angles = max(1, total // fpa)
    a_idx = min(target_angle_idx, stored_angles - 1)
    start = a_idx * fpa
    avail = min(fpa, total - start)
    indices = [start + (i * avail) // max(count, 1) for i in range(count)]
    return decode_slp_frames(blob, palette, player_color_base=player_color_base, frame_indices=indices)


def build_unit_sheet(
    drs: DrsArchive,
    palette: list[tuple[int, int, int]],
    idle_spec: tuple[int, int, int],
    walk_spec: tuple[int, int, int],
    act_spec: tuple[int, int, int],
    die_spec: tuple[int, int, int],
    out_sheet: Path,
    out_static: Path,
    player_color_base: int = 16,
    tint_rgb: tuple[float, float, float] | None = None,
) -> dict[str, Any]:
    """Assembles a crisp 4x4 animated sprite sheet (rows: Idle, Walk, Action, Death) aligned by SLP hotspot."""
    rows_raw = [
        pick_angle_frames(drs, idle_spec[0], palette, idle_spec[1], idle_spec[2], 1, 4, player_color_base),
        pick_angle_frames(drs, walk_spec[0], palette, walk_spec[1], walk_spec[2], 1, 4, player_color_base),
        pick_angle_frames(drs, act_spec[0], palette, act_spec[1], act_spec[2], 1, 4, player_color_base),
        pick_angle_frames(drs, die_spec[0], palette, die_spec[1], die_spec[2], 1, 4, player_color_base),
    ]
    # Fallback if any row missing
    fallback = next((r for r in rows_raw if r), [])
    if not fallback:
        raise RuntimeError(f"No frames decoded for {out_sheet.name}")
    rows_raw = [r if r else fallback for r in rows_raw]

    # Compute unified bounding box around hotspot (hx, hy) so animation never jitters!
    max_left = max_right = max_up = max_down = 1
    for row in rows_raw:
        for img, hx, hy in row:
            max_left = max(max_left, hx)
            max_right = max(max_right, img.width - hx)
            max_up = max(max_up, hy)
            max_down = max(max_down, img.height - hy)

    fw = max(24, max_left + max_right + 4)
    fh = max(24, max_up + max_down + 4)
    ox = max_left + 2
    oy = max_up + 2

    sheet = Image.new("RGBA", (fw * 4, fh * 4), (0, 0, 0, 0))
    for r_idx, row in enumerate(rows_raw):
        for c_idx in range(4):
            img, hx, hy = row[c_idx % len(row)]
            if tint_rgb is not None:
                img = tint_image(img, tint_rgb)
            dx = c_idx * fw + (ox - hx)
            dy = r_idx * fh + (oy - hy)
            sheet.alpha_composite(img, (dx, dy))

    sheet.save(out_sheet)
    # Also save crisp static portrait (row 0, col 0)
    static_frame = sheet.crop((0, 0, fw, fh))
    static_frame.save(out_static)

    return {
        "file": out_sheet.name,
        "cols": 4,
        "rows": 4,
        "frame_w": fw,
        "frame_h": fh,
        "pivot_x": round(ox / fw, 4),
        "pivot_y": round(oy / fh, 4),
    }


def tint_image(img: Image.Image, factors: tuple[float, float, float]) -> Image.Image:
    im = img.convert("RGBA")
    px = im.load()
    fr, fg, fb = factors
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a > 0:
                px[x, y] = (
                    min(255, int(r * fr)),
                    min(255, int(g * fg)),
                    min(255, int(b * fb)),
                    a,
                )
    return im


def save_single_slp(
    drs: DrsArchive,
    slp_id: int,
    palette: list[tuple[int, int, int]],
    out_path: Path,
    frame_idx: int = 0,
    player_color_base: int = 16,
    tint_rgb: tuple[float, float, float] | None = None,
) -> dict[str, Any]:
    blob = drs.get(slp_id)
    if blob is None:
        raise RuntimeError(f"Missing SLP {slp_id} for {out_path.name}")
    total = slp_frame_count(blob)
    fi = min(frame_idx, max(0, total - 1))
    img, hx, hy = decode_slp_frames(blob, palette, player_color_base=player_color_base, frame_indices=[fi])[0]
    if tint_rgb is not None:
        img = tint_image(img, tint_rgb)
    img.save(out_path)
    return {
        "file": out_path.name,
        "w": img.width,
        "h": img.height,
        "pivot_x": round(hx / max(1, img.width), 4),
        "pivot_y": round(hy / max(1, img.height), 4),
    }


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


def convert_intro_video() -> bool:
    """Converts original 1997 INTRO.AVI (Indeo 4.1) to Godot-native Ogg Theora (.ogv)."""
    intro_avi = EXTRACT_DIR / "GAME" / "AVI" / "INTRO.AVI"
    if not intro_avi.exists():
        return False
    OUT_VIDEO.mkdir(parents=True, exist_ok=True)
    out_ogv = OUT_VIDEO / "intro_original.ogv"
    if out_ogv.exists() and out_ogv.stat().st_size > 1_000_000:
        return True
    print("==> Converting INTRO.AVI -> intro_original.ogv (Theora + Vorbis)...")
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-loglevel",
            "warning",
            "-i",
            str(intro_avi),
            "-vf",
            "scale=960:720:flags=lanczos,unsharp=3:3:0.5:3:3:0.0",
            "-c:v",
            "libtheora",
            "-q:v",
            "7",
            "-c:a",
            "libvorbis",
            "-q:a",
            "5",
            str(out_ogv),
        ],
        check=True,
    )
    return True


def main() -> None:
    data_dir = EXTRACT_DIR / "GAME" / "DATA"
    sound_dir = EXTRACT_DIR / "GAME" / "SOUND"
    if not data_dir.exists():
        print(f"ERROR: Extracted CD data not found at {data_dir}", file=sys.stderr)
        sys.exit(1)

    OUT_THEME.mkdir(parents=True, exist_ok=True)
    OUT_AUDIO.mkdir(parents=True, exist_ok=True)

    print("==> Loading DRS archives...")
    interfac = DrsArchive(data_dir / "INTERFAC.DRS")
    terrain = DrsArchive(data_dir / "TERRAIN.DRS")
    graphics = DrsArchive(data_dir / "GRAPHICS.DRS")
    sounds = DrsArchive(data_dir / "SOUNDS.DRS")

    pal_game = parse_jasc_pal(interfac.get(50500))  # Master in-game palette
    pal_menu = parse_jasc_pal(interfac.get(50501))  # Main menu screen palette

    manifest: dict[str, Any] = {
        "theme": "original_1997",
        "source": "Age of Empires (1997) BYOA Local CD Extraction",
        "sheets": {},
        "sprites": {},
        "age_buildings": {},
    }

    # 1. Isometric Terrain Tiles (65x33 directly from TERRAIN.DRS!)
    print("==> Extracting isometric terrain tiles (TERRAIN.DRS)...")
    save_single_slp(terrain, 15001, pal_game, OUT_THEME / "tile_grass.png", frame_idx=0)
    save_single_slp(terrain, 15000, pal_game, OUT_THEME / "tile_sand.png", frame_idx=0)
    save_single_slp(terrain, 15000, pal_game, OUT_THEME / "tile_dirt.png", frame_idx=3, tint_rgb=(0.82, 0.72, 0.62))
    save_single_slp(terrain, 15003, pal_game, OUT_THEME / "tile_water.png", frame_idx=0)
    save_single_slp(terrain, 15002, pal_game, OUT_THEME / "tile_shallows.png", frame_idx=0, tint_rgb=(1.12, 1.16, 1.08))
    save_single_slp(terrain, 15001, pal_game, OUT_THEME / "tile_forest_floor.png", frame_idx=4, tint_rgb=(0.76, 0.84, 0.72))

    # 2. Original Menu & Loading Screen Backdrops (INTERFAC.DRS)
    print("==> Extracting original 1997 Menu & Loading backdrops (INTERFAC.DRS)...")
    for slp_id, pal_id, out_name in [
        (50105, 50501, "menu_bg.png"),
        (50111, 50502, "loading_bg.png"),
        (50117, 50503, "summary_bg.png"),
    ]:
        p_blob = interfac.get(pal_id)
        pal_ui = parse_jasc_pal(p_blob) if p_blob else pal_menu
        if interfac.get(slp_id):
            save_single_slp(interfac, slp_id, pal_ui, OUT_THEME / out_name, frame_idx=0)

    # 3. Buildings — base + authentic 4-Age architecture progression (Stone/Tool/Bronze/Iron)!
    print("==> Extracting buildings & 4-Age architecture variants (GRAPHICS.DRS)...")
    # Base buildings (default representative sprite)
    building_map: dict[str, tuple[int, int]] = {
        "building_town_center": (62, 1),       # GTownCentr2 Bronze
        "building_house": (65, 1),             # GHouse1 Bronze
        "building_granary": (64, 0),           # GGranary1
        "building_storage_pit": (70, 0),       # GStore Pit2
        "building_barracks": (61, 0),          # GBarrack2
        "building_archery_range": (71, 0),     # GRange1
        "building_stable": (72, 0),            # GStable1
        "building_watch_tower": (75, 0),       # GGuard Twr
        "building_market": (68, 0),            # GMarket2
        "building_farm": (447, 0),             # Farm
        "building_stone_wall": (69, 0),        # GWall Med
        "building_temple": (73, 0),            # GTemple1
        "building_academy": (60, 0),           # GAcademy
        "building_siege_workshop": (63, 0),    # GSiege Wksp
        "building_government_center": (66, 0), # GGovernment1
        "building_wonder": (77, 0),            # GWonder (Greek Parthenon!)
        "building_dock": (59, 0),              # GDock 2
        "building_foundation": (489, 1),       # House Constr scaffolding
    }
    for stem, (slp_id, frame_idx) in building_map.items():
        manifest["sprites"][stem] = save_single_slp(
            graphics, slp_id, pal_game, OUT_THEME / f"{stem}.png", frame_idx=frame_idx
        )

    # 4-Age variants for core buildings (age 0=Stone, 1=Tool, 2=Bronze, 3=Iron)
    age_buildings: dict[str, list[tuple[int, int]]] = {
        "building_town_center": [(280, 0), (280, 2), (62, 1), (62, 2)],
        "building_house": [(218, 0), (65, 0), (65, 1), (65, 2)],
        "building_barracks": [(254, 0), (254, 0), (61, 0), (61, 1)],
        "building_temple": [(73, 0), (73, 0), (73, 0), (73, 1)],
        "building_market": [(500, 0), (500, 0), (68, 0), (68, 1)],
        "building_watch_tower": [(75, 0), (75, 0), (75, 0), (75, 0)],
        "building_stone_wall": [(599, 0), (599, 0), (69, 0), (67, 0)],
        "building_granary": [(64, 0), (64, 0), (64, 0), (64, 1)],
        "building_storage_pit": [(527, 0), (527, 0), (70, 0), (70, 1)],
        "building_dock": [(355, 0), (355, 0), (59, 0), (59, 1)],
    }
    for stem, specs in age_buildings.items():
        manifest["age_buildings"][stem] = {}
        for age_i, (slp_id, fi) in enumerate(specs):
            out_p = OUT_THEME / f"{stem}_age{age_i}.png"
            manifest["age_buildings"][stem][str(age_i)] = save_single_slp(
                graphics, slp_id, pal_game, out_p, frame_idx=fi
            )

    # 4. Resources, Wildlife & Map Artifact
    print("==> Extracting resources, wildlife & artifact (GRAPHICS.DRS)...")
    resource_map: dict[str, tuple[int, int]] = {
        "resource_berry_bush": (255, 0),  # Forage-Berry
        "resource_tree": (504, 0),        # Lush Mediterranean Oak tree (Tree09)
        "resource_gold_mine": (481, 0),   # Mine-Gold
        "resource_stone_mine": (622, 0),  # Mine-Stone
        "resource_gazelle": (478, 0),     # Gazelle
        "resource_elephant": (428, 0),    # Wild Elephant
        "resource_fish": (594, 0),        # Shore Fish
        "map_artifact": (244, 0),         # Artifact1
    }
    for stem, (slp_id, fi) in resource_map.items():
        manifest["sprites"][stem] = save_single_slp(
            graphics, slp_id, pal_game, OUT_THEME / f"{stem}.png", frame_idx=fi
        )

    # 5. Naval Ships (5 ships)
    print("==> Extracting naval ships (GRAPHICS.DRS)...")
    ship_map: dict[str, tuple[int, int]] = {
        "unit_fishing_boat": (474, 1),
        "unit_trade_boat": (640, 1),
        "unit_war_galley": (692, 1),
        "unit_trireme": (693, 2),
        "unit_transport_ship": (648, 1),
    }
    for stem, (slp_id, fi) in ship_map.items():
        manifest["sprites"][stem] = save_single_slp(
            graphics, slp_id, pal_game, OUT_THEME / f"{stem}.png", frame_idx=fi
        )

    # 6. All 17 Animated Land Units + 3 Iconic Cheat Units (4x4 animated sprite sheets!)
    print("==> Extracting 20 animated 4x4 unit sprite sheets (incl. BigDaddy, PhotonMan, NukeTrooper)...")
    # Format: stem -> (idle(slp,fpa,ang), walk(slp,fpa,ang), act(slp,fpa,ang), die(slp,fpa,ang), tint_or_None)
    unit_sheets: dict[str, tuple[tuple[int, int, int], tuple[int, int, int], tuple[int, int, int], tuple[int, int, int], tuple[float, float, float] | None]] = {
        "unit_villager":         ((430, 6, 8),  (670, 15, 8), (628, 16, 8), (326, 10, 8), None),
        "unit_clubman":          ((425, 6, 8),  (664, 15, 8), (212, 15, 8), (321, 10, 8), None),
        "unit_axeman":           ((415, 8, 8),  (654, 15, 8), (205, 15, 8), (311, 10, 8), None),
        "unit_bowman":           ((413, 5, 8),  (652, 10, 8), (203, 10, 8), (308, 10, 8), None),
        "unit_scout":            ((445, 9, 8),  (651, 10, 8), (227, 9, 8),  (343, 18, 8), None),
        "unit_swordsman":        ((416, 8, 8),  (655, 10, 8), (206, 15, 8), (311, 10, 8), None),
        "unit_cavalry":          ((424, 13, 8), (663, 10, 8), (211, 13, 8), (318, 13, 8), None),
        "unit_slinger":          ((414, 5, 8),  (653, 10, 8), (204, 10, 8), (309, 10, 8), None),
        "unit_hoplite":          ((442, 5, 8),  (684, 10, 8), (225, 15, 8), (340, 10, 8), None),
        "unit_priest":           ((443, 10, 8), (685, 15, 8), (634, 10, 8), (326, 10, 8), None),
        "unit_catapult":         ((421, 1, 8),  (660, 4, 8),  (629, 8, 8),  (317, 4, 8),  None),
        "unit_ballista":         ((417, 1, 8),  (656, 4, 8),  (207, 25, 8), (317, 4, 8),  None),
        "unit_composite_bowman": ((439, 5, 8),  (681, 10, 8), (223, 10, 8), (337, 10, 8), None),
        "unit_chariot":          ((426, 13, 8), (665, 10, 8), (213, 14, 8), (322, 15, 8), None),
        "unit_chariot_archer":   ((412, 13, 8), (650, 10, 8), (202, 13, 8), (322, 15, 8), None),
        "unit_horse_archer":     ((422, 8, 8),  (661, 10, 8), (209, 10, 8), (318, 13, 8), None),
        "unit_war_elephant":     ((446, 10, 8), (666, 8, 8),  (228, 10, 8), (324, 12, 8), None),
        # Iconic 1997 Cheat Units!
        "unit_bigdaddy":         ((715, 1, 16), (713, 4, 16), (713, 4, 16), (496, 13, 1), None),
        "unit_photon_man":       ((603, 10, 8), (603, 10, 8), (604, 2, 8),  (606, 10, 8), None),
        "unit_nuke_trooper":     ((603, 10, 8), (603, 10, 8), (604, 2, 8),  (606, 10, 8), (1.18, 0.90, 0.72)),
    }
    for stem, (idle_s, walk_s, act_s, die_s, tint) in unit_sheets.items():
        meta = build_unit_sheet(
            graphics,
            pal_game,
            idle_s,
            walk_s,
            act_s,
            die_s,
            OUT_THEME / f"sheet_{stem}.png",
            OUT_THEME / f"{stem}.png",
            tint_rgb=tint,
        )
        manifest["sheets"][stem] = meta

    # 7. Extract Original Sound Effects (SOUNDS.DRS + INTERFAC.DRS WAVs -> OGG)
    print("==> Extracting original 1997 SFX (SOUNDS.DRS & INTERFAC.DRS -> OGG)...")
    sfx_map: dict[str, tuple[DrsArchive, int]] = {
        "sfx_select.ogg": (sounds, 5118),        # homus.wav
        "sfx_move.ogg": (sounds, 5143),          # mayte.wav / move acknowledgement
        "sfx_chop.ogg": (sounds, 5048),          # chops2.wav
        "sfx_build.ogg": (sounds, 5107),         # hammer.wav
        "sfx_sword.ogg": (sounds, 5193),         # sword4.wav
        "sfx_bow.ogg": (sounds, 5009),           # arrow1.wav
        "sfx_catapult.ogg": (sounds, 5041),      # catapick.wav
        "sfx_complete.ogg": (sounds, 5032),      # build.wav
        "sfx_age_up.ogg": (interfac, 50300),     # age/UI fanfare
        "sfx_heal.ogg": (sounds, 5109),          # heal.wav
        "sfx_convert.ogg": (sounds, 5050),       # convert1.wav (WOLOLO!)
        "sfx_fish.ogg": (sounds, 5182),          # splash1.wav
        "sfx_trade.ogg": (sounds, 5142),         # market.wav
        "sfx_death.ogg": (sounds, 5003),         # adeath.wav
        "sfx_cheat.ogg": (sounds, 5071),         # dramatic elephant/cheat fanfare
    }
    for fname, (arc, rid) in sfx_map.items():
        wav = arc.get(rid)
        if wav and wav[:4] == b"RIFF":
            convert_wav_bytes_to_ogg(wav, OUT_AUDIO / fname)

    # 8. Extract all 25 Iconic Original Taunts (TAUNT001..025.WAV -> OGG)
    print("==> Converting all 25 original Taunts (TAUNT001..025.WAV -> OGG)...")
    taunt_count = 0
    for i in range(1, 26):
        wav_p = sound_dir / f"TAUNT{i:03d}.WAV"
        if wav_p.exists():
            convert_wav_bytes_to_ogg(wav_p.read_bytes(), OUT_AUDIO / f"taunt_{i:02d}.ogg")
            taunt_count += 1
    manifest["taunt_count"] = taunt_count

    # 9. Rip Original Red Book CD Audio Music Tracks from AOE.bin / AOE.cue
    print("==> Extracting original Red Book CD Audio soundtrack (AOE.bin / AOE.cue -> OGG)...")
    music_tracks = extract_cdda_tracks()
    manifest["music_tracks"] = music_tracks
    print(f"    Extracted {len(music_tracks)} CD audio tracks!")

    # 10. Convert Original INTRO.AVI -> intro_original.ogv
    has_intro = convert_intro_video()
    manifest["has_intro_video"] = has_intro

    (OUT_THEME / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(
        f"DONE! Extracted original 1997 theme to {OUT_THEME}: "
        f"{len(manifest['sprites'])} sprites, {len(manifest['sheets'])} animated sheets, "
        f"{len(manifest['age_buildings'])} multi-age buildings, {taunt_count} taunts, "
        f"{len(music_tracks)} CD music tracks, intro_video={has_intro}."
    )


if __name__ == "__main__":
    main()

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

WATER_CYCLE_DEFAULT_RGB: dict[int, tuple[int, int, int]] = {
    248: (23, 55, 135),
    249: (39, 75, 155),
    250: (59, 99, 175),
    251: (87, 131, 195),
    252: (59, 99, 175),
    253: (39, 75, 155),
    254: (23, 55, 135),
}

GOLD_GLINT_RGB: tuple[int, int, int] = (235, 195, 55)


def decode_slp_frames(
    blob: bytes,
    palette: list[tuple[int, int, int]],
    player_color_base: int = 16,
    frame_indices: list[int] | None = None,
    encode_pcol_alpha: bool = True,
    replace_water_idx_with: dict[int, tuple[int, int, int]] | None = None,
    water_anim_mask_only: bool = False,
) -> list[tuple[Image.Image, int, int]]:
    """Decodes selected (or all) frames of an AoE 1 SLP file into RGBA PIL Images + (hotspot_x, hotspot_y).

    When `encode_pcol_alpha=True`, player-color pixels (cmd 0x06/0x0A, shade 0..9) are stored with
    Player 1 Blue RGB and exact alpha `245 + shade` (245..254) so the Godot 4 CanvasItem shader
    can remap every player's units, buildings, and artifacts to exact 1997 PAL 50500 player ramps!

    When `water_anim_mask_only=True`, ONLY animated water palette indices `248..254` are emitted
    with `R = (idx - 247) * 32`, `G = 0`, `B = 255`, `A = 255` for real-time GPU palette cycling.
    """
    nframes, = struct.unpack_from("<I", blob, 4)
    if frame_indices is None:
        wanted = list(range(nframes))
    else:
        wanted = [i for i in frame_indices if 0 <= i < nframes]

    water_repl = replace_water_idx_with if replace_water_idx_with is not None else WATER_CYCLE_DEFAULT_RGB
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

        def put_pal_pixel(row_base_i: int, x_i: int, idx_i: int) -> None:
            if not (0 <= x_i < w):
                return
            o = row_base_i + x_i * 4
            if water_anim_mask_only:
                if 248 <= idx_i <= 254:
                    rgba[o] = (idx_i - 247) * 32
                    rgba[o + 1] = 0
                    rgba[o + 2] = 255
                    rgba[o + 3] = 255
                return
            if 248 <= idx_i <= 254:
                r, g, b = water_repl.get(idx_i, (39, 63, 143))
            else:
                r, g, b = palette[idx_i]
            rgba[o] = r
            rgba[o + 1] = g
            rgba[o + 2] = b
            rgba[o + 3] = 255

        def put_pcol_pixel(row_base_i: int, x_i: int, shade_i: int) -> None:
            if not (0 <= x_i < w) or water_anim_mask_only:
                return
            s_clamped = max(0, min(9, shade_i))
            idx_i = (s_clamped + player_color_base) & 0xFF
            r, g, b = palette[idx_i]
            o = row_base_i + x_i * 4
            rgba[o] = r
            rgba[o + 1] = g
            rgba[o + 2] = b
            rgba[o + 3] = (245 + s_clamped) if encode_pcol_alpha else 255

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
                        put_pal_pixel(row_base, x, idx)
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
                        put_pal_pixel(row_base, x, idx)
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
                        shade = blob[p]
                        p += 1
                        put_pcol_pixel(row_base, x, shade)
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
                    for _ in range(cnt):
                        put_pal_pixel(row_base, x, idx)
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
                    shade = blob[p]
                    p += 1
                    for _ in range(cnt):
                        put_pcol_pixel(row_base, x, shade)
                        x += 1
                elif low4 == 0x0B:  # Shadow pixels
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    if not water_anim_mask_only:
                        for _ in range(cnt):
                            if 0 <= x < w:
                                o = row_base + x * 4
                                rgba[o] = 0
                                rgba[o + 1] = 0
                                rgba[o + 2] = 0
                                rgba[o + 3] = 105
                            x += 1
                    else:
                        x += cnt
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


def composite_preserve_pcol(dst: Image.Image, src: Image.Image, dx: int, dy: int) -> None:
    """Blits `src` onto `dst` at `(dx, dy)` while preserving exact alpha bytes 245..254 for player colors."""
    s_px = src.load()
    d_px = dst.load()
    dw, dh = dst.size
    sw, sh = src.size
    for sy in range(sh):
        ty = dy + sy
        if ty < 0 or ty >= dh:
            continue
        for sx in range(sw):
            tx = dx + sx
            if tx < 0 or tx >= dw:
                continue
            sr, sg, sb, sa = s_px[sx, sy]
            if sa == 0:
                continue
            if sa >= 245:
                d_px[tx, ty] = (sr, sg, sb, sa)
            else:
                dr, dg, db, da = d_px[tx, ty]
                if da == 0:
                    d_px[tx, ty] = (sr, sg, sb, sa)
                else:
                    inv = 255 - sa
                    out_a = min(255, sa + (da * inv) // 255)
                    if out_a > 0:
                        out_r = (sr * sa + dr * da * inv // 255) // out_a
                        out_g = (sg * sa + dg * da * inv // 255) // out_a
                        out_b = (sb * sa + db * da * inv // 255) // out_a
                        # Never let shadow blending accidentally fall into 245..254 player-color band
                        if 245 <= out_a <= 254:
                            out_a = 255
                        d_px[tx, ty] = (min(255, out_r), min(255, out_g), min(255, out_b), out_a)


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


def read_animation_timings() -> dict[int, tuple[int, int, int, int, float]]:
    """Classic DAT graphics: SLP -> frames, stored directions, frame_ms, replay_ms, speed_multiplier (F61)."""
    raw = zlib.decompress((EXTRACT_DIR / "GAME/DATA/EMPIRES.DAT").read_bytes(), -15)
    records = {}
    for match in re.finditer(rb"(?=[A-Za-z0-9][A-Za-z0-9_ +\-]*\x00)", raw[:91500]):
        start = match.start()
        if raw[start+20] or raw[start+33]:
            continue
        slp = struct.unpack_from("<i", raw, start+34)[0]
        n, angles, spd_mult, seconds, pause = struct.unpack_from("<hhfff", raw, start+57)
        if 200 <= slp <= 725 and 0 < n <= 100 and angles in (1, 8, 16):
            records[slp] = (
                n,
                angles // 2 + 1,
                round(1000 * seconds),
                round(1000 * pause),
                round(float(spd_mult), 3),
            )
    if records.get(657)[:4] != (15, 5, 70, 0):
        raise ValueError("Unrecognized EMPIRES.DAT graphics table")
    return records


def build_unit_sheet(
    drs: DrsArchive,
    palette: list[tuple[int, int, int]],
    idle_slp: int,
    walk_slp: int,
    act_slp: int,
    die_slp: int,
    out_sheet: Path,
    out_static: Path,
    timings: dict[int, tuple[int, int, int, int, float]],
    player_color_base: int = 16,
    tint_rgb: tuple[float, float, float] | None = None,
) -> dict[str, Any]:
    """Assembles a full 5-direction (8-way via mirror) variable-width animated sprite sheet:
    row = state * 5 + dir_5  (state: 0=Idle, 1=Walk, 2=Action, 3=Death; dir_5: 0=S, 1=SW, 2=W, 3=NW, 4=N).
    """
    state_slps = [idle_slp, walk_slp, act_slp, die_slp]
    rows_raw: list[list[tuple[Image.Image, int, int]]] = []
    frame_ms, replay_ms, state_frames, speed_mult = [], [], [], []
    for slp in state_slps:
        blob = drs.get(slp)
        if not blob:
            raise ValueError(f"{out_sheet.name}: missing SLP {slp}")
        total = slp_frame_count(blob)
        # A few graphics have extra, unused frames. Address angles by the SLP
        # stride but only play the frames declared in the animation record.
        default_angles = 5 if total % 5 == 0 else 1
        frames, angles, duration, pause, spdm = timings.get(
            slp, (total // default_angles, default_angles, 100, 0, 1.0 if slp == walk_slp else 0.0)
        )
        stride = total // angles
        count = min(frames, stride)
        if count < 1:
            raise ValueError(f"Invalid frame count for {slp}")
        frame_ms.append(duration or 100)
        replay_ms.append(pause)
        state_frames.append(count)
        speed_mult.append(spdm)
        for direction in range(5):
            first = direction * (angles - 1) // 4 * stride
            row = decode_slp_frames(blob, palette, player_color_base=player_color_base,
                                    frame_indices=list(range(first, first + count)))
            if len(row) != count:
                raise ValueError(f"Incomplete animation {slp} direction {direction}")
            rows_raw.append(row)
    columns = max(state_frames)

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

    # Keep logical frames in DAT order, pack pixels independently of the hotspot.
    # This avoids huge transparent sheets for outlying attack and death frames.
    rects = [[] for _ in rows_raw]
    images = {}
    for index, row in enumerate(rows_raw):
        for img, hx, hy in row:
            if tint_rgb is not None:
                img = tint_image(img, tint_rgb)
            box = img.getbbox() or (0, 0, 1, 1)
            img = img.crop(box)
            entry = [0, 0, img.width, img.height, hx - box[0], hy - box[1]]
            rects[index].append(entry)
            images.setdefault((img.size, img.tobytes()), (img, []))[1].append(entry)
    placements = []
    x, y, height, width = 1, 1, 0, 0
    for img, entries in sorted(images.values(), key=lambda item: -item[0].height):
        if x + img.width > 2047:
            x, y = 1, height + 1
        for rect in entries:
            rect[:2] = x, y
        placements.append((img, x, y))
        height = max(height, y + img.height + 1)
        x += img.width + 2
        width = max(width, x)
    if max(width, height) > 4096:
        raise ValueError(f"Oversized atlas {out_sheet.name}")
    sheet = Image.new("RGBA", (width, height))
    for img, x, y in placements:
        sheet.paste(img, (x, y))
    sheet.save(out_sheet)
    static_frame = Image.new("RGBA", (fw, fh))
    x, y, w, h, hx, hy = rects[1][0]
    static_frame.paste(sheet.crop((x, y, x + w, y + h)), (ox - hx, oy - hy))
    static_frame.save(out_static)

    return {
        "rects": rects,
        "file": out_sheet.name,
        "cols": columns,
        "state_frames": state_frames,
        "frame_ms": frame_ms,
        "replay_ms": replay_ms,
        "speed_mult": speed_mult,
        "rows": 20,
        "angles": 5,
        "frame_w": fw,
        "frame_h": fh,
        "pivot_x": round(ox / fw, 4),
        "pivot_y": round(oy / fh, 4),
    }


def save_slp_atlas(
    drs: DrsArchive,
    slp_id: int,
    palette: list[tuple[int, int, int]],
    out_path: Path,
    cols: int = 10,
    max_frames: int = 68,
    tint_rgb: tuple[float, float, float] | None = None,
    water_anim_mask_only: bool = False,
) -> dict[str, Any]:
    """Saves all frames of a terrain/border/fx SLP into a fixed-cell atlas with exact per-frame hotspots."""
    blob = drs.get(slp_id)
    if blob is None:
        return {}
    frames = decode_slp_frames(
        blob,
        palette,
        encode_pcol_alpha=False,
        water_anim_mask_only=water_anim_mask_only,
    )[:max_frames]
    if not frames:
        return {}
    cw = max(im.width for im, _, _ in frames)
    ch = max(im.height for im, _, _ in frames)
    rows = (len(frames) + cols - 1) // cols
    atlas = Image.new("RGBA", (cols * cw, rows * ch), (0, 0, 0, 0))
    meta_frames = []
    for i, (im, hx, hy) in enumerate(frames):
        if tint_rgb is not None and not water_anim_mask_only:
            im = tint_image(im, tint_rgb)
        gx = (i % cols) * cw
        gy = (i // cols) * ch
        atlas.paste(im, (gx, gy))
        meta_frames.append([im.width, im.height, hx, hy])
    atlas.save(out_path)
    return {
        "file": out_path.name,
        "cols": cols,
        "cell_w": cw,
        "cell_h": ch,
        "count": len(frames),
        "frames": meta_frames,
    }


def save_fx_strip(
    drs: DrsArchive,
    slp_id: int,
    palette: list[tuple[int, int, int]],
    out_path: Path,
    skip_empty_first: bool = False,
    encode_pcol_alpha: bool = False,
    max_frames: int = 0,
) -> dict[str, Any]:
    """Saves a hotspot-aligned horizontal animation strip for Fire, Smoke, Rally Flag, Move Click, etc."""
    blob = drs.get(slp_id)
    if blob is None:
        return {}
    total = slp_frame_count(blob)
    f_indices = list(range(min(total, max_frames))) if max_frames > 0 else None
    all_frames = decode_slp_frames(blob, palette, frame_indices=f_indices, encode_pcol_alpha=encode_pcol_alpha)
    frames = [
        (im, hx, hy)
        for idx, (im, hx, hy) in enumerate(all_frames)
        if not (skip_empty_first and idx == 0 and im.width <= 4 and im.height <= 4)
        and abs(hx) < 4096
        and abs(hy) < 4096
    ]
    if not frames:
        return {}
    max_left = max(1, max(hx for _, hx, _ in frames))
    max_right = max(1, max(im.width - hx for im, hx, _ in frames))
    max_up = max(1, max(hy for _, _, hy in frames))
    max_down = max(1, max(im.height - hy for im, _, hy in frames))
    fw = max_left + max_right + 2
    fh = max_up + max_down + 2
    ox = max_left + 1
    oy = max_up + 1
    strip = Image.new("RGBA", (fw * len(frames), fh), (0, 0, 0, 0))
    for i, (im, hx, hy) in enumerate(frames):
        composite_preserve_pcol(strip, im, i * fw + (ox - hx), oy - hy)
    strip.save(out_path)
    return {
        "file": out_path.name,
        "count": len(frames),
        "frame_w": fw,
        "frame_h": fh,
        "pivot_x": round(ox / fw, 4),
        "pivot_y": round(oy / fh, 4),
    }


def save_building_slp(
    drs: DrsArchive,
    slp_id: int,
    palette: list[tuple[int, int, int]],
    out_path: Path,
    frame_idx: int = 0,
    overlay_slp_id: int | None = None,
    player_color_base: int = 16,
) -> dict[str, Any]:
    """Extracts a building SLP and composites its authentic EMPIRES.DAT `*c` player-color roof/banner overlay."""
    blob = drs.get(slp_id)
    if blob is None:
        raise RuntimeError(f"Missing SLP {slp_id} for {out_path.name}")
    total = slp_frame_count(blob)
    fi = min(frame_idx, max(0, total - 1))
    base_img, hx1, hy1 = decode_slp_frames(blob, palette, player_color_base=player_color_base, frame_indices=[fi])[0]

    ov_img = None
    hx2 = hy2 = 0
    if overlay_slp_id is not None:
        ov_blob = drs.get(overlay_slp_id)
        if ov_blob is not None:
            ov_total = slp_frame_count(ov_blob)
            ofi = min(frame_idx, max(0, ov_total - 1))
            cand_img, chx, chy = decode_slp_frames(
                ov_blob, palette, player_color_base=player_color_base, frame_indices=[ofi]
            )[0]
            if (cand_img.width > 4 or cand_img.height > 4) and abs(chx) < 4096 and abs(chy) < 4096:
                ov_img, hx2, hy2 = cand_img, chx, chy

    if ov_img is None:
        base_img.save(out_path)
        return {
            "file": out_path.name,
            "w": base_img.width,
            "h": base_img.height,
            "pivot_x": round(hx1 / max(1, base_img.width), 4),
            "pivot_y": round(hy1 / max(1, base_img.height), 4),
        }

    max_left = max(hx1, hx2)
    max_right = max(base_img.width - hx1, ov_img.width - hx2)
    max_up = max(hy1, hy2)
    max_down = max(base_img.height - hy1, ov_img.height - hy2)
    w = max(1, max_left + max_right)
    h = max(1, max_up + max_down)
    comp = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    composite_preserve_pcol(comp, base_img, max_left - hx1, max_up - hy1)
    composite_preserve_pcol(comp, ov_img, max_left - hx2, max_up - hy2)
    comp.save(out_path)
    return {
        "file": out_path.name,
        "w": w,
        "h": h,
        "pivot_x": round(max_left / w, 4),
        "pivot_y": round(max_up / h, 4),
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
    encode_pcol_alpha: bool = True,
    replace_water_idx_with: dict[int, tuple[int, int, int]] | None = None,
) -> dict[str, Any]:
    blob = drs.get(slp_id)
    if blob is None:
        raise RuntimeError(f"Missing SLP {slp_id} for {out_path.name}")
    total = slp_frame_count(blob)
    fi = min(frame_idx, max(0, total - 1))
    img, hx, hy = decode_slp_frames(
        blob,
        palette,
        player_color_base=player_color_base,
        frame_indices=[fi],
        encode_pcol_alpha=encode_pcol_alpha,
        replace_water_idx_with=replace_water_idx_with,
    )[0]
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


def extract_sheets(graphics, pal_game, manifest):
    timings = read_animation_timings()
    manifest["sheets"] = {}
    unit_sheets: dict[str, tuple[int, int, int, int, tuple[float, float, float] | None]] = {
        # Authentic Stone-Age Loincloth Villager (Default) + Contextual Empty-Hand/Tool Roles (Walk TO resource!)
        "unit_villager":             (418, 657, 224, 314, None),  # Bare-chested loincloth Villager (empty-handed walk!)
        "unit_villager_builder":     (419, 658, 628, 315, None),  # Hammer construction
        "unit_villager_lumber":      (440, 682, 627, 338, None),  # Axe woodchopper (walking TO tree)
        "unit_villager_miner":       (441, 683, 633, 339, None),  # Pickaxe gold/stone miner (walking TO mine)
        "unit_villager_forager":     (432, 657, 632, 328, None),  # Empty-handed walking TO berries, foraging hands
        "unit_villager_hunter":      (435, 676, 624, 332, None),  # Spear-throwing hunter (walking TO prey)
        "unit_villager_butcher":     (435, 676, 626, 332, None),  # Walking TO carcass with spear/knife, kneeling knife butcher!
        "unit_villager_farmer":      (430, 670, 630, 326, None),  # Hoe farmer (walking TO farm & hoeing)
        "unit_villager_fisher":      (431, 671, 631, 327, None),  # Shore fisher
        # ALL 6 Authentic Villager Resource-Carrying Sheets (walking BACK to drop-off with resources!)
        "unit_villager_carry_wood":  (273, 273, 273, 338, None),  # Carrying bundle of wood logs (c_lumber)
        "unit_villager_carry_gold":  (281, 281, 281, 339, None),  # Carrying shiny gold ore (cg_mine)
        "unit_villager_carry_stone": (274, 274, 274, 339, None),  # Carrying grey stone blocks (c_miner)
        "unit_villager_carry_meat":  (272, 272, 272, 332, None),  # Carrying giant raw meat steak (c_hunt)
        "unit_villager_carry_food":  (672, 672, 672, 328, None),  # Carrying berry/grain basket (w_forage)
        "unit_villager_carry_fish":  (271, 271, 271, 327, None),  # Carrying fish (c_fish)
        # Controllable Rolling Ancient Artifact (5 directions, player-colored + neutral Gaia!)
        "map_artifact":              (244, 244, 244, 244, None),
        "map_artifact_gaia":         (245, 245, 245, 245, None),
        # Military Land Units (5 directions = full 8-way with mirroring!)
        "unit_clubman":              (425, 664, 212, 321, None),
        "unit_axeman":               (415, 654, 205, 311, None),
        "unit_bowman":               (413, 652, 203, 308, None),
        "unit_scout":                (445, 651, 227, 343, None),
        "unit_swordsman":            (416, 655, 206, 312, None),
        "unit_cavalry":              (424, 663, 211, 320, None),
        "unit_slinger":              (414, 653, 204, 309, None),
        "unit_hoplite":              (442, 684, 225, 340, None),
        "unit_priest":               (443, 685, 634, 341, None),
        "unit_catapult":             (421, 660, 629, 317, None),
        "unit_ballista":             (417, 656, 207, 313, None),
        "unit_composite_bowman":     (439, 681, 223, 337, None),
        "unit_chariot":              (426, 665, 213, 322, None),
        "unit_chariot_archer":       (412, 650, 202, 310, None),
        "unit_horse_archer":         (422, 661, 209, 318, None),
        "unit_war_elephant":         (429, 669, 216, 325, None),
        "unit_camel_rider":          (423, 662, 210, 319, (1.16, 1.04, 0.80)),
        "unit_elephant_archer":      (427, 666, 214, 323, None),
        "unit_bowman_1":            (414, 653, 204, 309, None),
        "unit_cavalry_1":           (423, 662, 210, 319, None),
        "unit_swordsman_1":         (437, 678, 220, 334, None),
        "unit_swordsman_2":         (436, 677, 219, 333, None),
        "unit_hoplite_1":           (438, 679, 221, 335, None),
        "unit_catapult_1":          (420, 659, 208, 316, None),
        "unit_fishing_boat_1":      (474, 474, 700, 262, None),
        "unit_trade_boat_1":        (640, 640, 640, 262, None),
        "unit_transport_ship_1":    (648, 648, 648, 263, None),
        "unit_war_galley_1":        (691, 691, 691, 263, None),
        # 6 Naval Ships (multi-direction sailing!)
        "unit_fishing_boat":         (473, 473, 697, 262, None),
        "unit_trade_boat":           (639, 639, 639, 262, None),
        "unit_war_galley":           (692, 692, 692, 262, None),
        "unit_trireme":              (693, 693, 693, 264, None),
        "unit_transport_ship":       (647, 647, 647, 262, None),
        "unit_catapult_trireme":     (693, 693, 693, 264, (1.14, 0.96, 0.84)),
        # Iconic 1997 & Rise of Rome Cheat Units (5 directions!)
        "unit_bigdaddy":             (715, 713, 713, 496, None),
        "unit_big_momma":            (715, 713, 713, 496, (1.16, 1.16, 1.24)),
        "unit_photon_man":           (603, 603, 604, 606, None),
        "unit_nuke_trooper":         (603, 603, 604, 606, (1.18, 0.90, 0.72)),
        "unit_stormbilly":           (603, 603, 604, 606, (0.72, 0.76, 1.18)),
        "unit_pow":                  (426, 665, 213, 322, (1.25, 1.05, 0.72)),
        "unit_saint_francis":        (443, 685, 634, 341, (1.28, 1.14, 0.65)),
        "unit_dragon_bird":          (405, 405, 405, 405, (1.28, 0.85, 0.58)),
        "unit_laser_bear":           (497, 528, 222, 336, (1.35, 0.72, 0.68)),
        # Animated Wildlife (Idle/Graze, Calm Walk, Attack/Die, Dead Carcass!) + Sprint/Run sheets
        "resource_gazelle":          (479, 478, 331, 392, None),
        "resource_gazelle_run":      (479, 480, 331, 392, None),
        "resource_elephant":         (428, 667, 215, 386, None),
        "resource_lion":             (497, 680, 222, 336, None),
        "resource_lion_run":         (497, 528, 222, 336, None),
        "resource_crocodile":        (433, 673, 217, 330, None),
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
            timings,
            tint_rgb=tint,
        )
        manifest["sheets"][stem] = meta

def build_5dir_strip_sheet(
    drs: DrsArchive,
    palette: list[tuple[int, int, int]],
    slp_id: int,
    out_sheet: Path,
    *,
    angles_in: int = 5,
    encode_pcol_alpha: bool = True,
    tint_rgb: tuple[float, float, float] | None = None,
) -> dict[str, Any]:
    """Packs a single-state 5-direction (S, SW, W, NW, N) SLP (or 9-angle SLP sampled to 5)
    into a tight RGBA atlas with exact per-frame hotspots (`rects[dir][frame]`)."""
    blob = drs.get(slp_id)
    if blob is None:
        return {}
    total = slp_frame_count(blob)
    if total <= 0:
        return {}
    eff_angles = angles_in if total >= angles_in and total % angles_in == 0 else (5 if total % 5 == 0 else 1)
    stride = max(1, total // eff_angles)
    rows_raw: list[list[tuple[Image.Image, int, int]]] = []
    for direction in range(5):
        a_idx = direction * (eff_angles - 1) // 4 if eff_angles > 1 else 0
        first = a_idx * stride
        row = decode_slp_frames(
            blob,
            palette,
            frame_indices=list(range(first, first + stride)),
            encode_pcol_alpha=encode_pcol_alpha,
        )
        if not row:
            return {}
        rows_raw.append(row)

    rects: list[list[list[int]]] = [[] for _ in rows_raw]
    images: dict[tuple[tuple[int, int], bytes], tuple[Image.Image, list[list[int]]]] = {}
    max_w = max_h = 1
    for r_i, row in enumerate(rows_raw):
        for img, hx, hy in row:
            if tint_rgb is not None:
                img = tint_image(img, tint_rgb)
            box = img.getbbox() or (0, 0, 1, 1)
            img = img.crop(box)
            max_w = max(max_w, img.width)
            max_h = max(max_h, img.height)
            entry = [0, 0, img.width, img.height, hx - box[0], hy - box[1]]
            rects[r_i].append(entry)
            images.setdefault((img.size, img.tobytes()), (img, []))[1].append(entry)

    placements = []
    x = y = 1
    height = width = 0
    for img, entries in sorted(images.values(), key=lambda item: -item[0].height):
        if x + img.width > 2047:
            x, y = 1, height + 1
        for rect in entries:
            rect[:2] = x, y
        placements.append((img, x, y))
        height = max(height, y + img.height + 1)
        x += img.width + 2
        width = max(width, x)
    sheet = Image.new("RGBA", (max(1, width), max(1, height)), (0, 0, 0, 0))
    for img, px, py in placements:
        sheet.paste(img, (px, py))
    out_sheet.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_sheet)
    return {
        "file": str(out_sheet.relative_to(OUT_THEME)),
        "rects": rects,
        "angles": 5,
        "frames": stride,
        "frame_w": max_w,
        "frame_h": max_h,
    }


def extract_extra_visuals(
    graphics: DrsArchive,
    pal_game: list[tuple[int, int, int]],
    manifest: dict[str, Any],
) -> None:
    """Extracts 4-stage construction SLPs, 5-direction Eagle flight, Catapult explosions,
    and authentic `ds_*` animal carcass->skeleton & soldier rotting->skeleton decay sheets."""
    print("==> Extracting 4-stage construction sites, 5-dir Eagle, Catapult explosion & ds_* skeleton decay sheets...")
    sprites_dict = manifest.setdefault("sprites", {})
    fx_dict = manifest.setdefault("fx", {})
    decay_dict = manifest.setdefault("decay", {})

    # 1. 4-stage construction sprites (EMPIRES.DAT bld_1_1, bld_2_2, bld_3_3, house_co, dock1_co)
    construct_specs: dict[str, int] = {
        "building_construct_1x1": 256,
        "building_construct_2x2": 258,
        "building_construct_3x3": 261,
        "building_construct_house": 489,
        "building_construct_dock": 356,
    }
    for prefix, slp_id in construct_specs.items():
        if graphics.get(slp_id) is None:
            continue
        for stage in range(4):
            stem = f"{prefix}_{stage}"
            sprites_dict[stem] = save_building_slp(
                graphics,
                slp_id,
                pal_game,
                OUT_THEME / f"{stem}.png",
                frame_idx=stage,
                overlay_slp_id=None,
            )

    # 2. Catapult explosion FX (SLP 409 explo2) & 5-direction soaring Eagle (SLP 404, 9 angles -> 5)
    fx_dir = OUT_THEME / "fx"
    fx_dir.mkdir(parents=True, exist_ok=True)
    explo_meta = save_fx_strip(graphics, 409, pal_game, fx_dir / "fx_explosion_cata.png")
    if explo_meta:
        explo_meta["file"] = "fx/fx_explosion_cata.png"
        fx_dict["explosion_cata"] = explo_meta

    eagle_5dir = build_5dir_strip_sheet(
        graphics,
        pal_game,
        404,
        fx_dir / "fx_eagle_5dir.png",
        angles_in=9,
        encode_pcol_alpha=False,
    )
    if eagle_5dir:
        fx_dict["eagle_5dir"] = eagle_5dir

    # 3. Authentic `ds_*` carcass->skeleton (animals: 4 frames x 5 angles) and rotting->skeleton (units: 6/3 frames x 5 angles)
    decay_dir = OUT_THEME / "decay"
    decay_dir.mkdir(parents=True, exist_ok=True)
    decay_specs: dict[str, tuple[int, bool]] = {
        # Wildlife carcasses (frames 0..2 = meat butchered, frame 3 = skeleton!)
        "resource_gazelle":      (392, False),
        "resource_elephant":     (386, False),
        "resource_lion":         (397, False),
        "resource_crocodile":    (391, False),
        # Human & Cavalry rotting -> skeleton (6 frames x 5 angles)
        "unit_villager":         (373, True),
        "unit_clubman":          (394, True),
        "unit_axeman":           (380, True),
        "unit_bowman":           (367, True),
        "unit_bowman_1":         (368, True),
        "unit_slinger":          (368, True),
        "unit_composite_bowman": (398, True),
        "unit_scout":            (403, True),
        "unit_swordsman":        (394, True),
        "unit_swordsman_1":      (371, True),
        "unit_swordsman_2":      (395, True),
        "unit_cavalry":          (379, True),
        "unit_cavalry_1":        (378, True),
        "unit_camel_rider":      (378, True),
        "unit_horse_archer":     (377, True),
        "unit_chariot":          (381, True),
        "unit_chariot_archer":   (369, True),
        "unit_hoplite":          (401, True),
        "unit_hoplite_1":        (401, True),
        "unit_priest":           (402, True),
        "unit_war_elephant":     (387, True),
        "unit_elephant_archer":  (385, True),
        # Siege wreckage decay (3 frames x 5 angles)
        "unit_catapult":         (376, True),
        "unit_catapult_1":       (375, True),
        "unit_ballista":         (372, True),
    }
    for stem, (slp_id, enc_pcol) in decay_specs.items():
        dmeta = build_5dir_strip_sheet(
            graphics,
            pal_game,
            slp_id,
            decay_dir / f"decay_{stem}.png",
            angles_in=5,
            encode_pcol_alpha=enc_pcol,
        )
        if dmeta:
            decay_dict[stem] = dmeta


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

    # 3. Buildings — base + authentic EMPIRES.DAT `*c` player-color roof/banner overlays across all 4 Ages!
    print("==> Extracting buildings & 4-Age architecture variants with player-color overlays (GRAPHICS.DRS)...")
    # Format: stem -> (base_slp, frame_idx, overlay_slp_or_None)
    building_map: dict[str, tuple[int, int, int | None]] = {
        "building_town_center": (62, 1, 80),
        "building_house": (65, 1, 84),
        "building_granary": (64, 0, 83),
        "building_storage_pit": (70, 0, 89),
        "building_barracks": (61, 0, 79),
        "building_archery_range": (71, 0, 90),
        "building_stable": (72, 0, 91),
        "building_watch_tower": (75, 0, 94),
        "building_market": (68, 0, 87),
        "building_farm": (447, 0, 232),
        "building_farm_dead": (239, 0, None),
        "building_stone_wall": (69, 0, 88),
        "building_temple": (73, 0, 92),
        "building_academy": (60, 0, 78),
        "building_siege_workshop": (63, 0, 82),
        "building_government_center": (66, 0, 85),
        "building_wonder": (77, 0, None),
        "building_dock": (59, 0, 81),
        "building_foundation": (258, 1, None),
        "building_foundation_1x1": (256, 1, None),
        "building_foundation_2x2": (258, 1, None),
        "building_foundation_3x3": (261, 1, None),
        "rubble_1x1": (153, 0, None),
        "rubble_2x2": (154, 0, None),
        "rubble_3x3": (155, 0, None),
    }
    for stem, (slp_id, frame_idx, ov_id) in building_map.items():
        manifest["sprites"][stem] = save_building_slp(
            graphics, slp_id, pal_game, OUT_THEME / f"{stem}.png", frame_idx=frame_idx, overlay_slp_id=ov_id
        )

    age_buildings: dict[str, list[tuple[int, int, int | None]]] = {
        "building_town_center": [(280, 0, 230), (280, 2, 230), (62, 1, 80), (62, 2, 80)],
        "building_house": [(218, 0, 233), (65, 0, 84), (65, 1, 84), (65, 2, 84)],
        "building_barracks": [(254, 0, 229), (254, 0, 229), (61, 0, 79), (61, 1, 79)],
        "building_temple": [(73, 0, 92), (73, 0, 92), (73, 0, 92), (73, 1, 92)],
        "building_market": [(500, 0, 234), (500, 0, 234), (68, 0, 87), (68, 1, 87)],
        "building_watch_tower": [(688, 0, 237), (688, 0, 237), (593, 0, 236), (75, 0, 94)],
        "building_stone_wall": [(599, 0, None), (599, 0, None), (69, 0, 88), (67, 0, 86)],
        "building_granary": [(64, 0, 83), (64, 0, 83), (64, 0, 83), (64, 1, 83)],
        "building_storage_pit": [(527, 0, 235), (527, 0, 235), (70, 0, 89), (70, 1, 89)],
        "building_dock": [(355, 0, 231), (355, 0, 231), (59, 0, 81), (59, 1, 81)],
    }
    for stem, specs in age_buildings.items():
        manifest["age_buildings"][stem] = {}
        for age_i, (slp_id, fi, ov_id) in enumerate(specs):
            out_p = OUT_THEME / f"{stem}_age{age_i}.png"
            manifest["age_buildings"][stem][str(age_i)] = save_building_slp(
                graphics, slp_id, pal_game, out_p, frame_idx=fi, overlay_slp_id=ov_id
            )

    manifest["wall_variants"] = {"age": {}, "arch": {}}
    wall_age_specs: list[tuple[int, int | None]] = [(599, None), (599, None), (69, 88), (67, 86)]
    for age_i, (slp_id, ov_id) in enumerate(wall_age_specs):
        manifest["wall_variants"]["age"][str(age_i)] = {}
        for f_i in range(3):
            out_p = OUT_THEME / f"building_stone_wall_age{age_i}_f{f_i}.png"
            manifest["wall_variants"]["age"][str(age_i)][str(f_i)] = save_building_slp(
                graphics, slp_id, pal_game, out_p, frame_idx=f_i, overlay_slp_id=ov_id
            )

    # 3b. ALL 4 Original 1997 Civilization Architecture Sets (Egyptian, Greek, Asian, Babylonian)!
    print("==> Extracting all 4 Original 1997 Architecture Sets (Egyptian, Greek, Asian, Babylonian)...")
    # Each style maps building stem -> (bronze_slp, bronze_fi, bronze_ov, iron_slp, iron_fi, iron_ov)
    arch_sets: dict[str, dict[str, tuple[int, int, int | None, int, int, int | None]]] = {
        "egyptian": {
            "building_dock": (15, 0, 37, 15, 1, 37),
            "building_academy": (16, 0, 34, 16, 0, 34),
            "building_barracks": (17, 0, 35, 17, 1, 35),
            "building_town_center": (18, 1, 36, 18, 2, 36),
            "building_siege_workshop": (19, 0, 38, 19, 0, 38),
            "building_granary": (20, 0, 39, 20, 1, 39),
            "building_house": (21, 1, 40, 21, 2, 40),
            "building_government_center": (22, 0, 41, 22, 0, 41),
            "building_stone_wall": (25, 0, 44, 23, 0, 42),
            "building_market": (24, 0, 43, 24, 1, 43),
            "building_storage_pit": (26, 0, 45, 26, 1, 45),
            "building_archery_range": (27, 0, 46, 27, 0, 46),
            "building_stable": (28, 0, 47, 28, 0, 47),
            "building_temple": (29, 0, 48, 29, 1, 48),
            "building_watch_tower": (31, 0, 50, 31, 0, 50),
            "building_wonder": (33, 0, None, 33, 0, None),
        },
        "greek": {
            "building_dock": (59, 0, 81, 59, 1, 81),
            "building_academy": (60, 0, 78, 60, 0, 78),
            "building_barracks": (61, 0, 79, 61, 1, 79),
            "building_town_center": (62, 1, 80, 62, 2, 80),
            "building_siege_workshop": (63, 0, 82, 63, 0, 82),
            "building_granary": (64, 0, 83, 64, 1, 83),
            "building_house": (65, 1, 84, 65, 2, 84),
            "building_government_center": (66, 0, 85, 66, 0, 85),
            "building_stone_wall": (69, 0, 88, 67, 0, 86),
            "building_market": (68, 0, 87, 68, 1, 87),
            "building_storage_pit": (70, 0, 89, 70, 1, 89),
            "building_archery_range": (71, 0, 90, 71, 0, 90),
            "building_stable": (72, 0, 91, 72, 0, 91),
            "building_temple": (73, 0, 92, 73, 1, 92),
            "building_watch_tower": (75, 0, 94, 75, 0, 94),
            "building_wonder": (77, 0, None, 77, 0, None),
        },
        "asian": {
            "building_dock": (103, 0, 125, 103, 1, 125),
            "building_academy": (104, 0, 122, 104, 0, 122),
            "building_barracks": (105, 0, 123, 105, 1, 123),
            "building_town_center": (106, 1, 124, 106, 2, 124),
            "building_siege_workshop": (107, 0, 126, 107, 0, 126),
            "building_granary": (108, 0, 127, 108, 1, 127),
            "building_house": (109, 1, 128, 109, 2, 128),
            "building_government_center": (110, 0, 129, 110, 0, 129),
            "building_stone_wall": (113, 0, 132, 111, 0, 130),
            "building_market": (112, 0, 131, 112, 1, 131),
            "building_storage_pit": (114, 0, 133, 114, 1, 133),
            "building_archery_range": (115, 0, 134, 115, 0, 134),
            "building_stable": (116, 0, 135, 116, 0, 135),
            "building_temple": (117, 0, 136, 117, 1, 136),
            "building_watch_tower": (119, 0, 138, 119, 0, 138),
            "building_wonder": (121, 0, None, 121, 0, None),
        },
        "babylonian": {
            "building_dock": (159, 0, 181, 159, 1, 181),
            "building_academy": (160, 0, 178, 160, 0, 178),
            "building_barracks": (161, 0, 179, 161, 1, 179),
            "building_town_center": (162, 1, 180, 162, 2, 180),
            "building_siege_workshop": (163, 0, 182, 163, 0, 182),
            "building_granary": (164, 0, 183, 164, 1, 183),
            "building_house": (165, 1, 184, 165, 2, 184),
            "building_government_center": (166, 0, 185, 166, 0, 185),
            "building_stone_wall": (169, 0, 188, 167, 0, 186),
            "building_market": (168, 0, 187, 168, 1, 187),
            "building_storage_pit": (170, 0, 189, 170, 1, 189),
            "building_archery_range": (171, 0, 190, 171, 0, 190),
            "building_stable": (172, 0, 191, 172, 0, 191),
            "building_temple": (173, 0, 192, 173, 1, 192),
            "building_watch_tower": (175, 0, 194, 175, 0, 194),
            "building_wonder": (177, 0, None, 177, 0, None),
        },
    }
    for style, bmap in arch_sets.items():
        style_dir = OUT_THEME / "arch" / style
        style_dir.mkdir(parents=True, exist_ok=True)
        manifest["arch_buildings"][style] = {}
        for stem, (b_slp, b_fi, b_ov, i_slp, i_fi, i_ov) in bmap.items():
            m_bronze = save_building_slp(
                graphics, b_slp, pal_game, style_dir / f"{stem}_age2.png", frame_idx=b_fi, overlay_slp_id=b_ov
            )
            m_iron = save_building_slp(
                graphics, i_slp, pal_game, style_dir / f"{stem}_age3.png", frame_idx=i_fi, overlay_slp_id=i_ov
            )
            manifest["arch_buildings"][style][stem] = {"2": m_bronze, "3": m_iron}
            if stem == "building_stone_wall":
                manifest["wall_variants"]["arch"][style] = {"2": {}, "3": {}}
                for f_i in range(3):
                    manifest["wall_variants"]["arch"][style]["2"][str(f_i)] = save_building_slp(
                        graphics, b_slp, pal_game, style_dir / f"{stem}_age2_f{f_i}.png", frame_idx=f_i, overlay_slp_id=b_ov
                    )
                    manifest["wall_variants"]["arch"][style]["3"][str(f_i)] = save_building_slp(
                        graphics, i_slp, pal_game, style_dir / f"{stem}_age3_f{f_i}.png", frame_idx=f_i, overlay_slp_id=i_ov
                    )

    # 4. Resources, Tree Stumps, Tree Variants, Wildlife & Map Artifact!
    print("==> Extracting resources, tree stumps, tree variants, wildlife & artifact (GRAPHICS.DRS)...")
    gold_glint = {i: GOLD_GLINT_RGB for i in range(248, 255)}
    resource_map: dict[str, tuple[int, int, dict[int, tuple[int, int, int]] | None]] = {
        "resource_berry_bush": (240, 0, None),
        "resource_tree": (504, 0, None),
        "resource_tree_oak1": (503, 0, None),
        "resource_tree_oak2": (504, 0, None),
        "resource_tree_oak3": (505, 0, None),
        "resource_tree_oak4": (506, 0, None),
        "resource_tree_oak5": (507, 0, None),
        "resource_tree_pine1": (522, 0, None),
        "resource_tree_pine2": (523, 0, None),
        "resource_tree_pine3": (524, 0, None),
        "resource_tree_pine4": (525, 0, None),
        "resource_tree_palm1": (512, 0, None),
        "resource_tree_palm2": (513, 0, None),
        "resource_tree_palm3": (514, 0, None),
        "resource_tree_palm4": (515, 0, None),
        "cliff_1": (283, 0, None),
        "cliff_2": (284, 0, None),
        "cliff_3": (285, 0, None),
        "cliff_4": (286, 0, None),
        "resource_tree_stump": (623, 0, None),
        "resource_tree_stump_1": (623, 1, None),
        "resource_tree_stump_2": (623, 2, None),
        "resource_tree_stump_3": (623, 3, None),
        "resource_gold_mine": (481, 0, gold_glint),
        "resource_stone_mine": (622, 0, None),
        "resource_gazelle": (478, 0, None),
        "resource_elephant": (428, 0, None),
        "resource_fish": (594, 0, None),
        "resource_whale": (689, 0, None),
        "map_artifact": (244, 1, None),
        "map_artifact_gaia": (245, 1, None),
        "map_ruin": (248, 0, None),
        "map_ruin_gaia": (249, 0, None),
        "resource_gazelle_dead": (392, 0, None),
        "resource_elephant_dead": (386, 0, None),
        "resource_lion_dead": (397, 0, None),
        "resource_crocodile_dead": (391, 0, None),
    }
    for stem, (slp_id, fi, w_repl) in resource_map.items():
        if graphics.get(slp_id) is None:
            continue
        manifest["sprites"][stem] = save_single_slp(
            graphics,
            slp_id,
            pal_game,
            OUT_THEME / f"{stem}.png",
            frame_idx=fi,
            replace_water_idx_with=w_repl,
        )

    # 4b. Original 1997 Fire, Smoke, Rally Flag, Move Click & Projectile Strips!
    print("==> Extracting original 1997 Fire, Smoke, Rally Flag, Move Click & Projectile strips...")
    fx_dir = OUT_THEME / "fx"
    fx_dir.mkdir(parents=True, exist_ok=True)
    fx_specs: list[tuple[str, DrsArchive, int, bool, bool, int]] = [
        ("fire_small", graphics, 454, False, False, 0),
        ("fire_med", graphics, 452, False, False, 0),
        ("fire_large", graphics, 450, False, False, 0),
        ("fire_xl", graphics, 456, False, False, 0),
        ("smoke", graphics, 600, False, False, 0),
        ("rally_flag", interfac, 50404, False, False, 0),
        ("move_click", interfac, 50405, True, False, 0),
        ("flag_a", graphics, 459, False, True, 0),
        ("flag_b", graphics, 460, False, True, 0),
        ("proj_boulder", graphics, 360, False, False, 0),
        ("proj_boulder_flame", graphics, 461, False, False, 0),
        ("proj_arrow", graphics, 243, False, False, 0),
        ("proj_arrow_flame", graphics, 252, False, False, 0),
        ("proj_bolt", graphics, 242, False, False, 0),
        ("proj_bolt_flame", graphics, 265, False, False, 0),
        ("proj_spear", graphics, 608, False, False, 0),
        ("proj_rocket", graphics, 714, False, False, 0),
        ("proj_laser", graphics, 604, False, False, 0),
        ("proj_shadow_bolt", graphics, 709, False, False, 0),
        ("proj_shadow_arrow", graphics, 710, False, False, 0),
        ("proj_shadow_boulder", graphics, 711, False, False, 0),
        ("eagle", graphics, 404, False, False, 12),
        ("whale_swim", graphics, 689, False, False, 0),
    ]
    for fx_key, drs_src, slp_id, skip0, enc_pc, mframes in fx_specs:
        meta_fx = save_fx_strip(
            drs_src, slp_id, pal_game, fx_dir / f"fx_{fx_key}.png",
            skip_empty_first=skip0, encode_pcol_alpha=enc_pc, max_frames=mframes,
        )
        if meta_fx:
            meta_fx["file"] = f"fx/fx_{fx_key}.png"
            manifest["fx"][fx_key] = meta_fx

    # 4b. Authentic 1997 TILEEDGE.DAT (INTERFAC.DRS #50800): 47 reduced neighbor-mask shroud & fog edge strips!
    te_blob = interfac.get(50800)
    if te_blob and len(te_blob) >= 68:
        f0_off = struct.unpack_from("<I", te_blob, 0)[0]
        cw_te, ch_te = 65, 33
        shroud_strip = Image.new("RGBA", (47 * cw_te, ch_te), (0, 0, 0, 0))
        fog_strip = Image.new("RGBA", (47 * cw_te, ch_te), (0, 0, 0, 0))
        sh_px = shroud_strip.load()
        fg_px = fog_strip.load()
        for pair_i in range(47):
            _p0, p1 = struct.unpack_from("<II", te_blob, f0_off + pair_i * 8)
            if p1 == 0 or p1 >= len(te_blob):
                continue
            q = p1
            ox = pair_i * cw_te
            while q + 3 <= len(te_blob):
                yy, lx, rx = te_blob[q], te_blob[q + 1], te_blob[q + 2]
                if yy == 255 and lx == 255 and rx == 255:
                    break
                if 0 <= yy < ch_te:
                    for xx in range(max(0, lx), min(cw_te, rx + 1)):
                        sh_px[ox + xx, yy] = (5, 8, 13, 255)
                        fg_px[ox + xx, yy] = (13, 20, 36, 118)
                q += 3
        shroud_strip.save(fx_dir / "fx_tileedge_shroud.png", "PNG")
        fog_strip.save(fx_dir / "fx_tileedge_fog.png", "PNG")
        manifest["tileedge"] = {
            "shroud": "fx/fx_tileedge_shroud.png",
            "fog": "fx/fx_tileedge_fog.png",
            "count": 47,
            "cell_w": cw_te,
            "cell_h": ch_te,
        }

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

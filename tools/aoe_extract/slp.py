"""Decode SLP frames and palettes and write tinted images and atlases."""

from __future__ import annotations

import struct
from pathlib import Path
from typing import Any

from PIL import Image

from .drs import DrsArchive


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

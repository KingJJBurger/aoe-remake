#!/usr/bin/env python3
"""Post-processor for Nano Banana Enhanced HQ assets.

Supports three modes:
  sprite   - Auto-detects pure magenta (#FF00FF), bright green, or pure white backdrop,
             performs border flood-fill + interior hole keying + fringe despill + autocrop + resize.
  tile     - Converts a seamless square terrain texture into a supersampled 128x64 isometric diamond tile.
  backdrop - Center-crops & resizes an epic 16:9 UI backdrop to 1280x720 PNG.
"""

from collections import deque
from pathlib import Path
import argparse
import numpy as np
from PIL import Image


def _sample_corner_bg(arr: np.ndarray) -> str:
    h, w, _ = arr.shape
    corners = np.array([
        arr[2, 2, :3],
        arr[2, w - 3, :3],
        arr[h - 3, 2, :3],
        arr[h - 3, w - 3, :3],
    ], dtype=np.float32)
    med = np.median(corners, axis=0)
    r, g, b = med[0], med[1], med[2]
    # Pure magenta / pink chroma key
    if (r + b) * 0.5 - g > 55 and r > 130 and b > 130:
        return "magenta"
    # Chroma green key
    if g - (r + b) * 0.5 > 55 and g > 130:
        return "green"
    # Near-white studio backdrop
    if r > 220 and g > 220 and b > 220:
        return "white"
    # Otherwise color-distance from corner median
    return "corner"


def remove_background(img: Image.Image) -> Image.Image:
    rgba = img.convert("RGBA")
    arr = np.array(rgba, dtype=np.int16)
    h, w, _ = arr.shape

    # Already transparent corners -> keep alpha
    if arr[0, 0, 3] < 20 and arr[0, w - 1, 3] < 20 and arr[h - 1, 0, 3] < 20:
        return rgba

    mode = _sample_corner_bg(arr)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    if mode == "magenta":
        score = (r + b) // 2 - g
        is_bg = (score > 60) & (r > 115) & (b > 115)
    elif mode == "green":
        score = g - (r + b) // 2
        is_bg = (score > 55) & (g > 115)
    elif mode == "white":
        is_bg = (r > 232) & (g > 232) & (b > 232) & (np.abs(r - g) < 18) & (np.abs(r - b) < 18)
    else:
        corners = np.array([arr[2, 2, :3], arr[2, w - 3, :3], arr[h - 3, 2, :3], arr[h - 3, w - 3, :3]])
        med = np.median(corners, axis=0)
        dist = np.abs(r - med[0]) + np.abs(g - med[1]) + np.abs(b - med[2])
        is_bg = dist < 52

    visited = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if is_bg[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if is_bg[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and is_bg[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))

    bg_mask = visited.copy()
    if mode == "magenta":
        score = (r + b) // 2 - g
        interior = (r > 155) & (b > 145) & (g < 110) & (score > 70) & (np.abs(r - b) < 75)
        bg_mask |= interior
    elif mode == "green":
        score = g - (r + b) // 2
        interior = (g > 155) & (r < 110) & (b < 110) & (score > 75)
        bg_mask |= interior

    out = arr.astype(np.uint8)
    out[bg_mask, 3] = 0

    # 2px border fringe cleanup & color despill
    fringe = np.zeros((h, w), dtype=bool)
    for dy, dx in (
        (-1, 0), (1, 0), (0, -1), (0, 1),
        (-1, -1), (1, 1), (-1, 1), (1, -1),
        (-2, 0), (2, 0), (0, -2), (0, 2),
    ):
        shifted = np.roll(np.roll(bg_mask, dy, axis=0), dx, axis=1)
        fringe |= shifted & (~bg_mask)

    if mode == "magenta":
        score = (r + b) // 2 - g
        pinkish = fringe & (score > 20) & (b > g + 14)
        out[pinkish, 0] = np.minimum(out[pinkish, 0], out[pinkish, 1] + 20)
        out[pinkish, 2] = np.minimum(out[pinkish, 2], out[pinkish, 1] + 16)
        strong = fringe & (score > 46) & (b > 105)
        out[strong, 3] = 0
    elif mode == "white":
        bright_edge = fringe & (r > 215) & (g > 215) & (b > 215)
        out[bright_edge, 3] = (out[bright_edge, 3].astype(np.int16) * 40 // 100).astype(np.uint8)

    return Image.fromarray(out, "RGBA")


def crop_and_resize(img: Image.Image, target_w: int | None, target_h: int | None, pad: int = 4) -> Image.Image:
    bbox = img.getbbox()
    if bbox:
        img = img.crop(bbox)
    w, h = img.size
    if target_h is not None and target_w is None:
        scale = target_h / max(h, 1)
    elif target_w is not None and target_h is None:
        scale = target_w / max(w, 1)
    elif target_w is not None and target_h is not None:
        scale = min(target_w / max(w, 1), target_h / max(h, 1))
    else:
        scale = 1.0
    nw = max(1, int(round(w * scale)))
    nh = max(1, int(round(h * scale)))
    resized = img.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (nw + pad * 2, nh + pad * 2), (0, 0, 0, 0))
    canvas.paste(resized, (pad, pad), resized)
    return canvas


def make_iso_diamond_tile(swatch: Image.Image, tile_w: int = 128, tile_h: int = 64) -> Image.Image:
    src = swatch.convert("RGBA").resize((tile_w, tile_w), Image.Resampling.LANCZOS)
    arr = np.array(src, dtype=np.uint8)
    out = np.zeros((tile_h, tile_w, 4), dtype=np.uint8)
    half_w = tile_w / 2.0
    half_h = tile_h / 2.0
    for y in range(tile_h):
        for x in range(tile_w):
            dx = abs((x + 0.5) - half_w) / half_w
            dy = abs((y + 0.5) - half_h) / half_h
            if dx + dy <= 1.015:
                sy = int((y / tile_h) * tile_w) % tile_w
                out[y, x] = arr[sy, x]
                out[y, x, 3] = 255
    return Image.fromarray(out, "RGBA")


def make_backdrop(img: Image.Image, width: int = 1280, height: int = 720) -> Image.Image:
    rgb = img.convert("RGB")
    src_w, src_h = rgb.size
    target_ratio = width / height
    src_ratio = src_w / max(src_h, 1)
    if src_ratio > target_ratio:
        new_w = int(round(src_h * target_ratio))
        left = (src_w - new_w) // 2
        rgb = rgb.crop((left, 0, left + new_w, src_h))
    else:
        new_h = int(round(src_w / target_ratio))
        top = (src_h - new_h) // 2
        rgb = rgb.crop((0, top, src_w, top + new_h))
    return rgb.resize((width, height), Image.Resampling.LANCZOS)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["sprite", "tile", "backdrop"])
    ap.add_argument("input_path", type=Path)
    ap.add_argument("output_path", type=Path)
    ap.add_argument("--w", type=int, default=None)
    ap.add_argument("--h", type=int, default=None)
    args = ap.parse_args()

    im = Image.open(args.input_path)
    args.output_path.parent.mkdir(parents=True, exist_ok=True)
    if args.mode == "tile":
        res = make_iso_diamond_tile(im, args.w or 128, args.h or 64)
    elif args.mode == "backdrop":
        res = make_backdrop(im, args.w or 1280, args.h or 720)
    else:
        clean = remove_background(im)
        res = crop_and_resize(clean, args.w, args.h)
    res.save(args.output_path)
    print(f"OK {args.mode} -> {args.output_path.name} ({res.size})")


if __name__ == "__main__":
    main()

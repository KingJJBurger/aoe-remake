#!/usr/bin/env python3
"""Processes AI-generated raw sprites & textures into game-ready transparent HQ PNG assets."""

from collections import deque
from pathlib import Path
import glob
import math
import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

ARTIFACT_DIR = Path("/home/jj/.gemini/antigravity/brain/4ebcf865-284b-4be6-a785-f88ea85138d1")
RAW_DIR = Path("/home/jj/Dokumente/AoE/godot-client/assets/themes/hq/raw")
OUT_DIR = Path("/home/jj/Dokumente/AoE/godot-client/assets/themes/hq")
OUT_DIR.mkdir(parents=True, exist_ok=True)


def find_raw(prefix: str) -> Path | None:
    for d in (RAW_DIR, ARTIFACT_DIR):
        matches = sorted(d.glob(f"{prefix}*.png")) + sorted(d.glob(f"{prefix}*.jpg"))
        if matches:
            return matches[-1]
    return None


def chroma_key_magenta(img: Image.Image) -> Image.Image:
    """Removes pure magenta (#FF00FF) both outside and in enclosed interior holes, plus fringe despill."""
    rgba = img.convert("RGBA")
    arr = np.array(rgba, dtype=np.int16)
    h, w, _ = arr.shape
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    # 1. Border flood-fill with generous magenta tolerance
    magenta_score = (r + b) // 2 - g
    is_bg_cand = (magenta_score > 65) & (r > 120) & (b > 120)

    visited = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if is_bg_cand[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if is_bg_cand[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and is_bg_cand[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))

    # 2. Also remove enclosed interior pure-magenta holes (tree branches, horse legs, fence gaps)
    # Strict threshold ensures red berries (low B) and warm tones are completely untouched!
    interior_magenta = (r > 155) & (b > 145) & (g < 110) & (magenta_score > 72) & (np.abs(r - b) < 75)
    bg_mask = visited | interior_magenta

    out = arr.astype(np.uint8)
    out[bg_mask, 3] = 0

    # 3. 2-pixel despill on all borders adjacent to transparent pixels
    fringe = np.zeros((h, w), dtype=bool)
    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1), (-2, 0), (2, 0), (0, -2), (0, 2)):
        shifted = np.roll(np.roll(bg_mask, dy, axis=0), dx, axis=1)
        fringe |= shifted & (~bg_mask)

    pinkish = fringe & (magenta_score > 22) & (b > g + 15)
    out[pinkish, 0] = np.minimum(out[pinkish, 0], out[pinkish, 1] + 22)
    out[pinkish, 2] = np.minimum(out[pinkish, 2], out[pinkish, 1] + 18)
    strong_pink = fringe & (magenta_score > 48) & (b > 110)
    out[strong_pink, 3] = 0

    return Image.fromarray(out, "RGBA")


def key_white_or_keep_alpha(img: Image.Image) -> Image.Image:
    """Removes white background from border if image has opaque corners (e.g. Higgsfield PNG)."""
    rgba = img.convert("RGBA")
    arr = np.array(rgba, dtype=np.int16)
    h, w, _ = arr.shape
    # If corners are already transparent, keep alpha as-is
    if arr[0, 0, 3] < 20 and arr[0, w - 1, 3] < 20:
        return rgba

    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    is_white = (r > 238) & (g > 238) & (b > 238) & (np.abs(r - g) < 16) & (np.abs(r - b) < 16)
    visited = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if is_white[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if is_white[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and is_white[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))

    out = arr.astype(np.uint8)
    out[visited, 3] = 0
    return Image.fromarray(out, "RGBA")


def crop_and_resize(img: Image.Image, target_w: int | None = None, target_h: int | None = None, pad: int = 4) -> Image.Image:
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
    """Crops a supersampled 128x64 isometric diamond from a seamless terrain texture."""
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
                # Subtle organic isometric projection stretch from swatch
                sy = int((y / tile_h) * tile_w) % tile_w
                out[y, x] = arr[sy, x]
                out[y, x, 3] = 255
    return Image.fromarray(out, "RGBA")


def grade_color(img: Image.Image, r_mul: float, g_mul: float, b_mul: float, sat: float = 1.0, bright: float = 1.0) -> Image.Image:
    rgba = img.convert("RGBA")
    alpha = rgba.getchannel("A")
    rgb = rgba.convert("RGB")
    rgb = ImageEnhance.Color(rgb).enhance(sat)
    rgb = ImageEnhance.Brightness(rgb).enhance(bright)
    arr = np.array(rgb, dtype=np.float32)
    arr[:, :, 0] = np.clip(arr[:, :, 0] * r_mul, 0, 255)
    arr[:, :, 1] = np.clip(arr[:, :, 1] * g_mul, 0, 255)
    arr[:, :, 2] = np.clip(arr[:, :, 2] * b_mul, 0, 255)
    out = Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")
    out.putalpha(alpha)
    return out


def main() -> None:
    # 1. Process AI-generated Units (target height 96px for crisp HQ scaling)
    unit_specs = [
        ("unit_villager", 96),
        ("unit_clubman", 96),
        ("unit_axeman", 98),
        ("unit_scout", 118),
        ("unit_swordsman", 104),
    ]
    processed: dict[str, Image.Image] = {}
    for name, th in unit_specs:
        p = find_raw(name)
        assert p is not None, f"Missing raw sprite: {name}"
        clean = chroma_key_magenta(Image.open(p))
        final = crop_and_resize(clean, target_h=th)
        final.save(OUT_DIR / f"{name}.png")
        processed[name] = final
        print(f"Saved {name}.png {final.size}")

    # 2. Derive unit_bowman (archer with green cloak, quiver, recurve wooden bow) from unit_villager
    bowman = grade_color(processed["unit_villager"], 0.88, 1.04, 0.82, sat=1.15, bright=0.98)
    bw, bh = bowman.size
    canvas = Image.new("RGBA", (bw + 24, bh + 8), (0, 0, 0, 0))
    canvas.paste(bowman, (8, 4), bowman)
    draw = ImageDraw.Draw(canvas)
    # Quiver behind shoulder
    draw.line([(bw // 2 - 14, 24), (bw // 2 - 4, 46)], fill=(120, 72, 34, 255), width=6)
    draw.line([(bw // 2 - 16, 20), (bw // 2 - 10, 28)], fill=(235, 220, 185, 255), width=3)
    # Recurve bow arc held forward on the right side
    bx = bw - 6
    draw.arc([bx - 16, 18, bx + 14, 72], start=275, end=85, fill=(118, 68, 28, 255), width=4)
    draw.line([(bx - 1, 20), (bx - 1, 70)], fill=(230, 224, 200, 255), width=1)
    # Drawn arrow
    draw.line([(bx - 12, 44), (bx + 16, 44)], fill=(140, 92, 42, 255), width=2)
    draw.polygon([(bx + 16, 44), (bx + 10, 40), (bx + 10, 48)], fill=(215, 222, 232, 255))
    bowman_final = crop_and_resize(canvas, target_h=98)
    bowman_final.save(OUT_DIR / "unit_bowman.png")
    print(f"Saved unit_bowman.png {bowman_final.size}")

    # 3. Derive unit_cavalry (heavy armored cavalry) from mounted unit_scout with bronze armor & crimson barding
    cav = grade_color(processed["unit_scout"], 1.12, 0.96, 0.78, sat=1.25, bright=1.02)
    cw, ch = cav.size
    cav_canvas = cav.copy()
    cdraw = ImageDraw.Draw(cav_canvas)
    # Crimson crested plume & bronze shield on rider
    cdraw.arc([cw // 2 - 14, 6, cw // 2 + 12, 26], start=180, end=360, fill=(195, 32, 32, 255), width=5)
    cdraw.ellipse([cw // 2 - 4, ch // 3 + 4, cw // 2 + 18, ch // 3 + 28], fill=(198, 152, 54, 255), outline=(92, 62, 22, 255), width=2)
    cdraw.ellipse([cw // 2 + 3, ch // 3 + 11, cw // 2 + 11, ch // 3 + 19], fill=(165, 34, 34, 255))
    cav_final = crop_and_resize(cav_canvas, target_h=124)
    cav_final.save(OUT_DIR / "unit_cavalry.png")
    print(f"Saved unit_cavalry.png {cav_final.size}")

    # 4. Process AI-generated Buildings
    tc_path = find_raw("building_town_center")
    if tc_path is not None:
        tc_clean = key_white_or_keep_alpha(Image.open(tc_path))
        tc_final = crop_and_resize(tc_clean, target_w=240)
        tc_final.save(OUT_DIR / "building_town_center.png")
    else:
        tc_final = Image.open(OUT_DIR / "building_town_center.png").convert("RGBA")
    processed["building_town_center"] = tc_final
    print(f"Saved building_town_center.png {tc_final.size}")

    bldg_specs = [
        ("building_house", 148),
        ("building_granary", 188),
        ("building_archery_range", 215),
        ("building_stable", 215),
    ]
    for name, tw in bldg_specs:
        p = find_raw(name)
        assert p is not None, f"Missing raw building: {name}"
        clean = chroma_key_magenta(Image.open(p))
        final = crop_and_resize(clean, target_w=tw)
        final.save(OUT_DIR / f"{name}.png")
        processed[name] = final
        print(f"Saved {name}.png {final.size}")

    # 5. Derive building_barracks (fortified darker stone/bronze barracks flipped horizontally for distinct silhouette)
    barracks = grade_color(processed["building_archery_range"].transpose(Image.Transpose.FLIP_LEFT_RIGHT), 0.90, 0.85, 0.86, sat=1.18, bright=0.92)
    barracks.save(OUT_DIR / "building_barracks.png")
    print(f"Saved building_barracks.png {barracks.size}")

    # 6. Derive building_storage_pit (warm sandstone depot flipped horizontally for distinct silhouette)
    storage = grade_color(processed["building_granary"].transpose(Image.Transpose.FLIP_LEFT_RIGHT), 1.08, 0.96, 0.82, sat=1.18, bright=0.96)
    storage.save(OUT_DIR / "building_storage_pit.png")
    print(f"Saved building_storage_pit.png {storage.size}")

    # 7. Derive building_watch_tower (clean tall standalone stone watchtower sculpted with proper isometric diamond base)
    tw_w, tw_h = 104, 176
    tower = Image.new("RGBA", (tw_w, tw_h), (0, 0, 0, 0))
    tdraw = ImageDraw.Draw(tower)
    # Take painted limestone & terracotta roof directly from the Higgsfield Town Center bell tower!
    tc_w, tc_h = tc_final.size
    bell_top = tc_final.crop((int(tc_w * 0.32), int(tc_h * 0.01), int(tc_w * 0.72), int(tc_h * 0.42)))
    # Draw isometric stone shaft matching exact warm limestone palette of the bell tower
    cx = tw_w // 2
    # Left shaded stone face
    tdraw.polygon([(cx - 28, 74), (cx, 88), (cx, 168), (cx - 28, 152)], fill=(176, 152, 118, 255), outline=(68, 52, 36, 255))
    # Right sunlit stone face
    tdraw.polygon([(cx, 88), (cx + 28, 74), (cx + 28, 152), (cx, 168)], fill=(214, 192, 154, 255), outline=(68, 52, 36, 255))
    # Stone masonry courses & arrow slits
    for row_y in range(96, 158, 14):
        tdraw.line([(cx - 27, row_y - 12), (cx, row_y)], fill=(122, 102, 76, 190), width=1)
        tdraw.line([(cx, row_y), (cx + 27, row_y - 12)], fill=(148, 126, 94, 190), width=1)
    # Dark arrow slits
    tdraw.rectangle([cx - 17, 106, cx - 13, 124], fill=(42, 32, 24, 255))
    tdraw.rectangle([cx + 13, 106, cx + 17, 124], fill=(42, 32, 24, 255))
    # Wooden arched door on right face
    tdraw.rectangle([cx + 8, 138, cx + 20, 158], fill=(92, 58, 32, 255), outline=(48, 30, 16, 255))
    # Paste painted terracotta bell-tower top cleanly on top of stone shaft
    bt_resized = bell_top.resize((92, 92), Image.Resampling.LANCZOS)
    tower.paste(bt_resized, ((tw_w - bt_resized.width) // 2, 0), bt_resized)
    tower_final = crop_and_resize(tower, target_h=172)
    tower_final.save(OUT_DIR / "building_watch_tower.png")
    print(f"Saved building_watch_tower.png {tower_final.size}")

    # 8. Process AI-generated Resources
    res_specs = [
        ("resource_tree", 136),
        ("resource_berry_bush", 86),
        ("resource_gold_mine", 104),
    ]
    for name, tw in res_specs:
        p = find_raw(name)
        assert p is not None, f"Missing raw resource: {name}"
        clean = chroma_key_magenta(Image.open(p))
        final = crop_and_resize(clean, target_w=tw)
        final.save(OUT_DIR / f"{name}.png")
        processed[name] = final
        print(f"Saved {name}.png {final.size}")

    # 9. Derive resource_stone_mine (pale quarried limestone from resource_gold_mine)
    stone = grade_color(processed["resource_gold_mine"], 0.88, 0.93, 1.06, sat=0.14, bright=1.08)
    stone.save(OUT_DIR / "resource_stone_mine.png")
    print(f"Saved resource_stone_mine.png {stone.size}")

    # 10. Process Seamless Terrain Swatches -> Supersampled 128x64 Isometric Diamonds!
    grass_src = Image.open(find_raw("tile_grass")).convert("RGBA")
    dirt_src = Image.open(find_raw("tile_dirt")).convert("RGBA")

    make_iso_diamond_tile(grass_src).save(OUT_DIR / "tile_grass.png")
    make_iso_diamond_tile(dirt_src).save(OUT_DIR / "tile_dirt.png")

    # Warm golden Mediterranean sand derived from dirt swatch
    sand_src = grade_color(dirt_src, 1.28, 1.18, 0.88, sat=0.88, bright=1.22)
    make_iso_diamond_tile(sand_src).save(OUT_DIR / "tile_sand.png")

    # Dappled deep woodland forest floor derived from grass swatch
    forest_src = grade_color(grass_src, 0.72, 0.80, 0.68, sat=1.08, bright=0.78)
    make_iso_diamond_tile(forest_src).save(OUT_DIR / "tile_forest_floor.png")

    # Sparkling azure Mediterranean sea water with subtle sunlit ripples
    w_arr = np.array(dirt_src.resize((256, 256), Image.Resampling.LANCZOS).convert("RGB"), dtype=np.float32)
    lum = (0.3 * w_arr[:, :, 0] + 0.59 * w_arr[:, :, 1] + 0.11 * w_arr[:, :, 2]) / 255.0
    yy, xx = np.mgrid[0:256, 0:256]
    wave = 0.5 + 0.5 * np.sin(xx * 0.16 + np.sin(yy * 0.08) * 2.0) * np.cos(yy * 0.14)
    water_rgb = np.zeros((256, 256, 3), dtype=np.uint8)
    water_rgb[:, :, 0] = np.clip(22 + lum * 36 + wave * 28, 0, 255)
    water_rgb[:, :, 1] = np.clip(86 + lum * 62 + wave * 42, 0, 255)
    water_rgb[:, :, 2] = np.clip(148 + lum * 68 + wave * 44, 0, 255)
    water_src = Image.fromarray(water_rgb, "RGB").filter(ImageFilter.GaussianBlur(radius=0.6))
    make_iso_diamond_tile(water_src).save(OUT_DIR / "tile_water.png")

    # 11. Build a visual contact sheet of ALL 24 final assets for multimodal inspection!
    files = sorted(p for p in OUT_DIR.glob("*.png") if p.name != "_contact_sheet.png")
    cols = 6
    rows = math.ceil(len(files) / cols)
    cell_w, cell_h = 220, 220
    sheet = Image.new("RGB", (cols * cell_w, rows * cell_h), (42, 56, 44))
    sdraw = ImageDraw.Draw(sheet)
    for idx, f in enumerate(files):
        r_idx, c_idx = divmod(idx, cols)
        x0, y0 = c_idx * cell_w, r_idx * cell_h
        sdraw.rectangle([x0 + 2, y0 + 2, x0 + cell_w - 3, y0 + cell_h - 3], outline=(95, 115, 98))
        im = Image.open(f).convert("RGBA")
        im.thumbnail((cell_w - 20, cell_h - 36), Image.Resampling.LANCZOS)
        sheet.paste(im, (x0 + (cell_w - im.width) // 2, y0 + (cell_h - 24 - im.height) // 2), im)
        sdraw.text((x0 + 8, y0 + cell_h - 20), f.stem, fill=(240, 240, 220))
    sheet.save("/tmp/hq_assets_contact_sheet.png")
    print(f"All {len(files)} HQ assets processed! Contact sheet saved to /tmp/hq_assets_contact_sheet.png")


if __name__ == "__main__":
    main()

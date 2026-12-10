#!/usr/bin/env python3
"""Generates cohesive HQ painted sprites for all AoE 1 expansion units, buildings, farms, wildlife & objectives."""

from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

OUT_DIR = Path("/home/jj/Dokumente/AoE/godot-client/assets/themes/hq")


def load(name: str) -> Image.Image:
    return Image.open(OUT_DIR / f"{name}.png").convert("RGBA")


def grade(img: Image.Image, rm: float, gm: float, bm: float, sat: float = 1.0, bright: float = 1.0) -> Image.Image:
    rgba = img.convert("RGBA")
    alpha = rgba.getchannel("A")
    rgb = ImageEnhance.Brightness(ImageEnhance.Color(rgba.convert("RGB")).enhance(sat)).enhance(bright)
    arr = np.array(rgb, dtype=np.float32)
    arr[:, :, 0] = np.clip(arr[:, :, 0] * rm, 0, 255)
    arr[:, :, 1] = np.clip(arr[:, :, 1] * gm, 0, 255)
    arr[:, :, 2] = np.clip(arr[:, :, 2] * bm, 0, 255)
    out = Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")
    out.putalpha(alpha)
    return out


def iso_diamond(draw: ImageDraw.ImageDraw, cx: float, cy: float, rx: float, ry: float, fill, outline=None, width: int = 1):
    pts = [(cx, cy - ry), (cx + rx, cy), (cx, cy + ry), (cx - rx, cy)]
    draw.polygon(pts, fill=fill, outline=outline)
    if outline and width > 1:
        draw.line(pts + [pts[0]], fill=outline, width=width)


def build_farm() -> Image.Image:
    """Rich 2x2 isometric golden wheat Farm plot (160x90)."""
    w, h = 160, 92
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx, cy = w / 2.0, h / 2.0 + 4.0
    # Rich plowed soil diamond
    iso_diamond(d, cx, cy, 72, 36, fill=(116, 82, 46, 255), outline=(72, 48, 26, 255), width=2)
    # Furrows & swaying sunlit golden wheat rows
    for i in range(-5, 6):
        t = i / 6.0
        # Diagonal strip along isometric axis
        x0 = cx - 58 + (i + 5) * 5.6
        y0 = cy + (i + 5) * 2.8 - 14
        x1 = x0 + 56
        y1 = y0 - 28
        d.line([(x0, y0), (x1, y1)], fill=(86, 58, 30, 255), width=3)
        # Golden wheat stalks rising along furrow
        for s in range(0, 14):
            f = s / 13.0
            wx = x0 + (x1 - x0) * f
            wy = y0 + (y1 - y0) * f
            col = (228, 186, 62, 255) if (s + i) % 2 == 0 else (206, 162, 46, 255)
            d.line([(wx, wy), (wx + 1, wy - 7)], fill=col, width=2)
            d.ellipse([wx - 1, wy - 9, wx + 3, wy - 5], fill=(244, 208, 86, 255))
    # Corner wooden fence posts
    for px, py in [(cx, cy - 36), (cx + 70, cy), (cx, cy + 36), (cx - 70, cy)]:
        d.rectangle([px - 2, py - 9, px + 2, py + 1], fill=(104, 68, 34, 255), outline=(48, 30, 16, 255))
    return img


def build_stone_wall() -> Image.Image:
    """Thick fortified isometric ancient stone wall segment (74x74)."""
    w, h = 76, 76
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = w // 2
    # Left shaded masonry face
    d.polygon([(cx - 30, 26), (cx, 41), (cx, 70), (cx - 30, 55)], fill=(154, 144, 128, 255), outline=(58, 50, 42, 255))
    # Right sunlit masonry face
    d.polygon([(cx, 41), (cx + 30, 26), (cx + 30, 55), (cx, 70)], fill=(198, 188, 168, 255), outline=(58, 50, 42, 255))
    # Top walkway
    iso_diamond(d, cx, 26, 30, 15, fill=(216, 208, 190, 255), outline=(72, 64, 54, 255))
    # Battlements (crenellations)
    for bx, by in [(cx - 16, 18), (cx, 10), (cx + 16, 18), (cx - 10, 28), (cx + 10, 28)]:
        d.rectangle([bx - 5, by - 7, bx + 5, by + 2], fill=(208, 198, 178, 255), outline=(66, 58, 48, 255))
    # Stone mortar lines
    for yoff in (10, 20):
        d.line([(cx - 29, 26 + yoff), (cx, 41 + yoff)], fill=(104, 96, 84, 190), width=1)
        d.line([(cx, 41 + yoff), (cx + 29, 26 + yoff)], fill=(134, 124, 110, 190), width=1)
    return img


def build_wonder() -> Image.Image:
    """Monumental golden-limestone Ancient Step Pyramid / Ziggurat Wonder (260x220)."""
    w, h = 264, 224
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = w / 2.0
    tiers = [
        (118, 59, 154, 26, (184, 154, 104, 255), (222, 192, 134, 255), (236, 210, 154, 255)),
        (88, 44, 124, 26, (176, 146, 96, 255), (218, 186, 126, 255), (232, 204, 144, 255)),
        (58, 29, 94, 26, (168, 138, 88, 255), (214, 180, 116, 255), (228, 198, 136, 255)),
        (32, 16, 66, 24, (194, 156, 72, 255), (238, 198, 92, 255), (252, 222, 118, 255)),
    ]
    for rx, ry, base_y, th, left_c, right_c, top_c in tiers:
        top_y = base_y - th
        # Left shaded wall
        d.polygon([(cx - rx, top_y), (cx, top_y + ry), (cx, base_y + ry), (cx - rx, base_y)], fill=left_c, outline=(78, 58, 32, 255))
        # Right sunlit wall
        d.polygon([(cx, top_y + ry), (cx + rx, top_y), (cx + rx, base_y), (cx, base_y + ry)], fill=right_c, outline=(78, 58, 32, 255))
        # Top platform
        iso_diamond(d, cx, top_y, rx, ry, fill=top_c, outline=(96, 72, 38, 255))
    # Grand central golden staircase
    d.polygon([(cx - 10, 82), (cx + 10, 82), (cx + 22, 212), (cx - 22, 212)], fill=(208, 178, 124, 255), outline=(88, 66, 36, 255))
    for sy in range(90, 208, 9):
        hw = 10 + (sy - 82) * 0.09
        d.line([(cx - hw, sy), (cx + hw, sy)], fill=(142, 114, 72, 255), width=2)
    # Golden summit shrine & eternal flame
    d.ellipse([cx - 14, 18, cx + 14, 46], fill=(255, 196, 48, 120))
    d.polygon([(cx, 12), (cx + 9, 34), (cx, 40), (cx - 9, 34)], fill=(255, 228, 88, 255), outline=(215, 120, 22, 255))
    return img


def build_catapult() -> Image.Image:
    """Isometric wooden Roman Onager Catapult (112x98)."""
    w, h = 114, 98
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Heavy wooden chassis frame
    d.polygon([(22, 62), (76, 44), (94, 58), (42, 78)], fill=(124, 78, 38, 255), outline=(48, 28, 12, 255))
    d.polygon([(22, 62), (42, 78), (42, 86), (22, 70)], fill=(96, 58, 28, 255), outline=(48, 28, 12, 255))
    d.polygon([(42, 78), (94, 58), (94, 66), (42, 86)], fill=(112, 68, 32, 255), outline=(48, 28, 12, 255))
    # Upright timber crossbeam
    d.rectangle([50, 26, 62, 62], fill=(134, 86, 42, 255), outline=(48, 28, 12, 255))
    d.rectangle([42, 26, 72, 34], fill=(154, 102, 52, 255), outline=(48, 28, 12, 255))
    # Throwing arm & stone boulder cup
    d.line([(56, 56), (26, 18)], fill=(166, 114, 58, 255), width=7)
    d.ellipse([14, 8, 36, 28], fill=(152, 152, 156, 255), outline=(64, 64, 68, 255), width=2)
    d.ellipse([18, 11, 26, 18], fill=(198, 198, 204, 255))
    # 4 spoked bronze-rimmed wooden wheels
    for wx, wy in [(34, 76), (78, 60), (52, 84), (92, 68)]:
        d.ellipse([wx - 11, wy - 11, wx + 11, wy + 11], fill=(108, 66, 30, 255), outline=(44, 26, 12, 255), width=2)
        d.ellipse([wx - 4, wy - 4, wx + 4, wy + 4], fill=(186, 154, 78, 255))
    return img


def build_ballista() -> Image.Image:
    """Isometric heavy wooden Ballista bolt-thrower (108x92)."""
    w, h = 110, 94
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Tripod/wheeled carriage
    d.polygon([(34, 58), (74, 46), (86, 58), (46, 72)], fill=(122, 78, 38, 255), outline=(46, 28, 14, 255))
    for wx, wy in [(44, 72), (82, 60), (62, 78)]:
        d.ellipse([wx - 10, wy - 10, wx + 10, wy + 10], fill=(102, 62, 28, 255), outline=(42, 24, 12, 255), width=2)
        d.ellipse([wx - 3, wy - 3, wx + 3, wy + 3], fill=(196, 162, 74, 255))
    # Bow arms & torsion coils
    d.line([(26, 26), (56, 44), (82, 22)], fill=(148, 98, 46, 255), width=6)
    d.line([(26, 26), (82, 22)], fill=(232, 226, 206, 255), width=2)
    # Main rail & steel-tipped heavy bolt pointing right-up
    d.line([(36, 54), (94, 30)], fill=(138, 90, 44, 255), width=8)
    d.line([(46, 48), (102, 24)], fill=(192, 198, 210, 255), width=3)
    d.polygon([(104, 23), (93, 21), (97, 31)], fill=(224, 232, 242, 255), outline=(72, 78, 86, 255))
    return img


def build_gazelle() -> Image.Image:
    """Graceful pair of huntable Mediterranean Gazelles (88x66)."""
    w, h = 90, 68
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for ox, oy, sc in [(10, 12, 1.0), (38, 22, 0.86)]:
        # Legs
        for lx in (8, 14, 26, 32):
            d.line([(ox + lx * sc, oy + 22 * sc), (ox + lx * sc, oy + 40 * sc)], fill=(144, 102, 58, 255), width=2)
        # Body
        d.ellipse([ox + 4 * sc, oy + 12 * sc, ox + 36 * sc, oy + 28 * sc], fill=(204, 154, 94, 255), outline=(92, 62, 32, 255), width=2)
        # White belly stripe
        d.arc([ox + 8 * sc, oy + 18 * sc, ox + 32 * sc, oy + 28 * sc], 10, 170, fill=(244, 232, 208, 255), width=2)
        # Neck & Head
        d.line([(ox + 32 * sc, oy + 16 * sc), (ox + 38 * sc, oy + 4 * sc)], fill=(198, 148, 88, 255), width=5)
        d.ellipse([ox + 34 * sc, oy + 0, ox + 45 * sc, oy + 9 * sc], fill=(208, 158, 98, 255), outline=(88, 58, 30, 255))
        # Curved dark horns
        d.arc([ox + 28 * sc, oy - 8 * sc, ox + 42 * sc, oy + 6 * sc], 220, 350, fill=(62, 44, 28, 255), width=2)
    return img


def build_elephant() -> Image.Image:
    """Majestic huntable wild ancient Elephant (110x92)."""
    w, h = 112, 92
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Thick pillar legs
    for lx in (24, 38, 62, 74):
        d.rectangle([lx, 56, lx + 11, 84], fill=(118, 116, 122, 255), outline=(52, 50, 56, 255), width=2)
    # Massive rounded body
    d.ellipse([18, 22, 84, 68], fill=(138, 136, 142, 255), outline=(54, 52, 58, 255), width=2)
    # Head & big ear
    d.ellipse([66, 16, 98, 50], fill=(146, 144, 150, 255), outline=(54, 52, 58, 255), width=2)
    d.ellipse([54, 18, 76, 48], fill=(122, 120, 126, 255), outline=(54, 52, 58, 255), width=2)
    # Trunk
    d.line([(92, 36), (102, 56), (96, 68)], fill=(134, 132, 138, 255), width=7)
    # Curved ivory tusks
    d.line([(86, 42), (106, 50), (110, 42)], fill=(248, 240, 214, 255), width=4)
    d.ellipse([84, 28, 88, 32], fill=(28, 26, 26, 255))
    return img


def build_fish() -> Image.Image:
    """Shimmering coastal fish shoal with water ripples (84x52)."""
    w, h = 84, 54
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Soft white foam ripples
    d.arc([8, 12, 76, 44], 0, 360, fill=(215, 242, 255, 195), width=2)
    d.arc([18, 18, 66, 38], 0, 360, fill=(180, 232, 255, 160), width=2)
    # 3 leaping silver-blue fish
    for fx, fy in [(28, 22), (46, 16), (54, 30)]:
        d.ellipse([fx - 9, fy - 4, fx + 9, fy + 4], fill=(176, 216, 238, 255), outline=(38, 76, 108, 255))
        d.polygon([(fx - 9, fy), (fx - 15, fy - 5), (fx - 15, fy + 5)], fill=(124, 178, 212, 255))
        d.ellipse([fx + 3, fy - 2, fx + 6, fy + 1], fill=(24, 36, 48, 255))
    return img


def build_artifact() -> Image.Image:
    """Radiant Ancient Golden Artifact chest on stone pedestal (84x84)."""
    w, h = 84, 84
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = w / 2.0
    # Warm golden halo
    d.ellipse([10, 6, 74, 70], fill=(255, 218, 82, 58))
    d.ellipse([20, 16, 64, 60], fill=(255, 232, 118, 86))
    # Stone pedestal
    iso_diamond(d, cx, 62, 28, 14, fill=(178, 172, 158, 255), outline=(72, 66, 56, 255), width=2)
    # Golden Ark chest
    d.rectangle([26, 34, 58, 56], fill=(238, 192, 46, 255), outline=(112, 78, 16, 255), width=2)
    d.rectangle([24, 28, 60, 36], fill=(252, 218, 86, 255), outline=(112, 78, 16, 255), width=2)
    # Carrying poles & glowing top emblem
    d.line([(16, 52), (68, 52)], fill=(154, 106, 32, 255), width=3)
    d.polygon([(cx, 14), (cx + 7, 26), (cx - 7, 26)], fill=(255, 246, 168, 255), outline=(186, 134, 24, 255))
    return img


def main() -> None:
    # 1. New Units derived cleanly from our existing AI-painted HQ units
    clubman = load("unit_clubman")
    slinger = grade(clubman, 0.96, 1.05, 1.12, sat=1.08, bright=1.04)
    sd = ImageDraw.Draw(slinger)
    sw, sh = slinger.size
    sd.arc([sw - 26, 8, sw - 2, 40], 180, 30, fill=(138, 98, 52, 255), width=3)
    sd.ellipse([sw - 12, 14, sw - 4, 22], fill=(168, 172, 178, 255), outline=(58, 60, 64, 255))
    slinger.save(OUT_DIR / "unit_slinger.png")

    swordsman = load("unit_swordsman")
    hoplite = grade(swordsman, 1.04, 1.02, 0.86, sat=1.12, bright=1.06)
    hw, hh = hoplite.size
    hop_canvas = Image.new("RGBA", (hw + 26, hh + 16), (0, 0, 0, 0))
    hop_canvas.paste(hoplite, (8, 12), hoplite)
    hd = ImageDraw.Draw(hop_canvas)
    # Tall Greek Dory spear
    hd.line([(hw + 6, hh + 8), (hw + 14, 4)], fill=(116, 74, 34, 255), width=3)
    hd.polygon([(hw + 14, 0), (hw + 10, 12), (hw + 18, 12)], fill=(224, 230, 238, 255), outline=(64, 68, 76, 255))
    hop_canvas.save(OUT_DIR / "unit_hoplite.png")

    villager = load("unit_villager")
    priest = grade(villager, 1.15, 1.12, 0.92, sat=0.55, bright=1.18)
    pw, ph = priest.size
    p_canvas = Image.new("RGBA", (pw + 24, ph + 10), (0, 0, 0, 0))
    p_canvas.paste(priest, (6, 6), priest)
    pd = ImageDraw.Draw(p_canvas)
    # Golden ceremonial Priest staff with radiant sun orb
    pd.line([(pw + 6, ph + 2), (pw + 12, 10)], fill=(198, 152, 42, 255), width=3)
    pd.ellipse([pw + 4, 2, pw + 20, 18], fill=(255, 224, 86, 160))
    pd.ellipse([pw + 8, 6, pw + 16, 14], fill=(255, 246, 178, 255), outline=(186, 134, 24, 255))
    p_canvas.save(OUT_DIR / "unit_priest.png")

    build_catapult().save(OUT_DIR / "unit_catapult.png")
    build_ballista().save(OUT_DIR / "unit_ballista.png")

    # 2. New Buildings
    build_farm().save(OUT_DIR / "building_farm.png")
    build_stone_wall().save(OUT_DIR / "building_stone_wall.png")
    build_wonder().save(OUT_DIR / "building_wonder.png")

    # Market: vibrant Mediterranean awning bazaar from building_stable + red/gold merchant canopies
    market = grade(load("building_stable"), 1.06, 1.02, 0.94, sat=1.15, bright=1.04)
    mw, mh = market.size
    md = ImageDraw.Draw(market)
    md.polygon([(mw * 0.42, mh * 0.56), (mw * 0.68, mh * 0.44), (mw * 0.78, mh * 0.56), (mw * 0.52, mh * 0.68)], fill=(196, 44, 38, 255), outline=(92, 22, 18, 255))
    md.polygon([(mw * 0.54, mh * 0.66), (mw * 0.76, mh * 0.56), (mw * 0.84, mh * 0.66), (mw * 0.62, mh * 0.76)], fill=(42, 108, 198, 255), outline=(20, 52, 108, 255))
    market.save(OUT_DIR / "building_market.png")

    # Temple: bright white marble + golden accents sculpted from Higgsfield Town Center
    temple = grade(load("building_town_center"), 1.08, 1.08, 1.12, sat=0.52, bright=1.16)
    temple = temple.resize((210, 210), Image.Resampling.LANCZOS)
    temple.save(OUT_DIR / "building_temple.png")

    # Academy: bronze/marble domed hall from Granary + warm golden roof
    academy = grade(load("building_granary"), 1.08, 1.02, 0.96, sat=0.72, bright=1.12)
    academy.save(OUT_DIR / "building_academy.png")

    # Siege Workshop: rugged dark timber yard from Stable flipped
    siege_ws = grade(load("building_stable").transpose(Image.Transpose.FLIP_LEFT_RIGHT), 0.92, 0.86, 0.82, sat=1.08, bright=0.92)
    siege_ws.save(OUT_DIR / "building_siege_workshop.png")

    # Government Center: majestic crimson-trimmed Hall from Town Center flipped
    gov = grade(load("building_town_center").transpose(Image.Transpose.FLIP_LEFT_RIGHT), 1.06, 0.98, 0.94, sat=1.12, bright=1.02)
    gov = gov.resize((220, 220), Image.Resampling.LANCZOS)
    gov.save(OUT_DIR / "building_government_center.png")

    # 3. Wildlife, Fish & Artifact
    build_gazelle().save(OUT_DIR / "resource_gazelle.png")
    build_elephant().save(OUT_DIR / "resource_elephant.png")
    build_fish().save(OUT_DIR / "resource_fish.png")
    build_artifact().save(OUT_DIR / "map_artifact.png")

    # Contact sheet of ALL 17 new expansion sprites for multimodal QA!
    new_names = [
        "unit_slinger", "unit_hoplite", "unit_priest", "unit_catapult", "unit_ballista",
        "building_farm", "building_market", "building_stone_wall", "building_temple",
        "building_academy", "building_siege_workshop", "building_government_center", "building_wonder",
        "resource_gazelle", "resource_elephant", "resource_fish", "map_artifact",
    ]
    cols = 6
    rows = math.ceil(len(new_names) / cols)
    cw, ch = 210, 210
    sheet = Image.new("RGB", (cols * cw, rows * ch), (42, 56, 44))
    sdraw = ImageDraw.Draw(sheet)
    for i, nm in enumerate(new_names):
        r, c = divmod(i, cols)
        x0, y0 = c * cw, r * ch
        sdraw.rectangle([x0 + 2, y0 + 2, x0 + cw - 3, y0 + ch - 3], outline=(95, 115, 98))
        im = Image.open(OUT_DIR / f"{nm}.png").convert("RGBA")
        im.thumbnail((cw - 18, ch - 34), Image.Resampling.LANCZOS)
        sheet.paste(im, (x0 + (cw - im.width) // 2, y0 + (ch - 22 - im.height) // 2), im)
        sdraw.text((x0 + 8, y0 + ch - 18), nm, fill=(242, 242, 222))
    sheet.save("/tmp/hq_expansion_contact_sheet.png")
    print(f"Generated {len(new_names)} expansion HQ sprites! Contact sheet: /tmp/hq_expansion_contact_sheet.png")


if __name__ == "__main__":
    main()

"""Export unit, wildlife, resource and effect sprite sheets."""

from __future__ import annotations

import struct
from pathlib import Path
from typing import Any

from PIL import Image

from . import OUT_THEME
from .drs import DrsArchive
from .slp import (
    GOLD_GLINT_RGB,
    decode_slp_frames,
    slp_frame_count,
    save_fx_strip,
    tint_image,
    save_single_slp,
)
from .dat import read_animation_timings
from .buildings import save_building_slp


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


def extract_map_sprites(
    graphics: DrsArchive,
    interfac: DrsArchive,
    pal_game: list[tuple[int, int, int]],
    manifest: dict[str, Any],
) -> None:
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
        "cliff_5": (287, 0, None),
        "cliff_6": (288, 0, None),
        "cliff_7": (289, 0, None),
        "cliff_8": (290, 0, None),
        "cliff_9": (291, 0, None),
        "cliff_10": (282, 0, None),
        "resource_tree_stump": (623, 0, None),
        "resource_tree_stump_1": (623, 1, None),
        "resource_tree_stump_2": (623, 2, None),
        "resource_tree_stump_3": (623, 3, None),
        "resource_gold_mine": (481, 0, gold_glint),
        "resource_gold_mine_1": (481, 1, gold_glint),
        "resource_gold_mine_2": (481, 2, gold_glint),
        "resource_gold_mine_3": (481, 3, gold_glint),
        "resource_gold_mine_4": (481, 4, gold_glint),
        "resource_gold_mine_5": (481, 5, gold_glint),
        "resource_gold_mine_6": (481, 6, gold_glint),
        "resource_stone_mine": (622, 0, None),
        "resource_stone_mine_1": (622, 1, None),
        "resource_stone_mine_2": (622, 2, None),
        "resource_stone_mine_3": (622, 3, None),
        "resource_stone_mine_4": (622, 4, None),
        "resource_stone_mine_5": (622, 5, None),
        "resource_stone_mine_6": (622, 6, None),
        # Original 1997 Gaia Class 14 world decorations (bushes, clumps, skeletons, cacti, cracks, rocks, paths)
        "decor_bush": (13, 0, None),
        "decor_bones_1": (10, 0, None),
        "decor_bones_2": (11, 0, None),
        "decor_bones_3": (12, 0, None),
        "decor_terrain_bones": (266, 0, None),
        "decor_cactus_1": (275, 0, None),
        "decor_cactus_2": (276, 0, None),
        "decor_cactus_3": (277, 0, None),
        "decor_cactus_4": (278, 0, None),
        "decor_grass_clump_1": (292, 0, None),
        "decor_grass_clump_2": (293, 0, None),
        "decor_grass_clump_3": (294, 0, None),
        "decor_grass_clump_4": (295, 0, None),
        "decor_grass_clump_5": (296, 0, None),
        "decor_grass_clump_6": (297, 0, None),
        "decor_grass_clump_7": (298, 0, None),
        "decor_grass_clump_8": (299, 0, None),
        "decor_grass_clump_9": (300, 0, None),
        "decor_grass_clump_10": (301, 0, None),
        "decor_desert_clump_1": (382, 0, None),
        "decor_desert_clump_2": (383, 0, None),
        "decor_desert_clump_3": (384, 0, None),
        "decor_crack_1": (303, 0, None),
        "decor_crack_2": (304, 0, None),
        "decor_crack_3": (305, 0, None),
        "decor_crack_4": (306, 0, None),
        "decor_crack_5": (307, 0, None),
        "decor_dead_tree": (344, 0, None),
        "decor_rock_d1": (531, 0, None),
        "decor_rock_d2": (532, 0, None),
        "decor_rock_d3": (533, 0, None),
        "decor_rock_d4": (534, 0, None),
        "decor_rock_g1": (535, 0, None),
        "decor_rock_g2": (536, 0, None),
        "decor_rock_g3": (537, 0, None),
        "decor_rock_g4": (538, 0, None),
        "decor_rock_g5": (539, 0, None),
        "decor_rock_g6": (540, 0, None),
        "decor_rock_g7": (541, 0, None),
        "decor_rock_g8": (542, 0, None),
        "decor_rock_m1": (543, 0, None),
        "decor_rock_m2": (544, 0, None),
        "decor_rock_m3": (545, 0, None),
        "decor_rock_s1": (546, 0, None),
        "decor_rock_s2": (547, 0, None),
        "decor_rock_s3": (548, 0, None),
        "decor_rock_s4": (549, 0, None),
        "decor_rock_s5": (550, 0, None),
        "decor_rock_s6": (551, 0, None),
        "decor_rock_s7": (552, 0, None),
        "decor_rock_s8": (553, 0, None),
        "decor_rock_s9": (554, 0, None),
        "decor_rock_s10": (555, 0, None),
        "decor_rock_s11": (556, 0, None),
        "decor_rock_s12": (557, 0, None),
        "decor_terrain_rocks": (558, 0, None),
        "decor_path_stng_1": (616, 0, None),
        "decor_path_stng_2": (617, 0, None),
        "decor_path_stng_3": (618, 0, None),
        "decor_path_stng_4": (619, 0, None),
        "decor_path_stng_5": (620, 0, None),
        "decor_path_stng_6": (621, 0, None),
        "decor_path_drt_1": (361, 0, None),
        "decor_path_drt_2": (362, 0, None),
        "decor_path_drt_3": (363, 0, None),
        "decor_path_drt_4": (364, 0, None),
        "decor_path_drt_5": (365, 0, None),
        "decor_path_drt_6": (366, 0, None),
        "decor_path_grs_1": (483, 0, None),
        "decor_path_grs_2": (484, 0, None),
        "decor_path_grs_3": (485, 0, None),
        "decor_path_grs_4": (486, 0, None),
        "decor_path_grs_5": (487, 0, None),
        "decor_path_grs_6": (488, 0, None),
        "decor_path_stnd_1": (610, 0, None),
        "decor_path_stnd_2": (611, 0, None),
        "decor_path_stnd_3": (612, 0, None),
        "decor_path_stnd_4": (613, 0, None),
        "decor_path_stnd_5": (614, 0, None),
        "decor_path_stnd_6": (615, 0, None),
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

"""Export buildings, construction stages and player color overlays."""

from __future__ import annotations

from pathlib import Path
from typing import Any

from PIL import Image

from . import OUT_THEME
from .drs import DrsArchive
from .slp import decode_slp_frames, composite_preserve_pcol, slp_frame_count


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


def extract_buildings(
    graphics: DrsArchive,
    pal_game: list[tuple[int, int, int]],
    manifest: dict[str, Any],
) -> None:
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

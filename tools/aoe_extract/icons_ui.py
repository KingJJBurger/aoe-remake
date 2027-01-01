"""Export HUD panels, icons, menus and cursors."""

from __future__ import annotations

from typing import Any

from . import OUT_THEME
from .drs import DrsArchive
from .slp import parse_jasc_pal, decode_slp_frames, save_single_slp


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
        "res_artifact": 42,
        "res_ruin": 43,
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


def extract_interface(
    interfac: DrsArchive,
    pal_game: list[tuple[int, int, int]],
    pal_menu: list[tuple[int, int, int]],
    manifest: dict[str, Any],
) -> None:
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

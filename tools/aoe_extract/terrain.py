"""Export terrain, slope, water and border atlases."""

from __future__ import annotations

import struct
from pathlib import Path
from typing import Any

from PIL import Image

from . import OUT_THEME
from .drs import DrsArchive
from .slp import decode_slp_frames, save_slp_atlas, save_single_slp

# Palette indices in BORDER.DRS 20000 (water_sand) corresponding to coastal surf wash & breaking foam,
# ordered from deeper coastal edge -> surf wash -> foam crest for smooth rolling shoreline wave shader.
_SURF_PALETTE_LADDER: dict[int, tuple[int, int]] = {
    22: (24, 95),    # coastal ripple blue
    169: (56, 115),  # near-shore shadow wash
    168: (92, 145),  # mid surf wash
    166: (128, 175), # upper surf crest blue
    118: (158, 165), # dark foam edge
    184: (184, 195), # mid foam
    117: (204, 215), # light foam
    183: (222, 230), # bright foam
    115: (238, 245), # whitecap foam
    126: (252, 255), # peak surf highlight
}


def _save_aligned_edge_overlay(
    drs: DrsArchive,
    slp_id: int,
    palette: list[tuple[int, int, int]],
    out_path: Path,
    water_anim_mask_only: bool = False,
) -> dict[str, Any]:
    """Exports flat edge overlay frames 0..3 (NW, NE, SW, SE) of BORDER.DRS 20002 / 20006
    pre-aligned into 65x33 diamond cells via (-hx, -hy) for direct per-edge compositing."""
    blob = drs.get(slp_id)
    if blob is None:
        return {}
    frames = decode_slp_frames(
        blob,
        palette,
        frame_indices=[0, 1, 2, 3],
        encode_pcol_alpha=False,
        water_anim_mask_only=water_anim_mask_only,
    )
    if len(frames) < 4:
        return {}
    cw, ch = 65, 33
    atlas = Image.new("RGBA", (cw * 4, ch), (0, 0, 0, 0))
    meta_frames: list[list[int]] = []
    for i, (im, hx, hy) in enumerate(frames):
        cell = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        cell.paste(im, (-hx, -hy), im)
        # Strip the 1-px opposite-edge bounding-box guide line that Ensemble Studios left in
        # flat overlay frames 0 (SE edge) and 1 (SW edge) to force 65x33 SLP dimensions!
        if i == 0:
            for y in range(16, ch):
                gx = 64 - (y - 16) * 2
                if 0 <= gx < cw:
                    cell.putpixel((gx, y), (0, 0, 0, 0))
        elif i == 1:
            for y in range(16, ch):
                gx = (y - 16) * 2
                if 0 <= gx < cw:
                    cell.putpixel((gx, y), (0, 0, 0, 0))
        atlas.paste(cell, (i * cw, 0))
        meta_frames.append([cw, ch, 0, 0])
    atlas.save(out_path)
    return {
        "file": out_path.name,
        "cols": 4,
        "cell_w": cw,
        "cell_h": ch,
        "count": 4,
        "frames": meta_frames,
    }


def _save_coastal_surf_anim_atlas(
    drs: DrsArchive,
    slp_id: int,
    out_path: Path,
    cols: int = 6,
    max_frames: int = 36,
) -> dict[str, Any]:
    """Builds a GPU shoreline surf/foam animation mask from BORDER.DRS 20000.

    Emits standard 248..254 water-cycle pixels with B=255 and shoreline surf/foam pixels
    with B=0, R=rolling wave phase (0..255), G=foam intensity (95..255), A=255.
    """
    blob = drs.get(slp_id)
    if blob is None:
        return {}
    nframes, = struct.unpack_from("<I", blob, 4)
    count = min(nframes, max_frames)
    cw, ch = 65, 49
    rows = (count + cols - 1) // cols
    atlas = Image.new("RGBA", (cols * cw, rows * ch), (0, 0, 0, 0))
    meta_frames: list[list[int]] = []

    for fi in range(count):
        hdr_off = 32 + fi * 32
        cmd_table_off, outline_table_off, _pal_off, _props, w, h, hx, hy = struct.unpack_from(
            "<IIIIiiii", blob, hdr_off
        )
        rgba = bytearray(cw * ch * 4)
        ox = -hx if (-4 <= hx <= 0) else 0

        def put_px(x_i: int, y_i: int, idx_i: int) -> None:
            dx = x_i + ox
            if not (0 <= dx < cw and 0 <= y_i < ch):
                return
            o = (y_i * cw + dx) * 4
            if 248 <= idx_i <= 254:
                rgba[o] = (idx_i - 247) * 32
                rgba[o + 1] = 0
                rgba[o + 2] = 255
                rgba[o + 3] = 255
            elif idx_i in _SURF_PALETTE_LADDER:
                base_phase, strength = _SURF_PALETTE_LADDER[idx_i]
                # Gentle spatial variation along the coast so waves ripple organically
                spatial = ((dx * 3 + y_i * 5) & 31) - 16
                phase = max(0, min(255, base_phase + spatial))
                rgba[o] = phase
                rgba[o + 1] = strength
                rgba[o + 2] = 0
                rgba[o + 3] = 255

        for y in range(min(h, ch)):
            left, right = struct.unpack_from("<HH", blob, outline_table_off + y * 4)
            if left == 0x8000 or right == 0x8000 or left >= w:
                continue
            cmd_off, = struct.unpack_from("<I", blob, cmd_table_off + y * 4)
            x = left
            p = cmd_off
            while p < len(blob):
                cmd = blob[p]
                p += 1
                low2 = cmd & 0x03
                low4 = cmd & 0x0F
                if cmd == 0x0F:
                    break
                if low2 == 0x00:
                    cnt = cmd >> 2
                    for _ in range(cnt):
                        if p >= len(blob):
                            break
                        put_px(x, y, blob[p])
                        p += 1
                        x += 1
                elif low2 == 0x01:
                    x += cmd >> 2
                elif low4 == 0x02:
                    if p >= len(blob):
                        break
                    cnt = ((cmd >> 4) << 8) + blob[p]
                    p += 1
                    for _ in range(cnt):
                        if p >= len(blob):
                            break
                        put_px(x, y, blob[p])
                        p += 1
                        x += 1
                elif low4 == 0x03:
                    if p >= len(blob):
                        break
                    x += ((cmd >> 4) << 8) + blob[p]
                    p += 1
                elif low4 == 0x06:
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    p += cnt
                    x += cnt
                elif low4 == 0x07:
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    if p >= len(blob):
                        break
                    val = blob[p]
                    p += 1
                    for _ in range(cnt):
                        put_px(x, y, val)
                        x += 1
                elif low4 == 0x0A:
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    p += 1
                    x += cnt
                elif low4 == 0x0B:
                    cnt = cmd >> 4
                    if cnt == 0:
                        if p >= len(blob):
                            break
                        cnt = blob[p]
                        p += 1
                    x += cnt
                elif low4 == 0x0E:
                    if cmd in (0x4E, 0x6E):
                        x += 1
                    elif cmd in (0x5E, 0x7E) and p < len(blob):
                        x += blob[p]
                        p += 1

        frame_img = Image.frombytes("RGBA", (cw, ch), bytes(rgba))
        atlas.paste(frame_img, ((fi % cols) * cw, (fi // cols) * ch))
        meta_frames.append([w, h, hx, hy])

    atlas.save(out_path)
    return {
        "file": out_path.name,
        "cols": cols,
        "cell_w": cw,
        "cell_h": ch,
        "count": count,
        "frames": meta_frames,
    }


def extract_terrain(
    terrain: DrsArchive,
    border: DrsArchive,
    graphics: DrsArchive,
    pal_game: list[tuple[int, int, int]],
    manifest: dict[str, Any],
) -> None:
    # 1. Isometric Terrain Tiles + Full 25-Frame Multi-Tile/Slope Atlases + Authentic BORDER.DRS Transitions + Water Anim Masks!
    print("==> Extracting isometric terrain tiles, 3D hill slopes, BORDER.DRS transitions & water animation masks...")
    save_single_slp(terrain, 15001, pal_game, OUT_THEME / "tile_grass.png", frame_idx=0, encode_pcol_alpha=False)
    save_single_slp(terrain, 15000, pal_game, OUT_THEME / "tile_sand.png", frame_idx=0, encode_pcol_alpha=False)
    save_single_slp(terrain, 15000, pal_game, OUT_THEME / "tile_dirt.png", frame_idx=3, tint_rgb=(0.82, 0.72, 0.62), encode_pcol_alpha=False)
    # EMPIRES.DAT: Terrain 1 (Water) = SLP 15002 (g_wtr), Terrain 22 (Water Dark / Deep Water) = SLP 15003 (g_dwtr)!
    save_single_slp(terrain, 15002, pal_game, OUT_THEME / "tile_water.png", frame_idx=0, encode_pcol_alpha=False)
    save_single_slp(terrain, 15003, pal_game, OUT_THEME / "tile_deep_water.png", frame_idx=0, encode_pcol_alpha=False)
    save_single_slp(terrain, 15002, pal_game, OUT_THEME / "tile_shallows.png", frame_idx=0, tint_rgb=(1.12, 1.16, 1.08), encode_pcol_alpha=False)
    save_single_slp(terrain, 15001, pal_game, OUT_THEME / "tile_forest_floor.png", frame_idx=4, tint_rgb=(0.76, 0.84, 0.72), encode_pcol_alpha=False)

    # Full multi-variation + 16-slope atlases for authentic 1997 terrain chunk baking!
    manifest["terrain_atlases"]["grass"] = save_slp_atlas(terrain, 15001, pal_game, OUT_THEME / "atlas_ter_grass.png", cols=5, max_frames=25)
    manifest["terrain_atlases"]["sand"] = save_slp_atlas(terrain, 15000, pal_game, OUT_THEME / "atlas_ter_sand.png", cols=5, max_frames=25)
    manifest["terrain_atlases"]["dirt"] = save_slp_atlas(terrain, 15000, pal_game, OUT_THEME / "atlas_ter_dirt.png", cols=5, max_frames=25, tint_rgb=(0.82, 0.72, 0.62))
    manifest["terrain_atlases"]["forest"] = save_slp_atlas(terrain, 15001, pal_game, OUT_THEME / "atlas_ter_forest.png", cols=5, max_frames=25, tint_rgb=(0.76, 0.84, 0.72))
    manifest["terrain_atlases"]["water"] = save_slp_atlas(terrain, 15002, pal_game, OUT_THEME / "atlas_ter_water.png", cols=5, max_frames=20)
    manifest["terrain_atlases"]["deep_water"] = save_slp_atlas(terrain, 15003, pal_game, OUT_THEME / "atlas_ter_deep_water.png", cols=5, max_frames=20)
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
    manifest["terrain_anim_atlases"]["water"] = save_slp_atlas(terrain, 15002, pal_game, OUT_THEME / "atlas_ter_water_anim.png", cols=5, max_frames=20, water_anim_mask_only=True)
    manifest["terrain_anim_atlases"]["deep_water"] = save_slp_atlas(terrain, 15003, pal_game, OUT_THEME / "atlas_ter_deep_water_anim.png", cols=5, max_frames=20, water_anim_mask_only=True)
    manifest["terrain_anim_atlases"]["shallows"] = save_slp_atlas(terrain, 15002, pal_game, OUT_THEME / "atlas_ter_shallows_anim.png", cols=5, max_frames=20, water_anim_mask_only=True)

    # Authentic BORDER.DRS transitions (flat + slope transitions!) + transparent per-edge overlays + coastal surf masks!
    manifest["border_atlases"]["water_sand"] = save_slp_atlas(border, 20000, pal_game, OUT_THEME / "atlas_brd_water_sand.png", cols=6, max_frames=36)
    manifest["border_atlases"]["grass_sand"] = save_slp_atlas(border, 20001, pal_game, OUT_THEME / "atlas_brd_grass_sand.png", cols=6, max_frames=36)
    manifest["border_atlases"]["grass_dirt"] = save_slp_atlas(border, 20003, pal_game, OUT_THEME / "atlas_brd_grass_dirt.png", cols=6, max_frames=36)
    manifest["border_atlases"]["shallows_sand"] = save_slp_atlas(border, 20004, pal_game, OUT_THEME / "atlas_brd_shallows_sand.png", cols=6, max_frames=36)
    manifest["border_atlases"]["sand_overlay"] = _save_aligned_edge_overlay(border, 20002, pal_game, OUT_THEME / "atlas_brd_sand_overlay.png")
    manifest["border_atlases"]["deep_water"] = _save_aligned_edge_overlay(border, 20006, pal_game, OUT_THEME / "atlas_brd_deep_water.png")

    manifest["border_anim_atlases"]["water_sand"] = _save_coastal_surf_anim_atlas(border, 20000, OUT_THEME / "atlas_brd_water_sand_anim.png", cols=6, max_frames=36)
    manifest["border_anim_atlases"]["shallows_sand"] = save_slp_atlas(border, 20004, pal_game, OUT_THEME / "atlas_brd_shallows_sand_anim.png", cols=6, max_frames=36, water_anim_mask_only=True)
    manifest["border_anim_atlases"]["deep_water"] = _save_aligned_edge_overlay(border, 20006, pal_game, OUT_THEME / "atlas_brd_deep_water_anim.png", water_anim_mask_only=True)

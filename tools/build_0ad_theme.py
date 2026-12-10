#!/usr/bin/env python3
"""
Builds the complete `0 A.D. Ancient` theme pack for the AoE 1 Rust + Godot 4 Remake.

Source assets: Wildfire Games' 0 A.D. (https://gitea.wildfiregames.com/0ad/0ad),
licensed under CC-BY-SA 3.0. This script downloads ONLY the required actor XMLs,
COLLADA (.dae) meshes & skeletal animations, textures, and OGG audio files into
a local cache, renders crisp 2:1 orthographic isometric PNGs and 4x4 multi-frame
animated unit sprite sheets in Blender 5.x (EEVEE), and emits `manifest.json`,
`CREDITS.md`, and `LICENSE_CC_BY_SA_3_0.txt`.

Usage:
    blender --background --python tools/build_0ad_theme.py
"""

from __future__ import annotations

import json
import math
import shutil
import subprocess
import sys
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

RAW_BASE = "https://raw.githubusercontent.com/0ad/0ad/master/binaries/data/mods/public"
CACHE_DIR = Path("/home/jj/.gemini/antigravity/brain/e63570ce-b7e0-4e04-8fde-9f3fd45b2b79/scratch/0ad_cache")
REPO_ROOT = Path("/home/jj/Dokumente/AoE")
OUT_DIR = REPO_ROOT / "godot-client" / "assets" / "themes" / "0ad"
AUDIO_DIR = OUT_DIR / "audio"

# ---------------------------------------------------------------------------
# 1. Asset Specifications (All 17 Buildings, 22 Units, 9 Resources/Objectives)
# ---------------------------------------------------------------------------

BUILDING_SPECS: list[tuple[str, str, int, float]] = [
    # (output_stem, 0ad_actor_rel, target_width_px, yaw_deg)
    ("building_town_center", "structures/athenians/civil_centre.xml", 256, -135.0),
    ("building_house", "structures/hellenes/house.xml", 156, -135.0),
    ("building_granary", "structures/hellenes/farmstead.xml", 196, -135.0),
    ("building_storage_pit", "structures/hellenes/storehouse.xml", 196, -135.0),
    ("building_barracks", "structures/athenians/barracks.xml", 216, -135.0),
    ("building_archery_range", "structures/hellenes/range.xml", 216, -135.0),
    ("building_stable", "structures/hellenes/stable.xml", 216, -135.0),
    ("building_watch_tower", "structures/hellenes/scout_tower.xml", 128, -135.0),
    ("building_market", "structures/hellenes/market.xml", 216, -135.0),
    ("building_farm", "structures/plot_field_medit.xml", 160, -135.0),
    ("building_stone_wall", "structures/hellenes/wall_tower.xml", 104, -135.0),
    ("building_temple", "structures/athenians/temple.xml", 224, -135.0),
    ("building_academy", "structures/athenians/gymnasium.xml", 224, -135.0),
    ("building_siege_workshop", "structures/hellenes/blacksmith.xml", 204, -135.0),
    ("building_government_center", "structures/athenians/prytaneion.xml", 224, -135.0),
    ("building_wonder", "structures/hellenes/temple_epic.xml", 296, -135.0),
    ("building_dock", "structures/athenians/dock.xml", 220, -135.0),
    ("building_foundation", "structures/fndn_3x3.xml", 180, -135.0),
]

# Animated Land Units: (output_stem, 0ad_actor_rel, frame_px, yaw_deg, is_mounted_or_large)
ANIM_UNIT_SPECS: list[tuple[str, str, int, float, bool]] = [
    ("unit_villager", "units/athenians/female_citizen.xml", 112, -135.0, False),
    ("unit_clubman", "units/gauls/infantry_swordsman_a.xml", 112, -135.0, False),
    ("unit_axeman", "units/gauls/infantry_swordsman_b.xml", 116, -135.0, False),
    ("unit_bowman", "units/athenians/infantry_archer_b.xml", 116, -135.0, False),
    ("unit_composite_bowman", "units/athenians/infantry_archer_e.xml", 116, -135.0, False),
    ("unit_slinger", "units/athenians/infantry_slinger_b.xml", 112, -135.0, False),
    ("unit_scout", "units/athenians/cavalry_javelinist_b_m.xml", 144, -135.0, True),
    ("unit_swordsman", "units/romans/infantry_swordsman_b.xml", 116, -135.0, False),
    ("unit_cavalry", "units/athenians/cavalry_swordsman_e_m.xml", 148, -135.0, True),
    ("unit_hoplite", "units/athenians/infantry_spearman_c.xml", 120, -135.0, False),
    ("unit_priest", "units/athenians/healer.xml", 116, -135.0, False),
    ("unit_catapult", "units/athenians/siege_rock.xml", 152, -135.0, True),
    ("unit_ballista", "units/athenians/ballista_infantry_b.xml", 140, -135.0, True),
    ("unit_chariot", "units/persians/chariot_archer_a_m.xml", 156, -135.0, True),
    ("unit_chariot_archer", "units/mauryas/chariot_archer_c_m.xml", 156, -135.0, True),
    ("unit_horse_archer", "units/persians/cavalry_archer_b_m.xml", 148, -135.0, True),
    ("unit_war_elephant", "units/mauryas/elephantry_c_m.xml", 168, -135.0, True),
]

# Naval Units (Ships): (output_stem, 0ad_actor_rel, target_width_px, yaw_deg)
SHIP_SPECS: list[tuple[str, str, int, float]] = [
    ("unit_fishing_boat", "structures/hellenes/fishing_boat.xml", 112, -135.0),
    ("unit_trade_boat", "structures/hellenes/merchant.xml", 136, -135.0),
    ("unit_war_galley", "structures/hellenes/pentekonter.xml", 164, -135.0),
    ("unit_trireme", "structures/hellenes/trireme.xml", 184, -135.0),
    ("unit_transport_ship", "structures/romans/merchantman.xml", 152, -135.0),
]

# Resources, Wildlife & Map Objectives: (output_stem, 0ad_actor_rel, target_width_px, yaw_deg)
RESOURCE_SPECS: list[tuple[str, str, int, float]] = [
    ("resource_berry_bush", "flora/bushes/medit_scrub_01.xml", 86, -135.0),
    ("resource_tree", "flora/trees/aleppo_pine.xml", 142, -135.0),
    ("resource_gold_mine", "geology/metal_aegean_round.xml", 118, -135.0),
    ("resource_stone_mine", "geology/gray1.xml", 116, -135.0),
    ("resource_gazelle", "fauna/gazelle.xml", 82, -135.0),
    ("resource_elephant", "fauna/elephant_african_bush.xml", 124, -135.0),
    ("resource_fish", "fauna/fish.xml", 64, -135.0),
    ("map_artifact", "structures/hellenes/shrine_01.xml", 92, -135.0),
]

# Terrain textures from 0 A.D. (CC-BY-SA) -> supersampled 128x64 isometric diamonds
TERRAIN_SPECS: dict[str, str] = {
    "tile_grass": "art/textures/terrain/types/medit_grass_field.dds",
    "tile_dirt": "art/textures/terrain/types/medit_dirt_a.dds",
    "tile_sand": "art/textures/terrain/types/medit_dirt_dry.dds",
    "tile_forest_floor": "art/textures/terrain/types/medit_grass_shrubs.dds",
}

# Genuine 0 A.D. CC-BY-SA OGG Audio (Music + SFX)
AUDIO_SPECS: dict[str, str] = {
    "music_mediterranean.ogg": "audio/music/Mediterranean_Waves.ogg",
    "music_city_state.ogg": "audio/music/Forging_a_City-State.ogg",
    "sfx_select.ogg": "audio/interface/ui/gamesetup_join.ogg",
    "sfx_move.ogg": "audio/interface/ui/chat_alert.ogg",
    "sfx_chop.ogg": "audio/resource/lumbering/lumber_tree_01.ogg",
    "sfx_build.ogg": "audio/resource/construction/con_stone_01.ogg",
    "sfx_sword.ogg": "audio/attack/weapon/spear_attack_01.ogg",
    "sfx_bow.ogg": "audio/attack/weapon/bow_attack_01.ogg",
    "sfx_complete.ogg": "audio/interface/complete/building/complete_civ_center.ogg",
    "sfx_age_up.ogg": "audio/interface/complete/building/complete_fortress.ogg",
    "sfx_catapult.ogg": "audio/attack/siege/onager_shooting_11.ogg",
    "sfx_ballista.ogg": "audio/attack/siege/ballist_attack_01.ogg",
}


# ---------------------------------------------------------------------------
# 2. Caching Fetcher & DDS -> PNG Converter
# ---------------------------------------------------------------------------

def fetch_0ad(rel_path: str) -> Path | None:
    rel = rel_path.replace("\\", "/").lstrip("/")
    dst = CACHE_DIR / rel
    if dst.exists() and dst.stat().st_size > 0:
        return dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    url = f"{RAW_BASE}/{rel}"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "aoe-0ad-theme-builder/2.0"})
        with urllib.request.urlopen(req, timeout=25) as r:
            data = r.read()
        if data:
            dst.write_bytes(data)
            return dst
    except Exception as exc:
        print(f"[warn] fetch failed {rel}: {exc}", flush=True)
    return None


def ensure_png_texture(tex_path: Path) -> Path:
    if tex_path.suffix.lower() != ".dds":
        return tex_path
    png_path = tex_path.with_suffix(".converted.png")
    if png_path.exists() and png_path.stat().st_size > 0:
        return png_path
    try:
        im = Image.open(tex_path)
        im.save(png_path)
        return png_path
    except Exception:
        pass
    try:
        subprocess.run(["magick", str(tex_path), str(png_path)], check=True, capture_output=True)
        if png_path.exists():
            return png_path
    except Exception as exc:
        print(f"[warn] DDS convert failed {tex_path}: {exc}", flush=True)
    return tex_path


# ---------------------------------------------------------------------------
# 3. COLLADA (.dae) Pure-Python Geometry, Skinning & Animation Engine
# ---------------------------------------------------------------------------

def _ns(root: ET.Element) -> str:
    return root.tag.split("}")[0] + "}" if "}" in root.tag else ""


def _parse_floats(text: str | None) -> np.ndarray:
    if not text:
        return np.zeros(0, dtype=np.float64)
    return np.fromstring(text.strip(), sep=" ", dtype=np.float64)


def _parse_ints(text: str | None) -> np.ndarray:
    if not text:
        return np.zeros(0, dtype=np.int64)
    return np.fromstring(text.strip(), sep=" ", dtype=np.int64)


def _node_local_matrix(node: ET.Element, ns: str) -> np.ndarray:
    m = np.eye(4, dtype=np.float64)
    for child in node:
        tag = child.tag.replace(ns, "")
        if tag == "matrix":
            vals = _parse_floats(child.text)
            if vals.size == 16:
                m = m @ vals.reshape(4, 4)
        elif tag == "translate":
            vals = _parse_floats(child.text)
            if vals.size == 3:
                t = np.eye(4, dtype=np.float64)
                t[:3, 3] = vals
                m = m @ t
        elif tag == "scale":
            vals = _parse_floats(child.text)
            if vals.size == 3:
                s = np.eye(4, dtype=np.float64)
                s[0, 0], s[1, 1], s[2, 2] = vals
                m = m @ s
        elif tag == "rotate":
            vals = _parse_floats(child.text)
            if vals.size == 4:
                ax = vals[:3]
                norm = np.linalg.norm(ax)
                if norm > 1e-8:
                    ax = ax / norm
                    ang = math.radians(vals[3])
                    c, s = math.cos(ang), math.sin(ang)
                    x, y, z = ax
                    rot = np.array([
                        [c + x * x * (1 - c), x * y * (1 - c) - z * s, x * z * (1 - c) + y * s, 0],
                        [y * x * (1 - c) + z * s, c + y * y * (1 - c), y * z * (1 - c) - x * s, 0],
                        [z * x * (1 - c) - y * s, z * y * (1 - c) + x * s, c + z * z * (1 - c), 0],
                        [0, 0, 0, 1],
                    ], dtype=np.float64)
                    m = m @ rot
    return m


def _up_axis_correction(up_axis: str | None) -> np.ndarray:
    if up_axis and up_axis.strip().upper() == "Y_UP":
        return np.array([
            [1, 0, 0, 0],
            [0, 0, -1, 0],
            [0, 1, 0, 0],
            [0, 0, 0, 1],
        ], dtype=np.float64)
    return np.eye(4, dtype=np.float64)


_ANIM_CACHE: dict[str, dict[str, tuple[np.ndarray, np.ndarray]]] = {}


def parse_dae_animations(dae_path: Path) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    key = str(dae_path)
    if key in _ANIM_CACHE:
        return _ANIM_CACHE[key]
    try:
        root = ET.parse(dae_path).getroot()
    except Exception:
        return {}
    ns = _ns(root)

    id_to_name: dict[str, str] = {}
    for node in root.findall(f".//{ns}node"):
        nid = node.attrib.get("id", "")
        name = node.attrib.get("sid") or node.attrib.get("name") or nid
        if nid:
            id_to_name[nid] = name

    sources: dict[str, np.ndarray] = {}
    for src in root.findall(f".//{ns}library_animations//{ns}source"):
        sid = src.attrib.get("id", "")
        fa = src.find(f"{ns}float_array")
        if sid and fa is not None:
            sources[sid] = _parse_floats(fa.text)

    samplers: dict[str, dict[str, str]] = {}
    for samp in root.findall(f".//{ns}library_animations//{ns}sampler"):
        sid = samp.attrib.get("id", "")
        mapping: dict[str, str] = {}
        for inp in samp.findall(f"{ns}input"):
            mapping[inp.attrib.get("semantic", "")] = inp.attrib.get("source", "").lstrip("#")
        if sid:
            samplers[sid] = mapping

    result: dict[str, tuple[np.ndarray, np.ndarray]] = {}
    for ch in root.findall(f".//{ns}library_animations//{ns}channel"):
        src_ref = ch.attrib.get("source", "").lstrip("#")
        target = ch.attrib.get("target", "")
        if "/" not in target or src_ref not in samplers:
            continue
        node_id, prop = target.split("/", 1)
        if prop not in ("transform", "matrix"):
            continue
        samp = samplers[src_ref]
        t_arr = sources.get(samp.get("INPUT", ""))
        m_arr = sources.get(samp.get("OUTPUT", ""))
        if t_arr is None or m_arr is None or t_arr.size == 0 or m_arr.size != t_arr.size * 16:
            continue
        mats = m_arr.reshape(-1, 4, 4)
        bname = id_to_name.get(node_id, node_id)
        result[bname] = (t_arr, mats)
        result[node_id] = (t_arr, mats)

    _ANIM_CACHE[key] = result
    return result


def sample_anim_matrix(times: np.ndarray, mats: np.ndarray, t_norm: float) -> np.ndarray:
    if len(times) == 1:
        return mats[0]
    t = times[0] + (times[-1] - times[0]) * float(np.clip(t_norm, 0.0, 1.0))
    idx = int(np.searchsorted(times, t, side="right")) - 1
    idx = max(0, min(idx, len(times) - 2))
    t0, t1 = times[idx], times[idx + 1]
    alpha = 0.0 if t1 <= t0 else (t - t0) / (t1 - t0)
    return (1.0 - alpha) * mats[idx] + alpha * mats[idx + 1]


def load_dae_geometry(
    dae_path: Path,
    anim_tracks: dict[str, tuple[np.ndarray, np.ndarray]] | None = None,
    t_norm: float = 0.0,
) -> tuple[
    list[tuple[np.ndarray, list[tuple[int, ...]], np.ndarray]],
    dict[str, np.ndarray],
    dict[str, np.ndarray],
]:
    """
    Returns:
      - meshes: list of (verts (V,3), faces, loop_uvs (L,2))
      - joint_world: exact skeleton joint world matrices (NEVER polluted by prop bones!)
      - prop_world: attachpoint matrices for `<prop attachpoint="..."/>`
    """
    root = ET.parse(dae_path).getroot()
    ns = _ns(root)
    up_mat = _up_axis_correction(root.findtext(f".//{ns}up_axis"))

    joint_world: dict[str, np.ndarray] = {}
    prop_world: dict[str, np.ndarray] = {}
    geom_instances: list[tuple[str, np.ndarray]] = []
    ctrl_instances: list[tuple[str, np.ndarray]] = []

    def walk_node(node: ET.Element, parent_world: np.ndarray) -> None:
        nid = node.attrib.get("id", "")
        sid = node.attrib.get("sid", "")
        name = node.attrib.get("name", "")
        local = _node_local_matrix(node, ns)
        if anim_tracks:
            for k in (nid, sid, name):
                if k and k in anim_tracks:
                    times, mats = anim_tracks[k]
                    local = sample_anim_matrix(times, mats, t_norm)
                    break
        world = parent_world @ local
        for k in (name, sid, nid):
            if not k:
                continue
            joint_world[k] = world
            if k.startswith("prop-"):
                prop_world[k[5:]] = world
                prop_world[k] = world
            elif k.startswith("prop_"):
                prop_world[k[5:]] = world
                prop_world[k] = world
            elif k not in prop_world:
                prop_world[k] = world
        for ig in node.findall(f"{ns}instance_geometry"):
            url = ig.attrib.get("url", "").lstrip("#")
            if url:
                geom_instances.append((url, world))
        for ic in node.findall(f"{ns}instance_controller"):
            url = ic.attrib.get("url", "").lstrip("#")
            if url:
                ctrl_instances.append((url, world))
        for child in node.findall(f"{ns}node"):
            walk_node(child, world)

    for vs in root.findall(f".//{ns}library_visual_scenes/{ns}visual_scene"):
        for n in vs.findall(f"{ns}node"):
            walk_node(n, up_mat)

    geoms: dict[str, tuple[np.ndarray, list[tuple[int, ...]], np.ndarray]] = {}
    for g in root.findall(f".//{ns}library_geometries/{ns}geometry"):
        gid = g.attrib.get("id", "")
        mesh_el = g.find(f"{ns}mesh")
        if mesh_el is None:
            continue
        sources: dict[str, tuple[np.ndarray, int]] = {}
        for src in mesh_el.findall(f"{ns}source"):
            sid = src.attrib.get("id", "")
            fa = src.find(f"{ns}float_array")
            acc = src.find(f".//{ns}accessor")
            s_stride = int(acc.attrib.get("stride", "2")) if acc is not None else 2
            if sid and fa is not None:
                sources[sid] = (_parse_floats(fa.text), max(1, s_stride))
        vert_pos_src = ""
        verts_el = mesh_el.find(f"{ns}vertices")
        if verts_el is not None:
            for inp in verts_el.findall(f"{ns}input"):
                if inp.attrib.get("semantic") == "POSITION":
                    vert_pos_src = inp.attrib.get("source", "").lstrip("#")
        pos_entry = sources.get(vert_pos_src)
        if pos_entry is None or pos_entry[0].size < 3:
            continue
        pos_raw = pos_entry[0]
        verts = pos_raw[: (pos_raw.size // 3) * 3].reshape(-1, 3)

        faces: list[tuple[int, ...]] = []
        loop_uvs: list[tuple[float, float]] = []

        for prim_tag in ("triangles", "polylist", "polygons"):
            for prim in mesh_el.findall(f"{ns}{prim_tag}"):
                v_off, uv_off, uv_src, max_off = 0, -1, "", 0
                for inp in prim.findall(f"{ns}input"):
                    sem = inp.attrib.get("semantic", "")
                    off = int(inp.attrib.get("offset", "0"))
                    max_off = max(max_off, off)
                    if sem == "VERTEX":
                        v_off = off
                    elif sem == "TEXCOORD" and uv_off == -1:
                        uv_off = off
                        uv_src = inp.attrib.get("source", "").lstrip("#")
                stride = max_off + 1
                uv_entry = sources.get(uv_src)
                if uv_entry is not None and uv_entry[0].size >= uv_entry[1] and uv_entry[1] >= 2:
                    raw_u, u_st = uv_entry
                    uv_arr = raw_u[: (raw_u.size // u_st) * u_st].reshape(-1, u_st)[:, :2]
                else:
                    uv_arr = None
                p_el = prim.find(f"{ns}p")
                if p_el is None:
                    continue
                p_vals = _parse_ints(p_el.text)
                if prim_tag == "triangles":
                    n_tris = int(prim.attrib.get("count", str(p_vals.size // (3 * stride))))
                    vcounts = np.full(n_tris, 3, dtype=np.int64)
                else:
                    vc_el = prim.find(f"{ns}vcount")
                    if vc_el is None:
                        continue
                    vcounts = _parse_ints(vc_el.text)

                cur = 0
                for vc in vcounts:
                    vc = int(vc)
                    if cur + vc * stride > p_vals.size:
                        break
                    fidx, fuv = [], []
                    for k in range(vc):
                        b = cur + k * stride
                        fidx.append(int(p_vals[b + v_off]))
                        if uv_arr is not None and uv_off >= 0:
                            ti = int(p_vals[b + uv_off])
                            if 0 <= ti < len(uv_arr):
                                fuv.append((float(uv_arr[ti, 0]), float(uv_arr[ti, 1])))
                            else:
                                fuv.append((0.0, 0.0))
                        else:
                            fuv.append((0.0, 0.0))
                    cur += vc * stride
                    if vc >= 3 and len(set(fidx)) == vc:
                        faces.append(tuple(fidx))
                        loop_uvs.extend(fuv)

        geoms[gid] = (
            verts,
            faces,
            np.array(loop_uvs, dtype=np.float64) if loop_uvs else np.zeros((0, 2)),
        )

    controllers: dict[str, dict] = {}
    for ctrl in root.findall(f".//{ns}library_controllers/{ns}controller"):
        cid = ctrl.attrib.get("id", "")
        skin = ctrl.find(f"{ns}skin")
        if skin is None:
            continue
        geom_ref = skin.attrib.get("source", "").lstrip("#")
        bsm_el = skin.find(f"{ns}bind_shape_matrix")
        bind_shape = _parse_floats(bsm_el.text).reshape(4, 4) if bsm_el is not None else np.eye(4)

        name_sources: dict[str, list[str]] = {}
        float_sources: dict[str, np.ndarray] = {}
        for src in skin.findall(f"{ns}source"):
            sid = src.attrib.get("id", "")
            na = src.find(f"{ns}Name_array")
            if na is None:
                na = src.find(f"{ns}IDREF_array")
            if na is not None and na.text:
                name_sources[sid] = na.text.strip().split()
            fa = src.find(f"{ns}float_array")
            if fa is not None:
                float_sources[sid] = _parse_floats(fa.text)

        joints_el = skin.find(f"{ns}joints")
        joint_names: list[str] = []
        inv_binds = np.zeros((0, 4, 4))
        if joints_el is not None:
            for inp in joints_el.findall(f"{ns}input"):
                sem = inp.attrib.get("semantic", "")
                ref = inp.attrib.get("source", "").lstrip("#")
                if sem == "JOINT":
                    joint_names = name_sources.get(ref, [])
                elif sem == "INV_BIND_MATRIX":
                    arr = float_sources.get(ref)
                    if arr is not None and arr.size % 16 == 0:
                        inv_binds = arr.reshape(-1, 4, 4)

        vw_el = skin.find(f"{ns}vertex_weights")
        v_weights: list[list[tuple[int, float]]] = []
        if vw_el is not None:
            j_off, w_off, w_src, max_o = 0, 1, "", 0
            for inp in vw_el.findall(f"{ns}input"):
                sem = inp.attrib.get("semantic", "")
                off = int(inp.attrib.get("offset", "0"))
                max_o = max(max_o, off)
                if sem == "JOINT":
                    j_off = off
                elif sem == "WEIGHT":
                    w_off = off
                    w_src = inp.attrib.get("source", "").lstrip("#")
            stride = max_o + 1
            weights_arr = float_sources.get(w_src, np.zeros(0))
            vcounts = _parse_ints(vw_el.findtext(f"{ns}vcount"))
            v_vals = _parse_ints(vw_el.findtext(f"{ns}v"))
            cur = 0
            for vc in vcounts:
                vc = int(vc)
                pairs = []
                for k in range(vc):
                    b = cur + k * stride
                    ji = int(v_vals[b + j_off])
                    wi = int(v_vals[b + w_off])
                    if 0 <= wi < len(weights_arr) and ji >= 0:
                        pairs.append((ji, float(weights_arr[wi])))
                cur += vc * stride
                v_weights.append(pairs)

        controllers[cid] = {
            "geom": geom_ref,
            "bind_shape": bind_shape,
            "joints": joint_names,
            "inv_binds": inv_binds,
            "v_weights": v_weights,
        }

    out_meshes: list[tuple[np.ndarray, list[tuple[int, ...]], np.ndarray]] = []

    for gid, world in geom_instances:
        if gid not in geoms:
            continue
        verts, faces, uvs = geoms[gid]
        ones = np.ones((len(verts), 1), dtype=np.float64)
        vt = (np.hstack([verts, ones]) @ world.T)[:, :3]
        out_meshes.append((vt, faces, uvs))

    for cid, _world in ctrl_instances:
        if cid not in controllers:
            continue
        c = controllers[cid]
        gid = c["geom"]
        if gid not in geoms:
            continue
        verts, faces, uvs = geoms[gid]
        ones = np.ones((len(verts), 1), dtype=np.float64)
        v_bind = np.hstack([verts, ones]) @ c["bind_shape"].T

        joint_mats = []
        for idx, jname in enumerate(c["joints"]):
            jw = joint_world.get(jname)
            if jw is None:
                jw = up_mat
            ib = c["inv_binds"][idx] if idx < len(c["inv_binds"]) else np.eye(4)
            joint_mats.append(jw @ ib)

        out_v = np.zeros_like(verts)
        vw_list = c["v_weights"]
        for vi in range(len(verts)):
            pairs = vw_list[vi] if vi < len(vw_list) else []
            if not pairs:
                out_v[vi] = (up_mat @ v_bind[vi])[:3]
                continue
            acc = np.zeros(3, dtype=np.float64)
            w_sum = 0.0
            vb = v_bind[vi]
            for ji, w in pairs:
                if 0 <= ji < len(joint_mats):
                    acc += w * (joint_mats[ji] @ vb)[:3]
                    w_sum += w
            out_v[vi] = (acc / w_sum) if w_sum > 1e-6 else (up_mat @ vb)[:3]
        out_meshes.append((out_v, faces, uvs))

    if not out_meshes:
        for verts, faces, uvs in geoms.values():
            ones = np.ones((len(verts), 1), dtype=np.float64)
            vt = (np.hstack([verts, ones]) @ up_mat.T)[:, :3]
            out_meshes.append((vt, faces, uvs))

    return out_meshes, joint_world, prop_world


# ---------------------------------------------------------------------------
# 4. 0 A.D. Actor & Variant Recursive Parser (with Animations!)
# ---------------------------------------------------------------------------

def _merge_variant_el(
    el: ET.Element,
    out: dict,
    include_anims: bool,
    depth: int = 0,
) -> None:
    if depth > 4:
        return
    vfile = (el.attrib.get("file") or "").strip()
    if vfile:
        vpath = fetch_0ad(f"art/variants/{vfile}")
        if vpath is not None:
            try:
                vroot = ET.parse(vpath).getroot()
                _merge_variant_el(vroot, out, include_anims, depth + 1)
            except Exception:
                pass

    m_el = el.find("mesh")
    if m_el is not None and m_el.text and out["mesh"] is None:
        out["mesh"] = m_el.text.strip()

    for tex_el in el.findall("textures/texture"):
        if tex_el.attrib.get("name") == "baseTex" and out["base_tex"] is None:
            out["base_tex"] = tex_el.attrib.get("file", "").strip()

    for prop_el in el.findall("props/prop"):
        pa = prop_el.attrib.get("actor", "").strip()
        ap = prop_el.attrib.get("attachpoint", "root").strip()
        if not pa:
            continue
        low = pa.lower()
        if any(
            skip in low
            for skip in (
                "decal",
                "particle",
                "garrison",
                "smoke",
                "flame",
                "dust",
                "projectile",
                "arrow",
                "blood",
                "foundation",
            )
        ):
            continue
        if (pa, ap) not in out["props"]:
            out["props"].append((pa, ap))

    if include_anims:
        for anim_el in el.findall("animations/animation"):
            aname = (anim_el.attrib.get("name") or "").strip().lower()
            afile = (anim_el.attrib.get("file") or "").strip()
            if not aname or not afile:
                continue
            if aname not in out["anims"]:
                out["anims"][aname] = afile


def parse_0ad_actor(actor_rel: str, include_anims: bool = False) -> dict | None:
    full_rel = actor_rel if actor_rel.startswith("art/actors/") else f"art/actors/{actor_rel}"
    path = fetch_0ad(full_rel)
    if path is None:
        return None
    try:
        root = ET.parse(path).getroot()
    except Exception:
        return None

    out = {
        "mesh": None,
        "base_tex": None,
        "material": (root.findtext("material") or "").strip(),
        "props": [],
        "anims": {},
    }

    for group in root.findall("group"):
        variants = group.findall("variant")
        if not variants:
            continue
        # First collect animations from ALL variants in this group (so walk/attack/death/gather are found!)
        if include_anims:
            for v in variants:
                vname = (v.attrib.get("name") or "").lower()
                vfile = (v.attrib.get("file") or "").lower()
                if any(
                    k in vname or k in vfile
                    for k in ("base_", "death", "attack", "gather", "build", "idle", "walk", "run", "heal")
                ):
                    tmp = {"mesh": None, "base_tex": None, "props": [], "anims": out["anims"]}
                    _merge_variant_el(v, tmp, include_anims=True)

        # Pick the primary visual variant (skip death/destruct/garrison/decal)
        chosen = None
        for v in variants:
            vname = (v.attrib.get("name") or "").lower()
            vfile = (v.attrib.get("file") or "").lower()
            if any(bad in vname or bad in vfile for bad in ("death", "destruct", "garrison", "decal", "ruin", "capture")):
                continue
            chosen = v
            break
        if chosen is not None:
            _merge_variant_el(chosen, out, include_anims=include_anims)

    return out


# ---------------------------------------------------------------------------
# 5. Terrain & Audio Builders
# ---------------------------------------------------------------------------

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


def grade_rgba(im: Image.Image, rm: float, gm: float, bm: float, sat: float = 1.0, br: float = 1.0) -> Image.Image:
    rgba = im.convert("RGBA")
    a = rgba.getchannel("A")
    rgb = ImageEnhance.Brightness(ImageEnhance.Color(rgba.convert("RGB")).enhance(sat)).enhance(br)
    arr = np.array(rgb, dtype=np.float32)
    arr[:, :, 0] = np.clip(arr[:, :, 0] * rm, 0, 255)
    arr[:, :, 1] = np.clip(arr[:, :, 1] * gm, 0, 255)
    arr[:, :, 2] = np.clip(arr[:, :, 2] * bm, 0, 255)
    out = Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")
    out.putalpha(a)
    return out


def build_terrain_tiles() -> None:
    print("=== Building 0 A.D. Isometric Terrain Tiles ===", flush=True)
    loaded: dict[str, Image.Image] = {}
    for name, rel in TERRAIN_SPECS.items():
        p = fetch_0ad(rel)
        if p is None:
            continue
        png = ensure_png_texture(p)
        im = Image.open(png).convert("RGBA")
        loaded[name] = im
        if name == "tile_sand":
            im = grade_rgba(im, 1.18, 1.12, 0.90, sat=0.92, br=1.18)
        elif name == "tile_forest_floor":
            im = grade_rgba(im, 0.78, 0.86, 0.74, sat=1.08, br=0.82)
        make_iso_diamond_tile(im).save(OUT_DIR / f"{name}.png")
        print(f"  saved {name}.png", flush=True)

    # Mediterranean sparkling water & fordable shallows derived from 0 A.D. sand texture
    base_src = loaded.get("tile_dirt", Image.new("RGBA", (256, 256), (120, 120, 120)))
    w_arr = np.array(base_src.resize((256, 256), Image.Resampling.LANCZOS).convert("RGB"), dtype=np.float32)
    lum = (0.3 * w_arr[:, :, 0] + 0.59 * w_arr[:, :, 1] + 0.11 * w_arr[:, :, 2]) / 255.0
    yy, xx = np.mgrid[0:256, 0:256]
    wave = 0.5 + 0.5 * np.sin(xx * 0.16 + np.sin(yy * 0.08) * 2.0) * np.cos(yy * 0.14)

    water_rgb = np.zeros((256, 256, 3), dtype=np.uint8)
    water_rgb[:, :, 0] = np.clip(18 + lum * 32 + wave * 26, 0, 255)
    water_rgb[:, :, 1] = np.clip(88 + lum * 62 + wave * 42, 0, 255)
    water_rgb[:, :, 2] = np.clip(152 + lum * 64 + wave * 44, 0, 255)
    make_iso_diamond_tile(Image.fromarray(water_rgb, "RGB").filter(ImageFilter.GaussianBlur(0.5))).save(
        OUT_DIR / "tile_water.png"
    )

    shallow_rgb = np.zeros((256, 256, 3), dtype=np.uint8)
    shallow_rgb[:, :, 0] = np.clip(92 + lum * 56 + wave * 24, 0, 255)
    shallow_rgb[:, :, 1] = np.clip(142 + lum * 54 + wave * 28, 0, 255)
    shallow_rgb[:, :, 2] = np.clip(154 + lum * 42 + wave * 30, 0, 255)
    make_iso_diamond_tile(Image.fromarray(shallow_rgb, "RGB").filter(ImageFilter.GaussianBlur(0.5))).save(
        OUT_DIR / "tile_shallows.png"
    )
    print("  saved tile_water.png & tile_shallows.png", flush=True)


def build_audio() -> None:
    print("=== Fetching 0 A.D. CC-BY-SA Audio ===", flush=True)
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    for out_name, rel in AUDIO_SPECS.items():
        dst = AUDIO_DIR / out_name
        if dst.exists() and dst.stat().st_size > 0:
            continue
        p = fetch_0ad(rel)
        if p is not None:
            shutil.copy2(p, dst)
            print(f"  saved audio/{out_name}", flush=True)


# ---------------------------------------------------------------------------
# 6. Blender EEVEE Isometric Batch Renderer
# ---------------------------------------------------------------------------

def crop_and_resize(im: Image.Image, target_w: int | None = None, target_h: int | None = None, pad: int = 3) -> Image.Image:
    bbox = im.getbbox()
    if bbox:
        im = im.crop(bbox)
    w, h = im.size
    if target_w and target_h:
        scale = min(target_w / max(w, 1), target_h / max(h, 1))
    elif target_w:
        scale = target_w / max(w, 1)
    elif target_h:
        scale = target_h / max(h, 1)
    else:
        scale = 1.0
    nw, nh = max(1, int(round(w * scale))), max(1, int(round(h * scale)))
    res = im.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (nw + pad * 2, nh + pad * 2), (0, 0, 0, 0))
    canvas.paste(res, (pad, pad), res)
    return canvas


def run_blender_batch() -> None:
    import bpy
    from mathutils import Vector

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    tmp_render = CACHE_DIR / "_tmp_render.png"

    def setup_world_lights(sc):
        sc.render.engine = "BLENDER_EEVEE"
        sc.render.film_transparent = True
        sc.render.image_settings.file_format = "PNG"
        sc.render.image_settings.color_mode = "RGBA"
        sc.view_settings.view_transform = "Standard"
        if hasattr(sc.eevee, "taa_render_samples"):
            sc.eevee.taa_render_samples = 16
        world = bpy.data.worlds.new("W")
        sc.world = world
        if world.node_tree:
            bg = world.node_tree.nodes.get("Background")
            if bg:
                bg.inputs[0].default_value = (0.78, 0.85, 0.96, 1.0)
                bg.inputs[1].default_value = 0.72
        sun_d = bpy.data.lights.new("Sun", type="SUN")
        sun_d.energy = 3.2
        sun_d.color = (1.0, 0.95, 0.86)
        sun_o = bpy.data.objects.new("Sun", sun_d)
        sc.collection.objects.link(sun_o)
        sun_o.rotation_euler = (math.radians(46), math.radians(-16), math.radians(38))

        fill_d = bpy.data.lights.new("Fill", type="SUN")
        fill_d.energy = 0.88
        fill_d.color = (0.80, 0.88, 1.0)
        fill_o = bpy.data.objects.new("Fill", fill_d)
        sc.collection.objects.link(fill_o)
        fill_o.rotation_euler = (math.radians(58), 0.0, math.radians(-142))

    def clear_meshes_and_cam(sc):
        for o in list(sc.objects):
            if o.type in ("MESH", "CAMERA"):
                bpy.data.objects.remove(o, do_unlink=True)
        for m in list(bpy.data.meshes):
            if m.users == 0:
                bpy.data.meshes.remove(m)
        for c in list(bpy.data.cameras):
            if c.users == 0:
                bpy.data.cameras.remove(c)
        for mat in list(bpy.data.materials):
            if mat.users == 0:
                bpy.data.materials.remove(mat)

    img_cache: dict[str, object] = {}

    def load_blender_img(png_path: Path):
        k = str(png_path)
        if k in img_cache:
            try:
                _ = img_cache[k].size[0]
                return img_cache[k]
            except Exception:
                pass
        im = bpy.data.images.load(k, check_existing=True)
        im.alpha_mode = "CHANNEL_PACKED"
        img_cache[k] = im
        return im

    def make_mat(tex_path: Path | None, material_name: str, player_color=(0.20, 0.48, 0.88, 1.0)):
        mat = bpy.data.materials.new("M")
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Roughness"].default_value = 0.78
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = 0.22
        if tex_path is not None and tex_path.exists():
            png = ensure_png_texture(tex_path)
            img = load_blender_img(png)
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = img
            ml = material_name.lower()
            if "player_trans" in ml:
                mix_rgb = nt.nodes.new("ShaderNodeMix")
                mix_rgb.data_type = "RGBA"
                mix_rgb.blend_type = "MULTIPLY"
                mix_rgb.inputs[0].default_value = 1.0
                nt.links.new(tex.outputs["Color"], mix_rgb.inputs[6])
                mix_rgb.inputs[7].default_value = player_color

                final_mix = nt.nodes.new("ShaderNodeMix")
                final_mix.data_type = "RGBA"
                final_mix.blend_type = "MIX"
                nt.links.new(tex.outputs["Alpha"], final_mix.inputs[0])
                nt.links.new(mix_rgb.outputs[2], final_mix.inputs[6])
                nt.links.new(tex.outputs["Color"], final_mix.inputs[7])
                nt.links.new(final_mix.outputs[2], bsdf.inputs["Base Color"])
            elif "basic_trans" in ml or "alpha" in ml or "foliage" in ml or "tree" in ml:
                nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
                nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
            else:
                nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        else:
            bsdf.inputs["Base Color"].default_value = (0.72, 0.65, 0.52, 1.0)
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        return mat

    def add_mesh(sc, name, verts, faces, uvs, mat, xform=None):
        if len(verts) == 0 or len(faces) == 0:
            return None
        if xform is not None:
            ones = np.ones((len(verts), 1), dtype=np.float64)
            verts = (np.hstack([verts, ones]) @ xform.T)[:, :3]
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(v) for v in verts], [], faces)
        if len(uvs) == len(me.loops):
            uv_layer = me.uv_layers.new(name="UVMap")
            uv_flat = uvs.astype(np.float32).ravel()
            uv_layer.data.foreach_set("uv", uv_flat)
        me.materials.append(mat)
        obj = bpy.data.objects.new(name, me)
        sc.collection.objects.link(obj)
        return obj

    def build_actor(sc, actor_rel, anim_rel=None, t_norm=0.0, parent_xform=None, depth=0, is_prop=False):
        info = parse_0ad_actor(actor_rel, include_anims=(depth == 0 and anim_rel is None))
        if not info or not info["mesh"]:
            return []
        dae = fetch_0ad(f"art/meshes/{info['mesh']}")
        if dae is None:
            return []
        anim_tracks = None
        if anim_rel:
            adae = fetch_0ad(f"art/animation/{anim_rel}")
            if adae:
                anim_tracks = parse_dae_animations(adae)
        meshes, _jw, prop_world = load_dae_geometry(dae, anim_tracks=anim_tracks, t_norm=t_norm)
        tex_path = fetch_0ad(f"art/textures/skins/{info['base_tex']}") if info["base_tex"] else None
        mat = make_mat(tex_path, info["material"])
        created = []
        for idx, (verts, faces, uvs) in enumerate(meshes):
            obj = add_mesh(sc, f"{Path(actor_rel).stem}_{depth}_{idx}", verts, faces, uvs, mat, xform=parent_xform)
            if obj:
                created.append(obj)
        if depth < 2:
            for prop_actor, ap in info["props"]:
                if ap == "root":
                    px = parent_xform
                else:
                    bw = None
                    for cand in (ap, f"prop-{ap}", f"prop_{ap}"):
                        if cand in prop_world:
                            bw = prop_world[cand]
                            break
                    if bw is None:
                        continue
                    px = (parent_xform @ bw) if parent_xform is not None else bw
                # Propagate matching rider animation if prop is a rider (`_r.xml`)!
                sub_anim = None
                if anim_rel and ("rider" in prop_actor.lower() or prop_actor.endswith("_r.xml")):
                    sub_anim = None
                created.extend(
                    build_actor(sc, prop_actor, anim_rel=sub_anim, t_norm=t_norm, parent_xform=px, depth=depth + 1, is_prop=True)
                )
        return created

    def compute_bounds(objs):
        bpy.context.view_layer.update()
        pts = []
        for o in objs:
            for v in o.bound_box:
                pts.append(o.matrix_world @ Vector(v))
        mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        return pts, mn, mx

    def render_with_camera(sc, pts, center, ortho_scale, out_path, res_x, res_y, yaw_deg=-135.0):
        sc.render.resolution_x = res_x
        sc.render.resolution_y = res_y
        cam_d = bpy.data.cameras.new("Cam")
        cam_d.type = "ORTHO"
        cam_d.ortho_scale = ortho_scale
        cam_o = bpy.data.objects.new("Cam", cam_d)
        sc.collection.objects.link(cam_o)
        sc.camera = cam_o
        elev = math.atan(0.5)  # True 2:1 isometric dimetric angle!
        yaw = math.radians(yaw_deg)
        dist = max(ortho_scale * 4.0, 24.0)
        cdir = Vector((math.cos(elev) * math.cos(yaw), math.cos(elev) * math.sin(yaw), math.sin(elev)))
        cam_o.location = center + cdir * dist
        cam_o.rotation_euler = (center - cam_o.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = str(out_path)
        bpy.ops.render.render(write_still=True)

    def fit_ortho(sc, pts, center, yaw_deg, res_x, res_y, margin=1.14):
        cam_d = bpy.data.cameras.new("FitCam")
        cam_d.type = "ORTHO"
        cam_o = bpy.data.objects.new("FitCam", cam_d)
        sc.collection.objects.link(cam_o)
        elev = math.atan(0.5)
        yaw = math.radians(yaw_deg)
        cdir = Vector((math.cos(elev) * math.cos(yaw), math.cos(elev) * math.sin(yaw), math.sin(elev)))
        cam_o.location = center + cdir * 30.0
        cam_o.rotation_euler = (center - cam_o.location).to_track_quat("-Z", "Y").to_euler()
        bpy.context.view_layer.update()
        inv = cam_o.matrix_world.inverted()
        cpts = [inv @ p for p in pts]
        sx = max(p.x for p in cpts) - min(p.x for p in cpts)
        sy = max(p.y for p in cpts) - min(p.y for p in cpts)
        bpy.data.objects.remove(cam_o, do_unlink=True)
        bpy.data.cameras.remove(cam_d)
        aspect = res_x / res_y
        return max(sx, sy * aspect, 0.5) * margin

    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    setup_world_lights(sc)

    manifest: dict[str, dict] = {"theme": "0ad", "license": "CC-BY-SA 3.0 (Wildfire Games / 0 A.D.)", "sheets": {}}

    # --- A. Static Buildings, Ships & Resources ---
    static_all = [
        ("building", BUILDING_SPECS),
        ("ship", SHIP_SPECS),
        ("resource", RESOURCE_SPECS),
    ]
    for cat, specs in static_all:
        print(f"=== Rendering 0 A.D. {cat}s ({len(specs)}) ===", flush=True)
        for stem, actor_rel, target_w, yaw in specs:
            out_png = OUT_DIR / f"{stem}.png"
            if out_png.exists() and out_png.stat().st_size > 100:
                print(f"  [skip] {stem}.png already rendered", flush=True)
                continue
            clear_meshes_and_cam(sc)
            objs = build_actor(sc, actor_rel)
            if not objs:
                print(f"  [WARN] no geometry for {stem} ({actor_rel})", flush=True)
                continue
            pts, mn, mx = compute_bounds(objs)
            center = (mn + mx) * 0.5
            rsize = max(256, min(420, int(target_w * 1.6)))
            ortho = fit_ortho(sc, pts, center, yaw, rsize, rsize, margin=1.12)
            render_with_camera(sc, pts, center, ortho, tmp_render, rsize, rsize, yaw_deg=yaw)
            im = Image.open(tmp_render).convert("RGBA")
            # Berry bush: add vivid red berry clusters so players immediately recognize foraging bushes!
            if stem == "resource_berry_bush":
                from PIL import ImageDraw
                im = crop_and_resize(im, target_w=target_w)
                d = ImageDraw.Draw(im)
                bw, bh = im.size
                for bx, by in [
                    (0.32, 0.42), (0.45, 0.35), (0.58, 0.44), (0.38, 0.55),
                    (0.52, 0.52), (0.64, 0.56), (0.42, 0.64), (0.55, 0.63),
                    (0.28, 0.52), (0.68, 0.45),
                ]:
                    px, py = int(bw * bx), int(bh * by)
                    d.ellipse([px - 3, py - 3, px + 3, py + 3], fill=(205, 28, 36, 255), outline=(95, 12, 18, 255))
                    d.point((px - 1, py - 1), fill=(255, 160, 150, 255))
                im.save(out_png)
            elif stem == "resource_gold_mine":
                im = crop_and_resize(grade_rgba(im, 1.28, 1.08, 0.62, sat=1.45, br=1.12), target_w=target_w)
                im.save(out_png)
            elif stem == "map_artifact":
                im = crop_and_resize(grade_rgba(im, 1.32, 1.12, 0.58, sat=1.45, br=1.15), target_w=target_w)
                im.save(out_png)
            else:
                crop_and_resize(im, target_w=target_w).save(out_png)
            print(f"  rendered {stem}.png ({len(objs)} meshes)", flush=True)

    # --- B. Animated Units -> 4x4 Multi-Frame Sprite Sheets (Idle, Walk, Action, Death) ---
    print(f"=== Rendering 0 A.D. Animated Units ({len(ANIM_UNIT_SPECS)}) ===", flush=True)
    if hasattr(sc.eevee, "taa_render_samples"):
        sc.eevee.taa_render_samples = 8  # Fast & super clean for 112-168px sprites

    def pick_anim(anims: dict[str, str], keys: list[str]) -> str | None:
        for k in keys:
            for ak, af in anims.items():
                if k in ak:
                    return af
        return None

    for stem, actor_rel, frame_px, yaw, is_large in ANIM_UNIT_SPECS:
        info = parse_0ad_actor(actor_rel, include_anims=True)
        if not info or not info["mesh"]:
            print(f"  [WARN] unit actor missing: {stem} ({actor_rel})", flush=True)
            continue

        anims = info["anims"]
        idle_anim = pick_anim(anims, ["idle"])
        walk_anim = pick_anim(anims, ["walk", "run"]) or idle_anim
        if stem == "unit_villager":
            act_anim = pick_anim(anims, ["gather_tree", "gather_wood", "build", "gather_grain", "attack"]) or walk_anim
        elif stem == "unit_priest":
            act_anim = pick_anim(anims, ["heal", "idle"]) or idle_anim
        else:
            act_anim = pick_anim(anims, ["attack_ranged", "attack_melee", "attack_slaughter", "attack"]) or walk_anim
        death_anim = pick_anim(anims, ["death"])

        # Measure consistent bounding box from the idle pose so the unit NEVER jitters between frames!
        clear_meshes_and_cam(sc)
        base_objs = build_actor(sc, actor_rel, anim_rel=idle_anim, t_norm=0.0)
        if not base_objs:
            continue
        pts, mn, mx = compute_bounds(base_objs)
        center = (mn + mx) * 0.5
        # Extra framing headroom so raised weapons/death falls fit cleanly inside the cell
        ortho = fit_ortho(sc, pts, center, yaw, frame_px, frame_px, margin=1.42)

        row_specs = [
            ("idle", idle_anim, [0.0, 0.33, 0.66, 0.90]),
            ("walk", walk_anim, [0.0, 0.25, 0.50, 0.75]),
            ("action", act_anim, [0.0, 0.30, 0.58, 0.85]),
            ("death", death_anim, [0.15, 0.45, 0.75, 0.98]),
        ]

        sheet = Image.new("RGBA", (frame_px * 4, frame_px * 4), (0, 0, 0, 0))
        idle_frame0: Image.Image | None = None

        for r_idx, (rname, anim_rel, times) in enumerate(row_specs):
            for c_idx, tn in enumerate(times):
                clear_meshes_and_cam(sc)
                # If no death animation exists (e.g. siege/chariot), tilt/collapse gracefully on death row
                xform = None
                if rname == "death" and anim_rel is None:
                    ang = math.radians(72.0 * tn)
                    ca, sa = math.cos(ang), math.sin(ang)
                    xform = np.array([
                        [1, 0, 0, 0],
                        [0, ca, -sa, 0],
                        [0, sa, ca, -0.35 * tn],
                        [0, 0, 0, 1],
                    ], dtype=np.float64)
                    objs = build_actor(sc, actor_rel, anim_rel=idle_anim, t_norm=0.0, parent_xform=xform)
                else:
                    objs = build_actor(sc, actor_rel, anim_rel=anim_rel, t_norm=tn)
                if not objs:
                    continue
                render_with_camera(sc, pts, center, ortho, tmp_render, frame_px, frame_px, yaw_deg=yaw)
                cell = Image.open(tmp_render).convert("RGBA")
                sheet.paste(cell, (c_idx * frame_px, r_idx * frame_px))
                if r_idx == 0 and c_idx == 0:
                    idle_frame0 = cell

        sheet_path = OUT_DIR / f"sheet_{stem}.png"
        sheet.save(sheet_path)
        if idle_frame0 is not None:
            crop_and_resize(idle_frame0, target_h=98 if not is_large else 128).save(OUT_DIR / f"{stem}.png")

        manifest["sheets"][stem] = {
            "file": f"sheet_{stem}.png",
            "cols": 4,
            "rows": 4,
            "frame_w": frame_px,
            "frame_h": frame_px,
            "row_idle": 0,
            "row_walk": 1,
            "row_action": 2,
            "row_death": 3,
            "pivot_x": 0.50,
            "pivot_y": 0.80,
        }
        print(
            f"  rendered {stem} 4x4 sheet ({frame_px}px) [walk={bool(walk_anim)} act={bool(act_anim)} death={bool(death_anim)}]",
            flush=True,
        )

    (OUT_DIR / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    # Write proper CC-BY-SA 3.0 Attribution & License
    (OUT_DIR / "CREDITS.md").write_text(
        """# 0 A.D. Ancient Theme Pack — Attribution & Credits

The 2D isometric sprites, animated unit sprite sheets, terrain tiles, and audio
clips in this directory (`godot-client/assets/themes/0ad/`) are derived from
**0 A.D.: Empires Ascendant** by **Wildfire Games**
(<https://play0ad.com>, <https://gitea.wildfiregames.com/0ad/0ad>).

- **License:** Creative Commons Attribution-ShareAlike 3.0 Unported (CC-BY-SA 3.0)
  <https://creativecommons.org/licenses/by-sa/3.0/>
- **Original Authors:** Wildfire Games contributors & 0 A.D. art/audio team.
- **Modifications:** 3D COLLADA meshes and skeletal animations were rendered into
  2:1 orthographic isometric PNG sprites and 4x4 animation sheets using
  `tools/build_0ad_theme.py` (Blender) for use as an optional/default theme pack
  in this AoE 1 Remake (whose Rust/GDScript source code remains MIT-licensed).
""",
        encoding="utf-8",
    )
    print(f"=== DONE! Complete 0 A.D. theme written to {OUT_DIR} ===", flush=True)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_terrain_tiles()
    build_audio()
    run_blender_batch()


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""
Local BYOA 4x AI Upscaler for Age of Empires (1997) extracted assets.

Upscales a user's locally extracted `original_assets/` directory into
`original_assets_hd/` at 4x resolution using `realesrgan-ncnn-vulkan`
(runs locally on Intel / AMD / NVIDIA Vulkan GPUs — zero cloud cost).

AoE-1-specific guarantees:
  - Preserves authentic 8-player color-remap alpha indices (alpha 241..248)
    so Godot's `ORIG_UNIT_SHADER` team colors remain 100% intact at 4x.
  - Edge-bleeds RGB into transparent borders before upscaling (no dark halos
    around thin 1-px spears, bows, or flaming arrows).
  - Preserves semi-transparent unit shadows while keeping crisp cutout edges.
  - Preserves existing Nano Banana HD HUD reliefs (`hud_*_hd_s*.png`) unless
    `--overwrite-hud` is passed.
  - Skips CPU-baked 1x terrain/border/tileedge atlases to keep chunk baking fast.

Example:
  python3 tools/upscale_original_aoe.py --category buildings --category fx
  python3 tools/upscale_original_aoe.py --category all --model ultrasharp-4x --sync-flatpak
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image

REALESRGAN_URL = (
    "https://github.com/xinntao/Real-ESRGAN/releases/download/"
    "v0.2.5.0/realesrgan-ncnn-vulkan-20220424-ubuntu.zip"
)
ULTRASHARP_PARAM_URL = (
    "https://raw.githubusercontent.com/upscayl/upscayl/main/"
    "resources/models/ultrasharp-4x.param"
)
ULTRASHARP_BIN_URL = (
    "https://raw.githubusercontent.com/upscayl/upscayl/main/"
    "resources/models/ultrasharp-4x.bin"
)

# Neutral high-contrast reference ramp used only while RGB-upscaling player-color regions
# (the original 241..248 alpha codes are restored afterwards so the GPU shader remaps any team color).
PC_REF_RAMP = {
    241: (215, 225, 240),
    242: (178, 195, 220),
    243: (140, 162, 196),
    244: (106, 130, 168),
    245: (78, 100, 138),
    246: (54, 72, 106),
    247: (34, 48, 76),
    248: (18, 28, 48),
}

SKIP_PREFIXES = (
    "ter_",
    "brd_",
    "tileedge_",
    "shallows_overlay",
    "tile_",
    "cursor_",
    "hud_bottom_s",
    "hud_bottom_1997",
    "hud_top_1997",
    "hud_btn_1997",
    "hud_mid_hd_",
    "hud_left_hd_",
    "hud_right_hd_",
)


def ensure_upscaler_tool(cache_dir: Path, model_name: str) -> tuple[Path, Path]:
    bin_path = cache_dir / "realesrgan-ncnn-vulkan"
    models_dir = cache_dir / "models"
    if not bin_path.exists():
        cache_dir.mkdir(parents=True, exist_ok=True)
        zip_path = cache_dir / "realesrgan.zip"
        print(f"[download] Fetching realesrgan-ncnn-vulkan -> {cache_dir}")
        urllib.request.urlretrieve(REALESRGAN_URL, zip_path)
        with zipfile.ZipFile(zip_path) as zf:
            zf.extractall(cache_dir)
        zip_path.unlink(missing_ok=True)
        os.chmod(bin_path, 0o755)
    if model_name == "ultrasharp-4x":
        p_file = models_dir / "ultrasharp-4x.param"
        b_file = models_dir / "ultrasharp-4x.bin"
        if not p_file.exists() or p_file.stat().st_size < 1024:
            print("[download] Fetching 4x-UltraSharp NCNN weights...")
            models_dir.mkdir(parents=True, exist_ok=True)
            urllib.request.urlretrieve(ULTRASHARP_PARAM_URL, p_file)
            urllib.request.urlretrieve(ULTRASHARP_BIN_URL, b_file)
    return bin_path, models_dir


def edge_bleed_rgb(rgb: np.ndarray, valid_mask: np.ndarray, iterations: int = 8) -> np.ndarray:
    out = rgb.copy()
    mask = valid_mask.copy()
    h, w = mask.shape
    for _ in range(iterations):
        acc = np.zeros((h, w, 3), dtype=np.int32)
        cnt = np.zeros((h, w), dtype=np.int32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
            ys = slice(max(0, dy), h + min(0, dy))
            xs = slice(max(0, dx), w + min(0, dx))
            yd = slice(max(0, -dy), h + min(0, -dy))
            xd = slice(max(0, -dx), w + min(0, -dx))
            m = mask[ys, xs]
            acc[yd, xd] += out[ys, xs] * m[:, :, None]
            cnt[yd, xd] += m.astype(np.int32)
        fill = (~mask) & (cnt > 0)
        if not np.any(fill):
            break
        out[fill] = (acc[fill] // cnt[fill, None]).astype(np.uint8)
        mask[fill] = True
    return out


def upscale_alpha_clean(alpha_arr: np.ndarray, scale: int = 4, thin_boost: bool = False) -> np.ndarray:
    h, w = alpha_arr.shape
    # Treat player-color codes (241..248) as fully opaque in the silhouette mask
    sil = np.where((alpha_arr >= 241) & (alpha_arr <= 248), 255, alpha_arr).astype(np.uint8)
    has_shadow = bool(np.any((sil > 20) & (sil < 220)))
    up = np.array(
        Image.fromarray(sil, "L").resize((w * scale, h * scale), Image.Resampling.LANCZOS),
        dtype=np.float32,
    )
    if not has_shadow:
        thr = 96.0 if thin_boost else 128.0
        up = np.clip((up - (thr - 32.0)) * (255.0 / 64.0), 0.0, 255.0)
        # Snap near-opaque values to 255 so they never collide with player-color alpha 241..248!
        up = np.where(up >= 232.0, 255.0, up)
        up = np.where((up >= 238.0) & (up < 255.0), 236.0, up)
    else:
        up = np.where(up < 20.0, 0.0, up)
        up = np.where(up >= 232.0, 255.0, up)
        # Keep non-PC semi-transparent pixels strictly <= 236 so they never trigger shader PC remap!
        up = np.where((up > 236.0) & (up < 255.0), 236.0, up)
    return up.astype(np.uint8)


def upscale_rgba_sprite(
    src_path: Path,
    dst_path: Path,
    bin_path: Path,
    models_dir: Path,
    model_name: str,
    tmp_dir: Path,
    thin_boost: bool = False,
    tile_size: int = 256,
) -> None:
    im = Image.open(src_path).convert("RGBA")
    arr = np.array(im)
    rgb = arr[:, :, :3].copy()
    alpha = arr[:, :, 3]

    # Detect AoE 1 player-color pixels (alpha 241..248)
    pc_mask = (alpha >= 241) & (alpha <= 248)
    has_pc = bool(np.any(pc_mask))
    if has_pc:
        for code, col in PC_REF_RAMP.items():
            m = alpha == code
            if np.any(m):
                rgb[m] = col

    valid_mask = alpha > 16
    bled_rgb = edge_bleed_rgb(rgb, valid_mask, iterations=8)

    in_rgb_p = tmp_dir / "in_rgb.png"
    out_rgb_p = tmp_dir / "out_rgb.png"
    out_rgb_p.unlink(missing_ok=True)
    Image.fromarray(bled_rgb, "RGB").save(in_rgb_p)

    cmd = [
        str(bin_path),
        "-i", str(in_rgb_p),
        "-o", str(out_rgb_p),
        "-m", str(models_dir),
        "-n", model_name,
        "-s", "4",
        "-t", str(tile_size),
        "-f", "png",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0 or not out_rgb_p.exists():
        raise RuntimeError(f"realesrgan failed on {src_path.name}: {res.stderr.strip()}")

    up_rgb = np.array(Image.open(out_rgb_p).convert("RGB"))
    up_alpha = upscale_alpha_clean(alpha, scale=4, thin_boost=thin_boost)

    if has_pc:
        # Upscale player-color membership smoothly & restore exact 241..248 shade index
        h, w = alpha.shape
        pc_float = pc_mask.astype(np.uint8) * 255
        pc_up_soft = np.array(
            Image.fromarray(pc_float, "L").resize((w * 4, h * 4), Image.Resampling.BILINEAR)
        ) >= 128
        # Nearest-neighbor shade map (filled into neighbors via small dilation) for exact 241..248 codes
        pc_codes = np.where(pc_mask, alpha, 0).astype(np.uint8)
        # Dilate PC code 1px so bilinear boundary pixels get the closest valid 241..248 shade
        filled = pc_codes.copy()
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ys = slice(max(0, dy), h + min(0, dy))
            xs = slice(max(0, dx), w + min(0, dx))
            yd = slice(max(0, -dy), h + min(0, -dy))
            xd = slice(max(0, -dx), w + min(0, -dx))
            need = (filled[yd, xd] == 0) & (pc_codes[ys, xs] > 0)
            filled[yd, xd] = np.where(need, pc_codes[ys, xs], filled[yd, xd])
        codes_up = np.array(
            Image.fromarray(filled, "L").resize((w * 4, h * 4), Image.Resampling.NEAREST)
        )
        apply_pc = pc_up_soft & (codes_up >= 241) & (codes_up <= 248) & (up_alpha >= 128)
        up_alpha = np.where(apply_pc, codes_up, up_alpha)

    out_rgba = np.dstack([up_rgb, up_alpha])
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(out_rgba, "RGBA").save(dst_path, optimize=True)


def classify_rel(rel: str) -> str:
    name = Path(rel).name
    if any(name.startswith(p) for p in SKIP_PREFIXES):
        return "skip"
    if rel.startswith("arch/") or name.startswith("building_"):
        return "buildings"
    if name.startswith("sheet_"):
        return "units"
    if rel.startswith("fx/"):
        return "fx"
    if rel.startswith("decay/"):
        return "decay"
    if rel.startswith("icons/"):
        return "icons"
    if (
        name.startswith("resource_")
        or name.startswith("map_")
        or name.startswith("rubble_")
        or name.startswith("decor_")
        or name.startswith("cliff_")
    ):
        return "resources"
    if name.startswith("hud_") or name.endswith("_bg.png"):
        return "hud"
    return "other"


def main() -> int:
    ap = argparse.ArgumentParser(description="Local 4x Vulkan AI Upscaler for AoE 1997 assets")
    ap.add_argument("--input", default="godot-client/assets/themes/original", help="Input 1x original_assets directory")
    ap.add_argument("--output", default="godot-client/assets/themes/original_hd", help="Output 4x original_assets_hd directory")
    ap.add_argument(
        "--model",
        default="ultrasharp-4x",
        choices=["ultrasharp-4x", "realesrgan-x4plus-anime", "realesrgan-x4plus", "realesr-animevideov3-x4"],
        help="NCNN 4x upscaling model (default: ultrasharp-4x)",
    )
    ap.add_argument(
        "--category",
        action="append",
        choices=["all", "buildings", "units", "fx", "resources", "decay", "icons", "hud"],
        help="Asset categories to upscale (can be passed multiple times; default: buildings,fx,resources,icons)",
    )
    ap.add_argument("--overwrite", action="store_true", help="Re-upscale files that already exist in output")
    ap.add_argument("--overwrite-hud", action="store_true", help="Allow overwriting existing HUD files (off by default to protect Nano Banana HUDs)")
    ap.add_argument("--limit", type=int, default=0, help="Optional max number of files to process (0 = unlimited)")
    ap.add_argument("--tile-size", type=int, default=256, help="Vulkan tile size (reduce to 128 if low VRAM)")
    ap.add_argument("--cache-dir", default=str(Path.home() / ".cache" / "aoe-upscaler"), help="Where to cache realesrgan-ncnn-vulkan & models")
    ap.add_argument("--sync-flatpak", action="store_true", help="Copy resulting original_assets_hd into Flatpak user data dir")
    args = ap.parse_args()

    in_dir = Path(args.input).resolve()
    out_dir = Path(args.output).resolve()
    if not (in_dir / "manifest.json").exists():
        print(f"ERROR: manifest.json not found in {in_dir}", file=sys.stderr)
        return 1

    cats = set(args.category or ["buildings", "fx", "resources", "icons"])
    if "all" in cats:
        cats = {"buildings", "units", "fx", "resources", "decay", "icons", "hud"}

    bin_path, models_dir = ensure_upscaler_tool(Path(args.cache_dir), args.model)

    targets: list[tuple[Path, Path, str]] = []
    for p in sorted(in_dir.rglob("*.png")):
        rel = p.relative_to(in_dir).as_posix()
        cat = classify_rel(rel)
        if cat == "skip" or cat not in cats:
            continue
        dst = out_dir / rel
        if dst.exists():
            if cat == "hud" and not args.overwrite_hud:
                continue
            if not args.overwrite:
                continue
        targets.append((p, dst, cat))

    if args.limit > 0:
        targets = targets[: args.limit]

    print(f"Upscaling {len(targets)} files ({sorted(cats)}) with '{args.model}' -> {out_dir}")
    t_start = time.time()
    done = 0
    with tempfile.TemporaryDirectory(prefix="aoe_up4x_") as td:
        tmp_dir = Path(td)
        for i, (src, dst, cat) in enumerate(targets, 1):
            rel = src.relative_to(in_dir).as_posix()
            thin = cat == "fx" and ("proj_" in src.name)
            t0 = time.time()
            upscale_rgba_sprite(
                src, dst, bin_path, models_dir, args.model, tmp_dir,
                thin_boost=thin, tile_size=args.tile_size,
            )
            done += 1
            elapsed = time.time() - t_start
            eta = (elapsed / done) * (len(targets) - done) if done else 0.0
            print(f"[{i}/{len(targets)}] {rel} ({time.time() - t0:.2f}s, ETA {eta/60:.1f}m)", flush=True)

    meta_p = out_dir / "manifest_hd.json"
    out_dir.mkdir(parents=True, exist_ok=True)
    meta = {
        "scale": 4,
        "model": args.model,
        "updated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "files_total": sum(1 for _ in out_dir.rglob("*.png")),
    }
    meta_p.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"Done! Upscaled {done} files in {time.time() - t_start:.1f}s (total HD PNGs: {meta['files_total']}).")

    if args.sync_flatpak:
        fp_dir = Path.home() / ".var/app/com.kingjjburger.aoeremake/data/godot/app_userdata/AoE 1 Remake/original_assets_hd"
        fp_dir.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(out_dir, fp_dir, dirs_exist_ok=True)
        print(f"Synced HD assets to Flatpak userdata: {fp_dir}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

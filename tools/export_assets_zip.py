#!/usr/bin/env python3
"""Export locally extracted Original 1997 (& optional 4x HD) AoE assets as a ready-to-import ZIP.

Usage:
    python3 tools/export_assets_zip.py
    python3 tools/export_assets_zip.py --output dist/AoE-Original-1997-Assets-Addon.zip
    python3 tools/export_assets_zip.py --no-hd
"""
from __future__ import annotations

import argparse
from pathlib import Path
import shutil
import zipfile

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / "godot-client"
ORIG_SRC = CLIENT / "assets/themes/original"
HD_SRC = CLIENT / "assets/themes/original_hd"
INTRO_VIDEO = CLIENT / "assets/video/intro_original.ogv"
SKIP_SUFFIXES = {".import", ".uid"}
SKIP_NAMES = {".DS_Store", "Thumbs.db"}


def iter_asset_files(src_dir: Path, zip_prefix: str) -> list[tuple[Path, str]]:
    files: list[tuple[Path, str]] = []
    if not src_dir.is_dir():
        return files
    for path in sorted(src_dir.rglob("*")):
        if not path.is_file():
            continue
        if path.suffix in SKIP_SUFFIXES or path.name in SKIP_NAMES:
            continue
        rel = path.relative_to(src_dir).as_posix()
        files.append((path, f"{zip_prefix}/{rel}"))
    return files


def export_assets_zip(
    out_zip: Path,
    include_hd: bool = True,
    copy_dir: Path | None = None,
    compresslevel: int = 2,
) -> tuple[int, int]:
    if not (ORIG_SRC / "manifest.json").is_file():
        raise FileNotFoundError(
            f"Original assets not found at {ORIG_SRC}. Run `python3 tools/extract_original_aoe.py` first."
        )

    entries = iter_asset_files(ORIG_SRC, "original_assets")
    if INTRO_VIDEO.is_file():
        entries.append((INTRO_VIDEO, "original_assets/video/intro_original.ogv"))
    if include_hd and HD_SRC.is_dir():
        entries.extend(iter_asset_files(HD_SRC, "original_assets_hd"))

    out_zip.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(
        out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=compresslevel
    ) as zf:
        for src_path, arcname in entries:
            zf.write(src_path, arcname)

    if copy_dir is not None:
        for src_path, arcname in entries:
            dst = copy_dir / arcname
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src_path, dst)

    return len(entries), out_zip.stat().st_size


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=ROOT / "dist/AoE-Original-1997-Assets-Addon.zip",
        help="Target ZIP path (default: dist/AoE-Original-1997-Assets-Addon.zip)",
    )
    parser.add_argument(
        "--no-hd",
        action="store_true",
        help="Exclude 4x HD assets (original_assets_hd/) from the ZIP",
    )
    parser.add_argument(
        "--copy-to",
        type=Path,
        default=None,
        help="Optional directory to also mirror extracted original_assets/ & original_assets_hd/ folders",
    )
    parser.add_argument(
        "--compresslevel",
        type=int,
        default=2,
        help="ZIP deflate compression level 0..9 (default: 2 for fast Android/desktop unpack)",
    )
    args = parser.parse_args()

    count, size = export_assets_zip(
        args.output,
        include_hd=not args.no_hd,
        copy_dir=args.copy_to,
        compresslevel=args.compresslevel,
    )
    print(f"Exported {count} asset files -> {args.output} ({size / (1024 * 1024):.1f} MB)")


if __name__ == "__main__":
    main()

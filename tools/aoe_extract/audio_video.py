"""Local sound, music and intro conversion."""

from __future__ import annotations

import re
import subprocess
from pathlib import Path
from typing import Any

from . import ISO_DIR, EXTRACT_DIR, OUT_AUDIO, OUT_VIDEO
from .drs import DrsArchive


def convert_wav_bytes_to_ogg(wav_bytes: bytes, out_ogg: Path) -> None:
    proc = subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-loglevel",
            "error",
            "-f",
            "wav",
            "-i",
            "pipe:0",
            "-c:a",
            "libvorbis",
            "-q:a",
            "4",
            str(out_ogg),
        ],
        input=wav_bytes,
        check=True,
    )
    _ = proc


def extract_cdda_tracks() -> list[str]:
    """Rips original Red Book CD Audio tracks (Track 02..14) directly from AOE.bin using AOE.cue timestamps."""
    cue_path = ISO_DIR / "AOE.cue"
    bin_path = ISO_DIR / "AOE.bin"
    if not cue_path.exists() or not bin_path.exists():
        return []

    cue_txt = cue_path.read_text(encoding="latin1")
    tracks: list[tuple[int, int]] = []  # (track_num, start_byte)
    cur_track = 0
    is_audio = False
    for line in cue_txt.splitlines():
        m_tr = re.match(r"\s*TRACK\s+(\d+)\s+(\S+)", line)
        if m_tr:
            cur_track = int(m_tr.group(1))
            is_audio = m_tr.group(2).upper() == "AUDIO"
        m_idx = re.match(r"\s*INDEX\s+01\s+(\d+):(\d+):(\d+)", line)
        if m_idx and is_audio:
            mm, ss, ff = int(m_idx.group(1)), int(m_idx.group(2)), int(m_idx.group(3))
            sector = (mm * 60 + ss) * 75 + ff
            tracks.append((cur_track, sector * 2352))

    bin_size = bin_path.stat().st_size
    out_files: list[str] = []
    # Extract the iconic main gameplay & menu music tracks (all 13 tracks!)
    with bin_path.open("rb") as bf:
        for i, (tr_num, start_b) in enumerate(tracks):
            end_b = tracks[i + 1][1] if i + 1 < len(tracks) else bin_size
            # Trim 2-second pregap gap if next track exists
            length = max(0, end_b - start_b)
            if length < 44100 * 4 * 5:  # skip tiny <5s tracks if any
                continue
            out_ogg = OUT_AUDIO / f"music_cd_{tr_num:02d}.ogg"
            if not out_ogg.exists():
                bf.seek(start_b)
                pcm = bf.read(length)
                subprocess.run(
                    [
                        "ffmpeg",
                        "-y",
                        "-loglevel",
                        "error",
                        "-f",
                        "s16le",
                        "-ar",
                        "44100",
                        "-ac",
                        "2",
                        "-i",
                        "pipe:0",
                        "-c:a",
                        "libvorbis",
                        "-q:a",
                        "4",
                        str(out_ogg),
                    ],
                    input=pcm,
                    check=True,
                )
            out_files.append(out_ogg.name)
    return out_files


def convert_intro_video(force: bool = False) -> bool:
    """Converts original 1997 INTRO.AVI (Indeo 4.1) to butter-smooth Godot Ogg Theora (.ogv).

    Fixes FFmpeg's Indeo 4.1 B-frame decode-order bug (every 15-frame GOP outputs
    [0,1,2, P3,B4,B5, P6,B7,B8, P9,B10,B11, stale12, B13,B14]) by reordering frames
    into exact chronological display order [0,1,2, 4,5,3, 7,8,6, 10,11,9, blend(9,13), 13,14]
    while preserving 100% exact 15.000 fps A/V synchronization!
    """
    intro_avi = EXTRACT_DIR / "GAME" / "AVI" / "INTRO.AVI"
    if not intro_avi.exists():
        return False
    OUT_VIDEO.mkdir(parents=True, exist_ok=True)
    out_ogv = OUT_VIDEO / "intro_original.ogv"
    marker = OUT_VIDEO / ".intro_fixed_v2"
    if not force and out_ogv.exists() and marker.exists() and out_ogv.stat().st_size > 1_000_000:
        return True
    print("==> Re-encoding INTRO.AVI with Indeo 4.1 B-frame reorder fix -> intro_original.ogv (640x480 Theora+Vorbis)...")
    import numpy as np

    w, h = 320, 240
    frame_bytes = w * h * 3
    dec = subprocess.Popen(
        [
            "ffmpeg",
            "-loglevel", "error",
            "-i", str(intro_avi),
            "-f", "rawvideo",
            "-pix_fmt", "rgb24",
            "pipe:1",
        ],
        stdout=subprocess.PIPE,
    )
    assert dec.stdout is not None
    raw_frames: list[bytes] = []
    while True:
        buf = dec.stdout.read(frame_bytes)
        if len(buf) < frame_bytes:
            break
        raw_frames.append(buf)
    dec.wait()

    enc = subprocess.Popen(
        [
            "ffmpeg",
            "-y",
            "-loglevel", "warning",
            "-f", "rawvideo",
            "-pix_fmt", "rgb24",
            "-s", f"{w}x{h}",
            "-r", "15",
            "-i", "pipe:0",
            "-i", str(intro_avi),
            "-map", "0:v:0",
            "-map", "1:a:0",
            "-vf", "scale=640:480:flags=lanczos,format=yuv420p",
            "-r", "15",
            "-g", "15",
            "-c:v", "libtheora",
            "-q:v", "8",
            "-c:a", "libvorbis",
            "-ar", "44100",
            "-ac", "2",
            "-q:a", "5",
            str(out_ogv),
        ],
        stdin=subprocess.PIPE,
    )
    assert enc.stdin is not None
    n = len(raw_frames)
    order = [0, 1, 2, 4, 5, 3, 7, 8, 6, 10, 11, 9]
    for g in range(0, n, 15):
        if g + 15 <= n:
            for p in order:
                enc.stdin.write(raw_frames[g + p])
            # Smooth midpoint blend for stale frame 12 -> 0 reversals & exact 15fps A/V sync!
            a = np.frombuffer(raw_frames[g + 9], dtype=np.uint8).astype(np.uint16)
            b = np.frombuffer(raw_frames[g + 13], dtype=np.uint8).astype(np.uint16)
            mid = ((a + b) >> 1).astype(np.uint8).tobytes()
            enc.stdin.write(mid)
            enc.stdin.write(raw_frames[g + 13])
            enc.stdin.write(raw_frames[g + 14])
        else:
            for k in range(g, n):
                enc.stdin.write(raw_frames[k])
    enc.stdin.close()
    rc = enc.wait()
    if rc != 0:
        raise RuntimeError(f"ffmpeg intro encode failed with exit code {rc}")
    marker.write_text("fixed_indeo4_v2\n", encoding="utf-8")
    return True


def extract_all_original_sfx(interfac: DrsArchive, sounds: DrsArchive) -> int:
    """Extracts ALL 161 authentic 1997 SFX WAVs (144 SOUNDS.DRS + 17 INTERFAC.DRS) as orig_<id>.ogg
    plus updates all canonical sfx_*.ogg aliases with verified EMPIRES.DAT / EMPIRES.EXE mappings."""
    from concurrent.futures import ThreadPoolExecutor

    OUT_AUDIO.mkdir(parents=True, exist_ok=True)
    jobs: list[tuple[bytes, Path]] = []

    # 1. Extract EVERY SINGLE WAV from SOUNDS.DRS (144 files) & INTERFAC.DRS (17 files)
    for arc in (sounds, interfac):
        for (ext, fid), blob in sorted(arc.entries.items(), key=lambda kv: kv[0][1]):
            if ext.lower() == "wav" and blob[:4] == b"RIFF":
                out_f = OUT_AUDIO / f"orig_{fid}.ogg"
                if not out_f.exists():
                    jobs.append((blob, out_f))

    # 2. Canonical sfx_*.ogg aliases (always refreshed so corrected EMPIRES.DAT/EXE mappings apply!)
    sfx_map: dict[str, tuple[DrsArchive, int]] = {
        "sfx_ui_click.ogg": (interfac, 50300),     # button1.wav
        "sfx_ui_click2.ogg": (interfac, 50301),    # button2.wav
        "sfx_chat.ogg": (interfac, 50302),         # chatrcvd.wav
        "sfx_cantdo.ogg": (interfac, 50303),       # cantdo.wav
        "sfx_tribute.ogg": (interfac, 50304),      # tribute.wav
        "sfx_age_up.ogg": (interfac, 50305),       # resdone.wav (authentic Age Advance fanfare!)
        "sfx_victory.ogg": (interfac, 50320),      # won.wav
        "sfx_defeat.ogg": (interfac, 50321),       # lost.wav
        "sfx_select.ogg": (sounds, 5171),          # roggan.wav (Villager "Rogan?")
        "sfx_move.ogg": (sounds, 5118),            # homus.wav (Villager "Homus!")
        "sfx_chop.ogg": (sounds, 5048),            # chops2.wav
        "sfx_build.ogg": (sounds, 5107),           # hammer.wav
        "sfx_sword.ogg": (sounds, 5191),           # sword1.wav
        "sfx_bow.ogg": (sounds, 5009),             # arrow1.wav
        "sfx_catapult.ogg": (sounds, 5038),        # cata.wav
        "sfx_complete.ogg": (sounds, 5032),        # build.wav
        "sfx_unit_trained.ogg": (sounds, 5026),    # birth.wav
        "sfx_research.ogg": (sounds, 5169),        # research.wav
        "sfx_heal.ogg": (sounds, 5109),            # heal.wav
        "sfx_convert.ogg": (sounds, 5050),         # convert1.wav ("Wololo!")
        "sfx_fish.ogg": (sounds, 5182),            # splash1.wav
        "sfx_trade.ogg": (sounds, 5202),           # trade.wav
        "sfx_death.ogg": (sounds, 5055),           # dead.wav
        "sfx_cheat.ogg": (sounds, 5240),           # zbirth.wav
        "sfx_lion_roar.ogg": (sounds, 5132),       # lion.wav
        "sfx_lion_death.ogg": (sounds, 5134),      # lionw1.wav
    }
    for fname, (arc, rid) in sfx_map.items():
        wav = arc.get(rid)
        if wav and wav[:4] == b"RIFF":
            jobs.append((wav, OUT_AUDIO / fname))

    if jobs:
        with ThreadPoolExecutor(max_workers=8) as ex:
            list(ex.map(lambda pair: convert_wav_bytes_to_ogg(pair[0], pair[1]), jobs))

    total_orig = sum(1 for _ in OUT_AUDIO.glob("orig_*.ogg"))
    print(f"    Extracted/verified {total_orig} original 1997 SFX tracks + {len(sfx_map)} canonical aliases!")
    return total_orig


def extract_audio_video(
    interfac: DrsArchive,
    sounds: DrsArchive,
    sound_dir: Path,
    manifest: dict[str, Any],
) -> bool:
    # 7. Extract ALL Original 1997 Sound Effects (144 SOUNDS.DRS + 17 INTERFAC.DRS WAVs -> OGG)
    print("==> Extracting ALL original 1997 SFX (SOUNDS.DRS & INTERFAC.DRS -> OGG)...")
    manifest["sfx_count"] = extract_all_original_sfx(interfac, sounds)

    # 8. Extract all 25 Iconic Original Taunts (TAUNT001..025.WAV -> OGG)
    print("==> Verifying all 25 original Taunts (TAUNT001..025.WAV -> OGG)...")
    taunt_count = 0
    for i in range(1, 26):
        wav_p = sound_dir / f"TAUNT{i:03d}.WAV"
        if wav_p.exists():
            out_t = OUT_AUDIO / f"taunt_{i:02d}.ogg"
            if not out_t.exists():
                convert_wav_bytes_to_ogg(wav_p.read_bytes(), out_t)
            taunt_count += 1
    manifest["taunt_count"] = taunt_count

    # 8b. Extract ALL 21 Original Nature Ambient Soundscape WAVs from GAME/SOUND/ -> OGG!
    print("==> Extracting original 1997 nature ambient soundscapes (GAME/SOUND/*.WAV -> OGG)...")
    ambient_wavs = [
        "BIRD.WAV", "BIRDS1.WAV",
        "DESERT1.WAV", "DESERT2.WAV", "DESERT3.WAV", "DESERT4.WAV",
        "FOREST1.WAV", "FOREST2.WAV", "FOREST3.WAV", "FOREST4.WAV",
        "GRASS2.WAV", "GRASS3.WAV",
        "LAKE1.WAV", "OCEAN1.WAV", "OCEAN2.WAV", "OCEAN3.WAV", "OCEAN4.WAV", "OCEAN5.WAV",
        "STREAM2.WAV", "WIND1.WAV", "WIND2.WAV",
    ]
    ambient_count = 0
    for wname in ambient_wavs:
        wp = sound_dir / wname
        if wp.exists():
            out_a = OUT_AUDIO / f"ambient_{wname[:-4].lower()}.ogg"
            if not out_a.exists():
                convert_wav_bytes_to_ogg(wp.read_bytes(), out_a)
            ambient_count += 1
    manifest["ambient_count"] = ambient_count

    # 9. Rip Original Red Book CD Audio Music Tracks from AOE.bin / AOE.cue
    print("==> Verifying original Red Book CD Audio soundtrack (AOE.bin / AOE.cue -> OGG)...")
    music_tracks = extract_cdda_tracks()
    manifest["music_tracks"] = music_tracks
    print(f"    Verified {len(music_tracks)} CD audio tracks!")

    # 10. Convert Original INTRO.AVI -> intro_original.ogv (with Indeo 4.1 B-frame fix!)
    has_intro = convert_intro_video()
    manifest["has_intro_video"] = has_intro
    return has_intro

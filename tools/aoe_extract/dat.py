"""Read unit animation timing from EMPIRES.DAT."""

from __future__ import annotations

import re
import struct
import zlib

from . import EXTRACT_DIR


def read_animation_timings() -> dict[int, tuple[int, int, int, int, float]]:
    """Classic DAT graphics: SLP -> frames, stored directions, frame_ms, replay_ms, speed_multiplier (F61)."""
    raw = zlib.decompress((EXTRACT_DIR / "GAME/DATA/EMPIRES.DAT").read_bytes(), -15)
    records = {}
    for match in re.finditer(rb"(?=[A-Za-z0-9][A-Za-z0-9_ +\-]*\x00)", raw[:91500]):
        start = match.start()
        if raw[start+20] or raw[start+33]:
            continue
        slp = struct.unpack_from("<i", raw, start+34)[0]
        n, angles, spd_mult, seconds, pause = struct.unpack_from("<hhfff", raw, start+57)
        if 200 <= slp <= 725 and 0 < n <= 100 and angles in (1, 8, 16):
            records[slp] = (
                n,
                angles // 2 + 1,
                round(1000 * seconds),
                round(1000 * pause),
                round(float(spd_mult), 3),
            )
    if records.get(657)[:4] != (15, 5, 70, 0):
        raise ValueError("Unrecognized EMPIRES.DAT graphics table")
    return records

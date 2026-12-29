"""Read DRS archives by table and file identifier."""

from __future__ import annotations

import struct
from pathlib import Path


# ---------------------------------------------------------------------------
# DRS Archive Reader (AoE 1 VER 1.00)
# ---------------------------------------------------------------------------

class DrsArchive:
    def __init__(self, path: Path) -> None:
        self.data = path.read_bytes()
        num_tables, _ = struct.unpack_from("<II", self.data, 56)
        self.entries: dict[tuple[str, int], bytes] = {}
        self.by_id: dict[int, tuple[str, bytes]] = {}
        pos = 64
        for _ in range(num_tables):
            ext = self.data[pos : pos + 4][::-1].decode("latin1").strip("\x00 ")
            toff, tcnt = struct.unpack_from("<II", self.data, pos + 4)
            pos += 12
            for i in range(tcnt):
                fid, foff, fsz = struct.unpack_from("<III", self.data, toff + i * 12)
                blob = self.data[foff : foff + fsz]
                self.entries[(ext, fid)] = blob
                self.by_id[fid] = (ext, blob)

    def get(self, fid: int) -> bytes | None:
        hit = self.by_id.get(fid)
        return hit[1] if hit else None

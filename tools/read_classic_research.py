"""Read the research table of the local German 1997 VER 3.7 CD. No game files are distributed."""
from pathlib import Path
import struct
import zlib

ROOT = Path(__file__).resolve().parents[1]
RECORD = struct.Struct("<4h" + "hhB" * 3 + "8hbiiiH")


def read_table():
    raw = zlib.decompress((ROOT / "assets/original/cd_extract/GAME/DATA/EMPIRES.DAT").read_bytes(), -15)
    if not raw.startswith(b"VER 3.7"):
        raise ValueError("Expected EMPIRES.DAT VER 3.7")
    pos = raw.rindex(b"\x05\x00Dock\x00") + 2 - RECORD.size
    count, = struct.unpack_from("<H", raw, pos - 2)
    result = {}
    for idx in range(count):
        fields = RECORD.unpack_from(raw, pos)
        pos += RECORD.size
        name = raw[pos:pos + fields[-1]].rstrip(b"\0").decode("latin1")
        pos += fields[-1]
        cost = [0] * 4
        for offset in (4, 7, 10):
            kind, amount, paid = fields[offset:offset + 3]
            if paid:
                cost[kind] = amount
        result[idx] = dict(name=name, requires=[x for x in fields[:4] if x >= 0],
                           minimum=fields[13], building=fields[14], seconds=fields[17],
                           icon=fields[20], cost=[cost[0], cost[1], cost[3], cost[2]])
    if pos != len(raw) or count != 118:
        raise ValueError("Unexpected research table layout")
    return result


# Indexed by the public TechId. Zero identifies additions absent from the CD.
TECH_IDS = (
    46, 40, 47, 0, 107, 81, 108, 109, 15, 13, 112, 0, 51, 52, 43,
    48, 117, 28, 31, 32, 30, 2, 14, 35, 114, 21, 19, 12, 56, 65,
    66, 77, 71, 78, 0, 0, 73, 79, 36, 27, 38, 4, 6, 8, 25,
    22, 24, 18, 20, 23, 0, 34, 37, 106, 113, 111, 0, 80, 110, 0,
    11, 16, 41, 42, 44, 45, 49, 50, 63, 64, 57, 54, 5, 7, 9,
)
HOSTS = {0: "Academy", 12: "Barracks", 45: "Dock", 49: "SiegeWorkshop",
         68: "Granary", 82: "GovernmentCenter", 84: "Market", 87: "ArcheryRange",
         101: "Stable", 103: "StoragePit", 104: "Temple", 109: "TownCenter"}


def check_hud(table, rows):
    """Compare actual costs, duration, host and frame exposed by the Rust bridge."""
    expected = {i for i, t in table.items() if t["building"] >= 0 and t["seconds"] > 0}
    names = {TECH_IDS[r["index"]]: r["name"] for r in rows if r["index"] >= 0 and TECH_IDS[r["index"]]}
    markers = {0: "Dock", 10: "Granary", 17: "Temple", 26: "Market", 33: "GovernmentCenter",
               39: "StoragePit", 53: "SiegeWorkshop", 55: "ArcheryRange", 62: "Barracks",
               67: "Stable", 72: "Academy"}
    ages = {100: "Stone", 101: "Tool", 102: "Bronze", 103: "Iron"}
    seen = set()
    for row in rows:
        idx = row["index"]
        key = TECH_IDS[idx] if idx >= 0 else {"Stone": 101, "Tool": 102, "Bronze": 103}[row["age"]]
        if not key:
            continue
        t = table[key]
        actual = ([row["cost"][k] for k in ("food", "wood", "gold", "stone")],
                  row["seconds"], row["building"], row["icon"])
        wanted = (t["cost"], t["seconds"], HOSTS[t["building"]], f"tech_{t['icon']}")
        if actual != wanted or key in seen:
            raise ValueError(f"{key} {t['name']} / {row['name']} — {actual} vs {wanted}")
        # Smoke dump is taken in Stone Age, with no technologies unlocked.
        if set(row["missing"]) != {names[i] for i in t["requires"] if i in names}:
            raise ValueError(f"{t['name']} prerequisite research")
        if any(ages[i] != row["age"] for i in t["requires"] if i in ages):
            raise ValueError(f"{t['name']} prerequisite age")
        if idx < 0:
            group, = (table[i] for i in t["requires"] if i in (74, 75, 76))
            if group["minimum"] != 2 or set(row["choices"]) != {markers[i] for i in group["requires"]}:
                raise ValueError(f"{t['name']} prerequisite buildings")
        seen.add(key)
    if seen != expected:
        raise ValueError(f"Unmatched records {seen ^ expected}")
    print(f"{len(seen)} timed research entries match the CD.")


if __name__ == "__main__":
    import argparse
    import json
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-hud", type=Path, help="JSON from smoke_research.gd --dump-production")
    args = parser.parse_args()
    if args.check_hud:
        check_hud(read_table(), json.loads(args.check_hud.read_text()))
    else:
        print(json.dumps(read_table(), indent=2))

"""List the game's built-in sound names and numbers, from the client's local cache.

Usage (from anywhere; reads the cache read-only, writes only the CSV):
    python -I tools/sound_names.py out.csv [path\\to\\js5-67.jcache]

The default cache path is the beta client's. The CSV (id,name) is Jagex data:
keep it out of the repo. See tools/README.md, "Game sound IDs", for the format.
"""

import csv
import sqlite3
import struct
import sys
import zlib

DEFAULT_CACHE = r"C:\ProgramData\Jagex\RuneScape-BETA\js5-67.jcache"
SOUND_ENTRY = 64  # id.Sound.assetTypeID
NO_NAME = 0xFFFFFFFF


def read_entry(cache_path, key):
    db = sqlite3.connect(f"file:{cache_path}?mode=ro", uri=True)
    try:
        row = db.execute("SELECT DATA FROM cache WHERE KEY = ?", (key,)).fetchone()
    finally:
        db.close()
    if row is None:
        sys.exit(f"no entry {key} in {cache_path}")
    data = row[0]
    if data[:3] != b"ZLB":
        sys.exit(f"entry {key}: expected a ZLB (zlib) container, got {data[:4]!r}")
    return zlib.decompress(data[8:])  # "ZLB", version byte, 4-byte unpacked size


def decode(table):
    version, count = struct.unpack(">II", table[:8])
    if version != 1:
        sys.exit(f"unknown name table version {version}")
    # 8-byte header, then one 4-byte string offset per sound number 0..count-1
    # (NO_NAME for numbers without one; sound 0 has none), then the NUL-terminated
    # names. Checked in the client: id.Sound.ARCH_INFO_POPUP == 48145, its row here.
    pool = 8 + 4 * count
    offsets = struct.unpack(f">{count}I", table[8:pool])
    # The first name in the pool starts at offset 0 and ends where the next one
    # (the next-smallest offset, whichever sound number it belongs to) starts.
    named = sorted(set(o for o in offsets if o != NO_NAME))
    if not named or named[0] != 0 or (
        len(named) > 1 and table.index(b"\0", pool) + 1 - pool != named[1]
    ):
        sys.exit("offset table and name pool don't line up; the format changed")
    rows = []
    for number, offset in enumerate(offsets):
        if offset == NO_NAME:
            continue
        start = pool + offset
        rows.append((number, table[start:table.index(b"\0", start)].decode("latin-1")))
    return rows


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    cache_path = sys.argv[2] if len(sys.argv) > 2 else DEFAULT_CACHE
    rows = decode(read_entry(cache_path, SOUND_ENTRY))
    with open(sys.argv[1], "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["id", "name"])
        writer.writerows(rows)
    print(f"{len(rows)} sound names written to {sys.argv[1]}")


if __name__ == "__main__":
    main()

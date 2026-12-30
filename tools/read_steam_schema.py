"""Print the stats and achievements in the local Steam schema (read-only).

Usage: python -I read_steam_schema.py <UserGameStatsSchema_APPID.bin>
"""
import struct
import sys
from pathlib import Path


def read(b, p=0):
    out = {}
    while p < len(b):
        t = b[p]; p += 1
        if t == 8:
            break
        f = b.index(0, p); k = b[p:f].decode("utf-8", "replace"); p = f + 1
        if t == 0:
            out[k], p = read(b, p)
        elif t == 1:
            f = b.index(0, p); out[k] = b[p:f].decode("utf-8", "replace"); p = f + 1
        elif t in (2, 3):
            out[k] = struct.unpack_from("<i" if t == 2 else "<f", b, p)[0]; p += 4
        elif t == 7:
            out[k] = struct.unpack_from("<Q", b, p)[0]; p += 8
        else:
            raise ValueError(f"type {t} at {p}")
    return out, p


root = read(Path(sys.argv[1]).read_bytes())[0]
app = next(iter(root.values()))
for sid, s in app["stats"].items():
    if "bits" in s:
        print(f"\n[group {sid}]", {k: v for k, v in s.items() if k != "bits"})
        for b in s["bits"].values():
            d = b.get("display", {})
            def en(x):
                return x.get("english", "") if isinstance(x, dict) else x
            extra = {k: v for k, v in b.items() if k not in ("name", "display", "bit")}
            print(f"{b['name']} | {en(d.get('name', ''))} | {en(d.get('desc', ''))} | {extra}")
    else:
        print(sid, s)

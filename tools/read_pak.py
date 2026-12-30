"""List and read files inside the game's .pak archives (UE4, version 11). Read-only.

Usage: python read_pak.py <Paks folder> [regular expression]
Oodle needs an oo2core DLL you already have, given in the OODLE_DLL variable.
"""
import ctypes
import os
import re
import struct
import sys
import zlib
from pathlib import Path

MAGIC = struct.pack("<I", 0x5A6F12E1)
_oodle = None


class Reader:
    def __init__(self, data):
        self.d, self.p = data, 0

    def num(self, fmt):
        v = struct.unpack_from("<" + fmt, self.d, self.p)[0]
        self.p += struct.calcsize("<" + fmt)
        return v

    def text(self):
        n = self.num("i")
        size = n if n >= 0 else -2 * n
        b = self.d[self.p:self.p + size]
        self.p += size
        return b.decode("utf-8" if n >= 0 else "utf-16le").rstrip("\0")


def decompress(method, data, length):
    global _oodle
    if method == "Zlib":
        return zlib.decompress(data)
    if method != "Oodle":
        raise ValueError(f"unknown compression: {method}")
    if _oodle is None:
        _oodle = ctypes.WinDLL(os.environ["OODLE_DLL"]).OodleLZ_Decompress
        _oodle.restype = ctypes.c_ssize_t
        _oodle.argtypes = ([ctypes.c_char_p, ctypes.c_ssize_t, ctypes.c_void_p, ctypes.c_ssize_t]
                           + [ctypes.c_int] * 3 + [ctypes.c_void_p, ctypes.c_ssize_t]
                           + [ctypes.c_void_p] * 3 + [ctypes.c_ssize_t, ctypes.c_int])
    out = ctypes.create_string_buffer(length + 64)
    n = _oodle(data, len(data), out, length, 1, 0, 0, None, 0, None, None, None, 0, 3)
    if n != length:
        raise ValueError("Oodle decompression failed")
    return out.raw[:length]


class Pak:
    def __init__(self, path):
        self.path = Path(path)
        with open(path, "rb") as f:
            f.seek(-300, 2)
            footer = f.read()
            k = footer.rfind(MAGIC)
            version, offset, size = struct.unpack_from("<IQQ", footer, k + 4)
            if k < 0 or version != 11 or footer[k - 1]:
                raise ValueError(f"{path}: unsupported version or encrypted index")
            names = footer[k + 44:]
            self.methods = [None] + [names[i:i + 32].rstrip(b"\0").decode()
                                     for i in range(0, len(names) - 31, 32)]
            f.seek(offset)
            r = Reader(f.read(size))
            self.root = r.text()
            r.num("i"), r.num("Q")
            if r.num("i"):
                r.p += 36
            if not r.num("i"):
                raise ValueError("no directory index")
            dir_offset, dir_size = r.num("q"), r.num("q")
            r.p += 20
            n = r.num("i")
            self.encoded = r.d[r.p:r.p + n]
            f.seek(dir_offset)
            r = Reader(f.read(dir_size))
        base = self.root.replace("../../../", "", 1)
        self.files = {}
        for _ in range(r.num("i")):
            folder = r.text()
            for _ in range(r.num("i")):
                name = r.text()
                self.files[(base + folder).replace("//", "/").lstrip("/") + name] = r.num("i")

    def _entry(self, name):
        r = Reader(self.encoded)
        r.p = self.files[name]
        if r.p < 0:
            raise ValueError("entry is not encoded")
        bits = r.num("I")
        block = r.num("I") if bits & 0x3F == 0x3F else (bits & 0x3F) << 11
        block_count, method = bits >> 6 & 0xFFFF, self.methods[bits >> 23 & 0x3F]
        offset = r.num("I" if bits >> 31 & 1 else "Q")
        total = r.num("I" if bits >> 30 & 1 else "Q")
        size = r.num("I" if bits >> 29 & 1 else "Q") if method else total
        if bits >> 22 & 1:
            raise ValueError("encrypted file")
        blocks = [size] if block_count == 1 else [r.num("I") for _ in range(block_count)]
        return offset, total, size, method, block, blocks

    def length(self, name):
        return self._entry(name)[1]

    def read(self, name):
        offset, total, size, method, block, blocks = self._entry(name)
        with open(self.path, "rb") as f:
            f.seek(offset + 53 + (4 + 16 * len(blocks) if method else 0))
            if not method:
                return f.read(total)
            parts, left = [], total
            for b in blocks:
                n = min(left, block or total)
                parts.append(decompress(method, f.read(b), n))
                left -= n
        return b"".join(parts)


def open_all(folder):
    return [Pak(p) for p in sorted(Path(folder).glob("*.pak"))]


if __name__ == "__main__":
    pattern = re.compile(sys.argv[2] if len(sys.argv) > 2 else ".", re.I)
    for pak in open_all(sys.argv[1]):
        for name in sorted(pak.files):
            if pattern.search(name):
                print(pak.length(name), name)

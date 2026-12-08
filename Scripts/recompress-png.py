#!/usr/bin/env python3
"""Lossless PNG shrink (Audit 46, size item 2): re-deflates the IDAT stream at zlib level 9
and writes it back only when smaller. Every other chunk (palette, gamma, colour profile, text)
stays byte for byte, and the decompressed image data is checked to be identical before a file
is replaced. Usage: recompress-png.py <dir-or-file>... [--dry-run]"""
import os, struct, sys, zlib

SIG = b"\x89PNG\r\n\x1a\n"

def chunks(data):
    pos = 8
    while pos < len(data):
        n, = struct.unpack(">I", data[pos:pos + 4])
        yield data[pos + 4:pos + 8], data[pos + 8:pos + 8 + n]
        pos += 12 + n

def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

def shrink(data):
    """The smaller file, or None when the file is no PNG or nothing is gained."""
    if not data.startswith(SIG):
        return None
    parts = list(chunks(data))
    idat = b"".join(b for k, b in parts if k == b"IDAT")
    raw = zlib.decompress(idat)
    def deflate(strategy):
        c = zlib.compressobj(9, zlib.DEFLATED, 15, 9, strategy)
        return c.compress(raw) + c.flush()
    best = min((deflate(s) for s in (zlib.Z_DEFAULT_STRATEGY, zlib.Z_FILTERED)), key=len)
    if len(best) >= len(idat):
        return None
    out, wrote = [SIG], False
    for k, b in parts:
        if k == b"IDAT":
            if not wrote:
                out.append(chunk(b"IDAT", best)); wrote = True
        else:
            out.append(chunk(k, b))
    new = b"".join(out)
    assert zlib.decompress(b"".join(b for k, b in chunks(new) if k == b"IDAT")) == raw
    assert [(k, b) for k, b in chunks(new) if k != b"IDAT"] == [(k, b) for k, b in parts if k != b"IDAT"]
    return new if len(new) < len(data) else None

def main(args):
    dry = "--dry-run" in args
    files, saved = 0, 0
    for root in (a for a in args if a != "--dry-run"):
        walk = [(os.path.dirname(root), [], [os.path.basename(root)])] if os.path.isfile(root) else os.walk(root)
        for d, _, names in walk:
            for name in names:
                if not name.lower().endswith(".png"):
                    continue
                path = os.path.join(d, name)
                data = open(path, "rb").read()
                try:
                    new = shrink(data)
                except (zlib.error, struct.error):
                    continue
                if new:
                    files += 1; saved += len(data) - len(new)
                    if not dry:
                        open(path, "wb").write(new)
    print(f"{files} files, {saved / 1048576:.2f} MiB saved{' (dry run)' if dry else ''}")

if __name__ == "__main__":
    main(sys.argv[1:])

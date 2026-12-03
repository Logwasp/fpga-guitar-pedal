#!/usr/bin/env python3
"""Convert a frame dump from tb_waveform_display to a PNG image.

Usage:
    python3 scripts/frame_to_png.py IN.txt OUT.png

Each line of IN.txt is one row of pixels, each pixel 3 hex digits: the 4-bit
red, green, and blue values sent to the VGA pins. Each 4-bit value v becomes
the 8-bit value v * 17, which is about what the Basys 3 resistor DAC gives.
Uses only the standard library.
"""
import struct
import sys
import zlib


def chunk(kind, data):
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with open(sys.argv[1]) as f:
        rows = [line.strip() for line in f if line.strip()]
    width = len(rows[0]) // 3
    if any(len(r) != 3 * width for r in rows):
        sys.exit(f"{sys.argv[1]}: rows have different lengths")

    raw = bytearray()
    for r in rows:
        raw.append(0)                      # filter type: none
        for i in range(0, len(r), 3):
            raw += bytes(17 * int(ch, 16) for ch in r[i:i + 3])

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, len(rows), 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(sys.argv[2], "wb") as f:
        f.write(png)
    print(f"{sys.argv[2]}: {width} x {len(rows)}")


if __name__ == "__main__":
    main()

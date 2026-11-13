#!/usr/bin/env python3
"""Write one channel of a 24-bit PCM WAV file as hex words for $readmemh.

Usage:
    python3 scripts/wav_to_hex.py IN.wav OUT.hex START_SECONDS DURATION_SECONDS [CHANNEL]

CHANNEL is 0 for left (default) or 1 for right. Each output line is one
24-bit two's complement sample as 6 hex digits. Prints the sample count and
the peak level of the segment.
"""
import math
import sys
import wave


def main():
    if len(sys.argv) not in (5, 6):
        sys.exit(__doc__)
    src, dst = sys.argv[1], sys.argv[2]
    start_s, dur_s = float(sys.argv[3]), float(sys.argv[4])
    channel = int(sys.argv[5]) if len(sys.argv) == 6 else 0

    with wave.open(src, "rb") as w:
        if w.getsampwidth() != 3:
            sys.exit(f"{src}: expected 24-bit samples, got {8 * w.getsampwidth()}-bit")
        if w.getframerate() != 44100:
            sys.exit(f"{src}: expected 44100 Hz, got {w.getframerate()}")
        nch = w.getnchannels()
        if channel >= nch:
            sys.exit(f"{src}: channel {channel} requested, file has {nch}")
        start = int(round(start_s * 44100))
        count = int(round(dur_s * 44100))
        if start + count > w.getnframes():
            sys.exit(f"{src}: segment runs past the end ({w.getnframes()} frames)")
        w.setpos(start)
        raw = w.readframes(count)

    frame_bytes = 3 * nch
    peak = 0
    with open(dst, "w") as f:
        for i in range(count):
            b = raw[i * frame_bytes + 3 * channel: i * frame_bytes + 3 * channel + 3]
            v = int.from_bytes(b, "little", signed=True)
            peak = max(peak, abs(v))
            f.write(f"{v & 0xFFFFFF:06x}\n")

    peak_db = 20 * math.log10(peak / 8388607) if peak else float("-inf")
    print(f"{dst}: {count} samples from {start_s:.3f} s, peak {peak} ({peak_db:.2f} dBFS)")


if __name__ == "__main__":
    main()

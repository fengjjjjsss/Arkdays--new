"""Synthesise the looping tinnitus tone of the floor five finale (no third-party audio).

Two high sine tones with a slow wobble; every component completes whole cycles in the loop, so it loops seamlessly.
Run: python _tools/assets/build_finale_tinnitus.py
"""
from math import pi, sin
from pathlib import Path
import struct
import wave

ROOT = Path(__file__).resolve().parents[2]
TARGET = ROOT / "resources" / "audio" / "finale_tinnitus.wav"
RATE = 44100
SECONDS = 2
TONES = ((6200, 0.62), (6900, 0.26), (3100, 0.12))  # Hz and share of the mix.
WOBBLE_HZ = 3  # Slow amplitude wobble.
WOBBLE_DEPTH = 0.12
PEAK = 0.85


def main():
    frames = bytearray()
    for index in range(RATE * SECONDS):
        t = index / RATE
        value = sum(share * sin(2.0 * pi * hz * t) for hz, share in TONES)
        value *= 1.0 - WOBBLE_DEPTH * (0.5 + 0.5 * sin(2.0 * pi * WOBBLE_HZ * t))
        frames += struct.pack("<h", int(value * PEAK * 32767))
    with wave.open(str(TARGET), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(bytes(frames))
    print("wrote", TARGET, RATE * SECONDS, "frames")


if __name__ == "__main__":
    main()

"""Render the workshop's scalable Slate brushes, at two samples per design unit."""
from pathlib import Path
import math
import struct
import zlib

OUT = Path(__file__).resolve().parents[1] / "mods" / "SynthesisAssist" / "Scripts"


def chunk(name, data):
    return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name+data))


def mix(a, b, t):
    return tuple(x+(y-x)*t for x, y in zip(a, b))


def clamp(x):
    return min(1, max(0, x))


def brush(w, h, r, left, right, bottom, rim):
    pixels = bytearray()
    for j in range(h*2):
        pixels.append(0)
        for i in range(w*2):
            x, y = (i+.5)/2, (j+.5)/2
            dx, dy = abs(x-w/2)-w/2+r, abs(y-h/2)-h/2+r
            depth = r-math.hypot(max(0, dx), max(0, dy))-min(0, max(dx, dy))
            u, v = x/w, y/h
            face = mix(mix(left, right, u), bottom, v*.84)
            sheen = .077*math.exp(-y/3)+.045*math.exp(-((u+v*.65-.23)**2)*11)
            face = mix(face, (235, 255, 255, 255), sheen)
            strength = clamp(1.35-depth)*rim*(.42+.38*(1-v)+.2*math.cos(6*u-2*v))
            rgba = list(mix(face, (209, 247, 255, 255), strength))
            rgba[3] *= clamp(.5+2*depth)
            pixels.extend(map(round, rgba))
    header = struct.pack(">2I5B", w*2, h*2, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR", header)+chunk(b"IDAT", zlib.compress(pixels, 9))+chunk(b"IEND", b"")


def assets():
    return {
        "glass_panel": brush(240, 140, 19, (27, 36, 63, 242), (20, 62, 76, 238), (10, 26, 46, 243), .54),
        "chip_idle": brush(88, 32, 10, (36, 55, 78, 214), (31, 61, 78, 213), (22, 43, 61, 210), .31),
        "chip_active": brush(88, 32, 10, (151, 249, 216, 255), (145, 219, 255, 255), (111, 218, 229, 255), .89),
        "glass_row": brush(88, 32, 7, (19, 37, 61, 180), (15, 46, 60, 155), (14, 35, 56, 164), .1),
        "glass_selected": brush(88, 32, 8, (26, 95, 103, 235), (29, 81, 112, 224), (18, 65, 83, 226), .48),
    }


if __name__ == "__main__":
    for name, data in assets().items():
        (OUT / (name+".png")).write_bytes(data)

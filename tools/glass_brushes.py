"""Build the workshop's full-bleed glass fills and winged crest.

All artwork is procedural. Run with stock Python, outside the game.
"""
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


def png(w, h, pixels):
    header = struct.pack(">2I5B", w, h, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR", header)+chunk(b"IDAT", zlib.compress(pixels, 9))+chunk(b"IEND", b"")


def pane(u, v):
    # Navy, with a cool key light, a faint diagonal reflection and sea glass
    # on the lower right. Leave the scene blur to Slate's single backdrop.
    c = mix((16, 38, 71, 206), (15, 28, 63, 213), clamp(.9*u+.46*v))
    c = mix(c, (63, 110, 141, 210), math.exp(-6*u*u-4*v*v)*.60)
    c = mix(c, (64, 73, 129, 211), math.exp(-7*(1-u)**2-4*v*v)*.46)
    c = mix(c, (26, 96, 107, 204), math.exp(-5*(1-u)**2-4*(1-v)**2)*.70)
    d = u+.37*v
    return mix(c, (158, 213, 246, 216), (.127-.144*d)*clamp((.46-d)*90))


def brush(w, h, top, bottom, *, shell=False, stripe=False, warm=False, tab=False):
    # Keep all four corners painted. RoundedBox handles clipping and the rim
    # after layout, including narrow buttons and full-width status bands.
    pixels = bytearray()
    light = (255, 253, 218, 255) if warm else (209, 249, 255, 255)
    for j in range(h*2):
        pixels.append(0)
        y = (j+.5)/2
        v = y/h
        for i in range(w*2):
            x = (i+.5)/2
            u = x/w
            if shell:
                c = pane(u, v)
                glint = math.exp(-((u-.224)/.071)**2)
                gloss = .44*math.exp(-x/.57)+(.38+.52*glint)*math.exp(-y/.75)
            else:
                c = mix(top, bottom, .74*v+.26*u)
                gloss = .19*math.exp(-y/1.1)+.025*math.exp(-9*(u+.6*v-.2)**2)
            c = mix(c, light, gloss)
            if tab:
                # The centre of the indicator stretches with the selected tab.
                tip = math.exp(-((u-.5)/.15)**2)
                glow = tip * math.exp(-max(0, h-y-1)/4)
                c = mix(c, (255, 222, 139, 255), clamp(glow * (1.78 if y>h-2.2 else .25)))
            if stripe:
                # Narrow mint rail on the current row, including pad focus.
                distance = math.hypot(4*x, max(abs(y-h/2)-.30*h, 0))
                c = mix(c, (131, 255, 233, 255), max(.22*math.exp(-distance/5), clamp(3.45-distance)))
            pixels.extend(round(channel) for channel in c[:3])
            pixels.append(round(c[3]))
    return png(w*2, h*2, pixels)


def crest():
    """Rasterize the workshop emblem in its 112 x 88 design space.

    Draw at 6x and average 3x3 samples with straight alpha for clear edges.
    """
    scale = 6
    w, h = 112*scale, 88*scale
    canvas = [[None]*w for _ in range(h)]
    gold = ((0, (255, 245, 196)), (.37, (255, 222, 135)),
            (.75, (198, 139, 67)), (1, (255, 240, 172)))

    def metal(v):
        for (a, c), (b, d) in zip(gold, gold[1:]):
            if v <= b:
                return tuple(round(z) for z in mix(c, d, (v-a)/(b-a)))
        return gold[-1][1]

    def polygon(points, color=metal):
        edges = list(zip(points, points[1:]+points[:1]))
        lo, hi = min(y for x, y in points), max(y for x, y in points)
        for j in range(math.ceil(lo*scale-.5), math.ceil(hi*scale-.5)):
            y = (j+.5)/scale
            spans = sorted(x1+(y-y1)*(x2-x1)/(y2-y1) for (x1, y1), (x2, y2) in edges
                           if (y1 > y) != (y2 > y))
            ink = color((y-lo)/(hi-lo)) if callable(color) else color
            for start, end in zip(spans[::2], spans[1::2]):
                a, b = math.ceil(start*scale-.5), math.ceil(end*scale-.5)
                canvas[j][a:b] = [ink]*(b-a)

    def circle(r, color=metal):
        polygon([(56+r*math.cos(i*math.pi/72), 42+r*math.sin(i*math.pi/72)) for i in range(144)], color)

    # Gold feathers, crown and the dark recessed enamel behind the crystal.
    for sign in (1, -1):
        polygon([(56+sign*(x-56), y) for x, y in [
            (48, 38), (39, 32), (27, 26), (15, 22), (1, 20),
            (7, 26), (15, 31), (31, 36), (12, 34), (18, 39),
            (26, 42), (38, 44), (26, 46), (32, 48), (39, 49), (51, 45)]])
        polygon([(56-24*sign, 39), (56-47*sign, 24), (56-20*sign, 34)], (255, 255, 213))
    polygon([(56, 1), (63, 17), (72, 11), (67, 26), (45, 26), (40, 11), (49, 17)])
    polygon([(38, 58), (74, 58), (56, 85)])
    circle(27.75)
    circle(25.25, (11, 32, 55))
    circle(23, (222, 159, 73))
    circle(22, (18, 96, 120))
    polygon([(56, 12), (65, 32), (80, 41), (66, 51), (56, 76), (46, 51), (32, 41), (47, 32)])
    polygon([(56, 19), (61, 34), (74, 41), (62, 48), (56, 67), (50, 48), (38, 41), (51, 34)], (17, 184, 197))
    polygon([(56, 19), (50, 35), (38, 41), (56, 41)], (127, 255, 242))
    polygon([(56, 41), (56, 67), (62, 48), (74, 41)], (127, 255, 242))
    polygon([(56, 25), (53, 37), (43, 41), (53, 44), (56, 58), (59, 44), (69, 41), (59, 37)], (255, 253, 236))
    pixels = bytearray()
    for j in range(0, h, 3):
        pixels.append(0)
        for i in range(0, w, 3):
            block = [c for row in canvas[j:j+3] for c in row[i:i+3] if c]
            if block:
                pixels.extend(round(sum(channel)/len(block)) for channel in zip(*block))
                pixels.append(round(255*len(block)/9))
            else:
                pixels.extend((0, 0, 0, 0))
    return png(w//3, h//3, pixels)


def assets():
    return {
        "glass_panel": brush(240, 140, None, None, shell=True),
        "glass_night": brush(164, 102, (13, 41, 74, 156), (5, 24, 49, 185)),
        "glass_cream": brush(164, 102, (255, 254, 249, 255), (255, 244, 218, 255), warm=True),
        "glass_strip": brush(112, 40, (8, 30, 58, 142), (3, 21, 47, 155)),
        "glass_metrics": brush(112, 40, (130, 174, 212, 39), (166, 200, 231, 15)),
        "chip_idle": brush(88, 32, (65, 93, 124, 199), (32, 58, 87, 186)),
        "chip_active": brush(88, 32, (164, 255, 236, 255), (92, 218, 199, 255)),
        "glass_tab": brush(88, 32, (111, 159, 196, 76), (144, 187, 204, 66), tab=True),
        "chip_facet": brush(88, 32, (21, 94, 109, 154), (15, 65, 81, 152)),
        "chip_parchment": brush(88, 32, (255, 251, 230, 255), (255, 230, 176, 255), warm=True),
        "chip_gold": brush(88, 32, (255, 241, 190, 255), (255, 199, 96, 255), warm=True),
        "chip_danger": brush(88, 32, (177, 64, 54, 255), (128, 34, 37, 255), warm=True),
        "glass_row": brush(88, 32, (18, 42, 73, 180), (11, 32, 63, 151)),
        "glass_selected": brush(88, 32, (24, 97, 106, 225), (14, 55, 78, 221), stripe=True),
        "glass_crest": crest(),
    }


if __name__ == "__main__":
    for name, data in assets().items():
        (OUT / (name+".png")).write_bytes(data)

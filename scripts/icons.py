"""Build LootFlow's icon sheet and standalone minimap mark."""
import math
import re
import struct
import xml.etree.ElementTree as ET
from pathlib import Path


def outline(path):
    """Flatten the logo's simple closed paths, in its 100-unit viewBox."""
    data = path.attrib["d"]
    if not re.fullmatch(r"M[0-9 .LCQ]+Z", data):
        raise ValueError("Brilliant requires absolute M/L/Q/C paths")
    tokens = iter(re.findall(r"[LQC]|[0-9.]+", data[1:-1]))
    points = [complex(float(next(tokens)), float(next(tokens)))]
    for token in tokens:
        if token in ("Q", "C"):
            controls = [points[-1]] + [complex(float(next(tokens)), float(next(tokens)))
                                       for _ in range(2 if token == "Q" else 3)]
            for step in range(1, 33):
                t = step / 32
                curve = controls
                while len(curve) > 1:
                    curve = [a*(1-t) + b*t for a, b in zip(curve, curve[1:])]
                points.append(curve[0])
        else:
            x = next(tokens) if token == "L" else token
            points.append(complex(float(x), float(next(tokens))))
    return points + [points[0]]


def brilliant(size=32):
    """Rasterize the original silhouette in straight-alpha BGRA for the TGA."""
    mint = (208, 222, 148)
    gold = (114, 202, 255)
    master = Path(__file__).resolve().parents[1] / "brand/Brilliant.svg"
    paths = ET.parse(master).findall("{http://www.w3.org/2000/svg}path")
    samples = size * 8
    scale = samples / 100
    mask = [bytearray(samples) for _ in range(samples)]
    for path in paths:
        ink = 2 if path.attrib["fill"] == "#ffca72" else 1
        points = outline(path)
        edges = [(a*scale, b*scale) for a, b in zip(points, points[1:])]
        for i, row in enumerate(mask):
            y = i + .5
            xs = sorted(math.ceil(a.real + (y-a.imag)*(b.real-a.real)/(b.imag-a.imag) - .5)
                        for a, b in edges if (a.imag > y) != (b.imag > y))
            for left, right in zip(xs[::2], xs[1::2]):
                row[left:right] = bytes([ink]) * (right-left)

    def pixel(x, y):
        area = b"".join(row[x:x+8] for row in mask[y:y+8])
        covered = 64 - area.count(0)
        # Opacity depends only on the union of paths. Average the colours
        # of covered samples so translucent edges retain their full colour.
        blend = area.count(2) / covered if covered else 0
        bgr = tuple(round(m + (g-m)*blend) for m, g in zip(mint, gold))
        return (*bgr, round(covered*255/64))

    return [[pixel(x, y) for x in range(0, samples, 8)] for y in range(0, samples, 8)]


def stroke(*points, width=1.9):
    def covers(x, y):
        for (a, b), (c, d) in zip(points, points[1:]):
            u, v = c - a, d - b
            t = min(1, max(0, ((x-a)*u + (y-b)*v) / (u*u + v*v)))
            if (x-a-t*u)**2 + (y-b-t*v)**2 <= (width/2)**2:
                return True
        return False
    return covers


def sheet():
    # Each tile uses a 24-unit design grid with a transparent gutter.
    shapes = [
        [],  # Tile zero uses the official vector logo.
        [stroke((4,7),(20,7)), stroke((4,17),(20,17)),
         stroke((9,4),(9,10),width=3), stroke((15,14),(15,20),width=3)],
        [stroke((5,12),(19,12))],
        [lambda x,y: (x-12)**2+(y-12)**2 < 64],
        [stroke((5,9),(12,16),(19,9))],
        [stroke((9,5),(16,12),(9,19))],
        [stroke((4,8),(20,8),(16,4)),stroke((20,16),(4,16),(8,20))],
        [stroke((8,5),(8,19),width=3.4),stroke((16,5),(16,19),width=3.4)],
        [lambda x,y: 6 < x < 20 and abs(y-12) < (20-x)*.58],
        [stroke((6,6),(18,6),(18,18),(6,18),(6,6))],
        [lambda x,y: 7 < math.hypot(x-12,y-12) < 9 and (x>6 or y<10 or y>15),
         stroke((4,4),(4,10),(10,10))],
        [stroke((12,2),(20,12),(12,22),(4,12),(12,2),width=2.6)],
        [stroke((4,12),(10,18),(21,6),width=3.1)],
        # Dashboard controls: close, unlocked padlock and tracker window.
        [stroke((5,5),(19,19),width=2.2), stroke((5,19),(19,5),width=2.2)],
        [stroke((4,10),(19,10),(19,21),(4,21),(4,10)), stroke((7,10),(7,7)),
         lambda x,y: y <= 7 and 4 < math.hypot(x-12,y-7) < 6,
         stroke((12,14),(12,17),width=2.4)],
        [stroke((2,4),(22,4),(22,20),(2,20),(2,4)), stroke((2,9),(22,9)),
         stroke((9,9),(9,20))],
    ]
    return raster(shapes, 128, brilliant())


def dashboard():
    # Map pin, satchel and search lens in the same grid as the tracker.
    return raster([
        [lambda x,y: y <= 10 and 6 < math.hypot(x-12,y-10) < 8,
         stroke((5,10),(6,13),(12,21),(18,13),(19,10)),
         lambda x,y: math.hypot(x-12,y-10) < 2.5],
        [stroke((4,7),(20,7),(21,19),(19,21),(5,21),(3,19),(4,7)),
         stroke((8,7),(8,5),(10,3),(14,3),(16,5),(16,7)),
         stroke((4,11),(12,14),(20,11)),stroke((12,13),(12,16),width=2.5)],
        [lambda x,y: 6 < math.hypot(x-10,y-10) < 8,
         stroke((15,15),(21,21),width=2.5)],
    ], 32)


def raster(shapes, height, mark=None):
    pixels = bytearray(struct.pack("<BBB9xHHBB", 0, 0, 2, 128, height, 32, 8))
    for y in reversed(range(height)):
        for x in range(128):
            tile = y//32*4 + x//32
            if tile == 0 and mark is not None:
                pixels.extend(mark[y][x])
                continue
            hits = 0
            if tile < len(shapes):
                for i in range(4):
                    for j in range(4):
                        u, v = (x%32+(i+.5)/4)*.75, (y%32+(j+.5)/4)*.75
                        hits += any(shape(u,v) for shape in shapes[tile])
            pixels.extend((255, 255, 255, round(255*hits/16)))
    return bytes(pixels)


def minimap():
    # Some drawers crop 5% off every edge of the entire texture.
    mark = brilliant(56)
    pixels = bytearray(struct.pack("<BBB9xHHBB", 0, 0, 2, 64, 64, 32, 8))
    for y in reversed(range(64)):
        for x in range(64):
            pixels.extend(mark[y-4][x-4] if 4 <= x < 60 and 4 <= y < 60 else (208, 222, 148, 0))
    return bytes(pixels)


if __name__ == "__main__":
    media = Path(__file__).resolve().parents[1] / "src/Media"
    (media / "Graphite.tga").write_bytes(sheet())
    (media / "Dashboard.tga").write_bytes(dashboard())
    (media / "Brilliant.tga").write_bytes(minimap())

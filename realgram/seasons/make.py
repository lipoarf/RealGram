"""Draws what RealGram's season themes put over the app: branches for the screen's edges and what falls from them.

    python make.py            writes the pictures into submodules/RealGram/RealGramSeasons/Resources
    python make.py --preview  also puts them on made-up screens, light and dark, in ./preview

Everything is drawn by hand at SS times the size, then scaled down. Sizes are in points; the pictures are @3x.
"""
import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

SCALE = 3
SS = 4
U = SCALE * SS
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "submodules", "RealGram", "RealGramSeasons", "Resources")


def rgb(value):
    return ((value >> 16) & 255, (value >> 8) & 255, value & 255)


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(int(round(x + (y - x) * t)) for x, y in zip(a, b))


def canvas(width, height):
    return Image.new("RGBA", (int(width * U), int(height * U)), (0, 0, 0, 0))


def bezier(p0, p1, p2, p3, steps=24):
    result = []
    for i in range(steps + 1):
        t = i / steps
        m = 1 - t
        result.append((
            m ** 3 * p0[0] + 3 * m * m * t * p1[0] + 3 * m * t * t * p2[0] + t ** 3 * p3[0],
            m ** 3 * p0[1] + 3 * m * m * t * p1[1] + 3 * m * t * t * p2[1] + t ** 3 * p3[1]))
    return result


def mirrored(half):
    """A closed outline from its right half, bottom to top."""
    return half + [(-x, y) for x, y in reversed(half)]


def shaded(outline, size, inner, outer, power=1.0, veins=None, angle=0.0, squash=1.0, light=0.18):
    """`outline` (its base at 0,0, growing to y = 1) as a tile `size` points tall: `inner` at the base turning into
    `outer` at the edge, lit from the upper left, turned by `angle` degrees about its base. The tile's middle is the base."""
    side = int(size * U * 2.5)
    middle = side / 2
    k = size * U
    turn = math.radians(angle)
    c, s = math.cos(turn), math.sin(turn)

    def place(point):
        x, y = point[0] * squash * k, -point[1] * k
        return (middle + x * c - y * s, middle + x * s + y * c)

    mask = Image.new("L", (side, side), 0)
    ImageDraw.Draw(mask).polygon([place(p) for p in outline], fill=255)
    ys, xs = np.mgrid[0:side, 0:side].astype(np.float32)
    dx, dy = xs - middle, ys - middle
    along = np.clip(-(-dx * s + dy * c) / k, 0, 1) ** power
    across = (dx * c + dy * s) / k
    lit = 1.0 + light * np.clip(-(dx + dy) / (k * 1.2), -1, 1)
    a, b = np.array(inner, np.float32), np.array(outer, np.float32)
    color = (a + (b - a) * along[..., None]) * lit[..., None]
    if veins:
        color += (np.cos(across * veins[0] * math.pi * 2) * veins[1])[..., None]
    pixels = np.dstack([np.clip(color, 0, 255), np.asarray(mask, np.float32)]).astype(np.uint8)
    return Image.fromarray(pixels, "RGBA")


def paste(target, tile, x, y):
    left, top = int(round(x * U - tile.width / 2)), int(round(y * U - tile.height / 2))
    layer = Image.new("RGBA", target.size, (0, 0, 0, 0))
    layer.paste(tile, (left, top))
    target.alpha_composite(layer)


def shadowed(picture, blur, dy, color, strength):
    """The picture over its own soft shadow, so it reads on any background."""
    alpha = picture.getchannel("A").filter(ImageFilter.GaussianBlur(blur * U))
    alpha = ImageChops.offset(alpha, 0, int(dy * U)).point(lambda v: int(v * strength))
    shadow = Image.new("RGBA", picture.size, color + (0,))
    shadow.putalpha(alpha)
    shadow.alpha_composite(picture)
    return shadow


def save(picture, name, written):
    small = picture.resize((picture.width // SS, picture.height // SS), Image.LANCZOS)
    written[name] = small


# Twigs

def walk(start, angle, length, bend, rng, wobble=0.10, step=1.2):
    """A twig's points: it starts at `angle` (degrees, 0 to the right, 90 down) and turns by `bend` on its way."""
    x, y = start
    points = [(x, y, angle)]
    count = max(2, int(length / step))
    drift = 0.0
    for i in range(count):
        drift = drift * 0.86 + rng.uniform(-1, 1) * wobble * 10
        angle += bend / count + drift * 0.35
        x += math.cos(math.radians(angle)) * step
        y += math.sin(math.radians(angle)) * step
        points.append((x, y, angle))
    return points


def draw_twig(target, points, thick, thin, dark, bright, rng):
    draw = ImageDraw.Draw(target)
    count = len(points)

    def dots(color, shift, width):
        for i in range(count - 1):
            for part in range(4):
                t = (i + part / 4) / (count - 1)
                x = points[i][0] + (points[i + 1][0] - points[i][0]) * part / 4
                y = points[i][1] + (points[i + 1][1] - points[i][1]) * part / 4
                r = (thick + (thin - thick) * t ** 0.8) / 2
                x -= shift * r
                y -= shift * r
                q = r * width
                draw.ellipse([(x - q) * U, (y - q) * U, (x + q) * U, (y + q) * U], fill=color + (255,))
    dots(dark, 0.0, 1.0)
    dots(mix(dark, bright, 0.55), 0.18, 0.72)
    dots(bright, 0.36, 0.34)
    # Marks across the bark.
    for i in range(3, count - 3, 5):
        t = i / count
        r = (thick + (thin - thick) * t ** 0.8) / 2
        if r > 0.9 and rng.random() < 0.7:
            x, y, angle = points[i]
            n = math.radians(angle + 90)
            draw.line([((x - math.cos(n) * r * 0.8) * U, (y - math.sin(n) * r * 0.8) * U), ((x + math.cos(n) * r * 0.5) * U, (y + math.sin(n) * r * 0.5) * U)], fill=mix(dark, (0, 0, 0), 0.25) + (150,), width=int(0.35 * U))


# Sakura

PETAL = mirrored(bezier((0, 0), (0.16, 0.10), (0.46, 0.42), (0.37, 0.80)) + bezier((0.37, 0.80), (0.31, 1.0), (0.11, 1.03), (0.0, 0.93)))
LEAF = mirrored(bezier((0, 0), (0.20, 0.14), (0.36, 0.46), (0.0, 1.0)))


def blossom(size, rng, tilt=1.0, turn=0.0, tone=0.0):
    """A flower `size` points across; `tilt` below 1 is seen from the side."""
    side = int(size * U * 1.7)
    tile = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    inner = mix(rgb(0xff5f98), rgb(0xe83f80), tone)
    outer = mix(rgb(0xffeaf3), rgb(0xffc4db), tone)
    start = rng.uniform(0, 72)
    order = [0, 2, 4, 1, 3]
    for index in order:
        petal = shaded(PETAL, size * 0.53, inner, outer, power=0.55, veins=(5.0, 3.0), angle=start + index * 72 + rng.uniform(-5, 5), squash=rng.uniform(1.08, 1.2))
        edge = shadowed(petal, 0.22, 0.12, (150, 30, 84), 0.42)
        tile.alpha_composite(edge, (int((side - edge.width) / 2), int((side - edge.height) / 2)))
    draw = ImageDraw.Draw(tile)
    middle = side / 2
    for index in range(11):
        angle = math.radians(start + index * 360 / 11 + rng.uniform(-8, 8))
        length = size * U * rng.uniform(0.13, 0.22)
        x, y = middle + math.cos(angle) * length, middle + math.sin(angle) * length
        draw.line([(middle, middle), (x, y)], fill=(236, 92, 140, 255), width=max(1, int(size * U * 0.013)))
        dot = size * U * 0.026
        draw.ellipse([x - dot, y - dot, x + dot, y + dot], fill=(255, 212, 92, 255))
    core = size * U * 0.05
    draw.ellipse([middle - core, middle - core, middle + core, middle + core], fill=(214, 54, 112, 255))
    if tilt < 0.99:
        height = max(2, int(side * tilt))
        squeezed = tile.resize((side, height), Image.LANCZOS)
        tile = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        tile.paste(squeezed, (0, (side - height) // 2))
    return tile.rotate(turn, Image.BICUBIC)


def bud(size, angle):
    tile = shaded(LEAF, size, rgb(0xd83a78), rgb(0xffa9c8), power=0.7, angle=angle, squash=1.35)
    cup = shaded(LEAF, size * 0.42, rgb(0x6d2f3e), rgb(0xa24a5c), angle=angle, squash=1.7)
    tile.alpha_composite(cup, (int((tile.width - cup.width) / 2), int((tile.height - cup.height) / 2)))
    return tile


def sakura_branch(width, height, twigs, seed, flowers, size=(10.5, 16.0), wobble=0.10):
    rng = random.Random(seed)
    picture = canvas(width, height)
    dark, bright = rgb(0x4a2a2c), rgb(0x9a6a62)
    spots = []
    for start, angle, length, bend, thick in twigs:
        points = walk(start, angle, length, bend, rng, wobble)
        for at in (0.34, 0.52, 0.68, 0.84):
            x, y, direction = points[int(len(points) * at)]
            side = rng.choice((-1, 1))
            shoot = walk((x, y), direction + side * rng.uniform(28, 50), length * rng.uniform(0.12, 0.24) + 6, side * -18, rng)
            draw_twig(picture, shoot, thick * 0.42, 0.5, dark, bright, rng)
            spots.append((shoot[-1], 1.0))
            spots.append((shoot[len(shoot) // 2], 0.75))
        draw_twig(picture, points, thick, 0.7, dark, bright, rng)
        for at in np.linspace(0.18, 1.0, max(3, int(length / 15))):
            spots.append((points[min(len(points) - 1, int(len(points) * at))], 0.6 + 0.4 * at))
    # Young bronze leaves and buds under the flowers.
    for (x, y, direction), weight in spots:
        if rng.random() < 0.45:
            paste(picture, shaded(LEAF, rng.uniform(6, 9), rgb(0x7c4038), rgb(0xa9705a), veins=(6, 5), angle=direction + 90 + rng.uniform(-70, 70)), x, y)
        if rng.random() < 0.6:
            turn = direction + 90 + rng.uniform(-60, 60)
            stem = rng.uniform(4, 7)
            bx, by = x + math.sin(math.radians(turn)) * stem, y - math.cos(math.radians(turn)) * stem
            ImageDraw.Draw(picture).line([(x * U, y * U), (bx * U, by * U)], fill=(120, 72, 62, 255), width=int(0.55 * U))
            paste(picture, bud(rng.uniform(4.5, 6.5), turn), bx, by)
    rng.shuffle(spots)
    placed = []
    for (x, y, direction), weight in spots:
        for _ in range(3):
            if len(placed) >= flowers:
                break
            s = rng.uniform(*size) * (0.72 + 0.28 * weight)
            px, py = x + rng.uniform(-5, 5), y + rng.uniform(-5, 5)
            if all((px - a) ** 2 + (py - b) ** 2 > ((s + c) * 0.33) ** 2 for a, b, c in placed):
                placed.append((px, py, s))
    placed.sort(key=lambda item: item[2])
    for px, py, s in placed:
        flower = blossom(s, rng, tilt=rng.choice((1.0, 1.0, 0.86, 0.7)), turn=rng.uniform(-50, 50), tone=rng.uniform(0, 0.8))
        paste(picture, flower, px, py)
    return shadowed(picture, 0.9, 0.7, (70, 20, 45), 0.30)


def petal_sprite(size, tone, squash, curl):
    picture = canvas(size, size)
    tile = shaded(PETAL, size * 0.8, mix(rgb(0xff6fa3), rgb(0xef4f8c), tone), mix(rgb(0xffe6f0), rgb(0xffbdd6), tone), power=0.6, veins=(4.5, 4.0), angle=curl, squash=squash)
    turn = math.radians(curl)
    paste(picture, tile, size / 2 - math.sin(turn) * size * 0.38, size / 2 + math.cos(turn) * size * 0.38)
    return shadowed(picture, 0.35, 0.25, (130, 30, 80), 0.35)


# Winter

def fir(target, points, rng, needle, dense=1.0):
    draw = ImageDraw.Draw(target)
    greens = [rgb(0x16402f), rgb(0x1f5a3f), rgb(0x2f7550), rgb(0x4a9468)]
    count = len(points)
    for layer in range(3):
        for i in range(count):
            for _ in range(max(1, int(2 * dense))):
                t = i / count
                x, y, direction = points[i]
                side = rng.choice((-1, 1))
                angle = math.radians(direction + side * rng.uniform(24, 62))
                length = needle * rng.uniform(0.7, 1.1) * (1.0 - 0.35 * t)
                color = mix(greens[layer], greens[layer + 1], rng.random())
                ex, ey = x + math.cos(angle) * length, y + math.sin(angle) * length
                draw.line([(x * U, y * U), (ex * U, ey * U)], fill=color + (255,), width=max(1, int((0.75 - layer * 0.12) * U)))
    # The tip's own needles.
    x, y, direction = points[-1]
    for spread in range(-40, 41, 10):
        angle = math.radians(direction + spread)
        draw.line([(x * U, y * U), ((x + math.cos(angle) * needle * 0.65) * U, (y + math.sin(angle) * needle * 0.65) * U)], fill=greens[2] + (255,), width=int(0.6 * U))


def snow_on(picture, points, rng, depth):
    """Snow lying along the upper side of a twig: soft heaps, bluish below."""
    mask = Image.new("L", picture.size, 0)
    draw = ImageDraw.Draw(mask)
    i = 0
    while i < len(points):
        if rng.random() < 0.80:
            run = rng.randint(5, 13)
            for j in range(i, min(len(points), i + run)):
                x, y, direction = points[j]
                flat = abs(math.cos(math.radians(direction)))
                part = math.sin(math.pi * (j - i + 0.5) / run)
                r = depth * (0.45 + 0.65 * part) * (0.55 + 0.45 * flat) * (1.0 - 0.4 * j / len(points))
                cx, cy = x + rng.uniform(-0.6, 0.6), y - r * 0.55
                draw.ellipse([(cx - r * 1.25) * U, (cy - r) * U, (cx + r * 1.25) * U, (cy + r * 0.85) * U], fill=255)
            i += run
        i += rng.randint(1, 3)
    mask = mask.filter(ImageFilter.GaussianBlur(0.35 * U)).point(lambda v: 0 if v < 90 else 255 if v > 165 else int((v - 90) * 255 / 75))
    below = ImageChops.offset(mask, 0, -int(1.1 * U)).filter(ImageFilter.GaussianBlur(0.8 * U))
    m, b = np.asarray(mask, np.float32) / 255, np.asarray(below, np.float32) / 255
    top, under = np.array(rgb(0xffffff), np.float32), np.array(rgb(0xa9c6ea), np.float32)
    color = under + (top - under) * np.clip(b * 1.15, 0, 1)[..., None]
    layer = np.dstack([color, m * 255]).astype(np.uint8)
    picture.alpha_composite(Image.fromarray(layer, "RGBA"))


def berry(target, x, y, r):
    draw = ImageDraw.Draw(target)
    for i in range(14):
        t = i / 13
        q = r * (1 - t * 0.9)
        draw.ellipse([(x - r * 0.28 * t - q) * U, (y - r * 0.30 * t - q) * U, (x - r * 0.28 * t + q) * U, (y - r * 0.30 * t + q) * U], fill=mix(rgb(0x9c1420), rgb(0xff5a55), t) + (255,))
    draw.ellipse([(x - r * 0.52) * U, (y - r * 0.58) * U, (x - r * 0.18) * U, (y - r * 0.24) * U], fill=(255, 235, 235, 230))


def winter_branch(width, height, twigs, seed, needle=9.0, depth=3.0, berries=2, reach=0.34):
    rng = random.Random(seed)
    picture = canvas(width, height)
    dark, bright = rgb(0x3b2a22), rgb(0x7d5f4c)
    everything = []
    for start, angle, length, bend, thick in twigs:
        points = walk(start, angle, length, bend, rng, wobble=0.05)
        shoots = []
        side = 1
        for at in np.linspace(0.16, 0.82, max(3, int(length / 17))):
            x, y, direction = points[int(len(points) * at)]
            side = -side
            shoots.append(walk((x, y), direction + side * rng.uniform(32, 46), (length * reach + 8) * (1.05 - at * 0.8), side * -14, rng, wobble=0.04))
        for shoot in shoots:
            draw_twig(picture, shoot, thick * 0.4, 0.5, dark, bright, rng)
            fir(picture, shoot, rng, needle * 0.82)
        draw_twig(picture, points, thick, 0.7, dark, bright, rng)
        fir(picture, points, rng, needle)
        everything += shoots + [points]
    for points in everything:
        snow_on(picture, points, rng, depth * (1.0 if len(points) > 40 else 0.8))
    mains = [e for e in everything if len(e) > 40] or everything
    for _ in range(berries):
        points = rng.choice(mains)
        x, y, direction = points[int(len(points) * rng.uniform(0.25, 0.75))]
        for k in range(3):
            turn = math.radians(rng.uniform(0, 360))
            berry(picture, x + math.cos(turn) * 2.9, y + 2.4 + math.sin(turn) * 2.3, rng.uniform(2.2, 2.9))
    return shadowed(picture, 0.9, 0.7, (16, 34, 60), 0.34)


def flake_sprite(size, kind):
    """A snow crystal: white with a blue edge, so it is seen on white too."""
    picture = canvas(size, size)
    middle, reach = size * U / 2, size * U * 0.43

    def lines(color, grow):
        draw = ImageDraw.Draw(picture)

        def stroke(a, b, w):
            draw.line([a, b], fill=color, width=max(1, int((w + grow) * U)))
            q = (w + grow) * U / 2
            for p in (a, b):
                draw.ellipse([p[0] - q, p[1] - q, p[0] + q, p[1] + q], fill=color)
        for arm in range(6):
            angle = math.radians(arm * 60 + 30)

            def at(distance, off=0.0):
                return (middle + math.cos(angle + off) * distance * reach, middle + math.sin(angle + off) * distance * reach)
            stroke((middle, middle), at(1.0), size * 0.055)
            for along, length in {0: ((0.45, 0.30), (0.70, 0.22)), 1: ((0.58, 0.34),), 2: ((0.36, 0.22), (0.58, 0.28), (0.80, 0.16))}[kind]:
                x, y = at(along)
                for side in (-1, 1):
                    turn = angle + side * math.radians(58)
                    stroke((x, y), (x + math.cos(turn) * length * reach, y + math.sin(turn) * length * reach), size * 0.045)
    lines((84, 140, 214, 190), 0.6)
    lines((255, 255, 255, 255), 0.0)
    return picture


def dot_sprite(size):
    side = int(size * U)
    ys, xs = np.mgrid[0:side, 0:side].astype(np.float32)
    d = np.sqrt((xs - side / 2) ** 2 + (ys - side / 2) ** 2) / (side / 2)
    alpha = np.clip(1.25 - d * 1.25, 0, 1) ** 0.8
    edge = np.clip((d - 0.25) / 0.6, 0, 1)[..., None]
    color = np.array([255, 255, 255], np.float32) * (1 - edge) + np.array([104, 158, 224], np.float32) * edge
    return Image.fromarray(np.dstack([color, alpha * 255]).astype(np.uint8), "RGBA")


# Autumn

MAPLE_HALF = [(0.0, 0.10), (0.05, 0.12), (0.30, 0.02), (0.27, 0.13), (0.52, 0.16), (0.45, 0.26), (0.62, 0.42), (0.47, 0.44), (0.52, 0.60), (0.32, 0.52), (0.20, 0.50), (0.27, 0.72), (0.17, 0.70), (0.12, 0.84), (0.0, 1.0)]
BIRCH_HALF = [(0.0, 0.10), (0.16, 0.13), (0.24, 0.17), (0.25, 0.22), (0.34, 0.27), (0.32, 0.33), (0.38, 0.40), (0.33, 0.45), (0.36, 0.53), (0.28, 0.58), (0.28, 0.66), (0.19, 0.72), (0.17, 0.80), (0.08, 0.87), (0.0, 1.0)]
OAK_HALF = bezier((0, 0.08), (0.16, 0.10), (0.12, 0.20), (0.15, 0.24), 6) + bezier((0.15, 0.24), (0.32, 0.20), (0.34, 0.36), (0.18, 0.40), 8) + bezier((0.18, 0.40), (0.42, 0.38), (0.42, 0.58), (0.21, 0.60), 8) + bezier((0.21, 0.60), (0.38, 0.62), (0.32, 0.80), (0.15, 0.80), 8) + bezier((0.15, 0.80), (0.20, 0.94), (0.08, 1.0), (0, 1.0), 6)
AUTUMN = [(0xf7b52c, 0xf07a1c), (0xf0801e, 0xd2401c), (0xe04a22, 0xa81f1f), (0xffd24a, 0xe89a1e), (0xc7702a, 0x8d3f1c)]


def autumn_leaf(kind, size, angle, colors, squash=1.0):
    half = {"maple": MAPLE_HALF, "birch": BIRCH_HALF, "oak": OAK_HALF}[kind]
    tile = shaded(mirrored(half), size, rgb(colors[0]), rgb(colors[1]), power=1.1, veins=(3.0, 5.0), angle=angle, squash=squash, light=0.16)
    draw = ImageDraw.Draw(tile)
    middle, k, turn = tile.width / 2, size * U, math.radians(angle)

    def at(x, y):
        x, y = x * squash * k, -y * k
        return (middle + x * math.cos(turn) - y * math.sin(turn), middle + x * math.sin(turn) + y * math.cos(turn))
    vein = mix(rgb(colors[1]), (90, 30, 10), 0.35) + (190,)
    thin = max(1, int(size * U * 0.018))
    draw.line([at(0, -0.12), at(0, 0.92)], fill=vein, width=int(thin * 1.5))
    if kind == "maple":
        ribs = ((0.14, 0.50, 0.42), (0.14, 0.38, 0.17), (0.40, 0.20, 0.66))
    else:
        ribs = tuple((y, 0.22 - abs(y - 0.4) * 0.12, y + 0.14) for y in (0.22, 0.36, 0.50, 0.64))
    for y, x, to in ribs:
        for side in (-1, 1):
            draw.line([at(0, y), at(side * x, to)], fill=vein, width=thin)
    return tile


def autumn_branch(width, height, twigs, seed, leaves, size=(13, 20), wobble=0.10):
    rng = random.Random(seed)
    picture = canvas(width, height)
    dark, bright = rgb(0x43302a), rgb(0x8d6b57)
    spots = []
    for start, angle, length, bend, thick in twigs:
        points = walk(start, angle, length, bend, rng, wobble)
        for at in (0.36, 0.55, 0.72, 0.87):
            x, y, direction = points[int(len(points) * at)]
            side = rng.choice((-1, 1))
            shoot = walk((x, y), direction + side * rng.uniform(30, 52), length * rng.uniform(0.12, 0.22) + 6, side * -20, rng)
            draw_twig(picture, shoot, thick * 0.42, 0.5, dark, bright, rng)
            spots += [shoot[-1], shoot[len(shoot) // 2]]
        draw_twig(picture, points, thick, 0.7, dark, bright, rng)
        spots += [points[min(len(points) - 1, int(len(points) * at))] for at in np.linspace(0.2, 1.0, max(3, int(length / 16)))]
    rng.shuffle(spots)
    for index in range(leaves):
        x, y, direction = spots[index % len(spots)]
        kind = rng.choice(("maple", "maple", "birch", "oak"))
        # Leaves hang.
        angle = 180 + rng.uniform(-62, 62)
        tile = autumn_leaf(kind, rng.uniform(*size) * (0.95 if kind == "maple" else 0.8), angle, rng.choice(AUTUMN), squash=rng.uniform(0.8, 1.05))
        paste(picture, shadowed(tile, 0.35, 0.25, (80, 30, 10), 0.38), x, y)
    for _ in range(2):
        x, y, direction = rng.choice(spots)
        for k in range(4):
            berry(picture, x + rng.uniform(-3.2, 3.2), y + rng.uniform(1.0, 5.5), rng.uniform(1.6, 2.1))
    return shadowed(picture, 0.9, 0.7, (60, 26, 10), 0.32)


def leaf_sprite(kind, size, colors):
    picture = canvas(size, size)
    paste(picture, autumn_leaf(kind, size * 0.84, 0, colors), size / 2, size / 2 + size * 0.42)
    return shadowed(picture, 0.4, 0.3, (80, 30, 10), 0.35)


# Every branch grows from its picture's right edge; the app mirrors it for the left side. They keep to the edges: what
# people read is in the middle.
CORNER = (168, 118)
SIDE = (36, 190)


def make():
    written = {}
    corner_twigs = [((172, 7), 177, 138, -26, 4.8), ((171, 24), 108, 72, -20, 3.4)]
    side_twigs = [((39, 187), 252, 150, 40, 3.2)]
    save(sakura_branch(*CORNER, corner_twigs, 11, 21, size=(9.5, 14.0)), "sakura-corner", written)
    save(sakura_branch(*SIDE, side_twigs, 7, 12, size=(8.0, 11.5), wobble=0.03), "sakura-side", written)
    for index, (tone, squash, curl) in enumerate(((0.1, 1.05, 8), (0.55, 0.8, -14), (0.9, 1.15, 20), (0.3, 0.6, -6))):
        save(petal_sprite(15, tone, squash, curl), "sakura-fall-%d" % index, written)
    save(winter_branch(*CORNER, corner_twigs, 5, needle=7.5, depth=2.6, reach=0.20), "winter-corner", written)
    save(winter_branch(*SIDE, side_twigs, 9, needle=5.5, depth=2.0, berries=1, reach=0.05), "winter-side", written)
    for index in range(3):
        save(flake_sprite(15, index), "winter-fall-%d" % index, written)
    save(dot_sprite(7), "winter-dot", written)
    save(autumn_branch(*CORNER, [corner_twigs[0], ((171, 24), 104, 54, -14, 3.4)], 21, 24, size=(11, 16)), "autumn-corner", written)
    save(autumn_branch(*SIDE, side_twigs, 4, 11, size=(9.5, 13), wobble=0.03), "autumn-side", written)
    for index, (kind, colors) in enumerate((("maple", 1), ("birch", 3), ("oak", 4), ("maple", 0))):
        save(leaf_sprite(kind, 22, AUTUMN[colors]), "autumn-fall-%d" % index, written)
    return written


if __name__ == "__main__":
    pictures = make()
    os.makedirs(OUT, exist_ok=True)
    total = 0
    for name, picture in pictures.items():
        path = os.path.join(OUT, name + "@3x.png")
        picture.save(path, optimize=True)
        total += os.path.getsize(path)
    print(len(pictures), "pictures,", total // 1024, "KB")
    if "--preview" in sys.argv:
        import preview
        preview.make(pictures, os.path.join(HERE, "preview"))

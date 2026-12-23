"""RealGram's masks. `python masks.py [name ...]` builds them into RealGramMasks' resources."""
import os
import sys
from sculpt import *

WHITE, BLACK = rgb(0xffffff), rgb(0x050507)
FRONT = ((-1.75, -2.3, -1.5), (1.75, 2.2, 0.95))


def project(points, offset=0.0, shape=None):
    """Points of the front plane (x, y) laid on the face."""
    shape = shape or (lambda p: shell(p, 0.12))
    points = np.asarray(points, dtype=F)
    p = np.concatenate([points[:, :2], np.full((len(points), 1), 2.0, dtype=F)], 1)
    for _ in range(80):
        p[:, 2] -= np.clip(shape(p) - offset, -0.2, 0.2) * 0.7
    return p


def tooth(p, center, half, lean=0.0):
    return box(turned(p, center, 'z', lean), center, half, min(half) * 0.95)


# Skull ----------------------------------------------------------------------------------------------------------------

def skull():
    def bone(p):
        q = mirrored(p)
        d = ellipsoid(q, (0.0, 0.62, -0.98), (1.16, 1.22, 1.30))
        d = union(d, ellipsoid(q, (0.0, -0.22, -0.52), (0.98, 0.92, 0.74)), 0.3)
        d = union(d, capsule(q, (0.12, 0.33, 0.12), (0.72, 0.30, -0.06), 0.15, 0.13), 0.16)
        d = union(d, tube(q, [(0.46, -0.52, 0.14), (0.80, -0.36, -0.06), (1.06, -0.22, -0.50)], [0.15, 0.15, 0.09], 0.1), 0.14)
        d = union(d, ellipsoid(q, (0.0, -0.80, -0.08), (0.56, 0.36, 0.47)), 0.25)
        d = union(d, capsule(q, (0.0, 0.22, 0.12), (0.0, -0.18, 0.27), 0.085, 0.10), 0.12)
        d = cut(d, ellipsoid(turned(q, (0.50, -0.04, 0.12), 'z', -10), (0.50, -0.04, 0.12), (0.345, 0.315, 0.46)), 0.09)
        d = cut(d, ellipsoid(turned(q, (0.10, -0.50, 0.24), 'z', 16), (0.10, -0.50, 0.24), (0.105, 0.225, 0.40)), 0.05)
        d = cut(d, ellipsoid(q, (1.22, 0.16, -0.28), (0.24, 0.46, 0.44)), 0.25)
        d = cut(d, ellipsoid(q, (0.94, -0.90, 0.06), (0.32, 0.34, 0.42)), 0.2)
        return d + 0.010 * np.sin(p[..., 0] * 7.0 + np.sin(p[..., 1] * 5.0) * 1.7) * np.sin(p[..., 1] * 6.0 + p[..., 2] * 4.0)

    def arc(t, width, depth, y, z):
        return (width * np.sin(t), y, z + depth * np.cos(t))

    def upper_teeth(p):
        q = mirrored(p)
        d = None
        for i in range(5):
            t = 0.155 + i * 0.30
            size = (0.068, 0.145 - 0.012 * i + (0.02 if i == 2 else 0.0), 0.055)
            e = tooth(q, arc(t, 0.46, 0.36, -1.10 + 0.012 * i, 0.0), size)
            d = e if d is None else np.minimum(d, e)
        return d

    def jaw(p):
        q = mirrored(p)
        d = ellipsoid(q, (0.0, -1.62, 0.02), (0.40, 0.22, 0.30))
        d = union(d, tube(q, [(0.0, -1.56, 0.20), (0.42, -1.48, 0.05), (0.80, -1.18, -0.42), (0.98, -0.62, -0.82)], [0.17, 0.17, 0.15, 0.12], 0.12), 0.15)
        d = union(d, tube(q, [(0.0, -1.42, 0.24), (0.36, -1.40, 0.10), (0.50, -1.36, -0.16)], [0.10, 0.10, 0.08], 0.05), 0.12)
        return d

    def lower_teeth(p):
        q = mirrored(p)
        d = None
        for i in range(5):
            t = 0.145 + i * 0.30
            e = tooth(q, arc(t, 0.43, 0.33, -1.325 + 0.008 * i, -0.01), (0.062, 0.120 - 0.008 * i, 0.052))
            d = e if d is None else np.minimum(d, e)
        return d

    def bone_color(p):
        t = 0.5 + 0.5 * np.sin(p[..., 0] * 3.1 + p[..., 1] * 2.3 + np.sin(p[..., 1] * 4.0))
        c = mix(rgb(0xf0e6cf), rgb(0xd9c7a2), t * 0.55)
        q = mirrored(p)
        socket = ellipsoid(turned(q, (0.50, -0.04, 0.12), 'z', -10), (0.50, -0.04, 0.12), (0.345, 0.315, 0.46))
        nose = ellipsoid(turned(q, (0.10, -0.50, 0.24), 'z', 16), (0.10, -0.50, 0.24), (0.105, 0.225, 0.40))
        dark = np.maximum(smooth(0.03, -0.03, socket) * smooth(0.12, -0.10, p[..., 2]), smooth(0.02, -0.02, nose) * smooth(0.30, 0.12, p[..., 2]))
        c = mix(c, rgb(0x120c08), dark)
        # Sutures and age in the hollows.
        return mix(c, rgb(0x8a7148), smooth(0.55, 0.95, q[..., 0]) * smooth(0.5, -0.6, p[..., 1]) * 0.45)

    def pit(p):
        return ellipsoid(p, (0.0, -1.18, -0.22), (0.46, 0.34, 0.38))

    def hood(p):
        q = mirrored(p)
        return np.maximum(union(shell(p, -0.05), ellipsoid(q, (0.62, -0.62, -0.42), (0.40, 0.50, 0.42)), 0.2), p[..., 1] + 0.62)

    def eye(p):
        return sphere(mirrored(p), (0.50, -0.04, -0.10), 0.125)
    lid = lambda p: 0.5 + (p[..., 1] + 0.04) / 0.25
    return [
        Part(bone, (-1.4, -1.35, -1.5), (1.4, 2.0, 0.6), 0.034, bone_color, 0.52),
        Part(jaw, (-1.2, -2.0, -1.1), (1.2, -0.4, 0.55), 0.034, bone_color, 0.52, jaw=1.0),
        Part(upper_teeth, (-0.62, -1.36, -0.12), (0.62, -0.88, 0.5), 0.021, rgb(0xf1e9d6), 0.28),
        Part(lower_teeth, (-0.62, -1.56, -0.14), (0.62, -1.12, 0.48), 0.021, rgb(0xebe1c9), 0.3, jaw=1.0),
        Part(hood, (-1.3, -2.0, -1.45), (1.3, 1.0, 0.4), 0.05, rgb(0x0b0a0d), 0.95, jaw=lambda p: 0.85 * smooth(-1.05, -1.45, p[..., 1])),
        Part(pit, (-0.95, -1.6, -0.75), (0.95, 0.35, 0.2), 0.05, rgb(0x0a0605), 0.9, jaw=lambda p: smooth(-1.0, -1.35, p[..., 1])),
        Part(eye, (-0.7, -0.24, -0.24), (0.7, 0.16, 0.12), 0.024, rgb(0xff5a14), 0.4, glow=1.0, anim=EYE, param=lid),
    ]


# Demon ----------------------------------------------------------------------------------------------------------------

def demon():
    def face(p):
        q = mirrored(p)
        d = shell(p, 0.10)
        d = common(d, box(p, (0.0, 0.18, -0.4), (1.5, 1.36, 1.6), 0.4), 0.2)
        # An angry brow, folded towards the nose.
        d = union(d, tube(q, [(0.10, 0.06, 0.30), (0.36, 0.24, 0.27), (0.74, 0.50, 0.06), (1.02, 0.72, -0.30)], [0.13, 0.16, 0.15, 0.08], 0.1), 0.12)
        d = union(d, tube(q, [(0.05, 0.36, 0.26), (0.20, 0.62, 0.20), (0.30, 0.98, 0.02)], [0.05, 0.06, 0.03], 0.04), 0.10)
        d = union(d, tube(q, [(0.40, 0.56, 0.17), (0.56, 0.84, 0.02), (0.62, 1.12, -0.18)], [0.05, 0.055, 0.03], 0.04), 0.10)
        d = union(d, capsule(p, (0.0, 0.10, 0.22), (0.0, -0.50, 0.44), 0.13, 0.19), 0.14)
        d = union(d, ellipsoid(q, (0.20, -0.54, 0.32), (0.17, 0.14, 0.18)), 0.07)
        d = cut(d, ellipsoid(q, (0.17, -0.64, 0.44), (0.075, 0.06, 0.12)), 0.04)
        d = union(d, tube(q, [(0.30, -0.48, 0.24), (0.62, -0.42, 0.18), (0.96, -0.10, -0.24)], [0.10, 0.17, 0.09], 0.1), 0.14)
        d = union(d, tube(q, [(0.26, -0.58, 0.28), (0.54, -0.82, 0.18), (0.66, -1.16, -0.02)], [0.06, 0.08, 0.05], 0.05), 0.08)
        d = cut(d, eye_hole(q), 0.05)
        d = cut(d, ellipsoid(p, (0.0, -1.20, 0.18), (0.56, 0.27, 0.50)), 0.08)
        return d

    def eye_hole(q):
        return ellipsoid(turned(q, (0.50, -0.01, 0.18), 'z', 20), (0.50, -0.01, 0.18), (0.27, 0.105, 0.30))

    def lower(p):
        q = mirrored(p)
        d = ellipsoid(p, (0.0, -1.62, -0.10), (0.62, 0.30, 0.52))
        d = union(d, tube(q, [(0.0, -1.44, 0.34), (0.34, -1.40, 0.24), (0.60, -1.26, -0.02)], [0.09, 0.09, 0.07], 0.05), 0.08)
        d = union(d, tube(q, [(0.56, -1.44, -0.05), (0.92, -1.05, -0.48)], [0.20, 0.16]), 0.2)
        d = union(d, tube(p, [(0.0, -1.70, 0.30), (0.0, -1.94, 0.34), (0.0, -2.18, 0.26)], [0.17, 0.12, 0.02], 0.08), 0.12)
        return d

    def horn_curve():
        return bezier((0.62, 1.02, -0.22), (0.98, 1.42, 0.10), (1.52, 1.66, 0.02), (1.40, 2.42, 0.10), 16)

    def horn(p):
        q = mirrored(p)
        d = tube(q, horn_curve(), taper(0.255, 0.018, 16, 0.85), 0.03)
        ring = np.sin(q[..., 1] * 30.0 + q[..., 0] * 14.0)
        return d + 0.012 * ring * smooth(2.1, 1.2, q[..., 1])

    def collar(p):
        q = mirrored(p)
        return torus(turned(turned(q, (0.70, 1.10, -0.18), 'z', -40), (0.70, 1.10, -0.18), 'x', 38), (0.70, 1.10, -0.18), 'y', 0.262, 0.05)

    def fangs(p):
        q = mirrored(p)
        d = tube(q, [(0.27, -0.94, 0.40), (0.29, -1.16, 0.47), (0.27, -1.36, 0.45)], [0.085, 0.066, 0.008])
        for i in range(2):
            d = np.minimum(d, tooth(q, (0.065 + 0.12 * i, -1.00, 0.42 - 0.01 * i), (0.052, 0.075, 0.045)))
        return np.minimum(d, capsule(q, (0.42, -1.00, 0.28), (0.41, -1.14, 0.30), 0.06, 0.012))

    def tusks(p):
        q = mirrored(p)
        d = tube(q, [(0.40, -1.46, 0.24), (0.43, -1.22, 0.37), (0.39, -0.99, 0.40)], [0.09, 0.066, 0.008])
        for i in range(3):
            d = np.minimum(d, tooth(q, (0.055 + 0.105 * i, -1.36, 0.36 - 0.022 * i), (0.046, 0.07, 0.042)))
        return d

    def red(p):
        q = mirrored(p)
        c = mix(rgb(0xb50d17), rgb(0x5e0410), smooth(0.4, 1.5, p[..., 1]) * 0.8)
        c = mix(c, rgb(0x3a020a), smooth(0.55, 1.15, q[..., 0]) * 0.75)
        rim = np.clip(1.0 - np.abs(eye_hole(q) - 0.012) / 0.055, 0, 1)
        c = mix(c, rgb(0x0c0204), smooth(0.0, 0.7, rim))
        c = mix(c, rgb(0x140204), smooth(0.05, -0.01, ellipsoid(p, (0.0, -1.20, 0.18), (0.56, 0.27, 0.50))) * smooth(0.36, 0.28, p[..., 2]))
        return mix(c, rgb(0x0c0204), np.clip(-eye_hole(q) * 30.0, 0, 1))

    def horn_color(p):
        t = smooth(1.1, 2.4, p[..., 1])
        return mix(rgb(0x120d10), rgb(0xff4a12), t ** 3)
    eyes = lambda p: ellipsoid(turned(mirrored(p), (0.50, -0.01, 0.02), 'z', 20), (0.50, -0.01, 0.02), (0.29, 0.13, 0.10))
    return [
        Part(face, (-1.5, -1.3, -1.45), (1.5, 1.8, 0.8), 0.034, red, 0.30),
        Part(lower, (-1.3, -2.3, -0.9), (1.3, -0.8, 0.6), 0.034, red, 0.30, jaw=1.0),
        Part(horn, (-1.75, 0.65, -0.65), (1.75, 2.5, 0.4), 0.032, horn_color, 0.32, glow=lambda p: 0.85 * smooth(1.75, 2.42, p[..., 1]) ** 2),
        Part(collar, (-1.15, 0.7, -0.6), (1.15, 1.5, 0.25), 0.026, rgb(0xf2b13a), 0.24, 1.0),
        Part(fangs, (-0.6, -1.4, 0.1), (0.6, -0.8, 0.6), 0.02, rgb(0xf6edd6), 0.22),
        Part(tusks, (-0.6, -1.6, 0.05), (0.6, -0.9, 0.55), 0.02, rgb(0xf6edd6), 0.22, jaw=1.0),
        Part(lambda p: np.maximum(shell(p, -0.02), p[..., 1] + 0.95), (-1.2, -1.9, -1.1), (1.2, -0.85, 0.4), 0.05, rgb(0x140204), 0.85, jaw=lambda p: 0.8 * smooth(-1.1, -1.5, p[..., 1])),
        Part(eyes, (-0.9, -0.3, -0.2), (0.9, 0.3, 0.2), 0.028, rgb(0xffc21e), 0.3, glow=1.0, anim=EYE, param=lambda p: 0.5 + (p[..., 1] + 0.01 - (mirrored(p)[..., 0] - 0.5) * 0.36) / 0.24),
    ]


# Robot ----------------------------------------------------------------------------------------------------------------

def robot():
    def body(p):
        d = shell(p, 0.17)
        d = union(d, box(p, (0.0, 0.10, -0.42), (0.98, 1.36, 0.70), 0.45), 0.4)
        return d

    def visor_zone(p, grow=0.0):
        return box(p, (0.0, 0.03, 0.4), (1.10 + grow, 0.30 + grow, 1.3), 0.24 + grow)

    def mouth_zone(p, grow=0.0):
        return box(p, (0.0, -1.12, 0.5), (0.52 + grow, 0.20 + grow, 0.9), 0.10 + grow)

    def upper(p):
        d = body(p)
        d = cut(d, visor_zone(p, 0.035), 0.09)
        d = cut(d, mouth_zone(p, 0.035), 0.09)
        # A crest over the forehead.
        crest = body(p) - 0.055
        crest = common(crest, box(p, (0.0, 1.30, -0.2), (0.17, 0.78, 1.6), 0.16), 0.05)
        d = union(d, crest, 0.05)
        return np.maximum(d, -1.46 - p[..., 1])

    def gills(p):
        """Three dark strips on each cheek: a part of their own, as they are finer than the shell's mesh."""
        q = mirrored(p)
        flat = np.concatenate([q[..., :2], np.zeros(q.shape[:-1] + (1,), dtype=F)], -1)
        d = None
        for i in range(3):
            y = -0.60 - 0.135 * i
            e = capsule(flat, (0.76 - 0.05 * i, y, 0.0), (0.98 - 0.05 * i, y + 0.05, 0.0), 0.036)
            d = e if d is None else np.minimum(d, e)
        return np.maximum(common(body(p) - 0.010, d, 0.016), -0.75 - p[..., 2])

    def chin(p):
        d = body(p) + 0.015
        d = np.maximum(d, p[..., 1] + 1.49)
        return d

    def visor(p):
        return common(body(p) + 0.045, visor_zone(p, 0.02), 0.04)

    def ears(p):
        q = mirrored(p)
        d = cylinder(q, (1.24, -0.02, -0.62), 'x', 0.36, 0.16, 0.06)
        d = union(d, cylinder(q, (1.36, -0.02, -0.62), 'x', 0.20, 0.12, 0.04), 0.03)
        return np.minimum(d, capsule(q, (1.33, 0.20, -0.62), (1.40, 1.36, -0.66), 0.040, 0.026))

    def lights(p):
        q = mirrored(p)
        return np.minimum(torus(q, (1.42, -0.02, -0.62), 'x', 0.285, 0.036), sphere(q, (1.405, 1.42, -0.66), 0.075))

    def eyes(p):
        q = mirrored(p)
        zone = box(q, (0.50, 0.03, 0.4), (0.235, 0.135, 1.3), 0.13)
        return common(body(p) + 0.030, zone, 0.02)

    def mouth(p):
        return common(body(p) + 0.07, mouth_zone(p, 0.01), 0.02)

    white = lambda p: mix(rgb(0xf3f5f8), rgb(0xc9d0da), smooth(0.2, -1.4, p[..., 1]) * 0.6)
    return [
        Part(upper, (-1.5, -1.6, -1.45), (1.5, 2.05, 0.75), 0.028, white, 0.20),
        Part(gills, (-1.12, -1.0, -0.8), (1.12, -0.45, 0.5), 0.013, rgb(0x0a0e16), 0.22),
        Part(chin, (-1.3, -2.1, -1.2), (1.3, -1.4, 0.6), 0.036, rgb(0x5b6472), 0.28, 0.9, jaw=1.0),
        Part(visor, (-1.4, -0.42, -1.1), (1.4, 0.48, 0.6), 0.034, rgb(0x04060b), 0.06),
        Part(ears, (-1.65, -0.5, -1.1), (1.65, 1.5, -0.15), 0.032, rgb(0x6b7585), 0.26, 1.0),
        Part(lights, (-1.6, -0.45, -1.05), (1.6, 1.6, -0.2), 0.026, rgb(0x2fd0ff), 0.3, glow=1.0, anim=PULSE),
        Part(eyes, (-0.85, -0.18, -0.3), (0.85, 0.24, 0.7), 0.026, rgb(0x2fd0ff), 0.2, glow=1.0, anim=EYE, param=lambda p: 0.5 + (p[..., 1] - 0.03) / 0.27),
        Part(lambda p: np.maximum(body(p) + 0.12, p[..., 1] + 1.38), (-1.2, -1.95, -1.1), (1.2, -1.3, 0.5), 0.05, rgb(0x05070a), 0.7, jaw=lambda p: 0.7 * smooth(-1.4, -1.6, p[..., 1])),
        Part(lambda p: common(body(p) - 0.068, box(p, (0.0, 0.82, 0.4), (0.055, 0.16, 1.2), 0.05), 0.01), (-0.12, 0.6, -0.2), (0.12, 1.05, 0.6), 0.02, rgb(0x2fd0ff), 0.3, glow=1.0, anim=PULSE),
        Part(mouth, (-0.62, -1.4, -0.2), (0.62, -0.85, 0.7), 0.024, rgb(0x2fd0ff), 0.25, glow=1.0, anim=BARS, param=lambda p: np.abs(p[..., 1] + 1.12) / 0.19),
    ]


# Neon -----------------------------------------------------------------------------------------------------------------

def neon():
    def body(p):
        d = shell(p, 0.12)
        d = common(d, box(p, (0.0, -0.02, -0.4), (1.5, 1.72, 1.6), 0.5), 0.3)
        q = mirrored(p)
        d = union(d, capsule(p, (0.0, 0.05, 0.12), (0.0, -0.55, 0.38), 0.10, 0.14), 0.22)
        d = cut(d, ellipsoid(q, (0.50, 0.0, 0.42), (0.34, 0.24, 0.20)), 0.2)
        return d

    def line(points, radius, offset=0.012):
        laid = project(points, offset, body)
        return lambda p: tube(p, laid, [radius] * len(laid))

    def eyes():
        first = line([(0.27, 0.24), (0.42, 0.09), (0.50, 0.01), (0.58, -0.07), (0.73, -0.22)], 0.036)
        second = line([(0.27, -0.22), (0.42, -0.07), (0.50, 0.01), (0.58, 0.09), (0.73, 0.24)], 0.036)
        return lambda p: np.minimum(first(mirrored(p)), second(mirrored(p)))

    def smile():
        x = np.linspace(0.0, 0.86, 15)
        y = -1.18 + 0.44 * (x / 0.86) ** 2.1
        lips = line(np.stack([x, y], 1), 0.034)
        stitches = []
        for at in (0.0, 0.17, 0.34, 0.51, 0.67):
            y0 = -1.18 + 0.44 * (at / 0.86) ** 2.1
            slope = 0.44 * 2.1 / 0.86 * (at / 0.86) ** 1.1
            n = np.array([-slope, 1.0]) / np.hypot(slope, 1.0)
            t = np.linspace(-0.135, 0.135, 5)[:, None]
            stitches.append(line(np.array([at, y0]) + n * t, 0.024))

        def shape(p):
            q = mirrored(p)
            d = lips(q)
            for stitch in stitches:
                d = np.minimum(d, stitch(q))
            return d
        return shape
    black = lambda p: rgb(0x0a0a0f)
    jaw = lambda p: 0.8 * smooth(-0.80, -1.55, p[..., 1]) * smooth(-0.9, 0.1, p[..., 2])
    return [
        Part(body, (-1.5, -2.0, -1.45), (1.5, 1.85, 0.75), 0.036, black, 0.16, jaw=jaw),
        Part(eyes(), (-0.85, -0.32, -0.2), (0.85, 0.34, 0.6), 0.019, rgb(0xff2e88), 0.3, glow=1.0, anim=RAINBOW, param=lambda p: 0.02 + 0.10 * np.abs(p[..., 0])),
        Part(smile(), (-0.98, -1.42, -0.4), (0.98, -0.6, 0.65), 0.018, rgb(0x20e0ff), 0.3, glow=1.0, anim=RAINBOW, param=lambda p: 0.42 + 0.16 * np.abs(p[..., 0]), jaw=jaw),
    ]


# Kitsune --------------------------------------------------------------------------------------------------------------

def fox():
    def eye_hole(q):
        return ellipsoid(turned(q, (0.50, -0.01, 0.12), 'z', 24), (0.50, -0.01, 0.12), (0.30, 0.092, 0.30))

    def face(p):
        q = mirrored(p)
        d = shell(p, 0.09)
        d = common(d, box(p, (0.0, 0.10, -0.4), (1.5, 1.26, 1.6), 0.6), 0.3)
        d = union(d, tube(p, [(0.0, 0.05, 0.05), (0.0, -0.50, 0.42), (0.0, -0.74, 0.80)], [0.30, 0.27, 0.15], 0.15), 0.35)
        d = union(d, ellipsoid(q, (0.66, -0.46, -0.10), (0.44, 0.34, 0.36)), 0.25)
        d = union(d, tube(q, [(0.20, 0.13, 0.26), (0.50, 0.24, 0.18), (0.86, 0.42, -0.10)], [0.06, 0.07, 0.04], 0.05), 0.10)
        d = cut(d, eye_hole(q), 0.04)
        # Only down to the upper lip: the wearer's own mouth talks.
        return cut(d, ellipsoid(p, (0.0, -1.62, 0.10), (1.02, 0.80, 1.4)), 0.06)

    def ear(p):
        q = turned(mirrored(p), (0.78, 1.22, -0.42), 'z', 17)
        d = ellipsoid(q, (0.78, 1.52, -0.42), (0.40, 0.98, 0.26))
        d = np.maximum(d, 0.72 - q[..., 1])
        return cut(d, scoop(q), 0.06)

    def scoop(q):
        return ellipsoid(q, (0.78, 1.46, -0.08), (0.25, 0.70, 0.26))

    def nose(p):
        return ellipsoid(p, (0.0, -0.655, 0.90), (0.115, 0.085, 0.085))

    def paint(p):
        q = mirrored(p)
        red, ink, gold = rgb(0xd2152c), rgb(0x0b0608), rgb(0xe7a632)
        c = np.broadcast_to(rgb(0xf8f4ee), p.shape).copy()

        def stroke(c, points, widths, color):
            laid = np.asarray(points, dtype=F)
            flat = np.concatenate([q[..., :2], np.zeros(q.shape[:-1] + (1,), dtype=F)], -1)
            d = tube(flat, [(a, b, 0.0) for a, b in laid], widths)
            return mix(c, color, smooth(0.016, -0.016, d))
        c = stroke(c, bezier((0.0, 0.42, 0), (0.05, 0.66, 0), (0.05, 0.86, 0), (0.0, 1.16, 0), 8)[:, :2], taper(0.075, 0.015, 8), red)
        c = stroke(c, bezier((0.20, 0.36, 0), (0.36, 0.56, 0), (0.40, 0.76, 0), (0.36, 1.04, 0), 8)[:, :2], taper(0.055, 0.01, 8), red)
        for i in range(3):
            y = -0.44 - 0.17 * i
            c = stroke(c, bezier((0.52, y, 0), (0.70, y + 0.02, 0), (0.88, y + 0.10, 0), (1.06, y + 0.24, 0), 8)[:, :2], taper(0.045, 0.012, 8), red)
        rim = eye_hole(q)
        near = p[..., 2] > -0.35
        c = mix(c, red, smooth(0.115, 0.095, rim) * near)
        c = mix(c, ink, smooth(0.050, 0.032, rim) * near)
        inside = smooth(0.05, 0.0, scoop(turned(mirrored(p), (0.78, 1.22, -0.42), 'z', 17))) * smooth(0.80, 0.95, p[..., 1])
        c = mix(c, red, inside)
        return mix(c, ink, smooth(1.88, 2.06, p[..., 1]))
    eyes = lambda p: ellipsoid(turned(mirrored(p), (0.50, -0.01, -0.02), 'z', 24), (0.50, -0.01, -0.02), (0.32, 0.12, 0.08))

    def bells(p):
        q = mirrored(p)
        d = np.minimum(sphere(q, (1.18, -0.78, -0.18), 0.13), sphere(q, (1.20, -1.06, -0.18), 0.10))
        d = np.minimum(d, torus(q, (1.18, -0.78, -0.18), 'y', 0.13, 0.022))
        return np.minimum(d, capsule(q, (1.14, -0.40, -0.26), (1.18, -0.78, -0.18), 0.022))
    return [
        Part(face, (-1.5, -1.45, -1.45), (1.5, 1.7, 1.15), 0.0245, paint, 0.16),
        Part(ear, (-1.6, 0.6, -0.85), (1.6, 2.5, 0.05), 0.032, paint, 0.2),
        Part(nose, (-0.2, -0.8, 0.75), (0.2, -0.5, 1.05), 0.022, rgb(0x0b0608), 0.1),
        Part(bells, (-1.4, -1.25, -0.45), (1.4, -0.3, 0.05), 0.022, rgb(0xf0b23c), 0.2, 1.0),
        Part(eyes, (-0.95, -0.3, -0.2), (0.95, 0.3, 0.12), 0.028, rgb(0xffb52a), 0.3, glow=0.95, anim=EYE, param=lambda p: 0.5 + (p[..., 1] + 0.01 - (mirrored(p)[..., 0] - 0.5) * 0.44) / 0.22),
    ]


# Alien ----------------------------------------------------------------------------------------------------------------

def alien():
    def eye(p, grow=0.0):
        q = turned(mirrored(p), (0.56, 0.02, 0.10), 'z', 26)
        return ellipsoid(turned(q, (0.56, 0.02, 0.10), 'y', 22), (0.56, 0.02, 0.10), (0.50 + grow, 0.32 + grow, 0.24 + grow))

    def face(p):
        q = mirrored(p)
        d = ellipsoid(p, (0.0, 0.78, -0.80), (1.46, 1.36, 1.30))
        d = union(d, common(shell(p, 0.13), box(p, (0.0, -0.9, -0.4), (1.2, 1.1, 1.3), 0.5), 0.3), 0.5)
        d = union(d, ellipsoid(p, (0.0, -1.40, -0.12), (0.40, 0.42, 0.42)), 0.4)
        d = union(d, tube(q, [(0.12, 0.34, 0.34), (0.56, 0.46, 0.28), (1.06, 0.56, -0.14)], [0.07, 0.09, 0.05], 0.05), 0.2)
        d = cut(d, eye(p, 0.045), 0.10)
        d = union(d, capsule(p, (0.0, 0.0, 0.26), (0.0, -0.52, 0.42), 0.05, 0.08), 0.2)
        d = cut(d, ellipsoid(q, (0.055, -0.62, 0.50), (0.024, 0.055, 0.10)), 0.03)
        d = cut(d, ellipsoid(p, (0.0, -1.075, 0.36), (0.25, 0.048, 0.26)), 0.06)
        # Veins over the big forehead.
        for points in ([(0.30, 1.0, 0.44), (0.46, 1.35, 0.22), (0.40, 1.70, -0.16)], [(0.46, 1.35, 0.22), (0.78, 1.52, -0.05), (0.98, 1.56, -0.40)]):
            d = union(d, tube(q, points, [0.022, 0.026, 0.012]), 0.09)
        return d

    def skin(p):
        q = mirrored(p)
        c = mix(rgb(0x7fbf5a), rgb(0x3f8a4c), smooth(-0.2, 1.8, p[..., 1]))
        c = mix(c, rgb(0xb9dd8a), smooth(0.9, 0.0, q[..., 0]) * smooth(0.2, -1.4, p[..., 1]) * 0.6)
        random = np.random.RandomState(7)
        spots = np.zeros(p.shape[:-1], dtype=F)
        for _ in range(46):
            x, y, r = random.uniform(-1.4, 1.4), random.uniform(-1.3, 2.0), random.uniform(0.04, 0.13)
            spots = np.maximum(spots, smooth(1.0, 0.55, np.sqrt((p[..., 0] - x) ** 2 + (p[..., 1] - y) ** 2) / r))
        c = mix(c, rgb(0x2c6a45), spots * 0.55 * smooth(-0.5, 0.0, np.abs(p[..., 0]) + p[..., 1] * 0.6))
        return mix(c, rgb(0x1f4a30), smooth(0.10, 0.0, eye(p)) * 0.8)

    def antenna(p):
        q = mirrored(p)
        return tube(q, bezier((0.42, 1.90, -0.40), (0.52, 2.10, -0.20), (0.70, 2.20, -0.10), (0.86, 2.30, 0.0), 8), taper(0.06, 0.035, 8), 0.02)
    jaw = lambda p: smooth(-1.04, -1.22, p[..., 1]) * smooth(-0.6, 0.0, p[..., 2])
    return [
        Part(face, (-1.7, -2.0, -1.5), (1.7, 2.3, 0.8), 0.036, skin, 0.30, jaw=jaw),
        Part(lambda p: ellipsoid(p, (0.0, -1.16, 0.02), (0.36, 0.26, 0.24)), (-0.5, -1.5, -0.3), (0.5, -0.85, 0.3), 0.04, rgb(0x1b0a12), 0.6),
        Part(eye, (-1.2, -0.5, -0.35), (1.2, 0.55, 0.5), 0.030, lambda p: mix(rgb(0x04040a), rgb(0x1a0f3a), smooth(-0.2, 0.3, p[..., 1])), 0.04),
        Part(antenna, (-1.05, 1.7, -0.6), (1.05, 2.45, 0.15), 0.026, rgb(0x4c9a50), 0.35),
        Part(lambda p: sphere(mirrored(p), (0.89, 2.33, 0.02), 0.125), (-1.1, 2.1, -0.2), (1.1, 2.55, 0.25), 0.028, rgb(0xb6ff3c), 0.3, glow=1.0, anim=PULSE),
    ]


# Gas mask -------------------------------------------------------------------------------------------------------------

def gas():
    def tilt(q):
        return turned(turned(q, (0.52, 0.0, 0.10), 'y', 16), (0.52, 0.0, 0.10), 'x', -4)

    def rubber(p):
        q = mirrored(p)
        d = shell(p, 0.13)
        d = common(d, box(p, (0.0, -0.10, -0.5), (1.5, 1.52, 1.6), 0.5), 0.3)
        d = union(d, ellipsoid(p, (0.0, -0.92, 0.12), (0.62, 0.58, 0.52)), 0.25)
        d = union(d, capsule(p, (0.0, 0.30, 0.12), (0.0, -0.45, 0.42), 0.14, 0.24), 0.2)
        d = union(d, cylinder(tilt(q), (0.52, 0.0, 0.14), 'z', 0.44, 0.16, 0.08), 0.12)
        # The folds between the lenses and the filter.
        folds = np.sin((p[..., 1] + 0.1 * np.abs(p[..., 0])) * 34.0) * bump(p, (0.0, -0.42, 0.45), (0.5, 0.20, 0.5))
        d = d + 0.016 * folds
        for x, y in ((1.05, 0.62), (1.12, -0.52)):
            d = union(d, capsule(q, (x - 0.25, y * 0.9, -0.10), (x + 0.35, y * 1.15, -0.95), 0.10, 0.10), 0.06)
        return d

    def rims(p):
        q = tilt(mirrored(p))
        d = torus(q, (0.52, 0.0, 0.32), 'z', 0.375, 0.052)
        for i in range(8):
            a = i * np.pi / 4 + 0.39
            d = np.minimum(d, cylinder(q, (0.52 + 0.375 * np.cos(a), 0.375 * np.sin(a), 0.35), 'z', 0.038, 0.045, 0.012))
        return d

    def lenses(p):
        q = tilt(mirrored(p))
        return ellipsoid(q, (0.52, 0.0, 0.27), (0.37, 0.37, 0.10))

    def filters(p):
        q = turned(p, (0.0, -1.00, 0.62), 'x', 14)
        d = cylinder(q, (0.0, -1.00, 0.72), 'z', 0.42, 0.20, 0.05)
        ribs = np.sin(np.arctan2(q[..., 1] + 1.0, q[..., 0]) * 26.0)
        d = d + 0.010 * ribs * smooth(0.36, 0.42, np.sqrt(q[..., 0] ** 2 + (q[..., 1] + 1.0) ** 2))
        r = np.sqrt(q[..., 0] ** 2 + (q[..., 1] + 1.0) ** 2)
        grille = np.maximum(np.abs(np.sin(r * 34.0)) * 0.03 - 0.012, r - 0.31)
        return np.maximum(d, -np.maximum(grille, 0.885 - q[..., 2]))

    def lamp(p):
        q = turned(p, (0.0, -1.00, 0.62), 'x', 14)
        return np.minimum(torus(q, (0.0, -1.00, 0.89), 'z', 0.345, 0.020), sphere(q, (0.0, -1.0, 0.90), 0.055))

    def side(p):
        q = mirrored(p)
        d = cylinder(turned(q, (0.92, -1.10, -0.02), 'y', 52), (0.92, -1.10, -0.02), 'z', 0.27, 0.15, 0.05)
        return np.minimum(d, cylinder(turned(q, (0.92, -1.10, -0.02), 'y', 52), (0.92, -1.10, 0.13), 'z', 0.17, 0.05, 0.02))

    def buckles(p):
        q = mirrored(p)
        return np.minimum(box(turned(q, (1.10, 0.62, -0.36), 'y', 60), (1.10, 0.62, -0.36), (0.13, 0.14, 0.05), 0.03), box(turned(q, (1.16, -0.52, -0.36), 'y', 60), (1.16, -0.52, -0.36), (0.13, 0.13, 0.05), 0.03))
    return [
        Part(rubber, (-1.6, -1.85, -1.45), (1.6, 1.75, 0.9), 0.034, lambda p: mix(rgb(0x2b2f2a), rgb(0x161916), smooth(0.8, -1.2, p[..., 1])), 0.52),
        Part(rims, (-1.1, -0.55, -0.05), (1.1, 0.55, 0.6), 0.023, rgb(0x9aa3a8), 0.24, 1.0),
        Part(lenses, (-1.0, -0.45, -0.05), (1.0, 0.45, 0.55), 0.028, rgb(0xff7a18), 0.04, 0.2, glow=lambda p: 0.04 + 0.30 * smooth(0.30, -0.36, p[..., 1])),
        Part(filters, (-0.55, -1.6, 0.35), (0.55, -0.4, 1.15), 0.024, lambda p: mix(rgb(0x6d7466), rgb(0x3d4238), smooth(0.75, 0.55, p[..., 2])), 0.36, 0.85),
        Part(side, (-1.35, -1.5, -0.45), (1.35, -0.7, 0.35), 0.030, rgb(0x59604f), 0.36, 0.85),
        Part(buckles, (-1.4, -0.75, -0.65), (1.4, 0.85, -0.1), 0.026, rgb(0xb9c0c4), 0.25, 1.0),
        Part(lamp, (-0.45, -1.45, 0.6), (0.45, -0.55, 1.12), 0.018, rgb(0x6cff4a), 0.3, glow=1.0, anim=PULSE),
    ]


# Boss -----------------------------------------------------------------------------------------------------------------

def boss():
    lift = 1.24

    def bent(p):
        # The crown sits tilted back on the head.
        return turned(p, (0.0, lift, -0.9), 'x', -9)

    def crown(p):
        q = bent(p)
        a = np.arctan2(q[..., 0], q[..., 2] + 0.95)
        r = np.sqrt((q[..., 0] / 1.0) ** 2 + (q[..., 2] + 0.95) ** 2)
        h = q[..., 1] - lift
        spikes = np.abs(((a / (2 * np.pi) * 9.0) % 1.0) - 0.5) * 2.0
        top = 0.30 + 0.62 * (1.0 - np.minimum(spikes, 1.0) ** 0.85) + 0.0 * a
        ring = np.abs(r - (1.16 + 0.10 * h)) - 0.045
        d = common(ring, np.maximum((h - top) * 0.62, -h - 0.10), 0.05) * 0.8
        band = lambda y, w: np.sqrt((r - (1.17 + 0.10 * y)) ** 2 + (h - y) ** 2) - w
        d = np.minimum(d, band(-0.08, 0.075))
        return np.minimum(d, band(0.24, 0.045))

    def around(count, shift, height, radius):
        result = []
        for i in range(count):
            a = (i + shift) / count * 2 * np.pi
            result.append((radius * np.sin(a), lift + height, -0.95 + radius * np.cos(a)))
        return result

    def beads(p):
        q = bent(p)
        d = None
        # `spikes` is 1 at whole ninths and 0 between them.
        for c in around(9, 0.5, 0.96, 1.255):
            e = sphere(q, c, 0.085)
            d = e if d is None else np.minimum(d, e)
        return d

    def gems(which):
        def shape(p):
            q = bent(p)
            d = None
            for i, c in enumerate(around(18, 0.5, 0.08, 1.215)):
                if i % 2 != which:
                    continue
                e = ellipsoid(q, c, (0.085, 0.085, 0.085))
                d = e if d is None else np.minimum(d, e)
            return d
        return shape

    def lens_zone(q, grow=0.0):
        # A wayfarer: wide at the top, narrower below.
        x = (q[..., 0] - 0.55) / (1.0 + 0.16 * (q[..., 1] + 0.02) / 0.32)
        d = np.maximum(np.abs(x) - (0.44 + grow - 0.18), np.abs(q[..., 1] + 0.02) - (0.31 + grow - 0.18))
        outside = np.sqrt(np.maximum(np.abs(x) - (0.44 + grow - 0.18), 0) ** 2 + np.maximum(np.abs(q[..., 1] + 0.02) - (0.31 + grow - 0.18), 0) ** 2)
        return np.minimum(d, 0.0) + outside - 0.18

    def front(q):
        return q[..., 2] - (0.36 - 0.16 * q[..., 0] ** 2)

    def lenses(p):
        q = mirrored(p)
        return np.maximum(lens_zone(q), np.abs(front(q)) - 0.022) * 0.9

    def frame(p):
        q = mirrored(p)
        d = common(common(lens_zone(q, 0.070), -lens_zone(q, -0.012), 0.05), np.abs(front(q)) - 0.055, 0.06) * 0.9
        d = np.minimum(d, tube(p, [(-0.16, 0.10, 0.37), (0.0, 0.14, 0.40), (0.16, 0.10, 0.37)], [0.045, 0.04, 0.045]))
        return np.minimum(d, tube(q, [(1.03, 0.15, 0.20), (1.16, 0.14, 0.02), (1.22, 0.10, -0.6), (1.22, 0.02, -1.2)], [0.05, 0.05, 0.042, 0.04]))

    def chain(p):
        q = mirrored(p)
        path = bezier((1.02, -1.70, -0.75), (0.86, -2.02, -0.05), (0.42, -2.24, 0.22), (0.0, -2.28, 0.28), 60)
        d = None
        steps = np.cumsum(np.r_[0, length(np.diff(path, axis=0))])
        for i, s in enumerate(np.arange(0.0, steps[-1], 0.105)):
            c = [np.interp(s, steps, path[:, j]) for j in range(3)]
            e = torus(q, c, 'z' if i % 2 else 'y', 0.062, 0.027)
            d = e if d is None else np.minimum(d, e)
        return d
    gold = rgb(0xffb92e)
    low, high = (-1.45, 1.1, -1.5), (1.45, 2.75, 0.55)
    return [
        Part(crown, low, high, 0.026, gold, 0.18, 1.0),
        Part(beads, low, high, 0.030, rgb(0xfff2df), 0.08),
        Part(gems(0), (-1.4, 1.2, -1.5), (1.4, 1.9, 0.5), 0.026, rgb(0xe00f3a), 0.04, glow=0.22),
        Part(gems(1), (-1.4, 1.2, -1.5), (1.4, 1.9, 0.5), 0.026, rgb(0x1466ff), 0.04, glow=0.22),
        Part(lenses, (-1.15, -0.45, -0.05), (1.15, 0.4, 0.5), 0.022, lambda p: mix(rgb(0x07070c), rgb(0x2a1a4a), smooth(-0.2, 0.3, p[..., 1])), 0.03, 0.35),
        Part(frame, (-1.35, -0.5, -1.45), (1.35, 0.45, 0.55), 0.017, gold, 0.16, 1.0),
    ]


MASKS = {'robot': robot, 'demon': demon, 'skull': skull, 'neon': neon, 'fox': fox, 'alien': alien, 'gas': gas, 'boss': boss}


def wearer():
    """Somebody to try the masks on, and the shape that hides what is behind the head."""
    tone = lambda p: mix(rgb(0xd9a58a), rgb(0xb9705c), bump(mirrored(p), (0.0, -1.08, 0.3), (0.30, 0.09, 0.4)))
    return [Part(head, (-1.4, -2.0, -2.6), (1.4, 2.0, 0.7), 0.06, tone, 0.5)]


if __name__ == '__main__':
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'submodules', 'RealGram', 'RealGramMasks', 'Resources')
    os.makedirs(out, exist_ok=True)
    for name in sys.argv[1:] or list(MASKS) + ['head']:
        vertices, triangles = build((MASKS.get(name) or wearer)(), -9.0 if name == 'head' else -1.35)
        save(os.path.join(out, name + '.rgmask'), vertices, triangles)

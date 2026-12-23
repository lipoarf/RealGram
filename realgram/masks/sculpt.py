"""Sculpting for RealGram's masks: shapes as distance functions, turned into meshes with a material in every vertex.

Units are the distance between the pupils. The origin is between the eyes, x to the viewer's right, y up, z towards the
viewer. No textures: a mask stays sharp at any size.
"""
import struct
import numpy as np

F = np.float32


def V(*values):
    return np.array(values, dtype=F)


def length(p):
    return np.sqrt((p * p).sum(-1))


# Shapes ---------------------------------------------------------------------------------------------------------------

def sphere(p, center, radius):
    return length(p - V(*center)) - F(radius)


def ellipsoid(p, center, radii):
    q = p - V(*center)
    r = V(*radii)
    k0 = length(q / r)
    k1 = length(q / (r * r))
    return k0 * (k0 - 1.0) / np.maximum(k1, 1e-4)


def box(p, center, half, radius=0.0, power=2):
    q = np.abs(p - V(*center)) - (V(*half) - F(radius))
    outside = np.maximum(q, 0.0)
    return (outside ** power).sum(-1) ** (1.0 / power) + np.minimum(q.max(-1), 0.0) - F(radius)


def capsule(p, a, b, ra, rb=None):
    rb = ra if rb is None else rb
    a, b = V(*a), V(*b)
    pa, ba = p - a, b - a
    h = np.clip((pa * ba).sum(-1) / (ba * ba).sum(), 0.0, 1.0)
    return length(pa - h[..., None] * ba) - (ra + (rb - ra) * h)


def tube(p, points, radii, blend=0.0):
    """A bent, tapering tube through `points`."""
    points = [np.asarray(q, dtype=F) for q in points]
    d = None
    for i in range(len(points) - 1):
        e = capsule(p, points[i], points[i + 1], radii[i], radii[i + 1])
        d = e if d is None else (np.minimum(d, e) if blend == 0.0 else union(d, e, blend))
    return d


def bezier(a, b, c, d, count=12):
    t = np.linspace(0.0, 1.0, count)[:, None]
    a, b, c, d = map(lambda v: np.asarray(v, dtype=F), (a, b, c, d))
    return (1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b + 3 * (1 - t) * t ** 2 * c + t ** 3 * d


def taper(start, end, count=12, power=1.0):
    return start + (end - start) * np.linspace(0.0, 1.0, count) ** power


def torus(p, center, axis, major, minor):
    q = p - V(*center)
    i = 'xyz'.index(axis)
    along = q[..., i]
    others = [j for j in range(3) if j != i]
    ring = np.sqrt(q[..., others[0]] ** 2 + q[..., others[1]] ** 2) - major
    return np.sqrt(ring ** 2 + along ** 2) - minor


def cylinder(p, center, axis, radius, half, rounding=0.0):
    q = p - V(*center)
    i = 'xyz'.index(axis)
    others = [j for j in range(3) if j != i]
    dx = np.sqrt(q[..., others[0]] ** 2 + q[..., others[1]] ** 2) - (radius - rounding)
    dy = np.abs(q[..., i]) - (half - rounding)
    return np.minimum(np.maximum(dx, dy), 0.0) + np.sqrt(np.maximum(dx, 0.0) ** 2 + np.maximum(dy, 0.0) ** 2) - rounding


def union(a, b, k=0.0):
    if k <= 0.0:
        return np.minimum(a, b)
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * h * k / 6.0


def cut(a, b, k=0.0):
    """`a` without `b`."""
    return -union(-a, b, k)


def common(a, b, k=0.0):
    return -union(-a, -b, k)


def bump(p, center, radii):
    """A smooth hill of height 1 at `center`."""
    q = (p - V(*center)) / V(*radii)
    return np.exp(-(q * q).sum(-1))


def smooth(low, high, value):
    t = np.clip((value - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mirrored(p):
    """Folds the left half over the right one: whatever is built at x > 0 appears on both sides."""
    q = p.copy()
    q[..., 0] = np.abs(q[..., 0])
    return q


def turned(p, center, axis, degrees):
    """`p` as seen by a shape turned by `degrees` around `axis` through `center`."""
    q = p - V(*center)
    a = np.radians(degrees)
    c, s = np.cos(a), np.sin(a)
    i = 'xyz'.index(axis)
    j, k = (i + 1) % 3, (i + 2) % 3
    r = q.copy()
    r[..., j] = c * q[..., j] + s * q[..., k]
    r[..., k] = -s * q[..., j] + c * q[..., k]
    return r + V(*center)


# The head the masks are worn on -----------------------------------------------------------------------------------------

def head(p):
    q = mirrored(p)
    d = ellipsoid(q, (0.0, 0.42, -1.12), (1.14, 1.36, 1.34))
    d = union(d, ellipsoid(q, (0.0, -0.55, -0.62), (0.94, 1.12, 0.86)), 0.35)
    d = union(d, ellipsoid(q, (0.0, -1.42, -0.18), (0.42, 0.38, 0.42)), 0.35)
    d = union(d, ellipsoid(q, (0.62, -0.42, -0.30), (0.36, 0.32, 0.36)), 0.3)
    d = union(d, ellipsoid(q, (0.0, -1.05, 0.02), (0.44, 0.30, 0.30)), 0.25)
    d = union(d, capsule(q, (0.0, 0.12, 0.02), (0.0, -0.58, 0.32), 0.12, 0.17), 0.16)
    d = union(d, ellipsoid(q, (0.13, -0.66, 0.20), (0.13, 0.11, 0.15)), 0.08)
    d = union(d, ellipsoid(q, (0.42, 0.28, -0.06), (0.42, 0.14, 0.22)), 0.2)
    d = cut(d, ellipsoid(q, (0.50, 0.0, 0.10), (0.26, 0.13, 0.16)), 0.12)
    d = union(d, sphere(q, (0.50, 0.0, -0.17), 0.19), 0.02)
    return d


def shell(p, offset):
    """The face without its features, `offset` thicker: what a mask is cut from."""
    q = mirrored(p)
    d = ellipsoid(q, (0.0, 0.42, -1.12), (1.14, 1.36, 1.34))
    d = union(d, ellipsoid(q, (0.0, -0.55, -0.55), (0.96, 1.18, 0.90)), 0.6)
    d = union(d, ellipsoid(q, (0.0, -1.30, -0.22), (0.50, 0.46, 0.46)), 0.5)
    return d - offset


# From shapes to meshes --------------------------------------------------------------------------------------------------

STATIC, EYE, BARS, RAINBOW, PULSE = 0, 1, 2, 3, 4


class Part:
    def __init__(self, shape, low, high, step, color, rough=0.4, metal=0.0, glow=0.0, jaw=0.0, anim=STATIC, param=0.0, flat=False):
        self.shape, self.low, self.high, self.step = shape, low, high, step
        self.color, self.rough, self.metal, self.glow = color, rough, metal, glow
        self.jaw, self.anim, self.param, self.flat = jaw, anim, param, flat


def surface(shape, low, high, step):
    """Surface nets: a vertex in every cell the surface passes through, then moved onto the surface itself."""
    low, high = np.asarray(low, dtype=F), np.asarray(high, dtype=F)
    n = np.maximum(np.ceil((high - low) / step).astype(int) + 1, 4)
    axes = [low[i] + np.arange(n[i], dtype=F) * F(step) for i in range(3)]
    values = np.empty(n, dtype=F)
    for start in range(0, n[0], 16):
        grid = np.stack(np.meshgrid(axes[0][start:start + 16], axes[1], axes[2], indexing='ij'), -1).astype(F)
        values[start:start + 16] = shape(grid)
    inside = values < 0.0
    corners = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    m = n - 1

    def corner(array, c):
        return array[c[0]:c[0] + m[0], c[1]:c[1] + m[1], c[2]:c[2] + m[2]]
    count = sum(corner(inside, c).astype(np.int8) for c in corners)
    cells = np.argwhere((count > 0) & (count < 8))
    if len(cells) == 0:
        raise ValueError('an empty part')
    index = np.full(m, -1, dtype=np.int32)
    index[tuple(cells.T)] = np.arange(len(cells))
    total = np.zeros((len(cells), 3), dtype=F)
    crossings = np.zeros(len(cells), dtype=F)
    for axis in range(3):
        for c in corners:
            if c[axis] == 1:
                continue
            e = list(c)
            e[axis] = 1
            va = values[tuple((cells + np.array(c)).T)]
            vb = values[tuple((cells + np.array(e)).T)]
            crossing = (va < 0) != (vb < 0)
            t = np.where(crossing, va / np.where(crossing, va - vb, 1.0), 0.0)
            place = np.tile(np.array(c, dtype=F), (len(cells), 1))
            place[:, axis] = t
            total += place * crossing[:, None]
            crossings += crossing
    vertices = low + (cells + total / crossings[:, None]) * F(step)

    quads = []
    for axis in range(3):
        j, k = (axis + 1) % 3, (axis + 2) % 3
        a = [slice(None)] * 3
        b = [slice(None)] * 3
        a[axis], b[axis] = slice(0, -1), slice(1, None)
        ia, ib = inside[tuple(a)], inside[tuple(b)]
        edges = np.argwhere(ia != ib)
        edges = edges[(edges[:, j] > 0) & (edges[:, k] > 0) & (edges[:, j] < m[j]) & (edges[:, k] < m[k])]
        flip = ia[tuple(edges.T)]
        around = []
        for dj, dk in ((-1, -1), (0, -1), (0, 0), (-1, 0)):
            cell = edges.copy()
            cell[:, j] += dj
            cell[:, k] += dk
            around.append(index[tuple(cell.T)])
        quad = np.stack(around, 1)
        quad[~flip] = quad[~flip][:, ::-1]
        quads.append(quad)
    quads = np.concatenate(quads)
    quads = quads[(quads >= 0).all(1)]
    for _ in range(3):
        d = shape(vertices)
        move = np.clip(d, -step * 0.5, step * 0.5)
        vertices = vertices - gradient(shape, vertices, step * 0.25) * move[:, None]
    return vertices.astype(F), quads


def gradient(shape, points, h):
    g = np.zeros_like(points)
    for axis in range(3):
        offset = np.zeros(3, dtype=F)
        offset[axis] = h
        g[:, axis] = shape(points + offset) - shape(points - offset)
    return g / np.maximum(length(g), 1e-6)[:, None]


def value(what, points, width=None):
    """A material's number or colour, a constant or a function of the place."""
    result = what(points) if callable(what) else what
    result = np.asarray(result, dtype=F)
    if width is None:
        return np.broadcast_to(result, (len(points),)).copy()
    return np.broadcast_to(result, (len(points), width)).copy()


def rgb(code):
    return V((code >> 16 & 255) / 255.0, (code >> 8 & 255) / 255.0, (code & 255) / 255.0)


def mix(a, b, t):
    t = np.asarray(t, dtype=F)[..., None]
    return a * (1.0 - t) + b * t


def build(parts, back=-1.35):
    """All the parts as one mesh; what lies behind `back`, where the camera never looks, is left out."""
    all_vertices, all_triangles, first = [], [], 0
    shapes = [part.shape for part in parts if not part.flat]

    def whole(points):
        d = shapes[0](points)
        for shape in shapes[1:]:
            d = np.minimum(d, shape(points))
        return d
    for part in parts:
        points, quads = surface(part.shape, part.low, part.high, part.step)
        quads = quads[(points[quads][:, :, 2] > back).any(1)]
        used = np.unique(quads)
        remap = np.full(len(points), -1, dtype=np.int64)
        remap[used] = np.arange(len(used))
        points, quads = points[used], remap[quads]
        normals = gradient(part.shape, points, max(part.step * 0.55, 0.008))
        shade = np.zeros(len(points), dtype=F)
        weight = 1.0
        for i in range(1, 6):
            reach = 0.045 * i
            shade += weight * np.maximum(reach - whole(points + normals * reach), 0.0)
            weight *= 0.72
        shade = np.clip(1.0 - 2.6 * shade, 0.0, 1.0)
        if part.flat:
            shade[:] = 1.0
        # The shorter diagonal keeps ridges smooth.
        a, b, c, d = (points[quads[:, i]] for i in range(4))
        short = length(a - c) <= length(b - d)
        triangles = np.concatenate([
            quads[short][:, [0, 1, 2]], quads[short][:, [0, 2, 3]],
            quads[~short][:, [0, 1, 3]], quads[~short][:, [1, 2, 3]]])
        record = np.zeros(len(points), dtype=VERTEX)
        record['position'] = np.clip(np.round(points * 8192.0), -32767, 32767)
        record['param'] = np.round(np.clip(value(part.param, points), 0.0, 1.0) * 65535.0)
        record['normal'] = np.round(normals * 127.0)
        record['jaw'] = np.round(np.clip(value(part.jaw, points), 0.0, 1.0) * 127.0)
        record['color'] = np.round(np.clip(value(part.color, points, 3), 0.0, 1.0) * 255.0)
        record['shade'] = np.round(shade * 255.0)
        record['rough'] = np.round(np.clip(value(part.rough, points), 0.03, 1.0) * 255.0)
        record['metal'] = np.round(np.clip(value(part.metal, points), 0.0, 1.0) * 255.0)
        record['glow'] = np.round(np.clip(value(part.glow, points), 0.0, 1.0) * 255.0)
        record['anim'] = part.anim
        all_vertices.append(record)
        all_triangles.append(triangles + first)
        first += len(points)
    return np.concatenate(all_vertices), np.concatenate(all_triangles).astype('<u4')


VERTEX = np.dtype([('position', '<i2', 3), ('param', '<u2'), ('normal', 'i1', 3), ('jaw', 'i1'), ('color', 'u1', 3), ('shade', 'u1'), ('rough', 'u1'), ('metal', 'u1'), ('glow', 'u1'), ('anim', 'u1')])


def save(path, vertices, triangles):
    assert VERTEX.itemsize == 20
    with open(path, 'wb') as file:
        file.write(struct.pack('<4sIII', b'RGMK', 1, len(vertices), len(triangles) * 3))
        file.write(vertices.tobytes())
        file.write(triangles.tobytes())
    print('%s: %d vertices, %d triangles, %d KB' % (path, len(vertices), len(triangles), (16 + len(vertices) * 20 + len(triangles) * 12) // 1024))

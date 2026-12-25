"""Modelling kit for the record player and its discs.

A part is plain numpy: points, exact normals, uv and faces. Blender renders and
bakes from it, and export.py writes the very same numbers for the app, so what
Cycles shows is what the phone draws.

Space is Blender's: x right, y away from the viewer, z up. One unit is the
radius of a twelve inch record. The spindle is the origin.
"""
import math
from dataclasses import dataclass, field

import numpy as np

TAU = 2 * math.pi


@dataclass
class Part:
    name: str
    v: np.ndarray
    n: np.ndarray
    f: list
    material: str = "paint"
    uv: np.ndarray | None = None
    ao: np.ndarray | None = None
    tags: dict = field(default_factory=dict)

    def moved(self, x=0.0, y=0.0, z=0.0):
        return Part(self.name, self.v + (x, y, z), self.n, self.f, self.material, self.uv, self.ao, self.tags)

    def turned(self, matrix):
        m = np.asarray(matrix, float)[:3, :3]
        return Part(self.name, self.v @ m.T, self.n @ m.T, self.f, self.material, self.uv, self.ao, self.tags)

    def triangles(self):
        out = []
        for face in self.f:
            for k in range(1, len(face) - 1):
                out.append((face[0], face[k], face[k + 1]))
        return np.asarray(out, int)


def norm(v):
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def rot(axis, degrees):
    a = math.radians(degrees)
    c, s = math.cos(a), math.sin(a)
    return np.array({
        "x": [[1, 0, 0], [0, c, -s], [0, s, c]],
        "y": [[c, 0, s], [0, 1, 0], [-s, 0, c]],
        "z": [[c, -s, 0], [s, c, 0], [0, 0, 1]],
    }[axis], float)


def merge(name, parts, material=None):
    v, n, f, uv, at = [], [], [], [], 0
    for p in parts:
        v.append(p.v)
        n.append(p.n)
        uv.append(p.uv if p.uv is not None else np.zeros((len(p.v), 2)))
        f += [tuple(i + at for i in face) for face in p.f]
        at += len(p.v)
    return Part(name, np.vstack(v), np.vstack(n), f, material or parts[0].material, np.vstack(uv))


# ---------------------------------------------------------------- lines


def path(points, seg=6, closed=False):
    """A polyline with rounded corners. Each point is (x, y) or (x, y, radius).

    Returns points and the normals to the right of the direction of travel. Arcs
    end exactly where the straight runs begin, so flat faces shade flat.
    """
    pts = [tuple(p) + (0.0,) * (3 - len(p)) for p in points]
    count = len(pts)
    out, normals = [], []

    def right(d):
        return np.array([d[1], -d[0]])

    for i, (x, y, r) in enumerate(pts):
        here = np.array([x, y], float)
        before = np.array(pts[i - 1][:2], float) if (closed or i > 0) else None
        after = np.array(pts[(i + 1) % count][:2], float) if (closed or i < count - 1) else None
        if before is None or after is None:
            d = norm(after - here) if before is None else norm(here - before)
            out.append(here)
            normals.append(right(d))
            continue
        a, b = norm(here - before), norm(after - here)
        turn = math.atan2(a[0] * b[1] - a[1] * b[0], float(a @ b))
        if abs(turn) < 1e-6:
            out.append(here)
            normals.append(right(a))
            continue
        if r <= 0:
            out += [here, here]
            normals += [right(a), right(b)]
            continue
        reach = r * math.tan(abs(turn) / 2)
        reach = min(reach, 0.499 * np.linalg.norm(here - before), 0.499 * np.linalg.norm(after - here))
        r = reach / math.tan(abs(turn) / 2)
        start = here - a * reach
        centre = start - right(a) * r * math.copysign(1, turn)
        steps = max(2, int(math.ceil(seg * abs(turn) / (math.pi / 2))))
        for k in range(steps + 1):
            t = turn * k / steps
            c, s = math.cos(t), math.sin(t)
            m = np.array([[c, -s], [s, c]]) @ right(a)
            out.append(centre + m * r * math.copysign(1, turn))
            normals.append(m)
    return np.asarray(out), np.asarray(normals)


def circle(r, count, start=0.0, sweep=TAU, centre=(0, 0)):
    a = start + np.arange(count) / count * sweep
    d = np.stack([np.cos(a), np.sin(a)], 1)
    return d * r + centre, d


# ---------------------------------------------------------------- surfaces


def lathe(name, profile, count=128, material="paint", seg=6, closed=False, uv_scale=1.0):
    """Turn (radius, height[, fillet]) points about z. Travel up the outside, so
    the right hand side is out."""
    p, m = path(profile, seg, closed)
    k = len(p)
    a = np.arange(count + 1) / count * TAU
    c, s = np.cos(a), np.sin(a)
    v = np.stack([np.outer(c, p[:, 0]), np.outer(s, p[:, 0]), np.tile(p[:, 1], (count + 1, 1))], -1).reshape(-1, 3)
    n = np.stack([np.outer(c, m[:, 0]), np.outer(s, m[:, 0]), np.tile(m[:, 1], (count + 1, 1))], -1).reshape(-1, 3)
    run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    uv = np.stack([np.repeat(a / TAU, k), np.tile(run * uv_scale, count + 1)], 1)
    f = []
    for i in range(count):
        for j in range(k - (0 if closed else 1)):
            q = (j + 1) % k
            if np.linalg.norm(p[j] - p[q]) < 1e-9:
                continue
            A, B, C, D = i * k + j, (i + 1) * k + j, (i + 1) * k + q, i * k + q
            if p[j][0] < 1e-9:
                f.append((A, C, D))
            elif p[q][0] < 1e-9:
                f.append((A, B, D))
            else:
                f.append((A, B, C, D))
    return Part(name, v, norm(n), f, material, uv)


def extrude(name, outline, out, profile, material="paint", seg=6, lid=True, base=False, holes=()):
    """Follow a closed outline with a (offset, height[, fillet]) profile, bottom to
    top. `out` holds the outline's outward normals. Caps are flat."""
    p, m = path(profile, seg)
    o, d = np.asarray(outline, float), np.asarray(out, float)
    count, k = len(o), len(p)
    v = np.concatenate([o[:, None, :] + d[:, None, :] * p[None, :, 0:1],
                        np.broadcast_to(p[None, :, 1:2], (count, k, 1))], -1)
    n = np.concatenate([d[:, None, :] * m[None, :, 0:1], np.broadcast_to(m[None, :, 1:2], (count, k, 1))], -1)
    step = np.linalg.norm(np.roll(o, -1, 0) - o, axis=1)
    along = np.concatenate([[0], np.cumsum(step)])
    rise = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    v = np.concatenate([v, v[:1]])
    n = np.concatenate([n, n[:1]])
    uv = np.stack([np.repeat(along, k), np.tile(rise, count + 1)], 1)
    f = []
    for i in range(count):
        if step[i] < 1e-9:
            continue
        for j in range(k - 1):
            if np.linalg.norm(p[j] - p[j + 1]) < 1e-9:
                continue
            A = i * k + j
            f.append((A, A + k, A + k + 1, A + 1))
    side = Part(name, v.reshape(-1, 3), norm(n.reshape(-1, 3)), f, material, uv)
    parts = [side]
    if lid:
        parts.append(sheet(name, o + d * p[-1, 0], p[-1, 1], material, holes))
    if base:
        parts.append(sheet(name, o + d * p[0, 0], p[0, 1], material, (), up=False))
    return merge(name, parts, material)


def sheet(name, outline, z, material="paint", holes=(), up=True):
    """A flat polygon with holes."""
    from mathutils.geometry import delaunay_2d_cdt
    rings = [np.asarray(outline, float)] + [np.asarray(h, float) for h in holes]
    pts, edges = [], []
    for ring in rings:
        keep = [ring[0]]
        for q in ring[1:]:
            if np.linalg.norm(q - keep[-1]) > 1e-7:
                keep.append(q)
        if np.linalg.norm(keep[0] - keep[-1]) < 1e-7:
            keep.pop()
        at = len(pts)
        pts += [tuple(map(float, q)) for q in keep]
        edges += [(at + i, at + (i + 1) % len(keep)) for i in range(len(keep))]
    v, _, faces, *_ = delaunay_2d_cdt(pts, edges, [], 1 if not holes else 3, 1e-9)
    v = np.array([(q.x, q.y) for q in v])

    def inside(point, ring):
        x, y = point
        a, b = ring, np.roll(ring, -1, 0)
        with np.errstate(divide="ignore", invalid="ignore"):
            hit = ((a[:, 1] > y) != (b[:, 1] > y)) & (x < (b[:, 0] - a[:, 0]) * (y - a[:, 1]) / (b[:, 1] - a[:, 1]) + a[:, 0])
        return hit.sum() % 2 == 1

    f = []
    for face in faces:
        mid = v[list(face)].mean(0)
        if not inside(mid, rings[0]) or any(inside(mid, h) for h in rings[1:]):
            continue
        a, b, c = v[face[0]], v[face[1]], v[face[2]]
        ccw = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]) > 0
        f.append(tuple(face) if ccw == up else tuple(reversed(face)))
    n = np.zeros((len(v), 3))
    n[:, 2] = 1 if up else -1
    return Part(name, np.column_stack([v, np.full(len(v), z)]), n, f, material, v.copy())


def tube(name, points, radius, material="metal", count=24, caps=True):
    """Sweep a circle along a 3D polyline with parallel transport."""
    p = np.asarray(points, float)
    r = np.broadcast_to(np.asarray(radius, float), (len(p),))
    t = norm(np.gradient(p, axis=0))
    up = np.array([0, 0, 1.0]) if abs(t[0][2]) < 0.9 else np.array([1.0, 0, 0])
    a = norm(np.cross(t[0], up))
    v, n = [], []
    slope = np.gradient(r) / np.maximum(np.linalg.norm(np.gradient(p, axis=0), axis=1), 1e-9)
    ang = np.arange(count + 1) / count * TAU
    for i in range(len(p)):
        a = norm(a - t[i] * (a @ t[i]))
        b = np.cross(t[i], a)
        d = np.outer(np.cos(ang), a) + np.outer(np.sin(ang), b)
        v.append(p[i] + d * r[i])
        n.append(norm(d - t[i] * slope[i]))
    k = count + 1
    f = [(i * k + j, i * k + j + 1, (i + 1) * k + j + 1, (i + 1) * k + j) for i in range(len(p) - 1) for j in range(count)]
    part = Part(name, np.vstack(v), np.vstack(n), f, material)
    # Faces must look along their normals.
    A, B, C = part.v[f[0][0]], part.v[f[0][1]], part.v[f[0][2]]
    if np.cross(B - A, C - A) @ part.n[f[0][0]] < 0:
        part.f = [tuple(reversed(q)) for q in f]
    if not caps:
        return part
    ends = []
    for i, sign in ((0, -1), (len(p) - 1, 1)):
        ring = part.v[i * k:i * k + count]
        nn = np.tile(t[i] * sign, (count, 1))
        face = tuple(range(count))
        A, B, C = ring[0], ring[1], ring[2]
        if np.cross(B - A, C - A) @ nn[0] < 0:
            face = tuple(reversed(face))
        ends.append(Part(name, ring, nn, [face], material))
    return merge(name, [part] + ends, material)


def bar(name, half_w, half_l, z0, z1, corner, fillet, material="metal", seg=6, holes=()):
    """A flat bar with rounded corners, centred on the origin."""
    outline, out = path([(half_w, -half_l, corner), (half_w, half_l, corner), (-half_w, half_l, corner), (-half_w, -half_l, corner)], seg, closed=True)
    return extrude(name, outline, out, [(-fillet, z0), (0, z0 + fillet, 0), (0, z1, fillet), (-fillet * 1.2, z1)], material, seg=4, base=True, holes=holes)


def grid_disc(name, radius, height, rings=96, count=256, material="paint", inner=0.0, warp=1.0):
    """A disc as a polar height field. `height(x, y)` gives z. Normals follow it."""
    r = inner + (radius - inner) * np.linspace(0, 1, rings) ** warp
    a = np.arange(count + 1) / count * TAU
    rr, aa = np.meshgrid(r, a, indexing="ij")
    x, y = rr * np.cos(aa), rr * np.sin(aa)
    z = height(x, y)
    e = 1e-3
    dx = (height(x + e, y) - height(x - e, y)) / (2 * e)
    dy = (height(x, y + e) - height(x, y - e)) / (2 * e)
    n = norm(np.stack([-dx, -dy, np.ones_like(dx)], -1)).reshape(-1, 3)
    v = np.stack([x, y, z], -1).reshape(-1, 3)
    k = count + 1
    f = [(i * k + j, (i + 1) * k + j, (i + 1) * k + j + 1, i * k + j + 1) for i in range(rings - 1) for j in range(count)]
    uv = np.stack([x / radius * 0.5 + 0.5, y / radius * 0.5 + 0.5], -1).reshape(-1, 2)
    return Part(name, v, n, f, material, uv)


# ---------------------------------------------------------------- soft forms


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)


def ellipsoid(p, centre, radii, turn=None):
    q = p - np.asarray(centre, float)
    if turn is not None:
        q = q @ np.asarray(turn, float)
    q = q / np.asarray(radii, float)
    d = np.linalg.norm(q, axis=-1)
    g = np.linalg.norm(q / np.asarray(radii, float), axis=-1)
    return d * (d - 1) / np.maximum(g, 1e-9)


def capsule(p, a, b, r):
    a, b = np.asarray(a, float), np.asarray(b, float)
    ab = b - a
    t = np.clip(((p - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(p - a - t[..., None] * ab, axis=-1) - r


def solid(name, sdf, low, high, voxel, material="paint"):
    """An even mesh of a distance field, settled onto it, with exact normals. Needs Blender's openvdb."""
    import openvdb
    low, high = np.asarray(low, float), np.asarray(high, float)
    count = np.ceil((high - low) / voxel).astype(int) + 1
    axes = [low[k] + np.arange(count[k]) * voxel for k in range(3)]
    d = sdf(np.stack(np.meshgrid(*axes, indexing="ij"), -1))
    grid = openvdb.FloatGrid(voxel * 4)
    grid.copyFromArray(np.clip(d, -voxel * 4, voxel * 4).astype(np.float32))
    points, tris, quads = grid.convertToPolygons(isovalue=0.0, adaptivity=0.0)
    p = points * voxel + low

    def slope(q):
        e = 1e-4
        return norm(np.stack([sdf(q + np.eye(3)[k] * e) - sdf(q - np.eye(3)[k] * e) for k in range(3)], -1))
    for _ in range(4):
        p = p - slope(p) * sdf(p)[:, None] * 0.9
    n = slope(p)
    f = [tuple(q) for q in quads] + [tuple(t) for t in tris]
    a, b, c = p[quads[:, 0]], p[quads[:, 1]], p[quads[:, 2]]
    if (np.cross(b - a, c - a) * n[quads[:, 0]]).sum(1).mean() < 0:
        f = [tuple(reversed(q)) for q in f]
    return Part(name, p, n, f, material)

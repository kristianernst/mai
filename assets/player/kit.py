"""Modelling kit for the discs.

A part is plain numpy: points, exact normals, uv and faces.

Space is Blender's: x right, y away from the viewer, z up. One unit is the
radius of a twelve inch record. The spindle is the origin.
"""
import math
from dataclasses import dataclass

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

    def moved(self, x=0.0, y=0.0, z=0.0):
        return Part(self.name, self.v + (x, y, z), self.n, self.f, self.material, self.uv, self.ao)

    def turned(self, matrix):
        m = np.asarray(matrix, float)[:3, :3]
        return Part(self.name, self.v @ m.T, self.n @ m.T, self.f, self.material, self.uv, self.ao)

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

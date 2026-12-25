"""The production models: seven bodies, their fittings, five toppers and three things to wear.

Every body is the same 192 x 160 grid wrapped around a different form. Rows run from
the crown to the base, so pleats and rings follow the mesh, and any body can melt
into any other by moving vertices. Blender space: x right, y away, z up, floor at 0.
"""
import math
import os
import sys

import numpy as np

sys.path[:0] = [os.path.dirname(os.path.abspath(__file__)), os.path.dirname(os.path.dirname(os.path.abspath(__file__)))]  # and the shared kit
from kit import (cube_sphere, frames, gradient, norm, radial, ring_faces, smax, smin, spline, step)  # noqa: E402

TAU = 2 * math.pi
COLS, ROWS = 192, 160
DETAIL = 1.0  # 1 for the stage, less for small sizes


def thin(count, least, closed=False):
    """Which rows or columns to keep at this level of detail."""
    keep = max(min(count, least), int(round(count * DETAIL)))
    if closed:
        return (np.arange(keep) * count) // keep
    return np.unique(np.round(np.linspace(0, count - 1, keep)).astype(int))

# What a vertex is made of. The renderer looks these up in the finish's palette.
MAIN, SECOND, TRIM, CREAM, INK, LINING, WAX, SOFT = range(8)


# ---------------------------------------------------------------- the shared grid


def grid(cols=COLS, rows=ROWS):
    """Unit directions, crown first. The first column repeats at the end so that
    anything drawn around the body has a clean seam at the back."""
    theta = np.linspace(0, math.pi, rows)
    phi = np.linspace(0, TAU, cols + 1) + math.pi / 2  # The seam faces away.
    t, p = np.meshgrid(theta, phi, indexing="ij")
    return np.stack([np.sin(t) * np.cos(p), np.sin(t) * np.sin(p), np.cos(t)], -1)


def grid_faces(cols=COLS, rows=ROWS, stride=1):
    w = cols + 1
    faces = []
    r = list(range(0, rows, stride))
    if r[-1] != rows - 1:
        r[-1] = rows - 1
    for a, b in zip(r[:-1], r[1:]):
        for j in range(0, cols, stride):
            k = j + stride
            faces.append((a * w + j, b * w + j, b * w + k, a * w + k))
    return faces


def turned(profile, squash=1.0, bias=None):
    """Wrap the grid around a turned profile of (radius, height), crown to base."""
    p = np.asarray(profile, float)
    length = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    s = np.linspace(0, 1, ROWS) if bias is None else bias
    want = s * length[-1]
    r, z = np.interp(want, length, p[:, 0]), np.interp(want, length, p[:, 1])
    phi = np.linspace(0, TAU, COLS + 1) + math.pi / 2
    return np.stack([r[:, None] * np.cos(phi), r[:, None] * np.sin(phi) * squash,
                     np.broadcast_to(z[:, None], (ROWS, COLS + 1))], -1)


def grid_normals(p):
    """Smooth normals from the grid itself. The poles borrow from their ring."""
    du = np.empty_like(p)
    du[:, 1:-1] = p[:, 2:] - p[:, :-2]
    du[:, 0] = du[:, -1] = p[:, 1] - p[:, -2]
    dv = np.empty_like(p)
    dv[1:-1] = p[2:] - p[:-2]
    dv[0], dv[-1] = p[1] - p[0], p[-1] - p[-2]
    n = norm(np.cross(dv, du))
    n[0] = (0, 0, 1)
    n[-1] = (0, 0, -1)
    return n


# ---------------------------------------------------------------- bodies


def ellipsoid(p, c, r):
    q = p - np.asarray(c, float)
    r = np.asarray(r, float)
    k0 = np.linalg.norm(q / r, axis=-1)
    k1 = np.maximum(np.linalg.norm(q / (r * r), axis=-1), 1e-9)
    return k0 * (k0 - 1) / k1


def capsule(p, a, b, r):
    a, b = np.asarray(a, float), np.asarray(b, float)
    pa, ba = p - a, b - a
    h = np.clip((pa @ ba) / (ba @ ba), 0, 1)
    return np.linalg.norm(pa - h[..., None] * ba, axis=-1) - r


def bulb():
    """A seed, fuller at the base, that tapers into a stem."""
    def sdf(p):
        body = ellipsoid(p, (0, 0, 0.44), (0.515, 0.475, 0.415))
        return smin(body, capsule(p, (0, 0.01, 0.7), (0, 0.01, 0.905), 0.056), 0.25)
    p = radial(sdf, grid(), (0, 0, 0.46))
    return dict(p=p, wrap=0.185, crown=0.955, neck=0.07, face=(0.445, 1.0), ear=(0.505, 0.47), feet=(0.18, -0.12, 1.0), floor=(0.36, 0.30),
                belly=1.0, ripple=0.0, pleat=0.0, flex=0.15, swing=0.0, rings=0.0)


def record():
    """A forty-five pressed too thick. Turned about the axis that faces you."""
    mid, big, half, edge = 0.60, 0.50, 0.135, 0.12
    n = 400
    flat = big - edge
    face = np.stack([np.linspace(0, flat, n), np.full(n, half)], 1)
    a = np.linspace(math.pi / 2, -math.pi / 2, n)
    rim = np.stack([flat + edge * np.cos(a), half * np.sin(a)], 1)
    prof = np.vstack([face[:-1], rim, face[::-1][1:] * (1, -1)])
    # A shallow dome, so light always finds a slope to run along.
    prof[:, 1] += np.sign(prof[:, 1]) * 0.028 * np.cos(np.clip(prof[:, 0] / flat, 0, 1) * math.pi / 2)
    length = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(prof, axis=0), axis=1))])
    d = grid()
    polar = np.arccos(np.clip(-d[..., 1], -1, 1)) / math.pi  # 0 at the front, 1 at the back
    around = np.arctan2(d[..., 2], d[..., 0])
    want = polar * length[-1]
    r, y = np.interp(want, length, prof[:, 0]), np.interp(want, length, prof[:, 1])
    p = np.stack([r * np.cos(around), -y, mid + r * np.sin(around)], -1)
    return dict(p=p, wrap=0.255, crown=mid + big, neck=0.055, face=(mid, 0.86), ear=(0.49, mid + 0.02), feet=(0.15, -0.03, 0.95), floor=(0.24, 0.15),
                belly=0.35, ripple=1.0, pleat=0.0, flex=0.1, swing=0.0, rings=0.0)


def concertina():
    """A lacquered cap on seven folds."""
    low, top, count = 0.10, 0.585, 7
    cap = [(0.44 * math.sin(a) ** 0.92, top + 0.02 + 0.485 * math.cos(a)) for a in np.linspace(1e-4, math.pi / 2, 260)]
    folds = []
    for i in range(count * 40 + 1):
        u = i / (count * 40)
        saw = abs((u * count) % 1 - 0.5) * 2  # 1 in a valley, 0 on a crest
        folds.append((0.452 - 0.082 * step(0, 1, saw) - 0.012 * math.sin(math.pi * u), top - u * (top - low)))
    base = [(0.40, 0.10), (0.436, 0.094), (0.442, 0.076), (0.43, 0.058), (0.39, 0.047), (0.30, 0.043), (0.0, 0.042)]
    prof = np.array(cap + folds[1:] + base)
    length = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(prof, axis=0), axis=1))])
    marks = [0, length[259], length[259 + count * 40], length[-1]]
    # Give the folds most of the rows.
    s = np.concatenate([np.linspace(marks[0], marks[1], 34, endpoint=False), np.linspace(marks[1], marks[2], 112, endpoint=False),
                        np.linspace(marks[2], marks[3], ROWS - 146)]) / marks[3]
    p = turned(prof, 0.93, s)
    slot = np.full((ROWS, COLS + 1), MAIN)
    slot[34:146] = SECOND
    return dict(p=p, wrap=0.545, crown=1.09, neck=0.055, face=(0.80, 0.94), ear=(0.425, 0.80), feet=(0.22, -0.18, 0.55), floor=(0.37, 0.33),
                slot=slot, fold=(low, top), belly=0.2, ripple=0.0, pleat=1.0, flex=0.1, swing=0.0, rings=0.0)


def metronome():
    """A soft pyramid with a flat place to stand."""
    def sdf(p):
        z = p[..., 2]
        k = np.interp(z, [0.0, 0.2, 0.5, 0.8, 1.0, 1.1], [0.462, 0.432, 0.352, 0.262, 0.20, 0.17])
        q = np.stack([np.abs(p[..., 0]) / k, np.abs(p[..., 1]) / (k * 0.92)], -1)
        side = ((q ** 3.2).sum(-1) ** (1 / 3.2) - 1) * k * 0.82
        return smax(smax(side, z - 1.0, 0.15), 0.045 - z, 0.10)
    p = radial(sdf, grid(), (0, 0, 0.44))
    return dict(p=p, wrap=0.2, crown=0.972, neck=0.06, face=(0.485, 0.86), ear=(0.36, 0.52), feet=(0.25, -0.2, 0.62), floor=(0.41, 0.36),
                belly=0.55, ripple=0.0, pleat=0.0, flex=0.5, swing=0.0, rings=0.0)


def pick():
    """A well used guitar pick: three long arcs and a generous radius."""
    left, right, tip, soft = np.array([-0.235, 0.80]), np.array([0.235, 0.80]), np.array([0.0, 0.33]), 0.245

    def arc(a, b, bow):
        m, e = (a + b) / 2, b - a
        n = np.array([-e[1], e[0]]) / np.linalg.norm(e)
        if n @ (np.array([0, 0.62]) - m) < 0:
            n = -n
        h = np.linalg.norm(e) / 2
        r = (h * h + bow * bow) / (2 * bow)
        return m + n * (r - bow), r
    arcs = [arc(left, right, 0.045), arc(right, tip, 0.05), arc(tip, left, 0.05)]

    def sdf(p):
        q = p[..., [0, 2]]
        d = [np.linalg.norm(q - c, axis=-1) - r for c, r in arcs]
        d = smax(smax(d[0], d[1], 0.12), d[2], 0.12) - soft
        deep = np.clip(-d / 0.36, 0, 1)
        half = 0.235 * np.sqrt(np.clip(1 - (1 - deep) ** 2.2, 0, 1))
        return np.maximum(d, np.abs(p[..., 1]) - half)
    p = radial(sdf, grid(), (0, 0, 0.66))
    return dict(p=p, wrap=0.4, crown=1.045, neck=0.055, face=(0.70, 0.96), ear=(0.485, 0.80), feet=(0.115, -0.04, 0.9), floor=(0.20, 0.15),
                belly=0.3, ripple=0.0, pleat=0.0, flex=1.0, swing=0.0, rings=0.0)


def bell():
    """A bell cast by someone who liked bells."""
    outer = spline([(0.0, 0.93), (0.13, 0.915), (0.265, 0.84), (0.345, 0.70), (0.372, 0.52), (0.392, 0.36), (0.435, 0.22), (0.492, 0.135), (0.508, 0.10)], 300)
    lip = [(0.505, 0.082), (0.490, 0.074), (0.47, 0.080)]
    under = [(0.43, 0.105), (0.36, 0.15), (0.2, 0.18), (0.0, 0.185)]
    p = turned(np.vstack([outer, lip, under]))
    return dict(p=p, wrap=0.277, crown=0.925, neck=0.06, face=(0.545, 0.9), ear=(0.362, 0.58), feet=(0.17, -0.13, 1.1), floor=(0.42, 0.40),
                belly=0.25, ripple=0.0, pleat=0.0, flex=0.1, swing=1.0, rings=0.0)


def stack():
    """A song turned on a lathe. Every ring is one band of the sound."""
    sizes = [(0.20, 0.105), (0.31, 0.125), (0.41, 0.14), (0.50, 0.315), (0.44, 0.15), (0.345, 0.135)]
    prof, ring, z = [], [], 0.985
    for i, (r, h) in enumerate(sizes):
        e = h / 2
        a = np.linspace(math.pi / 2, -math.pi / 2, 60)
        start = 0.0 if i == 0 else sizes[i - 1][0] - sizes[i - 1][1] / 2
        inner = min(start, r - e)
        if i == 0:
            prof += [(x, z) for x in np.linspace(0, r - e, 12, endpoint=False)]
            ring += [i] * 12
        prof += [(r - e + e * math.cos(t), z - e + e * math.sin(t)) for t in a]
        ring += [i] * 60
        z -= h * 0.955
    prof += [(x, z + 0.008) for x in np.linspace(0.26, 0, 10)]
    ring += [len(sizes) - 1] * 10
    prof, ring = np.array(prof), np.array(ring)
    length = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(prof, axis=0), axis=1))])
    s = np.linspace(0, 1, ROWS)
    p = turned(prof, 1.0, s)
    which = ring[np.clip(np.searchsorted(length, s * length[-1]), 0, len(ring) - 1)]
    band = np.broadcast_to(which[:, None], (ROWS, COLS + 1)) / (len(sizes) - 1)
    return dict(p=p, wrap=0.342, crown=0.985, neck=0.055, face=(0.497, 0.96), ear=(0.50, 0.50), feet=(0.17, -0.15, 0.9), floor=(0.32, 0.30),
                band=band, belly=0.0, ripple=0.0, pleat=0.0, flex=0.35, swing=0.0, rings=1.0)


BODIES = [("bulb", bulb), ("record", record), ("concertina", concertina), ("metronome", metronome),
          ("pick", pick), ("bell", bell), ("stack", stack)]


# ---------------------------------------------------------------- parts


class Part:
    """Triangles with a palette slot, plus two numbers that tell the shader how to move them."""

    def __init__(self):
        self.p, self.n, self.slot, self.u, self.v, self.f = [], [], [], [], [], []
        self.count = 0

    def add(self, p, n, faces, slot, u=0.0, v=0.0):
        p = np.asarray(p, float).reshape(-1, 3)
        self.p.append(p)
        self.n.append(norm(np.asarray(n, float).reshape(-1, 3)))
        self.slot.append(np.full(len(p), slot))
        self.u.append(np.broadcast_to(np.asarray(u, float).reshape(-1) if np.ndim(u) else u, len(p)))
        self.v.append(np.broadcast_to(np.asarray(v, float).reshape(-1) if np.ndim(v) else v, len(p)))
        self.f.append(np.asarray(faces, int) + self.count)
        self.count += len(p)
        return self

    def sheet(self, p, slot, u=0.0, v=0.0, flip=False):
        """A grid of points whose columns close on themselves."""
        rows, cols = p.shape[:2]
        du = np.roll(p, -1, 1) - np.roll(p, 1, 1)
        dv = np.empty_like(p)
        dv[1:-1] = p[2:] - p[:-2]
        dv[0], dv[-1] = p[1] - p[0], p[-1] - p[-2]
        n = np.cross(du, dv)
        size = np.linalg.norm(n, axis=-1)
        for r, near in ((0, 1), (rows - 1, rows - 2)):  # A closed end points along its axis.
            if size[r].max() < 1e-7:
                n[r] = n[near].mean(0)
        if flip:
            n = -n
        r, c = thin(rows, 6), thin(cols, 8, closed=True)
        full = lambda a: np.broadcast_to(a, (rows, cols))[r][:, c] if np.ndim(a) else a  # noqa: E731
        return self.add(p[r][:, c], n[r][:, c], ring_faces(len(r), len(c), flip), slot, full(u), full(v))

    def tube(self, path, radius, slot, seg=32, u=None, v=0.0, caps=True, section=None):
        path = np.asarray(path, float)
        r = np.broadcast_to(np.asarray(radius, float), (len(path),)).copy()
        along = np.linspace(0, 1, len(path)) if u is None else np.broadcast_to(u, (len(path),)).copy()
        t, n, b = frames(path)
        if caps:
            a = np.linspace(0, math.pi / 2, 7)
            path = np.vstack([[path[0] - t[0] * r[0] * math.cos(x) for x in a[:-1]], path, [path[-1] + t[-1] * r[-1] * math.sin(x) for x in a[1:]]])
            r = np.concatenate([r[0] * np.sin(a[:-1]), r, r[-1] * np.cos(a[1:])])
            r[0], r[-1] = 1e-5, 1e-5
            along = np.concatenate([np.full(6, along[0]), along, np.full(6, along[-1])])
            n = np.vstack([np.repeat(n[:1], 6, 0), n, np.repeat(n[-1:], 6, 0)])
            b = np.vstack([np.repeat(b[:1], 6, 0), b, np.repeat(b[-1:], 6, 0)])
        a = np.linspace(0, TAU, seg, endpoint=False)
        k = np.ones((len(path), seg)) if section is None else section(along[:, None], a[None])
        rr = r[:, None] * k
        p = path[:, None] + n[:, None] * (rr * np.cos(a))[..., None] + b[:, None] * (rr * np.sin(a))[..., None]
        return self.sheet(p, slot, along[:, None], v)

    def lathe(self, profile, slot, seg=64, at=(0, 0, 0), axis="z", squash=1.0, u=0.0, v=0.0, soft=True):
        """Turn (radius, height), bottom to top. Corners are eased so they catch light."""
        prof = np.asarray(profile, float)
        if soft:
            prof = ease(prof)
        prof[:, 0] = np.maximum(prof[:, 0], 1e-6)
        a = np.linspace(0, TAU, seg, endpoint=False)
        p = np.stack([prof[:, :1] * np.cos(a), prof[:, :1] * np.sin(a) * squash, np.broadcast_to(prof[:, 1:], (len(prof), seg))], -1)
        if axis == "x":
            p = p[..., [2, 0, 1]]
        elif axis == "-x":
            p = p[..., [2, 1, 0]] * (-1, 1, 1)
        elif axis == "-y":
            p = p[..., [0, 2, 1]] * (1, -1, 1)
        flip = axis == "-y"
        # Mirrored axes turn the sheet inside out; compare with the way out and correct.
        q = p + np.asarray(at, float)
        before = len(self.p)
        self.sheet(q, slot, u, v)
        kept = self.p[before]
        if ((kept - kept.mean(0)) * self.n[before]).sum(-1).mean() < 0:
            self.n[before] = -self.n[before]
            self.f[before] = self.f[before][:, ::-1]
        return self

    def blob(self, sdf, slot, at=(0, 0, 0), turn=None, n=10, u=0.0, v=0.0):
        d, q = cube_sphere(max(4, int(round(n * DETAIL ** 0.7))))
        p = radial(sdf, d)
        nn = gradient(sdf, p)
        if turn is not None:
            p, nn = p @ turn.T, nn @ turn.T
        return self.add(p + np.asarray(at, float), nn, q, slot, u, v)

    def arrays(self):
        return dict(p=np.vstack(self.p), n=np.vstack(self.n), slot=np.concatenate(self.slot), u=np.concatenate(self.u),
                    v=np.concatenate(self.v), f=np.vstack(self.f))


def ease(prof, radius=0.007, steps=4):
    """Round the corners of a profile."""
    out = [prof[0]]
    for a, b, c in zip(prof[:-2], prof[1:-1], prof[2:]):
        la, lc = np.linalg.norm(a - b), np.linalg.norm(c - b)
        k = min(radius, la * 0.42, lc * 0.42)
        p, q = b + (a - b) / max(la, 1e-9) * k, b + (c - b) / max(lc, 1e-9) * k
        for t in np.linspace(0, 1, steps):
            out.append((1 - t) ** 2 * p + 2 * t * (1 - t) * b + t * t * q)
    out.append(prof[-1])
    return np.array(out)


def turn_y(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rounded_box(p, half, r):
    q = np.abs(p) - np.asarray(half, float)
    return np.linalg.norm(np.maximum(q, 0), axis=-1) + np.minimum(q.max(-1), 0) - r


# ---------------------------------------------------------------- fittings that belong to a body


def feet():
    """One foot, at the origin, toe towards you. The renderer places two."""
    part = Part()
    d, q = cube_sphere(max(5, int(round(14 * DETAIL ** 0.7))))
    r = np.array([0.118, 0.155, 0.08])

    def shape(e):
        p = e * r
        p[:, 2] = np.where(p[:, 2] < 0, np.maximum(p[:, 2], -0.036) , p[:, 2])
        return p
    p = shape(d)
    n = norm(d / r)
    n[p[:, 2] <= -0.0359] = (0, 0, -1)
    part.add(p + (0, 0, 0.036), n, q, SOFT)
    return part


def fit_record():
    part = Part()
    mid, half = 0.60, 0.135
    # The label sits proud, on both sides.
    prof = [(0.0, 0.0445), (0.10, 0.043), (0.20, 0.0355), (0.268, 0.0265), (0.279, 0.021), (0.281, 0.012), (0.281, -0.01)]
    a = np.linspace(0, TAU, 96, endpoint=False)
    for sign in (-1, 1):
        prof2 = np.array(prof)
        rows = np.stack([prof2[:, :1] * np.cos(a), np.broadcast_to(sign * (half + prof2[:, 1:] - 0.006), (len(prof2), 96)), mid + prof2[:, :1] * np.sin(a)], -1)
        rows[0] = rows[0].mean(0) + (rows[1] - rows[1].mean(0)) * 1e-4
        part.sheet(rows, SECOND, flip=sign > 0)
    return part


def fit_concertina():
    part = Part()
    top = 0.585
    part.lathe([(0.405, top - 0.014), (0.446, top - 0.010), (0.456, top + 0.006), (0.448, top + 0.022), (0.405, top + 0.03)], TRIM, seg=128, squash=0.93)
    for k in (-1, 1):
        for j in range(3):  # Buttons, one set for each hand.
            a = math.radians(38 + j * 13)
            z, x = top + 0.02 + 0.485 * math.sin(a), 0.44 * math.cos(a) ** 0.92
            out = norm(np.array([x / 0.44 ** 2, 0, (z - top - 0.02) / 0.485 ** 2]))
            turn = turn_y(math.degrees(math.atan2(out[0], out[2])) * k)
            b = Part().lathe([(0, -0.012), (0.024, -0.012), (0.027, 0.010), (0.018, 0.019), (0, 0.021)], TRIM, seg=28).arrays()
            part.add(b["p"] @ turn.T + (x * k, 0, z), b["n"] @ turn.T, b["f"], TRIM)
    return part


def fit_bell():
    part = Part()
    for z, r in ((0.262, 0.4185), (0.292, 0.4095)):
        a = np.linspace(0, TAU, 129)
        ring = np.stack([np.cos(a) * r, np.sin(a) * r, np.full(129, z)], 1)
        part.tube(ring, 0.0085, TRIM, seg=10, caps=False, u=0.0)
    return part


FITTINGS = {"record": fit_record, "concertina": fit_concertina, "bell": fit_bell}


# ---------------------------------------------------------------- toppers, which plug into the crown
# They stand on z = 0. `u` runs from the root to the tip and says how far a vertex bends.


def ferrule(part, r=0.062):
    part.lathe([(0, -0.03), (r * 1.02, -0.03), (r * 1.2, -0.006), (r * 1.2, 0.014), (r * 0.98, 0.030), (0, 0.032)], TRIM, seg=56)


def horn():
    """A morning glory horn, the name record players used for theirs."""
    part = Part()
    ferrule(part, 0.066)
    petals, rows, cols = 8, 84, 192
    path = spline([(0, 0, 0.0), (0.0, 0.004, 0.10), (0.05, 0.012, 0.225), (0.155, -0.035, 0.325), (0.285, -0.165, 0.385)], rows)
    u = np.linspace(0, 1, rows)
    r = 0.046 + (0.335 - 0.046) * (0.10 * u + 0.90 * u ** 3.1)
    a = np.linspace(0, TAU, cols, endpoint=False)
    t, n, b = frames(path)

    def skin(scale, ribs):
        k = step(0.42, 1.0, u)[:, None]
        lobes = np.abs(np.cos(a * petals / 2))
        rim = 1 + 0.055 * k * (lobes * 2 - 1.15) - ribs * k * (1 - lobes) ** 5
        rr = scale[:, None] * rim
        # Petal tips curl back a little.
        curl = -0.030 * step(0.80, 1.0, u)[:, None] * lobes
        return (path[:, None] + n[:, None] * (rr * np.cos(a))[..., None] + b[:, None] * (rr * np.sin(a))[..., None] + t[:, None] * curl[..., None])
    outside, inside = skin(r, 0.018), skin(np.maximum(r - 0.017, 0.004), -0.012)
    part.sheet(outside, MAIN, u[:, None], a[None] / TAU)
    part.sheet(inside[4:], LINING, u[4:, None], a[None] / TAU, flip=True)
    # A rolled lip joins the two skins.
    o, i = outside[-1], inside[-1]
    mid, half = (o + i) / 2, np.linalg.norm(o - i, axis=1) / 2 * 1.12
    out, fwd = norm(o - i), np.broadcast_to(t[-1], o.shape)
    x = np.linspace(-0.35, math.pi + 0.35, 9)[:, None, None]
    lip = mid + out * np.cos(x) * half[None, :, None] + fwd * np.sin(x) * half[None, :, None] * 1.1
    part.sheet(lip, MAIN, 1.0, a[None] / TAU)
    return part


def tonearm():
    """An S shaped tone arm, held like an antenna."""
    part = Part()
    ferrule(part)
    part.lathe([(0, 0.02), (0.05, 0.02), (0.052, 0.075), (0.043, 0.092), (0, 0.095)], CREAM, seg=48, u=0.02)
    path = spline([(0, 0, 0.085), (0.075, 0.0, 0.215), (0.13, -0.005, 0.345), (0.055, -0.05, 0.465), (-0.115, -0.105, 0.475), (-0.255, -0.15, 0.395)], 84)
    u = np.linspace(0.05, 1, 84)
    part.tube(path, np.linspace(0.0185, 0.0145, 84), TRIM, seg=20, u=u)
    # The counterweight, just behind the pivot.
    at, along = path[12], norm(path[13] - path[11])
    tilt = turn_y(math.degrees(math.atan2(along[0], along[2])))
    w = Part().lathe([(0, -0.032), (0.038, -0.032), (0.042, -0.02), (0.042, 0.02), (0.038, 0.032), (0, 0.032)], TRIM, seg=48).arrays()
    part.add(w["p"] @ tilt.T + at, w["n"] @ tilt.T, w["f"], TRIM, u[12])
    end, way = path[-1], norm(path[-1] - path[-4])
    turn = turn_y(math.degrees(math.atan2(-way[2], way[0])))
    part.blob(lambda p: rounded_box(p, (0.055, 0.026, 0.012), 0.016), CREAM, end + way * 0.052, turn, n=12, u=1.0)
    part.blob(lambda p: rounded_box(p, (0.020, 0.017, 0.013), 0.010), SECOND, end + way * 0.085 + turn @ np.array([0, 0, -0.036]), turn, n=8, u=1.0)
    part.tube([end + way * 0.088 + turn @ np.array([0, 0, -0.05]), end + way * 0.094 + turn @ np.array([0, 0, -0.088])], [0.006, 0.003], TRIM, seg=10, u=1.0)
    return part


def pendulum():
    """The rod of a metronome. `v` marks the weight, which slides."""
    part = Part()
    ferrule(part, 0.055)
    part.tube(np.linspace((0, 0, 0.02), (0, 0, 0.60), 14), np.linspace(0.0155, 0.0115, 14), TRIM, seg=20, u=np.linspace(0.02, 1, 14))
    part.blob(lambda p: np.linalg.norm(p, axis=-1) - 0.0235, TRIM, (0, 0, 0.605), n=8, u=1.0)

    def weight(p):
        q = p.copy()
        q[..., 0] = q[..., 0] / (1 - 1.7 * np.clip(q[..., 2], -0.08, 0.08))
        return rounded_box(q, (0.052, 0.024, 0.044), 0.026) * 0.9
    part.blob(weight, SECOND, (0, 0, 0.40), n=16, u=0.66, v=1.0)
    part.blob(lambda p: rounded_box(p, (0.012, 0.004, 0.012), 0.009), TRIM, (0, -0.052, 0.40), n=6, u=0.66, v=1.0)
    return part


def hat():
    """A forty-five dropped over the spindle and worn like a hat. `v` = 1 spins."""
    part = Part()
    ferrule(part, 0.05)
    z = 0.052
    big, half = 0.40, 0.0145
    front = [(0.0, half)] + [(x, half) for x in np.linspace(0.16, big - half, 26)]
    a = np.linspace(math.pi / 2, -math.pi / 2, 9)
    prof = front + [(big - half + half * math.cos(t), half * math.sin(t)) for t in a[1:-1]] + [(x, -half) for x in np.linspace(big - half, 0.0, 14)]
    prof = np.array(prof)[::-1]
    c = np.linspace(0, TAU, 160, endpoint=False)
    r = np.maximum(prof[:, :1], 1e-6)
    part.sheet(np.stack([r * np.cos(c), r * np.sin(c), np.broadcast_to(z + prof[:, 1:], (len(prof), 160))], -1), WAX, np.clip(r / big, 0, 1), 1.0)
    label = [(0.0, half - 0.002), (0.150, half - 0.002), (0.155, half + 0.004), (0.150, half + 0.0065), (0.0, half + 0.0065)]
    part.lathe([(x, z + y) for x, y in label], SECOND, seg=96, u=0.3, v=1.0, soft=False)
    under = [(0.0, -half - 0.0065), (0.150, -half - 0.0065), (0.155, -half - 0.004), (0.150, -half + 0.002), (0.0, -half + 0.002)]
    part.lathe([(x, z + y) for x, y in under], SECOND, seg=96, u=0.3, v=1.0, soft=False)
    part.lathe([(0, z + 0.01), (0.026, z + 0.01), (0.026, z + 0.062), (0.016, z + 0.082), (0, z + 0.084)], TRIM, seg=40)
    return part


def lyre():
    """Two arms, a yoke and five strings. `v` in (0, 1) is a string's place, for ringing."""
    part = Part()
    ferrule(part, 0.06)
    for s in (-1, 1):
        arm = spline([(0, 0, 0.025), (s * 0.115, 0.0, 0.05), (s * 0.245, 0.002, 0.155), (s * 0.268, 0.002, 0.29), (s * 0.185, 0.0, 0.405), (s * 0.215, -0.004, 0.52)], 64)
        part.tube(arm, np.concatenate([np.linspace(0.040, 0.045, 14), np.linspace(0.045, 0.021, 50)]), TRIM, seg=28, u=np.linspace(0, 1, 64) * 0.6)
        part.blob(lambda p: np.linalg.norm(p, axis=-1) - 0.029, TRIM, arm[-1], n=9, u=0.6)
    part.tube(np.linspace((-0.245, -0.002, 0.425), (0.245, -0.002, 0.425), 10), 0.0165, TRIM, seg=20, u=0.5)
    part.tube(np.linspace((-0.125, -0.002, 0.088), (0.125, -0.002, 0.088), 10), 0.0135, TRIM, seg=16, u=0.1)
    for k in range(5):
        x = (k - 2) * 0.052
        path = np.linspace((x, -0.002, 0.09), (x, -0.002, 0.425), 24)
        part.tube(path, 0.0052, CREAM, seg=8, u=np.linspace(0.1, 0.5, 24), v=(k + 1) / 8, caps=False)
    return part


TOPPERS = [("horn", horn), ("tonearm", tonearm), ("pendulum", pendulum), ("hat", hat), ("lyre", lyre)]


# ---------------------------------------------------------------- things to wear
# Modelled in a flat space that the renderer wraps around whichever body is chosen.


def headphones():
    """`v`: 0 band, 1 right cup, -1 left cup. The band's x is its angle over the head."""
    part = Part()
    seg, rows = 20, 72
    along = np.linspace(-1, 1, rows)
    a = np.linspace(0, TAU, seg, endpoint=False)
    # A flat, padded strap: x is where it is along the arc, y its width, z its thickness.
    k = 1 + 0.55 * step(0.75, 0.2, np.abs(along))
    band = np.stack([np.broadcast_to(along[:, None], (rows, seg)),
                     0.030 * k[:, None] * np.sign(np.cos(a)) * np.abs(np.cos(a)) ** 0.7,
                     np.broadcast_to(0.0165 * np.sign(np.sin(a)) * np.abs(np.sin(a)) ** 0.8, (rows, seg))], -1)
    n = np.stack([np.zeros((rows, seg)), np.broadcast_to(np.cos(a) * 0.6, (rows, seg)), np.broadcast_to(np.sin(a), (rows, seg))], -1)
    part.add(band, n, ring_faces(rows, seg)[:], CREAM, np.broadcast_to(along[:, None], (rows, seg)), 0.0)
    for s in (-1, 1):
        axis = "x" if s > 0 else "-x"
        part.lathe([(0, -0.035), (0.10, -0.035), (0.130, -0.026), (0.145, 0.004), (0.139, 0.030), (0.118, 0.040), (0, 0.042)], SOFT, seg=72, axis=axis, u=s, v=s)
        part.lathe([(0, 0.03), (0.122, 0.030), (0.136, 0.040), (0.139, 0.064), (0.126, 0.092), (0.09, 0.106), (0, 0.108)], CREAM, seg=72, axis=axis, u=s, v=s)
        part.lathe([(0, 0.10), (0.060, 0.102), (0.064, 0.112), (0.055, 0.120), (0, 0.121)], TRIM, seg=56, axis=axis, u=s, v=s)
    return part


def cable():
    """A patch cable worn as a scarf. x is the angle around the body, 0 at the front."""
    part = Part()
    rows, seg = 260, 16
    a = np.linspace(0, TAU, seg, endpoint=False)
    for turn_no in range(2):
        t = np.linspace(-math.pi, math.pi, rows)
        rise = 0.030 * (1 - 2 * turn_no) + 0.010 * np.sin(t * 2 + turn_no * 2.0)
        r = 0.026
        p = np.stack([np.broadcast_to(t[:, None], (rows, seg)), np.broadcast_to(r * np.cos(a), (rows, seg)) + r * 0.6, rise[:, None] + r * np.sin(a)], -1)
        n = np.stack([np.zeros((rows, seg)), np.broadcast_to(np.cos(a), (rows, seg)), np.broadcast_to(np.sin(a), (rows, seg))], -1)
        part.add(p, n, ring_faces(rows, seg), SECOND, np.broadcast_to(t[:, None], (rows, seg)), 0.0)
    return part


def plug():
    """The jack that hangs from the scarf, at the origin, pointing down."""
    part = Part()
    part.tube(spline([(0.0, 0.0, 0.045), (0.004, -0.012, 0.0), (0.0, -0.012, -0.055)], 16), 0.0255, SECOND, seg=20, u=np.linspace(0, 0.4, 16))
    part.lathe([(0, -0.175), (0.030, -0.175), (0.036, -0.165), (0.036, -0.085), (0.029, -0.062), (0, -0.055)], CREAM, seg=40, at=(0, -0.012, 0), u=0.8)
    part.lathe([(0, -0.292), (0.006, -0.290), (0.0165, -0.270), (0.0115, -0.254), (0.0185, -0.246), (0.0185, -0.174), (0, -0.172)], TRIM, seg=32, at=(0, -0.012, 0), u=1.0)
    part.lathe([(0.0178, -0.214), (0.0200, -0.213), (0.0200, -0.207), (0.0178, -0.206)], INK, seg=32, at=(0, -0.012, 0), u=1.0, soft=False)
    return part


def bowtie():
    """For a conductor. At the origin, facing you."""
    part = Part()
    for s in (-1, 1):
        def wing(p, s=s):
            x = p[..., 0] * s
            tall = 0.036 + 0.062 * step(-0.09, 0.09, x)
            fold = 0.008 * np.cos(p[..., 2] * 62) * step(0.10, -0.07, x)
            return smax(smax(np.abs(p[..., 2]) - tall, np.abs(x) - 0.094, 0.035), np.abs(p[..., 1]) - 0.032 - fold, 0.045) * 0.7
        part.blob(wing, SECOND, (s * 0.108, 0, 0), n=26, u=s)
    part.blob(lambda p: rounded_box(p, (0.012, 0.018, 0.022), 0.024), SECOND, (0, -0.012, 0), n=12)
    return part


WEAR = [("headphones", headphones), ("cable", cable), ("plug", plug), ("bowtie", bowtie)]

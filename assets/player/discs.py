"""The records. Each stands on the mat with its origin at the spindle."""
import math
import os

import numpy as np

import kit
from kit import lathe

TEXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "textures")

LABEL = 0.395


def label(z):
    return lathe("label", [(LABEL, z), (LABEL, z + 0.0020, 0.0012), (0.0, z + 0.0020)], 128, "label")


def long_player():
    """A raised lip and a raised middle keep the grooves off the mat, as pressed records do."""
    return [lathe("disc", [(0.0, 0.0), (0.990, 0.0, 0.004), (1.0, 0.010, 0.007), (0.990, 0.0225, 0.006), (0.972, 0.0195, 0.012),
                           (0.440, 0.0195, 0.010), (0.425, 0.0215, 0.006), (0.0, 0.0215)], 288, "vinyl", seg=6), label(0.0215)]


class Relief:
    """A painted height, read back as a smooth surface."""

    def __init__(self, name, span=1.04, soft=0.0):
        self.h, self.span = np.load(os.path.join(TEXTURES, name + ".npy")), span
        if soft:
            # The mesh only carries what its own grid can. The rest is in the normals.
            n = self.h.shape[0]
            f = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n))) * n / (2 * span)
            self.h = np.fft.ifft2(np.fft.fft2(self.h) * np.exp(-2 * (math.pi * soft * f) ** 2)).real

    def __call__(self, x, y):
        n = self.h.shape[0]
        u = np.clip((np.asarray(x) / self.span * 0.5 + 0.5) * n - 0.5, 0, n - 1.001)
        v = np.clip((0.5 - np.asarray(y) / self.span * 0.5) * n - 0.5, 0, n - 1.001)
        i, j = u.astype(int), v.astype(int)
        a, b = u - i, v - j
        h = self.h
        return (h[j, i] * (1 - a) + h[j, i + 1] * a) * (1 - b) + (h[j + 1, i] * (1 - a) + h[j + 1, i + 1] * a) * b

    def track(self, rings=32, steps=256, tip=0.012):
        """What a blunt stylus feels, from radius 0.40 to 1.00. Matches PlayerRelief."""
        r = np.linspace(0.40, 1.00, rings)[:, None]
        a = (np.arange(steps) / steps * kit.TAU)[None]
        best = np.zeros((rings, steps))
        for dx, dy in [(0, 0)] + [(math.cos(k) * tip, math.sin(k) * tip) for k in np.arange(6) * math.pi / 3]:
            best = np.maximum(best, self(r * np.cos(a) + dx, r * np.sin(a) + dy))
        # The arm is heavy. It glides over what is short and rides what is long.
        k = np.array([1, 4, 7, 4, 1.0]) / 17
        return sum(w * np.roll(best, i - 2, 1) for i, w in enumerate(k))


def margherita():
    """Eight real slices, cut faces included. The slice's number rides along in `ao`."""
    top = Relief("margherita", soft=0.011)
    parts = []
    radii = np.concatenate([np.linspace(0.02, 0.80, 22), np.linspace(0.825, 1.0, 17)])
    for k in range(8):
        a = (k + np.linspace(0.0, 1.0, 37)) * kit.TAU / 8
        inset = 0.0022 / np.maximum(radii, 0.05)
        aa = k * kit.TAU / 8 + inset[:, None] + (a - k * kit.TAU / 8)[None] * (1 - 2 * inset[:, None] / (kit.TAU / 8))
        x, y = radii[:, None] * np.cos(aa), radii[:, None] * np.sin(aa)
        z = np.maximum(top(x, y), 0.0)
        z[-1] = 0.0
        e = 0.006
        n = kit.norm(np.stack([-(top(x + e, y) - top(x - e, y)) / (2 * e), -(top(x, y + e) - top(x, y - e)) / (2 * e), np.ones_like(x)], -1))
        rows, cols = x.shape
        f = [(i * cols + j, (i + 1) * cols + j, (i + 1) * cols + j + 1, i * cols + j + 1) for i in range(rows - 1) for j in range(cols - 1)]
        parts.append(kit.Part("pizza", np.stack([x, y, z], -1).reshape(-1, 3), n.reshape(-1, 3), f, "pizza", np.stack([x, y], -1).reshape(-1, 2)))
        for side, column in ((-1, 0), (1, cols - 1)):
            px, py, pz = x[:, column], y[:, column], z[:, column]
            t = aa[len(radii) // 2, column]
            out = np.array([-math.sin(t), math.cos(t), 0.0]) * side
            v = np.concatenate([np.stack([px, py, pz], 1), np.stack([px, py, np.zeros_like(pz)], 1)])
            m = len(px)
            f = [(i, i + 1, m + i + 1, m + i) if side < 0 else (i, m + i, m + i + 1, i + 1) for i in range(m - 1)]
            parts.append(kit.Part("face", v, np.tile(out, (2 * m, 1)), f, "pizza", np.stack([v[:, 0], v[:, 1]], 1)))
        # A little base under the cuts, so nothing behind the pizza shows through them.
        t = (k + np.linspace(-0.012, 1.012, 13)) * kit.TAU / 8
        ring = np.stack([np.cos(t) * 0.965, np.sin(t) * 0.965], 1)
        v = np.vstack([[0.0, 0.0], ring])
        parts.append(kit.Part("base", np.column_stack([v, np.full(len(v), 0.002)]), np.tile([0, 0, 1.0], (len(v), 1)), [(0, i, i + 1) for i in range(1, 13)], "pizza", v))
        for q in parts[-4:]:
            q.ao = np.full(len(q.v), (k + 0.5) / 8)
    return parts + [label(0.080)]


WATER = 0.080


def deep_end():
    """A round pool. The floor is not modelled: the shader looks for it, much deeper than the disc is thick."""
    rim = lathe("rim", [(0.952, 0.0), (1.0, 0.0, 0.004), (1.0, 0.100, 0.014), (0.952, 0.100, 0.012), (0.952, 0.052)], 256, "coping", seg=6)
    island = lathe("island", [(0.428, 0.052), (0.428, 0.100, 0.011), (0.0, 0.100)], 160, "coping", seg=6)
    r = np.linspace(0.4285, 0.9515, 40)
    a = np.arange(193) / 192 * kit.TAU
    x, y = r[:, None] * np.cos(a), r[:, None] * np.sin(a)
    n = np.tile([0, 0, 1.0], (x.size, 1))
    f = [(i * 193 + j, (i + 1) * 193 + j, (i + 1) * 193 + j + 1, i * 193 + j + 1) for i in range(39) for j in range(192)]
    water = kit.Part("water", np.stack([x, y, np.full_like(x, WATER)], -1).reshape(-1, 3), n, f, "water", np.stack([x, y], -1).reshape(-1, 2))
    return [rim, island, water, label(0.100)]


def duck():
    """Faces +x, floats at z = 0. Its eyes are Mai's."""
    def body(p):
        d = kit.ellipsoid(p, (-0.004, 0, 0.030), (0.112, 0.076, 0.056))
        d = kit.smin(d, kit.ellipsoid(p, (-0.098, 0, 0.068), (0.040, 0.030, 0.022), kit.rot("y", 38)), 0.034)
        d = kit.smin(d, kit.capsule(p, (0.050, 0, 0.060), (0.058, 0, 0.110), 0.034), 0.030)
        d = kit.smin(d, kit.ellipsoid(p, (0.064, 0, 0.140), (0.058, 0.055, 0.053)), 0.018)
        side = p * (1, 0, 1) + np.abs(p[..., 1:2]) * (0, 1, 0)
        wing = kit.ellipsoid(side, (-0.022, 0.070, 0.050), (0.058, 0.019, 0.031), kit.rot("y", 12))
        d = kit.smin(d, wing, 0.010)
        return kit.smin(d, kit.capsule(p, (0.050, 0, 0.196), (0.036, 0, 0.205), 0.007), 0.014)

    def beak(p):
        top = kit.ellipsoid(p, (0.122, 0, 0.133), (0.031, 0.030, 0.0085), kit.rot("y", -10))
        return kit.smin(top, kit.ellipsoid(p, (0.117, 0, 0.121), (0.025, 0.024, 0.0075), kit.rot("y", 9)), 0.004)

    def eyes(p):
        q = p * (1, 0, 1) + np.abs(p[..., 1:2]) * (0, 1, 0)
        return kit.capsule(q, (0.1085, 0.0290, 0.1475), (0.1050, 0.0280, 0.1650), 0.0082)
    return [kit.solid("duck", body, (-0.17, -0.12, -0.04), (0.14, 0.12, 0.23), 0.0062, "duck"),
            kit.solid("beak", beak, (0.07, -0.05, 0.10), (0.17, 0.05, 0.16), 0.0036, "beak"),
            kit.solid("eyes", eyes, (0.08, -0.05, 0.125), (0.13, 0.05, 0.185), 0.0030, "ink")]


def southerly():
    """Open sea on a plate, with a slab of air above it for the shader to fill with weather."""
    sea = lathe("sea", [(0.0, 0.0), (0.990, 0.0, 0.004), (1.0, 0.012, 0.006), (0.992, 0.028, 0.008), (0.0, 0.028)], 256, "sea", seg=6)
    air = lathe("air", [(0.992, 0.029), (0.992, 0.152, 0.012), (0.0, 0.152)], 96, "cloud", seg=3)
    return [sea, label(0.040), air]


SAND = 0.058
# x, y, size, turn. They stand inside the last groove, where the needle never goes.
STONES = ((-0.505, 0.075, 0.082, 0.5), (-0.440, 0.245, 0.044, 2.1), (0.300, -0.425, 0.057, 1.1))


def raked():
    """A tray of sand, a small island for the label and three stones."""
    tray = lathe("tray", [(0.958, 0.050), (0.958, 0.086, 0.008), (1.0, 0.086, 0.012), (1.0, 0.0, 0.005), (0.95, 0.0)][::-1], 256, "wood", seg=6)
    island = lathe("island", [(0.412, 0.050), (0.412, 0.084, 0.007), (0.0, 0.084)], 160, "wood", seg=6)
    r = np.linspace(0.411, 0.960, 12)
    a = np.arange(193) / 192 * kit.TAU
    x, y = r[:, None] * np.cos(a), r[:, None] * np.sin(a)
    f = [(i * 193 + j, (i + 1) * 193 + j, (i + 1) * 193 + j + 1, i * 193 + j + 1) for i in range(11) for j in range(192)]
    sand = kit.Part("sand", np.stack([x, y, np.full_like(x, SAND)], -1).reshape(-1, 3), np.tile([0, 0, 1.0], (x.size, 1)), f, "sand", np.stack([x, y], -1).reshape(-1, 2))
    stones = []
    for k, (cx, cy, s, turn) in enumerate(STONES):
        def rock(p, s=s, k=k, turn=turn):
            q = (p - (0, 0, 0)) / s @ kit.rot("z", math.degrees(turn))
            d = kit.ellipsoid(q, (0, 0, 0.10), (1.0, 0.70, 0.86))
            # Knocked off flat here and there, then worn by weather.
            rng = np.random.default_rng(40 + k)
            for _ in range(9):
                n = kit.norm(rng.standard_normal(3) + (0, 0, 0.35))
                d = -kit.smin(-d, -((q @ n) - rng.uniform(0.62, 0.82)), 0.10)
            w = np.sin(q[..., 0] * 5.1 + k) * np.sin(q[..., 1] * 6.3) * np.sin(q[..., 2] * 5.7 + 1)
            return (d + 0.035 * w) * s
        b = 1.25 * s
        stones.append(kit.solid("stone", rock, (-b, -b, -0.02), (b, b, b), s / 13, "stone").moved(cx, cy, SAND - 0.004))
    return [tray, island, sand] + stones + [label(0.084)]


# The crown, as PlayerGem.metal cuts it.
TABLE, GIRDLE, TABLE_R, STAR_R, SIDES = 0.185, 0.095, 0.470, 0.760, 12


def brilliant():
    """Flat facets only. The inside is the shader's work."""
    step = kit.TAU / SIDES
    slope = (TABLE - GIRDLE) / (1 - TABLE_R)

    def at(angle, r, z):
        return np.array([math.cos(angle) * r, math.sin(angle) * r, z])
    star_z = TABLE - slope * (STAR_R * math.cos(step / 2) - TABLE_R)
    faces = [[at(k * step, TABLE_R, TABLE) for k in range(SIDES)]]
    for k in range(SIDES):
        a = k * step
        t0, t1 = at(a, TABLE_R, TABLE), at(a + step, TABLE_R, TABLE)
        s0, s1 = at(a - step / 2, STAR_R, star_z), at(a + step / 2, STAR_R, star_z)
        g0, g1, m = at(a, 1.0, GIRDLE), at(a + step, 1.0, GIRDLE), at(a + step / 2, 1.0, GIRDLE)
        faces += [[t0, s1, t1], [t0, s0, g0, s1], [s1, g0, m], [s1, m, g1]]
        # The girdle, and a glimpse of the facets turning under it.
        for p, q in ((g0, m), (m, g1)):
            low = [p * (1, 1, 0) + (0, 0, 0.070), q * (1, 1, 0) + (0, 0, 0.070)]
            faces.append([low[0], low[1], q, p])
            under = [v * (0.93, 0.93, 0) + (0, 0, 0.008) for v in low]
            faces.append([under[0], under[1], low[1], low[0]])
    v, n, f = [], [], []
    for face in faces:
        face = np.asarray(face)
        normal = kit.norm(np.cross(face[1] - face[0], face[2] - face[0]))
        middle = face.mean(0)
        if normal @ (middle * (1, 1, 0) + (0, 0, 0.3 if middle[2] > 0.09 else 0)) < 0:
            face, normal = face[::-1], -normal
        at_ = sum(len(q) for q in v)
        v.append(face)
        n.append(np.tile(normal, (len(face), 1)))
        f.append(tuple(range(at_, at_ + len(face))))
    v = np.vstack(v)
    return [kit.Part("gem", v, np.vstack(n), f, "gem", v[:, :2].copy())]


def crown_height(x, y):
    """The surface the needle climbs, song after song."""
    step = kit.TAU / SIDES
    slope = (TABLE - GIRDLE) / (1 - TABLE_R)
    a = np.arctan2(y, x)
    k = np.round(a / step)
    z = np.full_like(x, TABLE)

    def cut(angle, s, at, top):
        return top - s * (x * np.cos(angle) + y * np.sin(angle) - at)
    z = np.minimum(z, cut(k * step, slope, TABLE_R, TABLE))
    side = np.where(a / step > k, 1.0, -1.0)
    m = k * step + side * step / 2
    edge = TABLE_R * math.cos(step / 2)
    star_z = TABLE - slope * (STAR_R * math.cos(step / 2) - TABLE_R)
    z = np.minimum(z, cut(m, (TABLE - star_z) / (STAR_R - edge), edge, TABLE))
    return z


def crown_track(rings=32, steps=256):
    r = np.linspace(0.40, 1.00, rings)[:, None]
    a = (np.arange(steps) / steps * kit.TAU)[None]
    return crown_height(r * np.cos(a), r * np.sin(a))

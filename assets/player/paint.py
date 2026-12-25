"""Surfaces drawn from noise. python3 paint.py <name> [size], needs numpy and Pillow.

Everything is made here from scratch. Each writes textures/<name>-*.png and, where
the needle has to follow the surface, textures/<name>.npy with its height.
"""
import math
import os
import sys

import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "textures")
TAU = 2 * math.pi


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    """Between two numbers, fields or colours."""
    t = np.asarray(t)
    is_color = any(np.ndim(v) in (1, 3) for v in (a, b))
    return a + (b - a) * (t[..., None] if is_color and np.ndim(t) == 2 else t)


def srgb(h):
    h = h.lstrip("#")
    return linear(np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]))


def linear(c):
    c = np.asarray(c, float)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def encoded(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


class Field:
    """A square of the disc's plane, `span` units to each side of the spindle."""

    def __init__(self, size, span=1.04):
        self.size, self.span = size, span
        c = (np.arange(size) + 0.5) / size * 2 * span - span
        self.x, self.y = np.meshgrid(c, -c)     # Rows run from the back edge forward, as textures do.
        self.r, self.a = np.hypot(self.x, self.y), np.arctan2(self.y, self.x)
        f = np.fft.fftfreq(size) * size / (2 * span)
        self.f = np.hypot(*np.meshgrid(f, f))

    def noise(self, seed, low, high, fall=1.0):
        """Smooth noise with features between 1/high and 1/low units, about -1 to 1."""
        white = np.random.default_rng(seed).standard_normal((self.size, self.size)).astype(np.float32)
        f = np.maximum(self.f, 1e-6)
        shape = np.where((f >= low * 0.5) & (f <= high * 2), 1 / f ** fall, 0) * np.exp(-(f / high) ** 4) * (1 - np.exp(-(f / low) ** 4))
        out = np.fft.ifft2(np.fft.fft2(white) * shape).real
        return out / (np.std(out) * 2.2)

    def blur(self, image, radius):
        shape = np.exp(-2 * (math.pi * radius * self.f) ** 2)
        return np.fft.ifft2(np.fft.fft2(image) * shape).real

    def cells(self, seed, count):
        """Distance to the nearest of many scattered points, and which one it was."""
        n = max(3, int(round(math.sqrt(count))))
        jitter = np.random.default_rng(seed).random((n + 2, n + 2, 3))
        u, v = (self.x / self.span * 0.5 + 0.5) * n + 1, (self.y / self.span * 0.5 + 0.5) * n + 1
        best, who = np.full(u.shape, 9.0), np.zeros(u.shape)
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                cx, cy = np.clip(np.floor(u).astype(int) + i, 0, n + 1), np.clip(np.floor(v).astype(int) + j, 0, n + 1)
                d = np.hypot(cx + jitter[cx, cy, 0] - u, cy + jitter[cx, cy, 1] - v)
                near = d < best
                best, who = np.where(near, d, best), np.where(near, jitter[cx, cy, 2], who)
        return best * 2 * self.span / n, who

    def normal(self, height):
        s = 2 * self.span / self.size
        dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * s)
        dy = -(np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * s)
        n = np.stack([-dx, -dy, np.ones_like(dx)], -1)
        return n / np.linalg.norm(n, axis=-1, keepdims=True)


def ring(angle, seed, waves=(3, 5, 9, 14)):
    """Noise around the turn that meets itself."""
    rng = np.random.default_rng(seed)
    return sum(math.sqrt(1 / (k + 1)) * np.cos(w * angle + rng.random() * TAU) * rng.uniform(0.6, 1) for k, w in enumerate(waves)) / 1.8


def save(name, image):
    os.makedirs(OUT, exist_ok=True)
    Image.fromarray(np.round(np.clip(image, 0, 1) * 255).astype(np.uint8)).save(os.path.join(OUT, name + ".png"))


# ---------------------------------------------------------------- pizza


def margherita(size=1536):
    g = Field(size)
    x, y, r, a = g.x, g.y, g.r, g.a
    rng = np.random.default_rng(12)
    soft, mid, fine = g.noise(1, 1.2, 4), g.noise(2, 5, 16), g.noise(3, 22, 90)
    warp_x, warp_y = g.noise(4, 2, 7) * 0.03, g.noise(5, 2, 7) * 0.03

    # The rim: an uneven rope of dough with a few big blisters.
    inside, outside = 0.835 + 0.022 * ring(a, 21), 0.985 + 0.011 * ring(a, 22, (2, 5, 8, 13))
    u = np.clip((r - inside) / (outside - inside), 0, 1)
    puff = np.sin(math.pi * np.clip(u, 0, 1) ** 0.80) ** 0.62
    height = 0.040 + (0.070 + 0.022 * ring(a, 23, (4, 7, 11, 17)) + 0.010 * soft) * puff
    blister = np.zeros_like(r)
    for _ in range(26):
        t, s = rng.random() * TAU, rng.uniform(0.03, 0.075)
        c = rng.uniform(0.885, 0.945)
        d = np.hypot(x - math.cos(t) * c, y - math.sin(t) * c) / s
        blister = np.maximum(blister, np.clip(1 - d * d, 0, 1) ** 0.7 * s * 0.42)
    height += blister * step(0.02, 0.35, u) * step(1.0, 0.75, u)
    height = np.where(r > outside, 0.040 * step(outside + 0.02, outside, r), height)
    height += 0.0016 * fine * step(0, 0.2, u)
    rim = step(0.0, 0.14, u)

    # Sauce, pushed out toward the rim.
    sauce_top = 0.047 + 0.0035 * mid + 0.0018 * fine + 0.006 * step(0.6, 0.83, r)
    height = height * rim + np.maximum(sauce_top, 0.030) * (1 - rim)

    # Torn mozzarella, melted into itself.
    field = np.zeros_like(r)
    spots = []
    for _ in range(21):
        # Of a few tries, keep the one farthest from the rest. Even, never regular.
        t, c = rng.random(24) * TAU, np.sqrt(rng.uniform(0.42 ** 2, 0.77 ** 2, 24))
        tries = np.stack([np.cos(t) * c, np.sin(t) * c], 1)
        away = [min((np.hypot(*(p - q)) for q, _ in spots), default=9) for p in tries]
        spots.append((tries[int(np.argmax(away))], rng.uniform(0.066, 0.122)))
    ragged = g.noise(10, 9, 34)
    for p, s in spots:
        d2 = (x + warp_x * 1.5 - p[0]) ** 2 + (y + warp_y * 1.5 - p[1]) ** 2
        field += np.exp(-d2 / (s * s) * 1.05)
    field += (0.11 * mid + 0.07 * ragged) * step(0.08, 0.4, field) + 0.05 * soft
    cheese = step(0.36, 0.50, field) * (1 - rim)
    body = np.clip((field - 0.36) / 0.80, 0, 1)
    melt = 0.0085 * step(0, 0.10, body) + 0.021 * body ** 0.8 + 0.0022 * ragged * body
    bubble, _ = g.cells(31, 700)
    melt += 0.0045 * np.clip(1 - (bubble / 0.026) ** 2, 0, 1) * step(0.2, 0.5, body)
    height += melt * cheese

    # Basil. Each leaf is cupped, with a rib and a few arching veins.
    leaf_mask, leaf_vein, leaf_height, leaf_tone = (np.zeros_like(r) for _ in range(4))
    leaves = ((0.42, 0.605, 0.9, 0.150), (0.78, 0.690, 2.9, 0.108), (1.96, 0.655, 2.5, 0.138), (2.98, 0.590, 4.2, 0.155),
              (3.32, 0.700, 5.9, 0.112), (4.32, 0.640, 0.2, 0.146), (5.52, 0.600, 5.6, 0.152))
    for t, c, turn, s in leaves:
        px, py = x - math.cos(t) * c, y - math.sin(t) * c
        lx, ly = (px * math.cos(turn) + py * math.sin(turn)) / s, (-px * math.sin(turn) + py * math.cos(turn)) / s
        ly = ly - 0.16 * lx * lx + 0.05
        half = 0.62 * np.clip(1 - np.abs(lx) ** 2.1, 0, 1) ** 0.62 * (1 - 0.26 * lx) * (1 + 0.012 * np.sin(lx * 17 + turn))
        m = step(0.0, 0.03, half - np.abs(ly)) * (np.abs(lx) < 1)
        side = np.clip(np.abs(ly) / np.maximum(half, 1e-3), 0, 1)
        arch = np.mod(lx * 3.1 - np.abs(ly) * 1.5 + 0.9 * ly * ly, 1) - 0.5
        veins = np.exp(-(ly / 0.020) ** 2) + 0.55 * np.exp(-(arch / 0.07) ** 2) * step(0.02, 0.12, np.abs(ly)) * (1 - side) ** 0.4
        pillow = 0.007 * (1 - np.clip(np.abs(arch) * 2, 0, 1)) * -1 + 0.007
        h = 0.012 + 0.020 * np.sin(side * 2.1) + 0.012 * np.sin(lx * 3.4 + turn) * side + pillow * (1 - side) + 0.010 * lx * lx
        take = m > leaf_mask
        leaf_mask, leaf_vein = np.where(take, m, leaf_mask), np.where(take, np.clip(veins, 0, 1), leaf_vein)
        leaf_height, leaf_tone = np.where(take, h, leaf_height), np.where(take, side + 0.25 * lx, leaf_tone)
    base = g.blur(height, 0.018)
    height = height * (1 - leaf_mask) + (base + leaf_height) * leaf_mask

    # Cut into eight. The cheese has half closed the cuts again.
    cut = np.full_like(r, 9.0)
    for k in range(8):
        t = k * TAU / 8
        along = x * math.cos(t) + y * math.sin(t)
        cut = np.where(along > 0, np.minimum(cut, np.abs(-x * math.sin(t) + y * math.cos(t)) + 0.0025 * mid), cut)
    groove = np.exp(-(np.maximum(cut, 0) / 0.0075) ** 2)
    closed = cheese * step(-0.2, 0.7, soft) * 0.6
    height -= groove * (0.022 + 0.022 * rim) * (1 - closed)

    # Colour.
    tomato = mix(srgb("#AE2A16"), srgb("#7A170D"), step(-0.6, 0.9, mid)) * (1 + 0.15 * fine[..., None])
    tomato = mix(tomato, srgb("#CC4C22"), step(0.35, 1.3, soft + 0.4 * fine) * 0.55)
    tomato = mix(tomato, srgb("#64180D"), step(0.68, 0.84, r) * 0.45)
    herb, who = g.cells(41, 5200)
    tomato = mix(tomato, srgb("#35401B"), step(0.0062, 0.0035, herb + 0.002 * fine) * (who > 0.80) * 0.75)
    cream = mix(srgb("#F6E9CC"), srgb("#EFD9A8"), step(-0.4, 1.0, mid + 0.5 * ragged))
    # Thin at the edge, so the sauce comes through and the oil gathers there.
    thin = step(0.42, 0.02, body)
    cream = mix(cream, srgb("#E59457"), thin * 0.80)
    toast = step(0.75, 1.45, g.noise(6, 7, 26) + 0.70 * body + 0.35 * np.clip(1 - bubble / 0.026, 0, 1))
    cream = mix(cream, mix(srgb("#D98E3E"), srgb("#8E4A18"), step(0.35, 1.1, fine * 0.4 + toast * 0.8)), toast * 0.72)
    color = mix(tomato, cream, cheese)
    bake = np.clip(0.36 + 0.52 * (puff - 0.55) + 0.34 * soft + 0.22 * mid, 0, 1)
    dough = mix(srgb("#EBCB97"), srgb("#B66A28"), bake)
    dough = mix(dough, srgb("#F3E3C4"), step(0.5, 1.3, g.noise(7, 9, 40) + 0.5 * mid) * 0.30)
    char, _ = g.cells(51, 520)
    scorch = step(0.040, 0.010, char + 0.014 * fine) * step(0.0, 0.9, g.noise(8, 2, 8) + 0.8 * puff - 0.2)
    scorch = np.maximum(scorch, step(0.45, 0.95, blister / 0.03 + 0.35 * fine - 0.05) * 0.9)
    dough = mix(dough, mix(srgb("#6A3514"), srgb("#1C0F0A"), step(0.35, 0.95, scorch)), np.clip(scorch, 0, 1) * 0.92)
    dough = mix(dough, srgb("#B4501F"), step(0.20, 0.0, u) * 0.65)
    color = mix(color, dough, rim)
    green = mix(srgb("#37761F"), srgb("#1C4A12"), step(0.0, 1.1, leaf_tone + 0.35 * mid))
    green = mix(green, srgb("#86AC52"), leaf_vein * 0.42) * (1 + 0.07 * fine[..., None])
    color = mix(color, green, leaf_mask)
    color = mix(color, srgb("#B07C40"), groove * (1 - closed) * 0.5 * (1 - leaf_mask))
    color = color * (1 - 0.34 * groove * (1 - closed))[..., None]

    # How wet it is, and how much sky each point sees.
    oil = step(0.35, 1.0, g.noise(9, 4, 14) + 0.35 * soft) * (1 - rim)
    rough = mix(mix(0.30, 0.26, cheese), 0.13, oil * 0.9)
    rough = mix(mix(rough, 0.62, rim), 0.27, leaf_mask)
    open_ = np.ones_like(r)
    for radius, gain in ((0.010, 9.0), (0.030, 6.0), (0.080, 3.0)):
        open_ *= np.clip(1 - np.clip(g.blur(height, radius) - height, 0, None) * gain, 0.35, 1)
    n = g.normal(height)
    # Only the cheese and the basil give when the beat comes. Kept in the colour's alpha.
    give = np.maximum(cheese * step(0.0, 0.5, body), leaf_mask * 0.7)
    save("margherita-color", np.concatenate([encoded(color), give[..., None]], -1))
    save("margherita-shape", np.stack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, open_, rough], -1))
    np.save(os.path.join(OUT, "margherita.npy"), height.astype(np.float32))
    print("margherita", round(float(height.min()), 4), round(float(height.max()), 4))


# ---------------------------------------------------------------- storm


def southerly(size=1024):
    """A cyclone from above, turning clockwise as they do in the south. r: height of the cloud, g: billows, b: open sea."""
    g = Field(size, 1.0)
    r, a = np.maximum(g.r, 1e-3), g.a
    # Arms run clockwise on the way in.
    wound = a - 2.55 * np.log(r / 0.45)
    tile = Field(1024, 1.0)

    def swirl(seed, along, across, low, high, fall=1.0):
        """Noise drawn out along the wind."""
        n = tile.noise(seed, low, high, fall)
        u = np.mod(wound / TAU * along, 1) * 1024
        v = np.mod(np.log(r) * across, 1) * 1024
        i, j = u.astype(int) % 1024, v.astype(int) % 1024
        fu, fv = u - np.floor(u), v - np.floor(v)
        i1, j1 = (i + 1) % 1024, (j + 1) % 1024
        return (n[j, i] * (1 - fu) + n[j, i1] * fu) * (1 - fv) + (n[j1, i] * (1 - fu) + n[j1, i1] * fu) * fv

    streak, puff = swirl(3, 3, 0.55, 1.2, 5), swirl(4, 5, 1.0, 3, 11)
    lumps, _ = g.cells(9, 900)
    curd, _ = g.cells(10, 3000)
    fine, _ = g.cells(11, 9000)
    billow = 0.52 * np.clip(1 - (lumps / 0.060) ** 2, 0, 1) + 0.31 * np.clip(1 - (curd / 0.033) ** 2, 0, 1) + 0.17 * np.clip(1 - (fine / 0.019) ** 2, 0, 1)
    arms = 0.5 + 0.5 * np.cos(2 * wound + 0.7 * streak)
    thin = 0.5 + 0.5 * np.cos(5 * wound + 1.3 + 1.1 * streak)
    wall = np.exp(-((r - 0.482) / 0.055) ** 2)
    core = step(0.74, 0.46, r)
    cover = 0.52 * wall + 0.40 * core + step(0.22, 0.95, arms) * step(1.06, 0.66, r) * 0.52 + step(0.45, 1.0, thin) * 0.22 * step(1.04, 0.72, r)
    cover += 0.17 * streak + 0.13 * puff - 0.30 * step(0.72, 1.02, r)
    cover *= step(0.402, 0.440, r) * step(0.990, 0.93, r + 0.025 * puff)
    height = np.clip(cover, 0, 1.2) / 1.2
    height = np.clip(height * (0.52 + 0.78 * billow) + 0.10 * (billow - 0.45) * step(0.08, 0.35, height), 0, 1)
    sea = np.clip(0.5 + 0.26 * swirl(6, 9, 1.8, 6, 26) + 0.2 * streak, 0, 1)
    save("southerly", np.stack([height, billow, sea], -1))
    print("southerly", round(float(height.mean()), 3))


# ---------------------------------------------------------------- sand


def raked(size=512):
    """Fine grit that tiles. rg: which way each grain leans, b: its shade."""
    g = Field(size, 1.0)
    grit = g.noise(1, 40, 200, 0.2) + 0.5 * g.noise(2, 14, 50)
    n = g.normal(grit * 0.0032)
    shade = np.clip(0.5 + 0.26 * g.noise(3, 60, 230, 0.1) + 0.16 * g.noise(4, 3, 12), 0, 1)
    save("raked", np.stack([np.clip(n[..., 0] * 0.9 + 0.5, 0, 1), np.clip(n[..., 1] * 0.9 + 0.5, 0, 1), shade], -1))
    print("raked")


# ---------------------------------------------------------------- water


def caustics(size=192, frames=24):
    """Light bent by moving water, gathered on the floor. It tiles, and the last frame leads into the first."""
    rng = np.random.default_rng(5)
    waves = []
    for _ in range(26):
        k = rng.integers(-5, 6, 2)
        n = math.hypot(*k)
        if n < 1.4 or n > 5.6:
            continue
        # Longer waves travel slower. Whole turns per loop keep it seamless.
        waves.append((k, max(1, round(0.42 * math.sqrt(n) * 1.6)), rng.random() * TAU, rng.uniform(0.6, 1) / n ** 1.25))
    fine = size * 5
    u, v = np.meshgrid((np.arange(fine) + 0.5) / fine, (np.arange(fine) + 0.5) / fine)
    sheets = []
    for i in range(frames):
        t = i / frames
        gx, gy = np.zeros_like(u), np.zeros_like(u)
        for k, speed, phase, a in waves:
            s = np.cos(TAU * (k[0] * u + k[1] * v - speed * t) + phase) * a
            gx += s * k[0]
            gy += s * k[1]
        x, y = (u + gx * 0.0128) % 1, (v + gy * 0.0128) % 1
        light, *_ = np.histogram2d(y.ravel(), x.ravel(), bins=size, range=((0, 1), (0, 1)))
        light /= light.mean()
        # A small sun, not a point.
        light = sum(np.roll(light, (a, b), (0, 1)) * w for a, b, w in [(0, 0, 4), (1, 0, 2), (-1, 0, 2), (0, 1, 2), (0, -1, 2), (1, 1, 1), (-1, 1, 1), (1, -1, 1), (-1, -1, 1)]) / 16
        sheets.append(np.pad(np.clip(light / 5, 0, 1) ** 0.5, 2, mode="wrap"))
    wide = np.vstack([np.hstack(sheets[r * 6:r * 6 + 6]) for r in range(frames // 6)])
    save("caustics", wide)
    print("caustics", wide.shape)


if __name__ == "__main__":
    size = {"size": int(sys.argv[2])} if len(sys.argv) > 2 else {}
    globals()[sys.argv[1].replace("-", "_")](**size)

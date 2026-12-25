"""The board the collection lies on. One tile per disc and an end on either side,
so it grows with the collection. Same white, same dots, same lamp as the player.
"""
import numpy as np

from kit import bar, circle, extrude, lathe, merge, path, sheet, tube  # noqa: F401
import kit

PITCH = 1.62        # From one disc to the next
SCALE = 0.70        # Discs lie here smaller than they play
WELL = 0.742
DEPTH = 0.86
TOP, LOW = 0.150, 0.030
FELT = 0.128
END = 0.26
LAMP = (0.655, -0.700)


def _edge(name, x0, x1, side):
    """Front and back faces, with the same rounded lip as the deck. They run unbroken from tile to tile."""
    profile = [(-0.012, LOW, 0), (-0.012, TOP - 0.034, 0)], [(-0.016, TOP - 0.038), (0.0, TOP - 0.038, 0.004), (0.0, TOP, 0.010), (-0.030, TOP)]
    parts = []
    for points, material in zip(profile, ("dots", "board")):
        p, n = path(points, 8)
        k = len(p)
        v, m, uv = [], [], []
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
        for x in (x0, x1):
            v.append(np.stack([np.full(k, x), side * (DEPTH + p[:, 0]), p[:, 1]], 1))
            m.append(np.stack([np.zeros(k), side * n[:, 0], n[:, 1]], 1))
            uv.append(np.stack([np.full(k, x), run], 1))
        faces = []
        for j in range(k - 1):
            q = (j, k + j, k + j + 1, j + 1)
            faces.append(q if side < 0 else tuple(reversed(q)))
        parts.append(kit.Part(name, np.vstack(v), np.vstack(m), faces, material, np.vstack(uv)))
    return parts


def tile():
    h = PITCH / 2
    well, _ = circle(WELL + 0.006, 160)
    y = DEPTH - 0.030
    top = sheet("top", np.array([[-h, -y], [h, -y], [h, y], [-h, y]]), TOP, "board", holes=[well])
    rim = lathe("rim", [(WELL + 0.006, TOP), (WELL, TOP - 0.006, 0.004), (WELL, FELT)], 160, "board", seg=4)
    rim.n[:, :2] *= -1
    rim.f = [tuple(reversed(q)) for q in rim.f]
    rim.n[:, 2] = np.abs(rim.n[:, 2])
    felt = lathe("felt", [(WELL, FELT), (0.0, FELT)], 96, "felt")
    pin = lathe("pin", [(0.0150, FELT), (0.0150, FELT + 0.045, 0.013), (0.0, FELT + 0.055)], 32, "metal", seg=6)
    lamp = bar("lamp", 0.0172, 0.0434, TOP - 0.002, TOP + 0.005, 0.0171, 0.003, "lamp", seg=12).moved(*LAMP)
    return [top, rim, felt, pin, lamp] + _edge("edge", -h, h, -1) + _edge("edge", -h, h, 1)


def end():
    """The right hand end. The left one is the same piece turned round."""
    h = PITCH / 2
    p, n = path([(0.0, -DEPTH), (END, -DEPTH, 0.09), (END, DEPTH, 0.09), (0.0, DEPTH)], 10)
    keep = slice(1, -1)
    outline, out = p[keep], n[keep]
    full = np.vstack([[[0.0, -DEPTH]], outline, [[0.0, DEPTH]]])
    normals = np.vstack([[out[0]], out, [out[-1]]])
    band = _open("end", full, normals, [(-0.012, LOW, 0), (-0.012, TOP - 0.034, 0)], "dots")
    lip = _open("end", full, normals, [(-0.016, TOP - 0.038), (0.0, TOP - 0.038, 0.004), (0.0, TOP, 0.010), (-0.030, TOP)], "board")
    inner = full - normals * 0.030
    inner[0], inner[-1] = [0.0, -DEPTH + 0.030], [0.0, DEPTH - 0.030]
    top = sheet("end", inner, TOP, "board")
    return [q.moved(h) for q in (band, lip, top)]


def _open(name, outline, normals, profile, material):
    """Like extrude, along a line that doesn't close."""
    p, m = path(profile, 8)
    count, k = len(outline), len(p)
    v = np.concatenate([outline[:, None, :] + normals[:, None, :] * p[None, :, 0:1], np.broadcast_to(p[None, :, 1:2], (count, k, 1))], -1).reshape(-1, 3)
    n = np.concatenate([normals[:, None, :] * m[None, :, 0:1], np.broadcast_to(m[None, :, 1:2], (count, k, 1))], -1).reshape(-1, 3)
    along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(outline, axis=0), axis=1))]) + PITCH / 2
    rise = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    f = [(i * k + j, (i + 1) * k + j, (i + 1) * k + j + 1, i * k + j + 1) for i in range(count - 1) for j in range(k - 1)]
    return kit.Part(name, v, kit.norm(n), f, material, np.stack([np.repeat(along, k), np.tile(rise, count)], 1))

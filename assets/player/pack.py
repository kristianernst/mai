"""One file per item: a JSON header, then vertices, indices and textures as the GPU reads them.

"MAI1" | header length | header | padding to 256 | blobs, each aligned to 256.
Vertices are 16 bytes: position in the mesh's bounds and occlusion (4 x unorm16),
octahedral normal (2 x snorm16), uv in the mesh's uv bounds (2 x unorm16).
"""
import json
import os
import struct
import subprocess
import tempfile

import numpy as np

CONVERTER = ["xcrun", "TextureConverter"]


def octahedral(n):
    n = n / np.maximum(np.abs(n).sum(1, keepdims=True), 1e-12)
    xy = n[:, :2].copy()
    low = n[:, 2] < 0
    xy[low] = (1 - np.abs(n[low][:, ::-1][:, 1:3])) * np.where(n[low][:, :2] >= 0, 1, -1)
    return xy


class Pack:
    def __init__(self, item, kind, **info):
        self.head = {"id": item, "kind": kind, "info": info, "nodes": [], "meshes": [], "textures": [], "tables": []}
        self.blobs, self.size = [], 0

    def _add(self, data):
        pad = -self.size % 256
        self.blobs.append(b"\0" * pad + data)
        at = self.size + pad
        self.size = at + len(data)
        return at

    def node(self, name, pivot=(0, 0, 0)):
        self.head["nodes"].append({"name": name, "pivot": [round(float(v), 6) for v in pivot]})

    def mesh(self, node, part, material=None):
        tris = part.triangles().astype(np.uint32)
        v, n = part.v, part.n / np.linalg.norm(part.n, axis=1, keepdims=True)
        uv = part.uv if part.uv is not None else np.zeros((len(v), 2))
        ao = part.ao if part.ao is not None else np.ones(len(v))
        low, span = v.min(0), np.maximum(np.ptp(v, axis=0), 1e-6)
        ulow, uspan = uv.min(0), np.maximum(np.ptp(uv, axis=0), 1e-6)
        out = np.zeros((len(v), 8), np.uint16)
        out[:, :3] = np.round((v - low) / span * 65535)
        out[:, 3] = np.round(np.clip(ao, 0, 1) * 65535)
        out[:, 4:6] = np.round(np.clip(octahedral(n), -1, 1) * 32767).astype(np.int16).view(np.uint16)
        out[:, 6:8] = np.round((uv - ulow) / uspan * 65535)
        # Identical vertices share an index, which also keeps the vertex cache warm.
        unique, index = np.unique(out, axis=0, return_inverse=True)
        tris = index.reshape(-1)[tris]
        tris = tris[(tris[:, 0] != tris[:, 1]) & (tris[:, 1] != tris[:, 2]) & (tris[:, 0] != tris[:, 2])]
        order, seen = np.unique(tris.reshape(-1), return_index=True)
        rank = np.empty(len(unique), np.uint32)
        rank[order[np.argsort(seen)]] = np.arange(len(order))
        verts = np.zeros((len(order), 8), np.uint16)
        verts[rank[order]] = unique[order]
        wide = len(order) > 65535
        flat = rank[tris.reshape(-1)].astype(np.uint32 if wide else np.uint16)
        self.head["meshes"].append({
            "name": part.name, "node": node, "material": material or part.material,
            "vertices": [self._add(verts.tobytes()), len(order)], "indices": [self._add(flat.tobytes()), len(flat)], "wide": wide,
            "low": [float(x) for x in low], "span": [float(x) for x in span],
            "uvLow": [float(x) for x in ulow], "uvSpan": [float(x) for x in uspan]})

    def raw(self, name, array, format):
        """Uncompressed, no mip levels. For smooth data that must not show blocks."""
        h, w = array.shape[:2]
        data = np.ascontiguousarray(array)
        self.head["textures"].append({"name": name, "format": format, "width": w, "height": h,
                                      "levels": [[self._add(data.tobytes()), data.nbytes // h, data.nbytes]]})

    def compressed(self, name, path, block="6x6", srgb=False, normal=False):
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, "t.ktx")
            args = CONVERTER + ["--compression_format=ASTC" + block, "--output=" + out, "--wrap_mode=Clamp", "--channel_weighting=" + ("Perceptual" if srgb else "Linear")]
            if srgb:
                args += ["--srgb_format", "--gamma_in=sRGB", "--gamma_out=sRGB"]
            done = subprocess.run(args + [path], capture_output=True, text=True)
            if not os.path.exists(out):
                raise RuntimeError(done.stdout + done.stderr)
            data = open(out, "rb").read()
        assert data[:12] == b"\xabKTX 11\xbb\r\n\x1a\n", "expected KTX 1"
        fields = struct.unpack("<13I", data[12:64])
        w, h, levels, meta = fields[6], fields[7], fields[11], fields[12]
        bw, bh = (int(x) for x in block.split("x"))
        at, table = 64 + meta, []
        for k in range(max(1, levels)):
            size = struct.unpack("<I", data[at:at + 4])[0]
            row = (max(1, w >> k) + bw - 1) // bw * 16
            table.append([self._add(data[at + 4:at + 4 + size]), row, size])
            at += 4 + (size + 3) // 4 * 4
        self.head["textures"].append({"name": name, "format": f"astc{block}" + ("s" if srgb else ""), "width": w, "height": h, "levels": table})

    def table(self, name, array):
        """Small float data the app reads on the CPU, such as the height a needle rides at."""
        data = np.ascontiguousarray(array, np.float32)
        self.head["tables"].append({"name": name, "shape": list(data.shape), "at": self._add(data.tobytes())})

    def write(self, path):
        header = json.dumps(self.head, separators=(",", ":")).encode()
        start = 8 + len(header)
        start += -start % 256
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(b"MAI1" + struct.pack("<I", len(header)) + header)
            f.write(b"\0" * (start - 8 - len(header)))
            for blob in self.blobs:
                f.write(blob)
        print(f"{os.path.basename(path)}  {os.path.getsize(path) / 1e6:.2f} MB  {sum(m['vertices'][1] for m in self.head['meshes'])} vertices", flush=True)

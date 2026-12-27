#!/usr/bin/env python3
# For uploaded weapons: swaps the detailed geometry in the data module for boxes with the same
# group bounds. The uploaded meshes are what gets drawn; boxes only place them, blur and aim flashes.
import base64, re, sys
import numpy as np
import zstandard
from PIL import Image

FACES = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]


def un(t):
    return zstandard.ZstdDecompressor().decompress(base64.b64decode(t), max_output_size=1 << 24)


def blob(d):
    return base64.b64encode(zstandard.ZstdCompressor(level=19).compress(d)).decode()


for path in sys.argv[1:]:
    s = open(path).read()
    if "proxy=true" in s:
        continue
    at = s.index("rigid={")
    head, rigid = s[:at], s[at:s.index("\nanims=")]
    get = lambda text, k: un(re.search(r"\b" + k + r'="([^"]+)"', text)[1])
    num = lambda text, k: int(re.search(r"\b" + k + r"=(\d+)", text)[1])
    nv, total, rigid_total = num(head, "vertices"), num(head, "triangles"), num(rigid, "triangles")
    T = np.frombuffer(get(head, "indices"), "<u2").reshape(total, 3).astype(int)
    U = np.frombuffer(get(head, "uvs"), "<u2").reshape(total, 3, 2)
    points = np.frombuffer(get(rigid, "points"), "<f4").reshape(-1, 3)
    start = total - rigid_total
    verts, owner, tris, uvs, groups = [], [], [], [], []
    for m in re.finditer(r"\{part=(\d+),first=(\d+),count=(\d+),(mesh=)?", rigid):
        part, first, count = int(m[1]), int(m[2]), int(m[3])
        assert m[4], (path, "group without an uploaded mesh")
        g = T[start + first:start + first + count] - nv
        keys = {v: tuple(points[v].round(3)) for v in np.unique(g)}
        parent = {k: k for k in keys.values()}

        def find(k):
            while parent[k] != k:
                parent[k] = parent[parent[k]]
                k = parent[k]
            return k

        for t in g:
            for v in t[1:]:
                parent[find(keys[v])] = find(keys[t[0]])
        comps = {}
        for v, k in keys.items():
            comps.setdefault(find(k), []).append(v)
        boxes = [(points[c].min(0), points[c].max(0)) for c in comps.values()]
        boxes.sort(key=lambda b: -np.linalg.norm(b[1] - b[0]))
        low, high = points[g].reshape(-1, 3).min(0), points[g].reshape(-1, 3).max(0)
        keep = [b for b in boxes if np.linalg.norm(b[1] - b[0]) > 3] or boxes[:1]
        for axis in range(3):
            for side, bound in ((0, low), (1, high)):
                if not any(abs(b[side][axis] - bound[axis]) < 1e-3 for b in keep):
                    keep.append(next(b for b in boxes if abs(b[side][axis] - bound[axis]) < 1e-3))
        uv = U[start + first].mean(0).astype(int)
        new_first = len(tris)
        for a, b in keep:
            base = len(verts)
            verts += [[(a, b)[i >> k & 1][k] for k in range(3)] for i in range(8)]
            owner += [part] * 8
            for q in FACES:
                for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])):
                    tris.append([base + i for i in tri])
                    uvs.append([uv] * 3)
        got = np.array(verts)[np.array(tris[new_first:])].reshape(-1, 3)
        assert np.allclose(got.min(0), low, atol=1e-3) and np.allclose(got.max(0), high, atol=1e-3)
        groups.append((first, count, new_first, len(tris) - new_first))
    assert sum(g[1] for g in groups) == rigid_total
    for first, count, new_first, new_count in groups:
        rigid = rigid.replace(f"first={first},count={count},", f"first=#{new_first},count={new_count},", 1)
    rigid = rigid.replace("first=#", "first=")
    rigid = re.sub(r"count=\d+,parts=(\d+),triangles=\d+,", rf"proxy=true,count={len(verts)},parts=\1,triangles={len(tris)},", rigid)
    rigid = re.sub(r'points="[^"]+"', f'points="{blob(np.array(verts, "<f4").tobytes())}"', rigid)
    rigid = re.sub(r'owner="[^"]+"', f'owner="{blob(bytes(owner))}"', rigid)
    indices = np.concatenate([T[:start], np.array(tris) + nv]).astype("<u2")
    new_uvs = np.concatenate([U[:start], np.array(uvs)]).astype("<u2")
    head = head.replace(f"triangles={total},", f"triangles={len(indices)},")
    head = re.sub(r'indices="[^"]+"', f'indices="{blob(indices.tobytes())}"', head)
    head = re.sub(r'uvs="[^"]+"', f'uvs="{blob(new_uvs.tobytes())}"', head)

    def shrink(m):
        data = un(m[3])
        image = Image.frombytes("P", (int(m[1]), int(m[2])), data[768:]).resize((64, 64), Image.NEAREST)
        return '{w=64,h=64,data="%s"}' % blob(data[:768] + image.tobytes())

    head = re.sub(r'\{w=(\d+),h=(\d+),data="([^"]+)"\}', shrink, head)
    out = head + rigid + s[at + len(s[at:s.index("\nanims=")]):]
    open(path, "w").write(out)
    print(path.split("/")[-1], len(s), "->", len(out), "triangles", rigid_total, "->", len(tris))

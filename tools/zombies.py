import io, json, math, random, struct, sys
import numpy as np
from PIL import Image

TILE, ATLAS = 128, 1024
rng = random.Random(7)
perm = list(range(256))
rng.shuffle(perm)
perm += perm


def noise(x, y, z):
    cell = [math.floor(v) for v in (x, y, z)]
    x, y, z = x - cell[0], y - cell[1], z - cell[2]
    X, Y, Z = [c & 255 for c in cell]
    fade = lambda t: t * t * t * (t * (t * 6 - 15) + 10)
    u, v, w = fade(x), fade(y), fade(z)

    def grad(h, a, b, c):
        h &= 15
        p = a if h < 8 else b
        q = b if h < 4 else (a if h in (12, 14) else c)
        return (p if h & 1 == 0 else -p) + (q if h & 2 == 0 else -q)

    def lerp(a, b, t):
        return a + (b - a) * t

    A, B = perm[X] + Y, perm[X + 1] + Y
    AA, AB, BA, BB = perm[A] + Z, perm[A + 1] + Z, perm[B] + Z, perm[B + 1] + Z
    return lerp(
        lerp(lerp(grad(perm[AA], x, y, z), grad(perm[BA], x - 1, y, z), u),
             lerp(grad(perm[AB], x, y - 1, z), grad(perm[BB], x - 1, y - 1, z), u), v),
        lerp(lerp(grad(perm[AA + 1], x, y, z - 1), grad(perm[BA + 1], x - 1, y, z - 1), u),
             lerp(grad(perm[AB + 1], x, y - 1, z - 1), grad(perm[BB + 1], x - 1, y - 1, z - 1), u), v), w)


def rgb(r, g, b):
    return np.array([r, g, b], float)


def mix(a, b, t):
    return a + (b - a) * min(max(t, 0), 1)


LOOKS = [
    dict(tunic=rgb(82, 84, 66), trousers=rgb(62, 60, 52), skin=rgb(128, 138, 112), helmet=rgb(66, 70, 56), hair=rgb(46, 40, 32)),
    dict(tunic=rgb(92, 76, 58), trousers=rgb(58, 54, 50), skin=rgb(142, 130, 118), helmet=None, hair=rgb(30, 26, 22)),
    dict(tunic=rgb(70, 78, 84), trousers=rgb(50, 52, 56), skin=rgb(116, 126, 120), helmet=rgb(72, 68, 56), hair=rgb(72, 62, 48)),
]
BOOT, LEATHER, BLOOD, DARK = rgb(34, 29, 25), rgb(48, 36, 26), rgb(78, 14, 10), rgb(20, 8, 6)


def mottle(color, p, seed, gore):
    x, y, z = p
    a = noise(x * 3.1 + seed, y * 3.1, z * 3.1)
    b = noise(x * 1.7, y * 1.7 + seed * 2, z * 1.7)
    out = mix(color, rgb(0, 0, 0), min(max(a * 0.55, 0), 0.4))
    out = mix(out, rgb(255, 255, 255), min(max(-a * 0.2, 0), 0.12))
    if b > gore:
        out = mix(out, BLOOD, min((b - gore) * 4, 0.9))
    grain = noise(x * 23, y * 23 + seed, z * 23)
    return np.clip(out * (1 + grain * 0.16), 0, 255)


def look_meshes(index):
    look = LOOKS[index - 1]

    def cloth(color, seed, extra=None):
        def shade(p):
            x, y, z = p
            fold = 1 + noise(x * 4 + seed, y * 6, z * 4) * 0.12
            tone = mottle(color, p, seed + index, 0.28)
            tone = tone * (1 + noise(x * 9, y * 16 + seed, z * 9) * 0.12)
            if extra:
                tone = extra(p, tone)
            return (x * fold, y, z * fold), tone
        return shade

    def flesh(seed):
        def shade(p):
            x, y, z = p
            lump = 1 + noise(x * 7 + seed, y * 7, z * 7) * 0.1
            return (x * lump, y, z * lump), mottle(look["skin"], p, seed + index, 0.22)
        return shade

    def waist(p, tone):
        x, y, z = p
        if y < 0.1:
            return mottle(look["trousers"], p, 9, 0.3)
        if y < 0.31:
            return rgb(120, 112, 92) if abs(x) < 0.13 and z < 0 else LEATHER
        return tone

    def front(p, tone):
        x, y, z = p
        if z < 0:
            if noise(x * 3 + index * 5, y * 3, 0.3) > 0.3 and y < 0.8:
                return mottle(look["skin"], p, 2, -0.05)
            if abs(x) < 0.04:
                return mix(tone, DARK, 0.6)
            if y > 0.98 and abs(x) < 0.22:
                return mottle(look["skin"], p, 4, 0.1)
            for by in (0.25, 0.45, 0.65, 0.85):
                if math.hypot(x - 0.09, y - by) < 0.032:
                    return rgb(104, 98, 80)
        return tone

    def skull(p):
        x, y, z = p
        move = 0.0
        tone = mottle(look["skin"], p, 11 + index, 0.3)
        if z < 0:
            for side in (-0.17, 0.17):
                d = math.hypot(x - side, y - 0.63)
                if d < 0.15:
                    move += 0.1 * (1 - d / 0.15)
                    tone = mix(tone, DARK, min(1.3 - d / 0.13, 0.92))
            if abs(x) < 0.09 and 0.44 < y < 0.66:
                move -= 0.08 * (1 - abs(x) / 0.09)
            if abs(x) < 0.2 and abs(y - 0.3) < 0.08:
                move += 0.09
                tone = rgb(176, 160, 116) if abs(y - 0.33) < 0.025 and noise(x * 40, 0.5, index) > -0.1 else DARK
            elif 0.12 < y < 0.3 and abs(x) < 0.16:
                tone = mix(tone, BLOOD, 0.55)
            if 0.7 < y < 0.78:
                move -= 0.035
        if y > 0.86 or (z > 0.12 and y > 0.5):
            if noise(x * 6, y * 6 + index, z * 6) > -0.15:
                tone = mottle(look["hair"], p, 1, 0.45)
        return (x, y, z + move), tone

    meshes = {}
    meshes["abdomen"] = [(18, [(-0.32, 0.05, 0.05), (-0.26, 0.5, 0.34), (-0.05, 0.62, 0.42), (0.12, 0.6, 0.4), (0.16, 0.57, 0.39),
                               (0.28, 0.57, 0.39), (0.32, 0.54, 0.37), (0.55, 0.56, 0.37), (0.75, 0.6, 0.38), (0.85, 0.05, 0.05)],
                          cloth(look["tunic"], 3, waist))]
    meshes["chest"] = [(22, [(-0.15, 0.05, 0.05), (-0.08, 0.56, 0.37), (0.2, 0.66, 0.42), (0.5, 0.78, 0.45), (0.75, 0.86, 0.44),
                             (0.95, 0.8, 0.38), (1.08, 0.52, 0.3), (1.16, 0.25, 0.24), (1.2, 0.2, 0.2)],
                        cloth(look["tunic"], 5, front))]
    meshes["skull"] = [(30, [(-0.08, 0.19, 0.19), (0.08, 0.2, 0.21), (0.14, 0.24, 0.29), (0.2, 0.3, 0.36), (0.25, 0.33, 0.39),
                             (0.3, 0.35, 0.41), (0.35, 0.37, 0.42), (0.42, 0.39, 0.43), (0.5, 0.41, 0.44), (0.57, 0.42, 0.45),
                             (0.63, 0.42, 0.45), (0.69, 0.42, 0.45), (0.75, 0.42, 0.46), (0.84, 0.4, 0.45), (0.93, 0.35, 0.4),
                             (1.0, 0.26, 0.3), (1.05, 0.14, 0.16), (1.07, 0.01, 0.01)], skull)]
    if look["helmet"] is not None:
        meshes["helmet"] = [(24, [(0.76, 0.43, 0.47), (0.75, 0.53, 0.58), (0.79, 0.5, 0.55), (0.92, 0.47, 0.52),
                                  (1.05, 0.39, 0.44), (1.15, 0.24, 0.28), (1.19, 0.01, 0.01)],
                             lambda p: (p, mottle(look["helmet"], p, 17, 0.38)))]
    seed = 29
    meshes["upperArm"] = [(14, [(-0.2, 0.02, 0.02), (-0.12, 0.23, 0.23), (0.05, 0.29, 0.29), (0.35, 0.25, 0.25),
                                (0.7, 0.21, 0.21), (1.05, 0.2, 0.2), (1.16, 0.02, 0.02)], cloth(look["tunic"], seed))]

    def sleeve(p):
        if p[1] < 0.44 + noise(p[0] * 9, 0.5, p[2] * 9) * 0.12:
            return p, mottle(look["tunic"], p, seed, 0.25)
        return flesh(seed)(p)

    meshes["foreArm"] = [(14, [(-0.13, 0.02, 0.02), (-0.04, 0.19, 0.19), (0.2, 0.22, 0.22), (0.42, 0.2, 0.2), (0.46, 0.16, 0.16),
                               (0.75, 0.13, 0.11), (1.0, 0.11, 0.09), (1.05, 0.02, 0.02)], sleeve)]
    hand = [(12, [(-0.05, 0.02, 0.02), (0.0, 0.11, 0.08), (0.12, 0.17, 0.08), (0.23, 0.17, 0.07), (0.28, 0.02, 0.02)], flesh(seed + 1))]
    for f, x in enumerate((-0.12, -0.04, 0.04, 0.12), 1):
        long = 0.27 if f in (2, 3) else 0.22

        def finger(p, f=f, x=x, long=long):
            bend = max(p[1] - 0.3, 0)
            tone = DARK if p[1] > 0.2 + long else mottle(look["skin"], p, f, 0.15)
            return (p[0] + x, p[1], p[2] + bend * bend * 1.6), tone

        hand.append((7, [(0.2, 0.01, 0.01), (0.23, 0.038, 0.038), (0.23 + long * 0.55, 0.033, 0.033),
                         (0.23 + long, 0.02, 0.02), (0.26 + long, 0.002, 0.002)], finger))
    meshes["hand"] = hand
    meshes["thigh"] = [(16, [(-0.2, 0.02, 0.02), (-0.1, 0.3, 0.31), (0.2, 0.34, 0.35), (0.7, 0.28, 0.29),
                             (1.15, 0.23, 0.24), (1.35, 0.21, 0.22), (1.44, 0.02, 0.02)], cloth(look["trousers"], seed + 2))]

    def leg(p):
        if p[1] > 0.65:
            return p, mottle(BOOT, p, seed, 0.35)
        return cloth(look["trousers"], seed + 3)(p)

    meshes["shin"] = [(16, [(-0.14, 0.02, 0.02), (-0.05, 0.22, 0.23), (0.3, 0.23, 0.25), (0.62, 0.2, 0.21), (0.68, 0.24, 0.26),
                            (0.74, 0.22, 0.23), (1.05, 0.19, 0.2), (1.32, 0.18, 0.2), (1.4, 0.02, 0.02)], leg)]
    meshes["boot"] = [(16, [(-0.2, 0.02, 0.02), (-0.14, 0.19, 0.17), (0.1, 0.22, 0.18), (0.35, 0.23, 0.14),
                            (0.52, 0.2, 0.11), (0.6, 0.02, 0.02)], lambda p: (p, mottle(BOOT, p, seed, 0.3)))]
    return meshes


def base(ring, angle):
    y, rx, rz = ring
    return (math.cos(angle) * rx, y, math.sin(angle) * rz)


def build():
    atlas = np.zeros((ATLAS, ATLAS, 3), np.uint8)
    out, tile = [], 0
    for index in (1, 2, 3):
        for name, lofts in look_meshes(index).items():
            positions, uvs, faces = [], [], []
            for sides, rings, shade in lofts:
                steps = [0.0]
                for a, b in zip(rings, rings[1:]):
                    steps.append(steps[-1] + math.hypot(b[0] - a[0], b[1] - a[1]) + 0.001)
                steps = [s / steps[-1] for s in steps]
                tx, ty = (tile % (ATLAS // TILE)) * TILE, (tile // (ATLAS // TILE)) * TILE
                for py in range(TILE):
                    v = min(max((py - 2) / (TILE - 4), 0), 1)
                    i = max(k for k in range(len(rings) - 1) if steps[k] <= v)
                    f = (v - steps[i]) / (steps[i + 1] - steps[i])
                    ring = [rings[i][c] + (rings[i + 1][c] - rings[i][c]) * f for c in range(3)]
                    for px in range(TILE):
                        u = (px - 2) / (TILE - 4)
                        atlas[ty + py, tx + px] = np.clip(shade(base(ring, u * math.tau))[1], 0, 255)
                first = len(positions)
                for i, ring in enumerate(rings):
                    for j in range(sides + 1):
                        positions.append(shade(base(ring, (j % sides) / sides * math.tau))[0])
                        uvs.append(((tx + 2 + j / sides * (TILE - 4) + 0.5) / ATLAS, (ty + 2 + steps[i] * (TILE - 4) + 0.5) / ATLAS))
                row = sides + 1
                for i in range(len(rings) - 1):
                    for j in range(sides):
                        a, b = first + i * row + j, first + (i + 1) * row + j
                        faces += [(a, b, b + 1), (a, b + 1, a + 1)]
                tile += 1
            out.append((f"z{index}_{name}", np.array(positions, np.float32), np.array(uvs, np.float32), np.array(faces, np.uint16)))
    return out, atlas


def normals(positions, faces):
    total = {}
    keys = [tuple(np.round(p, 4)) for p in positions]
    for a, b, c in faces:
        n = np.cross(positions[b] - positions[a], positions[c] - positions[a])
        for i in (a, b, c):
            total[keys[i]] = total.get(keys[i], 0) + n
    result = []
    for k in keys:
        n = total.get(k, np.array([0.0, 1.0, 0.0]))
        length = np.linalg.norm(n)
        result.append(n / length if length > 1e-9 else np.array([0.0, 1.0, 0.0]))
    return np.array(result, np.float32)


def export(path, expected_path):
    meshes, atlas = build()
    png = io.BytesIO()
    Image.fromarray(atlas).save(png, "PNG", optimize=True)
    blob, views, accessors, nodes, gmeshes, expected = bytearray(), [], [], [], [], {}

    def view(data):
        while len(blob) % 4:
            blob.append(0)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
        blob.extend(data)
        return len(views) - 1

    def accessor(array, kind, component):
        entry = {"bufferView": view(array.tobytes()), "componentType": component, "count": len(array), "type": kind}
        if kind == "VEC3":
            entry["min"], entry["max"] = array.min(0).tolist(), array.max(0).tolist()
        accessors.append(entry)
        return len(accessors) - 1

    for i, (name, positions, uvs, faces) in enumerate(meshes):
        shift = [(i % 4) * 3.0, (i // 4 % 4) * 3.0, (i // 16) * 3.0]
        low, high = positions.min(0), positions.max(0)
        expected[name] = {"center": ((low + high) / 2).tolist(), "size": (high - low).tolist(),
                          "placed": (np.array(shift) + (low + high) / 2).tolist()}
        attributes = {"POSITION": accessor(positions, "VEC3", 5126), "NORMAL": accessor(normals(positions, faces), "VEC3", 5126),
                      "TEXCOORD_0": accessor(uvs, "VEC2", 5126)}
        gmeshes.append({"name": name, "primitives": [{"attributes": attributes, "indices": accessor(faces.reshape(-1), "SCALAR", 5123), "material": 0}]})
        nodes.append({"name": name, "mesh": i, "translation": shift})
    image = view(png.getvalue())
    while len(blob) % 4:
        blob.append(0)
    doc = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}], "nodes": nodes,
           "meshes": gmeshes, "materials": [{"name": "zombie", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0, "roughnessFactor": 1}}],
           "textures": [{"source": 0}], "images": [{"bufferView": image, "mimeType": "image/png"}],
           "buffers": [{"byteLength": len(blob)}], "bufferViews": views, "accessors": accessors}
    text = json.dumps(doc).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as out:
        out.write(struct.pack("<III", 0x46546C67, 2, 28 + len(text) + len(blob)))
        out.write(struct.pack("<II", len(text), 0x4E4F534A) + text)
        out.write(struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))
    json.dump(expected, open(expected_path, "w"))
    print(len(meshes), "meshes", sum(len(m[3]) for m in meshes), "triangles")


def apply(expected_path, result_path, output):
    expected = json.load(open(expected_path))
    result = {m["name"]: m for m in json.load(open(result_path))}
    names = list(expected)
    want = np.array([expected[n]["placed"] for n in names])
    got = np.array([result[n]["cframe"][:3] for n in names])
    a, b = want - want.mean(0), got - got.mean(0)
    u, _, vt = np.linalg.svd(a.T @ b)
    turn = (u @ np.diag([1, 1, np.sign(np.linalg.det(u @ vt))]) @ vt).T
    scale = np.linalg.norm(b) / np.linalg.norm(a)
    error = np.abs(b / scale - a @ turn.T).max()
    print("import scale", scale, "position error", error, "rotation", turn.round(2).tolist())
    assert error < 0.1
    lines = ["return {"]
    for n in names:
        m, e = result[n], expected[n]
        rot = turn.T @ np.array(m["cframe"][3:]).reshape(3, 3)
        size = np.abs(rot).T @ np.array(e["size"])
        assert np.abs(np.array(m["size"]) / scale - size).max() < 0.1, (n, m["size"], size)
        assert m["texture"], n
        numbers = lambda v: ", ".join("%.5f" % x for x in v)
        lines.append('\t%s = { mesh = "%s", texture = "%s", size = { %s }, center = { %s }, rot = { %s } },' % (
            n, m["id"], m["texture"], numbers(size), numbers(e["center"]), numbers(rot.ravel())))
    lines.append("}")
    open(output, "w").write("\n".join(lines) + "\n")


if sys.argv[1] == "export":
    export("tools/upload/zombies.glb", "tools/upload/expected_zombies.json")
else:
    apply("tools/upload/expected_zombies.json", "tools/upload/result_zombies.json", "scripts/ReplicatedStorage/ZombieMeshes.lua")

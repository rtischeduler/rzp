#!/usr/bin/env python3
import base64, re, subprocess, sys
import numpy as np
import zstandard
from PIL import Image

PATH = "scripts/ReplicatedStorage/Weapons/Data/v_db.lua"
SOURCE_REV = "859d9e7"
CY = -6.0

source = subprocess.check_output(["git", "show", f"{SOURCE_REV}:{PATH}"]).decode()


def un(text):
    return zstandard.ZstdDecompressor().decompress(base64.b64decode(text), max_output_size=1 << 24)


def blob(data):
    return base64.b64encode(zstandard.ZstdCompressor(level=19).compress(data)).decode()


def field(name):
    return re.search(name + r'="([^"]+)"', source)[1]


nv, nf, nt = [int(re.search(k + r"=(\d+)", source)[1]) for k in ("vertices", "frames", "triangles")]
scale, origin = [
    np.array(list(map(float, re.search(k + r"=\{([^}]*)\}", source)[1].split(","))))
    for k in ("scale", "origin")
]
raw = np.frombuffer(un(field("positions")), np.uint8).reshape(nf, nv, 3)
P = (np.cumsum(raw.astype(int), 0) % 256) * scale + origin
T = np.frombuffer(un(field("indices")), "<u2").reshape(nt, 3).astype(int)
U = np.frombuffer(un(field("uvs")), "<u2").reshape(nt, 3, 2)

parent = list(range(nv))


def find(x):
    while parent[x] != x:
        parent[x] = parent[parent[x]]
        x = parent[x]
    return x


for t in T:
    parent[find(t[0])] = find(t[1])
    parent[find(t[1])] = find(t[2])
seen = {}
for v in range(nv):
    key = tuple(P[:, v].round(3).ravel())
    if key in seen:
        parent[find(v)] = find(seen[key])
    seen[key] = v
comp = np.array([find(v) for v in range(nv)])
ids = sorted(set(comp), key=lambda c: -(comp == c).sum())
members = [np.where(comp == c)[0] for c in ids]
hand_ids = {ids[0], ids[2], ids[11]}


def fit(a, b):
    ca, cb = a.mean(0), b.mean(0)
    u, _, vt = np.linalg.svd((a - ca).T @ (b - cb))
    rot = u @ np.diag([1, 1, np.sign(np.linalg.det(u @ vt))]) @ vt
    return rot, cb - ca @ rot


def poses(verts):
    out = []
    for f in range(nf):
        rot, move = fit(P[0, verts], P[f, verts])
        out.append(np.vstack([rot, move]))
    return np.array(out)


barrel_verts = np.concatenate([members[4], members[5], members[12]])
front = members[1][P[0, members[1], 0] > 80]
stock_verts = members[1][P[0, members[1], 0] < 13.2]
BODY, BARREL, FORE, SHELL_L, SHELL_R = range(5)
motion = [
    poses(stock_verts),
    poses(np.concatenate([barrel_verts, front])),
    poses(members[9]),
    poses(members[7]),
    poses(members[6]),
]
HINGE = np.array([19.5, CY, -7.2])
BREECH = np.array([13.3, CY, -4.85])
OPEN = 42.0
HANDS = "scripts/ReplicatedStorage/Weapons/Arms/Hands/v_db.lua"


def apply(pose, point):
    return point @ pose[:3] + pose[3]


def hinged(body, degrees):
    a = np.radians(degrees)
    turn = np.array([[np.cos(a), 0, -np.sin(a)], [0, 1, 0], [np.sin(a), 0, np.cos(a)]])
    move = HINGE - HINGE @ turn
    return np.vstack([turn @ body[:3], move @ body[:3] + body[3]])


old_barrel = motion[BARREL]
barrel = []
for f in range(nf):
    heading = np.array([1.0, 0, 0]) @ old_barrel[f][:3] @ motion[BODY][f][:3].T
    angle = np.degrees(np.arctan2(-heading[2], heading[0]))
    angle = 0 if angle < 10 else min(angle, OPEN) if angle < 25 else OPEN
    if f in (7, 26):
        angle = min(angle, 26)
    barrel.append(hinged(motion[BODY][f], angle))
barrel = np.array(barrel)
motion[BARREL] = barrel
motion[FORE] = barrel
shift = np.array([apply(barrel[f], BREECH) - apply(old_barrel[f], BREECH) for f in range(nf)])

hands = subprocess.check_output(["git", "show", f"{SOURCE_REV}:{HANDS}"]).decode()
head, tail = hands.split("\tleft = {", 1)
before, frames = tail.split("frames = {", 1)
rows = re.findall(r"\{([^{}]+)\},", frames)
hand_weight, wrists = np.zeros(nf), np.zeros((nf, 3))
for f, row in enumerate(rows[:nf]):
    values = row.split(",")
    x, y, z = map(float, values[:3])
    wrists[f] = (-z, -x, y)
    open_now = np.linalg.norm(shift[f]) > 0.5 and 16 <= f <= 26
    if open_now:
        hand_weight[f] = np.clip(1 - (np.linalg.norm(wrists[f] - apply(old_barrel[f], BREECH)) - 12) / 10, 0, 1)
    d = shift[f] * hand_weight[f]
    d = np.array([-d[1], d[2], -d[0]])
    if hand_weight[f] > 0:
        for i in range(3):
            values[i] = "%.3f" % (float(values[i]) + d[i])
            values[-3 + i] = "%.3f" % (float(values[-3 + i]) + d[i] * 0.5)
        frames = frames.replace("{" + row + "},", "{" + ",".join(values) + "},", 1)
open(HANDS, "w").write(head + "\tleft = {" + before + "frames = {" + frames)

for part, comp_index in ((SHELL_L, 7), (SHELL_R, 6)):
    center = P[0, members[comp_index]].mean(0)
    for f in range(nf):
        now = P[f, members[comp_index]].mean(0)
        if np.linalg.norm(apply(old_barrel[f], center) - now) < 0.8:
            motion[part][f] = barrel[f]
            continue
        weight = np.clip(1 - (np.linalg.norm(now - apply(old_barrel[f], BREECH)) - 4) / 12, 0, 1)
        if np.linalg.norm(now - wrists[f]) < 12:
            weight = max(weight, hand_weight[f])
        motion[part][f][3] += shift[f] * weight

verts, parts, tris, uvs = [], [], [], []
SIZE = 256
REGION = {
    "wood": (0, 128, 256, 40),
    "checker": (0, 168, 96, 40),
    "steel": (0, 208, 256, 32),
    "case": (96, 168, 96, 40),
    "brass": (192, 168, 32, 40),
    "hull": (224, 168, 32, 40),
    "dark": (0, 240, 32, 16),
    "primer": (32, 240, 16, 16),
    "edge": (48, 240, 208, 16),
}


def uv(region, u, v):
    x, y, w, h = REGION[region]
    return ((x + 0.5 + np.clip(u, 0, 1) * (w - 1)) / SIZE, (y + 0.5 + np.clip(v, 0, 1) * (h - 1)) / SIZE)


def add(part, points):
    start = len(verts)
    verts.extend(points)
    parts.extend([part] * len(points))
    return list(range(start, start + len(points)))


def tri(a, b, c, ua, ub, uc):
    tris.append((a, b, c))
    uvs.append((ua, ub, uc))


def grid(part, rings, region, us, closed=True, flip=False, vs=None):
    n = len(rings[0])
    index = [add(part, list(ring)) for ring in rings]
    count = n if closed else n - 1
    if vs is None:
        vs = np.linspace(0, 1, count + 1)
    for i in range(len(rings) - 1):
        for j in range(count):
            k = (j + 1) % n
            quad = [(i, j), (i, k), (i + 1, k), (i + 1, j)]
            coords = [uv(region, us[i], vs[j]), uv(region, us[i], vs[j + 1]),
                      uv(region, us[i + 1], vs[j + 1]), uv(region, us[i + 1], vs[j])]
            if flip:
                quad.reverse()
                coords.reverse()
            ids_ = [index[a][b] for a, b in quad]
            tri(ids_[0], ids_[1], ids_[2], coords[0], coords[1], coords[2])
            tri(ids_[0], ids_[2], ids_[3], coords[0], coords[2], coords[3])


def cap(part, ring, region, forward):
    ring = np.array(ring)
    center = ring.mean(0)
    index = add(part, list(ring) + [center])
    low, span = ring.min(0), np.maximum(np.ptp(ring, axis=0), 1e-6)
    coords = [uv(region, (p[1] - low[1]) / span[1], (p[2] - low[2]) / span[2]) for p in list(ring) + [center]]
    n = len(ring)
    for j in range(n):
        a, b = j, (j + 1) % n
        if not forward:
            a, b = b, a
        tri(index[n], index[a], index[b], coords[n], coords[a], coords[b])


def ring(x, y, z, ry, rz, n, power=2.0):
    out = []
    for j in range(n):
        a = 2 * np.pi * j / n
        c, s = np.cos(a), np.sin(a)
        out.append(np.array([x, y + ry * np.sign(c) * abs(c) ** (2 / power), z + rz * np.sign(s) * abs(s) ** (2 / power)]))
    return out


def along(xs):
    xs = np.array(xs, float)
    return (xs - xs.min()) / max(np.ptp(xs), 1e-6)


def loft(part, stations, region, n=18, ends=("case", "case")):
    rings = [ring(x, y, (top + bottom) / 2, half, (top - bottom) / 2, n, power) for x, y, half, top, bottom, power in stations]
    grid(part, rings, region, along([s[0] for s in stations]))
    if ends[0]:
        cap(part, rings[0], ends[0], False)
    if ends[1]:
        cap(part, rings[-1], ends[1], True)


def sweep(part, path, radius, region, n=8, width=None):
    path = [np.array(p, float) for p in path]
    rings = []
    for i, p in enumerate(path):
        d = path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]
        d /= np.linalg.norm(d)
        side = np.cross([0, 0, 1], d) if abs(d[2]) < 0.9 else np.array([0.0, 1, 0])
        side = np.array([0.0, 1, 0]) if abs(d[1]) < 1e-6 else side / np.linalg.norm(side)
        up = np.cross(d, side)
        r = radius[i] if isinstance(radius, list) else radius
        w = width if width is not None else r
        rings.append([p + side * np.cos(a) * w + up * np.sin(a) * r for a in np.linspace(0, 2 * np.pi, n, endpoint=False)])
    grid(part, rings, region, np.linspace(0, 1, len(path)))
    cap_any(part, rings[0], region, path[0] - path[1])
    cap_any(part, rings[-1], region, path[-1] - path[-2])


def cap_any(part, points, region, outward):
    center = np.mean(points, axis=0)
    index = add(part, list(points) + [center])
    n = len(points)
    c = uv(region, 0.5, 0.25)
    for j in range(n):
        a, b = j, (j + 1) % n
        if np.dot(np.cross(points[a] - center, points[b] - center), outward) < 0:
            a, b = b, a
        tri(index[n], index[a], index[b], c, c, c)


def disc(part, center, radius, depth, side, region, n=10, slot=True):
    center = np.array(center, float)
    axis = np.array([0.0, side, 0])

    def circle(r, d):
        return [center + axis * d + np.array([np.cos(a) * r, 0, np.sin(a) * r]) for a in np.linspace(0, 2 * np.pi, n, endpoint=False)]

    outer, top = circle(radius, 0), circle(radius * 0.75, depth)
    grid(part, [outer, top], region, [0.2, 0.8], flip=side < 0)
    cap_any(part, top, region, axis)
    if slot:
        h = center + axis * (depth + 0.04)
        d = np.array([radius * 0.55, 0, radius * 0.4])
        e = np.array([-0.07, 0, 0.1])
        quad = [h - d - e, h + d - e, h + d + e, h - d + e]
        q = add(part, quad)
        dark = uv("dark", 0.5, 0.5)
        for a, b, c in ((0, 1, 2), (0, 2, 3)):
            if np.dot(np.cross(quad[b] - quad[a], quad[c] - quad[a]), axis) < 0:
                b, c = c, b
            tri(q[a], q[b], q[c], dark, dark, dark)


stock = [
    (-2.4, 1.35, -8.3, -9.9, 3.0),
    (-1.0, 1.5, -7.55, -10.1, 2.6),
    (0.5, 1.6, -6.95, -10.25, 2.5),
    (2.0, 1.65, -6.4, -10.15, 2.3),
    (3.3, 1.7, -5.95, -9.7, 2.3),
    (4.8, 1.9, -5.3, -9.15, 2.4),
    (6.5, 1.95, -4.95, -8.9, 2.5),
    (8.4, 2.05, -4.6, -8.65, 2.8),
    (9.6, 2.15, -4.4, -8.5, 3.2),
]
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in stock[:4]], "wood", ends=("case", None))
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in stock[3:7]], "checker", ends=(None, None))
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in stock[6:]], "wood", ends=(None, None))
loft(BODY, [(-2.75, CY, 1.3, -8.35, -9.85, 3.0), (-2.4, CY, 1.42, -8.25, -9.95, 3.0)], "steel")

loft(BODY, [
    (9.5, CY, 2.22, -4.35, -8.52, 3.5),
    (10.2, CY, 2.4, -4.05, -8.55, 4.0),
    (11.8, CY, 2.48, -3.85, -8.45, 4.5),
    (12.7, CY, 2.55, -3.7, -8.35, 5.0),
    (13.25, CY, 2.5, -3.75, -8.3, 5.0),
], "case", n=24)
loft(BODY, [
    (13.25, CY, 2.42, -6.15, -8.3, 4.0),
    (17.5, CY, 2.4, -6.15, -8.15, 4.0),
    (19.6, CY, 2.3, -6.15, -8.0, 3.5),
    (20.6, CY, 1.7, -6.3, -7.6, 2.5),
], "case", n=20)

for side in (-1, 1):
    plate = [(6.4, -6.9, 0.25), (7.6, -5.95, 0.85), (9.4, -5.5, 1.2), (11.4, -5.35, 1.4), (12.4, -5.4, 1.35)]
    rings = []
    for x, z, h in plate:
        y = CY + side * (np.interp(x, [6.4, 9.6, 11.8, 12.4], [1.9, 2.18, 2.48, 2.5]) + 0.02)
        rings.append([np.array([x, y, z - h]), np.array([x, y + side * 0.2, z - h * 0.75]),
                      np.array([x, y + side * 0.2, z + h * 0.75]), np.array([x, y, z + h])])
    grid(BODY, rings, "steel", along([p[0] for p in plate]), closed=False, flip=side > 0)
    for x, z, r, lift in ((11.6, -5.3, 0.38, 0.2), (8.3, -6.1, 0.24, 0.2), (12.1, -7.4, 0.3, 0.02)):
        y = CY + side * (np.interp(x, [6.4, 9.6, 11.8, 12.4], [1.9, 2.18, 2.48, 2.52]) + lift)
        disc(BODY, (x, y, z), r, 0.14, side, "steel")
    disc(BODY, (19.0, CY + side * 2.36, -7.2), 0.55, 0.18, side, "steel", n=12)

    hy = CY + side * 1.55
    sweep(BODY, [(11.3, hy, -4.6), (10.9, hy, -3.7), (10.3, hy, -3.05), (9.55, hy, -2.85), (8.95, hy, -3.05)],
          [0.5, 0.42, 0.32, 0.22, 0.16], "steel", n=8, width=0.28)
    disc(BODY, (11.3, hy + side * 0.28, -4.6), 0.55, 0.2, side, "case", n=12)
    sweep(BODY, [(12.3, CY + side * 1.3, -4.0), (13.15, CY + side * 1.3, -3.75)], 0.3, "steel", n=8)

sweep(BODY, [(12.4, CY, -3.65), (11.4, CY, -3.55), (10.0, CY, -3.9), (8.2, CY, -4.4), (7.0, CY, -4.55), (6.0, CY, -4.45)],
      [0.2, 0.17, 0.15, 0.14, 0.2, 0.16], "steel", n=10, width=0.34)
sweep(BODY, [(12.3, CY, -3.75), (12.3, CY, -3.33)], 0.48, "case", n=12)

sweep(BODY, [(3.2, CY, -9.55), (4.3, CY, -9.95), (5.4, CY, -11.0), (6.5, CY, -11.85), (7.8, CY, -12.0),
             (9.2, CY, -11.75), (10.4, CY, -11.15), (11.15, CY, -10.3), (11.1, CY, -9.2), (10.5, CY, -8.6), (9.7, CY, -8.35)],
      0.17, "steel", n=8, width=0.42)
for x, side in ((8.9, -1), (7.3, 1)):
    y = CY + side * 0.22
    sweep(BODY, [(x, y, -8.4), (x + 0.05, y, -9.3), (x - 0.2, y, -10.1), (x - 0.65, y, -10.65)],
          [0.25, 0.22, 0.18, 0.12], "case", n=8, width=0.16)

N = 20
for side in (-1, 1):
    y = CY + side * 1.3
    profile = [(13.3, 1.42), (19.0, 1.42), (21.5, 1.28), (40.0, 1.18), (60.0, 1.12), (81.4, 1.1), (81.7, 1.18), (82.2, 1.14)]
    z = -4.85
    rings = [ring(x, y, z, r, r, N) for x, r in profile]
    grid(BARREL, rings, "steel", along([p[0] for p in profile]))
    lip = ring(82.2, y, z, 0.84, 0.84, N)
    grid(BARREL, [rings[-1], lip], "edge", [0, 1])
    grid(BARREL, [lip, ring(77.0, y, z, 0.78, 0.78, N)], "dark", [0, 1])
    cap(BARREL, ring(77.0, y, z, 0.78, 0.78, N), "dark", True)
    breech = ring(13.3, y, z, 0.98, 0.98, N)
    grid(BARREL, [breech, rings[0]], "edge", [0, 1])
    grid(BARREL, [ring(20.0, y, z, 0.92, 0.92, N), breech], "dark", [0, 1], flip=False)
    cap(BARREL, ring(20.0, y, z, 0.92, 0.92, N), "dark", False)

sweep(BARREL, [(13.35, CY, -3.82), (20.0, CY, -3.82), (40.0, CY, -3.9), (60.0, CY, -3.95), (81.9, CY, -3.95)],
      0.2, "steel", n=8, width=0.55)
sweep(BARREL, [(21.0, CY, -5.6), (50.0, CY, -5.6), (81.6, CY, -5.55)], 0.3, "steel", n=6, width=0.45)
loft(BARREL, [(13.3, CY, 0.5, -5.4, -6.1, 4), (19.0, CY, 0.5, -5.4, -6.1, 4)], "case", n=10)
bead_x, bead_r = (80.55, 80.75, 81.05, 81.35, 81.55), (0.08, 0.3, 0.4, 0.3, 0.08)
grid(BARREL, [ring(x, CY, -3.38, r, r, 10) for x, r in zip(bead_x, bead_r)], "brass", along(bead_x))

fore = [
    (20.75, 1.9, -5.55, -7.55, 3.0),
    (21.8, 2.3, -5.45, -7.95, 2.8),
    (26.0, 2.42, -5.45, -8.1, 2.5),
    (32.0, 2.25, -5.5, -7.8, 2.5),
    (37.0, 1.95, -5.55, -7.35, 2.5),
    (39.2, 1.55, -5.6, -6.95, 2.4),
    (40.2, 0.8, -5.65, -6.5, 2.2),
]
loft(FORE, [(x, CY, h, t, b, p) for x, h, t, b, p in fore[:2]], "wood", n=20, ends=("case", None))
loft(FORE, [(x, CY, h, t, b, p) for x, h, t, b, p in fore[1:4]], "checker", n=20, ends=(None, None))
loft(FORE, [(x, CY, h, t, b, p) for x, h, t, b, p in fore[3:]], "wood", n=20, ends=(None, "wood"))
loft(FORE, [(20.55, CY, 1.75, -5.7, -7.45, 3.0), (20.8, CY, 1.95, -5.52, -7.6, 3.0)], "steel", n=20)
sweep(FORE, [(22.6, CY, -8.04), (24.0, CY, -8.14), (27.4, CY, -8.17), (28.8, CY, -8.06)], [0.04, 0.1, 0.1, 0.04], "steel", n=8, width=0.55)

for part, comp_index, side in ((SHELL_L, 7, 1), (SHELL_R, 6, -1)):
    y, z = CY + side * 1.3, -4.85
    profile = [(13.33, 0.97), (13.62, 0.97), (13.62, 0.87), (15.0, 0.87), (15.0, 0.84), (18.6, 0.84), (19.0, 0.7)]
    rings = [ring(x, y, z, r, r, 14) for x, r in profile]
    grid(part, rings[:5], "brass", along([p[0] for p in profile[:5]]))
    grid(part, rings[4:], "hull", along([p[0] for p in profile[4:]]))
    cap(part, rings[0], "brass", False)
    cap(part, ring(13.31, y, z, 0.33, 0.33, 10), "primer", False)
    cap(part, rings[-1], "hull", True)


def paint(variant):
    rng = np.random.RandomState(7)
    old_w, old_h, old = re.findall(r'\{w=(\d+),h=(\d+),data="([^"]+)', source)[variant]
    data = un(old)
    table = np.frombuffer(data[:768], np.uint8).reshape(256, 3)
    pixels = np.frombuffer(data[768:], np.uint8).reshape(int(old_h), int(old_w))
    atlas = np.array(Image.fromarray(table[pixels]).resize((SIZE, SIZE), Image.LANCZOS)).astype(float)

    def noise(h, w, sy, sx):
        small = rng.rand(max(2, h // sy), max(2, w // sx)).astype(np.float32)
        return np.array(Image.fromarray(small).resize((w, h), Image.BICUBIC)) - 0.5

    def put(region, color):
        x, y, w, h = REGION[region]
        atlas[y:y + h, x:x + w] = np.clip(color, 0, 255)

    def shade(h, strength=1.0):
        a = np.linspace(0, 2 * np.pi, h)[:, None]
        light = 0.92 + 0.14 * np.sin(a)
        gloss = np.exp(-((a - 1.25) / 0.28) ** 2) + 0.45 * np.exp(-((a - 2.55) / 0.2) ** 2)
        return light[..., None], (gloss * strength)[..., None] * 60

    wood_base = np.array([96, 50, 28] if variant == 0 else [58, 28, 62], float)
    metal_base = np.array([44, 48, 56] if variant == 0 else [30, 66, 118], float)

    def wood(h, w):
        yy, xx = np.mgrid[0:h, 0:w]
        wave = noise(h, w, 10, 48) * 9 + noise(h, w, 4, 16) * 2
        grain = np.sin(yy * 0.85 + wave + xx * 0.015)
        tone = 1 + 0.2 * grain + 0.3 * noise(h, w, 12, 40) + 0.22 * noise(h, w, 1, 7)
        light, gloss = shade(h, 0.5)
        return wood_base * tone[..., None] * light + gloss * np.array([1, 0.75, 0.55])

    put("wood", wood(40, 256))
    checker = wood(40, 96) * 0.86
    yy, xx = np.mgrid[0:40, 0:96]
    cut = (((xx + yy * 2) % 6 < 1) | ((xx - yy * 2) % 6 < 1))
    checker[cut] *= 0.45
    checker[np.roll(cut, 1, 0) & ~cut] *= 1.3
    checker[:, :3] = wood_base * 0.4
    checker[:, -3:] = wood_base * 0.4
    put("checker", checker)

    light, gloss = shade(32)
    steel = metal_base * (1 + 0.22 * noise(32, 256, 1, 24) + 0.12 * noise(32, 256, 2, 2))[..., None] * light + gloss
    scratch = rng.rand(32, 256) > 0.994
    for shift in range(5):
        steel[np.roll(scratch, shift, 1)] += 9
    put("steel", steel)

    tint = np.array([[92, 94, 98], [112, 98, 78], [72, 82, 102]] if variant == 0 else [[40, 110, 170], [150, 70, 170], [60, 180, 170]], float)
    mottle = np.clip(noise(40, 96, 14, 24) * 1.4 + 0.5, 0, 1)
    warm = np.clip(noise(40, 96, 16, 32) * 1.3, 0, 1)
    case = tint[0] + (tint[1] - tint[0]) * warm[..., None]
    case += (tint[2] - case) * np.clip(mottle - 0.45, 0, 1)[..., None] * 1.4
    yy, xx = np.mgrid[0:40, 0:96]
    scroll = np.abs(np.sin(xx * 0.33 + 3 * np.sin(yy * 0.29)) * np.sin(yy * 0.41 + 2.5 * np.sin(xx * 0.21)))
    case *= np.where(scroll < 0.06, 0.75, 1.0)[..., None]
    case *= (1 + 0.07 * noise(40, 96, 2, 2))[..., None]
    put("case", case)

    light, gloss = shade(40)
    put("brass", np.array([168, 128, 52]) * (1 + 0.15 * noise(40, 32, 2, 8))[..., None] * light + gloss)
    hull = np.array([128, 22, 20]) * light * np.ones((40, 32, 1))
    hull[:, ::4] *= 0.8
    put("hull", hull + gloss * 0.5)
    put("dark", np.full((16, 32, 3), 9.0))
    primer = np.full((16, 16, 3), 0.0) + [190, 160, 96]
    yy, xx = np.mgrid[0:16, 0:16]
    r = np.hypot(xx - 7.5, yy - 7.5)
    primer[(r > 5) & (r < 6.5)] *= 0.5
    primer[r < 2] *= 0.7
    put("primer", primer)
    put("edge", metal_base * 2.1 + 14 * noise(16, 208, 2, 4)[..., None])

    image = Image.fromarray(np.clip(atlas, 0, 255).astype(np.uint8)).quantize(256, dither=Image.Dither.NONE)
    pal = bytes(image.getpalette()[:768]).ljust(768, b"\0")
    return '{w=%d,h=%d,data="%s"}' % (SIZE, SIZE, blob(pal + image.tobytes()))


STYLES = {
    "wood": ("Wood", (112, 62, 34), (74, 36, 80)),
    "checker": ("Fabric", (78, 42, 24), (50, 24, 58)),
    "steel": ("Metal", (68, 72, 82), (40, 86, 156)),
    "case": ("Metal", (136, 128, 114), (128, 82, 168)),
    "brass": ("Metal", (196, 154, 72), (196, 154, 72)),
    "hull": ("Plastic", (150, 28, 24), (150, 28, 24)),
    "dark": ("SmoothPlastic", (12, 12, 12), (12, 12, 12)),
}
ALIAS = {"edge": "steel", "primer": "brass"}


def style_of(coords):
    u, v = np.mean(coords, axis=0) * SIZE
    for name, (x, y, w, h) in REGION.items():
        if x <= u <= x + w and y <= v <= y + h:
            return ALIAS.get(name, name)
    raise ValueError((u, v))


keys = [(parts[t[0]], style_of(c)) for t, c in zip(tris, uvs)]
order = sorted(range(len(tris)), key=lambda i: keys[i])
tris, uvs, keys = [tris[i] for i in order], [uvs[i] for i in order], [keys[i] for i in order]
groups = []
for key in sorted(set(keys)):
    material, first_color, second_color = STYLES[key[1]]
    groups.append('{part=%d,first=%d,count=%d,material="%s",colors={{%d,%d,%d},{%d,%d,%d}}}' % (
        key[0], keys.index(key), keys.count(key), material, *first_color, *second_color))

keep = [i for i, t in enumerate(T) if comp[t[0]] in hand_ids]
new_indices = np.concatenate([T[keep], np.array(tris) + nv]).astype("<u2")
new_uvs = np.concatenate([U[keep], np.round(np.array(uvs) * 65535).astype("<u2")]).astype("<u2")
rest = np.array(verts, dtype="<f4")
pose_data = np.array(motion, dtype="<f4")

out = source
out = out.replace(f"triangles={nt},", f"triangles={len(new_indices)},")
out = re.sub(r'indices="[^"]+"', f'indices="{blob(new_indices.tobytes())}"', out)
out = re.sub(r'uvs="[^"]+"', f'uvs="{blob(new_uvs.tobytes())}"', out)
skins = ",".join(paint(i) for i in range(2))
out = re.sub(r"skins=\{.*\},\nanims=", lambda _: f"skins={{{skins}}},\nanims=", out, flags=re.S)
extra = 'rigid={count=%d,parts=%d,triangles=%d,\ngroups={%s},\npoints="%s",\nowner="%s",\nposes="%s"},\n' % (
    len(rest), len(motion), len(tris), ",\n".join(groups), blob(rest.tobytes()), blob(bytes(parts)), blob(pose_data.tobytes()))
out = out.replace("\nanims=", "\n" + extra + "anims=")
assert len(out) < 190_000 and nv + len(rest) < 60_000, (len(out), len(rest))
open(PATH, "w").write(out)
print("vertices", len(rest), "triangles", len(tris), "bytes", len(out))

if len(sys.argv) > 1:
    np.savez(sys.argv[1], P=P, rest=rest, owner=np.array(parts), poses=pose_data, tris=new_indices,
             uvs=new_uvs / 65535.0, nv=nv)

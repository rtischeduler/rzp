#!/usr/bin/env python3
# M1911 remodel: detailed rigid pieces drawn with Roblox materials, moved by the original NZ:P animation.
SOURCE_REV = "0212285"
import base64, re, subprocess
import numpy as np
import zstandard

PATH = "scripts/ReplicatedStorage/Weapons/Data/v_colt.lua"
OUT = "EditedScripts/ReplicatedStorage/Weapons/Data/v_colt.lua"
source = subprocess.check_output(["git", "show", f"{SOURCE_REV}:{PATH}"]).decode()


def un(name):
    text = re.search(name + r'="([^"]+)"', source)[1]
    return zstandard.ZstdDecompressor().decompressobj().decompress(base64.b64decode(text))


def blob(data):
    return base64.b64encode(zstandard.ZstdCompressor(level=19).compress(data)).decode()


nv, nf = [int(re.search(k + r"=(\d+)", source)[1]) for k in ("vertices", "frames")]
scale, origin = [np.array(list(map(float, re.search(k + r"=\{([^}]*)\}", source)[1].split(",")))) for k in ("scale", "origin")]
P = (np.cumsum(np.frombuffer(un("positions"), np.uint8).reshape(nf, nv, 3).astype(int), 0) % 256) * scale + origin
T = np.frombuffer(un("indices"), "<u2").reshape(-1, 3).astype(int)
U = np.frombuffer(un("uvs"), "<u2").reshape(-1, 3, 2)

# --- split the original into connected pieces, then take the frame, slide and magazine motion from them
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
members = sorted([np.where(comp == c)[0] for c in set(comp)], key=len, reverse=True)


def fit(a, b):
    ca, cb = a.mean(0), b.mean(0)
    u, _, vt = np.linalg.svd((a - ca).T @ (b - cb))
    rot = u @ np.diag([1, 1, np.sign(np.linalg.det(u @ vt))]) @ vt
    return rot, cb - ca @ rot


def rigid_core(ids, tolerance=0.45):
    """largest set of vertices that moves as one solid through the whole animation"""
    rng, best = np.random.default_rng(0), []
    for _ in range(300):
        pick = ids[rng.choice(len(ids), 3, replace=False)]
        ok = np.ones(len(ids), bool)
        for f in range(nf):
            rot, move = fit(P[0, pick], P[f, pick])
            ok &= np.linalg.norm(P[0, ids] @ rot + move - P[f, ids], axis=1) < tolerance
            if ok.sum() <= len(best):
                break
        if ok.sum() > len(best):
            best = ids[ok]
    return best


frame_ids, slide_ids, mag_ids = rigid_core(members[3]), rigid_core(members[2]), members[6]
BODY, SLIDE, MAG = range(3)
motion = np.zeros((3, nf, 4, 3))
reload_first, reload_last = [int(re.search(k + r"=(\d+)", source)[1]) for k in ("RELOAD_START", "RELOAD_END")]
for f in range(nf):
    rot, move = fit(P[0, frame_ids], P[f, frame_ids])
    motion[:, f] = np.vstack([rot, move])
    forward = np.array([1.0, 0, 0]) @ rot
    slid = float((P[f, slide_ids] - (P[0, slide_ids] @ rot + move)).mean(0) @ forward)
    if slid < -0.5:
        motion[SLIDE, f, 3] = move + forward * max(slid, -3.0)
    drift = np.linalg.norm(P[0, mag_ids] @ rot + move - P[f, mag_ids], axis=1).mean()
    if reload_first <= f <= reload_last and drift > 2:
        turn, shift = fit(P[0, mag_ids], P[f, mag_ids])
        motion[MAG, f] = np.vstack([turn, shift])

# --- modelling, in Quake axes: x forward, y left, z up
CY = -3.6
verts, owner, tris, styles = [], [], [], []


def solid(part, style, points, faces):
    """adds a closed piece, turning its faces outward"""
    points = np.array(points, float)
    faces = np.array(faces)
    a, b, c = (points[faces[:, k]] - points.mean(0) for k in range(3))
    if (a * np.cross(b, c)).sum() < 0:
        faces = faces[:, ::-1]
    start = len(verts)
    verts.extend(points)
    owner.extend([part] * len(points))
    tris.extend(faces + start)
    styles.extend([(part, style)] * len(faces))


def area(poly):
    x, z = poly[:, 0], poly[:, 1]
    return 0.5 * (x @ np.roll(z, -1) - z @ np.roll(x, -1))


def ears(poly):
    left, out = list(range(len(poly))), []

    def cross(a, b, c):
        u, v = poly[b] - poly[a], poly[c] - poly[a]
        return u[0] * v[1] - u[1] * v[0]

    while len(left) > 3:
        for i in range(len(left)):
            a, b, c = left[i - 1], left[i], left[(i + 1) % len(left)]
            if cross(a, b, c) <= 1e-9:
                continue
            if any(cross(a, b, p) >= 0 and cross(b, c, p) >= 0 and cross(c, a, p) >= 0 for p in left if p not in (a, b, c)):
                continue
            out.append((a, b, c))
            left.pop(i)
            break
        else:
            raise ValueError("polygon cannot be triangulated")
    out.append(tuple(left))
    return out


def plate(part, style, outline, half, bevel=0.0, y=CY):
    """extrudes a side-view outline (x, z) to both sides of y, with chamfered edges"""
    poly = np.array(outline, float)
    if area(poly) < 0:
        poly = poly[::-1]
    n = len(poly)
    inset = poly.copy()
    if bevel:
        for i in range(n):
            normals = []
            for a, b in ((poly[i - 1], poly[i]), (poly[i], poly[(i + 1) % n])):
                d = (b - a) / np.linalg.norm(b - a)
                normals.append(np.array([-d[1], d[0]]))
            m = normals[0] + normals[1]
            m /= max(np.linalg.norm(m), 1e-6)
            inset[i] = poly[i] + m * min(bevel / max(m @ normals[0], 0.4), bevel * 2)
    cap = ears(poly)
    layers = [(inset, -half), (poly, -half + bevel), (poly, half - bevel), (inset, half)] if bevel else [(poly, -half), (poly, half)]
    # flat shading: every band gets its own vertices
    for (first, ya), (second, yb) in zip(layers, layers[1:]):
        for i in range(n):
            j = (i + 1) % n
            quad = [(first[i], ya), (first[j], ya), (second[j], yb), (second[i], yb)]
            face_strip(part, style, [(x, y + s, z) for (x, z), s in quad])
    for layer, s, flip in ((layers[0][0], -half, False), (layers[-1][0], half, True)):
        start = len(verts)
        verts.extend(np.array([x, y + s, z]) for x, z in layer)
        owner.extend([part] * n)
        for a, b, c in cap:
            tris.append(np.array((a, c, b) if flip else (a, b, c)) + start)
            styles.append((part, style))


def face_strip(part, style, quad):
    # outlines run anticlockwise in (x, z), so this order faces outward
    start = len(verts)
    verts.extend(np.array(p, float) for p in quad)
    owner.extend([part] * 4)
    for a, b, c in ((0, 1, 2), (0, 2, 3)):
        tris.append(np.array((a, b, c)) + start)
        styles.append((part, style))


def tube(part, style, start, end, radius, n=14, inner=None):
    start, end = np.array(start, float), np.array(end, float)
    d = (end - start) / np.linalg.norm(end - start)
    a = np.cross(d, [0, 0, 1] if abs(d[2]) < 0.9 else [0, 1, 0])
    a /= np.linalg.norm(a)
    b = np.cross(d, a)
    ring = [a * np.cos(t) + b * np.sin(t) for t in np.linspace(0, 2 * np.pi, n, endpoint=False)]
    points = [start + r * radius for r in ring] + [end + r * radius for r in ring] + [start, end]
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces += [(i, j, n + j), (i, n + j, n + i), (2 * n, j, i), (2 * n + 1, n + i, n + j)]
    solid(part, style, points, faces)


def button(part, style, x, z, radius, side, face, depth=0.12, slot=False):
    """round pin, screw or button standing on the left (side 1) or right (side -1) face"""
    tube(part, style, (x, CY + side * (face - 0.05), z), (x, CY + side * (face + depth), z), radius)
    if slot:
        plate(part, "dark", [(x - radius * 0.7, z - 0.04), (x + radius * 0.7, z - 0.04), (x + radius * 0.7, z + 0.04), (x - radius * 0.7, z + 0.04)],
              0.02, y=CY + side * (face + depth + 0.01))


def box(part, style, x0, x1, z0, z1, half, bevel=0.0, y=CY):
    plate(part, style, [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], half, bevel, y)


# slide
plate(SLIDE, "slide", [(18.1, -3.18), (33.9, -3.18), (33.9, -1.62), (33.68, -1.4), (18.75, -1.4), (18.4, -2.05)], 0.72, 0.2)
box(SLIDE, "slide", 30.2, 33.6, -4.0, -3.15, 0.5, 0.12)
for side in (-1, 1):
    for i in range(9):
        x = 19.0 + i * 0.34
        plate(SLIDE, "controls", [(x, -3.05), (x + 0.16, -3.05), (x + 0.52, -1.75), (x + 0.36, -1.75)], 0.045, y=CY + side * 0.735)
    box(SLIDE, "dark", 22.95, 33.2, -2.92, -2.86, 0.008, y=CY + side * 0.722)
# ejection port and barrel hood (right side and top)
box(SLIDE, "dark", 23.3, 25.9, -2.45, -1.52, 0.015, y=CY - 0.728)
box(SLIDE, "barrel", 23.5, 25.7, -2.3, -1.6, 0.012, y=CY - 0.746)
box(SLIDE, "dark", 23.3, 25.9, -1.405, -1.39, 0.5, y=CY - 0.02)
box(SLIDE, "barrel", 23.45, 25.75, -1.392, -1.375, 0.4, y=CY - 0.02)
box(SLIDE, "controls", 25.95, 26.9, -1.95, -1.72, 0.04, y=CY - 0.74)  # extractor
# sights
plate(SLIDE, "controls", [(32.7, -1.42), (33.35, -1.42), (33.22, -1.04), (33.0, -1.04)], 0.09)
box(SLIDE, "controls", 19.05, 19.95, -1.43, -1.25, 0.55, 0.06)
for side in (-1, 1):
    box(SLIDE, "controls", 19.2, 19.65, -1.27, -0.98, 0.14, 0.04, y=CY + side * 0.3)
# barrel, bushing, recoil spring plug
tube(SLIDE, "controls", (33.55, CY, -2.3), (33.98, CY, -2.3), 0.62, 20)
tube(SLIDE, "barrel", (33.6, CY, -2.3), (34.16, CY, -2.3), 0.45, 20)
tube(SLIDE, "dark", (34.0, CY, -2.3), (34.175, CY, -2.3), 0.27, 16)
tube(SLIDE, "controls", (33.3, CY, -3.55), (34.0, CY, -3.55), 0.4, 16)
tube(SLIDE, "dark", (33.9, CY, -3.55), (34.02, CY, -3.55), 0.14, 10)
box(SLIDE, "barrel", 28.0, 33.2, -2.45, -1.95, 0.01, y=CY)  # barrel seen when the slide moves

# frame
plate(BODY, "frame", [(16.65, -4.62), (16.65, -4.3), (17.6, -3.82), (18.1, -3.22), (30.2, -3.2), (30.2, -4.3), (26.4, -4.32),
                      (25.5, -4.55), (22.5, -4.62), (21.9, -5.7), (21.7, -6.8), (19.75, -11.65), (19.2, -11.7), (16.15, -10.8),
                      (16.65, -9.1), (18.05, -5.8), (18.05, -5.1), (17.45, -4.75)], 0.66, 0.14)
# trigger guard
guard = [(21.65, -6.5), (22.35, -6.82), (24.0, -6.8), (25.05, -6.3), (25.45, -5.35), (25.8, -4.35)]
inner = [(21.75, -6.25), (22.4, -6.55), (23.9, -6.53), (24.75, -6.12), (25.12, -5.28), (25.45, -4.35)]
for i in range(len(guard) - 1):
    plate(BODY, "frame", [guard[i], guard[i + 1], inner[i + 1], inner[i]], 0.33, 0.07)
# trigger
plate(BODY, "controls", [(22.55, -4.5), (23.3, -4.5), (22.95, -5.45), (23.08, -6.3), (22.55, -6.15), (22.25, -5.5)], 0.22, 0.05)
for z in (-5.05, -5.6):
    tube(BODY, "dark", (22.72, CY - 0.235, z), (22.72, CY + 0.235, z), 0.14, 10)
# hammer and grip safety
plate(BODY, "controls", [(17.65, -3.75), (17.05, -3.7), (17.15, -3.4), (17.7, -3.3), (17.45, -2.95), (17.1, -2.68), (17.55, -2.45),
                         (18.05, -2.8), (18.3, -3.45), (18.0, -3.7)], 0.2, 0.05)
tube(BODY, "dark", (17.85, CY - 0.22, -3.2), (17.85, CY + 0.22, -3.2), 0.17, 10)
plate(BODY, "controls", [(16.55, -4.72), (16.55, -4.55), (17.5, -4.72), (18.25, -5.15), (18.25, -5.75), (17.4, -7.6), (17.1, -7.45),
                         (17.85, -5.65), (17.4, -4.98)], 0.42, 0.08)
# mainspring housing ridges on the back strap
for i in range(8):
    t = 0.08 + i * 0.1
    x, z = 17.15 + (16.2 - 17.15) * t, -7.7 + (-10.7 + 7.7) * t
    plate(BODY, "controls", [(x - 0.14, z), (x + 0.2, z - 0.06), (x + 0.16, z - 0.2), (x - 0.18, z - 0.14)], 0.5, 0.03)
# wood grips with raised diamond checkering and slotted screws
panel = np.array([(18.45, -5.5), (21.35, -5.7), (21.45, -6.55), (19.5, -11.3), (16.75, -10.5), (17.2, -9.1)])
if area(panel) < 0:
    panel = panel[::-1]
screws = [(19.75, -6.35), (18.15, -10.25)]


def inside(p, margin):
    for a, b in zip(panel, np.roll(panel, -1, 0)):
        d = (b - a) / np.linalg.norm(b - a)
        if d[0] * (p[1] - a[1]) - d[1] * (p[0] - a[0]) < margin:
            return False
    return True


for side in (-1, 1):
    plate(BODY, "wood", panel, 0.09, 0.05, y=CY + side * 0.7)
    for i in range(-30, 30):
        for j in range(-30, 30):
            p = np.array([19.0 + (i + j) * 0.21, -8.4 + (i - j) * 0.33])
            if not inside(p, 0.27) or min(np.linalg.norm(p - s) for s in screws) < 0.55:
                continue
            face, tip = CY + side * 0.785, CY + side * 0.87
            points = [(p[0] - 0.19, face, p[1]), (p[0], face, p[1] - 0.29), (p[0] + 0.19, face, p[1]), (p[0], face, p[1] + 0.29), (p[0], tip, p[1])]
            solid(BODY, "checker", points, [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4), (0, 3, 2), (0, 2, 1)])
    for x, z in screws:
        button(BODY, "controls", x, z, 0.25, side, 0.79, slot=True)
# controls: slide stop, thumb safety, magazine catch, pins
plate(BODY, "controls", [(21.5, -3.5), (24.9, -3.52), (24.9, -3.85), (22.6, -3.92), (22.0, -4.3), (21.4, -4.0)], 0.07, 0.02, y=CY + 0.73)
button(BODY, "controls", 22.0, -3.95, 0.22, 1, 0.75)
plate(BODY, "controls", [(18.2, -3.55), (19.9, -3.45), (20.7, -3.6), (20.7, -3.9), (19.4, -3.9), (18.7, -4.3), (18.2, -4.05)], 0.07, 0.02, y=CY + 0.73)
for i in range(4):
    box(BODY, "dark", 19.95 + i * 0.18, 20.02 + i * 0.18, -3.85, -3.6, 0.01, y=CY + 0.81)
button(BODY, "controls", 21.35, -5.3, 0.3, 1, 0.66, 0.2)
for x, z, r in ((22.0, -3.95, 0.2), (18.7, -4.1, 0.18), (21.1, -5.0, 0.14)):
    button(BODY, "controls", x, z, r, -1, 0.66, 0.06)

# magazine: hidden in the grip until a reload
plate(MAG, "controls", [(16.75, -10.75), (19.1, -11.5), (21.1, -6.4), (21.1, -5.3), (18.85, -5.0)], 0.45, 0.08)
plate(MAG, "frame", [(16.1, -10.82), (19.2, -11.74), (19.85, -11.7), (19.75, -12.1), (16.05, -11.12)], 0.7, 0.12)
tube(MAG, "brass", (19.0, CY, -5.0), (20.5, CY, -5.1), 0.3, 12)
tube(MAG, "barrel", (20.5, CY, -5.1), (21.05, CY, -5.14), 0.24, 12)
for i in range(4):
    x, z = 18.55 - i * 0.38, -7.1 - i * 0.98
    tube(MAG, "dark", (x, CY - 0.46, z), (x, CY + 0.46, z), 0.15, 8)

# --- write the model: the original hands stay, the original gun is replaced
STYLES = {  # Roblox material, normal colour, Pack-a-Punch colour
    "slide": ("Metal", (66, 70, 78), (46, 82, 158)),
    "frame": ("Metal", (48, 50, 56), (88, 52, 128)),
    "controls": ("Metal", (92, 94, 102), (188, 154, 68)),
    "barrel": ("Metal", (158, 160, 168), (214, 182, 90)),
    "brass": ("Metal", (198, 156, 74), (198, 156, 74)),
    "wood": ("Wood", (112, 62, 34), (74, 34, 84)),
    "checker": ("Wood", (86, 46, 26), (56, 24, 66)),
    "dark": ("SmoothPlastic", (10, 10, 10), (10, 10, 10)),
}
order = sorted(range(len(tris)), key=lambda i: styles[i])
tris = np.array([tris[i] for i in order])
styles = [styles[i] for i in order]
groups = []
for key in sorted(set(styles)):
    material, first, second = STYLES[key[1]]
    groups.append('{part=%d,first=%d,count=%d,material="%s",colors={{%d,%d,%d},{%d,%d,%d}}}'
                  % (key[0], styles.index(key), styles.count(key), material, *first, *second))
hand_parts = [set(members[i]) for i in (0, 1, 10, 13)]
keep = [i for i, t in enumerate(T) if any(t[0] in part for part in hand_parts)]
gun_face = next(i for i, t in enumerate(T) if t[0] in set(members[3]))
fallback = np.tile(U[gun_face].mean(0), (len(tris), 3, 1))  # plain skin colour if a part cannot be made
indices = np.concatenate([T[keep], tris + nv]).astype("<u2")
uvs = np.concatenate([U[keep], fallback.astype("<u2")]).astype("<u2")
rest, parts = np.array(verts, "<f4"), np.array(owner, np.uint8)

out = re.sub(r"triangles=\d+,", f"triangles={len(indices)},", source, count=1)
out = re.sub(r'indices="[^"]+"', f'indices="{blob(indices.tobytes())}"', out)
out = re.sub(r'uvs="[^"]+"', f'uvs="{blob(uvs.tobytes())}"', out)
extra = 'rigid={count=%d,parts=3,triangles=%d,uploaded=true,\ngroups={%s},\npoints="%s",\nowner="%s",\nposes="%s"},\n' % (
    len(rest), len(tris), ",\n".join(groups), blob(rest.tobytes()), blob(parts.tobytes()), blob(motion.astype("<f4").tobytes()))
out = out.replace("\nanims=", "\n" + extra + "anims=")
assert len(out) < 190_000 and nv + len(rest) < 60_000, (len(out), len(rest))
import os
os.makedirs(os.path.dirname(OUT), exist_ok=True)
open(OUT, "w").write(out)
print("vertices", len(rest), "triangles", len(tris), "groups", len(groups), "bytes", len(out))
print("slide", [round(float(np.linalg.norm(motion[SLIDE, f, 3] - motion[BODY, f, 3])), 1) for f in range(nf)])
print("mag", [round(float(np.linalg.norm(motion[MAG, f, 3] - motion[BODY, f, 3])), 0) for f in range(nf)])

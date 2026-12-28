#!/usr/bin/env python3
# Rebuilds the Kar98k view model; shares the meshing and painting helpers of remodel_db.py
import base64, re, subprocess, sys
import numpy as np
import zstandard
from PIL import Image

PATH = "scripts/ReplicatedStorage/Weapons/Data/v_kar.lua"
SOURCE_REV = "d3b8bea"
source = subprocess.check_output(["git", "show", f"{SOURCE_REV}:{PATH}"]).decode()
db = open("tools/remodel_db.py").read()


def cut(start, end):
    exec(db[db.index(start):db.index(end)], globals())


cut("def un(text):", "nv, nf, nt =")
nv, nf, nt = [int(re.search(k + r"=(\d+)", source)[1]) for k in ("vertices", "frames", "triangles")]
scale, origin = [np.array(list(map(float, re.search(k + r"=\{([^}]*)\}", source)[1].split(","))))
                 for k in ("scale", "origin")]
raw = np.frombuffer(un(field("positions")), np.uint8).reshape(nf, nv, 3)
P = (np.cumsum(raw.astype(int), 0) % 256) * scale + origin
T = np.frombuffer(un(field("indices")), "<u2").reshape(nt, 3).astype(int)
U = np.frombuffer(un(field("uvs")), "<u2").reshape(nt, 3, 2)
cut("parent = list(range(nv))", "hand_ids =")
cut("def fit(a, b):", "barrel_verts =")
hand_ids = set()
candidates = np.concatenate([members[i] for i in (2, 3, 4, 6, 11, 15, 16, 17)])
gun = candidates[P[0, candidates, 0] > 20]
for step in range(8):
    fitted = poses(gun)
    error = np.array([max(np.linalg.norm(P[0, v] @ fitted[f][:3] + fitted[f][3] - P[f, v]) for f in range(nf)) for v in candidates])
    gun = candidates[error < max(1.2, np.percentile(error, 60 - step * 2))]
BODY, BOLT, HANDLE, ROUNDS, CASE = range(5)
motion = [poses(gun), poses(members[8]), poses(np.concatenate([members[13], members[20]])), poses(members[9]), poses(members[19])]

verts, parts, tris, uvs = [], [], [], []
SIZE = 256
cut("REGION = {", "stock = [")
CY = -5.5


def box(part, x0, x1, half, top, bottom, region, power=8.0, y=CY, n=16):
    loft(part, [(x0, y, half, top, bottom, power), (x1, y, half, top, bottom, power)], region, n=n, ends=(region, region))


def column(part, stations, region, n=18, y=CY):
    # stations run top to bottom: (z, x_center, x_half, y_half, power)
    rings = []
    for z, x, hx, hy, power in stations:
        a = np.linspace(0, 2 * np.pi, n, endpoint=False)
        c, s = np.cos(a), np.sin(a)
        rings.append([np.array([x + hx * np.sign(i) * abs(i) ** (2 / power), y + hy * np.sign(j) * abs(j) ** (2 / power), z])
                      for i, j in zip(c, s)])
    quad = np.cross(rings[0][1] - rings[0][0], rings[1][0] - rings[0][0])
    outward = rings[0][0] - np.mean(rings[0], axis=0)
    grid(part, rings, region, np.linspace(0, 1, len(rings)), flip=np.dot(quad, outward) < 0)
    cap_any(part, rings[0], region, np.array([0, 0, 1.0]))
    cap_any(part, rings[-1], region, np.array([0, 0, -1.0]))


def tube(part, profile, z, region, n=14, y=CY, ends=True):
    rings = [ring(x, y, z, r, r, n) for x, r in profile]
    grid(part, rings, region, along([p[0] for p in profile]))
    if ends:
        cap(part, rings[0], region, False)
        cap(part, rings[-1], region, True)






def rod(part, x0, x1, radius, z, region, y=CY, n=12):
    tube(part, [(x0, radius), (x1, radius)], z, region, n=n, y=y)


def stations(rows):
    return [(x, CY, h, t, b, p) for x, h, t, b, p in rows]


loft(BODY, stations([
    (5.0, 1.42, -7.3, -13.3, 2.8), (6.6, 1.5, -6.9, -12.9, 2.6), (8.8, 1.3, -6.4, -11.7, 2.4), (10.4, 1.08, -5.9, -10.2, 2.3),
    (11.8, 1.06, -5.6, -9.3, 2.3), (13.2, 1.3, -5.9, -9.15, 2.6), (15.0, 1.62, -6.0, -9.0, 3.4), (22.6, 1.75, -5.8, -8.65, 3.2),
    (30.0, 1.72, -4.9, -8.35, 2.8), (38.0, 1.6, -4.9, -8.0, 2.8), (41.0, 1.38, -4.9, -7.65, 2.6), (53.0, 1.24, -4.9, -7.1, 2.6),
    (63.4, 1.1, -4.9, -6.5, 2.6)]), "wood", n=22, ends=("wood", "wood"))
loft(BODY, stations([
    (39.0, 1.16, -3.95, -5.2, 2.2), (40.0, 1.26, -3.75, -5.3, 2.4), (53.0, 1.12, -3.8, -5.3, 2.4), (62.8, 1.0, -3.9, -5.3, 2.3)]),
    "wood", n=18, ends=("wood", "wood"))
box(BODY, 4.45, 5.0, 1.47, -7.2, -13.4, "steel", power=3)

loft(BODY, stations([(12.4, 1.05, -4.1, -6.4, 3), (13.0, 1.28, -3.85, -6.4, 3), (15.2, 1.28, -3.85, -6.4, 3)]),
     "case", n=20, ends=("case", "case"))
box(BODY, 15.2, 20.2, 1.28, -5.45, -6.4, "case", power=6)
for side in (-1, 1):
    box(BODY, 15.2, 20.2, 0.17, -4.45, -5.6, "case", y=CY + side * 1.1)
loft(BODY, stations([(20.2, 1.34, -3.8, -6.4, 3), (23.0, 1.34, -3.8, -6.4, 3), (23.7, 1.1, -4.0, -6.0, 2.5)]),
     "case", n=20, ends=("case", "case"))
tube(BODY, [(23.6, 1.1), (27.5, 1.05), (29.5, 0.9), (50.0, 0.74), (74.2, 0.58)], -4.8, "case", n=16, ends=False)
tube(BODY, [(74.2, 0.58), (74.6, 0.56), (74.6, 0.33)], -4.8, "steel", n=16, ends=False)
tube(BODY, [(74.6, 0.33), (72.6, 0.33)], -4.8, "dark", n=16, ends=False)
cap(BODY, ring(72.6, CY, -4.8, 0.33, 0.33, 16), "dark", True)

box(BODY, 29.4, 38.4, 0.82, -3.85, -4.7, "case", power=5)
box(BODY, 30.4, 37.4, 0.42, -3.5, -3.95, "steel", power=6)
for side in (-1, 1):
    box(BODY, 30.6, 31.3, 0.2, -3.08, -3.55, "steel", y=CY + side * 0.4)
    box(BODY, 34.2, 35.0, 0.16, -3.45, -4.0, "steel", y=CY + side * 0.72)
    rod(BODY, 37.5, 38.1, 0.24, -3.9, "steel", y=CY + side * 0.9, n=10)

for x0, width in ((52.9, 1.3), (62.2, 1.4)):
    loft(BODY, stations([(x0, 1.36 if x0 < 60 else 1.22, -3.62, -7.25 if x0 < 60 else -6.68, 2.8),
                         (x0 + width, 1.34 if x0 < 60 else 1.2, -3.64, -7.2 if x0 < 60 else -6.62, 2.8)]),
         "steel", n=22, ends=("steel", "steel"))
box(BODY, 63.6, 66.4, 0.34, -5.3, -6.0, "steel", power=4)
rod(BODY, 63.0, 72.8, 0.24, -6.15, "steel")
rod(BODY, 72.8, 73.2, 0.34, -6.15, "steel")

box(BODY, 69.8, 73.6, 0.66, -4.05, -5.5, "case", power=2.6)
box(BODY, 71.3, 72.9, 0.38, -3.7, -4.15, "steel")
box(BODY, 71.8, 72.3, 0.09, -2.72, -3.75, "steel", power=4)
for side in (-1, 1):
    sweep(BODY, [(72.0, CY + side * 0.55, -4.1), (72.0, CY + side * 0.62, -3.3), (72.0, CY + side * 0.45, -2.75)],
          [0.2, 0.15, 0.1], "steel", n=8, width=0.12)

sweep(BODY, [(12.9, CY, -9.0), (13.3, CY, -10.2), (14.4, CY, -10.85), (16.4, CY, -10.9), (17.5, CY, -10.25), (17.9, CY, -8.9)],
      0.17, "steel", n=8, width=0.45)
sweep(BODY, [(15.2, CY, -8.9), (15.0, CY, -9.7), (15.2, CY, -10.25), (15.75, CY, -10.55)], [0.3, 0.24, 0.19, 0.13],
      "steel", n=8, width=0.18)
box(BODY, 17.6, 23.6, 0.8, -8.45, -8.95, "steel", power=4)
for side in (-1, 1):
    for x, z, r in ((8.0, -9.6, 0.42), (21.8, -7.3, 0.36), (58.0, -6.0, 0.3)):
        half = np.interp(x, [6.6, 8.8, 15.0, 22.6, 53.0, 63.4], [1.5, 1.3, 1.62, 1.75, 1.24, 1.1])
        disc(BODY, (x, CY + side * (half - 0.03), z), r, 0.14, side, "steel", n=10)
    rod(BODY, 13.4, 14.2, 0.2, -5.1, "steel", y=CY + side * 1.34, n=10)
for x in (9.2, 46.0):
    bottom = -11.3 if x < 20 else -7.4
    sweep(BODY, [(x, CY, bottom), (x, CY, bottom - 0.8), (x + 1.1, CY, bottom - 0.8), (x + 1.1, CY, bottom + 0.15)],
          0.13, "steel", n=8, width=0.2)

tube(BOLT, [(10.0, 0.74), (21.9, 0.74), (22.4, 0.6)], -5.0, "steel", n=16)
tube(BOLT, [(11.7, 0.86), (12.7, 0.86)], -5.0, "steel", n=16)
tube(BOLT, [(8.9, 0.42), (9.3, 0.62), (10.1, 0.66)], -5.05, "steel", n=14)
box(BOLT, 9.3, 10.1, 0.16, -4.2, -4.7, "steel")
box(BOLT, 13.0, 19.5, 0.12, -4.2, -4.5, "steel")

knob = np.array([12.1, -8.6, -7.95])
sweep(HANDLE, [(12.1, CY - 0.5, -5.1), (12.1, CY - 1.5, -5.45), (12.1, -7.9, -6.7), (12.1, -8.45, -7.55)],
      [0.36, 0.31, 0.27, 0.27], "steel", n=10)
rings = []
for a in np.linspace(-np.pi / 2 + 0.2, np.pi / 2 - 0.2, 7):
    r, rise = 0.78 * np.cos(a), 0.78 * np.sin(a)
    rings.append([knob + np.array([r * np.cos(t), r * np.sin(t), -rise]) for t in np.linspace(0, 2 * np.pi, 14, endpoint=False)])
quad = np.cross(rings[0][1] - rings[0][0], rings[1][0] - rings[0][0])
grid(HANDLE, rings, "steel", np.linspace(0, 1, len(rings)), flip=np.dot(quad, rings[0][0] - np.mean(rings[0], axis=0)) < 0)
cap_any(HANDLE, rings[0], "steel", np.array([0, 0, 1.0]))
cap_any(HANDLE, rings[-1], "steel", np.array([0, 0, -1.0]))


def cartridge(part, center, length):
    x, y, z = center
    a = x - length / 2
    tube(part, [(a, 0.36), (a + 0.2, 0.36), (a + 0.2, 0.3), (a + 0.35, 0.36), (a + length * 0.62, 0.36),
                (a + length * 0.7, 0.25), (a + length * 0.78, 0.25), (a + length * 0.9, 0.18), (a + length, 0.05)],
         z, "brass", n=10, y=y)


for index in (9, 10, 18):
    cartridge(ROUNDS, P[0, members[index]].mean(0), 5.2)
for offset in ((0, 0.45, -0.6), (0, -0.45, -0.6)):
    cartridge(ROUNDS, P[0, members[9]].mean(0) + offset, 5.2)
cartridge(CASE, P[0, members[19]].mean(0), 2.6)

for name, end in (("def paint(variant):", "STYLES = {"), ("STYLES = {", "keep = [i")):
    cut(name, end)
STYLES["wood"] = ("Wood", (112, 62, 32), (74, 36, 80))
STYLES["case"] = ("Metal", (68, 71, 78), (128, 82, 168))
STYLES["steel"] = ("Metal", (112, 114, 118), (40, 86, 156))
STYLES["brass"] = ("Metal", (196, 154, 72), (196, 154, 72))
cut("keys = [(parts", "keep = [i")
section = db[db.index("keep = [i"):db.index("if len(sys.argv) > 1:")]
exec(section.replace("range(2)", r'range(len(re.findall(r"\{w=\d+,h=\d+,data=", source)))').replace("190_000", "199_000"), globals())
if len(sys.argv) > 1:
    np.savez(sys.argv[1], rest=rest, owner=np.array(parts), tris=np.array(tris), colors=np.array([0]))
    import json
    json.dump([list(STYLES[k[1]][1]) for k in keys], open(sys.argv[1] + ".json", "w"))

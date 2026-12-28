#!/usr/bin/env python3
# Rebuilds the MP40 view model; shares the meshing and painting helpers of remodel_db.py
import base64, re, subprocess, sys
import numpy as np
import zstandard
from PIL import Image

PATH = "scripts/ReplicatedStorage/Weapons/Data/v_mp40.lua"
SOURCE_REV = "7fbad86"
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
BODY, MAG, BOLT = range(3)
motion = [poses(np.concatenate([members[5], members[7]])), poses(members[16]), poses(members[10])]

verts, parts, tris, uvs = [], [], [], []
SIZE = 256
cut("REGION = {", "stock = [")
CY = -11.5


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



CZ = -9.4
tube(BODY, [(19.2, 1.7), (19.8, 2.12), (26.0, 2.12), (26.0, 2.25), (43.6, 2.25)], CZ, "case", n=24, ends=False)
tube(BODY, [(17.9, 1.2), (18.4, 2.0), (19.0, 2.35), (22.3, 2.35), (22.6, 2.12)], CZ, "steel", n=24)
for x in (19.4, 20.1, 20.8, 21.5):
    tube(BODY, [(x, 2.36), (x + 0.15, 2.48), (x + 0.3, 2.36)], CZ, "steel", n=24, ends=False)
tube(BODY, [(43.4, 2.42), (44.2, 2.42), (44.2, 2.3), (52.0, 2.3), (52.0, 2.42), (53.1, 2.42), (53.6, 2.0), (56.8, 1.85)], CZ, "case", n=24)
for a in range(16):
    t = 2 * np.pi * a / 16
    y, z = CY + 1.9 * np.cos(t), CZ + 1.9 * np.sin(t)
    sweep(BODY, [(54.0, y, z), (56.4, y, z)], 0.13, "steel", n=6)

box(BODY, 29.0, 40.5, 0.08, -8.0, -10.2, "dark", y=CY - 2.19)
box(BODY, 29.6, 36.0, 0.1, -8.35, -9.85, "steel", y=CY - 2.21)
box(BODY, 27.0, 43.2, 0.08, -8.7, -9.35, "dark", y=CY + 2.19)
box(BODY, 26.6, 27.4, 0.1, -8.5, -10.3, "dark", y=CY + 2.19)
sweep(BOLT, [(27.9, CY + 1.6, -9.05), (27.9, CY + 3.0, -9.05)], 0.3, "steel", n=10)
sweep(BOLT, [(27.9, CY + 2.8, -9.05), (27.9, CY + 3.15, -9.05), (27.9, CY + 3.55, -9.05)], [0.5, 0.68, 0.5], "case", n=12)

tube(BODY, [(56.6, 1.3), (57.8, 1.3), (57.8, 1.05), (70.8, 1.0), (70.8, 1.32), (74.0, 1.32), (74.0, 1.05), (76.6, 1.05), (76.6, 1.34), (77.8, 1.34), (78.1, 1.15)], CZ - 0.1, "steel", n=18, ends=False)
tube(BODY, [(78.1, 1.15), (78.1, 0.6)], CZ - 0.1, "edge", n=18, ends=False)
tube(BODY, [(78.1, 0.6), (75.5, 0.6)], CZ - 0.1, "dark", n=18, ends=False)
cap(BODY, ring(75.5, CY, CZ - 0.1, 0.6, 0.6, 18), "dark", True)
sweep(BODY, [(57.0, CY, -11.0), (66.0, CY, -11.0), (67.6, CY, -11.2), (68.0, CY, -12.0)], [0.34, 0.34, 0.3, 0.2], "case", n=8, width=0.5)

column(BODY, [(-6.9, 73.45, 0.55, 0.9, 4), (-8.4, 73.45, 0.75, 0.75, 4)], "steel", n=12)
column(BODY, [(-5.2, 73.45, 0.18, 0.1, 6), (-6.95, 73.45, 0.35, 0.16, 6)], "steel", n=8)
arc = np.linspace(-0.05 * np.pi, 1.05 * np.pi, 12)
for radius, flip in ((1.35, False), (1.12, True)):
    rings = [[np.array([x, CY + radius * np.cos(a), -6.3 + radius * np.sin(a)]) for a in arc] for x in (72.9, 74.0)]
    grid(BODY, rings, "case", [0, 1], closed=False, flip=flip)

box(BODY, 31.5, 35.0, 0.95, -6.95, -7.5, "case")
for side in (-1, 1):
    box(BODY, 33.0, 33.7, 0.22, -6.35, -7.0, "steel", y=CY + side * 0.45)
    sweep(BODY, [(31.6, CY + side * 0.85, -7.1), (32.6, CY + side * 0.85, -6.7), (34.8, CY + side * 0.85, -7.1)], 0.14, "case", n=6, width=0.14)

loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (16.1, 1.05, -10.4, -13.4, 4), (19.0, 1.4, -10.4, -15.0, 5), (28.9, 1.45, -10.4, -15.0, 5),
    (38.0, 1.45, -10.4, -15.0, 5), (40.2, 1.4, -10.4, -15.8, 5), (43.4, 1.3, -10.4, -13.9, 4))], "wood", n=20, ends=("wood", "wood"))
for side in (-1, 1):
    for x, z, r in ((18.0, -12.4, 0.45), (29.5, -12.3, 0.4), (41.0, -12.6, 0.4)):
        disc(BODY, (x, CY + side * 1.46, z), r, 0.18, side, "steel", n=10)
    for z in (-11.9, -13.2):
        box(BODY, 31.0, 38.5, 0.07, z, z - 0.45, "dark", y=CY + side * 1.45)
    disc(BODY, (15.6, CY + side * 1.1, -12.0), 0.8, 0.35, side, "case", n=12)
    sweep(BODY, [(15.6, CY + side * 1.35, -12.0), (19.0, CY + side * 1.62, -10.9), (40.0, CY + side * 1.62, -10.9)], 0.22, "steel", n=6, width=0.18)

column(BODY, [(-14.4, 20.4, 3.0, 1.2, 4), (-16.0, 19.6, 2.7, 1.25, 3), (-18.6, 18.4, 2.65, 1.3, 3),
              (-21.4, 17.0, 2.7, 1.3, 3), (-24.4, 15.7, 2.8, 1.25, 3), (-25.6, 15.3, 2.7, 1.15, 3)], "wood", n=20)
column(BODY, [(-25.5, 15.25, 2.9, 1.3, 6), (-26.2, 15.0, 2.9, 1.3, 6)], "steel", n=20)
for side in (-1, 1):
    for z, x in ((-16.8, 19.3), (-23.2, 16.2)):
        disc(BODY, (x, CY + side * 1.26, z), 0.45, 0.16, side, "steel", n=10)
    for k in range(5):
        z = -17.8 - 1.1 * k
        x = 18.75 - 0.5 * k
        sweep(BODY, [(x - 1.7, CY + side * 1.32, z - 0.5), (x + 1.7, CY + side * 1.32, z + 0.3)], 0.13, "checker", n=6, width=0.08)

sweep(BODY, [(22.4, CY, -17.0), (23.4, CY, -18.4), (25.2, CY, -18.8), (27.2, CY, -18.2), (28.4, CY, -16.8), (28.9, CY, -14.8)], 0.2, "steel", n=8, width=0.45)
sweep(BODY, [(25.0, CY, -14.8), (24.7, CY, -15.9), (24.9, CY, -16.9), (25.5, CY, -17.5)], [0.32, 0.27, 0.22, 0.15], "steel", n=8, width=0.2)

loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (44.0, 1.55, -10.4, -15.4, 6), (44.8, 1.85, -10.4, -16.4, 8), (51.0, 1.85, -10.4, -16.4, 8),
    (51.6, 1.6, -10.4, -16.0, 6))], "case", n=20)
for side in (-1, 1):
    for x in (45.6, 47.2, 48.8, 50.4):
        column(BODY, [(-11.9, x, 0.24, 0.1, 4), (-15.6, x, 0.24, 0.1, 4)], "steel", n=8, y=CY + side * 1.87)
    disc(BODY, (46.0, CY + side * 1.9, -11.2), 0.45, 0.22, side, "steel", n=10, slot=False)
box(BODY, 44.6, 51.2, 1.95, -16.0, -16.6, "steel")

column(MAG, [(-13.0, 49.25, 1.75, 1.0, 10), (-30.0, 49.25, 1.75, 1.0, 10)], "steel", n=20)
for side in (-1, 1):
    for x in (48.4, 50.1):
        column(MAG, [(-17.0, x, 0.2, 0.12, 4), (-28.8, x, 0.2, 0.12, 4)], "case", n=8, y=CY + side * 1.0)
    for z in (-19.5, -22.5, -25.5):
        disc(MAG, (49.25, CY + side * 0.98, z), 0.26, 0.05, side, "dark", n=6, slot=False)
column(MAG, [(-29.8, 49.25, 2.05, 1.18, 8), (-30.8, 49.25, 2.05, 1.18, 8)], "case", n=20)
tube(MAG, [(47.9, 0.45), (49.7, 0.45)], -12.6, "brass", n=12)
tube(MAG, [(49.7, 0.43), (50.3, 0.3), (50.6, 0.08)], -12.6, "hull", n=12)

for name, end in (("def paint(variant):", "STYLES = {"), ("STYLES = {", "keep = [i")):
    cut(name, end)
STYLES["wood"] = ("Plastic", (78, 38, 26), (74, 36, 80))
STYLES["checker"] = ("Plastic", (48, 24, 18), (50, 24, 58))
STYLES["case"] = ("Metal", (70, 73, 78), (128, 82, 168))
STYLES["steel"] = ("Metal", (48, 51, 58), (40, 86, 156))
STYLES["hull"] = ("Metal", (176, 104, 66), (176, 104, 66))
cut("keys = [(parts", "keep = [i")
section = db[db.index("keep = [i"):db.index("if len(sys.argv) > 1:")]
exec(section.replace("range(2)", r'range(len(re.findall(r"\{w=\d+,h=\d+,data=", source)))').replace("190_000", "400_000"), globals())
if len(sys.argv) > 1:
    np.savez(sys.argv[1], rest=rest, owner=np.array(parts), tris=np.array(tris), colors=np.array([0]))
    import json
    json.dump([list(STYLES[k[1]][1]) for k in keys], open(sys.argv[1] + ".json", "w"))

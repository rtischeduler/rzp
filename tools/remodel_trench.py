#!/usr/bin/env python3
# Rebuilds the Trench Gun view model; shares the meshing and painting helpers of remodel_db.py
import base64, re, subprocess, sys
import numpy as np
import zstandard
from PIL import Image

PATH = "scripts/ReplicatedStorage/Weapons/Data/v_trench.lua"
SOURCE_REV = "6fea4c1"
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
hand_ids = {ids[i] for i in (0, 3, 4, 7, 15)}
hand_ids = {ids[i] for i in (0, 3, 4, 7, 15)}
BODY, PUMP = range(2)
motion = [poses(members[10]), poses(members[2])]
verts, parts, tris, uvs = [], [], [], []
SIZE = 256
cut("REGION = {", "stock = [")
CY = -5.6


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


# receiver with rounded top, side panels, pins, ejection port and loading gate
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (7.6, 0.95, -4.5, -8.7, 3), (8.6, 1.3, -3.7, -8.9, 4), (10.4, 1.4, -3.35, -8.9, 5),
    (17.6, 1.4, -3.35, -8.9, 5), (18.8, 1.3, -3.4, -8.1, 4))], "case", n=20, ends=("case", "case"))
for side in (-1, 1):
    box(BODY, 9.2, 17.6, 0.06, -6.6, -8.4, "steel", y=CY + side * 1.4)
    for x, z in ((9.7, -5.2), (11.2, -7.6), (13.4, -7.9), (16.6, -7.5), (17.9, -4.6)):
        disc(BODY, (x, CY + side * 1.42, z), 0.34, 0.16, side, "steel", n=10)
box(BODY, 11.0, 16.6, 0.06, -3.9, -5.9, "dark", y=CY - 1.4)
box(BODY, 11.3, 15.2, 0.1, -4.2, -5.6, "steel", y=CY - 1.43)
box(BODY, 10.6, 16.2, 0.75, -8.85, -9.1, "dark")
box(BODY, 11.0, 15.4, 0.55, -9.0, -9.25, "steel")
# exposed hammer
sweep(BODY, [(8.6, CY, -4.9), (7.6, CY, -4.55), (6.8, CY, -4.55), (6.0, CY, -5.0)], [0.55, 0.42, 0.32, 0.4], "steel", n=10, width=0.3)
# trigger and guard
sweep(BODY, [(9.4, CY, -8.8), (10.0, CY, -10.3), (11.2, CY, -11.1), (13.0, CY, -11.2), (14.4, CY, -10.5),
             (15.0, CY, -8.9)], 0.17, "steel", n=8, width=0.45)
sweep(BODY, [(12.3, CY, -8.8), (12.1, CY, -9.6), (12.3, CY, -10.2), (12.8, CY, -10.55)], [0.3, 0.25, 0.2, 0.14], "steel", n=8, width=0.18)
# wooden stock with wrist, comb, butt plate and swivel
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (0.0, 1.35, -7.0, -14.7, 2.8), (1.6, 1.4, -6.5, -13.2, 2.6), (3.4, 1.15, -6.0, -10.9, 2.4),
    (4.8, 0.95, -5.6, -9.3, 2.3), (6.2, 1.02, -5.1, -8.9, 2.5), (7.9, 1.2, -4.4, -8.8, 3))],
    "wood", n=22, ends=("wood", "wood"))
box(BODY, -0.5, 0.0, 1.4, -6.85, -14.85, "steel", power=3)
box(BODY, 7.5, 8.0, 1.27, -4.35, -8.85, "steel", power=3.5)
sweep(BODY, [(1.8, CY, -13.0), (1.8, CY, -14.0), (2.6, CY, -14.1), (3.2, CY, -13.4), (3.0, CY, -11.5)], 0.14, "steel", n=8)
# barrel, magazine tube with cap, receiver collar
tube(BODY, [(18.7, 1.12), (20.2, 1.12), (20.2, 0.95), (62.1, 0.9)], -4.6, "steel", ends=False)
tube(BODY, [(62.1, 0.9), (62.1, 0.62)], -4.6, "edge", ends=False)
tube(BODY, [(62.1, 0.62), (59.0, 0.62)], -4.6, "dark", ends=False)
cap(BODY, ring(59.0, CY, -4.6, 0.62, 0.62, 18), "dark", True)
tube(BODY, [(18.7, 0.85), (55.6, 0.85), (55.6, 1.0), (57.0, 1.0), (57.0, 0.6), (57.6, 0.45)], -6.9, "steel")
# bayonet adapter: two bands, side plates and lug
for z, r in ((-4.6, 1.28), (-6.9, 1.15)):
    tube(BODY, [(53.2, r), (55.4, r)], z, "case")
for side in (-1, 1):
    box(BODY, 53.2, 55.4, 0.14, -4.6, -6.9, "case", y=CY + side * 1.05)
    disc(BODY, (54.3, CY + side * 1.19, -5.75), 0.34, 0.16, side, "steel", n=10)
box(BODY, 53.6, 56.2, 0.4, -7.9, -8.6, "case")
box(BODY, 54.7, 62.1, 0.22, -8.55, -9.3, "steel", power=4)
# perforated heat shield
arc = np.linspace(-0.12 * np.pi, 1.12 * np.pi, 13)
for radius, flip in ((1.5, False), (1.38, True)):
    rings = [[np.array([x, CY + radius * np.cos(a), -4.6 + radius * np.sin(a)]) for a in arc] for x in (28.5, 52.8)]
    grid(BODY, rings, "case", [0, 1], closed=False, flip=flip)
for x in np.arange(30.4, 52.0, 2.6):
    for i, a in enumerate((0.04, 0.27, 0.5, 0.73, 0.96)):
        a *= np.pi
        out = np.array([0, np.cos(a), np.sin(a)])
        side = np.array([0, -np.sin(a), np.cos(a)])
        mid = np.array([x + 1.3 * (i % 2), CY, -4.6]) + 1.53 * out
        hole = [mid + 0.5 * np.array([np.cos(t), 0, 0]) + 0.34 * np.sin(t) * side for t in np.linspace(0, 2 * np.pi, 6, endpoint=False)]
        cap_any(BODY, hole, "dark", out)
for x in (28.5, 52.2):
    tube(BODY, [(x, 1.58), (x + 0.8, 1.58)], -4.6, "steel", ends=False)
# front and rear sights
column(BODY, [(-2.5, 60.85, 0.2, 0.16, 2), (-3.0, 60.85, 0.3, 0.2, 2), (-3.75, 60.85, 0.45, 0.22, 3)], "brass", n=10)
for side in (-1, 1):
    box(BODY, 18.2, 19.4, 0.14, -2.9, -3.7, "steel", y=CY + side * 0.34)
# pump: ribbed wooden forend, end rings and both action bars
fore = [(28.0, 1.45, -5.75, -8.3), (28.8, 2.0, -5.5, -9.0)]
for x in np.arange(30.6, 42.0, 1.9):
    fore += [(x - 0.4, 2.05, -5.5, -9.05), (x, 1.78, -5.55, -8.7), (x + 0.4, 2.05, -5.5, -9.05)]
fore += [(42.6, 2.0, -5.5, -9.0), (43.5, 1.4, -5.8, -8.2)]
loft(PUMP, [(x, CY, h, t, b, 2.8) for x, h, t, b in fore], "wood", n=16, ends=("wood", "wood"))
for x in (27.5, 43.2):
    tube(PUMP, [(x, 1.15), (x + 0.8, 1.15)], -6.9, "steel")
for side in (-1, 1):
    box(PUMP, 17.0, 29.0, 0.1, -6.2, -6.75, "steel", y=CY + side * 1.3)

for name, end in (("def paint(variant):", "STYLES = {"), ("STYLES = {", "keep = [i")):
    cut(name, end)
STYLES["wood"] = ("Wood", (104, 58, 32), (74, 36, 80))
STYLES["case"] = ("Metal", (74, 76, 80), (128, 82, 168))
STYLES["steel"] = ("Metal", (52, 55, 62), (40, 86, 156))
STYLES["hull"] = ("Metal", (176, 104, 66), (176, 104, 66))
cut("keys = [(parts", "keep = [i")
cut("keep = [i", "if len(sys.argv) > 1:")

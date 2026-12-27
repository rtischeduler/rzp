#!/usr/bin/env python3
# Rebuilds the sawed-off shotgun view model; shares the meshing and painting helpers of remodel_db.py
import base64, re, subprocess, sys
import numpy as np
import zstandard
from PIL import Image

PATH = "scripts/ReplicatedStorage/Weapons/Data/v_sawnoff.lua"
SOURCE_REV = "6c8f2cc"
source = subprocess.check_output(["git", "show", f"{SOURCE_REV}:{PATH}"]).decode()
db = open("tools/remodel_db.py").read().replace("for i in range(2))", "for i in range(1))")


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
hand_ids = {ids[i] for i in (0, 1, 11)}
BODY, BARREL, FORE, SHELL_R, SHELL_L = range(5)
motion = [poses(members[i]) for i in (2, 3, 9, 5, 6)]
verts, parts, tris, uvs = [], [], [], []
SIZE = 256
cut("REGION = {", "stock = [")
CY = -5.9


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


# sawed-off pistol grip with flared butt and steel cap
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (-2.3, 1.25, -7.7, -10.0, 2.6), (-0.8, 1.35, -7.2, -9.9, 2.5), (1.4, 1.1, -6.5, -9.0, 2.3),
    (3.4, 1.05, -5.9, -8.5, 2.3), (5.2, 1.25, -5.3, -8.6, 2.4), (7.6, 1.55, -4.9, -8.8, 2.8),
    (9.8, 1.9, -4.5, -8.5, 3.2))], "wood", n=20, ends=("wood", "wood"))
box(BODY, -2.75, -2.3, 1.32, -7.6, -10.05, "steel", power=3)
# action: rounded receiver, water table, side plates and screws
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (9.6, 2.05, -4.4, -8.5, 3.2), (10.8, 2.45, -3.85, -8.45, 4.2), (13.3, 2.5, -3.75, -8.3, 5))], "case", n=20)
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (13.3, 2.4, -6.25, -8.3, 4), (18.6, 2.2, -6.25, -8.0, 3.5), (20.2, 1.6, -6.4, -7.5, 2.5))], "case", n=18)
for side in (-1, 1):
    box(BODY, 8.6, 12.6, 0.1, -5.5, -7.7, "steel", y=CY + side * 2.3, power=3)
    for x, z, r in ((9.4, -6.6, 0.26), (11.8, -5.0, 0.36), (12.2, -7.3, 0.3), (18.4, -7.2, 0.5)):
        disc(BODY, (x, CY + side * 2.42, z), r, 0.14, side, "steel", n=10)
    # exposed hammers
    y = CY + side * 1.55
    sweep(BODY, [(11.3, y, -4.5), (10.8, y, -3.6), (10.1, y, -3.0), (9.3, y, -2.95), (8.7, y, -3.2)],
          [0.5, 0.42, 0.32, 0.22, 0.16], "steel", n=8, width=0.28)
    sweep(BODY, [(12.3, CY + side * 1.3, -4.0), (13.15, CY + side * 1.3, -3.75)], 0.3, "steel", n=8)
# top lever, tang, trigger guard and twin triggers
sweep(BODY, [(12.4, CY, -3.65), (11.0, CY, -3.55), (9.2, CY, -4.1), (7.4, CY, -4.7), (6.0, CY, -5.1)],
      [0.2, 0.17, 0.15, 0.2, 0.16], "steel", n=10, width=0.34)
sweep(BODY, [(5.0, CY, -8.55), (5.9, CY, -9.9), (7.4, CY, -10.8), (9.2, CY, -10.85), (10.6, CY, -10.0),
             (11.1, CY, -8.5)], 0.17, "steel", n=8, width=0.42)
for x, side in ((9.0, -1), (7.5, 1)):
    sweep(BODY, [(x, CY + side * 0.22, -8.4), (x, CY + side * 0.22, -9.3), (x - 0.25, CY + side * 0.22, -10.0),
                 (x - 0.6, CY + side * 0.22, -10.4)], [0.25, 0.22, 0.18, 0.12], "case", n=8, width=0.16)
# short barrels with breech faces, open bores, top rib and bead
for side in (-1, 1):
    y = CY + side * 1.3
    tube(BARREL, [(13.45, 1.28), (19.0, 1.28), (21.5, 1.18), (44.0, 1.12)], -4.85, "steel", n=18, y=y, ends=False)
    tube(BARREL, [(44.0, 1.12), (44.0, 0.86)], -4.85, "edge", n=18, y=y, ends=False)
    tube(BARREL, [(44.0, 0.86), (39.0, 0.86)], -4.85, "dark", n=18, y=y, ends=False)
    cap(BARREL, ring(39.0, y, -4.85, 0.86, 0.86, 18), "dark", True)
    tube(BARREL, [(13.45, 0.96), (13.45, 1.28)], -4.85, "edge", n=18, y=y, ends=False)
    tube(BARREL, [(20.0, 0.93), (13.45, 0.96)], -4.85, "dark", n=18, y=y, ends=False)
    cap(BARREL, ring(20.0, y, -4.85, 0.93, 0.93, 18), "dark", False)
box(BARREL, 13.5, 43.9, 0.55, -3.55, -4.0, "steel", power=4)
box(BARREL, 20.0, 43.7, 0.42, -5.4, -6.0, "steel", power=4)
tube(BARREL, [(42.5, 0.1), (42.8, 0.32), (43.2, 0.32), (43.5, 0.1)], -3.35, "brass", n=10)
# wooden forend with grip grooves, iron and latch
fore = [(16.9, 2.0, -5.6, -7.9), (18.0, 2.35, -5.5, -8.2), (22.0, 2.4, -5.5, -8.1)]
for x in (25.0, 27.4, 29.8, 32.2):
    fore += [(x - 0.35, 2.3, -5.5, -7.95), (x, 2.05, -5.55, -7.65), (x + 0.35, 2.25, -5.5, -7.9)]
fore += [(36.5, 1.9, -5.55, -7.35), (39.2, 1.45, -5.6, -6.9), (40.3, 0.8, -5.65, -6.45)]
loft(FORE, [(x, CY, h, t, b, 2.6) for x, h, t, b in fore], "wood", n=18, ends=("wood", "wood"))
box(FORE, 16.5, 16.95, 1.9, -5.55, -7.85, "steel", power=3)
box(FORE, 21.0, 27.0, 0.5, -7.9, -8.3, "steel", power=4)
# shells
for part, side in ((SHELL_R, -1), (SHELL_L, 1)):
    y = CY + side * 1.3
    tube(part, [(13.47, 0.93), (13.75, 0.93), (13.75, 0.86), (15.2, 0.86)], -4.85, "brass", n=14, y=y)
    tube(part, [(15.2, 0.83), (17.8, 0.83), (18.2, 0.68)], -4.85, "hull", n=14, y=y)
    cap(part, ring(13.45, y, -4.85, 0.32, 0.32, 10), "primer", False)

for name, end in (("def paint(variant):", "STYLES = {"), ("STYLES = {", "keep = [i")):
    cut(name, end)
STYLES["wood"] = ("Wood", (104, 58, 32), (74, 36, 80))
STYLES["case"] = ("Metal", (74, 76, 80), (128, 82, 168))
STYLES["steel"] = ("Metal", (52, 55, 62), (40, 86, 156))
STYLES["hull"] = ("Metal", (176, 104, 66), (176, 104, 66))
STYLES["hull"] = ("Plastic", (150, 28, 24), (150, 28, 24))
cut("keys = [(parts", "keep = [i")
cut("keep = [i", "if len(sys.argv) > 1:")

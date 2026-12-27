#!/usr/bin/env python3
# Rebuilds the M1A1 Thompson view model; shares the meshing and painting helpers of remodel_db.py
import base64, re, subprocess, sys
import numpy as np
import zstandard
from PIL import Image

PATH = "scripts/ReplicatedStorage/Weapons/Data/v_thomp.lua"
SOURCE_REV = "62d1f8b"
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
hand_ids = {ids[0], ids[1], ids[8], ids[12]}
BODY, MAG, BOLT = range(3)
motion = [poses(members[2]), poses(members[9]), poses(members[11])]

verts, parts, tris, uvs = [], [], [], []
SIZE = 256
cut("REGION = {", "stock = [")
CY = -6.25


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


# receiver: rounded top, flat sides, stepped rear
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (9.6, 1.15, -5.3, -7.7, 3.0), (10.4, 1.45, -4.85, -7.85, 3.5), (34.4, 1.45, -4.85, -7.85, 3.5),
    (35.2, 1.4, -4.95, -7.6, 3.0), (36.8, 1.05, -4.9, -6.9, 2.5))], "case", n=18)
box(BODY, 10.6, 34.0, 1.52, -6.55, -6.8, "steel")
# ejection port, bolt face, charging handle slot (right side)
box(BODY, 21.5, 27.0, 0.08, -5.15, -6.35, "dark", y=CY - 1.44)
box(BODY, 22.0, 24.6, 0.12, -5.35, -6.15, "steel", y=CY - 1.46)
box(BODY, 24.8, 33.5, 0.06, -5.7, -6.02, "dark", y=CY - 1.46)
tube(BOLT, [(27.45, 0.18), (28.15, 0.18)], -5.85, "steel", n=8, y=CY - 1.5)
sweep(BOLT, [(27.8, CY - 1.45, -5.85), (27.8, CY - 2.25, -5.85)], 0.24, "steel", n=10)
sweep(BOLT, [(27.8, CY - 2.15, -5.85), (27.8, CY - 2.35, -5.85), (27.8, CY - 2.65, -5.85)], [0.34, 0.52, 0.42], "case", n=12)
# barrel, barrel collar with rings, muzzle
tube(BODY, [(36.6, 1.05), (37.6, 1.05), (37.6, 0.85), (38.1, 0.98), (38.5, 0.82), (38.9, 0.98), (39.3, 0.82),
            (39.7, 0.95), (40.2, 0.72), (55.6, 0.62), (55.6, 0.72), (57.0, 0.72)], -5.7, "steel", ends=False)
tube(BODY, [(57.0, 0.72), (57.0, 0.4)], -5.7, "edge", ends=False)
tube(BODY, [(57.0, 0.4), (54.5, 0.4)], -5.7, "dark", ends=False)
cap(BODY, ring(54.5, CY, -5.7, 0.4, 0.4, 18), "dark", True)
# front sight: band, ramp and blade
tube(BODY, [(55.45, 0.82), (56.6, 0.82)], -5.7, "case")
column(BODY, [(-3.55, 56.05, 0.18, 0.1, 6), (-4.4, 56.0, 0.3, 0.14, 6), (-5.0, 56.0, 0.55, 0.28, 5)], "steel", n=10)
# rear sight: base, protective ears, aperture leaf
box(BODY, 11.8, 16.5, 0.95, -4.55, -4.95, "steel")
for side in (-1, 1):
    y = CY + side * 0.78
    sweep(BODY, [(12.0, y, -4.6), (12.9, y, -3.45), (13.9, y, -3.1), (15.0, y, -3.7), (16.3, y, -4.65)],
          [0.22, 0.24, 0.2, 0.2, 0.14], "case", n=8, width=0.16)
    box(BODY, 13.3, 13.65, 0.17, -3.7, -4.65, "steel", y=CY + side * 0.3)
box(BODY, 13.3, 13.65, 0.45, -3.35, -3.72, "steel")
box(BODY, 13.3, 13.65, 0.45, -4.3, -4.65, "steel")

# lower frame, magazine well, trigger and guard
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (11.0, 1.0, -7.75, -8.6, 5), (12.0, 1.25, -7.75, -8.95, 6), (29.0, 1.25, -7.75, -8.95, 6),
    (29.7, 1.2, -7.75, -9.3, 6))], "case", n=20)
for side in (-1, 1):
    box(BODY, 29.45, 33.55, 0.18, -7.6, -9.3, "case", y=CY + side * 1.2)
box(BODY, 33.3, 34.3, 1.3, -7.7, -8.9, "case")
sweep(BODY, [(23.4, CY, -8.85), (23.9, CY, -10.6), (24.9, CY, -11.5), (26.6, CY, -11.7), (28.1, CY, -11.1),
             (28.8, CY, -10.0), (28.9, CY, -8.85)], 0.17, "steel", n=8, width=0.42)
sweep(BODY, [(25.9, CY, -8.8), (25.75, CY, -9.7), (26.0, CY, -10.45), (26.55, CY, -10.9)],
      [0.3, 0.25, 0.2, 0.14], "steel", n=8, width=0.18)
# selector, safety, pins and screws on both sides
for side in (-1, 1):
    for x, z, r, lift in ((13.0, -8.3, 0.36, 1.25), (28.0, -8.35, 0.36, 1.25), (15.8, -7.35, 0.28, 1.48),
                          (31.5, -7.25, 0.28, 1.48), (21.5, -8.35, 0.26, 1.25)):
        disc(BODY, (x, CY + side * lift, z), r, 0.16, side, "steel", n=10)
    for x, z, tip in ((19.6, -8.3, 17.7), (23.4, -8.35, 21.9)):
        disc(BODY, (x, CY + side * 1.3, z), 0.48, 0.2, side, "case", n=12, slot=False)
        sweep(BODY, [(x, CY + side * 1.45, z), (tip, CY + side * 1.5, z + 0.15)], [0.22, 0.14], "steel", n=8, width=0.12)

# wooden pistol grip with steel cap screws
column(BODY, [(-8.85, 22.4, 2.7, 1.05, 4), (-10.0, 21.9, 2.15, 1.1, 3), (-11.6, 21.4, 1.85, 1.12, 2.8),
              (-13.6, 20.7, 1.85, 1.18, 2.8), (-15.6, 20.0, 1.95, 1.2, 2.8), (-17.2, 19.4, 2.05, 1.15, 3),
              (-17.9, 19.2, 1.8, 0.9, 3)], "wood")
for side in (-1, 1):
    disc(BODY, (21.0, CY + side * 1.12, -12.6), 0.42, 0.14, side, "steel", n=10)

# buttstock with wrist, comb, butt plate and sling swivel
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (6.0, 1.3, -8.2, -15.3, 3.0), (7.5, 1.42, -8.1, -14.2, 2.8), (9.5, 1.3, -8.15, -12.6, 2.6),
    (11.0, 1.05, -8.2, -10.9, 2.4), (12.6, 0.95, -8.4, -10.3, 2.4), (14.5, 0.98, -8.7, -10.2, 2.8),
    (16.0, 1.05, -8.8, -9.9, 3.5))], "wood", n=16, ends=("wood", "wood"))
box(BODY, 5.45, 6.0, 1.36, -8.05, -15.45, "steel", power=3)
box(BODY, 10.0, 13.2, 0.75, -7.75, -8.5, "case")
sweep(BODY, [(8.2, CY, -13.4), (8.2, CY, -14.3), (9.0, CY, -14.5), (9.7, CY, -13.9), (9.6, CY, -12.5)],
      0.14, "steel", n=8)

# horizontal foregrip with finger grooves, iron bands and swivel
fore = [(37.3, 1.15, -6.1, -8.1), (38.4, 1.38, -5.95, -8.75), (40.6, 1.45, -5.95, -9.05)]
for x in (42.4, 44.6, 46.8, 49.0):
    fore += [(x - 0.35, 1.44, -5.95, -9.0), (x, 1.3, -5.95, -8.65), (x + 0.35, 1.44, -5.95, -9.0)]
fore += [(51.6, 1.4, -5.95, -8.85), (53.0, 1.2, -6.0, -8.4), (53.6, 0.85, -6.05, -7.8)]
loft(BODY, [(x, CY, h, t, b, 2.8) for x, h, t, b in fore], "wood", n=16, ends=("wood", "wood"))
box(BODY, 36.7, 37.4, 1.25, -5.6, -8.2, "steel", power=3)
box(BODY, 50.0, 50.7, 1.55, -5.55, -9.15, "steel", power=2.8)
sweep(BODY, [(49.9, CY, -9.1), (49.9, CY, -10.0), (50.4, CY, -10.25), (50.9, CY, -10.0), (50.9, CY, -9.1)],
      0.13, "steel", n=8)

# stick magazine: body, side ribs, floor plate, feed lips and the top round
column(MAG, [(-6.9, 31.5, 1.65, 0.78, 10), (-19.4, 31.5, 1.65, 0.78, 10)], "steel", n=20)
for side in (-1, 1):
    for x in (30.6, 32.4):
        column(MAG, [(-9.6, x, 0.22, 0.12, 4), (-18.8, x, 0.22, 0.12, 4)], "case", n=8, y=CY + side * 0.8)
    box(MAG, 30.2, 32.8, 0.14, -6.4, -6.95, "steel", y=CY + side * 0.6)
    for z in (-11.5, -14.0, -16.5):
        disc(MAG, (31.5, CY + side * 0.77, z), 0.24, 0.05, side, "dark", n=6, slot=False)
column(MAG, [(-19.4, 31.5, 1.92, 0.98, 8), (-20.0, 31.5, 1.92, 0.98, 8)], "case", n=20)
tube(MAG, [(30.2, 0.45), (32.0, 0.45)], -6.55, "brass", n=12)
tube(MAG, [(32.0, 0.43), (32.6, 0.3), (32.9, 0.08)], -6.55, "hull", n=12)

for name, end in (("def paint(variant):", "STYLES = {"), ("STYLES = {", "keep = [i")):
    cut(name, end)
STYLES["wood"] = ("Wood", (104, 58, 32), (74, 36, 80))
STYLES["case"] = ("Metal", (74, 76, 80), (128, 82, 168))
STYLES["steel"] = ("Metal", (52, 55, 62), (40, 86, 156))
STYLES["hull"] = ("Metal", (176, 104, 66), (176, 104, 66))
cut("keys = [(parts", "keep = [i")
cut("keep = [i", "if len(sys.argv) > 1:")

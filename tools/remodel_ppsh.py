#!/usr/bin/env python3
# Rebuilds the PPSh-41 view model; shares the meshing and painting helpers of remodel_db.py
import base64, re, subprocess, sys
import numpy as np
import zstandard
from PIL import Image

PATH = "scripts/ReplicatedStorage/Weapons/Data/v_ppsh.lua"
SOURCE_REV = "55a5b8e"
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
motion = [poses(np.concatenate([members[0], members[5]])), poses(members[4]), poses(members[17])]

verts, parts, tris, uvs = [], [], [], []
SIZE = 256
cut("REGION = {", "stock = [")
CY = -7.5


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




loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (12.0, 0.95, -4.9, -7.6, 2.5), (13.4, 1.25, -4.2, -7.6, 3.0), (34.6, 1.3, -4.1, -7.6, 3.0), (36.4, 1.42, -4.05, -7.55, 3.0))],
    "case", n=20)
loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (24.6, 1.3, -7.3, -9.7, 5), (32.0, 1.35, -7.3, -9.9, 5), (33.6, 1.3, -7.3, -9.2, 4), (36.0, 1.2, -7.3, -7.9, 3))], "case", n=16)
box(BODY, 24.0, 31.0, 0.08, -4.9, -6.1, "dark", y=CY - 1.29)
box(BODY, 14.0, 24.0, 0.06, -5.0, -5.5, "dark", y=CY - 1.29)
for side in (-1, 1):
    box(BODY, 13.6, 35.8, 0.07, -7.35, -7.65, "steel", y=CY + side * 1.3)
    for x, z in ((14.6, -6.4), (26.5, -8.7), (34.0, -6.6)):
        disc(BODY, (x, CY + side * 1.34, z), 0.34, 0.16, side, "steel", n=10)

sweep(BOLT, [(18.1, CY - 1.2, -4.9), (18.1, CY - 2.7, -4.9)], 0.25, "steel", n=10)
sweep(BOLT, [(18.1, CY - 2.5, -4.9), (18.1, CY - 2.85, -4.9), (18.1, CY - 3.2, -4.9)], [0.4, 0.55, 0.4], "case", n=12)


def shell(x0, x1, start, end, count):
    angles = np.linspace(start, end, count)
    for half, tall, flip in ((1.45, 1.75, False), (1.25, 1.55, True)):
        rings = [[np.array([x, CY + half * np.sign(np.cos(a)) * abs(np.cos(a)) ** (2 / 3),
                            -5.75 + tall * np.sign(np.sin(a)) * abs(np.sin(a)) ** (2 / 3)]) for a in angles] for x in (x0, x1)]
        grid(BODY, rings, "case", [0, 1], closed=False, flip=flip)


x = 36.4
shell(x, 38.6, 0, 2 * np.pi, 25)
x = 38.6
while x < 54.0:
    shell(x, x + 3.9, 0.17 * np.pi, 0.83 * np.pi, 9)
    shell(x, x + 3.9, 1.17 * np.pi, 1.83 * np.pi, 9)
    shell(x + 3.9, x + 5.0, 0, 2 * np.pi, 25)
    x += 5.0
shell(x, 57.6, 0, 2 * np.pi, 25)
for x0 in (40.0, 45.0, 50.0):
    box(BODY, x0, x0 + 2.4, 0.4, -3.97, -4.06, "dark")
back = ring(57.6, CY, -5.75, 1.45, 1.75, 24, 3)
front = [np.array([58.4 + 1.3 * (p[2] + 7.5) / 3.5, p[1], p[2]]) for p in back]
grid(BODY, [back, front], "case", [0, 1])
cap_any(BODY, front, "steel", np.array([1.0, 0, -0.35]))
disc_ring = [np.array([58.4 + 1.3 * (p[2] + 7.5) / 3.5 + 0.06, p[1], p[2]]) for p in ring(0, CY, -5.55, 0.55, 0.55, 14)]
cap_any(BODY, disc_ring, "dark", np.array([1.0, 0, -0.35]))
tube(BODY, [(34.0, 0.62), (58.0, 0.55)], -5.55, "steel", n=14)

box(BODY, 18.4, 22.8, 1.15, -4.0, -4.5, "case")
for side in (-1, 1):
    sweep(BODY, [(18.6, CY + side, -4.6), (19.4, CY + side, -3.5), (20.5, CY + side, -3.0), (21.6, CY + side, -3.5), (22.6, CY + side, -4.6)],
          [0.2, 0.24, 0.2, 0.2, 0.16], "case", n=8, width=0.16)
    box(BODY, 20.2, 20.8, 0.27, -3.0, -4.2, "steel", y=CY + side * 0.45)
box(BODY, 20.2, 20.8, 0.72, -3.5, -4.2, "steel")
box(BODY, 51.0, 55.4, 0.9, -3.9, -4.45, "case")
box(BODY, 53.0, 53.3, 0.18, -3.0, -4.2, "steel")
angles = np.linspace(0, 2 * np.pi, 21)
for radius, flip in ((1.28, False), (1.05, True)):
    rings = [[np.array([x, CY + radius * np.cos(a), -2.95 + radius * np.sin(a)]) for a in angles] for x in (52.2, 54.0)]
    grid(BODY, rings, "case", [0, 1], closed=False, flip=flip)

loft(BODY, [(x, CY, h, t, b, p) for x, h, t, b, p in (
    (-6.0, 1.3, -8.8, -13.2, 3.0), (-3.8, 1.5, -8.7, -15.6, 3.0), (0.0, 1.45, -8.5, -15.3, 2.8), (3.8, 1.35, -8.3, -15.0, 2.8),
    (6.2, 1.2, -8.3, -14.6, 2.6), (7.8, 1.05, -8.3, -13.0, 2.4), (9.4, 1.0, -8.2, -11.8, 2.4), (11.0, 1.15, -6.6, -10.7, 2.8),
    (12.2, 1.5, -6.0, -10.2, 3.5), (24.0, 1.6, -7.4, -10.1, 4.0), (25.4, 1.45, -7.5, -9.6, 3.5))], "wood", n=22, ends=("wood", "wood"))
box(BODY, -6.5, -5.95, 1.36, -8.75, -13.3, "steel", power=3)
for side in (-1, 1):
    disc(BODY, (0.5, CY + side * 1.45, -12.2), 0.5, 0.14, side, "steel", n=10)

sweep(BODY, [(13.8, CY, -10.0), (13.9, CY, -11.6), (14.8, CY, -12.6), (19.0, CY, -12.7), (20.4, CY, -11.8), (21.0, CY, -10.0)],
      0.18, "steel", n=8, width=0.45)
sweep(BODY, [(16.2, CY, -10.0), (16.0, CY, -10.9), (16.2, CY, -11.6), (16.8, CY, -12.0)], [0.3, 0.25, 0.2, 0.14], "steel", n=8, width=0.18)

box(MAG, 28.2, 32.1, 1.15, -6.3, -9.4, "steel", power=5)
tube(MAG, [(28.4, 5.9), (28.8, 6.5), (29.1, 6.5), (29.3, 6.25), (31.0, 6.25), (31.2, 6.5), (31.5, 6.5), (31.9, 5.9)], -12.9, "steel", n=32)
for x0, x1 in ((28.2, 28.4), (31.9, 32.1)):
    tube(MAG, [(x0, 4.6), (x1, 4.6)], -12.9, "case", n=32)
    tube(MAG, [(x0 - 0.15, 1.2), (x1 + 0.15, 1.2)], -12.9, "steel", n=16)
    for a in np.linspace(0, 2 * np.pi, 6, endpoint=False):
        tube(MAG, [(x0 - 0.08, 0.42), (x1 + 0.08, 0.42)], -12.9 + 3.0 * np.sin(a), "dark", n=10, y=CY + 3.0 * np.cos(a))

for name, end in (("def paint(variant):", "STYLES = {"), ("STYLES = {", "keep = [i")):
    cut(name, end)
STYLES["wood"] = ("Wood", (112, 66, 32), (74, 36, 80))
STYLES["checker"] = ("Wood", (78, 44, 22), (50, 24, 58))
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

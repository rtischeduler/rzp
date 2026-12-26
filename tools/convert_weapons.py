#!/usr/bin/env python3
"""Converts nzp-team/assets weapon .mdl files into ModuleScripts.
Usage: convert_weapons.py <assets repo> <quakec repo> <output Weapons/Data dir>
Assets are CC BY-SA 4.0, (C) NZ:P Team."""
import base64, glob, os, re, struct, sys
import zstandard
from PIL import Image
from mdl import parse

assets, quakec, out = sys.argv[1:4]
SKIP = {"ray", "ray2", "tesla", "monkey"}  # Call of Duty designs
models = os.path.join(assets, "common/models/weapons")
palette = open(os.path.join(assets, "common/gfx/palette.lmp"), "rb").read()[:768]
qc = open(os.path.join(quakec, "source/shared/weapon_stats.qc"), encoding="latin1").read()


def body(start):
    i = qc.index(start)
    return re.sub(r"//[^\n]*|/\*.*?\*/", "", qc[i : qc.index("\n};", i)], flags=re.S)


# W_ name -> viewmodel file
viewmodel, weapons, closed = {}, [], False
for token in re.finditer(r"case\s+(W_\w+)\s*:|return\b([^;]*);", body("GetWeaponModel =")):
    if token[1]:
        weapons = ([] if closed else weapons) + [token[1]]
        closed = False
    else:
        found = re.findall(r"models/weapons/\w+/(v_\w+)\.mdl", token[2])
        for w in weapons:
            if found:
                viewmodel.setdefault(w, found[-1])  # first function wins
        closed = True

# viewmodel -> {ANIM_NAME: frame}
frames, weapons, anims, fresh = {}, [], [], True
for token in re.finditer(r"case\s+(\w+)\s*:|return\b([^;]*);|\b(break)\s*;", body("WepDef_LookupFrame =")):
    label = token[1]
    if label and label.startswith("W_"):
        weapons = ([] if fresh else weapons) + [label]
        fresh, anims = False, []
    elif label:
        anims.append(label)
    elif token[3]:
        fresh, anims = True, []
    else:
        value = token[2].strip()
        if value.isdigit():
            for w in weapons:
                table = frames.setdefault(viewmodel.get(w), {})
                for a in anims:
                    table.setdefault(a, int(value))
        anims = []


def blob(data):
    return base64.b64encode(zstandard.ZstdCompressor(level=19).compress(data)).decode()


def skin(path, m, index):
    pcx = f"{path}_{index}.pcx"
    if os.path.exists(pcx):
        image = Image.open(pcx)
        if image.mode != "P":
            image = image.convert("RGB").quantize(256)
        pal = bytes(image.getpalette()[:768]).ljust(768, b"\0")
        return image.width, image.height, pal + image.tobytes()
    return m["w"], m["h"], palette + m["skins"][index]


names = []
for path in sorted(glob.glob(f"{models}/*/*.mdl")):
    folder, name = path.split(os.sep)[-2], os.path.basename(path)[:-4]
    if folder in SKIP or not name.startswith(("v_", "g_")):
        continue
    m = parse(path)
    tris, uvs = bytearray(), bytearray()
    for front, *corners in m["tris"]:
        # Quake winds clockwise, Roblox counter-clockwise
        for v in (corners[0], corners[2], corners[1]):
            tris += struct.pack("<H", v)
            seam, s, t = m["st"][v]
            if seam and not front:
                s += m["w"] // 2
            uvs += struct.pack("<HH", round((s + 0.5) / m["w"] * 65535), round((t + 0.5) / m["h"] * 65535))
    verts = b"".join(bytes(b for i, b in enumerate(data) if i % 4 != 3) for _, data in m["frames"])
    # store each frame as its difference from the one before (compresses far better)
    step = m["nv"] * 3
    verts = verts[:step] + bytes((verts[i] - verts[i - step]) & 255 for i in range(step, len(verts)))
    skins = ",".join('{w=%d,h=%d,data="%s"}' % (w, h, blob(d)) for w, h, d in (skin(path, m, i) for i in range(len(m["skins"]))))
    anim = ",".join(f"{k}={v}" for k, v in sorted(frames.get(name, {}).items()) if v < len(m["frames"]))
    source = (
        f"-- {name}: converted from nzp-team/assets, CC BY-SA 4.0 (C) NZ:P Team\n"
        "return {vertices=%d,frames=%d,triangles=%d,\n" % (m["nv"], len(m["frames"]), len(m["tris"]))
        + "scale={%r,%r,%r},origin={%r,%r,%r},\n" % (*m["scale"], *m["origin"])
        + f'positions="{blob(verts)}",\nindices="{blob(bytes(tris))}",\nuvs="{blob(bytes(uvs))}",\n'
        + f"skins={{{skins}}},\nanims={{{anim}}}}}\n"
    )
    assert len(source) < 190_000, (name, len(source))
    open(f"{out}/{name}.lua", "w").write(source)
    names.append((name, len(source), len(anim.split(",")) if anim else 0))
print(len(names), "models,", sum(n[1] for n in names), "bytes, largest", max(n[1] for n in names))
print("no anim table:", [n for n, _, a in names if a == 0 and n.startswith("v_")])

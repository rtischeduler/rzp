import json, re
import numpy as np

path = "scripts/ReplicatedStorage/Weapons/Data/v_db.lua"
s = open(path).read()
expected = json.load(open("tools/upload/expected.json"))
result = {m["name"]: m for m in json.load(open("tools/upload/result.json"))}
found = [result[f"g{i}"] for i in range(len(expected))]
want = np.array([e[0] for e in expected])
got = np.array([m["cframe"][:3] for m in found])
a, b = want - want.mean(0), got - got.mean(0)
u, _, vt = np.linalg.svd(a.T @ b)
turn = (u @ np.diag([1, 1, np.sign(np.linalg.det(u @ vt))]) @ vt).T
scale = np.linalg.norm(b) / np.linalg.norm(a)
error = np.abs(b / scale - a @ turn.T).max()
print("import scale", scale, "position error", error, "rotation", turn.round(2).tolist())
assert error < 0.6, "imported parts do not match the model"
entries = []
for (center, extent), m in zip(expected, found):
    local = np.array(m["cframe"][3:]).reshape(3, 3)
    rot = turn.T @ local
    size = np.abs(rot).T @ np.array(extent)
    imported = np.array(m["size"]) / scale
    assert np.abs(imported - size).max() < 0.6, (m["name"], imported.tolist(), size.tolist())
    entries.append((m["id"], size, rot))
index = iter(entries)


def add(match):
    mesh, size, rot = next(index)
    return '%smesh="%s",size={%s},rot={%s},' % (
        match[0], mesh, ",".join("%.4f" % v for v in size), ",".join("%.5f" % v for v in rot.ravel()))


s = re.sub(r'\{part=\d+,first=\d+,count=\d+,(?:mesh="[^"]*",size=\{[^}]*\},rot=\{[^}]*\},)?',
           lambda m: add([re.match(r"\{part=\d+,first=\d+,count=\d+,", m[0])[0]]), s)
s = re.sub(r"uploaded=true,", "", s).replace("rigid={", "rigid={uploaded=true,", 1)
open(path, "w").write(s)

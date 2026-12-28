import json, re
import numpy as np

expected = json.load(open("tools/upload/expected_casings.json"))
result = {m["name"]: m for m in json.load(open("tools/upload/result_casings.json"))}
found = [result[f"g{i}"] for i in range(len(expected))]
want = np.array([e[0] for e in expected])
got = np.array([m["cframe"][:3] for m in found])
a, b = want - want.mean(0), got - got.mean(0)
u, _, vt = np.linalg.svd(a.T @ b)
turn = (u @ np.diag([1, 1, np.sign(np.linalg.det(u @ vt))]) @ vt).T
scale = np.linalg.norm(b) / np.linalg.norm(a)
assert np.abs(b / scale - a @ turn.T).max() < 0.2
rows = []
for (_, extent), m in zip(expected, found):
    rot = turn.T @ np.array(m["cframe"][3:]).reshape(3, 3)
    size = np.abs(rot).T @ np.array(extent)
    assert np.abs(np.array(m["size"]) / scale - size).max() < 0.2
    rows.append('\t{ mesh = "%s", size = Vector3.new(%s), rot = CFrame.new(0, 0, 0, %s) },' % (
        m["id"], ", ".join("%.4f" % v for v in size), ", ".join("%.5f" % v for v in rot.ravel())))
path = "scripts/ReplicatedStorage/Casings.lua"
text = open(path).read()
text = re.sub(r"local MESHES = \{.*?\n?\}\n", lambda _: "local MESHES = {\n" + "\n".join(rows) + "\n}\n", text, count=1, flags=re.S)
open(path, "w").write(text)

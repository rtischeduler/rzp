import base64, json, re, struct, sys
import numpy as np
import zstandard

name, source = sys.argv[1:3] if len(sys.argv) > 2 else ("v_db", "scripts/ReplicatedStorage/Weapons/Data/v_db.lua")
s = open(source).read()


def un(t):
    return zstandard.ZstdDecompressor().decompress(base64.b64decode(t), max_output_size=1 << 24)


block = s[s.index("rigid={"):s.index("\nanims=")]
get = lambda k: un(re.search(k + r'="([^"]+)"', block)[1])
points = np.frombuffer(get("points"), "<f4").reshape(-1, 3)
points = np.stack([-points[:, 1], points[:, 2], -points[:, 0]], 1)
nv = int(re.search(r"vertices=(\d+)", s)[1])
total = int(re.search(r"triangles=(\d+)", s)[1])
rigid_total = int(re.search(r"count=\d+,parts=\d+,triangles=(\d+)", block)[1])
indices = np.frombuffer(un(re.search(r'indices="([^"]+)"', s)[1]), "<u2").reshape(total, 3).astype(int)
groups = [(int(p), int(f), int(c)) for p, f, c in re.findall(r"\{part=(\d+),first=(\d+),count=(\d+),", block)]

expected, chunks, views, accessors, meshes, nodes = [], [], [], [], [], []


def store(array, kind, target, component):
    offset = sum(len(c) for c in chunks)
    raw = array.tobytes()
    chunks.append(raw + b"\0" * (-len(raw) % 4))
    views.append({"buffer": 0, "byteOffset": offset, "byteLength": len(raw), "target": target})
    entry = {"bufferView": len(views) - 1, "componentType": component, "count": len(array), "type": kind}
    if kind == "VEC3":
        entry["min"], entry["max"] = array.min(0).tolist(), array.max(0).tolist()
    accessors.append(entry)
    return len(accessors) - 1


for g, (part, first, count) in enumerate(groups):
    tris = indices[total - rigid_total + first:total - rigid_total + first + count] - nv
    used, local = np.unique(tris, return_inverse=True)
    local = local.reshape(-1, 3)
    p = points[used]
    low, high = p.min(0), p.max(0)
    center = (low + high) / 2
    p = p - center
    expected.append((center.tolist(), (high - low).tolist()))
    normals = np.zeros_like(p)
    face = np.cross(p[local[:, 1]] - p[local[:, 0]], p[local[:, 2]] - p[local[:, 0]])
    for c in range(3):
        np.add.at(normals, local[:, c], face)
    normals /= np.maximum(np.linalg.norm(normals, axis=1), 1e-9)[:, None]
    position = store(p.astype("<f4"), "VEC3", 34962, 5126)
    normal = store(normals.astype("<f4"), "VEC3", 34962, 5126)
    index = store(local.ravel().astype("<u2"), "SCALAR", 34963, 5123)
    meshes.append({"name": f"g{g}", "primitives": [{"attributes": {"POSITION": position, "NORMAL": normal}, "indices": index}]})
    nodes.append({"name": f"g{g}", "mesh": g, "translation": center.tolist()})

binary = b"".join(chunks)
document = json.dumps({
    "asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}],
    "nodes": nodes, "meshes": meshes, "accessors": accessors, "bufferViews": views,
    "buffers": [{"byteLength": len(binary)}],
}).encode()
document += b" " * (-len(document) % 4)
with open(f"tools/upload/{name}.glb", "wb") as f:
    f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(document) + len(binary)))
    f.write(struct.pack("<I4s", len(document), b"JSON") + document)
    f.write(struct.pack("<I4s", len(binary), b"BIN\0") + binary)
json.dump(expected, open(f"tools/upload/expected_{name}.json", "w"))
print(len(groups), "meshes")

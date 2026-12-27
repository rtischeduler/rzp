import base64, re
import numpy as np
import zstandard

s = open("scripts/ReplicatedStorage/Weapons/Data/v_db.lua").read()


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

expected, geometries, models, links = [], [], [], []
for g, (part, first, count) in enumerate(groups):
    tris = indices[total - rigid_total + first:total - rigid_total + first + count] - nv
    used, local = np.unique(tris, return_inverse=True)
    local = local.reshape(-1, 3)
    p = points[used]
    low, high = p.min(0), p.max(0)
    p = p - (low + high) / 2
    expected.append((((low + high) / 2).tolist(), (high - low).tolist()))
    normals = np.zeros_like(p)
    face = np.cross(p[local[:, 1]] - p[local[:, 0]], p[local[:, 2]] - p[local[:, 0]])
    for c in range(3):
        np.add.at(normals, local[:, c], face)
    normals /= np.maximum(np.linalg.norm(normals, axis=1), 1e-9)[:, None]
    world = p + (low + high) / 2
    polygon = local.copy()
    polygon[:, 2] = -polygon[:, 2] - 1
    numbers = lambda a: ",".join("%.5f" % v for v in a.ravel())
    geometries.append(f'''Geometry: {1000 + g}, "Geometry::g{g}", "Mesh" {{
Vertices: *{p.size} {{ a: {numbers(p)} }}
PolygonVertexIndex: *{polygon.size} {{ a: {",".join(map(str, polygon.ravel()))} }}
GeometryVersion: 124
LayerElementNormal: 0 {{
Version: 101
Name: ""
MappingInformationType: "ByPolygonVertex"
ReferenceInformationType: "Direct"
Normals: *{local.size * 3} {{ a: {numbers(normals[local.ravel()])} }}
}}
Layer: 0 {{
Version: 100
LayerElement: {{
Type: "LayerElementNormal"
TypedIndex: 0
}}
}}
}}''')
    at = (low + high) / 2
    models.append(f'''Model: {2000 + g}, "Model::g{g}", "Mesh" {{
Version: 232
Properties70: {{
P: "Lcl Translation", "Lcl Translation", "", "A",{at[0]:.5f},{at[1]:.5f},{at[2]:.5f}
}}
}}''')
    links.append(f'C: "OO",{2000 + g},0\nC: "OO",{1000 + g},{2000 + g}')

header = '''; FBX 7.4.0 project file
FBXHeaderExtension: {
FBXHeaderVersion: 1003
FBXVersion: 7400
}
GlobalSettings: {
Version: 1000
Properties70: {
P: "UpAxis", "int", "Integer", "",1
P: "UpAxisSign", "int", "Integer", "",1
P: "FrontAxis", "int", "Integer", "",2
P: "FrontAxisSign", "int", "Integer", "",1
P: "CoordAxis", "int", "Integer", "",0
P: "CoordAxisSign", "int", "Integer", "",1
P: "UnitScaleFactor", "double", "Number", "",1
}
}
'''
with open("tools/upload/v_db.fbx", "w") as f:
    f.write(header + "Objects: {\n" + "\n".join(geometries + models) + "\n}\nConnections: {\n" + "\n".join(links) + "\n}\n")
import json
json.dump(expected, open("tools/upload/expected.json", "w"))
print(len(groups), "meshes")

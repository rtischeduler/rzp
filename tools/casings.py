#!/usr/bin/env python3
import json, struct
import numpy as np

PROFILES = [
    [(0.56, 1.15), (0.56, 0.95), (0.44, 0.88), (0.5, 0.78), (0.48, -1.15), (0.36, -1.15), (0.34, -0.7)],
    [(0.6, 2.4), (0.6, 2.15), (0.46, 2.05), (0.58, 1.9), (0.54, -0.9), (0.36, -1.5), (0.36, -2.4), (0.27, -2.4), (0.26, -1.8)],
    [(0.72, 0.7), (0.72, -1.75), (0.6, -2.0), (0.4, -1.85)],
    [(0.8, 0.65), (0.8, 0.45), (0.73, 0.4), (0.76, 0.3), (0.76, -0.65), (0.6, -0.65)],
]
PLACES = [(0, 0, 0), (8, 0, 0), (0, 8, 0), (0, 0, 8)]
SIDES = 14

chunks, views, accessors, meshes, nodes, expected = [], [], [], [], [], []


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


for g, profile in enumerate(PROFILES):
    angles = np.linspace(0, 2 * np.pi, SIDES, endpoint=False)
    rings = [np.stack([r * np.cos(angles), r * np.sin(angles), np.full(SIDES, z)], 1) for r, z in profile]
    faces = []
    for a, b in zip(rings, rings[1:]):
        for j in range(SIDES):
            k = (j + 1) % SIDES
            faces += [[a[j], b[k], a[k]], [a[j], b[j], b[k]]]
    for ring in (rings[0], rings[-1]):
        middle = ring.mean(0)
        for j in range(SIDES):
            k = (j + 1) % SIDES
            faces.append([middle, ring[j], ring[k]] if ring is rings[0] else [middle, ring[k], ring[j]])
    faces = np.array(faces)
    if np.einsum("ij,ij->i", faces[:, 0], np.cross(faces[:, 1], faces[:, 2])).sum() < 0:
        faces = faces[:, ::-1]
    edges = [(tuple(f[i].round(5)), tuple(f[(i + 1) % 3].round(5))) for f in faces for i in range(3)]
    assert len(set(edges)) == len(edges) and all((b, a) in set(edges) for a, b in edges), "open or inside-out mesh"
    p = faces.reshape(-1, 3)
    low, high = p.min(0), p.max(0)
    middle = (low + high) / 2
    p = p - middle
    normal = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1), 1e-9)[:, None]
    normal = np.repeat(normal, 3, axis=0)
    attributes = {"POSITION": store(p.astype("<f4"), "VEC3", 34962, 5126), "NORMAL": store(normal.astype("<f4"), "VEC3", 34962, 5126)}
    index = store(np.arange(len(p)).astype("<u2"), "SCALAR", 34963, 5123)
    meshes.append({"name": f"g{g}", "primitives": [{"attributes": attributes, "indices": index}]})
    place = np.array(PLACES[g]) + middle
    nodes.append({"name": f"g{g}", "mesh": g, "translation": place.tolist()})
    expected.append((place.tolist(), (high - low).tolist()))

binary = b"".join(chunks)
document = json.dumps({
    "asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}],
    "nodes": nodes, "meshes": meshes, "accessors": accessors, "bufferViews": views,
    "buffers": [{"byteLength": len(binary)}],
}).encode()
document += b" " * (-len(document) % 4)
with open("tools/upload/casings.glb", "wb") as f:
    f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(document) + len(binary)))
    f.write(struct.pack("<I4s", len(document), b"JSON") + document)
    f.write(struct.pack("<I4s", len(binary), b"BIN\0") + binary)
json.dump(expected, open("tools/upload/expected_casings.json", "w"))

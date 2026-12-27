#!/usr/bin/env python3
"""Seamless 1024px PBR sets (color, normal, roughness, metalness) for MaterialService.
Deterministic; original procedural textures. Run from this folder: python3 generate.py"""
import os
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree

N = 1024
Y, X = np.mgrid[0:N, 0:N].astype(np.float32)


def noise(seed, beta=2.0, sx=1.0, sy=1.0):
    """Periodic 0..1 fractal noise; sx/sy > 1 stretches features along that axis."""
    rng = np.random.default_rng(seed)
    fx = np.fft.fftfreq(N)[None, :] * sx
    fy = np.fft.fftfreq(N)[:, None] * sy
    f = np.sqrt(fx**2 + fy**2)
    f[0, 0] = 1
    amp = f ** (-beta / 2 - 0.5)
    amp[0, 0] = 0
    a = np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * amp).real
    a = (a - a.mean()) / a.std()
    return np.clip(a / 5 + 0.5, 0, 1).astype(np.float32)


def smooth(a, lo, hi):
    t = np.clip((a - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    a, b = np.asarray(a, np.float32), np.asarray(b, np.float32)
    if a.ndim == 1:
        a = np.broadcast_to(a, (N, N, 3))
    return a + (b - a) * t[..., None]


def specks(seed, density, blur):
    m = (np.random.default_rng(seed).random((N, N)) < density).astype(np.float32)
    m = gaussian_filter(m, blur, mode="wrap")
    return np.clip(m / (m.max() + 1e-6) * 2.5, 0, 1)


def cells(seed, per_side, jitter=0.8):
    """Wrapped Voronoi: distance to cell border (px) and cell index."""
    rng = np.random.default_rng(seed)
    s = N / per_side
    g = np.stack(np.mgrid[0:per_side, 0:per_side], -1).reshape(-1, 2)
    pts = ((g + 0.5 + (rng.random(g.shape) - 0.5) * jitter) * s) % N
    warp = np.stack([noise(seed + 1, 2.5) - 0.5, noise(seed + 2, 2.5) - 0.5], -1)
    q = (np.stack([X, Y], -1) + warp * s * 0.45) % N
    d, i = cKDTree(pts, boxsize=N).query(q.reshape(-1, 2) % N, k=2)
    return (d[:, 1] - d[:, 0]).reshape(N, N).astype(np.float32), i[:, 0].reshape(N, N), len(pts)


def save(name, color, height, rough, metal=None, strength=6.0):
    os.makedirs("textures", exist_ok=True)
    # OpenGL-style normal map (green points up), as Roblox expects; wraps at the edges
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5 * strength
    n = np.stack([-dx, dy, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    maps = {"color": color / 255, "normal": n * 0.5 + 0.5, "roughness": rough}
    if metal is not None:
        maps["metalness"] = metal
    for kind, a in maps.items():
        img = Image.fromarray(np.clip(a * 255 + 0.5, 0, 255).astype(np.uint8))
        img.save(f"textures/{name}_{kind}.png", optimize=True)


def concrete():
    big, mid, fine = noise(1, 2.6), noise(2, 1.6), noise(3, 0.4)
    pits = specks(4, 0.0003, 2.0)
    c = mix([178, 176, 170], [208, 205, 198], smooth(big, 0.3, 0.7))
    c = c + ((mid - 0.5) * 34 + (fine - 0.5) * 22 - pits * 55)[..., None]
    h = big * 2 + mid * 1.2 + fine * 0.5 - pits * 2.5
    save("concrete", c, h, 0.82 + (mid - 0.5) * 0.2)


def plaster():
    big, mid, fine = noise(11, 2.8), noise(12, 1.8), noise(13, 0.6)
    stain = smooth(noise(14, 3.0), 0.55, 0.85)
    c = mix([226, 222, 212], [196, 186, 166], stain * 0.7) + ((mid - 0.5) * 18 + (fine - 0.5) * 8)[..., None]
    save("plaster", c, big * 3 + mid * 2 + fine * 0.3, 0.9 - stain * 0.08 + (fine - 0.5) * 0.08, strength=4)


def brick():
    rows, cols = 12, 4
    bw, bh, gap = N / cols, N / rows, 9
    wx, wy = (noise(21, 2.2) - 0.5) * 7, (noise(22, 2.2) - 0.5) * 7
    y = (Y + wy) % N
    row = (y // bh).astype(int)
    x = (X + wx + (row % 2) * bw / 2) % N
    col = (x // bw).astype(int)
    edge = np.minimum(np.minimum(x % bw, bw - x % bw), np.minimum(y % bh, bh - y % bh))
    face = smooth(edge + (noise(23, 1.2) - 0.5) * 8, gap / 2, gap / 2 + 5)
    r = np.random.default_rng(24).random((rows, cols, 2))
    tone, shade = r[row, col, 0], r[row, col, 1]
    mid, fine = noise(25, 1.6), noise(26, 0.5)
    bc = mix([118, 48, 36], [172, 86, 56], tone) * (0.82 + shade * 0.3)[..., None]
    bc = bc + ((mid - 0.5) * 60 + (fine - 0.5) * 30)[..., None]
    mortar = mix([168, 160, 146], [194, 187, 172], mid) + ((fine - 0.5) * 45)[..., None]
    pits = specks(27, 0.001, 1.8)
    c = mix(mortar, bc, face) - (pits * 40)[..., None]
    h = face * 6 + mid * 2 * face + fine * 0.8 - pits * 2
    save("brick", c, h, mix_scalar(0.95, 0.78, face) + (mid - 0.5) * 0.15, strength=1.6)


def mix_scalar(a, b, t):
    return a + (b - a) * t


def grain(seed, offset):
    """Wood grain running along X, shifted per board by offset (px)."""
    warp = noise(seed, 3.0, sx=5)
    rings = (Y / N * 46 + warp * 14 + offset / 37.0) % 1
    line = smooth(rings, 0.55, 0.85) * (1 - smooth(rings, 0.9, 1.0))
    fibre = noise(seed + 1, 0.8, sx=24)
    return line, fibre


def wood_planks():
    rows = 8
    bh = N / rows
    row = (Y // bh).astype(int)
    rng = np.random.default_rng(31)
    shift, tone = rng.random(rows) * N, rng.random(rows)
    x = (X + shift[row]) % N
    edge = np.minimum(np.minimum(Y % bh, bh - Y % bh), np.minimum(x, N - x))
    face = smooth(edge, 1.0, 5.0)
    line, fibre = grain(32, row * 137.0)
    wear = noise(34, 2.6)
    c = mix([112, 78, 48], [158, 115, 74], tone[row]) - (line * 38)[..., None]
    c = c + ((fibre - 0.5) * 48 + (wear - 0.5) * 34)[..., None]
    c = mix([38, 27, 18], c, face)
    nx = np.minimum(np.abs(x - 24), np.abs(x - (N - 24)))
    ny = np.minimum(np.abs(Y % bh - bh * 0.25), np.abs(Y % bh - bh * 0.75))
    nail = 1 - smooth(np.hypot(nx, ny), 4, 6)
    c = mix(c, [52, 48, 46], nail)
    h = face * 4 + fibre * 1.2 - line * 0.6 + wear
    save("woodplanks", c, h, 0.62 + (wear - 0.5) * 0.4 + (1 - face) * 0.25, strength=1.4)


def wood():
    # light, warm-neutral albedo so the part colour sets the species (also the gun stock)
    line, fibre = grain(41, 0)
    wear = noise(43, 2.4)
    pores = specks(44, 0.004, 0.8) * fibre
    c = mix([232, 212, 188], [168, 138, 110], line * 0.8)
    c = c + ((fibre - 0.5) * 50 + (wear - 0.5) * 28 - pores * 45)[..., None]
    save("wood", c, fibre * 1.2 - line * 0.5 - pores, 0.48 + (wear - 0.5) * 0.35 + line * 0.08, strength=1.2)


def metal():
    brush, cloud = noise(51, 0.9, sx=40), noise(52, 2.6)
    scratch = smooth(noise(53, 0.6, sx=30, sy=1.3), 0.77, 0.9)
    c = mix([186, 188, 190], [214, 215, 216], cloud) + ((brush - 0.5) * 22 + scratch * 14)[..., None]
    save("metal", c, brush * 0.5 - scratch * 0.4, 0.34 + (cloud - 0.5) * 0.3 + (brush - 0.5) * 0.15,
         np.ones((N, N)), strength=1.0)


def corroded_metal():
    rust = smooth(noise(61, 2.3) * 0.75 + noise(62, 1.0) * 0.25, 0.44, 0.56)
    mid, fine = noise(63, 1.5), noise(64, 0.4)
    steel = mix([92, 92, 94], [132, 130, 127], mid) + ((fine - 0.5) * 18)[..., None]
    oxide = mix([78, 38, 22], [168, 90, 40], smooth(mid, 0.3, 0.7)) + ((fine - 0.5) * 55)[..., None]
    c = mix(steel, oxide, rust)
    h = mid * 0.8 + rust * (2 + mid * 3 + fine * 1.5)
    save("corrodedmetal", c, h, mix_scalar(0.45, 0.92, rust) + (fine - 0.5) * 0.12, 1 - rust * 0.92, strength=2)


def stones(name, seed, per_side, gap, colors, mortar, dome, rough, strength):
    edge, ids, count = cells(seed, per_side)
    mid, fine = noise(seed + 3, 1.6), noise(seed + 4, 0.5)
    r = np.random.default_rng(seed).random((count, 2))
    face = smooth(edge + (mid - 0.5) * 10, gap, gap + 7)
    s = mix(colors[0], colors[1], r[ids, 0].astype(np.float32)) * (0.82 + r[ids, 1] * 0.34)[..., None]
    s = s + ((mid - 0.5) * 48 + (fine - 0.5) * 34)[..., None]
    g = mix(mortar[0], mortar[1], mid) + ((fine - 0.5) * 36)[..., None]
    h = face * (dome * np.sqrt(np.clip(edge / (N / per_side * 0.6), 0, 1)) + 2) + mid * 3 + fine
    save(name, mix(g, s, face), h, mix_scalar(0.96, rough, face) + (mid - 0.5) * 0.2, strength=strength)


def cobblestone():
    stones("cobblestone", 71, 7, 6, ([96, 96, 94], [152, 144, 132]), ([74, 64, 50], [112, 100, 80]), 14, 0.7, 1.3)


def asphalt():
    edge, ids, count = cells(81, 96, 0.95)
    tone = np.random.default_rng(81).random(count)[ids].astype(np.float32)
    big, fine = noise(82, 2.8), noise(83, 0.2)
    stone = smooth(edge, 0.5, 3) * smooth(tone, 0.35, 0.5)
    c = mix([44, 44, 46], mix([62, 61, 60], [128, 124, 118], tone), stone * 0.85)
    c = c + ((big - 0.5) * 22 + (fine - 0.5) * 26)[..., None]
    save("asphalt", c, stone * 2.5 + fine + big, 0.93 - stone * 0.15 + (big - 0.5) * 0.12, strength=1.2)


def ground():
    big, mid, fine = noise(91, 2.6), noise(92, 1.5), noise(93, 0.4)
    edge, ids, count = cells(94, 40, 1.0)
    r = np.random.default_rng(94).random((count, 2))
    peb = (r[ids, 0] > 0.82) * smooth(edge, 4, 10)
    c = mix([74, 55, 38], [132, 105, 74], smooth(big * 0.6 + mid * 0.4, 0.35, 0.65))
    c = c + ((fine - 0.5) * 55)[..., None]
    c = mix(c, mix([108, 100, 90], [160, 148, 128], r[ids, 1].astype(np.float32)), peb.astype(np.float32))
    h = big * 5 + mid * 4 + fine * 1.5 + peb * 4
    save("ground", c, h, 0.95 - peb * 0.15 + (mid - 0.5) * 0.1, strength=1.2)


if __name__ == "__main__":
    for make in (concrete, plaster, brick, wood_planks, wood, metal, corroded_metal, cobblestone, asphalt, ground):
        make()

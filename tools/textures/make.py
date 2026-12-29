import numpy as np
from PIL import Image

SIZE = 512
v, u = np.mgrid[0:SIZE, 0:SIZE] / SIZE


def noise(x, y, px, py, seed):
    grid = np.random.default_rng(seed).random((py, px))
    a, b = x * px, y * py
    x0, y0 = np.floor(a).astype(int), np.floor(b).astype(int)
    fx, fy = a - x0, b - y0
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    top = grid[y0 % py, x0 % px] * (1 - fx) + grid[y0 % py, (x0 + 1) % px] * fx
    bottom = grid[(y0 + 1) % py, x0 % px] * (1 - fx) + grid[(y0 + 1) % py, (x0 + 1) % px] * fx
    return top * (1 - fy) + bottom * fy


def fbm(x, y, px, py, seed):
    return (noise(x, y, px, py, seed) * 0.55 + noise(x, y, px * 2, py * 2, seed + 1) * 0.28
            + noise(x, y, px * 4, py * 4, seed + 2) * 0.17)


def step(low, high, x):
    t = np.clip((x - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    t = np.asarray(t)
    if np.ndim(a) == 3 or np.ndim(b) == 3:
        t = t[..., None]
    return a + (b - a) * t


def save(name, array):
    Image.fromarray(np.clip(array, 0, 255).astype(np.uint8)).save(f"tools/textures/{name}.png")


def steel():
    color = np.array([204.0, 204.0, 202.0]) * (0.76 + fbm(u, v, 5, 5, 3) * 0.48)[..., None]
    rough = 0.38 + fbm(u, v, 9, 9, 5) * 0.16
    metal = np.full_like(u, 0.7)
    grime = step(0.52, 0.72, fbm(u, v, 6, 6, 11))
    color = mix(color, color * np.array([0.86, 0.66, 0.46]), grime)
    rough, metal = mix(rough, 0.85, grime), mix(metal, 0.2, grime)
    wear = step(0.62, 0.8, fbm(u, v, 8, 8, 23)) * step(0.35, 0.65, fbm(u, v, 24, 24, 29))
    color = mix(color, np.array([255.0, 250.0, 238.0]), wear * 0.8)
    rough, metal = mix(rough, 0.3, wear), mix(metal, 0.9, wear)
    warp = noise(u, v, 4, 4, 31) * 2
    scratch = step(0.86, 0.95, noise(u, v + warp * 0.012, 7, 192, 37)) * step(0.55, 0.75, noise(u, v, 11, 11, 41))
    color = mix(color, np.array([255.0, 252.0, 242.0]), scratch * 0.85)
    rough = mix(rough, 0.25, scratch)
    dust = step(0.8, 0.92, noise(u, v, 256, 256, 43))
    color = mix(color, np.array([245.0, 225.0, 188.0]), dust * 0.45)
    save("steel_color", color)
    save("steel_rough", rough * 255)
    save("steel_metal", metal * 255)


def wood():
    bend = fbm(u, v, 3, 4, 51) * 3.2
    line = (0.5 + 0.5 * np.sin((v * 17 + bend) * np.pi * 2)) ** 3
    fibre = noise(u, v, 6, 256, 53)
    shade = (0.86 + fbm(u, v, 3, 12, 57) * 0.55) * (1 - line * 0.46) * (0.8 + fibre * 0.4)
    color = np.array([236.0, 214.0, 196.0]) * shade[..., None]
    pore = step(0.78, 0.9, noise(u, v, 48, 256, 59))
    color = mix(color, color * 0.25, pore * 0.8)
    grime = step(0.55, 0.78, fbm(u, v, 5, 5, 61))
    color = mix(color, color * np.array([0.5, 0.46, 0.42]), grime)
    rough = mix(0.48 + pore * 0.25, 0.8, grime)
    wear = step(0.68, 0.84, fbm(u, v, 7, 7, 67)) * noise(u, v, 24, 128, 71)
    color = mix(color, np.array([255.0, 226.0, 190.0]), wear * 0.6)
    save("wood_color", color)
    save("wood_rough", rough * 255)
    save("wood_metal", np.zeros_like(u))


steel()
wood()
for name in ("steel", "wood"):
    print(name, np.array(Image.open(f"tools/textures/{name}_color.png")).mean((0, 1)).round())

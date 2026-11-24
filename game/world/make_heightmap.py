"""Offline design tool for the Rockfarm Inc. world (Kepler-Rho IV, Field Site 7).

Run once by hand:  python game/world/make_heightmap.py
Writes game/world/heightmap.r16 (16-bit raw, 2048 x 2048) plus heightmap_range.txt,
which tools/import_world.gd turns into Terrain3D region files. The game itself never
generates terrain; it only loads the saved region files.

Scale: 2048 px x 4 m vertex spacing = 8.192 km per side. World origin (0, 0) is the
map center, where the camp basin is.
"""
import os
import numpy as np
from scipy import ndimage

N = 2048          # heightmap pixels per side
SPACING = 4.0     # meters per pixel
SEED = 7041
rng = np.random.default_rng(SEED)
HERE = os.path.dirname(os.path.abspath(__file__))

# World coordinates in meters, origin at the center.
coords = (np.arange(N) - N / 2 + 0.5) * SPACING
X, Z = np.meshgrid(coords, coords)  # X = east, Z = south (Godot +Z)
R = np.hypot(X, Z)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def noise(cells, amp=1.0):
    """Smooth value noise: random grid of `cells` x `cells`, cubic-upsampled to N."""
    g = rng.standard_normal((cells + 3, cells + 3))
    big = ndimage.zoom(g, (N + 3 * N / cells) / (cells + 3), order=3)
    o = int(N / cells)
    return big[o:o + N, o:o + N] * amp


def fbm(base_cells, octaves, amp, gain=0.5):
    h = np.zeros((N, N))
    c, a = base_cells, amp
    for _ in range(octaves):
        if c > N:
            break
        h += noise(c, a)
        c *= 2
        a *= gain
    return h


# 1. Rolling dust plains with fine grit.
h = fbm(6, 8, 45.0, gain=0.42)
h += noise(512, 0.3)  # ~16 m bumps
h += noise(1024, 0.1)

# 2. Ridged mountain range across the north (negative Z).
ridged = 1.0 - np.abs(fbm(8, 4, 1.0, gain=0.45))
ridged = ndimage.gaussian_filter(np.clip(ridged, 0, None) ** 2, 3.0)
north = smoothstep(-300, -1800, Z)
h += ridged * 300.0 * north

# 3. Mesas in the west: flat tops, steep sides.
mesa_field = fbm(14, 4, 1.0)
mesa_mask = smoothstep(-500, -2200, X)
tops = ndimage.gaussian_filter(smoothstep(0.2, 0.3, mesa_field), 2.0)
h += tops * 140.0 * mesa_mask

# 4. A winding canyon from the north-west to the south-east, clear of the camp.
t = np.linspace(0, 1, 1600)
path_x = -3600 + 7200 * t
path_z = -2600 + 5200 * t + 650 * np.sin(t * 9.0) + 900
pts = np.stack([path_x, path_z], axis=1)
tree_d = np.full((N, N), np.inf)
for i in range(0, len(pts)):
    d = np.hypot(X - pts[i, 0], Z - pts[i, 1])
    np.minimum(tree_d, d, out=tree_d)
canyon = 1.0 - smoothstep(25.0, 110.0, tree_d)
h -= canyon * 130.0

# 5. Craters: bowl, raised rim, ejecta. One giant crater with a central peak in the south-east.
def crater(cx, cz, radius, depth):
    global h
    win = int(radius * 2.2 / SPACING) + 4
    ix = int((cx / SPACING) + N / 2)
    iz = int((cz / SPACING) + N / 2)
    x0, x1 = max(ix - win, 0), min(ix + win, N)
    z0, z1 = max(iz - win, 0), min(iz + win, N)
    if x0 >= x1 or z0 >= z1:
        return
    d = np.hypot(X[z0:z1, x0:x1] - cx, Z[z0:z1, x0:x1] - cz) / radius
    bowl = -depth * (1.0 - np.clip(d, 0, 1) ** 2)
    rim = depth * 0.45 * np.exp(-((d - 1.0) / 0.18) ** 2)
    ejecta = depth * 0.12 * np.exp(-np.clip(d - 1.0, 0, None) * 2.5) * (d > 1.0)
    h[z0:z1, x0:x1] += bowl + rim + ejecta


craters = [
    (2300, 1900, 900, 160),    # Heartstone Crater (giant)
    (-1500, 1400, 420, 80),    # Blue Bowl (Rockfarmite)
    (1300, -900, 260, 55),
    (-2600, -600, 300, 60),
    (600, 2600, 350, 70),
]
for _ in range(45):
    cx, cz = rng.uniform(-3800, 3800, 2)
    if np.hypot(cx, cz) < 700:
        continue
    r = rng.uniform(25, 220)
    craters.append((cx, cz, r, r * rng.uniform(0.15, 0.3)))
for c in craters:
    crater(*c)
# Central peak in the giant crater.
pk = np.hypot(X - 2300, Z - 1900)
h += 120.0 * np.exp(-(pk / 140.0) ** 2)

# 6. Camp basin at the center: flat floor (camp + first deposits), easing out to the plains.
floor_h = 20.0
flat = 1.0 - smoothstep(90.0, 450.0, R)
h = h * (1.0 - flat) + (floor_h + noise(64, 1.5) * 0.4) * flat

# 7. Mountain wall around the edge keeps players inside the 8 km world.
edge = np.maximum(np.abs(X), np.abs(Z))
h += smoothstep(3500, 4050, edge) * 600.0

lo, hi = float(h.min()), float(h.max())
raw = np.round((h - lo) / (hi - lo) * 65535.0).astype("<u2")
raw.tofile(os.path.join(HERE, "heightmap.r16"))
with open(os.path.join(HERE, "heightmap_range.txt"), "w") as f:
    f.write(f"{lo:.4f} {hi:.4f}\n")
print(f"wrote heightmap.r16  {N}x{N}  range {lo:.1f} .. {hi:.1f} m  center {h[N//2, N//2]:.2f} m")

# 8. Texture control map, painted by slope: texture 0 (dust) on gentle ground,
#    texture 1 (cliff rock) on slopes, blended between 24 and 38 degrees.
#    Terrain3D control bits: base id << 27 | overlay id << 22 | blend (0-255) << 14.
gy, gx = np.gradient(h, SPACING)
slope = np.degrees(np.arctan(np.hypot(gx, gy)))
blend = np.round(smoothstep(24.0, 38.0, ndimage.gaussian_filter(slope, 1.0)) * 255).astype(np.uint32)
control = (np.uint32(0) << 27) | (np.uint32(1) << 22) | (blend << 14)
# One file per 1024 px Terrain3D region; region (rx, rz) starts at pixel ((rx+1)*1024, (rz+1)*1024).
for rz in (-1, 0):
    for rx in (-1, 0):
        x0, z0 = (rx + 1) * 1024, (rz + 1) * 1024
        block = np.ascontiguousarray(control[z0:z0 + 1024, x0:x0 + 1024]).astype("<u4")
        block.tofile(os.path.join(HERE, f"control_{rx}_{rz}.bin"))
print(f"wrote control maps  rock-covered {(blend > 127).mean() * 100:.1f}% of the ground")

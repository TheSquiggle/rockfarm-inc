"""Offline design tool: decides where plants, crystals, rock spires and Drifters go.

Run once by hand after make_heightmap.py:  python game/world/make_props.py
Writes game/world/placements.json. tools/import_world.gd bakes the plants and
crystals into the Terrain3D region files; the game places the spires and Drifters
from the same file. Nothing is placed randomly at runtime.
"""
import json
import os
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
N, SPACING = 2048, 4.0
rng = np.random.default_rng(9182)

lo, hi = map(float, open(os.path.join(HERE, "heightmap_range.txt")).read().split())
H = np.fromfile(os.path.join(HERE, "heightmap.r16"), dtype="<u2").reshape(N, N).astype(np.float32)
H = H / 65535.0 * (hi - lo) + lo
gy, gx = np.gradient(H, SPACING)
SLOPE = np.degrees(np.arctan(np.hypot(gx, gy)))
# Curvature: high on crater rims and mesa edges, where crystals like to grow.
EDGE = ndimage.gaussian_filter(np.abs(ndimage.laplace(ndimage.gaussian_filter(H, 2.0))), 2.0)
EDGE /= EDGE.max()

# Keep these clear (meters): camp, and the ore sites from game.gd SITES.
CAMP = (0.0, 0.0)
SITES = [(-1500, 1400), (2050, 1900), (-2600, -150), (500, -1500), (-1440, 140)]


def biome(cells, seed):
    """Smooth 0..1 patchiness so plants grow in groves, not evenly."""
    g = np.random.default_rng(seed).random((cells + 3, cells + 3))
    big = ndimage.zoom(g, (N + 3 * N / cells) / (cells + 3), order=3)
    o = int(N / cells)
    b = big[o:o + N, o:o + N]
    return (b - b.min()) / (b.max() - b.min())


GROVES = biome(24, 1)
MEADOWS = biome(40, 2)


def px(x, z):
    i = int(np.clip(z / SPACING + N / 2, 0, N - 1))
    j = int(np.clip(x / SPACING + N / 2, 0, N - 1))
    return i, j


def clear_of(x, z, camp_r, site_r):
    if np.hypot(x - CAMP[0], z - CAMP[1]) < camp_r:
        return False
    return all(np.hypot(x - sx, z - sz) >= site_r for sx, sz in SITES)


def scatter(count, ok, tries_mult=12, extent=3900):
    pts = []
    tries = 0
    while len(pts) < count and tries < count * tries_mult:
        tries += 1
        x, z = rng.uniform(-extent, extent, 2)
        if ok(x, z):
            pts.append((float(x), float(z)))
    return pts


def ok_spike(x, z):
    i, j = px(x, z)
    return SLOPE[i, j] < 24 and clear_of(x, z, 18, 10) and rng.random() < MEADOWS[i, j] ** 1.5


def ok_bulb(x, z):
    i, j = px(x, z)
    return SLOPE[i, j] < 20 and clear_of(x, z, 25, 15) and rng.random() < MEADOWS[i, j]


def ok_goblet(x, z):
    i, j = px(x, z)
    low = H[i, j] < 90
    return low and SLOPE[i, j] < 16 and clear_of(x, z, 60, 35) and rng.random() < GROVES[i, j] ** 2


def ok_crystal(x, z):
    i, j = px(x, z)
    return 8 < SLOPE[i, j] < 38 and clear_of(x, z, 50, 30) and rng.random() < EDGE[i, j] * 3.0


def ok_spire(x, z):
    i, j = px(x, z)
    return SLOPE[i, j] < 18 and clear_of(x, z, 70, 45) and rng.random() < 0.35


flora = {"spikegrass": [], "bulb": [], "goblet": [], "crystal": []}
# Spikegrass grows in clumps of 6-12 blades around a center.
for cx, cz in scatter(9000, ok_spike):
    for _ in range(rng.integers(6, 13)):
        x, z = cx + rng.normal(0, 1.6), cz + rng.normal(0, 1.6)
        flora["spikegrass"].append([round(x, 2), round(z, 2), round(float(rng.uniform(0, 6.283)), 3),
                                    round(float(rng.uniform(0.6, 1.5)), 2)])
for x, z in scatter(14000, ok_bulb):
    flora["bulb"].append([round(x, 2), round(z, 2), 0.0, round(float(rng.uniform(0.5, 1.4)), 2)])
for x, z in scatter(3500, ok_goblet):
    flora["goblet"].append([round(x, 2), round(z, 2), round(float(rng.uniform(0, 6.283)), 3),
                            round(float(rng.uniform(0.7, 1.8)), 2)])
# Crystals in clusters of 3-6 spikes.
for cx, cz in scatter(1000, ok_crystal):
    for _ in range(rng.integers(3, 7)):
        x, z = cx + rng.normal(0, 0.9), cz + rng.normal(0, 0.9)
        flora["crystal"].append([round(x, 2), round(z, 2), round(float(rng.uniform(0, 6.283)), 3),
                                 round(float(rng.uniform(0.5, 1.6)), 2)])

spires = [[round(x, 2), round(z, 2), round(float(rng.uniform(0, 6.283)), 3), round(float(rng.uniform(0.7, 2.2)), 2)]
          for x, z in scatter(380, ok_spire)]

# Drifters: groups near the sites and the camp outskirts, floating 4-9 m up.
drifters = []
for sx, sz in SITES + [(150, 120), (-180, -160)]:
    for _ in range(rng.integers(5, 10)):
        drifters.append([round(sx + float(rng.normal(0, 90)), 2), round(sz + float(rng.normal(0, 90)), 2),
                         round(float(rng.uniform(4, 9)), 2)])

out = {"flora": flora, "spires": spires, "drifters": drifters}
with open(os.path.join(HERE, "placements.json"), "w") as f:
    json.dump(out, f, separators=(",", ":"))
print("placements:", {k: len(v) for k, v in flora.items()}, "spires", len(spires), "drifters", len(drifters))

"""Bakes data/dem.bin, an elevation grid for Körfez Tycoon, from the Copernicus GLO-30 DEM (30 m, free licence),
read from the public copy on AWS. The game uses this grid instead of the Terrain Tiles whenever it is present.

GLO-30 is a surface model, so single buildings are flattened with a median filter. The sea comes from the water body
mask where it can be read (else height <= 0). The result is averaged down to cells of 4 x 4 source pixels
(about 120 m north-south, 100 m east-west).

Output: data/dem.bin (int16 little-endian, metres, row 0 = north, sea = -5) and data/dem.json (grid description).
Needs internet access and: pip install rasterio numpy scipy
usage: python3 tools/build_dem.py data

Licence notice to show with the data: produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and
© Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved."""
import json, sys, numpy as np, rasterio
from scipy.ndimage import median_filter

out = sys.argv[1]
W, S, E, N = json.load(open(f"{out}/world.json"))["bbox"]
BASE = "https://copernicus-dem-30m.s3.amazonaws.com"

def name(lat, lon, kind):
    return f"Copernicus_DSM_COG_10_{'N' if lat >= 0 else 'S'}{abs(lat):02d}_00_{'E' if lon >= 0 else 'W'}{abs(lon):03d}_00_{kind}"

def read(lat, lon, kind="DEM"):
    d = name(lat, lon, "DEM")
    url = f"{BASE}/{d}/{d}.tif" if kind == "DEM" else f"{BASE}/{d}/AUXFILES/{name(lat, lon, kind)}.tif"
    with rasterio.open(url) as r:
        print(url, r.shape)
        return r.read(1).astype("float32")

lats = range(int(np.floor(S)), int(np.floor(N)) + 1)
lons = range(int(np.floor(W)), int(np.floor(E)) + 1)
P = 3600                                   # pixels per degree (GLO-30 is 1 arc-second south of 50 degrees)
top, left = max(lats) + 1, min(lons)
mos = np.zeros((len(lats) * P, len(lons) * P), "float32"); sea = np.zeros(mos.shape, bool); wbm = True
for la in lats:
    for lo in lons:
        r0, c0 = (top - (la + 1)) * P, (lo - left) * P
        try:
            a = read(la, lo)[:P, :P]; mos[r0:r0 + a.shape[0], c0:c0 + a.shape[1]] = a
        except Exception as e:
            print("no DEM tile here (open sea):", la, lo, e); sea[r0:r0 + P, c0:c0 + P] = True; continue
        try:
            m = read(la, lo, "WBM")[:P, :P]; sea[r0:r0 + m.shape[0], c0:c0 + m.shape[1]] = m == 1      # 1 = ocean
        except Exception as e:
            print("no water mask, using height <= 0:", e); wbm = False; sea[r0:r0 + a.shape[0], c0:c0 + a.shape[1]] = a <= 0

K = 4
c0 = int(np.floor((W - left) * P)); r0 = int(np.floor((top - N) * P))
nx = (int(np.ceil((E - left) * P)) - c0) // K; ny = (int(np.ceil((top - S) * P)) - r0) // K
z = median_filter(mos[r0:r0 + ny * K, c0:c0 + nx * K], size=5)
s = sea[r0:r0 + ny * K, c0:c0 + nx * K]
zb = z.reshape(ny, K, nx, K).mean(axis=(1, 3)); sb = s.reshape(ny, K, nx, K).mean(axis=(1, 3)) > 0.5
grid = np.where(sb, -5, np.clip(np.round(np.maximum(zb, 1)), 1, 32000)).astype("<i2")      # land is never below 1 m
grid.tofile(f"{out}/dem.bin")
meta = {"bbox": [left + c0 / P, top - (r0 + ny * K) / P, left + (c0 + nx * K) / P, top - r0 / P], "nx": int(nx), "ny": int(ny), "sea": -5, "wbm": wbm,
        "source": "Copernicus GLO-30 DEM (AWS open data). Produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved"}
json.dump(meta, open(f"{out}/dem.json", "w"), ensure_ascii=False)
print("grid", nx, "x", ny, "highest", int(grid.max()), "m, sea share", round(float(sb.mean()), 3))

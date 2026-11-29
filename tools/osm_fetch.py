"""Turns OpenStreetMap data for the game's map area into compact files the map builder uses.

.github/workflows/osm.yml downloads Geofabrik's Turkey extract, cuts out the map area with osmium and exports
streets, buildings and workplaces as GeoJSON sequences; this script reads those and writes:
  tools/osm/roads.json.gz   streets: [[class, encoded polyline], ...]
  tools/osm/cells.json      per 250 m square: [home weight, buildings, work weight, places of work]

usage: python tools/osm_fetch.py <dir with roads.geojsonseq, bld.geojsonseq, poi.geojsonseq> tools/osm
Data © OpenStreetMap contributors, ODbL.
"""
import sys, os, json, gzip, math, time, collections

SRC, OUT = sys.argv[1], sys.argv[2]
W, S, E, N = 26.80, 38.14, 27.50, 38.68           # same box as data/world.json
KX = math.cos(math.radians(38.4)) * 111320; KY = 110540
CELL = 250.0
ROADS = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential", "living_street"}


def features(name):
    with open(os.path.join(SRC, name), encoding="utf-8") as f:
        for line in f:
            line = line.strip().lstrip("\x1e")
            if line: yield json.loads(line)


def encode(coords):
    res = []; pl = [0, 0]
    for lon, lat in coords:
        for i, v in enumerate((round(lat * 1e5), round(lon * 1e5))):
            d = v - pl[i]; pl[i] = v; d = ~(d << 1) if d < 0 else d << 1
            while d >= 0x20: res.append(chr((0x20 | (d & 0x1f)) + 63)); d >>= 5
            res.append(chr(d + 63))
    return "".join(res)


def simplify(P, tol):
    if len(P) < 3: return P
    xy = [(p[0] * KX, p[1] * KY) for p in P]; keep = [False] * len(P); keep[0] = keep[-1] = True; st = [(0, len(P) - 1)]
    while st:
        a, b = st.pop(); ax, ay = xy[a]; bx, by = xy[b]; dx, dy = bx - ax, by - ay; l2 = dx * dx + dy * dy; m = 0; mi = -1
        for i in range(a + 1, b):
            px, py = xy[i]; t = 0 if l2 == 0 else max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / l2))
            d = math.hypot(px - (ax + t * dx), py - (ay + t * dy))
            if d > m: m = d; mi = i
        if m > tol: keep[mi] = True; st.append((a, mi)); st.append((mi, b))
    return [p for p, k in zip(P, keep) if k]


def centre(g):
    t, c = g["type"], g["coordinates"]
    if t == "Point": return c
    ring = c[0] if t == "Polygon" else c[0][0] if t == "MultiPolygon" else c if t == "LineString" else None
    if not ring: return None
    return [sum(p[0] for p in ring) / len(ring), sum(p[1] for p in ring) / len(ring)]


# ---------- streets
roads = []
for f in features("roads.geojsonseq"):
    p, g = f.get("properties", {}), f["geometry"]
    hw = str(p.get("highway", "")).replace("_link", "")
    if hw not in ROADS or p.get("area") == "yes" or p.get("access") in ("private", "no"): continue
    parts = [g["coordinates"]] if g["type"] == "LineString" else g["coordinates"] if g["type"] == "MultiLineString" else []
    for co in parts:
        co = simplify([(round(x, 5), round(y, 5)) for x, y in co], 2.0)
        if len(co) >= 2: roads.append([hw, encode(co)])
print("streets", len(roads), flush=True)

# ---------- homes and workplaces per 250 m square
HOME = {"apartments": 5.0, "residential": 3.0, "house": 1.0, "detached": 1.0, "semidetached_house": 1.0, "terrace": 1.5, "dormitory": 4.0, "yes": 1.6}
WORKB = {"commercial": 4.0, "office": 6.0, "retail": 3.0, "industrial": 4.0, "warehouse": 2.0, "hospital": 25.0, "school": 6.0, "university": 15.0,
         "college": 8.0, "hotel": 6.0, "public": 5.0, "government": 6.0, "civic": 4.0, "kindergarten": 2.0, "train_station": 4.0, "supermarket": 4.0}
AMEN = {"restaurant", "cafe", "fast_food", "bar", "pub", "bank", "pharmacy", "clinic", "doctors", "dentist", "hospital", "school", "university", "college",
        "marketplace", "cinema", "theatre", "police", "townhall", "courthouse", "post_office", "library", "kindergarten", "fuel"}
cells = collections.defaultdict(lambda: [0.0, 0, 0.0, 0])


def cell_of(lon, lat): return f"{int(lon * KX // CELL)},{int(lat * KY // CELL)}"


def levels(t):
    try: return max(1.0, min(30.0, float(str(t.get("building:levels", "")).split(";")[0].replace(",", "."))))
    except ValueError: return None


nb = 0
for f in features("bld.geojsonseq"):
    t = f.get("properties", {}); b = t.get("building")
    if not b or b == "no": continue
    c0 = centre(f["geometry"])
    if not c0 or not (W <= c0[0] <= E and S <= c0[1] <= N): continue
    c = cells[cell_of(*c0)]; lv = levels(t); c[1] += 1; nb += 1
    if b in WORKB: c[2] += WORKB[b] * (lv / 3 if lv else 1)
    else: c[0] += (lv if lv else HOME.get(b, 1.6)) * (0.6 if lv and b in ("house", "detached") else 1)
print("buildings", nb, flush=True)
npoi = 0
for f in features("poi.geojsonseq"):
    t = f.get("properties", {}); a = t.get("amenity", "")
    if not (t.get("shop") or t.get("office") or t.get("craft") or t.get("healthcare") or a in AMEN or t.get("tourism") in ("hotel", "hostel", "museum")): continue
    c0 = centre(f["geometry"])
    if not c0 or not (W <= c0[0] <= E and S <= c0[1] <= N): continue
    wgt = 40 if a == "hospital" else 30 if a == "university" else 12 if a in ("school", "college", "townhall", "courthouse") else 6 if t.get("office") else 3
    c = cells[cell_of(*c0)]; c[2] += wgt; c[3] += 1; npoi += 1
print("places of work", npoi, "squares", len(cells), flush=True)

os.makedirs(OUT, exist_ok=True)
for f in os.listdir(OUT):
    if f.startswith("part-"): os.remove(os.path.join(OUT, f))
with gzip.open(os.path.join(OUT, "roads.json.gz"), "wt", encoding="utf-8") as f:
    json.dump({"bbox": [W, S, E, N], "roads": roads}, f, separators=(",", ":"))
with open(os.path.join(OUT, "cells.json"), "w") as f:
    json.dump({"cell": CELL, "kx": KX, "ky": KY, "cells": {k: [round(v[0], 1), v[1], round(v[2], 1), v[3]] for k, v in cells.items()},
               "made": time.strftime("%Y-%m-%d"), "source": "OpenStreetMap contributors, ODbL (Geofabrik extract)"}, f, separators=(",", ":"))
print("done", flush=True)

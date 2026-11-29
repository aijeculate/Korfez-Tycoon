"""Adds the second wave of industry sites to world.json, after the existing ones so old saves keep their indices.
usage: python3 -I add_industries.py <pack dir> <world.json>"""
import json, sys, math, statistics as st
p, wpath = sys.argv[1], sys.argv[2]
W = json.load(open(wpath)); bbox = W["bbox"]
S = json.load(open(p + "/geojson/stops.geojson"))["features"]
KX = math.cos(math.radians(38.4)) * 111320; KY = 110540
dist = lambda a, b: math.hypot((a[0] - b[0]) * KX, (a[1] - b[1]) * KY)
low = lambda s: s.replace("İ", "i").replace("I", "ı").lower()
def town(t):
    m = [f["geometry"]["coordinates"] for f in S if low(f["properties"]["name"]).startswith(low(t))]
    if not m: return None
    c = (st.median(x[0] for x in m), st.median(x[1] for x in m))
    return c if bbox[0] <= c[0] <= bbox[2] and bbox[1] <= c[1] <= bbox[3] else None
if any(i[0] in ("cotton", "textile", "dairy") for i in W["industries"]): sys.exit("already added")
ADD = [  # (type, town, active) — real places: Menemen plain cotton, Çiğli AOSB textiles, Torbalı dairies, Homa lagoon and Urla-side fishing...
    ("cotton", "Menemen", 1), ("cotton", "Emiralem", 1), ("cotton", "Harmandalı", 0),
    ("textile", "Çiğli", 1), ("textile", "Kemalpaşa", 0), ("textile", "Pancar", 1),
    ("dairy", "Torbalı", 1), ("dairy", "Ayrancılar", 1), ("dairy", "Kemalpaşa", 1), ("dairy", "Sancaklı", 0),
    ("greenhouse", "Menderes", 1), ("greenhouse", "Seferihisar", 1), ("greenhouse", "Gümüldür", 0), ("greenhouse", "Cumaovası", 0),
    ("fishery", "Sasalı", 1), ("fishery", "Güzelbahçe", 1), ("fishery", "Seferihisar", 0), ("fishery", "İnciraltı", 1),
    ("scrapyard", "Menemen", 1), ("scrapyard", "Gaziemir", 0), ("scrapyard", "Kemalpaşa", 1),
    ("logistics", "Kemalpaşa", 1), ("logistics", "Gaziemir", 1), ("logistics", "Torbalı", 0), ("logistics", "Çiğli", 0),
    ("farm", "Kuyucak", 0), ("farm", "Görece", 1), ("vineyard", "Kemalpaşa", 1), ("olive", "Urla", 0), ("quarry", "Sütçüler", 0),
    ("food", "Kemalpaşa", 0), ("factory", "Menemen", 0), ("hotel", "Alsancak", 1), ("hotel", "Çeşme", 0), ("toys", "Torbalı", 0), ("power", "Aliağa", 0),
]
nodes = W["nodes"]; blocks = W["blocks"]; placed = W["industries"]
piers = [q[1:3] for q in W["piers"]]
def density(c): return sum(b[2] + b[3] for b in blocks if abs(b[0] - c[0]) < 0.008 and abs(b[1] - c[1]) < 0.006 and dist(c, b[:2]) < 650)
PRIMARY = {"farm", "olive", "vineyard", "forest", "quarry", "coalmine", "oremine", "cotton", "dairy", "greenhouse", "scrapyard"}
n0 = len(placed)
for typ, t, active in ADD:
    a = town(t)
    if not a: print("no town", t); continue
    if typ == "fishery":  # by the water: start from the pier nearest the town
        pr = min(piers, key=lambda q: dist(a, q))
        if dist(a, pr) < 6000: a = tuple(pr)
    best = None
    for n in nodes:
        d = dist(a, n)
        if d > 3500 or not (bbox[0] < n[0] < bbox[2] and bbox[1] < n[1] < bbox[3]): continue
        if any(dist(n, q[2:4]) < 900 for q in placed): continue
        if typ == "hotel": score = d + max(0, 400 - density(n) / 20) if d < 900 else None
        elif typ == "fishery": score = d
        elif typ in PRIMARY: score = density(n) * 0.6 + abs(d - 2000) * 0.5
        else: score = density(n) * 0.25 + abs(d - 1300) * 0.6
        if score is not None and (best is None or score < best[0]): best = (score, n)
    if best: placed.append([typ, t, round(best[1][0], 5), round(best[1][1], 5), active])
    else: print("no site for", typ, t)
json.dump(W, open(wpath, "w"), ensure_ascii=False, separators=(",", ":"))
from collections import Counter
print(len(placed) - n0, "new sites,", len(placed), "in all,", sum(i[4] for i in placed), "active")
print(Counter(i[0] for i in placed[n0:]))

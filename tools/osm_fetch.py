"""Downloads what the game needs from OpenStreetMap for its map area and saves it in compact form.

Run by .github/workflows/osm.yml on GitHub's computers. Writes:
  tools/osm/roads.json.gz   streets: [[class, encoded polyline], ...]
  tools/osm/cells.json      per 250 m square: homes and workplaces counted from buildings, shops and offices

usage: python tools/osm_fetch.py tools/osm
Data © OpenStreetMap contributors, ODbL.
"""
import sys, os, json, gzip, math, time, urllib.request, urllib.parse, collections

OUT = sys.argv[1] if len(sys.argv) > 1 else "tools/osm"
W, S, E, N = 26.80, 38.14, 27.50, 38.68           # same box as data/world.json
KX = math.cos(math.radians(38.4)) * 111320; KY = 110540
CELL = 250.0
ENDPOINTS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter",
             "https://maps.mail.ru/osm/tools/overpass/api/interpreter"]
ROADS = "motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link"


def overpass(q):
    body = urllib.parse.urlencode({"data": q}).encode()
    last = None
    for attempt in range(8):
        url = ENDPOINTS[attempt % len(ENDPOINTS)]
        try:
            req = urllib.request.Request(url, data=body, headers={"User-Agent": "korfez-tycoon-map-builder/1.0 (github.com/aijeculate/Korfez-Tycoon)"})
            with urllib.request.urlopen(req, timeout=600) as r:
                data = json.load(r)
            time.sleep(3)   # be gentle with the shared server
            if data.get("remark") and "error" in data["remark"].lower():
                raise RuntimeError(data["remark"])
            return data["elements"]
        except Exception as e:  # busy server, timeout: wait and try the next one
            last = e; print("  retry", attempt + 1, url, type(e).__name__, str(e)[:300], flush=True); time.sleep(30 + 30 * attempt)
    raise RuntimeError(f"Overpass failed: {last}")


def tiles(n):
    for i in range(n):
        for j in range(n):
            yield (S + (N - S) * j / n, W + (E - W) * i / n, S + (N - S) * (j + 1) / n, W + (E - W) * (i + 1) / n)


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


os.makedirs(OUT, exist_ok=True)
part = lambda name: os.path.join(OUT, "part-" + name + ".json.gz")
def load(name):
    try:
        with gzip.open(part(name), "rt") as f: return json.load(f)
    except (OSError, ValueError): return None
def save(name, obj):
    with gzip.open(part(name), "wt") as f: json.dump(obj, f, separators=(",", ":"))

# ---------- streets
roads = {}
NT = 6
for k, (s, w, n, e) in enumerate(tiles(NT)):
    got = load(f"roads{k}")
    if got is not None: roads.update({int(a): b for a, b in got.items()}); continue
    print(f"roads tile {k + 1}/{NT * NT}", flush=True); mine = {}
    els = overpass(f'[out:json][timeout:500][maxsize:1073741824];way["highway"~"^({ROADS})$"]["area"!="yes"]["access"!~"^(private|no)$"]({s},{w},{n},{e});out tags geom;')
    for el in els:
        if el["id"] in roads or "geometry" not in el: continue
        co = [(round(p["lon"], 5), round(p["lat"], 5)) for p in el["geometry"]]
        co = simplify(co, 2.0)
        if len(co) >= 2: mine[el["id"]] = [el["tags"]["highway"].replace("_link", ""), encode(co)]
    save(f"roads{k}", mine); roads.update(mine)
print("streets", len(roads), flush=True)

# ---------- homes and workplaces per 250 m square
HOME = {"apartments": 5.0, "residential": 3.0, "house": 1.0, "detached": 1.0, "semidetached_house": 1.0, "terrace": 1.5, "dormitory": 4.0, "yes": 1.6}
WORKB = {"commercial": 4.0, "office": 6.0, "retail": 3.0, "industrial": 4.0, "warehouse": 2.0, "hospital": 25.0, "school": 6.0, "university": 15.0,
         "college": 8.0, "hotel": 6.0, "public": 5.0, "government": 6.0, "civic": 4.0, "kindergarten": 2.0, "train_station": 4.0, "supermarket": 4.0}
cells = collections.defaultdict(lambda: [0.0, 0, 0.0, 0])   # home weight, buildings, work weight, places of work


def cell_of(lon, lat): return f"{int(lon * KX // CELL)},{int(lat * KY // CELL)}"


def levels(t):
    try: return max(1.0, min(30.0, float(str(t.get("building:levels", "")).split(";")[0])))
    except ValueError: return None


seen = set()
def fetch(name, q):
    got = load(name)
    if got is None:
        print(name, flush=True)
        got = [{k: el[k] for k in ("type", "id", "tags", "center", "lon", "lat") if k in el} for el in overpass(q)]
        for el in got:   # only the tags we use
            el["tags"] = {k: v for k, v in el.get("tags", {}).items() if k in ("building", "building:levels", "amenity", "office")}
        save(name, got)
    return got
BT = 10
for k, (s, w, n, e) in enumerate(tiles(BT)):
    els = fetch(f"bld{k}", f'[out:json][timeout:500][maxsize:1073741824];way["building"]({s},{w},{n},{e});out tags center;')
    for el in els:
        if el["id"] in seen or "center" not in el: continue
        seen.add(el["id"]); t = el.get("tags", {}); b = t.get("building", "yes"); c = cells[cell_of(el["center"]["lon"], el["center"]["lat"])]
        lv = levels(t); c[1] += 1
        if b in WORKB: c[2] += WORKB[b] * (lv / 3 if lv else 1)
        elif b in HOME: c[0] += (lv if lv else HOME[b]) * (1 if lv is None else (0.6 if b in ("house", "detached") else 1))
POI = ('nwr["shop"]({b});nwr["office"]({b});nwr["craft"]({b});nwr["healthcare"]({b});nwr["tourism"~"^(hotel|hostel|museum)$"]({b});'
       'nwr["amenity"~"^(restaurant|cafe|fast_food|bar|pub|bank|pharmacy|clinic|doctors|dentist|hospital|school|university|college|marketplace|cinema|theatre|police|townhall|courthouse|post_office|library|kindergarten|fuel)$"]({b});')
PT = 6
for k, (s, w, n, e) in enumerate(tiles(PT)):
    els = fetch(f"poi{k}", f'[out:json][timeout:500][maxsize:1073741824];({POI.format(b=f"{s},{w},{n},{e}")});out tags center;')
    for el in els:
        key = (el["type"], el["id"])
        if key in seen: continue
        seen.add(key); p = el.get("center") or ({"lon": el["lon"], "lat": el["lat"]} if "lon" in el else None)
        if not p: continue
        t = el.get("tags", {}); a = t.get("amenity", "")
        wgt = 40 if a == "hospital" else 30 if a == "university" else 12 if a in ("school", "college", "townhall", "courthouse") else 6 if "office" in t else 3
        c = cells[cell_of(p["lon"], p["lat"])]; c[2] += wgt; c[3] += 1
print("squares", len(cells), flush=True)

with gzip.open(os.path.join(OUT, "roads.json.gz"), "wt", encoding="utf-8") as f:
    json.dump({"bbox": [W, S, E, N], "roads": list(roads.values())}, f, separators=(",", ":"))
with open(os.path.join(OUT, "cells.json"), "w") as f:
    json.dump({"cell": CELL, "kx": KX, "ky": KY, "cells": {k: [round(v[0], 1), v[1], round(v[2], 1), v[3]] for k, v in cells.items()},
               "made": time.strftime("%Y-%m-%d"), "source": "OpenStreetMap contributors, ODbL"}, f, separators=(",", ":"))
for f in os.listdir(OUT):   # the finished files replace the pieces
    if f.startswith("part-"): os.remove(os.path.join(OUT, f))
print("done", flush=True)

"""Builds a city's game world (streets the vehicles drive on, districts, homes and jobs, industries, ferry piers)
straight from OpenStreetMap, in the same format as data/world.json. Used for cities added in the native game.

  streets: main roads everywhere, smaller streets where they reach into areas the main roads miss, joined into a graph
  districts: named places (suburbs, quarters, neighbourhoods), at least 650 m apart
  blocks: 500 m squares; homes from residential floor area, jobs from workplaces and shops, scaled to the city's totals
  industries: from tools/native/cities.json, pulled next to a street
  piers: ferry terminals

usage: python build_world_osm.py <city> <dir with the osmium exports> <output dir>
Data © OpenStreetMap contributors, ODbL.
"""
import sys, os, json, math, collections

city, SRC, OUT = sys.argv[1:4]
C = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "cities.json")))[city]
W, S, E, N = C["bbox"]
LAT0 = (S + N) / 2
KX = math.cos(math.radians(LAT0)) * 111320; KY = 110540
def xy(c): return (c[0] * KX, c[1] * KY)
def ll(x, y): return (x / KX, y / KY)
def inb(c): return W <= c[0] <= E and S <= c[1] <= N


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
    if len(P) < 3: return list(range(len(P)))
    keep = [False] * len(P); keep[0] = keep[-1] = True; st = [(0, len(P) - 1)]
    while st:
        a, b = st.pop(); ax, ay = P[a]; bx, by = P[b]; dx, dy = bx - ax, by - ay; l2 = dx * dx + dy * dy; m = 0; mi = -1
        for i in range(a + 1, b):
            px, py = P[i]; t = 0 if l2 == 0 else max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / l2))
            d = math.hypot(px - (ax + t * dx), py - (ay + t * dy))
            if d > m: m = d; mi = i
        if m > tol: keep[mi] = True; st.append((a, mi)); st.append((mi, b))
    return [i for i, k in enumerate(keep) if k]


def centre(g):
    t, c = g["type"], g["coordinates"]
    if t == "Point": return c
    ring = c[0] if t == "Polygon" else c[0][0] if t == "MultiPolygon" else c if t == "LineString" else None
    if not ring: return None
    return [sum(p[0] for p in ring) / len(ring), sum(p[1] for p in ring) / len(ring)]


def ring_area(ring):
    P = [xy(p) for p in ring]; return abs(sum(P[i - 1][0] * P[i][1] - P[i][0] * P[i - 1][1] for i in range(len(P)))) / 2


# ---------------------------------------------------------------- streets
MAIN = {"motorway", "trunk", "primary", "secondary"}
MINOR = {"tertiary", "unclassified", "residential", "living_street"}
HOLE = 260.0
ways = []
for f in features("roads.geojsonseq"):
    t = f.get("properties", {}); hw = str(t.get("highway", "")); base = hw.replace("_link", "")
    if base not in MAIN and base not in MINOR: continue
    if t.get("area") == "yes" or t.get("access") in ("private", "no") or t.get("tunnel") == "building_passage": continue
    g = f["geometry"]; parts = [g["coordinates"]] if g["type"] == "LineString" else g["coordinates"] if g["type"] == "MultiLineString" else []
    for co in parts:
        if any(inb(c) for c in co): ways.append((base, hw == "motorway" or hw == "motorway_link", co))
print("ways", len(ways), flush=True)
G = 100.0; mgrid = set()
for base, mw, co in ways:
    if base in MAIN:
        for i in range(len(co) - 1):
            a, b = xy(co[i]), xy(co[i + 1]); n = max(1, int(math.hypot(b[0] - a[0], b[1] - a[1]) // 50))
            for k in range(n + 1):
                x = a[0] + (b[0] - a[0]) * k / n; y = a[1] + (b[1] - a[1]) * k / n; mgrid.add((int(x // G), int(y // G)))
R = int(math.ceil(HOLE / G))
def far(c):
    x, y = xy(c); gx, gy = int(x // G), int(y // G)
    return not any((gx + dx, gy + dy) in mgrid for dx in range(-R, R + 1) for dy in range(-R, R + 1) if dx * dx + dy * dy <= R * R)
keep = []
tert = 0
for base, mw, co in ways:
    if base in MAIN: keep.append((mw, co)); continue
    if base == "tertiary" and far(co[len(co) // 2]): keep.append((mw, co)); tert += 1; continue
    if any(far(c) for c in co[:: max(1, len(co) // 4)]): keep.append((mw, co))
print("kept ways", len(keep), "of", len(ways), flush=True)

# graph: shared OSM vertices are the same point, so equal coordinates join ways
key = lambda c: (round(c[0], 6), round(c[1], 6))
use = collections.Counter()
for mw, co in keep:
    for i, c in enumerate(co): use[key(c)] += 2 if i in (0, len(co) - 1) else 1
nodes = {}; nlist = []; adj = collections.defaultdict(list)
def nid(c):
    k = key(c)
    if k not in nodes: nodes[k] = len(nlist); nlist.append(xy(c))
    return nodes[k]
segs = []
for mw, co in keep:
    cur = [co[0]]
    for c in co[1:]:
        cur.append(c)
        if use[key(c)] > 1 and len(cur) > 1: segs.append((mw, cur)); cur = [c]
    if len(cur) > 1: segs.append((mw, cur))
for si, (mw, co) in enumerate(segs):
    a, b = nid(co[0]), nid(co[-1]); adj[a].append((b, si)); adj[b].append((a, si))
# largest connected piece
comp = {}; best = None; size = collections.Counter()
for s in adj:
    if s in comp: continue
    st = [s]; comp[s] = s
    while st:
        u = st.pop(); size[s] += 1
        for v, _ in adj[u]:
            if v not in comp: comp[v] = s; st.append(v)
main = size.most_common(1)[0][0]
print("pieces", len(size), "main share", round(size[main] / sum(size.values()), 3), flush=True)
# contract chains through degree-2 nodes
deg = {u: len(adj[u]) for u in adj}
junction = {u for u in adj if comp[u] == main and deg[u] != 2}
used = set(); chains = []
for u in junction:
    for v, si in adj[u]:
        if si in used: continue
        used.add(si); mw = segs[si][0]; pts = [c for c in (segs[si][1] if nid(segs[si][1][0]) == u else segs[si][1][::-1])]
        prev, cur = u, v
        while cur not in junction:
            nxt = [(w, sj) for w, sj in adj[cur] if sj not in used]
            if not nxt: break
            w, sj = nxt[0]; used.add(sj); mw = mw and segs[sj][0]
            p2 = segs[sj][1] if nid(segs[sj][1][0]) == cur else segs[sj][1][::-1]
            pts += p2[1:]; prev, cur = cur, w
        if cur == u and len(pts) < 4: continue
        chains.append((u, cur, mw, pts))
jid = {}; gnodes = []
def jn(u):
    if u not in jid: jid[u] = len(gnodes); gnodes.append(ll(*nlist[u]))
    return jid[u]
edges = []; km = 0
for a, b, mw, pts in chains:
    P = [xy(c) for c in pts]; idx = simplify(P, 5.0)
    km += sum(math.hypot(P[i][0] - P[i - 1][0], P[i][1] - P[i - 1][1]) for i in range(1, len(P)))
    e = [jn(a), jn(b), encode([(round(pts[i][0], 5), round(pts[i][1], 5)) for i in idx])]
    if mw: e.append(1)
    edges.append(e)
print("graph nodes", len(gnodes), "edges", len(edges), "km", round(km / 1000), "motorway pieces", sum(len(e) > 3 for e in edges), flush=True)

# ---------------------------------------------------------------- districts
RANK = {"suburb": 0, "town": 0, "quarter": 1, "village": 2, "neighbourhood": 2}
places = []
for f in features("places.geojsonseq"):
    t = f.get("properties", {}); nm = t.get("name:tr") or t.get("name")
    if t.get("place") in RANK and nm and f["geometry"]["type"] == "Point" and inb(f["geometry"]["coordinates"]):
        places.append((RANK[t["place"]], nm, f["geometry"]["coordinates"]))
places.sort(key=lambda p: p[0])
dist = []; dgrid = collections.defaultdict(list); D = 650.0
for r, nm, c in places:
    x, y = xy(c); k = (int(x // D), int(y // D))
    if any(math.hypot(dist[i][3] - x, dist[i][4] - y) < D for dx in (-1, 0, 1) for dy in (-1, 0, 1) for i in dgrid[(k[0] + dx, k[1] + dy)]): continue
    dgrid[k].append(len(dist)); dist.append([nm, c[0], c[1], x, y])
names = collections.Counter(); districts = []
for d in dist:
    names[d[0]] += 1; districts.append([d[0] if names[d[0]] == 1 else f"{d[0]} {names[d[0]]}", round(d[1], 5), round(d[2], 5)])
print("districts", len(districts), flush=True)

# ---------------------------------------------------------------- homes and jobs per 500 m square
HOME = {"apartments": 5.0, "residential": 3.0, "house": 1.0, "detached": 1.0, "semidetached_house": 1.0, "terrace": 1.5, "dormitory": 4.0, "yes": 1.6}
WORKB = {"commercial": 4.0, "office": 6.0, "retail": 3.0, "industrial": 4.0, "warehouse": 2.0, "hospital": 25.0, "school": 6.0, "university": 15.0,
         "college": 8.0, "hotel": 6.0, "public": 5.0, "government": 6.0, "civic": 4.0, "kindergarten": 2.0, "train_station": 4.0, "supermarket": 4.0}
AMEN = {"restaurant", "cafe", "fast_food", "bar", "pub", "bank", "pharmacy", "clinic", "doctors", "dentist", "hospital", "school", "university", "college",
        "marketplace", "cinema", "theatre", "police", "townhall", "courthouse", "post_office", "library", "kindergarten", "fuel"}
CELL = 500.0
cells = collections.defaultdict(lambda: [0.0, 0.0, 0.0, 0.0, 0.0])   # home, work, sum x, sum y, weight
def lv(t):
    try: return max(1.0, min(40.0, float(str(t.get("building:levels", "")).split(";")[0].replace(",", "."))))
    except ValueError: return None
for f in features("bld.geojsonseq"):
    t = f.get("properties", {}); b = t.get("building")
    if not b or b == "no": continue
    g = f["geometry"]; ring = g["coordinates"][0] if g["type"] == "Polygon" else g["coordinates"][0][0] if g["type"] == "MultiPolygon" else None
    if not ring: continue
    c0 = centre(g)
    if not inb(c0): continue
    a = min(4000.0, ring_area(ring)); L = lv(t)
    x, y = xy(c0); c = cells[(int(x // CELL), int(y // CELL))]
    if b in WORKB: c[1] += WORKB[b] * a / 100 * (L / 3 if L else 1)
    else: c[0] += a / 100 * (L if L else HOME.get(b, 1.6) * 2.5) * (0.5 if b in ("house", "detached") else 1)
    c[2] += x; c[3] += y; c[4] += 1
for f in features("poi.geojsonseq"):
    t = f.get("properties", {}); a = t.get("amenity", "")
    if not (t.get("shop") or t.get("office") or t.get("craft") or t.get("healthcare") or a in AMEN or t.get("tourism") in ("hotel", "hostel", "museum")): continue
    c0 = centre(f["geometry"])
    if not c0 or not inb(c0): continue
    w = 40 if a == "hospital" else 30 if a == "university" else 12 if a in ("school", "college", "townhall", "courthouse") else 6 if t.get("office") else 3
    x, y = xy(c0); c = cells[(int(x // CELL), int(y // CELL))]; c[1] += w * 4
th = sum(c[0] for c in cells.values()) or 1; tw = sum(c[1] for c in cells.values()) or 1
fp, fj = C["people"] / th, C["jobs"] / tw
blocks = []
for k, c in cells.items():
    p, j = round(c[0] * fp), round(c[1] * fj)
    if p < 40 and j < 15: continue
    x, y = (c[2] / c[4], c[3] / c[4]) if c[4] else ((k[0] + 0.5) * CELL, (k[1] + 0.5) * CELL)
    di = min(range(len(dist)), key=lambda i: (dist[i][3] - x) ** 2 + (dist[i][4] - y) ** 2)
    lo, la = ll(x, y); blocks.append([round(lo, 5), round(la, 5), p, j, di, districts[di][0]])
print("blocks", len(blocks), "people", sum(b[2] for b in blocks), "jobs", sum(b[3] for b in blocks), flush=True)

# ---------------------------------------------------------------- industries and piers
gxy = [xy(g) for g in gnodes]; ngrid = collections.defaultdict(list)
for i, (x, y) in enumerate(gxy): ngrid[(int(x // 500), int(y // 500))].append(i)
def nearest(x, y):
    k = (int(x // 500), int(y // 500)); bd = 1e18; bi = -1
    for r in range(0, 8):
        for dx in range(-r, r + 1):
            for dy in range(-r, r + 1):
                if max(abs(dx), abs(dy)) != r: continue
                for i in ngrid.get((k[0] + dx, k[1] + dy), ()):
                    d = math.hypot(gxy[i][0] - x, gxy[i][1] - y)
                    if d < bd: bd, bi = d, i
        if bi >= 0 and bd < r * 500: break
    return bi, bd
industries = []
for t, nm, lo, la in C["industries"]:
    if not inb((lo, la)): print("outside the map:", nm); continue
    x, y = xy((lo, la)); i, d = nearest(x, y)
    if i >= 0 and d > 250: f = 200 / d; x, y = gxy[i][0] + (x - gxy[i][0]) * f, gxy[i][1] + (y - gxy[i][1]) * f
    lo, la = ll(x, y); industries.append([t, nm, round(lo, 5), round(la, 5), 1])
piers = []
for f in features("poi.geojsonseq"):
    t = f.get("properties", {})
    if t.get("amenity") != "ferry_terminal": continue
    c0 = centre(f["geometry"]); nm = t.get("name:tr") or t.get("name")
    if not c0 or not inb(c0) or not nm: continue
    nm = nm.replace(" Vapur İskelesi", "").replace(" İskelesi", "").replace(" Feribot", "").strip()
    x, y = xy(c0)
    if any(math.hypot(x - xy(p[1:])[0], y - xy(p[1:])[1]) < 350 for p in piers): continue
    piers.append([nm, round(c0[0], 5), round(c0[1], 5)])
print("industries", len(industries), "piers", len(piers), [p[0] for p in piers][:40], flush=True)

os.makedirs(OUT, exist_ok=True)
json.dump({"bbox": [W, S, E, N], "nodes": [[round(a, 5), round(b, 5)] for a, b in gnodes], "edges": edges, "districts": districts,
           "blocks": blocks, "industries": industries, "piers": piers, "real": [], "bp0": [b[2] for b in blocks], "bj0": [b[3] for b in blocks], "dv": 2,
           "osm": "Streets, buildings and workplaces © OpenStreetMap contributors (ODbL)"},
          open(os.path.join(OUT, "world.json"), "w"), ensure_ascii=False, separators=(",", ":"))
print("world written", os.path.getsize(os.path.join(OUT, "world.json")) // 1024, "KB")

"""Builds izmir-game/data/world.json: road graph, population blocks, districts, industries, piers, real rail for reference.
usage: python3 -I build_world.py <pack dir> <out json>"""
import sys, json, math, collections
p, out = sys.argv[1], sys.argv[2]
W, E, S_, N_ = 26.80, 27.50, 38.14, 38.68
KX = math.cos(math.radians(38.4)) * 111320; KY = 110540
def xy(c): return (c[0] * KX, c[1] * KY)
def ll(x, y): return (x / KX, y / KY)
inb = lambda c: W <= c[0] <= E and S_ <= c[1] <= N_
STOPS = json.load(open(p + "/geojson/stops.geojson"))["features"]
LINES = json.load(open(p + "/geojson/lines.geojson"))["features"]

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

# ---------- road graph from every bus and tram route (these are the streets vehicles really use)
SNAP = 22.0; STEP = 14.0
nodes = []; grid = collections.defaultdict(list); adj = collections.defaultdict(set)
def node_at(x, y):
    kx, ky = int(x // SNAP), int(y // SNAP); best = -1; bd = SNAP
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for i in grid.get((kx + dx, ky + dy), ()):
                d = math.hypot(nodes[i][0] - x, nodes[i][1] - y)
                if d < bd: bd = d; best = i
    if best < 0:
        nodes.append((x, y)); best = len(nodes) - 1; grid[(kx, ky)].append(best)
    return best
for f in LINES:
    if f["properties"]["mode"] not in ("BUS", "TRAM"): continue
    prev = -1; last = None
    for c in f["geometry"]["coordinates"]:
        if not inb(c): prev = -1; last = None; continue
        x, y = xy(c)
        pts = [(x, y)]
        if last is not None:
            d = math.hypot(x - last[0], y - last[1]); n = max(1, int(d // STEP))
            if d > 600: prev = -1; n = 1   # data gap
            pts = [(last[0] + (x - last[0]) * k / n, last[1] + (y - last[1]) * k / n) for k in range(1, n + 1)]
        for q in pts:
            cur = node_at(*q)
            if prev >= 0 and cur != prev: adj[prev].add(cur); adj[cur].add(prev)
            prev = cur
        last = (x, y)
# keep the largest connected component
comp = {}; sizes = collections.Counter()
for s in range(len(nodes)):
    if s in comp or s not in adj: continue
    st = [s]; comp[s] = s
    while st:
        u = st.pop(); sizes[s] += 1
        for v in adj[u]:
            if v not in comp: comp[v] = s; st.append(v)
main = sizes.most_common(1)[0][0]
print("raw nodes", len(nodes), "components", len(sizes), "main share", sizes[main] / sum(sizes.values()))
# contract chains of degree-2 nodes into edges with geometry
junction = {u for u in adj if comp.get(u) == main and len(adj[u]) != 2}
edges = []; seen = set()
for u in junction:
    for v in adj[u]:
        if (u, v) in seen: continue
        chain = [u, v]; seen.add((u, v))
        while chain[-1] not in junction:
            a, b = chain[-2], chain[-1]; nxt = [w for w in adj[b] if w != a][0]; chain.append(nxt)
        seen.add((chain[-1], chain[-2]))
        if chain[0] == chain[-1] and len(chain) < 4: continue
        edges.append(chain)
jid = {}; gnodes = []
def jn(u):
    if u not in jid: jid[u] = len(gnodes); gnodes.append(ll(*nodes[u]))
    return jid[u]
gedges = []; total = 0
for ch in edges:
    P = [nodes[i] for i in ch]; idx = simplify(P, 5.0)
    co = [ll(*P[i]) for i in idx]
    total += sum(math.hypot(P[i][0] - P[i - 1][0], P[i][1] - P[i - 1][1]) for i in range(1, len(P)))
    gedges.append([jn(ch[0]), jn(ch[-1]), encode([(round(a, 5), round(b, 5)) for a, b in co])])
print("graph nodes", len(gnodes), "edges", len(gedges), "km", round(total / 1000))

# ---------- districts (named clusters) and population blocks (500 m cells)
R = 1200.0
pts = [(f["geometry"]["coordinates"], f["properties"]) for f in STOPS if inb(f["geometry"]["coordinates"])]
pts.sort(key=lambda t: -(len(t[1]["lines"]) + (1000 if t[1]["mode"] != "BUS" else 0)))
dg = collections.defaultdict(list); cen = []
for co, pr in pts:
    x, y = xy(co); k = (int(x // R), int(y // R)); best = None; bd = R
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for i in dg[(k[0] + dx, k[1] + dy)]:
                d = math.hypot(cen[i]["x"] - x, cen[i]["y"] - y)
                if d < bd: bd = d; best = i
    if best is None:
        cen.append({"x": x, "y": y, "c": co, "name": pr["name"], "lines": set(), "rail": False}); best = len(cen) - 1; dg[k].append(best)
    cen[best]["lines"].update(pr["lines"]); cen[best]["rail"] |= pr["mode"] != "BUS"
dist_ = [c for c in cen if len(c["lines"]) >= 6 or c["rail"]]
names = collections.Counter(); districts = []
for c in dist_:
    names[c["name"]] += 1
    districts.append([c["name"] if names[c["name"]] == 1 else f'{c["name"]} {names[c["name"]]}', round(c["c"][0], 5), round(c["c"][1], 5)])
CELL = 500.0; cells = {}
for co, pr in pts:
    x, y = xy(co); k = (int(x // CELL), int(y // CELL))
    c = cells.setdefault(k, {"n": 0, "j": 0.0, "best": (-1, ""), "sx": 0, "sy": 0})
    L = len(pr["lines"]); rail = pr["mode"] != "BUS"
    c["n"] += 1; c["sx"] += x; c["sy"] += y
    c["j"] += max(0, L - 1) ** 1.45 + (40 if rail else 0)
    sc = L + (500 if rail else 0)
    if sc > c["best"][0]: c["best"] = (sc, pr["name"])
blocks = []
for k, c in cells.items():
    x, y = c["sx"] / c["n"], c["sy"] / c["n"]
    pop = round(260 * c["n"] ** 0.9); jobs = round(6.5 * c["j"])
    d = min(range(len(dist_)), key=lambda i: (dist_[i]["x"] - x) ** 2 + (dist_[i]["y"] - y) ** 2)
    lo, la = ll(x, y)
    blocks.append([round(lo, 5), round(la, 5), pop, jobs, d, c["best"][1]])
tp = sum(b[2] for b in blocks); tj = sum(b[3] for b in blocks)
print("districts", len(districts), "blocks", len(blocks), "pop", tp, "jobs", tj)
print("top jobs", sorted(((b[3], b[5]) for b in blocks), reverse=True)[:8])

# ---------- industries (real industrial zones and farm plains, approximate positions) snapped near a road
IND = [("farm", "Menemen Ovası", 27.03, 38.60), ("farm", "Kemalpaşa Bağları", 27.41, 38.43), ("farm", "Torbalı Ovası", 27.35, 38.17),
       ("farm", "Menderes Seraları", 27.13, 38.25), ("farm", "Sasalı Çiftlikleri", 26.95, 38.49), ("farm", "Kaynaklar Bahçeleri", 27.30, 38.36),
       ("factory", "Çiğli AOSB", 27.04, 38.48), ("factory", "Kemalpaşa OSB", 27.33, 38.43), ("factory", "Pınarbaşı Sanayi", 27.24, 38.43),
       ("factory", "Gaziemir Serbest Bölge", 27.13, 38.32), ("port", "Alsancak Limanı", 27.155, 38.45)]
industries = []
for t, nm, lo, la in IND:
    x, y = xy((lo, la)); bd = 1e18; bn = None
    for g in gnodes:
        gx, gy = xy(g); d = math.hypot(gx - x, gy - y)
        if d < bd: bd = d; bn = (gx, gy)
    if bd > 250:  # pull it to 200 m from the nearest road so a road stop can always reach it
        f = 200 / bd; x, y = bn[0] + (x - bn[0]) * f, bn[1] + (y - bn[1]) * f
    lo, la = ll(x, y); industries.append([t, nm, round(lo, 5), round(la, 5)]); print(t, nm, "road dist", round(bd))
piers = [[f["properties"]["name"], *[round(v, 5) for v in f["geometry"]["coordinates"]]] for f in STOPS if f["properties"]["mode"] == "FERRY"]
real = []
for f in LINES:
    pr = f["properties"]
    if pr["mode"] in ("METRO", "IZBAN", "TRAM") and pr["direction"] == 1:
        co = [c for c in f["geometry"]["coordinates"] if inb(c)]
        P = [xy(c) for c in co]; idx = simplify(P, 8.0)
        real.append([pr["mode"], pr["name"], encode([co[i] for i in idx])])
json.dump({"bbox": [W, S_, E, N_], "nodes": [[round(a, 5), round(b, 5)] for a, b in gnodes], "edges": gedges, "districts": districts,
           "blocks": blocks, "industries": industries, "piers": piers, "real": real}, open(out, "w"), ensure_ascii=False, separators=(",", ":"))
print("piers", piers)

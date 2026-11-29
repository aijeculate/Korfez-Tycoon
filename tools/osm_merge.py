"""Merges the OpenStreetMap download (tools/osm, from osm_fetch.py) into data/world.json.

- streets: adds OSM streets the game doesn't have yet (more than 30 m from any existing road), joined to the
  existing network, then rebuilds the street graph the same way the original build did
- homes and jobs: re-estimates each 500 m block from buildings, shops and offices, blended with the
  old estimate from bus stops, scaled so the city's totals stay the same; adds blocks where OSM shows
  people but the bus data had none
- keeps the old block values (bp0, bj0) so saved games can carry their growth over

usage: python3 tools/osm_merge.py data/world.json tools/osm data/world.json
"""
import sys, json, gzip, math, collections

src, osm_dir, out = sys.argv[1], sys.argv[2], sys.argv[3]
world = json.load(open(src, encoding="utf-8"))
if world.get("dv", 1) >= 2 and "edges0" in world:   # merge again from the original graph, not on top of an earlier merge
    base_edges, base_nodes = world["edges0"], world["nodes0"]
else:
    base_edges, base_nodes = world["edges"], world["nodes"]
OS = json.load(gzip.open(osm_dir + "/roads.json.gz", "rt", encoding="utf-8"))
OC = json.load(open(osm_dir + "/cells.json"))
KX = math.cos(math.radians(38.4)) * 111320; KY = 110540
W, S, E, N = world["bbox"]


def decode(s):
    out = []; i = 0; lat = lon = 0
    while i < len(s):
        vals = []
        for _ in range(2):
            sh = r = 0
            while True:
                b = ord(s[i]) - 63; i += 1; r |= (b & 0x1f) << sh; sh += 5
                if b < 0x20: break
            vals.append(~(r >> 1) if r & 1 else r >> 1)
        lat += vals[0]; lon += vals[1]; out.append((lon / 1e5, lat / 1e5))
    return out


def encode(coords):
    res = []; pl = [0, 0]
    for lon, lat in coords:
        for i, v in enumerate((round(lat * 1e5), round(lon * 1e5))):
            d = v - pl[i]; pl[i] = v; d = ~(d << 1) if d < 0 else d << 1
            while d >= 0x20: res.append(chr((0x20 | (d & 0x1f)) + 63)); d >>= 5
            res.append(chr(d + 63))
    return "".join(res)


def xy(c): return (c[0] * KX, c[1] * KY)
def ll(x, y): return (x / KX, y / KY)


def dens(P, step):  # points every `step` metres along a polyline in metres
    out = [P[0]]
    for a, b in zip(P, P[1:]):
        d = math.hypot(b[0] - a[0], b[1] - a[1]); n = max(1, int(d // step))
        out += [(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n) for k in range(1, n + 1)]
    return out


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


inb = lambda c: W <= c[0] <= E and S <= c[1] <= N
# ---------- existing streets
old_lines = [[xy(base_nodes[a])] + [xy(c) for c in decode(p)[1:-1]] + [xy(base_nodes[b])] for a, b, p in base_edges]
G = 30.0; grid = collections.defaultdict(list)
for L in old_lines:
    for p in dens(L, 10.0): grid[(int(p[0] // G), int(p[1] // G))].append(p)


def near_old(p, r):
    kx, ky = int(p[0] // G), int(p[1] // G); rr = int(math.ceil(r / G))
    for dx in range(-rr, rr + 1):
        for dy in range(-rr, rr + 1):
            for q in grid.get((kx + dx, ky + dy), ()):
                if (q[0] - p[0]) ** 2 + (q[1] - p[1]) ** 2 <= r * r: return True
    return False


# ---------- the OSM streets the game is missing
# main roads are added wherever they're missing; smaller streets only where they reach into a real hole
# (somewhere more than HOLE metres from any road), so the map stays light enough for phones
COVER, HOLE = 30.0, 150.0; added = []; kept_m = collections.Counter()
MAJOR = {"motorway", "trunk", "primary", "secondary"}
RANK = {"motorway": 0, "trunk": 0, "primary": 1, "secondary": 1, "tertiary": 2, "unclassified": 3, "residential": 3, "living_street": 4}
order = sorted(OS["roads"], key=lambda r: RANK.get(r[0], 5))   # bigger roads first, so smaller streets see them


def take(cls, P):
    cov = [near_old(p, COVER) for p in P]
    i = 0
    while i < len(P):
        if cov[i]: i += 1; continue
        j = i
        while j < len(P) and not cov[j]: j += 1
        run = P[max(0, i - 1): min(len(P), j + 1)]   # one covered point at each end joins it to the network
        length = 10.0 * (j - i)
        if length >= 40:   # every missing stretch is a candidate; `need` marks the ones that reach into a hole
            need = cls in MAJOR or any(not near_old(p, HOLE) for p in P[i:j:3])
            added.append((run, need, cls, length))
            if need:   # streets checked after this one see it as cover
                for p in run: grid[(int(p[0] // G), int(p[1] // G))].append(p)
        i = j


for cls, poly in order:
    co = decode(poly)
    if not any(inb(c) for c in co): continue
    take(cls, dens([xy(c) for c in co], 10.0))
print("missing stretches found", len(added), "reaching into holes", sum(1 for a in added if a[1]))

# ---------- rebuild the street graph from old and new lines (as tools/build_world.py does)
SNAP = 22.0; STEP = 14.0
nodes = []; ngrid = collections.defaultdict(list); adj = collections.defaultdict(set)


def node_at(x, y, snap=SNAP):
    kx, ky = int(x // SNAP), int(y // SNAP); best = -1; bd = snap; rr = int(math.ceil(snap / SNAP))
    for dx in range(-rr, rr + 1):
        for dy in range(-rr, rr + 1):
            for i in ngrid.get((kx + dx, ky + dy), ()):
                d = math.hypot(nodes[i][0] - x, nodes[i][1] - y)
                if d < bd: bd = d; best = i
    if best < 0:
        nodes.append((x, y)); best = len(nodes) - 1; ngrid[(kx, ky)].append(best)
    return best


def add_line(L, end_snap=SNAP):
    pts = dens(L, STEP); prev = -1
    for k, q in enumerate(pts):
        cur = node_at(*q, end_snap if k in (0, len(pts) - 1) else SNAP)
        if prev >= 0 and cur != prev: adj[prev].add(cur); adj[cur].add(prev)
        prev = cur


for L in old_lines: add_line(L)
n_old = len(nodes)
want = set()
for run, need, cls, length in added:
    first = len(nodes); add_line(run, 40.0)   # the ends reach a little further so they meet the old street they came from
    if need:
        want.update(range(first, len(nodes))); kept_m[cls] += length
# keep the streets that reach into holes, plus the shortest way from each of them back to the old network
import heapq
dist = {}; par = {}; pq = []
for u in range(n_old):
    if u in adj: dist[u] = 0.0; pq.append((0.0, u))
heapq.heapify(pq)
while pq:
    d, u = heapq.heappop(pq)
    if d > dist.get(u, 1e18): continue
    for v in adj[u]:
        nd = d + math.hypot(nodes[u][0] - nodes[v][0], nodes[u][1] - nodes[v][1])
        if nd < dist.get(v, 1e18): dist[v] = nd; par[v] = u; heapq.heappush(pq, (nd, v))
keep = set(range(n_old))
for u in want:
    if u not in dist: continue   # not connected to anything: drop it
    while u not in keep: keep.add(u); u = par[u]
for u in list(adj):
    if u not in keep: del adj[u]
    else: adj[u] = {v for v in adj[u] if v in keep}
print("OSM streets kept (km):", {k: round(v / 1000) for k, v in kept_m.most_common()}, "nodes kept", len(keep) - n_old)
comp = {}; sizes = collections.Counter()
for s in range(len(nodes)):
    if s in comp or s not in adj: continue
    st = [s]; comp[s] = s
    while st:
        u = st.pop(); sizes[s] += 1
        for v in adj[u]:
            if v not in comp: comp[v] = s; st.append(v)
main = sizes.most_common(1)[0][0]
print("raw nodes", len(nodes), "main share", round(sizes[main] / sum(sizes.values()), 3))
junction = {u for u in adj if comp.get(u) == main and len(adj[u]) != 2}
loops = [u for u in adj if comp.get(u) == main and not junction & {u}]
chains = []; seen = set()
for u in junction:
    for v in adj[u]:
        if (u, v) in seen: continue
        ch = [u, v]; seen.add((u, v))
        while ch[-1] not in junction:
            a, b = ch[-2], ch[-1]; nxt = [w for w in adj[b] if w != a][0]; ch.append(nxt); seen.add((ch[-2], ch[-1]))
        seen.add((ch[-1], ch[-2]))
        if ch[0] == ch[-1] and len(ch) < 4: continue
        chains.append(ch)
jid = {}; gnodes = []


def jn(u):
    if u not in jid: jid[u] = len(gnodes); gnodes.append(ll(*nodes[u]))
    return jid[u]


gedges = []; km = 0
for ch in chains:
    P = [nodes[i] for i in ch]; idx = simplify(P, 5.0)
    km += sum(math.hypot(P[i][0] - P[i - 1][0], P[i][1] - P[i - 1][1]) for i in range(1, len(P)))
    gedges.append([jn(ch[0]), jn(ch[-1]), encode([(round(a, 5), round(b, 5)) for a, b in (ll(*P[i]) for i in idx)])])
print("graph: nodes", len(base_nodes), "->", len(gnodes), "edges", len(base_edges), "->", len(gedges), "km", round(km / 1000))
# motorways (and their ramps): vehicles drive on them, but nobody can build a stop there
MG = 20.0; mgrid = collections.defaultdict(list)
for cls, poly in OS["roads"]:
    if cls != "motorway": continue
    for p in dens([xy(c) for c in decode(poly)], 8.0): mgrid[(int(p[0] // MG), int(p[1] // MG))].append(p)


def on_mway(p, r=18.0):
    kx, ky = int(p[0] // MG), int(p[1] // MG)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for q in mgrid.get((kx + dx, ky + dy), ()):
                if (q[0] - p[0]) ** 2 + (q[1] - p[1]) ** 2 <= r * r: return True
    return False


hw_km = 0; dpts = []
for ge in gedges:
    P = dens([xy(c) for c in decode(ge[2])], 10.0); dpts.append(P)
    if sum(on_mway(p) for p in P) >= 0.85 * len(P):
        ge.append(1); hw_km += 10 * len(P)
# pieces at junctions bend away from OSM's line: a short piece with motorway at both ends that mostly follows it is motorway too
at = collections.defaultdict(list)
for k, ge in enumerate(gedges): at[ge[0]].append(k); at[ge[1]].append(k)
for _ in range(3):
    for k, ge in enumerate(gedges):
        if len(ge) > 3 or 10 * len(dpts[k]) > 600: continue
        ends = [[j for j in at[n] if j != k] for n in ge[:2]]
        if all(e and all(len(gedges[j]) > 3 for j in e) for e in ends) and sum(on_mway(p, 30.0) for p in dpts[k]) >= 0.4 * len(dpts[k]):
            ge.append(1); hw_km += 10 * len(dpts[k])
print("motorway km (no stops)", round(hw_km / 1000))

# ---------- homes and jobs
blocks = world["blocks"]
if "bp0" in world:   # start from the original bus-stop estimate every time
    n0 = len(world["bp0"]); blocks = [b[:] for b in blocks[:n0]]
    for b, p, j in zip(blocks, world["bp0"], world["bj0"]): b[2] = p; b[3] = j
bp0 = [b[2] for b in blocks]; bj0 = [b[3] for b in blocks]
cells = OC["cells"]; C = 500.0
agg = collections.defaultdict(lambda: [0.0, 0, 0.0, 0])
for k, v in cells.items():
    x, y = (int(t) for t in k.split(",")); kk = (int(x * 250 // C), int(y * 250 // C)); a = agg[kk]
    for i in range(4): a[i] += v[i]
key = lambda lon, lat: (int(lon * KX // C), int(lat * KY // C))
bkey = [key(b[0], b[1]) for b in blocks]
both = [(i, agg[k]) for i, k in enumerate(bkey) if k in agg and agg[k][1] >= 8]
kH = sum(blocks[i][2] for i, _ in both) / max(1, sum(a[0] for _, a in both))
kJ = sum(blocks[i][3] for i, _ in both) / max(1, sum(a[2] for _, a in both))
print("blocks", len(blocks), "with OSM coverage", len(both), "people per home unit", round(kH, 1), "jobs per work unit", round(kJ, 2))
MIX = 0.7
for i, a in both:
    b = blocks[i]; b[2] = (1 - MIX) * b[2] + MIX * kH * a[0]; b[3] = (1 - MIX) * b[3] + MIX * kJ * a[2]
# blocks where OSM shows people but the bus data had none
have = set(bkey); new = 0
dists = world["districts"]
for k, a in agg.items():
    if k in have or a[1] < 25: continue
    pop, jobs = MIX * kH * a[0], MIX * kJ * a[2]
    if pop + jobs < 300: continue
    lon, lat = ll((k[0] + 0.5) * C, (k[1] + 0.5) * C)
    if not inb((lon, lat)): continue
    d = min(range(len(dists)), key=lambda i: (dists[i][1] - lon) ** 2 * 0.62 + (dists[i][2] - lat) ** 2)
    blocks.append([round(lon, 5), round(lat, 5), pop, jobs, d, dists[d][0]]); new += 1
tp0, tj0 = sum(bp0), sum(bj0); tp, tj = sum(b[2] for b in blocks), sum(b[3] for b in blocks)
for b in blocks: b[2] = round(b[2] * tp0 / tp); b[3] = round(b[3] * tj0 / tj)
print("new blocks", new, "people", tp0, "jobs", tj0, "(totals kept)")

world.setdefault("nodes0", base_nodes); world.setdefault("edges0", base_edges)
world["nodes"] = [[round(a, 5), round(b, 5)] for a, b in gnodes]; world["edges"] = gedges
world["blocks"] = blocks; world["bp0"] = bp0; world["bj0"] = bj0; world["dv"] = 2
world["osm"] = "Streets, buildings and workplaces © OpenStreetMap contributors (ODbL), " + OC.get("made", "")
del world["nodes0"], world["edges0"]   # not shipped: the original graph can be rebuilt from git history
json.dump(world, open(out, "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
print("wrote", out)

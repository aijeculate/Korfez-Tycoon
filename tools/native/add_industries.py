"""Adds industries found in OpenStreetMap to a city's world.json (appended, so saved games keep their indices).

Reads ind.geojsonseq (industrial estates, quarries, orchards, vineyards, greenhouses, farmland, power plants, ports,
works, aquaculture) and area.geojsonseq (big forests). Each feature gets a game industry type from its tags and name;
features of the same type closer than 2.5 km merge into the biggest one, and nothing lands within 2 km of an industry
of the same type that is already there. Positions are pulled within 200 m of a street so a stop can serve them.

usage: python add_industries.py <city> <dir with the osmium exports> <world.json to update>
Data © OpenStreetMap contributors, ODbL.
"""
import sys, os, json, math, collections

city, SRC, WORLD = sys.argv[1:4]
C = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "cities.json")))[city]
W, S, E, N = C["bbox"]
LAT0 = (S + N) / 2
KX = math.cos(math.radians(LAT0)) * 111320; KY = 110540
def xy(c): return (c[0] * KX, c[1] * KY)
def ll(x, y): return (x / KX, y / KY)
def inb(c): return W <= c[0] <= E and S <= c[1] <= N
MAX_NEW = C.get("maxNewIndustries", 160)


def features(name):
    p = os.path.join(SRC, name)
    if not os.path.exists(p): return
    with open(p, encoding="utf-8") as f:
        for line in f:
            line = line.strip().lstrip("\x1e")
            if line: yield json.loads(line)


def rings(g):
    t = g["type"]
    if t == "Polygon": return [g["coordinates"][0]]
    if t == "MultiPolygon": return [p[0] for p in g["coordinates"]]
    return []


def area_c(g):
    """area in m² and centroid (lon, lat) of the outer rings"""
    A = 0.0; cx = cy = 0.0
    for r in rings(g):
        P = [xy(p) for p in r]
        a = 0.0; x = y = 0.0
        for i in range(len(P)):
            x0, y0 = P[i - 1]; x1, y1 = P[i]; c = x0 * y1 - x1 * y0
            a += c; x += (x0 + x1) * c; y += (y0 + y1) * c
        if abs(a) < 1e-9: continue
        A += abs(a) / 2; cx += x / (3 * a) * abs(a) / 2; cy += y / (3 * a) * abs(a) / 2
    if A <= 0:
        if g["type"] == "Point": return 0.0, g["coordinates"]
        return 0.0, None
    return A, ll(cx / A, cy / A)


KEYS = [("organize sanayi", "factory"), ("osb", "factory"), ("sanayi sitesi", "factory"), ("lojistik", "logistics"), ("depo", "logistics"),
        ("antrepo", "logistics"), ("gıda", "food"), ("un fabrik", "food"), ("yağ", "food"), ("süt", "dairy"), ("mandıra", "dairy"),
        ("tekstil", "textile"), ("konfeksiyon", "textile"), ("iplik", "textile"), ("mermer", "quarry"), ("taş ocağı", "quarry"), ("maden", "oremine"),
        ("kömür", "coalmine"), ("çimento", "cement"), ("beton", "cement"), ("demir", "steel"), ("çelik", "steel"), ("tersane", "steel"),
        ("hurda", "scrapyard"), ("kereste", "sawmill"), ("mobilya", "sawmill"), ("orman", "sawmill"), ("oyuncak", "toys"), ("liman", "port"),
        ("port", "port"), ("santral", "power"), ("termik", "power"), ("balık", "fishery"), ("seracılık", "greenhouse"), ("sera", "greenhouse")]
IND_TAG = {"food": "food", "bakery": "food", "brewery": "food", "dairy": "dairy", "textile": "textile", "steel": "steel", "metal": "steel",
           "metal_processing": "steel", "shipyard": "steel", "cement": "cement", "concrete": "cement", "warehouse": "logistics", "logistics": "logistics",
           "depot": "logistics", "scrap_yard": "scrapyard", "sawmill": "sawmill", "wood": "sawmill", "furniture": "sawmill", "port": "port",
           "oil": "factory", "chemical": "factory", "factory": "factory", "machine_shop": "factory", "automotive": "factory", "electrical": "factory",
           "aquaculture": "fishery", "mine": "oremine", "quarry": "quarry"}


def classify(t, area):
    """(type, minimum area m²) or None"""
    name = (t.get("name:tr") or t.get("name") or "").lower()
    lu = t.get("landuse"); ind = t.get("industrial"); mm = t.get("man_made")
    if t.get("power") == "plant":
        src = t.get("plant:source", "")
        return ("power", 20000) if src in ("coal", "gas", "oil", "") else None
    if lu == "quarry":
        res = t.get("resource", "")
        return ("coalmine" if "coal" in res else "oremine" if any(k in res for k in ("ore", "iron", "copper", "metal")) else "quarry", 30000)
    if lu == "vineyard": return ("vineyard", 40000)
    if lu == "orchard":
        tr = t.get("trees", "") + t.get("produce", "")
        return ("olive" if "olive" in tr or (city == "izmir" and not tr) else "farm", 50000)
    if lu == "greenhouse_horticulture": return ("greenhouse", 15000)
    if lu == "aquaculture": return ("fishery", 5000)
    if lu == "farmland":
        crop = t.get("crop", "")
        return ("cotton" if "cotton" in crop else "farm", 250000)
    if lu == "farmyard" and ("süt" in name or "mandıra" in name or t.get("produce") == "milk"): return ("dairy", 5000)
    if lu == "port" or t.get("harbour") == "yes" or t.get("seamark:type") == "harbour" or ind == "port":
        return ("fishery" if "balık" in name or t.get("seamark:harbour:category") == "fishing" else "port", 60000)
    if ind in IND_TAG: return (IND_TAG[ind], 8000)
    for k, typ in KEYS:
        if k in name: return (typ, 8000)
    if mm == "works":
        p = t.get("product", "")
        for k, typ in (("food", "food"), ("milk", "dairy"), ("cement", "cement"), ("steel", "steel"), ("textile", "textile"), ("wood", "sawmill")):
            if k in p: return (typ, 5000)
        return ("factory", 15000)
    if lu == "industrial": return ("factory" if area > 400000 else "logistics", 150000)
    return None


world = json.load(open(WORLD))
old = world["industries"]
cand = []
for f in features("ind.geojsonseq"):
    t = f.get("properties", {}); g = f["geometry"]
    A, c = area_c(g)
    if not c or not inb(c): continue
    k = classify(t, A)
    if not k: continue
    typ, minA = k
    if A < minA and g["type"] != "Point": continue
    nm = t.get("name:tr") or t.get("name") or ""
    cand.append([typ, nm, c, A if A > 0 else minA])
# a few big forests for wood
forests = []
for f in features("area.geojsonseq"):
    t = f.get("properties", {})
    if t.get("landuse") != "forest" and t.get("natural") != "wood": continue
    A, c = area_c(f["geometry"])
    if c and inb(c) and A > 2.5e6: forests.append(["forest", t.get("name:tr") or t.get("name") or "", c, A])
forests.sort(key=lambda x: -x[3]); cand += forests[:12]
print("candidates", len(cand), collections.Counter(c[0] for c in cand), flush=True)

# biggest first; same type within 2.5 km merges; keep away from what is there already
cand.sort(key=lambda x: -x[3])
placed = [(o[0], xy((o[2], o[3]))) for o in old]
new = []
for typ, nm, c, A in cand:
    p = xy(c)
    if any(t2 == typ and math.hypot(p[0] - q[0], p[1] - q[1]) < 2500 for t2, q in placed): continue
    placed.append((typ, p)); new.append([typ, nm, c])
# not too many of one kind: farmland and logistics are everywhere
per = collections.Counter(); keep = []
CAP = {"farm": 28, "logistics": 14, "factory": 20, "olive": 20, "quarry": 14, "greenhouse": 14, "vineyard": 12, "scrapyard": 10, "port": 8}
for n in new:
    if per[n[0]] >= CAP.get(n[0], 14): continue
    per[n[0]] += 1; keep.append(n)
keep = keep[:MAX_NEW]

# each needs a place name and a street nearby
dists = [(d[0], xy((d[1], d[2]))) for d in world["districts"]]
nodes = [xy(n) for n in world["nodes"]]
grid = collections.defaultdict(list)
for i, (x, y) in enumerate(nodes): grid[(int(x // 500), int(y // 500))].append(i)
def nearest(x, y):
    k = (int(x // 500), int(y // 500)); bd = 1e18; bi = -1
    for r in range(0, 10):
        for dx in range(-r, r + 1):
            for dy in range(-r, r + 1):
                if max(abs(dx), abs(dy)) != r: continue
                for i in grid.get((k[0] + dx, k[1] + dy), ()):
                    d = math.hypot(nodes[i][0] - x, nodes[i][1] - y)
                    if d < bd: bd, bi = d, i
        if bi >= 0 and bd < r * 500: break
    return bi, bd
added = []
for typ, nm, c in keep:
    x, y = xy(c)
    i, d = nearest(x, y)
    if i < 0 or d > 6000: continue
    if d > 250: f = 200 / d; x, y = nodes[i][0] + (x - nodes[i][0]) * f, nodes[i][1] + (y - nodes[i][1]) * f
    town = min(dists, key=lambda q: (q[1][0] - x) ** 2 + (q[1][1] - y) ** 2)[0]
    label = nm if 3 <= len(nm) <= 34 else town
    lo, la = ll(x, y); added.append([typ, label, round(lo, 5), round(la, 5), 1])
world["industries"] = old + added
json.dump(world, open(WORLD, "w"), ensure_ascii=False, separators=(",", ":"))
print("industries", len(old), "->", len(world["industries"]), collections.Counter(a[0] for a in added), flush=True)

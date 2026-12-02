"""Builds the map the native game draws, from OpenStreetMap, for one city.

The native game draws its own map in 3D instead of fetching one: flat from above when zoomed out, buildings standing
up when zoomed in. This script turns an OpenStreetMap extract (exported with osmium, see .github/workflows/native-data.yml)
and the coastline's land polygons into small binary files:

  map/ov.bin            the whole city for zoomed-out views: land, big water and green areas, main roads, railways
  map/c_<x>_<y>.bin     one 2 km square each, full detail: land use, every street, railways, buildings with heights
  map/labels.json       place names: [name, kind, x, y]
  map/meta.json         where the city is and which squares exist

Coordinates are metres east (x) and north (y) of the middle of the game area. Every .bin file is zlib-compressed:
  "KTM1", f32 origin x, f32 origin y, f32 metres per unit
  u16 areas;     each: u8 kind, u16 vertices, i16 x/y pairs, u32 indices, u16 triangle indices
  u32 lines;     each: u8 kind, u8 flags (1 bridge), u16 points, i16 x/y pairs
  u32 buildings; each: u8 kind, u8 height in metres, u8 points, i16 x/y pairs (outer ring, counter-clockwise)

usage: python build_map.py <city> <dir with the osmium exports> <output dir>
Data © OpenStreetMap contributors, ODbL. Land polygons © OpenStreetMap contributors, osmdata.openstreetmap.de.
"""
import sys, os, json, math, zlib, struct, collections, time
import numpy as np
import shapely
from shapely.geometry import shape, box, Polygon, MultiPolygon, LineString, MultiLineString, GeometryCollection
from shapely.strtree import STRtree
import mapbox_earcut as earcut

city, SRC, OUT = sys.argv[1:4]
C = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "cities.json")))[city]
W, S, E, N = C["extract"]; gW, gS, gE, gN = C["bbox"]
LON0, LAT0 = (gW + gE) / 2, (gS + gN) / 2
KX = math.cos(math.radians(LAT0)) * 111320; KY = 110540
CH = 2000.0
os.makedirs(os.path.join(OUT, "map"), exist_ok=True)
T0 = time.time()
def log(*a): print(f"[{time.time() - T0:6.0f}s]", *a, flush=True)


def proj(g):
    return shapely.transform(g, lambda a: np.column_stack(((a[:, 0] - LON0) * KX, (a[:, 1] - LAT0) * KY)))


def features(name):
    p = os.path.join(SRC, name)
    if not os.path.exists(p): log("missing", name); return
    with open(p, encoding="utf-8") as f:
        for line in f:
            line = line.strip().lstrip("\x1e")
            if line: yield json.loads(line)


# ---------------------------------------------------------------- kinds (the game's palette follows these numbers)
LAND, WATER, RES, COM, IND, PARK, FOREST, SCRUB, FARM, SAND, CEM, SPORT, CIVIC, PAVED = range(14)


def area_kind(t):
    lu, na, le, am = t.get("landuse"), t.get("natural"), t.get("leisure"), t.get("amenity")
    if na == "water" or lu in ("reservoir", "basin", "salt_pond") or t.get("waterway") in ("riverbank", "dock") or na == "bay": return WATER
    if na in ("beach", "sand", "bare_rock", "scree") : return SAND
    if lu == "forest" or na == "wood": return FOREST
    if na in ("scrub", "heath") or lu == "meadow" and t.get("meadow") == "scrub": return SCRUB
    if le in ("park", "garden", "playground", "dog_park", "nature_reserve") or lu in ("grass", "village_green", "recreation_ground") or na == "grassland": return PARK
    if lu in ("farmland", "orchard", "vineyard", "meadow", "farmyard", "allotments", "greenhouse_horticulture", "plant_nursery"): return FARM
    if lu == "cemetery" or am == "grave_yard": return CEM
    if le in ("pitch", "stadium", "sports_centre", "track", "golf_course"): return SPORT
    if am in ("school", "university", "college", "hospital", "kindergarten") or lu in ("education", "institutional"): return CIVIC
    if am == "parking" or t.get("highway") == "pedestrian" or t.get("place") == "square" or lu == "railway": return PAVED
    if lu in ("residential",): return RES
    if lu in ("commercial", "retail"): return COM
    if lu in ("industrial", "port", "construction", "brownfield", "quarry", "landfill", "military"): return IND
    return None


ROAD = {"motorway": 0, "trunk": 1, "primary": 2, "secondary": 3, "tertiary": 4, "unclassified": 5, "residential": 5, "living_street": 5, "road": 5,
        "service": 6, "pedestrian": 7}
RAIL = {"rail": 8, "narrow_gauge": 8, "preserved": 8, "light_rail": 9, "subway": 9, "monorail": 9, "funicular": 9, "tram": 10}
RIVER = {"river": 11, "canal": 11, "stream": 12}


def bkind(t):
    b = t.get("building", "yes")
    if b in ("commercial", "office", "retail", "hotel", "supermarket", "kiosk"): return 1
    if b in ("industrial", "warehouse", "factory", "manufacture", "hangar", "storage_tank"): return 2
    if b in ("school", "hospital", "university", "college", "public", "government", "civic", "train_station", "transportation", "kindergarten", "stadium"): return 3
    if b in ("mosque", "church", "chapel", "synagogue", "cathedral", "religious", "temple") or t.get("amenity") == "place_of_worship": return 4
    if b in ("garage", "garages", "shed", "roof", "hut", "cabin", "carport", "greenhouse", "container", "toilets", "service"): return 5
    return 0


def bheight(t, k):
    for key in ("height", "building:height"):
        v = t.get(key)
        if v:
            try: return max(2.5, min(250.0, float(str(v).split(";")[0].replace(",", ".").replace("m", "").strip())))
            except ValueError: pass
    lv = t.get("building:levels")
    if lv:
        try: return max(2.5, min(250.0, float(str(lv).split(";")[0].replace(",", ".")) * 3.1 + 1.0))
        except ValueError: pass
    return {0: 12.0, 1: 11.0, 2: 9.0, 3: 13.0, 4: 15.0, 5: 3.5}[k] if t.get("building") not in ("house", "detached", "semidetached_house", "bungalow") else 7.0


# ---------------------------------------------------------------- read everything
gbox = proj(box(W, S, E, N))
log("city", city, "metres", [round(v) for v in gbox.bounds])

areas = collections.defaultdict(list)
land = []
if os.path.exists(os.path.join(SRC, "land.geojson")):
    for f in json.load(open(os.path.join(SRC, "land.geojson")))["features"]:
        g = proj(shape(f["geometry"]))
        if not g.is_empty: land.append(g)
landU = shapely.make_valid(shapely.union_all(land)) if land else gbox
log("land parts", len(land))
for f in features("area.geojsonseq"):
    k = area_kind(f.get("properties", {}))
    if k is None: continue
    try: g = proj(shape(f["geometry"]))
    except Exception: continue
    if not g.is_valid: g = shapely.make_valid(g)
    if g.is_empty or g.area < 30: continue
    areas[k].append(g)
log("areas", {k: len(v) for k, v in areas.items()})

lines = []   # (kind, flags, LineString)
for name, table, key in (("roads.geojsonseq", ROAD, "highway"), ("rail.geojsonseq", RAIL, "railway"), ("waterways.geojsonseq", RIVER, "waterway")):
    for f in features(name):
        t = f.get("properties", {}); v = str(t.get(key, "")).replace("_link", "")
        k = table.get(v)
        if k is None or t.get("area") == "yes": continue
        if t.get("tunnel") in ("yes", "building_passage", "culvert") or t.get("location") == "underground" or str(t.get("layer", "0")).startswith("-"):
            if k != 9 or t.get("tunnel"): continue
        if t.get("access") in ("private", "no") and k >= 5: continue
        if k == 7 and t.get("highway") != "pedestrian": continue
        g = proj(shape(f["geometry"]))
        flags = 1 if t.get("bridge") not in (None, "no") else 0
        for part in (g.geoms if hasattr(g, "geoms") else [g]):
            if isinstance(part, LineString) and part.length > 2: lines.append((k, flags, part))
log("lines", collections.Counter(k for k, _, _ in lines))

blds = []    # (kind, height, Polygon)
for f in features("bld.geojsonseq"):
    t = f.get("properties", {})
    if not t.get("building") or t.get("building") == "no": continue
    try: g = proj(shape(f["geometry"]))
    except Exception: continue
    polys = g.geoms if isinstance(g, MultiPolygon) else [g] if isinstance(g, Polygon) else []
    k = bkind(t); h = bheight(t, k)
    for p in polys:
        if p.area < 12: continue
        p = p.simplify(0.4, preserve_topology=True)
        if not isinstance(p, Polygon) or p.is_empty: continue
        ring = list(p.exterior.coords)[:-1]
        if len(ring) > 120: ring = list(p.simplify(1.5).exterior.coords)[:-1]
        if len(ring) < 3 or len(ring) > 250: continue
        blds.append((k, h, ring, p.centroid.coords[0]))
log("buildings", len(blds))

labels = []
RANK = {"city": 0, "town": 1, "suburb": 2, "quarter": 3, "village": 3, "neighbourhood": 4, "island": 2}
for f in features("places.geojsonseq"):
    t = f.get("properties", {}); pl = t.get("place"); nm = t.get("name:tr") or t.get("name")
    if pl not in RANK or not nm or f["geometry"]["type"] != "Point": continue
    x, y = proj(shape(f["geometry"])).coords[0]
    if gbox.contains(shapely.Point(x, y)): labels.append([nm, RANK[pl], round(x, 1), round(y, 1)])
labels.sort(key=lambda a: a[1])
json.dump(labels, open(os.path.join(OUT, "map", "labels.json"), "w"), ensure_ascii=False, separators=(",", ":"))
log("labels", len(labels))


# ---------------------------------------------------------------- writing
class Out:
    def __init__(self, ox, oy, scale):
        self.ox, self.oy, self.s = ox, oy, scale; self.areas = []; self.lines = []; self.blds = []

    def q(self, pts):
        a = np.asarray(pts, dtype=np.float64)
        a = np.round(np.column_stack(((a[:, 0] - self.ox) / self.s, (a[:, 1] - self.oy) / self.s)))
        return np.clip(a, -32767, 32767).astype("<i2")

    def area(self, kind, g):
        for p in (g.geoms if hasattr(g, "geoms") else [g]):
            if not isinstance(p, Polygon) or p.is_empty or p.area < 1: continue
            rings = [np.asarray(p.exterior.coords)[:-1]] + [np.asarray(r.coords)[:-1] for r in p.interiors]
            rings = [r for r in rings if len(r) >= 3]
            if not rings: continue
            v = np.concatenate(rings); ends = np.cumsum([len(r) for r in rings]).astype(np.uint32)
            if len(v) > 60000: p = p.simplify(self.s * 2); self.area(kind, p); continue
            idx = earcut.triangulate_float64(v, ends)
            if len(idx): self.areas.append((kind, self.q(v), idx.astype("<u2")))

    def line(self, kind, flags, g):
        for p in (g.geoms if hasattr(g, "geoms") else [g]):
            if not isinstance(p, LineString) or p.length < 1: continue
            c = np.asarray(p.coords)
            for i in range(0, len(c) - 1, 4000): self.lines.append((kind, flags, self.q(c[i:i + 4001])))

    def bytes(self):
        b = [b"KTM1", struct.pack("<fff", self.ox, self.oy, self.s), struct.pack("<H", len(self.areas))]
        for k, v, idx in self.areas: b += [struct.pack("<BH", k, len(v)), v.tobytes(), struct.pack("<I", len(idx)), idx.tobytes()]
        b.append(struct.pack("<I", len(self.lines)))
        for k, fl, v in self.lines: b += [struct.pack("<BBH", k, fl, len(v)), v.tobytes()]
        b.append(struct.pack("<I", len(self.blds)))
        for k, h, ring in self.blds:
            v = self.q(ring)
            if shapely.Polygon(v).exterior.is_ccw is False: v = v[::-1]
            b += [struct.pack("<BBB", k, int(min(255, round(h))), len(v)), np.ascontiguousarray(v).tobytes()]
        return zlib.compress(b"".join(b), 9)


def clip(g, r):
    try: return shapely.clip_by_rect(g, *r)
    except Exception: return shapely.make_valid(g).intersection(box(*r))


# ---------- overview
ov = Out(0.0, 0.0, 2.0)
landS = shapely.simplify(landU, 20)
ov.area(LAND, clip(landS, gbox.bounds))
for k, minA, tol in ((WATER, 15000, 12), (FOREST, 150000, 25), (PARK, 120000, 20), (FARM, 300000, 30), (RES, 250000, 25), (IND, 200000, 25), (SCRUB, 300000, 30)):
    big = [g for g in areas[k] if g.area >= minA]
    if not big: continue
    u = shapely.simplify(shapely.union_all(big), tol)
    if k != WATER: u = u.intersection(landS)
    ov.area(k, u)
for k, fl, g in lines:
    if k <= 3 or k in (8, 9): ov.line(k, fl, g.simplify(10))
open(os.path.join(OUT, "map", "ov.bin"), "wb").write(ov.bytes())
log("overview", len(ov.areas), "areas", len(ov.lines), "lines", os.path.getsize(os.path.join(OUT, "map", "ov.bin")) // 1024, "KB")

# ---------- squares
x0, y0, x1, y1 = gbox.bounds
TX = range(math.floor(x0 / CH), math.ceil(x1 / CH)); TY = range(math.floor(y0 / CH), math.ceil(y1 / CH))
landT = STRtree([landU]) if False else None
aitems = [(k, g) for k, gs in areas.items() for g in gs]; atree = STRtree([g for _, g in aitems])
litems = lines; ltree = STRtree([g for _, _, g in litems])
bcell = collections.defaultdict(list)
for k, h, ring, c in blds: bcell[(math.floor(c[0] / CH), math.floor(c[1] / CH))].append((k, h, ring))
landParts = list(landU.geoms) if hasattr(landU, "geoms") else [landU]; landTree = STRtree(landParts)
ORDER = [RES, COM, IND, CIVIC, FARM, SCRUB, FOREST, PARK, CEM, SPORT, SAND, PAVED, WATER]
made = []; total = 0
for tx in TX:
    for ty in TY:
        r = (tx * CH, ty * CH, (tx + 1) * CH, (ty + 1) * CH); rb = box(*r)
        o = Out(r[0] + CH / 2, r[1] + CH / 2, 0.25)
        lp = [landParts[i] for i in landTree.query(rb)]
        if lp: o.area(LAND, clip(shapely.union_all(lp), r))
        hit = collections.defaultdict(list)
        for i in atree.query(rb): hit[aitems[i][0]].append(aitems[i][1])
        for k in ORDER:
            if hit.get(k):
                u = clip(shapely.union_all(hit[k]), r)
                if not u.is_empty: o.area(k, u)
        for i in sorted(ltree.query(rb), key=lambda i: -litems[i][0]):
            k, fl, g = litems[i]; c = clip(g, (r[0] - 30, r[1] - 30, r[2] + 30, r[3] + 30))
            if not c.is_empty: o.line(k, fl, c)
        o.blds = bcell.get((tx, ty), [])
        if not (o.areas or o.lines or o.blds): continue
        data = o.bytes(); total += len(data)
        open(os.path.join(OUT, "map", f"c_{tx}_{ty}.bin"), "wb").write(data); made.append([tx, ty])
    log("column", tx, "squares so far", len(made), "MB", round(total / 1e6, 1))

meta = {"city": city, "name": C["name"], "lon0": LON0, "lat0": LAT0, "kx": KX, "ky": KY, "chunk": CH, "chunks": made,
        "bounds": [round(v, 1) for v in gbox.bounds], "game": [round(v, 1) for v in proj(box(gW, gS, gE, gN)).bounds],
        "made": time.strftime("%Y-%m-%d"), "source": "© OpenStreetMap contributors (ODbL)"}
json.dump(meta, open(os.path.join(OUT, "map", "meta.json"), "w"), ensure_ascii=False)
log("done", len(made), "squares,", round(total / 1e6, 1), "MB")

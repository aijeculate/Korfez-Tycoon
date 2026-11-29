"""Places industries around real İzmir towns (positions of towns come from the stop data) and writes them into world.json.
usage: python3 -I build_industries.py <pack dir> <world.json>"""
import json, sys, math, statistics as st
p, wpath = sys.argv[1], sys.argv[2]
W = json.load(open(wpath)); bbox = W["bbox"]
S = json.load(open(p + "/geojson/stops.geojson"))["features"]
KX = math.cos(math.radians(38.4)) * 111320; KY = 110540
dist = lambda a, b: math.hypot((a[0] - b[0]) * KX, (a[1] - b[1]) * KY)
low = lambda s: s.replace("İ", "i").replace("I", "ı").lower()
def town(t):
    m = [f["geometry"]["coordinates"] for f in S if low(f["properties"]["name"]).startswith(low(t))]
    c = (st.median(x[0] for x in m), st.median(x[1] for x in m))
    assert bbox[0] <= c[0] <= bbox[2] and bbox[1] <= c[1] <= bbox[3], t
    return c
PLAN = {  # type: towns it is placed near
    "farm": ["Menemen", "Emiralem", "Sasalı", "Ulukent", "Torbalı", "Ayrancılar", "Sütçüler", "Pancar"],
    "olive": ["Güzelbahçe", "Seferihisar", "Orhanlı", "Kavacık", "Narlıdere"],
    "vineyard": ["Develi", "Kuşçuburun", "Dereköy", "Sancaklı"],
    "forest": ["Yamanlar", "Kısık", "Vişneli", "Tahtalı"],
    "quarry": ["Doğanlar", "Kaynaklar", "Görece"],
    "coalmine": ["Ansızca", "Sütçüler"],
    "oremine": ["Yazıbaşı", "Bulgurca"],
    "power": ["Harmandalı", "Torbalı"],
    "sawmill": ["Pınarbaşı", "Sarnıç"],
    "steel": ["Ulucak"],
    "factory": ["Çiğli", "Kemalpaşa", "Torbalı", "Pancar"],
    "food": ["Menemen", "Cumaovası", "Ayrancılar"],
    "toys": ["Gaziemir"],
    "cement": ["Yaka"],
    "hotel": ["Konak", "Karşıyaka", "Balçova", "Bayraklı", "Seferihisar"],
}
RESERVE = {  # sites that stay empty until an industry opens there during the game
    "farm": ["Harmandalı", "Kuşçuburun"], "olive": ["Seferihisar", "Güzelbahçe"], "vineyard": ["Cumaovası"], "forest": ["Kaynaklar", "Yamanlar"],
    "quarry": ["Kısık"], "coalmine": ["Dereköy"], "oremine": ["Ansızca"], "sawmill": ["Kemalpaşa"], "food": ["Torbalı"], "factory": ["Gaziemir"], "toys": ["Çiğli"],
}
PRIMARY = {"farm", "olive", "vineyard", "forest", "quarry", "coalmine", "oremine"}
nodes = W["nodes"]; blocks = W["blocks"]
def density(c):
    return sum(b[2] + b[3] for b in blocks if abs(b[0] - c[0]) < 0.008 and abs(b[1] - c[1]) < 0.006 and dist(c, b[:2]) < 650)
placed = [i for i in W["industries"] if i[0] == "port"][:1]
placed = [["port", "Alsancak", placed[0][2], placed[0][3], 1]] if placed else []
for typ, towns, active in [(k, v, 1) for k, v in PLAN.items()] + [(k, v, 0) for k, v in RESERVE.items()]:
    for t in towns:
        a = town(t); best = None
        for n in nodes:
            d = dist(a, n)
            if d > 3500 or not (bbox[0] < n[0] < bbox[2] and bbox[1] < n[1] < bbox[3]): continue
            if any(dist(n, q[2:4]) < 1100 for q in placed): continue
            if typ == "hotel": score = d + max(0, 400 - density(n) / 20) if d < 900 else None
            elif typ in PRIMARY: score = density(n) * 0.6 + abs(d - 2000) * 0.5
            else: score = density(n) * 0.25 + abs(d - 1300) * 0.6
            if score is not None and (best is None or score < best[0]): best = (score, n)
        if best: placed.append([typ, t, round(best[1][0], 5), round(best[1][1], 5), active])
        else: print("no site for", typ, t)
W["industries"] = placed
json.dump(W, open(wpath, "w"), ensure_ascii=False, separators=(",", ":"))
from collections import Counter
print(len(placed), "sites,", sum(i[4] for i in placed), "active", Counter(i[0] for i in placed if i[4]))

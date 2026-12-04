class_name World
extends RefCounted
## One city's simulation: streets, people, the player's stops and lines, vehicles, cargo, events.
## A port of js/sim.js (same names where possible). Positions are metres east/north of the city's middle (Vector2).
## Units: game minutes, metres, lira. Money lives in the shared Company.


class Edge:
	var id: int; var a: int; var b: int; var pts: PackedVector2Array; var len: float; var built: bool; var hw: bool; var dead := false

class District:
	var id: int; var name: String; var pos: Vector2; var pop := 0.0; var jobs := 0.0; var blocks: Array = []
	var cum_pop := PackedFloat64Array(); var cum_jobs := PackedFloat64Array(); var to_jobs := PackedFloat64Array(); var to_homes := PackedFloat64Array()
	var rep := 300.0; var ad_until := -1.0; var grew := 0.0; var why := {}; var wants := false

class Block:
	var id: int; var pos: Vector2; var pop: float; var jobs: float; var d: int; var name: String; var stop := -1
	var pop0: float; var jobs0: float; var ij := 0.0; var z := 0

class Zone:
	var id: int; var blocks: Array = []; var pos: Vector2; var name := ""; var d := 0; var pull := 1.0

class Industry:
	var id: int; var type: String; var town: String; var pos: Vector2; var stop := -1; var pstop := -1
	var stock := 0.0; var made := 0.0; var taken := 0.0; var last_made := 0.0; var last_taken := 0.0
	var active := true; var prod := 1.0; var jobs := 0.0; var staff := 0.5; var work_day := 0.0; var block := 0

class Stop:
	var id: int; var kind: String; var pos: Vector2; var name: String; var node := -1
	var wait: Array = []; var wait_n := 0; var pop := 0.0; var jobs := 0.0; var cargo := {}; var accepts := {}
	var walk: Array = []; var routes := {}; var dead := false; var ind: Array = []; var wk: Array = []
	var d := 0; var z := 0; var rating := 0.6; var last_visit := -1e9; var last_mode := ""

class Vehicle:
	var pos := 0.0; var dir := 1; var load: Array = []; var n := 0; var dwell := 0.0; var c := {}; var from := {}
	var cn := 0.0; var parked := false; var home := false; var held := false

class Route:
	var id: int; var mode: String; var m: Dictionary; var name: String; var vehicles: Array = []
	var boardings := 0.0; var load_ema := 0.0; var income := 0.0; var memo := {}; var pen := 5.0; var takes := {}
	var today := {"inc": 0.0, "cost": 0.0}; var hist: Array = []; var hr = null
	var coords := PackedVector2Array(); var cum := PackedFloat64Array(); var len := 0.0; var shape: Array = []
	var track := 0.0; var ring := false; var sid := PackedInt32Array(); var ss := PackedFloat64Array()
	var svc := "day"; var svc_on := -1   # -1 unknown, 0 off, 1 on

class Pier:
	var id: int; var name: String; var pos: Vector2; var stop := -1

var city: String
var cc: Dictionary          # Defs.CITIES[city]
var geo: Geo
var co: Company
var rng := RandomNumberGenerator.new()
var dv := 1
var bp0: Array = []
var bj0: Array = []

var gn_pos := PackedVector2Array()
var gn_adj: Array = []
var ge: Array = []
var cells := {}
var districts: Array = []
var blocks: Array = []
var zones: Array = []
var industries: Array = []
var piers: Array = []
var ND := 0
var NZ := 0
var cum_pop := PackedFloat64Array()
var cum_jobs := PackedFloat64Array()
var total_pop := 1.0
var need := {}
var need_k := 1.0
var reach: Array = []
var reach_jobs := PackedFloat64Array()
var reach_pop := PackedFloat64Array()

var stops: Array = []
var routes := {}            # id -> Route, in creation order
var route_seq := 0
var counters := {}
var t: float = Defs.CFG["startTime"]
var delivered := 0.0
var lost := 0.0
var sat := 0.8
var cargo_delivered := 0.0
var covered := 0.0
var spawn_acc := 0.0
var minute_acc := 0.0
var hour_acc := 0.0
var dirty := true
var version := 0
var free := false
var replaying := false
var log: Array = []
var events: Array = []
var dcache := {}
var dcache_order: Array = []
var adj_s: Array = []
var opt = Defs.DEFAULT_OPT.duplicate()
var planes: Array = []
var lounge := 0.0
var fly_acc := 0.0
var air_last := {}
var today := {}
var hist: Array = []
var day_no := 0
var subs: Array = []
var sub_seq := 0
var sub_acc := 0.0
var city_ev: Array = []
var ev_seq := 0
var ev_next := 0.0
var svc_key = null
var road_km := 0.0
var road_km_v := -1
var charges_interest := true   # the company's loan is paid from one city's books
var land_mask := PackedByteArray()
var lm_nx := 0
var lm_ny := 0
var lm_org := Vector2.ZERO
const LM_CELL := 60.0


func _init(city_id: String, data: Dictionary, company: Company, seed_value: int = -1) -> void:
	city = city_id; cc = Defs.CITIES[city]; co = company
	if seed_value >= 0: rng.seed = seed_value
	else: rng.randomize()
	geo = Geo.new(data["bbox"])
	dv = int(data.get("dv", 1)); bp0 = data.get("bp0", []); bj0 = data.get("bj0", [])
	for n in data["nodes"]:
		gn_pos.append(geo.xy(n[0], n[1])); gn_adj.append([])
	for e in data["edges"]:
		_add_edge(int(e[0]), int(e[1]), geo.decode(e[2]), false, e.size() > 3 and int(e[3]) == 1)
	var di := 0
	for x in data["districts"]:
		var d := District.new(); d.id = di; d.name = x[0]; d.pos = geo.xy(x[1], x[2]); districts.append(d); di += 1
	var bi := 0
	for x in data["blocks"]:
		var b := Block.new(); b.id = bi; b.pos = geo.xy(x[0], x[1]); b.pop = x[2]; b.jobs = x[3]; b.d = int(x[4]); b.name = x[5]
		b.pop0 = b.pop; b.jobs0 = b.jobs; blocks.append(b); bi += 1
	var ii := 0
	for x in data["industries"]:
		if not Defs.INDUSTRY.has(x[0]): continue
		var ind := Industry.new(); ind.id = ii; ind.type = x[0]; ind.town = x[1]; ind.pos = geo.xy(x[2], x[3])
		ind.active = x.size() < 5 or int(x[4]) == 1; ind.jobs = Defs.INDUSTRY[ind.type].get("jobs", 0)
		industries.append(ind); ii += 1
	for ind: Industry in industries:
		var best: Block = null; var bd := INF
		for b: Block in blocks:
			var dd: float = b.pos.distance_squared_to(ind.pos)
			if dd < bd: bd = dd; best = b
		ind.block = best.id
		if Defs.INDUSTRY[ind.type].get("guests", false) and ind.active: best.pop += 250
	_ind_jobs()
	ND = districts.size()
	_zones(); _pull(null); _demand()
	for d: District in districts:
		d.wants = false
		for b: Block in d.blocks:
			if b.pop >= Defs.CFG["wishPop"]: d.wants = true; break
	var pi := 0
	for x in data["piers"]:
		var p := Pier.new(); p.id = pi; p.name = x[0]; p.pos = geo.xy(x[1], x[2]); piers.append(p); pi += 1
	today = _zero_book(); day_no = int(t / 1440)
	sub_acc = Defs.CFG["subEvery"] - 30
	ev_next = t + 600 + rng.randf() * 900


static func _zero_book() -> Dictionary:
	var b := {}
	for k in Defs.BOOK: b[k] = 0.0
	return b


func _ind_jobs() -> void:
	for b: Block in blocks: b.ij = 0.0
	for i: Industry in industries:
		if i.active: blocks[i.block].ij += i.jobs


func starved(i: Industry) -> bool:
	var sp: Dictionary = Defs.INDUSTRY[i.type]
	return i.active and sp.has("in") and sp.has("out") and not sp.has("rate") and i.stock < 1 and i.made < 1 and i.last_made < 1


func idle_freight(r: Route):
	if not r.m.get("cargo", false): return null
	var src: Array = []
	for i: Industry in industries:
		if i.active and i.stop >= 0 and r.sid.has(i.stop) and Defs.INDUSTRY[i.type].has("out"): src.append(i)
	if src.is_empty(): return null
	for i: Industry in src:
		if not starved(i): return null
	return src[0]


func work_f(ind: Industry) -> float:
	return 0.5 + 0.7 * minf(1.0, ind.staff) if opt["workers"] else 1.0


func _zones() -> void:
	var cell := 1500.0; var key := {}
	zones = []
	for b: Block in blocks:
		var k := Vector2i(floori(b.pos.x / cell), floori(b.pos.y / cell))
		if not key.has(k):
			var z := Zone.new(); z.id = zones.size(); key[k] = z.id; zones.append(z)
		b.z = key[k]; zones[b.z].blocks.append(b)
	for z: Zone in zones:
		var wt := 0.0; var p := Vector2.ZERO; var top: Block = null
		for b: Block in z.blocks:
			var v: float = b.pop + b.jobs + 1
			wt += v; p += b.pos * v
			if top == null or v > top.pop + top.jobs + 1: top = b
		z.pos = p / wt; z.name = top.name; z.d = top.d
	NZ = zones.size()


func _pull(saved) -> void:
	if saved is Array and saved.size() == NZ:
		for i in NZ: zones[i].pull = float(saved[i])
		return
	if saved is Array and saved.size() < NZ:
		_pull(null)
		for i in saved.size(): zones[i].pull = float(saved[i])
		return
	for z: Zone in zones:
		var u := 0.0
		for k in 6: u += rng.randf()
		z.pull = exp(0.4 * (u - 3) / sqrt(0.5))
	var busy: Array = []
	for z: Zone in zones:
		var s := 0.0
		for b: Block in z.blocks: s += b.jobs + b.pop
		if s > 4000: busy.append(z)
	for k in 4:
		if busy.is_empty(): break
		var i := rng.randi_range(0, busy.size() - 1); busy[i].pull *= 2; busy.remove_at(i)
	for z: Zone in zones: z.pull = roundf(z.pull * 100) / 100


func _prune_wishes() -> void:
	var cut := 1.5 * need_k
	for k in need.keys():
		if need[k] < cut: need.erase(k)
	if need.size() > 20000:
		var arr: Array = []
		for k in need: arr.append([need[k], k])
		arr.sort_custom(func(a, b): return a[0] > b[0])
		need = {}
		for i in 15000: need[arr[i][1]] = arr[i][0]


func _want(za: int, zb: int, n: float) -> void:
	var f = clampf((zones[za].pos.distance_to(zones[zb].pos) - 1000) / 5000, 0, 1)
	if f <= 0: return
	var k := za * NZ + zb
	need[k] = need.get(k, 0.0) + n * f * need_k


func _demand() -> void:
	var cp := 0.0; var cj := 0.0
	cum_pop.resize(blocks.size()); cum_jobs.resize(blocks.size()); total_pop = 0
	for d: District in districts: d.pop = 0; d.jobs = 0; d.blocks = []
	for i in blocks.size():
		var b: Block = blocks[i]; var d: District = districts[b.d]
		var J: float = (b.jobs + b.ij) * zones[b.z].pull
		d.pop += b.pop; d.jobs += J; d.blocks.append(b)
		cp += b.pop; cj += J; cum_pop[i] = cp; cum_jobs[i] = cj; total_pop += b.pop
	for d: District in districts:
		var p := 0.0; var j := 0.0
		d.cum_pop = PackedFloat64Array(); d.cum_jobs = PackedFloat64Array()
		for b: Block in d.blocks:
			p += b.pop; j += (b.jobs + b.ij) * zones[b.z].pull
			d.cum_pop.append(p); d.cum_jobs.append(j)
		d.to_jobs = PackedFloat64Array(); d.to_homes = PackedFloat64Array(); d.to_jobs.resize(ND); d.to_homes.resize(ND)
		var a := 0.0; var h := 0.0
		for k in ND:
			var o: District = districts[k]; var f := exp(-d.pos.distance_to(o.pos) / 7000.0)
			a += o.jobs * f; h += o.pop * f; d.to_jobs[k] = a; d.to_homes[k] = h
	total_pop = maxf(1, total_pop)


func inc_mult() -> float:
	return Defs.INCOME.get(opt["economy"], 2.0)


func district_at(p: Vector2) -> District:
	var best: Block = null; var bd := INF
	for b: Block in blocks:
		var d: float = b.pos.distance_squared_to(p)
		if d < bd: bd = d; best = b
	return districts[best.d]


func _rep(d, delta: float, why: String = "") -> void:
	if d == null or not opt["reputation"] or replaying: return
	d.rep = clampf(d.rep + delta, -1000, 1000)
	if why != "": d.why[why] = d.why.get(why, 0.0) + delta


func metro_ok(d: District) -> bool:
	for s: Stop in stops:
		if not s.dead and (s.kind == "metro" or s.kind == "rail") and not s.routes.is_empty() and (s.d == d.id or s.pos.distance_to(d.pos) < 900): return true
	return false


func _appeal(stop: Stop) -> float:
	var a := 1.0; var d: District = districts[stop.d]
	if opt["ratings"]: a *= 0.35 + 0.65 * stop.rating
	if opt["reputation"]: a *= 0.8 + 0.2 * (d.rep + 1000) / 2000
	if opt["metroWish"] and d.wants and stop.kind == "road" and not metro_ok(d): a *= 0.75
	return a


static func pick_cum(cum: PackedFloat64Array, r: float) -> int:
	var lo := 0; var hi := cum.size() - 1
	while lo < hi:
		var m := (lo + hi) >> 1
		if cum[m] > r: hi = m
		else: lo = m + 1
	return lo


# ================================================================ street graph
func _add_edge(a: int, b: int, pts: PackedVector2Array, built: bool, hw := false) -> Edge:
	var e := Edge.new(); e.id = ge.size(); e.a = a; e.b = b; e.pts = pts; e.len = Geo.path_len(pts); e.built = built; e.hw = hw
	ge.append(e); gn_adj[a].append(e.id); gn_adj[b].append(e.id)
	var seen := {}
	for i in range(1, pts.size()):
		var n := maxi(1, ceili(pts[i - 1].distance_to(pts[i]) / 180.0))
		for k in n + 1:
			var p := pts[i - 1].lerp(pts[i], float(k) / n)
			var key := Vector2i(floori(p.x / 250.0), floori(p.y / 250.0))
			if seen.has(key): continue
			seen[key] = true
			if not cells.has(key): cells[key] = []
			cells[key].append(e.id)
	return e


## The nearest point on a street within maxM metres: {d, e, i, f, p} or {}.
func nearest_road(p: Vector2, max_m: float, for_stop := false) -> Dictionary:
	var r := ceili(max_m / 250.0); var cx := floori(p.x / 250.0); var cy := floori(p.y / 250.0)
	var best := {}; var done := {}
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			var c = cells.get(Vector2i(cx + dx, cy + dy))
			if c == null: continue
			for id in c:
				if done.has(id): continue
				done[id] = true
				var e: Edge = ge[id]
				if e.dead or (for_stop and e.hw): continue
				for i in range(1, e.pts.size()):
					var a := e.pts[i - 1]; var v := e.pts[i] - a; var l2 := v.length_squared()
					var f := clampf((p - a).dot(v) / l2, 0, 1) if l2 > 0 else 0.0
					var q := a + v * f; var d := p.distance_to(q)
					if d <= max_m and (best.is_empty() or d < best["d"]): best = {"d": d, "e": e, "i": i, "f": f, "p": q}
	return best


func _split_at(nr: Dictionary) -> int:
	var e: Edge = nr["e"]; var p: Vector2 = nr["p"]
	if p.distance_to(e.pts[0]) < 12: return e.a
	if p.distance_to(e.pts[e.pts.size() - 1]) < 12: return e.b
	var id := gn_pos.size(); gn_pos.append(p); gn_adj.append([])
	e.dead = true
	gn_adj[e.a].erase(e.id); gn_adj[e.b].erase(e.id)
	var i: int = nr["i"]
	var p1 := e.pts.slice(0, i); p1.append(p)
	var p2 := PackedVector2Array([p]); p2.append_array(e.pts.slice(i))
	_add_edge(e.a, id, p1, e.built, e.hw)
	_add_edge(id, e.b, p2, e.built, e.hw)
	return id


var _paths := {}
var _paths_sig := ""


## A* over the street graph; the coordinates, or an empty array. Remembered until the street graph changes, so
## drawing a long line doesn't search the whole city again on every tap.
func find_path(from: int, to: int) -> PackedVector2Array:
	var sig := "%d|%d" % [gn_pos.size(), ge.size()]
	if sig != _paths_sig: _paths = {}; _paths_sig = sig
	var key := Vector2i(from, to)
	if _paths.has(key): return _paths[key]
	var p := _find_path(from, to)
	if _paths.size() > 300: _paths = {}
	_paths[key] = p
	return p


func _find_path(from: int, to: int) -> PackedVector2Array:
	if from == to: return PackedVector2Array([gn_pos[from]])
	var n := gn_pos.size()
	var g := PackedFloat64Array(); g.resize(n); g.fill(INF)
	var via := PackedInt32Array(); via.resize(n); via.fill(-1)
	var closed := PackedByteArray(); closed.resize(n)
	var goal := gn_pos[to]
	var heap := MinHeap.new(); heap.push(gn_pos[from].distance_to(goal), from); g[from] = 0
	while heap.size():
		var u := heap.top_val(); heap.pop()
		if closed[u]: continue
		closed[u] = 1
		if u == to: break
		for id in gn_adj[u]:
			var e: Edge = ge[id]; var v := e.b if e.a == u else e.a; var nd := g[u] + e.len
			if nd < g[v]: g[v] = nd; via[v] = id; heap.push(nd + gn_pos[v].distance_to(goal), v)
	if g[to] == INF: return PackedVector2Array()
	var out := PackedVector2Array(); var u := to
	while u != from:
		var e: Edge = ge[via[u]]; var fwd := e.b == u
		var m := e.pts.size()
		for k in range(m - 1, 0, -1): out.append(e.pts[k] if fwd else e.pts[m - 1 - k])
		u = e.a if fwd else e.b
	out.append(gn_pos[from]); out.reverse()
	return out


# ================================================================ money
var money: float:
	get: return co.money
	set(v): co.money = v


func _pay(cost: float, cat := "build") -> bool:
	if free: return true
	if co.money < cost: return false
	_book(cat, -cost)
	return true


func _book(cat: String, amt: float, route: Route = null) -> void:
	co.money += amt; today[cat] = today.get(cat, 0.0) + amt
	if route:
		var h := _hr(route)
		if amt > 0: route.today["inc"] += amt; h["inc"][h["at"] % 24] += amt
		else: route.today["cost"] -= amt; h["cost"][h["at"] % 24] -= amt


func _hr(r: Route) -> Dictionary:
	var now := int(t / 60)
	if r.hr == null:
		var y = r.hist.back() if r.hist.size() else null
		var inc := []; var cost := []
		for k in 24: inc.append(y["inc"] / 24 if y else 0.0); cost.append(y["cost"] / 24 if y else 0.0)
		r.hr = {"at": now, "inc": inc, "cost": cost, "born": now - 24 if y else now}
	var h: Dictionary = r.hr
	for k in range(int(h["at"]) + 1, mini(now, int(h["at"]) + 24) + 1): h["inc"][k % 24] = 0.0; h["cost"][k % 24] = 0.0
	h["at"] = maxi(int(h["at"]), now)
	return h


func rush(tt: float = -1) -> bool:
	if tt < 0: tt = t
	var h := fmod(tt, 1440) / 60
	return opt["hours"] and ((h >= 7.5 and h < 9.5) or (h >= 17 and h < 19.5))


func spd(r: Route) -> float:
	var s: float = r.m["speed"]
	if (r.mode == "BUS" or r.mode == "TRUCK") and rush(): return s * 0.72
	return s


func borrow() -> bool: return co.borrow()
func repay() -> bool: return co.repay()


# ================================================================ terrain
func terrain_on() -> bool:
	return geo.has_dem() and not replaying and opt["terrain"]


func elev(p: Vector2) -> float:
	var e := geo.elev(p)
	if e < Defs.SEA and e > -2 and _land_at(p): return Defs.SEA + 0.5
	return e


func build_land_mask() -> void:
	var bx := geo.box_m(); lm_org = bx.position
	lm_nx = ceili(bx.size.x / LM_CELL) + 1; lm_ny = ceili(bx.size.y / LM_CELL) + 1
	land_mask = PackedByteArray(); land_mask.resize(lm_nx * lm_ny)
	for e: Edge in ge:
		for i in range(1, e.pts.size()):
			var a: Vector2 = e.pts[i - 1]; var c: Vector2 = e.pts[i]; var n := maxi(1, ceili(a.distance_to(c) / 40.0))
			for k in n + 1: _mark(a.lerp(c, float(k) / n), 2)
	for b: Block in blocks:
		if b.pop0 + b.jobs0 > 300: _mark(b.pos, 4)


func _mark(p: Vector2, r: int) -> void:
	var cx := floori((p.x - lm_org.x) / LM_CELL); var cy := floori((p.y - lm_org.y) / LM_CELL)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var x := cx + dx; var y := cy + dy
			if x >= 0 and y >= 0 and x < lm_nx and y < lm_ny: land_mask[y * lm_nx + x] = 1


func _land_at(p: Vector2) -> bool:
	if lm_nx == 0: return false
	var x := floori((p.x - lm_org.x) / LM_CELL); var y := floori((p.y - lm_org.y) / LM_CELL)
	return x >= 0 and y >= 0 and x < lm_nx and y < lm_ny and land_mask[y * lm_nx + x] == 1


func profile(a: Vector2, b: Vector2, step := 50.0) -> Array:
	var len := a.distance_to(b); var n := maxi(2, ceili(len / step)); var out := []
	for i in n + 1:
		var f := float(i) / n
		out.append([f, f * len, elev(a.lerp(b, f))])
	return out


func _leg(a: Vector2, b: Vector2) -> Dictionary:
	var pts := profile(a, b); var len := a.distance_to(b); var seg := len / (pts.size() - 1)
	var ea: float = pts[0][2]; var eb: float = pts[pts.size() - 1][2]
	var ta := maxf(0, ea if not is_nan(ea) else 0.0); var tb := maxf(0, eb if not is_nan(eb) else 0.0); var g: float = Defs.CFG["metroGrade"]
	var sea := 0.0; var land := 0.0; var deep := 0.0; var mult := 0.0
	var wet: Array = []
	for p in pts: wet.append(not is_nan(p[2]) and p[2] < Defs.SEA)
	var i := 0
	while i < wet.size():
		if not wet[i]: i += 1; continue
		var j := i
		while j < wet.size() and wet[j]: j += 1
		if (j - i) * seg < 160:
			for k in range(i, j): wet[k] = false
		i = j
	for k in pts.size():
		var p: Array = pts[k]
		if is_nan(p[2]): mult += 1; continue
		var under: bool = wet[k]
		if under: sea += seg
		elif p[2] > 3 and p[1] > 150 and len - p[1] > 150: land += seg
		var h: float = p[2] - minf(minf(ta + g * p[1], tb + g * (len - p[1])), maxf(p[2], ta + (tb - ta) * p[0]))
		if h > deep: deep = h
		mult += 1 + (2 if under else 0) + maxf(0, h - 40) / 80
	return {"len": len, "sea": sea, "land": land, "deep": deep, "mult": mult / pts.size(),
		"grade": absf(eb - ea) / len if not is_nan(ea) and not is_nan(eb) and len > 0 else 0.0}


func in_box(p: Vector2) -> bool:
	return geo.box_m().has_point(p)


## Where a pier could go near p: a point on land within 300 m of open water (needs the height grid), or INF.
func shore_at(p: Vector2) -> Vector2:
	if not geo.has_dem(): return Vector2.INF
	var here_land := elev(p) >= Defs.SEA
	var best := Vector2.INF; var bd := INF
	for r in [0.0, 60.0, 120.0, 200.0, 300.0]:
		for i in (1 if r == 0 else 16):
			var q: Vector2 = p + Vector2(cos(TAU * i / 16.0), sin(TAU * i / 16.0)) * float(r)
			if elev(q) < Defs.SEA: continue
			var wet := 0
			for j in 12:
				var e := elev(q + Vector2(cos(TAU * j / 12.0), sin(TAU * j / 12.0)) * 140.0)
				if not is_nan(e) and e < Defs.SEA: wet += 1
			if wet >= 3 and q.distance_to(p) < bd: bd = q.distance_to(p); best = q
		if best != Vector2.INF and (here_land or r >= 60): break
	return best


func live_stops() -> Array:
	return stops.filter(func(s): return not s.dead)


# ================================================================ player actions
func airport_pos() -> Vector2:
	return geo.xy(cc["airport"]["lon"], cc["airport"]["lat"])


## Where a stop of this kind would go if the player taps here: {p, ...} or {err}.
func stop_site(kind: String, p: Vector2, o := {}) -> Dictionary:
	if not in_box(p): return {"err": "outside"}
	if (kind == "metro" or kind == "rail") and terrain_on() and not o.get("land", false) and (o.get("water", false) or elev(p) < Defs.SEA): return {"err": "sea"}
	var site := {"p": p}
	if Defs.on_road(kind):
		var nr = nearest_road(p, Defs.CFG["roadSnap"], not replaying)
		if nr.is_empty(): return {"err": "highway" if not nearest_road(p, Defs.CFG["roadSnap"]).is_empty() else "noRoad"}
		site = {"p": nr["p"], "nr": nr}
	elif kind == "airport":
		var ap := airport_pos()
		if p.distance_to(ap) > 2500: return {"err": "noAirport"}
		for s: Stop in stops:
			if not s.dead and s.kind == "airport": return {"err": "tooClose"}
		site = {"p": ap}
	elif kind == "pier":
		var best: Pier = null; var bd := 250.0
		for pr: Pier in piers:
			var d: float = p.distance_to(pr.pos)
			if d < bd and pr.stop < 0: bd = d; best = pr
		if best: site = {"p": best.pos, "pier": best}
		else:   # a new pier anywhere on the shore: land here, and the sea close by
			var sh := shore_at(p)
			if sh == Vector2.INF: return {"err": "noShore"}
			site = {"p": sh}
	for s: Stop in stops:
		if not s.dead and s.kind == kind and s.pos.distance_to(site["p"]) < 80: return {"err": "tooClose"}
	if opt["reputation"] and not replaying:
		var dd = district_at(site["p"])
		if dd.rep < Defs.CFG["repBuild"]: return {"err": "repLow", "d": dd}
	return site


func place_stop(kind: String, p: Vector2, o := {}) -> Dictionary:
	var site := stop_site(kind, p, o)
	if site.has("err"): return site
	if not _pay(Defs.STOPS[kind]["cost"]): return {"err": "money"}
	var near: Block = null; var bd := INF
	for b: Block in blocks:
		var d: float = b.pos.distance_squared_to(site["p"])
		if d < bd: bd = d; near = b
	var name: String = site["pier"].name if site.has("pier") else (cc["airport"]["name"] if kind == "airport" else near.name)
	if kind == "pier" and not site.has("pier"): name = near.name + " İskelesi"
	var base := name; var k := 1
	while stops.any(func(s): return not s.dead and s.kind == kind and s.name == name):
		k += 1; name = "%s %d" % [base, k]
	var s := Stop.new(); s.id = stops.size(); s.kind = kind; s.pos = site["p"]; s.name = name; s.d = near.d; s.z = near.z
	if Defs.on_road(kind):
		s.node = _split_at(site["nr"]); s.pos = gn_pos[s.node]
	if site.has("pier"): site["pier"].stop = s.id
	stops.append(s)
	var g := geo.ll(p)
	log.append(["stop", kind, snappedf(g.x, 0.000001), snappedf(g.y, 0.000001)])
	_catchments(); dirty = true; _rep(districts[s.d], 10, "build")
	return {"stop": s}


func remove_stop(id: int) -> bool:
	if id < 0 or id >= stops.size(): return false
	var s: Stop = stops[id]
	if s.dead or not s.routes.is_empty(): return false
	s.dead = true; lost += s.wait_n; s.wait = []; s.wait_n = 0
	for p: Pier in piers:
		if p.stop == id: p.stop = -1
	_rep(districts[s.d], -60, "removed")
	if s.kind == "airport": planes = []
	log.append(["rmstop", id]); _catchments(); dirty = true
	return true


func road_plan(a: Vector2, b: Vector2) -> Dictionary:
	var len := a.distance_to(b)
	if len < 30: return {"err": "tooShort"}
	if not in_box(a) or not in_box(b): return {"err": "outside"}
	var sea := 0.0
	if terrain_on():
		var pts := profile(a, b, 100); var seg := len / (pts.size() - 1)
		for i in range(1, pts.size()):
			if pts[i][2] < Defs.SEA: sea += seg
			elif pts[i - 1][2] >= Defs.SEA and absf(pts[i][2] - pts[i - 1][2]) / seg > Defs.CFG["roadGrade"]: return {"err": "roadSteep"}
	return {"len": len, "sea": sea, "cost": roundf(((len - sea) + sea * Defs.CFG["bridge"]) / 1000.0 * Defs.CFG["roadKm"] / 100) * 100}


func build_road(a: Vector2, b: Vector2) -> Dictionary:
	var plan := road_plan(a, b)
	if plan.has("err"): return plan
	var dm := district_at((a + b) / 2)
	if opt["reputation"] and not replaying and dm.rep < Defs.CFG["repBuild"]: return {"err": "repLow", "d": dm}
	if not _pay(plan["cost"]): return {"err": "money"}
	var na := _road_end(a); var nb := _road_end(b)
	if na == nb:
		if not free: _book("build", plan["cost"])
		return {"err": "tooShort"}
	var e := _add_edge(na, nb, PackedVector2Array([gn_pos[na], gn_pos[nb]]), true)
	var ga := geo.ll(a); var gb := geo.ll(b)
	log.append(["road", ga.x, ga.y, gb.x, gb.y]); version += 1; _rep(dm, -minf(250, 40 + plan["len"] / 40), "roads")
	return {"edge": e}


func _road_end(p: Vector2) -> int:
	var nr := nearest_road(p, 70)
	if not nr.is_empty(): return _split_at(nr)
	gn_pos.append(p); gn_adj.append([])
	return gn_pos.size() - 1


static func is_stop_item(it) -> bool:
	return typeof(it) == TYPE_INT or typeof(it) == TYPE_FLOAT


## Geometry and price of a line through `items` (stop ids, and for rail and ferry lines bend points as Vector2), or {err}.
func route_plan(mode: String, items: Array, open := false) -> Dictionary:
	if not Defs.MODES.has(mode): return {"err": "mode"}
	var m: Dictionary = Defs.MODES[mode]
	var pts: Array = []; var ids: Array = []
	for it in items:
		if is_stop_item(it):
			var id := int(it)
			if id < 0 or id >= stops.size(): return {"err": "kind"}
			var s: Stop = stops[id]
			if s.dead or not (s.kind == m["stop"] or (replaying and mode == "TRUCK" and s.kind == "road")): return {"err": "kind"}
			pts.append({"p": s.pos, "wp": false, "s": s}); ids.append(id)
		else:
			if Defs.on_road(m["stop"]): return {"err": "kind"}
			pts.append({"p": it, "wp": true})
	var uniq := {}
	for id in ids: uniq[id] = true
	var ring = ids.size() >= 4 and ids[0] == ids[ids.size() - 1] and uniq.size() == ids.size() - 1
	if not ring and uniq.size() != ids.size(): return {"err": "repeat"}
	if pts[0]["wp"] or (not open and pts[pts.size() - 1]["wp"]): return {"err": "endsAtStop"}
	var coords = PackedVector2Array([pts[0]["p"]]); var at: Array = [0.0]; var shape: Array = [items[0]]; var len := 0.0
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]["p"]; var b: Vector2 = pts[i]["p"]
		var leg: PackedVector2Array
		if Defs.on_road(m["stop"]): leg = find_path(pts[i - 1]["s"].node, pts[i]["s"].node)
		else: leg = _leg_path(mode, a, b)
		if leg.is_empty(): return {"err": "noPath", "at": i}
		for k in range(1, leg.size()):
			len += leg[k - 1].distance_to(leg[k]); coords.append(leg[k])
			if not Defs.on_road(m["stop"]) and k < leg.size() - 1: shape.append(leg[k])
		shape.append(items[i])
		if not pts[i]["wp"]: at.append(len)
	var track = roundf(len / 1000.0 * m["trackKm"] / 100) * 100
	var terr = null
	if terrain_on() and (mode == "METRO" or mode == "FERRY" or mode == "SHIP" or mode == "TRAIN"):
		terr = {"sea": 0.0, "deep": 0.0}; var w := 0.0
		for j in range(1, coords.size()):
			var r := _leg(coords[j - 1], coords[j])
			if (mode == "FERRY" or mode == "SHIP") and r["land"] > 200: return {"err": "land", "at": j}
			if mode == "METRO" and r["deep"] > Defs.CFG["metroDeep"]: return {"err": "mountain", "at": j}
			if mode == "TRAIN" and r["sea"] > 1500: return {"err": "seaRail", "at": j}
			terr["sea"] += r["sea"]; terr["deep"] = maxf(terr["deep"], r["deep"])
			w += (1 + r["sea"] / maxf(1, r["len"]) * 3 if mode == "TRAIN" else r["mult"]) * r["len"]
		if mode == "METRO" or mode == "TRAIN":
			var lim: float = Defs.CFG["metroGrade"] if mode == "METRO" else Defs.CFG["railGrade"] * 2
			for i in range(1, at.size()):
				var ea = elev(stops[ids[i - 1]].pos); var eb = elev(stops[ids[i]].pos)
				if not is_nan(ea) and not is_nan(eb) and absf(eb - ea) / maxf(1, at[i] - at[i - 1]) > lim: return {"err": "steep", "at": i}
		track = roundf(len / 1000.0 * m["trackKm"] * (w / maxf(1, len)) / 100) * 100
	return {"coords": coords, "at": at, "len": len, "track": track, "cost": track + m["veh"], "terr": terr, "shape": shape, "ids": ids, "ring": ring,
		"bends": items.size() - ids.size()}


func _leg_path(mode: String, a: Vector2, b: Vector2) -> PackedVector2Array:
	var straight := PackedVector2Array([a, b])
	if not terrain_on() or a.distance_to(b) < 200: return straight
	var st := _leg(a, b)
	if mode == "METRO" and st["sea"] < 1 and st["deep"] <= 40: return straight
	if (mode == "FERRY" or mode == "SHIP") and st["land"] <= 200: return straight
	if mode == "TRAIN" and st["sea"] < 300 and st["grade"] < Defs.CFG["railGrade"]: return straight
	var ea := elev(a); var eb := elev(b)
	var top := maxf(0.0 if is_nan(ea) else ea, 0.0 if is_nan(eb) else eb)
	var path := _grid_path(a, b, mode, top, 0.5)
	if path.is_empty(): path = _grid_path(a, b, mode, top, 1.5)
	if path.is_empty(): return straight
	if mode == "FERRY" or mode == "SHIP": return path
	var pc := 0.0
	for k in range(1, path.size()):
		var r = _leg(path[k - 1], path[k]); pc += r["mult"] * r["len"]
	var sc: float = INF if st["deep"] > Defs.CFG["metroDeep"] and mode == "METRO" else st["mult"] * st["len"]
	if mode == "TRAIN": sc = st["len"] * (1 + st["sea"] / maxf(1, st["len"]) * 6 + st["grade"] * 40)
	return path if pc < sc * 0.97 else straight


func _cell_cost(mode: String, p: Vector2, near_end: bool, top: float) -> float:
	var e := elev(p)
	if mode == "METRO":
		if is_nan(e): return 1.0
		return 3.0 if e < Defs.SEA else 1 + maxf(0, e - top - 40) / 80 + (50.0 if e - top > Defs.CFG["metroDeep"] else 0.0)
	if mode == "TRAIN":
		if is_nan(e): return 1.0
		return 6.0 if e < Defs.SEA else 1 + maxf(0, e - top - 20) / 30
	return 1.0 if is_nan(e) or e < Defs.SEA + 1 or near_end else INF


func _grid_path(a: Vector2, b: Vector2, mode: String, top: float, spread: float) -> PackedVector2Array:
	var L := a.distance_to(b); var pad := maxf(1500, spread * L)
	var lo := Vector2(minf(a.x, b.x) - pad, minf(a.y, b.y) - pad); var hi := Vector2(maxf(a.x, b.x) + pad, maxf(a.y, b.y) + pad)
	var step := 150.0; var area := (hi.x - lo.x) * (hi.y - lo.y)
	if area / (step * step) > 40000: step = sqrt(area / 40000)
	var nx := ceili((hi.x - lo.x) / step) + 1; var ny := ceili((hi.y - lo.y) / step) + 1; var N := nx * ny
	var s0 := roundi((a.y - lo.y) / step) * nx + roundi((a.x - lo.x) / step)
	var s1 := roundi((b.y - lo.y) / step) * nx + roundi((b.x - lo.x) / step)
	var cc_ := PackedFloat32Array(); cc_.resize(N)
	for i in N:
		var p := lo + Vector2(i % nx, i / nx) * step
		cc_[i] = _cell_cost(mode, p, p.distance_to(a) < 300 or p.distance_to(b) < 300, top)
	var g := PackedFloat64Array(); g.resize(N); g.fill(INF)
	var via := PackedInt32Array(); via.resize(N); via.fill(-1)
	var done := PackedByteArray(); done.resize(N)
	var heap := MinHeap.new(); heap.push(0, s0); g[s0] = 0
	var gx := s1 % nx; var gy := s1 / nx
	while heap.size():
		var u := heap.top_val(); heap.pop()
		if done[u]: continue
		done[u] = 1
		if u == s1: break
		var ux := u % nx; var uy := u / nx
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if dx == 0 and dy == 0: continue
				var vx := ux + dx; var vy := uy + dy
				if vx < 0 or vy < 0 or vx >= nx or vy >= ny: continue
				var v := vy * nx + vx; var c := (cc_[u] + cc_[v]) / 2.0
				if c == INF: continue
				var nd := g[u] + Vector2(dx, dy).length() * step * c
				if nd < g[v]: g[v] = nd; via[v] = u; heap.push(nd + Vector2(vx - gx, vy - gy).length() * step, v)
	if g[s1] == INF: return PackedVector2Array()
	var raw := PackedVector2Array(); var u := s1
	while u >= 0: raw.append(lo + Vector2(u % nx, u / nx) * step); u = via[u]
	raw.reverse(); raw[0] = a; raw[raw.size() - 1] = b
	var keep := PackedByteArray(); keep.resize(raw.size()); keep[0] = 1; keep[raw.size() - 1] = 1
	var stack: Array = [[0, raw.size() - 1]]
	while stack.size():
		var ij: Array = stack.pop_back(); var i: int = ij[0]; var j: int = ij[1]; var worst := -1; var wd := step * 0.7
		for k in range(i + 1, j):
			var A := raw[i]; var B := raw[j]; var ab := B - A; var l2 := ab.length_squared()
			var f := clampf((raw[k] - A).dot(ab) / l2, 0, 1) if l2 > 0 else 0.0
			var d := raw[k].distance_to(A + ab * f)
			if d > wd: wd = d; worst = k
		if worst > 0: keep[worst] = 1; stack.append([i, worst]); stack.append([worst, j])
	var out := PackedVector2Array()
	for k in raw.size():
		if keep[k]: out.append(raw[k])
	return out


func _shape_log(shape: Array) -> Array:
	var out := []
	for it in shape:
		if is_stop_item(it): out.append(int(it))
		else:
			var g := geo.ll(it); out.append([snappedf(g.x, 0.00001), snappedf(g.y, 0.00001)])
	return out


func create_route(mode: String, items: Array) -> Dictionary:
	if items.filter(is_stop_item).size() < 2: return {"err": "few"}
	var plan := route_plan(mode, items)
	if plan.has("err"): return plan
	if not free and co.money < plan["cost"]: return {"err": "money"}
	_pay(plan["track"], "build"); _pay(Defs.MODES[mode]["veh"], "vehicles")
	var m: Dictionary = Defs.MODES[mode]
	counters[mode] = counters.get(mode, 0) + 1
	route_seq += 1
	var r := Route.new(); r.id = route_seq; r.mode = mode; r.m = m; r.name = m["prefix"] + str(counters[mode])
	_apply_shape(r, plan)
	routes[r.id] = r
	_spawn_vehicle(r); log.append(["route", mode, _shape_log(plan["shape"])]); dirty = true
	return {"route": r}


func _apply_shape(r: Route, plan: Dictionary) -> void:
	var coords: PackedVector2Array = plan["coords"]
	var cum := PackedFloat64Array(); cum.resize(coords.size())
	for i in range(1, coords.size()): cum[i] = cum[i - 1] + coords[i - 1].distance_to(coords[i])
	for sid in r.sid: stops[sid].routes.erase(r.id)
	r.coords = coords; r.cum = cum; r.len = plan["len"]; r.shape = plan["shape"]; r.track = plan["track"]; r.ring = plan["ring"]
	r.sid = PackedInt32Array(); r.ss = PackedFloat64Array()
	for i in plan["ids"].size(): r.sid.append(plan["ids"][i]); r.ss.append(plan["at"][i])
	if r.ring:
		for v: Vehicle in r.vehicles: v.dir = 1; v.pos = minf(v.pos, r.len - 1)
	for id in plan["ids"]: stops[id].routes[r.id] = true


func reshape_plan(id: int, items: Array, open := false) -> Dictionary:
	var r: Route = routes.get(id)
	if r == null: return {"err": "mode"}
	var plan := route_plan(r.mode, items, open)
	if plan.has("err"): return plan
	plan["cost"] = maxf(0, plan["track"] - roundf(r.track * 0.75 / 100) * 100)
	return plan


func reshape_route(id: int, items: Array) -> Dictionary:
	var r: Route = routes.get(id)
	if r == null: return {"err": "mode"}
	if items.filter(is_stop_item).size() < 2: return {"err": "few"}
	var plan := reshape_plan(id, items)
	if plan.has("err"): return plan
	if not _pay(plan["cost"], "build"): return {"err": "money"}
	for v: Vehicle in r.vehicles: _unload(r, v)
	_apply_shape(r, plan)
	for v: Vehicle in r.vehicles: v.pos = clampf(v.pos, 0, r.len)
	log.append(["reshape", id, _shape_log(plan["shape"])]); dirty = true
	return {"route": r}


func add_vehicle(id: int) -> bool:
	var r: Route = routes.get(id)
	if r == null or not _pay(r.m["veh"], "vehicles"): return false
	_spawn_vehicle(r); log.append(["addv", id]); dirty = true
	return true


func remove_vehicle(id: int) -> bool:
	var r: Route = routes.get(id)
	if r == null or r.vehicles.size() <= 1: return false
	_unload(r, r.vehicles.pop_back())
	if not free: _book("vehicles", r.m["veh"] * 0.5)
	log.append(["remv", id]); dirty = true
	return true


func delete_route(id: int) -> bool:
	var r: Route = routes.get(id)
	if r == null: return false
	for v: Vehicle in r.vehicles:
		_unload(r, v)
		if not free: _book("vehicles", r.m["veh"] * 0.5)
	routes.erase(id)
	for sid in r.sid: stops[sid].routes.erase(id)
	log.append(["rmroute", id]); dirty = true; _rep(districts[stops[r.sid[0]].d], -40, "removed")
	return true


func _unload(r: Route, v: Vehicle) -> void:
	var best := 0
	for i in r.ss.size():
		if absf(r.ss[i] - v.pos) < absf(r.ss[best] - v.pos): best = i
	var stop: Stop = stops[r.sid[best]]
	for g in v.load: stop.wait.append([g[0], g[1], t, g[4]]); stop.wait_n += 1
	v.load = []; v.n = 0


func _spawn_vehicle(r: Route) -> void:
	var v := Vehicle.new(); v.parked = r.svc_on == 0
	var C := r.len if r.ring else 2 * r.len
	if r.vehicles.size():
		var ph: Array = []
		for u: Vehicle in r.vehicles: ph.append(u.pos if u.dir > 0 else C - u.pos)
		ph.sort()
		var gap: float = ph[0] + C - ph[ph.size() - 1]; var at: float = fmod(ph[ph.size() - 1] + gap / 2, C)
		for i in range(1, ph.size()):
			if ph[i] - ph[i - 1] > gap: gap = ph[i] - ph[i - 1]; at = ph[i - 1] + gap / 2
		if r.ring: v.pos = fmod(at, r.len)
		elif at < r.len: v.pos = at
		else: v.pos = maxf(0, C - at); v.dir = -1
		if v.parked: v.pos = 0; v.dir = 1
	r.vehicles.append(v)


# ================================================================ who lives and works near which stop
func _catchments() -> void:
	var live := live_stops(); var pax: Array = []; var freight: Array = []
	for s: Stop in live:
		if Defs.pax_stop(s.kind): pax.append(s)
		if Defs.freight_stop(s.kind): freight.append(s)
		s.pop = 0; s.jobs = 0; s.walk = []; s.ind = []; s.wk = []
	var cov := 0.0
	for b: Block in blocks:
		var best := -1; var bd := INF
		for s: Stop in pax:
			var d: float = b.pos.distance_to(s.pos)
			if d < Defs.STOPS[s.kind]["radius"] and d < bd: bd = d; best = s.id
		b.stop = best
		if best >= 0: stops[best].pop += b.pop; stops[best].jobs += b.jobs + b.ij; cov += b.pop
		for s: Stop in freight:
			if s.kind == "truck" and b.pos.distance_to(s.pos) < Defs.STOPS["truck"]["radius"]: s.jobs += b.jobs + b.ij
	for ind: Industry in industries:
		var b: Block = blocks[ind.block]
		if not ind.active or b.stop >= 0: continue
		var best := -1; var bd := 600.0
		for s: Stop in pax:
			var d: float = ind.pos.distance_to(s.pos)
			if d < bd: bd = d; best = s.id
		if best >= 0: b.stop = best; stops[best].pop += b.pop; stops[best].jobs += b.jobs + b.ij; cov += b.pop
	covered = cov / total_pop
	reach = blocks.filter(func(b): return b.stop >= 0)
	reach_jobs = PackedFloat64Array(); reach_pop = PackedFloat64Array(); var cj := 0.0; var cp := 0.0
	for b: Block in reach: cj += b.jobs + b.ij; cp += b.pop; reach_jobs.append(cj); reach_pop.append(cp)
	for ind: Industry in industries:
		ind.stop = -1; ind.pstop = -1
		if not ind.active: continue
		var best := -1; var bd := INF
		for s: Stop in freight:
			var d: float = ind.pos.distance_to(s.pos)
			if d < Defs.STOPS[s.kind]["radius"] and d < bd: bd = d; best = s.id
		ind.stop = best
		if best >= 0: stops[best].ind.append(ind)
		ind.pstop = blocks[ind.block].stop
		if ind.pstop >= 0: stops[ind.pstop].wk.append(ind)
	for s: Stop in live:
		s.accepts = {}
		for i: Industry in s.ind:
			for c in Defs.INDUSTRY[i.type].get("in", []): s.accepts[c] = true
		if Defs.freight_stop(s.kind) and s.jobs >= Defs.CFG["goodsJobs"]: s.accepts["goods"] = true; s.accepts["food"] = true
		for i: Industry in s.ind:
			for c in Defs.INDUSTRY[i.type].get("out", []): s.accepts.erase(c)
	for i in pax.size():
		for j in range(i + 1, pax.size()):
			var a: Stop = pax[i]; var b: Stop = pax[j]; var d := a.pos.distance_to(b.pos)
			if d <= maxf(Defs.WALK.get(a.kind, Defs.CFG["walk"]), Defs.WALK.get(b.kind, Defs.CFG["walk"])):
				var c := 3 + d / 75; a.walk.append([b.id, c]); b.walk.append([a.id, c])


# ================================================================ passenger routing over the player's network
func _reroute() -> void:
	dirty = false; version += 1; dcache = {}; dcache_order = []
	adj_s = []
	for s: Stop in stops: adj_s.append([])
	for s: Stop in stops:
		if s.dead: continue
		for w in s.walk: adj_s[s.id].append(w[0]); adj_s[s.id].append(w[1])
	for r: Route in routes.values():
		r.memo = {}
		if not in_service(r): r.takes = {}; continue
		var k := r.sid.size(); var sp: float = r.m["speed"]
		r.pen = clampf((2 * r.len / sp) / (2 * r.vehicles.size()), 2, 25) + 1
		r.takes = {}
		if r.m.get("cargo", false):
			for sid in r.sid:
				for c in stops[sid].accepts: r.takes[c] = true
		if not r.m.get("pax", false): continue
		if r.ring:
			var n := k - 1
			for i in n:
				for d in range(1, n):
					var j := (i + d) % n
					adj_s[r.sid[i]].append(r.sid[j]); adj_s[r.sid[i]].append(r.pen + fposmod(r.ss[j] - r.ss[i], r.len) / sp + Defs.CFG["dwell"] * (d - 1))
			continue
		for i in k:
			for j in k:
				if i != j:
					adj_s[r.sid[i]].append(r.sid[j]); adj_s[r.sid[i]].append(r.pen + absf(r.ss[i] - r.ss[j]) / sp + Defs.CFG["dwell"] * (absi(i - j) - 1))


## Travel minutes from every stop to `dest` (computed on demand, cached until the network changes).
func dist_to(dest: int) -> PackedFloat32Array:
	if dcache.has(dest): return dcache[dest]
	var n := stops.size(); var Dd := PackedFloat32Array(); Dd.resize(n); Dd.fill(INF); Dd[dest] = 0
	var heap := MinHeap.new(); heap.push(0, dest)
	while heap.size():
		var u := heap.top_val(); var du := heap.top_key(); heap.pop()
		if du > Dd[u] + 1e-3: continue
		var e: Array = adj_s[u]
		var x := 0
		while x < e.size():
			var v: int = e[x]; var nd: float = du + e[x + 1]
			if nd < Dd[v]: Dd[v] = nd; heap.push(nd, v)
			x += 2
	dcache[dest] = Dd; dcache_order.append(dest)
	if dcache_order.size() > 400: dcache.erase(dcache_order.pop_front())
	return Dd


func _plan(r: Route, i: int, dir: int, dest: int) -> int:
	var key := (i * 2 + (1 if dir > 0 else 0)) * 100000 + dest
	if r.memo.has(key): return r.memo[key]
	var Dd := dist_to(dest); var sp: float = r.m["speed"]; var now := Dd[r.sid[i]]
	var res := -1
	if now != INF and r.ring:
		var n := r.sid.size() - 1; var best := INF
		for k in range(1, n):
			var j := (i + k) % n; var rest := Dd[r.sid[j]]
			if not (rest < now - 1e-3): continue
			var c := fposmod(r.ss[j] - r.ss[i], r.len) / sp + rest
			if c < best: best = c; res = j
		if res >= 0 and r.pen + best > now * 1.2 + 3: res = -1
	elif now != INF:
		var best := INF; var j := i + dir
		while j >= 0 and j < r.sid.size():
			var rest := Dd[r.sid[j]]
			if rest < now - 1e-3:
				var c := absf(r.ss[j] - r.ss[i]) / sp + rest
				if c < best: best = c; res = j
			j += dir
		if res >= 0 and r.pen + best > now * 1.2 + 3: res = -1
	r.memo[key] = res
	return res


## A passenger is on foot at `stop`: finished, walks on to a nearby stop, or waits here. g = [dest, org, t0, ev]
func _settle(g: Array, stop: Stop, route: Route) -> void:
	var dest: int = g[0]; var Dd := dist_to(dest)
	for hop in 4:
		if stop.id == dest: break
		var nxt: Stop = null
		for w in stop.walk:
			if w[1] + Dd[w[0]] <= Dd[stop.id] + 1e-3 and Dd[w[0]] < Dd[stop.id]: nxt = stops[w[0]]; break
		if nxt == null: break
		stop = nxt
	if stop.id == dest:
		var a: Stop = stops[g[1]]
		var fm = inc_mult() * (Defs.CFG["fareBase"] + Defs.CFG["fareKm"] * a.pos.distance_to(stop.pos) / 1000)
		delivered += 1; sat += (1 - sat) * 0.0005
		_rep(districts[a.d], 0.0015); _rep(districts[stop.d], 0.0015)
		if stop.kind == "airport": lounge += 1
		for ind: Industry in stop.wk: ind.work_day += ind.jobs / maxf(ind.jobs, stop.jobs)
		if g[3] > 0:
			for ev in city_ev:
				if ev["id"] == g[3]: ev["came"] += 1; break
		if _sub_for("pax", "", a, stop) != null: _book("subsidy", fm * (Defs.CFG["subMult"] - 1), route)
	else:
		stop.wait.append([dest, g[1], t, g[3]]); stop.wait_n += 1


# ================================================================ time
func day() -> int: return int(t / 1440) + 1
func clock() -> Vector2i:
	var m := int(fmod(t, 1440)); return Vector2i(m / 60, m % 60)


## Position along a line (metres from its start) to a point and heading.
func point_at(r: Route, pos: float) -> Vector2:
	var cum := r.cum; var lo := 1; var hi := cum.size() - 1
	while lo < hi:
		var mid := (lo + hi) >> 1
		if cum[mid] < pos: lo = mid + 1
		else: hi = mid
	var a := r.coords[lo - 1]; var b := r.coords[lo]; var span := cum[lo] - cum[lo - 1]
	var f := clampf((pos - cum[lo - 1]) / span, 0, 1) if span > 0 else 0.0
	return a.lerp(b, f)


func seg_dir(r: Route, pos: float) -> Vector2:
	var cum := r.cum; var lo := 1; var hi := cum.size() - 1
	while lo < hi:
		var mid := (lo + hi) >> 1
		if cum[mid] < pos: lo = mid + 1
		else: hi = mid
	return (r.coords[lo] - r.coords[lo - 1]).normalized()


func in_service(r: Route, tt: float = -1) -> bool:
	if not opt["hours"]: return true
	if tt < 0: tt = t
	var h := fmod(tt, 1440) / 60
	if r.svc == "all": return true
	if r.svc == "night": return h >= 2 and h < 6
	return h >= 6 or h < 1


func _service() -> void:
	var key := ""
	for r: Route in routes.values(): key += "1" if in_service(r) else "0"
	if key == svc_key: return
	var first: bool = svc_key == null; svc_key = key
	for r: Route in routes.values():
		var on := 1 if in_service(r) else 0
		if r.svc_on == on: continue
		r.svc_on = on
		if on == 0:
			for v: Vehicle in r.vehicles:
				if v.n: _unload(r, v)
				v.parked = false; v.home = true
			continue
		var loop: float = (r.len if r.ring else 2 * r.len) / r.m["speed"]; var gap := minf(15, loop / maxf(1, r.vehicles.size()))
		for k in r.vehicles.size():
			var v: Vehicle = r.vehicles[k]
			if v.parked or v.home: v.parked = false; v.home = false; v.pos = 0; v.dir = 1; v.dwell = k * gap
	dirty = true
	if not first and routes.size():
		var h := int(fmod(t, 1440) / 60)
		if h == 1 or h == 6 or h == 2: events.append({"type": "shift", "h": h})


func set_service(id: int, svc: String) -> void:
	var r: Route = routes.get(id)
	if r == null or r.svc == svc: return
	r.svc = svc; log.append(["svc", id, svc]); svc_key = null; _service(); dirty = true


func _home(r: Route, v: Vehicle, dt: float) -> void:
	if v.parked: return
	var d := spd(r) * dt
	if r.ring:
		v.pos += d
		if v.pos >= r.len: v.pos = 0; v.parked = true
		return
	v.dir = -1; v.pos -= d
	if v.pos <= 0: v.pos = 0; v.dir = 1; v.parked = true


func step(dt: float, coarse := false) -> void:
	var h_max := 2.0 if coarse else 0.5
	while dt > 0:
		var h := minf(dt, h_max); _tick(h, coarse); dt -= h


func storm() -> bool:
	for e in city_ev:
		if e["kind"] == "storm" and t >= e["start"] and t < e["end"]: return true
	return false


## `coarse`: a city you're not looking at. Its travellers are drawn in groups four times the size, a quarter as often:
## the same numbers on average for a fraction of the work.
func _tick(dt: float, coarse := false) -> void:
	if dirty: _reroute()
	t += dt
	var hr := int(fmod(t, 1440) / 60)
	var grp := 4 if coarse else 1
	spawn_acc += Defs.CFG["trips"] * Defs.HOUR[hr] * dt / grp
	while spawn_acc >= 1: spawn_acc -= 1; _trip(hr, grp)
	if city_ev.size(): _event_tick(dt)
	var stormy := city_ev.size() > 0 and storm()
	for r: Route in routes.values():
		if stormy and (r.mode == "FERRY" or r.mode == "SHIP"): continue
		if in_service(r):
			for v: Vehicle in r.vehicles: _move(r, v, dt)
		else:
			for v: Vehicle in r.vehicles: _home(r, v, dt)
	minute_acc += dt
	if minute_acc >= 1: _minute()


func _minute() -> void:
	var m := minute_acc; minute_acc = 0
	_service()
	for r: Route in routes.values():
		if in_service(r): _book("running", -r.vehicles.size() * r.m["run"] / 60.0 * m, r)
	var up := 0.0
	for s: Stop in stops:
		if not s.dead: up += Defs.CFG["upkeepDay"][s.kind]
	for r: Route in routes.values(): up += Defs.CFG["trackUpkeepKm"].get(r.mode, 0) * r.len / 1000.0
	if road_km_v != version:
		road_km_v = version; road_km = 0
		for e: Edge in ge:
			if e.built and not e.dead: road_km += e.len / 1000.0
	up += Defs.CFG["roadUpkeepKm"] * road_km
	for p in planes: _book("running", -Defs.PLANE["run"] / 60.0 * m)
	if not free and opt["upkeep"]: _book("upkeep", -up / 1440.0 * m)
	if not free and co.loan > 0 and charges_interest: _book("interest", -co.loan * Defs.CFG["interestDay"] / 1440.0 * m)
	_ratings(m); _air(m)
	hour_acc += m
	if hour_acc >= 60: hour_acc -= 60; _hourly(); _prune_wishes()
	for s: Stop in stops:
		if s.dead or s.wait.is_empty() or t - s.wait[0][2] <= Defs.CFG["patience"]: continue
		var k := 0
		while k < s.wait.size() and t - s.wait[k][2] > Defs.CFG["patience"]: k += 1
		s.wait = s.wait.slice(k); s.wait_n -= k; lost += k; sat *= pow(0.996, k); _rep(districts[s.d], -0.003 * k, "lost")
	for ind: Industry in industries:
		if ind.stop < 0 or not ind.active: continue
		var spec: Dictionary = Defs.INDUSTRY[ind.type]; var st: Stop = stops[ind.stop]; var c := st.cargo; var q := 0.0
		if spec.has("rate"):
			q = spec["rate"] * ind.prod * work_f(ind) * m; ind.made += q
			if opt["ratings"]: q *= st.rating
		elif spec.has("out") and ind.stock > 0:
			q = minf(ind.stock, Defs.CFG["processRate"] * work_f(ind) * m); ind.stock -= q
		elif not spec.has("out"): ind.stock = 0
		for o in spec.get("out", []):
			var add = minf(q / spec["out"].size(), Defs.CFG["storeCap"] - c.get(o, 0.0))
			if add > 0:
				c[o] = c.get(o, 0.0) + add
				if not spec.has("rate"): ind.made += add
	if opt["subsidies"]: _subsidies(m)
	else: subs = []
	_event_plan()
	var dn := int(t / 1440)
	if dn != day_no: _new_day(dn)
	need_k /= pow(0.995, m)
	if need_k > 1e4:
		for k in need.keys():
			var x: float = need[k] / need_k
			if x < 0.5: need.erase(k)
			else: need[k] = x
		need_k = 1


func _trip(hr: int, grp := 1) -> void:
	var to_work := rng.randf() < (0.82 if hr >= 5 and hr < 11 else (0.18 if hr >= 15 and hr < 21 else 0.5))
	var cum := cum_pop if to_work else cum_jobs
	var o: Block = blocks[pick_cum(cum, rng.randf() * cum[cum.size() - 1])]; var od: District = districts[o.d]
	var dc := od.to_jobs if to_work else od.to_homes
	var dd: District = districts[pick_cum(dc, rng.randf() * dc[dc.size() - 1])]
	var bc := dd.cum_jobs if to_work else dd.cum_pop
	if bc.is_empty() or bc[bc.size() - 1] <= 0: return
	var d: Block = dd.blocks[pick_cum(bc, rng.randf() * bc[bc.size() - 1])]
	if o.stop >= 0 and reach.size() > 1 and rng.randf() < Defs.CFG["served"]:
		var rc := reach_jobs if to_work else reach_pop
		if rc[rc.size() - 1] > 0: d = reach[pick_cum(rc, rng.randf() * rc[rc.size() - 1])]
	if d == o or (o.stop >= 0 and o.stop == d.stop): return
	var G: int = Defs.CFG["group"] * grp
	if o.stop < 0 or d.stop < 0: _want(o.z, d.z, G); return
	var T := dist_to(d.stop)[o.stop]
	if T == INF: _want(o.z, d.z, G); return
	var car := o.pos.distance_to(d.pos) / 550.0 + 6
	if rng.randf() > maxf(0.3, minf(1, 3 * car / T)) * _appeal(stops[o.stop]): return
	for k in G: _settle([d.stop, o.stop, t, 0], stops[o.stop], null)


func _ratings(m: float) -> void:
	for s: Stop in stops:
		if s.dead: continue
		var served: bool = not s.routes.is_empty() or (s.kind == "airport" and planes.size() > 0)
		if not served: s.rating += (0 - s.rating) * (1 - pow(0.99, m)); continue
		if s.kind != "airport":
			var any := false
			for id in s.routes:
				if in_service(routes[id]): any = true; break
			if not any: continue
		var since: float = t - s.last_visit; var d: District = districts[s.d]
		var r := 0.42 if since < 8 else (0.3 if since < 20 else (0.16 if since < 45 else (0.08 if since < 90 else 0.0)))
		r += 0.16 if s.wait_n < 200 else (0.1 if s.wait_n < 500 else (0.03 if s.wait_n < 1000 else (-0.05 if s.wait_n < 2000 else -0.2)))
		r += {"METRO": 0.17, "TRAIN": 0.15, "SHIP": 0.1, "TRAM": 0.12, "FERRY": 0.1, "BUS": 0.06, "TRUCK": 0.06, "AIR": 0.17}.get(s.last_mode, 0.06)
		r += 0.2
		if d.ad_until > t: r += 0.15
		r = clampf(r, 0, 1)
		s.rating += (r - s.rating) * (1 - pow(0.985, m))


func _hourly() -> void:
	if not opt["reputation"]: return
	for d: District in districts:
		var st := stops.filter(func(s): return not s.dead and s.d == d.id and not s.routes.is_empty())
		if st.size():
			var sum := 0.0
			for s: Stop in st: sum += s.rating
			_rep(d, (sum / st.size() - 0.5) * 8, "service")
		if opt["metroWish"] and d.wants and not metro_ok(d): _rep(d, -4, "wish")
		elif d.wants: _rep(d, 3, "wish")


func advertise(did: int, size: String) -> bool:
	var ad: Dictionary = Defs.ADS.get(size, {})
	if ad.is_empty() or did < 0 or did >= districts.size() or not _pay(ad["cost"], "ads"): return false
	var d0: District = districts[did]
	for d: District in districts:
		var dist: float = d.pos.distance_to(d0.pos)
		if d != d0 and dist > ad["reach"]: continue
		var f := 1.0 if d == d0 else 0.5
		_rep(d, ad["gain"] * f, "ads"); d.ad_until = maxf(d.ad_until, t + 1440 * f)
	events.append({"type": "ad", "d": d0, "size": size})
	return true


func _growth() -> void:
	if not opt["growth"]: return
	var changed := false
	for d: District in districts:
		d.grew = 0
		var cov := 0.0
		for b: Block in d.blocks:
			if b.stop >= 0: cov += b.pop
		var cf := cov / maxf(1, d.pop)
		var st := stops.filter(func(s): return not s.dead and s.d == d.id and not s.routes.is_empty())
		var r := 0.0
		for s: Stop in st: r += s.rating
		if st.size(): r /= st.size()
		var g := 0.0
		if cf > 0.25 and d.rep >= 0: g = 0.045 * cf * (0.4 + r) * (0.6 + d.rep / 1000)
		elif opt["reputation"] and d.rep < -400: g = -0.015
		if g == 0: continue
		for b: Block in d.blocks:
			if g > 0 and b.stop < 0: continue
			var p0: float = b.pop
			b.pop = clampf(b.pop * (1 + g), b.pop0 * 0.5, b.pop0 * 3); b.jobs = clampf(b.jobs * (1 + g / 2), b.jobs0 * 0.5, b.jobs0 * 3)
			d.grew += b.pop - p0
		changed = true
	if not changed: return
	_demand(); _catchments()
	var ds := districts.duplicate(); ds.sort_custom(func(a, b): return a.grew > b.grew)
	for k in mini(2, ds.size()):
		if ds[k].grew > 150: events.append({"type": "grow", "d": ds[k], "n": roundi(ds[k].grew)})


func _industries() -> void:
	for i: Industry in industries:
		i.staff = minf(1.2, i.work_day / maxf(1, i.jobs * Defs.CFG["staffPerJob"])) if i.active else 0.5
		i.work_day = 0
	if not opt["industryChange"]: return
	var changed := false
	for i: Industry in industries:
		if not i.active: continue
		var spec: Dictionary = Defs.INDUSTRY[i.type]; var staffed: bool = not opt["workers"] or i.staff > 0.5
		if spec.has("rate"):
			var tp: float = i.last_taken / i.last_made if i.last_made > 0 else 0.0
			if i.stop >= 0 and tp > 0.6 and staffed and rng.randf() < 0.3 and i.prod < 4:
				i.prod = minf(4, i.prod * 1.3); events.append({"type": "indUp", "i": i})
			elif (i.stop < 0 or tp < 0.15) and rng.randf() < (0.04 if i.stop < 0 else 0.1):
				i.prod *= 0.75
				if i.stop >= 0: events.append({"type": "indDown", "i": i})
				if i.prod < 0.35: i.active = false; changed = true; events.append({"type": "indClose", "i": i})
		elif spec.has("out"):
			if i.last_made > 300 and staffed and rng.randf() < 0.25 and i.prod < 4:
				i.prod = minf(4, i.prod * 1.25); events.append({"type": "indUp", "i": i})
			elif i.last_made < 1 and rng.randf() < 0.03:
				i.prod *= 0.8
				if i.prod < 0.4: i.active = false; changed = true; events.append({"type": "indClose", "i": i})
	var empty := industries.filter(func(i): return not i.active)
	if empty.size() and rng.randf() < 0.45:
		var wts: Array = []; var tot := 0.0
		for i: Industry in empty:
			var near := false
			for s: Stop in stops:
				if not s.dead and Defs.freight_stop(s.kind) and s.pos.distance_to(i.pos) < Defs.STOPS[s.kind]["radius"]: near = true; break
			wts.append(4.0 if near else 1.0); tot += wts.back()
		var r := rng.randf() * tot; var k := 0
		while k < wts.size() - 1 and r > wts[k]: r -= wts[k]; k += 1
		var i: Industry = empty[k]; i.active = true; i.prod = 1; i.stock = 0; i.staff = 0.5; changed = true; events.append({"type": "indOpen", "i": i})
	if changed: _ind_jobs(); _demand(); _catchments(); dirty = true


# ---- events: announced a few hours ahead; crowds arrive before the start and go home after it
func _ev_block(ev: Dictionary) -> void:
	var bz: Block = null; var bd := INF; var p: Vector2 = ev["p"]
	for b: Block in blocks:
		var d: float = b.pos.distance_squared_to(p)
		if d < bd: bd = d; bz = b
	ev["z"] = bz.z; ev["d"] = bz.d


func _event_plan() -> void:
	if not opt["events"] or t < ev_next: return
	ev_next = t + 900 + rng.randf() * 1800
	var E: Dictionary = cc["events"]; var kinds: Array = []
	var has_ferry := routes.values().any(func(r): return r.mode == "FERRY")
	for k in E:
		if k != "storm" or has_ferry: kinds.append(k)
	var kind: String = kinds[rng.randi_range(0, kinds.size() - 1)]; var e: Dictionary = E[kind]
	for x in city_ev:
		if x["kind"] == kind and x["end"] > t: return
	var v: Array = e["venues"][rng.randi_range(0, e["venues"].size() - 1)]
	var dd := int(t / 1440); var hr: int = e["at"][rng.randi_range(0, e["at"].size() - 1)]
	var start := dd * 1440.0 + hr * 60
	if start < t + 240: start += 1440
	ev_seq += 1
	var ev = {"id": ev_seq, "kind": kind, "name": v[0], "p": geo.xy(v[1], v[2]), "start": start, "end": start + e["hours"] * 60, "crowd": e["crowd"],
		"came": 0, "left": 0, "acc": 0.0, "done": false, "on": false}
	_ev_block(ev); city_ev.append(ev); events.append({"type": "evSoon", "ev": ev})


func ev_stop(ev: Dictionary) -> int:
	var best := -1; var bd := 900.0
	for s: Stop in stops:
		if not s.dead and s.kind != "truck":
			var d: float = s.pos.distance_to(ev["p"])
			if d < bd: bd = d; best = s.id
	return best


func _event_tick(dt: float) -> void:
	var G: int = Defs.CFG["group"] * grp
	for ev in city_ev:
		if ev["kind"] == "storm":
			if not ev["on"] and t >= ev["start"]: ev["on"] = true; events.append({"type": "evStart", "ev": ev})
			if not ev["done"] and t >= ev["end"]: ev["done"] = true; events.append({"type": "evEnd", "ev": ev})
			continue
		var go_in: bool = t >= ev["start"] - 120 and t < ev["start"]; var go_out: bool = t >= ev["end"] and t < ev["end"] + 90
		if not ev["on"] and t >= ev["start"] - 120: ev["on"] = true; events.append({"type": "evStart", "ev": ev})
		if not ev["done"] and t >= ev["end"] + 90: ev["done"] = true; events.append({"type": "evEnd", "ev": ev})
		if not go_in and not go_out: continue
		ev["acc"] += ev["crowd"] * 0.45 / G / (120.0 if go_in else 90.0) * dt * 0.25
		var st := ev_stop(ev)
		while ev["acc"] >= 1:
			ev["acc"] -= 1
			var b: Block = blocks[pick_cum(cum_pop, rng.randf() * cum_pop[cum_pop.size() - 1])]
			if st < 0 or b.stop < 0 or b.stop == st or dist_to(st)[b.stop] == INF:
				if go_in: _want(b.z, ev["z"], G)
				else: _want(ev["z"], b.z, G)
				continue
			for k in G:
				if go_in: _settle([st, b.stop, t, ev["id"]], stops[b.stop], null)
				else: _settle([b.stop, st, t, 0], stops[st], null)
			if go_out: ev["left"] += G
	if city_ev.size() > 6: city_ev = city_ev.filter(func(e): return not e["done"] or e["end"] > t - 1440)


# ---- the airport
func airport() -> Stop:
	for s: Stop in stops:
		if not s.dead and s.kind == "airport": return s
	return null


func flight(id: String) -> Dictionary:
	for c in cc["flights"]:
		if c["id"] == id: return c
	return {}


func add_plane(dest: String) -> bool:
	var ap := airport()
	if ap == null or flight(dest).is_empty() or not _pay(Defs.PLANE["price"], "vehicles"): return false
	var n = planes.filter(func(p): return p["city"] == dest).size()
	planes.append({"city": dest, "phase": "board", "until": t + Defs.PLANE["board"] * (1 + n * 0.5), "load": 0}); log.append(["addplane", dest])
	return true


func remove_plane(dest: String) -> bool:
	for i in planes.size():
		if planes[i]["city"] == dest and planes[i]["phase"] == "board":
			planes.remove_at(i)
			if not free: _book("vehicles", Defs.PLANE["price"] * 0.5)
			log.append(["remplane", dest]); return true
	return false


func _ticket(c: Dictionary) -> float: return inc_mult() * (40 + 0.25 * c["km"])


func _air(m: float) -> void:
	var ap := airport()
	if ap == null: return
	var P = Defs.PLANE; var seats := 0.0
	for p in planes:
		var c = flight(p["city"]); seats += P["cap"] / (P["slow"] * 2 * c["km"] / float(P["speed"]) * 60 + P["board"])
	fly_acc += seats * 0.9 * m
	while fly_acc >= 1:
		fly_acc -= 1
		var o: Block = blocks[pick_cum(cum_pop, rng.randf() * cum_pop[cum_pop.size() - 1])]
		if o.stop < 0 or dist_to(ap.id)[o.stop] == INF: _want(o.z, ap.z, 1); continue
		if rng.randf() > _appeal(stops[o.stop]): continue
		_settle([ap.id, o.stop, t, 0], stops[o.stop], null)
	for p in planes:
		if t < p["until"]: continue
		var c = flight(p["city"]); var away = maxf(10, P["slow"] * 2 * c["km"] / float(P["speed"]) * 60 - 2 * P["visible"])
		if p["phase"] == "board":
			p["load"] = minf(P["cap"], lounge); lounge -= p["load"]; _book("air", p["load"] * _ticket(c))
			air_last[p["city"]] = {"out": p["load"], "t": t}; ap.last_visit = t; ap.last_mode = "AIR"; p["phase"] = "out"; p["until"] = t + P["visible"]
		elif p["phase"] == "out": p["phase"] = "away"; p["until"] = t + away
		elif p["phase"] == "away": p["phase"] = "in"; p["until"] = t + P["visible"]
		else:
			var n = roundi(P["cap"] * (0.5 + 0.45 * (ap.rating if opt["ratings"] else 0.7))); _book("air", n * _ticket(c))
			for k in n:
				var b: Block = blocks[pick_cum(cum_jobs, rng.randf() * cum_jobs[cum_jobs.size() - 1])]
				if b.stop >= 0 and b.stop != ap.id: _settle([b.stop, ap.id, t, 0], ap, null)
				else: _want(ap.z, b.z, 1)
			var al: Dictionary = air_last.get(p["city"], {}); al["in"] = n; air_last[p["city"]] = al
			ap.last_visit = t; p["phase"] = "board"; p["until"] = t + P["board"]


## Where a plane is drawn: [position, heading in degrees, height 0..1] while in sight, else [].
func plane_at(p: Dictionary) -> Array:
	if p["phase"] != "out" and p["phase"] != "in": return []
	var c = flight(p["city"]); var f0: float = 1 - (p["until"] - t) / Defs.PLANE["visible"]; var f = f0 if p["phase"] == "out" else 1 - f0
	var d: float = f * 45000; var rad = deg_to_rad(c["deg"])
	return [airport_pos() + Vector2(sin(rad), cos(rad)) * d, c["deg"] if p["phase"] == "out" else fmod(c["deg"] + 180.0, 360.0), f]


func _new_day(dn: int) -> void:
	day_no = dn; var h := today.duplicate(); h["day"] = dn - 1; hist.append(h)
	if hist.size() > 7: hist.pop_front()
	today = _zero_book()
	for r: Route in routes.values():
		r.hist.append(r.today)
		if r.hist.size() > 28: r.hist.pop_front()
		r.today = {"inc": 0.0, "cost": 0.0}
	for i: Industry in industries: i.last_made = i.made; i.last_taken = i.taken; i.made = 0; i.taken = 0
	for d: District in districts: d.why = {}
	_growth(); _industries()


func line_profit(r: Route) -> Dictionary:
	var h := _hr(r); var inc := 0.0; var cost := 0.0
	for x in h["inc"]: inc += x
	for x in h["cost"]: cost += x
	return {"inc": inc, "cost": cost, "net": inc - cost, "full": h["at"] - h["born"] >= 24}


func line_days(r: Route) -> Dictionary:
	var d: Array = []
	for x in r.hist: d.append(x["inc"] - x["cost"])
	var wk = null; var pv = null
	if d.size():
		wk = 0.0
		for x in d.slice(-7): wk += x
	if d.size() >= 14:
		pv = 0.0
		for x in d.slice(-14, -7): pv += x
	return {"days": d, "week": wk, "prev": pv}


# ---- subsidies
func _subsidies(m: float) -> void:
	for x in subs:
		if t > x["until"]:
			x["gone"] = true
			if x["won"]: events.append({"type": "subEnd", "sub": x})
	subs = subs.filter(func(x): return not x.get("gone", false))
	sub_acc += m
	if sub_acc < Defs.CFG["subEvery"] or replaying: return
	sub_acc = 0
	if subs.filter(func(x): return not x["won"]).size() >= Defs.CFG["subMax"]: return
	var x := _pax_offer() if rng.randf() < 0.5 else _cargo_offer()
	if x.is_empty(): return
	sub_seq += 1; x["id"] = sub_seq; x["until"] = t + Defs.CFG["subOffer"]; x["won"] = false; subs.append(x); events.append({"type": "subOffer", "sub": x})


func _pax_offer() -> Dictionary:
	var cand: Array = []
	for n in needs(12):
		if n["a"].pos.distance_to(n["b"].pos) <= 3500: continue
		if subs.any(func(x): return x["kind"] == "pax" and x["a"] == n["a"].id and x["b"] == n["b"].id): continue
		cand.append(n)
	if cand.is_empty(): return {}
	var n: Dictionary = cand[rng.randi_range(0, cand.size() - 1)]
	return {"kind": "pax", "zone": true, "a": n["a"].id, "b": n["b"].id, "km": n["a"].pos.distance_to(n["b"].pos) / 1000}


func _cargo_offer() -> Dictionary:
	var src = industries.filter(func(i): return i.active and Defs.INDUSTRY[i.type].has("out") and not starved(i))
	if src.is_empty(): return {}
	var pick: Industry = src[rng.randi_range(0, src.size() - 1)]
	for c in Defs.INDUSTRY[pick.type]["out"]:
		var dst: Array = []
		for i: Industry in industries:
			if c in Defs.INDUSTRY[i.type].get("in", []):
				var d: float = i.pos.distance_to(pick.pos)
				if d > 3000 and d < 30000: dst.append([d, i])
		if dst.is_empty() or subs.any(func(x): return x["kind"] == "cargo" and x["a"] == pick.id and x["cargo"] == c): continue
		dst.sort_custom(func(p, q): return p[0] < q[0])
		var to: Array = dst[rng.randi_range(0, mini(3, dst.size()) - 1)]
		return {"kind": "cargo", "cargo": c, "a": pick.id, "b": to[1].id, "km": to[0] / 1000}
	return {}


func _sub_for(kind: String, cargo: String, from: Stop, to: Stop):
	for x in subs:
		var hit := false
		if kind == "pax" and x["kind"] == "pax":
			var fa = from.z if x.get("zone", false) else from.d; var ta = to.z if x.get("zone", false) else to.d
			hit = (fa == x["a"] and ta == x["b"]) or (fa == x["b"] and ta == x["a"])
		elif kind == "cargo" and x["kind"] == "cargo" and x["cargo"] == cargo:
			hit = from.ind.any(func(i): return i.id == x["a"]) and to.ind.any(func(i): return i.id == x["b"])
		if not hit: continue
		if not x["won"]: x["won"] = true; x["until"] = t + Defs.CFG["subLast"]; events.append({"type": "subWon", "sub": x})
		return x
	return null


## Biggest travel wishes the network cannot serve yet, as zone pairs: [{a: Zone, b: Zone, perHour}].
func needs(n := 8) -> Array:
	var both := {}
	for k in need:
		var a := int(k) / NZ; var b := int(k) % NZ
		if a == b: continue
		var kk := a * NZ + b if a < b else b * NZ + a
		both[kk] = both.get(kk, 0.0) + need[k] / need_k
	var out: Array = []
	for k in both:
		if both[k] > 1.5 * Defs.CFG["group"]: out.append({"a": zones[int(k) / NZ], "b": zones[int(k) % NZ], "perHour": both[k] * 0.3})
	out.sort_custom(func(x, y): return x["perHour"] > y["perHour"])
	return out.slice(0, n)


# ---- moving
func _move_ring(r: Route, v: Vehicle, dt: float) -> void:
	var sp := spd(r); var n := r.sid.size() - 1
	var rem := dt; var guard := 0; v.dir = 1
	while rem > 1e-9 and guard < 50:
		guard += 1
		if v.dwell > 0:
			var u := minf(v.dwell, rem); v.dwell -= u; rem -= u; continue
		var ti := n
		for i in n + 1:
			if r.ss[i] > v.pos + 0.5: ti = i; break
		var need_t := (r.ss[ti] - v.pos) / sp
		if need_t <= rem:
			rem -= need_t; v.pos = 0.0 if ti == n else r.ss[ti]; _arrive(r, v, 0 if ti == n else ti)
		else: v.pos += sp * rem; rem = 0


func _move(r: Route, v: Vehicle, dt: float) -> void:
	if r.ring: _move_ring(r, v, dt); return
	var sp := spd(r); var last := r.sid.size() - 1
	var rem := dt; var guard := 0
	while rem > 1e-9 and guard < 50:
		guard += 1
		if v.dwell > 0:
			var u := minf(v.dwell, rem); v.dwell -= u; rem -= u; continue
		var ti := -1
		if v.dir > 0:
			for i in last + 1:
				if r.ss[i] > v.pos + 0.5: ti = i; break
		else:
			for i in range(last, -1, -1):
				if r.ss[i] < v.pos - 0.5: ti = i; break
		if ti < 0:
			v.dir = -v.dir; _arrive(r, v, 0 if v.dir > 0 else last)
			if v.dwell <= 0: v.dwell = 0.2
			continue
		var need_t := absf(r.ss[ti] - v.pos) / sp
		if need_t <= rem:
			v.pos = r.ss[ti]; rem -= need_t
			if ti == 0: v.dir = 1
			elif ti == last: v.dir = -1
			_arrive(r, v, ti)
		else: v.pos += v.dir * sp * rem; rem = 0


func _arrive(r: Route, v: Vehicle, i: int) -> void:
	var stop: Stop = stops[r.sid[i]]; var moved := false
	stop.last_visit = t; stop.last_mode = r.mode
	if r.m.get("cargo", false):
		var ccap: float = r.m["ccap"]
		for c in v.c.keys():
			if not (v.c[c] > 0) or not stop.accepts.has(c): continue
			var a: Stop = stops[v.from[c]]; var q: float = v.c[c]
			var pay: float = inc_mult() * q * (Defs.CARGO[c][0] + Defs.CARGO[c][1] * a.pos.distance_to(stop.pos) / 1000)
			_book("cargo", pay, r); r.income += pay; cargo_delivered += q; r.boardings += q
			if _sub_for("cargo", c, a, stop) != null: _book("subsidy", pay * (Defs.CFG["subMult"] - 1), r)
			for ind: Industry in stop.ind:
				if c in Defs.INDUSTRY[ind.type].get("in", []): ind.stock += q; break
			v.c[c] = 0.0; moved = true
		for c in stop.cargo.keys():
			var have: float = stop.cargo[c]; var room := ccap
			for x in v.c.values(): room -= x
			if room <= 0 or have < 1 or not r.takes.has(c) or stop.accepts.has(c): continue
			var q := minf(room, floorf(have)); stop.cargo[c] -= q; v.c[c] = v.c.get(c, 0.0) + q; v.from[c] = stop.id; moved = true
			for ind: Industry in stop.ind:
				if c in Defs.INDUSTRY[ind.type].get("out", []): ind.taken += q; break
		v.cn = 0
		for x in v.c.values(): v.cn += x
	if r.m.get("pax", false):
		var cap: int = r.m["cap"]
		if v.n:
			var keep: Array = []
			for g in v.load:
				if g[2] != stop.id: keep.append(g); continue
				moved = true
				var rode := fposmod(r.ss[i] - g[3], r.len) if r.ring else absf(r.ss[i] - g[3])
				var pay = inc_mult() * Defs.CFG["fareKm"] * rode / 1000; _book("fares", pay, r); r.income += pay
				_settle([g[0], g[1], t, g[4]], stop, r)
			v.load = keep; v.n = keep.size()
		if stop.wait_n and v.n < cap:
			var w := stop.wait; var k := 0
			for x in w.size():
				var g: Array = w[x]
				if v.n < cap:
					var j := _plan(r, i, v.dir, g[0])
					if j >= 0:
						v.load.append([g[0], g[1], r.sid[j], r.ss[i], g[3]]); v.n += 1; r.boardings += 1; moved = true
						var pay = inc_mult() * Defs.CFG["fareBase"]; _book("fares", pay, r); r.income += pay
						continue
				w[k] = g; k += 1
			w.resize(k); stop.wait_n = k
	var fill = float(v.n) / r.m["cap"] if r.m.get("pax", false) else 0.0
	if r.m.get("cargo", false): fill = maxf(fill, v.cn / r.m["ccap"])
	r.load_ema += (fill - r.load_ema) * 0.08
	v.dwell = Defs.CFG["dwell"] if moved else 0.05; v.held = false
	if opt["timetable"] and r.vehicles.size() > 1:
		var C := r.len if r.ring else 2 * r.len
		var me := _phase(r, v, C); var vi := r.vehicles.find(v); var ahead := C; var behind := C
		for ui in r.vehicles.size():
			var u: Vehicle = r.vehicles[ui]
			if u == v or u.parked: continue
			var d := fposmod(_phase(r, u, C) - me, C)
			if d < 1 and ui > vi: d = C
			ahead = minf(ahead, d if d > 0 else C); behind = minf(behind, C - d if C - d > 0 else C)
		var hold: float = (behind - ahead) / 2 / r.m["speed"]
		if ahead < 0.8 * behind and hold > 0.3: v.dwell = maxf(v.dwell, minf(hold, Defs.CFG["holdMax"])); v.held = true


func _phase(r: Route, u: Vehicle, C: float) -> float:
	return fmod(u.pos if r.ring else (u.pos if u.dir > 0 else C - u.pos), C)


# ================================================================ save and load (the build history is replayed)
func serialize() -> Dictionary:
	var lines := {}
	for r: Route in routes.values():
		var vp := []
		for v: Vehicle in r.vehicles: vp.append([snappedf(v.pos, 0.1), v.dir, snappedf(v.dwell, 0.01), 1 if v.parked else 0, 1 if v.home else 0])
		lines[str(r.id)] = {"hist": r.hist, "today": r.today, "income": r.income, "boardings": r.boardings, "hr": r.hr, "vp": vp}
	var cev := []
	for e in city_ev:
		var x: Dictionary = e.duplicate(); var g = geo.ll(e["p"]); x["p"] = [g.x, g.y]; cev.append(x)
	var subs_out := []
	for x in subs: subs_out.append(x.duplicate())
	return {"v": 3, "dv": dv, "log": log, "t": t, "delivered": delivered, "lost": lost, "cargo": cargo_delivered, "sat": sat,
		"today": today, "hist": hist, "subs": subs_out, "subSeq": sub_seq, "lines": lines, "opt": opt,
		"rep": districts.map(func(d): return roundi(d.rep)), "bp": blocks.map(func(b): return roundi(b.pop)), "bj": blocks.map(func(b): return roundi(b.jobs)),
		"ind": industries.map(func(i): return [1 if i.active else 0, snappedf(i.prod, 0.001), roundi(i.stock), snappedf(i.staff, 0.01), roundi(i.work_day)]),
		"lounge": lounge, "cityEv": cev, "evSeq": ev_seq, "evNext": ev_next, "pull": zones.map(func(z): return z.pull),
		"st": stops.map(func(s): return snappedf(s.rating, 0.001))}


func restore(save: Dictionary) -> void:
	opt = Defs.DEFAULT_OPT.duplicate(); opt.merge(save.get("opt", {}), true)
	if save.has("pull"): _pull(save["pull"]); _demand()
	if save.has("bp") and int(save.get("dv", 1)) == dv:
		for i in blocks.size():
			if i < save["bp"].size(): blocks[i].pop = save["bp"][i]; blocks[i].jobs = save["bj"][i]
		_demand()
	elif save.has("bp") and bp0.size():
		for i in blocks.size():
			if i >= bp0.size() or i >= save["bp"].size(): continue
			blocks[i].pop = roundf(blocks[i].pop * clampf(save["bp"][i] / maxf(1, bp0[i]), 0.5, 3))
			blocks[i].jobs = roundf(blocks[i].jobs * clampf(save["bj"][i] / maxf(1, bj0[i]), 0.5, 3))
		_demand()
	if save.has("ind"):
		for k in industries.size():
			if k >= save["ind"].size(): break
			var x: Array = save["ind"][k]; var i: Industry = industries[k]
			i.active = int(x[0]) == 1; i.prod = x[1]; i.stock = x[2]; i.staff = x[3]; i.work_day = x[4]
		_ind_jobs(); _demand()
	var lg: Array = save.get("log", [])
	free = true; replaying = true
	var money_was := co.money
	for a in lg:
		match str(a[0]):
			"stop": place_stop(a[1], geo.xy(a[2], a[3]))
			"rmstop": remove_stop(int(a[1]))
			"road": build_road(geo.xy(a[1], a[2]), geo.xy(a[3], a[4]))
			"route": create_route(a[1], _items_from_log(a[2]))
			"reshape": reshape_route(int(a[1]), _items_from_log(a[2]))
			"night": set_service(int(a[1]), "night" if a[2] else "day")
			"svc": set_service(int(a[1]), a[2])
			"addplane": add_plane(a[1])
			"remplane": remove_plane(a[1])
			"addv": add_vehicle(int(a[1]))
			"remv": remove_vehicle(int(a[1]))
			"rmroute": delete_route(int(a[1]))
	free = false; replaying = false; co.money = money_was
	log = lg.duplicate(); t = save.get("t", t)
	delivered = save.get("delivered", 0); lost = save.get("lost", 0); cargo_delivered = save.get("cargo", 0); sat = save.get("sat", 0.8)
	today = _zero_book(); today.merge(save.get("today", {}), true); hist = save.get("hist", []); day_no = int(t / 1440)
	subs = save.get("subs", []); sub_seq = int(save.get("subSeq", 0))
	var lines: Dictionary = save.get("lines", {})
	for id in lines:
		var r: Route = routes.get(int(id))
		if r == null: continue
		var st: Dictionary = lines[id]
		r.hist = st.get("hist", []); r.today = st.get("today", {"inc": 0.0, "cost": 0.0}); r.income = st.get("income", 0); r.boardings = st.get("boardings", 0)
		r.hr = st.get("hr", null)
		if r.hr != null: r.hr["at"] = int(r.hr["at"]); r.hr["born"] = int(r.hr["born"])
		var vp: Array = st.get("vp", [])
		if vp.size() == r.vehicles.size():
			for k in vp.size():
				var v: Vehicle = r.vehicles[k]; var x: Array = vp[k]
				v.pos = clampf(x[0], 0, r.len); v.dir = -1 if int(x[1]) == -1 else 1; v.dwell = x[2]; v.parked = int(x[3]) == 1; v.home = int(x[4]) == 1
	if save.has("rep"):
		for i in mini(districts.size(), save["rep"].size()): districts[i].rep = save["rep"][i]
	if save.has("st"):
		for i in mini(stops.size(), save["st"].size()): stops[i].rating = save["st"][i]
	lounge = save.get("lounge", 0); _catchments()
	city_ev = []
	for e in save.get("cityEv", []):
		var x: Dictionary = e.duplicate()
		if x.get("p") is Array: x["p"] = geo.xy(x["p"][0], x["p"][1])
		elif x.has("lon"): x["p"] = geo.xy(x["lon"], x["lat"])
		x["id"] = int(x["id"]); city_ev.append(x)
	ev_seq = int(save.get("evSeq", 0)); ev_next = save.get("evNext", t + 600)


func _items_from_log(arr: Array) -> Array:
	var out := []
	for it in arr:
		if it is Array: out.append(geo.xy(it[0], it[1]))
		else: out.append(int(it))
	return out


## The nearest live stop of this kind within r metres, or -1.
func stops_near(p: Vector2, kind: String, r: float) -> int:
	var best := -1; var bd := r
	for s: Stop in stops:
		if s.dead or s.kind != kind: continue
		var d := s.pos.distance_to(p)
		if d < bd: bd = d; best = s.id
	return best



## People and jobs within r metres of a point: what a stop here would serve (blocks it would be nearest to are a
## close guess; this counts every block in reach).
func cover_at(p: Vector2, r: float) -> Vector2:
	var pp := 0.0; var jj := 0.0
	for b: Block in blocks:
		if b.pos.distance_to(p) < r: pp += b.pop; jj += b.jobs + b.ij
	return Vector2(pp, jj)

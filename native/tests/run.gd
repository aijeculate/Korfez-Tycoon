extends SceneTree
## Headless checks of the simulation: godot --headless --path native -s res://tests/run.gd
## Prints what it measures and ends with "RESULT: PASS" or "RESULT: FAIL <n>".

var fails := 0


func ok(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c: fails += 1


func _init() -> void:
	tombstone()
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	Vehicles.fit(mm, 5); Vehicles.fit(mm, 40); Vehicles.fit(mm, 3)
	ok(mm.instance_count == 64 and mm.visible_instance_count == -1, "markers: buffer grows in steps, every instance drawn (count %d, visible %d)" % [mm.instance_count, mm.visible_instance_count])
	var mm2 := MultiMesh.new(); mm2.transform_format = MultiMesh.TRANSFORM_3D; mm2.use_custom_data = true
	var buf := PackedFloat32Array(); buf.resize(16 * 5); buf.fill(1.0)
	Vehicles.upload(mm2, buf, 16)
	ok(mm2.instance_count == 32 and mm2.buffer.size() == 32 * 16 and mm2.buffer[16 * 5] == 0.0 and mm2.buffer[16 * 4] == 1.0, "vehicles: one buffer per frame, spares zeroed (count %d)" % mm2.instance_count)
	var put := {"a": PackedFloat32Array()}
	Vehicles._push(put["a"], Transform3D.IDENTITY)
	ok(put["a"].size() == 12, "vehicles: buffers in a dictionary fill in place (%d)" % put["a"].size())
	for id in ["izmir", "istanbul"]:
		if FileAccess.file_exists("res://cities/%s/world.json" % id): city(id)
		else: print("SKIP %s: no data" % id)
	print("RESULT: " + ("PASS" if fails == 0 else "FAIL %d" % fails))
	quit(1 if fails else 0)


# ---------------------------------------------------------------- reading Android's crash record
func _vi(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	while true:
		var c := v & 0x7f; v >>= 7
		if v: b.append(c | 0x80)
		else: b.append(c); break
	return b


func _pf(field: int, v) -> PackedByteArray:   # one protobuf field: an int or bytes
	var b := PackedByteArray()
	if v is int: b.append_array(_vi(field << 3)); b.append_array(_vi(v))
	else:
		var d: PackedByteArray = v.to_utf8_buffer() if v is String else v
		b.append_array(_vi((field << 3) | 2)); b.append_array(_vi(d.size())); b.append_array(d)
	return b


func tombstone() -> void:
	var fr := _pf(1, 0x1a2b3c) + _pf(2, 0x7f001a2b3c) + _pf(6, "/data/app/x/lib/arm64/libgodot_android.so") + _pf(8, "abc123")
	var fr2 := _pf(1, 0x44) + _pf(4, "abort") + _pf(5, 12) + _pf(6, "/apex/libc.so")
	var th := _pf(1, 900) + _pf(2, "VkThread") + _pf(4, fr) + _pf(4, fr2)
	var sig := _pf(1, 11) + _pf(2, "SIGSEGV") + _pf(3, 1) + _pf(4, "SEGV_MAPERR") + _pf(8, 1) + _pf(9, 0x10)
	var t := _pf(2, "samsung/x") + _pf(5, 800) + _pf(6, 900) + _pf(9, "com.korfez") + _pf(10, sig) + _pf(16, _pf(1, 900) + _pf(2, th))
	var s := CrashReport.tombstone(t)
	print(s)
	ok(s.contains("signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr 0x10"), "crash record: signal")
	ok(s.contains("#00 pc 00000000001a2b3c  /data/app/x/lib/arm64/libgodot_android.so (BuildId: abc123)"), "crash record: game frame")
	ok(s.contains("#01 pc 0000000000000044  /apex/libc.so (abort+12)"), "crash record: named frame")
	ok(s.contains("crashing thread \"VkThread\""), "crash record: thread")


func load_world(id: String, co: Company) -> World:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cities/%s/world.json" % id))
	var w := World.new(id, data, co, 7)
	if w.geo.load_dem("res://cities/" + id): w.build_land_mask()
	return w


func city(id: String) -> void:
	print("== ", id)
	var co := Company.new()
	var t0 := Time.get_ticks_msec()
	var w := load_world(id, co)
	if w == null: ok(false, id + " world could not be made (script error)"); return
	print("load ms ", Time.get_ticks_msec() - t0, " nodes ", w.gn_pos.size(), " edges ", w.ge.size(), " blocks ", w.blocks.size(), " districts ", w.districts.size(), " dem ", w.geo.has_dem())
	ok(w.blocks.size() > 100 and w.ge.size() > 100, id + " world loaded")

	# a bus line through the busiest places a few km apart
	var bl := w.blocks.duplicate(); bl.sort_custom(func(a, b): return a.pop + a.jobs > b.pop + b.jobs)
	var picks: Array = []
	for b in bl:
		if picks.size() >= 6: break
		if picks.any(func(p): return p.pos.distance_to(b.pos) < 1200): continue
		if picks.size() and picks.back().pos.distance_to(b.pos) > 5000: continue
		picks.append(b)
	var ids: Array = []
	for b in picks:
		var r := w.place_stop("road", b.pos)
		if r.has("stop"): ids.append(r["stop"].id)
		else: print("  stop failed ", r["err"], " at ", b.name)
	ok(ids.size() >= 4, "bus stops placed: %d" % ids.size())
	var rr := w.create_route("BUS", ids)
	ok(rr.has("route"), "bus line " + str(rr.get("err", "")))
	if not rr.has("route"): return
	var line: World.Route = rr["route"]
	print("  line km ", snappedf(line.len / 1000, 0.1), " stops ", line.sid.size())
	for k in 3: w.add_vehicle(line.id)
	var ts := Time.get_ticks_msec()
	w.step(60 * 6)  # 06:00 -> 12:00
	var ms := Time.get_ticks_msec() - ts
	print("  6 h took ms ", ms, " (", snappedf(ms / 360.0, 0.01), " ms per game minute)")
	var waiting := 0
	for s in w.stops: waiting += s.wait_n
	var p := w.line_profit(line)
	print("  boardings ", roundi(line.boardings), " fill ", snappedf(line.load_ema, 0.01), " waiting ", waiting, " net 24h ", roundi(p["net"]), " money ", roundi(co.money))
	ok(line.boardings > 50, "people ride the bus")
	# how many buses would this line want? riders waiting per bus-trip
	var loop = 2 * line.len / line.m["speed"]
	print("  round trip min ", roundi(loop), " headway ", roundi(loop / line.vehicles.size()))

	# timetable: vehicles spread out
	var ph: Array = []
	for v in line.vehicles: ph.append(v.pos if v.dir > 0 else 2 * line.len - v.pos)
	ph.sort(); var gaps: Array = []
	for i in ph.size(): gaps.append(fposmod(ph[(i + 1) % ph.size()] - ph[i], 2 * line.len))
	var mx: float = gaps.max(); var mean: float = 2 * line.len / ph.size()
	print("  spread ", snappedf(mx / mean, 0.01))
	ok(mx / mean < 2.2, "vehicles keep their spacing")

	# a freight train between a producer and a place that takes its cargo
	var src: World.Industry = null; var dst: World.Industry = null
	for i in w.industries:
		if not i.active or not Defs.INDUSTRY[i.type].has("rate"): continue
		for j in w.industries:
			if j == i or not j.active: continue
			var d: float = i.pos.distance_to(j.pos)
			if d > 4000 and d < 25000 and Defs.INDUSTRY[i.type]["out"][0] in Defs.INDUSTRY[j.type].get("in", []): src = i; dst = j; break
		if src: break
	if src:
		var a := w.place_stop("rail", src.pos + Vector2(150, 0)); var b := w.place_stop("rail", dst.pos + Vector2(150, 0))
		ok(a.has("stop") and b.has("stop"), "rail stations " + str(a.get("err", "")) + str(b.get("err", "")))
		if a.has("stop") and b.has("stop"):
			var tr = w.create_route("TRAIN", [a["stop"].id, b["stop"].id])
			ok(tr.has("route"), "train line " + str(tr.get("err", "")))
			if tr.has("route"):
				w.step(60 * 10)
				var r: World.Route = tr["route"]
				print("  train ", src.type, " -> ", dst.type, " km ", snappedf(r.len / 1000, 0.1), " cargo moved ", roundi(r.boardings), " income ", roundi(r.income))
				ok(r.boardings > 0, "the train carries cargo")
	else: print("  no industry pair for a freight test")

	# piers on any shore, and a cargo ship between two of them
	print("  industries ", w.industries.size())
	var piers_made: Array = []
	if w.piers.size():
		var c0: Vector2 = w.piers[0].pos
		for k in 40:
			if piers_made.size() >= 2: break
			var q := c0 + Vector2(cos(k * 0.7), sin(k * 0.7)) * (1200 + k * 120)
			var r := w.place_stop("pier", q)
			if r.has("stop") and (piers_made.is_empty() or r["stop"].pos.distance_to(piers_made[0].pos) > 1500): piers_made.append(r["stop"])
	ok(piers_made.size() == 2, "new piers on the shore: %d" % piers_made.size())
	if piers_made.size() == 2:
		var sr := w.create_route("SHIP", [piers_made[0].id, piers_made[1].id])
		ok(sr.has("route"), "cargo ship line " + str(sr.get("err", "")))
		if sr.has("route"): w.step(60); print("  ship km ", snappedf(sr["route"].len / 1000, 0.1))

	# save and load
	var snap = JSON.parse_string(JSON.stringify(w.serialize()))
	var co2 := Company.new(); co2.money = co.money
	var w2 := load_world(id, co2)
	w2.restore(snap)
	ok(w2.routes.size() == w.routes.size() and w2.stops.size() == w.stops.size(), "save and load keep the network")
	var same := true
	for rid in w.routes:
		var r1: World.Route = w.routes[rid]; var r2: World.Route = w2.routes.get(rid)
		if r2 == null or r2.vehicles.size() != r1.vehicles.size(): same = false; continue
		for k in r1.vehicles.size():
			if absf(r1.vehicles[k].pos - r2.vehicles[k].pos) > 1: same = false
	ok(same, "vehicles are where they were after loading")
	ok(absf(co2.money - co.money) < 1, "money unchanged by loading")

extends SceneTree
## Screenshots for checking the look on GitHub's computers (software rendering under xvfb):
## godot --path native --rendering-driver opengl3 -s res://tests/shots.gd  ->  native/check-shots/*.png

var out := ""
var main: Node
var G: Node


func _initialize() -> void:
	out = ProjectSettings.globalize_path("res://check-shots"); DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	change_scene_to_file("res://scenes/main.tscn")
	run()


func frames(n: int) -> void:
	for i in n: await process_frame


func shot(name: String) -> void:
	await frames(3)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out + "/" + name + ".png")
	print("shot ", name, " ", img.get_size())


func settle(map: MapView, secs := 8.0) -> void:
	var t0 := Time.get_ticks_msec()
	await frames(10)
	while map.loading() > 0 and Time.get_ticks_msec() - t0 < secs * 1000: await frames(5)
	await frames(30)


func run() -> void:
	await frames(20)
	main = current_scene; G = root.get_node("Game")
	var map: MapView = main.map
	await settle(map, 25)
	await shot("01-menu")
	if not G.city_available("izmir"): print("no izmir data"); quit(); return
	G.new_game("izmir")
	await frames(5)
	while G.busy: await frames(5)
	await frames(10)
	var w: World = G.world(); w.rng.seed = 3
	# a few lines through busy places, like a player would make
	var bl := w.blocks.duplicate(); bl.sort_custom(func(a, b): return a.pop + a.jobs > b.pop + b.jobs)
	var made := 0
	for k in 3:
		var ids: Array = []
		for b in bl.slice(k * 40, k * 40 + 400):
			if ids.size() >= 6: break
			if ids.any(func(i): return w.stops[i].pos.distance_to(b.pos) < 1300): continue
			if ids.size() and w.stops[ids.back()].pos.distance_to(b.pos) > 4500: continue
			var r := w.place_stop("road", b.pos)
			if r.has("stop"): ids.append(r["stop"].id)
		var rr := w.create_route(["BUS", "TRAM", "BUS"][k], ids)
		if rr.has("route"):
			made += 1
			for v in 3: w.add_vehicle(rr["route"].id)
	print("lines made ", made)
	w.step(120)
	var pts := PackedVector2Array()
	for s: World.Stop in w.stops: pts.append(s.pos)
	main.fit(pts)
	await frames(60); await settle(map)
	await shot("02-city")
	var r0: World.Route = w.routes.values()[0]
	map.look_at_point(w.point_at(r0, r0.len * 0.4), 1500); map.yaw = 0.6
	await settle(map, 30)
	await shot("03-iso")
	map.look_at_point(w.point_at(r0, r0.len * 0.4), 500); map.yaw = 0.9
	await settle(map, 20)
	await shot("04-close")
	G.running = false
	var v0: World.Vehicle = r0.vehicles[0]
	map.look_at_point(w.point_at(r0, v0.pos), 160); map.yaw = 1.2
	await settle(map, 20)
	await shot("04b-vehicle")
	G.running = true
	main.hud.set_tool("list"); main.hud.open_route = r0.id; main.hud.net.selected_route = r0.id; main.hud.render_sheet(true)
	map.look_at_point(w.point_at(r0, r0.len * 0.5), 5000); map.yaw = 0
	await settle(map)
	await shot("05-list")
	main.hud.set_tool("line"); main.hud.line_mode = "METRO"; main.hud._fill_chips(); main.hud.render_sheet(true)
	await shot("06-line-tool")
	# a metro station tapped right on a bus stop (it crashed on a phone), with everything drawing
	var bs: World.Stop = w.stops[w.routes.values()[0].sid[1]]
	main.hud.set_tool("stop"); main.hud.stop_kind = "metro"; main.hud._fill_chips()
	map.look_at_point(bs.pos, 2000); await settle(map)
	main.hud.on_tap(bs.pos, map.ground_to_screen(bs.pos)); await frames(30)
	print("metro on a bus stop: stops ", w.stops.size(), " last ", w.stops.back().kind)
	await shot("06a-metro-on-bus")
	# the controller cursor at 2.5x interface scale: the click must land under the cursor
	G.set_setting("ui_scale", 2.5); await frames(10)
	main.hud.stop_kind = "road"; main.hud._fill_chips()
	var target_p: Vector2 = w.point_at(r0, r0.len * 0.62)
	main.hud.set_tool(""); main.hud.set_tool("stop"); main.hud.stop_kind = "road"
	map.look_at_point(target_p, 2000); await settle(map)
	main.pad.active = true; main.pad.pos = Vector2(main.pad.get_viewport().get_visible_rect().size.x * 0.5, 100)
	print("pad expects a tap at ", map.screen_to_ground(main.pad.pos).round())
	print("pad pos ", main.pad.pos, " window ", main.pad._win(main.pad.pos), " visible ", main.pad.get_viewport().get_visible_rect().size, " win ", DisplayServer.window_get_size(), " ground back ", map.screen_to_ground(main.pad.pos), " target ", target_p)
	var k0 := w.stops.size(); main.pad._click(true); main.pad._click(false); await frames(5)   # same frame: software rendering is slow enough to make two frames a long press
	print("pad click: ", ("stop %d m from the cursor" % roundi(w.stops.back().pos.distance_to(target_p))) if w.stops.size() > k0 else "no stop made")
	await shot("06d-pad")
	main.pad.active = false; G.set_setting("ui_scale", 1.0); await frames(10)
	main.hud.stop_kind = "road"; main.hud.tool = ""; main.hud.set_tool("stop"); map.look_at_point(w.point_at(r0, r0.len * 0.3), 9000); map.yaw = 0.5
	main.overlay.hover = w.point_at(r0, r0.len * 0.3) + Vector2(400, 200)
	await settle(map); await shot("06b-zones")
	main.hud.set_tool(""); main.hud.mode = "people"; main.hud._fill_tools(); main.hud.set_tool("wants")
	map.look_at_point(w.point_at(r0, r0.len * 0.5), 14000); map.yaw = 0
	await settle(map); await shot("06c-people")
	for d0: World.District in w.districts.slice(0, 4): d0.rep = -500.0
	for d0: World.District in w.districts.slice(4, 9): d0.rep = 800.0
	main.hud.set_tool("districts"); map.look_at_point(w.point_at(r0, r0.len * 0.5), 26000)
	await settle(map); await shot("06d-districts")
	# a city event, and an industry with its trading partners
	w.ev_next = 0.0; w._event_plan()
	main.hud.set_tool("events"); await settle(map); await shot("06e-events")
	main.hud.set_tool("")
	var evs: Array = w.city_ev.filter(func(e): return e["kind"] != "storm")
	if evs.size():
		main.hud.open_event(evs[0]); await settle(map); await frames(20); await shot("06i-event")
	main.hud.sel = {}
	var ind: World.Industry = null
	for i2: World.Industry in w.industries:
		if i2.active and not Defs.INDUSTRY[i2.type].get("in", []).is_empty(): ind = i2; break
	if ind:
		main.hud.sel = {"t": "ind", "id": ind.id}; map.look_at_point(ind.pos, 16000); main.hud.render_sheet(true)
		await settle(map); await shot("06f-industry")
	main.hud.sel = {}
	main.hud.set_tool("inds"); main.hud.ind_focus = "food"; main.hud.render_sheet(true); map.look_at_point(w.point_at(r0, r0.len * 0.5), 26000)
	await settle(map); await shot("06h-chains")
	main.hud.mode = "build"; main.hud._fill_tools(); main.hud.set_tool("")
	# a stop's details: next vehicles, transfers, lines to join
	var st: World.Stop = w.stops[r0.sid[1]]
	main.hud.select_stop(st.id); map.look_at_point(st.pos, 2500); await settle(map); await frames(10)
	await shot("06g-stop")
	main.hud.sel = {}; main.hud.render_sheet(true)
	# the airport: built, one plane bought, its flights panel open; then folding a panel, then the city switcher
	G.company.money += 5000000
	var ra := w.place_stop("airport", w.airport_pos())
	print("airport ", ra.get("err", "ok"))
	if not ra.has("err"):
		print("plane ", w.add_plane(w.cc["flights"][0]["id"]), " ", w.add_plane(w.cc["flights"][5]["id"]))
		main.hud.select_stop(ra["stop"].id); map.look_at_point(ra["stop"].pos, 6000); await settle(map); await frames(20)
		await shot("06j-airport")
		main.hud._collapsed = true; main.hud.sheet_scroll.scroll_vertical = 300; await frames(30)
		print("folded scroll ", main.hud.sheet_scroll.scroll_vertical, " mode ", main.hud.sheet_scroll.vertical_scroll_mode)
		await shot("06l-folded")
		main.hud._collapsed = false
	main.hud.sel = {}; main.hud.set_tool("cities"); await frames(20)
	await shot("06k-cities")
	main.hud.set_tool("")
	root.size = Vector2i(540, 1170); await frames(20)
	main.hud.set_tool("list"); await settle(map)
	await shot("07-phone")
	main.menu.open_pause(); await frames(30)
	await shot("08-pause")
	main.menu.show_page("new"); await frames(20)
	await shot("09-new")
	root.size = Vector2i(1170, 540); await frames(20); main.menu.close(); await frames(20)
	await shot("10-landscape")
	root.size = Vector2i(1600, 900); await frames(10)
	if G.city_available("istanbul"):
		G.open_city("istanbul"); await frames(5)
		while G.busy: await frames(5)
		await frames(20)
		var wi: World = G.world()
		map.look_at_point(wi.geo.xy(28.985, 41.02), 2600); map.yaw = -0.4
		await settle(map, 40)
		await shot("11-istanbul")
		root.size = Vector2i(540, 1170); await frames(30)
		await shot("11b-istanbul-phone")
		root.size = Vector2i(1600, 900); await frames(20)
		map.look_at_point(wi.geo.xy(29.0, 41.03), 40000); map.yaw = 0
		await settle(map, 20)
		await shot("12-istanbul-wide")
	# save, load and export through the same paths the menus use
	var before: int = 0
	for c in G.cities.values(): before += c.routes.size()
	print("save ", G.save_to("check"))
	print("export ", G.export_save(ProjectSettings.globalize_path("user://check-export.json")))
	print("load ", G.load_slot("check")); await frames(5)
	while G.busy: await frames(5)
	var after: int = 0
	for c in G.cities.values(): after += c.routes.size()
	print("cities after load ", G.cities.keys(), " lines ", before, " -> ", after, " current ", G.current)
	print("import ", G.import_save(ProjectSettings.globalize_path("user://check-export.json"))); await frames(5)
	while G.busy: await frames(5)
	print("after import cities ", G.cities.keys(), " money ", roundi(G.company.money))
	print("saves ", G.list_saves().map(func(x): return x["slot"]))
	quit()

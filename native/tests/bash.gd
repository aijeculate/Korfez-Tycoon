extends SceneTree
## Bug bash: drives the real interface through everything a player can do and prints a STEP line before each
## action, so a crash shows where it happened and script errors show up next to the step that caused them.
## godot --headless --path native -s res://tests/bash.gd

var main: Node
var G: Node
var hud
var map
var n := 0


func _initialize() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	run()


func frames(k: int) -> void:
	for i in k: await process_frame


func step(what: String) -> void:
	n += 1; print("STEP %d %s" % [n, what])


## A finger on a button, as a phone delivers it: a touch, which Godot also turns into a mouse click.
func touch(c) -> void:
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree(): print("  (nothing to touch)"); return
	var p: Vector2 = c.get_global_rect().get_center()
	for down in [true, false]:
		var t := InputEventScreenTouch.new(); t.index = 0; t.position = p; t.pressed = down
		Input.parse_input_event(t); await frames(1)
	await frames(3)


func find_button(root: Node, text_part: String, variation := "") -> Button:
	for c in root.find_children("*", "Button", true, false):
		if c.is_visible_in_tree() and (text_part == "" or c.text.contains(text_part)) and (variation == "" or c.theme_type_variation == variation): return c
	return null


func tap(p: Vector2) -> void:
	hud.on_tap(p, map.ground_to_screen(p)); await frames(2)


func run() -> void:
	await frames(10)
	main = current_scene; G = root.get_node("Game"); hud = main.hud; map = main.map
	step("menu pages before a game")
	for p in ["new", "load", "settings", "about"]: main.menu.show_page(p); await frames(3); main.menu.back(); await frames(2)
	step("new game İzmir")
	G.new_game("izmir"); await frames(3)
	while G.busy: await frames(5)
	await frames(10)
	var w: World = G.world()
	var bl := w.blocks.duplicate(); bl.sort_custom(func(a, b): return a.pop + a.jobs > b.pop + b.jobs)
	map.look_at_point(bl[0].pos, 3000); await frames(5)

	step("bus stops by tapping")
	hud.set_tool("stop"); hud.stop_kind = "road"; hud._fill_chips()
	var bus: Array = []
	for b in bl.slice(0, 60):
		if bus.size() >= 6: break
		if bus.any(func(s): return s.pos.distance_to(b.pos) < 1100): continue
		var before := w.stops.size(); await tap(b.pos)
		if w.stops.size() > before: bus.append(w.stops.back())
	print("  bus stops ", bus.size())
	step("the same spot again (too close)")
	await tap(bus[0].pos)
	step("metro station on top of a bus stop (reported crash)")
	hud.stop_kind = "metro"; hud._fill_chips(); hud.render_sheet(true); await frames(2)
	await tap(bus[0].pos); await frames(10)
	await tap(bus[1].pos + Vector2(30, 20)); await frames(10)
	step("railway station on a bus stop")
	hud.stop_kind = "rail"; hud._fill_chips(); await tap(bus[2].pos); await frames(5)
	step("loading bay at an industry, pier on the shore, airport")
	hud.stop_kind = "truck"; hud._fill_chips()
	for i: World.Industry in w.industries.slice(0, 6): await tap(i.pos + Vector2(80, 0))
	hud.stop_kind = "pier"; hud._fill_chips()
	if w.piers.size(): await tap(w.piers[0].pos); await tap(w.piers[0].pos + Vector2(900, 700))
	hud.stop_kind = "airport"; hud._fill_chips(); await tap(w.airport_pos())
	step("sim runs a little with every kind of stop")
	G.set_speed(3); await frames(60)

	step("bus line by tapping stops, undo, confirm")
	hud.set_tool("line"); hud.line_mode = "BUS"; hud._fill_chips()
	for s in bus.slice(0, 5): await tap(s.pos)
	await tap(bl[200].pos)   # empty spot: no stop is built
	hud.draft = hud.draft_undo.pop_back() if hud.draft_undo.size() else hud.draft; hud._plan_ok(); hud.render_sheet(true)
	await tap(bus[4].pos)
	hud._confirm_line(); await frames(5)
	print("  lines ", w.routes.size())
	step("TOUCH: a long bus line confirmed with the real button (crashed on a phone)")
	hud.set_tool("line"); hud.line_mode = "BUS"; hud._fill_chips()
	for s in bus.slice(0, 6): await tap(s.pos)
	await tap(bus[0].pos)   # back to the start: a loop
	await frames(3)
	var nl := w.routes.size()
	await touch(find_button(hud.sheet_box, "", "Primary")); await frames(5)
	print("  lines ", nl, " -> ", w.routes.size())
	step("TOUCH: stop-kind chips, tool buttons, the panel's close button")
	hud.set_tool("stop"); await frames(3)
	for kname in ["Metro", "Tren", "Otobüs"]:
		await touch(find_button(hud.chip_row, kname))
		await tap(bus[3].pos + Vector2(40, 0))
	for k in hud.tool_btns.keys(): await touch(hud.tool_btns.get(k))   # looked up each time: touching one rebuilds them
	await touch(hud.mode_btn); await touch(hud.mode_btn)
	hud.set_tool("list"); await frames(3)
	for i in 4:
		var bs: Array = hud.sheet_box.find_children("*", "Button", true, false)
		if i < bs.size(): await touch(bs[i])
	await touch(find_button(hud.sheet_box, "+")); await touch(find_button(hud.sheet_box, "Gündüz")); await frames(3)
	step("TOUCH: menu rows")
	main.menu.open_pause(); await frames(4)
	await touch(find_button(main.menu.page_box, "")); await frames(4)   # back to the game
	main.menu.open_pause(); await frames(4)
	for row in ["Ayarlar", "Şehirler", "Kaydet"]:
		await touch(find_button(main.menu.page_box, row)); await frames(4); main.menu.back(); await frames(4)
	main.menu.close(); await frames(4)
	step("metro line between metro stations, with a bend")
	var metros := w.stops.filter(func(s): return s.kind == "metro" and not s.dead)
	hud.set_tool("line"); hud.line_mode = "METRO"; hud._fill_chips()
	if metros.size() >= 2:
		await tap(metros[0].pos); await tap((metros[0].pos + metros[1].pos) / 2 + Vector2(300, 0)); await tap(metros[1].pos); hud._confirm_line(); await frames(5)
	step("lorry line between loading bays")
	var bays := w.stops.filter(func(s): return s.kind == "truck" and not s.dead)
	hud.set_tool("line"); hud.line_mode = "TRUCK"; hud._fill_chips()
	for s in bays.slice(0, 3): await tap(s.pos)
	hud._confirm_line(); await frames(5)
	step("ship and ferry with the piers")
	var piers := w.stops.filter(func(s): return s.kind == "pier" and not s.dead)
	for m in ["FERRY", "SHIP"]:
		hud.set_tool("line"); hud.line_mode = m; hud._fill_chips()
		for s in piers.slice(0, 2): await tap(s.pos)
		hud._confirm_line(); await frames(3)
	print("  lines ", w.routes.size())

	step("line list: open, vehicles, service, reshape with an inserted stop")
	var r: World.Route = w.routes.values()[0]
	hud.show_route(r.id); await frames(3)
	w.add_vehicle(r.id); w.add_vehicle(r.id); w.remove_vehicle(r.id); hud.render_sheet(true)
	w.set_service(r.id, "all"); hud.render_sheet(true)
	hud.start_edit(r)
	if bus.size() > 5: await tap(bus[5].pos)
	hud._confirm_line(); await frames(3)
	step("select a stop, remove an unused one")
	hud.set_tool(""); await tap(bus[0].pos); await frames(2)
	var unused := w.stops.filter(func(s): return not s.dead and s.routes.is_empty())
	if unused.size(): hud.select_stop(unused[0].id); w.remove_stop(unused[0].id); hud.render_sheet(true)
	step("run the city at full speed for a while")
	G.set_speed(3)
	for i in 40: await frames(10)
	print("  day ", w.day(), " money ", roundi(G.company.money), " delivered ", w.delivered)

	step("people mode: wishes, districts and an advert, industries, subsidies")
	hud.mode = "people"; hud._fill_tools()
	for t in ["wants", "districts", "inds", "subs"]: hud.set_tool(t); await frames(3)
	hud.set_tool("districts"); await tap(bl[0].pos); await frames(2)
	if hud.sel.get("t") == "district": w.advertise(hud.sel["id"], "small"); hud.render_sheet(true)
	hud.set_tool("inds"); await tap(w.industries[0].pos); await frames(2)
	hud.mode = "build"; hud._fill_tools(); hud.set_tool("")
	step("money panel, borrow and repay")
	hud.set_tool("money"); G.company.borrow(); hud.render_sheet(true); G.company.repay(); hud.render_sheet(true)
	step("search")
	hud.set_tool("find"); hud._find_text = "kar"; await frames(3); hud._find_results(); await frames(2)
	step("camera: zoom, turn, tilt, north up")
	map.zoom_at(Vector2(400, 300), 0.3); map.turn_at(Vector2(400, 300), 1.0); await frames(5); map.north_up(); await frames(30)
	step("controller cursor click lands under the cursor (interface scaled 2x)")
	G.set_setting("ui_scale", 2.0); await frames(5)
	hud.set_tool("stop"); hud.stop_kind = "road"; hud._fill_chips()
	main.pad.active = true; main.pad.pos = map.ground_to_screen(bl[300].pos)
	var before := w.stops.size()
	main.pad._click(true); await frames(2); main.pad._click(false); await frames(4)
	if w.stops.size() > before: print("  pad stop lands ", roundi(w.stops.back().pos.distance_to(bl[300].pos)), " m from the cursor")
	else: print("  pad click made no stop (no street there?)")
	G.set_setting("ui_scale", 1.0); main.pad.active = false

	step("menus in game: pause, every page, settings, back")
	main.menu.open_pause(); await frames(3)
	for p in ["save", "load", "cities", "settings", "about"]: main.menu.show_page(p); await frames(3); main.menu.back(); await frames(2)
	for k in [["lang", "en"], ["quality", "low"], ["labels", false], ["sound", false], ["music", false], ["terrain_shade", false], ["orientation", "landscape"]]:
		G.set_setting(k[0], k[1]); await frames(2)
	for k in [["lang", "tr"], ["quality", "high"], ["labels", true], ["sound", true], ["music", true], ["terrain_shade", true], ["orientation", "auto"]]:
		G.set_setting(k[0], k[1])
	main.menu.close(); await frames(5)

	step("second city: İstanbul, stops and a line there, then back")
	G.open_city("istanbul"); await frames(3)
	while G.busy: await frames(5)
	await frames(10)
	var wi: World = G.world()
	var bi := wi.blocks.duplicate(); bi.sort_custom(func(a, b): return a.pop + a.jobs > b.pop + b.jobs)
	hud.tool = ""; hud.set_tool("stop"); hud.stop_kind = "road"; hud._fill_chips()
	var ist: Array = []
	for b in bi.slice(0, 80):
		if ist.size() >= 4: break
		if ist.any(func(s): return s.pos.distance_to(b.pos) < 1000): continue
		var k0 := wi.stops.size(); await tap(b.pos)
		if wi.stops.size() > k0: ist.append(wi.stops.back())
	hud.set_tool("line"); hud.line_mode = "BUS"; hud._fill_chips()
	var t0 := Time.get_ticks_msec()
	for s in ist: await tap(s.pos)
	print("  İstanbul line planning ms ", Time.get_ticks_msec() - t0)
	hud._confirm_line()
	for i in 20: await frames(10)
	G.open_city("izmir"); await frames(10)

	step("save, load, back button")
	G.save_to("bash"); G.load_slot("bash"); await frames(3)
	while G.busy: await frames(5)
	await frames(10)
	main.back(); await frames(3); main.back(); await frames(3)
	step("done")
	print("BASH DONE")
	quit()

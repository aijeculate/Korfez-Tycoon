extends Node
## Builds the game screen: the 3D map, the network and vehicles on it, the interface, the menus, the controller cursor.

var map: MapView
var net: NetLayer
var veh: Vehicles
var hud: Hud
var overlay: MapOverlay
var menu: Menu
var pad: Pad
var ui: CanvasLayer
var _drift := 0.0


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	UI.decide_k()
	get_viewport().size_changed.connect(_apply_scale); _apply_scale()
	Game.settings_changed.connect(_apply_settings)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color("#0c1c28")
	env.environment = e; add_child(env)
	map = MapView.new(); add_child(map)
	net = NetLayer.new(); add_child(net)
	veh = Vehicles.new(); add_child(veh)
	ui = CanvasLayer.new(); add_child(ui)
	overlay = MapOverlay.new(); overlay.map = map; ui.add_child(overlay)
	hud = Hud.new(); hud.main = self; hud.map = map; hud.net = net; hud.visible = false; ui.add_child(hud)
	menu = Menu.new(); menu.main = self; ui.add_child(menu)
	pad = Pad.new(); pad.main = self; ui.add_child(pad)
	map.tapped.connect(_tap)
	map.long_pressed.connect(_long)
	hud.open_menu.connect(func(): menu.open_pause())
	overlay.hud = hud
	map.hovered.connect(func(p): overlay.hover = p)
	Game.city_changed.connect(_on_city)
	_apply_settings()
	# behind the main menu, the city turns slowly in its isometric view
	var first := ""
	for id in Defs.CITY_ORDER:
		if Game.city_available(id): first = id; break
	if first != "":
		map.open(first); var s: Array = Defs.CITIES[first]["start"]
		map.look_at_point(map_geo(first).xy(s[0], s[1]), 2400); map.yaw = 0.5
	menu.open_main()
	if Game.crashed_last:
		menu.crash_note()
		# ask Android how the last session ended, once the game is up and drawing
		get_tree().create_timer(1.5).timeout.connect(func(): CrashReport.collect())
	else: DirAccess.remove_absolute(CrashReport.OUT)


func _tap(p: Vector2, sp: Vector2) -> void:
	if hud.visible and not menu.visible: hud.on_tap(p, sp)


func _long(p: Vector2, sp: Vector2) -> void:
	if hud.visible and not menu.visible: hud.on_long_press(p, sp)


func map_geo(id: String) -> Geo:
	var data: Dictionary = Game._city_data(id)
	return Geo.new(data["bbox"])


func _apply_scale() -> void:
	var ws := Vector2(DisplayServer.window_get_size())
	if ws.x < 2 or ws.y < 2: return   # no window (headless tests)
	var f := 1.0
	if OS.has_feature("mobile"): f = DisplayServer.screen_get_dpi() / 160.0 * 0.92
	else: f = maxf(1.0, DisplayServer.screen_get_scale())   # a monitor shows the game at its own resolution; UI.k sizes the interface
	f *= float(Game.settings.get("ui_scale", 1.0))
	f = clampf(f, 0.75, ws.x / 340.0)
	get_tree().root.content_scale_size = Vector2i(ws / f)


func _apply_settings() -> void:
	_apply_scale()
	var low: bool = Game.settings.get("quality", "high") == "low"
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X
	# phones with 90 or 120 Hz screens would otherwise draw every frame twice as often as a game like this needs, for
	# nothing but battery and heat: 60 is smooth, the battery saver setting 30
	Engine.max_fps = 30 if low else (60 if OS.has_feature("mobile") else 0)
	if OS.has_feature("mobile"):
		var o: String = Game.settings.get("orientation", "auto")
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE if o == "landscape" else
			(DisplayServer.SCREEN_SENSOR_PORTRAIT if o == "portrait" else DisplayServer.SCREEN_SENSOR))


func _on_city(id: String) -> void:
	var w := Game.world()
	if map.city != id: map.open(id)
	net.bind(map, w); veh.bind(map, w); overlay.w = w
	hud.visible = true; hud.bind(w)
	var pts := PackedVector2Array()
	for s: World.Stop in w.stops:
		if not s.dead: pts.append(s.pos)
	if pts.size() > 1: fit(pts)
	else:
		var s: Array = Defs.CITIES[id]["start"]
		map.fly_to(w.geo.xy(s[0], s[1]), 7000, 1.2)


var _mem_t := 0.0


func _process(delta: float) -> void:
	_mem_t += delta
	if _mem_t > 30:   # a line in the log now and then: if the phone ever closes the game for memory, it shows
		_mem_t = 0
		print("[mem] %d MB, video %d MB, %d objects, %d nodes, %d fps" % [Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576,
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576, Performance.get_monitor(Performance.OBJECT_COUNT),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Engine.get_frames_per_second()])
	if menu.visible and menu.page_is_main():
		_drift += delta
		map.target += Vector2(cos(_drift * 0.05), sin(_drift * 0.04)) * 18 * delta
		map.yaw += delta * 0.012; map._dirty = true


# ---------------------------------------------------------------- things the interface asks of the map
func ring(p: Vector2, c: Color) -> void:
	overlay.ring(p, c)


func fit(coords: PackedVector2Array) -> void:
	if coords.is_empty(): return
	var r := Rect2(coords[0], Vector2.ZERO)
	for p in coords: r = r.expand(p)
	var vs := get_viewport().get_visible_rect().size
	var cover := hud.map_bottom_inset() / vs.y if hud.visible else 0.0
	var s := maxf(r.size.y * 1.5, r.size.x * 1.4 * vs.y / vs.x) / maxf(0.35, 1 - cover)
	s = clampf(s, 1200, 60000)
	var c := r.get_center() - Vector2(0, s * cover * 0.45)
	map.fly_to(c, s)


func fly(p: Vector2, s: float) -> void:
	map.fly_to(p, s)


func grow_line(r: World.Route) -> void:
	overlay.grow(r.coords, Defs.color(r.mode).lightened(0.2))


func show_wish(a: Vector2, b: Vector2) -> void:
	overlay.wish(a, b)


# ---------------------------------------------------------------- the phone's back button, leaving and coming back
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST: back()
		NOTIFICATION_WM_CLOSE_REQUEST:
			if Game.started: Game.save_to("auto")
			Game.running_flag(false); get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			if Game.started: Game.save_to("auto")
			Game.running_flag(false)
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			Game.running_flag(true)


func back() -> void:
	if menu.visible: menu.back(); return
	if hud.draft.size() or hud.tool != "" or not hud.sel.is_empty():
		hud.sel = {}; net.highlight_stop = -1
		if hud.tool == "line" and hud.draft.size(): hud._reset_draft(); hud.render_sheet(true)
		else: hud.set_tool("")
		return
	menu.open_pause()

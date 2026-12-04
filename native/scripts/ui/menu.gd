class_name Menu
extends Control
## Main menu and pause menu: a destination board over the city, which turns slowly behind it in 3D.
## Pages: main, new game (pick a city), load, save, cities in this company, settings, about.

var main: Node
var board: PanelContainer
var page_box: VBoxContainer
var title_box: VBoxContainer
var scroll: ScrollContainer
var logo: TextureRect
var shade: Control
var stack: Array = []
var page := ""
var was_running := true
var in_game := false
var load_lbl: Label


func _ready() -> void:
	theme = UI.build(); set_anchors_preset(Control.PRESET_FULL_RECT)
	shade = Control.new(); shade.set_anchors_preset(Control.PRESET_FULL_RECT); shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.draw.connect(_draw_shade); add_child(shade)
	board = PanelContainer.new(); board.add_theme_stylebox_override("panel", UI.box(Color(UI.BOARD, 0.96), 14, UI.RULE, 1)); add_child(board)
	var m := MarginContainer.new()
	for s in ["left", "right"]: m.add_theme_constant_override("margin_" + s, 22)
	m.add_theme_constant_override("margin_top", 20); m.add_theme_constant_override("margin_bottom", 18); board.add_child(m)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 14); m.add_child(v)
	# the logo: the app icon beside the name, "Körfez" heavy and "Tycoon" light in amber, as on the icon's artwork
	var head := HBoxContainer.new(); head.add_theme_constant_override("separation", 16); v.add_child(head)
	logo = TextureRect.new(); logo.texture = Logo.tex(168); logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; logo.custom_minimum_size = Vector2(84, 84); logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(logo)
	title_box = VBoxContainer.new(); title_box.add_theme_constant_override("separation", -4); title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL; head.add_child(title_box)
	var t1 := UI.label("Körfez", "", 54); t1.add_theme_font_override("font", UI.sans_black); t1.add_theme_color_override("font_color", Color("#f1f1ee"))
	var t2 := UI.label("Tycoon", "", 34); t2.add_theme_font_override("font", UI.sans_light); t2.add_theme_color_override("font_color", UI.AMBER)
	title_box.add_child(t1); title_box.add_child(t2)
	var tag := UI.label(T.t("tagline"), "Quiet", 14); tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; tag.custom_minimum_size.x = 200; title_box.add_child(tag)
	tag.name = "Tag"
	var rule := ColorRect.new(); rule.color = UI.RULE; rule.custom_minimum_size.y = 1; v.add_child(rule)
	scroll = ScrollContainer.new(); scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	page_box = VBoxContainer.new(); page_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL; page_box.add_theme_constant_override("separation", 4)
	scroll.add_child(page_box)
	load_lbl = UI.label("", "Dots", 18); load_lbl.visible = false; v.add_child(load_lbl)
	Game.loading.connect(func(on): load_lbl.visible = on; load_lbl.text = T.t("loadingCity"))
	Game.city_changed.connect(_on_city_ready)
	get_viewport().size_changed.connect(_layout); _layout()


func _process(_d: float) -> void:
	if load_lbl.visible: load_lbl.modulate.a = 0.55 + 0.45 * sin(Time.get_ticks_msec() / 180.0)


func _on_city_ready(_id: String) -> void:
	if visible and Game.started: _close_now()


func _close_now() -> void:
	visible = false; modulate.a = 1; Game.running = true
	main.hud.visible = true


func _draw_shade() -> void:
	var vs := shade.size
	var wide := vs.x > vs.y
	# darken where the board is, let the city show through elsewhere
	for i in 24:
		var k := float(i) / 24
		if wide: shade.draw_rect(Rect2(vs.x * k, 0, vs.x / 24 + 1, vs.y), Color(0.02, 0.03, 0.04, 0.78 * pow(1 - k, 1.4) + (0.18 if in_game else 0.0)))
		else: shade.draw_rect(Rect2(0, vs.y * (1 - k) - vs.y / 24, vs.x, vs.y / 24 + 1), Color(0.02, 0.03, 0.04, 0.82 * pow(1 - k, 1.2) + (0.18 if in_game else 0.0)))


func _layout() -> void:
	var vs := get_viewport_rect().size
	var sa := DisplayServer.get_display_safe_area(); var ws := DisplayServer.window_get_size(); var k := vs.x / maxf(1, ws.x)
	var top := maxf(16, sa.position.y * k + 12) if OS.has_feature("mobile") else 24.0
	if vs.x > vs.y:
		var bw := clampf(vs.x * 0.4, 360, 520)
		board.position = Vector2(maxf(24, sa.position.x * k + 16) if OS.has_feature("mobile") else 40.0, top)
		board.size = Vector2(bw, vs.y - top - 24)
	else:
		var lft := maxf(12, sa.position.x * k + 12) if OS.has_feature("mobile") else 12.0
		var rgt := maxf(12, vs.x - (sa.position.x + sa.size.x) * k + 12) if OS.has_feature("mobile") and sa.size.x > 0 else 12.0
		board.position = Vector2(lft, maxf(top, vs.y * 0.3)); board.size = Vector2(vs.x - lft - rgt, vs.y - board.position.y - 16)
	var small := vs.y < 520
	title_box.get_child(0).add_theme_font_size_override("font_size", UI.fs(40 if small else 54))
	title_box.get_child(1).add_theme_font_size_override("font_size", UI.fs(26 if small else 34))
	logo.custom_minimum_size = Vector2(60, 60) if small else Vector2(84, 84)
	title_box.get_node("Tag").visible = not small
	shade.queue_redraw()


## The game closed unexpectedly last time: say so on the menu, with a way to send the log.
## Added after the page has been built (pages are built a frame later), or the rebuild would sweep it away.
func crash_note() -> void:
	_crash_note.call_deferred()


func _crash_note() -> void:
	if page != "main": return
	var p := PanelContainer.new(); p.add_theme_stylebox_override("panel", UI.box(UI.BOARD, 8, UI.WARN, 1, 12))
	var v := VBoxContainer.new(); p.add_child(v)
	var l := UI.label(T.t("crashed"), "", 14); l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.custom_minimum_size.x = 200; v.add_child(l)
	var b := UI.button(T.t("exportLog"), "Plain", "export"); b.pressed.connect(func(): _pick_path("log")); v.add_child(b)
	page_box.add_child(p); page_box.move_child(p, 0)


func page_is_main() -> bool:
	return visible and page == "main"


# ---------------------------------------------------------------- opening and closing
func open_main() -> void:
	in_game = false; visible = true; stack = []; show_page("main"); main.hud.visible = false


func open_pause() -> void:
	in_game = true; was_running = Game.running; Game.running = false; visible = true; stack = []; show_page("pause"); Sfx.play("menu")
	main.hud.visible = false
	modulate.a = 0; create_tween().tween_property(self, "modulate:a", 1.0, 0.18)


func close() -> void:
	if not Game.started: return
	var tw := create_tween(); tw.tween_property(self, "modulate:a", 0.0, 0.14)
	tw.tween_callback(func(): visible = false; modulate.a = 1)
	Game.running = was_running if in_game else true
	main.hud.visible = true; main.hud.refresh_all()


func back() -> void:
	if stack.size() > 1:
		stack.pop_back(); var p: String = stack.pop_back(); show_page(p)
	elif in_game: close()


## Pages change after the current input event has been handled (see Hud.render_sheet): the row that was pressed
## must not be removed while the touch is still being delivered to it.
func show_page(p: String) -> void:
	page = p
	_show_page_now.call_deferred(p)


func _show_page_now(p: String) -> void:
	if page != p: return
	stack.append(p)
	for c in page_box.get_children(): page_box.remove_child(c); c.queue_free()
	match p:
		"main": _main()
		"pause": _pause()
		"new": _new()
		"load": _load()
		"save": _save()
		"cities": _cities()
		"settings": _settings()
		"about": _about()
	UI.let_scroll(page_box); UI.fit_width(page_box)
	# rows come in one after another
	var i := 0
	for c in page_box.get_children():
		c.modulate.a = 0; var tw := create_tween(); tw.tween_interval(0.025 * i); tw.tween_property(c, "modulate:a", 1.0, 0.16); i += 1
	scroll.scroll_vertical = 0
	await get_tree().process_frame
	for c in page_box.get_children():
		if c is Button and not c.disabled: c.grab_focus(); break


# ---------------------------------------------------------------- rows
func _row(icon: String, text: String, sub := "", cb := Callable(), accent := false) -> Button:
	var b := Button.new(); b.custom_minimum_size.y = 58 if sub == "" else 66; b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var n := UI.box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0); var h := UI.box(UI.PRESS, 8, Color(0, 0, 0, 0), 0)
	h.border_color = UI.AMBER; h.border_width_left = 3
	b.add_theme_stylebox_override("normal", n); b.add_theme_stylebox_override("hover", UI.hover_or(n, h)); b.add_theme_stylebox_override("pressed", h); b.add_theme_stylebox_override("focus", h)
	var r := HBoxContainer.new(); r.set_anchors_preset(Control.PRESET_FULL_RECT); r.offset_left = 12; r.offset_right = -10; r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_constant_override("separation", 14)
	var ic := TextureRect.new(); ic.texture = Icon.tex(icon, 24, UI.AMBER); ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED; ic.custom_minimum_size.x = 26
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE; r.add_child(ic)
	var v := VBoxContainer.new(); v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; v.alignment = BoxContainer.ALIGNMENT_CENTER; v.add_theme_constant_override("separation", -2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UI.label(text, "Bold", 19 if accent else 17)
	if accent: l.add_theme_color_override("font_color", UI.AMBER)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_child(l)
	if sub != "":
		var s := UI.label(sub, "Quiet", 13); s.mouse_filter = Control.MOUSE_FILTER_IGNORE; s.clip_text = true; s.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; v.add_child(s)
	r.add_child(v)
	var ch := TextureRect.new(); ch.texture = Icon.tex("next", 18, UI.INK2); ch.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED; ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_child(ch); b.add_child(r)
	if cb.is_valid(): b.pressed.connect(func(): Sfx.play("tick"); cb.call())
	page_box.add_child(b)
	return b


func _head(text: String, sub := "") -> void:
	var h := HBoxContainer.new()
	if stack.size() > 1 or in_game:
		var bk := UI.button("", "", "back"); bk.custom_minimum_size = Vector2(44, 44); bk.pressed.connect(back); h.add_child(bk)
	var v := VBoxContainer.new(); v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; v.add_theme_constant_override("separation", 0)
	v.add_child(UI.label(text, "Title", 22))
	if sub != "":
		var s := UI.label(sub, "Quiet"); s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; s.custom_minimum_size.x = 160; v.add_child(s)
	h.add_child(v); page_box.add_child(h)


func _slot_sub(s: Dictionary) -> String:
	var names: Array = s["cities"].map(func(c): return Defs.CITIES[c]["name"] if Defs.CITIES.has(c) else c)
	return T.t("slotLine", {"day": int(s["day"]), "money": UI.money(s["money"]), "cities": ", ".join(names)})


# ---------------------------------------------------------------- pages
func _main() -> void:
	var saves := Game.list_saves()
	if saves.size():
		var s: Dictionary = saves[0]
		_row("play", T.t("continue"), _slot_sub(s), func(): _load_slot(s["slot"]), true)
	_row("plus", T.t("newGame"), "", func(): show_page("new"), saves.is_empty())
	_row("load", T.t("loadGame"), "", func(): show_page("load"))
	_row("settings", T.t("settings"), "", func(): show_page("settings"))
	_row("info", T.t("about"), "", func(): show_page("about"))
	if not OS.has_feature("mobile"): _row("exit", T.t("quit"), "", func(): get_tree().quit())


func _pause() -> void:
	var w := Game.world()
	_row("play", T.t("resume"), "%s · %s" % [Defs.CITIES[Game.current]["name"], T.t("when", {"d": w.day(), "h": "%02d:%02d" % [w.clock().x, w.clock().y]})], close, true)
	_row("save", T.t("saveGame"), Game.slot, func(): show_page("save"))
	_row("load", T.t("loadGame"), "", func(): show_page("load"))
	_row("city", T.t("cities"), ", ".join(Game.cities.keys().map(func(c): return Defs.CITIES[c]["name"])), func(): show_page("cities"))
	_row("settings", T.t("settings"), "", func(): show_page("settings"))
	_row("exit", T.t("toMenu"), "", func(): Game.save_to("auto"); Game.started = false; Game.running = false; open_main())


func _new() -> void:
	_head(T.t("pickCity"))
	for id in Defs.CITY_ORDER:
		var c: Dictionary = Defs.CITIES[id]; var ok := Game.city_available(id)
		var card := Button.new(); card.custom_minimum_size.y = 110; card.focus_mode = Control.FOCUS_ALL; card.disabled = not ok
		var n := UI.box(UI.PAPER, 12, UI.RULE, 1); var h := UI.box(UI.PRESS, 12, UI.AMBER, 2)
		card.add_theme_stylebox_override("normal", n); card.add_theme_stylebox_override("hover", UI.hover_or(n, h)); card.add_theme_stylebox_override("focus", h)
		card.add_theme_stylebox_override("pressed", h); card.add_theme_stylebox_override("disabled", n)
		var v := VBoxContainer.new(); v.set_anchors_preset(Control.PRESET_FULL_RECT); v.offset_left = 18; v.offset_top = 14; v.offset_right = -14
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_theme_constant_override("separation", 0)
		v.add_child(UI.label(c["name"].to_upper(), "Dots", 34))
		v.add_child(UI.label(T.t("cityPeople", {"n": c["people"]}) if ok else T.t("notReady"), "Quiet", 14))
		for ch in v.get_children(): ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(v)
		card.pressed.connect(func():
			Sfx.play("line"); Game.new_game(id))
		page_box.add_child(card)


func _load_slot(slot: String) -> void:
	if Game.load_slot(slot): Sfx.play("line")
	else: main.hud.toast(T.t("loadFailed"), true)


func _load() -> void:
	_head(T.t("saves"))
	var saves := Game.list_saves()
	if saves.is_empty(): page_box.add_child(UI.label(T.t("noSaves"), "Quiet"))
	for s in saves:
		var name: String = T.t("autoSave") if s["slot"] == "auto" else s["slot"]
		var row := _row("save", name, _slot_sub(s) + "  ·  " + str(s["made"]).replace("T", " ").left(16), func(): _load_slot(s["slot"]))
		var acts := HBoxContainer.new(); acts.add_theme_constant_override("separation", 8); acts.alignment = BoxContainer.ALIGNMENT_END
		var ex := UI.button(T.t("exportSave"), "Plain", "export"); ex.add_theme_font_size_override("font_size", UI.fs(13))
		ex.pressed.connect(func(): _pick_save_path(s["slot"]))
		var del := UI.button(T.t("delete"), "Danger"); del.add_theme_font_size_override("font_size", UI.fs(13))
		del.pressed.connect(func(): Game.delete_slot(s["slot"]); stack.pop_back(); show_page("load"))
		acts.add_child(ex); acts.add_child(del); page_box.add_child(acts)
	_row("import", T.t("importSave"), "", _pick_import)


func _save() -> void:
	_head(T.t("saveGame"))
	var e := LineEdit.new(); e.placeholder_text = T.t("slotName"); e.text = Game.slot if Game.slot != "" else "%s %d" % [Defs.CITIES[Game.current]["name"], Game.world().day()]
	e.custom_minimum_size.y = 54; page_box.add_child(e)
	var go := UI.button(T.t("saveGame"), "Primary", ""); go.custom_minimum_size.y = 48
	var do := func():
		var n := e.text.strip_edges()
		if n == "" or n == "auto": return
		if Game.save_to(n): main.hud.toast(T.t("saved", {"name": n})); Sfx.play("money"); close()
	go.pressed.connect(do); e.text_submitted.connect(func(_t): do.call())
	page_box.add_child(go)
	for s in Game.list_saves():
		if s["slot"] == "auto": continue
		_row("save", T.t("overwrite") + ": " + s["slot"], _slot_sub(s), func(): e.text = s["slot"]; do.call())


func _cities() -> void:
	_head(T.t("cities"), T.t("citiesSub"))
	for id in Defs.CITY_ORDER:
		var c: Dictionary = Defs.CITIES[id]
		if not Game.city_available(id): _row("city", c["name"], T.t("notReady")); continue
		if id == Game.current: _row("districts", c["name"], T.t("here") + " · " + T.t("running", {"n": Game.world().routes.size()}), close, true)
		elif Game.cities.has(id):
			_row("city", T.t("openCity", {"city": c["name"]}), T.t("running", {"n": Game.cities[id].routes.size()}), func(): Game.open_city(id))
		else: _row("plus", T.t("addCity", {"city": c["name"]}), T.t("cityPeople", {"n": c["people"]}), func(): Game.open_city(id))


func _choice(label_key: String, key: String, options: Array) -> void:
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 6)
	var l := UI.label(T.t(label_key), "Bold", 15); v.add_child(l)
	var h := HFlowContainer.new(); h.add_theme_constant_override("h_separation", 6); h.add_theme_constant_override("v_separation", 6); v.add_child(h)
	for o in options:
		var b := UI.button(o[1], "Plain"); b.add_theme_font_size_override("font_size", UI.fs(13)); b.custom_minimum_size = Vector2(0, 40)
		var cur = Game.settings.get(key)
		var same: bool = (float(cur) == float(o[0])) if (cur is float or cur is int) and (o[0] is float or o[0] is int) else str(cur) == str(o[0])
		if same:
			b.add_theme_stylebox_override("normal", UI.box(UI.AMBER, 8, UI.AMBER, 0, 10)); b.add_theme_color_override("font_color", UI.AMBER_INK)
			b.add_theme_stylebox_override("hover", UI.box(UI.AMBER, 8, UI.AMBER, 0, 10)); b.add_theme_color_override("font_hover_color", UI.AMBER_INK)
		b.pressed.connect(func():
			Game.set_setting(key, o[0]); Sfx.play("tick")
			stack.pop_back(); show_page("settings")
			if key == "lang": main.hud._fill_tools(); main.hud._fill_chips())
		h.add_child(b)
	var sp := Control.new(); sp.custom_minimum_size.y = 6; v.add_child(sp)
	page_box.add_child(v)


func _settings() -> void:
	_head(T.t("settings"))
	var onoff := [[true, T.t("on")], [false, T.t("off")]]
	_choice("set_lang", "lang", [["tr", "Türkçe"], ["en", "English"]])
	_choice("set_orientation", "orientation", [["auto", T.t("or_auto")], ["landscape", T.t("or_landscape")], ["portrait", T.t("or_portrait")]])
	_choice("set_sound", "sound", onoff)
	_choice("set_haptics", "haptics", onoff)
	_choice("set_quality", "quality", [["high", T.t("q_high")], ["low", T.t("q_low")]])
	var hz := roundi(DisplayServer.screen_get_refresh_rate())
	_choice("set_fps", "fps", [[0, T.t("fps_max", {"n": hz}) if hz > 0 else T.t("fps_max0")], [60, "60"], [30, "30"]])
	_choice("set_ui_scale", "ui_scale", [[0.85, "85%"], [1.0, "100%"], [1.15, "115%"], [1.3, "130%"], [1.5, "150%"]])
	_choice("set_labels", "labels", onoff)
	_choice("set_pad_speed", "pad_speed", [[0.6, "−"], [1.0, "="], [1.5, "+"]])
	_choice("set_autosave_min", "autosave_min", [[1, "1"], [2, "2"], [5, "5"]])
	if Game.started and Game.world():
		page_box.add_child(UI.label(T.t("game_rules"), "Head"))
		var w := Game.world()
		var h := HBoxContainer.new(); h.custom_minimum_size.y = 52
		var l := UI.label(T.t("opt_economy"), "Bold", 15); l.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(l)
		for e in ["easy", "normal", "hard"]:
			var b := UI.button(T.t("eco_" + e), "Plain"); b.add_theme_font_size_override("font_size", UI.fs(13))
			if w.opt["economy"] == e: b.add_theme_stylebox_override("normal", UI.box(UI.AMBER, 8, UI.AMBER, 0, 10)); b.add_theme_color_override("font_color", UI.AMBER_INK)
			b.pressed.connect(func():
				for c in Game.cities.values(): c.opt["economy"] = e
				stack.pop_back(); show_page("settings"))
			h.add_child(b)
		page_box.add_child(h)
		for k in ["events", "hours", "timetable", "growth", "reputation", "subsidies"]:
			var cb := CheckButton.new(); cb.text = T.t("opt_" + k); cb.button_pressed = w.opt[k]; cb.custom_minimum_size.y = 48
			cb.add_theme_font_override("font", UI.sans_bold)
			cb.toggled.connect(func(v):
				for c in Game.cities.values(): c.opt[k] = v; c.dirty = true)
			page_box.add_child(cb)
	if Game.last_log() != "": _row("info", T.t("exportLog"), T.t("exportLogSub"), func(): _pick_path("log"))
	_row("export", T.t("exportSettings"), "", func(): _pick_path("settings"))
	_row("import", T.t("importSettings"), "", func(): _pick_path("import_settings"))


func _about() -> void:
	_head(T.t("about"))
	var l := UI.label(T.t("aboutText"), "Quiet", 14); l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.custom_minimum_size.x = 200
	page_box.add_child(l)


# ---------------------------------------------------------------- files: the system's own file picker where there is one
func _pick_save_path(slot: String) -> void:
	_pick_path("save:" + slot)


func _pick_import() -> void:
	_pick_path("import_save")


func _pick_path(what: String) -> void:
	var saving := not what.begins_with("import")
	var fname := "korfez-ayarlar.json" if what == "settings" else "korfez-%s.json" % what.trim_prefix("save:")
	if what == "log": fname = "korfez-cokme-kaydi.txt"
	var cb := func(ok: bool, paths: PackedStringArray, _f: int):
		if not ok or paths.is_empty(): return
		_file_done(what, paths[0])
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show("Körfez Tycoon", OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS), fname, false,
			DisplayServer.FILE_DIALOG_MODE_SAVE_FILE if saving else DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, PackedStringArray(["*.txt"] if what == "log" else ["*.json"]), cb)
	else:
		var d := FileDialog.new(); d.access = FileDialog.ACCESS_FILESYSTEM; d.use_native_dialog = false
		d.file_mode = FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
		d.filters = PackedStringArray(["*.json"]); d.current_file = fname; d.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		d.file_selected.connect(func(p): _file_done(what, p); d.queue_free()); d.canceled.connect(d.queue_free)
		add_child(d); d.popup_centered_ratio(0.8)


func _file_done(what: String, path: String) -> void:
	var ok := false
	if what.begins_with("save:"):
		var slot := what.trim_prefix("save:")
		var src := FileAccess.get_file_as_string(Game.SAVE_DIR + "/" + slot.validate_filename() + ".json")
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f: f.store_string(src); f.close(); ok = true
	elif what == "settings": ok = Game.export_settings(path)
	elif what == "log": ok = Game.export_log(path)
	elif what == "import_settings": ok = Game.import_settings(path)
	elif what == "import_save":
		ok = Game.import_save(path)
	var msg := T.t("exported") if not what.begins_with("import") else T.t("imported")
	if main.hud.visible: main.hud.toast(msg if ok else T.t("importFailed"), not ok)
	if visible and page != "":
		var p := page; stack.pop_back(); show_page(p)

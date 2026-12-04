class_name Hud
extends Control
## The game screen's interface: the top board (money, date, time controls), the toolbar, and one panel that slides in
## with whatever is in hand: building stops, drawing a line, the line list, a stop, the city's wishes and requests.

signal open_menu

var main: Node
var map: MapView
var net: NetLayer
var w: World

var mode := "build"            # build | people
var tool := ""                 # stop | line | list | road | wants | districts | inds | subs
var stop_kind := "road"
var line_mode := "BUS"
var draft: Array = []          # stop ids and bend points (Vector2)
var draft_undo: Array = []
var draft_plan := {}
var editing := -1
var open_route := -1
var sel := {}                  # {t: "stop"|"ind"|"district", id}
var ind_focus := ""            # an industry type picked from the chains list: its chain stands out on the map
var road_a = null

var top: PanelContainer
var cash: Label
var when: Label
var city_btn: Button
var readout: Button
var pause_btn: Button
var speed_btn: Button
var tools_bar: PanelContainer
var tool_row: BoxContainer
var mode_btn: Button
var tool_btns := {}
var chips: PanelContainer
var chip_row: HBoxContainer
var sheet: PanelContainer
var sheet_box: VBoxContainer
var sheet_scroll: ScrollContainer
var toast_box: VBoxContainer
var _cash_shown := 0.0
var _sheet_key := ""
var _slow := 0.0
var _wide := false
var _safe := Rect2()
var _sheet_tw: Tween
var _sheet_open := false
var _last_day := -1
var _live: Array = []
var compass: Button
var _needle: Control          # little updaters for numbers on the panel, run twice a second

const TOOLS := {"build": ["stop", "line", "list"], "people": ["wants", "events", "districts", "inds", "subs"]}
const STOP_KINDS := ["road", "metro", "rail", "pier", "truck", "airport"]
const LINE_MODES := ["BUS", "TRAM", "METRO", "TRAIN", "FERRY", "SHIP", "TRUCK"]


func _ready() -> void:
	theme = UI.build()
	set_anchors_preset(Control.PRESET_FULL_RECT); mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_top(); _build_tools(); _build_sheet()
	move_child(sheet, 0)   # panels slide under the top bar and the dock, never over them
	toast_box = VBoxContainer.new(); toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE; toast_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	toast_box.add_theme_constant_override("separation", 6); add_child(toast_box)
	compass = UI.button(""); compass.custom_minimum_size = Vector2(46, 46); compass.size = Vector2(46, 46)
	compass.add_theme_stylebox_override("normal", UI.box(UI.BOARD, 23, UI.RULE, 1)); compass.add_theme_stylebox_override("hover", UI.box(UI.PRESS, 23, UI.RULE, 1))
	compass.pressed.connect(func(): map.north_up(); Sfx.play("tick")); add_child(compass); compass.visible = false; compass.modulate.a = 0.0
	_needle = Control.new(); _needle.mouse_filter = Control.MOUSE_FILTER_IGNORE; _needle.size = Vector2(46, 46); _needle.pivot_offset = Vector2(23, 23)
	_needle.draw.connect(func():
		_needle.draw_colored_polygon(PackedVector2Array([Vector2(23, 8), Vector2(29, 23), Vector2(17, 23)]), UI.BAD)
		_needle.draw_colored_polygon(PackedVector2Array([Vector2(23, 38), Vector2(29, 23), Vector2(17, 23)]), UI.INK2))
	compass.add_child(_needle)
	_build_loader()
	get_viewport().size_changed.connect(layout)
	layout()


# ---------------------------------------------------------------- loading a city
## While a city is being prepared, and then while the map around you streams in, the screen dims and a card in the
## middle says so with a turning ring, instead of the game seeming to sit there doing nothing.
var _loader: Control
var _load_lb: Label
var _load_sub: Label
var _ring: Control
var _load_on := false
var _map_wait_until := 0


func _build_loader() -> void:
	_loader = ColorRect.new(); (_loader as ColorRect).color = Color(0, 0, 0, 0.55); _loader.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loader.mouse_filter = Control.MOUSE_FILTER_STOP; _loader.visible = false; _loader.modulate.a = 0.0; add_child(_loader)
	var cc := CenterContainer.new(); cc.set_anchors_preset(Control.PRESET_FULL_RECT); cc.mouse_filter = Control.MOUSE_FILTER_IGNORE; _loader.add_child(cc)
	var card := PanelContainer.new(); card.add_theme_stylebox_override("panel", UI.box(UI.BOARD, 18, UI.RULE, 1, 22)); cc.add_child(card)
	var v := VBoxContainer.new(); v.alignment = BoxContainer.ALIGNMENT_CENTER; v.add_theme_constant_override("separation", 10); card.add_child(v)
	_ring = Control.new(); _ring.custom_minimum_size = Vector2(UI.s(54), UI.s(54)); _ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.draw.connect(func():
		var c := _ring.size / 2; var r := minf(c.x, c.y) - 4; var a := Time.get_ticks_msec() / 1000.0 * TAU * 0.8
		_ring.draw_arc(c, r, 0, TAU, 48, Color(UI.AMBER, 0.18), 4.0, true)
		_ring.draw_arc(c, r, a, a + TAU * 0.3, 24, UI.AMBER, 4.0, true))
	v.add_child(_ring)
	_load_lb = UI.label("", "Title"); _load_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; v.add_child(_load_lb)
	_load_sub = UI.label("", "Quiet", 13); _load_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; v.add_child(_load_sub)
	_load_sub.custom_minimum_size.x = UI.s(240)
	Game.loading.connect(func(on: bool):
		if on: _load_on = true; move_child(_loader, get_child_count() - 1)
		else: _map_wait_until = Time.get_ticks_msec() + 8000)   # then wait for the map around you, at most 8 s


func _tick_loader(delta: float) -> void:
	var now := Time.get_ticks_msec()
	var map_busy := not Game.busy and now < _map_wait_until and map.loading() > 0
	if _load_on and not Game.busy and not map_busy: _load_on = false; _map_wait_until = 0
	var want := 1.0 if _load_on else 0.0
	_loader.modulate.a = move_toward(_loader.modulate.a, want, delta * 4.0)
	_loader.visible = _loader.modulate.a > 0.01
	if not _loader.visible: return
	var id: String = Game.pending if Game.pending != "" else Game.current
	var nm: String = Defs.CITIES[id]["name"] if Defs.CITIES.has(id) else ""
	_load_lb.text = nm
	_load_sub.text = T.t("loadPrep") if Game.busy else T.t("loadMap", {"n": map.loading()})
	_ring.queue_redraw()


func bind(world: World) -> void:
	w = world; draft = []; draft_plan = {}; editing = -1; open_route = -1; sel = {}; net.selected_route = -1
	_cash_shown = Game.company.money; _sheet_key = ""
	refresh_all()


# ---------------------------------------------------------------- building the pieces
func _build_top() -> void:
	top = PanelContainer.new(); add_child(top)
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 0); top.add_child(row)
	# the money, big, then the buttons: the city (it lists the cities to switch between), pause, speed, find, menu
	readout = Button.new(); readout.flat = true; readout.focus_mode = Control.FOCUS_NONE; readout.custom_minimum_size.y = UI.s(56)
	readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	readout.pressed.connect(func(): set_tool("money"))
	var rv := VBoxContainer.new(); rv.add_theme_constant_override("separation", 0); rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.set_anchors_preset(Control.PRESET_FULL_RECT); rv.offset_left = UI.s(14); rv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cash = UI.label("₺0", "Dots", 25); cash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	when = UI.label("", "Quiet", 12); when.mouse_filter = Control.MOUSE_FILTER_IGNORE
	when.clip_text = true; when.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	rv.add_child(cash); rv.add_child(when); readout.add_child(rv); row.add_child(readout)
	city_btn = _top_btn("", "city"); city_btn.pressed.connect(set_tool.bind("cities")); row.add_child(city_btn)
	pause_btn = _top_btn("", "pause"); pause_btn.pressed.connect(_toggle_pause); row.add_child(pause_btn)
	speed_btn = _top_btn("1×", ""); speed_btn.add_theme_font_override("font", UI.dots); speed_btn.add_theme_font_size_override("font_size", UI.fs(19))
	speed_btn.add_theme_color_override("font_color", UI.AMBER); speed_btn.pressed.connect(_cycle_speed); row.add_child(speed_btn)
	var find := _top_btn("", "find"); find.pressed.connect(set_tool.bind("find")); row.add_child(find)
	var menu := _top_btn("", "menu"); menu.pressed.connect(func(): open_menu.emit()); row.add_child(menu)


## On a narrow phone the buttons get a little narrower so the money keeps its big digits; only if it still can't fit
## do the digits get a touch smaller. Nothing runs off the side of the screen.
var _top_fs := 0
var _top_w := 400.0   # the width layout() gives the top bar (its own size grows with whatever is inside it)
func _fit_top() -> void:
	var row0 := top.get_child(0)
	var btns: Array = row0.get_children().slice(1)
	var narrow := _top_w < UI.s(560)
	var pad := 6.0 if narrow else 10.0
	var bw := UI.s(44) if narrow else UI.s(52)
	var used := 0.0
	for bb: Button in btns:
		if bb.custom_minimum_size.x != bw:
			bb.custom_minimum_size.x = bw
			for k in ["normal", "hover", "pressed"]:
				var x := bb.get_theme_stylebox(k) as StyleBoxFlat
				if x: x.content_margin_left = pad; x.content_margin_right = pad
		used += maxf(bw, bb.get_combined_minimum_size().x)
	var room := _top_w - used - UI.s(26)
	var f := cash.get_theme_font("font"); var big := UI.fs(25)
	var tw := f.get_string_size(cash.text, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
	var fs := clampi(floori(big * room / maxf(1, tw)), UI.fs(19), big)
	if fs != _top_fs: _top_fs = fs; cash.add_theme_font_size_override("font_size", fs)
	var rw := maxf(f.get_string_size(cash.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, UI.s(96)) + UI.s(24)
	if absf(readout.custom_minimum_size.x - rw) > 1: readout.custom_minimum_size.x = rw
	if top.size.x > _top_w + 1: top.size.x = _top_w   # shrink back once the contents fit again


func _top_btn(text: String, icon: String) -> Button:
	var b := UI.button(text); b.custom_minimum_size = Vector2(UI.s(52), UI.s(56))
	if icon != "": Icon.attach(b, icon, 22, UI.AMBER)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sep := StyleBoxFlat.new(); sep.bg_color = Color(0, 0, 0, 0); sep.border_color = UI.RULE; sep.border_width_left = 1
	sep.content_margin_left = 10; sep.content_margin_right = 10
	b.add_theme_stylebox_override("normal", sep)
	var h: StyleBoxFlat = sep.duplicate(); h.bg_color = UI.PRESS; b.add_theme_stylebox_override("hover", h); b.add_theme_stylebox_override("pressed", h)
	return b


func _build_tools() -> void:
	tools_bar = PanelContainer.new(); add_child(tools_bar)
	tools_bar.add_theme_stylebox_override("panel", UI.box(UI.BOARD, 18, UI.RULE, 1, 6))
	tool_row = BoxContainer.new(); tool_row.add_theme_constant_override("separation", 2); tools_bar.add_child(tool_row)   # a plain box: it turns into a column on wide screens
	chips = PanelContainer.new(); add_child(chips); chips.visible = false
	chips.add_theme_stylebox_override("panel", UI.box(UI.BOARD, 18, UI.RULE, 1, 5))
	var sc := ScrollContainer.new(); sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	chips.add_child(sc)
	chip_row = HBoxContainer.new(); chip_row.add_theme_constant_override("separation", 4); sc.add_child(chip_row)
	_make_tools(); _fill_tools()


## The toolbar and the chips are made once and only shown, hidden and restyled afterwards: nothing in them is ever
## freed while a finger is on it.
var _chip_btns := {}   # "stop:road", "line:BUS", ... -> Button


## The dock: on the left the mode switch (build / people) as an outlined pill, then the tools of that mode. Each tool is
## an icon over its name, centred; the chosen one turns amber with a short bar under it.
func _make_tools() -> void:
	mode_btn = Button.new(); mode_btn.focus_mode = Control.FOCUS_NONE; mode_btn.custom_minimum_size = Vector2(UI.s(64), UI.s(56))
	var pill := UI.box(Color(UI.AMBER, 0.1), 14, Color(UI.AMBER, 0.55), 1); var pill_h := UI.box(Color(UI.AMBER, 0.2), 14, UI.AMBER, 1)
	mode_btn.add_theme_stylebox_override("normal", pill); mode_btn.add_theme_stylebox_override("hover", pill)
	mode_btn.add_theme_stylebox_override("pressed", pill_h); mode_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_stack(mode_btn, "build", UI.AMBER)
	mode_btn.pressed.connect(flip_mode)
	tool_row.add_child(mode_btn)
	var gap := Control.new(); gap.custom_minimum_size = Vector2(4, 4); tool_row.add_child(gap)
	for m in TOOLS:
		for k in TOOLS[m]:
			var b := _tool_button(_ticon(k), ""); b.pressed.connect(set_tool.bind(k)); tool_row.add_child(b); tool_btns[k] = b
	for k in STOP_KINDS: _make_chip("stop", k)
	for k in LINE_MODES: _make_chip("line", k)


## Icon centred over a label, laid out by containers (a Button's own icon placement put it off centre), plus the
## little "chosen" bar. Kept as metadata so the button can be restyled in place.
func _stack(b: Button, icon: String, col: Color) -> void:
	var v := VBoxContainer.new(); v.set_anchors_preset(Control.PRESET_FULL_RECT); v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 3); v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := TextureRect.new(); ic.texture = Icon.tex(icon, 22, col); ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	ic.custom_minimum_size = Vector2(0, UI.s(24)); ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lb := UI.label("", "Bold", 11); lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.add_theme_color_override("font_color", col); lb.clip_text = true
	var bar := Panel.new(); bar.custom_minimum_size = Vector2(0, 3); bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("panel", UI.box(UI.AMBER, 2, UI.AMBER, 0)); bar.mouse_filter = Control.MOUSE_FILTER_IGNORE; bar.modulate.a = 0
	v.add_child(ic); v.add_child(lb); v.add_child(bar); b.add_child(v)
	b.set_meta("ic", ic); b.set_meta("lb", lb); b.set_meta("bar", bar); b.set_meta("icon", icon)


func _tool_button(icon: String, text: String) -> Button:
	var b := Button.new(); b.focus_mode = Control.FOCUS_NONE; b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b.custom_minimum_size = Vector2(UI.s(52), UI.s(56))
	var n := UI.box(Color(0, 0, 0, 0), 12, Color(0, 0, 0, 0), 0); var h := UI.box(UI.PRESS, 12, Color(0, 0, 0, 0), 0)
	b.add_theme_stylebox_override("normal", n); b.add_theme_stylebox_override("hover", UI.hover_or(n, h)); b.add_theme_stylebox_override("pressed", h)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_stack(b, icon, UI.INK)
	(b.get_meta("lb") as Label).text = text
	return b


func flip_mode() -> void:
	mode = "people" if mode == "build" else "build"
	print("[ui] mode ", mode)
	tool_row.modulate.a = 0.35; tool_row.create_tween().tween_property(tool_row, "modulate:a", 1.0, 0.22)
	set_tool(""); _fill_tools()


## Shows the tools of the current mode and refreshes their names (the language may have changed).
func _fill_tools() -> void:
	(mode_btn.get_meta("lb") as Label).text = T.t("mode_" + mode)
	(mode_btn.get_meta("ic") as TextureRect).texture = Icon.tex(mode, 22, UI.AMBER)
	for m in TOOLS:
		for k in TOOLS[m]:
			var b: Button = tool_btns[k]; b.visible = m == mode; (b.get_meta("lb") as Label).text = T.t("tool_" + k)
	_mark_tools()
	if _wide: layout.call_deferred()   # the column on the right is as tall as the tools in it


func _ticon(k: String) -> String:
	return "road_tool" if k == "road" else k


func _mark_tools() -> void:
	for k in tool_btns:
		var on: bool = k == tool
		var b: Button = tool_btns[k]; var col := UI.AMBER if on else UI.INK2
		(b.get_meta("ic") as TextureRect).texture = Icon.tex(b.get_meta("icon"), 22, UI.AMBER if on else UI.INK)
		(b.get_meta("lb") as Label).add_theme_color_override("font_color", col)
		var bar: Panel = b.get_meta("bar")
		if b.get_meta("on", false) != on:
			b.set_meta("on", on)
			var tw := bar.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(bar, "custom_minimum_size:x", 18.0 if on else 0.0, 0.22); tw.tween_property(bar, "modulate:a", 1.0 if on else 0.0, 0.18)


func _build_sheet() -> void:
	sheet = PanelContainer.new(); add_child(sheet); sheet.theme_type_variation = "Paper"; sheet.visible = false
	sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	sheet_scroll = ScrollContainer.new(); sheet_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sheet.add_child(sheet_scroll)
	var m := MarginContainer.new(); m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]: m.add_theme_constant_override("margin_" + side, 14)
	m.add_theme_constant_override("margin_top", 10); m.add_theme_constant_override("margin_bottom", 12)
	sheet_scroll.add_child(m)
	sheet_box = VBoxContainer.new(); sheet_box.add_theme_constant_override("separation", 8); sheet_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(sheet_box)


# ---------------------------------------------------------------- layout: phone portrait, phone landscape, tablet, PC
## Everything floats on the map with the same margins. Tall screens: top bar across, the dock along the bottom, panels
## rising from the dock. Wide screens: the top bar on the left, panels as a column under it, the dock and the chips
## centred in the space to the right of that column, messages over that space too.
var DOCK_H := UI.s(68)
var _side_w := 0.0       # wide screens: the panel column's width
var _dock_x := Vector2() # wide screens: the span the dock is centred in


func layout() -> void:
	var vs := get_viewport_rect().size
	var sa := DisplayServer.get_display_safe_area(); var ws := DisplayServer.window_get_size()
	var k := vs.x / maxf(1, ws.x)
	_safe = Rect2(Vector2(sa.position) * k, Vector2(sa.size) * k) if sa.size.x > 0 and OS.has_feature("mobile") else Rect2(Vector2.ZERO, vs)
	var L := maxf(10, _safe.position.x + 10); var R := maxf(10, vs.x - _safe.end.x + 10); var Tm := maxf(10, _safe.position.y + 8)
	var B := maxf(10, vs.y - _safe.end.y + 8)
	_wide = vs.x > vs.y * 1.15 and vs.x >= 640
	tool_row.vertical = _wide
	var TH := UI.s(56); var top_end := Tm + TH + 10; var cw := 46.0
	if _wide:
		# wide screens (a PC, a tablet or phone on its side): panels down the left, the dock as a slim column on the
		# right, just as tall as its buttons, in the middle of the screen's height
		_side_w = clampf(vs.x * 0.3, UI.s(320), UI.s(440))
		var col := tool_row.get_combined_minimum_size() + Vector2(14, 14)
		col.x = maxf(col.x, UI.s(84)); col.y = minf(col.y, vs.y - top_end - B)
		tools_bar.size = col; tools_bar.position = Vector2(vs.x - R - col.x, top_end + (vs.y - top_end - B - col.y) / 2)
		_top_w = minf(vs.x - L - R, UI.s(620)); top.position = Vector2(L, Tm); top.size = Vector2(_top_w, TH)
		var x0 := L + _side_w + 10; var x1 := tools_bar.position.x - 10
		_dock_x = Vector2(x0, x1)
		sheet.position = Vector2(L, top_end); sheet.custom_minimum_size = Vector2(_side_w, 0); sheet.size = Vector2(_side_w, 0)
		_sheet_max = vs.y - top_end - B
		chips.position = Vector2(x0, vs.y - B - UI.s(52)); chips.size = Vector2(x1 - x0, UI.s(52))
		toast_box.position = Vector2(x0, top_end); toast_box.size = Vector2(minf(UI.s(420), x1 - x0 - cw - 10), 10)
		compass.position = Vector2(vs.x - R - cw, top_end)
	else:
		_top_w = vs.x - L - R; top.position = Vector2(L, Tm); top.size = Vector2(_top_w, TH)
		tools_bar.position = Vector2(L, vs.y - B - DOCK_H); tools_bar.size = Vector2(vs.x - L - R, DOCK_H)
		sheet.position.x = L; sheet.custom_minimum_size = Vector2(vs.x - L - R, 0); sheet.size.x = vs.x - L - R
		_sheet_max = (vs.y - top_end - DOCK_H - B) * 0.55
		chips.position = Vector2(L, tools_bar.position.y - UI.s(60)); chips.size = Vector2(vs.x - L - R, UI.s(52))
		toast_box.position = Vector2(L, top_end); toast_box.size = Vector2(vs.x - L - R - cw - 10, 10)
		compass.position = Vector2(vs.x - R - cw, top_end)
	_fit_sheet()


var _sheet_max := 400.0


var _collapsed := false    # the panel folded down to its title row
var _sheet_h := 0.0        # the panel's height as shown, easing towards what its content needs


func _fit_sheet() -> void:
	if not sheet.visible: return
	var full := sheet_box.get_combined_minimum_size().y + 26
	if _collapsed and sheet_box.get_child_count() > 0: full = (sheet_box.get_child(0) as Control).get_combined_minimum_size().y + 26
	var target := minf(full, _sheet_max)
	# the height eases to where it should be: panels grow, fold and change size smoothly instead of jumping
	var dt := get_process_delta_time()
	_sheet_h = target if _sheet_h <= 0 else lerpf(_sheet_h, target, 1.0 - pow(0.00002, dt))
	if absf(_sheet_h - target) < 0.5: _sheet_h = target
	var want := _sheet_h
	# a folded panel shows its title only, so nothing underneath may scroll into view
	var mode := ScrollContainer.SCROLL_MODE_DISABLED if _collapsed else ScrollContainer.SCROLL_MODE_AUTO
	if sheet_scroll.vertical_scroll_mode != mode: sheet_scroll.vertical_scroll_mode = mode
	if _collapsed and sheet_scroll.scroll_vertical != 0: sheet_scroll.scroll_vertical = 0
	sheet_scroll.custom_minimum_size.y = want - 2
	sheet.size.y = want
	if _wide: sheet.position.y = top.position.y + UI.s(56) + 10
	else:
		var bottom := chips.position.y - 8 if chips.visible else tools_bar.position.y - 8
		sheet.position.y = bottom - want
	map_bottom_inset()


## How much of the bottom of the screen the interface covers, so the map can keep things in view.
func map_bottom_inset() -> float:
	if _wide: return get_viewport_rect().size.y - (chips.position.y if chips.visible else _safe.end.y)
	if not sheet.visible: return get_viewport_rect().size.y - tools_bar.position.y
	return get_viewport_rect().size.y - sheet.position.y


## The airport's routes: every city it can fly to, how many planes fly there, and who flew last time. A plane is bought
## for one route and shuttles there and back; travellers reach the airport on your lines and pay a fare by distance.
func _flights(ap: World.Stop) -> void:
	_head(T.t("flights"))
	var P: Dictionary = Defs.PLANE
	var lounge := _text("")
	var lu := func(): lounge.text = T.t("loungeN", {"n": roundi(w.lounge)}) + ("  " + T.t("noLineAirport") if ap.routes.is_empty() else "")
	lu.call(); _live.append(lu)
	for c: Dictionary in w.cc["flights"]:
		var id: String = c["id"]
		var card := PanelContainer.new(); card.add_theme_stylebox_override("panel", UI.box(UI.PRESS, 12, UI.RULE, 1, 10))
		var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 6); card.add_child(v)
		var top_row := HBoxContainer.new(); top_row.add_theme_constant_override("separation", 10); v.add_child(top_row)
		var ic := TextureRect.new(); ic.texture = Icon.tex("airport", 22, Color("#C9A6EA")); ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED; top_row.add_child(ic)
		var nv := VBoxContainer.new(); nv.add_theme_constant_override("separation", -2); nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nm := UI.label(T.t("fl_" + id), "Bold", 16); nm.clip_text = true; nv.add_child(nm)
		var hrs: float = (P["slow"] * 2 * c["km"] / float(P["speed"]) * 60 + P["board"]) / 60.0
		nv.add_child(UI.label(T.t("flMeta", {"km": UI.num(c["km"]), "h": "%.1f" % hrs, "f": UI.money(w._ticket(c))}), "Quiet", 12))
		top_row.add_child(nv)
		var n_lb := UI.label("", "Bold", 15); n_lb.add_theme_color_override("font_color", UI.AMBER); n_lb.custom_minimum_size.x = 76
		n_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; top_row.add_child(n_lb)
		var st := UI.label("", "Quiet", 12); st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; v.add_child(st)
		var btns := HBoxContainer.new(); btns.add_theme_constant_override("separation", 8); v.add_child(btns)
		var buy := UI.button(T.t("buyPlane", {"c": UI.money(P["price"])}), "Plain", "plus"); buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buy.pressed.connect(func():
			if w.add_plane(id): Sfx.play("build"); haptic(10); toast(T.t("tPlane", {"to": T.t("fl_" + id)}))
			else: _err({"err": "money"})
			render_sheet())
		btns.add_child(buy)
		var sell := UI.button(T.t("sellPlane"), "Plain", "minus"); sell.custom_minimum_size.x = 92
		sell.pressed.connect(func():
			if w.remove_plane(id): Sfx.play("tick"); render_sheet()
			else: toast(T.t("planeAway")))
		btns.add_child(sell)
		var upd := func():
			var mine: Array = w.planes.filter(func(p): return p["city"] == id)
			n_lb.text = T.t("planesN", {"n": mine.size()}) if mine.size() > 0 else ""
			sell.disabled = mine.is_empty()
			if mine.is_empty(): st.text = T.t("flNone"); return
			var parts: Array = []
			for p in mine:
				var left := roundi(maxf(0, p["until"] - w.t))
				match p["phase"]:
					"board": parts.append(T.t("phBoard", {"m": left}))
					"out": parts.append(T.t("phOut"))
					"away": parts.append(T.t("phAway", {"m": left}))
					_: parts.append(T.t("phIn"))
			var last: Dictionary = w.air_last.get(id, {})
			st.text = "  ·  ".join(parts) + ("\n" + T.t("flLast", {"o": roundi(last.get("out", 0)), "i": roundi(last.get("in", 0))}) if not last.is_empty() else "")
		upd.call(); _live.append(upd)
		_add(card)


# ---------------------------------------------------------------- every frame
func _process(delta: float) -> void:
	_tick_loader(delta)
	if w == null: return
	var m := Game.company.money
	_cash_shown = lerpf(_cash_shown, m, 1 - pow(0.001, delta)) if absf(m - _cash_shown) > 2000 else m
	cash.text = UI.money(_cash_shown); cash.add_theme_color_override("font_color", UI.BAD if m < 0 else UI.AMBER)
	_fit_top()
	var want_c := 1.0 if absf(map.yaw) > 0.03 else 0.0
	compass.modulate.a = move_toward(compass.modulate.a, want_c, delta * 5.0); compass.visible = compass.modulate.a > 0.01
	_needle.rotation = map.yaw
	net.people = mode == "people"
	net.opinion = mode == "people" and tool != "wants"   # coverage only in the wants view; everywhere else, what districts think
	net.density = tool == "stop" and Game.settings.get("density", true) and stop_kind != "truck"
	_slow += delta
	if _slow > 0.5:
		_slow = 0; refresh_hud(); _events()
		for f in _live: f.call()
	_fit_sheet()


func refresh_hud() -> void:
	var c := w.clock()
	when.text = T.t("when", {"d": w.day(), "h": "%02d:%02d" % [c.x, c.y]}) + ("  ·  " + T.t("rush") if w.rush() else "")
	speed_btn.text = "%d×" % Game.SPEEDS[Game.speed_idx]
	Icon.attach(pause_btn, "play" if not Game.running else "pause", 22, UI.AMBER)


func refresh_all() -> void:
	refresh_hud(); _fill_tools(); render_sheet()


func _toggle_pause() -> void:
	Game.running = not Game.running; refresh_hud(); Sfx.play("tick")


func _cycle_speed() -> void:
	Game.set_speed((Game.speed_idx + 1) % Game.SPEEDS.size()); refresh_hud(); Sfx.play("tick")


# ---------------------------------------------------------------- tools
func set_tool(k: String) -> void:
	if tool == k and k != "": k = ""
	print("[ui] tool ", k if k != "" else "none")
	if tool == "line" and k != "line": _reset_draft()
	tool = k; sel = {}; net.highlight_stop = -1; road_a = null; road_b = null
	if k != "inds": ind_focus = ""
	if main: main.overlay.hover = Vector2.INF
	if tool != "road": net.show_draft(PackedVector2Array(), "BUS")
	if k != "list": open_route = -1; net.selected_route = -1
	_mark_tools(); _fill_chips(); render_sheet(true)
	Sfx.play("tick")


func _make_chip(kind: String, k: String) -> void:
	var b := UI.button(""); b.add_theme_font_size_override("font_size", UI.fs(13)); b.custom_minimum_size = Vector2(0, UI.s(42)); b.visible = false
	b.add_theme_stylebox_override("normal", UI.box(Color(0, 0, 0, 0), 14, Color(0, 0, 0, 0), 0, 12)); b.add_theme_stylebox_override("hover", UI.box(UI.PRESS, 14, Color(0, 0, 0, 0), 0, 12))
	b.add_theme_stylebox_override("pressed", UI.box(UI.PRESS, 14, Color(0, 0, 0, 0), 0, 12))
	b.pressed.connect(_chip.bind(kind, k)); chip_row.add_child(b); _chip_btns[kind + ":" + k] = b
	b.mouse_filter = Control.MOUSE_FILTER_PASS   # a sideways drag scrolls the chips


func _chip(kind: String, k: String) -> void:
	print("[ui] chip ", kind, " ", k)
	if kind == "stop": stop_kind = k
	else:
		if line_mode != k: _reset_draft()
		line_mode = k
	_fill_chips(); render_sheet(true); Sfx.play("tick")


## Shows the chips that belong to the current tool and marks the chosen one.
func _fill_chips() -> void:
	var was := chips.visible; var set_was: String = chips.get_meta("set", "")
	chips.visible = tool in ["stop", "line"]
	if chips.visible and (not was or set_was != tool):
		chips.set_meta("set", tool); chips.modulate.a = 0.0
		chips.create_tween().set_trans(Tween.TRANS_CUBIC).tween_property(chips, "modulate:a", 1.0, 0.2)
	for key: String in _chip_btns:
		var b: Button = _chip_btns[key]
		var kind := key.get_slice(":", 0); var k := key.get_slice(":", 1)
		b.visible = chips.visible and kind == tool
		if not b.visible: continue
		var on: bool = (k == stop_kind) if kind == "stop" else (k == line_mode)
		var col: Color = NetLayer.STOP_COL.get(k, UI.INK) if kind == "stop" else Defs.color(k).lightened(0.25)
		b.text = T.t(("kind_" if kind == "stop" else "mode_") + k)
		b.icon = Icon.tex(k, 20, UI.AMBER_INK if on else col)
		var bg := UI.AMBER if on else Color(0, 0, 0, 0)
		b.add_theme_stylebox_override("normal", UI.box(bg, 14, bg, 0, 12)); b.add_theme_stylebox_override("hover", UI.hover_or(UI.box(bg, 14, bg, 0, 12), UI.box(UI.AMBER if on else UI.PRESS, 14, bg, 0, 12)))
		b.add_theme_color_override("font_color", UI.AMBER_INK if on else UI.INK); b.add_theme_color_override("font_hover_color", UI.AMBER_INK if on else UI.INK)


# ---------------------------------------------------------------- taps on the map
func on_tap(p: Vector2, _sp: Vector2) -> void:
	if w == null: return
	print("[tap] tool=%s kind=%s mode=%s at %d,%d zoom %d" % [tool, stop_kind, line_mode, roundi(p.x), roundi(p.y), roundi(map.size)])   # for the crash log
	match tool:
		"stop":
			var r := w.place_stop(stop_kind, p)
			if r.has("err"): _err(r)
			else:
				Sfx.play("build"); haptic(12); main.ring(r["stop"].pos, NetLayer.STOP_COL.get(stop_kind, Color.WHITE))
				var ns: World.Stop = r["stop"]; var other: World.Stop = null
				for wk in ns.walk:
					if w.stops[wk[0]].kind != ns.kind: other = w.stops[wk[0]]; break
				if other: toast(T.t("tXfer", {"name": ns.name, "other": other.name, "kind": T.t("kind_" + other.kind)})); main.ring(other.pos, Color.WHITE)
				else: toast(T.t("tBuilt", {"what": T.t("kind_" + stop_kind), "name": ns.name, "c": UI.money(Defs.STOPS[stop_kind]["cost"])}))
				if ns.kind == "airport": set_tool(""); select_stop(ns.id); return
			render_sheet(true)
		"line": _line_tap(p)
		"districts":
			var d := w.district_at(p); sel = {"t": "district", "id": d.id}; render_sheet(true); Sfx.play("tick")
		_:
			var ev: Dictionary = main.overlay.ev_at(_sp)
			if not ev.is_empty(): open_event(ev); return
			var s := net.stop_at(p)
			if s >= 0: select_stop(s); return
			var r := net.route_at(p)
			if r >= 0: show_route(r); return
			var ind: World.Industry = main.overlay.ind_at(_sp)
			if ind: sel = {"t": "ind", "id": ind.id}; main.ring(ind.pos, UI.AMBER); render_sheet(true); Sfx.play("tick"); return
			if not sel.is_empty() or tool == "": sel = {}; net.highlight_stop = -1; render_sheet(true)


func on_long_press(p: Vector2, _sp: Vector2) -> void:
	var s := net.stop_at(p, 30)
	if s >= 0: select_stop(s)


func select_stop(id: int) -> void:
	sel = {"t": "stop", "id": id}; net.highlight_stop = id
	if main: main.ring(w.stops[id].pos, UI.AMBER)
	if tool in ["stop", "line"]: pass
	else: tool = ""; _mark_tools(); chips.visible = false
	render_sheet(true); Sfx.play("tick")


func show_route(id: int) -> void:
	tool = "list"; open_route = id; net.selected_route = id; sel = {}; _mark_tools(); chips.visible = false
	render_sheet(true); main.fit(w.routes[id].coords)


# ---------------------------------------------------------------- drawing a line
func _bends_ok(mode_: String) -> bool:
	return not Defs.on_road(Defs.MODES[mode_]["stop"])


func _line_tap(p: Vector2) -> void:
	var kind: String = Defs.MODES[line_mode]["stop"]
	var sid := -1
	var best := 26.0 * map.mpp()
	for s: World.Stop in w.stops:
		if s.dead or s.kind != kind: continue
		var d := s.pos.distance_to(p)
		if d < best: best = d; sid = s.id
	if sid < 0:   # the line tool never builds stops: an empty spot is a bend on rail and ferry lines, else nothing
		if _bends_ok(line_mode) and draft.size() > 0: _draft_add(p)
		else: toast(T.t("needStop", {"what": T.t("kind_" + kind)}))
		return
	if editing >= 0 and not draft.has(sid): _draft_insert(sid); return
	_draft_add(sid)


func _draft_add(it) -> void:
	var before := draft.duplicate(); draft.append(it)
	if not _plan_ok(): draft = before; return
	draft_undo.append(before); Sfx.play("draft"); haptic(6); _show_plan(); render_sheet(true)


func _draft_insert(id: int) -> void:
	var before := draft.duplicate(); draft.insert(_insert_at(draft, id), id)
	if not _plan_ok(): draft = before; return
	draft_undo.append(before); Sfx.play("draft"); haptic(8); toast(T.t("tInserted", {"name": w.stops[id].name})); _show_plan(); render_sheet(true)


## Where a stop adds the least detour: between two neighbours, or at either end of a line that isn't a loop.
func _insert_at(items: Array, id: int) -> int:
	var P := func(it): return w.stops[int(it)].pos if World.is_stop_item(it) else it
	var x: Vector2 = w.stops[id].pos
	var nums := items.filter(World.is_stop_item)
	var ring: bool = nums.size() >= 4 and nums[0] == nums[nums.size() - 1]
	var best := INF; var at := items.size()
	for i in range(0, items.size() - 1):
		var a: Vector2 = P.call(items[i]); var b: Vector2 = P.call(items[i + 1])
		var c := a.distance_to(x) + x.distance_to(b) - a.distance_to(b)
		if c < best: best = c; at = i + 1
	if not ring and items.size():
		var c0: float = x.distance_to(P.call(items[0])); var c1: float = (P.call(items[items.size() - 1]) as Vector2).distance_to(x)
		if c0 < best: best = c0; at = 0
		if c1 < best: at = items.size()
	return at


func _plan_ok() -> bool:
	if draft.filter(World.is_stop_item).size() < 2: draft_plan = {}; return true
	var p := w.reshape_plan(editing, draft, true) if editing >= 0 else w.route_plan(line_mode, draft, true)
	if p.has("err"): _err(p); return false
	draft_plan = p; return true


func _show_plan() -> void:
	if draft_plan.has("coords"): net.show_draft(draft_plan["coords"], line_mode)
	else:
		var pts := PackedVector2Array()
		for it in draft: pts.append(w.stops[int(it)].pos if World.is_stop_item(it) else it)
		net.show_draft(pts, line_mode)


func _reset_draft() -> void:
	draft = []; draft_undo = []; draft_plan = {}; editing = -1; net.show_draft(PackedVector2Array(), line_mode)


func _confirm_line() -> void:
	print("[line] %s %s" % [line_mode, str(draft)])
	var r := w.reshape_route(editing, draft) if editing >= 0 else w.create_route(line_mode, draft)
	if r.has("err"): _err(r); return
	var route: World.Route = r["route"]
	Sfx.play("line"); haptic(20)
	toast(T.t("tReshaped" if editing >= 0 else "tLine", {"name": route.name}))
	_reset_draft(); tool = "list"; open_route = route.id; net.selected_route = route.id; _mark_tools(); chips.visible = false
	main.grow_line(route); render_sheet(true)


func start_edit(r: World.Route) -> void:
	_reset_draft(); tool = "line"; line_mode = r.mode; editing = r.id; open_route = -1; net.selected_route = -1
	for it in r.shape: draft.append(it)
	_plan_ok(); _show_plan(); _mark_tools(); _fill_chips(); render_sheet(true)


# ---------------------------------------------------------------- the panel
var _render_queued := false
var _render_fresh := false
var _new_panel := false


## The panel is rebuilt after the current input event has been handled, never during it: rebuilding removes the
## button that was just pressed, and on a phone the same touch is still being delivered to it as a mouse click,
## which crashed the game.
func render_sheet(fresh := false) -> void:
	_render_fresh = _render_fresh or fresh
	if _render_queued: return
	_render_queued = true
	_render_now.call_deferred()


func _render_now() -> void:
	_render_queued = false; var fresh := _render_fresh; _render_fresh = false
	if w == null: return
	var key := "%s|%s|%s|%d|%d|%d" % [tool, mode, str(sel), open_route, draft.size(), editing]
	_new_panel = key != _sheet_key
	if _new_panel: print("[ui] panel ", key); _collapsed = false   # a different panel opens unfolded
	if fresh or key != _sheet_key: _sheet_key = key
	var keep := sheet_scroll.scroll_vertical
	_live = []
	for c in sheet_box.get_children(): sheet_box.remove_child(c); c.queue_free()
	var has := true
	if sel.get("t") == "stop": _sheet_stop(w.stops[sel["id"]])
	elif sel.get("t") == "ind": _sheet_ind(w.industries[sel["id"]])
	elif sel.get("t") == "ev": _sheet_event()
	elif tool == "stop": _sheet_build_stop()
	elif tool == "line": _sheet_line()
	elif tool == "list": _sheet_list()
	elif tool == "money": _sheet_money()
	elif tool == "wants": _sheet_wants()
	elif sel.get("t") == "district": _sheet_district(w.districts[sel["id"]])
	elif tool == "districts": _sheet_districts()
	elif tool == "road": _sheet_road()
	elif tool == "find": _sheet_find()
	elif tool == "inds": _sheet_inds()
	elif tool == "events": _sheet_events()
	elif tool == "subs": _sheet_subs()
	elif tool == "cities": _sheet_cities()
	else: has = false
	UI.let_scroll(sheet_box); UI.fit_width(sheet_box)
	if _new_panel:   # a different panel: its rows come in one after another
		var n := 0
		for c in sheet_box.get_children():
			if n > 10: break
			c.modulate.a = 0.0
			var tw := c.create_tween(); tw.tween_interval(0.03 * n); tw.tween_property(c, "modulate:a", 1.0, 0.18)
			n += 1
	_show_sheet(has, fresh)
	_restore_scroll.call_deferred(keep)


func _restore_scroll(v: int) -> void:
	await get_tree().process_frame
	sheet_scroll.scroll_vertical = v


func _show_sheet(on: bool, fresh: bool) -> void:
	if on == _sheet_open and not fresh: return
	if on and not sheet.visible:
		sheet.visible = true; sheet.modulate.a = 0.0; _sheet_open = true; _sheet_h = UI.s(56); _fit_sheet()
		if _sheet_tw: _sheet_tw.kill()
		_sheet_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_sheet_tw.tween_property(sheet, "modulate:a", 1.0, 0.2)
	elif not on and sheet.visible:
		_sheet_open = false
		if _sheet_tw: _sheet_tw.kill()
		_sheet_tw = create_tween(); _sheet_tw.tween_property(sheet, "modulate:a", 0.0, 0.14); _sheet_tw.tween_callback(func(): sheet.visible = false)
	_sheet_open = on


func _add(c: Control) -> Control:
	sheet_box.add_child(c); return c


func _title(text: String, sub := "") -> void:
	var h := HBoxContainer.new(); var v := VBoxContainer.new(); v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; v.add_theme_constant_override("separation", 0)
	v.add_child(UI.label(text, "Title"))
	if sub != "":
		var q := UI.label(sub, "Quiet"); q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; v.add_child(q)
	h.add_child(v)
	var fold := UI.button(""); Icon.attach(fold, "chev_down" if not _collapsed else "chev_up", 20, UI.INK2); fold.custom_minimum_size = Vector2(44, 44)
	fold.pressed.connect(func():
		_collapsed = not _collapsed; sheet_scroll.scroll_vertical = 0
		Icon.attach(fold, "chev_down" if not _collapsed else "chev_up", 20, UI.INK2); _fit_sheet(); Sfx.play("tick"))
	h.add_child(fold)
	var x := UI.button(""); Icon.attach(x, "close", 20, UI.INK2); x.custom_minimum_size = Vector2(44, 44)
	x.pressed.connect(func(): sel = {}; net.highlight_stop = -1; set_tool("") if tool != "" else render_sheet(true))
	h.add_child(x); _add(h)


func _text(t: String, variation := "Quiet") -> Label:
	var l := UI.label(t, variation); l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.custom_minimum_size.x = 120
	return _add(l)


func _acts(buttons: Array) -> void:
	var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8)
	for b in buttons: f.add_child(b)
	_add(f)


func _sheet_build_stop() -> void:
	_title(T.t("kind_" + stop_kind), T.t("hint_stop_" + stop_kind, {"c": UI.money(Defs.STOPS[stop_kind]["cost"])}))
	if stop_kind == "truck": return
	var on: bool = Game.settings.get("density", true)
	if on: _text(T.t("densHelp"))
	var b := UI.button(T.t("densOn") if on else T.t("densOff"), "Plain", "people")
	b.pressed.connect(func(): Game.set_setting("density", not on); render_sheet(true); Sfx.play("tick")); _acts([b])


func _sheet_line() -> void:
	_title(T.t("editing", {"name": w.routes[editing].name}) if editing >= 0 else T.t("newLine", {"mode": T.t("mode_" + line_mode)}))
	if draft.is_empty():
		_text(T.t("hint_line_" + ("bends" if _bends_ok(line_mode) else "road"))); return
	var names: Array = []
	for it in draft:
		if World.is_stop_item(it): names.append(w.stops[int(it)].name)
	var path := UI.label(" → ".join(names), "Dots", 16); path.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; path.custom_minimum_size.x = 120; _add(path)
	if draft_plan.has("len"):
		var n: int = draft_plan["ids"].size() - (1 if draft_plan["ring"] else 0)
		_text(T.t("planInfo", {"n": n, "km": "%.1f" % (draft_plan["len"] / 1000.0), "c": UI.money(draft_plan["cost"]), "min": roundi(2 * draft_plan["len"] / Defs.MODES[line_mode]["speed"])}))
	if editing >= 0: _text(T.t("hint_insert"))
	elif names.size() >= 3 and not draft_plan.get("ring", false): _text(T.t("hint_ring"))
	var ok := UI.button(T.t("saveShape") if editing >= 0 else T.t("build_line", {"c": UI.money(draft_plan.get("cost", 0))}), "Primary")
	ok.disabled = draft.filter(World.is_stop_item).size() < 2
	ok.pressed.connect(_confirm_line)
	var undo := UI.button(T.t("undo"), "Plain", "undo"); undo.disabled = draft.is_empty()
	undo.pressed.connect(func():
		if draft_undo.size(): draft = draft_undo.pop_back()
		else: draft.pop_back()
		_plan_ok(); _show_plan(); render_sheet(true))
	var cancel := UI.button(T.t("cancel"), "Plain"); cancel.pressed.connect(func(): _reset_draft(); render_sheet(true))
	_acts([ok, undo, cancel])


func plate(r: World.Route) -> Control:
	var p := PanelContainer.new(); p.add_theme_stylebox_override("panel", UI.box(Defs.color(r.mode), 5, Defs.color(r.mode), 0, 6))
	p.custom_minimum_size = Vector2(44, 26)
	var l := UI.label(r.name, "Bold", 13); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l.add_theme_color_override("font_color", Color.WHITE)
	p.add_child(l); p.mouse_filter = Control.MOUSE_FILTER_IGNORE; l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func ends(r: World.Route) -> String:
	var a: String = w.stops[r.sid[0]].name; var b: String = w.stops[r.sid[r.sid.size() - 1]].name
	return "%s ↻ %s" % [a, T.t("loop")] if r.ring else "%s – %s" % [a, b]


func _sheet_list() -> void:
	_title(T.t("tool_list"), T.t("listSub", {"n": w.routes.size()}))
	if w.routes.is_empty(): _text(T.t("noLines")); return
	for r: World.Route in w.routes.values():
		var row := Button.new(); row.custom_minimum_size.y = 54; row.focus_mode = Control.FOCUS_NONE
		row.add_theme_stylebox_override("normal", UI.box(UI.PRESS if open_route == r.id else Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0))
		row.add_theme_stylebox_override("hover", UI.hover_or(UI.box(UI.PRESS if open_route == r.id else Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0), UI.box(UI.PRESS, 8, Color(0, 0, 0, 0), 0)))
		var h := HBoxContainer.new(); h.set_anchors_preset(Control.PRESET_FULL_RECT); h.offset_left = 6; h.offset_right = -6
		h.add_theme_constant_override("separation", 10); h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pl := plate(r); pl.size_flags_vertical = Control.SIZE_SHRINK_CENTER; h.add_child(pl)
		var v := VBoxContainer.new(); v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; v.alignment = BoxContainer.ALIGNMENT_CENTER; v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", -2)
		var nm := UI.label(ends(r), "Bold", 14); nm.clip_text = true; nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; v.add_child(nm)
		var loop: float = (r.len if r.ring else 2 * r.len) / r.m["speed"]
		v.add_child(UI.label(T.t("rowSub", {"n": r.vehicles.size(), "h": roundi(loop / maxf(1, r.vehicles.size()))}) + _starved_note(r), "Quiet", 12))
		h.add_child(v)
		var fill := UI.label("", "Dots", 17); fill.custom_minimum_size.x = 40; fill.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; h.add_child(fill)
		var prof := UI.label("", "Dots", 15); prof.custom_minimum_size.x = 104; prof.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; h.add_child(prof)
		var upd := func():
			fill.text = "%d" % roundi(r.load_ema * 100); fill.add_theme_color_override("font_color", UI.BAD if r.load_ema > 0.95 else UI.AMBER)
			var pr := w.line_profit(r)
			prof.text = ("+" if pr["net"] >= 0 else "") + UI.money(pr["net"]); prof.add_theme_color_override("font_color", UI.GOOD if pr["net"] >= 0 else UI.BAD)
		upd.call(); _live.append(upd)
		row.add_child(h)
		row.pressed.connect(func():
			open_route = -1 if open_route == r.id else r.id; net.selected_route = open_route
			if open_route >= 0: main.fit(r.coords)
			render_sheet(true); Sfx.play("tick"))
		_add(row)
		if open_route == r.id: _route_detail(r)


func _starved_note(r: World.Route) -> String:
	var i = w.idle_freight(r)
	return "  ·  " + T.t("starved", {"x": i.town}) if i else ""


func _route_detail(r: World.Route) -> void:
	var box := VBoxContainer.new(); box.add_theme_constant_override("separation", 6)
	var info := UI.label(T.t("lineInfo", {"mode": T.t("mode_" + r.mode), "n": r.sid.size() - (1 if r.ring else 0), "km": "%.1f" % (r.len / 1000.0), "c": UI.money(r.m["veh"])}), "Quiet")
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; info.custom_minimum_size.x = 120; box.add_child(info)
	var nveh := r.vehicles.size()
	var loop := roundi((r.len if r.ring else 2 * r.len) / float(r.m["speed"]) + Defs.CFG["dwell"] * r.sid.size() * (1 if r.ring else 2))
	var tt := T.t("headway1", {"loop": loop}) if nveh <= 1 else T.t("headway", {"m": roundi(float(loop) / nveh), "loop": loop})
	if w.opt.get("timetable", true) and nveh > 1: tt += " " + T.t("holding")
	var ttl := UI.label(tt, "Quiet"); ttl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; ttl.custom_minimum_size.x = 120; box.add_child(ttl)
	var p := w.line_profit(r); var d := w.line_days(r)
	var g := GridContainer.new(); g.columns = 3; g.add_theme_constant_override("h_separation", 18)
	for cell in [[T.t("last24"), p["net"]], [T.t("perVeh"), p["net"] / maxf(1, r.vehicles.size())], [T.t("week"), d["week"]]]:
		var v := VBoxContainer.new(); v.add_theme_constant_override("separation", -2)
		v.add_child(UI.label(cell[0], "Quiet", 11))
		var val = cell[1]
		var l := UI.label("–" if val == null else (("+" if val >= 0 else "") + UI.money(val)), "Dots", 15)
		if val != null: l.add_theme_color_override("font_color", UI.GOOD if val >= 0 else UI.BAD)
		v.add_child(l); g.add_child(v)
	box.add_child(g)
	if d["days"].size(): box.add_child(_bars(d["days"]))
	var cnt := HBoxContainer.new(); cnt.add_theme_constant_override("separation", 0)
	var minus := UI.button("", "Plain", "minus"); minus.custom_minimum_size = Vector2(46, 44)
	var n := UI.label(str(r.vehicles.size()), "Dots", 20); n.custom_minimum_size.x = 40; n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plus := UI.button("", "Plain", "plus"); plus.custom_minimum_size = Vector2(46, 44)
	minus.pressed.connect(func():
		if w.remove_vehicle(r.id): Sfx.play("removed"); haptic(8); _bump(n, -1)
		render_sheet(true))
	plus.pressed.connect(func():
		if not w.add_vehicle(r.id): _err({"err": "money"})
		else: Sfx.play("vehicle"); haptic(8); _bump(n, 1)
		render_sheet(true))
	cnt.add_child(minus); cnt.add_child(n); cnt.add_child(plus)
	var svc := UI.button(T.t("svc_" + r.svc), "Plain"); svc.pressed.connect(func():
		var nx: String = {"day": "night", "night": "all", "all": "day"}[r.svc]; w.set_service(r.id, nx); toast(T.t("tSvc_" + nx, {"name": r.name})); render_sheet(true))
	var reshape := UI.button(T.t("reshape"), "Plain"); reshape.pressed.connect(start_edit.bind(r))
	var del := UI.button(T.t("delLine"), "Danger"); del.pressed.connect(func():
		w.delete_route(r.id); open_route = -1; net.selected_route = -1; Sfx.play("removed"); render_sheet(true))
	var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8)
	for b in [cnt, svc, reshape, del]: f.add_child(b)
	box.add_child(f)
	var m := MarginContainer.new(); m.add_theme_constant_override("margin_left", 8); m.add_theme_constant_override("margin_bottom", 6); m.add_child(box)
	_add(m)
	box.modulate.a = 0; create_tween().tween_property(box, "modulate:a", 1.0, 0.22)


func _bump(l: Label, dir: int) -> void:
	l.pivot_offset = l.size / 2
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	l.scale = Vector2(1.3, 1.3); l.position.y += 6 * dir
	tw.tween_property(l, "scale", Vector2.ONE, 0.25)


func _bars(days: Array) -> Control:
	var c := Control.new(); c.custom_minimum_size = Vector2(200, 42)
	c.draw.connect(func():
		var mx := 1.0
		for x in days: mx = maxf(mx, absf(x))
		var n := days.size(); var bw := minf(14.0, c.size.x / maxf(1, n)); var mid := c.size.y / 2
		for i in n:
			var h: float = days[i] / mx * (mid - 2)
			c.draw_rect(Rect2(i * bw + 1, mid - maxf(h, 0), bw - 2, absf(h)), UI.GOOD if days[i] >= 0 else UI.BAD)
		c.draw_line(Vector2(0, mid), Vector2(c.size.x, mid), UI.RULE, 1))
	return c


func _sheet_stop(s: World.Stop) -> void:
	if s.dead: sel = {}; return
	_title(s.name, T.t("kind_" + s.kind) + "  ·  " + w.districts[s.d].name)
	var g := GridContainer.new(); g.columns = 3; g.add_theme_constant_override("h_separation", 18)
	var vals: Array = []
	for cap in [T.t("waiting"), T.t("rating"), T.t("catch")]:
		var v := VBoxContainer.new(); v.add_theme_constant_override("separation", -2)
		var l := UI.label("", "Dots", 17); vals.append(l)
		v.add_child(UI.label(cap, "Quiet", 11)); v.add_child(l); g.add_child(v)
	var upd := func():
		vals[0].text = str(s.wait_n); vals[1].text = "%d%%" % roundi(s.rating * 100); vals[2].text = UI.num(s.pop)
	upd.call(); _live.append(upd)
	_add(g)
	if s.kind == "airport": _flights(s)
	if Defs.freight_stop(s.kind):
		var acc: Array = s.accepts.keys().map(func(c): return T.t("cargo_" + c))
		var have: Array = []
		for c in s.cargo:
			if s.cargo[c] >= 1: have.append("%s %d" % [T.t("cargo_" + c), roundi(s.cargo[c])])
		_text(T.t("accepts", {"x": ", ".join(acc) if acc.size() else "–"}) + "\n" + T.t("stock", {"x": ", ".join(have) if have.size() else "–"}))
	# why the rating is what it is
	if s.kind != "airport":
		var why := T.t("ratingNever") if s.last_visit < -1e8 else T.t("ratingWhy", {"m": roundi(maxf(0, w.t - s.last_visit))})
		if s.rating < 0.45 and not s.routes.is_empty(): why += " " + T.t("ratingLow")
		_text(why)
	# the lines here, each with when its next vehicle comes
	if not s.routes.is_empty():
		_head(T.t("nextDep"))
		for id in s.routes:
			var r: World.Route = w.routes[id]
			var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 10)
			var b := Button.new(); b.flat = true; b.focus_mode = Control.FOCUS_NONE; b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b.custom_minimum_size.y = 40
			var h := HBoxContainer.new(); h.set_anchors_preset(Control.PRESET_FULL_RECT); h.add_theme_constant_override("separation", 10); h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var pl := plate(r); pl.size_flags_vertical = Control.SIZE_SHRINK_CENTER; h.add_child(pl)
			var nm := UI.label(ends(r), "", 14); nm.clip_text = true; nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL; nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
			nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; h.add_child(nm)
			var dep := UI.label("", "Dots", 16); dep.custom_minimum_size.x = 64; dep.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; dep.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(dep); b.add_child(h); b.pressed.connect(show_route.bind(r.id)); row.add_child(b); _add(row)
			var upd_dep := func():
				var m := _next_at(r, s)
				dep.text = T.t("depNone") if m < 0 else (T.t("depNow") if m < 0.5 else T.t("depMin", {"n": roundi(m)}))
			upd_dep.call(); _live.append(upd_dep)
	# where the people waiting here want to go
	if s.kind != "truck":
		var dest_l := _text("")
		var upd_go := func():
			var n := {}
			for pg in s.wait: n[pg[0]] = n.get(pg[0], 0) + 1
			var top: Array = n.keys(); top.sort_custom(func(a, b): return n[a] > n[b])
			var parts: Array = []
			for d in top.slice(0, 4): parts.append("%s %d" % [w.stops[d].name, n[d]])
			dest_l.text = (T.t("goingTo") + ": " + ", ".join(parts)) if parts.size() else T.t("nobody")
		upd_go.call(); _live.append(upd_go)
	# stops within walking distance: people change here
	if s.kind != "truck":
		_head(T.t("xfer"))
		if s.walk.is_empty(): _text(T.t("noXfer"))
		for wk in s.walk:
			var o: World.Stop = w.stops[wk[0]]
			var b := UI.button("%s  ·  %s  ·  %s" % [o.name, T.t("kind_" + o.kind), T.t("walkMin", {"n": roundi(wk[1])})], "Plain")
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT; b.clip_text = true; b.icon = Icon.tex(o.kind, 18, NetLayer.STOP_COL.get(o.kind, UI.INK))
			b.pressed.connect(func(): select_stop(o.id); main.fly(o.pos, map.size)); _add(b)
	# lines of the right kind nearby that don't call here yet
	var join: Array = []
	for r: World.Route in w.routes.values():
		if Defs.MODES[r.mode]["stop"] != s.kind or s.routes.has(r.id): continue
		var d := INF
		for p in r.coords: d = minf(d, p.distance_to(s.pos))
		if d < 6000: join.append([d, r])
	join.sort_custom(func(a, b): return a[0] < b[0])
	if join.size():
		_head(T.t("joinLine"))
		for j in join.slice(0, 3):
			var r: World.Route = j[1]
			var b := UI.button(T.t("joinRow", {"name": r.name, "km": "%.1f" % (j[0] / 1000.0)}), "Plain", "plus"); b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(_join_line.bind(r, s)); _add(b)
	var acts: Array = []
	var mode_for := ""
	for m in Defs.MODE_ORDER:
		if Defs.MODES[m]["stop"] == s.kind: mode_for = m; break
	if mode_for != "":
		var go := UI.button(T.t("lineHere"), "Primary"); go.pressed.connect(func():
			sel = {}; tool = "line"; line_mode = mode_for; _reset_draft(); draft = [s.id]; _mark_tools(); _fill_chips(); render_sheet(true))
		acts.append(go)
	var rm := UI.button(T.t("rmStop"), "Danger"); rm.disabled = not s.routes.is_empty()
	rm.pressed.connect(func():
		if w.remove_stop(s.id): sel = {}; net.highlight_stop = -1; Sfx.play("removed"); render_sheet(true))
	acts.append(rm); _acts(acts)


func _head(t: String) -> void:
	var l := UI.label(t, "Head"); l.add_theme_constant_override("line_spacing", 0); _add(l)


## Minutes until the next vehicle of a line reaches a stop (-1: none running), going the way each one is going and
## counting a short stop at each station on the way.
func _next_at(r: World.Route, s: World.Stop) -> float:
	var at := -1.0
	for i in r.sid.size():
		if r.sid[i] == s.id: at = r.ss[i]; break
	if at < 0 or not w.in_service(r): return -1.0
	var best := INF; var spd: float = r.m["speed"]
	var per := r.len / maxf(1, r.sid.size())
	for v: World.Vehicle in r.vehicles:
		if v.parked: continue
		var d: float
		if r.ring: d = fposmod((at - v.pos) * v.dir, r.len)
		elif v.dir > 0: d = at - v.pos if at >= v.pos - 1 else (r.len - v.pos) + (r.len - at)
		else: d = v.pos - at if at <= v.pos + 1 else v.pos + at
		best = minf(best, maxf(0, d) / spd + Defs.CFG["dwell"] * d / maxf(1, per))
	return best if best < INF else -1.0


## Puts a stop into an existing line where it adds the least detour.
func _join_line(r: World.Route, s: World.Stop) -> void:
	var items := r.shape.duplicate(); items.insert(_insert_at(items, s.id), s.id)
	var res := w.reshape_route(r.id, items)
	if res.has("err"): _err(res); return
	Sfx.play("line"); haptic(15); toast(T.t("tJoined", {"stop": s.name, "name": r.name}))
	main.grow_line(r); render_sheet(true)


func _sheet_ind(i: World.Industry) -> void:
	var sp: Dictionary = Defs.INDUSTRY[i.type]
	_title(ind_name(i), T.t("ind_" + i.type) + "  ·  " + T.t("cat_" + sp["cat"]))
	var ins: Array = sp.get("in", []).map(func(c): return T.t("cargo_" + c))
	var outs: Array = sp.get("out", []).map(func(c): return T.t("cargo_" + c))
	if ins.size(): _text(T.t("indNeeds", {"x": ", ".join(ins)}))
	if outs.size(): _text(T.t("indMakes", {"x": ", ".join(outs), "n": roundi(i.last_made)}))
	_text(T.t("indStaff", {"p": roundi(minf(1.2, i.staff) * 100), "j": roundi(i.jobs)}))
	if w.starved(i): _text(T.t("indStarved"), "Bold")
	_text(T.t("indServed") if i.stop >= 0 else T.t("indUnserved"))
	_partner_rows(i)
	var b := UI.button(T.t("kind_truck"), "Plain", "truck"); b.pressed.connect(func(): sel = {}; stop_kind = "truck"; set_tool("stop"))
	var c := UI.button(T.t("kind_rail"), "Plain", "rail"); c.pressed.connect(func(): sel = {}; stop_kind = "rail"; set_tool("stop"))
	if i.stop < 0: _acts([b, c])


func _sheet_money() -> void:
	var co := Game.company
	_title(T.t("money"), T.t("moneySub", {"loan": UI.money(co.loan)}))
	var g := GridContainer.new(); g.columns = 2; g.add_theme_constant_override("h_separation", 20)
	var total := 0.0
	for k in Defs.BOOK:
		var v: float = w.today.get(k, 0.0)
		if absf(v) < 1: continue
		total += v
		g.add_child(UI.label(T.t("book_" + k), "Quiet", 13))
		var l := UI.label(("+" if v >= 0 else "") + UI.money(v), "Dots", 15); l.add_theme_color_override("font_color", UI.GOOD if v >= 0 else UI.BAD); g.add_child(l)
	_add(UI.label(T.t("today", {"city": Defs.CITIES[w.city]["name"]}), "Head")); _add(g)
	var y = w.hist.back() if w.hist.size() else null
	if y:
		var sum := 0.0
		for k in Defs.BOOK: sum += y.get(k, 0.0)
		_text(T.t("yesterday", {"x": ("+" if sum >= 0 else "") + UI.money(sum)}))
	var bor := UI.button(T.t("borrow", {"c": UI.money(Defs.CFG["loanStep"])}), "Plain", "loan")
	bor.disabled = co.loan >= Defs.CFG["maxLoan"]; bor.pressed.connect(func(): co.borrow(); Sfx.play("money"); render_sheet(true))
	var rep := UI.button(T.t("repay", {"c": UI.money(Defs.CFG["loanStep"])}), "Plain"); rep.disabled = co.loan <= 0 or co.money < Defs.CFG["loanStep"]
	rep.pressed.connect(func(): co.repay(); Sfx.play("money"); render_sheet(true))
	_acts([bor, rep])


func _sheet_wants() -> void:
	_title(T.t("tool_wants"), T.t("wantsSub"))
	_text(T.t("people_heat"))
	var n := w.needs(10)
	if n.is_empty(): _text(T.t("noWants")); return
	for x in n:
		var b := UI.button("%s ⇄ %s   %d/sa" % [x["a"].name, x["b"].name, roundi(x["perHour"])], "Plain"); b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func(): main.fit(PackedVector2Array([x["a"].pos, x["b"].pos])); main.show_wish(x["a"].pos, x["b"].pos))
		_add(b)


func _sheet_districts() -> void:
	_title(T.t("tool_districts"), T.t("districtsSub"))
	var key := HFlowContainer.new(); key.add_theme_constant_override("h_separation", 6)
	for k in [["opHate", -500.0], ["opNeutral", 200.0], ["opLike", 700.0]]: key.add_child(_tag_chip(T.t(k[0]), NetLayer.opinion_col(k[1])))
	_add(key)
	var ds := w.districts.duplicate(); ds.sort_custom(func(a, b): return a.pop > b.pop)
	for d in ds.slice(0, 40):
		var row := Button.new(); row.custom_minimum_size.y = 40; row.flat = true
		row.pressed.connect(func(): sel = {"t": "district", "id": d.id}; main.fly(d.pos, 6000); render_sheet(true))
		var h := HBoxContainer.new(); h.set_anchors_preset(Control.PRESET_FULL_RECT); h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(h)
		var nm := UI.label(d.name, "Bold", 14); nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL; nm.clip_text = true; h.add_child(nm)
		h.add_child(UI.label(UI.num(d.pop), "Quiet", 12))
		var rp := UI.label(T.t("rep_" + Defs.rep_band(d.rep)), "Quiet", 12); rp.custom_minimum_size.x = 110; rp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rp.add_theme_color_override("font_color", NetLayer.opinion_col(d.rep).lightened(0.15)); h.add_child(rp)
		for c in h.get_children(): c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_add(row)


## The cities: the one you're in, the others the company already runs, and the ones it could start in. One bank
## account and one clock across all of them. Built from Defs.CITY_ORDER, so a new city shows up here by itself.
func _sheet_cities() -> void:
	_title(T.t("cities"), T.t("citiesSub"))
	for id in Defs.CITY_ORDER:
		var c: Dictionary = Defs.CITIES[id]
		var here: bool = id == Game.current; var ok := Game.city_available(id)
		var sub := ""
		if here: sub = T.t("here") + "  ·  " + T.t("running", {"n": w.routes.size()})
		elif Game.cities.has(id): sub = T.t("running", {"n": Game.cities[id].routes.size()})
		elif ok: sub = T.t("cityPeople", {"n": c["people"]})
		else: sub = T.t("notReady")
		var row := Button.new(); row.custom_minimum_size.y = 64; row.focus_mode = Control.FOCUS_NONE; row.disabled = not ok or here
		var st := UI.box(Color(UI.AMBER, 0.08) if here else UI.PRESS, 12, Color(UI.AMBER, 0.6) if here else UI.RULE, 1)
		for k in ["normal", "hover", "pressed", "disabled"]: row.add_theme_stylebox_override(k, st if k != "pressed" else UI.box(Color(UI.AMBER, 0.18), 12, UI.AMBER, 1))
		var h := HBoxContainer.new(); h.set_anchors_preset(Control.PRESET_FULL_RECT); h.offset_left = 14; h.offset_right = -14
		h.add_theme_constant_override("separation", 12); row.add_child(h)
		var ic := TextureRect.new(); ic.texture = Icon.tex("city", 26, UI.AMBER if here or ok else UI.INK2); ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED; h.add_child(ic)
		var v := VBoxContainer.new(); v.alignment = BoxContainer.ALIGNMENT_CENTER; v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; v.add_theme_constant_override("separation", 0)
		var nm := UI.label(c["name"], "Bold", 17); nm.clip_text = true; v.add_child(nm)
		var sb := UI.label(sub, "Quiet", 12); sb.clip_text = true; v.add_child(sb); h.add_child(v)
		if ok and not here:
			var go := UI.label(T.t("cityGo") if Game.cities.has(id) else T.t("cityStart"), "Bold", 13); go.add_theme_color_override("font_color", UI.AMBER)
			go.custom_minimum_size.x = 84; go.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; h.add_child(go)
		for cc in h.find_children("*", "Control", true, false): (cc as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cid: String = id
		row.pressed.connect(func(): set_tool(""); Game.open_city(cid))
		_add(row)


## A district: who lives there, what it thinks of you and why, and adverts to win it over.
func _sheet_district(d: World.District) -> void:
	_title(d.name, T.t("distSub", {"p": UI.num(d.pop), "j": UI.num(d.jobs)}))
	var bar := Control.new(); bar.custom_minimum_size = Vector2(200, 22)
	bar.draw.connect(func():
		var f: float = (d.rep + 1000) / 2000.0; var wv := bar.size.x
		bar.draw_rect(Rect2(0, 6, wv, 10), UI.PRESS); bar.draw_rect(Rect2(0, 6, wv * f, 10), NetLayer.opinion_col(d.rep))
		bar.draw_line(Vector2(wv / 2, 2), Vector2(wv / 2, 20), UI.RULE, 1))
	_add(UI.label(T.t("repIs", {"x": T.t("rep_" + Defs.rep_band(d.rep)), "n": roundi(d.rep)}), "Bold", 14)); _add(bar)
	var why: Array = d.why.keys(); why.sort_custom(func(a, b): return absf(d.why[a]) > absf(d.why[b]))
	for k in why.slice(0, 3):
		var v: float = d.why[k]
		var l := UI.label(("+" if v >= 0 else "") + str(roundi(v)) + "  " + T.t("why_" + k), "Quiet", 13); l.add_theme_color_override("font_color", UI.GOOD if v >= 0 else UI.BAD); _add(l)
	if d.wants: _text(T.t("wantsMetro") if not w.metro_ok(d) else T.t("hasMetro"))
	if d.ad_until > w.t: _text(T.t("adRunning"))
	var acts: Array = []
	for size_ in ["small", "medium", "large"]:
		var ad: Dictionary = Defs.ADS[size_]
		var b := UI.button(T.t("ad_" + size_, {"c": UI.money(ad["cost"])}), "Plain", "subs"); b.disabled = Game.company.money < ad["cost"]
		b.pressed.connect(func():
			if w.advertise(d.id, size_): Sfx.play("money"); toast(T.t("tAd", {"d": d.name}))
			else: _err({"err": "money"})
			render_sheet(true))
		acts.append(b)
	_acts(acts)


# ---------------------------------------------------------------- roads: tap where it starts, then where it ends
var road_b = null


func _road_tap(p: Vector2) -> void:
	if road_a == null or road_b != null:
		road_a = p; road_b = null; main.ring(p, UI.INK); net.show_draft(PackedVector2Array(), "BUS")
	else:
		road_b = p
		var plan := w.road_plan(road_a, road_b)
		if plan.has("err"): _err(plan); road_b = null; return
		net.show_draft(PackedVector2Array([road_a, road_b]), "BUS", true)
	Sfx.play("draft"); render_sheet(true)


func _sheet_road() -> void:
	_title(T.t("tool_road"), T.t("hint_road"))
	if road_b == null: _text(T.t("roadStart") if road_a == null else T.t("roadEnd")); return
	var plan := w.road_plan(road_a, road_b)
	if plan.has("err"): return
	_text(T.t("roadInfo", {"km": "%.2f" % (plan["len"] / 1000.0), "c": UI.money(plan["cost"]), "b": roundi(plan["sea"])}))
	var ok := UI.button(T.t("buildRoad", {"c": UI.money(plan["cost"])}), "Primary")
	ok.pressed.connect(func():
		var r := w.build_road(road_a, road_b)
		if r.has("err"): _err(r); return
		Sfx.play("build"); toast(T.t("tRoad")); road_a = null; road_b = null; net.show_draft(PackedVector2Array(), "BUS"); render_sheet(true))
	var no := UI.button(T.t("cancel"), "Plain"); no.pressed.connect(func(): road_a = null; road_b = null; net.show_draft(PackedVector2Array(), "BUS"); render_sheet(true))
	_acts([ok, no])


# ---------------------------------------------------------------- search: stops, districts, industries, places
var _find_text := ""
var _find_box: VBoxContainer


func _sheet_find() -> void:
	_title(T.t("find"))
	var e := LineEdit.new(); e.placeholder_text = T.t("findHint"); e.text = _find_text; e.custom_minimum_size.y = 50; e.clear_button_enabled = true
	_add(e); _find_box = VBoxContainer.new(); _add(_find_box)
	e.text_changed.connect(func(t): _find_text = t; _find_results())
	_find_results(); e.grab_focus.call_deferred()


func _find_results() -> void:
	if _find_box == null or not is_instance_valid(_find_box): return
	for c in _find_box.get_children(): c.queue_free()
	var q := _find_text.strip_edges().to_lower()
	if q.length() < 2: return
	var res: Array = []
	for s: World.Stop in w.stops:
		if not s.dead and s.name.to_lower().contains(q): res.append([s.name, T.t("kind_" + s.kind), s.pos, s.id])
	for d: World.District in w.districts:
		if d.name.to_lower().contains(q): res.append([d.name, T.t("tool_districts"), d.pos, -1])
	for i: World.Industry in w.industries:
		if i.active and (i.town.to_lower().contains(q) or T.t("ind_" + i.type).to_lower().contains(q)): res.append([i.town, T.t("ind_" + i.type), i.pos, -1])
	for l in map.labels:
		if str(l[0]).to_lower().contains(q): res.append([l[0], T.t("place"), Vector2(l[2], l[3]), -1])
	for r in res.slice(0, 14):
		var b := UI.button("%s   ·  %s" % [r[0], r[1]], "Plain"); b.alignment = HORIZONTAL_ALIGNMENT_LEFT; b.clip_text = true
		b.pressed.connect(func():
			main.fly(r[2], 2500)
			if r[3] >= 0: select_stop(r[3]))
		_find_box.add_child(b)
	if res.is_empty(): _find_box.add_child(UI.label(T.t("noFind"), "Quiet"))
	UI.let_scroll(_find_box); UI.fit_width(_find_box)


## Like OpenTTD's industry chain window: every industry that takes something in, with who supplies it, what it makes
## and who buys that. Tapping a row picks that chain out on the map.
func _sheet_inds() -> void:
	_title(T.t("tool_inds"))
	_text(T.t("chainsHelp"))
	var legend := HFlowContainer.new(); legend.add_theme_constant_override("h_separation", 6); legend.add_theme_constant_override("v_separation", 6)
	for c in IndArt.CAT_COL: legend.add_child(_tag_chip(T.t("cat_" + c), IndArt.CAT_COL[c]))
	_add(legend)
	var tag := func(kk: String) -> Control: return _tag_chip(T.t("ind_" + kk), IndArt.CAT_COL[Defs.INDUSTRY[kk]["cat"]])
	for k in Defs.INDUSTRY:
		if Defs.INDUSTRY[k].get("in", []).is_empty(): continue
		var n := w.industries.filter(func(i): return i.active and i.type == k).size()
		var on: bool = ind_focus == k
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", UI.box(UI.PRESS if on else Color(0, 0, 0, 0), 8, UI.AMBER if on else UI.RULE, 2 if on else 1, 10))
		var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 5); f.add_theme_constant_override("v_separation", 5); f.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var arrow := func(): f.add_child(UI.label("→", "Quiet", 14))
		for sk in suppliers(k): f.add_child(tag.call(sk))
		arrow.call()
		f.add_child(tag.call(k))
		var cnt := UI.label(str(n), "Quiet", 12); f.add_child(cnt)
		var outs: Array = Defs.INDUSTRY[k].get("out", [])
		if outs.size():
			arrow.call()
			var cg := UI.label(", ".join(outs.map(func(c): return T.t("cargo_" + c))), "Dots", 15); f.add_child(cg)
			var buy := buyers(k); var market := outs.any(func(c): return c == "goods" or c == "food")
			if buy.size() or market:
				arrow.call()
				for bk in buy: f.add_child(tag.call(bk))
				if market: f.add_child(_tag_chip(T.t("markets"), Color("#9aa2ab")))
		row.add_child(f)
		_tap_cover(row, func():
			ind_focus = "" if ind_focus == k else k
			Sfx.play("tick"); render_sheet(true))
		_add(row)


# ---------------------------------------------------------------- city events
func _when(tt: float) -> String:
	var m := int(fmod(tt, 1440))
	return T.t("evAt", {"d": int(tt / 1440) + 1, "h": "%02d:%02d" % [m / 60, m % 60]})


func open_event(ev: Dictionary) -> void:
	sel = {"t": "ev", "id": ev["id"]}; main.overlay.pop_event(ev["id"]); Sfx.play("tick")
	main.fly(ev["p"], 5000 if ev["kind"] != "storm" else 30000); render_sheet(true)


## One event: what, when, how many, and whether your network reaches it.
func _sheet_event() -> void:
	var evs: Array = w.city_ev.filter(func(e): return e["id"] == sel["id"])
	if evs.is_empty(): sel = {}; return
	var ev: Dictionary = evs[0]
	var live: bool = w.t >= ev["start"] - 120 and w.t < ev["end"] + 90
	_title(T.t("evk_" + ev["kind"]) + ": " + ev["name"], T.t("evNow") if live else _when(ev["start"]))
	if ev["kind"] == "storm":
		_text(T.t("evStorm", {"h": "%02d:00" % (int(fmod(ev["start"], 1440)) / 60), "n": roundi((ev["end"] - ev["start"]) / 60)})); return
	var g := GridContainer.new(); g.columns = 2; g.add_theme_constant_override("h_separation", 24)
	var came := UI.label("", "Dots", 18)
	for cell in [[T.t("evCrowdCap"), UI.label(UI.num(ev["crowd"]), "Dots", 18)], [T.t("evCameCap"), came]]:
		var v := VBoxContainer.new(); v.add_theme_constant_override("separation", -2)
		v.add_child(UI.label(cell[0], "Quiet", 11)); v.add_child(cell[1]); g.add_child(v)
	_add(g)
	var upd := func(): came.text = UI.num(ev["came"])
	upd.call(); _live.append(upd)
	var st := w.ev_stop(ev)
	_text(T.t("evStop", {"s": w.stops[st].name}) if st >= 0 else T.t("evNoStop"))
	if st >= 0:
		var b := UI.button(w.stops[st].name, "Plain", w.stops[st].kind); b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func(): select_stop(st)); _add(b)
	else:
		var go := UI.button(T.t("evBuildHere"), "Primary", "stop")
		go.pressed.connect(func(): sel = {}; stop_kind = "road"; set_tool("stop"); main.fly(ev["p"], 3000)); _acts([go])


func _sheet_events() -> void:
	_title(T.t("tool_events"), T.t("eventsSub"))
	var evs: Array = w.city_ev.filter(func(e): return e["end"] > w.t)
	evs.sort_custom(func(a, b): return a["start"] < b["start"])
	if evs.is_empty(): _text(T.t("noEvents")); return
	for ev in evs:
		var box := VBoxContainer.new(); box.add_theme_constant_override("separation", 2)
		var b := UI.button("", "Plain", "ev_" + ev["kind"]); b.alignment = HORIZONTAL_ALIGNMENT_LEFT; b.custom_minimum_size.y = 48
		var now: bool = w.t >= ev["start"]
		b.text = "%s · %s\n%s" % [T.t("evk_" + ev["kind"]), ev["name"], T.t("evNow") if now else _when(ev["start"])]
		if ev["kind"] != "storm": b.text += "  ·  " + T.t("evCrowd", {"n": UI.num(ev["crowd"])})
		b.add_theme_font_size_override("font_size", UI.fs(13))
		if now: b.add_theme_color_override("font_color", UI.AMBER)
		b.pressed.connect(open_event.bind(ev))
		box.add_child(b)
		var note := ""
		if ev["kind"] == "storm": note = T.t("evStorm", {"h": "%02d:00" % (int(fmod(ev["start"], 1440)) / 60), "n": roundi((ev["end"] - ev["start"]) / 60)})
		else:
			var st := w.ev_stop(ev)
			note = T.t("evStop", {"s": w.stops[st].name}) if st >= 0 else T.t("evNoStop")
			if now: note += " " + T.t("evCame", {"n": UI.num(ev["came"])})
		var l := UI.label(note, "Quiet", 12); l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.custom_minimum_size.x = 120; box.add_child(l)
		_add(box)


# ---------------------------------------------------------------- industry chains
## A site's name as on its sign: "Menemen Food plant", or just the site's own name when it has one ("1. Sanayi Sitesi").
func ind_name(i: World.Industry) -> String:
	return i.town if i.town.split(" ").size() >= 2 else "%s %s" % [i.town, T.t("ind_" + i.type)]


## Industry types that make something this one needs / that need something this one makes.
func suppliers(type: String) -> Array:
	var need: Array = Defs.INDUSTRY[type].get("in", [])
	return Defs.INDUSTRY.keys().filter(func(k): return Defs.INDUSTRY[k].get("out", []).any(func(c): return c in need))


func buyers(type: String) -> Array:
	var out: Array = Defs.INDUSTRY[type].get("out", [])
	return Defs.INDUSTRY.keys().filter(func(k): return Defs.INDUSTRY[k].get("in", []).any(func(c): return c in out))


## A type with everything it trades with: what stands out on the map when its chain is picked.
func chain_family(type: String) -> Dictionary:
	var f := {type: true}
	for k in suppliers(type) + buyers(type): f[k] = true
	return f


## The nearest three suppliers and nearest three buyers of a chosen industry: [industry, type, "in" or "out", metres].
func partners(i: World.Industry) -> Array:
	var out: Array = []
	for way in ["in", "out"]:
		var types: Array = suppliers(i.type) if way == "in" else buyers(i.type)
		var cands: Array = []
		for o: World.Industry in w.industries:
			if o.active and o != i and o.type in types: cands.append([o, o.type, way, o.pos.distance_to(i.pos)])
		cands.sort_custom(func(a, b): return a[3] < b[3])
		out.append_array(cands.slice(0, 3))
	return out


## Partner rows: a dot in its group's colour, the site's name, its kind and how far.
func _partner_rows(i: World.Industry) -> void:
	var ps := partners(i)
	for way in ["in", "out"]:
		if (suppliers(i.type) if way == "in" else buyers(i.type)).is_empty(): continue
		_head(T.t("pFrom") if way == "in" else T.t("pTo"))
		var any := false
		for p in ps:
			if p[2] != way: continue
			any = true
			var o: World.Industry = p[0]
			var row := PanelContainer.new(); row.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0), 8, UI.RULE, 1, 10))
			var h := HBoxContainer.new(); h.add_theme_constant_override("separation", 10); h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var dot := Panel.new(); dot.custom_minimum_size = Vector2(10, 10); dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER; dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			dot.add_theme_stylebox_override("panel", UI.box(IndArt.CAT_COL[Defs.INDUSTRY[o.type]["cat"]], 5, Color(0, 0, 0, 0), 0))
			var v := VBoxContainer.new(); v.add_theme_constant_override("separation", -1); v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(UI.label(ind_name(o), "Bold", 14)); v.add_child(UI.label(T.t("indKm", {"t": T.t("ind_" + o.type), "km": "%.1f" % (p[3] / 1000.0)}), "Quiet", 12))
			h.add_child(dot); h.add_child(v); row.add_child(h)
			_tap_cover(row, func(): sel = {"t": "ind", "id": o.id}; main.fly(o.pos, map.size); render_sheet(true))
			_add(row)
		if not any: _text(T.t("pNone"))


## Makes a whole panel tappable: a see-through button laid over it (a container sizes it to the panel).
func _tap_cover(panel: Control, f: Callable) -> void:
	var b := Button.new(); b.flat = true; b.focus_mode = Control.FOCUS_NONE
	var n := StyleBoxEmpty.new(); b.add_theme_stylebox_override("normal", n); b.add_theme_stylebox_override("focus", n)
	var h := UI.box(Color(1, 1, 1, 0.05), 8, Color(0, 0, 0, 0), 0)
	b.add_theme_stylebox_override("hover", UI.hover_or(n, h)); b.add_theme_stylebox_override("pressed", h)
	b.pressed.connect(f); panel.add_child(b)


## A coloured tag for an industry type (its group's colour), as in the web game's chains list.
func _tag_chip(text: String, col: Color) -> Control:
	var p := PanelContainer.new(); p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := UI.box(Color(col, 0.2), 4, col, 0); st.border_width_left = 3; st.content_margin_left = 7; st.content_margin_right = 7
	st.content_margin_top = 2; st.content_margin_bottom = 1; p.add_theme_stylebox_override("panel", st)
	var l := UI.label(text, "Bold", 12.5); l.mouse_filter = Control.MOUSE_FILTER_IGNORE; p.add_child(l)
	return p


func _sheet_subs() -> void:
	_title(T.t("tool_subs"), T.t("subsSub"))
	if w.subs.is_empty(): _text(T.t("noSubs")); return
	for x in w.subs:
		var name := _sub_name(x)
		var left := roundi((x["until"] - w.t) / 60.0)
		var b := UI.button("%s\n%s" % [name, T.t("subWon" if x["won"] else "subOpen", {"h": left})], "Plain"); b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", UI.fs(13))
		if x["won"]: b.add_theme_color_override("font_color", UI.GOOD)
		b.pressed.connect(func():
			var a: Vector2; var c: Vector2
			if x["kind"] == "pax": a = w.zones[x["a"]].pos; c = w.zones[x["b"]].pos
			else: a = w.industries[x["a"]].pos; c = w.industries[x["b"]].pos
			main.fit(PackedVector2Array([a, c])); main.show_wish(a, c))
		_add(b)


func _sub_name(x: Dictionary) -> String:
	if x["kind"] == "pax": return T.t("subPax", {"a": w.zones[x["a"]].name, "b": w.zones[x["b"]].name})
	return T.t("subCargo", {"c": T.t("cargo_" + x["cargo"]), "a": w.industries[x["a"]].town, "b": w.industries[x["b"]].town})


# ---------------------------------------------------------------- messages
func _err(r: Dictionary) -> void:
	var e: String = r["err"]
	toast(T.t("err_" + e, {"d": r["d"].name if r.has("d") else ""}), true); Sfx.play("error"); haptic(30)


func toast(text: String, bad := false) -> void:
	var st := UI.box(Color(UI.BOARD, 0.94), 12, UI.RULE, 0, 12); st.border_width_left = 3; st.border_color = UI.BAD if bad else UI.AMBER
	st.border_color.a = 1.0; st.content_margin_left = 14
	var p := PanelContainer.new(); p.add_theme_stylebox_override("panel", st)
	var l := UI.label(text, "", 14); l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.custom_minimum_size.x = 200
	p.add_child(l); p.mouse_filter = Control.MOUSE_FILTER_IGNORE; toast_box.add_child(p)
	if toast_box.get_child_count() > 3: toast_box.get_child(0).queue_free()
	p.modulate.a = 0; var tw := p.create_tween(); tw.tween_property(p, "modulate:a", 1.0, 0.18)   # the fade lives and dies with its message
	p.resized.connect(func(): p.pivot_offset = Vector2(0, p.size.y / 2))
	p.scale = Vector2(0.94, 0.94)
	p.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(p, "scale", Vector2.ONE, 0.32)
	tw.tween_interval(3.2 if not bad else 4.2); tw.tween_property(p, "modulate:a", 0.0, 0.3); tw.tween_callback(p.queue_free)


func haptic(ms: int) -> void:
	if Game.settings.get("haptics", true) and OS.has_feature("mobile"): Input.vibrate_handheld(ms)


func _events() -> void:
	if w.day() != _last_day:
		if _last_day >= 0 and Game.running: Sfx.play("day")
		_last_day = w.day()
	for e in w.events:
		match e["type"]:
			"subOffer": toast(T.t("tSubOffer", {"x": _sub_name(e["sub"])}))
			"subWon": toast(T.t("tSubWon", {"x": _sub_name(e["sub"])})); Sfx.play("won")
			"grow": toast(T.t("tGrow", {"d": e["d"].name, "n": UI.num(e["n"])})); main.ring(e["d"].pos, UI.GOOD)
			"ad": toast(T.t("tAd", {"d": e["d"].name}))
			"shift":
				if e["h"] == 1:
					toast(T.t("tShift1"))
			"evSoon":
				toast(T.t("tEvSoon_" + e["ev"]["kind"], {"name": e["ev"]["name"]}))
				Sfx.play("storm" if e["ev"]["kind"] == "storm" else "event")
				main.overlay.pop_event(e["ev"]["id"]); main.ring(e["ev"]["p"], UI.AMBER)
			"evStart":
				main.overlay.pop_event(e["ev"]["id"]); main.ring(e["ev"]["p"], Color("#b48ee0"))
				if e["ev"]["kind"] == "storm": toast(T.t("tStormOn"), true); Sfx.play("storm")
				else: toast(T.t("tEvStart_" + e["ev"]["kind"], {"name": e["ev"]["name"]})); Sfx.play("crowd"); haptic(15)
			"evEnd":
				var v: Dictionary = e["ev"]
				if v["kind"] == "storm": toast(T.t("tStormOff"))
				elif v["came"] > 0: toast(T.t("tEvDone", {"where": v["name"], "n": UI.num(v["came"])})); Sfx.play("money")
				else: toast(T.t("tEvMissed", {"where": v["name"]}), true)
			"indOpen": toast(T.t("tIndOpen", {"x": T.t("ind_" + e["i"].type), "t": e["i"].town}))
			"indClose": toast(T.t("tIndClose", {"x": T.t("ind_" + e["i"].type), "t": e["i"].town}), true)
	w.events.clear()

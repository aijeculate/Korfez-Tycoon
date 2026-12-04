class_name MapOverlay
extends Control
## Drawn over the 3D map in screen space: place names that don't overlap, stop names up close, rings where something
## happened, a new line drawing itself, and the arc of a wish between two places.

var map: MapView
var w: World
var hud: Node
var hover := Vector2.INF       # where the mouse or controller cursor is on the ground, for the coverage preview
var _rings: Array = []      # [pos, colour, start ms]
var _grow: Array = []       # [coords, colour, start ms]
var _wish: Array = []       # [a, b, start ms]
var _font: Font
var _bold: Font


var _plate := StyleBoxFlat.new()


const EV_COL := {"match": Color("#6d3a99"), "fair": Color("#6d3a99"), "concert": Color("#6d3a99"), "storm": Color("#3f5468")}
var _pops := {}   # event id -> when its badge popped up (ms)
var _ev_box := StyleBoxFlat.new()


func pop_event(id: int) -> void:
	_pops[id] = Time.get_ticks_msec()


func _ev_badge(sp: Vector2, s: float, kind: String) -> void:
	var h := 13.0 * s
	_ev_box.bg_color = EV_COL[kind]
	draw_style_box(_ev_box, Rect2(sp - Vector2(h, h), Vector2(h, h) * 2))
	var ic := Icon.tex("ev_" + kind, 18, Color.WHITE)
	draw_texture_rect(ic, Rect2(sp - Vector2(9, 9) * s, Vector2(18, 18) * s), false)


## The event whose badge is under a point on screen, or {}.
func ev_at(sp: Vector2) -> Dictionary:
	if w == null: return {}
	for ev in w.city_ev:
		if ev["end"] + 90 <= w.t: continue
		if map.ground_to_screen(ev["p"]).distance_to(sp) < 22: return ev
	return {}


## The industry whose picture is under a point on screen, or null.
func ind_at(sp: Vector2) -> World.Industry:
	if w == null or map.size >= 30000: return null
	var k: float = clampf(remap(map.size, 30000.0, 3000.0, 0.55, 1.0), 0.55, 1.0)
	var best: World.Industry = null; var bd := INF
	for i: World.Industry in w.industries:
		if not i.active: continue
		var p := map.ground_to_screen(i.pos)
		var r := Rect2(p - Vector2(22 * k, 40 * k), Vector2(44 * k, 46 * k))
		if r.has_point(sp):
			var d := p.distance_to(sp)
			if d < bd: bd = d; best = i
	return best


func _ready() -> void:
	_plate.bg_color = Color(UI.BOARD, 0.86); _plate.set_corner_radius_all(5); _plate.anti_aliasing = true
	_ev_box.set_corner_radius_all(7); _ev_box.border_color = UI.PAPER; _ev_box.set_border_width_all(2); _ev_box.anti_aliasing = true
	set_anchors_preset(Control.PRESET_FULL_RECT); mouse_filter = Control.MOUSE_FILTER_IGNORE
	UI.fonts(); _font = UI.sans_bold; _bold = UI.sans_black


## A circle on the ground (an ellipse in the tilted view): filled lightly, with an outline.
func _zone(p: Vector2, r: float, c: Color, fill: float, strong: bool) -> void:
	var pts := PackedVector2Array()
	for i in 40:
		var a := TAU * i / 40.0
		pts.append(map.ground_to_screen(p + Vector2(cos(a), sin(a)) * r))
	if pts.size() < 3: return
	draw_colored_polygon(pts, Color(c, fill))
	pts.append(pts[0])
	draw_polyline(pts, Color(c, 0.75 if strong else 0.35), 2.0 if strong else 1.2, true)


## A round marker with an icon: a dark rim, a coloured face.
func _badge(sp: Vector2, r: float, c: Color, icon: Texture2D) -> void:
	draw_circle(sp, r + 2, Color(UI.BOARD, 0.92)); draw_circle(sp, r, c)
	var sz := icon.get_size()
	draw_texture(icon, sp - sz / 2)


func ring(p: Vector2, c: Color) -> void:
	_rings.append([p, c, Time.get_ticks_msec()])


func grow(coords: PackedVector2Array, c: Color) -> void:
	_grow = [[coords, c, Time.get_ticks_msec()]]


func wish(a: Vector2, b: Vector2) -> void:
	_wish = [[a, b, Time.get_ticks_msec()]]


var _key := ""
var _at := 0


## The working industries, further north first so nearer ones stand in front; sorted again only when one opens or closes.
var _inds: Array = []
var _inds_key := ""
func _inds_sorted() -> Array:
	var n := 0
	for i: World.Industry in w.industries:
		if i.active: n += 1
	var k := "%d|%d" % [w.industries.size(), n]
	if k != _inds_key:
		_inds_key = k
		_inds = w.industries.filter(func(o): return o.active)
		_inds.sort_custom(func(a, b): return a.pos.y > b.pos.y)
	return _inds


## Redraw when the view moves, when something is animating, and four times a second for the waiting counts.
func _process(_d: float) -> void:
	if map == null: return
	var now := Time.get_ticks_msec()
	var k := "%.1f|%.1f|%.1f|%.3f" % [map.target.x, map.target.y, map.size, map.yaw]
	k += "|%.0f|%.0f" % [hover.x, hover.y] if hover != Vector2.INF else ""
	var anim: bool = w != null and w.city_ev.any(func(e): return w.t >= e["start"] - 120 and w.t < e["end"] + 90 and e["kind"] != "storm")
	if k != _key or _rings.size() or _grow.size() or _wish.size() or anim or now - _at > 250:
		_key = k; _at = now; queue_redraw()


## Labels already placed this frame, bucketed by 96 px cells, so checking a new one looks only at its neighbours
## instead of every label on screen (that grew with the square of the stops in view).
var _cells := {}


func _free_at(r: Rect2) -> bool:
	var x0 := floori(r.position.x / 96.0); var x1 := floori(r.end.x / 96.0)
	var y0 := floori(r.position.y / 96.0); var y1 := floori(r.end.y / 96.0)
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			for o: Rect2 in _cells.get(Vector2i(x, y), []):
				if o.intersects(r): return false
	return true


func _take(r: Rect2) -> void:
	for x in range(floori(r.position.x / 96.0), floori(r.end.x / 96.0) + 1):
		for y in range(floori(r.position.y / 96.0), floori(r.end.y / 96.0) + 1):
			var k := Vector2i(x, y)
			if _cells.has(k): _cells[k].append(r)
			else: _cells[k] = [r]


func _draw() -> void:
	if map == null: return
	var now := Time.get_ticks_msec()
	_cells = {}
	var vs := get_viewport_rect().size
	var ground := map.visible_rect().grow(map.mpp() * 80)   # what is on screen, in metres: anything outside is skipped early
	# place names: bigger places first, then smaller ones where there is room
	if Game.settings.get("labels", true):
		var lim := 0
		if map.size < 60000: lim = 1
		if map.size < 26000: lim = 2
		if map.size < 9000: lim = 3
		if map.size < 3500: lim = 4
		var n := 0
		for l in map.labels:
			var rank: int = l[1]
			if rank > lim: continue
			var sp := map.ground_to_screen(Vector2(l[2], l[3]))
			if sp.x < -100 or sp.y < -40 or sp.x > vs.x + 100 or sp.y > vs.y + 40: continue
			var fs: int = [22, 17, 14, 13, 12][rank]
			var f: Font = _bold if rank <= 1 else _font
			var text: String = l[0].to_upper() if rank <= 2 else l[0]
			var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var r := Rect2(sp - Vector2(tw.x / 2, fs * 0.8), Vector2(tw.x, fs * 1.1)).grow(6)
			if not _free_at(r): continue
			_take(r)
			var col := Color(0.92, 0.94, 0.96, 0.92 if rank <= 1 else 0.72)
			draw_string_outline(f, r.position + Vector2(6, fs * 0.95 + 4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.04, 0.05, 0.06, 0.85))
			draw_string(f, r.position + Vector2(6, fs * 0.95 + 4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
			n += 1
			if n > 60: break
	# stop names up close
	if w and map.size < 4500:
		var shown := 0
		for s: World.Stop in w.stops:
			if s.dead or not ground.has_point(s.pos): continue
			var sp := map.ground_to_screen(s.pos, 6)
			if sp.x < 0 or sp.y < 0 or sp.x > vs.x or sp.y > vs.y: continue
			var tw := _font.get_string_size(s.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var r := Rect2(sp + Vector2(10, -16), tw + Vector2(10, 6))
			if not _free_at(r): continue
			_take(r); shown += 1
			if shown > 70: break
			draw_rect(r, Color(UI.BOARD, 0.85)); draw_rect(r, UI.RULE, false, 1)
			draw_string(_font, r.position + Vector2(5, 14), s.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.INK)
			if s.wait_n > 0:
				var wt := str(s.wait_n); var ww := UI.dots.get_string_size(wt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				var c := UI.BAD if s.wait_n > 500 else UI.AMBER
				draw_string(UI.dots, Vector2(r.end.x + 4, r.position.y + 14), wt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, c)
	# transfers: stops of different kinds close enough to walk between, joined by dots, as in the web game
	if w and map.size < 16000:
		var ends := {}
		for st: World.Stop in w.stops:
			if st.dead: continue
			if st.walk.is_empty() or not ground.has_point(st.pos): continue
			for wk in st.walk:
				var o: World.Stop = w.stops[wk[0]]
				if o.dead or o.kind == st.kind or o.id < st.id: continue
				var a := map.ground_to_screen(st.pos); var b := map.ground_to_screen(o.pos)
				# a dotted line in two calls, not two circles per dot
				draw_dashed_line(a, b, Color(0, 0, 0, 0.55), 4.6, 3.0, true, false)
				draw_dashed_line(a, b, Color(1, 1, 1, 0.9), 3.0, 3.0, true, false)
				ends[st.id] = a; ends[o.id] = b
				if map.size < 7000 and a.distance_to(b) > 30:
					var m := (a + b) / 2
					draw_circle(m, 10, Color(UI.BOARD, 0.92)); draw_arc(m, 10, 0, TAU, 24, Color(1, 1, 1, 0.8), 1.5, true)
					draw_texture_rect(Icon.tex("xfer", 14, Color.WHITE), Rect2(m - Vector2(7, 7), Vector2(14, 14)), false)
		for id in ends: draw_arc(ends[id], 12, 0, TAU, 28, Color(1, 1, 1, 0.85), 2.0, true)   # a ring: this stop is a transfer
	# coverage: who a stop serves. While placing stops, every stop of that kind and the spot under the cursor
	if w and hud and hud.visible:
		var kind := ""
		if hud.tool == "stop": kind = hud.stop_kind
		elif hud.tool == "line": kind = Defs.MODES[hud.line_mode]["stop"]
		var selid: int = hud.sel.get("id", -1) if hud.sel.get("t") == "stop" else -1
		for s: World.Stop in w.stops:
			if s.dead or not (s.kind == kind or s.id == selid) or not ground.grow(2500).has_point(s.pos): continue
			_zone(s.pos, Defs.STOPS[s.kind]["radius"], NetLayer.STOP_COL.get(s.kind, UI.INK), 0.16 if s.id == selid else 0.07, s.id == selid)
		if hud.tool == "stop" and hover != Vector2.INF:
			var r: float = Defs.STOPS[kind]["radius"]
			_zone(hover, r, UI.AMBER, 0.1, true)
			var pj := w.cover_at(hover, r)
			var txt := T.t("coverHere", {"p": UI.num(pj.x), "j": UI.num(pj.y)})
			var sp := map.ground_to_screen(hover) + Vector2(16, -18)
			draw_string_outline(_font, sp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(0, 0, 0, 0.85))
			draw_string(_font, sp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.AMBER)
	# industries: each its own little picture, its name on a sign close in (or when it's part of what you're looking at)
	if w and map.size < 30000:
		var selI: World.Industry = w.industries[hud.sel["id"]] if hud and hud.sel.get("t") == "ind" else null
		var wanted := {}
		if selI:
			wanted[selI.id] = true
			for p in hud.partners(selI): wanted[p[0].id] = true
		var fam: Dictionary = hud.chain_family(hud.ind_focus) if hud and hud.ind_focus != "" else {}
		var k: float = clampf(remap(map.size, 30000.0, 3000.0, 0.55, 1.0), 0.55, 1.0)
		if selI or not fam.is_empty(): k = maxf(k, 0.8)
		# links first, under the pictures: dashed, amber from suppliers in, green out to buyers (as in the web game)
		if selI:
			var a := map.ground_to_screen(selI.pos)
			for p in hud.partners(selI):
				var b := map.ground_to_screen(p[0].pos)
				var col := UI.AMBER if p[2] == "in" else Color("#7fd49b")
				draw_dashed_line(b if p[2] == "in" else a, a if p[2] == "in" else b, Color(0, 0, 0, 0.55), 4.5, 9.0, true)
				draw_dashed_line(b if p[2] == "in" else a, a if p[2] == "in" else b, col, 2.2, 9.0, true)
		for i: World.Industry in _inds_sorted():
			if not ground.has_point(i.pos): continue
			var sp := map.ground_to_screen(i.pos)
			if sp.x < -40 or sp.y < -10 or sp.x > vs.x + 40 or sp.y > vs.y + 50: continue
			var dim: bool = (selI != null and not wanted.has(i.id)) or (not fam.is_empty() and not fam.has(i.type))
			var sz := IndArt.SIZE * k * (1.25 if i == selI else 1.0)
			draw_texture_rect(IndArt.tex(i.type), Rect2(sp - Vector2(sz.x / 2, sz.y), sz), false, Color(1, 1, 1, 0.22 if dim else 1.0))
			if dim: continue
			if w.starved(i): draw_circle(sp + Vector2(sz.x * 0.42, -sz.y * 0.9), 4.5 * k, UI.WARN)
			if map.size < 9000 or wanted.has(i.id) or not fam.is_empty():
				var name: String = hud.ind_name(i) if hud else i.town
				var cat: Color = IndArt.CAT_COL[Defs.INDUSTRY[i.type]["cat"]]
				var tw := _font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				var r := Rect2(sp + Vector2(-tw / 2 - 7, 3), Vector2(tw + 14, 18))
				if not _free_at(r) and not wanted.has(i.id): continue
				_take(r)
				draw_style_box(_plate, r)
				draw_rect(Rect2(r.position + Vector2(0, 3), Vector2(3, 12)), cat)
				draw_string(_font, r.position + Vector2(8, 13.5), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.INK)
		# the airport
		var ap := map.ground_to_screen(w.airport_pos())
		if Rect2(Vector2.ZERO, vs).grow(20).has_point(ap):
			draw_circle(ap, 13, Color(UI.BOARD, 0.9)); draw_texture_rect(Icon.tex("AIR", 18, UI.AMBER), Rect2(ap - Vector2(9, 9), Vector2(18, 18)), false)
	# city events, as in the web game: a purple tile (slate for a storm) with a white sign, its time or "now" under it;
	# a live one sends out slow pulses, a new one pops up
	if w and hud:
		for ev in w.city_ev:
			if ev["end"] + 90 <= w.t: continue
			var live: bool = w.t >= ev["start"] - 120
			var chosen: bool = hud.sel.get("t") == "ev" and hud.sel.get("id") == ev["id"]
			if ev["kind"] != "storm" and (live or chosen or hud.tool == "events"):
				_zone(ev["p"], 900.0, EV_COL[ev["kind"]].lightened(0.35), 0.07 if live or chosen else 0.03, live or chosen)
			var sp := map.ground_to_screen(ev["p"])
			if not Rect2(Vector2.ZERO, vs).grow(40).has_point(sp): continue
			if live:
				for n in 2:
					var u := fmod(now / 1600.0 + n * 0.5, 1.0)
					draw_arc(sp, 16 + 34 * sqrt(u), 0, TAU, 40, Color(EV_COL[ev["kind"]].lightened(0.4), 0.7 * (1 - u)), 2.5, true)
			var s := 1.0 + (0.25 if chosen else 0.0)
			var t0: int = _pops.get(ev["id"], -100000)
			var u2 := (now - t0) / 700.0
			if u2 < 1: s *= 1.0 + 0.6 * exp(-5.0 * u2) * sin(u2 * 11.0)   # a springy pop
			_ev_badge(sp, s, ev["kind"])
			if chosen: draw_arc(sp, 22 * s, 0, TAU, 40, UI.AMBER, 2.5, true)
			var tag: String = T.t("evNow") if live else hud._when(ev["start"]).get_slice(", ", 1)
			var tw := _bold.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var r := Rect2(sp + Vector2(-tw / 2 - 6, 17 * s), Vector2(tw + 12, 17))
			draw_style_box(_plate, r); draw_string(_bold, r.position + Vector2(6, 13), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE if live else UI.INK2)
	# rings
	var keep: Array = []
	for g in _rings:
		var k: float = (now - g[2]) / 900.0
		if k >= 1: continue
		keep.append(g)
		var c: Color = g[1]; c.a = 1 - k
		draw_arc(map.ground_to_screen(g[0]), 10 + 46 * k, 0, TAU, 40, c, 3 - 2 * k, true)
	_rings = keep
	# a new line drawing itself along its route
	if _grow.size():
		var g: Array = _grow[0]; var k: float = clampf((now - g[2]) / 900.0, 0, 1); var pts: PackedVector2Array = g[0]
		if k >= 1 and now - g[2] > 1400: _grow = []
		else:
			var cum := 0.0; var total := Geo.path_len(pts); var lim := total * (1 - pow(1 - k, 3))
			var sc := PackedVector2Array([map.ground_to_screen(pts[0])])
			for i in range(1, pts.size()):
				var d := pts[i - 1].distance_to(pts[i])
				if cum + d >= lim:
					sc.append(map.ground_to_screen(pts[i - 1].lerp(pts[i], (lim - cum) / maxf(d, 0.01)))); break
				cum += d; sc.append(map.ground_to_screen(pts[i]))
			var a: float = 1.0 if k < 1 else 1.0 - (now - g[2] - 900) / 500.0
			if sc.size() > 1:
				draw_polyline(sc, Color(1, 1, 1, 0.9 * a), 9, true); draw_polyline(sc, Color(g[1], a), 5, true)
				draw_circle(sc[sc.size() - 1], 8, Color(1, 1, 1, a))
	# a wish: an arc from where people are to where they want to go
	if _wish.size():
		var g: Array = _wish[0]; var age: float = (now - g[2]) / 1000.0
		if age > 6: _wish = []
		else:
			var a := map.ground_to_screen(g[0]); var b := map.ground_to_screen(g[1])
			var mid := (a + b) / 2 + (b - a).orthogonal().normalized() * a.distance_to(b) * 0.18
			var pts := PackedVector2Array()
			for i in 33:
				var t := i / 32.0; pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
			var al := minf(1, (6 - age) / 0.8)
			draw_polyline(pts, Color(UI.WARN, 0.9 * al), 4, true)
			var head := int(fposmod(age * 20, 32))
			draw_circle(pts[head], 6, Color(UI.AMBER, al)); draw_circle(a, 7, Color(UI.WARN, al)); draw_circle(b, 7, Color(UI.WARN, al))

class_name NetLayer
extends Node3D
## The player's network on the map: lines in their colours, stops as round badges, the line being drawn, the
## selected line glowing. Rebuilt only when the network changes; widths and badge sizes follow the zoom in the shader.
## Layers, bottom to top: lines, the selected line, stops, then vehicles (Vehicles), each pulled a little further
## towards the camera so nothing flickers through anything else.

const STOP_COL := {"road": Color("#f2f2f2"), "truck": Color("#c58a3a"), "metro": Color("#4f7bd6"), "rail": Color("#a070c8"),
	"pier": Color("#5aa7e0"), "airport": Color("#ffb020")}

var map: MapView
var w: World
var _lines: MeshInstance3D
var _sel: MeshInstance3D
var _draft: MeshInstance3D
var _stops: MeshInstance3D
var _stop_mat: ShaderMaterial
var _mat: ShaderMaterial
var _sel_mat: ShaderMaterial
var _key := ""
var selected_route := -1
var people := false            # show the people map (who lives where, served or not)
var opinion := false           # ...coloured instead by what each district thinks of you
var _heat: MeshInstance3D
var _heat_key := ""
var highlight_stop := -1
var density := false            # while placing stops: where people live and work, as a heat map
var _dens: MeshInstance3D
var _dens_key := ""


func _ready() -> void:
	_mat = ShaderMaterial.new(); _mat.shader = load("res://shaders/ribbon.gdshader"); _mat.set_shader_parameter("lift", 2.5); _mat.set_shader_parameter("depth_bias", 60.0)
	_sel_mat = ShaderMaterial.new(); _sel_mat.shader = _mat.shader; _sel_mat.set_shader_parameter("lift", 3.0); _sel_mat.set_shader_parameter("depth_bias", 62.0)
	_mat.render_priority = 1; _sel_mat.render_priority = 2
	_lines = MeshInstance3D.new(); _lines.material_override = _mat; add_child(_lines)
	_sel = MeshInstance3D.new(); _sel.material_override = _sel_mat; add_child(_sel)
	_draft = MeshInstance3D.new(); _draft.material_override = _sel_mat; add_child(_draft)
	_stop_mat = ShaderMaterial.new(); _stop_mat.shader = _mat.shader; _stop_mat.set_shader_parameter("lift", 4.0); _stop_mat.set_shader_parameter("depth_bias", 70.0)
	_stop_mat.render_priority = 3
	_stops = MeshInstance3D.new(); _stops.material_override = _stop_mat; add_child(_stops)
	_heat = MeshInstance3D.new(); add_child(_heat)
	var hm := StandardMaterial3D.new(); hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; hm.vertex_color_use_as_albedo = true; hm.vertex_color_is_srgb = true
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; hm.no_depth_test = false; hm.cull_mode = BaseMaterial3D.CULL_DISABLED; hm.render_priority = -1
	_heat.material_override = hm; _heat.position.y = 0.55
	_dens = MeshInstance3D.new(); _dens.material_override = hm; _dens.position.y = 0.5; _dens.visible = false; add_child(_dens)


func bind(m: MapView, world: World) -> void:
	map = m; w = world; _key = ""; _stops_key = ""


func _process(_d: float) -> void:
	if w == null or map == null: return
	var mpp := map.mpp()
	_mat.set_shader_parameter("mpp", mpp); _sel_mat.set_shader_parameter("mpp", mpp); _stop_mat.set_shader_parameter("mpp", mpp)
	var k := "%d|%d|%d|%d" % [w.version, w.routes.size(), w.stops.size(), selected_route]
	if k != _key: _key = k; rebuild()
	var sk := "%s|%d" % [k, highlight_stop]
	if sk != _stops_key: _stops_key = sk; _build_stops()
	_heat.visible = people
	_dens.visible = density
	if density:
		var dk := "%d|%d" % [w.day(), w.blocks.size()]
		if dk != _dens_key: _dens_key = dk; _build_density()
	if people:
		var hk := "%d|%d|%s" % [w.version, roundi(w.covered * 10000), str(opinion)]
		if opinion:   # rebuild as opinions move, in steps of 25
			var q := 0
			for d: World.District in w.districts: q = q * 31 + roundi(d.rep / 25.0)
			hk += "|%d" % q
		if hk != _heat_key: _heat_key = hk; _build_heat()
	if selected_route >= 0:
		var g := 0.55 + 0.45 * sin(Time.get_ticks_msec() / 260.0)
		_sel.transparency = 0.0
		_sel.visible = true
		_sel_mat.set_shader_parameter("lift", 3.0 + g * 0.01)


func rebuild() -> void:
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var cu := PackedFloat32Array(); var ix := PackedInt32Array()
	# lines sharing a street sit side by side, so each gets its own little offset
	var n := 0
	for r: World.Route in w.routes.values():
		var col := Defs.color(r.mode)
		var px := 4.0 if r.mode in ["METRO", "TRAIN"] else 3.0
		MapChunk.ribbon(_offset(r.coords, (n % 3 - 1) * 0.0), 0.0, col.darkened(0.05), px, 4.0, vs, cs, cu, ix)
		n += 1
	for e: World.Edge in w.ge:   # roads the player built
		if e.built and not e.dead: MapChunk.ribbon(e.pts, -1.2, Color("#8a8f99"), 2.2, 10.0, vs, cs, cu, ix)
	_lines.mesh = MapChunk.mesh_from([vs, cs, cu, ix], "line")
	var svs := PackedVector3Array(); var scs := PackedColorArray(); var scu := PackedFloat32Array(); var six := PackedInt32Array()
	var r: World.Route = w.routes.get(selected_route)
	if r:
		MapChunk.ribbon(r.coords, 0.3, Color.WHITE, 8.0, 8.0, svs, scs, scu, six)
		MapChunk.ribbon(r.coords, 0.6, Defs.color(r.mode).lightened(0.15), 5.0, 5.0, svs, scs, scu, six)
	_sel.mesh = MapChunk.mesh_from([svs, scs, scu, six], "line")


## The people map: one tinted square per 500 m block. For "wants": orange where no stop reaches, green where one does.
## For districts (opinion): each block in its district's colour, red where they dislike you, grey where they don't
## mind, green where they like you, stronger the further from neutral.
static func opinion_col(rep: float) -> Color:
	if rep < 0: return Color("#9aa2ab").lerp(Color("#ff4d3d"), clampf(0.35 + -rep / 700.0, 0, 1))
	if rep < 400: return Color("#9aa2ab")
	return Color("#9aa2ab").lerp(Color("#3ecf6a"), clampf(0.45 + (rep - 400) / 600.0, 0, 1))


func _build_heat() -> void:
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var ix := PackedInt32Array()
	for b: World.Block in w.blocks:
		if b.pop < 40: continue
		var a := clampf(sqrt(b.pop / 4000.0), 0.1, 0.55)
		var c := Color(UI.GOOD, a) if b.stop >= 0 else Color(UI.WARN, a)
		if opinion:
			var rep: float = w.districts[b.d].rep
			c = Color(opinion_col(rep), clampf(a + (0.12 if absf(rep - 200) > 200 else 0.0), 0.15, 0.6))
		var k := vs.size(); var h := 235.0
		for o in [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]: vs.append(Vector3(b.pos.x + o.x, 0, -(b.pos.y + o.y))); cs.append(c)
		ix.append_array(PackedInt32Array([k, k + 1, k + 2, k, k + 2, k + 3]))
	var m := ArrayMesh.new()
	if vs.size():
		var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = vs; arr[Mesh.ARRAY_COLOR] = cs; arr[Mesh.ARRAY_INDEX] = ix
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_heat.mesh = m


## Where people live and work, as soft glowing spots: each 500 m block a disc that fades out at its edge, so
## neighbouring blocks blend into hot areas. Cool blue where few are, amber, then red where most are.
func _build_density() -> void:
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var ix := PackedInt32Array()
	var lo := Color("#3b6fd1"); var mid := Color("#ffb020"); var hi := Color("#ff4d3d")
	var top := 1.0   # measured against the busiest block, so the city's own hot spots stand out
	for b: World.Block in w.blocks: top = maxf(top, b.pop + b.jobs)
	for b: World.Block in w.blocks:
		var n := b.pop + b.jobs
		if n < 60: continue
		var v := clampf(pow(n / top, 0.6), 0.0, 1.0)
		var c := lo.lerp(mid, v * 2) if v < 0.5 else mid.lerp(hi, v * 2 - 1)
		c.a = 0.03 + 0.42 * v * v   # quiet places barely tinted, busy ones glowing
		var k := vs.size(); var r := 340.0
		vs.append(Vector3(b.pos.x, 0, -b.pos.y)); cs.append(c)
		for i in 12:
			var a := TAU * i / 12.0
			vs.append(Vector3(b.pos.x + cos(a) * r, 0, -(b.pos.y + sin(a) * r))); cs.append(Color(c, 0.0))
		for i in 12: ix.append_array(PackedInt32Array([k, k + 1 + i, k + 1 + (i + 1) % 12]))
	var m := ArrayMesh.new()
	if vs.size():
		var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = vs; arr[Mesh.ARRAY_COLOR] = cs; arr[Mesh.ARRAY_INDEX] = ix
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_dens.mesh = m


func _offset(pts: PackedVector2Array, _d: float) -> PackedVector2Array:
	return pts


## The line being drawn: solid where it is planned, dashed-looking thin where the finger is.
func show_draft(coords: PackedVector2Array, mode: String, ok := true) -> void:
	if coords.size() < 2: _draft.mesh = null; return
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var cu := PackedFloat32Array(); var ix := PackedInt32Array()
	var col := Defs.color(mode) if ok else Color("#e0484b")
	MapChunk.ribbon(coords, 0.2, Color("#ffffff"), 7.0, 7.0, vs, cs, cu, ix)
	MapChunk.ribbon(coords, 0.4, col, 4.5, 4.5, vs, cs, cu, ix)
	_draft.mesh = MapChunk.mesh_from([vs, cs, cu, ix], "line")


var _stops_key := ""


## Each stop: a white rim round a disc in its kind's colour, bigger for stations, greyed while no line calls there.
func _build_stops() -> void:
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var cu := PackedFloat32Array(); var ix := PackedInt32Array()
	for s: World.Stop in w.stops:
		if s.dead: continue
		var px := 13.0 if s.kind in ["metro", "rail", "pier", "airport"] else 9.0
		if s.id == highlight_stop: px *= 1.45
		var c: Color = STOP_COL.get(s.kind, Color.WHITE)
		if s.routes.is_empty(): c = c.darkened(0.45)
		var rim := Color("#0e1013") if s.kind == "road" else Color.WHITE
		# overlapping badges each get their own height (stations above stops, then by number), so where two overlap
		# one is always cleanly on top instead of the two flickering through each other
		var y := (3.0 if px > 9.5 else 0.0) + (s.id % 50) * 0.05
		MapChunk.disc(s.pos, y, rim, px + 4.0, vs, cs, cu, ix)
		MapChunk.disc(s.pos, y + 0.025, c, px, vs, cs, cu, ix)
	_stops.mesh = MapChunk.mesh_from([vs, cs, cu, ix], "line")


## The stop nearest a point within `px` pixels on screen, or -1.
func stop_at(p: Vector2, px := 22.0) -> int:
	var best := -1; var bd := px * map.mpp()
	for s: World.Stop in w.stops:
		if s.dead: continue
		var d := s.pos.distance_to(p)
		if d < bd: bd = d; best = s.id
	return best


## The line nearest a point within `px` pixels, or -1.
func route_at(p: Vector2, px := 14.0) -> int:
	var best := -1; var bd := px * map.mpp()
	for r: World.Route in w.routes.values():
		for i in range(1, r.coords.size()):
			var a := r.coords[i - 1]; var v := r.coords[i] - a; var l2 := v.length_squared()
			var f := clampf((p - a).dot(v) / l2, 0, 1) if l2 > 0 else 0.0
			var d := p.distance_to(a + v * f)
			if d < bd: bd = d; best = r.id
	return best

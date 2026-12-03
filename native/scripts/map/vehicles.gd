class_name Vehicles
extends Node3D
## Every bus, tram, metro, train, ferry and lorry moving along its line. Up close (the tilted, isometric view) each is
## a small 3D model in its line's colours. Zoomed out the models would be specks or giants, so instead buses, lorries
## and boats are dots and trams, metros and trains tiny top-down trains.

const LIVERY := 1.0
var map: MapView
var w: World
var _mm := {}         # model name -> MultiMeshInstance3D
var _mat: ShaderMaterial
var _len := {}        # model name -> length in metres
var _plane: MultiMeshInstance3D
const MODEL_SIZE := 3200.0   # view height (m) below which the 3D models show
var _far: MeshInstance3D
var _far_mat: ShaderMaterial


func _ready() -> void:
	_mat = ShaderMaterial.new(); _mat.shader = load("res://shaders/vehicle.gdshader")
	for k in ["bus", "tram", "metro", "loco", "coach", "wagon", "ferry", "ship", "truck", "plane"]:
		var mmi := MultiMeshInstance3D.new(); var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = _model(k)
		mmi.multimesh = mm; mmi.material_override = _mat; mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi); _mm[k] = mmi
	_far_mat = ShaderMaterial.new(); _far_mat.shader = load("res://shaders/ribbon.gdshader")
	_far_mat.set_shader_parameter("lift", 5.0); _far_mat.set_shader_parameter("depth_bias", 74.0); _far_mat.render_priority = 4
	_far = MeshInstance3D.new(); _far.material_override = _far_mat; _far.visible = false; add_child(_far)


func bind(m: MapView, world: World) -> void:
	map = m; w = world


# ---------------------------------------------------------------- models (x forward, y up, z right), metres
func _model(k: String) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mode: String = {"bus": "BUS", "tram": "TRAM", "metro": "METRO", "loco": "TRAIN", "coach": "TRAIN", "wagon": "TRAIN", "ferry": "FERRY", "ship": "SHIP", "truck": "TRUCK"}.get(k, "")
	var body := Defs.color(mode).lightened(0.08) if mode != "" else Color("#ffb020")
	var glass := Color("#1b2430"); var roof := Color("#d8dde2"); var dark := Color("#202226")
	match k:
		"bus":
			_box(st, Vector3(-6, 0.35, -1.25), Vector3(6, 3.0, 1.25), body); _box(st, Vector3(-5.6, 1.5, -1.27), Vector3(5.7, 2.5, 1.27), glass)
			_box(st, Vector3(5.6, 0.9, -1.2), Vector3(6.02, 2.6, 1.2), glass); _box(st, Vector3(-5.5, 3.0, -1.0), Vector3(5.0, 3.25, 1.0), roof)
			_wheels(st, [-4.0, 3.8], 1.2); _len[k] = 12.0
		"tram":
			for s in 3:
				var x0 := -16.5 + s * 11.0
				_box(st, Vector3(x0, 0.4, -1.2), Vector3(x0 + 10.6, 3.4, 1.2), body); _box(st, Vector3(x0 + 0.4, 1.6, -1.22), Vector3(x0 + 10.2, 2.8, 1.22), glass)
				_box(st, Vector3(x0 + 2, 3.4, -0.5), Vector3(x0 + 4, 3.8, 0.5), dark)
			_len[k] = 33.0
		"metro":
			for s in 4:
				var x0 := -40.0 + s * 20.0
				_box(st, Vector3(x0 + 0.3, 0.6, -1.4), Vector3(x0 + 19.7, 3.7, 1.4), Color(0.86, 0.88, 0.9)); _box(st, Vector3(x0 + 0.3, 0.9, -1.42), Vector3(x0 + 19.7, 1.4, 1.42), body)
				_box(st, Vector3(x0 + 1, 1.9, -1.43), Vector3(x0 + 19, 3.0, 1.43), glass)
			_len[k] = 80.0
		"loco":
			_box(st, Vector3(-9.5, 0.8, -1.45), Vector3(9.5, 4.1, 1.45), body); _box(st, Vector3(7.6, 2.4, -1.47), Vector3(9.55, 3.6, 1.47), glass)
			_box(st, Vector3(-6, 4.1, -0.9), Vector3(6, 4.5, 0.9), dark); _box(st, Vector3(-9.6, 0.4, -1.3), Vector3(9.6, 0.8, 1.3), dark); _len[k] = 19.0
		"coach":
			_box(st, Vector3(-12.5, 0.8, -1.45), Vector3(12.5, 4.0, 1.45), Color(0.9, 0.9, 0.92)); _box(st, Vector3(-12.5, 1.1, -1.47), Vector3(12.5, 1.6, 1.47), body)
			_box(st, Vector3(-11.5, 2.2, -1.48), Vector3(11.5, 3.2, 1.48), glass); _box(st, Vector3(-12.6, 0.4, -1.3), Vector3(12.6, 0.8, 1.3), dark); _len[k] = 25.0
		"wagon":
			_box(st, Vector3(-7.5, 0.8, -1.4), Vector3(7.5, 3.4, 1.4), Color("#7b5a3c")); _box(st, Vector3(-7.6, 0.4, -1.3), Vector3(7.6, 0.8, 1.3), dark)
			_box(st, Vector3(-7.4, 3.4, -1.2), Vector3(7.4, 3.6, 1.2), body); _len[k] = 15.0
		"ferry":
			_box(st, Vector3(-22, -1.0, -5.5), Vector3(22, 2.2, 5.5), Color("#f1f1ee")); _box(st, Vector3(-23, 0.3, -5.6), Vector3(23, 1.0, 5.6), body)
			_box(st, Vector3(-14, 2.2, -4.2), Vector3(12, 5.2, 4.2), Color("#e8e8e4")); _box(st, Vector3(-13, 3.4, -4.25), Vector3(11, 4.6, 4.25), glass)
			_box(st, Vector3(2, 5.2, -1), Vector3(5, 8.5, 1), body); _len[k] = 44.0
		"ship":   # a small coaster: hull, containers, bridge at the back
			_box(st, Vector3(-30, -1.5, -6), Vector3(28, 3.0, 6), body); _box(st, Vector3(28, -1.0, -4), Vector3(34, 3.0, 4), body)
			_box(st, Vector3(-30, 2.6, -6.05), Vector3(34, 3.2, 6.05), Color("#e8e6df"))
			for i in 5:
				var x0 := -16.0 + i * 8.5
				_box(st, Vector3(x0, 3.0, -4.6), Vector3(x0 + 8, 6.0, 4.6), [Color("#c0392b"), Color("#2e6da4"), Color("#d4a017"), Color("#3c8d5a"), Color("#8e5a9b")][i])
			_box(st, Vector3(-29, 3.0, -4.5), Vector3(-21, 10.0, 4.5), Color("#f1f1ee")); _box(st, Vector3(-28.5, 7.5, -4.55), Vector3(-21.5, 9.0, 4.55), glass)
			_len[k] = 64.0
		"truck":
			_box(st, Vector3(3.2, 0.5, -1.25), Vector3(5.6, 3.1, 1.25), body); _box(st, Vector3(5.2, 1.9, -1.27), Vector3(5.62, 2.8, 1.27), glass)
			_box(st, Vector3(-5.6, 0.9, -1.3), Vector3(3.0, 3.9, 1.3), Color("#c9c6bd")); _wheels(st, [-4.0, -2.5, 4.3], 1.2); _len[k] = 11.2
		"plane":
			_box(st, Vector3(-19, 2, -2), Vector3(19, 6, 2), Color("#f4f6f8")); _box(st, Vector3(-3, 3, -17), Vector3(5, 3.6, 17), Color("#e4e8ec"))
			_box(st, Vector3(-19, 6, -0.4), Vector3(-14, 12, 0.4), Color(1, 0.69, 0.13)); _box(st, Vector3(-19, 4, -6), Vector3(-15, 4.5, 6), Color("#e4e8ec")); _len[k] = 38.0
	st.generate_normals()
	return st.commit()


func _wheels(st: SurfaceTool, xs: Array, r: float) -> void:
	for x in xs: _box(st, Vector3(x - r * 0.5, 0, -1.3), Vector3(x + r * 0.5, r * 0.6, 1.3), Color("#141414"))


func _box(st: SurfaceTool, a: Vector3, b: Vector3, c: Color) -> void:
	var p := [Vector3(a.x, a.y, a.z), Vector3(b.x, a.y, a.z), Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, a.z),
		Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z), Vector3(b.x, b.y, b.z), Vector3(a.x, b.y, b.z)]
	for f in [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]:
		st.set_color(c); st.add_vertex(p[f[0]]); st.set_color(c); st.add_vertex(p[f[1]]); st.set_color(c); st.add_vertex(p[f[2]])
		st.set_color(c); st.add_vertex(p[f[0]]); st.set_color(c); st.add_vertex(p[f[2]]); st.set_color(c); st.add_vertex(p[f[3]])


# ---------------------------------------------------------------- placing them every frame
func _process(_d: float) -> void:
	if w == null or map == null: return
	var mpp := map.mpp()
	var far := map.size > MODEL_SIZE
	_far.visible = far
	for k in _mm: _mm[k].visible = not far or k == "plane"
	if far: _markers(mpp)
	var put := {}
	for k in _mm: put[k] = []
	for r: World.Route in w.routes.values():
		if far: break
		var col := Defs.color(r.mode)
		for v: World.Vehicle in r.vehicles:
			if v.parked: continue
			match r.mode:
				"BUS": _one(put, "bus", r, v, v.pos, col, mpp, 3.2)
				"TRUCK": _one(put, "truck", r, v, v.pos, col, mpp, 3.2)
				"TRAM": _one(put, "tram", r, v, v.pos, col, mpp, 0.0)
				"METRO": _one(put, "metro", r, v, v.pos, col, mpp, 0.0)
				"FERRY": _one(put, "ferry", r, v, v.pos, col, mpp, 0.0)
				"SHIP": _one(put, "ship", r, v, v.pos, col, mpp, 0.0)
				"TRAIN": _train(put, r, v, col, mpp)
	for p in w.planes:
		var at := w.plane_at(p)
		if at.is_empty(): continue
		var s := maxf(1.0, 26.0 * mpp / 38.0); var h: float = 40 + 900 * pow(float(at[2]), 1.6)
		var hd := deg_to_rad(float(at[1]))
		var basis := Basis(Vector3.UP, -hd + PI / 2).scaled(Vector3(s, s, s))
		put["plane"].append([Transform3D(basis, Vector3(at[0].x, h, -at[0].y)), Color(0.95, 0.95, 0.95)])
	for k in put:
		if far and k != "plane": continue
		var mm: MultiMesh = _mm[k].multimesh; var list: Array = put[k]
		Vehicles.fit(mm, list.size())
		for i in list.size():
			mm.set_instance_transform(i, list[i][0])


## Room for n instances, the first n to be set by the caller. The buffer grows in steps of 32 and the spare
## instances are parked: shrunk to nothing. Never visible_instance_count: on the phone's renderer (Godot RD) instances
## past it are not always uploaded and get drawn from stale or uninitialised GPU memory (godot#124608) - a new stop's
## marker spinning wildly before a crash. Every instance is written every time, so the whole buffer is always valid.
const PARKED := Transform3D(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)   # scaled to nothing


static func fit(mm: MultiMesh, n: int) -> void:
	if n > mm.instance_count: mm.instance_count = (n / 32 + 1) * 32
	for i in range(n, mm.instance_count): mm.set_instance_transform(i, PARKED)


## True to size close in; a little larger further out so a bus never shrinks to a speck, but never a giant.
static func model_scale(mpp: float, len: float) -> float:
	return clampf(14.0 * mpp / len, 1.0, 4.0)


# ---------------------------------------------------------------- zoomed out: dots and little trains
## Zoomed out: buses, lorries and boats are dots; trams, metros and trains are tiny top-down trains, each car its real
## shape and length but never shorter than a few pixels, so where the 3D models take over a metro is as long as before.
const CARS := {   # mode -> [length m, width m, min length px] per car, front first
	"TRAM": [[10.6, 2.4, 3.0], [10.6, 2.4, 3.0], [10.6, 2.4, 3.0]],
	"METRO": [[19.4, 2.8, 3.6], [19.4, 2.8, 3.6], [19.4, 2.8, 3.6], [19.4, 2.8, 3.6]],
}
const DARK := Color(0.055, 0.06, 0.07)


func _markers(mpp: float) -> void:
	_far_mat.set_shader_parameter("mpp", mpp)
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var cu := PackedFloat32Array(); var ix := PackedInt32Array()
	for r: World.Route in w.routes.values():
		var col := Defs.color(r.mode)
		for v: World.Vehicle in r.vehicles:
			if v.parked: continue
			if r.mode in ["TRAM", "METRO", "TRAIN"]:
				var cars: Array = CARS.get(r.mode, []) if r.mode != "TRAIN" else _train_cars(r, v)
				var back := 0.0
				for c in cars:
					var L: float = maxf(c[0], c[2] * mpp); var W: float = maxf(c[1], 4.5 * mpp)
					var at := v.pos - v.dir * (back + L / 2)
					if r.ring: at = fposmod(at, r.len)
					at = clampf(at, 0, r.len)
					var p := w.point_at(r, at); var d := w.seg_dir(r, at) * v.dir
					var body: Color = c[3] if c.size() > 3 else col.lightened(0.2)
					_quad(p, d, L + 2 * mpp, W + 2 * mpp, 0.0, DARK, vs, cs, cu, ix)
					_quad(p, d, L, W, 0.3, body, vs, cs, cu, ix)
					_quad(p, d, L - 1.5 * mpp, W * 0.42, 0.6, body.lightened(0.55), vs, cs, cu, ix)   # the roof
					back += L + 1.2 * mpp
			else:
				var boat := r.mode in ["FERRY", "SHIP"]
				var p := w.point_at(r, clampf(v.pos, 0, r.len))
				MapChunk.disc(p, 0.0, Color.WHITE, 10.0 if boat else 8.0, vs, cs, cu, ix, 10)
				MapChunk.disc(p, 0.3, col, 6.5 if boat else 5.0, vs, cs, cu, ix, 10)
	_far.mesh = MapChunk.mesh_from([vs, cs, cu, ix], "line")


## A train's cars as for the 3D model: locomotive in the line's colour, three coaches, goods wagons when it has cargo.
func _train_cars(r: World.Route, v: World.Vehicle) -> Array:
	var col := Defs.color(r.mode)
	var out: Array = [[19.0, 2.9, 3.6, col.lightened(0.1)]]
	for i in 3: out.append([25.0, 2.9, 3.6, Color(0.84, 0.86, 0.88)])
	var wag := clampi(ceili(v.cn / 40.0), 0, 4)
	if wag == 0 and r.m.get("cargo", false): wag = 1
	for i in wag: out.append([15.0, 2.8, 3.0, Color("#8a6644")])
	return out


## A rectangle centred on `p`, `L` long along `d` and `W` wide, in metres (the ribbon shader leaves it as it is).
func _quad(p: Vector2, d: Vector2, L: float, W: float, y: float, c: Color, vs: PackedVector3Array, cs: PackedColorArray, cu: PackedFloat32Array, ix: PackedInt32Array) -> void:
	var n := Vector2(-d.y, d.x) * W / 2; var f := d * L / 2
	var k := vs.size()
	for q in [p - f - n, p + f - n, p + f + n, p - f + n]:
		vs.append(Vector3(q.x, y, -q.y)); cs.append(c); cu.append(0.0); cu.append(0.0); cu.append(0.0); cu.append(0.0)
	ix.append_array(PackedInt32Array([k, k + 1, k + 2, k, k + 2, k + 3]))


## One vehicle (or car) at distance `pos` along the line, facing the way it moves, kept right on roads.
func _xf(r: World.Route, pos: float, dir: int, mpp: float, len: float, side: float) -> Transform3D:
	pos = clampf(pos, 0, r.len)
	var p := w.point_at(r, pos); var d := w.seg_dir(r, pos) * dir
	var s := model_scale(mpp, len)
	var right := Vector2(d.y, -d.x)
	p += right * side * minf(s, 3.0)
	var fwd := Vector3(d.x, 0, -d.y); var rt := Vector3(right.x, 0, -right.y)
	var basis := Basis(fwd, Vector3.UP, rt).scaled(Vector3(s, s, s))
	return Transform3D(basis, Vector3(p.x, 0.6, -p.y))


func _one(put: Dictionary, k: String, r: World.Route, v: World.Vehicle, pos: float, col: Color, mpp: float, side: float) -> void:
	put[k].append([_xf(r, pos, v.dir, mpp, _len[k], side), col])


## A train: locomotive, then passenger coaches, then goods wagons when it has cargo on board.
func _train(put: Dictionary, r: World.Route, v: World.Vehicle, col: Color, mpp: float) -> void:
	var s := model_scale(mpp, 19.0)
	var cars := ["loco", "coach", "coach", "coach"]
	var wag := clampi(ceili(v.cn / 40.0), 0, 4)
	if wag == 0 and r.m.get("cargo", false): wag = 1
	for i in wag: cars.append("wagon")
	var back := 0.0
	for k in cars:
		var L: float = _len[k]; var at := v.pos - v.dir * (back + L / 2) * s
		if r.ring: at = fposmod(at, r.len)
		put[k].append([_xf(r, at, v.dir, mpp, 19.0, 0.0), col])
		back += L + 0.6

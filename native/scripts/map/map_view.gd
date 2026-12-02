class_name MapView
extends Node3D
## The city in 3D: straight down when zoomed out, tilting into an isometric view as you zoom in, with buildings
## growing out of the ground. Streams 2 km squares of map from res://cities/<id>/map in the background.

signal tapped(p: Vector2, screen: Vector2)
signal long_pressed(p: Vector2, screen: Vector2)
signal hovered(p: Vector2)
signal view_changed

const DETAIL_SIZE := 15000.0     # below this view height (m) the 2 km squares load
const BUILD_SIZE := 3400.0       # buildings show below this
const MIN_SIZE := 260.0
const MAX_SIZE := 90000.0
const TOP_SIZE := 9000.0         # straight down above this
const ISO_SIZE := 1600.0         # fully tilted below this
const ISO_PITCH := 38.0
const MAX_LOADED := 60
const MAX_BLD := 9              # squares with buildings in memory at once (phones run out of graphics memory)

var city := ""
var meta := {}
var cam: Camera3D
var target := Vector2.ZERO       # metres east / north
var size := 30000.0              # view height in metres
var yaw := 0.0                   # radians, 0 = north up
var bounds := Rect2()
var labels: Array = []

var _dir := ""
var _ground_mat: ShaderMaterial
var _line_mat: ShaderMaterial
var _bld_mat: ShaderMaterial
var _ov_lines: MeshInstance3D
var _chunks := {}                # Vector2i -> {state, node, bld, used}
var _done: Array = []            # finished loads waiting for the main thread
var _mutex := Mutex.new()
var _have := {}
var _touches := {}
var _pinch_d := 0.0
var _pinch_a := 0.0
var _pinch_d0 := 0.0
var _pinch_a0 := 0.0
var _pinch_mid := Vector2.ZERO
var _pinch_zoom := false
var _pinch_turn := false
var _drag_moved := 0.0
var _press_at := 0
var _press_pos := Vector2.ZERO
var _vel := Vector2.ZERO
var _fly: Tween
var _dirty := true
var _long_fired := false
var _tasks: Array = []


func _ready() -> void:
	cam = Camera3D.new(); cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.near = 5; cam.far = 80000; cam.current = true
	add_child(cam)
	_ground_mat = ShaderMaterial.new(); _ground_mat.shader = load("res://shaders/ground.gdshader")
	_line_mat = ShaderMaterial.new(); _line_mat.shader = load("res://shaders/ribbon.gdshader")
	_bld_mat = ShaderMaterial.new(); _bld_mat.shader = load("res://shaders/building.gdshader")
	var sea := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(400000, 400000); sea.mesh = pm
	var sm := StandardMaterial3D.new(); sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; sm.albedo_color = Color("#0c1c28"); sea.material_override = sm
	sea.position.y = -0.5; add_child(sea)


func line_material() -> ShaderMaterial:
	return _line_mat


func open(id: String) -> void:
	city = id; _dir = "res://cities/%s/map" % id
	for c in _chunks.values():
		if c.get("node"): c["node"].queue_free()
	_chunks = {}; _have = {}
	for ch in get_children():
		if ch.has_meta("ov"): ch.queue_free()
	meta = {}; labels = []
	if FileAccess.file_exists(_dir + "/meta.json"):
		meta = JSON.parse_string(FileAccess.get_file_as_string(_dir + "/meta.json"))
		for c in meta["chunks"]: _have[Vector2i(int(c[0]), int(c[1]))] = true
		var b: Array = meta["game"]; bounds = Rect2(b[0], b[1], b[2] - b[0], b[3] - b[1])
	if FileAccess.file_exists(_dir + "/labels.json"): labels = JSON.parse_string(FileAccess.get_file_as_string(_dir + "/labels.json"))
	_shade(id)
	if FileAccess.file_exists(_dir + "/ov.bin"):
		var d := MapChunk.parse(FileAccess.get_file_as_bytes(_dir + "/ov.bin"))
		if not d.is_empty():
			var land := MeshInstance3D.new(); land.mesh = MapChunk.mesh_from(MapChunk.area_arrays(d["areas"]), "area"); land.material_override = _ground_mat
			land.position.y = -0.2; land.set_meta("ov", true); add_child(land)
			_ov_lines = MeshInstance3D.new(); _ov_lines.mesh = MapChunk.mesh_from(MapChunk.line_arrays(d["lines"]), "line"); _ov_lines.material_override = _line_mat
			_ov_lines.set_meta("ov", true); add_child(_ov_lines)
	_dirty = true


# ---------------------------------------------------------------- hill shading from the height grid
var _shade_node: MeshInstance3D


func _shade(id: String) -> void:
	if _shade_node: _shade_node.queue_free(); _shade_node = null
	var dir := "res://cities/" + id
	if meta.is_empty() or not Game.settings.get("terrain_shade", true) or not FileAccess.file_exists(dir + "/dem.json"): return
	var kx: float = meta["kx"]; var ky: float = meta["ky"]   # read here: the thread must not touch the map's fields
	WorkerThreadPool.add_task(func():
		var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/dem.json"))
		var raw := FileAccess.get_file_as_bytes(dir + "/dem.bin")
		var nx: int = m["nx"]; var ny: int = m["ny"]; var bb: Array = m["bbox"]
		var cx: float = (bb[2] - bb[0]) * kx / nx; var cy: float = (bb[3] - bb[1]) * ky / ny
		var img := Image.create(nx, ny, false, Image.FORMAT_RGBA8)
		var L := Vector3(-0.5, 0.6, 0.62).normalized()   # light from the north-west, as on paper maps
		var flat := L.y
		for y in ny:
			for x in nx:
				var z := raw.decode_s16((y * nx + x) * 2)
				if z <= -5: continue
				var zl := raw.decode_s16((y * nx + maxi(x - 1, 0)) * 2); var zr := raw.decode_s16((y * nx + mini(x + 1, nx - 1)) * 2)
				var zu := raw.decode_s16((maxi(y - 1, 0) * nx + x) * 2); var zd := raw.decode_s16((mini(y + 1, ny - 1) * nx + x) * 2)
				var n := Vector3(-(zr - zl) * 2.0 / (2 * cx), 1.0, (zd - zu) * 2.0 / (2 * cy)).normalized()
				var d := n.dot(L) - flat
				if d < 0: img.set_pixel(x, y, Color(0, 0, 0, minf(0.5, -d * 1.3)))
				else: img.set_pixel(x, y, Color(1, 1, 1, minf(0.16, d * 0.6)))
		_shade_done.call_deferred(id, img, bb))


func _shade_done(id: String, img: Image, bb: Array) -> void:
	if id != city: return
	var kx: float = meta["kx"]; var ky: float = meta["ky"]; var lon0: float = meta["lon0"]; var lat0: float = meta["lat0"]
	var x0: float = (bb[0] - lon0) * kx; var x1: float = (bb[2] - lon0) * kx; var y0: float = (bb[1] - lat0) * ky; var y1: float = (bb[3] - lat0) * ky
	var pm := PlaneMesh.new(); pm.size = Vector2(x1 - x0, y1 - y0)
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = ImageTexture.create_from_image(img); mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR; mat.render_priority = -2
	_shade_node = MeshInstance3D.new(); _shade_node.mesh = pm; _shade_node.material_override = mat
	_shade_node.position = Vector3((x0 + x1) / 2, 0.48, -(y0 + y1) / 2); add_child(_shade_node)


func look_at_point(p: Vector2, s := -1.0) -> void:
	target = p
	if s > 0: size = s
	_clamp(); _dirty = true


func fly_to(p: Vector2, s := -1.0, secs := 0.7) -> void:
	if _fly: _fly.kill()
	_fly = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_fly.tween_property(self, "target", p, secs)
	if s > 0: _fly.tween_property(self, "size", s, secs)
	_vel = Vector2.ZERO


func pitch_deg() -> float:
	var f := clampf((size - ISO_SIZE) / (TOP_SIZE - ISO_SIZE), 0, 1)
	f = f * f * (3 - 2 * f)
	return lerpf(ISO_PITCH, 89.9, f)


func mpp() -> float:
	return size / maxf(1, get_viewport().get_visible_rect().size.y)


func _clamp() -> void:
	size = clampf(size, MIN_SIZE, MAX_SIZE)
	if bounds.size != Vector2.ZERO:
		var r := bounds.grow(4000)
		target = target.clamp(r.position, r.end)


func _place_camera() -> void:
	var th := deg_to_rad(pitch_deg())
	var back := Vector3(sin(yaw) * cos(th), sin(th), cos(yaw) * cos(th))
	var t3 := Vector3(target.x, 0, -target.y)
	cam.size = size
	cam.position = t3 + back * 30000
	cam.look_at(t3, Vector3(-sin(yaw), 0, -cos(yaw)) if th > deg_to_rad(89) else Vector3.UP)
	cam.far = 60000 + size
	_line_mat.set_shader_parameter("mpp", mpp())
	var rise := clampf((BUILD_SIZE - size) / (BUILD_SIZE * 0.35), 0, 1)
	_bld_mat.set_shader_parameter("rise", rise * rise * (3 - 2 * rise))


func screen_to_ground(sp: Vector2) -> Vector2:
	var o := cam.project_ray_origin(sp); var d := cam.project_ray_normal(sp)
	if absf(d.y) < 1e-5: return target
	var k := -o.y / d.y; var p := o + d * k
	return Vector2(p.x, -p.z)


func ground_to_screen(p: Vector2, h := 0.0) -> Vector2:
	return cam.unproject_position(Vector3(p.x, h, -p.y))


## Ground rectangle the camera sees (approximate, axis-aligned in metres).
func visible_rect() -> Rect2:
	var vs := get_viewport().get_visible_rect().size
	var r := Rect2(screen_to_ground(Vector2.ZERO), Vector2.ZERO)
	for c in [Vector2(vs.x, 0), Vector2(0, vs.y), vs]: r = r.expand(screen_to_ground(c))
	return r


func _process(delta: float) -> void:
	if _vel.length() > 1 and _touches.is_empty():
		target += _vel * delta; _vel *= pow(0.02, delta); _dirty = true
	if _fly and _fly.is_running(): _dirty = true
	if _dirty:
		_clamp(); _place_camera(); _dirty = false; _stream(); view_changed.emit()
	_finish_loads()
	if _ov_lines: _ov_lines.visible = size > DETAIL_SIZE * 0.8 or _chunks.is_empty()
	# a long press without moving
	if _press_at > 0 and not _long_fired and _touches.size() <= 1 and _drag_moved < 12 and Time.get_ticks_msec() - _press_at > 550:
		_long_fired = true; long_pressed.emit(screen_to_ground(_press_pos), _press_pos)


# ---------------------------------------------------------------- input
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed: zoom_at(e.position, 1 / 1.18)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed: zoom_at(e.position, 1.18)
		elif e.button_index == MOUSE_BUTTON_LEFT and not _touches.size():
			if e.pressed: _press(e.position)
			else: _release(e.position)
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			long_pressed.emit(screen_to_ground(e.position), e.position)
	elif e is InputEventMouseMotion:
		if e.button_mask & MOUSE_BUTTON_MASK_LEFT and _touches.is_empty(): _drag(e.relative, e.position)
		elif e.button_mask & MOUSE_BUTTON_MASK_MIDDLE: turn_at(get_viewport().get_visible_rect().size / 2, e.relative.x * 0.005)
		elif e.button_mask == 0 and (e.has_meta("pad") or (e.device != InputEvent.DEVICE_ID_EMULATION and not OS.has_feature("mobile"))):
			hovered.emit(screen_to_ground(e.position))   # a mouse or the controller cursor; never a finger
	elif e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
			if _touches.size() == 1: _press(e.position)
			elif _touches.size() == 2: _pinch_start()
		else:
			var was := _touches.size(); _touches.erase(e.index)
			if was == 1: _release(e.position)
			elif _touches.size() == 1: _press_at = 0   # lifting one of two fingers isn't a tap
	elif e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _touches.size() == 1: _drag(e.relative, e.position)
		elif _touches.size() == 2: _pinch_move()
	elif e is InputEventMagnifyGesture:
		zoom_at(e.position, 1 / e.factor)
	elif e is InputEventPanGesture:
		_pan_screen(-e.delta * 12)
	elif e is InputEventKey and e.pressed:
		var k: int = e.keycode
		var step := get_viewport().get_visible_rect().size.y * 0.12
		if k == KEY_W or k == KEY_UP: _pan_screen(Vector2(0, step))
		elif k == KEY_S or k == KEY_DOWN: _pan_screen(Vector2(0, -step))
		elif k == KEY_A or k == KEY_LEFT: _pan_screen(Vector2(step, 0))
		elif k == KEY_D or k == KEY_RIGHT: _pan_screen(Vector2(-step, 0))
		elif k == KEY_EQUAL or k == KEY_KP_ADD: zoom_at(get_viewport().get_visible_rect().size / 2, 1 / 1.3)
		elif k == KEY_MINUS or k == KEY_KP_SUBTRACT: zoom_at(get_viewport().get_visible_rect().size / 2, 1.3)
		elif k == KEY_Q: turn_at(get_viewport().get_visible_rect().size / 2, -0.2)
		elif k == KEY_E: turn_at(get_viewport().get_visible_rect().size / 2, 0.2)


func _press(p: Vector2) -> void:
	_press_at = Time.get_ticks_msec(); _press_pos = p; _drag_moved = 0; _vel = Vector2.ZERO; _long_fired = false
	if _fly: _fly.kill()


func _release(p: Vector2) -> void:
	if _press_at > 0 and not _long_fired and _drag_moved < 12 and Time.get_ticks_msec() - _press_at < 550:
		tapped.emit(screen_to_ground(p), p)
	_press_at = 0


func _drag(rel: Vector2, pos: Vector2) -> void:
	_drag_moved += rel.length()
	if _drag_moved < 8 and _press_at > 0: return
	var a := screen_to_ground(pos - rel); var b := screen_to_ground(pos)
	target -= b - a; _dirty = true
	var dt := maxf(1.0 / 120, get_process_delta_time())
	_vel = _vel.lerp(-(b - a) / dt, 0.35)


func _pan_screen(d: Vector2) -> void:
	var c := get_viewport().get_visible_rect().size / 2
	target -= screen_to_ground(c + d) - screen_to_ground(c); _dirty = true


func zoom_at(sp: Vector2, f: float) -> void:
	var before := screen_to_ground(sp)
	size = clampf(size * f, MIN_SIZE, MAX_SIZE); _place_camera()
	var after := screen_to_ground(sp)
	target += before - after; _dirty = true


## Turn the view by `da` radians (positive: the map turns clockwise, as fingers turning clockwise would turn it),
## keeping the point under `sp` where it is.
func turn_at(sp: Vector2, da: float) -> void:
	var before := screen_to_ground(sp)
	yaw = wrapf(yaw + da, -PI, PI); _place_camera()
	target += before - screen_to_ground(sp); _dirty = true


func north_up(secs := 0.4) -> void:
	if _fly: _fly.kill()
	_fly = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fly.tween_property(self, "yaw", 0.0, secs)


func _pinch_start() -> void:
	var p: Array = _touches.values(); _pinch_d = p[0].distance_to(p[1]); _pinch_a = (p[1] - p[0]).angle()
	_pinch_d0 = _pinch_d; _pinch_a0 = _pinch_a; _pinch_mid = (p[0] + p[1]) / 2; _pinch_zoom = false; _pinch_turn = false
	_press_at = 0; _vel = Vector2.ZERO
	if _fly: _fly.kill()


## Two fingers: they move the map together, spread to zoom, twist to turn. A twist only starts turning after about
## 12 degrees and a pinch only starts zooming after a clear change, so one doesn't drag the other along.
func _pinch_move() -> void:
	var p: Array = _touches.values(); var d: float = p[0].distance_to(p[1]); var a: float = (p[1] - p[0]).angle()
	var mid: Vector2 = (p[0] + p[1]) / 2
	var stretch := absf(log(maxf(d, 1.0) / maxf(_pinch_d0, 1.0)))
	var twist := absf(wrapf(a - _pinch_a0, -PI, PI))
	if not _pinch_zoom and stretch > (0.07 if not _pinch_turn else 0.25): _pinch_zoom = true
	if not _pinch_turn and twist > (0.21 if not _pinch_zoom else 0.45): _pinch_turn = true
	var a0 := screen_to_ground(_pinch_mid); var b0 := screen_to_ground(mid)
	target -= b0 - a0   # both fingers moving together carry the map
	_place_camera()
	if _pinch_zoom and _pinch_d > 10 and d > 10: zoom_at(mid, _pinch_d / d)
	if _pinch_turn: turn_at(mid, wrapf(a - _pinch_a, -PI, PI))
	_pinch_d = d; _pinch_a = a; _pinch_mid = mid; _dirty = true


# ---------------------------------------------------------------- streaming the 2 km squares
func _stream() -> void:
	if meta.is_empty(): return
	var ch: float = meta["chunk"]
	var want := {}
	if size <= DETAIL_SIZE:
		var r := visible_rect().grow(ch * 0.3)
		for x in range(floori(r.position.x / ch), floori(r.end.x / ch) + 1):
			for y in range(floori(r.position.y / ch), floori(r.end.y / ch) + 1):
				var k := Vector2i(x, y)
				if _have.has(k): want[k] = true
	var now := Time.get_ticks_msec()
	for k in want:
		if not _chunks.has(k):
			_chunks[k] = {"state": 1, "used": now}
			_tasks.append(WorkerThreadPool.add_task(_load.bind(k, _dir, city), false, "map square"))
		else: _chunks[k]["used"] = now
	var show_b := size <= BUILD_SIZE
	for k in _chunks:
		var c: Dictionary = _chunks[k]
		if c.get("node"): c["node"].visible = want.has(k) or size <= DETAIL_SIZE
		if c.get("bld"): c["bld"].visible = show_b and want.has(k)
	# buildings only for the squares nearest the middle of the view, and only close in
	if size <= BUILD_SIZE * 1.25:
		var mid := target
		var near: Array = want.keys(); near.sort_custom(func(a, b): return _dist(a, mid, ch) < _dist(b, mid, ch))
		for k in near.slice(0, MAX_BLD):
			var c: Dictionary = _chunks[k]
			if c.get("bstate", 0) == 0 and c["state"] == 2:
				c["bstate"] = 1; _tasks.append(WorkerThreadPool.add_task(_load_bld.bind(k, _dir, city), false, "buildings"))
		var have_b: Array = _chunks.keys().filter(func(k): return _chunks[k].get("bstate", 0) == 2)
		if have_b.size() > MAX_BLD:
			have_b.sort_custom(func(a, b): return _dist(a, mid, ch) > _dist(b, mid, ch))
			for k in have_b.slice(0, have_b.size() - MAX_BLD):
				var c: Dictionary = _chunks[k]
				if c.get("bld"): c["bld"].queue_free()
				c.erase("bld"); c["bstate"] = 0
	if _chunks.size() > MAX_LOADED:   # forget the squares looked at longest ago
		var ks: Array = _chunks.keys().filter(func(k): return _chunks[k]["state"] == 2 and not want.has(k))
		ks.sort_custom(func(a, b): return _chunks[a]["used"] < _chunks[b]["used"])
		for i in mini(ks.size(), _chunks.size() - MAX_LOADED):
			var c: Dictionary = _chunks[ks[i]]
			if c.get("node"): c["node"].queue_free()
			_chunks.erase(ks[i])


func _dist(k: Vector2i, p: Vector2, ch: float) -> float:
	return ((Vector2(k) + Vector2(0.5, 0.5)) * ch).distance_squared_to(p)


## Runs on a worker thread: it gets its own copies of the folder and city, and touches nothing else of the map's
## except the locked list of finished work.
func _load(k: Vector2i, dir: String, cid: String) -> void:
	var d := MapChunk.parse(FileAccess.get_file_as_bytes("%s/c_%d_%d.bin" % [dir, k.x, k.y]))
	var out := {"k": k, "city": cid}
	if not d.is_empty():
		out["area"] = MapChunk.area_arrays(d["areas"])
		out["line"] = MapChunk.line_arrays(d["lines"])
	_mutex.lock(); _done.append(out); _mutex.unlock()


func _load_bld(k: Vector2i, dir: String, cid: String) -> void:
	var d := MapChunk.parse(FileAccess.get_file_as_bytes("%s/c_%d_%d.bin" % [dir, k.x, k.y]))
	var out := {"k": k, "city": cid, "only_bld": true}
	if not d.is_empty(): out["bld"] = MapChunk.building_arrays(d["blds"])
	_mutex.lock(); _done.append(out); _mutex.unlock()


func _exit_tree() -> void:
	for t in _tasks: WorkerThreadPool.wait_for_task_completion(t)
	_tasks = []


func _finish_loads() -> void:
	if _tasks.size() > 8:
		var still: Array = []
		for t in _tasks:
			if WorkerThreadPool.is_task_completed(t): WorkerThreadPool.wait_for_task_completion(t)
			else: still.append(t)
		_tasks = still
	_mutex.lock(); var empty := _done.is_empty(); _mutex.unlock()   # the list is shared with the loading threads
	if empty: return
	_mutex.lock(); var batch := _done.slice(0, 1); _done = _done.slice(1); _mutex.unlock()   # one per frame keeps frames smooth
	for o in batch:
		if o["city"] != city or not _chunks.has(o["k"]): continue
		var c0: Dictionary = _chunks[o["k"]]
		if o.has("only_bld"):
			if c0.get("bstate", 0) != 1 or not c0.get("node"): c0["bstate"] = 0; continue
			c0["bstate"] = 2
			if o.has("bld") and not o["bld"][0].is_empty():
				var bm := MeshInstance3D.new(); bm.mesh = MapChunk.mesh_from(o["bld"], "bld"); bm.material_override = _bld_mat
				bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; c0["node"].add_child(bm); c0["bld"] = bm
				bm.visible = size <= BUILD_SIZE
			continue
		var node := Node3D.new(); add_child(node)
		if o.has("area"):
			var a := MeshInstance3D.new(); a.mesh = MapChunk.mesh_from(o["area"], "area"); a.material_override = _ground_mat; node.add_child(a)
			var l := MeshInstance3D.new(); l.mesh = MapChunk.mesh_from(o["line"], "line"); l.material_override = _line_mat; node.add_child(l)
		c0["state"] = 2; c0["node"] = node
	if size <= BUILD_SIZE * 1.25: _dirty = true   # ground in: ask for its buildings


func loading() -> int:
	var n := 0
	for c in _chunks.values():
		if c["state"] == 1: n += 1
	return n

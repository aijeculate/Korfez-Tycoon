class_name MapChunk
## Reads one map file (see tools/native/build_map.py) and turns it into mesh arrays. Runs on worker threads:
## nothing here touches the scene tree; the map view makes the meshes on the main thread.

# land, water, residential, commercial, industrial, park, forest, scrub, farm, sand, cemetery, sport, civic, paved
const AREA_COL := [Color("#17191c"), Color("#0e2231"), Color("#1c1e22"), Color("#211d24"), Color("#211f1a"), Color("#152a1b"), Color("#122a19"),
	Color("#192a1c"), Color("#1d2517"), Color("#2c2920"), Color("#18241b"), Color("#173222"), Color("#1d2226"), Color("#24252a")]
# draw order: higher sits on top
const AREA_Y := [0.0, 0.42, 0.06, 0.08, 0.08, 0.2, 0.18, 0.14, 0.1, 0.24, 0.22, 0.26, 0.12, 0.3]
# kind -> [colour, min width in pixels, width in metres, height]
const LINE := [
	[Color("#7a6238"), 2.4, 20.0, 1.40], [Color("#665638"), 2.0, 16.0, 1.30], [Color("#545049"), 1.7, 13.0, 1.20], [Color("#48463f"), 1.4, 11.0, 1.10],
	[Color("#403f3c"), 1.1, 9.0, 1.00], [Color("#333438"), 0.8, 6.5, 0.90], [Color("#2b2c2f"), 0.5, 4.0, 0.80], [Color("#2e2d2b"), 0.5, 4.0, 0.80],
	[Color("#727887"), 1.1, 4.5, 1.60], [Color("#646d82"), 1.1, 4.0, 1.55], [Color("#58735f"), 0.9, 2.5, 1.50],
	[Color("#0f2533"), 1.2, 22.0, 0.45], [Color("#0f2533"), 0.6, 5.0, 0.44],
]
# residential, commercial, industrial, civic, religious, small
const BLD_COL := [Color("#4a4e57"), Color("#4c4859"), Color("#544f44"), Color("#4b5552"), Color("#6a604a"), Color("#43454a")]
const ROOF_COL := [Color("#5d626c"), Color("#5f5a6e"), Color("#655f53"), Color("#5c6864"), Color("#7d7258"), Color("#52545a")]


## {ox, oy, s, areas: [[kind, PackedVector2Array metres, PackedInt32Array]], lines: [[kind, flags, PackedVector2Array]], blds: [[kind, h, PackedVector2Array]]}
static func parse(raw: PackedByteArray) -> Dictionary:
	var b := raw.decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	if b.size() < 16 or b.slice(0, 4).get_string_from_ascii() != "KTM1": return {}
	var ox := b.decode_float(4); var oy := b.decode_float(8); var s := b.decode_float(12)
	var o := 16
	var areas: Array = []
	var na := b.decode_u16(o); o += 2
	for i in na:
		var kind := b[o]; var nv := b.decode_u16(o + 1); o += 3
		var v := PackedVector2Array(); v.resize(nv)
		for k in nv: v[k] = Vector2(ox + b.decode_s16(o + k * 4) * s, oy + b.decode_s16(o + k * 4 + 2) * s)
		o += nv * 4
		var ni := b.decode_u32(o); o += 4
		var idx := PackedInt32Array(); idx.resize(ni)
		for k in ni: idx[k] = b.decode_u16(o + k * 2)
		o += ni * 2
		areas.append([kind, v, idx])
	var lines: Array = []
	var nl := b.decode_u32(o); o += 4
	for i in nl:
		var kind := b[o]; var fl := b[o + 1]; var n := b.decode_u16(o + 2); o += 4
		var v := PackedVector2Array(); v.resize(n)
		for k in n: v[k] = Vector2(ox + b.decode_s16(o + k * 4) * s, oy + b.decode_s16(o + k * 4 + 2) * s)
		o += n * 4
		lines.append([kind, fl, v])
	var blds: Array = []
	var nb := b.decode_u32(o); o += 4
	for i in nb:
		var kind := b[o]; var h := b[o + 1]; var n := b[o + 2]; o += 3
		var v := PackedVector2Array(); v.resize(n)
		for k in n: v[k] = Vector2(ox + b.decode_s16(o + k * 4) * s, oy + b.decode_s16(o + k * 4 + 2) * s)
		o += n * 4
		blds.append([kind, h, v])
	return {"ox": ox, "oy": oy, "s": s, "areas": areas, "lines": lines, "blds": blds}


## Flat areas as one triangle mesh: [vertices, colours, indices]
static func area_arrays(areas: Array, only_land := false) -> Array:
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var ix := PackedInt32Array()
	for a in areas:
		var kind: int = a[0]
		if only_land and kind != 0: continue
		var base := vs.size(); var y: float = AREA_Y[kind]; var c: Color = AREA_COL[kind]
		for p in a[1]: vs.append(Vector3(p.x, y, -p.y)); cs.append(c)
		for k in a[2]: ix.append(base + k)
	return [vs, cs, ix]


## Lines as ribbons for shaders/ribbon.gdshader: [vertices, colours, custom0, indices]. kinds: which kinds to take (empty: all)
static func line_arrays(lines: Array, kinds := [], widths := LINE) -> Array:
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var cu := PackedFloat32Array(); var ix := PackedInt32Array()
	for l in lines:
		var kind: int = l[0]
		if kinds.size() and not kind in kinds: continue
		var st: Array = widths[kind]
		var y: float = st[3] + (2.5 if l[1] & 1 else 0.0)
		ribbon(l[2], y, st[0], st[1], st[2], vs, cs, cu, ix)
	return [vs, cs, cu, ix]


## One polyline (metres, north up) as a strip with mitred joins.
static func ribbon(pts: PackedVector2Array, y: float, col: Color, px: float, wm: float, vs: PackedVector3Array, cs: PackedColorArray, cu: PackedFloat32Array, ix: PackedInt32Array) -> void:
	var n := pts.size()
	if n < 2: return
	var base := vs.size()
	for i in n:
		var d0 := (pts[i] - pts[i - 1]).normalized() if i > 0 else (pts[1] - pts[0]).normalized()
		var d1 := (pts[i + 1] - pts[i]).normalized() if i < n - 1 else d0
		var t := (d0 + d1).normalized()
		if t == Vector2.ZERO: t = d1
		var nrm := Vector2(-t.y, t.x)
		var m := 1.0 / maxf(0.35, nrm.dot(Vector2(-d1.y, d1.x)))
		var side := nrm * minf(m, 2.5)
		# x east, z = -north: the side vector's north part flips
		for sgn in [1.0, -1.0]:
			vs.append(Vector3(pts[i].x, y, -pts[i].y)); cs.append(col)
			cu.append(side.x * sgn); cu.append(-side.y * sgn); cu.append(px); cu.append(wm)
		if i > 0:
			var a := base + (i - 1) * 2
			ix.append(a); ix.append(a + 1); ix.append(a + 2)
			ix.append(a + 1); ix.append(a + 3); ix.append(a + 2)


## A round marker that keeps its size on screen: drawn with the ribbon shader, which pushes each rim vertex out by
## `px` pixels' worth of metres at the current zoom. Nothing to update when zooming.
static func disc(c: Vector2, y: float, col: Color, px: float, vs: PackedVector3Array, cs: PackedColorArray, cu: PackedFloat32Array, ix: PackedInt32Array, seg := 14) -> void:
	var base := vs.size()
	vs.append(Vector3(c.x, y, -c.y)); cs.append(col); cu.append(0.0); cu.append(0.0); cu.append(px); cu.append(0.0)
	for i in seg:
		var a := TAU * i / seg
		vs.append(Vector3(c.x, y, -c.y)); cs.append(col); cu.append(cos(a)); cu.append(-sin(a)); cu.append(px); cu.append(0.0)
	for i in seg:
		ix.append(base); ix.append(base + 1 + i); ix.append(base + 1 + (i + 1) % seg)


const SUN := Vector3(-0.45, 0.8, 0.4)


## Buildings: walls and roofs, the fixed sun's light baked into the colours (no normals: less memory on phones).
## [vertices, colours, indices]
static func building_arrays(blds: Array) -> Array:
	var vs := PackedVector3Array(); var cs := PackedColorArray(); var ix := PackedInt32Array()
	var sun := SUN.normalized()
	for bl in blds:
		var kind: int = bl[0]; var h = float(bl[1]); var p: PackedVector2Array = bl[2]; var n := p.size()
		if n < 3: continue
		var vary := 0.9 + 0.2 * fposmod(sin(p[0].x * 12.9898 + p[0].y * 78.233) * 43758.5453, 1.0)
		var wc: Color = BLD_COL[kind] * vary; var rc: Color = ROOF_COL[kind] * vary
		wc.a = 1; rc.a = 1
		for i in n:
			var a := p[i]; var b := p[(i + 1) % n]
			var d := b - a
			if d.length_squared() < 0.01: continue
			var nrm := Vector3(d.y, 0, d.x).normalized()   # outward for a counter-clockwise ring (x east, z south)
			var k := vs.size()
			var lit := wc * (0.58 + 0.42 * maxf(0.0, nrm.dot(sun))); lit.a = 1
			var low := lit * 0.8; low.a = 1
			vs.append(Vector3(a.x, 0, -a.y)); vs.append(Vector3(b.x, 0, -b.y)); vs.append(Vector3(b.x, h, -b.y)); vs.append(Vector3(a.x, h, -a.y))
			cs.append(low); cs.append(low); cs.append(lit); cs.append(lit)
			ix.append(k); ix.append(k + 2); ix.append(k + 1); ix.append(k); ix.append(k + 3); ix.append(k + 2)
		var tri := Geometry2D.triangulate_polygon(p)
		if tri.is_empty(): continue
		var r0 := vs.size()
		var rl := rc * (0.58 + 0.42 * sun.y); rl.a = 1
		for q in p: vs.append(Vector3(q.x, h, -q.y)); cs.append(rl)
		for k in range(0, tri.size(), 3): ix.append(r0 + tri[k]); ix.append(r0 + tri[k + 2]); ix.append(r0 + tri[k + 1])
	return [vs, cs, ix]


static func mesh_from(arr: Array, kind: String) -> ArrayMesh:
	var m := ArrayMesh.new()
	if arr[0].is_empty(): return m
	var a := []; a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = arr[0]
	match kind:
		"area":
			a[Mesh.ARRAY_COLOR] = arr[1]; a[Mesh.ARRAY_INDEX] = arr[2]
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		"line":
			a[Mesh.ARRAY_COLOR] = arr[1]; a[Mesh.ARRAY_CUSTOM0] = arr[2]; a[Mesh.ARRAY_INDEX] = arr[3]
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		"bld":
			a[Mesh.ARRAY_COLOR] = arr[1]; a[Mesh.ARRAY_INDEX] = arr[2]
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

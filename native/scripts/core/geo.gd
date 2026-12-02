class_name Geo
## Where a city is: lon/lat to metres east and north of the middle of its game area, polylines, the height grid.

var lon0: float
var lat0: float
var kx: float
var ky: float
var bbox: Array  # [W, S, E, N] in degrees


func _init(bbox_deg: Array) -> void:
	bbox = bbox_deg
	lon0 = (bbox[0] + bbox[2]) / 2.0
	lat0 = (bbox[1] + bbox[3]) / 2.0
	kx = cos(deg_to_rad(lat0)) * 111320.0
	ky = 110540.0


func xy(lon: float, lat: float) -> Vector2:
	return Vector2((lon - lon0) * kx, (lat - lat0) * ky)


func ll(p: Vector2) -> Vector2:
	return Vector2(p.x / kx + lon0, p.y / ky + lat0)


func box_m() -> Rect2:
	var a := xy(bbox[0], bbox[1])
	var b := xy(bbox[2], bbox[3])
	return Rect2(a, b - a)


## Google's encoded polyline (precision 5) straight into metres.
func decode(s: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	var i := 0
	var lat := 0
	var lon := 0
	var n := s.length()
	while i < n:
		for w in 2:
			var shift := 0
			var res := 0
			var b := 0
			while true:
				b = s.unicode_at(i) - 63
				i += 1
				res |= (b & 31) << shift
				shift += 5
				if b < 32: break
			var d := ~(res >> 1) if res & 1 else res >> 1
			if w == 0: lat += d
			else: lon += d
		out.append(xy(lon / 1e5, lat / 1e5))
	return out


static func path_len(pts: PackedVector2Array) -> float:
	var l := 0.0
	for i in range(1, pts.size()): l += pts[i - 1].distance_to(pts[i])
	return l


# ---------------------------------------------------------------- height grid (data/dem.bin + dem.json)
var dem: PackedInt32Array
var dem_nx := 0
var dem_ny := 0
var dem_box: Array = []
var dem_sea := -5


func load_dem(dir: String) -> bool:
	if not FileAccess.file_exists(dir + "/dem.json") or not FileAccess.file_exists(dir + "/dem.bin"): return false
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/dem.json"))
	var raw := FileAccess.get_file_as_bytes(dir + "/dem.bin")
	dem_nx = int(meta["nx"]); dem_ny = int(meta["ny"]); dem_box = meta["bbox"]; dem_sea = int(meta.get("sea", -5))
	dem = PackedInt32Array()
	dem.resize(dem_nx * dem_ny)
	for k in dem.size(): dem[k] = raw.decode_s16(k * 2)
	return true


func has_dem() -> bool:
	return dem_nx > 0


## Height in metres at a point in metres (bilinear); -5 at sea, NAN outside the grid.
func elev(p: Vector2) -> float:
	if dem_nx == 0: return NAN
	var g := ll(p)
	var fx: float = (g.x - dem_box[0]) / (dem_box[2] - dem_box[0]) * dem_nx - 0.5
	var fy: float = (dem_box[3] - g.y) / (dem_box[3] - dem_box[1]) * dem_ny - 0.5
	if fx < -0.5 or fy < -0.5 or fx > dem_nx - 0.5 or fy > dem_ny - 0.5: return NAN
	fx = clampf(fx, 0, dem_nx - 1.001); fy = clampf(fy, 0, dem_ny - 1.001)
	var x0 := int(fx); var y0 := int(fy); var tx := fx - x0; var ty := fy - y0
	var a := float(dem[y0 * dem_nx + x0]); var b := float(dem[y0 * dem_nx + x0 + 1])
	var c := float(dem[(y0 + 1) * dem_nx + x0]); var d := float(dem[(y0 + 1) * dem_nx + x0 + 1])
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)

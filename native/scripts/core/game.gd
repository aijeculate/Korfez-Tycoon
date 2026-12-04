extends Node
## The running game (autoload "Game"): the company, every city in the save, the clock, settings, saves.

signal city_changed(id: String)
signal game_started
signal saved(slot: String)
signal settings_changed
signal loading(on: bool)

const GAME_MIN_PER_SEC := 2.0
const SPEEDS := [1, 2, 4, 8]
const SAVE_DIR := "user://saves"
const SETTINGS_PATH := "user://settings.json"
const SAVE_KIND := "korfez-tycoon-save"

var company := Company.new()
var cities := {}            # id -> World, in the order they were started
var current := ""
var running := false
var started := false
var speed_idx := 0
var owed := 0.0
var slot := ""              # the manual slot this game was last saved to or loaded from
var play_seconds := 0.0
var settings := {
	"lang": "tr", "sound": true, "haptics": true, "quality": "high", "fps": 0, "pad_speed": 1.0, "ui_scale": 1.0,
	"autosave_min": 2, "labels": true, "edge_pan": true, "orientation": "auto",
}
var _autosave_at := 0.0
var _saved_key := ""
var _data_cache := {}
var busy := false            # a city is being read in the background
var pending := ""            # ...which one
var _data_lock := Mutex.new()


const FLAG := "user://running.flag"
var crashed_last := false    # the last session ended without the game closing itself: likely a crash


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	crashed_last = FileAccess.file_exists(FLAG)
	running_flag(true)
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	load_settings()


func world() -> World:
	return cities.get(current)


func city_count() -> int:
	return maxi(1, cities.size())


func city_dir(id: String) -> String:
	return "res://cities/" + id


func city_available(id: String) -> bool:
	return FileAccess.file_exists(city_dir(id) + "/world.json")


func _city_data(id: String) -> Dictionary:
	_data_lock.lock()
	if not _data_cache.has(id):
		_data_cache[id] = JSON.parse_string(FileAccess.get_file_as_string(city_dir(id) + "/world.json"))
	var d: Dictionary = _data_cache[id]
	_data_lock.unlock()
	return d


func _make_world(id: String, co: Company) -> World:
	var w := World.new(id, _city_data(id), co)
	w.geo.load_dem(city_dir(id))
	if w.geo.has_dem(): w.build_land_mask()
	return w


## Reads cities on a worker thread (a big city takes a few seconds), then hands them over on the main thread.
## saves: id -> saved state to restore while still off the main thread.
func _build(ids: Array, co: Company, saves: Dictionary, then: Callable) -> void:
	busy = true; pending = ids[0] if ids.size() else ""; loading.emit(true)
	WorkerThreadPool.add_task(func():
		var made := {}
		for id in ids:
			var w := _make_world(id, co)
			if saves.has(id):
				var money := co.money; w.restore(saves[id]); co.money = money
			made[id] = w
		_built.call_deferred(made, then))


func _built(made: Dictionary, then: Callable) -> void:
	busy = false; loading.emit(false); then.call(made)


# ---------------------------------------------------------------- starting, switching
func new_game(id: String) -> void:
	if busy: return
	var co := Company.new()
	_build([id], co, {}, func(made):
		company = co; cities = made; slot = ""; play_seconds = 0; _saved_key = ""
		cities[id].charges_interest = true; current = id
		started = true; running = true; speed_idx = 0
		game_started.emit(); city_changed.emit(id))


## Open another city in the same company. Its clock starts at the company's time, so every city shares one calendar.
func open_city(id: String) -> void:
	if cities.has(id): current = id; city_changed.emit(id); return
	if busy: return
	_build([id], company, {}, func(made):
		var w: World = made[id]
		var now: float = world().t if world() else w.t
		w.t = now; w.day_no = int(now / 1440); w.ev_next = now + 600; w.charges_interest = false
		w.opt = world().opt.duplicate() if world() else w.opt
		cities[id] = w; current = id
		city_changed.emit(id))


func _process(delta: float) -> void:
	if not started or not running or cities.is_empty(): return
	play_seconds += delta
	owed = minf(owed + minf(delta, 0.1) * SPEEDS[speed_idx] * GAME_MIN_PER_SEC, 6)
	var w := world(); var t0 := Time.get_ticks_usec(); var budget := 5000 if speed_idx < 2 else 7000   # a busy city runs a touch slower rather than stutter
	while owed > 0.01 and Time.get_ticks_usec() - t0 < budget:
		var h := minf(owed, 0.5); w.step(h); owed -= h
	# the other cities keep time with this one: a little every frame within a small time budget, not a big catch-up
	# every few frames (those were the hitches you could feel at high speed)
	var t1 := Time.get_ticks_usec()
	for id in cities:
		var o: World = cities[id]
		if o == w: continue
		while w.t - o.t > 0.25 and Time.get_ticks_usec() - t1 < 1500:
			o.step(minf(w.t - o.t, 2.0), true)
	_autosave_at += delta
	if _autosave_at > float(settings["autosave_min"]) * 60:
		_autosave_at = 0; save_to("auto")


func set_speed(i: int) -> void:
	speed_idx = clampi(i, 0, SPEEDS.size() - 1); running = true


# ---------------------------------------------------------------- saves
func snapshot() -> Dictionary:
	var c := {}
	for id in cities: c[id] = cities[id].serialize()
	var w := world()
	return {"kind": SAVE_KIND, "v": 1, "made": Time.get_datetime_string_from_system(), "company": company.serialize(), "current": current,
		"order": cities.keys(), "cities": c, "play": roundi(play_seconds), "day": w.day() if w else 1}


func save_to(name: String) -> bool:
	if not started: return false
	var snap := snapshot()
	if name == "auto":
		var k := "%s|%d|%d" % [world().t, world().log.size(), roundi(company.money)]
		if k == _saved_key: return true
		_saved_key = k
	else: slot = name
	var f := FileAccess.open(SAVE_DIR + "/" + _file(name), FileAccess.WRITE)
	if f == null: return false
	f.store_string(JSON.stringify(snap)); f.close()
	saved.emit(name)
	return true


func _file(name: String) -> String:
	return name.validate_filename() + ".json"


## Every save on this device, newest first: [{slot, made, day, cities, money}]
func list_saves() -> Array:
	var out: Array = []
	var d := DirAccess.open(SAVE_DIR)
	if d == null: return out
	for f in d.get_files():
		if not f.ends_with(".json"): continue
		var s = JSON.parse_string(FileAccess.get_file_as_string(SAVE_DIR + "/" + f))
		if not (s is Dictionary) or s.get("kind") != SAVE_KIND: continue
		out.append({"slot": f.get_basename(), "made": s.get("made", ""), "day": s.get("day", 1), "cities": s.get("order", []),
			"money": s.get("company", {}).get("money", 0), "current": s.get("current", "")})
	out.sort_custom(func(a, b): return a["made"] > b["made"])
	return out


func has_saves() -> bool:
	return not list_saves().is_empty()


func load_slot(name: String) -> bool:
	var s = JSON.parse_string(FileAccess.get_file_as_string(SAVE_DIR + "/" + _file(name)))
	if not (s is Dictionary): return false
	if load_snapshot(s):
		slot = "" if name == "auto" else name
		return true
	return false


func delete_slot(name: String) -> void:
	DirAccess.remove_absolute(SAVE_DIR + "/" + _file(name))


func load_snapshot(s: Dictionary) -> bool:
	if s.get("kind") != SAVE_KIND:
		# a save from the web version: one İzmir game
		if s.has("log") and s.has("money"):
			s = {"kind": SAVE_KIND, "company": {"money": s["money"], "loan": s.get("loan", 0)}, "current": "izmir", "order": ["izmir"], "cities": {"izmir": s}}
		else: return false
	if busy: return false
	var co := Company.new(); co.restore(s.get("company", {}))
	var ids: Array = []
	for id in s.get("order", s["cities"].keys()):
		if city_available(id) and s["cities"].has(id): ids.append(id)
	if ids.is_empty(): return false
	_build(ids, co, s["cities"], func(made):
		company = co; cities = {}
		for id in ids: cities[id] = made[id]; made[id].charges_interest = id == ids[0]
		current = s.get("current", "") if cities.has(s.get("current", "")) else ids[0]
		play_seconds = s.get("play", 0); _saved_key = ""
		started = true; running = true
		game_started.emit(); city_changed.emit(current))
	return true


func export_save(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null: return false
	f.store_string(JSON.stringify(snapshot(), "\t")); f.close()
	return true


func import_save(path: String) -> bool:
	var s = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (s is Dictionary): return false
	return load_snapshot(s)


# ---------------------------------------------------------------- crash reports
## Set while the game is in front; cleared when it closes or goes to the background, so a flag left behind at start-up
## means the last session crashed.
func running_flag(on: bool) -> void:
	if on:
		var f := FileAccess.open(FLAG, FileAccess.WRITE)
		if f: f.store_string(Time.get_datetime_string_from_system()); f.close()
	else: DirAccess.remove_absolute(FLAG)


## The log of an earlier session (Godot keeps the last few in user://logs), newest first; "" if there is none.
func last_log() -> String:
	var d := DirAccess.open("user://logs")
	if d == null: return ""
	var files: Array = Array(d.get_files()).filter(func(f): return f.ends_with(".log") and f != "godot.log")
	if files.is_empty(): return ""
	files.sort(); return "user://logs/" + files.back()


func export_log(path: String) -> bool:
	var src := last_log()
	if src == "": return false
	var out: String = "Körfez Tycoon " + ProjectSettings.get_setting("application/config/version", "") + " · " + OS.get_name() + " " + OS.get_model_name() + "\n"
	out += "crashed last time: " + str(crashed_last) + "\n"
	var exit := CrashReport.saved()
	if crashed_last and exit != "": out += "\n---- how it ended (Android) ----\n" + exit
	out += "\n" + FileAccess.get_file_as_string(src)
	var cur := FileAccess.get_file_as_string("user://logs/godot.log")
	out += "\n\n---- this session ----\n" + cur
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null: return false
	f.store_string(out); f.close()
	return true


# ---------------------------------------------------------------- settings
func load_settings() -> void:
	if FileAccess.file_exists(SETTINGS_PATH):
		var s = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
		if s is Dictionary: settings.merge(s, true)


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(settings)); f.close()
	settings_changed.emit()


func set_setting(k: String, v) -> void:
	settings[k] = v; save_settings()


func export_settings(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null: return false
	f.store_string(JSON.stringify({"kind": "korfez-tycoon-settings", "settings": settings}, "\t")); f.close()
	return true


func import_settings(path: String) -> bool:
	var s = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (s is Dictionary) or s.get("kind") != "korfez-tycoon-settings": return false
	settings.merge(s["settings"], true); save_settings()
	return true

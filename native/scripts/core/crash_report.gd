class_name CrashReport
## Why the game last stopped, as Android itself recorded it: a native crash (with the crashing thread's backtrace,
## read from the system's tombstone), running out of memory, a freeze, or the player closing it. Godot's own log
## stops at the moment of a native crash, so this is the only way to see where it happened.
##
## Read once, after a session that ended without the game closing itself. A lock file guards it: if reading ever
## took the game down, it is never tried again.

const OUT := "user://last_exit.txt"
const LOCK := "user://last_exit.lock"
const REASONS := ["unknown", "exited by itself", "killed by a signal", "low memory", "Java crash", "native crash",
	"not responding (ANR)", "failed to start", "permission change", "too many resources", "user requested",
	"user stopped", "dependency died", "other", "frozen", "package state change", "package updated"]


## Reads the last exits and writes them to OUT (and the log). Returns the text, "" when there is nothing to say.
static func collect() -> String:
	if OS.get_name() != "Android": return ""
	if FileAccess.file_exists(LOCK): return ""   # an earlier attempt never finished: leave it alone for good
	var lf := FileAccess.open(LOCK, FileAccess.WRITE)
	if lf == null: return ""
	lf.store_string("1"); lf.close()
	var text := _read()
	DirAccess.remove_absolute(LOCK)
	if text != "":
		var f := FileAccess.open(OUT, FileAccess.WRITE)
		if f: f.store_string(text); f.close()
		print("---- how the last session ended (Android) ----\n" + text)
	return text


static func saved() -> String:
	return FileAccess.get_file_as_string(OUT) if FileAccess.file_exists(OUT) else ""


static func _read() -> String:
	if not Engine.has_singleton("AndroidRuntime"): return ""
	var rt = Engine.get_singleton("AndroidRuntime")
	var act = rt.getActivity()
	if act == null: return ""
	var am = act.getSystemService("activity")
	if am == null: return ""
	var list = am.getHistoricalProcessExitReasons(act.getPackageName(), 0, 3)
	if list == null: return ""
	var out := ""
	var n: int = list.size()
	for i in mini(n, 2):
		var e = list.get(i)
		if e == null: continue
		var reason: int = e.getReason()
		var when := Time.get_datetime_string_from_unix_time(int(e.getTimestamp() / 1000), true)
		out += "exit %d: %s (%d), status %d, at %s UTC\n" % [i, REASONS[reason] if reason < REASONS.size() else "?", reason, e.getStatus(), when]
		var desc = e.getDescription()
		if desc != null and str(desc) != "": out += "  " + str(desc) + "\n"
		out += "  memory: pss %d MB, rss %d MB\n" % [int(e.getPss() / 1024), int(e.getRss() / 1024)]
		if reason == 5 or reason == 6:
			var st = e.getTraceInputStream()
			if st != null:
				var raw = st.readAllBytes()
				st.close()
				if raw is PackedByteArray and raw.size() > 0:
					out += (tombstone(raw) if reason == 5 else _anr(raw.get_string_from_utf8())) + "\n"
	return out


## The main thread of a "not responding" dump.
static func _anr(t: String) -> String:
	var at := t.find("\"main\"")
	if at < 0: return t.substr(0, 3000)
	var end := t.find("\n\n", at)
	return t.substr(at, (end - at) if end > 0 else 3000)


# ---------------------------------------------------------------- the tombstone (a protobuf message)
## Turns Android's tombstone into the usual text form, crashing thread first, that ndk-stack can symbolize.
static func tombstone(b: PackedByteArray) -> String:
	var top := _fields(b)
	var pid := 0; var tid := 0; var fp := ""; var abort := ""; var cmd: Array = []
	var sig := {}; var threads := {}
	for f in top:
		match f[0]:
			2: fp = (f[1] as PackedByteArray).get_string_from_utf8()
			5: pid = f[1]
			6: tid = f[1]
			9: cmd.append((f[1] as PackedByteArray).get_string_from_utf8())
			10:
				for g in _fields(f[1]): sig[g[0]] = g[1]
			14: abort = (f[1] as PackedByteArray).get_string_from_utf8()
			16:
				var key := 0; var val := PackedByteArray()
				for g in _fields(f[1]):
					if g[0] == 1: key = g[1]
					elif g[0] == 2: val = g[1]
				threads[key] = val
	var s := "*** *** *** *** *** *** *** *** *** *** *** *** *** *** *** ***\n"
	s += "Build fingerprint: '%s'\n" % fp
	s += "pid: %d, tid: %d  >>> %s <<<\n" % [pid, tid, " ".join(cmd)]
	if not sig.is_empty():
		s += "signal %d (%s), code %d (%s), fault addr 0x%x\n" % [sig.get(1, 0), _str(sig.get(2)), sig.get(3, 0), _str(sig.get(4)), sig.get(9, 0)]
	if abort != "": s += "Abort message: '%s'\n" % abort
	var order: Array = [tid]
	if pid != tid: order.append(pid)
	for t in order:
		if threads.has(t): s += _thread(threads[t], t == tid)
	return s


static func _thread(b: PackedByteArray, crashed: bool) -> String:
	var name := ""; var frames: Array = []
	for f in _fields(b):
		if f[0] == 2: name = (f[1] as PackedByteArray).get_string_from_utf8()
		elif f[0] == 4: frames.append(f[1])
	var s := "\n%s thread \"%s\"\nbacktrace:\n" % ["crashing" if crashed else "main", name]
	for i in mini(frames.size(), 40):
		var fr := {}
		for g in _fields(frames[i]): fr[g[0]] = g[1]
		var fn := _str(fr.get(4))
		var line := "      #%02d pc %016x  %s" % [i, fr.get(1, 0), _str(fr.get(6))]
		if fn != "": line += " (%s+%d)" % [fn, fr.get(5, 0)]
		var bid := _str(fr.get(8))
		if bid != "": line += " (BuildId: %s)" % bid
		s += line + "\n"
	return s


static func _str(v) -> String:
	return (v as PackedByteArray).get_string_from_utf8() if v is PackedByteArray else ""


## Field number and value of every field in one message: numbers for varints and fixed sizes, bytes otherwise.
static func _fields(b: PackedByteArray) -> Array:
	var out: Array = []; var i := 0
	while i < b.size():
		var r := _varint(b, i); i = r[1]
		var field: int = r[0] >> 3; var wire: int = r[0] & 7
		if wire == 0:
			r = _varint(b, i); out.append([field, r[0]]); i = r[1]
		elif wire == 1:
			if i + 8 > b.size(): break
			out.append([field, b.decode_u64(i)]); i += 8
		elif wire == 2:
			r = _varint(b, i); var n: int = r[0]; i = r[1]
			if n < 0 or i + n > b.size(): break
			out.append([field, b.slice(i, i + n)]); i += n
		elif wire == 5:
			if i + 4 > b.size(): break
			out.append([field, b.decode_u32(i)]); i += 4
		else: break
	return out


static func _varint(b: PackedByteArray, i: int) -> Array:
	var v := 0; var shift := 0
	while i < b.size() and shift < 64:
		var c: int = b[i]; i += 1
		v |= (c & 0x7f) << shift; shift += 7
		if c < 0x80: break
	return [v, i]

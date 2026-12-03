class_name Sfx
## Small sound cues made at start-up from sine tones (no sound files): clicks, building, a line opening, money.

const RATE := 22050
# name -> list of [frequency Hz, seconds, volume]
const CUES := {
	"tick": [[1400, 0.022, 0.25]], "draft": [[880, 0.05, 0.3]], "build": [[523, 0.06, 0.35], [784, 0.09, 0.35]],
	"line": [[523, 0.07, 0.35], [659, 0.07, 0.35], [784, 0.14, 0.35]], "vehicle": [[392, 0.06, 0.35], [523, 0.08, 0.3]],
	"removed": [[523, 0.06, 0.3], [349, 0.1, 0.3]], "error": [[196, 0.09, 0.35], [175, 0.12, 0.35]],
	"money": [[988, 0.05, 0.3], [1319, 0.1, 0.3]], "won": [[523, 0.08, 0.35], [659, 0.08, 0.35], [784, 0.08, 0.35], [1047, 0.2, 0.35]],
	"event": [[784, 0.1, 0.3], [988, 0.18, 0.25]], "crowd": [[659, 0.08, 0.3], [784, 0.08, 0.3], [988, 0.22, 0.28]],
	"storm": [[147, 0.22, 0.35], [110, 0.4, 0.3]], "day": [[659, 0.12, 0.18], [988, 0.2, 0.14]], "menu": [[659, 0.04, 0.22], [880, 0.06, 0.2]],
}
static var _streams := {}
static var _players: Array = []
static var _next := 0


static func _make(notes: Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	for n in notes:
		var f: float = n[0]; var dur: float = n[1]; var vol: float = n[2]; var count := int(dur * RATE)
		for i in count:
			var t := float(i) / RATE
			var env := minf(1.0, t / 0.004) * pow(1.0 - float(i) / count, 1.6)
			var v := sin(TAU * f * t) * 0.75 + sin(TAU * f * 2 * t) * 0.18
			var s := int(clampf(v * env * vol, -1, 1) * 32000)
			data.append(s & 0xff); data.append((s >> 8) & 0xff)
	for i in 128: data.append(0)   # silent tail: Godot's WAV player reads one sample past where it stops
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = RATE; w.stereo = false; w.data = data
	return w


static func play(name: String) -> void:
	if not Game.settings.get("sound", true) or not CUES.has(name): return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null: return
	if _players.is_empty():
		for i in 6:
			var p := AudioStreamPlayer.new(); p.bus = "Master"; tree.root.add_child.call_deferred(p); _players.append(p)
		return
	if not _streams.has(name): _streams[name] = _make(CUES[name])
	var p: AudioStreamPlayer = _players[_next % _players.size()]; _next += 1
	if not p.is_inside_tree(): return
	p.stream = _streams[name]; p.volume_db = -6; p.play()

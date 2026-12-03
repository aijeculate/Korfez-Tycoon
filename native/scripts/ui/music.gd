class_name Music
extends AudioStreamPlayer
## Quiet background music, made once at start-up on a worker thread: slow pad chords in A minor with a soft
## bell melody, about 40 seconds, looped. No music files in the game, and almost no work while it plays.

const RATE := 22050
const BAR := 5.0    # seconds per chord
const PAD := 64     # silent samples after the end, so the player never reads outside the sound


func _ready() -> void:
	bus = "Master"; volume_db = -17
	Game.settings_changed.connect(_apply)
	WorkerThreadPool.add_task(func(): _made.call_deferred(_make()))


func _made(s: AudioStreamWAV) -> void:
	stream = s; _apply()


func _apply() -> void:
	if stream == null: return
	var on: bool = Game.settings.get("music", true)
	if on and not playing: play()
	elif not on and playing: stop()


static func _make() -> AudioStreamWAV:
	# Am, F, C, G, Am, Dm, F, E: frequencies of each chord's notes
	var chords := [[220.0, 261.63, 329.63], [174.61, 220.0, 261.63], [196.0, 261.63, 329.63], [196.0, 246.94, 293.66],
		[220.0, 261.63, 329.63], [146.83, 220.0, 293.66], [174.61, 220.0, 261.63], [164.81, 207.65, 246.94]]
	var melody := [659.25, 0.0, 523.25, 587.33, 0.0, 493.88, 523.25, 0.0, 440.0, 0.0, 523.25, 493.88, 0.0, 440.0, 392.0, 0.0]
	var n := int(chords.size() * BAR * RATE)
	var data := PackedByteArray(); data.resize((n + PAD) * 2)   # the tail stays silent: see loop_end below
	for i in n:
		var t := float(i) / RATE
		var ci := int(t / BAR); var tb := fmod(t, BAR)
		var env := minf(1.0, tb / 1.6) * minf(1.0, (BAR - tb) / 1.4)
		var v := 0.0
		for f in chords[ci]: v += sin(TAU * f * 0.5 * t) * 0.16 + sin(TAU * f * t * 1.003) * 0.07
		v *= env
		var mi := int(t / (BAR / 2)) % melody.size(); var mf: float = melody[mi]
		if mf > 0:
			var tm := fmod(t, BAR / 2)
			v += sin(TAU * mf * t) * 0.09 * exp(-tm * 1.6) + sin(TAU * mf * 2 * t) * 0.025 * exp(-tm * 3.0)
		var s := int(clampf(v, -1, 1) * 30000)
		data.encode_s16(i * 2, s)
	for i in range(n, n + PAD): data.encode_s16(i * 2, 0)
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = RATE; w.stereo = false; w.data = data
	# loop_end is the last sample Godot plays, and it reads that sample too: loop_end = n read one sample past the
	# data, which crashed the game on the phone whenever the music came round (SIGSEGV in decode_samples, on
	# Android's audio thread). So: the last real sample, with silent padding after it all the same.
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD; w.loop_begin = 0; w.loop_end = n - 1
	return w

class_name Pad
extends Control
## Playing with a controller: a cursor on screen (left stick), A taps, B goes back, the right stick moves the map,
## triggers zoom, R3 slows the cursor right down for precise work, X pauses, Y changes speed. Appears only when a
## controller is in use and hides again when the screen is touched or the mouse moves.

var main: Node
var pos := Vector2(200, 200)
var active := false
var _fine := false
var _held_a := false
var _hint_t := 0.0
var _dev := 0          # the controller last used


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT); mouse_filter = Control.MOUSE_FILTER_IGNORE
	pos = get_viewport_rect().size / 2


func _input(e: InputEvent) -> void:
	if e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf(e.axis_value) > 0.3):
		_dev = e.device
		if not active: active = true; pos = get_viewport_rect().size / 2; queue_redraw()
	elif e is InputEventScreenTouch or (e is InputEventMouseMotion and not e.has_meta("pad")):
		if active and not e.has_meta("pad"): active = false; queue_redraw()
	if not active or not (e is InputEventJoypadButton): return
	var b: int = e.button_index
	if e.pressed:
		match b:
			JOY_BUTTON_A: _click(true)
			JOY_BUTTON_B: main.back()
			JOY_BUTTON_X:
				if Game.started:
					main.hud._toggle_pause()
			JOY_BUTTON_Y:
				if Game.started:
					main.hud._cycle_speed()
			JOY_BUTTON_START:
				if Game.started and not main.menu.visible:
					main.menu.open_pause()
			JOY_BUTTON_RIGHT_STICK: _fine = not _fine; queue_redraw()
			JOY_BUTTON_LEFT_SHOULDER: _cycle_tool(-1)
			JOY_BUTTON_RIGHT_SHOULDER: _cycle_tool(1)
			JOY_BUTTON_BACK:
				if Game.started:
					main.hud.mode = "people" if main.hud.mode == "build" else "build"; main.hud.set_tool(""); main.hud._fill_tools()
	elif b == JOY_BUTTON_A: _click(false)


func _cycle_tool(d: int) -> void:
	if not Game.started or main.menu.visible: return
	var h: Hud = main.hud; var list: Array = [""] + Hud.TOOLS[h.mode]
	var i := (list.find(h.tool) + d + list.size()) % list.size(); h.set_tool(list[i])


## The cursor lives in the interface's (scaled) coordinates; events fed to Input are in window pixels, so convert,
## or on a phone, where the interface is scaled up, every click lands far from the cursor.
func _win(p: Vector2) -> Vector2:
	var vis := get_viewport().get_visible_rect().size
	if vis.x < 1: return p
	return p * Vector2(DisplayServer.window_get_size()) / vis


## Clicks go straight to the game screen in its own coordinates (Input.parse_input_event converted window pixels
## twice on a scaled interface, which put every click far from the cursor on phones).
func _click(down: bool) -> void:
	var m := InputEventMouseButton.new(); m.button_index = MOUSE_BUTTON_LEFT; m.pressed = down; m.position = pos; m.global_position = pos
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0; m.set_meta("pad", true)
	get_viewport().push_input(m, true)


func _process(delta: float) -> void:
	if not active: return
	var dev := _dev
	var l := Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y))
	var r := Vector2(Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X), Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y))
	var lt := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT); var rt := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT)
	var mag := l.length()
	if mag > 0.15:
		var sp: float = (190.0 + 860.0 * mag * mag) * float(Game.settings.get("pad_speed", 1.0)) * (0.25 if _fine else 1.0)
		var over := get_viewport().gui_get_hovered_control() != null and not (get_viewport().gui_get_hovered_control() is Hud)
		if over: sp *= 0.6
		var before := pos
		pos += l.normalized() * (mag - 0.15) / 0.85 * sp * delta
		var vs := get_viewport_rect().size; pos = pos.clamp(Vector2.ZERO, vs)
		var mv := InputEventMouseMotion.new(); mv.position = pos; mv.global_position = pos; mv.set_meta("pad", true)
		mv.relative = pos - before
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT if Input.is_joy_button_pressed(dev, JOY_BUTTON_A) else 0
		get_viewport().push_input(mv, true)
		# at the edge of the screen the map scrolls
		if Game.settings.get("edge_pan", true) and not main.menu.visible:
			var edge := Vector2.ZERO; var mgn := 24.0
			if pos.x < mgn: edge.x = 1
			elif pos.x > vs.x - mgn: edge.x = -1
			if pos.y < mgn: edge.y = 1
			elif pos.y > vs.y - mgn: edge.y = -1
			if edge != Vector2.ZERO: main.map._pan_screen(edge * 900 * delta)
		queue_redraw()
	if r.length() > 0.2 and not main.menu.visible: main.map._pan_screen(-r * 1100 * delta)
	if lt > 0.1 or rt > 0.1: main.map.zoom_at(pos, pow(1.0 + 1.6 * delta, lt - rt))


func _draw() -> void:
	if not active: return
	var c := UI.AMBER
	draw_circle(pos, 13 if not _fine else 8, Color(0, 0, 0, 0.35))
	draw_arc(pos, 11 if not _fine else 7, 0, TAU, 32, c, 2.5, true)
	draw_circle(pos, 2.5, c)
	if _fine:
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]: draw_line(pos + d * 10, pos + d * 18, c, 2)

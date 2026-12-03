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
	# The controller drives the cursor, not Godot's menu focus: without this the left stick also stepped through the
	# buttons and A pressed whichever one had focus as well as the one under the cursor.
	for a in InputMap.get_actions():
		if not String(a).begins_with("ui_"): continue
		for ev in InputMap.action_get_events(a):
			if ev is InputEventJoypadMotion or ev is InputEventJoypadButton: InputMap.action_erase_event(a, ev)


# ---------------------------------------------------------------- which axis is which
## Godot knows the standard layout only for controllers in its database. For any other one Android hands the axes
## over in its own order, which on many pads puts the right stick's up/down where a trigger should be (the map then
## only wiggled). So it is worked out from use: stick axes go negative, triggers never do.
var _seen := {}   # raw axis -> lowest value seen


func _stick_axes() -> Array:
	var out: Array = []
	for a in range(2, 10):
		if _seen.get(a, 0.0) < -0.35: out.append(a)
	return out


func right_stick() -> Vector2:
	if Input.is_joy_known(_dev): return Vector2(Input.get_joy_axis(_dev, JOY_AXIS_RIGHT_X), Input.get_joy_axis(_dev, JOY_AXIS_RIGHT_Y))
	var st := _stick_axes()
	var ax: int = st[0] if st.size() > 0 else JOY_AXIS_RIGHT_X
	var ay: int = st[1] if st.size() > 1 else JOY_AXIS_RIGHT_Y
	if st.size() == 1 and ax == JOY_AXIS_RIGHT_Y: ax = JOY_AXIS_RIGHT_X   # only the up/down axis learnt so far
	return Vector2(Input.get_joy_axis(_dev, ax), Input.get_joy_axis(_dev, ay))


## Left and right trigger, 0..1.
func triggers() -> Vector2:
	if Input.is_joy_known(_dev): return Vector2(Input.get_joy_axis(_dev, JOY_AXIS_TRIGGER_LEFT), Input.get_joy_axis(_dev, JOY_AXIS_TRIGGER_RIGHT))
	var st := _stick_axes(); var tr: Array = []
	for a in range(2, 10):
		if not st.has(a) and _seen.has(a): tr.append(a)
	if st.size() < 2: return Vector2.ZERO   # until both stick axes are known, a stick pushed one way looks like a trigger
	var l: float = Input.get_joy_axis(_dev, tr[0]) if tr.size() > 0 else 0.0
	var r: float = Input.get_joy_axis(_dev, tr[1]) if tr.size() > 1 else 0.0
	return Vector2(maxf(0, l), maxf(0, r))


func _input(e: InputEvent) -> void:
	if e is InputEventJoypadMotion and e.axis >= 2: _seen[e.axis] = minf(_seen.get(e.axis, 0.0), e.axis_value)
	if e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf(e.axis_value) > 0.3):
		if e.device != _dev: _seen = {}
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
					main.hud.flip_mode()
	elif b == JOY_BUTTON_A: _click(false)


func _scroller(c: Control) -> ScrollContainer:
	while c:
		if c is ScrollContainer and c.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED: return c
		c = c.get_parent_control()
	return null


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
	var r := right_stick(); var tg := triggers(); var lt := tg.x; var rt := tg.y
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
	if r.length() > 0.2:   # over a panel or menu it scrolls that; elsewhere the map follows, faster the further it's pushed
		var k := (r.length() - 0.2) / 0.8
		var sc := _scroller(get_viewport().gui_get_hovered_control())
		if sc: sc.scroll_vertical += int(r.y * k * 1400 * delta)
		elif not main.menu.visible: main.map._pan_screen(-r.normalized() * k * k * 1400 * delta * float(Game.settings.get("pad_speed", 1.0)))
	if lt > 0.1 or rt > 0.1: main.map.zoom_at(pos, pow(1.0 + 1.6 * delta, lt - rt))


func _draw() -> void:
	if not active: return
	var c := UI.AMBER
	draw_circle(pos, 13 if not _fine else 8, Color(0, 0, 0, 0.35))
	draw_arc(pos, 11 if not _fine else 7, 0, TAU, 32, c, 2.5, true)
	draw_circle(pos, 2.5, c)
	if _fine:
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]: draw_line(pos + d * 10, pos + d * 18, c, 2)

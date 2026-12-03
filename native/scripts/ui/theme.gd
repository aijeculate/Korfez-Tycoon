class_name UI
## The look: dark boards like the destination signs on city buses, amber dot-matrix numbers, Overpass for words.
## Shared by the game screen and the menus so everything matches the top bar.

const BOARD := Color("#0b0b0c")
const PAPER := Color("#141518")
const INK := Color("#e9edf1")
const INK2 := Color("#a7adb5")
const RULE := Color("#2b2b2e")
const PRESS := Color("#1f2125")
const AMBER := Color("#ffb020")
const AMBER_INK := Color("#0b0b0c")
const WARN := Color("#f08a4b")
const BAD := Color("#ff8a80")
const GOOD := Color("#7fd49b")

static var sans: Font
static var sans_bold: Font
static var sans_black: Font
static var sans_light: Font
static var dots: Font
static var theme: Theme


static func fonts() -> void:
	if sans: return
	var ov: FontFile = load("res://fonts/overpass.woff2")
	var ox: FontFile = load("res://fonts/overpass-ext.woff2")
	ov.fallbacks = [ox]
	sans = _weight(ov, 400); sans_bold = _weight(ov, 700); sans_black = _weight(ov, 800); sans_light = _weight(ov, 300)
	var d: FontFile = load("res://fonts/doto.woff2")
	var dx: FontFile = load("res://fonts/doto-ext.woff2")
	d.fallbacks = [dx, ov]
	dots = d


static func _weight(f: FontFile, w: int) -> FontVariation:
	var v := FontVariation.new(); v.base_font = f; v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): w}
	return v


## How much bigger the interface is drawn on a monitor. Only the interface: the map, its labels and the 3D city stay
## at the screen's own resolution, and text and icons are drawn at this size (not stretched), so they stay sharp.
static var k := 1.0


static func decide_k() -> void:
	if OS.has_feature("mobile"): k = 1.0; return
	var sh := float(DisplayServer.screen_get_size(DisplayServer.window_get_current_screen()).y)
	if sh < 10: sh = 1080.0
	k = clampf(sh / 1080.0, 1.0, 2.4) * 1.12


static func s(v: float) -> float: return roundf(v * k)


static func fs(n: int) -> int: return roundi(n * k)


static func box(bg: Color, radius := 8, border := RULE, bw := 1, pad := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = bg; s.set_corner_radius_all(radius); s.border_color = border; s.set_border_width_all(bw)
	s.content_margin_left = pad; s.content_margin_right = pad; s.content_margin_top = pad * 0.6; s.content_margin_bottom = pad * 0.6
	s.anti_aliasing = true
	return s


static func build() -> Theme:
	if theme: return theme
	fonts()
	var t := Theme.new()
	t.default_font = sans; t.default_font_size = fs(15)
	for c in ["Label", "Button", "LineEdit", "CheckBox", "OptionButton", "RichTextLabel"]: t.set_color("font_color", c, INK)
	t.set_color("font_color", "Label", INK)
	# buttons: quiet by default, the board's press colour when touched, amber outline when focused (controller, keys)
	var plain := box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 12)
	var hover := box(PRESS, 8, Color(0, 0, 0, 0), 0, 12)
	t.set_stylebox("normal", "Button", plain); t.set_stylebox("hover", "Button", hover_or(plain, hover)); t.set_stylebox("pressed", "Button", box(PRESS.lightened(0.04), 8, Color(0, 0, 0, 0), 0, 12))
	# touch and the controller cursor never need a focus ring: it only lingered as a stray amber frame after a tap
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new()); t.set_stylebox("disabled", "Button", plain)
	t.set_color("font_color", "Button", INK); t.set_color("font_hover_color", "Button", INK); t.set_color("font_pressed_color", "Button", AMBER)
	t.set_color("font_focus_color", "Button", INK); t.set_color("font_disabled_color", "Button", Color(INK, 0.35))
	t.set_font("font", "Button", sans_bold); t.set_font_size("font_size", "Button", fs(15))
	t.set_constant("h_separation", "Button", 8)
	# a filled amber button for the main action
	t.set_type_variation("Primary", "Button")
	t.set_stylebox("normal", "Primary", box(AMBER, 8, AMBER, 0, 14)); t.set_stylebox("hover", "Primary", hover_or(box(AMBER, 8, AMBER, 0, 14), box(AMBER.lightened(0.08), 8, AMBER, 0, 14)))
	t.set_stylebox("pressed", "Primary", box(AMBER.darkened(0.1), 8, AMBER, 0, 14)); t.set_stylebox("disabled", "Primary", box(Color(AMBER, 0.35), 8, AMBER, 0, 14))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]: t.set_color(k, "Primary", AMBER_INK)
	# an outlined button for secondary actions
	t.set_type_variation("Plain", "Button")
	t.set_stylebox("normal", "Plain", box(Color(0, 0, 0, 0), 8, RULE, 1, 12)); t.set_stylebox("hover", "Plain", hover_or(box(Color(0, 0, 0, 0), 8, RULE, 1, 12), box(PRESS, 8, RULE, 1, 12)))
	t.set_stylebox("pressed", "Plain", box(PRESS.lightened(0.04), 8, RULE, 1, 12))
	t.set_type_variation("Danger", "Plain"); t.set_color("font_color", "Danger", BAD); t.set_color("font_hover_color", "Danger", BAD)
	# panels
	t.set_stylebox("panel", "PanelContainer", box(BOARD, 14, RULE, 1))
	t.set_type_variation("Paper", "PanelContainer"); t.set_stylebox("panel", "Paper", box(PAPER, 18, RULE, 1))
	t.set_type_variation("Row", "PanelContainer"); t.set_stylebox("panel", "Row", box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0))
	t.set_stylebox("panel", "Panel", box(BOARD, 8, RULE, 1))
	# text styles
	t.set_type_variation("Dots", "Label"); t.set_font("font", "Dots", dots); t.set_color("font_color", "Dots", AMBER); t.set_font_size("font_size", "Dots", fs(22))
	t.set_type_variation("Quiet", "Label"); t.set_color("font_color", "Quiet", INK2); t.set_font_size("font_size", "Quiet", fs(13))
	t.set_type_variation("Title", "Label"); t.set_font("font", "Title", sans_black); t.set_font_size("font_size", "Title", fs(19))
	t.set_type_variation("Head", "Label"); t.set_font("font", "Head", sans_bold); t.set_font_size("font_size", "Head", fs(13)); t.set_color("font_color", "Head", INK2)
	t.set_type_variation("Bold", "Label"); t.set_font("font", "Bold", sans_bold)
	# scrolling: a thin bar
	var grab := box(Color(1, 1, 1, 0.18), 3, Color(0, 0, 0, 0), 0); var track := box(Color(0, 0, 0, 0), 3, Color(0, 0, 0, 0), 0)
	for sb in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("grabber", sb, grab); t.set_stylebox("grabber_highlight", sb, grab); t.set_stylebox("grabber_pressed", sb, grab); t.set_stylebox("scroll", sb, track)
	t.set_stylebox("panel", "ScrollContainer", box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0))
	t.set_stylebox("normal", "LineEdit", box(PRESS, 8, RULE, 1, 12)); t.set_stylebox("focus", "LineEdit", box(PRESS, 8, AMBER, 2, 12))
	t.set_font("font", "LineEdit", dots); t.set_font_size("font_size", "LineEdit", fs(21)); t.set_color("font_color", "LineEdit", AMBER)
	t.set_color("caret_color", "LineEdit", AMBER); t.set_color("font_placeholder_color", "LineEdit", Color(INK2, 0.6))
	t.set_stylebox("panel", "TooltipPanel", box(BOARD, 6, RULE, 1, 8))
	t.set_color("font_color", "TooltipLabel", INK)
	theme = t
	return t


static func money(v: float) -> String:
	var n := absi(roundi(v)); var s := str(n); var out := ""
	while s.length() > 3: out = "." + s.right(3) + out; s = s.left(s.length() - 3)
	return ("−" if v < -0.5 else "") + "₺" + s + out


static func num(v: float) -> String:
	var s := money(v); return s.replace("₺", "")


## Buttons in a scrolling list hand the touch on to the list as well: a finger that moves scrolls it (and the button
## lets go of its press), instead of being kept by whichever button it landed on.
static func let_scroll(root: Node) -> void:
	for c in root.find_children("*", "BaseButton", true, false): (c as Control).mouse_filter = Control.MOUSE_FILTER_PASS


## Nothing in a panel may make it wider than its column: one-line text and buttons shorten with "…" instead of
## pushing the panel off the screen. Things in a wrapping row (HFlowContainer) keep their size, they wrap instead;
## so do the little figures in a grid, which are short anyway.
static func fit_width(root: Node) -> void:
	for c in root.find_children("*", "", true, false):
		if not (c is Button or c is Label): continue
		var p := c.get_parent(); var in_flow := false
		while p and p != root:
			if p is HFlowContainer or p is GridContainer: in_flow = true; break
			p = p.get_parent()
		if in_flow: continue
		if c is Button:
			c.clip_text = true; c.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		elif c.autowrap_mode == TextServer.AUTOWRAP_OFF:
			c.clip_text = true; c.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


## On a touch screen "hover" only means a finger passing by: buttons don't light up for it there.
static func hover_or(normal: StyleBox, hover: StyleBox) -> StyleBox:
	return normal if OS.has_feature("mobile") else hover


static func label(text: String, variation := "", size := 0) -> Label:
	var l := Label.new(); l.text = text
	if variation != "": l.theme_type_variation = variation
	if size > 0: l.add_theme_font_size_override("font_size", fs(size))
	return l


static func button(text: String, variation := "", icon := "") -> Button:
	var b := Button.new(); b.text = text
	if variation != "": b.theme_type_variation = variation
	b.focus_mode = Control.FOCUS_NONE; b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if icon != "": Icon.attach(b, icon)
	return b

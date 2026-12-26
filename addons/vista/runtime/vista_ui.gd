class_name VistaUi
extends RefCounted
## The look of Vista's in-game screens (loading screen, HUD, minimap, debug overlay):
## dark glass panels with rounded corners, Vista's jade accent and warm gold, and a
## painted evening landscape for the loading screen.

const ACCENT := Color(0.29, 0.80, 0.62)
const GOLD := Color(0.98, 0.76, 0.33)
const INK := Color(0.05, 0.07, 0.09)


## A dark, see-through rounded panel with a faint rim.
static func glass(radius := 10, alpha := 0.62, pad := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(INK, alpha)
	s.set_corner_radius_all(radius)
	s.border_color = Color(1, 1, 1, 0.09)
	s.set_border_width_all(1)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.7
	s.content_margin_bottom = pad * 0.8
	s.shadow_color = Color(0, 0, 0, 0.25)
	s.shadow_size = 6
	s.anti_aliasing = true
	return s


static func bar_styles(bar: ProgressBar, height := 10.0) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(int(height * 0.5))
	var fill := StyleBoxFlat.new()
	fill.bg_color = ACCENT
	fill.set_corner_radius_all(int(height * 0.5))
	fill.shadow_color = Color(ACCENT, 0.45)
	fill.shadow_size = 6
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	bar.custom_minimum_size.y = height


## A monospaced font for tables of numbers (from the system), or the default.
static func mono_font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["JetBrains Mono", "Cascadia Mono", "Consolas", "DejaVu Sans Mono", "Menlo", "Liberation Mono", "monospace"])
	return f


static func bold_font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Inter", "Segoe UI", "Helvetica Neue", "Arial", "DejaVu Sans", "sans-serif"])
	f.font_weight = 700
	return f


## A switch drawn into an icon (for tick boxes in the game's menus).
static func switch_icon(on: bool) -> ImageTexture:
	var w := 30
	var h := 16
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var track := ACCENT if on else Color(1, 1, 1, 0.22)
	var r := h * 0.5
	var kc := Vector2(w - r, r) if on else Vector2(r, r)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(Vector2(clampf(p.x, r, w - r), r)) - r
			var c := Color(track, track.a * clampf(0.5 - d, 0.0, 1.0))
			c = c.blend(Color(1, 1, 1, 0.95 * clampf(0.5 - (p.distance_to(kc) - (r - 2.5)), 0.0, 1.0)))
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _flat(bg: Color, border: Color, radius := 6, pad := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	return s


## A theme for menus over the game: glassy buttons, jade when on, switches for ticks.
static func menu_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 13
	t.set_stylebox("normal", "Button", _flat(Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.1)))
	t.set_stylebox("hover", "Button", _flat(Color(1, 1, 1, 0.13), Color(ACCENT, 0.6)))
	t.set_stylebox("pressed", "Button", _flat(Color(ACCENT, 0.45), ACCENT))
	t.set_stylebox("focus", "Button", _flat(Color(0, 0, 0, 0), Color(ACCENT, 0.5)))
	for st in ["normal", "hover", "pressed", "focus"]:
		t.set_stylebox(st, "OptionButton", t.get_stylebox(st, "Button"))
	for st in ["normal", "pressed", "hover", "hover_pressed", "focus"]:
		t.set_stylebox(st, "CheckBox", _flat(Color(1, 1, 1, 0.04) if st.begins_with("hover") else Color(0, 0, 0, 0), Color(0, 0, 0, 0), 6, 4))
	t.set_icon("checked", "CheckBox", switch_icon(true))
	t.set_icon("unchecked", "CheckBox", switch_icon(false))
	t.set_constant("h_separation", "CheckBox", 8)
	t.set_color("font_color", "Button", Color(1, 1, 1, 0.9))
	t.set_color("font_color", "CheckBox", Color(1, 1, 1, 0.85))
	t.set_color("font_pressed_color", "CheckBox", Color(1, 1, 1, 0.95))
	t.set_color("font_color", "Label", Color(1, 1, 1, 0.9))
	t.set_stylebox("panel", "PopupMenu", glass(8, 0.92, 6))
	return t

@tool
class_name VistaStyle
extends RefCounted
## The look of the Landscape dock: a theme built on the editor's own colours (so it
## suits dark and light editor themes) with Vista's jade accent, section cards, switch
## toggles, the banner and the preset cards.

const ACCENT := Color(0.29, 0.80, 0.62)
const ACCENT_2 := Color(0.98, 0.76, 0.33)
const VERSION := "0"
## The version number moves only for a major change, so the day of the build tells two
## builds of one version apart (in the dock and in the benchmark's report and history).
const BUILD := "2026-12-26"

static var base := Color(0.13, 0.15, 0.18)
static var dark := true


static func _pick_colours() -> void:
	var ei = Engine.get_singleton("EditorInterface")
	if ei:
		var th: Theme = ei.get_editor_theme()
		if th and th.has_color("base_color", "Editor"):
			base = th.get_color("base_color", "Editor")
	dark = base.get_luminance() < 0.5


static func card_bg() -> Color:
	return base.lightened(0.055) if dark else base.darkened(0.045)


static func text_muted() -> Color:
	return Color(1, 1, 1, 0.55) if dark else Color(0, 0, 0, 0.55)


static func box(bg: Color, radius := 6, border := Color(0, 0, 0, 0), bw := 0, pad := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = maxi(pad - 3, 2)
	s.content_margin_bottom = maxi(pad - 3, 2)
	s.anti_aliasing = true
	return s


## A section card: soft panel with a thin accent line on its left.
static func card() -> StyleBoxFlat:
	var s := box(card_bg(), 10, Color(1, 1, 1, 0.06 if dark else 0.0), 1, 11)
	s.border_color = Color(1, 1, 1, 0.055) if dark else Color(0, 0, 0, 0.08)
	s.content_margin_top = 9
	s.content_margin_bottom = 11
	s.shadow_color = Color(0, 0, 0, 0.3 if dark else 0.08)
	s.shadow_size = 6
	s.shadow_offset = Vector2(0, 2)
	return s


## A callout (tool hints): gold edge.
static func callout() -> StyleBoxFlat:
	var s := box(Color(ACCENT_2, 0.12), 6, Color(ACCENT_2, 0.9), 0, 8)
	s.border_width_left = 3
	return s


## The dock's theme: buttons, toggles, switches, tabs, fields and bars.
static func make_theme() -> Theme:
	_pick_colours()
	var t := Theme.new()
	var fg := Color(1, 1, 1, 0.9) if dark else Color(0.1, 0.1, 0.12)
	var btn := base.lightened(0.11) if dark else base.darkened(0.08)
	var btn_hover := btn.lightened(0.08) if dark else btn.darkened(0.06)
	# buttons (tool buttons light up in the accent when on)
	t.set_stylebox("normal", "Button", box(btn, 6, Color(1, 1, 1, 0.06 if dark else 0.0), 1, 9))
	t.set_stylebox("hover", "Button", box(btn_hover, 6, Color(ACCENT, 0.55), 1, 9))
	t.set_stylebox("pressed", "Button", box(ACCENT.darkened(0.25), 6, ACCENT, 1, 9))
	t.set_stylebox("hover_pressed", "Button", box(ACCENT.darkened(0.15), 6, ACCENT.lightened(0.2), 1, 9))
	t.set_stylebox("disabled", "Button", box(Color(btn, 0.5), 6, Color(0, 0, 0, 0), 0, 9))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 6, Color(ACCENT, 0.7), 1, 9))
	t.set_color("font_color", "Button", fg)
	t.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	t.set_color("font_hover_pressed_color", "Button", Color(1, 1, 1))
	t.set_color("font_hover_color", "Button", fg)
	t.set_constant("h_separation", "Button", 6)
	# the option menus look like the buttons
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		t.set_stylebox(st, "OptionButton", t.get_stylebox(st if st != "pressed" else "hover", "Button"))
	t.set_stylebox("normal", "MenuButton", t.get_stylebox("normal", "Button"))
	# switches instead of tick boxes
	for st in ["normal", "pressed", "hover", "hover_pressed", "focus"]:
		t.set_stylebox(st, "CheckBox", box(Color(0, 0, 0, 0) if st != "hover" and st != "hover_pressed" else Color(1, 1, 1, 0.04), 6, Color(0, 0, 0, 0), 0, 4))
	t.set_icon("checked", "CheckBox", switch_icon(true))
	t.set_icon("unchecked", "CheckBox", switch_icon(false))
	t.set_icon("checked_disabled", "CheckBox", switch_icon(true, true))
	t.set_icon("unchecked_disabled", "CheckBox", switch_icon(false, true))
	t.set_constant("h_separation", "CheckBox", 8)
	# fields
	var field := base.darkened(0.25) if dark else base.lightened(0.6)
	t.set_stylebox("normal", "LineEdit", box(field, 6, Color(1, 1, 1, 0.06 if dark else 0.12), 1, 8))
	t.set_stylebox("focus", "LineEdit", box(Color(0, 0, 0, 0), 6, ACCENT, 1, 8))
	t.set_stylebox("panel", "ItemList", box(field, 6, Color(1, 1, 1, 0.05), 1, 4))
	t.set_stylebox("selected", "ItemList", box(Color(ACCENT, 0.35), 4))
	t.set_stylebox("selected_focus", "ItemList", box(Color(ACCENT, 0.45), 4))
	t.set_stylebox("hovered", "ItemList", box(Color(1, 1, 1, 0.06), 4))
	# progress
	t.set_stylebox("background", "ProgressBar", box(field, 4, Color(0, 0, 0, 0), 0, 0))
	var fill := box(ACCENT, 4, Color(0, 0, 0, 0), 0, 0)
	t.set_stylebox("fill", "ProgressBar", fill)
	# tabs: a pill under the chosen one
	var tab_sel := box(card_bg(), 6, ACCENT, 0, 8)
	tab_sel.border_width_bottom = 2
	tab_sel.corner_radius_bottom_left = 0
	tab_sel.corner_radius_bottom_right = 0
	t.set_stylebox("tab_selected", "TabContainer", tab_sel)
	t.set_stylebox("tab_unselected", "TabContainer", box(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 8))
	t.set_stylebox("tab_hovered", "TabContainer", box(Color(1, 1, 1, 0.05) if dark else Color(0, 0, 0, 0.05), 6, Color(0, 0, 0, 0), 0, 8))
	t.set_stylebox("tab_focus", "TabContainer", box(Color(0, 0, 0, 0), 6, Color(ACCENT, 0.5), 1, 8))
	t.set_stylebox("panel", "TabContainer", box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, 4))
	t.set_stylebox("tabbar_background", "TabContainer", box(Color(0, 0, 0, 0.12) if dark else Color(0, 0, 0, 0.04), 8, Color(0, 0, 0, 0), 0, 2))
	t.set_color("font_selected_color", "TabContainer", ACCENT.lightened(0.25) if dark else ACCENT.darkened(0.35))
	t.set_color("font_unselected_color", "TabContainer", text_muted())
	t.set_color("font_hovered_color", "TabContainer", fg)
	t.set_constant("icon_separation", "TabContainer", 4)
	t.set_stylebox("separator", "HSeparator", box(Color(1, 1, 1, 0.07) if dark else Color(0, 0, 0, 0.08), 0, Color(0, 0, 0, 0), 0, 0))
	t.set_constant("separation", "HSeparator", 10)
	return t


## A small switch drawn into an icon (on: jade with the knob right; off: grey, knob left).
static func switch_icon(on: bool, disabled := false) -> ImageTexture:
	var w := 30
	var h := 16
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var track := ACCENT if on else (Color(1, 1, 1, 0.22) if dark else Color(0, 0, 0, 0.22))
	if disabled:
		track.a *= 0.4
	var knob := Color(1, 1, 1, 0.95 if not disabled else 0.5)
	var r := h * 0.5
	var kc := Vector2(w - r, r) if on else Vector2(r, r)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			# the pill: distance to the segment between the two end centres
			var q := Vector2(clampf(p.x, r, w - r), r)
			var d := p.distance_to(q) - r
			var a := clampf(0.5 - d, 0.0, 1.0)
			var c := Color(track, track.a * a)
			var kd := p.distance_to(kc) - (r - 2.5)
			var ka := clampf(0.5 - kd, 0.0, 1.0)
			c = c.blend(Color(knob, knob.a * ka))
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


## An editor icon by name, or null.
static func icon(name: String) -> Texture2D:
	var ei = Engine.get_singleton("EditorInterface")
	if ei == null:
		return null
	var th: Theme = ei.get_editor_theme()
	if th and th.has_icon(name, "EditorIcons"):
		return th.get_icon(name, "EditorIcons")
	return null


static var _glyphs := {}


## An editor icon as a white silhouette (to be tinted), or null.
static func glyph(name: String) -> Texture2D:
	if _glyphs.has(name):
		return _glyphs[name]
	var src := icon(name)
	var out: Texture2D = null
	if src:
		var img := src.get_image()
		if img and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			img.convert(Image.FORMAT_RGBA8)
			for y in img.get_height():
				for x in img.get_width():
					var c := img.get_pixel(x, y)
					img.set_pixel(x, y, Color(1, 1, 1, c.a))
			out = ImageTexture.create_from_image(img)
	_glyphs[name] = out
	return out


static func bold_font() -> Font:
	var ei = Engine.get_singleton("EditorInterface")
	if ei:
		var th: Theme = ei.get_editor_theme()
		if th and th.has_font("bold", "EditorFonts"):
			return th.get_font("bold", "EditorFonts")
	return null


# ------------------------------------------------------------------ photographs
## Where the dock's photographs live: renders of the landscapes made with Vista itself.
## The folder has a .gdignore, so Godot does not import them and games never ship them.
const ART := "res://addons/vista/editor/art/"

static var _photos := {}
static var _mask: Shader


## A photograph from the art folder (or any image path), or null when there is none.
static func photo(path: String) -> Texture2D:
	if _photos.has(path):
		return _photos[path]
	var tex: Texture2D = null
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path) or FileAccess.file_exists(path):
		var img := Image.load_from_file(abs_path)
		if img and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	_photos[path] = tex
	return tex


static func forget_photo(path: String) -> void:
	_photos.erase(path)


## A material that cuts whatever its canvas item draws to a rounded rectangle of `size`.
static func rounded_mask(size: Vector2, radius: float) -> ShaderMaterial:
	if _mask == null:
		_mask = Shader.new()
		_mask.code = """
shader_type canvas_item;
uniform vec2 size = vec2(100.0, 60.0);
uniform float radius = 8.0;
varying vec2 lp;
void vertex() {
	lp = VERTEX;
}
void fragment() {
	vec2 h = size * 0.5;
	vec2 q = abs(lp - h) - (h - vec2(radius));
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	COLOR.a *= clamp(0.5 - d, 0.0, 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = _mask
	m.set_shader_parameter("size", size)
	m.set_shader_parameter("radius", radius)
	return m


## Draws `tex` into `r` of `ci` the way a photograph fills a frame: scaled to cover it,
## cropped at the sides (or top and bottom), `zoom` > 1 pushing in a little.
static func draw_cover(ci: CanvasItem, tex: Texture2D, r: Rect2, zoom := 1.0, focus := Vector2(0.5, 0.5), mod := Color(1, 1, 1)) -> void:
	var ts := tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0 or r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var s := maxf(r.size.x / ts.x, r.size.y / ts.y) * zoom
	var src_size := r.size / s
	var src_pos := (ts - src_size) * focus
	ci.draw_texture_rect_region(tex, r, Rect2(src_pos, src_size), mod)


## A vertical shade from `top` to `bottom` over `r`.
static func draw_fade(ci: CanvasItem, r: Rect2, top: Color, bottom: Color) -> void:
	ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([top, top, bottom, bottom]))


## A horizontal shade from `left` to `right` over `r`.
static func draw_fade_h(ci: CanvasItem, r: Rect2, left: Color, right: Color) -> void:
	ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([left, right, right, left]))


## Text with a soft dark shadow under it, so it reads on any photograph.
static func draw_text(ci: CanvasItem, f: Font, pos: Vector2, text: String, fs: int, col: Color, width := -1.0) -> void:
	for o in [Vector2(0, 1.5), Vector2(0.8, 1), Vector2(-0.8, 1)]:
		ci.draw_string(f, pos + o, text, HORIZONTAL_ALIGNMENT_LEFT, width, fs, Color(0, 0, 0, 0.42 * col.a))
	ci.draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, width, fs, col)


## A round badge with a tick in it.
static func draw_check(ci: CanvasItem, c: Vector2, r: float) -> void:
	ci.draw_circle(c, r + 1.5, Color(0, 0, 0, 0.35))
	ci.draw_circle(c, r, ACCENT)
	ci.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.45, 0.0), c + Vector2(-r * 0.1, r * 0.38), c + Vector2(r * 0.5, -r * 0.35)]),
		Color(0.04, 0.12, 0.09), 1.8, true)


static func _font() -> Font:
	var f := bold_font()
	return f if f != null else ThemeDB.fallback_font


# ------------------------------------------------------------------ the banner
## The top of the dock: a photograph of a Vista landscape at golden hour, darkened toward
## the left under the name, with the version in a small glass pill.
class Banner extends Control:
	var subtitle := "Landscapes for Godot"
	## Shorter while a landscape is being edited, to leave the room to the tabs.
	var compact := false:
		set(v):
			compact = v
			custom_minimum_size.y = 56.0 if v else 92.0
			queue_redraw()
			for c in get_children():
				(c as CanvasItem).queue_redraw()
	var _photo_layer: Control

	func _init() -> void:
		custom_minimum_size = Vector2(0, 92)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_photo_layer = Control.new()
		_photo_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_photo_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_photo_layer.draw.connect(_draw_photo)
		add_child(_photo_layer)
		var words := Control.new()
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		words.draw.connect(_draw_words.bind(words))
		add_child(words)
		resized.connect(func():
			_photo_layer.material = VistaStyle.rounded_mask(size, 9.0)
			_photo_layer.queue_redraw()
			words.queue_redraw())

	func _draw_photo() -> void:
		var ci := _photo_layer
		var r := Rect2(Vector2.ZERO, size)
		var tex := VistaStyle.photo(VistaStyle.ART + "banner.jpg")
		if tex:
			VistaStyle.draw_cover(ci, tex, r, 1.0, Vector2(0.5, 0.55))
		else:
			VistaStyle.draw_fade(ci, r, Color(0.1, 0.13, 0.18), Color(0.05, 0.06, 0.08))
		# darker toward the left (under the words) and along the bottom
		VistaStyle.draw_fade_h(ci, Rect2(0, 0, size.x * 0.75, size.y), Color(0, 0, 0, 0.62), Color(0, 0, 0, 0.0))
		VistaStyle.draw_fade(ci, Rect2(0, size.y * 0.45, size.x, size.y * 0.55), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.45))
		VistaStyle.draw_fade(ci, Rect2(0, 0, size.x, size.y * 0.3), Color(0, 0, 0, 0.18), Color(0, 0, 0, 0.0))

	func _draw_words(ci: Control) -> void:
		var f := VistaStyle._font()
		var f2 := ci.get_theme_default_font()
		if compact:
			VistaStyle.draw_text(ci, f, Vector2(14, size.y * 0.5 + 6.0), "Vista Landscapes", 17, Color(1, 1, 1, 0.98))
		else:
			var y := size.y * 0.5 + 4.0
			VistaStyle.draw_text(ci, f, Vector2(14, y), "Vista Landscapes", 20, Color(1, 1, 1, 0.98))
			VistaStyle.draw_text(ci, f2, Vector2(15, y + 19), subtitle, 12, Color(1.0, 0.93, 0.84, 0.86))
		# the version in a small glass pill, top right
		var vt := "v" + VistaStyle.VERSION
		var tw := f2.get_string_size(vt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var pill := Rect2(size.x - tw - 26.0, (size.y - 19.0) * 0.5 if compact else 9.0, tw + 16.0, 19.0)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.38)
		sb.set_corner_radius_all(10)
		sb.border_color = Color(1, 1, 1, 0.22)
		sb.set_border_width_all(1)
		sb.anti_aliasing = true
		ci.draw_style_box(sb, pill)
		ci.draw_string(f2, Vector2(pill.position.x + 8.0, pill.position.y + 14.0), vt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.92))
		# a fine rim and a thin jade line along the foot
		var rim := StyleBoxFlat.new()
		rim.draw_center = false
		rim.set_corner_radius_all(9)
		rim.border_color = Color(1, 1, 1, 0.1)
		rim.set_border_width_all(1)
		rim.anti_aliasing = true
		ci.draw_style_box(rim, Rect2(Vector2.ZERO, size))
		VistaStyle.draw_fade_h(ci, Rect2(14, size.y - 2.0, minf(size.x * 0.45, 160.0), 1.5), Color(VistaStyle.ACCENT, 0.9), Color(VistaStyle.ACCENT, 0.0))


# ------------------------------------------------------------------ preset cards
## A landscape to start from: a photograph of it (rendered with Vista), its name over a
## dark shade along the bottom, a jade ring and a tick when it is the chosen one.
class PresetCard extends Button:
	var preset := ""
	var title := ""
	var user := false
	## Set for your own saved landscapes (a snapshot taken when it was saved).
	var photo_path := ""
	var _photo_layer: Control
	var _words: Control

	func _init() -> void:
		toggle_mode = true
		custom_minimum_size = Vector2(84, 54)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		focus_mode = Control.FOCUS_NONE
		flat = true
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_photo_layer = Control.new()
		_photo_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_photo_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_photo_layer.draw.connect(_draw_photo)
		add_child(_photo_layer)
		_words = Control.new()
		_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_words.draw.connect(_draw_words)
		add_child(_words)
		toggled.connect(func(_on): _redraw())

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
			_redraw()
		elif what == NOTIFICATION_RESIZED:
			# photographs keep a 16:10 frame however wide the dock is
			var want := roundf(size.x * 0.62)
			if absf(custom_minimum_size.y - want) > 1.0:
				custom_minimum_size.y = want
			_photo_layer.material = VistaStyle.rounded_mask(size, 7.0)
			_redraw()

	func _redraw() -> void:
		queue_redraw()
		if _photo_layer:
			_photo_layer.queue_redraw()
			_words.queue_redraw()

	func _tex() -> Texture2D:
		if photo_path != "":
			return VistaStyle.photo(photo_path)
		return VistaStyle.photo(VistaStyle.ART + "presets/" + preset + ".jpg")

	func _draw_photo() -> void:
		var ci := _photo_layer
		var r := Rect2(Vector2.ZERO, size)
		var hover := is_hovered()
		var tex := _tex()
		if tex:
			var lift := 1.08 if hover else 1.0
			VistaStyle.draw_cover(ci, tex, r, 1.04 if hover else 1.0, Vector2(0.5, 0.5), Color(lift, lift, lift))
		else:
			# no photograph yet: a quiet dark plate with a star
			VistaStyle.draw_fade(ci, r, Color(0.16, 0.19, 0.22), Color(0.08, 0.09, 0.11))
			var star := VistaStyle.icon("Favorites")
			if star:
				ci.draw_texture(star, (size - star.get_size()) * 0.5 - Vector2(0, 6), Color(VistaStyle.ACCENT_2, 0.8))
		if not button_pressed and not hover:
			ci.draw_rect(r, Color(0, 0, 0, 0.16))
		VistaStyle.draw_fade(ci, Rect2(0, size.y * 0.42, size.x, size.y * 0.58), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.72))

	func _draw_words() -> void:
		var ci := _words
		var f := VistaStyle._font()
		var room := size.x - 12.0
		var fs := 12 if size.x >= 120.0 else 11
		var txt := title
		while fs > 9 and f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			fs -= 1
		while txt.length() > 3 and f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			txt = txt.substr(0, txt.length() - 2) + "…"
		VistaStyle.draw_text(ci, f, Vector2(7, size.y - 7), txt, fs, Color(1, 1, 1, 0.97))
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.set_corner_radius_all(7)
		ring.anti_aliasing = true
		if button_pressed:
			ring.set_border_width_all(2)
			ring.border_color = VistaStyle.ACCENT
			ring.shadow_color = Color(VistaStyle.ACCENT, 0.35)
			ring.shadow_size = 5
			ci.draw_style_box(ring, Rect2(Vector2.ZERO, size))
			VistaStyle.draw_check(ci, Vector2(size.x - 11.0, 11.0), 6.5)
		else:
			ring.set_border_width_all(1)
			ring.border_color = Color(VistaStyle.ACCENT, 0.7) if is_hovered() else Color(1, 1, 1, 0.1)
			ci.draw_style_box(ring, Rect2(Vector2.ZERO, size))

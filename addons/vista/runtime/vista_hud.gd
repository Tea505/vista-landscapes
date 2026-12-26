class_name VistaHud
extends CanvasLayer
## A light first-person HUD: a dot in the middle, a hint for what E does, and a compass along
## the top with the named places on it. Works with your own player too:
##     var hud := VistaHud.new(); hud.player = $Player; hud.camera = $Player/Camera3D
##     hud.source = $Landscape; add_child(hud)

## The node whose position and facing the compass uses.
var player: Node3D
var camera: Camera3D
## The landscape, world streamer or baked landscape (for places and harvesting hints).
var source: Node
var show_compass := true
var show_crosshair := true
## Set by your character: what E would do right now ("" for nothing).
var prompt := ""

var _view: Control
var _font: Font
var _bold: Font
var _chip: StyleBoxFlat
var _bar: StyleBoxFlat


func _ready() -> void:
	layer = 40
	_font = ThemeDB.fallback_font
	_bold = VistaUi.bold_font()
	_chip = VistaUi.glass(17, 0.5, 8)
	_chip.shadow_size = 4
	_bar = VistaUi.glass(15, 0.38, 6)
	_bar.shadow_size = 3
	_view = Control.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_view.draw.connect(_draw_hud)


func _process(_delta: float) -> void:
	_view.queue_redraw()


func _draw_hud() -> void:
	var vs := _view.get_viewport_rect().size
	var c := vs * 0.5
	if show_crosshair:
		_view.draw_circle(c, 2.6, Color(0, 0, 0, 0.45))
		_view.draw_circle(c, 1.6, Color(1, 1, 1, 0.85))
	if prompt != "":
		# a glass chip under the dot with a key cap for E
		var fs := 16
		var sz := _font.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var r := Rect2(c + Vector2(-(sz.x + 52) * 0.5, 34), Vector2(sz.x + 52, 34))
		_view.draw_style_box(_chip, r)
		var key := Rect2(r.position + Vector2(8, 6), Vector2(22, 22))
		var ks := StyleBoxFlat.new()
		ks.bg_color = Color(1, 1, 1, 0.92)
		ks.set_corner_radius_all(5)
		ks.shadow_color = Color(0, 0, 0, 0.35)
		ks.shadow_size = 2
		ks.shadow_offset = Vector2(0, 2)
		_view.draw_style_box(ks, key)
		_view.draw_string(_bold, key.position + Vector2(6, 16), "E", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, VistaUi.INK)
		_view.draw_string(_font, r.position + Vector2(40, 23), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95))
	if show_compass and player and is_instance_valid(player):
		_draw_compass(vs)


func _draw_compass(vs: Vector2) -> void:
	var w := minf(520.0, vs.x * 0.5)
	var x0 := vs.x * 0.5 - w * 0.5
	var y := 22.0
	_view.draw_style_box(_bar, Rect2(x0, y - 14, w, 30))
	var fwd: Vector3 = -(camera.global_basis.z if camera else player.global_basis.z)
	var heading := atan2(fwd.x, -fwd.z)  # 0 = north (-z), clockwise
	var span := deg_to_rad(110.0)
	for deg in range(0, 360, 15):
		var a := deg_to_rad(float(deg))
		var d := wrapf(a - heading, -PI, PI)
		if absf(d) > span * 0.5:
			continue
		var px := vs.x * 0.5 + d / span * w
		var label := ""
		match deg:
			0: label = "N"
			90: label = "E"
			180: label = "S"
			270: label = "W"
		if label != "":
			_view.draw_string(_bold, Vector2(px - 5, y + 6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, VistaUi.GOLD if label == "N" else Color(1, 1, 1, 0.92))
		else:
			_view.draw_line(Vector2(px, y - 6 if deg % 45 == 0 else y - 3), Vector2(px, y + 3), Color(1, 1, 1, 0.55), 1.0)
	_view.draw_colored_polygon(PackedVector2Array([Vector2(vs.x * 0.5 - 5, y - 14), Vector2(vs.x * 0.5 + 5, y - 14), Vector2(vs.x * 0.5, y - 7)]), VistaUi.ACCENT)
	if source == null or not is_instance_valid(source) or not source.has_method("get_places"):
		return
	var pp := player.global_position
	for pl in source.get_places():
		var wp: Vector3 = pl.position
		var to := Vector2(wp.x - pp.x, wp.z - pp.z)
		var dist := to.length()
		if dist < 1.0:
			continue
		var a := atan2(to.x, -to.y)
		var d := wrapf(a - heading, -PI, PI)
		var px := vs.x * 0.5 + clampf(d / span, -0.5, 0.5) * w
		var col: Color = VistaLandscape.PLACE_COLORS[clampi(int(pl.icon), 0, VistaLandscape.PLACE_COLORS.size() - 1)]
		var edge := absf(d) > span * 0.5
		_view.draw_colored_polygon(PackedVector2Array([Vector2(px, y + 16), Vector2(px - 5, y + 24), Vector2(px + 5, y + 24)]), col if not edge else Color(col, 0.5))
		if absf(d) < deg_to_rad(9.0):
			var t := "%s  ·  %d m" % [pl.name, int(dist)]
			var sz := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
			var lr := Rect2(Vector2(px - sz.x * 0.5 - 10, y + 27), Vector2(sz.x + 20, 22))
			_view.draw_style_box(_chip, lr)
			_view.draw_circle(Vector2(lr.position.x + 7, lr.position.y + 11), 3.0, col)
			_view.draw_string(_font, Vector2(px - sz.x * 0.5 + 2, y + 43), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.92))

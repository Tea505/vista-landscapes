class_name VistaMinimap
extends CanvasLayer
## A small map in the corner with the player's arrow. M switches between small, large and hidden.
## `source` must have minimap_info(world_position) -> {"image": Image, "center": Vector3, "size": float, "basis": Basis}.

var source: Node
var player: Node3D
var _view: Control
var _tex: ImageTexture
var _img: Image
var _mode := 0


func _ready() -> void:
	layer = 50
	_view = Control.new()
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_view.draw.connect(_draw_map)
	_layout()


func _layout() -> void:
	var s: float = [200.0, 420.0, 0.0][_mode]
	_view.visible = _mode != 2
	_view.size = Vector2(s, s)
	_view.position = Vector2(_view.get_viewport_rect().size.x - s - 16.0, 16.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_M:
		_mode = (_mode + 1) % 3
		_layout()


func _process(_delta: float) -> void:
	if _view.visible:
		_layout()
		_view.queue_redraw()


func _draw_map() -> void:
	if source == null or not is_instance_valid(source) or player == null or not is_instance_valid(player):
		return
	var info: Dictionary = source.minimap_info(player.global_position)
	if info.is_empty() or info.image == null:
		return
	if info.image != _img:
		_img = info.image
		_tex = ImageTexture.create_from_image(_img)
	var r := Rect2(Vector2.ZERO, _view.size)
	var frame := VistaUi.glass(10, 0.6, 6)
	_view.draw_style_box(frame, r.grow(6))
	var sz: float = info.size
	# (the part of the map that is shown: all of it, or a level's own square)
	var view: Rect2 = info.get("view", Rect2(-sz * 0.5, -sz * 0.5, sz, sz))
	var ts := Vector2(_tex.get_size())
	_view.draw_texture_rect_region(_tex, r, Rect2((view.position + Vector2(sz, sz) * 0.5) / sz * ts, view.size / sz * ts), Color(1, 1, 1, 0.94))
	_view.draw_rect(r, Color(1, 1, 1, 0.12), false, 1.0)
	var line: PackedVector2Array = info.get("outline", PackedVector2Array())
	if line.size() >= 2:
		var px := PackedVector2Array()
		px.resize(line.size())
		for q in line.size():
			px[q] = ((line[q] - view.position) / view.size * r.size).clamp(Vector2.ZERO, r.size)
		_view.draw_multiline(px, Color(VistaUi.GOLD, 0.85), 1.5)
	var basis_inv: Basis = (info.basis as Basis).inverse()
	var lp: Vector3 = basis_inv * (player.global_position - (info.center as Vector3))
	var p := (Vector2(lp.x, lp.z) - view.position) / view.size * r.size
	# named places
	if source.has_method("get_places"):
		for pl in source.get_places():
			var pv: Vector3 = basis_inv * ((pl.position as Vector3) - (info.center as Vector3))
			var q := (Vector2(pv.x, pv.z) - view.position) / view.size * r.size
			if not r.has_point(q):
				continue
			var col: Color = VistaLandscape.PLACE_COLORS[clampi(int(pl.icon), 0, VistaLandscape.PLACE_COLORS.size() - 1)]
			_view.draw_circle(q, 5.0, Color(0, 0, 0, 0.6))
			_view.draw_circle(q, 3.6, col)
			if _mode == 1:
				_view.draw_string(ThemeDB.fallback_font, q + Vector2(7, 5), str(pl.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.9))
	var fwd3: Vector3 = basis_inv * (-player.global_basis.z)
	var cam := player.get_viewport().get_camera_3d()
	if cam:
		fwd3 = basis_inv * (-cam.global_basis.z)
	var d := Vector2(fwd3.x, fwd3.z).normalized()
	var side := Vector2(-d.y, d.x)
	# the player: a jade arrow with a soft halo
	_view.draw_circle(p, 13.0, Color(VistaUi.ACCENT, 0.18))
	var arrow := PackedVector2Array([p + d * 11.0, p - d * 6.0 + side * 7.0, p - d * 2.5, p - d * 6.0 - side * 7.0])
	_view.draw_colored_polygon(arrow, VistaUi.ACCENT)
	arrow.append(arrow[0])
	_view.draw_polyline(arrow, Color(1, 1, 1, 0.9), 1.5, true)
	# north
	var nc := Vector2(r.size.x * 0.5, 2.0)
	_view.draw_circle(nc, 9.0, Color(VistaUi.INK, 0.85))
	_view.draw_circle(nc, 9.0, VistaUi.GOLD, false, 1.5, true)
	_view.draw_string(ThemeDB.fallback_font, nc + Vector2(-4.5, 5), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, VistaUi.GOLD)

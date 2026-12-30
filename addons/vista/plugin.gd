@tool
extends EditorPlugin
## Vista Landscapes editor plugin: the Landscape dock and the viewport tools.

const DockScript := preload("res://addons/vista/editor/vista_dock.gd")
const ToolbarScript := preload("res://addons/vista/editor/vista_toolbar.gd")

## The tools down the left of the 3D view and their settings along its bottom.
var tools: RefCounted

var dock: Control
var _dock_wrap: Control
var land: VistaLandscape

var _cam: Camera3D
var _mouse := Vector2.ZERO
var _stroke := false
var _stroke_before := PackedFloat32Array()
var _zone_before := PackedByteArray()
var _surface_before: Array = []
var _flatten_h := 0.0
var _line := PackedVector3Array()
var _hover: Variant = null
# editing drawn lines: every line as {"prop", "index", "pts": PackedVector2Array}
var _edit_lines := []
var _edit_sel := Vector2i(-1, -1)   # line, point
var _edit_drag := false
var _edit_moved := false

const LINE_COLORS := {"paths": Color(0.95, 0.8, 0.5), "rivers": Color(0.4, 0.8, 1.0), "roads": Color(0.9, 0.9, 0.9),
	"wall": Color(0.75, 0.72, 0.65), "fence": Color(0.8, 0.6, 0.35), "hedge": Color(0.35, 0.85, 0.35), "power": Color(1.0, 0.45, 0.45)}
const LINE_TOOLS := ["path", "river", "road", "wall", "fence", "hedge", "power"]


var _bottom: Array[Control] = []


## Opens one of Vista's panels at the bottom of the editor.
func show_bottom_panel(panel: Control) -> void:
	if is_instance_valid(panel) and panel in _bottom:
		make_bottom_panel_item_visible(panel)


## Shows or takes away Vista's three panels at the bottom of the editor (they are not
## there in the dock's simple mode).
func set_bottom_panels(on: bool) -> void:
	if on == not _bottom.is_empty():
		return
	if on:
		for bp in dock.bottom_panels:
			add_control_to_bottom_panel(bp[1], "Vista " + bp[0])
			_bottom.append(bp[1])
	else:
		for c in _bottom:
			if is_instance_valid(c):
				remove_control_from_bottom_panel(c)
		_bottom.clear()


func _enter_tree() -> void:
	dock = DockScript.new()
	dock.plugin = self
	if ClassDB.class_exists("EditorDock"):
		# Godot 4.6+: a proper dock that sits under the Inspector
		_dock_wrap = ClassDB.instantiate("EditorDock")
		_dock_wrap.set("title", "Landscape")
		_dock_wrap.set("layout_key", "vista_landscape")
		# (beside the Inspector, the full height of the window: the Easy page's six steps need the room)
		_dock_wrap.set("default_slot", ClassDB.class_get_integer_constant("EditorDock", "DOCK_SLOT_RIGHT_UL"))
		_dock_wrap.add_child(dock)
		call("add_dock", _dock_wrap)
	else:
		add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock)
	tools = ToolbarScript.new()
	tools.call("build", dock)
	tools.connect("found", func(): frame_land())
	add_control_to_container(CONTAINER_SPATIAL_EDITOR_SIDE_LEFT, tools.get("side"))
	add_control_to_container(CONTAINER_SPATIAL_EDITOR_BOTTOM, tools.get("bar"))
	tools.call("set_shown", false)
	# the biome, the sounds and the game settings: panels at the bottom, beside Output
	set_bottom_panels(not dock.simple_mode)
	EditorInterface.get_selection().selection_changed.connect(_on_selection)
	set_process(true)


func _exit_tree() -> void:
	if EditorInterface.get_selection().selection_changed.is_connected(_on_selection):
		EditorInterface.get_selection().selection_changed.disconnect(_on_selection)
	for c in _bottom:
		if is_instance_valid(c):
			remove_control_from_bottom_panel(c)
	_bottom.clear()
	for bp in dock.bottom_panels:
		if is_instance_valid(bp[1]):
			(bp[1] as Control).queue_free()
	if tools:
		for c in [tools.get("side"), tools.get("bar")]:
			if is_instance_valid(c):
				remove_control_from_container(CONTAINER_SPATIAL_EDITOR_SIDE_LEFT if c == tools.get("side") else CONTAINER_SPATIAL_EDITOR_BOTTOM, c)
				(c as Control).queue_free()
		tools = null
	if _dock_wrap:
		call("remove_dock", _dock_wrap)
		_dock_wrap.queue_free()
		_dock_wrap = null
		dock = null
	elif dock:
		remove_control_from_docks(dock)
		dock.queue_free()
		dock = null


func _handles(object: Object) -> bool:
	return object is VistaLandscape


func _edit(object: Object) -> void:
	if object is VistaLandscape:
		_select_land(object)


func _on_selection() -> void:
	if _framing:
		return      # (frame_land selects a stand-in for a moment: the landscape stays in hand)
	var nodes := EditorInterface.get_selection().get_selected_nodes()
	var found: VistaLandscape = null
	for n in nodes:
		if n is VistaLandscape:
			found = n
	if found != land:
		_select_land(found)


func _select_land(l: VistaLandscape) -> void:
	_cancel_line()
	_stroke = false
	land = l
	if dock:
		dock.set_landscape(l)
	if tools:
		tools.call("set_shown", l != null)
	if l and _dock_wrap and _dock_wrap.has_method("make_visible"):
		_dock_wrap.call("make_visible")


func tool_changed() -> void:
	_cancel_line()
	_edit_sel = Vector2i(-1, -1)
	_edit_drag = false
	if land and is_instance_valid(land):
		if dock.tool == "":
			land.set_brush(Vector3.ZERO, 0.0, false)
		if dock.tool == "area":
			land.set_area_overlay(true)
		else:
			land.set_area_overlay(false)
			land.set_zone_overlay(dock.tool == "zone")
		if dock.tool == "edit_lines":
			_load_edit_lines()
			_show_edit_lines()


# ================================================================== viewport input
func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if land == null or not is_instance_valid(land) or dock == null or dock.tool == "":
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	_cam = camera
	if dock.tool == "edit_lines":
		return _edit_input(event)
	if event is InputEventMouseMotion:
		_mouse = event.position
		_update_hover()
		return EditorPlugin.AFTER_GUI_INPUT_STOP if _stroke else EditorPlugin.AFTER_GUI_INPUT_PASS
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_mouse = mb.position
		if mb.pressed and mb.ctrl_pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var k := 1.1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 0.9
			if dock.tool == "ramp":
				dock.ramp_width = clampf(dock.ramp_width * k, 2.0, 60.0)
			else:
				dock.brush_size = clampf(dock.brush_size * k, 1.0, 300.0)
				if tools:
					tools.call("size_changed")
			_update_hover()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_update_hover()
				if _hover == null:
					return EditorPlugin.AFTER_GUI_INPUT_PASS
				_press(mb.double_click)
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			elif _stroke:
				_release()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	if event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		if k.keycode in [KEY_ENTER, KEY_KP_ENTER] and _line.size() > 0:
			_finish_line()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if k.keycode == KEY_ESCAPE:
			if _line.size() > 0:
				_cancel_line()
			else:
				dock._set_tool("")
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


func _ray_hit() -> Variant:
	if _cam == null or land == null:
		return null
	var hit = land.raycast(_cam.project_ray_origin(_mouse), _cam.project_ray_normal(_mouse))
	if hit == null:
		return null
	return land.to_local(hit)


func _brush_radius() -> float:
	match dock.tool:
		"sculpt", "zone", "stamp", "lake", "surface", "area": return dock.brush_size
		"start", "look": return 1.2
		"pad": return dock.pad_radius
		"ramp": return dock.ramp_width * 0.5
		"prop_remove": return 3.0
		_: return 0.6


func _update_hover() -> void:
	_hover = _ray_hit()
	if _hover == null:
		land.set_brush(Vector3.ZERO, 0.0, false)
		return
	var col := Color(1.0, 0.75, 0.2)
	match dock.tool:
		"zone": col = Color(0.4, 1.0, 0.5)
		"area": col = Color(1.0, 0.82, 0.25) if dock.brush_mode == 0 else Color(1.0, 0.3, 0.25)
		"pad": col = Color(0.35, 0.95, 1.0)
		"look": col = Color(1.0, 0.85, 0.3)
		"surface": col = [dock.surface_color.lerp(Color.WHITE, 0.3), Color(0.35, 0.6, 1.0), Color(1, 1, 1), Color(1.0, 0.3, 0.3), Color(0.5, 1.0, 0.5)][dock.brush_mode]
		"path", "river", "road", "wall", "fence", "hedge", "power": col = Color(0.4, 0.8, 1.0)
		"pond": col = Color(0.3, 0.6, 1.0)
		"place", "start": col = Color(1.0, 0.85, 0.3)
		"prop_remove": col = Color(1.0, 0.35, 0.3)
		"lake": col = Color(0.3, 0.65, 1.0)
		"stamp": col = Color(1.0, 0.55, 0.25)
		"ramp": col = Color(0.85, 0.7, 1.0)
	var sq: bool = dock.brush_square and dock.tool in ["sculpt", "zone", "lake", "surface", "area"]
	land.set_brush(_hover, _brush_radius(), true, col, sq)


func _press(double: bool) -> void:
	var p: Vector3 = _hover
	match dock.tool:
		"sculpt":
			_stroke = true
			_stroke_before = land.begin_stroke()
			_flatten_h = land.height_at(p.x, p.z)
		"zone":
			_stroke = true
			_zone_before = land.get_zone_paint()
			land.paint_zone(p, dock.brush_size, dock.zone_value, dock.paint_filter())
		"area":
			_stroke = true
			_area_before = land.begin_area_stroke()
			land.paint_area(p, dock.brush_size, _area_adds(), dock.brush_square)
		"pad":
			_add_pad(p)
		"look":
			_set_look(p)
		"surface":
			_stroke = true
			land._ensure_surface()
			_surface_before = land.get_surface_paint()
			land.paint_surface(p, dock.brush_size, dock.brush_mode, dock.surface_color, dock.surface_strength, dock.brush_square)
		"lake":
			_stroke = true
			_stroke_before = land.begin_stroke()
			land.lake_paint(p, dock.brush_size, dock.brush_square)
		"stamp":
			_stroke_before = land.begin_stroke()
			land.apply_stamp(dock.stamp_kind, p, dock.brush_size, dock.stamp_height)
			_commit_sculpt("Stamp: " + VistaHeightfield.STAMP_NAMES[dock.stamp_kind].get_slice(" ", 0))
		"ramp":
			if _line.is_empty():
				_line.append(p)
				land.show_line(_line, Color(0.85, 0.7, 1.0))
				dock.show_message("Now click where the slope should end (Esc cancels).")
			else:
				_stroke_before = land.begin_stroke()
				land.apply_ramp(_line[0], p, dock.ramp_width)
				_cancel_line()
				_commit_sculpt("Make a slope")
		"path", "river", "road", "wall", "fence", "hedge", "power":
			if double and _line.size() >= 2:
				_finish_line()
				return
			_line.append(p)
			var lc: Color = LINE_COLORS.get({"path": "paths", "river": "rivers", "road": "roads"}.get(dock.tool, dock.tool), Color.WHITE)
			land.show_line(_line, lc)
		"pond":
			if Input.is_key_pressed(KEY_SHIFT):
				_remove_pond(p)
			else:
				_add_pond(p)
		"place":
			var arr: Array = land.recipe.places.duplicate(true)
			if Input.is_key_pressed(KEY_SHIFT):
				var best := -1
				var best_d := 30.0
				for k in arr.size():
					var d: float = (arr[k].get("pos", Vector2.ZERO) as Vector2).distance_to(Vector2(p.x, p.z))
					if d < best_d:
						best_d = d
						best = k
				if best >= 0:
					arr.remove_at(best)
					dock.set_value("places", arr)
			else:
				var nm: String = dock.place_name.strip_edges()
				if nm == "":
					nm = "%s %d" % [dock.PLACE_ICONS[dock.place_icon].get_slice(" ", 0), arr.size() + 1]
				if dock.place_icon == 1:
					# only one start
					for k in range(arr.size() - 1, -1, -1):
						if int(arr[k].get("icon", 0)) == 1:
							arr.remove_at(k)
				arr.append({"name": nm, "pos": Vector2(p.x, p.z), "icon": dock.place_icon})
				dock.set_value("places", arr)
		"prop":
			_place_prop(p)
		"start":
			# (the Start place, wherever it was: there is only ever one)
			var places: Array = land.recipe.places.duplicate(true)
			var facing: Variant = null
			for k in range(places.size() - 1, -1, -1):
				if int(places[k].get("icon", 0)) == 1:
					facing = places[k].get("look")
					places.remove_at(k)
			var st := {"name": "Start", "pos": Vector2(p.x, p.z), "icon": 1}
			if facing != null:
				st["look"] = facing
			places.append(st)
			dock.set_value("places", places)
			dock.show_message("The player starts here.")
		"prop_remove":
			var i := land.nearest_prop(p, 4.0)
			if i >= 0:
				var list := land.recipe.props.duplicate(true)
				list.remove_at(i)
				set_props_undoable(list)


func _release() -> void:
	_stroke = false
	match dock.tool:
		"sculpt":
			var rect := land.end_stroke()
			if rect.size.x > 0 and rect.size.y > 0:
				var before := land.get_sculpt_rect(rect, _stroke_before)
				var after := land.get_sculpt_rect(rect)
				var ur := get_undo_redo()
				ur.create_action("Sculpt landscape", UndoRedo.MERGE_DISABLE, land)
				ur.add_do_method(land, "set_sculpt_rect", rect, after)
				ur.add_undo_method(land, "set_sculpt_rect", rect, before)
				ur.commit_action(false)
			_stroke_before = PackedFloat32Array()
		"lake":
			var info := land.lake_finish(dock.lake_depth, dock.lake_shore)
			if info.is_empty():
				land.end_stroke()
				dock.show_message("Paint a patch of ground to turn into a lake.")
				return
			if land.water_level > -999.0 and float(info.level) <= land.water_level + 0.2:
				dock.show_message("That spot is already under the lake or sea.")
			var ponds_before: Array[Vector3] = []
			ponds_before.assign(land.recipe.ponds)
			var ponds_after: Array[Vector3] = ponds_before.duplicate()
			ponds_after.append(Vector3(info.center.x, info.center.y, info.level))
			_commit_sculpt("Paint a lake", ponds_before, ponds_after)
			dock.show_message("Lake added: water at %.1f m." % info.level)
		"surface":
			var holes: bool = dock.brush_mode >= 3
			land.end_surface_stroke(holes)
			var urs := get_undo_redo()
			urs.create_action(["Paint colour", "Paint wetness", "Clean the paint", "Cut a hole", "Fill a hole"][dock.brush_mode], UndoRedo.MERGE_DISABLE, land)
			urs.add_do_method(land, "set_surface_paint", land.get_surface_paint())
			urs.add_undo_method(land, "set_surface_paint", _surface_before)
			urs.commit_action(false)
		"area":
			var after: PackedByteArray = land.area_paint.duplicate()
			set_area_undoable(after, "Paint play area", _area_before)
		"zone":
			land.end_zone_stroke()
			var ur := get_undo_redo()
			ur.create_action("Paint zone", UndoRedo.MERGE_DISABLE, land)
			ur.add_do_method(land, "set_zone_paint", land.get_zone_paint())
			ur.add_undo_method(land, "set_zone_paint", _zone_before)
			ur.commit_action(false)


func _process(delta: float) -> void:
	# (a landscape just made: the view turns to it once, when its first build is done)
	if _frame_when_built != null:
		if not is_instance_valid(_frame_when_built):
			_frame_when_built = null
		elif _frame_when_built.built_once and not _frame_when_built.is_busy() and _frame_when_built == land:
			_frame_when_built = null
			frame_land()
	if not _stroke or land == null or not is_instance_valid(land) or dock == null:
		return
	_update_hover()
	if _hover == null:
		return
	var p: Vector3 = _hover
	if dock.tool == "sculpt":
		var mode: int = dock.brush_mode
		if Input.is_key_pressed(KEY_SHIFT):
			# Shift turns building into digging and the other way round
			mode = {0: 1, 1: 0, 8: 10, 9: 10, 10: 9}.get(mode, mode)
		land.sculpt_dab(mode, p, dock.brush_size, dock.brush_strength, _flatten_h, dock.terrace_step, minf(delta, 0.05),
			dock.brush_falloff, dock.brush_square)
	elif dock.tool == "zone":
		land.paint_zone(p, dock.brush_size, dock.zone_value, dock.paint_filter())
	elif dock.tool == "area":
		land.paint_area(p, dock.brush_size, _area_adds(), dock.brush_square)
	elif dock.tool == "surface":
		land.paint_surface(p, dock.brush_size, dock.brush_mode, dock.surface_color, dock.surface_strength * minf(delta * 20.0, 1.0), dock.brush_square)
	elif dock.tool == "lake":
		land.lake_paint(p, dock.brush_size, dock.brush_square)


# ---------------------------------------------------------------- play area, pads, facing
var _area_before := PackedByteArray()


# Whether the play area's brush adds (Shift turns adding into taking away and back).
func _area_adds() -> bool:
	return (dock.brush_mode == 0) != Input.is_key_pressed(KEY_SHIFT)


## Sets the play area's mask as one undo step (`before`: the mask it replaces; empty reads
## it from the recipe).
func set_area_undoable(mask: PackedByteArray, label: String, before: PackedByteArray = PackedByteArray()) -> void:
	if land == null:
		return
	if before.is_empty():
		before = land.get_area_paint()
	var ur := get_undo_redo()
	ur.create_action(label, UndoRedo.MERGE_DISABLE, land)
	ur.add_do_method(land, "set_area_paint", mask)
	ur.add_undo_method(land, "set_area_paint", before)
	ur.add_do_method(dock, "refresh")
	ur.add_undo_method(dock, "refresh")
	ur.commit_action()


## Turns the 3D view to look at the land: at the Start place when there is one, else at
## the middle of the play area or of the map, from above and a little way off. The editor
## has no call for moving its camera, so a stand-in box is put where the view should look,
## selected, and the view's own "focus selection" is run on it; then the landscape is
## selected again and the box is gone. Nothing of it is saved or undoable.
func frame_land(span: float = 0.0) -> void:
	if land == null or not is_instance_valid(land) or land.heights.is_empty() or _framing:
		return
	var vp := EditorInterface.get_editor_viewport_3d(0)
	if vp == null or vp.get_parent() == null or vp.get_parent().get_parent() == null:
		return
	var holder := vp.get_parent().get_parent()
	var surface: Control = null
	for c in holder.get_children():
		if c is Control and c != vp.get_parent() and c.get_class() == "Control":
			surface = c
			break
	if surface == null:
		return
	var at := Vector2.ZERO
	var wide := clampf(land.size * 0.35, 60.0, 500.0)
	if land.play_area != null and land.play_area.bounds.size.x > 0.0:
		at = land.play_area.bounds.get_center()
		wide = clampf(maxf(land.play_area.bounds.size.x, land.play_area.bounds.size.y) * 0.6, 60.0, 800.0)
	for pl in land.recipe.places:
		if int(pl.get("icon", 0)) == 1:
			at = pl.get("pos", Vector2.ZERO)
			wide = minf(wide, 160.0)
	if span > 0.0:
		wide = span
	_framing = true
	var keep: VistaLandscape = land
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(wide, wide * 0.25, wide)
	box.mesh = bm
	box.visible = false
	box.name = "VistaLookHere"
	land.add_child(box, false, Node.INTERNAL_MODE_BACK)
	box.position = Vector3(at.x, maxf(land.height_at(at.x, at.y), land.water_level if land.water_level > -999.0 else -1e9) + wide * 0.1, at.y)
	var sel := EditorInterface.get_selection()
	sel.clear()
	sel.add_node(box)
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(surface) and is_instance_valid(box):
		var ev := InputEventKey.new()
		ev.keycode = KEY_F
		ev.physical_keycode = KEY_F
		ev.pressed = true
		surface.emit_signal("gui_input", ev)
	await get_tree().process_frame
	sel.clear()
	if is_instance_valid(keep):
		sel.add_node(keep)
	if is_instance_valid(box):
		box.queue_free()
	await get_tree().process_frame
	_framing = false
	_on_selection()


var _framing := false
var _frame_when_built: VistaLandscape


## "Make a level for me": all the dry land (drawn in a cell from the shores and the map's
## edge) becomes the play area, the start goes to the spot of it furthest from any edge,
## facing its middle, and the clock and the changing weather are stopped. One undo step.
func quick_level() -> void:
	if land == null or land.heights.is_empty():
		return
	var n: int = land.area_paint_res()
	var mask: PackedByteArray = land.area_fill(4, land.area_fill(1))
	if mask.count(0) == mask.size():
		dock.show_message("There is no dry land to make a level of: lower the water first.")
		return
	var area := VistaPlayArea.from_mask(mask, n, land.size)
	var at := area.deepest(area.bounds.get_center(), land.size)
	var places: Array = land.recipe.places.duplicate(true)
	for k in range(places.size() - 1, -1, -1):
		if int(places[k].get("icon", 0)) == 1:
			places.remove_at(k)
	var st := {"name": "Start", "pos": at, "icon": 1}
	var mid := area.bounds.get_center()
	if mid.distance_to(at) > 5.0:
		st["look"] = mid
	places.append(st)
	var ur := get_undo_redo()
	ur.create_action("Make a level", UndoRedo.MERGE_DISABLE, land)
	ur.add_do_method(land, "set_area_paint", mask)
	ur.add_undo_method(land, "set_area_paint", land.get_area_paint())
	for pair in [["places", places], ["day_length", 0.0], ["weather_changes", false]]:
		ur.add_do_method(land, "set_param", pair[0], pair[1])
		ur.add_undo_method(land, "set_param", pair[0], land.recipe.get(pair[0]))
	ur.add_do_method(dock, "refresh")
	ur.add_undo_method(dock, "refresh")
	ur.commit_action()
	dock.show_message("Level made: %.2f km², the start in the middle of it. Walk it, or change it with the tools." % (area.share * land.size * land.size / 1e6))


# A VistaGroundPad at the clicked spot, under a "Pads" node beside the landscape (made
# when the first pad is), with the dock's settings. Shift + click removes the nearest.
func _add_pad(p: Vector3) -> void:
	var scene_root := EditorInterface.get_edited_scene_root()
	if scene_root == null:
		return
	var ur := get_undo_redo()
	if Input.is_key_pressed(KEY_SHIFT):
		var best: VistaGroundPad = null
		var best_d := 1e9
		for nd in land.get_tree().get_nodes_in_group(VistaGroundPad.GROUP):
			var pd := nd as VistaGroundPad
			if pd == null or not scene_root.is_ancestor_of(pd):
				continue
			var d := Vector2(land.to_local(pd.global_position).x - p.x, land.to_local(pd.global_position).z - p.z).length()
			if d < best_d and d < pd.radius + pd.blend + 4.0:
				best_d = d
				best = pd
		if best == null:
			dock.show_message("No ground pad there.")
			return
		var parent := best.get_parent()
		ur.create_action("Remove ground pad", UndoRedo.MERGE_DISABLE, scene_root)
		ur.add_do_method(parent, "remove_child", best)
		ur.add_undo_method(parent, "add_child", best, true)
		ur.add_undo_method(best, "set_owner", scene_root)
		ur.add_undo_reference(best)
		ur.commit_action()
		return
	var holder: Node = land.get_node_or_null("Pads")
	if holder == null and land != scene_root and land.get_parent() != null:
		holder = land.get_parent().get_node_or_null("Pads")
	ur.create_action("Add ground pad", UndoRedo.MERGE_DISABLE, scene_root)
	if holder == null:
		holder = Node3D.new()
		holder.name = "Pads"
		var under: Node = land.get_parent() if land != scene_root and land.get_parent() != null else land
		ur.add_do_method(under, "add_child", holder, true)
		ur.add_do_method(holder, "set_owner", scene_root)
		ur.add_do_reference(holder)
		ur.add_undo_method(under, "remove_child", holder)
		if under != land:
			# (beside the landscape: at the landscape's own place, so a pad's position is the map's)
			(holder as Node3D).transform = land.transform
	var pad := VistaGroundPad.new()
	pad.name = "GroundPad"
	pad.radius = dock.pad_radius
	pad.blend = dock.pad_blend
	pad.flatten = dock.pad_flatten
	pad.clear_plants = dock.pad_clear
	pad.pave = dock.pad_pave
	pad.position = Vector3(p.x, land.height_at(p.x, p.z), p.z)
	ur.add_do_method(holder, "add_child", pad, true)
	ur.add_do_method(pad, "set_owner", scene_root)
	ur.add_do_reference(pad)
	ur.add_undo_method(holder, "remove_child", pad)
	ur.commit_action()
	dock.show_message("Ground pad added: move it or change it in the Inspector. Shift + click removes one.")


# The Start place faces the clicked spot (a Start is made where the player would begin
# when there is none yet).
func _set_look(p: Vector3) -> void:
	var arr: Array = land.recipe.places.duplicate(true)
	var at := -1
	for k in arr.size():
		if int(arr[k].get("icon", 0)) == 1:
			at = k
	if at < 0:
		var sp: Vector3 = land.spawn_point()
		arr.append({"name": "Start", "pos": Vector2(sp.x, sp.z), "icon": 1})
		at = arr.size() - 1
	arr[at]["look"] = Vector2(p.x, p.z)
	dock.set_value("places", arr)
	dock.show_message("The player will face that way at the start.")


## One undo step for a sculpt change made since begin_stroke() (stamps, slopes, lakes).
func _commit_sculpt(label: String, ponds_before: Variant = null, ponds_after: Variant = null) -> void:
	var rect := land.end_stroke()
	var ur := get_undo_redo()
	ur.create_action(label, UndoRedo.MERGE_DISABLE, land)
	if rect.size.x > 0 and rect.size.y > 0:
		var before := land.get_sculpt_rect(rect, _stroke_before)
		var after := land.get_sculpt_rect(rect)
		ur.add_do_method(land, "set_sculpt_rect", rect, after)
		ur.add_undo_method(land, "set_sculpt_rect", rect, before)
	if ponds_after != null:
		ur.add_do_method(land, "set_param", "ponds", ponds_after)
		ur.add_undo_method(land, "set_param", "ponds", ponds_before)
		ur.add_do_method(dock, "refresh")
		ur.add_undo_method(dock, "refresh")
	ur.commit_action(ponds_after != null)
	_stroke_before = PackedFloat32Array()


# ---------------------------------------------------------------- lines
func _finish_line() -> void:
	if dock.tool == "ramp":
		_cancel_line()
		return
	if _line.size() >= 2:
		var pts := PackedVector2Array()
		for q in _line:
			pts.append(Vector2(q.x, q.z))
		if dock.tool in dock.FEATURE_TOOLS:
			var list: Array = land.recipe.features.duplicate(true)
			list.append({"type": dock.FEATURE_TOOLS[dock.tool], "points": pts})
			dock.set_value("features", list)
		else:
			var prop: String = {"river": "rivers", "road": "roads"}.get(dock.tool, "paths")
			var arr: Array[PackedVector2Array] = []
			arr.assign(land.recipe.get(prop))
			arr.append(pts)
			dock.set_value(prop, arr)
	_cancel_line()


func _cancel_line() -> void:
	_line = PackedVector3Array()
	if land and is_instance_valid(land):
		land.show_line(_line, Color.WHITE)


# ---------------------------------------------------------------- editing drawn lines
func _load_edit_lines() -> void:
	_edit_lines.clear()
	if land == null:
		return
	for prop in ["paths", "rivers", "roads"]:
		var arr: Array = land.recipe.get(prop)
		for i in arr.size():
			_edit_lines.append({"prop": prop, "index": i, "pts": PackedVector2Array(arr[i])})
	for i in land.recipe.features.size():
		var f: Dictionary = land.recipe.features[i]
		_edit_lines.append({"prop": "features", "index": i, "pts": PackedVector2Array(f.get("points", PackedVector2Array()))})


func _show_edit_lines() -> void:
	if land == null:
		return
	var list := []
	for li in _edit_lines.size():
		var e: Dictionary = _edit_lines[li]
		var p3 := PackedVector3Array()
		for q in e.pts:
			p3.append(Vector3(q.x, 0.0, q.y))
		var key: String = e.prop
		if key == "features":
			var t := int(land.recipe.features[e.index].get("type", 0))
			key = ["wall", "fence", "hedge", "power"][clampi(t, 0, 3)]
		list.append({"pts": p3, "color": LINE_COLORS.get(key, Color.WHITE), "sel": _edit_sel.y if _edit_sel.x == li else -1})
	land.show_lines(list)


## The point under the mouse: Vector2i(line, point), or (-1, -1).
func _pick_point(max_px: float = 14.0) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := max_px
	for li in _edit_lines.size():
		var pts: PackedVector2Array = _edit_lines[li].pts
		for pi in pts.size():
			var lp := Vector3(pts[pi].x, land.height_at(pts[pi].x, pts[pi].y) + 0.3, pts[pi].y)
			var wp := land.to_global(lp)
			if _cam.is_position_behind(wp):
				continue
			var d := _cam.unproject_position(wp).distance_to(_mouse)
			if d < best_d:
				best_d = d
				best = Vector2i(li, pi)
	return best


## The segment nearest a ground point: Vector2i(line, index of the segment's second point).
func _pick_segment(p: Vector3, max_m: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := max_m
	var q := Vector2(p.x, p.z)
	for li in _edit_lines.size():
		var pts: PackedVector2Array = _edit_lines[li].pts
		for k in range(1, pts.size()):
			var c := Geometry2D.get_closest_point_to_segment(q, pts[k - 1], pts[k])
			var d := c.distance_to(q)
			if d < best_d:
				best_d = d
				best = Vector2i(li, k)
	return best


func _edit_input(event: InputEvent) -> int:
	if event is InputEventMouseMotion:
		_mouse = event.position
		if _edit_drag and _edit_sel.x >= 0:
			var hit = _ray_hit()
			if hit != null:
				var e: Dictionary = _edit_lines[_edit_sel.x]
				e.pts[_edit_sel.y] = Vector2(hit.x, hit.z)
				_edit_moved = true
				_show_edit_lines()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_mouse = mb.position
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if mb.shift_pressed:
					var hit = _ray_hit()
					if hit == null:
						return EditorPlugin.AFTER_GUI_INPUT_PASS
					var seg := _pick_segment(hit, 8.0)
					if seg.x < 0:
						return EditorPlugin.AFTER_GUI_INPUT_STOP
					var e: Dictionary = _edit_lines[seg.x]
					e.pts.insert(seg.y, Vector2(hit.x, hit.z))
					_edit_sel = seg
					_commit_line(seg.x, "Add a point")
					return EditorPlugin.AFTER_GUI_INPUT_STOP
				var pick := _pick_point()
				_edit_sel = pick
				_show_edit_lines()
				if pick.x < 0:
					return EditorPlugin.AFTER_GUI_INPUT_PASS
				_edit_drag = true
				_edit_moved = false
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			elif _edit_drag:
				_edit_drag = false
				if _edit_moved:
					_commit_line(_edit_sel.x, "Move a point")
				return EditorPlugin.AFTER_GUI_INPUT_STOP
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var pick := _pick_point()
			if pick.x < 0:
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			var e: Dictionary = _edit_lines[pick.x]
			e.pts.remove_at(pick.y)
			_edit_sel = Vector2i(-1, -1)
			_commit_line(pick.x, "Delete a point")
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		dock._set_tool("")
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Writes one edited line back into the recipe (one undo step). A line left with fewer than two
## points is removed.
func _commit_line(li: int, what: String) -> void:
	var e: Dictionary = _edit_lines[li]
	var prop: String = e.prop
	var keep: bool = (e.pts as PackedVector2Array).size() >= 2
	if prop == "features":
		var list: Array = land.recipe.features.duplicate(true)
		if keep:
			list[e.index]["points"] = e.pts
		else:
			list.remove_at(e.index)
		dock.set_value("features", list)
	else:
		var arr: Array[PackedVector2Array] = []
		arr.assign(land.recipe.get(prop))
		if keep:
			arr[e.index] = e.pts
		else:
			arr.remove_at(e.index)
		dock.set_value(prop, arr)
	if not keep:
		_edit_sel = Vector2i(-1, -1)
	_load_edit_lines()
	_show_edit_lines()


func lines_changed() -> void:
	# undo / redo while editing lines
	if dock and dock.tool == "edit_lines" and not _edit_drag:
		_load_edit_lines()
		_show_edit_lines()


# ---------------------------------------------------------------- ponds
func _add_pond(p: Vector3) -> void:
	if land.heights.is_empty():
		return
	var h := land.heights
	var n := land.n
	var sz := land.size
	var sp := sz / float(n - 1)
	var i := clampi(roundi((p.x + sz * 0.5) / sp), 1, n - 2)
	var j := clampi(roundi((p.z + sz * 0.5) / sp), 1, n - 2)
	# run downhill to the bottom of the hollow
	for step in 4000:
		var k := j * n + i
		var best := k
		for dj in [-1, 0, 1]:
			for di in [-1, 0, 1]:
				var ii: int = clampi(i + di, 1, n - 2)
				var jj: int = clampi(j + dj, 1, n - 2)
				if h[jj * n + ii] < h[best]:
					best = jj * n + ii
		if best == k:
			break
		i = best % n
		j = best / n
	var x := i * sp - sz * 0.5
	var z := j * sp - sz * 0.5
	var bottom := h[j * n + i]
	var spill := VistaHeightfield.pond_spill_level(h, n, sz, x, z, 400000)
	if is_nan(spill) or spill - bottom < 0.3:
		dock.show_message("There is no hollow here to hold water. Dig one with the Lower brush first, then click in it.")
		return
	var level := lerpf(bottom, spill, dock.pond_fill) - 0.05
	if land.water_level > -999.0 and level <= land.water_level + 0.2:
		dock.show_message("That hollow is already under the lake or sea.")
		return
	var arr: Array[Vector3] = []
	arr.assign(land.recipe.ponds)
	arr.append(Vector3(x, z, level))
	dock.set_value("ponds", arr)
	dock.show_message("Pond added: water at %.1f m, %.1f m deep." % [level, level - bottom])


func _remove_pond(p: Vector3) -> void:
	var arr: Array[Vector3] = []
	arr.assign(land.recipe.ponds)
	var best := -1
	var best_d := INF
	for k in arr.size():
		var d := Vector2(arr[k].x - p.x, arr[k].y - p.z).length()
		# a pond covers more than its centre point, so also accept points in its water
		var ws := land.water_surface_at(p.x, p.z)
		if absf(ws - arr[k].z) < 0.05:
			d = minf(d, 1.0)
		if d < best_d:
			best_d = d
			best = k
	if best < 0 or best_d > 60.0:
		dock.show_message("No pond near there.")
		return
	arr.remove_at(best)
	dock.set_value("ponds", arr)


# ---------------------------------------------------------------- endless world
func make_streamer() -> void:
	if land == null:
		return
	var root := EditorInterface.get_edited_scene_root()
	var st := VistaWorldStreamer.new()
	st.name = "World"
	st.recipe = land.recipe.duplicate(true)
	st.recipe.seam_sides = 15
	st.transform = land.transform
	st.loading_screen = land.loading_screen
	st.loading_screen_scene = land.loading_screen_scene
	var parent := land.get_parent()
	var ur := get_undo_redo()
	ur.create_action("Make an endless world")
	ur.add_do_method(parent, "add_child", st, true)
	ur.add_do_method(st, "set_owner", root)
	ur.add_do_reference(st)
	ur.add_undo_method(parent, "remove_child", st)
	var old := land
	var idx := old.get_index()
	ur.add_do_method(parent, "remove_child", old)
	ur.add_undo_method(parent, "add_child", old, true)
	ur.add_undo_method(parent, "move_child", old, idx)
	ur.add_undo_method(old, "set_owner", root)
	ur.add_undo_reference(old)
	ur.commit_action()
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(st)
	print("Vista: made an endless world. Undo (Ctrl+Z) brings the single map back.")


# ---------------------------------------------------------------- props
func _place_prop(p: Vector3) -> void:
	var src := ""
	if dock.prop_source < dock.PROP_BUILTINS.size():
		src = dock.PROP_BUILTINS[dock.prop_source]
	else:
		var sel := EditorInterface.get_selected_paths()
		for s in sel:
			if s.get_extension() in ["tscn", "scn", "glb", "gltf", "blend", "fbx", "obj", "res", "tres"]:
				src = s
				break
		if src == "":
			dock.show_message("Select a .tscn, .glb or mesh in the FileSystem dock first.")
			return
	var yaw := randf() * TAU if dock.prop_turn else 0.0
	var s := randf_range(dock.prop_scale.x, maxf(dock.prop_scale.x, dock.prop_scale.y))
	var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), p)
	var list := land.recipe.props.duplicate(true)
	list.append({"scene": src, "xform": xf})
	set_props_undoable(list)


## The Props tab's "Scatter": the chosen prop put on `count` spots of the play area (of
## the whole map when there is none), found by the landscape's find_sites(). One undo step.
func scatter_props(count: int, apart: float) -> void:
	if land == null:
		return
	var src := ""
	if dock.prop_source < dock.PROP_BUILTINS.size():
		src = dock.PROP_BUILTINS[dock.prop_source]
	else:
		for s in EditorInterface.get_selected_paths():
			if s.get_extension() in ["tscn", "scn", "glb", "gltf", "blend", "fbx", "obj", "res", "tres"]:
				src = s
				break
		if src == "":
			dock.show_message("Select a .tscn, .glb or mesh in the FileSystem dock first.")
			return
	var list := land.recipe.props.duplicate(true)
	var avoid := PackedVector2Array()
	for pr in list:
		var o: Vector3 = (pr.get("xform", Transform3D()) as Transform3D).origin
		avoid.append(Vector2(o.x, o.z))
	var spots: PackedVector3Array = land.find_sites(count, apart, randi(), {"avoid": avoid})
	if spots.is_empty():
		dock.show_message("No dry, level spot found that far from the others: try fewer, or closer together.")
		return
	for p in spots:
		var yaw := randf() * TAU if dock.prop_turn else 0.0
		var sc := randf_range(dock.prop_scale.x, maxf(dock.prop_scale.x, dock.prop_scale.y))
		list.append({"scene": src, "xform": Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sc, sc, sc)), p)})
	set_props_undoable(list)
	dock.show_message("%d placed%s." % [spots.size(), "" if spots.size() == count else " (no room for more that far apart)"])


func set_props_undoable(list: Array) -> void:
	if land == null:
		return
	var ur := get_undo_redo()
	ur.create_action("Landscape props", UndoRedo.MERGE_DISABLE, land)
	ur.add_do_method(land, "set_props", list)
	ur.add_undo_method(land, "set_props", land.recipe.props.duplicate(true))
	ur.commit_action()


# ================================================================== dock actions
## A random landscape type with a random seed (one undo step).
func surprise_me() -> void:
	var choices := (VistaPresets.ORDER + VistaPresets.FICTION).filter(func(p): return p != "blank")
	var preset: String = choices[randi() % choices.size()]
	if land and is_instance_valid(land):
		create_landscape(preset)
		dock.set_value("seed", randi() % 999999)
	else:
		create_landscape(preset)
	dock.show_message("Surprise: %s." % VistaPresets.NAMES.get(preset, preset))


## A recipe from plain values (an invented or mixed biome), keeping this landscape's
## place in the world.
func _replace_with_values(values: Dictionary, label: String) -> void:
	var fresh := VistaRecipe.new()
	VistaPresets.apply(fresh, str(values.get("preset", "blank")))
	for k in values:
		if k != "preset" and k in fresh:
			fresh.set(k, values[k])
	var ur := get_undo_redo()
	if land and is_instance_valid(land):
		var old: VistaRecipe = land.recipe.duplicate(true)
		fresh.seed = old.seed
		fresh.map_size = old.map_size
		fresh.detail = old.detail
		fresh.quality = old.quality
		fresh.world_offset = old.world_offset
		fresh.seam_sides = old.seam_sides
		ur.create_action(label, UndoRedo.MERGE_DISABLE, land)
		ur.add_do_method(land, "replace_recipe", fresh)
		ur.add_undo_method(land, "replace_recipe", old)
		ur.add_do_method(dock, "set_landscape", land)
		ur.add_undo_method(dock, "set_landscape", land)
		ur.commit_action()
		return
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		dock.show_message("Open or create a 3D scene first (Scene → New Scene → 3D Scene).")
		return
	var node := VistaLandscape.new()
	node.name = "Landscape"
	fresh.seed = randi() % 999999
	node.recipe = fresh
	ur.create_action(label)
	ur.add_do_method(root, "add_child", node, true)
	ur.add_do_method(node, "set_owner", root)
	ur.add_do_reference(node)
	ur.add_undo_method(root, "remove_child", node)
	ur.commit_action()
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(node)


## A whole new biome from a number (VistaBiomes.invent).
func invent_biome(number: int) -> void:
	var v := VistaBiomes.invent(number)
	_replace_with_values(v, "Invent a biome")
	dock.show_message("Biome no. %d: %s." % [number, v.biome_name])


func _values_for(id: String) -> Dictionary:
	if id.begins_with("res://") and ResourceLoader.exists(id):
		var saved = load(id)
		if saved is VistaRecipe:
			return VistaBiomes.values_of_recipe(saved)
	return VistaBiomes.values_of(id)


func _name_of(id: String, values: Dictionary) -> String:
	if str(values.get("biome_name", "")) != "":
		return str(values.biome_name)
	return str(VistaPresets.NAMES.get(id, id.get_file().get_basename().capitalize()))


## Part-way between two landscapes (ready-made ids or saved recipe paths).
func mix_biomes(a: String, b: String, t: float) -> void:
	var va := _values_for(a)
	var vb := _values_for(b)
	var v := VistaBiomes.mix(va, vb, t)
	v["biome_name"] = "%s and %s" % [_name_of(a, va), _name_of(b, vb).to_lower()] if a != b else _name_of(a, va)
	_replace_with_values(v, "Mix two landscapes")
	dock.show_message("Mixed: %s." % v.biome_name)


## This landscape in a picture's colours.
func biome_from_picture(path: String) -> void:
	if land == null or not is_instance_valid(land):
		dock.show_message("Select a landscape first.")
		return
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		dock.show_message("Could not read that picture.")
		return
	dock.set_values(VistaBiomes.from_image(img), "Biome from a picture")
	dock.show_message("Took the colours of %s." % path.get_file())


## Every biome setting back to Earth's own.
func reset_biome() -> void:
	if land == null or not is_instance_valid(land):
		return
	var v := {}
	for k in VistaRecipe.BIOME_LOOK + ["crater_amount", "spire_amount", "floating_rocks", "biome_name", "airless"]:
		if k in ["water_color", "water_clarity"]:
			continue
		v[k] = VistaPresets.DEFAULTS.get(k, PackedColorArray() if k == "ground_colors" else null)
	v["ground_colors"] = PackedColorArray()
	var preset_vals: Dictionary = VistaPresets.VALUES.get(land.recipe.preset, {})
	for k in ["ground_tint", "grass_tint"]:
		if preset_vals.has(k) and not land.recipe.preset in VistaPresets.FICTION:
			v[k] = preset_vals[k]
	dock.set_values(v, "Back to Earth")


func create_landscape(preset: String) -> void:
	var ur := get_undo_redo()
	if land and is_instance_valid(land):
		var old: VistaRecipe = land.recipe.duplicate(true)
		var fresh := _recipe_for(preset)
		if not preset.begins_with("res://"):
			fresh.seed = old.seed
		fresh.quality = old.quality
		fresh.world_offset = old.world_offset
		fresh.seam_sides = old.seam_sides
		ur.create_action("Replace landscape", UndoRedo.MERGE_DISABLE, land)
		ur.add_do_method(land, "replace_recipe", fresh)
		ur.add_undo_method(land, "replace_recipe", old)
		ur.add_do_method(dock, "set_landscape", land)
		ur.add_undo_method(dock, "set_landscape", land)
		ur.commit_action()
		return
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		dock.show_message("Open or create a 3D scene first (Scene → New Scene → 3D Scene).")
		return
	var node := VistaLandscape.new()
	node.name = "Landscape"
	node.recipe = _recipe_for(preset)
	if not preset.begins_with("res://"):
		node.recipe.seed = randi() % 999999
	ur.create_action("Create landscape")
	ur.add_do_method(root, "add_child", node, true)
	ur.add_do_method(node, "set_owner", root)
	ur.add_do_reference(node)
	ur.add_undo_method(root, "remove_child", node)
	ur.commit_action()
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(node)
	dock.show_message("Building… the view turns to your land when it is ready. Hold the right mouse button and use WASD to fly.")
	_frame_when_built = node


func _recipe_for(preset: String) -> VistaRecipe:
	if preset.begins_with("res://") and ResourceLoader.exists(preset):
		var saved = load(preset)
		if saved is VistaRecipe:
			return saved.duplicate(true)
	var r := VistaRecipe.new()
	VistaPresets.apply(r, preset)
	return r


## Adds a map beside the selected one; both share one world so the land runs across the join.
func add_neighbour(dir: String) -> void:
	if land == null:
		return
	var sides := {"n": 1, "s": 2, "e": 4, "w": 8}
	var opposite := {"n": 2, "s": 1, "e": 8, "w": 4}
	var step := {"n": Vector2(0, -1), "s": Vector2(0, 1), "e": Vector2(1, 0), "w": Vector2(-1, 0)}
	var sz := land.recipe.map_size
	var off: Vector2 = step[dir] * sz
	var parent := land.get_parent()
	var root := EditorInterface.get_edited_scene_root()
	var fresh: VistaRecipe = land.recipe.duplicate(true)
	fresh.world_offset = land.recipe.world_offset + off
	fresh.seam_sides = opposite[dir]
	fresh.sculpt_data = PackedByteArray()
	fresh.sculpt_res = 0
	fresh.zone_paint = PackedByteArray()
	fresh.zone_paint_res = 0
	fresh.paths = [] as Array[PackedVector2Array]
	fresh.roads = [] as Array[PackedVector2Array]
	fresh.rivers = [] as Array[PackedVector2Array]
	fresh.props = []
	if fresh.water_fill > 0.0 and land.water_level > -999.0:
		# keep one water level across the join
		fresh.water_fill = 0.0
		fresh.water_level = land.water_level
	var node := VistaLandscape.new()
	node.name = String(land.name) + "_" + {"n": "N", "s": "S", "e": "E", "w": "W"}[dir]
	node.recipe = fresh
	node.own_sky_and_light = false
	node.transform = land.transform
	node.position += land.transform.basis * Vector3(off.x, 0, off.y)
	var old_seams := land.recipe.seam_sides
	var ur := get_undo_redo()
	ur.create_action("Add neighbouring map")
	ur.add_do_method(parent, "add_child", node, true)
	ur.add_do_method(node, "set_owner", root)
	ur.add_do_reference(node)
	ur.add_undo_method(parent, "remove_child", node)
	ur.add_do_method(land, "set_param", "seam_sides", old_seams | sides[dir])
	ur.add_undo_method(land, "set_param", "seam_sides", old_seams)
	if land.recipe.water_fill > 0.0 and land.water_level > -999.0:
		ur.add_do_method(land, "set_param", "water_fill", 0.0)
		ur.add_do_method(land, "set_param", "water_level", land.water_level)
		ur.add_undo_method(land, "set_param", "water_fill", land.recipe.water_fill)
		ur.add_undo_method(land, "set_param", "water_level", land.recipe.water_level)
	ur.commit_action()
	dock.show_message("Added " + String(node.name) + ". It shares this map's sky and weather.")


func clear_sculpt() -> void:
	if land == null:
		return
	var ur := get_undo_redo()
	ur.create_action("Clear sculpting", UndoRedo.MERGE_DISABLE, land)
	ur.add_do_method(land, "clear_sculpt")
	if land.sculpt.size() == land.n * land.n:
		var full := Rect2i(0, 0, land.n, land.n)
		ur.add_undo_method(land, "set_sculpt_rect", full, land.get_sculpt_rect(full))
	ur.commit_action()


func clear_zones() -> void:
	if land == null:
		return
	var ur := get_undo_redo()
	ur.create_action("Clear painted zones", UndoRedo.MERGE_DISABLE, land)
	ur.add_do_method(land, "set_zone_paint", PackedByteArray())
	ur.add_undo_method(land, "set_zone_paint", land.get_zone_paint())
	ur.commit_action()


func walk_it() -> void:
	if land == null:
		return
	var f := FileAccess.open(VistaLandscape.WALK_REQUEST, FileAccess.WRITE)
	if f:
		var text := "walk"
		# start on the ground the editor camera looks at (if it looks at the landscape)
		var vp := EditorInterface.get_editor_viewport_3d(0)
		var cam := vp.get_camera_3d() if vp else null
		if cam and dock.walk_from_view:
			var from := cam.global_position
			var dir := -cam.global_basis.z
			var hit = land.raycast(from, dir)
			if hit != null:
				var lh := land.to_local(hit)
				var ld := land.global_basis.inverse() * dir
				var yaw := atan2(-ld.x, -ld.z)
				text = "walk %f %f %f" % [lh.x, lh.z, yaw]
		f.store_string(text)
		f.close()
	if EditorInterface.get_edited_scene_root().scene_file_path.is_empty():
		dock.show_message("Save the scene once (Ctrl+S), then press Walk it again.")
		return
	# Vista has no character of its own: say so if there is none to walk with
	if land.player_scene == null and not _has_camera(EditorInterface.get_edited_scene_root()):
		dock.show_message("No character yet: the game will show a still view. Set a Player scene (All controls, Vista Game panel) or add your own character to the scene.")
	EditorInterface.save_scene()
	EditorInterface.play_current_scene()


func _has_camera(n: Node) -> bool:
	if n is Camera3D:
		return true
	for c in n.get_children():
		if _has_camera(c):
			return true
	return false


func _out_dir(base: String) -> String:
	var root := EditorInterface.get_edited_scene_root()
	var scene_name := "scene"
	if root and not root.scene_file_path.is_empty():
		scene_name = root.scene_file_path.get_file().get_basename()
	return base.path_join("%s_%s" % [scene_name, String(land.name)].map(func(x): return x.validate_filename()))


func bake() -> void:
	if land == null or land.heights.is_empty():
		dock.show_message("Wait for the landscape to finish building first.")
		return
	if land.is_busy():
		dock.show_message("Still building, try again in a moment.")
		return
	dock.show_message("Baking… this can take a little while for big maps.")
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	var path := VistaBaker.bake(land, _out_dir("res://vista_baked"), dock.bake_navigation)
	EditorInterface.get_resource_filesystem().scan()
	if path == "":
		dock.show_message("Baking failed. See the Output panel.")
	else:
		dock.show_message("Baked in %.1f s to %s. Drag it into your game scene, then hide or remove this Landscape node." % [(Time.get_ticks_msec() - t0) / 1000.0, path])
		print("Vista: baked landscape saved to ", path)


func export_data() -> void:
	if land == null or land.heights.is_empty():
		dock.show_message("Wait for the landscape to finish building first.")
		return
	var dir := VistaBaker.export_data(land, _out_dir("res://vista_export"))
	EditorInterface.get_resource_filesystem().scan()
	dock.show_message("Exported to " + dir)
	print("Vista: exported landscape data to ", dir)

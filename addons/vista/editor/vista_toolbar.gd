@tool
extends RefCounted
## The tools in the 3D view: a strip of buttons down its left side, one for each thing
## you do with your hands on the ground, and a bar along its bottom with the settings of
## the tool in hand. Both show only while a landscape is selected. The buttons are the
## dock's own tools (they are pressed and let go together).

## Group, label, tool, mode, editor icons to try in turn, what it does.
const TOOLS := [
	["Land", "Raise", "sculpt", 0, ["MoveUp", "ArrowUp"], "Raise: drag on the ground to push it up."],
	["Land", "Lower", "sculpt", 1, ["MoveDown", "ArrowDown"], "Lower: drag on the ground to dig it down."],
	["Land", "Smooth", "sculpt", 2, ["CurveInOut", "CurveLinear"], "Smooth: drag to smooth bumps away."],
	["Land", "Flatten", "sculpt", 3, ["CurveConstant", "ControlAlignTopWide"], "Flatten: drag to level the ground to where you first clicked."],
	["Paint", "Zones", "zone", -1, ["Paint", "CanvasItemMaterial"], "Zones: paint what grows where (meadow, woodland, rock, sand…)."],
	["Paint", "Colour", "surface", 0, ["ColorPick", "Color"], "Colour: paint colour straight onto the ground."],
	["Water", "Lake", "lake", -1, ["Sphere", "SphereShape3D", "CircleShape2D"], "Lake: paint a patch of ground and it becomes a lake."],
	["Water", "River", "river", -1, ["Curve3D", "Path3D"], "River: click points along its way, double-click to finish."],
	["Lines", "Path", "path", -1, ["CurveEdit", "Path2D"], "Path: click points along a footpath, double-click to finish."],
	["Lines", "Wall", "wall", -1, ["GridLayout", "StaticBody3D"], "Wall: click points along a stone wall, double-click to finish."],
	["Things", "Things", "prop", -1, ["PackedScene", "Add"], "Things: click to put the chosen thing on the ground."],
	["Things", "Remove", "prop_remove", -1, ["Remove", "Eraser"], "Remove: click near a thing to take it away."],
	["Level", "Level", "area", 0, ["Area3D", "Rectangle"], "Level: paint the part of the map the player can walk in."],
	["Level", "Erase", "area", 1, ["Eraser", "Clear"], "Erase: take ground away from the level."],
	["Level", "Flat spot", "pad", -1, ["CSGCylinder3D", "Circle", "CylinderMesh"], "Flat spot: click where a building goes; the ground is levelled and cleared."],
	["Level", "Start", "start", -1, ["Play", "Marker3D"], "Start: click where the player begins."],
	["Level", "Face", "look", -1, ["GuiVisibilityVisible", "Camera3D"], "Face: click the spot the player looks towards at the start."],
]

## What the bar says for each tool, and which of its settings it shows:
## s size, t strength, z zone picker, p thing picker.
const BAR := {
	"sculpt": ["", "Drag on the ground. Ctrl + wheel changes the size.", "st"],
	"zone": ["Zones", "Drag to paint what grows here. The land regrows when you let go.", "sz"],
	"surface": ["Colour", "Drag to paint the ground.", "st"],
	"lake": ["Lake", "Paint a patch of ground: it fills with water when you let go.", "s"],
	"river": ["River", "Click points along the river. Double-click or Enter to finish, Esc to cancel.", ""],
	"path": ["Path", "Click points along the path. Double-click or Enter to finish, Esc to cancel.", ""],
	"wall": ["Wall", "Click points along the wall. Double-click or Enter to finish, Esc to cancel.", ""],
	"fence": ["Fence", "Click points along the fence. Double-click or Enter to finish, Esc to cancel.", ""],
	"prop": ["Things", "Click on the ground to put one down.", "p"],
	"prop_remove": ["Remove", "Click near a thing to take it away.", ""],
	"area": ["Level", "Drag to paint where the player can walk. Outside shows red. Shift swaps paint and erase.", "s"],
	"pad": ["Flat spot", "Click where a building goes. Shift + click removes one.", ""],
	"start": ["Start", "Click where the player begins.", ""],
	"look": ["Face", "Click the spot the player looks towards at the start.", ""],
	"place": ["Place", "Click to mark a place. Shift + click removes the nearest one.", ""],
}

## The Find land button was pressed.
signal found

var dock: Control
var side: PanelContainer
var bar: PanelContainer
var _title: Label
var _hint: Label
var _size: HSlider
var _size_val: Label
var _size_box: Control
var _strength: HSlider
var _strength_box: Control
var _zone: OptionButton
var _thing: OptionButton
var _syncing := false


func build(p_dock: Control) -> void:
	dock = p_dock
	side = PanelContainer.new()
	side.name = "VistaTools"
	side.theme = VistaStyle.make_theme()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	side.add_child(col)
	var find := Button.new()
	find.text = "Find land"
	find.tooltip_text = "Lost? Turns the view to look at your land."
	find.add_theme_font_size_override("font_size", 10)
	find.focus_mode = Control.FOCUS_NONE
	var fic := VistaStyle.icon("CenterView")
	if fic == null:
		fic = VistaStyle.icon("Search")
	if fic:
		find.icon = fic
	find.pressed.connect(func(): found.emit())
	col.add_child(find)
	var group := ""
	var grid: GridContainer = null
	for t in TOOLS:
		if str(t[0]) != group:
			group = str(t[0])
			var gl := Label.new()
			gl.text = group.to_upper()
			gl.add_theme_font_size_override("font_size", 9)
			gl.add_theme_color_override("font_color", VistaStyle.text_muted())
			gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(gl)
			grid = GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 2)
			grid.add_theme_constant_override("v_separation", 2)
			col.add_child(grid)
		var b := Button.new()
		b.toggle_mode = true
		b.text = str(t[1])
		b.tooltip_text = str(t[5])
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.custom_minimum_size = Vector2(58, 44)
		b.add_theme_font_size_override("font_size", 10)
		b.focus_mode = Control.FOCUS_NONE
		for nm in t[4]:
			var ic := VistaStyle.icon(nm)
			if ic:
				b.icon = ic
				break
		var tool_id: String = t[2]
		var mode: int = t[3]
		b.toggled.connect(func(on: bool):
			if on:
				dock.call("_set_tool", tool_id, mode)
			elif dock.get("tool") == tool_id and (mode < 0 or int(dock.get("brush_mode")) == mode):
				dock.call("_set_tool", ""))
		dock.call("register_tool_button", b, tool_id, mode)
		grid.add_child(b)

	bar = PanelContainer.new()
	bar.name = "VistaToolBar"
	bar.theme = side.theme
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	bar.add_child(row)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 15)
	row.add_child(_title)
	_size_box = _slider_box(row, "Size", 1.0, 300.0, 0.5, func(v: float):
		if not _syncing:
			dock.set("brush_size", v))
	_size = _size_box.get_child(1)
	_size_val = _size_box.get_child(2)
	_strength_box = _slider_box(row, "Strength", 0.05, 2.0, 0.05, func(v: float):
		if not _syncing:
			dock.set("brush_strength", v)
			dock.set("surface_strength", clampf(v, 0.05, 1.0)))
	_strength = _strength_box.get_child(1)
	_zone = OptionButton.new()
	_zone.tooltip_text = "What to paint."
	_zone.item_selected.connect(func(i: int): dock.set("zone_value", int(_zone.get_item_metadata(i))))
	row.add_child(_zone)
	_thing = OptionButton.new()
	_thing.tooltip_text = "What to put down."
	for nm in dock.get("PROP_NAMES"):
		_thing.add_item(str(nm))
	_thing.item_selected.connect(func(i: int): dock.set("prop_source", i))
	row.add_child(_thing)
	_hint = Label.new()
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.clip_text = true
	_hint.add_theme_color_override("font_color", VistaStyle.text_muted())
	row.add_child(_hint)
	var done := Button.new()
	done.text = "Done"
	done.tooltip_text = "Puts the tool down (Esc does the same)."
	done.pressed.connect(func(): dock.call("_set_tool", ""))
	row.add_child(done)
	dock.connect("tool_set", func(_id: String, _mode: int): sync())
	sync()


func _slider_box(parent: Control, label: String, lo: float, hi: float, step: float, changed: Callable) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var l := Label.new()
	l.text = label
	box.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.exp_edit = hi > 50.0
	s.custom_minimum_size = Vector2(110, 0)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_NONE
	s.value_changed.connect(changed)
	box.add_child(s)
	var v := Label.new()
	v.custom_minimum_size.x = 44
	box.add_child(v)
	s.value_changed.connect(func(x: float): v.text = ("%d m" % roundi(x)) if hi > 50.0 else ("%d%%" % roundi(x * 100.0)))
	parent.add_child(box)
	return box


## Shows or hides both (with a landscape selected or not).
func set_shown(on: bool) -> void:
	if side:
		side.visible = on
	sync()


## Brings the bar in step with the tool in hand and its settings.
func sync() -> void:
	if bar == null or dock == null:
		return
	var id := str(dock.get("tool"))
	bar.visible = side.visible and id != "" and BAR.has(id)
	if not bar.visible:
		return
	var spec: Array = BAR[id]
	var title := str(spec[0])
	if id == "sculpt":
		title = ["Raise", "Lower", "Smooth", "Flatten", "Roughen", "Terrace", "Erode", "Noise", "Mountain", "Ridge", "Valley"][clampi(int(dock.get("brush_mode")), 0, 10)]
	elif id == "area" and int(dock.get("brush_mode")) == 1:
		title = "Erase level"
	_title.text = title
	_hint.text = str(spec[1])
	_hint.tooltip_text = str(spec[1])
	_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	var shows := str(spec[2])
	_size_box.visible = "s" in shows
	_strength_box.visible = "t" in shows
	_zone.visible = "z" in shows
	_thing.visible = "p" in shows
	_syncing = true
	_size.value = float(dock.get("brush_size"))
	_size_val.text = "%d m" % roundi(_size.value)
	_strength.value = float(dock.get("brush_strength")) if id == "sculpt" else float(dock.get("surface_strength"))
	_syncing = false
	if _zone.visible:
		_zone.clear()
		var land: Object = dock.get("land")
		var names: PackedStringArray = land.call("zone_names") if land != null and is_instance_valid(land) else PackedStringArray(VistaRecipe.ZONE_NAMES)
		_zone.add_item("Automatic")
		_zone.set_item_metadata(0, 0)
		for k in names.size():
			_zone.add_item(names[k])
			_zone.set_item_metadata(k + 1, k + 1)
		_zone.select(clampi(int(dock.get("zone_value")), 0, _zone.item_count - 1))
	if _thing.visible:
		_thing.select(clampi(int(dock.get("prop_source")), 0, _thing.item_count - 1))


## The brush's size changed in the 3D view (Ctrl + wheel).
func size_changed() -> void:
	if bar and bar.visible:
		_syncing = true
		_size.value = float(dock.get("brush_size"))
		_size_val.text = "%d m" % roundi(_size.value)
		_syncing = false

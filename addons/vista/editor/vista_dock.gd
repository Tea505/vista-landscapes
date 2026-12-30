@tool
extends VBoxContainer
## The Landscape dock: pick a landscape, press Create, then work through the steps.

var plugin: EditorPlugin
var land: VistaLandscape

# tool state read by the plugin
var tool := ""            # "", sculpt, zone, path, river, road, wall, fence, hedge, power, edit_lines, pond, prop, prop_remove
var brush_mode := 0
var brush_size := 18.0
var brush_strength := 1.0
var brush_falloff := 0
var brush_square := false
var stamp_kind := 0
var stamp_height := 40.0
var ramp_width := 8.0
var lake_depth := 3.0
var lake_shore := 6.0
var filter_on := false
var filter_slope := Vector2(0.0, 90.0)
var filter_height := Vector2(-200.0, 2000.0)
const FALLOFF_NAMES := ["Soft", "Smooth", "Hard edge", "Flat top"]
var _size_spins: Array = []
var _last_size := -1.0
var terrace_step := 3.0
var zone_value := 1
var surface_color := Color(0.75, 0.6, 0.45)
var surface_strength := 0.6
var ground_view := 0
var contour_step := 5.0
var prop_source := 0
var prop_turn := true
var prop_scale := Vector2(0.8, 1.25)
var bake_navigation := true
var pond_fill := 0.9
var walk_from_view := true
var place_name := ""
var place_icon := 0
var _place_list: ItemList
const PLACE_ICONS := ["Pin", "Start (player begins here)", "Camp", "Cave", "Tower", "Treasure", "Town", "Danger"]
var import_min := 0.0
var import_max := 200.0

const PROP_BUILTINS := ["builtin:boulder", "builtin:stump", "builtin:cairn", "builtin:log"]
const PROP_NAMES := ["Boulder", "Tree stump", "Cairn", "Fallen log", "Selected file in FileSystem"]

var _controls := {}
## Settings most landscapes never need: their rows show only with "Advanced" switched on
## (remembered in the editor's settings), so the tabs are shorter.
const ADVANCED := ["detail", "base_height", "edge_cover", "horizon_hills", "edge_thicket", "edge_blend", "ridges", "warp",
	"erosion_quality", "fine_detail", "gpu_erosion", "import_strength", "import_erode", "river_meander", "water_clarity",
	"shore_waves", "rock_slope", "shore_width", "sand_ripples", "base_look", "litter_radius", "cliff_spread", "rock_beds",
	"forest_edge_width", "path_width", "road_width", "palm_share", "cliff_density", "tree_billboards", "deadwood",
	"ground_saturation", "high_cloud", "moon_phase", "cloud_shadows", "day_length", "weather_changes", "weather_minutes",
	"crater_size", "spire_height",
	#
	"valley_width", "mesa_steps", "island_count", "crater_depth", "canyon_width", "river_depth", "conifer_share", "grass_height",
	"fog_distance"]
## Whole cards that show only with "Advanced" switched on: tools most
## landscapes are made without.
const ADVANCED_CARDS := ["Neighbouring maps", "Endless world", "Import a height map", "Holes for caves", "Your own zones",
	"Ground textures", "Models", "Mix two", "From a picture"]
var _adv_rows: Array = []
var _adv_cards: Array = []
var show_advanced := false
## The paragraphs that explain each group of controls show only with "Help" switched on
## (since 2.49; remembered in the editor's settings). Every control still says what it
## does when the mouse rests on it.
var show_help := false
var _help_rows: Array = []


func _adv(prop: String, ctrl: Control) -> void:
	if not (prop in ADVANCED) or _ctl_suffix != "":
		return
	var row: Control = ctrl.get_parent() if ctrl.get_parent() is HBoxContainer else ctrl
	_adv_rows.append(row)
	row.visible = show_advanced


func set_show_advanced(on: bool) -> void:
	show_advanced = on
	EditorInterface.get_editor_settings().set_setting("vista/show_advanced", on)
	for r in _adv_rows:
		if is_instance_valid(r):
			(r as Control).visible = on
	for c in _adv_cards:
		if is_instance_valid(c):
			(c as Control).visible = on
	if _find_box and _find_box.text != "":
		_find(_find_box.text)


func set_show_help(on: bool) -> void:
	show_help = on
	EditorInterface.get_editor_settings().set_setting("vista/show_help", on)
	for r in _help_rows:
		if is_instance_valid(r):
			(r as Control).visible = on
## Added to a setting's name while building a second control for it (the simple page), so
## both are kept up to date: "relief" and "relief#simple".
var _ctl_suffix := ""
## Simple: one page with the handful of controls most landscapes need. Otherwise every tab
## and the three panels at the bottom of the editor.
var simple_mode := true
var _simple_box: Control
var _mode_btns: Array[Button] = []
var _simple_water: EditorSpinSlider
var _built_note := ""
var _built_hash := 0
var _built_time := 0.0
var _preset_opt: OptionButton
var _blurb: Label
var _create_btn: Button
var _progress: ProgressBar
var _status: Label
var _tabs: TabContainer
var _tool_group := ButtonGroup.new()
var _tool_buttons := {}
var _tool_btn_list: Array = []
signal tool_set(id: String, mode: int)
var _hint: Label
var _message := ""
var _message_time := 0.0
var _no_land: Label
var _pickers := {}
var _map: MapView
var _auto_label: Label
var _preset_ids: Array[String] = []
var _preset_name: LineEdit
var _neighbour_buttons := {}
var _zone_opt: OptionButton
var _zone_list: ItemList
var _import_label: Label
var _area_label: Label
var _area_dialog: EditorFileDialog
var _area_save_dialog: EditorFileDialog
var scatter_count := 12
var scatter_apart := 60.0
var pad_radius := 12.0
var pad_blend := 8.0
var pad_flatten := true
var pad_clear := true
var pad_pave := false
var _import_dialog: EditorFileDialog
var _polyhaven: AcceptDialog

const FEATURE_TOOLS := {"wall": 0, "fence": 1, "hedge": 2, "power": 3}

const USER_PRESETS := "res://vista_presets"


## The overview map: the land seen from straight above (ground, water, rivers and roads)
## in a rounded frame, with a north badge, a scale bar and the editor camera's view.
class MapView extends Control:
	var land: VistaLandscape
	var texture: Texture2D

	func _init() -> void:
		custom_minimum_size = Vector2(132, 132)

	func _draw() -> void:
		if texture == null:
			return
		var r := image_rect()
		var sh := StyleBoxFlat.new()
		sh.bg_color = Color(0, 0, 0, 0.35)
		sh.set_corner_radius_all(8)
		sh.shadow_color = Color(0, 0, 0, 0.4)
		sh.shadow_size = 7
		sh.shadow_offset = Vector2(0, 2)
		sh.anti_aliasing = true
		draw_style_box(sh, r)
		draw_texture_rect(texture, r, false)
		# a soft darkening toward the frame
		VistaStyle.draw_fade(self, Rect2(r.position, Vector2(r.size.x, r.size.y * 0.22)), Color(0, 0, 0, 0.22), Color(0, 0, 0, 0))
		VistaStyle.draw_fade(self, Rect2(r.position + Vector2(0, r.size.y * 0.7), Vector2(r.size.x, r.size.y * 0.3)), Color(0, 0, 0, 0), Color(0, 0, 0, 0.35))
		var rim := StyleBoxFlat.new()
		rim.draw_center = false
		rim.set_corner_radius_all(8)
		rim.set_border_width_all(1)
		rim.border_color = Color(1, 1, 1, 0.2)
		rim.anti_aliasing = true
		draw_style_box(rim, r)
		var f := get_theme_default_font()
		var fb := VistaStyle._font()
		# north
		var nc := r.position + Vector2(r.size.x - 13.0, 13.0)
		draw_circle(nc, 9.0, Color(0, 0, 0, 0.5))
		draw_arc(nc, 9.0, 0.0, TAU, 24, Color(1, 1, 1, 0.25), 1.0, true)
		var nw := fb.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		draw_string(fb, nc + Vector2(-nw * 0.5, 4.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, VistaStyle.ACCENT_2)
		# scale bar: a round length near a quarter of the map
		if land and is_instance_valid(land) and land.size > 0.0:
			var px_per_m := r.size.x / land.size
			var best := 10.0
			for L in [10.0, 20.0, 50.0, 100.0, 200.0, 250.0, 500.0, 1000.0, 2000.0, 5000.0]:
				if L * px_per_m <= r.size.x * 0.32:
					best = L
			var bl := best * px_per_m
			var p0 := r.position + Vector2(9.0, r.size.y - 9.0)
			var line := PackedVector2Array([p0 + Vector2(0, -4), p0, p0 + Vector2(bl, 0), p0 + Vector2(bl, -4)])
			draw_polyline(line, Color(0, 0, 0, 0.55), 3.0, true)
			draw_polyline(line, Color(1, 1, 1, 0.92), 1.4, true)
			var txt := ("%d km" % int(best / 1000.0)) if best >= 1000.0 else ("%d m" % int(best))
			VistaStyle.draw_text(self, f, p0 + Vector2(0, -7), txt, 10, Color(1, 1, 1, 0.92))
		# the editor camera: a soft cone of view and a jade arrow
		if land == null or not is_instance_valid(land) or not land.is_inside_tree():
			return
		var cam := land.current_camera()
		if cam == null:
			return
		var lp := land.global_transform.affine_inverse() * cam.global_position
		var fwd := land.global_transform.basis.inverse() * -cam.global_basis.z
		var p := r.position + Vector2((lp.x / land.size + 0.5) * r.size.x, (lp.z / land.size + 0.5) * r.size.y)
		if not r.grow(8).has_point(p):
			return
		var d := Vector2(fwd.x, fwd.z)
		if d.length() < 0.001:
			d = Vector2(0, -1)
		d = d.normalized()
		var half := deg_to_rad(clampf(cam.fov, 20.0, 120.0) * 0.5)
		var reach := r.size.x * 0.22
		var cone := PackedVector2Array([p])
		for i in 9:
			cone.append(p + d.rotated(-half + 2.0 * half * i / 8.0) * reach)
		var cc := PackedColorArray()
		cc.append(Color(VistaStyle.ACCENT, 0.45))
		for i in 9:
			cc.append(Color(VistaStyle.ACCENT, 0.0))
		draw_polygon(cone, cc)
		var side := Vector2(-d.y, d.x)
		var tri := PackedVector2Array([p + d * 8.0, p - d * 4.0 + side * 5.0, p - d * 2.0, p - d * 4.0 - side * 5.0])
		draw_colored_polygon(tri, VistaStyle.ACCENT.lightened(0.2))
		tri.append(tri[0])
		draw_polyline(tri, Color(0.02, 0.08, 0.06, 0.9), 1.2, true)

	func image_rect() -> Rect2:
		var s := minf(size.x, size.y)
		return Rect2(Vector2(0.0, (size.y - s) * 0.5), Vector2(s, s))


## The overview's numbers beside the map.
func _make_map_stats() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 3)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for key in ["Size", "Ground", "Water", "Rivers", "Seed"]:
		var k := Label.new()
		k.text = key.to_upper()
		k.add_theme_font_size_override("font_size", 9)
		k.add_theme_color_override("font_color", VistaStyle.text_muted())
		g.add_child(k)
		var v := Label.new()
		v.name = key
		v.text = "–"
		v.clip_text = true
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_font_size_override("font_size", 12)
		var f := VistaStyle.bold_font()
		if f:
			v.add_theme_font_override("font", f)
		g.add_child(v)
	return g


func _update_map_stats() -> void:
	if _map_stats == null or land == null or not is_instance_valid(land):
		return
	var lo := INF
	var hi := -INF
	for h in land.heights:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	if land.heights.is_empty():
		lo = 0.0
		hi = 0.0
	var size_txt := "%d m" % int(land.size) if land.size < 1000.0 else "%.1f km" % (land.size / 1000.0)
	(_map_stats.get_node("Size") as Label).text = size_txt + " square"
	(_map_stats.get_node("Ground") as Label).text = "%d to %d m" % [roundi(lo), roundi(hi)]
	(_map_stats.get_node("Water") as Label).text = ("sea at %d m" % roundi(land.water_level)) if land.water_level > -999.0 else "no sea"
	(_map_stats.get_node("Rivers") as Label).text = str(land.river_surfaces.size()) if land.river_surfaces.size() > 0 else "none"
	(_map_stats.get_node("Seed") as Label).text = str(land.recipe.seed) if land.recipe else "–"


## The overview with rounded corners (the frame is drawn over it).
static func _rounded_map(src: Image, radius_px: int) -> ImageTexture:
	var img := src.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var r := clampi(radius_px, 1, mini(w, h) / 2)
	for cy in [0, h - r]:
		for cx in [0, w - r]:
			var ox: float = cx + (r if cx == 0 else 0)
			var oy: float = cy + (r if cy == 0 else 0)
			for y in range(cy, cy + r):
				for x in range(cx, cx + r):
					var d := Vector2(x + 0.5 - ox, y + 0.5 - oy).length() - r
					if d > -1.0:
						var c := img.get_pixel(x, y)
						c.a *= clampf(-d, 0.0, 1.0)
						img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func _init() -> void:
	name = "Landscape"
	custom_minimum_size = Vector2(250, 300)
	_tool_group.allow_unpress = true


func _ready() -> void:
	_build_ui()
	set_landscape(null)


# ================================================================== UI construction
var _cards: Array = []
var _card_group := ButtonGroup.new()
var _gallery: GridContainer
var _map_card: Control
var _start_title: Label
var _gallery_btn: Button
var _gallery_open := true
var _map_open := true
## Panels for the bottom of the editor (beside Output): [title, control, what it holds].
var bottom_panels: Array = []
var _tab_names: Array[String] = []
var _more_row: HBoxContainer
const SECTIONS := ["Earth", "Never were", "Yours"]
var _section := 0
var _section_row: HBoxContainer
var _section_btns: Array[Button] = []
var _biome_number: EditorSpinSlider
var _mix_a: OptionButton
var _mix_b: OptionButton
var _mix_t: EditorSpinSlider
var _biome_name: LineEdit
var _ground_pickers: Array[ColorPickerButton] = []
var _picture_dialog: EditorFileDialog
var _sound_rows := {}          # part id -> [EditorResourcePicker, EditorSpinSlider]
var _own_sounds: VBoxContainer
var _own_sounds_key := ""
var _banner: VistaStyle.Banner
var _map_body: HBoxContainer
var _map_stats: GridContainer
var _map_fold: Button


func _fold_button(cb: Callable) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_color_override("font_color", VistaStyle.text_muted())
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(cb)
	return b


func _set_fold_text(b: Button, open: bool, closed_text: String) -> void:
	b.text = ("Hide  ▴" if open else closed_text + "  ▾")


func _set_gallery_open(open: bool) -> void:
	_gallery_open = open
	_gallery.visible = open
	_section_row.visible = open
	_blurb.visible = open
	_set_fold_text(_gallery_btn, open, "Change")
	var id := _preset_ids[_preset_opt.selected] if _preset_opt.selected >= 0 and _preset_opt.selected < _preset_ids.size() else ""
	_start_title.text = "Start from" if open else "Start from:  " + str(VistaPresets.NAMES.get(id, id.get_file().get_basename().capitalize()))


## A panel in the dock's card style holding a column; returns the column.
func _card(parent: Control, title := "", gold := false) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", VistaStyle.callout() if gold else VistaStyle.card())
	pc.set_meta("title", title)
	parent.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	pc.add_child(v)
	if title != "":
		v.add_child(_card_title(title))
	return v


const HEADING_ICONS := {"Around the map": "Environment", "Neighbouring maps": "GridMap", "Endless world": "WorldEnvironment",
	"My landscapes": "Favorites", "Landforms": "PrismMesh", "Import a height map": "Image", "Sculpt by hand": "Edit",
	"Stamps": "Duplicate", "Slopes and ramps": "CurveEdit", "Rivers": "Path3D", "Paint a lake": "Paint",
	"Ponds and lakes at any height": "PlaneMesh", "Water look": "StandardMaterial3D", "Paint zones": "Paint",
	"Your own zones": "ColorPick", "Shores": "Curve", "Tree bases": "MultiMeshInstance3D", "Cliff feet and tops": "MeshInstance3D",
	"Forest edges": "MultiMesh", "Paths": "Path3D", "Roads and bridges": "CSGPolygon3D",
	"Walls, fences, hedges and power lines": "StaticBody3D", "Edit drawn lines": "CurveEdit", "Tree kinds": "MultiMeshInstance3D",
	"Ground textures": "Texture2D", "Models": "PackedScene", "Named places": "Marker3D", "In the game": "PlayScene",
	"Try it and ship it": "Play", "Start from": "Environment", "Overview": "Camera3D",
	"Invent a biome": "RandomNumberGenerator", "Mix two": "Blend", "From a picture": "Image", "Plants and ground": "Paint",
	"Sky and light": "DirectionalLight3D", "Glow": "OmniLight3D", "Unearthly land": "PrismMesh",
	"Paint the surface": "CanvasItemMaterial", "Holes for caves": "CSGSphere3D", "Views of the ground": "Camera3D",
	"Air and weather": "WorldEnvironment", "Plants and animals": "MultiMeshInstance3D", "Water": "PlaneMesh",
	"Underfoot": "CharacterBody3D", "What you do": "ToolSelect", "What you added": "AudioStreamPlayer3D",
	"Light and weather": "DirectionalLight3D"}


## A card's title: an icon in a small jade tile, the words, and a fine rule fading out under them.
func _card_title(text: String) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	v.add_child(row)
	var tile := _icon_tile(text)
	if tile:
		row.add_child(tile)
	var l := _title_label(text)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	v.add_child(_Rule.new())
	return v


## The section's icon in a small jade tile, or null when the editor has no such icon.
func _icon_tile(heading: String) -> Control:
	var ic := VistaStyle.glyph(str(HEADING_ICONS.get(heading, "")))
	if ic == null:
		return null
	var tile := PanelContainer.new()
	var sb := VistaStyle.box(Color(VistaStyle.ACCENT, 0.16), 5, Color(VistaStyle.ACCENT, 0.35), 1, 3)
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	tile.add_theme_stylebox_override("panel", sb)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tr := TextureRect.new()
	tr.texture = ic
	tr.custom_minimum_size = Vector2(14, 14)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.modulate = VistaStyle.ACCENT.lightened(0.35) if VistaStyle.dark else VistaStyle.ACCENT.darkened(0.3)
	tile.add_child(tr)
	return tile


## A hairline that fades out to the right.
class _Rule extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(0, 1)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := Color(1, 1, 1, 0.12) if VistaStyle.dark else Color(0, 0, 0, 0.12)
		VistaStyle.draw_fade_h(self, Rect2(0, 0, size.x, 1), c, Color(c, 0.0))


func _title_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	var f := VistaStyle.bold_font()
	if f:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", VistaStyle.ACCENT.lightened(0.35) if VistaStyle.dark else VistaStyle.ACCENT.darkened(0.45))
	return l


func _build_ui() -> void:
	var es0 := EditorInterface.get_editor_settings()
	show_advanced = bool(es0.get_setting("vista/show_advanced")) if es0.has_setting("vista/show_advanced") else false
	show_help = bool(es0.get_setting("vista/show_help")) if es0.has_setting("vista/show_help") else false
	_adv_rows.clear()
	_adv_cards.clear()
	_help_rows.clear()
	theme = VistaStyle.make_theme()
	add_theme_constant_override("separation", 8)
	_banner = VistaStyle.Banner.new()
	add_child(_banner)
	simple_mode = _saved_mode()
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 4)
	add_child(mode_row)
	var mode_group := ButtonGroup.new()
	for mi in 2:
		var mbtn := Button.new()
		mbtn.text = ["Easy", "Everything"][mi]
		mbtn.tooltip_text = ["Six steps from an empty scene to a level you can walk in.", "Every tab, and the Biome, Sounds and Game panels at the bottom of the editor."][mi]
		mbtn.toggle_mode = true
		mbtn.button_group = mode_group
		mbtn.button_pressed = simple_mode == (mi == 0)
		mbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mbtn.add_theme_font_size_override("font_size", 12)
		mbtn.pressed.connect(func(): set_simple_mode(mi == 0))
		mode_row.add_child(mbtn)
		_mode_btns.append(mbtn)
	# start from: a gallery of little paintings of the landscapes (folds away while a
	# landscape is being edited, to leave room for the tabs)
	var head := _card(self)
	var hrow := HBoxContainer.new()
	head.add_child(hrow)
	hrow.add_theme_constant_override("separation", 7)
	var sic := _icon_tile("Start from")
	if sic:
		hrow.add_child(sic)
	_start_title = _title_label("Start from")
	_start_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_title.clip_text = true
	hrow.add_child(_start_title)
	_gallery_btn = _fold_button(func(): _set_gallery_open(not _gallery_open))
	hrow.add_child(_gallery_btn)
	_preset_opt = OptionButton.new()
	_preset_opt.visible = false
	head.add_child(_preset_opt)
	_section_row = HBoxContainer.new()
	_section_row.add_theme_constant_override("separation", 4)
	head.add_child(_section_row)
	var sg := ButtonGroup.new()
	var tips := ["Landscapes of this world.", "Invented lands: other skies, other plants, things that glow.", "Landscapes and biomes you saved (My landscapes on the World tab)."]
	for si in SECTIONS.size():
		var sb := Button.new()
		sb.text = SECTIONS[si]
		sb.toggle_mode = true
		sb.button_group = sg
		sb.tooltip_text = tips[si]
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.add_theme_font_size_override("font_size", 12)
		sb.pressed.connect(func(): _show_section(si))
		_section_row.add_child(sb)
		_section_btns.append(sb)
	_gallery = GridContainer.new()
	_gallery.columns = 3
	_gallery.add_theme_constant_override("h_separation", 6)
	_gallery.add_theme_constant_override("v_separation", 6)
	head.add_child(_gallery)
	resized.connect(func(): _gallery.columns = clampi(int((size.x - 30.0) / 100.0), 2, 6))
	_fill_presets()
	_preset_opt.item_selected.connect(func(_i): _update_blurb())
	_blurb = Label.new()
	_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_blurb.add_theme_color_override("font_color", VistaStyle.text_muted())
	head.add_child(_blurb)
	_create_btn = Button.new()
	_create_btn.text = "Create landscape"
	_create_btn.icon = VistaStyle.icon("Add")
	_create_btn.custom_minimum_size.y = 34
	_create_btn.tooltip_text = "Builds the chosen landscape. With a landscape selected, replaces it (one undo step)."
	_create_btn.pressed.connect(func(): plugin.create_landscape(_preset_ids[_preset_opt.selected]))
	_primary(_create_btn)
	head.add_child(_create_btn)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size.y = 6
	_progress.show_percentage = false
	_progress.max_value = 1.0
	head.add_child(_progress)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", VistaStyle.text_muted())
	_status.add_theme_font_size_override("font_size", 12)
	head.add_child(_status)
	var mapc := _card(self)
	_map_card = mapc.get_parent()
	var mrow := HBoxContainer.new()
	mapc.add_child(mrow)
	mrow.add_theme_constant_override("separation", 7)
	var mic := _icon_tile("Overview")
	if mic:
		mrow.add_child(mic)
	var mt := _title_label("Overview")
	mt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mrow.add_child(mt)
	var mb := _fold_button(func(): _map_open = not _map_open; _set_fold_text(_map_fold, _map_open, "Show"))
	_map_fold = mb
	mrow.add_child(mb)
	_map_open = not simple_mode
	_set_fold_text(mb, _map_open, "Show")
	_map_body = HBoxContainer.new()
	_map_body.add_theme_constant_override("separation", 12)
	mapc.add_child(_map_body)
	_map = MapView.new()
	_map.tooltip_text = "The map from above. North is up; the jade arrow is the editor camera."
	_map_body.add_child(_map)
	_map_stats = _make_map_stats()
	_map_body.add_child(_map_stats)
	_no_land = Label.new()
	_no_land.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_no_land.text = "Open a 3D scene, pick a landscape above and press Create landscape. Select an existing Landscape node to edit it."
	_no_land.add_theme_stylebox_override("normal", VistaStyle.callout())
	add_child(_no_land)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_stylebox_override("normal", VistaStyle.callout())
	add_child(_hint)

	var simple_scroll := ScrollContainer.new()
	simple_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	simple_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(simple_scroll)
	_simple_box = simple_scroll
	var sbox := VBoxContainer.new()
	sbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	simple_scroll.add_child(sbox)
	_ctl_suffix = "#simple"
	_tab_simple(sbox)
	_ctl_suffix = ""
	_cardify(sbox)

	_find_box = LineEdit.new()
	_find_box.placeholder_text = "Find a setting…"
	_find_box.clear_button_enabled = true
	_find_box.tooltip_text = "Type part of a setting's name or what it does (shadow, river, grass…): only the matching settings are shown, the advanced ones too."
	_find_box.text_changed.connect(_find)
	_find_box.visible = false
	add_child(_find_box)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_tabs)
	# The dock keeps what you do with your hands in the 3D view. What you set once and
	# tune now and then (the biome, the sounds, the game) lives in panels at the bottom
	# of the editor, beside Output, where it can spread out in columns.
	var pages := [["World", _tab_world, ["Environment", "WorldEnvironment"]], ["Land", _tab_land, ["CurveEdit", "Curve"]],
		["Water", _tab_water, ["FogVolume", "Fog", "Environment"]], ["Zones", _tab_zones, ["Paint", "CanvasItemMaterial", "ColorPick"]],
		["Edges", _tab_edges, ["Path3D", "Curve3D"]], ["Details", _tab_details, ["MultiMeshInstance3D", "MultiMesh"]],
		["Props", _tab_props, ["PackedScene", "Node3D"]]]
	for i in pages.size():
		var box := _tab(pages[i][0])
		(pages[i][1] as Callable).call(box)
		_cardify(box)
		_tab_names.append(pages[i][0])
		_tabs.set_tab_tooltip(i, pages[i][0])
		for nm in pages[i][2]:
			var ic := VistaStyle.icon(nm)
			if ic:
				_tabs.set_tab_icon(i, ic)
				break
	_show_tab_names()
	_tabs.tab_changed.connect(func(_t): _show_tab_names())
	for bp in [["Biome", _tab_biome, "What the land is made of: colours, sky, glow, unearthly shapes, and the biome makers."],
			["Sounds", _tab_sounds, "A slot for your own sound on every part of the landscape."],
			["Game", _tab_review, "Time of day, season and weather, what runs in the game, trying it and shipping it."]]:
		var bbox := VBoxContainer.new()
		(bp[1] as Callable).call(bbox)
		_cardify(bbox)
		bottom_panels.append([bp[0], _columns(bbox, bp[0]), bp[2]])
	# shortcuts to those panels
	_more_row = HBoxContainer.new()
	_more_row.add_theme_constant_override("separation", 4)
	var more_lbl := Label.new()
	more_lbl.text = "Below:"
	more_lbl.tooltip_text = "More of Vista lives in panels at the bottom of the editor, beside Output."
	more_lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	more_lbl.add_theme_color_override("font_color", VistaStyle.text_muted())
	more_lbl.add_theme_font_size_override("font_size", 12)
	_more_row.add_child(more_lbl)
	for bp in bottom_panels:
		var more_btn := Button.new()
		more_btn.text = bp[0]
		more_btn.tooltip_text = "Opens the %s panel at the bottom of the editor. %s" % [bp[0], bp[2]]
		more_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		more_btn.add_theme_font_size_override("font_size", 12)
		var bottom_panel: Control = bp[1]
		more_btn.pressed.connect(func(): plugin.show_bottom_panel(bottom_panel))
		_more_row.add_child(more_btn)
	var adv := CheckButton.new()
	adv.text = "Advanced"
	adv.tooltip_text = "Shows the settings and tools most landscapes never need: about fifty settings (erosion quality, edge and horizon controls, widths of paths and shores, day length and the like) and the cards for neighbouring maps, an endless world, height map import, holes, zones of your own, your own textures and models, and two of the biome makers. Off, the tabs are shorter."
	adv.add_theme_font_size_override("font_size", 12)
	adv.set_pressed_no_signal(show_advanced)
	adv.toggled.connect(set_show_advanced)
	_more_row.add_child(adv)
	var help := CheckButton.new()
	help.text = "Help"
	help.tooltip_text = "Shows a few lines of explanation at the top of each group of controls. Off, the tabs are shorter; every control still says what it does when the mouse rests on it."
	help.add_theme_font_size_override("font_size", 12)
	help.set_pressed_no_signal(show_help)
	help.toggled.connect(set_show_help)
	_more_row.add_child(help)
	add_child(_more_row)
	_tabs.tab_changed.connect(func(_t): _set_tool(""))
	var foot := Label.new()
	foot.text = "Vista Landscapes v%s (%s)  ·  F3 in the game for the debug overlay" % [VistaStyle.VERSION, VistaStyle.BUILD]
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.add_theme_font_size_override("font_size", 11)
	foot.add_theme_color_override("font_color", VistaStyle.text_muted())
	add_child(foot)
	_update_blurb()


## Groups a tab's rows into cards: each heading starts a new card with that title.
func _cardify(box: VBoxContainer) -> void:
	box.add_theme_constant_override("separation", 10)
	var items := box.get_children()
	for c in items:
		box.remove_child(c)
	var cur: VBoxContainer = null
	for c in items:
		if c.has_meta("vista_heading"):
			cur = _card(box, (c as Label).text)
			if (c as Label).text in ADVANCED_CARDS:
				# (the card as it stands in the box, whatever it is wrapped in)
				var holder: Node = cur
				while holder.get_parent() != null and holder.get_parent() != box:
					holder = holder.get_parent()
				_adv_cards.append(holder)
				(holder as Control).visible = show_advanced
			c.queue_free()
			continue
		if cur == null:
			cur = _card(box)
		cur.add_child(c)


## The accent look for the main action buttons.
func _primary(b: Button) -> void:
	var a := VistaStyle.ACCENT
	var n := VistaStyle.box(a.darkened(0.22), 8, a.lightened(0.1), 1, 10)
	n.shadow_color = Color(a, 0.28)
	n.shadow_size = 7
	n.shadow_offset = Vector2(0, 1)
	var h := VistaStyle.box(a.darkened(0.06), 8, a.lightened(0.35), 1, 10)
	h.shadow_color = Color(a, 0.45)
	h.shadow_size = 10
	h.shadow_offset = Vector2(0, 1)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", VistaStyle.box(a.darkened(0.38), 8, a, 1, 10))
	b.add_theme_color_override("font_color", Color(1, 1, 1))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("icon_normal_color", Color(1, 1, 1))
	var f := VistaStyle.bold_font()
	if f:
		b.add_theme_font_override("font", f)


## The quieter look for buttons that take things away.
func _danger(b: Button) -> void:
	var red := Color(0.92, 0.38, 0.35)
	b.add_theme_stylebox_override("normal", VistaStyle.box(Color(red, 0.08), 6, Color(red, 0.45), 1, 9))
	b.add_theme_stylebox_override("hover", VistaStyle.box(Color(red, 0.2), 6, red, 1, 9))
	b.add_theme_color_override("font_color", red.lightened(0.25) if VistaStyle.dark else red.darkened(0.3))
	b.add_theme_color_override("font_hover_color", red.lightened(0.4) if VistaStyle.dark else red.darkened(0.4))


## Only the tab you are on shows its name; the others are icons (hover for the name),
## so every tab fits the dock at once.
func _show_tab_names() -> void:
	for i in _tabs.get_tab_count():
		var has_icon := _tabs.get_tab_icon(i) != null
		_tabs.set_tab_title(i, _tab_names[i] if i == _tabs.current_tab or not has_icon else "")


## A page laid out for a wide, low panel: its cards side by side (scroll sideways for
## more), a long card's rows spread over two or three columns.
func _columns(box: VBoxContainer, title: String) -> Control:
	var root := MarginContainer.new()
	root.name = title
	root.theme = theme
	root.custom_minimum_size = Vector2(0, 300)
	for side in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + side, 6)
	var empty := Label.new()
	empty.name = "Empty"
	empty.text = "Select a Landscape node to use this panel."
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty.add_theme_color_override("font_color", VistaStyle.text_muted())
	root.add_child(empty)
	var body := HBoxContainer.new()
	body.name = "Body"
	body.add_theme_constant_override("separation", 8)
	body.visible = false
	root.add_child(body)
	# a list of the panel's sections down its left side: click one to bring it into view
	var nav_scroll := ScrollContainer.new()
	nav_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	nav_scroll.custom_minimum_size.x = 132
	body.add_child(nav_scroll)
	var nav := VBoxContainer.new()
	nav.add_theme_constant_override("separation", 2)
	nav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_scroll.add_child(nav)
	var sc := ScrollContainer.new()
	sc.name = "Scroll"
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(sc)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_child(row)
	for card in box.get_children():
		# one column per card; a long card spreads its rows over two or three columns of its own
		var inner: VBoxContainer = card.get_child(0) if card.get_child_count() > 0 else null
		var wide := 1
		if inner:
			var rows: Array[Node] = []
			var lead := true
			for c in inner.get_children():
				var is_title: bool = c.get_index() == 0 and c is VBoxContainer
				var is_note: bool = c is Label and (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF
				if is_title or (lead and is_note):
					continue
				lead = false
				rows.append(c)
			if rows.size() > 5:
				wide = mini(int(ceil(rows.size() / 5.0)), 3)
				var per := int(ceil(rows.size() / float(wide)))
				var split := HBoxContainer.new()
				split.add_theme_constant_override("separation", 14)
				var parts: Array[VBoxContainer] = []
				for k in wide:
					var part := VBoxContainer.new()
					part.add_theme_constant_override("separation", 6)
					part.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					part.custom_minimum_size.x = 310
					split.add_child(part)
					parts.append(part)
				for k in rows.size():
					inner.remove_child(rows[k])
					parts[mini(k / per, wide - 1)].add_child(rows[k])
				inner.add_child(split)
		var cs := ScrollContainer.new()
		cs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		cs.custom_minimum_size.x = 346.0 * wide + 14.0 * (wide - 1)
		cs.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_child(cs)
		box.remove_child(card)
		(card as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cs.add_child(card)
		var jump := Button.new()
		jump.text = str(card.get_meta("title", "")) if str(card.get_meta("title", "")) != "" else "About"
		jump.flat = true
		jump.alignment = HORIZONTAL_ALIGNMENT_LEFT
		jump.clip_text = true
		jump.tooltip_text = "Show " + jump.text
		jump.add_theme_font_size_override("font_size", 12)
		jump.add_theme_color_override("font_color", VistaStyle.text_muted())
		jump.add_theme_color_override("font_hover_color", VistaStyle.ACCENT.lightened(0.2) if VistaStyle.dark else VistaStyle.ACCENT.darkened(0.3))
		jump.pressed.connect(func(): sc.scroll_horizontal = int(cs.position.x))
		nav.add_child(jump)
	box.queue_free()
	return root


func _tab(title: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = title
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(sc)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(box)
	return box


## Starts a new card (see _cardify) with this title.
func _heading(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.set_meta("vista_heading", true)
	parent.add_child(l)


## A line of plain guidance that always shows (the Easy page's steps).
func _say(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", VistaStyle.text_muted())
	l.add_theme_font_size_override("font_size", 12)
	parent.add_child(l)


func _note(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", VistaStyle.text_muted())
	l.add_theme_font_size_override("font_size", 12)
	l.visible = show_help
	_help_rows.append(l)
	parent.add_child(l)


func _labeled(parent: Control, label: String, ctrl: Control, tip: String) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 110
	l.clip_text = true
	l.add_theme_color_override("font_color", Color(VistaStyle.text_muted(), 0.8))
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.tooltip_text = tip
	row.add_child(ctrl)
	parent.add_child(row)
	if _ctl_suffix == "":
		_find_rows.append([row, label.to_lower() + " " + tip.to_lower()])


## Every labelled setting of the full tabs: [row, its label and tip in lower case].
var _find_rows: Array = []
var _find_box: LineEdit


## Find a setting: shows only the rows whose name or tip holds what was typed, and opens
## the first tab that has one. Cleared, everything is as it was.
func _find(text: String) -> void:
	var q := text.strip_edges().to_lower()
	var first_tab := -1
	# (a search looks in the advanced cards too)
	for c in _adv_cards:
		if is_instance_valid(c):
			(c as Control).visible = show_advanced or q != ""
	for fr in _find_rows:
		var row: Control = fr[0]
		if not is_instance_valid(row):
			continue
		var adv_hidden := (row in _adv_rows) and not show_advanced
		if q == "":
			row.visible = not adv_hidden
			continue
		var hit: bool = str(fr[1]).contains(q)
		# (a search reaches the advanced settings too: looking for one by name is asking for it)
		row.visible = hit
		if hit and first_tab < 0:
			var nd: Node = row
			while nd and nd.get_parent() != _tabs:
				nd = nd.get_parent()
			if nd:
				first_tab = nd.get_index()
	if first_tab >= 0 and q != "":
		var cur_has := false
		for fr in _find_rows:
			var row2: Control = fr[0]
			if is_instance_valid(row2) and row2.visible:
				var nd2: Node = row2
				while nd2 and nd2.get_parent() != _tabs:
					nd2 = nd2.get_parent()
				if nd2 and nd2.get_index() == _tabs.current_tab:
					cur_has = true
					break
		if not cur_has:
			_tabs.current_tab = first_tab


func _spin(min_v: float, max_v: float, step: float, suffix: String) -> EditorSpinSlider:
	var s := EditorSpinSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.suffix = suffix
	s.allow_greater = false
	return s


func _num(parent: Control, prop: String, label: String, min_v: float, max_v: float, step: float, suffix: String, tip: String) -> EditorSpinSlider:
	var s := _spin(min_v, max_v, step, suffix)
	s.value_changed.connect(func(v): set_value(prop, int(v) if step >= 1.0 and typeof(land.recipe.get(prop)) == TYPE_INT else v))
	_controls[prop + _ctl_suffix] = s
	_labeled(parent, label, s, tip)
	_adv(prop, s)
	return s


func _opt(parent: Control, prop: String, label: String, items: Array, tip: String, values: Array = []) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	if values.is_empty():
		o.item_selected.connect(func(i): set_value(prop, i))
	else:
		o.set_meta("values", values)
		o.item_selected.connect(func(i): set_value(prop, values[i]))
	_controls[prop + _ctl_suffix] = o
	_labeled(parent, label, o, tip)
	_adv(prop, o)
	return o


func _check(parent: Control, prop: String, label: String, tip: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = label
	c.tooltip_text = tip
	c.toggled.connect(func(on): set_value(prop, on))
	_controls[prop] = c
	parent.add_child(c)
	_adv(prop, c)
	return c


const BUTTON_ICONS := [["Import", "Load"], ["Browse Poly Haven", "AssetLib"], ["Walk it", "Play"], ["Bake", "Bake"],
	["Export", "Save"], ["Remove", "Remove"], ["Clear", "Clear"], ["Surprise", "RandomNumberGenerator"],
	["New variation", "Reload"], ["Make an endless world", "Environment"], ["Use the preset", "Reload"]]


func _button(parent: Control, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(cb)
	for e in BUTTON_ICONS:
		if text.begins_with(e[0]):
			b.icon = VistaStyle.icon(e[1])
			if b.icon == null and e[1] == "Clear":
				b.icon = VistaStyle.icon("Remove")
			break
	if text.begins_with("Remove") or text.begins_with("Clear"):
		_danger(b)
	elif text in ["Walk it", "Bake for game", "Make an endless world"]:
		_primary(b)
		b.custom_minimum_size.y = 32
	parent.add_child(b)
	return b


func _tool_button(parent: Control, text: String, tool_id: String, mode: int, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.tooltip_text = tip
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.toggled.connect(func(on):
		if on:
			_set_tool(tool_id, mode)
		elif tool == tool_id and (mode < 0 or brush_mode == mode):
			_set_tool(""))
	# (a tool can have a button on several pages, and one on the 3D view's toolbar: they
	# are all pressed and let go together, see _set_tool)
	_tool_btn_list.append([b, tool_id, mode])
	parent.add_child(b)
	return b


## A button for a tool that lives outside the dock (the 3D view's toolbar): pressed and
## let go with the dock's own buttons for that tool.
func register_tool_button(b: BaseButton, tool_id: String, mode: int) -> void:
	_tool_btn_list.append([b, tool_id, mode])


func _local_num(parent: Control, label: String, min_v: float, max_v: float, step: float, suffix: String, value: float, tip: String, cb: Callable) -> EditorSpinSlider:
	var s := _spin(min_v, max_v, step, suffix)
	s.value = value
	s.value_changed.connect(cb)
	_labeled(parent, label, s, tip)
	return s


# ---------------------------------------------------------------- the simple page
func _saved_mode() -> bool:
	var es := EditorInterface.get_editor_settings()
	return bool(es.get_setting("vista/simple_mode")) if es.has_setting("vista/simple_mode") else true


## Switches between the simple page and all the controls, and remembers the choice.
func set_simple_mode(on: bool) -> void:
	simple_mode = on
	EditorInterface.get_editor_settings().set_setting("vista/simple_mode", on)
	for i in _mode_btns.size():
		_mode_btns[i].set_pressed_no_signal(on == (i == 0))
	# the simple page keeps the map folded, to leave the room to its controls
	_map_open = not on
	if _map_fold:
		_set_fold_text(_map_fold, _map_open, "Show")
	_set_tool("")
	_apply_mode()
	if plugin:
		plugin.set_bottom_panels(not on)


func _apply_mode() -> void:
	var has := land != null and is_instance_valid(land)
	_simple_box.visible = has and simple_mode
	_tabs.visible = has and not simple_mode
	if _find_box:
		_find_box.visible = has and not simple_mode
	if _more_row:
		_more_row.visible = has and not simple_mode
	# (the Easy page keeps the room for its steps: the map is under Everything, and what
	# a tool does is said on the bar under the 3D view)
	if _map_card:
		_map_card.visible = has and not simple_mode
	if _hint:
		_hint.visible = _hint.text != "" and not simple_mode


## The Easy page: six steps from an empty scene to a level you can walk in. Each step is
## a card with the few things it needs; the tools are the same ones as on the 3D view's
## toolbar and under Everything.
func _tab_simple(t: VBoxContainer) -> void:
	_heading(t, "1 · Shape the land")
	_say(t, "Pick a place above and press the green button. Then change it here, or drag on the ground with a tool.")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	t.add_child(row)
	var nv := _button(row, "Another one", "The same kind of place, shaped differently.", func(): set_value("seed", randi() % 999999))
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sm := _button(row, "Surprise me", "A random kind of landscape (Ctrl+Z goes back).", func(): plugin.surprise_me())
	sm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(t, "Show me my land", "Turns the 3D view to look at the land (at the start, when there is one).", func(): plugin.frame_land())
	_opt(t, "map_size", "Size", ["128 m (tiny)", "256 m (small)", "512 m", "1 km", "2 km (big)", "4 km (huge)"], "Width and depth of the map.", [128.0, 256.0, 512.0, 1024.0, 2048.0, 4096.0])
	_num(t, "relief", "Hills", 0, 500, 1, " m", "How tall the hills and mountains grow.")
	_simple_water = _spin(0, 70, 1, " %")
	_simple_water.value_changed.connect(func(v):
		if v < 0.5:
			set_values({"water_fill": 0.0, "water_level": -1000.0})
		else:
			set_values({"water_fill": v / 100.0}))
	_labeled(t, "Water", _simple_water, "How much of the map lies under a sea or lake. 0 leaves it dry (rivers still run).")
	var srow := GridContainer.new()
	srow.columns = 4
	t.add_child(srow)
	_tool_button(srow, "Raise", "sculpt", 0, "Drag on the ground to push it up.")
	_tool_button(srow, "Lower", "sculpt", 1, "Drag on the ground to dig it down.")
	_tool_button(srow, "Smooth", "sculpt", 2, "Drag to smooth bumps away.")
	_tool_button(srow, "Flatten", "sculpt", 3, "Drag to level the ground to where you first clicked.")

	_heading(t, "2 · Grow things")
	_num(t, "forest_cover", "Trees", 0, 1, 0.01, "", "How much of the land is wooded.")
	_num(t, "grass_density", "Grass", 0, 1.5, 0.01, "", "How thick the grass is (0 turns it off).")
	_num(t, "rock_density", "Rocks", 0, 3, 0.01, "", "How many rocks and boulders lie about.")

	_heading(t, "3 · Make it a level")
	_say(t, "The level is where the player can walk. Paint it on the ground: outside turns red, and a wall keeps the player in.")
	_button(t, "Make a level for me", "Takes all the dry land as the level, puts the start in the middle of it and stops the clock. Change anything afterwards.", func(): plugin.quick_level()).custom_minimum_size.y = 32
	var arow := GridContainer.new()
	arow.columns = 2
	t.add_child(arow)
	_tool_button(arow, "Paint level", "area", 0, "Drag on the ground to add to the level (hold Shift to take away).")
	_tool_button(arow, "Erase level", "area", 1, "Drag on the ground to take away from the level.")
	_tool_button(arow, "Flat spot for a building", "pad", -1, "Click where a building goes: the ground is levelled and cleared there. Shift + click removes one.")
	_tool_button(arow, "Put things down", "prop", -1, "Click on the ground to place the thing picked under Everything, Props (a boulder to begin with).")

	_heading(t, "4 · Where the player starts")
	var prow := GridContainer.new()
	prow.columns = 2
	t.add_child(prow)
	_tool_button(prow, "Start here", "start", -1, "Click the spot where the player begins.")
	_tool_button(prow, "Face this way", "look", -1, "Click the spot the player looks towards at the start.")

	_heading(t, "5 · Light and weather")
	var lk := OptionButton.new()
	lk.add_item("Pick a look…")
	for lid in VistaLooks.ORDER:
		lk.add_item(VistaLooks.NAMES[lid])
		lk.set_item_tooltip(lk.item_count - 1, VistaLooks.NOTES[lid])
	lk.add_item("Plain daylight")
	lk.item_selected.connect(func(i):
		if i <= 0:
			return
		if i > VistaLooks.ORDER.size():
			set_values(VistaLooks.PLAIN.merged({"time_of_day": 14.5, "weather": 0}), "Look: plain daylight")
		else:
			set_values(VistaLooks.values(VistaLooks.ORDER[i - 1]), "Look: " + VistaLooks.NAMES[VistaLooks.ORDER[i - 1]])
		lk.select(0))
	_labeled(t, "Look", lk, "Sets the hour, the weather and the colours of the picture in one go.")
	_num(t, "time_of_day", "Time of day", 0, 24, 0.05, " h", "Moves the sun. Sunrise is about 5:30, sunset about 19:30.")
	_opt(t, "season", "Season", VistaAtmosphere.SEASON_NAMES, "Autumn colours, winter snow and bare branches, or spring blossom and fresh green.")
	_opt(t, "weather", "Weather", VistaAtmosphere.WEATHER_NAMES, "Rain wets the ground; storms add wind and lightning; snow whitens it.")

	_heading(t, "6 · Play it")
	_check_label = Label.new()
	_check_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_check_label.add_theme_font_size_override("font_size", 12)
	_check_label.visible = false
	_button(t, "Check my level", "Looks for what a level still needs and says so in plain words.", func(): _show_check())
	t.add_child(_check_label)
	_opt(t, "quality", "Graphics", QUALITY_ITEMS, QUALITY_TIP, QUALITY_VALUES)
	var wk := _button(t, "Walk it", "Saves the scene and runs it with your character (the Player scene in the Vista Game panel, or one already in the scene).", func(): plugin.walk_it())
	wk.custom_minimum_size.y = 34
	_primary(wk)
	_button(t, "Bake for game", "Saves an ordinary scene with collision into res://vista_baked/. Instance it in your game.", func(): plugin.bake())
	var more := Button.new()
	more.text = "Everything…"
	more.flat = true
	more.tooltip_text = "Rivers, roads, zones, biomes, sounds and every other control."
	more.pressed.connect(func(): set_simple_mode(false))
	t.add_child(more)


var _check_label: Label


# What the level still needs, under the Check button: a tick or a cross a line.
func _show_check() -> void:
	if land == null or _check_label == null:
		return
	var lines := PackedStringArray()
	var bad := 0
	for it in land.level_check():
		lines.append(("✓  " if it.ok else "✗  ") + str(it.text))
		bad += 0 if it.ok else 1
	_check_label.text = "\n".join(lines)
	_check_label.visible = true
	show_message("Your level is ready to walk." if bad == 0 else "%d thing%s to fix: see step 6." % [bad, "" if bad == 1 else "s"])


const QUALITY_ITEMS := ["Auto", "Low", "Medium", "High", "Ultra", "Ultra, fast lighting"]
const QUALITY_VALUES := [3, 0, 1, 2, 4, 5]
const QUALITY_TIP := "Draw distances, grass, shadows and effects. Auto picks Low, Medium or High for this computer, and in the game checks the frame rate and adjusts once. Ultra is for strong graphics cards: bounced light, light shafts, soft sun shadows, depth in the ground and the furthest draw distances. Ultra, fast lighting keeps all of that except the bounced light from far off (SDFGI) and the screen reflections, and draws the sun's shadows in two steps: about a third less work for the graphics card."


# ---------------------------------------------------------------- tabs
func _tab_world(t: VBoxContainer) -> void:
	_note(t, "The size and character of the whole map. Changing these rebuilds the land.")
	_opt(t, "map_size", "Map size", ["128 m", "256 m", "512 m", "1 km", "2 km", "4 km"], "Width and depth of the map. 128 and 256 m make a glade, a hill or an arena; 4 km maps build best with GPU erosion on (Land tab).", [128.0, 256.0, 512.0, 1024.0, 2048.0, 4096.0])
	_opt(t, "detail", "Height detail", ["Standard", "High"], "Standard: 513 height samples per side. High: 1025 (slower to build, finer ground).")
	var srow := HBoxContainer.new()
	t.add_child(srow)
	_num(t, "seed", "Seed", 0, 999999, 1, "", "Same seed, same landscape. Change it for a new variation of the same kind of place.")
	_button(t, "New variation (random seed)", "Picks a new seed.", func(): set_value("seed", randi() % 999999))
	_button(t, "Surprise me", "A random kind of landscape with a random seed (Ctrl+Z goes back).", func(): plugin.surprise_me())
	_num(t, "base_height", "Base height", -50, 400, 1, " m", "Height of the lowest ground before hills are added.")
	_heading(t, "Around the map")
	var c1 := CheckBox.new()
	c1.text = "Show surrounding land"
	c1.tooltip_text = "Draws land past the map's edge, out to the horizon, so the map does not end in a line or a cliff. It is for looking at only: the map you edit and walk on stays the same square."
	c1.toggled.connect(func(on): _set_node("show_surroundings", on))
	_controls["@show_surroundings"] = c1
	t.add_child(c1)
	_num(t, "edge_cover", "Trees past the edge", 0, 2, 0.05, "", "How thickly the country past the map's edge is wooded: patches of the map's own trees and its boulders, out to a few hundred metres. 0 leaves it bare. Needs the surrounding land.")
	_num(t, "horizon_hills", "Hills on the horizon", 0, 2, 0.05, "", "Hills far past the edge, in keeping with the map's own relief: mountains around an alpine map, low downs around a plain. 0 for a flat horizon. Needs the surrounding land.")
	_num(t, "edge_thicket", "Thicket at the edge", 0, 2, 0.05, "", "A thick belt of the map's own bushes, trees and boulders just past the edge walls, so the player meets a thicket where the wall stops them. 0 for none. Needs the surrounding land.")
	_num(t, "edge_blend", "Edge blend", 0, 2, 0.05, "", "How far the map's own ground cover, trees and plants carry on past its edge before thinning out into open country. 0 stops them at the edge; 1 is the usual; 2 is twice as far (more trees to draw). Needs the surrounding land.")
	var c2 := CheckBox.new()
	c2.text = "Own sky, sun and weather"
	c2.tooltip_text = "Turn off if your scene has its own WorldEnvironment and sun."
	c2.toggled.connect(func(on): _set_node("own_sky_and_light", on))
	_controls["@own_sky_and_light"] = c2
	t.add_child(c2)
	_heading(t, "Play area (a level on the map)")
	_note(t, "A level is a part of the map. Paint it on the ground with the brush (what is outside shows red while you paint), or load a picture of it. The player is kept inside it, and plants are only grown in it and a little way round, so a level that is a strip of a large map costs what the strip costs. The edge shows as a yellow line.")
	var arow := HBoxContainer.new()
	t.add_child(arow)
	_tool_button(arow, "Paint play area", "area", 0, "Drag on the ground to add to the play area (hold Shift to take away). The land regrows when you let go.")
	_tool_button(arow, "Erase", "area", 1, "Drag on the ground to take away from the play area (hold Shift to add).")
	_size_spins.append(_local_num(t, "Brush size", 1, 300, 0.5, " m", brush_size, "Radius of the brush (Ctrl + mouse wheel in the 3D view).", func(v): brush_size = v))
	var frow := HBoxContainer.new()
	t.add_child(frow)
	_button(frow, "Whole map", "Starts from the whole map as the play area: erase what is not played.", func(): plugin.set_area_undoable(land.area_fill(0), "Play area: whole map"))
	_button(frow, "Dry land", "The play area is all land above the sea and out of the lakes and rivers.", func(): plugin.set_area_undoable(land.area_fill(1), "Play area: dry land"))
	_button(frow, "Invert", "Turns the play area inside out.", func(): plugin.set_area_undoable(land.area_fill(2), "Play area: invert"))
	var grow := HBoxContainer.new()
	t.add_child(grow)
	_button(grow, "Grow", "Moves the whole edge outward by one cell.", func(): plugin.set_area_undoable(land.area_fill(3), "Play area: grow"))
	_button(grow, "Shrink", "Moves the whole edge inward by one cell.", func(): plugin.set_area_undoable(land.area_fill(4), "Play area: shrink"))
	_button(grow, "Save picture…", "Saves the play area as a black and white PNG (to edit in a paint program, or to keep).", _save_area)
	_button(t, "Load play area picture…", "Pick a picture: white (or opaque) is the part that is played.", _open_area)
	_area_label = Label.new()
	_area_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	t.add_child(_area_label)
	_num(t, "play_area_margin", "Plants past its edge", 0, 400, 1, " m", "Grass, small plants, bushes and rocks carry on this far past the play area's edge.")
	_num(t, "play_area_trees", "Trees past its edge", 0, 4000, 10, " m", "Trees carry on this far past the play area's edge: they are what is seen from inside.")
	_check(t, "play_area_walls", "Walls along its edge", "Keeps the player inside the play area (with the landscape's collision in the game).")
	_button(t, "Remove play area", "The whole map is played again.", func(): set_values({"play_area": PackedByteArray(), "play_area_res": 0}, "Remove play area"))
	_heading(t, "Ground pads (under buildings)")
	_note(t, "Where a building or a set piece of yours stands: the ground is levelled to the pad, nothing grows on it, and it can be surfaced. A pad is a node (VistaGroundPad): move it and change it in the Inspector like any other.")
	_tool_button(t, "Add ground pad", "pad", -1, "Click on the ground to put a pad there. Shift + click removes the nearest pad.")
	_local_num(t, "Radius", 1, 400, 0.5, " m", pad_radius, "The part that is levelled and cleared.", func(v): pad_radius = v)
	_local_num(t, "Blend", 0, 150, 0.5, " m", pad_blend, "The width of the slope back to the natural ground.", func(v): pad_blend = v)
	for spec in [["Level the ground", "pad_flatten", "Levels the ground to the height where you click."], ["Clear what grows", "pad_clear", "No trees, bushes, rocks, grass or plants on the pad."], ["Surface it", "pad_pave", "Surfaces the pad as the footpaths are (Edges tab, Paths)."]]:
		var pc := CheckBox.new()
		pc.text = spec[0]
		pc.tooltip_text = spec[2]
		pc.button_pressed = bool(get(spec[1]))
		var prop_name: String = spec[1]
		pc.toggled.connect(func(on): set(prop_name, on))
		t.add_child(pc)
	_heading(t, "Where the level starts")
	_note(t, "The player begins at the Start place (Props tab, Named places). Pick Face this way and click on the ground: the player looks towards that spot at the start.")
	_tool_button(t, "Face this way", "look", -1, "Click the spot the player looks towards at the start. Makes a Start place if there is none.")
	_heading(t, "Neighbouring maps")
	_note(t, "Adds another map beside this one. They share one world, so the land runs across the join without a seam.")
	var grid := GridContainer.new()
	grid.columns = 3
	t.add_child(grid)
	for cell in [["", ""], ["North", "n"], ["", ""], ["West", "w"], ["", ""], ["East", "e"], ["", ""], ["South", "s"], ["", ""]]:
		if cell[0] == "":
			grid.add_child(Control.new())
			continue
		var dir: String = cell[1]
		var b := Button.new()
		b.text = "Add " + cell[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "Adds a map joined to the %s edge." % cell[0].to_lower()
		b.pressed.connect(func(): plugin.add_neighbour(dir))
		_neighbour_buttons[dir] = b
		grid.add_child(b)
	_heading(t, "Endless world")
	_note(t, "Makes a World Streamer from this landscape: in the game, tiles of the same land are built around the player as they walk and dropped behind them. Sculpting and drawn lines stay on the middle tile.")
	_button(t, "Make an endless world", "Adds a VistaWorldStreamer using this recipe and hides this map (one undo step).", func(): plugin.make_streamer())
	_heading(t, "My landscapes")
	_note(t, "Saves everything about this landscape (including sculpting, paths and roads) as a starting point in the list at the top.")
	var prow := HBoxContainer.new()
	t.add_child(prow)
	_preset_name = LineEdit.new()
	_preset_name.placeholder_text = "Name"
	_preset_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prow.add_child(_preset_name)
	var sb := Button.new()
	sb.text = "Save"
	sb.icon = VistaStyle.icon("Save")
	sb.pressed.connect(_save_preset)
	prow.add_child(sb)


func _tab_land(t: VBoxContainer) -> void:
	_note(t, "The shape of the ground. Hover a slider name for what it does.")
	var vo := OptionButton.new()
	for it in ["As it is", "Contour lines", "Slopes in colour"]:
		vo.add_item(it)
	vo.item_selected.connect(func(i):
		ground_view = i
		if land:
			land.set_ground_view(ground_view, contour_step))
	_labeled(t, "Show the ground", vo, "A working view for shaping the land (never saved, never in the game): contour lines, or slopes coloured from green (walkable) to red (cliff).")
	_local_num(t, "Contour step", 1, 50, 1, " m", contour_step, "Height between contour lines.", func(v):
		contour_step = v
		if land:
			land.set_ground_view(ground_view, contour_step))
	_num(t, "relief", "Hill height", 0, 500, 1, " m", "How tall the hills and mountains grow above the base height.")
	_num(t, "feature_size", "Hill spacing", 60, 900, 5, " m", "Typical distance between hilltops.")
	_num(t, "roughness", "Roughness", 0, 1, 0.01, "", "Smooth rolling hills (0) to broken, craggy ground (1).")
	_num(t, "ridges", "Mountain ridges", 0, 1, 0.01, "", "Adds sharp ridgelines and peaks.")
	_num(t, "warp", "Twist", 0, 1, 0.01, "", "Bends landforms so they look less like noise.")
	_num(t, "valley_depth", "Valley depth", 0, 250, 1, " m", "Carves a valley along the main river line.")
	_num(t, "valley_width", "Valley width", 20, 600, 5, " m", "Width of that valley.")
	_num(t, "basin_depth", "Basin depth", 0, 150, 1, " m", "Sinks a bowl in the middle of the map (for lakes).")
	_num(t, "coast_amount", "Coast", 0, 1, 0.01, "", "Slopes the south edge down into the sea.")
	_num(t, "mesa_steps", "Mesa steps", 0, 6, 1, "", "Number of flat-topped tiers with cliffs between them.")
	_num(t, "mesa_height", "Mesa height", 0, 250, 1, " m", "Total height of those tiers.")
	_num(t, "erosion", "Erosion", 0, 1.5, 0.01, "", "Water wears gullies into slopes and lays sediment in valleys.")
	_opt(t, "erosion_quality", "Erosion detail", ["Fast", "Balanced", "Fine"], "More detail takes longer to build.")
	_num(t, "fine_detail", "Ground bumps", 0, 3, 0.05, "", "Small-scale unevenness, stronger on steep ground.")
	_check(t, "gpu_erosion", "Erode on the graphics card", "Much faster, which makes 2 km and 4 km maps practical. The result differs slightly from the CPU version. Falls back to the CPU when no suitable graphics card is found.")
	_heading(t, "Landforms")
	_num(t, "island_amount", "Islands", 0, 1, 0.01, "", "How strongly the land falls into the sea away from the islands.")
	_num(t, "island_count", "Island count", 1, 9, 1, "", "How many islands rise from the sea.")
	_num(t, "volcano_height", "Volcano", 0, 500, 1, " m", "Height of a volcanic cone near the middle of the map.")
	_num(t, "crater_depth", "Crater depth", 0, 200, 1, " m", "Depth of the crater at the top of the volcano.")
	_num(t, "canyon_depth", "Canyon depth", 0, 300, 1, " m", "Cuts a steep-walled, stepped canyon along the main river line.")
	_num(t, "canyon_width", "Canyon width", 30, 500, 5, " m", "Width of the canyon at the top.")
	_heading(t, "Import a height map")
	_note(t, "Use a real place or a map from another tool: a 16-bit PNG, EXR or RAW/R16 file. Black is the lowest height, white the highest.")
	_local_num(t, "Lowest", -200, 2000, 1, " m", import_min, "Height of black in the file.", func(v): import_min = v)
	_local_num(t, "Highest", -200, 3000, 1, " m", import_max, "Height of white in the file.", func(v): import_max = v)
	_button(t, "Import height map…", "Pick an image or RAW file.", _open_import)
	_num(t, "import_strength", "Use of import", 0, 1, 0.01, "", "1 uses only the imported map, lower values mix it with the generated land.")
	_check(t, "import_erode", "Erode the imported map", "Runs erosion over the imported land (turn off to keep it exactly).")
	_import_label = Label.new()
	_import_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	t.add_child(_import_label)
	_button(t, "Remove imported map", "Goes back to generated land only.", func(): set_values({"import_data": PackedByteArray(), "import_res": 0}, "Remove imported map"))
	_heading(t, "Sculpt by hand")
	_note(t, "Pick a brush, then drag on the ground. Ctrl + mouse wheel changes the size. Every stroke is one undo step.")
	var g := GridContainer.new()
	g.columns = 4
	t.add_child(g)
	var names := ["Raise", "Lower", "Smooth", "Flatten", "Roughen", "Terrace", "Erode", "Noise", "Mountain", "Ridge", "Valley"]
	var tips := ["Builds the ground up.", "Digs the ground down.", "Softens bumps and edges.",
		"Levels to the height where the stroke started.", "Adds small random bumps.", "Cuts steps of the height below.",
		"Runs water erosion under the brush: gullies and sediment fans.", "Adds rolling lumps and hollows.",
		"Grows a peak where you hold it, with ridges and gullies running down its sides. Hold longer for a taller mountain.",
		"A sharp crest: drag it along to draw a ridge or a mountain range.",
		"Carves a valley with a soft floor and smooth sides: drag it along the valley's course."]
	for i in names.size():
		_tool_button(g, names[i], "sculpt", i, tips[i])
	_note(t, "Hold Shift while you drag to do the opposite: Raise digs, Lower builds, Mountain and Ridge carve valleys, Valley raises a ridge.")
	_size_spins.append(_local_num(t, "Brush size", 1, 300, 0.5, " m", brush_size, "Radius of the brush (Ctrl + mouse wheel in the 3D view).", func(v): brush_size = v))
	_local_num(t, "Strength", 0.05, 4.0, 0.05, "", brush_strength, "How fast the brush works.", func(v): brush_strength = v)
	var fo := OptionButton.new()
	for fname in FALLOFF_NAMES:
		fo.add_item(fname)
	fo.item_selected.connect(func(i): brush_falloff = i)
	_labeled(t, "Edge", fo, "How the brush fades towards its edge: Soft and Smooth blend in, Hard edge works almost to the rim, Flat top makes even plateaus and pits.")
	var tip := OptionButton.new()
	tip.add_item("Round")
	tip.add_item("Square")
	tip.item_selected.connect(func(i): brush_square = i == 1)
	_labeled(t, "Tip", tip, "Square tips suit building plots, fields and terraces (also used by zone painting and lakes).")
	_local_num(t, "Terrace step", 0.5, 30, 0.5, " m", terrace_step, "Height of each terrace step.", func(v): terrace_step = v)
	_button(t, "Clear all sculpting", "Removes every hand-sculpted change (one undo step).", func(): plugin.clear_sculpt())
	_heading(t, "Stamps")
	_note(t, "Press a whole landform into the ground with one click. Brush size sets how wide it is.")
	var so := OptionButton.new()
	for sname in VistaHeightfield.STAMP_NAMES:
		so.add_item(sname)
	so.item_selected.connect(func(i): stamp_kind = i)
	_labeled(t, "Landform", so, "Hill, Mountain (with ridges), Mesa (flat top, steep sides), Crater (bowl with a rim), Volcano, Island (rises out of the sea), Basin (a bowl, ready for a lake), Plateau (lifts the ground to one level).")
	_local_num(t, "Height", 2, 400, 1, " m", stamp_height, "How tall (or deep, for craters and basins) the landform is.", func(v): stamp_height = v)
	_tool_button(t, "Stamp", "stamp", -1, "Click on the ground to press the landform in.")
	_heading(t, "Slopes and ramps")
	_note(t, "Click where the slope starts, then where it ends: the ground between becomes an even slope (handy for paths up cliffs and ramps onto plateaus).")
	_local_num(t, "Width", 2, 60, 0.5, " m", ramp_width, "Width of the slope; its sides blend into the ground.", func(v): ramp_width = v)
	_tool_button(t, "Make a slope", "ramp", -1, "Click the start, then the end.")


func _tab_water(t: VBoxContainer) -> void:
	_note(t, "Lakes, sea and rivers. Rivers carve their own beds and banks.")
	var c := CheckBox.new()
	c.text = "Lakes and sea"
	c.tooltip_text = "Fills everything below the water level."
	c.toggled.connect(func(on):
		if land == null: return
		var lvl := land.water_level if land.water_level > -999.0 else _suggest_level()
		set_values({"water_fill": 0.0, "water_level": lvl if on else -1000.0}))
	_controls["@water_on"] = c
	t.add_child(c)
	var wl := _spin(-100, 600, 0.1, " m")
	wl.value_changed.connect(func(v): set_values({"water_fill": 0.0, "water_level": v}))
	_controls["@water_level"] = wl
	_labeled(t, "Water level", wl, "Height of the water surface.")
	_heading(t, "Rivers")
	_check(t, "auto_river", "Automatic river", "A river that follows the main valley line.")
	_check(t, "river_dry", "Dry river bed", "Keep the beds but no water (a dry wash).")
	_num(t, "river_width", "River width", 2, 40, 0.5, " m", "Width of every river channel.")
	_num(t, "river_depth", "River depth", 0.5, 8, 0.1, " m", "How deep the channels are cut.")
	_num(t, "river_meander", "Meander", 0, 1, 0.01, "", "How much the automatic river and valley wind about.")
	var g := HBoxContainer.new()
	t.add_child(g)
	_tool_button(g, "Draw a river", "river", -1, "Click points from source to mouth. Double-click or press Enter to finish, Esc to cancel.")
	_button(t, "Remove drawn rivers", "Deletes rivers you drew (the automatic one stays if switched on).", func(): set_value("rivers", [] as Array[PackedVector2Array]))
	_check(t, "waterfalls", "Waterfalls and white water", "Where a river drops steeply it gets white water, spray and mist.")
	_heading(t, "Paint a lake")
	_note(t, "Paint the shape of a lake on the ground. When you let go, its bed is dug with sloping shores and it fills with water up to just under the lowest point of its rim. Undo takes it away again.")
	_tool_button(t, "Paint a lake", "lake", -1, "Drag over the ground where the lake should be.")
	_local_num(t, "Lake depth", 0.5, 30, 0.5, " m", lake_depth, "How deep the middle of the lake is dug.", func(v): lake_depth = v)
	_local_num(t, "Shore width", 0.5, 40, 0.5, " m", lake_shore, "How far in from the edge the bed slopes down to full depth.", func(v): lake_shore = v)
	_size_spins.append(_local_num(t, "Brush size", 1, 300, 0.5, " m", brush_size, "Radius of the brush (Ctrl + mouse wheel in the 3D view).", func(v): brush_size = v))
	_heading(t, "Ponds and lakes at any height")
	_note(t, "Click in a hollow: the water fills it up to where it would spill over. Dig a hollow first with the Lower brush if there is none. Shift + click removes the nearest pond.")
	_tool_button(t, "Add a pond", "pond", -1, "Click in a hollow to fill it with water.")
	_local_num(t, "Fill", 0.3, 1.0, 0.01, "", pond_fill, "How full the hollow gets (1 = to the brim).", func(v): pond_fill = v)
	_button(t, "Remove all ponds", "Deletes every pond.", func(): set_value("ponds", [] as Array[Vector3]))
	_heading(t, "Water look")
	var cp := ColorPickerButton.new()
	cp.edit_alpha = false
	cp.color_changed.connect(func(col): set_value("water_color", col))
	_controls["water_color"] = cp
	_labeled(t, "Water colour", cp, "Colour of the water body.")
	_num(t, "water_clarity", "Clarity", 0.3, 20, 0.1, " m", "How deep you can see into the water.")
	_num(t, "shore_waves", "Shore waves", 0, 1, 0.01, "", "Waves breaking along lake and sea shores.")


func _tab_zones(t: VBoxContainer) -> void:
	_note(t, "Places grow by their own rules: woodland thickens in the middle and thins at its edges, meadows fill open ground. Paint a zone to choose it yourself.")
	_num(t, "forest_cover", "Woodland share", 0, 1, 0.01, "", "Share of the land that becomes woodland.")
	_num(t, "moisture", "Moisture", 0, 1, 0.01, "", "Wetter land grows more wetland and lusher grass.")
	_num(t, "tree_line", "Tree line", -50, 1000, 1, " m", "Above this height trees give way to alpine meadow.")
	_num(t, "rock_slope", "Rock from", 15, 60, 0.5, "°", "Slopes steeper than this show bare rock. Raise it for greener hills.")
	_num(t, "snow_line", "Snow line", -50, 1000, 1, " m", "Above this height there is snow all year.")
	_heading(t, "Paint zones")
	_zone_opt = OptionButton.new()
	_zone_opt.item_selected.connect(func(i): zone_value = int(_zone_opt.get_item_metadata(i)))
	_fill_zone_options()
	_labeled(t, "Zone", _zone_opt, "What to paint.")
	_tool_button(t, "Paint zone", "zone", -1, "Drag on the ground. The landscape regrows when you let go.")
	_size_spins.append(_local_num(t, "Brush size", 1, 300, 0.5, " m", brush_size, "Radius of the brush (Ctrl + mouse wheel in the 3D view).", func(v): brush_size = v))
	var fc := CheckBox.new()
	fc.text = "Follow the ground"
	fc.tooltip_text = "Only paint where the slope and height are in the ranges below (for example woodland only on gentle slopes, rock only on steep ones)."
	fc.toggled.connect(func(on): filter_on = on)
	t.add_child(fc)
	_local_num(t, "Slopes from", 0, 90, 1, "°", filter_slope.x, "Gentlest slope that gets painted.", func(v): filter_slope.x = v)
	_local_num(t, "Slopes to", 0, 90, 1, "°", filter_slope.y, "Steepest slope that gets painted.", func(v): filter_slope.y = v)
	_local_num(t, "Heights from", -200, 3000, 1, " m", filter_height.x, "Lowest ground that gets painted.", func(v): filter_height.x = v)
	_local_num(t, "Heights to", -200, 3000, 1, " m", filter_height.y, "Highest ground that gets painted.", func(v): filter_height.y = v)
	_button(t, "Clear painted zones", "Returns every zone to automatic.", func(): plugin.clear_zones())
	_heading(t, "Paint the surface")
	_note(t, "Colour and wetness painted straight onto the ground, and holes cut through it. Colour and wetness show at once; nothing regrows.")
	var sc := ColorPickerButton.new()
	sc.edit_alpha = false
	sc.color = surface_color
	sc.custom_minimum_size.y = 24
	sc.color_changed.connect(func(c): surface_color = c)
	_labeled(t, "Colour", sc, "The colour to paint. Subtle greys, browns and greens add depth; strong colours make scorch marks, spills and magic circles.")
	_local_num(t, "Strength", 0.05, 1, 0.01, "", surface_strength, "How fast the paint builds up.", func(v): surface_strength = v)
	_size_spins.append(_local_num(t, "Brush size", 1, 300, 0.5, " m", brush_size, "Radius of the brush (Ctrl + mouse wheel in the 3D view).", func(v): brush_size = v))
	var sg := HBoxContainer.new()
	t.add_child(sg)
	_tool_button(sg, "Colour", "surface", 0, "Paint colour: drag to tint the ground with the colour above.")
	_tool_button(sg, "Wetness", "surface", 1, "Paint wetness: drag to make the ground dark and shiny (damp earth, puddles' edges, a spring).")
	_tool_button(sg, "Clean", "surface", 2, "Drag to take painted colour and wetness off again.")
	_heading(t, "Holes for caves")
	_note(t, "Cuts the ground away, with its collision, so a cave mouth, mine or tunnel you model can open into the land. Plants keep clear of the hole. Put your cave mesh behind it.")
	var hg := HBoxContainer.new()
	t.add_child(hg)
	_tool_button(hg, "Cut a hole", "surface", 3, "Drag to cut the ground away.")
	_tool_button(hg, "Fill a hole", "surface", 4, "Drag to close a hole again.")
	_heading(t, "Your own zones")
	_note(t, "Make a zone with its own ground mix, grass, trees and plant layers (your own models with density, size and slope rules). Edit it in the Inspector, then paint it like any other zone.")
	_zone_list = ItemList.new()
	_zone_list.custom_minimum_size.y = 90
	_zone_list.item_activated.connect(func(i): _edit_zone(i))
	t.add_child(_zone_list)
	var zr := HBoxContainer.new()
	t.add_child(zr)
	for b in [["Add", "Adds a new zone.", _add_zone], ["Edit", "Shows the zone in the Inspector.", func(): _edit_zone(-1)],
			["Remove", "Deletes the zone (painting with it turns automatic).", _remove_zone]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.tooltip_text = b[1]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(b[2])
		zr.add_child(btn)


func _tab_edges(t: VBoxContainer) -> void:
	_note(t, "Where things meet is where a landscape looks real or fake. Each edge has three looks.")
	_heading(t, "Shores")
	_opt(t, "shore_look", "Look", ["Sandy", "Pebbly", "Reedy"], "Sandy beaches, pebble shores, or reeds in the shallows.")
	_num(t, "shore_width", "Wet band", 0.5, 20, 0.1, " m", "Width of the darker wet band above the water line.")
	_num(t, "sand_ripples", "Sand ripples", 0, 1, 0.01, "", "Ripples the wind and the water leave in sand, on beaches and dunes.")
	_heading(t, "Tree bases")
	_opt(t, "base_look", "Look", ["Leaf litter", "Clean", "Deep litter"], "What gathers around each trunk.")
	_num(t, "litter_radius", "Litter reach", 0.5, 10, 0.1, " m", "How far leaf litter spreads from a trunk.")
	_heading(t, "Cliff feet and tops")
	_opt(t, "cliff_look", "Look", ["Scree", "Boulders", "Grassy"], "What collects below cliffs.")
	_num(t, "cliff_spread", "Spread", 1, 40, 0.5, " m", "How far fallen stone reaches from the cliff.")
	_num(t, "rock_beds", "Rock beds", 0, 1, 0.01, "", "Layers showing in the rock of cliffs and boulders: 0 plain stone, 1 strongly banded like a desert mesa.")
	_heading(t, "Forest edges")
	_opt(t, "forest_edge_look", "Look", ["Scrub fringe", "Sharp", "Meadow fade"], "How woodland meets open ground.")
	_num(t, "forest_edge_width", "Width", 2, 60, 0.5, " m", "Depth of the transition.")
	_heading(t, "Paths")
	_opt(t, "path_look", "Look", ["Dirt", "Gravel", "Stone"], "Surface of the worn tread.")
	_num(t, "path_width", "Width", 0.8, 8, 0.1, " m", "Width of the tread.")
	_tool_button(t, "Draw a path", "path", -1, "Click points along the route. Double-click or Enter to finish, Esc to cancel.")
	_button(t, "Remove all paths", "Deletes every path.", func(): set_value("paths", [] as Array[PackedVector2Array]))
	_heading(t, "Roads and bridges")
	_note(t, "Roads are graded to a gentle slope, cut into hills and built up over hollows. Where a road crosses a river or deep water it gets a bridge.")
	_opt(t, "road_look", "Surface", ["Asphalt", "Cobblestone", "Dirt track"], "Road surface.")
	_num(t, "road_width", "Width", 2.5, 14, 0.1, " m", "Width of the road surface.")
	_opt(t, "bridge_look", "Bridges", ["Timber", "Stone"], "How bridges are built.")
	_tool_button(t, "Draw a road", "road", -1, "Click points along the route. Double-click or Enter to finish, Esc to cancel.")
	_button(t, "Remove all roads", "Deletes every road and its bridges.", func(): set_value("roads", [] as Array[PackedVector2Array]))
	_heading(t, "Walls, fences, hedges and power lines")
	_note(t, "Click points along the line, double-click or Enter to finish. They follow the ground and keep trees off.")
	var fg := GridContainer.new()
	fg.columns = 2
	t.add_child(fg)
	_tool_button(fg, "Stone wall", "wall", -1, "A dry-stone wall.")
	_tool_button(fg, "Timber fence", "fence", -1, "Posts and rails.")
	_tool_button(fg, "Hedge", "hedge", -1, "A clipped green hedge.")
	_tool_button(fg, "Power line", "power", -1, "Wooden poles with sagging cables.")
	_button(t, "Remove all walls and fences", "Deletes every wall, fence, hedge and power line.", func(): set_value("features", []))
	_heading(t, "Edit drawn lines")
	_note(t, "Shows every path, river, road, wall and fence. Drag a point to move it, Shift + click on a line to add a point, right-click a point to delete it.")
	_tool_button(t, "Edit lines", "edit_lines", -1, "Move, add and delete points of everything you drew.")


var _loading_picker: EditorResourcePicker
var _player_picker: EditorResourcePicker
var _tree_checks := {}
var _tree_mix_label: Label


func _set_tree_kinds() -> void:
	var arr := PackedStringArray()
	for sp in _tree_checks:
		if (_tree_checks[sp] as CheckBox).button_pressed:
			arr.append(sp)
	set_value("tree_kinds", arr)


func _refresh_tree_kinds(r: VistaRecipe) -> void:
	for sp in _tree_checks:
		(_tree_checks[sp] as CheckBox).set_pressed_no_signal(sp in r.tree_kinds)
	if _tree_mix_label == null:
		return
	if r.tree_kinds.is_empty():
		var mix: Array = VistaTrees.MIX.get(r.preset, VistaTrees.MIX.blank)
		var names := PackedStringArray()
		for e in mix[0] + mix[1]:
			names.append(e[0])
		_tree_mix_label.text = "Now: the preset's mix (%s)." % ", ".join(names)
	else:
		_tree_mix_label.text = "Now: %s." % ", ".join(r.tree_kinds)


func _tab_details(t: VBoxContainer) -> void:
	_note(t, "How much grows, and what it is made of.")
	_num(t, "tree_density", "Trees", 0, 2, 0.01, "", "Tree density.")
	_num(t, "conifer_share", "Conifer share", 0, 1, 0.01, "", "Share of conifers among the trees.")
	_num(t, "palm_share", "Palm share", 0, 1, 0.01, "", "Share of palms among the broadleaf trees (they prefer warm, low ground near water).")
	_heading(t, "Tree kinds")
	_note(t, "Tick the trees you want. None ticked: the preset picks a natural mix (and puts willows and cypresses in wet ground, mangroves at tropical shores, stunted pines and larches near the tree line). The conifer share still splits conifers from broadleaf trees.")
	var tg := GridContainer.new()
	tg.columns = 2
	for sp in VistaTrees.all_names():
		var cb := CheckBox.new()
		cb.text = sp.capitalize()
		cb.tooltip_text = ("A conifer" if sp in VistaTrees.CONIFERS else "A broadleaf tree") + (", bare in winter" if VistaTrees.SPECIES[sp].get("deciduous", false) else "") + "."
		if sp in VistaTrees.FICTIONAL:
			cb.tooltip_text = "Grows nowhere on Earth. It glows, most of all after dark."
			cb.add_theme_color_override("font_color", VistaStyle.ACCENT_2.lightened(0.2) if VistaStyle.dark else VistaStyle.ACCENT_2.darkened(0.4))
		cb.toggled.connect(func(_on): _set_tree_kinds())
		_tree_checks[sp] = cb
		tg.add_child(cb)
	t.add_child(tg)
	_tree_mix_label = Label.new()
	_tree_mix_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tree_mix_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	t.add_child(_tree_mix_label)
	_button(t, "Use the preset's mix", "Clears your choice: the preset picks the trees again.", func(): set_value("tree_kinds", PackedStringArray()))
	_num(t, "cliff_density", "Cliff rocks", 0, 3, 0.01, "", "Rock faces set into steep slopes and cliffs.")
	_check(t, "tree_billboards", "Billboards for far trees", "Far-away trees become flat pictures: forests reach to the horizon for little cost.")
	_num(t, "shrub_density", "Shrubs and reeds", 0, 2, 0.01, "", "Shrub and reed density.")
	_num(t, "rock_density", "Rocks", 0, 3, 0.01, "", "Rocks, pebbles, and great boulders standing alone.")
	_num(t, "rock_formations", "Rock formations", 0, 2.5, 0.01, "", "Landmarks of bare rock, a few to a map: arches to walk under, leaning slabs with shelter beneath, tors of stacked stones, and a cave that goes into a hillside.")
	_num(t, "deadwood", "Deadwood", 0, 2, 0.01, "", "Old stumps, dead trees left standing, fallen branches under the trees and driftwood on the shores.")
	_num(t, "grass_density", "Grass", 0, 1.5, 0.01, "", "Grass density (0 turns grass off).")
	_num(t, "grass_height", "Grass height", 0.1, 1.5, 0.01, " m", "Typical height of the grass.")
	_num(t, "plant_density", "Small plants", 0, 2, 0.01, "", "Ferns, wild flowers, mushrooms, berries and stones among the grass (which ones depends on the preset and the ground).")
	_heading(t, "Ground textures")
	_note(t, "Drop in your own textures (for example CC0 sets from Poly Haven or ambientCG). Use the OpenGL normal map. Empty slots use the built-in ones.")
	_button(t, "Browse Poly Haven textures…", "Find free CC0 ground textures and put them on a ground layer in one click.", func(): _open_polyhaven("textures"))
	for i in VistaTextures.LAYERS.size():
		var row := VBoxContainer.new()
		var l := Label.new()
		l.text = VistaTextures.LAYER_NAMES[i]
		row.add_child(l)
		var hb := HBoxContainer.new()
		row.add_child(hb)
		for which in ["ground_textures", "ground_normals"]:
			var p := EditorResourcePicker.new()
			p.base_type = "Texture2D"
			p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			p.tooltip_text = ("Colour (albedo)" if which == "ground_textures" else "Normal map (OpenGL)") + " for " + VistaTextures.LAYER_NAMES[i]
			var idx := i
			var w: String = which
			p.resource_changed.connect(func(res): _set_array_item(w, idx, res, 8))
			_pickers["%s:%d" % [which, i]] = p
			hb.add_child(p)
		t.add_child(row)
	_heading(t, "Models")
	_note(t, "Use your own tree, shrub or rock (a Mesh, or a .glb/.tscn scene; the first mesh inside is used).")
	_button(t, "Browse Poly Haven models…", "Find free CC0 models (plants, rocks, props) and use them here.", func(): _open_polyhaven("models"))
	var model_rows := [["tree_meshes", 0, "Conifer"], ["tree_meshes", 1, "Broadleaf tree"], ["shrub_mesh", -1, "Shrub"], ["rock_mesh", -1, "Rock"]]
	for mr in model_rows:
		var p := EditorResourcePicker.new()
		p.base_type = "Mesh,PackedScene"
		var prop: String = mr[0]
		var idx: int = mr[1]
		if idx >= 0:
			p.resource_changed.connect(func(res): _set_array_item(prop, idx, res, 2))
		else:
			p.resource_changed.connect(func(res): set_value(prop, res))
		_pickers["%s:%d" % [prop, idx]] = p
		_labeled(t, mr[2], p, "Leave empty for the built-in model.")


func _tab_props(t: VBoxContainer) -> void:
	_note(t, "Click to place things on the ground. Select a .tscn, .glb or mesh in the FileSystem dock to place your own.")
	var o := OptionButton.new()
	for pn in PROP_NAMES:
		o.add_item(pn)
	o.item_selected.connect(func(i): prop_source = i)
	_labeled(t, "Place", o, "What to place.")
	var c := CheckBox.new()
	c.text = "Random turn"
	c.button_pressed = true
	c.toggled.connect(func(on): prop_turn = on)
	t.add_child(c)
	_local_num(t, "Smallest", 0.1, 5, 0.05, "×", prop_scale.x, "Smallest random size.", func(v): prop_scale.x = v)
	_local_num(t, "Largest", 0.1, 5, 0.05, "×", prop_scale.y, "Largest random size.", func(v): prop_scale.y = v)
	var g := HBoxContainer.new()
	t.add_child(g)
	_tool_button(g, "Place", "prop", -1, "Click on the ground to place.")
	_tool_button(g, "Remove", "prop_remove", -1, "Click near a prop to remove it.")
	_note(t, "Scatter puts the chosen prop on many spots at once: dry, level ground inside the play area (the whole map when there is none), each well away from the others. For a level's cover, supplies and crates.")
	_local_num(t, "How many", 1, 200, 1, "", scatter_count, "How many to place.", func(v): scatter_count = int(v))
	_local_num(t, "Apart", 5, 500, 1, " m", scatter_apart, "The least distance between two of them, and from props already placed.", func(v): scatter_apart = v)
	_button(t, "Scatter in the play area", "Places that many of the chosen prop on spots found by the landscape (one undo step).", func(): plugin.scatter_props(scatter_count, scatter_apart))
	_button(t, "Remove all props", "Deletes every placed prop.", func(): plugin.set_props_undoable([]))
	_heading(t, "Named places")
	_note(t, "Mark spots your game can use: the player's start, camps, caves, treasure. They show on the minimap and the compass, and the landscape tells your game when the player reaches one (place_reached). Shift + click removes the nearest.")
	var le := LineEdit.new()
	le.placeholder_text = "Name (empty: numbered)"
	le.text_changed.connect(func(tx): place_name = tx)
	_labeled(t, "Name", le, "The name your game and the compass use.")
	var io := OptionButton.new()
	for pi in PLACE_ICONS:
		io.add_item(pi)
	io.item_selected.connect(func(i): place_icon = i)
	_labeled(t, "Kind", io, "Start sets where the player begins.")
	_tool_button(t, "Add a place", "place", -1, "Click on the ground to mark a place.")
	_place_list = ItemList.new()
	_place_list.custom_minimum_size.y = 80
	t.add_child(_place_list)
	var pr := HBoxContainer.new()
	t.add_child(pr)
	var rb := Button.new()
	rb.text = "Remove"
	rb.tooltip_text = "Deletes the selected place."
	rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rb.pressed.connect(func():
		var sel := _place_list.get_selected_items()
		if sel.is_empty() or land == null:
			return
		var arr: Array = land.recipe.places.duplicate(true)
		arr.remove_at(sel[0])
		set_value("places", arr))
	pr.add_child(rb)


func _color(parent: Control, prop: String, label: String, tip: String) -> ColorPickerButton:
	var b := ColorPickerButton.new()
	b.edit_alpha = false
	b.custom_minimum_size.y = 24
	b.color_changed.connect(func(col): set_value(prop, col))
	_controls[prop] = b
	_labeled(parent, label, b, tip)
	return b


## A colour picker that shows the real colour of something stored as a multiplier of
## Earth's own (the sky overhead, the sky at the horizon).
func _sky_color(parent: Control, prop: String, label: String, earth: Color, tip: String) -> void:
	var b := ColorPickerButton.new()
	b.edit_alpha = false
	b.custom_minimum_size.y = 24
	b.color_changed.connect(func(col): set_value(prop, VistaBiomes.as_tint(col, earth)))
	b.set_meta("earth", earth)
	_controls[prop] = b
	_labeled(parent, label, b, tip)


func _tab_biome(t: VBoxContainer) -> void:
	_note(t, "A biome is what a land is made of: the colour of its plants and soil, its sky and light, what glows, what hangs overhead. Everything here at its default is Earth. Colours and lights change live.")
	_biome_name = LineEdit.new()
	_biome_name.placeholder_text = "A name for this biome"
	_biome_name.text_submitted.connect(func(s): set_value("biome_name", s))
	_biome_name.focus_exited.connect(func():
		if land and _biome_name.text != land.recipe.biome_name:
			set_value("biome_name", _biome_name.text))
	_labeled(t, "Name", _biome_name, "Your name for it. The loading screen shows it.")

	_heading(t, "Invent a biome")
	_note(t, "A whole new land from a number: one pigment for all its plants, a sky to go with it, soil, trees, glow and something overhead. The same number always gives the same biome.")
	var ir := HBoxContainer.new()
	_biome_number = _spin(1, 999999, 1, "")
	_biome_number.value = 1
	_biome_number.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_biome_number.tooltip_text = "The biome's number. Share it and anyone can make the same biome."
	ir.add_child(_biome_number)
	var mk := Button.new()
	mk.text = "Make it"
	mk.tooltip_text = "Replaces this landscape with biome number so-and-so (one undo step)."
	mk.pressed.connect(func(): plugin.invent_biome(int(_biome_number.value)))
	ir.add_child(mk)
	t.add_child(ir)
	var inv := _button(t, "Invent another", "Rolls a new number and makes that biome (one undo step).", func():
		_biome_number.value = randi() % 999998 + 1
		plugin.invent_biome(int(_biome_number.value)))
	inv.icon = VistaStyle.icon("RandomNumberGenerator")
	_primary(inv)

	_heading(t, "Mix two")
	_note(t, "Part-way between any two landscapes: shapes, colours, skies and trees of both.")
	_mix_a = OptionButton.new()
	_labeled(t, "From", _mix_a, "The first landscape.")
	_mix_b = OptionButton.new()
	_labeled(t, "And", _mix_b, "The second landscape.")
	_mix_t = _spin(0, 1, 0.01, "")
	_mix_t.value = 0.5
	_labeled(t, "Second's share", _mix_t, "How much of the second landscape: 0 is all the first, 1 all the second.")
	_fill_mix_options()
	_button(t, "Mix them", "Replaces this landscape with the mixture (one undo step).", func():
		if _mix_a.selected >= 0 and _mix_b.selected >= 0:
			plugin.mix_biomes(_preset_ids[_mix_a.selected], _preset_ids[_mix_b.selected], _mix_t.value))

	_heading(t, "From a picture")
	_note(t, "Takes a picture's colours: its sky from the top, its ground from the foot, its plants from the most colourful part, its light from the brightest. Concept art, a painting, a film still. The land keeps its shape.")
	_button(t, "Choose a picture…", "Recolours this landscape after a picture (one undo step).", _choose_picture).icon = VistaStyle.icon("Image")

	_heading(t, "Plants and ground")
	_num(t, "foliage_hue", "Leaf hue", -0.5, 0.5, 0.005, "", "Turns the colour of everything green: grass, leaves, moss, small plants. 0 is Earth's green; 0.17 teal, 0.33 blue, 0.5 magenta, -0.17 gold, -0.3 red.")
	_num(t, "foliage_saturation", "Leaf strength", 0, 1.6, 0.01, "", "0 is grey plants, 1 as painted, more is stronger.")
	_color(t, "foliage_tint", "Leaf tint", "Multiplies the colour of leaves and grass (white = unchanged).")
	_color(t, "grass_tint", "Grass tint", "Colours the grass alone (white = unchanged).")
	_color(t, "bark_tint", "Bark tint", "Colours trunks and branches (white = unchanged).")
	_color(t, "rock_tint", "Rock tint", "Colours bare rock, cliffs and boulders (white = unchanged).")
	_color(t, "ground_tint", "Ground tint", "Colours the whole ground (white = unchanged).")
	_num(t, "ground_saturation", "Ground strength", 0, 1.5, 0.01, "", "0 is grey ground and rock (ash, moon dust), 1 as painted.")
	var gl := Label.new()
	gl.text = "A colour for each kind of ground"
	gl.add_theme_color_override("font_color", VistaStyle.text_muted())
	t.add_child(gl)
	var gg := GridContainer.new()
	gg.columns = 4
	gg.add_theme_constant_override("h_separation", 4)
	gg.add_theme_constant_override("v_separation", 4)
	var names := ["Grass floor", "Forest floor", "Rock", "Earth", "Sand", "Gravel", "Snow", "Dry soil"]
	for i in 8:
		var cp := ColorPickerButton.new()
		cp.edit_alpha = false
		cp.color = Color.WHITE
		cp.custom_minimum_size = Vector2(0, 24)
		cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cp.tooltip_text = names[i] + " (white = as painted)."
		cp.color_changed.connect(func(_c): _set_ground_colors())
		_ground_pickers.append(cp)
		gg.add_child(cp)
	t.add_child(gg)

	_heading(t, "Sky and light")
	_sky_color(t, "sky_tint", "Sky overhead", VistaBiomes.EARTH_ZENITH, "The colour of the sky overhead at noon. It still reddens at dusk, greys under cloud and darkens at night.")
	_sky_color(t, "horizon_tint", "Sky at horizon", VistaBiomes.EARTH_HORIZON, "The colour of the sky near the horizon at noon.")
	_color(t, "sun_tint", "Sunlight", "The colour of the sun's light (white = Earth's).")
	_color(t, "fog_tint", "Fog and haze", "Tints fog, haze and mist (white = the colour of the horizon).")
	_opt(t, "sky_body", "In the sky", ["Nothing", "A great moon", "A ringed planet", "Two moons"], "Something hanging in the sky, day and night: pale by day, bright after dark.")
	_color(t, "sky_body_color", "Its colour", "The colour of the moon or planet.")
	_num(t, "high_cloud", "High cloud", 0, 1, 0.01, "", "Thin wisps of cloud combed across the sky, far above the weather.")
	_num(t, "moon_phase", "Moon", 0, 1, 0.01, "", "The moon on the first night: 0 new, 0.25 first quarter, 0.5 full, 0.75 last quarter. With the day running it moves on every night, and full moons light the land more.")
	_num(t, "aurora", "Aurora", 0, 1, 0.01, "", "Curtains of light in the night sky.")
	_color(t, "aurora_color", "Aurora colour", "The colour of the aurora's lower edge.")
	_check(t, "airless", "No air (stars by day, no clouds)", "A world without air: a black sky full of stars round the clock, no clouds and no blue of day. Set the sky colours dark to match.")

	_heading(t, "Glow")
	_num(t, "glow", "Glow strength", 0, 3, 0.01, "", "How strongly glowing trees, plants and crystals glow. They glow most after dark.")
	_num(t, "grass_glow", "Glowing grass", 0, 1, 0.01, "", "Grass whose tips glow after dark.")
	_num(t, "motes", "Motes in air", 0, 1, 0.01, "", "Glowing specks drifting round you: spores, embers, will-o'-the-wisps.")
	_color(t, "glow_color", "Glow colour", "The colour of the glowing grass and the motes.")

	_heading(t, "Unearthly land")
	_note(t, "Shapes from stories rather than geology. These rebuild the land. The trees that grow nowhere on Earth are on the Details tab under Tree kinds.")
	_num(t, "spire_amount", "Stone spires", 0, 1, 0.01, "", "Needles and flat-topped stacks of rock standing out of the land.")
	_num(t, "spire_height", "Spire height", 10, 160, 1, " m", "How tall the tallest spires stand.")
	_num(t, "crater_amount", "Craters", 0, 1, 0.01, "", "A field of craters, large with small ones over them.")
	_num(t, "crater_size", "Crater size", 10, 160, 1, " m", "Radius of the largest craters.")
	_num(t, "floating_rocks", "Floating rocks", 0, 1, 0.01, "", "Rocks and islets hanging in the air, mossy on top. (They are scenery: nothing stands on them.)")
	_danger(_button(t, "Back to Earth", "Puts every biome setting back to Earth's own: colours, sky, glow and unearthly landforms (one undo step).", func(): plugin.reset_biome()))


func _fill_mix_options() -> void:
	if _mix_a == null:
		return
	for o in [_mix_a, _mix_b]:
		var keep: int = (o as OptionButton).selected
		(o as OptionButton).clear()
		for pid in _preset_ids:
			(o as OptionButton).add_item(VistaPresets.NAMES.get(pid, "★ " + pid.get_file().get_basename().capitalize()))
		if keep >= 0 and keep < _preset_ids.size():
			(o as OptionButton).select(keep)
	if _mix_a.selected <= 0 and _mix_b.selected <= 0 and _preset_ids.size() > 13:
		_mix_a.select(_preset_ids.find("coast"))
		_mix_b.select(_preset_ids.find("glowwood"))


func _set_ground_colors() -> void:
	var arr := PackedColorArray()
	var all_white := true
	for cp in _ground_pickers:
		arr.append(cp.color)
		if cp.color != Color.WHITE:
			all_white = false
	set_value("ground_colors", PackedColorArray() if all_white else arr)


func _choose_picture() -> void:
	if _picture_dialog == null:
		_picture_dialog = EditorFileDialog.new()
		_picture_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_picture_dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
		_picture_dialog.title = "A picture to take the colours from"
		_picture_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp, *.tga ; Pictures"])
		_picture_dialog.file_selected.connect(func(path): plugin.biome_from_picture(path))
		add_child(_picture_dialog)
	_picture_dialog.popup_centered_ratio(0.6)


# ------------------------------------------------------------------ sounds
## One row: the part's name, a slot for your sound, and how loud it plays.
func _sound_row(parent: Control, id: String, label: String, tip: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.text = label
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	l.custom_minimum_size.x = 90
	l.clip_text = true
	row.add_child(l)
	var pick := EditorResourcePicker.new()
	pick.base_type = "AudioStream"
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.tooltip_text = tip + "\nDrop a sound file here (or click to load one). Empty: silent."
	pick.resource_changed.connect(func(res): _set_sound(id, res))
	row.add_child(pick)
	var lv := EditorSpinSlider.new()
	lv.min_value = 0.0
	lv.max_value = 2.0
	lv.step = 0.05
	lv.value = 1.0
	lv.hide_slider = true
	lv.custom_minimum_size.x = 54
	lv.tooltip_text = "How loud this sound plays (1 = as recorded)."
	lv.value_changed.connect(func(v): _set_sound_level(id, v))
	row.add_child(lv)
	parent.add_child(row)
	_sound_rows[id] = [pick, lv]


func _set_sound(id: String, res: Resource) -> void:
	if land == null:
		return
	var d: Dictionary = land.recipe.sounds.duplicate()
	if res is AudioStream:
		d[id] = res
	else:
		d.erase(id)
	set_value("sounds", d)


func _set_sound_level(id: String, v: float) -> void:
	if land == null:
		return
	var d: Dictionary = land.recipe.sound_levels.duplicate()
	if is_equal_approx(v, 1.0):
		d.erase(id)
	else:
		d[id] = v
	set_value("sound_levels", d)


func _tab_sounds(t: VBoxContainer) -> void:
	_note(t, "Vista has no sounds of its own. Attach yours to any part of the landscape: drop a sound file on a slot, or click it to load one. A part with no sound is silent. Sounds that are not set to loop are played again when they end.")
	_num(t, "sound_volume", "Overall volume", 0, 1, 0.01, "", "Scales every sound below. 0 is silence.")
	var group := ""
	for s in VistaAmbience.SLOTS:
		if s[3] != group:
			group = s[3]
			_heading(t, group)
			if group == "Underfoot":
				_note(t, "A footstep on each kind of ground, for your character to play (the demo's example player does: it asks the landscape for the sound of the ground underfoot). Give a slot an AudioStreamRandomizer holding several takes and no two steps sound alike.")
		_sound_row(t, s[0], s[1], s[2])
	_heading(t, "What you added")
	_note(t, "Every named place, zone of your own and prop model gets a slot here as you add it. A place's or prop's sound comes from where it stands; a zone's plays while you are in it.")
	_own_sounds = VBoxContainer.new()
	_own_sounds.add_theme_constant_override("separation", 4)
	t.add_child(_own_sounds)
	_danger(_button(t, "Remove every sound", "Empties every slot on this tab (one undo step). Your sound files are not touched.", func():
		set_values({"sounds": {}, "sound_levels": {}}, "Remove every sound")))


## The slots for what you added yourself: places, zones and props.
func _fill_own_sounds() -> void:
	if _own_sounds == null or land == null:
		return
	var rows := []
	for pl in land.recipe.places:
		var nm := str(pl.get("name", ""))
		rows.append(["place:" + nm, nm, "Comes from the place named " + nm + " and carries about 50 m: a camp fire, a village, a mill."])
	for z in land.recipe.custom_zones:
		if z:
			rows.append(["zone:" + z.name, z.name + " (zone)", "Plays while you are inside your zone " + z.name + "."])
	var seen := {}
	for p in land.recipe.props:
		var sc := str(p.get("scene", ""))
		if sc == "" or seen.has(sc):
			continue
		seen[sc] = true
		var nice := sc.trim_prefix("builtin:").get_file().get_basename().capitalize()
		rows.append(["prop:" + sc, nice, "Comes from the nearest " + nice + " and carries about 28 m."])
	var key := ""
	for r in rows:
		key += r[0] + "|"
	if key == _own_sounds_key:
		return
	_own_sounds_key = key
	for c in _own_sounds.get_children():
		c.queue_free()
	for id in _sound_rows.keys():
		if str(id).contains(":"):
			_sound_rows.erase(id)
	if rows.is_empty():
		var none := Label.new()
		none.text = "Nothing yet: add a named place (Details), a zone of your own (Zones) or a prop (Props)."
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.add_theme_color_override("font_color", VistaStyle.text_muted())
		_own_sounds.add_child(none)
	for r in rows:
		_sound_row(_own_sounds, r[0], r[1], r[2])


func _tab_review(t: VBoxContainer) -> void:
	_heading(t, "Light and weather")
	_note(t, "Light and weather switch live, without rebuilding.")
	_num(t, "time_of_day", "Time of day", 0, 24, 0.05, " h", "Moves the sun. Sunrise is about 5:30, sunset about 19:30.")
	_opt(t, "season", "Season", VistaAtmosphere.SEASON_NAMES, "Autumn colours, winter snow and bare branches, or spring blossom and fresh green.")
	_opt(t, "weather", "Weather", VistaAtmosphere.WEATHER_NAMES, "Rain wets the ground; storms add wind and lightning.")
	_num(t, "mist", "Mist", 0, 1, 0.01, "", "Valley mist and sun shafts.")
	_num(t, "fog_distance", "Fog distance", 150, 4000, 10, " m", "Roughly how far you can see on a clear day.")
	_num(t, "cloud_shadows", "Cloud shadows", 0, 1, 0.01, "", "Shadows of clouds drifting over the land.")
	_heading(t, "The picture's look")
	_note(t, "A ready-made look sets the hour, the weather and everything below in one go, and stops the clock and the changing weather, as a level's are. Change any of it afterwards.")
	var lk := OptionButton.new()
	lk.add_item("Pick a look…")
	for lid in VistaLooks.ORDER:
		lk.add_item(VistaLooks.NAMES[lid])
		lk.set_item_tooltip(lk.item_count - 1, VistaLooks.NOTES[lid])
	lk.add_item("Plain (no grade)")
	lk.item_selected.connect(func(i):
		if i <= 0:
			return
		if i > VistaLooks.ORDER.size():
			set_values(VistaLooks.PLAIN, "Look: plain")
		else:
			set_values(VistaLooks.values(VistaLooks.ORDER[i - 1]), "Look: " + VistaLooks.NAMES[VistaLooks.ORDER[i - 1]])
		lk.select(0))
	_labeled(t, "Ready-made", lk, "Looks for a level: dawn rain, desert dust, autumn dusk, tropical storm, snow at night, blizzard and more.")
	_num(t, "exposure", "Exposure", 0.25, 4, 0.01, "", "How bright the picture is exposed (1 = as the light is). Raise it for a level at night.")
	_num(t, "contrast", "Contrast", 0.5, 1.5, 0.01, "", "1 = as it comes.")
	_num(t, "saturation", "Saturation", 0, 2, 0.01, "", "How strong the colours are (1 = as they come, 0 = grey).")
	_color(t, "grade_shadows", "Shadows towards", "Pushes the dark tones towards this colour (mid grey = not at all).")
	_color(t, "grade_highlights", "Highlights towards", "Pushes the bright tones towards this colour (mid grey = not at all).")
	_num(t, "fog_sun_scatter", "Haze lit by the sun", 0, 1, 0.01, "", "How strongly the haze lights up towards the sun.")
	_num(t, "vignette", "Dark corners", 0, 0.6, 0.01, "", "Darkens the corners of the picture, in the game only.")
	_heading(t, "In the game")
	_num(t, "day_length", "Day length", 0, 120, 0.5, " min", "Minutes for one full day and night. 0 keeps the time still.")
	_check(t, "weather_changes", "Weather changes by itself", "Clear skies cloud over, rain comes and goes.")
	_num(t, "weather_minutes", "Change every", 0.5, 60, 0.5, " min", "About how often the weather changes.")
	_num(t, "wildlife", "Wildlife", 0, 2, 0.01, "", "Birds overhead, butterflies over meadows and fish in the water.")
	for nc in [["harvest_in_game", "Pick up rocks (E)", "Look at a rock and press E. The signal rock_gathered tells your game."],
			["minimap_in_game", "Minimap (M)", "A small map in the corner. M switches between small, large and hidden."],
			["randomize_on_start", "A new random world each time", "Every time the game starts, a fresh seed makes a new world (with a loading screen)."],
			["navigation_in_game", "Navigation for NPCs", "Builds a navigation mesh in the background when the game starts, so NavigationAgent3D works without baking."],
			["place_markers_in_game", "Show place markers in the game", "Poles with names over your named places (the compass and minimap always show them)."],
			["map_boundary", "Walls at the map's edges", "Invisible walls along the edges, as high as the sky, so the player cannot leave the map. Sides joined to another map stay open."],
			["loading_screen", "Show my loading screen", "Shows the loading screen scene below while the world builds when the game starts."],
			["debug_in_game", "Debug overlay and menu (F3)", "F3: frame times, draw calls, triangles and what is drawn near you. F3 again: a menu to switch parts off and on. Shift+F3 measures what every part of the world costs, Ctrl+F3 saves a report."]]:
		var cb := CheckBox.new()
		cb.text = nc[1]
		cb.tooltip_text = nc[2]
		var prop: String = nc[0]
		cb.toggled.connect(func(on): _set_node(prop, on, false))
		_controls["@" + prop] = cb
		t.add_child(cb)
	# your own character (Vista has none of its own)
	_player_picker = EditorResourcePicker.new()
	_player_picker.base_type = "PackedScene"
	_player_picker.resource_changed.connect(func(res): _set_node("player_scene", res, false))
	_labeled(t, "Player scene", _player_picker, "Your character: a scene of yours whose root is a Node3D (a CharacterBody3D with a camera, say). When the game starts and the scene has no camera, Vista stands one on the start point and follows it. See VistaPlayer for what it is told; the demo project's res://player/ is an example to copy. Empty: nothing is spawned, and you put your character in the scene yourself.")
	# your own loading screen (Vista has none of its own)
	_loading_picker = EditorResourcePicker.new()
	_loading_picker.base_type = "PackedScene"
	_loading_picker.resource_changed.connect(func(res): _set_node("loading_screen_scene", res, false))
	_labeled(t, "Loading screen", _loading_picker, "A scene of yours shown while the world builds when the game starts (see VistaLoading for what it is told; the demo project's res://loading/ has an example). Empty: none.")
	_opt(t, "quality", "Graphics", QUALITY_ITEMS, QUALITY_TIP, QUALITY_VALUES)
	_auto_label = Label.new()
	_auto_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_auto_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	_auto_label.add_theme_font_size_override("font_size", 12)
	t.add_child(_auto_label)
	_heading(t, "Try it and ship it")
	_button(t, "Walk it", "Saves the scene and runs it with your character (the Player scene in the Vista Game panel, or one already in the scene). M switches the map, F3 opens the debug menu.", func(): plugin.walk_it())
	var wf := CheckBox.new()
	wf.text = "Start where the view looks"
	wf.tooltip_text = "Walk it starts on the ground in the middle of the 3D view (or at the Start place, or a clear spot, when this is off)."
	wf.button_pressed = walk_from_view
	wf.toggled.connect(func(on): walk_from_view = on)
	t.add_child(wf)
	var nb := CheckBox.new()
	nb.text = "Include a navigation mesh"
	nb.button_pressed = true
	nb.toggled.connect(func(on): bake_navigation = on)
	t.add_child(nb)
	_button(t, "Bake for game", "Saves an ordinary scene with ground, trunk and rock collision and a navigation mesh into res://vista_baked/. Instance it in your game.", func(): plugin.bake())
	_button(t, "Export for other engines", "Writes a height map (EXR and 16-bit RAW), ground masks and a CSV of every tree and rock to res://vista_export/.", func(): plugin.export_data())


# ================================================================== state
func set_landscape(l: VistaLandscape) -> void:
	if land and is_instance_valid(land):
		land.set_brush(Vector3.ZERO, 0.0, false)
		land.set_ground_view(0)
	land = l
	if land and ground_view != 0:
		land.set_ground_view(ground_view, contour_step)
	_set_tool("")
	var has := land != null
	_apply_mode()
	for bp in bottom_panels:
		((bp[1] as Control).get_node("Empty") as Control).visible = not has
		((bp[1] as Control).get_node("Body") as Control).visible = has
	_no_land.visible = not has
	if _map_card:
		_map_card.visible = has and not simple_mode
	if _banner:
		_banner.compact = has
	_set_gallery_open(not has)
	_create_btn.text = "Replace landscape" if has else "Create landscape"
	_create_btn.icon = VistaStyle.icon("Reload" if has else "Add")
	if has:
		var idx := _preset_ids.find(land.recipe.preset)
		if idx >= 0:
			_preset_opt.select(idx)
		_map.land = land
		_update_blurb()
		refresh()


func _update_blurb() -> void:
	var id := _preset_ids[_preset_opt.selected] if _preset_opt.selected >= 0 else ""
	_blurb.text = VistaPresets.BLURBS.get(id, "Your saved landscape: " + id.get_file().get_basename())
	_sync_cards()
	if _start_title and not _gallery_open:
		_set_gallery_open(false)


func _fill_presets() -> void:
	var keep := _preset_ids[_preset_opt.selected] if _preset_opt.selected >= 0 and _preset_opt.selected < _preset_ids.size() else ""
	_preset_opt.clear()
	_preset_ids.clear()
	for p in VistaPresets.ORDER + VistaPresets.FICTION:
		_preset_opt.add_item(VistaPresets.NAMES[p])
		_preset_ids.append(p)
	var dir := DirAccess.open(USER_PRESETS)
	if dir:
		var files := dir.get_files()
		files.sort()
		for f in files:
			if f.ends_with(".tres") or f.ends_with(".res"):
				_preset_opt.add_item("★ " + f.get_basename().capitalize())
				_preset_ids.append(USER_PRESETS.path_join(f))
	var idx := _preset_ids.find(keep)
	_preset_opt.select(maxi(idx, 0))
	_fill_mix_options()
	_section = _section_of(_preset_ids[_preset_opt.selected]) if not _preset_ids.is_empty() else 0
	_fill_cards()


func _section_of(pid: String) -> int:
	return 2 if pid.begins_with("res://") else (1 if pid in VistaPresets.FICTION else 0)


func _show_section(s: int) -> void:
	_section = s
	_fill_cards()


## The cards of the section showing (Earth, Never were, Yours).
func _fill_cards() -> void:
	if _gallery == null:
		return
	for i in _section_btns.size():
		_section_btns[i].set_pressed_no_signal(i == _section)
	for c in _gallery.get_children():
		_gallery.remove_child(c)
		c.queue_free()
	for i in _preset_ids.size():
		var pid: String = _preset_ids[i]
		if _section_of(pid) != _section:
			continue
		var card := VistaStyle.PresetCard.new()
		card.preset = pid
		card.user = pid.begins_with("res://")
		if card.user:
			card.photo_path = pid.get_basename() + ".jpg"
			VistaStyle.forget_photo(card.photo_path)
		card.title = VistaPresets.NAMES.get(pid, pid.get_file().get_basename().capitalize())
		card.tooltip_text = VistaPresets.BLURBS.get(pid, "Your saved landscape.")
		card.button_group = _card_group
		var ii := i
		card.pressed.connect(func():
			_preset_opt.select(ii)
			_update_blurb())
		_gallery.add_child(card)
	if _gallery.get_child_count() == 0:
		var none := Label.new()
		none.text = "Nothing saved yet. Shape a landscape or a biome, then save it under My landscapes on the World tab."
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.custom_minimum_size = Vector2(200, 0)
		none.add_theme_color_override("font_color", VistaStyle.text_muted())
		_gallery.add_child(none)
	_sync_cards()


func _sync_cards() -> void:
	if _gallery == null:
		return
	for c in _gallery.get_children():
		if c is VistaStyle.PresetCard:
			var on: bool = _preset_opt.selected >= 0 and _preset_opt.selected < _preset_ids.size() and (c as VistaStyle.PresetCard).preset == _preset_ids[_preset_opt.selected]
			(c as Button).set_pressed_no_signal(on)
			c.queue_redraw()


func _save_preset() -> void:
	if land == null:
		return
	var nm := _preset_name.text.strip_edges().validate_filename()
	if nm == "":
		show_message("Type a name first.")
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER_PRESETS))
	var copy: VistaRecipe = land.recipe.duplicate(true)
	var path := USER_PRESETS.path_join(nm + ".tres")
	var err := ResourceSaver.save(copy, path)
	if err == OK:
		_save_snapshot(USER_PRESETS.path_join(nm + ".jpg"))
		show_message("Saved as " + path)
		_fill_presets()
		EditorInterface.get_resource_filesystem().scan()
	else:
		show_message("Could not save the landscape (error %d)." % err)


## A photograph for a saved landscape's card: what the editor's 3D view shows now (or
## the map from above when there is no 3D view), cropped to the cards' 16:10 frame.
func _save_snapshot(path: String) -> void:
	var img: Image = null
	var vp := EditorInterface.get_editor_viewport_3d(0)
	if vp and vp.get_texture():
		img = vp.get_texture().get_image()
	if (img == null or img.is_empty()) and land and land.overview:
		img = land.overview.duplicate() as Image
	if img == null or img.is_empty():
		return
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGB8)
	var w := img.get_width()
	var h := img.get_height()
	var cw := mini(w, roundi(h * 1.6))
	var ch := mini(h, roundi(cw / 1.6))
	img = img.get_region(Rect2i((w - cw) / 2, (h - ch) / 2, cw, ch))
	img.resize(400, 250, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(ProjectSettings.globalize_path(path), 0.88)
	VistaStyle.forget_photo(path)


func show_message(text: String) -> void:
	_message = text
	_message_time = 8.0


func _set_tool(id: String, mode: int = -1) -> void:
	tool = id
	if mode >= 0:
		brush_mode = mode
	for e in _tool_btn_list:
		if is_instance_valid(e[0]):
			(e[0] as BaseButton).set_pressed_no_signal(id != "" and id == e[1] and (int(e[2]) < 0 or int(e[2]) == brush_mode))
	tool_set.emit(id, brush_mode)
	if id == "":
		if land and is_instance_valid(land):
			land.set_brush(Vector3.ZERO, 0.0, false)
	if plugin:
		plugin.tool_changed()
	match id:
		"sculpt": _hint.text = "Drag on the ground to sculpt. Ctrl + wheel: brush size."
		"area": _hint.text = ("Drag to add to the play area." if brush_mode == 0 else "Drag to take away from the play area.") + " Shift swaps. Ctrl + wheel: brush size."
		"pad": _hint.text = "Click on the ground to add a ground pad. Shift + click removes the nearest."
		"look": _hint.text = "Click the spot the player faces at the start."
		"zone": _hint.text = "Drag to paint " + (VistaRecipe.ZONE_NAMES[zone_value - 1] if zone_value > 0 else "automatic") + ". Regrows when you let go."
		"surface": _hint.text = ["Drag to paint colour on the ground.", "Drag to make the ground wet.", "Drag to clean painted colour and wetness off.",
			"Drag to cut a hole through the ground (and its collision).", "Drag to close a hole."][clampi(brush_mode, 0, 4)] + " Ctrl + wheel: brush size."
		"path", "river", "road", "wall", "fence", "hedge", "power": _hint.text = "Click to add points. Double-click or Enter to finish, Esc to cancel."
		"edit_lines": _hint.text = "Drag a point to move it. Shift + click a line to add a point. Right-click a point to delete it."
		"pond": _hint.text = "Click in a hollow to fill it. Shift + click removes the nearest pond."
		"place": _hint.text = "Click to mark a place. Shift + click removes the nearest one."
		"start": _hint.text = "Click the spot where the player begins."
		"lake": _hint.text = "Drag over the ground where the lake goes; let go to dig and fill it."
		"stamp": _hint.text = "Click to press the landform in. Ctrl + mouse wheel changes its size."
		"ramp": _hint.text = "Click where the slope starts, then where it ends. Esc cancels."
		"prop": _hint.text = "Click on the ground to place."
		"prop_remove": _hint.text = "Click near a prop to remove it."
		_: _hint.text = ""
	_hint.visible = _hint.text != "" and not simple_mode


func _process(delta: float) -> void:
	if brush_size != _last_size:
		# keep every Brush size field in step (Ctrl + wheel changes it from the 3D view)
		_last_size = brush_size
		for sp in _size_spins:
			if is_instance_valid(sp) and absf(sp.value - brush_size) > 0.001:
				sp.set_value_no_signal(brush_size)
	if not is_visible_in_tree():
		return
	if _message_time > 0.0:
		_message_time -= delta
	if land and (not is_instance_valid(land) or not land.is_inside_tree()):
		set_landscape(null)
	if land and is_instance_valid(land):
		var busy := land.is_busy()
		_progress.visible = busy
		_progress.value = land.progress
		# how long the build took, for a few seconds after it
		var th := hash(land.build_times)
		if th != _built_hash and not land.build_times.is_empty():
			_built_hash = th
			var total := 0.0
			for k in land.build_times:
				total += float(land.build_times[k])
			_built_note = "Built in %.1f s" % (total / 1e6)
			if float(land.build_times.get("land", 0)) < 1000.0 and float(land.build_times.get("ground", 1)) < 1000.0:
				_built_note += " (details only)"
			elif float(land.build_times.get("land", 0)) < 1000.0:
				_built_note += " (land kept)"
			_built_time = 6.0
		_built_time = maxf(_built_time - delta, 0.0)
		_status.text = _message if _message_time > 0.0 else (land.status + "…" if busy else (_built_note if _built_time > 0.0 else ""))
	else:
		_progress.visible = false
		_status.text = _message if _message_time > 0.0 else ""
	_status.visible = _status.text != ""
	var has_map := land != null and is_instance_valid(land) and land.overview != null
	_map_body.visible = has_map and _map_open
	if has_map:
		if not _map.has_meta("img") or _map.get_meta("img") != land.overview:
			_map.texture = _rounded_map(land.overview, roundi(8.0 * land.overview.get_width() / 132.0))
			_map.set_meta("img", land.overview)
			_update_map_stats()
		_map.queue_redraw()
		_auto_label.text = land.auto_reason if land.recipe.quality == 3 else ""
		_auto_label.visible = _auto_label.text != ""
		var seams := land.recipe.seam_sides
		for d in _neighbour_buttons:
			_neighbour_buttons[d].disabled = (seams & {"n": 1, "s": 2, "e": 4, "w": 8}[d]) != 0


func refresh() -> void:
	if land == null or not is_instance_valid(land):
		return
	if plugin:
		plugin.lines_changed()
	var r := land.recipe
	for prop in _controls:
		var c: Control = _controls[prop]
		if prop.begins_with("@"):
			continue
		var v = r.get(prop.get_slice("#", 0))
		if c is EditorSpinSlider:
			(c as EditorSpinSlider).set_value_no_signal(float(v))
		elif c is OptionButton:
			if c.has_meta("values"):
				var vals: Array = c.get_meta("values")
				var best := 0
				for i in vals.size():
					if is_equal_approx(float(vals[i]), float(v)):
						best = i
				(c as OptionButton).select(best)
			else:
				(c as OptionButton).select(int(v))
		elif c is CheckBox:
			(c as CheckBox).set_pressed_no_signal(bool(v))
		elif c is ColorPickerButton:
			if c.has_meta("earth"):
				v = VistaBiomes.from_tint(v, c.get_meta("earth"))
			(c as ColorPickerButton).color = v
	_fill_own_sounds()
	for id in _sound_rows:
		var pair: Array = _sound_rows[id]
		(pair[0] as EditorResourcePicker).edited_resource = land.recipe.sounds.get(id) as AudioStream
		(pair[1] as EditorSpinSlider).set_value_no_signal(float(land.recipe.sound_levels.get(id, 1.0)))
	if _biome_name and not _biome_name.has_focus():
		_biome_name.text = land.recipe.biome_name
	for i in _ground_pickers.size():
		_ground_pickers[i].color = land.recipe.ground_colors[i] if i < land.recipe.ground_colors.size() else Color.WHITE
	(_controls["@show_surroundings"] as CheckBox).set_pressed_no_signal(land.show_surroundings)
	for np in ["harvest_in_game", "minimap_in_game", "randomize_on_start", "navigation_in_game", "place_markers_in_game", "map_boundary", "debug_in_game", "loading_screen"]:
		(_controls["@" + np] as CheckBox).set_pressed_no_signal(bool(land.get(np)))
	if _loading_picker:
		_loading_picker.edited_resource = land.loading_screen_scene
	if _player_picker:
		_player_picker.edited_resource = land.player_scene
	_place_list.clear()
	for pl in r.places:
		var ic := clampi(int(pl.get("icon", 0)), 0, PLACE_ICONS.size() - 1)
		var pim := Image.create_empty(12, 12, false, Image.FORMAT_RGB8)
		pim.fill(VistaLandscape.PLACE_COLORS[ic])
		_place_list.add_item("%s  (%s)" % [pl.get("name", "?"), PLACE_ICONS[ic].get_slice(" ", 0)], ImageTexture.create_from_image(pim))
	_import_label.text = ("Imported map: %d × %d samples" % [r.import_res, r.import_res]) if r.import_res > 0 and r.import_data.size() > 0 else "No imported map."
	if _area_label:
		var pa: VistaPlayArea = land.play_area
		_area_label.text = ("Play area: %.2f km² of the map's %.2f" % [pa.share * r.map_size * r.map_size / 1e6, r.map_size * r.map_size / 1e6]) if pa != null and r.play_area_res > 0 else "No play area: the whole map is played."
	_refresh_tree_kinds(r)
	_fill_zone_options()
	_zone_list.clear()
	for z in r.custom_zones:
		var zi := _zone_list.add_item(z.name if z else "(empty)")
		if z:
			var im := Image.create_empty(12, 12, false, Image.FORMAT_RGB8)
			im.fill(z.color)
			_zone_list.set_item_icon(zi, ImageTexture.create_from_image(im))
	(_controls["@own_sky_and_light"] as CheckBox).set_pressed_no_signal(land.own_sky_and_light)
	var lvl := r.water_level
	var on := r.water_level > -999.0 or r.water_fill > 0.0
	if r.water_fill > 0.0 and land.water_level > -999.0:
		lvl = land.water_level
	if _simple_water:
		var share := r.water_fill
		if share <= 0.0 and on and not land.masks.is_empty():
			# a fixed water level: count how much of the map it covers
			var under: PackedByteArray = land.masks.under
			var wet := 0
			var seen := 0
			for k in range(0, under.size(), 37):
				wet += under[k]
				seen += 1
			share = float(wet) / maxf(seen, 1.0)
		_simple_water.set_value_no_signal(roundf(clampf(share, 0.0, 0.7) * 100.0) if on else 0.0)
	(_controls["@water_on"] as CheckBox).set_pressed_no_signal(on)
	(_controls["@water_level"] as EditorSpinSlider).set_value_no_signal(lvl if on else 0.0)
	for key in _pickers:
		var parts: PackedStringArray = key.split(":")
		var val = r.get(parts[0])
		var idx := int(parts[1])
		var res: Resource = null
		if idx >= 0:
			if val is Array and idx < val.size():
				res = val[idx]
		else:
			res = val
		_pickers[key].edited_resource = res


func _suggest_level() -> float:
	if land == null or land.heights.is_empty():
		return 0.0
	return VistaHeightfield.level_for_fill(land.heights, 0.12)


# ================================================================== changing values (all undoable)
func set_value(prop: String, value: Variant) -> void:
	if land == null or not is_instance_valid(land):
		return
	var old = land.recipe.get(prop)
	if typeof(old) == typeof(value) and old == value:
		return
	if old is Array:
		old = old.duplicate()
	var ur := plugin.get_undo_redo()
	ur.create_action("Landscape: " + prop.capitalize(), UndoRedo.MERGE_ENDS, land)
	ur.add_do_method(land, "set_param", prop, value)
	ur.add_undo_method(land, "set_param", prop, old)
	ur.add_do_method(self, "refresh")
	ur.add_undo_method(self, "refresh")
	ur.commit_action()


func set_values(values: Dictionary, label: String = "Landscape: water") -> void:
	if land == null:
		return
	var ur := plugin.get_undo_redo()
	ur.create_action(label, UndoRedo.MERGE_ENDS, land)
	for prop in values:
		ur.add_do_method(land, "set_param", prop, values[prop])
		ur.add_undo_method(land, "set_param", prop, land.recipe.get(prop))
	ur.add_do_method(self, "refresh")
	ur.add_undo_method(self, "refresh")
	ur.commit_action()


func _set_array_item(prop: String, idx: int, res: Resource, length: int) -> void:
	if land == null:
		return
	var arr: Array = land.recipe.get(prop).duplicate()
	while arr.size() < length:
		arr.append(null)
	arr[idx] = res
	set_value(prop, arr)


func _set_node(prop: String, value: Variant, rebuild: bool = true) -> void:
	if land == null:
		return
	var ur := plugin.get_undo_redo()
	ur.create_action("Landscape: " + prop.capitalize())
	ur.add_do_property(land, prop, value)
	ur.add_undo_property(land, prop, land.get(prop))
	if rebuild:
		ur.add_do_method(land, "request_rebuild", 1, true)
		ur.add_undo_method(land, "request_rebuild", 1, true)
	ur.add_do_method(self, "refresh")
	ur.add_undo_method(self, "refresh")
	ur.commit_action()


# ================================================================== zones of your own
func _fill_zone_options() -> void:
	if _zone_opt == null:
		return
	var keep := zone_value
	_zone_opt.clear()
	var names: PackedStringArray = land.zone_names() if land and is_instance_valid(land) else PackedStringArray(VistaRecipe.ZONE_NAMES)
	for i in names.size():
		_zone_opt.add_item(names[i] if i < VistaRecipe.ZONE_NAMES.size() else "★ " + names[i])
		_zone_opt.set_item_metadata(_zone_opt.item_count - 1, i + 1)
	_zone_opt.add_item("Automatic (erase painting)")
	_zone_opt.set_item_metadata(_zone_opt.item_count - 1, 0)
	var sel := 1
	for i in _zone_opt.item_count:
		if int(_zone_opt.get_item_metadata(i)) == keep:
			sel = i
	_zone_opt.select(sel)
	zone_value = int(_zone_opt.get_item_metadata(sel))


func _add_zone() -> void:
	if land == null:
		return
	var z := VistaZone.new()
	z.name = "My zone %d" % (land.recipe.custom_zones.size() + 1)
	z.color = Color.from_hsv(randf(), 0.55, 0.85)
	var arr: Array[VistaZone] = []
	arr.assign(land.recipe.custom_zones)
	arr.append(z)
	set_value("custom_zones", arr)
	EditorInterface.edit_resource(z)
	show_message("Added %s. Set its ground, grass, trees and plant layers in the Inspector, then paint it." % z.name)


func _edit_zone(i: int) -> void:
	if land == null:
		return
	if i < 0:
		var sel := _zone_list.get_selected_items()
		if sel.is_empty():
			show_message("Pick a zone in the list first.")
			return
		i = sel[0]
	if i < land.recipe.custom_zones.size() and land.recipe.custom_zones[i]:
		EditorInterface.edit_resource(land.recipe.custom_zones[i])


func _remove_zone() -> void:
	if land == null:
		return
	var sel := _zone_list.get_selected_items()
	if sel.is_empty():
		show_message("Pick a zone in the list first.")
		return
	var arr: Array[VistaZone] = []
	arr.assign(land.recipe.custom_zones)
	arr.remove_at(sel[0])
	set_value("custom_zones", arr)


# ================================================================== play area
func _open_area() -> void:
	if land == null:
		return
	if _area_dialog == null:
		_area_dialog = EditorFileDialog.new()
		_area_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_area_dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
		_area_dialog.title = "Load a play area picture"
		_area_dialog.filters = PackedStringArray(["*.png, *.webp, *.jpg, *.jpeg, *.exr ; Images"])
		_area_dialog.file_selected.connect(_area_file)
		add_child(_area_dialog)
	_area_dialog.popup_file_dialog()


func _save_area() -> void:
	if land == null:
		return
	if land.recipe.play_area_res < 2 or land.recipe.play_area.is_empty():
		show_message("There is no play area to save yet.")
		return
	if _area_save_dialog == null:
		_area_save_dialog = EditorFileDialog.new()
		_area_save_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		_area_save_dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
		_area_save_dialog.title = "Save the play area as a picture"
		_area_save_dialog.filters = PackedStringArray(["*.png ; PNG"])
		_area_save_dialog.file_selected.connect(func(path: String):
			var n: int = land.recipe.play_area_res
			var img := Image.create_from_data(n, n, false, Image.FORMAT_L8, land.get_area_paint())
			var err := img.save_png(path)
			show_message("Play area saved to %s." % path.get_file() if err == OK else "Could not write that file."))
		add_child(_area_save_dialog)
	_area_save_dialog.popup_file_dialog()


func _area_file(path: String) -> void:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		show_message("Could not read that picture.")
		return
	var res := clampi(roundi(land.recipe.map_size / (16.0 if land.recipe.map_size > 1024.0 else 8.0)), 16, 1024)
	var mask := VistaPlayArea.mask_from_image(img, res)
	if mask.count(0) == mask.size():
		show_message("Nothing in that picture is white: there would be no play area.")
		return
	set_values({"play_area": VistaPlayArea.pack(mask), "play_area_res": res}, "Load play area")
	show_message("Play area loaded from %s." % path.get_file())


# ================================================================== height import
func _open_import() -> void:
	if land == null:
		return
	if _import_dialog == null:
		_import_dialog = EditorFileDialog.new()
		_import_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_import_dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
		_import_dialog.title = "Import a height map"
		_import_dialog.filters = PackedStringArray(["*.png, *.exr, *.tif, *.tiff, *.webp ; Images", "*.raw, *.r16 ; 16-bit RAW"])
		_import_dialog.file_selected.connect(_import_file)
		add_child(_import_dialog)
	_import_dialog.popup_file_dialog()


func _import_file(path: String) -> void:
	var res := VistaHeightfield.load_height_file(path, import_min, maxf(import_max, import_min + 1.0))
	if res.is_empty():
		show_message("Could not read that file as a height map. Use a square 16-bit PNG, EXR or RAW.")
		return
	set_values({"import_data": res.data, "import_res": res.res, "import_strength": maxf(land.recipe.import_strength, 0.5)}, "Import height map")
	show_message("Imported %s (%d × %d)." % [path.get_file(), res.res, res.res])


# ================================================================== Poly Haven
func _open_polyhaven(kind: String) -> void:
	if land == null:
		return
	if _polyhaven == null:
		_polyhaven = load("res://addons/vista/editor/vista_polyhaven.gd").new()
		_polyhaven.texture_ready.connect(_on_ph_texture)
		_polyhaven.model_ready.connect(_on_ph_model)
		EditorInterface.get_base_control().add_child(_polyhaven)
	_polyhaven.open(kind)


func _on_ph_texture(layer: int, albedo: Texture2D, normal: Texture2D) -> void:
	if land == null:
		return
	var a: Array = land.recipe.ground_textures.duplicate()
	var nrm: Array = land.recipe.ground_normals.duplicate()
	while a.size() < 8:
		a.append(null)
	while nrm.size() < 8:
		nrm.append(null)
	a[layer] = albedo
	nrm[layer] = normal
	var ta: Array[Texture2D] = []
	ta.assign(a)
	var tn: Array[Texture2D] = []
	tn.assign(nrm)
	set_values({"ground_textures": ta, "ground_normals": tn}, "Poly Haven texture")


func _on_ph_model(slot: int, scene: Resource, path: String) -> void:
	if land == null:
		return
	match slot:
		0, 1: _set_array_item("tree_meshes", slot, scene, 2)
		2: set_value("shrub_mesh", scene)
		3: set_value("rock_mesh", scene)
		_:
			EditorInterface.get_file_system_dock().navigate_to_path(path)
			prop_source = PROP_BUILTINS.size()
			show_message("Selected %s in the FileSystem. Use Props → Place (\"Selected file\") to put it down." % path.get_file())





## Zone painting rules from the Follow the ground settings.
func paint_filter() -> Dictionary:
	var f := {"square": brush_square}
	if filter_on:
		f["slope_min"] = filter_slope.x
		f["slope_max"] = filter_slope.y
		f["height_min"] = filter_height.x
		f["height_max"] = filter_height.y
	return f

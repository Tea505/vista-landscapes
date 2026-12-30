class_name VistaDebug
extends CanvasLayer
## The debug overlay and menu for Vista worlds in the game: what each frame costs, what
## it is made of, and which parts of the world are worth optimizing.
##
##   F3            the overlay (frame times, draw calls, triangles, memory, and what
##                 Vista is drawing near you); press again for the debug menu, again
##                 to close it
##   Shift+F3      measures every part of the world: each is switched off for a moment
##                 and the frame times and draw calls with and without it are compared
##   Ctrl+F3       saves a report (user://vista_debug_report.txt, and next to
##                 project.godot when run from the editor)
##   F4            the benchmark: one lap of a fixed walk, then the Shift+F3 measurement
##                 from the lap's start, saved together as vista_benchmark_report.txt
##                 (same two places): the frame rate, what limits it, the slowest
##                 frames and why, each part's cost, what lighter settings would save
##
## The menu also switches parts off and on by hand, changes the quality, and shows
## the overdraw and lighting views. Vista adds one of these by itself (the landscape's,
## streamer's and baked scene's debug_in_game setting); you can add your own too.
## Command line (after --): --vista-debug shows the overlay from the start,
## --vista-cost runs the measurement after a few seconds and prints it,
## --vista-benchmark runs the benchmark once the world is ready (with --vista-quit the
## game closes when the report is saved).

const EVERY := 0.25
const DIP_WINDOW := 5.0
## Frames left to settle and frames measured for each run of the parts measurement.
var SETTLE := 10
var SAMPLE := 18
## The waits after a setting is switched (see _alternatives) are multiplied by this.
var WAIT_SCALE := 1.0

var _mode := 0                  # 0 off, 1 overlay, 2 overlay and menu
var _root: VBoxContainer
var _label: Label
var _menu: VBoxContainer
var _cost_label: Label
var _toast: Label
var _toast_box: PanelContainer
var _cost_panel: PanelContainer
var _fps_chip: Label
var _menu_panel: PanelContainer
var _toast_t := 0.0
var _t := 0.0
var _vista_t := 0.0
var _vista_lines := PackedStringArray()
var _cpu := 0.0
var _gpu := 0.0
var _frame := 0.0
var _measuring := false
var _dip_usec := 0
var _dip_now := [0.0, 0.0, 0.0]
var _dip := [0.0, 0.0, 0.0]
var _dip_left := DIP_WINDOW
var _tri_cache := {}
var _manual := {}               # part name -> undo Callable (switched off in the menu)
var _checks := {}
var _cost_text := ""
var _cost_rows: Array = []
var _testing := false
var _mouse_was := Input.MOUSE_MODE_VISIBLE


## Adds the overlay to the scene once (any Vista node may ask).
static func ensure(from: Node) -> void:
	if from == null or not from.is_inside_tree() or Engine.is_editor_hint():
		return
	var tree := from.get_tree()
	if tree.get_first_node_in_group("vista_debug"):
		return
	var d := VistaDebug.new()
	d.name = "VistaDebug"
	d.add_to_group("vista_debug")
	tree.root.add_child.call_deferred(d)


func _ready() -> void:
	layer = 120
	_build_ui()
	_toast_box.visible = false
	_set_mode(0)
	var args := OS.get_cmdline_user_args()
	if "--vista-debug" in args:
		_set_mode.call_deferred(1)
	if "--vista-cost" in args:
		_cost_after.call_deferred(4.0)
	if "--vista-benchmark" in args:
		_benchmark_when_ready.call_deferred("--vista-quit" in args)


func _cost_after(wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	await measure_parts()
	print(_cost_text)


# ------------------------------------------------------------------ the panels
func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_TOP_LEFT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 52)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.theme = VistaUi.menu_theme()
	add_child(margin)
	var panel := PanelContainer.new()
	var sb := VistaUi.glass(10, 0.72, 14)
	sb.border_width_left = 3
	sb.border_color = Color(VistaUi.ACCENT, 0.8)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(panel)
	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 6)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_root)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(head)
	var title := Label.new()
	title.text = "VISTA  DEBUG"
	title.add_theme_font_override("font", VistaUi.bold_font())
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", VistaUi.ACCENT)
	head.add_child(title)
	_fps_chip = Label.new()
	_fps_chip.add_theme_font_override("font", VistaUi.bold_font())
	_fps_chip.add_theme_font_size_override("font_size", 13)
	_fps_chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fps_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(_fps_chip)
	var mono := VistaUi.mono_font()
	_label = _text(13)
	_label.add_theme_font_override("font", mono)
	_root.add_child(_label)
	_cost_label = _text(13)
	_cost_label.add_theme_font_override("font", mono)
	_cost_label.add_theme_color_override("font_color", Color(1.0, 0.93, 0.78))
	var cp := PanelContainer.new()
	var csb := VistaUi.glass(8, 0.35, 10)
	csb.border_width_left = 3
	csb.border_color = Color(VistaUi.GOLD, 0.85)
	csb.shadow_size = 0
	cp.add_theme_stylebox_override("panel", csb)
	cp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cp.add_child(_cost_label)
	_root.add_child(cp)
	_cost_panel = cp
	# the menu: its own panel in the bottom right corner
	var mm := MarginContainer.new()
	mm.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	mm.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	mm.grow_vertical = Control.GROW_DIRECTION_BEGIN
	mm.add_theme_constant_override("margin_right", 12)
	mm.add_theme_constant_override("margin_bottom", 12)
	mm.theme = VistaUi.menu_theme()
	add_child(mm)
	_menu_panel = PanelContainer.new()
	var msb := VistaUi.glass(10, 0.78, 14)
	msb.border_width_left = 3
	msb.border_color = Color(VistaUi.GOLD, 0.8)
	_menu_panel.add_theme_stylebox_override("panel", msb)
	mm.add_child(_menu_panel)
	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override("separation", 6)
	_menu_panel.add_child(_menu)
	_toast = _text(15)
	var toast_box := PanelContainer.new()
	toast_box.add_theme_stylebox_override("panel", VistaUi.glass(18, 0.7, 16))
	toast_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toast_box.position.y -= 70
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_box.add_child(_toast)
	add_child(toast_box)
	_toast_box = toast_box


func _text(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _fill_menu() -> void:
	for c in _menu.get_children():
		c.queue_free()
	_checks.clear()
	var mt := Label.new()
	mt.text = "DEBUG MENU"
	mt.add_theme_font_override("font", VistaUi.bold_font())
	mt.add_theme_font_size_override("font_size", 13)
	mt.add_theme_color_override("font_color", VistaUi.GOLD)
	_menu.add_child(mt)
	var row := HBoxContainer.new()
	_menu.add_child(row)
	var measure := Button.new()
	measure.text = "Measure every part (Shift+F3)"
	measure.pressed.connect(func() -> void: measure_parts())
	row.add_child(measure)
	var save := Button.new()
	save.text = "Save a report (Ctrl+F3)"
	save.pressed.connect(func() -> void: _toast_msg("Report saved: " + save_report()))
	row.add_child(save)
	if not _cost_rows.is_empty():
		var tips := Button.new()
		tips.text = "Apply the tips"
		tips.tooltip_text = "Does what the last measurement (Shift+F3) suggests for its costliest parts: shorter sun shadows, fast lighting in place of SDFGI and screen reflections, a little less grass or fewer small plants. Trees, rocks and the land are left as they are."
		tips.pressed.connect(apply_tips)
		row.add_child(tips)
	var bench := Button.new()
	bench.text = "Benchmark (F4)"
	bench.tooltip_text = "A fixed walk around the map with the frame rate uncapped, then a measurement of what each part costs from the lap's start (about a minute in all). Adds a line to vista_benchmark.csv and saves vista_benchmark_report.txt: the frame rate, where the lap is heavy, the slowest frames and what was going on in each, every part's cost, and what a few lighter settings would save."
	bench.pressed.connect(benchmark)
	row.add_child(bench)
	for l in _landscapes():
		if l is VistaLandscape and not (l as VistaLandscape).tunnels.is_empty() and (l as VistaLandscape).spawned_player:
			var cave := Button.new()
			cave.text = "Go to the cave"
			cave.tooltip_text = "Puts you in front of the mouth of the cave that goes into a hillside (press again for the next, if there are more)."
			cave.pressed.connect(_go_to_cave.bind(l))
			row.add_child(cave)
			break
	var row2 := HBoxContainer.new()
	_menu.add_child(row2)
	var ql := Label.new()
	ql.text = "Quality"
	row2.add_child(ql)
	var qo := OptionButton.new()
	for n in ["Low", "Medium", "High", "Auto", "Ultra", "Ultra, fast lighting"]:
		qo.add_item(n)
	var lands := _landscapes()
	qo.selected = clampi(int(lands[0].recipe.quality), 0, 5) if not lands.is_empty() and lands[0].recipe else 3
	qo.item_selected.connect(_set_quality)
	row2.add_child(qo)
	var vl := Label.new()
	vl.text = "   View"
	row2.add_child(vl)
	var vo := OptionButton.new()
	for n in ["Normal", "Overdraw", "Unshaded", "Lighting only", "Shadow splits"]:
		vo.add_item(n)
	vo.selected = [Viewport.DEBUG_DRAW_DISABLED, Viewport.DEBUG_DRAW_OVERDRAW, Viewport.DEBUG_DRAW_UNSHADED,
		Viewport.DEBUG_DRAW_LIGHTING, Viewport.DEBUG_DRAW_PSSM_SPLITS].find(get_viewport().debug_draw)
	vo.item_selected.connect(func(i: int) -> void:
		get_viewport().debug_draw = [Viewport.DEBUG_DRAW_DISABLED, Viewport.DEBUG_DRAW_OVERDRAW, Viewport.DEBUG_DRAW_UNSHADED,
			Viewport.DEBUG_DRAW_LIGHTING, Viewport.DEBUG_DRAW_PSSM_SPLITS][i])
	row2.add_child(vo)
	# the picture drawn at a lower resolution and brought up to the screen's by FSR 1, to
	# see what that would buy on this computer (FSR 2 at first: with it the engine
	# draws nearly everything in a Vista world twice, which took back what it saved)
	var row3 := HBoxContainer.new()
	_menu.add_child(row3)
	var sl := Label.new()
	sl.text = "Render scale"
	row3.add_child(sl)
	var so := OptionButton.new()
	var scales := [1.0, 0.85, 0.77, 0.67, 0.59]
	for f in scales:
		so.add_item("100% (native)" if f == 1.0 else "%d%% with FSR 1" % roundi(f * 100.0))
	for f in [60, 90, 120, 144]:
		so.add_item("Auto: hold %d fps" % f)
	var vp := get_viewport()
	var held := _held_rate()
	so.selected = scales.size() + [60, 90, 120, 144].find(held) if held in [60, 90, 120, 144] else maxi(scales.find(snappedf(vp.scaling_3d_scale, 0.01)), 0)
	so.item_selected.connect(func(i: int) -> void:
		var v := get_viewport()
		var rate: int = 0 if i < scales.size() else [60, 90, 120, 144][i - scales.size()]
		for l in get_tree().get_nodes_in_group("vista_landscape"):
			l.set("hold_frame_rate", rate)
		if rate > 0:
			_toast_msg("Render scale: auto, holding %d fps" % rate)
			return
		v.scaling_3d_scale = scales[i]
		v.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if i == 0 else Viewport.SCALING_3D_MODE_FSR
		_toast_msg("Render scale %d%%" % roundi(scales[i] * 100.0)))
	row3.add_child(so)
	var head := Label.new()
	head.text = "Parts of the world (switch off to see what changes):"
	head.add_theme_color_override("font_color", VistaUi.GOLD)
	_menu.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 2
	_menu.add_child(grid)
	for p in _parts():
		var cb := CheckBox.new()
		cb.text = p[0]
		cb.button_pressed = not _manual.has(p[0])
		cb.toggled.connect(_toggle_part.bind(p[0]))
		grid.add_child(cb)
		_checks[p[0]] = cb


func _set_mode(m: int) -> void:
	_mode = m
	visible = m > 0 or _toast_t > 0.0
	_label.visible = m > 0
	_cost_panel.visible = m > 0 and _cost_text != ""
	_menu_panel.visible = m == 2
	if m == 2:
		_fill_menu()
		_mouse_was = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif _mouse_was == Input.MOUSE_MODE_CAPTURED and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_mouse_was = Input.MOUSE_MODE_VISIBLE
	if m > 0 and not _measuring:
		_measure(true)
	_t = 0.0
	_vista_t = 0.0


func _toast_msg(s: String) -> void:
	_toast.text = s
	_toast_t = 4.0
	_toast_box.visible = true
	visible = true


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_F4:
		get_viewport().set_input_as_handled()
		benchmark()
		return
	if event.physical_keycode != KEY_F3:
		return
	get_viewport().set_input_as_handled()
	if event.ctrl_pressed:
		_toast_msg("Report saved: " + save_report())
	elif event.shift_pressed:
		if not _testing:
			measure_parts()
	else:
		_set_mode((_mode + 1) % 3)


## Acts on the last measurement: for each of its three costliest parts (over half a
## millisecond), the change that costs the look least. Nothing that would move what
## stands on the land (trees, rocks, bushes) is touched.
func apply_tips() -> void:
	var did := PackedStringArray()
	var gpu_ok := false
	for r in _cost_rows:
		if float(r[1]) > 0.01:
			gpu_ok = true
	var mi := 1 if gpu_ok else 4
	var lands := _landscapes()
	var rebuild := false
	for r in _cost_rows.slice(0, 3):
		if float(r[mi]) <= 0.5:
			continue
		var nm := str(r[0])
		for l in lands:
			if not l.recipe:
				continue
			if nm in ["Sun and moon shadows", "Tree shadows"]:
				var sc := maxf(float(l.get("shadow_distance_scale")) * 0.8, 0.5)
				if sc < float(l.get("shadow_distance_scale")) - 0.001:
					l.set("shadow_distance_scale", sc)
					did.append("sun shadows reach %d%% as far" % roundi(sc * 100.0))
			elif nm.contains("SDFGI") or nm.contains("SSR") or nm.contains("reflections"):
				if int(l.recipe.quality) == VistaRecipe.QUALITY_ULTRA:
					l.recipe.quality = VistaRecipe.QUALITY_ULTRA_FAST
					rebuild = true
					did.append("Ultra with fast lighting")
			elif nm == "Grass" and float(l.recipe.grass_density) > 0.4:
				l.recipe.grass_density = float(l.recipe.grass_density) * 0.85
				rebuild = true
				did.append("grass at %d%%" % roundi(float(l.recipe.grass_density) * 100.0))
			elif nm == "Small plants" and float(l.recipe.plant_density) > 0.4:
				l.recipe.plant_density = float(l.recipe.plant_density) * 0.85
				rebuild = true
				did.append("small plants at %d%%" % roundi(float(l.recipe.plant_density) * 100.0))
	for l in lands:
		if rebuild and l.has_method("_apply_quality"):
			l._apply_quality()
		elif l.has_method("apply_live"):
			l.apply_live(true)
	_cost_rows = []
	_toast_msg("Applied: " + ", ".join(did) + ". Measure again with Shift+F3." if not did.is_empty() else "Nothing to apply: the costliest parts are trees, rocks or the land, which are left as they are.")
	if _mode == 2:
		_fill_menu()


var _bench: Node


## The fixed walk that measures the frame rate (see VistaBenchmark).
var _cave_i := -1
func _go_to_cave(land: VistaLandscape) -> void:
	_cave_i += 1
	if is_instance_valid(land) and land.go_to_tunnel(_cave_i):
		_toast_msg("At the mouth of cave %d of %d" % [posmod(_cave_i, land.tunnels.size()) + 1, land.tunnels.size()])


## The lap, then (from the lap's start, standing) what each part of the frame costs and
## what a few other settings would save, and all of it saved as one report:
## user://vista_benchmark_report.txt, and next to project.godot when run from the editor.
## Await it for the report's path.
func benchmark() -> String:
	if _bench and is_instance_valid(_bench):
		return ""
	var lands := _landscapes()
	if lands.is_empty() or _testing:
		return ""
	if _mode == 2:
		_set_mode(1)
	_toast_msg("Benchmark: walking one lap…")
	var held := _held_rate()
	_quiet = true
	# the same light for every run: the scene's own hour and weather, the clock stopped
	var light_line := []
	var light_back := _bench_light(light_line)
	await _wait_frames(20)
	var b := VistaBenchmark.run(lands[0], true)
	_bench = b
	var r: Dictionary = await b.finished
	_toast_msg(VistaBenchmark.line(r))
	_toast_t = 6.0
	var lap := b.report_lines()
	if not light_line.is_empty():
		lap.append(String(light_line[0]))
	# (a few frames standing at the start before anything is measured)
	for i in 30:
		await get_tree().process_frame
	await measure_parts()
	var parts_text := _cost_text
	lap.append_array(await _hold_lap(b, held))
	lap.append_array(await _spike_tests(b))
	_cost_text = parts_text
	_quiet = false
	_vista_lines = vista_lines()
	var saved := _save_benchmark_report(lap, held)
	# --vista-shots: pictures of the game as it is drawn here, three places on the lap
	# (while the benchmark's camera is still there)
	if "--vista-shots" in OS.get_cmdline_user_args() and is_instance_valid(b):
		await _save_shots(b)
	if is_instance_valid(b):
		b.end()
	light_back.call()
	_toast_msg("%s\nReport saved: %s" % [VistaBenchmark.line(r), saved])
	_toast_t = 14.0
	return saved


## Saves three pictures of the game from places a third of the lap apart, without the
## overlay, the minimap or the compass: user://vista_shots/shot_1.jpg and so on.
func _save_shots(b: VistaBenchmark) -> void:
	DirAccess.make_dir_recursive_absolute("user://vista_shots")
	var hud_back := _alt_hud()
	var shown := visible
	visible = false
	var lap_m: float = maxf(float(b.get("_lap")), 30.0)
	for i in 3:
		b.call("_place", lap_m * float(i) / 3.0)
		await _wait_frames(45)
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img != null:
			img.save_jpg("user://vista_shots/shot_%d.jpg" % (i + 1), 0.93)
	visible = shown
	hud_back.call()
	print("Vista benchmark: pictures saved in ", ProjectSettings.globalize_path("user://vista_shots"))


## Sets the light a benchmark is measured in: the hour and the weather the scene was
## saved with, the clock and the changing weather stopped. A low sun throws longer
## shadows over more trees, and the sun's shadows are the costliest part of a frame, so
## a lap walked at five in the afternoon cannot be compared with one walked at noon.
## Puts one line for the report into `line` and returns what sets everything back.
func _bench_light(line: Array) -> Callable:
	var was := []
	for l in _landscapes():
		var a: Variant = l.get("atmosphere")
		if a == null or not is_instance_valid(a) or not (a.get("settings") is Dictionary) or l.get("recipe") == null:
			continue
		var st: Dictionary = a.get("settings")
		was.append([a, st, st.get("day_length", 0.0), st.get("weather_changes", false), st.get("time_of_day", 12.0), st.get("weather", 0)])
		st["day_length"] = 0.0
		st["weather_changes"] = false
		st["time_of_day"] = float(l.recipe.time_of_day)
		st["weather"] = int(l.recipe.weather)
		a.call("apply", st, true)
		if line.is_empty():
			var tod := float(l.recipe.time_of_day)
			line.append("  The light: %02d:%02d, %s, the clock and the weather stopped (the scene's own, the same for every run; the game was at %02d:%02d)" % [
				int(tod), int(fmod(tod, 1.0) * 60.0), ["clear", "hazy", "overcast", "rain", "storm", "snowfall", "fair"][clampi(int(l.recipe.weather), 0, 6)],
				int(float(was[-1][4])), int(fmod(float(was[-1][4]), 1.0) * 60.0)])
	return func() -> void:
		for w in was:
			if not is_instance_valid(w[0]):
				continue
			var st2: Dictionary = w[1]
			st2["day_length"] = w[2]
			st2["weather_changes"] = w[3]
			st2["time_of_day"] = w[4]
			st2["weather"] = w[5]
			(w[0] as Object).call("apply", st2, true)


## The lap again with the frame rate held: the render scale is free to move,
## and the report says where it went and how many frames made the rate. Empty when no
## frame rate is being held.
func _hold_lap(b: VistaBenchmark, held: int) -> PackedStringArray:
	var L := PackedStringArray()
	if held <= 0 or not is_instance_valid(b):
		return L
	var land: Node = get_tree().get_first_node_in_group("vista_landscape")
	if land == null or land.get("hold_paused") == null:
		return L
	_cost_text = "Walking the lap again, holding %d fps ...  (%d seconds)" % [held, int(b.lap_seconds())]
	var changes_was := int(land.get("hold_changes"))
	land.set("hold_paused", false)
	# (a few seconds standing first, for it to find its size)
	await b.stand_test(4.0)
	var r: Dictionary = await b.lap_test()
	land.set("hold_paused", true)
	var ms: PackedFloat32Array = r.get("frames_ms", PackedFloat32Array())
	var sc: PackedFloat32Array = r.get("scales", PackedFloat32Array())
	var n := ms.size()
	if n < 30 or sc.size() != n:
		return L
	var total := 0.0
	var made := 0
	var near := 0
	var by_scale := {}
	var lo := 9.0
	var hi := 0.0
	var mean := 0.0
	for i in n:
		total += ms[i]
		if ms[i] <= 1000.0 / held:
			made += 1
		if ms[i] <= 1000.0 / (held * 0.9):
			near += 1
		# (by the time spent at each size, not the frames: small sizes make more frames)
		var k := roundi(sc[i] * 100.0)
		by_scale[k] = float(by_scale.get(k, 0.0)) + ms[i]
		lo = minf(lo, sc[i])
		hi = maxf(hi, sc[i])
		mean += sc[i] * ms[i]
	mean /= total
	var worst := ms.duplicate()
	worst.sort()
	worst.reverse()
	var c1 := maxi(n / 100, 1)
	var w1 := 0.0
	for i in c1:
		w1 += worst[i]
	L.append("")
	L.append("THE LAP AGAIN, HOLDING %d FPS  (the render scale free to move%s)" % [held, _lighter_note()])
	L.append("  %.1f fps average  ·  %.1f in the slowest 1%%  ·  frames at or above %d fps: %.1f%%  ·  at or above %d fps: %.1f%%" % [
		n * 1000.0 / total, 1000.0 / (w1 / c1), held, 100.0 * made / n, roundi(held * 0.9), 100.0 * near / n])
	var keys := by_scale.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k in keys:
		parts.append("%d%% for %.0f%% of the time" % [k, 100.0 * float(by_scale[k]) / total])
	L.append("  render scale: %d%% on average, from %d%% to %d%%  (%s)  ·  changed %d times" % [roundi(mean * 100.0), roundi(lo * 100.0), roundi(hi * 100.0),
		", ".join(parts), int(land.get("hold_changes")) - changes_was])
	return L


## Where the slow frames come from. On an RTX 3080 Ti two or three frames a
## second took the card 11 to 13 ms instead of 7, standing still as well as walking, with
## the global light on or off. This stands at the lap's start and counts them for a few
## seconds with each thing that works by the clock switched off in turn. Nothing is kept.
func _spike_tests(b: VistaBenchmark) -> PackedStringArray:
	var L := PackedStringArray()
	if not is_instance_valid(b):
		return L
	_hold_pause(true)
	var rows := [["as it is", Callable()],
		["the clock stopped (sun, sky and their light stand still)", _alt_clock],
		["no falling leaves, motes, rain or snow (particles)", _alt_particles],
		["the minimap and compass hidden", _alt_hud],
		["nothing of the landscape drawn (the sky alone)", func() -> Callable: return _hide(_landscapes())]]
	var wanted := ["Sun and moon shadows", "Tree shadows", "Global light (SDFGI)", "Indirect light (SSIL)", "Ambient occlusion (SSAO)", "Volumetric fog",
		"Glow", "Water", "Birds, fish, insects", "Grass", "Small plants", "Trees, close-up", "Trees, middle distance", "Sky (flat colour instead)"]
	for part in _parts():
		if String(part[0]) in wanted:
			rows.append(["without: " + String(part[0]), part[1]])
	rows.append(["as it is, again", Callable()])
	L.append("")
	L.append("THE SLOW FRAMES, STANDING STILL  (4 seconds each way at the lap's start; a slow frame is one where the card takes over 1.4 times its middle time, a spike one where it takes 3 ms or more over it; nothing was kept)")
	var base := -1.0
	var best := ""
	var best_rate := 1e9
	var base_spikes := -1.0
	var sky_spikes := -1.0
	for row in rows:
		_cost_text = "Looking for the slow frames: %s ..." % row[0]
		var undo := Callable()
		if (row[1] as Callable).is_valid():
			undo = (row[1] as Callable).call()
		await _wait_frames(40)
		var r: Dictionary = await b.stand_test(4.0)
		if undo.is_valid():
			undo.call()
		if int(r.frames) < 8:
			continue
		var rate := float(r.slow) / 4.0
		if base < 0.0:
			base = rate
		elif (row[1] as Callable).is_valid() and rate < best_rate:
			best_rate = rate
			best = String(row[0])
		L.append("  %-58s card %5.2f ms  ·  %4.1f slow frames a second%s  ·  %4.1f spikes a second  ·  the slowest 1%%: %5.1f ms" % [String(row[0]) + ":", r.gpu_ms, rate,
			", %.1f ms over" % r.over_ms if int(r.slow) > 0 else "", float(r.get("spikes", 0)) / 4.0, r.low_1pct_ms])
		if String(row[0]).begins_with("nothing of the landscape"):
			sky_spikes = float(r.get("spikes", 0)) / 4.0
		elif String(row[0]) == "as it is":
			base_spikes = float(r.get("spikes", 0)) / 4.0
	await _wait_frames(30)
	_hold_pause(false)
	if base_spikes >= 0.5 and sky_spikes >= 0.0:
		if sky_spikes >= base_spikes * 0.5:
			L.append("  → The spikes (%.1f a second) are there with nothing of the landscape drawn as well (%.1f a second): they do not come from the landscape. Look at what else uses the graphics card: a recorder, an overlay, a browser, another screen." % [base_spikes, sky_spikes])
		else:
			L.append("  → The spikes (%.1f a second) all but stop with nothing of the landscape drawn (%.1f a second): they come from drawing it." % [base_spikes, sky_spikes])
	if base >= 0.75:
		if best_rate <= base * 0.3:
			L.append("  → They all but stop with \"%s\": that is where they come from." % best)
		else:
			L.append("  → None of these stops them (the fewest, %.1f a second, with \"%s\"): they come from something not in this list, or from outside the game." % [best_rate, best])
	elif base >= 0.0:
		L.append("  → Few or none to find here (%.1f a second as it is)." % base)
	return L


func _alt_clock() -> Callable:
	var was := []
	for l in _landscapes():
		var a: Variant = l.get("atmosphere")
		if a != null and is_instance_valid(a) and a.get("settings") is Dictionary:
			var st: Dictionary = a.get("settings")
			was.append([st, st.get("day_length", 0.0), st.get("weather_changes", false)])
			st["day_length"] = 0.0
			st["weather_changes"] = false
	return func() -> void:
		for w in was:
			(w[0] as Dictionary)["day_length"] = w[1]
			(w[0] as Dictionary)["weather_changes"] = w[2]


func _alt_particles() -> Callable:
	var hidden := []
	for n in get_tree().root.find_children("*", "GPUParticles3D", true, false) + get_tree().root.find_children("*", "CPUParticles3D", true, false):
		if (n as Node3D).visible:
			(n as Node3D).visible = false
			hidden.append(n)
	return func() -> void:
		for n in hidden:
			if is_instance_valid(n):
				(n as Node3D).visible = true


func _alt_hud() -> Callable:
	var hidden := []
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if (n is VistaMinimap or n is VistaHud) and (n as CanvasLayer).visible:
			(n as CanvasLayer).visible = false
			hidden.append(n)
	return func() -> void:
		for n in hidden:
			if is_instance_valid(n):
				(n as CanvasLayer).visible = true


## (Not part of the benchmark: two runs on an RTX 3080 Ti showed as many slow
## frames with the global light off as with it on. Kept for looking at it by hand.)
## The global light (SDFGI) takes in new ground as the camera moves: every 2 m it draws
## what stands on the newly covered ground into its volumes, in one frame. This walks
## the lap's first 28 m five times and counts the slow frames: as it is, with the grass
## and small plants left out of it, with the trees left out of it, with cells twice the
## size (so half as often), and with it off. Nothing is kept. Empty where there is no
## global light.
func _walk_tests(b: VistaBenchmark) -> PackedStringArray:
	var L := PackedStringArray()
	var env := _env()
	if env == null or not env.sdfgi_enabled or not is_instance_valid(b):
		return L
	var cell := env.sdfgi_min_cell_size
	var parts_text := _cost_text
	var tests := [["as it is", 0], ["grass and small plants left out of it", 4], ["the trees left out of it", 1],
		["its cells %.1f m instead of %.1f m" % [cell * 2.0, cell], 2], ["off", 3]]
	L.append("")
	L.append("THE GLOBAL LIGHT AT A WALK  (the lap's first 28 m again, each way; nothing was kept)")
	for t in tests:
		_cost_text = "Measuring the global light at a walk: %s ...  (about half a minute)" % t[0]
		var kind: int = t[1]
		if kind == 1:
			_trees_in_light(false)
		elif kind == 2:
			env.sdfgi_min_cell_size = cell * 2.0
		elif kind == 4:
			_grass_in_light(false)
		# (built again from nothing, so that what was changed is in it)
		env.sdfgi_enabled = false
		for i in 3:
			await get_tree().process_frame
		env.sdfgi_enabled = kind != 3
		await _wait_frames(150)
		var r: Dictionary = await b.walk_test(28.0)
		if kind == 1:
			_trees_in_light(true)
		elif kind == 2:
			env.sdfgi_min_cell_size = cell
		elif kind == 4:
			_grass_in_light(true)
		if int(r.frames) < 8:
			continue
		L.append("  %-40s median frame %5.2f ms (gpu %5.2f)  ·  %2d slow frames%s  ·  the slowest 1%% of frames: %5.1f ms" % [t[0] + ":", r.median_ms, r.gpu_ms, r.slow,
			" (one every %.1f m), %.1f ms over the middle one on average" % [28.0 / int(r.slow), r.over_ms] if int(r.slow) > 0 else "", r.low_1pct_ms])
	env.sdfgi_enabled = false
	for i in 3:
		await get_tree().process_frame
	env.sdfgi_enabled = true
	await _wait_frames(120)
	_cost_text = parts_text
	return L


func _grass_in_light(on: bool) -> void:
	for l in _landscapes():
		var field: Variant = l.get("_grass_field")
		if not (field is VistaGrassField) or (field as VistaGrassField).parent == null:
			continue
		(field as VistaGrassField).in_global_light = on
		for c in (field as VistaGrassField).parent.find_children("*", "GeometryInstance3D", true, false):
			(c as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_STATIC if on else GeometryInstance3D.GI_MODE_DISABLED


func _trees_in_light(on: bool) -> void:
	# (found afresh each time: the tree nodes are made again when the picture's size changes)
	var lods: Array = []
	for land in _landscapes():
		lods.append_array(land.find_children("*", "VistaTreeLod", true, false))
	for l in lods:
		if not is_instance_valid(l) or (l as Node).is_queued_for_deletion():
			continue
		(l as VistaTreeLod).in_global_light = on
		for c in (l as Node).get_children():
			if c is GeometryInstance3D:
				(c as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_STATIC if on else GeometryInstance3D.GI_MODE_DISABLED


# Started with --vista-benchmark: waits for the world to be ready, runs the benchmark,
# and (with --vista-quit) closes the game when the report is saved.
var _quality_set := false
func _benchmark_when_ready(quit_after: bool) -> void:
	var waited := 0.0
	while waited < 600.0:
		await get_tree().create_timer(0.5).timeout
		waited += 0.5
		var lands := _landscapes()
		if lands.is_empty():
			continue
		var busy := false
		for l in lands:
			if l.has_method("is_busy") and (not l.get("built_once") or l.is_busy() or (l.has_method("still_preparing") and l.still_preparing())):
				busy = true
		if not busy:
			if _ready_after_ms == 0:
				_ready_after_ms = Time.get_ticks_msec()
			# --vista-quality=4 (0 Low to 4 Ultra): the benchmark at that quality, whatever
			# the scene was saved with. The plants are made again for it, so wait once more.
			var want := -1
			for arg in OS.get_cmdline_user_args():
				if arg.begins_with("--vista-quality="):
					want = clampi(int(arg.get_slice("=", 1)), 0, 5)
			if want >= 0 and not _quality_set:
				_quality_set = true
				var differs := false
				for l in lands:
					if l.recipe and int(l.recipe.quality) != want:
						differs = true
				if differs:
					_set_quality(want)
					print("Vista benchmark: quality set to ", want)
					await get_tree().create_timer(2.0).timeout
					continue
			break
	# --vista-hold=0: the benchmark with no frame rate held, so at the full render scale
	# and with the full shadow map (the hardest setting, and the one earlier laps were
	# walked at). --vista-hold=144 and the like hold that rate instead of the scene's own.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--vista-hold="):
			var rate := clampi(int(arg.get_slice("=", 1)), 0, 360)
			for l in _landscapes():
				if l.get("hold_frame_rate") != null:
					l.set("hold_frame_rate", rate)
			if rate == 0:
				var v := get_viewport()
				v.scaling_3d_scale = 1.0
				v.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			print("Vista benchmark: frame rate held at ", rate)
			await get_tree().create_timer(2.0).timeout
	await get_tree().create_timer(3.0).timeout
	print("Vista benchmark: starting")
	var saved := await benchmark()
	print("Vista benchmark report: ", saved)
	if quit_after:
		get_tree().quit()


func _save_benchmark_report(lap: PackedStringArray, held: int) -> String:
	var L := PackedStringArray()
	var vp := get_viewport()
	L.append("VISTA BENCHMARK REPORT  %s  ·  Vista %s, build %s" % [Time.get_datetime_string_from_system(), VistaStyle.VERSION, VistaStyle.BUILD])
	L.append("card: %s  ·  %s  ·  API %s  ·  %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(),
		RenderingServer.get_video_adapter_api_version(), ProjectSettings.get_setting("rendering/renderer/rendering_method", "?")])
	L.append("engine %s  ·  window %s  ·  3D scale %.2f mode %d%s  ·  msaa %d  ·  screen-space aa %d  ·  taa %s  ·  %s" % [Engine.get_version_info().string,
		str(vp.get_visible_rect().size), vp.scaling_3d_scale, vp.scaling_3d_mode, " (auto, holding %d fps%s)" % [held, _lighter_note()] if held > 0 else "", vp.msaa_3d,
		vp.screen_space_aa, vp.use_taa, _quality_name()])
	# what the sun's shadows are made with, and how long the world took to be there
	var atmo_r := _atmosphere()
	var sun_r: Variant = atmo_r.get("sun") if atmo_r != null else null
	if sun_r is DirectionalLight3D:
		var sr := sun_r as DirectionalLight3D
		var ultra_r := _quality_name() == "Ultra"
		var size_r := 4096 if ultra_r else int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 4096))
		if atmo_r.get("lighter") == true:
			size_r /= 2
		L.append("sun shadows: map %d  ·  %d splits%s  ·  reach %d m  ·  %s edges" % [size_r,
			4 if sr.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS else 2,
			", blended" if sr.directional_shadow_blend_splits else ", not blended", roundi(sr.directional_shadow_max_distance),
			"soft" if sr.light_angular_distance > 0.0 else "hard"])
	var lands_r := _landscapes()
	if not lands_r.is_empty() and lands_r[0].get("build_times") is Dictionary:
		var bt: Dictionary = lands_r[0].get("build_times")
		if bt.has("total"):
			L.append("loading: the landscape was built in %.1f s (%.1f s of it putting it in place on the main thread)%s" % [float(bt.total) / 1e6,
				float(bt.get("place", 0)) / 1e6, "  ·  the game was ready to play %.1f s after it started" % (_ready_after_ms / 1000.0) if _ready_after_ms > 0 else ""])
	L.append("")
	L.append_array(lap)
	if _cost_text != "":
		L.append("")
		L.append("STANDING AT THE LAP'S START")
		L.append(_cost_text)
	L.append("")
	L.append_array(in_view())
	L.append("")
	L.append(text())
	L.append("")
	L.append_array(audit())
	var body := "\n".join(L) + "\n"
	# (the latest under its plain name, and every one kept under its date, so that an
	# older run can still be read when a newer one has been made)
	DirAccess.make_dir_recursive_absolute("user://vista_reports")
	var paths := ["user://vista_benchmark_report.txt",
		"user://vista_reports/vista_benchmark_%s.txt" % Time.get_datetime_string_from_system().replace(":", "-")]
	if OS.has_feature("editor"):
		paths.append("res://vista_benchmark_report.txt")
	var saved := ""
	for path in paths:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string(body)
			f.close()
			saved = ProjectSettings.globalize_path(path)
	return saved


func _measure(on: bool) -> void:
	_measuring = on
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), on)


func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		_toast_box.modulate.a = clampf(_toast_t, 0.0, 1.0)
		if _toast_t <= 0.0:
			_toast.text = ""
			_toast_box.visible = false
			visible = _mode > 0
	if _mode == 0 and not _testing:
		return
	var rid := get_viewport().get_viewport_rid()
	_cpu = lerpf(_cpu, RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu(), 0.1)
	_gpu = lerpf(_gpu, RenderingServer.viewport_get_measured_render_time_gpu(rid), 0.1)
	_frame = lerpf(_frame, delta * 1000.0, 0.1)
	_track_dips(rid)
	if _mode == 0:
		return
	_t -= delta
	# What is drawn near the camera is counted a little each frame, and not
	# at all while a benchmark walks: counted in one go once a second, as it was, it took
	# the main thread about 6 ms each time with three thousand MultiMeshes in the scene.
	# That was a slow frame a second whenever this overlay was open, and most of the slow
	# frames in every benchmark up to 2.49.
	if not _quiet:
		_vista_t -= delta
		if _tally_nodes.is_empty() and _vista_t <= 0.0:
			_tally_begin()
		if not _tally_nodes.is_empty() and _tally_step(150):
			_vista_lines = _tally_lines()
			_vista_t = 1.0
	if _t > 0.0:
		return
	_t = EVERY
	_label.text = text()
	_cost_label.text = _cost_text
	_cost_panel.visible = _cost_text != ""
	var fps := Engine.get_frames_per_second()
	_fps_chip.text = "%d fps" % fps
	_fps_chip.add_theme_color_override("font_color", VistaUi.ACCENT if fps >= 55 else (VistaUi.GOLD if fps >= 30 else Color(1.0, 0.45, 0.4)))


func _track_dips(rid: RID) -> void:
	var now := Time.get_ticks_usec()
	if _dip_usec > 0:
		var ms := (now - _dip_usec) / 1000.0
		if ms > float(_dip_now[0]) and ms < 2000.0:
			_dip_now = [ms, RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu(),
				RenderingServer.viewport_get_measured_render_time_gpu(rid)]
		_dip_left -= ms / 1000.0
		if _dip_left <= 0.0:
			_dip_left = DIP_WINDOW
			_dip = _dip_now
			_dip_now = [0.0, 0.0, 0.0]
	_dip_usec = now


# ------------------------------------------------------------------ the overlay text
func text() -> String:
	var L := PackedStringArray()
	var lands := _landscapes()
	var what := "no Vista landscape"
	if not lands.is_empty():
		var l0: Node = lands[0]
		var r: VistaRecipe = l0.get("recipe")
		if r:
			what = "%s, %d m" % [VistaPresets.NAMES.get(r.preset, r.preset), int(r.map_size)]
		if lands.size() > 1:
			what += " (%d tiles)" % lands.size()
	elif get_tree().get_first_node_in_group("vista_baked"):
		what = "baked Vista scene"
	L.append("%d fps   ·   %s   ·   %s" % [Engine.get_frames_per_second(), _quality_name(), what])
	var vp := get_viewport()
	var held := _held_rate()
	L.append("frame %.1f ms:  cpu %.1f ms   gpu %.1f ms   ·   render scale %d%%%s%s" % [_frame, _cpu, _gpu,
		roundi(vp.scaling_3d_scale * 100.0), " (auto, holding %d fps%s)" % [held, _lighter_note()] if held > 0 else "",
		"   ·   v-sync on" if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED else ""])
	L.append("worst frame in %d s: %.1f ms (cpu %.1f, gpu %.1f)" % [int(DIP_WINDOW), _dip[0], _dip[1], _dip[2]])
	L.append("draw calls %d   ·   %.1fk triangles   ·   objects %d   ·   video memory %d MB   ·   memory %d MB" % [
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576,
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576])
	var cam := vp.get_camera_3d()
	if cam:
		var g := cam.global_position
		var yaw := fposmod(rad_to_deg(-cam.global_rotation.y), 360.0)
		var sky_line := ""
		var sky := _atmosphere()
		if sky:
			var s: Dictionary = sky.settings
			var tod := float(s.get("time_of_day", 12.0))
			sky_line = "   ·   %02d:%02d  %s, %s" % [int(tod), int(fmod(tod, 1.0) * 60.0),
				str(VistaAtmosphere.WEATHER_NAMES[clampi(int(s.get("weather", 0)), 0, VistaAtmosphere.WEATHER_NAMES.size() - 1)]).to_lower(),
				["summer", "autumn", "winter"][clampi(int(s.get("season", 0)), 0, 2)]]
		L.append("position %.0f, %.0f   height %.0f m   ·   facing %d°%s" % [g.x, g.z, g.y, roundi(yaw), sky_line])
	L.append_array(_vista_lines)
	if _testing:
		L.append("")
	elif _mode == 1:
		L.append("F3 menu   ·   Shift+F3 measure every part   ·   Ctrl+F3 save a report")
	return "\n".join(L)


func _quality_name() -> String:
	var lands := _landscapes()
	if lands.is_empty():
		return ""
	var l: Node = lands[0]
	if l.has_method("quality_level"):
		var q: int = l.quality_level()
		var auto: bool = l.recipe and int(l.recipe.quality) == 3
		return ["Low", "Medium", "High", "Ultra"][clampi(q, 0, 3)] + (" (auto)" if auto else "")
	return ""


func _atmosphere() -> Node:
	for l in _landscapes():
		if l.has_method("sky") and l.sky():
			return l.sky()
	var s := get_tree().get_first_node_in_group("vista_streamer")
	if s and s.get("atmosphere"):
		return s.atmosphere
	var b := get_tree().get_first_node_in_group("vista_baked")
	if b and b.get("atmosphere"):
		return b.atmosphere
	return null


func _landscapes() -> Array:
	return get_tree().get_nodes_in_group("vista_landscape")


## Containers of Vista's scattered plants and rocks (landscapes and baked scenes).
func _scatter_roots() -> Array:
	var out := []
	for l in _landscapes():
		if l.get("_scatter"):
			out.append(l._scatter)
	for b in get_tree().get_nodes_in_group("vista_baked"):
		var n: Node = b.get_node_or_null("Plants and rocks")
		if n:
			out.append(n)
	return out


func _grass_nodes() -> Array:
	var out := []
	for l in _landscapes():
		if l.get("_grass"):
			out.append(l._grass)
	for b in get_tree().get_nodes_in_group("vista_baked"):
		var n: Node = b.get_node_or_null("Grass")
		if n:
			out.append(n)
	return out


func _tris(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	if _tri_cache.has(mesh):
		return _tri_cache[mesh]
	var t := 0
	if mesh is ArrayMesh:
		var am := mesh as ArrayMesh
		for i in am.get_surface_count():
			var ic := am.surface_get_array_index_len(i)
			t += (ic if ic > 0 else am.surface_get_array_len(i)) / 3
	elif mesh is PrimitiveMesh:
		t = 2
	_tri_cache[mesh] = t
	return t


## Which group a scattered MultiMesh belongs to in the overlay and the measurement.
static func category(mmi: Node) -> String:
	var kind := str(mmi.get_meta("kind", ""))
	var nm := String(mmi.name)
	if kind == "shrub":
		return "Shrubs, reeds, logs, your plants"
	if mmi.has_meta("lod"):
		return "Trees, close-up" if mmi.get_meta("near", false) else "Trees, middle distance"
	if kind in ["conifer", "broadleaf"]:
		if nm.contains("billboard"):
			return "Tree billboards"
		if nm.contains("_far"):
			return "Trees, middle distance"
		return "Trees, close-up"
	if kind in ["rock", "talus", "cliff", "boulder", "arch", "shelter", "tor", "cave"]:
		return "Rocks and cliffs"
	return "Shrubs, reeds, logs, your plants"


## What Vista is drawing near the camera, by group (every second).
func vista_lines() -> PackedStringArray:
	_tally_begin()
	_tally_step(-1)
	return _tally_lines()


## The count of what is drawn near the camera, in steps: the list of MultiMeshes, how far
## down it the count has come, and the sums so far.
var _tally_nodes: Array = []
var _tally_at := 0
var _tally_groups := {}
var _tally_grass := [0, 0, 0]
var _tally_plants := [0, 0, 0]
var _tally_eye := Vector3.ZERO
## No counting while a benchmark measures (see _process).
var _quiet := false
var _ready_after_ms := 0


func _tally_begin() -> void:
	_tally_nodes = _scatter_mmis()
	# (the grass field's own, marked by a null before them)
	_tally_nodes.append(null)
	for g in _grass_nodes():
		_tally_nodes.append(g)
		_tally_nodes.append_array((g as Node).get_children())
	_tally_at = 0
	_tally_groups = {}
	_tally_grass = [0, 0, 0]
	_tally_plants = [0, 0, 0]
	var cam := get_viewport().get_camera_3d()
	_tally_eye = cam.global_position if cam else Vector3.ZERO


## Counts on for `budget_usec` microseconds (under 0: to the end). True when the list is done.
func _tally_step(budget_usec: int) -> bool:
	var t0 := Time.get_ticks_usec()
	var grass := false
	# (whether the mark has been passed: the list is in two parts)
	for k in mini(_tally_at, _tally_nodes.size()):
		if _tally_nodes[k] == null:
			grass = true
			break
	while _tally_at < _tally_nodes.size():
		var c = _tally_nodes[_tally_at]
		_tally_at += 1
		if c == null:
			grass = true
			continue
		if not is_instance_valid(c) or not (c is MultiMeshInstance3D) or not (c as Node3D).is_visible_in_tree():
			continue
		var mmi := c as MultiMeshInstance3D
		var mm := mmi.multimesh
		if mm == null:
			continue
		if grass:
			if mm.instance_count > 0:
				var acc: Array = _tally_plants if String(mmi.name).begins_with("Plants") else _tally_grass
				acc[0] += 1
				acc[1] += mm.instance_count
				acc[2] += mm.instance_count * _tris(mm.mesh)
		else:
			var cat := category(mmi)
			var e: Array = _tally_groups.get(cat, [0, 0, 0, 0])
			e[3] += 1
			var box := mmi.global_transform * mmi.get_aabb()
			var d := box.get_center().distance_to(_tally_eye)
			if d >= mmi.visibility_range_begin - mmi.visibility_range_begin_margin and (mmi.visibility_range_end <= 0.0 or d <= mmi.visibility_range_end + mmi.visibility_range_end_margin):
				var n := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
				e[0] += 1
				e[1] += n
				e[2] += n * _tris(mm.mesh)
			_tally_groups[cat] = e
		if budget_usec >= 0 and (_tally_at & 15) == 0 and Time.get_ticks_usec() - t0 > budget_usec:
			return false
	_tally_nodes = []
	return true


func _tally_lines() -> PackedStringArray:
	var L := PackedStringArray()
	var groups := _tally_groups
	var order := ["Trees, close-up", "Trees, middle distance", "Tree billboards", "Rocks and cliffs", "Shrubs, reeds, logs, your plants"]
	L.append("— drawn near you (groups in range / all, instances, triangles) —")
	for cat in order:
		if groups.has(cat):
			var e: Array = groups[cat]
			L.append("%-34s %4d / %-5d %9s   %s tris" % [cat, e[0], e[3], _num(e[1]), _num(e[2])])
	var gl := _tally_grass
	var pl := _tally_plants
	if gl[0] > 0:
		L.append("%-34s %4d tiles   %9s   %s tris at most" % ["Grass", gl[0], _num(gl[1]), _num(gl[2])])
	if pl[0] > 0:
		L.append("%-34s %4d tiles   %9s   %s tris at most" % ["Small plants", pl[0], _num(pl[1]), _num(pl[2])])
	var lands := _landscapes()
	var chunks := 0
	for l in lands:
		if l.get("_terrain"):
			chunks += (l._terrain as Node).get_child_count()
	if chunks > 0:
		L.append("terrain pieces %d   ·   landscapes %d" % [chunks, lands.size()])
	var st := get_tree().get_first_node_in_group("vista_streamer")
	if st and st.has_method("tile_states"):
		var counts := {}
		for s in (st.tile_states() as Dictionary).values():
			counts[s] = int(counts.get(s, 0)) + 1
		L.append("streaming tiles: %s" % str(counts))
	var ts := VistaTrees.stats()
	L.append("tree kinds made %d (painted now %d, from the cache %d)   ·   bodies %d   ·   physics %.1f ms   ·   maths in %s" % [
		ts.species, ts.made, ts.cached,
		Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"C++" if VistaFast.native() else "GDScript (%s)" % VistaFast.status])
	return L


static func _num(n: int) -> String:
	if n >= 1000000:
		return "%.1fM" % (n / 1000000.0)
	if n >= 1000:
		return "%.1fk" % (n / 1000.0)
	return str(n)


# ------------------------------------------------------------------ parts of the world
## [name, Callable that switches the part off and returns the Callable that puts it back].
func _parts() -> Array:
	var P := []
	for cat in ["Trees, close-up", "Trees, middle distance", "Tree billboards", "Rocks and cliffs", "Shrubs, reeds, logs, your plants"]:
		P.append([cat, func() -> Callable: return _hide(_scatter_of(cat))])
	P.append(["Tree shadows", func() -> Callable:
		var undo := []
		for n in _scatter_of("Trees, close-up") + _scatter_of("Trees, middle distance"):
			var g := n as GeometryInstance3D
			undo.append([g, g.cast_shadow])
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return func() -> void:
			for u in undo:
				if is_instance_valid(u[0]):
					(u[0] as GeometryInstance3D).cast_shadow = u[1]])
	P.append(["Grass", func() -> Callable: return _hide(_grass_parts(false))])
	P.append(["Small plants", func() -> Callable: return _hide(_grass_parts(true))])
	P.append(["Terrain", func() -> Callable: return _hide(_land_nodes("_terrain", "Terrain"))])
	P.append(["Water", func() -> Callable: return _hide(_land_nodes("_water", "Water"))])
	P.append(["Roads, walls, props", func() -> Callable:
		return _hide(_land_nodes("_roads", "Roads") + _land_nodes("_features", "Walls and fences") + _land_nodes("_props", "Props"))])
	P.append(["Birds, fish, insects", func() -> Callable:
		var all := []
		for n in get_tree().root.find_children("*", "Node3D", true, false):
			if n.get_script() == VistaWildlife:
				all.append(n)
		return _hide(all)])
	P.append(["Sun and moon shadows", func() -> Callable:
		var all := []
		for n in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
			all.append(n)
			# (the sky turns the sun's shadows back on whenever it updates, which in the game
			# is every few frames: at first this row measured nothing)
			(n as Node).set_meta("vista_shadows_held_off", true)
		var undo := _set_all(all, "shadow_enabled", false)
		return func() -> void:
			for n in all:
				if is_instance_valid(n):
					(n as Node).remove_meta("vista_shadows_held_off")
			undo.call()])
	var env := _env()
	if env:
		for e in [["Volumetric fog", "volumetric_fog_enabled"], ["Distance fog", "fog_enabled"], ["Ambient occlusion (SSAO)", "ssao_enabled"],
				["Indirect light (SSIL)", "ssil_enabled"], ["Reflections (SSR)", "ssr_enabled"], ["Global light (SDFGI)", "sdfgi_enabled"],
				["Glow", "glow_enabled"]]:
			if env.get(e[1]):
				var prop: String = e[1]
				P.append([e[0], func() -> Callable: return _hold_off(_env(), prop)])
		P.append(["Sky (flat colour instead)", func() -> Callable:
			var en := _env()
			var a := _set_all([en], "background_mode", Environment.BG_COLOR)
			var b := _set_all([en], "background_color", Color(0.45, 0.55, 0.65))
			return func() -> void:
				b.call()
				a.call()])
	return P


## Other settings worth knowing the price of: [name, a function that switches to it and
## returns the way back, frames to wait after each switch]. Measured like the parts; none
## is kept.
func _lighter_note() -> String:
	var atmo := _atmosphere()
	return ", with the lighter shadow map and fog" if atmo != null and atmo.get("lighter") == true else ""


func _alternatives() -> Array:
	var A := []
	var vp := get_viewport()
	var cur := vp.scaling_3d_scale
	for sc in [1.0, 0.77, 0.59]:
		if absf(cur - sc) < 0.04 and (sc >= 0.999 or vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR):
			continue
		A.append(["Render scale %d%%%s instead of %d%%" % [roundi(sc * 100.0), " with FSR 1" if sc < 0.999 else "", roundi(cur * 100.0)],
			_alt_scale.bind(sc, Viewport.SCALING_3D_MODE_FSR), 45])
	# (FSR 2 makes the engine draw everything that can move a second time: what that costs here)
	A.append(["Render scale 77%% with FSR 2 instead of %d%%" % roundi(cur * 100.0), _alt_scale.bind(0.77, Viewport.SCALING_3D_MODE_FSR2), 45])
	var env := _env()
	var atmo := _atmosphere()
	var ultra: bool = atmo != null and atmo.get("_ultra_on") == true
	# (not while hold_frame_rate has the shadow map and the fog at their lighter settings)
	var lighter: bool = atmo != null and atmo.get("lighter") == true
	if env and env.volumetric_fog_enabled and ultra and not lighter:
		A.append(["Volumetric fog in 64 cells instead of 96", _alt_fog, 20])
	if env and env.sdfgi_enabled:
		if env.sdfgi_cascades > 4:
			A.append(["Global light with 4 cascades instead of %d" % env.sdfgi_cascades, _alt_cascades.bind(env.sdfgi_cascades), 120])
		if ultra:
			A.append(["Global light with 4 rays a probe instead of 8", _alt_rays, 60])
	var atlas := 4096 if ultra else int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 4096))
	var bits := true if ultra else bool(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/16_bits", true))
	if atlas >= 4096 and not lighter:
		A.append(["Sun shadow map %d instead of %d" % [atlas / 2, atlas], _alt_atlas.bind(atlas, bits), 20])
	# (Ultra's soft shadows read the shadow map 8 times to find how soft and 8 more to
	# shade, for every lit pixel. What 12 and 12, as it was, would cost on this card:)
	if ultra:
		A.append(["Soft shadows from 12 samples instead of 8", _alt_soft, 10])
	if vp.screen_space_aa != Viewport.SCREEN_SPACE_AA_DISABLED:
		A.append(["No smoothing of edges (SMAA or FXAA off)", _alt_no_aa, 10])
	# the close-up trees and the ground, the next costliest: what a nearer hand-over to
	# the lighter tree mesh and a plainer ground would save
	var lods := []
	for n in get_tree().root.find_children("*", "Node3D", true, false):
		if n is VistaTreeLod:
			lods.append(n)
	if not lods.is_empty():
		var from := float((lods[0] as Node).get("proxy_from"))
		var reach_t := float((lods[0] as Node).get("hi_dist"))
		if from > 8.0:
			A.append(["Trees: the full mesh to %d m instead of %d" % [roundi(from * 0.67), roundi(from)], _alt_trees.bind(lods, "proxy_from", 0.67), 60])
		A.append(["Trees: close-up meshes to %d m instead of %d" % [roundi(reach_t * 0.7), roundi(reach_t)], _alt_trees.bind(lods, "hi_dist", 0.7), 60])
	var tmats := []
	for l in _landscapes():
		var ms: Variant = l.get("mats")
		if ms != null and ms.get("terrain") is ShaderMaterial:
			tmats.append(ms.get("terrain"))
	if not tmats.is_empty():
		var tm := tmats[0] as ShaderMaterial
		if float(tm.get_shader_parameter("parallax_depth")) > 0.0:
			A.append(["Ground without the depth of its stones (parallax)", _alt_shader.bind(tmats, "parallax_depth", 0.0), 20])
		if int(tm.get_shader_parameter("ground_detail")) >= 2:
			A.append(["Ground detail as on High", _alt_shader.bind(tmats, "ground_detail", 1), 20])
		if bool(tm.get_shader_parameter("anti_tiling")):
			A.append(["Ground textures repeating plainly (no anti-tiling)", _alt_shader.bind(tmats, "anti_tiling", false), 20])
	# the sun's shadows, the costliest part: what each way of making them lighter saves
	var sun_l: Variant = atmo.get("sun") if atmo != null else null
	if sun_l is DirectionalLight3D and (sun_l as DirectionalLight3D).shadow_enabled:
		var sl := sun_l as DirectionalLight3D
		var reach := sl.directional_shadow_max_distance
		A.append(["Sun shadows reach %d m instead of %d" % [roundi(reach * 0.7), roundi(reach)], _set_all.bind([sl], "directional_shadow_max_distance", reach * 0.7), 20])
		if sl.directional_shadow_blend_splits:
			A.append(["Sun shadows not blended between their splits", _set_all.bind([sl], "directional_shadow_blend_splits", false), 20])
		else:
			A.append(["Sun shadows blended between their splits", _set_all.bind([sl], "directional_shadow_blend_splits", true), 20])
		if sl.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS:
			A.append(["Sun shadows in 2 splits instead of 4", _set_all.bind([sl], "directional_shadow_mode", DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS), 20])
		if sl.light_angular_distance > 0.0:
			A.append(["Sun shadows with hard edges (no soft penumbra)", _set_all.bind([sl], "light_angular_distance", 0.0), 20])
	return A


func _alt_trees(lods: Array, prop: String, by: float) -> Callable:
	var was := []
	for n in lods:
		if is_instance_valid(n):
			was.append([n, n.get(prop)])
			n.set(prop, float(n.get(prop)) * by)
			n.set("_dirty", true)
	return func() -> void:
		for w in was:
			if is_instance_valid(w[0]):
				w[0].set(prop, w[1])
				w[0].set("_dirty", true)


func _alt_shader(mats_list: Array, param: String, value: Variant) -> Callable:
	var was := []
	for m in mats_list:
		was.append([m, (m as ShaderMaterial).get_shader_parameter(param)])
		(m as ShaderMaterial).set_shader_parameter(param, value)
	return func() -> void:
		for w in was:
			(w[0] as ShaderMaterial).set_shader_parameter(param, w[1])


func _alt_soft() -> Callable:
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	return func() -> void:
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)


func _alt_scale(scale: float, mode: int) -> Callable:
	var v := get_viewport()
	var was_scale := v.scaling_3d_scale
	var was_mode := v.scaling_3d_mode
	v.scaling_3d_scale = scale
	v.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if scale >= 0.999 else mode
	return func() -> void:
		v.scaling_3d_scale = was_scale
		v.scaling_3d_mode = was_mode


func _alt_fog() -> Callable:
	RenderingServer.environment_set_volumetric_fog_volume_size(64, 64)
	return func() -> void:
		RenderingServer.environment_set_volumetric_fog_volume_size(96, 96)


func _alt_cascades(was: int) -> Callable:
	var en := _env()
	en.sdfgi_cascades = 4
	return func() -> void:
		if is_instance_valid(en):
			en.sdfgi_cascades = was


func _alt_rays() -> Callable:
	RenderingServer.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_4)
	return func() -> void:
		RenderingServer.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_8)


func _alt_atlas(size: int, bits: bool) -> Callable:
	RenderingServer.directional_shadow_atlas_set_size(size / 2, bits)
	return func() -> void:
		RenderingServer.directional_shadow_atlas_set_size(size, bits)


func _alt_no_aa() -> Callable:
	var v := get_viewport()
	var was := v.screen_space_aa
	v.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	return func() -> void:
		v.screen_space_aa = was


func _env() -> Environment:
	var cam := get_viewport().get_camera_3d()
	if cam and cam.environment:
		return cam.environment
	var w := get_viewport().find_world_3d()
	if w and w.environment:
		return w.environment
	for we in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		return (we as WorldEnvironment).environment
	return null


func _scatter_of(cat: String) -> Array:
	var out := []
	for c in _scatter_mmis():
		if category(c) == cat:
			out.append(c)
	return out


## Every scattered MultiMesh, including the trees' (inside VistaTreeLod nodes).
func _scatter_mmis() -> Array:
	var out := []
	for root in _scatter_roots():
		for c in (root as Node).get_children():
			if c is MultiMeshInstance3D:
				out.append(c)
			elif c is VistaTreeLod:
				for cc in c.get_children():
					if cc is MultiMeshInstance3D:
						out.append(cc)
	return out


func _grass_parts(plants: bool) -> Array:
	var out := []
	for g in _grass_nodes():
		if not plants:
			# (the parent held the close ring at first; now every ring is in its children)
			var mmi := g as MultiMeshInstance3D
			if mmi and mmi.multimesh:
				out.append(_Swap.new(mmi))
		for c in (g as Node).get_children():
			if String(c.name).begins_with("Plants") == plants:
				out.append(c)
	return out


func _land_nodes(prop: String, baked_name: String) -> Array:
	var out := []
	for l in _landscapes():
		var n = l.get(prop)
		if n is Node:
			out.append(n)
	for b in get_tree().get_nodes_in_group("vista_baked"):
		var n2: Node = b.get_node_or_null(baked_name)
		if n2:
			out.append(n2)
	return out


## The grass parent is the close ring: hiding it would hide its children too, so its
## own mesh is swapped out instead.
class _Swap:
	var mmi: MultiMeshInstance3D
	func _init(m: MultiMeshInstance3D) -> void:
		mmi = m


func _hide(nodes: Array) -> Callable:
	var undo := []
	for n in nodes:
		if n is _Swap:
			var mmi: MultiMeshInstance3D = n.mmi
			undo.append([mmi, "count", mmi.multimesh.visible_instance_count])
			mmi.multimesh.visible_instance_count = 0
		elif n is Node3D:
			undo.append([n, "visible", (n as Node3D).visible])
			(n as Node3D).visible = false
	return func() -> void:
		for u in undo:
			if not is_instance_valid(u[0]):
				continue
			if u[1] == "count":
				(u[0] as MultiMeshInstance3D).multimesh.visible_instance_count = u[2]
			else:
				(u[0] as Node3D).visible = u[2]


## Switches an effect of the environment off and keeps it off (Vista's sky switches its
## effects back on whenever it updates: at first these rows measured nothing, or the
## effect being set up again).
func _hold_off(en: Environment, prop: String) -> Callable:
	if en == null:
		return func() -> void: pass
	var held: Array = en.get_meta("vista_held_off", [])
	held.append(prop)
	en.set_meta("vista_held_off", held)
	var undo := _set_all([en], prop, false)
	return func() -> void:
		var h: Array = en.get_meta("vista_held_off", [])
		h.erase(prop)
		if h.is_empty():
			en.remove_meta("vista_held_off")
		else:
			en.set_meta("vista_held_off", h)
		undo.call()


func _set_all(objs: Array, prop: String, value: Variant) -> Callable:
	var undo := []
	for o in objs:
		if o == null:
			continue
		undo.append([o, o.get(prop)])
		o.set(prop, value)
	return func() -> void:
		for u in undo:
			if is_instance_valid(u[0]) or u[0] is Resource:
				u[0].set(prop, u[1])


func _toggle_part(on: bool, part: String) -> void:
	if on and _manual.has(part):
		(_manual[part] as Callable).call()
		_manual.erase(part)
	elif not on and not _manual.has(part):
		for p in _parts():
			if p[0] == part:
				_manual[part] = (p[1] as Callable).call()


func _set_quality(q: int) -> void:
	for l in _landscapes():
		if l.recipe:
			l.recipe.quality = q
		if l.has_method("_apply_quality"):
			l._apply_quality()
	_toast_msg("Quality: " + ["Low", "Medium", "High", "Auto", "Ultra", "Ultra, fast lighting"][q])


# ------------------------------------------------------------------ measuring
const ADVICE := {
	"Trees, close-up": "fewer trees close by: lower Quality, or the tree density; untick Tree shadows to see what their shadows cost",
	"Trees, middle distance": "lower Quality (it shortens the middle distance), or tree density",
	"Tree billboards": "lower Quality, or the fog distance",
	"Tree shadows": "the trees' shadows: lower Quality (Medium and Low keep shadows on the close trees only), or fewer shadow splits on the sun",
	"Grass": "lower the grass density or Quality (fewer and shorter rings round you)",
	"Small plants": "lower Small plants in the Details tab, or Quality",
	"Rocks and cliffs": "lower rock density or cliff density",
	"Shrubs, reeds, logs, your plants": "lower shrub density, or your zones' plant layers",
	"Terrain": "lower Detail (World tab) or Quality",
	"Water": "the water's reflections and refraction: lower Quality",
	"Volumetric fog": "turn mist down, or volumetric fog off at lower Quality",
	"Sun and moon shadows": "fewer shadow splits or a shorter shadow distance",
	"Ambient occlusion (SSAO)": "SSAO off or at a lower quality in the project settings",
	"Global light (SDFGI)": "SDFGI is costly: off for lower-end machines",
}


## The frame rate the landscape holds by changing the render scale (0: none).
func _held_rate() -> int:
	var l := get_tree().get_first_node_in_group("vista_landscape")
	return int(l.get("hold_frame_rate")) if l and l.get("hold_frame_rate") != null else 0


func _hold_pause(on: bool) -> void:
	for l in get_tree().get_nodes_in_group("vista_landscape"):
		if l.get("hold_paused") != null:
			l.set("hold_paused", on)


## Switches each part off in turn and compares the frame with and without it.
## Await it; the results are in the overlay, the output and the next report.
func measure_parts() -> void:
	if _testing:
		return
	_testing = true
	_hold_pause(true)
	if _mode == 0:
		_set_mode(1)
	_measure(true)
	var vsync := DisplayServer.window_get_vsync_mode()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# parts already switched off by hand come back for the test
	for k in _manual.keys():
		(_manual[k] as Callable).call()
	_manual.clear()
	var parts := _parts()
	var n_parts := parts.size()
	parts.append_array(_alternatives())
	_cost_rows = []
	var alt_rows := []
	var base_all := []
	for i in parts.size():
		var p: Array = parts[i]
		var wait := int(p[2]) if p.size() > 2 else (90 if p[0] == "Global light (SDFGI)" else 0)
		_cost_text = "Measuring %d of %d: %s ...  (stand still)" % [i + 1, parts.size(), p[0]]
		_cost_label.text = _cost_text
		_cost_panel.visible = true
		# On, off, on again: the cost is the off frames against both on runs, so a slow
		# drift (grass being worked out, trees re-sorted, a hitch) counts half as much and
		# a one-off spike not at all (each run is the median of its frames). At first a
		# single on and off run let one hitch show as a part costing 2 ms, or less than
		# nothing.
		var on := await _sample()
		var undo: Callable = (p[1] as Callable).call()
		# (a change of picture size or of the global light is built over many frames: let
		# that finish before measuring, and again after switching back)
		if i >= n_parts:
			await _wait_frames(wait)
		var off := await _sample()
		undo.call()
		await _wait_frames(wait)
		var on2 := await _sample()
		var both := []
		for k in 5:
			both.append((float(on[k]) + float(on2[k])) * 0.5)
		var row := [p[0], both[0] - off[0], both[1] - off[1], both[2] - off[2], both[3] - off[3], both[4] - off[4]]
		if i >= n_parts:
			alt_rows.append(row)
		else:
			base_all.append(both)
			_cost_rows.append(row)
	DisplayServer.window_set_vsync_mode(vsync)
	_hold_pause(false)
	var base := [0.0, 0.0, 0.0, 0.0, 0.0]
	for b in base_all:
		for k in 5:
			base[k] += float(b[k]) / base_all.size()
	# rows: [name, gpu ms, cpu ms, draw calls, frame ms, triangles] saved with the part off
	var gpu_ok: bool = float(base[0]) > 0.01
	var mi := 1 if gpu_ok else 4
	_cost_rows.sort_custom(func(a: Array, b: Array) -> bool: return float(a[mi]) > float(b[mi]))
	var L := PackedStringArray()
	L.append("What each part costs (frame %.1f ms: gpu %.1f, cpu %.1f, %d draw calls, %s triangles with everything on):" % [
		base[3], base[0], base[1], int(base[2]), _num(int(base[4]))])
	for r in _cost_rows:
		var main: float = r[mi]
		var share: float = main / maxf(float(base[0]) if gpu_ok else float(base[3]), 0.01)
		var verdict := "WORTH OPTIMIZING" if (main > 2.0 or share > 0.15) else ("some" if main > 0.5 else "cheap")
		L.append("  %-34s %s %5.1f ms   cpu %5.1f ms   %5d draws   %7s tris   %s" % [r[0], "gpu" if gpu_ok else "frame",
			main, float(r[2]), int(roundf(float(r[3]))), _num(maxi(int(r[5]), 0)), verdict])
	for r in _cost_rows.slice(0, 3):
		if float(r[mi]) > 0.5 and ADVICE.has(r[0]):
			L.append("  → %s: %s" % [r[0], ADVICE[r[0]]])
	if not gpu_ok:
		L.append("  (this graphics driver gives no GPU times: whole frame times are compared instead)")
	if not alt_rows.is_empty():
		L.append("What other settings would change (none was kept; cpu and draws are the change each would make; each row is one short measurement, so read less than about 0.3 ms as nothing and confirm a change with a lap):")
		for r in alt_rows:
			var d: float = r[mi]
			L.append("  %-46s %s %s %4.1f ms   cpu %+5.1f ms   %+5d draws" % [r[0], "gpu" if gpu_ok else "frame", "saves" if d >= 0.0 else "costs", absf(d),
				-float(r[2]), -int(roundf(float(r[3])))])
	_cost_text = "\n".join(L)
	_cost_label.text = _cost_text
	_testing = false
	if _mode == 2:
		_fill_menu()


# That many frames, and at least as long as they take at 60 a second (what is waited for
# is built over time, not over frames).
func _wait_frames(frames: int) -> void:
	var n := int(frames * WAIT_SCALE)
	var until := Time.get_ticks_msec() + int(n * 1000.0 / 60.0)
	var k := 0
	while k < n or Time.get_ticks_msec() < until:
		await get_tree().process_frame
		k += 1
		if k > n * 8:
			break


## Average [gpu ms, cpu ms, draw calls, frame ms, triangles] over a few frames.
func _sample() -> Array:
	for i in SETTLE:
		await get_tree().process_frame
	var rid := get_viewport().get_viewport_rid()
	var acc := [0.0, 0.0, 0.0, 0.0, 0.0]
	var gpu := PackedFloat32Array()
	var cpu := PackedFloat32Array()
	var t0 := Time.get_ticks_usec()
	for i in SAMPLE:
		await get_tree().process_frame
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu())
		acc[2] += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		acc[4] += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	acc[3] = (Time.get_ticks_usec() - t0) / 1000.0 / SAMPLE
	acc[2] /= SAMPLE
	acc[4] /= SAMPLE
	# (the median frame: a hitch in the run does not move it)
	gpu.sort()
	cpu.sort()
	acc[0] = gpu[SAMPLE / 2]
	acc[1] = cpu[SAMPLE / 2]
	return acc


# ------------------------------------------------------------------ the report
## Writes what the frame is made of to a file and returns its path.
func save_report() -> String:
	var L := PackedStringArray()
	var vp := get_viewport()
	L.append("VISTA DEBUG REPORT  %s" % Time.get_datetime_string_from_system())
	L.append("card: %s  ·  %s  ·  API %s  ·  %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(),
		RenderingServer.get_video_adapter_api_version(), ProjectSettings.get_setting("rendering/renderer/rendering_method", "?")])
	L.append("engine %s  ·  window %s  ·  3D scale %.2f mode %d  ·  msaa %d  ·  fxaa %d  ·  taa %s" % [Engine.get_version_info().string,
		str(vp.get_visible_rect().size), vp.scaling_3d_scale, vp.scaling_3d_mode, vp.msaa_3d, vp.screen_space_aa, vp.use_taa])
	L.append("")
	L.append(text())
	L.append("")
	L.append_array(audit())
	if _cost_text != "":
		L.append("")
		L.append(_cost_text)
	var body := "\n".join(L) + "\n"
	var paths := ["user://vista_debug_report.txt"]
	if OS.has_feature("editor"):
		paths.append("res://vista_debug_report.txt")
	var saved := ""
	for path in paths:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string(body)
			saved = ProjectSettings.globalize_path(path)
	print(body)
	return saved


## The triangles in the camera's view, counted the way the card meets them: every
## instance of every MultiMesh whose box is in the view, at the mesh the MultiMesh is
## given. (The engine's own count, "triangles" in the overlay and above, takes a
## MultiMesh as one mesh however many instances it holds: it says how many kinds of
## thing are drawn, not how much.) The lighter versions the engine switches a mesh to
## with distance are not taken off: at 1440p few are in use within the plants' reach.
func in_view() -> PackedStringArray:
	var L := PackedStringArray()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return L
	var planes: Array = cam.get_frustum()
	var rows := {}
	var total := 0
	var total_shadow := 0
	for n in get_tree().root.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := n as MultiMeshInstance3D
		if mmi.multimesh == null or mmi.multimesh.mesh == null or not mmi.is_visible_in_tree():
			continue
		var box: AABB = mmi.custom_aabb if mmi.custom_aabb.size != Vector3.ZERO else mmi.multimesh.get_aabb()
		if box.size == Vector3.ZERO:
			continue
		box = mmi.global_transform * box
		var seen := true
		for pl: Plane in planes:
			# (out of view when even its corner furthest inside a side of the view is outside)
			var c := Vector3(box.position.x if pl.normal.x > 0.0 else box.end.x, box.position.y if pl.normal.y > 0.0 else box.end.y,
				box.position.z if pl.normal.z > 0.0 else box.end.z)
			if pl.distance_to(c) > 0.0:
				seen = false
				break
		if seen and mmi.visibility_range_end > 0.0:
			var to := box.get_center() - cam.global_position
			seen = maxf(to.length() - box.size.length() * 0.5, 0.0) <= mmi.visibility_range_end
		if not seen:
			continue
		var count := mmi.multimesh.instance_count if mmi.multimesh.visible_instance_count < 0 else mmi.multimesh.visible_instance_count
		var tris := count * _tris(mmi.multimesh.mesh)
		var shadow_only := mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		var key := "Shadow stand-ins" if shadow_only else (category(mmi) if mmi.get_parent() is VistaTreeLod or mmi.has_meta("kind") else
			("Small plants" if String(mmi.name).begins_with("Plants") else ("Grass" if String(mmi.name).begins_with("Grass") else "Other")))
		var e: Array = rows.get(key, [0, 0, 0])
		e[0] += 1
		e[1] += count
		e[2] += tris
		rows[key] = e
		if shadow_only:
			total_shadow += tris
		else:
			total += tris
	L.append("TRIANGLES IN VIEW (every instance counted): %s drawn for the picture, %s more in shadow stand-ins" % [_num(total), _num(total_shadow)])
	var keys := rows.keys()
	keys.sort_custom(func(a, b) -> bool: return rows[a][2] > rows[b][2])
	for k in keys:
		var e: Array = rows[k]
		L.append("  %-34s %5d groups   %7s instances   %10s triangles" % [k, e[0], _num(e[1]), _num(e[2])])
	return L


## What the whole scene holds: lights and their shadows, MultiMesh groups, particles,
## physics bodies, scripts running every frame, and the environment's costly effects.
func audit() -> PackedStringArray:
	var c := {}
	var mm_groups := {}
	var shadow_lights := PackedStringArray()
	for n in get_tree().root.find_children("*", "", true, false):
		var add := func(k: String, v := 1) -> void: c[k] = int(c.get(k, 0)) + v
		if n is Node3D and not (n as Node3D).is_visible_in_tree():
			add.call("hidden 3D nodes")
			continue
		if n is MeshInstance3D:
			add.call("mesh instances")
			if (n as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				add.call("meshes casting shadows")
		elif n is MultiMeshInstance3D:
			var mmi := n as MultiMeshInstance3D
			add.call("multimeshes")
			var key := String(n.name).rstrip("0123456789@")
			var e: Array = mm_groups.get(key, [0, 0, 0, mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, mmi.visibility_range_end])
			e[0] += 1
			if mmi.multimesh:
				e[1] += mmi.multimesh.instance_count
				e[2] += mmi.multimesh.instance_count * _tris(mmi.multimesh.mesh)
			mm_groups[key] = e
		elif n is GPUParticles3D:
			add.call("GPU particle systems")
			add.call("GPU particles", (n as GPUParticles3D).amount)
		elif n is CPUParticles3D:
			add.call("CPU particle systems")
		elif n is OmniLight3D or n is SpotLight3D:
			add.call("omni/spot lights")
			if (n as Light3D).shadow_enabled:
				add.call("omni/spot lights with shadows")
				shadow_lights.append(String(n.name))
		elif n is DirectionalLight3D:
			add.call("directional lights")
			if (n as Light3D).shadow_enabled:
				add.call("directional shadows (%d splits)" % [[1, 2, 4][(n as DirectionalLight3D).directional_shadow_mode]])
		elif n is CollisionShape3D:
			add.call("collision shapes")
		elif n is FogVolume:
			add.call("fog volumes")
		elif n is ReflectionProbe:
			add.call("reflection probes")
		if n is CollisionObject3D:
			add.call("physics bodies and areas")
		if n.get_script() != null:
			if n.is_processing():
				add.call("scripts with _process")
			if n.is_physics_processing():
				add.call("scripts with _physics_process")
	var L := PackedStringArray(["What the scene holds:"])
	var keys := c.keys()
	keys.sort()
	for k in keys:
		L.append("  %-40s %d" % [k, c[k]])
	for s in shadow_lights:
		L.append("  shadow light: " + s)
	var groups := mm_groups.keys()
	groups.sort_custom(func(a, b) -> bool: return mm_groups[a][2] > mm_groups[b][2])
	L.append("MultiMesh groups by triangles (nodes, instances, triangles, shadows, visible to):")
	for k in groups.slice(0, 24):
		var e: Array = mm_groups[k]
		L.append("  %-30s %5d   %9s   %9s   %-5s   %.0f m" % [k, e[0], _num(e[1]), _num(e[2]), e[3], e[4]])
	var env := _env()
	if env:
		L.append("environment: sdfgi %s  ssao %s  ssil %s  ssr %s  glow %s  volumetric fog %s  fog %s  tonemap %d" % [
			env.sdfgi_enabled, env.ssao_enabled, env.ssil_enabled, env.ssr_enabled, env.glow_enabled,
			env.volumetric_fog_enabled, env.fog_enabled, env.tonemap_mode])
	return L

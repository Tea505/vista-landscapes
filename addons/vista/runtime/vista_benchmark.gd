class_name VistaBenchmark
extends Node3D
## A fixed walk over the landscape that measures the frame rate the same way every time:
## one lap of a circle around the map's middle (around the start, on a map with a play
## area) at eye height, the frame rate uncapped. The
## result is a line added to user://vista_benchmark.csv (average, the slowest 1% and 0.1%
## of frames, the worst frame, hitches), so two versions or two settings can be compared
## by numbers instead of by one screenshot.
##
## Start it from the debug overlay (F4, or the button in its menu), or from code:
##   VistaBenchmark.run(landscape)
## From the overlay the lap is followed by the measurement of what each part costs, and
## the whole is saved as a report (see VistaDebug.benchmark).

signal finished(result: Dictionary)

## Set before it is added to the scene: after the lap it stays as the camera at the lap's
## start (the result has been given), until end() is called. The debug overlay uses this
## to measure what each part costs from the same spot every time.
var stay := false

const WARM_UP := 2.0
const SPEED := 7.0
const LONGEST := 45.0

var land: Node3D
var result := {}

var _cam: Camera3D
var _was_cam: Camera3D
var _t := 0.0
var _lap := 0.0
var _radius := 60.0
var _middle := Vector3.ZERO
var _frames := PackedFloat32Array()
var _last_usec := 0
var _tris := 0.0
var _draws := 0.0
# for the report, one entry a frame: how far along the lap (m), what the graphics card and
# the render thread took (ms), draw calls, grass patches made and tree blocks changed
var _along := PackedFloat32Array()
var _gpu := PackedFloat32Array()
var _cpu := PackedFloat32Array()
var _dc := PackedFloat32Array()
var _made := PackedInt32Array()
var _trees := PackedInt32Array()
var _made_was := 0
var _trees_was := 0
var _measure_was := false
var _vsync_was := 0
var _max_fps_was := 0
var _held_was := false
var _walk_speed := SPEED
var _walk_scale := PackedFloat32Array()
var _done := false


static func run(landscape: Node3D, stay_after := false) -> VistaBenchmark:
	var b := VistaBenchmark.new()
	b.land = landscape
	b.stay = stay_after
	landscape.get_tree().current_scene.add_child(b)
	return b


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var size := float(land.get("size")) if land and land.get("size") != null else 512.0
	_radius = clampf(size * 0.3, 24.0, 160.0)
	# (a level laid over the map: the lap goes round where the player starts, and stays in
	# the level where it can, for that is the ground the game is played on)
	var area: Variant = land.get("play_area") if land else null
	if area != null and land.has_method("spawn_point"):
		var sp: Vector3 = land.call("spawn_point")
		_middle = Vector3(sp.x, 0.0, sp.z)
		_radius = clampf(float(area.call("depth", sp.x, sp.z)) * 0.9, 24.0, 160.0)
	_lap = minf(TAU * _radius / SPEED, LONGEST)
	_was_cam = get_viewport().get_camera_3d()
	_cam = Camera3D.new()
	if _was_cam:
		_cam.fov = _was_cam.fov
		_cam.near = _was_cam.near
		_cam.far = _was_cam.far
		_cam.environment = _was_cam.environment
		_cam.attributes = _was_cam.attributes
	add_child(_cam)
	_place(0.0)
	_cam.make_current()
	_vsync_was = DisplayServer.window_get_vsync_mode()
	_max_fps_was = Engine.max_fps
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	if land and land.get("hold_paused") != null:
		# (the render scale stays where it is, so the walk measures one setting)
		_held_was = bool(land.get("hold_paused"))
		land.set("hold_paused", true)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_made_was = VistaGrassField.stat_made
	_trees_was = VistaTreeLod.stat_changes


func _place(along: float) -> void:
	var a := along / maxf(_radius, 1.0)
	var p := _middle + Vector3(cos(a) * _radius, 0.0, sin(a) * _radius)
	var ahead := _middle + Vector3(cos(a + 0.12) * _radius, 0.0, sin(a + 0.12) * _radius)
	if land and land.has_method("height_at"):
		p.y = float(land.call("height_at", p.x, p.z))
		ahead.y = float(land.call("height_at", ahead.x, ahead.z))
		var sea: Variant = land.get("recipe").get("water_level") if land.get("recipe") else null
		if sea != null:
			p.y = maxf(p.y, float(sea))
			ahead.y = maxf(ahead.y, float(sea))
	p.y += 1.7
	# (looking where it walks, a little towards level so slopes do not fill the view)
	ahead.y = lerpf(ahead.y + 1.7, p.y, 0.5)
	var origin: Transform3D = land.global_transform if land else Transform3D.IDENTITY
	_cam.global_position = origin * p
	_cam.look_at(origin * ahead, Vector3.UP)


func _process(delta: float) -> void:
	if _done:
		if _walk_left > 0.0:
			_walk_t += delta
			_place(_walk_t * _walk_speed)
			var at := Time.get_ticks_usec()
			if _last_usec > 0:
				_walk_ms.append(float(at - _last_usec) / 1000.0)
				_walk_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
				_walk_scale.append(get_viewport().scaling_3d_scale)
			_last_usec = at
			if _walk_t >= _walk_left:
				_walk_left = -1.0
				walked.emit()
		return
	_t += delta
	_place(maxf(_t - WARM_UP, 0.0) * SPEED)
	var now := Time.get_ticks_usec()
	if _t >= WARM_UP and _last_usec > 0:
		_frames.append(float(now - _last_usec) / 1000.0)
		_tris += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		_draws += dc
		var rid := get_viewport().get_viewport_rid()
		_along.append(maxf(_t - WARM_UP, 0.0) * SPEED)
		_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu())
		_dc.append(dc)
		_made.append(VistaGrassField.stat_made - _made_was)
		_trees.append(VistaTreeLod.stat_changes - _trees_was)
	_made_was = VistaGrassField.stat_made
	_trees_was = VistaTreeLod.stat_changes
	_last_usec = now
	if _t >= WARM_UP + _lap:
		_finish()


func _finish() -> void:
	_done = true
	result = _sum_up()
	_save(result)
	if stay:
		_place(0.0)
		finished.emit(result)
		return
	end()
	finished.emit(result)


## Gives the camera, the frame cap and v-sync back and removes the benchmark (by itself at
## the end of the lap, unless `stay` is set).
func end() -> void:
	DisplayServer.window_set_vsync_mode(_vsync_was)
	Engine.max_fps = _max_fps_was
	if land and is_instance_valid(land) and land.get("hold_paused") != null:
		land.set("hold_paused", _held_was)
	if _was_cam and is_instance_valid(_was_cam):
		_was_cam.make_current()
	queue_free()


signal walked
var _walk_left := -1.0
var _walk_t := 0.0
var _walk_ms := PackedFloat32Array()
var _walk_gpu := PackedFloat32Array()


## After the lap, with `stay`: walks the lap's first metres again and returns how the
## frames went: {metres, frames, median_ms, gpu_ms, slow (frames well over the middle
## one), over_ms (by how much, on average), low_1pct_ms (the slowest 1% of frames)}. The
## debug overlay does this with the global light as it is and changed, to see what its
## taking in of new ground costs on the card in use.
func walk_test(metres: float) -> Dictionary:
	return await _walk(metres / SPEED, SPEED)


## The same standing at the lap's start for `seconds`: what is slow while
## nothing moves is slow by the clock, not by the ground covered.
func stand_test(seconds: float) -> Dictionary:
	return await _walk(seconds, 0.0)


## The whole lap again, for walking it with the frame rate held: the result
## has every frame's time ("frames_ms") and render scale ("scales") as well.
func lap_test() -> Dictionary:
	return await _walk(_lap, SPEED, true)


## How long the lap is, in seconds.
func lap_seconds() -> float:
	return _lap


func _walk(seconds: float, speed: float, keep := false) -> Dictionary:
	_walk_ms.clear()
	_walk_gpu.clear()
	_walk_scale.clear()
	_walk_t = 0.0
	_last_usec = 0
	_walk_speed = speed
	_place(0.0)
	_walk_left = seconds
	await walked
	_place(0.0)
	var n := _walk_ms.size()
	var out := {"metres": seconds * speed, "seconds": seconds, "frames": n, "median_ms": 0.0, "gpu_ms": 0.0, "slow": 0, "over_ms": 0.0, "low_1pct_ms": 0.0}
	if keep:
		out["frames_ms"] = _walk_ms.duplicate()
		out["scales"] = _walk_scale.duplicate()
	if n < 8:
		return out
	var gpu_ok := _median(_walk_gpu) > 0.01
	var v := _walk_gpu if gpu_ok else _walk_ms
	var mid := _median(v)
	out.median_ms = _median(_walk_ms)
	out.gpu_ms = _median(_walk_gpu)
	var slow := 0
	var over := 0.0
	for x in v:
		if x > mid * 1.4 + 0.5:
			slow += 1
			over += x - mid
	out.slow = slow
	out.over_ms = over / slow if slow > 0 else 0.0
	# (and by a measure that does not move with the middle time: frames that took the
	# card 3 ms or more over it. Switching a costly part off lowers the middle time, and
	# the same spike then counted as slow where it had not before.)
	var spikes := 0
	for x in v:
		if x > mid + 3.0:
			spikes += 1
	out["spikes"] = spikes
	var worst := _walk_ms.duplicate()
	worst.sort()
	worst.reverse()
	var k := maxi(n / 100, 3)
	var sum := 0.0
	for i in k:
		sum += worst[i]
	out.low_1pct_ms = sum / k
	return out


static func _median(v: PackedFloat32Array) -> float:
	if v.is_empty():
		return 0.0
	var c := v.duplicate()
	c.sort()
	return c[c.size() / 2]


## The lap in detail, for the report: what limits the frame, how the frame times are
## spread, the lap in eighths, and the slowest frames with what was going on in each.
func report_lines() -> PackedStringArray:
	var L := PackedStringArray()
	var n := _frames.size()
	if n < 10 or not result.has("avg_fps"):
		L.append("The lap: too few frames to measure")
		return L
	L.append("THE LAP  (%s, %d m, quality %d, window %s, render scale %d%% throughout: holding a frame rate is paused for this lap, so it measures one setting)" % [
		result.map, result.size_m, result.quality, result.window, roundi(float(result.render_scale) * 100.0)])
	L.append("  %.1f fps average  ·  %.1f in the slowest 1%%  ·  %.1f in the slowest 0.1%%  ·  median frame %.2f ms  ·  worst %.2f ms  ·  %d hitches" % [
		result.avg_fps, result.low_1pct_fps, result.low_01pct_fps, result.median_ms, result.worst_ms, result.hitches])
	L.append("  %s triangles and %d draw calls a frame on average" % [str(result.triangles), result.draw_calls])
	var g := _median(_gpu)
	var c := _median(_cpu)
	var f := float(result.median_ms)
	if g > 0.01:
		var limit := "the graphics card (its time is most of the frame)" if g > f * 0.8 else (
			"the processor's render thread" if c > f * 0.8 else "neither alone: the main thread (scripts, the scene) takes the rest")
		L.append("  The middle frame: %.2f ms, of which the graphics card worked %.2f ms and the render thread %.2f ms. The limit is %s." % [f, g, c, limit])
	else:
		L.append("  (this graphics driver gives no GPU times)")
	var under := [0, 0, 0, 0]
	var marks := [1000.0 / 144.0, 1000.0 / 120.0, 1000.0 / 90.0, 1000.0 / 60.0]
	for v in _frames:
		for k in 4:
			if v <= marks[k]:
				under[k] += 1
	L.append("  Frames at or above 144 fps: %.1f%%  ·  120 fps: %.1f%%  ·  90 fps: %.1f%%  ·  60 fps: %.1f%%" % [under[0] * 100.0 / n, under[1] * 100.0 / n,
		under[2] * 100.0 / n, under[3] * 100.0 / n])
	L.append("")
	L.append("The lap in eighths (where it is heavy):")
	var lap_m := _lap * SPEED
	for e in 8:
		var fr := PackedFloat32Array()
		var gg := PackedFloat32Array()
		var cc := PackedFloat32Array()
		var dd := 0.0
		var worst := 0.0
		for i in n:
			if int(_along[i] / maxf(lap_m, 1.0) * 8.0) == e:
				fr.append(_frames[i])
				gg.append(_gpu[i])
				cc.append(_cpu[i])
				dd += _dc[i]
				worst = maxf(worst, _frames[i])
		if fr.is_empty():
			continue
		var tot := 0.0
		for v in fr:
			tot += v
		L.append("  %3d to %3d m:  %6.1f fps  ·  median %5.2f ms (gpu %5.2f, render thread %5.2f)  ·  %5d draw calls  ·  slowest frame %5.1f ms" % [
			roundi(lap_m * e / 8.0), roundi(lap_m * (e + 1) / 8.0), fr.size() * 1000.0 / tot, _median(fr), _median(gg), _median(cc), int(dd / fr.size()), worst])
	L.append("")
	L.append("The 30 slowest frames (ms; the card's and the render thread's times are the highest of that frame and its neighbours; patches and blocks are those of the three frames up to it):")
	var order := range(n)
	order.sort_custom(func(x: int, y: int) -> bool: return _frames[x] > _frames[y])
	var slow: Array = order.slice(0, mini(30, n))
	slow.sort()
	var by_gpu := 0
	var by_cpu := 0
	var by_work := 0
	# (patches and tree blocks come all the time at a walk: what counts is far more of
	# them than three ordinary frames bring)
	var made_all := 0
	var trees_all := 0
	for i in n:
		made_all += _made[i]
		trees_all += _trees[i]
	var made_much := maxf(float(made_all) / n * 3.0 * 4.0, 6.0)
	var trees_much := maxf(float(trees_all) / n * 3.0 * 4.0, 12.0)
	for i in slow:
		var gm := 0.0
		var cm := 0.0
		for k in range(maxi(i - 1, 0), mini(i + 2, n)):
			gm = maxf(gm, _gpu[k])
			cm = maxf(cm, _cpu[k])
		var made := 0
		var trees := 0
		for k in range(maxi(i - 2, 0), i + 1):
			made += _made[k]
			trees += _trees[k]
		# (which of them took at least half of what this frame took over the middle one)
		var over := maxf(_frames[i] - f, 0.01)
		var why := ""
		if g > 0.01 and gm - g > over * 0.5:
			why = "the graphics card"
			by_gpu += 1
		elif c > 0.01 and cm - c > over * 0.5:
			why = "the render thread"
			by_cpu += 1
		elif made > made_much or trees > trees_much:
			why = "many new patches or tree blocks"
			by_work += 1
		else:
			why = "the main thread, or outside the game"
		L.append("  at %5.1f s, %4d m:  frame %5.1f  ·  gpu %5.1f  ·  render thread %5.1f  ·  %4d draw calls  ·  %2d grass patches made, %3d tree blocks changed  →  %s" % [
			_along[i] / SPEED, roundi(_along[i]), _frames[i], gm, cm, int(_dc[i]), made, trees, why])
	L.append("  (an ordinary frame makes %.2f grass patches and changes %.2f tree blocks)" % [float(made_all) / n, float(trees_all) / n])
	if by_gpu * 2 > slow.size():
		L.append("  (frames where only the graphics card is slow while nothing of the world changes: the walks below show whether the global light has a part in them)")
	L.append("  Of these: %d with the graphics card slow, %d with the render thread slow, %d with many new patches or tree blocks, %d with none of those." % [
		by_gpu, by_cpu, by_work, slow.size() - by_gpu - by_cpu - by_work])
	return L


func _sum_up() -> Dictionary:
	var n := _frames.size()
	if n < 10:
		return {"frames": n}
	var sorted := _frames.duplicate()
	sorted.sort()
	var total := 0.0
	for f in _frames:
		total += f
	var median := sorted[n / 2]
	# the slowest 1% and 0.1% of frames, as the rate they would give
	var worst_1 := 0.0
	var c1 := maxi(n / 100, 1)
	for i in c1:
		worst_1 += sorted[n - 1 - i]
	var worst_01 := 0.0
	var c01 := maxi(n / 1000, 1)
	for i in c01:
		worst_01 += sorted[n - 1 - i]
	# a hitch: a frame that took over twice the usual and at least 4 ms more
	var hitches := 0
	for f in _frames:
		if f > median * 2.0 and f > median + 4.0:
			hitches += 1
	var vp := get_viewport()
	var rec: Variant = land.get("recipe") if land else null
	return {
		"when": Time.get_datetime_string_from_system(),
		"version": "%s (%s)" % [VistaStyle.VERSION, VistaStyle.BUILD],
		"map": str(rec.get("biome_name")) if rec and str(rec.get("biome_name")) != "" else (str(rec.get("preset")) if rec else "?"),
		"size_m": int(land.get("size")) if land else 0,
		"quality": int(rec.get("quality")) if rec else -1,
		"window": "%dx%d" % [int(vp.get_visible_rect().size.x), int(vp.get_visible_rect().size.y)],
		"render_scale": snappedf(vp.scaling_3d_scale, 0.01),
		"seconds": snappedf(total / 1000.0, 0.1),
		"frames": n,
		"avg_fps": snappedf(float(n) * 1000.0 / total, 0.1),
		"low_1pct_fps": snappedf(1000.0 / (worst_1 / float(c1)), 0.1),
		"low_01pct_fps": snappedf(1000.0 / (worst_01 / float(c01)), 0.1),
		"median_ms": snappedf(median, 0.01),
		"worst_ms": snappedf(sorted[n - 1], 0.01),
		"hitches": hitches,
		"triangles": int(_tris / float(n)),
		"draw_calls": int(_draws / float(n)),
	}


const FILE := "user://vista_benchmark.csv"


func _save(r: Dictionary) -> void:
	if not r.has("avg_fps"):
		return
	var fresh := not FileAccess.file_exists(FILE)
	var f := FileAccess.open(FILE, FileAccess.READ_WRITE if not fresh else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	if fresh:
		f.store_csv_line(PackedStringArray(r.keys()))
	var row := PackedStringArray()
	for k in r:
		row.append(str(r[k]))
	f.store_csv_line(row)
	f.close()


## One line for a message on screen.
static func line(r: Dictionary) -> String:
	if not r.has("avg_fps"):
		return "Benchmark: too few frames to measure"
	return "Benchmark: %.0f fps average, %.0f in the slowest 1%%, worst frame %.1f ms, %d hitches  (saved to %s)" % [
		r.avg_fps, r.low_1pct_fps, r.worst_ms, r.hitches, ProjectSettings.globalize_path(FILE)]

@tool
class_name VistaGrassField
extends RefCounted
## The grass and small plants, kept in square patches of ground that stay where they are.
##
## At first the grass was a lattice of clumps that travelled with the camera, and the
## shader worked out every clump again for every corner of every blade, every frame, in
## every pass (depth, colour and shadow): where it stands, how high the ground is there,
## whether anything grows there at all and what colour it is, from about ten texture
## reads. Most points of a plant layer's lattice grow nothing, and they were worked out
## too. Here each patch is worked out once, on a worker thread, when it comes into reach:
## only the clumps that grow are kept, each with its spot, the height and slope of the
## ground under it and its colours. The shader is left the wind, the trampling and the
## rings round the camera, which it still decides blade by blade (see `ring_band` in
## grass.gdshader), so the rings move with you exactly as before.
##
## Patches are made again when the land under them changes (sculpting, digging, painting).

## How far past a ring's edge its patches are kept (and made ahead of time), in metres.
const MARGIN := 2.0
## Patches handed to the scene per frame (making the MultiMeshes is on the main thread).
const PER_FRAME := 8
## Patches worked out by one task.
const BATCH := 6

## Each layer: {"id": String, "step": lattice step (m), "salt": Vector2, "kind": 0 grass /
## 1 plant, "size": patch size (m), "plant": {w0, w1, wk, sway} (plants), "parts": [{"name",
## "mesh", "band": Vector2(in, out), "params": {instance uniform: value}, "shadow_within":
## metres (grass that throws a shadow, 0: none), "shadow_only": true for a part drawn only
## into the shadows, and only within shadow_within}]}
var layers: Array = []
## What the clumps are worked out from (see VistaLandscape._grass_source).
var src: Dictionary = {}
var parent: Node3D
var material: Material

var _chunks := {}       # "layer|x|z" -> chunk (see _chunk)
var _queue: Array = []
var _running := 0
var _results: Array = []
var _mutex := Mutex.new()
var _center := Vector2(INF, INF)
var _last_want := Vector2(INF, INF)
var _token := 0
var _max_running := 2
## Every patch of the map is worked out once, up front, and kept: walking then only shows
## and hides patches, and nothing is worked out while playing (see `prebuild`).
var keep_all := false
var _shown := {}
var _sorted_at := -100000
var _to_show: Array = []
var _key_cache := {}
## Patches of the map itself (not of the land past its edge) still to be worked out up front.
var core_left := 0
var _tasks := PackedInt64Array()


func _init() -> void:
	_max_running = clampi(OS.get_processor_count() - 2, 1, 6)


## How many patches are still being worked out.
func pending() -> int:
	return _queue.size() + _running + (_ahead.size() / 3 - _ahead_i)


## Starts again with these layers and source (everything is worked out again).
func setup(p_parent: Node3D, p_material: Material, p_layers: Array, p_src: Dictionary) -> void:
	clear()
	parent = p_parent
	material = p_material
	layers = p_layers
	src = p_src
	_last_want = Vector2(INF, INF)
	_specs = PackedFloat64Array()


## The land changed: every patch is worked out again. What stands stays drawn until its
## replacement is ready, so nothing flickers.
func set_source(p_src: Dictionary) -> void:
	src = p_src
	for key in _chunks:
		_restale(_chunks[key])


## Part of the land changed (a local rectangle, metres): the patches over it are made again.
func touch_rect(r: Rect2) -> void:
	for key in _chunks:
		var c: Dictionary = _chunks[key]
		var s: float = c.size
		if Rect2(c.x * s, c.z * s, s, s).grow(2.0).intersects(r):
			_restale(c)


func _restale(c: Dictionary) -> void:
	_token += 1
	c.token = _token
	if not c.queued:
		c.queued = true
		_queue.append(c.key)


func clear() -> void:
	core_left = 0
	_ahead = PackedInt32Array()
	_ahead_i = 0
	_tracker_fresh = true
	_apply_keys = []
	_apply_set = {}
	_leave_keys = []
	_leave_i = 0
	_want_li = -1
	_want_from = -1
	_to_show.clear()
	for key in _chunks:
		_free_parts(_chunks[key])
	_chunks.clear()
	_shown.clear()
	_queue.clear()
	# (results still on their way are let in and dropped by _collect, which keeps count)


## Call every frame with the snapped camera spot the rings are centred on (local x, z).
## `flush` waits until every patch in reach is there (the first build in the game).
func update(center: Vector2, flush: bool = false) -> void:
	if parent == null or not is_instance_valid(parent) or layers.is_empty() or src.is_empty():
		return
	_center = center
	if _want_li < 0 and _apply_keys.is_empty() and _leave_keys.is_empty() and _last_want.distance_to(center) > 0.75:
		_want_all = flush or _last_want.x == INF
		_last_want = center
		var tr := _tracker_get()
		if tr != null:
			# (the native library keeps the last answer and reports what changed)
			_want_native(tr, center, _want_all or flush)
		else:
			_tracker_fresh = true
			_want_c = center
			_want_li = 0
			_want_set = {}
	# Following the camera is done in slices of time, not of work: each step below stops
	# when its share of the frame is used up and carries on in the next frame, so no frame
	# pays for a whole step at once. (Twice the share once the camera is more than a metre
	# ahead of what is on show, four times past the rings' margin: a fast vehicle.)
	var ahead := _last_want.distance_to(center)
	var share := STEP_USEC * (4 if ahead > MARGIN else (2 if ahead > 1.2 else 1))
	var all := _want_all or flush
	if _want_li >= 0:
		# Which patches are in reach: gone through a few layers a frame (it is a couple of
		# thousand patches in all), and acted on once every layer has been: a fraction of
		# a second, well inside the rings' margin.
		var g0 := Time.get_ticks_usec()
		while _want_li < layers.size() and (all or _want_li == _want_from or Time.get_ticks_usec() - g0 < share):
			_want_gather(_want_c, _want_set, _want_li, _want_li + 1)
			_want_li += 1
		_want_from = _want_li
		if _want_li >= layers.size():
			_want_li = -1
			_want_from = -1
			_want_apply(_want_set, all)
			_want_set = {}
	elif not _leave_keys.is_empty():
		_leave_some(INF if flush else share)
	elif not _apply_keys.is_empty():
		_apply_some(INF if flush else share)
	_dispatch()
	_collect(flush)
	var shown_now := 0
	var show_t0 := Time.get_ticks_usec()
	# (its share of the frame, and always at least one)
	while not _to_show.is_empty() and (flush or shown_now < 1 or Time.get_ticks_usec() - show_t0 < share * 2):
		var ch: Dictionary = _chunks.get(_to_show.pop_back(), {})
		if not ch.is_empty() and ch.ready and not (ch.get("want", []) as Array).is_empty():
			_show_parts(ch)
			shown_now += 1
	while flush and (_near_pending() if keep_all else pending() > 0):
		_dispatch()
		OS.delay_msec(2)
		_collect(true)


## Keeps the working-out going when there is no camera to centre on.
func pump() -> void:
	if parent == null or not is_instance_valid(parent) or layers.is_empty() or src.is_empty():
		return
	_dispatch()
	_collect(false)


## Whether a patch in reach of the camera is still to come (with the whole map kept).
func _near_pending() -> bool:
	for key in _shown:
		var ch: Dictionary = _chunks.get(key, {})
		if not ch.is_empty() and not ch.ready:
			return true
	return false


# ---------------------------------------------------------------------------- which patches
var _want_li := -1
var _want_c := Vector2.ZERO
var _want_set := {}
var _want_all := false


# The native library's VistaPatchTracker (version 6), which remembers which patches were
# in reach at the last step and says which have come, changed ring or gone since. Without
# it the search below goes through every patch in reach at every step.
var _tracker: Object = null
var _tracker_looked := 0
var _tracker_fresh := true
var _specs := PackedFloat64Array()


## False to have the field search for the patches in reach itself even where the native
## library's tracker is there (for comparing the two).
var use_tracker := true


func _tracker_get() -> Object:
	if not VistaFast.enabled or not use_tracker:
		return null
	if _tracker == null:
		var now := Time.get_ticks_msec()
		if now < _tracker_looked:
			return null
		_tracker_looked = now + 2000
		_tracker = VistaFast.new_patch_tracker()
		_tracker_fresh = true
	return _tracker


func _key_of(li: int, cx: int, cz: int) -> String:
	var ck := Vector3i(li, cx, cz)
	var key: String = _key_cache.get(ck, "")
	if key == "":
		key = "%d|%d|%d" % [li, cx, cz]
		_key_cache[ck] = key
	return key


## What _want_gather and _want_apply do, with the tracker: only the patches that have
## come into reach, changed ring or left are gone through. (A layer whose grass throws a
## shadow near the camera is reported whole at every step, as its patches switch their
## shadows on and off with the camera's distance.)
func _want_native(tr: Object, c: Vector2, all_now: bool) -> void:
	if _specs.is_empty():
		for li in layers.size():
			var L: Dictionary = layers[li]
			var shadowy := false
			for P in L.parts:
				shadowy = shadowy or float(P.get("shadow_within", 0.0)) > 0.0
			for pi in (L.parts as Array).size():
				var band: Vector2 = L.parts[pi].band
				_specs.append_array([li, pi, float(L.size), float(L.step), band.x, band.y, 1.0 if shadowy else 0.0])
	var fresh := _tracker_fresh
	if fresh:
		tr.reset()
	_tracker_fresh = false
	var hf: float = src.size * 0.5 + float(src.get("reach", 0.0)) + 4.0
	var res: Dictionary = tr.step(_specs, c, hf, MARGIN)
	var changed: PackedInt32Array = res.changed
	var wanted := {}
	for q in range(0, changed.size(), 4):
		var mask := changed[q + 3] & 0xFFFFFFFF
		var arr := []
		var pi := 0
		while mask != 0:
			if mask & 1:
				arr.append(pi)
			mask >>= 1
			pi += 1
		wanted[_key_of(changed[q], changed[q + 1], changed[q + 2])] = arr
	_want_apply(wanted, false)
	if not fresh:
		# (the first step after a fresh start goes through everything on show, as the
		# search below does; after that, only what the tracker says has left)
		var left: PackedInt32Array = res.left
		var gone := []
		for q in range(0, left.size(), 3):
			gone.append(_key_of(left[q], left[q + 1], left[q + 2]))
		_leave_keys = gone
	if all_now:
		_leave_some(INF)
		_apply_some(INF)


func _want(c: Vector2) -> void:
	_tracker_fresh = true
	var wanted := {}
	_want_gather(c, wanted, 0, layers.size())
	_want_apply(wanted)


func _want_gather(c: Vector2, wanted: Dictionary, from: int, to: int) -> void:
	var hf: float = src.size * 0.5 + float(src.get("reach", 0.0)) + 4.0
	for li in range(from, to):
		var L: Dictionary = layers[li]
		var cs: float = L.size
		var sp: float = L.step
		for pi in (L.parts as Array).size():
			var P: Dictionary = L.parts[pi]
			var band: Vector2 = P.band
			var lo := band.x - MARGIN - sp
			var hi := band.y + MARGIN + sp
			var x0 := floori((c.x - hi) / cs)
			var x1 := floori((c.x + hi) / cs)
			var z0 := floori((c.y - hi) / cs)
			var z1 := floori((c.y + hi) / cs)
			for cz in range(z0, z1 + 1):
				for cx in range(x0, x1 + 1):
					var ax := cx * cs
					var az := cz * cs
					# (nothing grows past the map and the reach of its cover beyond)
					if ax > hf or ax + cs < -hf or az > hf or az + cs < -hf:
						continue
					var dmin := maxf(maxf(maxf(ax - c.x, c.x - ax - cs), 0.0), maxf(maxf(az - c.y, c.y - az - cs), 0.0))
					var dmax := maxf(maxf(absf(ax - c.x), absf(ax + cs - c.x)), maxf(absf(az - c.y), absf(az + cs - c.y)))
					if dmin > hi or dmax <= lo:
						continue
					# (a patch's name is made once and looked up after: making the text
					# anew for a few thousand patches at every step was most of this)
					var ck := Vector3i(li, cx, cz)
					var key: String = _key_cache.get(ck, "")
					if key == "":
						key = "%d|%d|%d" % [li, cx, cz]
						_key_cache[ck] = key
					var arr: Variant = wanted.get(key)
					if arr == null:
						wanted[key] = [pi]
					else:
						(arr as Array).append(pi)


func _want_apply(wanted: Dictionary, all_now := true) -> void:
	# patches no longer wanted go; new ones are queued, nearest first
	# (with the whole map kept, only the patches on show are gone through, not all of them)
	_leave_keys = _shown.keys() if keep_all else _chunks.keys()
	_leave_i = 0
	_apply_keys = wanted.keys()
	_apply_set = wanted
	_apply_i = 0
	_apply_front = []
	if all_now:
		_leave_some(INF)
		_apply_some(INF)


var _apply_keys: Array = []
var _apply_set := {}
var _apply_i := 0
var _apply_front: Array = []
var _leave_keys: Array = []
var _leave_i := 0
var _want_from := -1
## How long each step of following the camera may take in one frame (microseconds).
const STEP_USEC := 350


## The first half of acting on which patches are in reach: those no longer wanted go.
## `usec`: how long this may take now (the rest is done at the next call).
func _leave_some(usec: float) -> void:
	var wanted := _apply_set
	var t0 := Time.get_ticks_usec()
	var i := _leave_i
	var cnt := _leave_keys.size()
	while i < cnt:
		var key: String = _leave_keys[i]
		i += 1
		if not wanted.has(key):
			if not _chunks.has(key):
				_shown.erase(key)
				continue
			_free_parts(_chunks[key])
			if keep_all:
				# (its clumps are kept: coming back to it costs no working out)
				_chunks[key]["want"] = []
				_shown.erase(key)
			else:
				_chunks.erase(key)
		if (i & 63) == 0 and Time.get_ticks_usec() - t0 >= usec:
			break
	_leave_i = i
	if i >= cnt:
		_leave_keys = []
		_leave_i = 0


## The second half: the patches now wanted are marked, queued or put on show. `usec` as
## above.
func _apply_some(usec: float) -> void:
	var wanted := _apply_set
	var front := _apply_front
	var t0 := Time.get_ticks_usec()
	var stop := _apply_keys.size()
	for ki in range(_apply_i, _apply_keys.size()):
		if (ki & 31) == 31 and Time.get_ticks_usec() - t0 >= usec:
			stop = ki
			break
		var key: String = _apply_keys[ki]
		if keep_all:
			_shown[key] = true
		var ch: Dictionary = _chunks.get(key, {})
		if ch.is_empty():
			var bits: PackedStringArray = key.split("|")
			var li := int(bits[0])
			_token += 1
			var shadowy := false
			for P in layers[li].parts:
				shadowy = shadowy or float(P.get("shadow_within", 0.0)) > 0.0
			ch = {"key": key, "layer": li, "x": int(bits[1]), "z": int(bits[2]), "size": float(layers[li].size), "shadowy": shadowy,
				"token": _token, "queued": true, "buf": PackedFloat32Array(), "ready": false, "ylo": 0.0, "yhi": 0.0, "parts": {}}
			_chunks[key] = ch
			_queue.append(key)
		var was: Array = ch.get("want", [])
		ch["want"] = wanted[key]
		# (a patch whose parts stay the same is left alone, unless its grass may start or
		# stop throwing a shadow)
		if ch.ready and (was != ch.want or ch.get("shadowy", false)):
			if was != ch.want:
				# (patches coming into reach or changing ring are put on show a few each
				# frame, not all in the frame the camera crosses into them)
				_to_show.append(key)
			else:
				_show_parts(ch)
		elif keep_all and not ch.ready and ch.get("queued", false) and not ch.get("fronted", false):
			ch["fronted"] = true
			front.append(key)
	_apply_i = stop
	if _apply_i < _apply_keys.size():
		return
	_apply_keys = []
	_apply_set = {}
	if keep_all:
		# With the whole map queued the list is long: it is neither sifted nor put in order
		# at every step. The patches now in reach go to its head (a key may then be in it
		# twice: the second is passed over when its turn comes).
		if not front.is_empty():
			front.sort_custom(func(a: String, b: String) -> bool: return _dist(_chunks[a]) < _dist(_chunks[b]))
			_queue = front + _queue
		return
	_queue = _queue.filter(func(k: String) -> bool: return _chunks.has(k) and _chunks[k].get("queued", false))
	# nearest first
	_queue.sort_custom(func(a: String, b: String) -> bool: return _dist(_chunks[a]) < _dist(_chunks[b]))


func _dist(ch: Dictionary) -> float:
	var s: float = ch.size
	return Vector2(ch.x * s + s * 0.5, ch.z * s + s * 0.5).distance_squared_to(_center)


# ---------------------------------------------------------------------------- working out
## Hands the nearest queued patches to worker threads, several to a task.
func _dispatch() -> void:
	while _tasks.size() < _max_running:
		if _queue.size() < 600 and _ahead_i * 3 < _ahead.size():
			_list_ahead(600)
		if _queue.is_empty():
			break
		var jobs := []
		# (up front, the map's own patches take microseconds each in C++: hundreds go to the
		# thread at a time, or the wait for the next frame would be most of the load)
		var batch := BATCH
		if keep_all:
			batch = 600 if core_left > 0 and VistaFast.native() != null else BATCH * 4
		var take := _queue.slice(0, batch)
		_queue = _queue.slice(batch)
		for key: String in take:
			var ch: Dictionary = _chunks.get(key, {})
			if ch.is_empty() or not ch.queued:
				continue
			ch.queued = false
			_running += 1
			jobs.append({"key": key, "token": ch.token, "layer": layers[ch.layer], "x": ch.x, "z": ch.z, "size": ch.size, "src": src})
		if jobs.is_empty():
			break
		_tasks.append(WorkerThreadPool.add_task(_work.bind(jobs), false, "Vista grass"))


func _work(jobs: Array) -> void:
	var nat := VistaFast.native4()
	var i := 0
	while i < jobs.size():
		var job: Dictionary = jobs[i]
		var S: Dictionary = job.src
		var edge0: VistaEdge = S.get("edge")
		if nat and (edge0 == null or edge0.reach <= 0.0 or S.has("edge_data")):
			# (a run of patches of one layer goes to the native library in one call, which
			# reads the layer and the map once for all of them)
			var j := i
			var origins := PackedFloat64Array()
			while j < jobs.size() and is_same(jobs[j].layer, job.layer) and is_same(jobs[j].src, S) and jobs[j].size == job.size:
				origins.append(jobs[j].x * jobs[j].size)
				origins.append(jobs[j].z * jobs[j].size)
				j += 1
			var nz: PackedByteArray = VistaEdge._noise[0] if VistaEdge._noise_w > 0 else PackedByteArray()
			var outs: Array = nat.grass_patches(job.layer, S, origins, job.size, nz, VistaEdge._noise_w, VistaEdge._noise_h)
			_mutex.lock()
			for k in outs.size():
				_results.append([jobs[i + k].key, jobs[i + k].token, outs[k]])
			_mutex.unlock()
			i = j
			continue
		var out := VistaGrassField.patch(job.layer, S, job.x * job.size, job.z * job.size, job.size)
		_mutex.lock()
		_results.append([job.key, job.token, out])
		_mutex.unlock()
		i += 1


# The patches of the whole map still to be listed (see prebuild): layer, x, z for each,
# the map's own first (the first _ahead_core of them). A patch gets its record here, a
# few hundred at a time as the worker threads take them, where all of them used to be
# listed in one go (64,000 records on a 512 m map: a fifth of a second in which the
# loading screen stood still).
var _ahead := PackedInt32Array()
var _ahead_i := 0
var _ahead_core := 0


func _list_ahead(count: int) -> void:
	var total := _ahead.size() / 3
	var stop := mini(_ahead_i + count, total)
	for q in range(_ahead_i, stop):
		var li := _ahead[q * 3]
		var cx := _ahead[q * 3 + 1]
		var cz := _ahead[q * 3 + 2]
		var core := q < _ahead_core
		var key := "%d|%d|%d" % [li, cx, cz]
		var have: Dictionary = _chunks.get(key, {})
		if not have.is_empty():
			# (made meanwhile because the camera wanted it: it counts as one of the map's
			# own all the same)
			if core:
				if have.ready:
					core_left = maxi(core_left - 1, 0)
				else:
					have["core"] = true
			continue
		var L: Dictionary = layers[li]
		_token += 1
		_chunks[key] = {"key": key, "layer": li, "x": cx, "z": cz, "size": float(L.size), "shadowy": _ahead_shadowy[li], "token": _token,
			"queued": true, "buf": PackedFloat32Array(), "ready": false, "ylo": 0.0, "yhi": 0.0, "parts": {}, "want": [], "core": core}
		_queue.append(key)
	_ahead_i = stop
	if _ahead_i >= total:
		_ahead = PackedInt32Array()
		_ahead_i = 0


var _ahead_shadowy: Array = []


## Works out every patch of the whole map now, on `threads` worker threads (one by
## default: the rest of the machine is left to the game that is loading), and keeps them.
## Returns how many patches that is; `pending()` counts down as they are made, and
## `update(center, true)` waits for them all. `budget_mb`: if the clumps of the whole map
## would likely take more memory than this, nothing is prebuilt and false-y 0 is returned
## (the patches are then made as the camera nears them, as before).
func prebuild(threads := 1, budget_mb := 600.0) -> int:
	if layers.is_empty() or src.is_empty():
		return 0
	var hf: float = src.size * 0.5 + float(src.get("reach", 0.0)) + 4.0
	# (a first guess from the lattices alone: one clump is 64 bytes, and about a third of
	# the lattice points of a map grow something)
	# (never more than that third: where the map says how much of its ground is grass, a
	# wood or a desert is guessed at what it grows, with a margin, and not as a meadow)
	var grassy: float = clampf(float(src.get("grass_mean", 0.6)) * 1.3 + 0.03, 0.05, 0.6)
	var guess := 0.0
	for L in layers:
		guess += pow(hf * 2.0 / float(L.step), 2.0) * 64.0 * (grassy if int(L.kind) == 0 else 0.12)
	# (with a play area laid over the map, only its share of the map grows anything)
	var grows: float = float(src.get("grow_share", 1.0))
	if guess * grows / 1048576.0 > budget_mb:
		return 0
	keep_all = true
	_max_running = maxi(threads, 1)
	var made := 0
	var later: Array = []
	var mhf: float = float(src.size) * 0.5
	var all_native := src.has("edge_data") and VistaFast.native() != null
	var tr: Object = _tracker_get() if VistaFast.native8() != null else null
	if tr != null and tr.has_method("list_all"):
		# (the list is made in C++, and a patch gets its record when its turn comes: see
		# _list_ahead)
		var spec := PackedFloat64Array()
		_ahead_shadowy = []
		for L in layers:
			var far_l := 0.0
			var shadowy_l := false
			for P in L.parts:
				far_l = maxf(far_l, float((P.band as Vector2).y))
				shadowy_l = shadowy_l or float(P.get("shadow_within", 0.0)) > 0.0
			spec.append(float(L.size))
			spec.append(float(L.step))
			spec.append(far_l)
			_ahead_shadowy.append(shadowy_l)
		var lists: Array = tr.call("list_all", spec, hf, mhf, MARGIN, all_native)
		if lists.size() == 2:
			var own: PackedInt32Array = lists[0]
			if grows < 0.999:
				own = _grown_only(own)
				lists[1] = _grown_only(lists[1])
			_ahead = own + (lists[1] as PackedInt32Array)
			_ahead_i = 0
			_ahead_core = own.size() / 3
			core_left = _ahead_core
			return _ahead_core
	for li in layers.size():
		var L: Dictionary = layers[li]
		var cs: float = L.size
		var shadowy := false
		for P in L.parts:
			shadowy = shadowy or float(P.get("shadow_within", 0.0)) > 0.0
		# Past the map's edge a layer is only ever shown as far out as its own reach from a
		# camera that stands inside the map, so that is as far as it is made up front (the
		# near rings a few metres, not the whole of the cover beyond: a third of the work).
		var far := 0.0
		for P in L.parts:
			far = maxf(far, float((P.band as Vector2).y))
		var lhf := minf(hf, float(src.size) * 0.5 + far + MARGIN + float(L.step) + cs)
		for cz in range(floori(-lhf / cs), floori(lhf / cs) + 1):
			for cx in range(floori(-lhf / cs), floori(lhf / cs) + 1):
				var key := "%d|%d|%d" % [li, cx, cz]
				if _chunks.has(key):
					continue
				if grows < 0.999 and _all_bare(cs, cx, cz):
					continue
				_token += 1
				# (a patch that reaches past the map's edge is worked out in GDScript with the
				# land beyond, a hundred times slower than the rest: those follow in the
				# background after the map itself, and a loading screen does not wait for them)
				# (with version 3 of the native library they are worked out in C++ as well: then
				# every patch counts, and a loading screen sees the whole of it done)
				var sp: float = L.step
				var core := all_native or (cx * cs - sp >= -mhf and cz * cs - sp >= -mhf and cx * cs + cs + sp * 2.0 <= mhf and cz * cs + cs + sp * 2.0 <= mhf)
				_chunks[key] = {"key": key, "layer": li, "x": cx, "z": cz, "size": cs, "shadowy": shadowy, "token": _token,
					"queued": true, "buf": PackedFloat32Array(), "ready": false, "ylo": 0.0, "yhi": 0.0, "parts": {}, "want": [], "core": core}
				if core:
					_queue.append(key)
					made += 1
				else:
					later.append(key)
	_queue.append_array(later)
	core_left = made
	return made


# Whether nothing can grow anywhere in a patch: every point of the map of cut-away and
# bare ground (the source's "holes") that the patch touches is marked. Such patches are
# never listed up front (a level that is a strip of a large map: most of them).
func _all_bare(cs: float, cx: int, cz: int) -> bool:
	var holes: PackedByteArray = src.get("holes", PackedByteArray())
	var hm: int = src.get("hole_m", 0)
	if hm < 2 or holes.size() != hm * hm:
		return false
	var size: float = src.size
	var step := size / float(hm - 1)
	var x0 := cx * cs
	var z0 := cz * cs
	# (past the map's edge the nearest point of the map stands for the land beyond)
	var i0 := clampi(floori((x0 + size * 0.5) / step) - 1, 0, hm - 1)
	var i1 := clampi(ceili((x0 + cs + size * 0.5) / step) + 1, 0, hm - 1)
	var j0 := clampi(floori((z0 + size * 0.5) / step) - 1, 0, hm - 1)
	var j1 := clampi(ceili((z0 + cs + size * 0.5) / step) + 1, 0, hm - 1)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			if holes[j * hm + i] == 0:
				return false
	return true


# A list of patches (layer, x, z each) without those in which nothing can grow.
func _grown_only(list: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for q in list.size() / 3:
		var li := list[q * 3]
		if _all_bare(float(layers[li].size), list[q * 3 + 1], list[q * 3 + 2]):
			continue
		out.append(li)
		out.append(list[q * 3 + 1])
		out.append(list[q * 3 + 2])
	return out


## How much memory the kept clumps take, in megabytes.
func kept_mb() -> float:
	var b := 0
	for key in _chunks:
		b += (_chunks[key].buf as PackedFloat32Array).size() * 4
	return b / 1048576.0


## Waits for the patches being worked out (before the landscape leaves the scene).
func stop() -> void:
	for t in _tasks:
		VistaJobs.finish(t)
	_tasks.clear()
	_queue.clear()
	_ahead = PackedInt32Array()
	_ahead_i = 0


func _collect(all: bool) -> void:
	# (finished tasks are let go of)
	var still := PackedInt64Array()
	for t in _tasks:
		if WorkerThreadPool.is_task_completed(t):
			WorkerThreadPool.wait_for_task_completion(t)
		else:
			still.append(t)
	_tasks = still
	_mutex.lock()
	var got := _results
	_results = []
	_mutex.unlock()
	var done := 0
	var left: Array = []
	for r in got:
		if done >= PER_FRAME and not all:
			left.append(r)
			continue
		_running -= 1
		var ch: Dictionary = _chunks.get(r[0], {})
		if ch.is_empty() or int(ch.token) != int(r[1]):
			continue
		var out: Dictionary = r[2]
		ch.buf = out.buf
		ch.ylo = out.ylo
		ch.yhi = out.yhi
		if keep_all and not ch.ready and ch.get("core", false):
			core_left = maxi(core_left - 1, 0)
		ch.ready = true
		# (the patch's MultiMeshes are filled again with the new clumps)
		for pi in ch.parts:
			_fill(ch, ch.parts[pi], pi)
		_show_parts(ch)
		# (a patch kept for later with nothing to show yet costs the scene nothing)
		if not (ch.get("want", []) as Array).is_empty() or not keep_all:
			done += 1
	if not left.is_empty():
		_mutex.lock()
		_results = left + _results
		_mutex.unlock()


## Whether the patches take part in the global light (SDFGI). They do, as they always
## have. (The benchmark leaves them out for one of its walks, to measure what they cost
## there: the engine draws whatever stands on the ground the global light newly covers
## into its volumes as the camera moves.)
var in_global_light := true

## How many patches have been put in the scene since the game started (the benchmark's
## report reads how many were made in a frame).
static var stat_made := 0


func _show_parts(ch: Dictionary) -> void:
	var want: Array = ch.get("want", [])
	for pi in ch.parts.keys():
		if not want.has(pi):
			var old: Node = ch.parts[pi]
			if is_instance_valid(old):
				old.queue_free()
			ch.parts.erase(pi)
	var L: Dictionary = layers[ch.layer]
	for pi in want:
		var P: Dictionary = L.parts[pi]
		var mmi: MultiMeshInstance3D = ch.parts.get(pi)
		if mmi == null or not is_instance_valid(mmi):
			stat_made += 1
			mmi = MultiMeshInstance3D.new()
			mmi.name = "%s_%d_%d" % [P.name, ch.x, ch.z]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = P.mesh
			mmi.multimesh = mm
			if not in_global_light:
				mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			mmi.material_override = P.get("material", material)
			for k in P.params:
				mmi.set_instance_shader_parameter(k, P.params[k])
			mmi.set_instance_shader_parameter("ring_band", P.band)
			parent.add_child(mmi)
			ch.parts[pi] = mmi
			_fill(ch, mmi, pi)
		# grass that throws a shadow: only the patches near the camera
		var cast := false
		var within: float = P.get("shadow_within", 0.0)
		if within > 0.0:
			var s: float = ch.size
			var nx := clampf(_center.x, ch.x * s, ch.x * s + s) - _center.x
			var nz := clampf(_center.y, ch.z * s, ch.z * s + s) - _center.y
			cast = nx * nx + nz * nz < within * within
		if P.get("shadow_only", false):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			mmi.visible = cast
		else:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _fill(ch: Dictionary, mmi: MultiMeshInstance3D, pi: int) -> void:
	if not is_instance_valid(mmi):
		return
	var buf: PackedFloat32Array = ch.buf
	var L: Dictionary = layers[ch.layer]
	var P: Dictionary = L.parts[pi]
	# (one of several meshes of a kind: this part holds only the plants that are its own)
	var share: Vector2 = P.get("variant", Vector2(0.0, 1.0))
	if share.y > 1.5:
		buf = _share(buf, int(share.x), int(share.y))
	var mm := mmi.multimesh
	mm.instance_count = 0
	mm.instance_count = buf.size() / 16
	if buf.size() > 0:
		mm.buffer = buf
	var mb: AABB = (P.mesh as Mesh).get_aabb() if P.mesh else AABB()
	var grow: float = P.get("grow", 1.0)
	var s: float = ch.size
	var pad := maxf(absf(mb.position.x), maxf(absf(mb.end.x), maxf(absf(mb.position.z), absf(mb.end.z)))) * grow + float(L.step) * 0.5 + 1.0
	var up := maxf(mb.end.y, 0.0) * grow + 1.0
	var down := maxf(-mb.position.y, 0.0) * grow + 1.5
	mmi.custom_aabb = AABB(Vector3(ch.x * s - pad, ch.ylo - down, ch.z * s - pad), Vector3(s + pad * 2.0, ch.yhi - ch.ylo + up + down, s + pad * 2.0))


## The plants of a patch that take mesh `which` of `count`: each plant's mesh is fixed
## by where it stands, so a plant is the same one from every part and on every visit.
##
## At first every part of a kind held all of the patch's plants and the shader was to
## hide those that were another part's. It did so only until the scans' material took
## the grass material's settings, a second or so into the game: from then on every mesh
## of a kind stood at every spot, three ferns in one another, five stones, four handfuls
## of sticks, each worked out and drawn.
static func _share(buf: PackedFloat32Array, which: int, count: int) -> PackedFloat32Array:
	var nat := VistaFast.native4()
	if nat:
		return nat.share(buf, which, count)
	var out := PackedFloat32Array()
	for k in range(0, buf.size() - 15, 16):
		var v := sin(buf[k + 3] * 12.9898 + buf[k + 11] * 78.233) * 43758.5453
		if mini(int((v - floor(v)) * count), count - 1) == which:
			out.append_array(buf.slice(k, k + 16))
	return out


func _free_parts(ch: Dictionary) -> void:
	for pi in ch.parts:
		var n: Node = ch.parts[pi]
		if is_instance_valid(n):
			n.queue_free()
	ch.parts.clear()


# ---------------------------------------------------------------------------- one patch
static func _hash(x: float, y: float) -> float:
	var v := sin(x * 127.1 + y * 311.7) * 43758.5453
	return v - floor(v)


static func _smooth(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## A bilinear read of an RGBA8 map of m×m at the height map's coordinates for (x, z),
## as the shader reads it (texel centres, clamped at the edge).
static func _rgba(px: PackedByteArray, m: int, u: float, v: float) -> Color:
	var fx := clampf(u * m - 0.5, 0.0, m - 1.0)
	var fz := clampf(v * m - 0.5, 0.0, m - 1.0)
	var i := mini(int(fx), m - 2)
	var j := mini(int(fz), m - 2)
	var tx := fx - i
	var tz := fz - j
	var k00 := (j * m + i) * 4
	var k01 := k00 + 4
	var k10 := k00 + m * 4
	var k11 := k10 + 4
	var w00 := (1.0 - tx) * (1.0 - tz)
	var w01 := tx * (1.0 - tz)
	var w10 := (1.0 - tx) * tz
	var w11 := tx * tz
	return Color(
		(px[k00] * w00 + px[k01] * w01 + px[k10] * w10 + px[k11] * w11) / 255.0,
		(px[k00 + 1] * w00 + px[k01 + 1] * w01 + px[k10 + 1] * w10 + px[k11 + 1] * w11) / 255.0,
		(px[k00 + 2] * w00 + px[k01 + 2] * w01 + px[k10 + 2] * w10 + px[k11 + 2] * w11) / 255.0,
		(px[k00 + 3] * w00 + px[k01 + 3] * w01 + px[k10 + 3] * w10 + px[k11 + 3] * w11) / 255.0)


static func _r8(px: PackedByteArray, m: int, u: float, v: float) -> float:
	var fx := clampf(u * m - 0.5, 0.0, m - 1.0)
	var fz := clampf(v * m - 0.5, 0.0, m - 1.0)
	var i := mini(int(fx), m - 2)
	var j := mini(int(fz), m - 2)
	var tx := fx - i
	var tz := fz - j
	var k := j * m + i
	return lerpf(lerpf(px[k], px[k + 1], tx), lerpf(px[k + m], px[k + m + 1], tx), tz) / 255.0


## The noise picture's top level read at (u, v), wrapping (as textureLod(noise_tex, uv, 0)).
static func _noise(u: float, v: float, ch: int) -> float:
	var w: int = VistaEdge._noise_w
	var hh: int = VistaEdge._noise_h
	if w <= 0:
		return 0.5
	var px: PackedByteArray = VistaEdge._noise[0]
	var fx := u * w - 0.5
	var fz := v * hh - 0.5
	var i := int(floor(fx))
	var j := int(floor(fz))
	var tx := fx - i
	var tz := fz - j
	var i0 := posmod(i, w)
	var i1 := posmod(i + 1, w)
	var j0 := posmod(j, hh) * w
	var j1 := posmod(j + 1, hh) * w
	return lerpf(lerpf(px[(j0 + i0) * 4 + ch], px[(j0 + i1) * 4 + ch], tx),
		lerpf(px[(j1 + i0) * 4 + ch], px[(j1 + i1) * 4 + ch], tx), tz) / 255.0


static func _pack2(a: float, b: float) -> float:
	return floorf(clampf(a, 0.0, 1.0) * 255.0 + 0.5) * 256.0 + floorf(clampf(b, 0.0, 1.0) * 255.0 + 0.5)


## Works out the clumps of one layer in the square patch [x0, x0 + s) × [z0, z0 + s):
## {"buf": 16 floats a clump (a MultiMesh buffer with custom data), "ylo", "yhi"}.
## Exactly the sums the shader did for each clump (grass.gdshader before version 0).
static func patch(L: Dictionary, S: Dictionary, x0: float, z0: float, s: float) -> Dictionary:
	# (in C++ where the native library is loaded: the same clumps, quicker. Until its
	# version 3 that was only the patches whose clumps all lie inside the map, or all of
	# them when nothing is drawn past it; since then the land past the edge too.)
	var nat := VistaFast.native()
	if nat:
		var hf0: float = float(S.size) * 0.5
		var sp0: float = L.step
		var edge0: VistaEdge = S.get("edge")
		var within := x0 - sp0 >= -hf0 and z0 - sp0 >= -hf0 and x0 + s + sp0 * 2.0 <= hf0 and z0 + s + sp0 * 2.0 <= hf0
		if within or edge0 == null or edge0.reach <= 0.0 or S.has("edge_data"):
			var nz: PackedByteArray = VistaEdge._noise[0] if VistaEdge._noise_w > 0 else PackedByteArray()
			return nat.grass_patch(L, S, x0, z0, s, nz, VistaEdge._noise_w, VistaEdge._noise_h)
	var sp: float = L.step
	var salt: Vector2 = L.salt
	var plant := int(L.kind) == 1
	var h: PackedFloat32Array = S.h
	var n: int = S.n
	var size: float = S.size
	var m: int = S.m
	var s0px: PackedByteArray = S.s0
	var s1px: PackedByteArray = S.s1
	var edpx: PackedByteArray = S.ed
	var holes: PackedByteArray = S.get("holes", PackedByteArray())
	var hole_m: int = S.get("hole_m", 0)
	var water: float = S.water
	var density: float = S.density
	var pdens: float = S.plant_density
	var edge: VistaEdge = S.get("edge")
	var hf := size * 0.5
	var e := size / float(n - 1)
	var uvk := float(n - 1) / float(n) / size
	var uvb := 0.5 / float(n)
	var P: Dictionary = L.get("plant", {})
	var w0: Vector4 = P.get("w0", Vector4.ZERO)
	var w1: Vector4 = P.get("w1", Vector4.ZERO)
	var wk: Vector4 = P.get("wk", Vector4.ZERO)
	var sway: float = P.get("sway", 0.0)
	# the most this layer can grow anywhere: points whose roll is above it are left at once
	var most: float = density
	if plant:
		most = (maxf(maxf(w0.x, w0.y), maxf(w0.z, w0.w)) + maxf(maxf(w1.x, w1.y), maxf(w1.z, w1.w)) + wk.x + wk.y + wk.z) * sp * sp * pdens
	var steep_a := 0.55 if sway > 0.05 else 1.0
	var steep_b := 0.85 if sway > 0.05 else 1.6
	var buf := PackedFloat32Array()
	var ylo := INF
	var yhi := -INF
	# (the points of the layer's lattice that lie in the patch: each in one patch only)
	var i0 := int(ceil(x0 / sp))
	var i1 := int(ceil((x0 + s) / sp))
	var j0 := int(ceil(z0 / sp))
	var j1 := int(ceil((z0 + s) / sp))
	for cj in range(j0, j1):
		for ci in range(i0, i1):
			var cx := float(ci)
			var cz := float(cj)
			var h3 := _hash(cx + 41.7 + salt.x, cz + 41.7 + salt.y)
			if h3 >= most:
				continue
			var h1 := _hash(cx + salt.x, cz + salt.y)
			var h2 := _hash(cx + 17.3 + salt.x, cz + 17.3 + salt.y)
			var px := cx * sp + (h1 - 0.5) * sp * 0.95
			var pz := cz * sp + (h2 - 0.5) * sp * 0.95
			var ox := maxf(absf(px) - hf, 0.0)
			var oz := maxf(absf(pz) - hf, 0.0)
			var out_d := sqrt(ox * ox + oz * oz)
			var inside := out_d <= 0.0
			var kept := 1.0
			var spx := px
			var spz := pz
			if not inside:
				if edge == null or edge.reach <= 0.0:
					continue
				kept = edge.keep(px, pz, out_d)
				if kept <= 0.0:
					continue
				var pcx := clampf(px, -hf, hf)
				var pcz := clampf(pz, -hf, hf)
				spx = clampf(2.0 * pcx - px, -hf, hf)
				spz = clampf(2.0 * pcz - pz, -hf, hf)
			var u := (spx + hf) * uvk + uvb
			var v := (spz + hf) * uvk + uvb
			var ed := _rgba(edpx, m, u, v)
			var ground: float
			if inside:
				ground = VistaHeightfield.sample(h, n, size, px, pz)
			else:
				ground = edge.height(px, pz)
				var fade := 1.0 - _smooth(0.0, 16.0, out_d)
				ed.r *= fade
				ed.g *= fade
				kept *= 1.0 if ground >= water + 0.15 else 0.0
				if not edge.rivers.is_empty():
					var rv := edge.river_at(px, pz)
					var line: float = float(rv[2]) + 0.22 * float(edge.rivers[int(rv[3])].depth)
					kept *= _smooth(line + 0.3, line + 2.5, float(rv[0]))
				if kept <= 0.0:
					continue
			var s0 := Color()
			var s1 := Color()
			var on_water := 0.0
			if plant:
				s0 = _rgba(s0px, m, u, v)
				s1 = _rgba(s1px, m, u, v)
				var dens := s0.r * w0.x + s0.g * w0.y + s0.b * w0.z + s0.a * w0.w + s1.r * w1.x + s1.g * w1.y + s1.b * w1.z + s1.a * w1.w \
					+ wk.x * clampf(ed.b / 0.35, 0.0, 1.0) + wk.y * ed.r
				dens *= (1.0 - ed.g) * (1.0 if ground >= water + 0.12 else 0.0)
				dens *= 1.0 - _smooth(0.84, 0.96, ed.r)
				if wk.z > 0.0:
					var depth := water - ground
					if depth > 0.25 and depth < 1.6:
						dens += wk.z * _smooth(0.25, 0.5, depth)
						on_water = 1.0
				var gx := (VistaHeightfield.sample(h, n, size, spx + e, spz) - VistaHeightfield.sample(h, n, size, spx - e, spz)) / (2.0 * e)
				var gz := (VistaHeightfield.sample(h, n, size, spx, spz + e) - VistaHeightfield.sample(h, n, size, spx, spz - e)) / (2.0 * e)
				dens *= 1.0 - _smooth(steep_a, steep_b, sqrt(gx * gx + gz * gz))
				if not (h3 < dens * sp * sp * pdens * kept):
					continue
			else:
				if not (h3 < ed.a * density * kept):
					continue
				s0 = _rgba(s0px, m, u, v)
				s1 = _rgba(s1px, m, u, v)
			if inside and hole_m > 1 and holes.size() == hole_m * hole_m:
				if _r8(holes, hole_m, (px + hf) / size, (pz + hf) / size) > 0.2:
					continue
			# the slope of the ground under the clump: each blade stands on it
			var sx: float
			var sz: float
			if inside:
				sx = (VistaHeightfield.sample(h, n, size, px + e, pz) - VistaHeightfield.sample(h, n, size, px - e, pz)) / (2.0 * e)
				sz = (VistaHeightfield.sample(h, n, size, px, pz + e) - VistaHeightfield.sample(h, n, size, px, pz - e)) / (2.0 * e)
			else:
				sx = (edge.height(px + e, pz) - edge.height(px - e, pz)) / (2.0 * e)
				sz = (edge.height(px, pz + e) - edge.height(px, pz - e)) / (2.0 * e)
			var c3: float
			var c4: float
			if plant:
				c3 = on_water
				c4 = 0.0
			else:
				c3 = _pack2(s0.r, s1.a)
				c4 = _pack2(_noise(px * 0.012, pz * 0.012, 0), _noise(px * 0.05 + 3.1, pz * 0.05 + 3.1, 1))
			buf.append_array([1.0, 0.0, 0.0, px, 0.0, 1.0, 0.0, ground, 0.0, 0.0, 1.0, pz, sx, sz, c3, c4])
			ylo = minf(ylo, ground)
			yhi = maxf(yhi, ground)
	if buf.is_empty():
		ylo = 0.0
		yhi = 0.0
	return {"buf": buf, "ylo": ylo, "yhi": yhi}

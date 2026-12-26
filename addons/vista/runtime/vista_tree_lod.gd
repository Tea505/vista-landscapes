@tool
class_name VistaTreeLod
extends Node3D
## Picks the right mesh for every built-in tree by its own distance from the camera:
## the full close-up mesh within `hi_dist`, the lighter mesh out to `lo_dist`, and
## beyond that only the billboards (chunk MultiMeshes elsewhere, whose shader hides
## them inside `lo_dist`). The trees of each kind and tier are kept in MultiMeshes by
## block of ground (BLOCK or NEAR_BLOCK metres square), refilled on a worker thread whenever the camera
## has moved a few metres. Blocks behind the camera are not drawn, and each of the sun's
## shadow cascades draws only the blocks it covers, instead of every tree in range.
##
## Saved with baked scenes, so it works there too.

## Each: {"kind", "variant", "data": PackedFloat32Array (16 floats a tree), "hi": Mesh, "lo": Mesh,
## and optionally "mid": Mesh, drawn instead of hi past proxy_from}
@export var groups: Array = []
@export var hi_dist := 60.0
@export var lo_dist := 190.0
@export var hi_shadows := true
@export var lo_shadows := false
## With lo_shadows: middle-distance trees further than this throw no shadow. INF: all do.
@export var lo_shadow_dist := INF
## Close-up trees further than this many metres throw their shadows with the lighter
## middle-distance mesh, which has about a sixth of the triangles. Its crown is thinner, so
## its shadow is too: near the camera that shows, further off it does not. INF: never.
@export var proxy_from := 45.0
## Middle-distance trees in blocks further than this are drawn in a lighter mesh again
## (a group's "lo2", where it has one): a third of the leaf cards of the tree it is made
## from, each grown to cover as much, and the lightest trunk. On Ultra every tree on the
## map is a mesh, and those past 150 m (60 pixels tall or less at 1440p) were more than
## a third of the triangles in the picture. 0: never.
@export var lite_from := 0.0
## Metres the camera moves before the trees are sorted again.
@export var step := 5.0
## Trees taken away (dug out): their origins, rounded (see _key).
@export var hidden := {}

const CELL := 64.0       # (a block is a whole number of these: a cell lies in one block)
const BLOCK := 128.0     # middle-distance trees
## Close-up trees are kept in smaller blocks. They all stand within hi_dist of the camera,
## so in blocks of 128 m the camera stood in or beside every one of them and the trees
## behind it were drawn too; a 64 m block behind the camera is left out.
const NEAR_BLOCK := 64.0
## Middle-distance trees further off are kept in larger blocks: BLOCK within FAR_1 metres,
## twice that out to FAR_2, four times beyond. A block is drawn or left out whole, so what
## matters is how wide it looks from the camera, and a far block of 512 m looks no wider
## than a near one of 128 m. On Ultra, where every tree on the map is drawn as a mesh, this
## halves the blocks (each is two draw calls in every pass that sees it) and leaves out
## the same trees behind the camera.
const FAR_1 := 224.0
const FAR_2 := 544.0

var camera_fn: Callable
# per group, each {block: MultiMeshInstance3D}: [close trees, middle trees, close trees past
# proxy_from, the shadow stand-ins of the last two (see _sort), one no longer filled, the
# close trees' shadow stand-ins]
var _tiles: Array = []
var _cells: Array = []          # per group: {Vector2i cell: PackedInt32Array of instance indices}
var _cell_data: Array = []      # per group: {Vector2i cell: the 16 floats of each of those trees, in that order}
var _last := Vector2(INF, INF)
var _task := -1
var _result: Array = []
var _job_pos := Vector2.ZERO
var _dirty := true
# What the sorting thread last asked for, per group and tier: {block: mark of its trees}.
# It compares each new sort with this and hands over only the blocks that differ, so the
# main thread touches those alone. The thread's own while a sort runs; emptied (when none
# runs) whenever what stands may differ from it.
var _sent: Array = []
var _apply_gi := 0
## Whether the trees take part in the global light (SDFGI). They do: the dark under a
## wood comes from them. (The benchmark switches it off for one of its walks, to measure
## what they cost there.)
var in_global_light := true

## How many blocks have been changed or dropped since the game started, over all tree
## nodes (the benchmark's report reads how many changed in a frame).
static var stat_changes := 0
var _jumped := false

## Which of a sort's six sets each kind of block shows (the fourth kind of block is the
## fifth set, and the other way round).
const SET_OF := [0, 1, 2, 4, 3, 5]
## Microseconds a frame for putting a sort's changes in place. A kind of tree is always
## changed whole (a tree that moves from one block to another is never missing or double
## in between); the kinds are spread over the frames this allows.
const APPLY_USEC := 300


func _ready() -> void:
	rebuild()


## Makes the MultiMeshes again from `groups` (after they change).
func rebuild() -> void:
	if _task >= 0:
		VistaJobs.finish(_task)
		_task = -1
	_result = []
	_sent = []
	_apply_gi = 0
	for c in get_children():
		c.queue_free()
	_tiles.clear()
	_cells.clear()
	_cell_data.clear()
	for g in groups:
		_tiles.append([{}, {}, {}, {}, {}, {}])
		var cells := {}
		var cdata := {}
		var data: PackedFloat32Array = g.data
		for i in data.size() / 16:
			var c := Vector2i(floori(data[i * 16 + 3] / CELL), floori(data[i * 16 + 11] / CELL))
			if not cells.has(c):
				cells[c] = PackedInt32Array()
				cdata[c] = PackedFloat32Array()
			cells[c].append(i)
			cdata[c].append_array(data.slice(i * 16, i * 16 + 16))
		_cells.append(cells)
		_cell_data.append(cdata)
	_last = Vector2(INF, INF)
	_dirty = true


## New trees for the same kinds and shapes (the landscape was edited): what stands stays
## standing, and only the blocks whose trees differ are made again (see _apply). False
## when the kinds or their meshes differ; then a new node is needed.
func update_groups(gs: Array) -> bool:
	if gs.size() != groups.size() or gs.size() != _tiles.size():
		return false
	for i in gs.size():
		if gs[i].variant != groups[i].variant or gs[i].hi != groups[i].hi or gs[i].lo != groups[i].lo:
			return false
	if _task >= 0:
		VistaJobs.finish(_task)
		_task = -1
	_result = []
	_sent = []
	_apply_gi = 0
	groups = gs
	_cells.clear()
	_cell_data.clear()
	for g in groups:
		var cells := {}
		var cdata := {}
		var data: PackedFloat32Array = g.data
		for i in data.size() / 16:
			var c := Vector2i(floori(data[i * 16 + 3] / CELL), floori(data[i * 16 + 11] / CELL))
			if not cells.has(c):
				cells[c] = PackedInt32Array()
				cdata[c] = PackedFloat32Array()
			cells[c].append(i)
			cdata[c].append_array(data.slice(i * 16, i * 16 + 16))
		_cells.append(cells)
		_cell_data.append(cdata)
	# (sorted again at once, in the next frame, so nothing is missing in between)
	_last = Vector2(INF, INF)
	_dirty = true
	return true


func _mmi(g: Dictionary, tier: int, lite := false) -> MultiMeshInstance3D:
	var far := tier == 1 or tier == 4
	var shadow_only := tier == 3
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	# (the close-up trees past the nearest few: the in-between mesh, if there is one)
	# (the nearest trees' shadows: the middle-distance mesh unthinned, a tenth of the
	# in-between one's triangles; under the soft shadows the two are not told apart)
	# (a stand-in is one surface where the kind has one made: trunk and leaves in a single
	# draw call, see VistaTrees.species_shadow)
	if tier == 5 and g.has("near_shadow"):
		mm.mesh = g.get("near_shadow_one", g.near_shadow)
	elif shadow_only:
		mm.mesh = g.get("shadow_one", g.lo)
	else:
		mm.mesh = (g.get("lo2", g.lo) if lite else g.lo) if far else (g.get("mid", g.hi) if tier == 2 or tier == 5 else g.hi)
	var mmi := MultiMeshInstance3D.new()
	if not in_global_light:
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.name = String(g.kind) + ["", "_far", "_mid", "_shadow", "_far", "_near_shadow"][tier]
	mmi.multimesh = mm
	mmi.set_meta("kind", g.kind)
	mmi.set_meta("near", tier == 0 or tier == 2)
	mmi.set_meta("lod", true)
	var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# (the nearest trees throw their shadow with the in-between mesh where there is one: in
	# the two or three shadow steps they touch, the full mesh put more triangles into the
	# shadows than every other tree together)
	if tier == 0 and hi_shadows and not g.has("mid") or tier == 4:
		cast = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	elif tier == 3 or tier == 5:
		cast = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	mmi.cast_shadow = cast
	add_child(mmi)
	return mmi


func _camera_local() -> Variant:
	var cam: Camera3D = null
	if camera_fn.is_valid():
		cam = camera_fn.call()
	elif Engine.is_editor_hint():
		var ei = Engine.get_singleton("EditorInterface")
		if ei and ei.get_editor_viewport_3d(0):
			cam = ei.get_editor_viewport_3d(0).get_camera_3d()
	elif is_inside_tree():
		cam = get_viewport().get_camera_3d()
	if cam == null:
		return null
	var lp := global_transform.affine_inverse() * cam.global_position
	return Vector2(lp.x, lp.z)


func _process(_delta: float) -> void:
	if groups.is_empty():
		return
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_apply_gi = 0
		_apply(_jumped)
	elif not _result.is_empty():
		_apply(_jumped)
	if not _result.is_empty():
		# (the last sort is still being put in place: the next one waits for it)
		return
	var p = _camera_local()
	if p == null:
		return
	if not _dirty and (p as Vector2).distance_to(_last) < step:
		return
	var first := _last.x == INF
	# (after a jump, travel or a respawn the trees round the new spot change all at once,
	# not a kind at a time over the next frames)
	_jumped = not first and (p as Vector2).distance_to(_last) > 40.0
	_dirty = false
	_last = p
	_job_pos = p
	_result = []
	if first:
		# the first time right away, so the trees are there in the first frame
		_sort(p, groups, _cells, _cell_data, hidden)
		_apply_gi = 0
		_apply(true)
		return
	_task = WorkerThreadPool.add_task(_sort.bind(p, groups.duplicate(), _cells.duplicate(), _cell_data.duplicate(), hidden.duplicate()), true, "Vista tree LOD")


## The block a cell's middle-distance trees go in: (block x, block z, its size in metres,
## plus one when the block is drawn in the lighter mesh, being past lite_from as a whole).
func _far_block(ci: int, cj: int, far_sz: float, p: Vector2, lite_ok: bool) -> Vector3i:
	var bx := floori(ci * CELL / far_sz)
	var bz := floori(cj * CELL / far_sz)
	var lite := 0
	if lite_ok:
		var nx := clampf(p.x, bx * far_sz, (bx + 1) * far_sz) - p.x
		var nz := clampf(p.y, bz * far_sz, (bz + 1) * far_sz) - p.y
		if nx * nx + nz * nz > lite_from * lite_from:
			lite = 1
	return Vector3i(bx, bz, int(far_sz) + lite)


## Worker: which trees go in the close and middle MultiMeshes.
func _sort(p: Vector2, gs: Array, cells_all: Array, cdata_all: Array, gone: Dictionary) -> void:
	var out := []
	var hi2 := hi_dist * hi_dist
	var lo2 := lo_dist * lo_dist
	var reach := int(ceil(lo_dist / CELL)) + 1
	var pc := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	# (nothing on record: every block is handed over, with the full list of them)
	var full := _sent.size() != gs.size()
	if full:
		_sent = []
		for g in gs:
			_sent.append([{}, {}, {}, {}, {}, {}])
	for gi in gs.size():
		var data: PackedFloat32Array = gs[gi].data
		var cells: Dictionary = cells_all[gi]
		var cdata: Dictionary = cdata_all[gi]
		# The sets: the close trees, the middle ones (all of them), the close ones past
		# proxy_from; then the shadow stand-ins, drawn into the shadows only: (the fifth)
		# the trees past proxy_from and the middle ones within lo_shadow_dist, and (the
		# sixth) the close trees of the kinds that have an in-between mesh. The middle trees
		# that throw a shadow used to be a set of their own (the fourth, no longer filled),
		# drawn for the picture and the shadows both: a middle tree near the camera was in
		# one block and its neighbour past lo_shadow_dist in another, and each block was
		# two draw calls in every shadow split it touched. As stand-ins they are one.
		var tiers := [{}, {}, {}, {}, {}, {}]
		var lite_sh: bool = hi_shadows and (gs[gi] as Dictionary).has("mid")
		var lite_ok: bool = lite_from > 0.0 and (gs[gi] as Dictionary).has("lo2")
		var px2 := proxy_from * proxy_from
		var ls2 := lo_shadow_dist * lo_shadow_dist if lo_shadows else -1.0
		var whole := gone.is_empty()
		# (the cells that hold trees of this kind, not every cell in reach: most are empty)
		for c: Vector2i in cells:
			var ci := c.x
			var cj := c.y
			if absi(ci - pc.x) > reach or absi(cj - pc.y) > reach:
				continue
			# nearest point of the cell
			var nx := clampf(p.x, ci * CELL, (ci + 1) * CELL) - p.x
			var nz := clampf(p.y, cj * CELL, (cj + 1) * CELL) - p.y
			var near2 := nx * nx + nz * nz
			if near2 > lo2:
				continue
			# (the size of the block this cell's middle-distance trees go in: see FAR_1)
			var far_sz := BLOCK if near2 < FAR_1 * FAR_1 else (BLOCK * 2.0 if near2 < FAR_2 * FAR_2 else BLOCK * 4.0)
			if whole:
				# Most cells lie wholly in one band of distance: all their trees go
				# the same way, in one piece, with no test of each.
				var fx := maxf(absf(ci * CELL - p.x), absf((ci + 1) * CELL - p.x))
				var fz := maxf(absf(cj * CELL - p.y), absf((cj + 1) * CELL - p.y))
				var far2 := fx * fx + fz * fz
				if far2 < lo2:
					var ta := (0 if near2 < px2 else 2) if near2 < hi2 else 1
					var tb := (0 if far2 < px2 else 2) if far2 < hi2 else 1
					# (and whether they throw their shadow with a stand-in: see below)
					var sa: bool = (near2 < ls2) if ta == 1 else (hi_shadows if ta == 2 else lite_sh)
					var sb: bool = (far2 < ls2) if tb == 1 else (hi_shadows if tb == 2 else lite_sh)
					if ta == tb and sa == sb:
						var all: Dictionary = tiers[ta]
						var asz := NEAR_BLOCK if ta == 0 or ta == 2 else BLOCK
						var ak: Variant = Vector2i(floori(ci * CELL / asz), floori(cj * CELL / asz))
						if ta == 1:
							ak = _far_block(ci, cj, far_sz, p, lite_ok)
						if not all.has(ak):
							all[ak] = PackedFloat32Array()
						all[ak].append_array(cdata[c])
						if sa:
							var st: Dictionary = tiers[5 if ta == 0 else 4]
							var sk := Vector2i(floori(ci * CELL / BLOCK), floori(cj * CELL / BLOCK))
							if not st.has(sk):
								st[sk] = PackedFloat32Array()
							st[sk].append_array(cdata[c])
						continue
			for i in (cells[c] as PackedInt32Array):
				var k := i * 16
				var dx := data[k + 3] - p.x
				var dz := data[k + 11] - p.y
				var d2 := dx * dx + dz * dz
				if d2 >= lo2:
					continue
				if not gone.is_empty() and gone.has(_key(data[k + 3], data[k + 7], data[k + 11])):
					continue
				var ti := (0 if d2 < px2 else 2) if d2 < hi2 else 1
				var blocks: Dictionary = tiers[ti]
				var bsz := NEAR_BLOCK if ti == 0 or ti == 2 else BLOCK
				var bk: Variant = Vector2i(floori(data[k + 3] / bsz), floori(data[k + 11] / bsz))
				if ti == 1:
					bk = _far_block(ci, cj, far_sz, p, lite_ok)
				if not blocks.has(bk):
					blocks[bk] = PackedFloat32Array()
				blocks[bk].append_array(data.slice(k, k + 16))
				if (d2 < ls2) if ti == 1 else (hi_shadows if ti == 2 else lite_sh):
					var st: Dictionary = tiers[5 if ti == 0 else 4]
					var sk := Vector2i(floori(data[k + 3] / BLOCK), floori(data[k + 11] / BLOCK))
					if not st.has(sk):
						st[sk] = PackedFloat32Array()
					st[sk].append_array(data.slice(k, k + 16))
		# what differs from the last sort (marks are worked out here, off the main thread)
		var sets := []
		var drops := []
		var keys := []
		var sent: Array = _sent[gi]
		for t in 6:
			var want: Dictionary = tiers[SET_OF[t]]
			var was: Dictionary = sent[t]
			var now := {}
			for bk in want:
				var buf: PackedFloat32Array = want[bk]
				var mark := hash(buf)
				now[bk] = mark
				if full or was.get(bk) != mark:
					sets.append([t, bk, buf, mark])
			for bk in was:
				if not want.has(bk):
					drops.append([t, bk])
			sent[t] = now
			if full:
				keys.append(now)
		out.append({"set": sets, "drop": drops, "keys": keys})
	_result = out


## Puts a sort's changes in place, a kind of tree at a time, for APPLY_USEC a frame
## (all at once with `all`). _result is emptied when everything is in place.
func _apply(all := false) -> void:
	if _result.size() != _tiles.size():
		_dirty = true
		_result = []
		_sent = []
		_apply_gi = 0
		return
	var t0 := Time.get_ticks_usec()
	while _apply_gi < _result.size():
		var gi := _apply_gi
		_apply_gi += 1
		var ch: Dictionary = _result[gi]
		var sets: Array = ch.set
		var drops: Array = ch.drop
		var keys: Array = ch.keys
		if sets.is_empty() and drops.is_empty() and keys.is_empty():
			continue
		stat_changes += sets.size() + drops.size()
		var tiles: Array = _tiles[gi]
		for d in drops:
			var had: Dictionary = tiles[d[0]]
			if had.has(d[1]):
				if is_instance_valid(had[d[1]]):
					(had[d[1]] as Node).queue_free()
				had.erase(d[1])
		for t in keys.size():
			# (a full list came: whatever stands that is not on it goes)
			var have_all: Dictionary = tiles[t]
			var listed: Dictionary = keys[t]
			for bk in have_all.keys():
				if not listed.has(bk):
					if is_instance_valid(have_all[bk]):
						(have_all[bk] as Node).queue_free()
					have_all.erase(bk)
		for e in sets:
			var tier: int = e[0]
			var have: Dictionary = tiles[tier]
			var buf: PackedFloat32Array = e[2]
			var mmi: MultiMeshInstance3D = have.get(e[1])
			if mmi == null or not is_instance_valid(mmi):
				mmi = _mmi(groups[gi], tier, e[1] is Vector3i and ((e[1] as Vector3i).z & 1) == 1)
				have[e[1]] = mmi
			# a block whose trees have not changed is left as it is
			elif mmi.get_meta("mark", 0) == e[3] and mmi.multimesh.instance_count == buf.size() / 16:
				continue
			var mm := mmi.multimesh
			mm.instance_count = 0
			mm.instance_count = buf.size() / 16
			mm.buffer = buf
			mmi.set_meta("data", buf)
			mmi.set_meta("mark", e[3])
		if not all and Time.get_ticks_usec() - t0 > APPLY_USEC:
			return
	_result = []
	_apply_gi = 0


static func _key(x: float, y: float, z: float) -> Vector3i:
	return Vector3i(roundi(x * 10.0), roundi(y * 10.0), roundi(z * 10.0))


## Takes away the tree of this kind standing at `origin`. Returns what
## VistaHarvest.fell needs, or {}.
func hide_at(kind: String, origin: Vector3) -> Dictionary:
	for gi in groups.size():
		var g: Dictionary = groups[gi]
		if g.kind != kind:
			continue
		var data: PackedFloat32Array = g.data
		for k in range(0, data.size(), 16):
			if absf(data[k + 3] - origin.x) < 0.05 and absf(data[k + 11] - origin.z) < 0.05 and absf(data[k + 7] - origin.y) < 0.05:
				hidden[_key(data[k + 3], data[k + 7], data[k + 11])] = true
				_dirty = true
				var b := Basis(Vector3(data[k], data[k + 4], data[k + 8]), Vector3(data[k + 1], data[k + 5], data[k + 9]), Vector3(data[k + 2], data[k + 6], data[k + 10]))
				return {"mesh": g.hi, "material": null, "xform": Transform3D(b, origin),
					"custom": Color(data[k + 12], data[k + 13], data[k + 14], data[k + 15])}
	return {}


## Takes away trees within `r` of `p2` whose foot is no longer on the ground (dug
## out). `ground` gives the ground height at (x, z). Returns their origins.
func hide_near(p2: Vector2, r: float, ground: Callable) -> Array:
	var gone := []
	for g in groups:
		var data: PackedFloat32Array = g.data
		for k in range(0, data.size(), 16):
			var dx := data[k + 3] - p2.x
			var dz := data[k + 11] - p2.y
			if dx * dx + dz * dz > r * r:
				continue
			var y := data[k + 7]
			var gy: float = ground.call(data[k + 3], data[k + 11])
			if y > gy + 0.15 or y < gy - 1.5:
				hidden[_key(data[k + 3], y, data[k + 11])] = true
				gone.append(Vector3(data[k + 3], y, data[k + 11]))
	if not gone.is_empty():
		_dirty = true
	return gone


func _exit_tree() -> void:
	if _task >= 0:
		VistaJobs.finish(_task)
		_task = -1

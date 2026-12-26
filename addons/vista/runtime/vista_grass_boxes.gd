class_name VistaGrassBoxes
extends RefCounted
## Keeps the boxes of the grass and plant tiles as tall as the land under each tile
## needs, and no taller.
##
## The grass is a lattice that travels with the camera, cut into tiles so that the tiles
## behind and beside the view are not drawn. A tile is left out when its box is outside
## the view, and the box has to hold every blade in the tile, at whatever height the land
## puts it. A box tall enough for any land (they used to be 4 km) is never outside the
## view once the camera tilts, so here the land round the camera is measured instead,
## along rays from the camera every few metres walked, and each tile's box is fitted to
## the lowest and highest ground the rays found under it. Flat land gets boxes a few
## metres tall, and a tile on a cliff gets the cliff.

## Metres between two samples along a ray.
const STEP := 6.0
## Rays the land is measured along.
const RAYS := 16
## A box holds its tile's land for this much travel of the camera...
const MOVE := 4.0
## ...and the boxes are fitted again after this much, a few tiles a frame.
const REFIT := 2.5
## Frames one fitting is spread over.
const SPREAD := 4
## In the editor the boxes are also fitted this often (frames), for land being sculpted.
const EVERY := 40
## Height of a box that is never fitted (and of every box before its first fitting).
const ANY := 2000.0

## Fit the boxes again every [constant EVERY] frames even when the camera has not moved.
var periodic := false

var _tiles: Array = []
var _steps := 0
var _at := Vector2(INF, INF)
var _was := Vector2(INF, INF)
var _next := -1
var _age := 0
var _lo := PackedFloat32Array()
var _hi := PackedFloat32Array()


## Lists the tiles under the grass node (call again whenever the grass is rebuilt).
## [param tallest] is the most the grass shader can stretch a blade (it follows the
## recipe's grass height).
func setup(grass: Node3D, tallest: float = 2.0) -> void:
	_tiles.clear()
	_at = Vector2(INF, INF)
	_next = -1
	if grass == null:
		return
	var reach := 0.0
	var found := []
	for c in grass.get_children(true):
		var mmi := c as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var b := mmi.custom_aabb
		if b.size.x <= 0.0 or b.size.z <= 0.0:
			continue
		# (before its first fitting, a box holds any land at all)
		mmi.custom_aabb = AABB(Vector3(b.position.x, -ANY, b.position.z), Vector3(b.size.x, ANY * 2.0, b.size.z))
		# A box the camera stands in is on screen whichever way the camera looks: there
		# is nothing to gain from fitting it.
		if b.position.x < 0.0 and b.end.x > 0.0 and b.position.z < 0.0 and b.end.z > 0.0:
			continue
		reach = maxf(reach, maxf(maxf(absf(b.position.x), absf(b.end.x)), maxf(absf(b.position.z), absf(b.end.z))))
		found.append(mmi)
	_steps = int(ceil((reach + MOVE) / STEP)) + 1
	_lo.resize(RAYS * (_steps + 1))
	_hi.resize(RAYS * (_steps + 1))
	for mmi: MultiMeshInstance3D in found:
		var b := mmi.custom_aabb
		# (how far a plant of this tile stands above and below the ground it grows on)
		var mb := mmi.multimesh.mesh.get_aabb()
		var above := maxf(mb.end.y, 0.0) * maxf(tallest, 1.3) + 1.0
		var below := maxf(-mb.position.y, 0.0) * maxf(tallest, 1.3) + 1.0
		_tiles.append([mmi, b.position.x, b.position.z, b.size.x, b.size.z, above, below, _samples_under(b), INF, -INF])


## Fits the boxes again on the next frame (call when the land has changed shape).
func touch() -> void:
	_age = EVERY * 1000


## Which of the rays' samples lie under a tile (or beside it, within the travel the
## boxes are padded for and half the gap to the next ray).
func _samples_under(b: AABB) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x0 := b.position.x - MOVE
	var x1 := b.end.x + MOVE
	var z0 := b.position.z - MOVE
	var z1 := b.end.z + MOVE
	for r in RAYS:
		var a := TAU * float(r) / float(RAYS)
		var dx := cos(a)
		var dz := sin(a)
		for i in range(_steps + 1):
			var d := STEP * float(i)
			# (a sample stands for the ground half-way to its neighbours, along and across)
			var pad := maxf(STEP * 0.5, d * PI / float(RAYS)) + 0.5
			var x := dx * d
			var z := dz * d
			if x > x0 - pad and x < x1 + pad and z > z0 - pad and z < z1 + pad:
				out.append(r * (_steps + 1) + i)
	if out.is_empty():
		# (cannot happen with the tiles Vista makes; if it does, the box takes every sample)
		for s in RAYS * (_steps + 1):
			out.append(s)
	return out


## Call every frame with the grass node's position (in the landscape's own space) and the
## land's heights. Does nothing most frames.
func update(pos: Vector3, heights: PackedFloat32Array, n: int, size: float) -> void:
	if _tiles.is_empty() or heights.is_empty():
		return
	_age += 1
	var p := Vector2(pos.x, pos.z)
	var gone := maxf(absf(p.x - _at.x), absf(p.y - _at.y))
	# (a camera moving this fast would leave the boxes it has before a spread-out fitting
	# is done: for it, a fitting is done in one frame)
	var fast := maxf(absf(p.x - _was.x), absf(p.y - _was.y)) * float(SPREAD) > MOVE - REFIT
	_was = p
	if _next < 0:
		if gone < REFIT and not (_age >= EVERY and (periodic or _age >= EVERY * 1000)):
			return
		_measure(p, heights, n, size)
		_next = 0
		# (the first fitting, and one after a jump, is done at once)
		if gone > MOVE or fast:
			_fit(_tiles.size())
			return
	elif gone > MOVE - REFIT:
		# (the camera has outrun a fitting that was under way: start again, all at once)
		_measure(p, heights, n, size)
		_next = 0
		_fit(_tiles.size())
		return
	_fit(_tiles.size() / SPREAD + 1)


## The ground along each ray. Each sample also takes in the ground a step either side of
## it along the ray, so nothing between two samples is missed.
func _measure(p: Vector2, heights: PackedFloat32Array, n: int, size: float) -> void:
	_at = p
	_age = 0
	var k := 0
	for r in RAYS:
		var a := TAU * float(r) / float(RAYS)
		var dx := cos(a) * STEP
		var dz := sin(a) * STEP
		var before := VistaHeightfield.sample(heights, n, size, p.x, p.y)
		for i in range(_steps + 1):
			var h := VistaHeightfield.sample(heights, n, size, p.x + dx * i, p.y + dz * i)
			_lo[k] = minf(h, before)
			_hi[k] = maxf(h, before)
			if i > 0:
				_lo[k - 1] = minf(_lo[k - 1], h)
				_hi[k - 1] = maxf(_hi[k - 1], h)
			before = h
			k += 1


## Fits the boxes of the next [param count] tiles to what was measured.
func _fit(count: int) -> void:
	var last := mini(_next + count, _tiles.size())
	for ti in range(_next, last):
		var t: Array = _tiles[ti]
		var lo := INF
		var hi := -INF
		for s: int in t[7]:
			if _lo[s] < lo:
				lo = _lo[s]
			if _hi[s] > hi:
				hi = _hi[s]
		# (a quarter of the rise again, for ground that lies between two rays)
		var slack := (hi - lo) * 0.25 + 0.5
		lo -= slack + float(t[6])
		hi += slack + float(t[5])
		var cur_lo: float = t[8]
		var cur_hi: float = t[9]
		if lo < cur_lo or hi > cur_hi or (cur_hi - cur_lo) > (hi - lo) * 1.3 + 2.0:
			lo -= 0.5
			hi += 0.5
			t[8] = lo
			t[9] = hi
			(t[0] as MultiMeshInstance3D).custom_aabb = AABB(Vector3(t[1], lo, t[2]), Vector3(t[3], hi - lo, t[4]))
	_next = last if last < _tiles.size() else -1

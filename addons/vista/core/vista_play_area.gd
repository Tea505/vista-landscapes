@tool
class_name VistaPlayArea
extends RefCounted
## The playable part of a map: a level laid over the land. The map stays the square it
## is; the play area is any shape inside it, kept as a mask of cells (the recipe's
## `play_area`, one byte a cell, `play_area_res` cells a side). From the mask comes the
## distance to the area's edge at every cell (positive inside), and from that:
##
## - walls along the edge that keep the player in (see `outline`, VistaLandscape puts them
##   with the collision),
## - grass, small plants, bushes, rocks and deadwood only in the area and a margin beyond
##   it, trees a good way further (`play_area_margin`, `play_area_trees`), so a level that
##   is a strip of a large map costs what the strip costs,
## - `depth()` and `inward()` for a game's own use (keeping enemies in, placing pickups).
##
## A recipe without a mask has no play area and the whole map is played, as before.

var res := 0
## The map's width in metres, and a cell's.
var size := 0.0
var cell := 0.0
## Metres to the edge of the area at each cell's middle: positive inside, negative outside.
var dist := PackedFloat32Array()
## The square round the inside, in the landscape's own x and z.
var bounds := Rect2()
## Share of the map's cells that are inside.
var share := 0.0


## The play area of a recipe (a VistaRecipe or its snapshot), or null when it has none.
static func of(r: Variant) -> VistaPlayArea:
	var n := int(r.get("play_area_res"))
	var data: PackedByteArray = r.get("play_area")
	if n < 2 or data.is_empty():
		return null
	var mask := data.decompress(n * n, FileAccess.COMPRESSION_ZSTD)
	if mask.size() != n * n:
		return null
	return from_mask(mask, n, float(r.get("map_size")))


## From a mask of res x res cells over a map `map_size` metres wide (not 0 = inside).
static func from_mask(mask: PackedByteArray, n: int, map_size: float) -> VistaPlayArea:
	var a := VistaPlayArea.new()
	a.res = n
	a.size = map_size
	a.cell = map_size / float(n)
	var outside := PackedByteArray()
	outside.resize(n * n)
	var count := 0
	for k in n * n:
		outside[k] = 0 if mask[k] != 0 else 1
		count += 1 if mask[k] != 0 else 0
	a.share = float(count) / float(n * n)
	# (a cell is `cell` across, so the edge lies half a cell from the middle of the last
	# cell inside and of the first one outside)
	var d_in := VistaMasks.distance_field(outside, n, a.cell)
	var d_out := VistaMasks.distance_field(mask, n, a.cell)
	a.dist.resize(n * n)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for k in n * n:
		if mask[k] != 0:
			a.dist[k] = minf(d_in[k], map_size) - a.cell * 0.5
			var p := Vector2((k % n + 0.5) * a.cell - map_size * 0.5, (k / n + 0.5) * a.cell - map_size * 0.5)
			lo = lo.min(p - Vector2(a.cell, a.cell) * 0.5)
			hi = hi.max(p + Vector2(a.cell, a.cell) * 0.5)
		else:
			a.dist[k] = -(minf(d_out[k], map_size) - a.cell * 0.5)
	a.bounds = Rect2(lo, hi - lo) if count > 0 else Rect2()
	return a


## A mask from a picture: white (or opaque, in a picture with transparency) is inside.
## The picture is read as covering the whole map, north (-z) at the top.
static func mask_from_image(img: Image, n: int) -> PackedByteArray:
	var im := img.duplicate() as Image
	if im.is_compressed():
		im.decompress()
	if im.get_width() != n or im.get_height() != n:
		im.resize(n, n, Image.INTERPOLATE_NEAREST)
	var alpha := im.detect_alpha() != Image.ALPHA_NONE
	var mask := PackedByteArray()
	mask.resize(n * n)
	for j in n:
		for i in n:
			var c := im.get_pixel(i, j)
			mask[j * n + i] = 255 if (c.a > 0.5 if alpha else c.r > 0.5) else 0
	return mask


## The mask as the recipe stores it.
static func pack(mask: PackedByteArray) -> PackedByteArray:
	return mask.compress(FileAccess.COMPRESSION_ZSTD)


## Metres from the edge at a point of the landscape (its own x and z): positive inside the
## area, negative outside. Past the map's edge it carries on from the nearest cell.
func depth(x: float, z: float) -> float:
	var fx := (x + size * 0.5) / cell - 0.5
	var fz := (z + size * 0.5) / cell - 0.5
	var i := clampi(floori(fx), 0, res - 2)
	var j := clampi(floori(fz), 0, res - 2)
	var tx := clampf(fx - i, 0.0, 1.0)
	var tz := clampf(fz - j, 0.0, 1.0)
	var k := j * res + i
	return lerpf(lerpf(dist[k], dist[k + 1], tx), lerpf(dist[k + res], dist[k + res + 1], tx), tz)


## Inside the area, or within `margin` metres of it.
func near(x: float, z: float, margin := 0.0) -> bool:
	return depth(x, z) > -margin


## Which way is further in, on the ground (a unit vector; zero where it cannot be told).
func inward(x: float, z: float) -> Vector2:
	var g := Vector2(depth(x + cell, z) - depth(x - cell, z), depth(x, z + cell) - depth(x, z - cell))
	return g.normalized() if g.length() > 0.0001 else Vector2.ZERO


## The point furthest from the edge within `radius` of `around` (for a start or a camp).
func deepest(around: Vector2, radius: float) -> Vector2:
	var best := around
	var best_d := -INF
	for j in res:
		for i in res:
			var d := dist[j * res + i]
			if d <= best_d:
				continue
			var p := Vector2((i + 0.5) * cell - size * 0.5, (j + 0.5) * cell - size * 0.5)
			if p.distance_to(around) <= radius:
				best_d = d
				best = p
	return best


## The edge of the area as line pieces: two points a piece (x, z). Cut where the distance
## crosses nought, so a mask of square cells gives slanted runs and not a staircase.
func outline() -> PackedVector2Array:
	var out := PackedVector2Array()
	var half := size * 0.5
	# (one ring of cells past the mask counts as outside, so an area that touches the
	# map's edge is closed there)
	for j in range(-1, res):
		for i in range(-1, res):
			var d00 := _d(i, j)
			var d10 := _d(i + 1, j)
			var d01 := _d(i, j + 1)
			var d11 := _d(i + 1, j + 1)
			var code := (1 if d00 > 0.0 else 0) | (2 if d10 > 0.0 else 0) | (4 if d11 > 0.0 else 0) | (8 if d01 > 0.0 else 0)
			if code == 0 or code == 15:
				continue
			var x0 := (i + 0.5) * cell - half
			var z0 := (j + 0.5) * cell - half
			# where the edge crosses each side of this square of four cell middles
			var top := Vector2(x0 + cell * _cross(d00, d10), z0)
			var right := Vector2(x0 + cell, z0 + cell * _cross(d10, d11))
			var bottom := Vector2(x0 + cell * _cross(d01, d11), z0 + cell)
			var left := Vector2(x0, z0 + cell * _cross(d00, d01))
			match code:
				1: out.append_array([left, top])
				2: out.append_array([top, right])
				3: out.append_array([left, right])
				4: out.append_array([right, bottom])
				5: out.append_array([left, top, right, bottom])
				6: out.append_array([top, bottom])
				7: out.append_array([left, bottom])
				8: out.append_array([bottom, left])
				9: out.append_array([bottom, top])
				10: out.append_array([top, right, bottom, left])
				11: out.append_array([bottom, right])
				12: out.append_array([right, left])
				13: out.append_array([right, top])
				14: out.append_array([top, left])
	return out


func _d(i: int, j: int) -> float:
	if i < 0 or j < 0 or i >= res or j >= res:
		return -cell * 0.5
	return dist[j * res + i]


static func _cross(a: float, b: float) -> float:
	var den := a - b
	return clampf(a / den, 0.0, 1.0) if absf(den) > 0.000001 else 0.5


## Where nothing of a kind is put: one byte for each of m x m points across the map (the
## first at its west and north edge, the last at its east and south, as the landscape's
## other maps are laid), 255 further than `margin` metres outside the area.
func beyond(m: int, margin: float) -> PackedByteArray:
	var nat := VistaFast.native9()
	if nat != null:
		return nat.call("area_beyond", dist, res, size, m, margin)
	var out := PackedByteArray()
	out.resize(m * m)
	var step := size / float(m - 1)
	# (a block of points at a time: the distance changes by no more than a metre a metre,
	# so a block whose middle is far enough either side of the line is all in or all out,
	# and only the blocks the line runs through are looked at point by point)
	var block := 16
	var reach := step * block * 0.7072 + cell
	for bj in range(0, m, block):
		var j1 := mini(bj + block, m)
		for bi in range(0, m, block):
			var i1 := mini(bi + block, m)
			var d := depth((bi + (i1 - bi - 1) * 0.5) * step - size * 0.5, (bj + (j1 - bj - 1) * 0.5) * step - size * 0.5)
			if d > -margin + reach:
				continue
			if d < -margin - reach:
				for j in range(bj, j1):
					for i in range(bi, i1):
						out[j * m + i] = 255
				continue
			for j in range(bj, j1):
				var z := j * step - size * 0.5
				for i in range(bi, i1):
					if depth(i * step - size * 0.5, z) < -margin:
						out[j * m + i] = 255
	return out


## Kinds of scattered things that count as trees (they carry on further past the edge).
const TREE_KINDS := ["conifer", "broadleaf", "snag"]


## Takes out of a scatter (see VistaScatter.compute) what stands further outside the area
## than its margin (`tree_margin` for trees, `margin` for the rest) and what stands on a
## pad that is kept clear. `area` may be null (pads only).
static func thin(sct: Dictionary, area: VistaPlayArea, margin: float, tree_margin: float, pads: Array, map_size: float = 0.0) -> void:
	# (things are kept in blocks of the map: a block far enough either side of the line is
	# kept or dropped whole, without looking at what stands in it)
	var chunk := VistaRecipe.chunk_size_for(map_size) if map_size > 0.0 else 0.0
	var reach := chunk * 0.7072 + (area.cell if area != null else 0.0)
	var pad_reach := 0.0
	for pd in pads:
		pad_reach = maxf(pad_reach, float(pd[1]) + float(pd[2]))
	# (the library goes through a block's things in one call: the pads that clear, as
	# plain numbers, and the area's distances)
	var nat := VistaFast.native9()
	var pad_nums := PackedFloat64Array()
	if nat != null:
		for pd in pads:
			if bool(pd[4]):
				var pc0: Vector3 = pd[0]
				pad_nums.append(pc0.x)
				pad_nums.append(pc0.z)
				pad_nums.append(float(pd[1]) + float(pd[2]) * 0.5)
	var no_dist := PackedFloat32Array()
	for kind in sct.keys():
		var per: Variant = sct[kind]
		if not (per is Dictionary):
			continue
		var lim := tree_margin if kind in TREE_KINDS else margin
		for key in (per as Dictionary).keys():
			var arr: PackedFloat32Array = per[key]
			if chunk > 0.0 and area != null and key is Vector2i:
				var mid := Vector2(((key as Vector2i).x + 0.5) * chunk - map_size * 0.5, ((key as Vector2i).y + 0.5) * chunk - map_size * 0.5)
				var dm := area.depth(mid.x, mid.y)
				if dm < -lim - reach:
					(per as Dictionary).erase(key)
					continue
				if dm > -lim + reach:
					var clear := true
					for pd in pads:
						var pc: Vector3 = pd[0]
						if absf(pc.x - mid.x) < chunk * 0.5 + pad_reach and absf(pc.z - mid.y) < chunk * 0.5 + pad_reach:
							clear = false
							break
					if clear:
						continue
			if nat != null:
				var left: PackedFloat32Array = nat.call("area_thin", arr, area.dist if area != null else no_dist, area.res if area != null else 0,
					area.size if area != null else 1.0, lim, pad_nums)
				if left.size() == arr.size():
					continue
				if left.is_empty():
					(per as Dictionary).erase(key)
				else:
					per[key] = left
				continue
			var count := arr.size() / 16
			var drop := PackedByteArray()
			drop.resize(count)
			var gone := 0
			for q in count:
				var x := arr[q * 16 + 3]
				var z := arr[q * 16 + 11]
				if (area != null and area.depth(x, z) < -lim) or VistaGroundPad.clears(pads, x, z):
					drop[q] = 1
					gone += 1
			if gone == 0:
				continue
			if gone == count:
				(per as Dictionary).erase(key)
				continue
			var out := PackedFloat32Array()
			out.resize((count - gone) * 16)
			var w := 0
			for q in count:
				if drop[q] == 0:
					for f in 16:
						out[w + f] = arr[q * 16 + f]
					w += 16
			per[key] = out
	if sct.has("trees_pos"):
		var left := []
		for t in sct["trees_pos"]:
			var p: Vector3 = t
			if (area != null and area.depth(p.x, p.z) < -tree_margin) or VistaGroundPad.clears(pads, p.x, p.z):
				continue
			left.append(p)
		sct["trees_pos"] = left


## Points a side of the map that says where nothing small grows: about 4 m apart on the
## largest maps, a metre on the small ones.
static func bare_res(map_size: float) -> int:
	return 1025 if map_size >= 1024.0 else 513


## Where grass and small plants are left out: 255 further than `margin` outside the area
## and on the pads kept clear, for each of m x m points across the map.
static func bare(area: VistaPlayArea, margin: float, pads: Array, map_size: float, m: int) -> PackedByteArray:
	var out := PackedByteArray()
	if area != null:
		out = area.beyond(m, margin)
	else:
		out.resize(m * m)
	var step := map_size / float(m - 1)
	for pd in pads:
		if not bool(pd[4]):
			continue
		var c: Vector3 = pd[0]
		var lim: float = float(pd[1]) + float(pd[2]) * 0.5
		var i0 := maxi(floori((c.x - lim + map_size * 0.5) / step), 0)
		var i1 := mini(ceili((c.x + lim + map_size * 0.5) / step), m - 1)
		var j0 := maxi(floori((c.z - lim + map_size * 0.5) / step), 0)
		var j1 := mini(ceili((c.z + lim + map_size * 0.5) / step), m - 1)
		for j in range(j0, j1 + 1):
			var dz := j * step - map_size * 0.5 - c.z
			for i in range(i0, i1 + 1):
				var dx := i * step - map_size * 0.5 - c.x
				if dx * dx + dz * dz < lim * lim:
					out[j * m + i] = 255
	return out

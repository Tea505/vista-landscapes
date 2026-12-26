@tool
class_name VistaEdge
extends RefCounted
## The land past the map's edge, worked out on the CPU. The map stays a square and nothing
## in it changes; this is what stands beyond it so that no line shows where it stops.
##
## The ground out there is drawn by the shaders (shaders/land_edge.gdshaderinc, which
## says how it is shaped). The same sums are done here, so that the trees, bushes and
## rocks placed past the edge stand on that ground: change one and change the other.
## What is placed out there is for looking at only: it has no collision and cannot be
## gathered, and the ground under it is not walkable.

## The broad shape of the land is read from a copy of the height map blurred to this, in metres.
const SOFT := 32.0
## Where the land past the edge has become open rolling country, in metres from the edge.
const FAR := 350.0
## Kinds that are not carried past the edge: they belong to water and to cliff faces,
## which are not the same out there.
const LEFT_OUT := ["reed", "driftwood", "cliff", "talus"]
## Kinds seen from far off. The rest only fill in the first stretch past the edge.
const TALL := ["conifer", "broadleaf", "snag", "boulder"]

var size := 512.0
var n := 513
var mean := 40.0
var relief := 30.0
var rise := 0.015
## How rough the map's ground is: the metres it strays, on average, from a 16 m blur of itself.
var rough := 0.5
## How far the map's own cover carries on past the edge, in metres. 0: it stops at the edge.
var reach := 0.0
## Sides where another map joins this one (VistaRecipe.seam_sides): nothing is placed there.
var seams := 0
## The level of the lake or sea (far below the land where there is none).
var water := -100000.0

## Rivers that carry on past the edge: for each, where it leaves the map and how it runs
## ({x, z, dx, dz, y, slope, half, depth}, see VistaHeightfield.carve_rivers). At most four.
var rivers: Array = []
## How far they run past the edge, in metres.
var river_len := 120.0

## The far country's own trees (see _far_fill): how thick (0: none), above what height
## none grow, and the ground meshes out there (the frame of finer chunks around the map,
## in chunks, and the squares a side of the coarse ring beyond it), set by the builder.
var far_cover := 1.0
## The belt of bushes, trees and boulders just past the edge (see _thicket): how thick.
var thicket := 1.0
var tree_line := INF
var frame := 1
var ring_quads := 48

var _levels: Array = []
var _dims := PackedInt32Array()
var _lod_soft := 5
var _back := 16.0

# the noise picture's blurred copies (mipmaps 0 to 6), as the shaders read them
static var _noise: Array = []
static var _noise_w := 0
static var _noise_h := 0


## Reads the noise picture the shaders use. Call on the main thread before a build.
static func warm() -> void:
	if _noise_w > 0:
		return
	var tex := VistaTextures.noise()
	if tex == null:
		return
	var img := tex.get_image()
	if img == null:
		return
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	if not img.has_mipmaps():
		img.generate_mipmaps()
	var data := img.get_data()
	var levels := []
	for l in mini(7, img.get_mipmap_count() + 1):
		var w := maxi(img.get_width() >> l, 1)
		var hh := maxi(img.get_height() >> l, 1)
		var from := img.get_mipmap_offset(l)
		levels.append(data.slice(from, from + w * hh * 4))
	_noise = levels
	_noise_w = img.get_width()
	_noise_h = img.get_height()


## How far the map's cover carries on past the edge of a map this size.
## `blend` is the recipe's edge_blend (0 none, 1 as designed, up to 2).
static func reach_for(map_size: float, blend: float) -> float:
	if blend <= 0.0:
		return 0.0
	return clampf(map_size * 0.13, 60.0, 170.0) * clampf(blend, 0.0, 2.0)


## How far past the edge the far country's own woods and boulders go, in metres.
static func far_reach(map_size: float) -> float:
	return clampf(map_size * 0.6, 260.0, 420.0)


## Squares a side of the coarse ground that lies past the frame (16 m wide where it can be).
static func ring_quads_for(ring: float) -> int:
	return clampi(int(ceil(ring / 16.0)), 48, 128)


## The frame of finer ground around the map, in chunks.
func frame_for(chunk: float) -> int:
	var f := int(ceil(reach * 1.3 / chunk))
	if not rivers.is_empty():
		f = maxi(f, int(ceil(river_len / chunk)))
	return f


## Where the far country is wooded, 0 to 1: broad patches with open ground between. The
## ground's shader reads the same (terrain.gdshader, outer_woods), for the forest floor.
func woods(x: float, z: float) -> float:
	return smoothstep(0.56, 0.44, _noise_at(x / 260.0, z / 260.0, 0, 2))


## The height of the ground as it is drawn at a spot past the edge: the land's height
## inside the frame, and past it the coarse mesh's flat triangles (grid_mesh's).
func drawn_height(x: float, z: float, chunk: float, cache: Dictionary) -> float:
	var hf := size * 0.5
	var inner := hf + frame * chunk
	if absf(x) <= inner and absf(z) <= inner:
		return height(x, z)
	var ring := size + 2.0 * frame * chunk
	var stp := ring / float(ring_quads)
	var gx := (x + ring * 0.5) / stp
	var gz := (z + ring * 0.5) / stp
	var i := int(floor(gx))
	var j := int(floor(gz))
	var fx := gx - i
	var fz := gz - j
	var c := []
	for q in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i, j + 1), Vector2i(i + 1, j + 1)]:
		if not cache.has(q):
			cache[q] = height(q.x * stp - ring * 0.5, q.y * stp - ring * 0.5)
		c.append(cache[q])
	if fx + fz <= 1.0:
		return c[0] + (c[1] - c[0]) * fx + (c[2] - c[0]) * fz
	return c[3] + (c[2] - c[3]) * (1.0 - fx) + (c[1] - c[3]) * (1.0 - fz)


## The far country's own trees and boulders, added to `out` ({kind: {chunk key: buffer}}):
## past where the map's mirrored cover thins out, woods in broad patches with open ground
## between, about as thick as the map's own, out to far_reach and thinning to nothing
## there. Each is a copy of one of the map's own (its size and kind), turned its own way.
## For looking at only, like the rest out here.
func _far_fill(sct: Dictionary, out: Dictionary, water_level: float, chunk: float) -> void:
	if far_cover <= 0.0 or reach <= 0.0:
		return
	var hf := size * 0.5
	var far := far_reach(size)
	var has_water := water_level > -999.0
	var heights := {}
	# about how many would be asked for, to keep within a budget
	var area := pow(size + 2.0 * far, 2.0) - size * size
	var asked := 0.0
	var plans := []
	# (bushes too, for the first stretch: in dry country they are most of what grows)
	for kind in TALL + ["shrub"]:
		if not (sct.get(kind) is Dictionary):
			continue
		var per: Dictionary = sct[kind]
		var count := 0
		for key in per:
			count += (per[key] as PackedFloat32Array).size() / 16
		if count < 4:
			continue
		var every := maxi(count / 160, 1)
		var models := PackedFloat32Array()
		var seen := 0
		for key in per:
			var arr: PackedFloat32Array = per[key]
			for i in range(0, arr.size(), 16):
				if seen % every == 0:
					models.append_array(arr.slice(i, i + 16))
				seen += 1
		var wooded: bool = kind != "boulder" and kind != "shrub"
		var dens := float(count) / (size * size) * (1.7 if wooded else 0.5) * far_cover
		asked += dens * area * (0.4 if wooded else (0.25 if kind == "shrub" else 0.8))
		plans.append([kind, models, dens, wooded])
	# (more on a big map, whose far country is a longer band)
	var budget := 7000.0 * clampf(far_cover, 0.25, 2.0) * clampf(area / 1.0e6, 0.4, 3.0)
	var trim := minf(1.0, budget / maxf(asked, 1.0))
	var salt := 0.0
	for plan in plans:
		var kind: String = plan[0]
		var models: PackedFloat32Array = plan[1]
		var wooded: bool = plan[3]
		var stp := maxf(1.0 / sqrt(maxf(float(plan[2]) * trim, 1e-6)), 2.5)
		var res: Dictionary = out.get(kind, {})
		var count := models.size() / 16
		salt += 31.0
		var lim := hf + far
		var j0 := int(ceil(-lim / stp))
		var j1 := int(floor(lim / stp))
		for cj in range(j0, j1 + 1):
			var inside_rows: bool = absf(cj * stp) < hf - stp
			for ci in range(j0, j1 + 1):
				if inside_rows and absf(ci * stp) < hf - stp:
					continue
				var px := (float(ci) + _rnd(ci, cj, salt + 1.0) - 0.5) * stp
				var pz := (float(cj) + _rnd(ci, cj, salt + 2.0) - 0.5) * stp
				var o := out_dist(px, pz)
				if o <= reach * 0.2 or o >= far or not open_side(px, pz):
					continue
				if kind == "shrub" and o > 150.0:
					continue
				var wob := sin(px * 0.019 + 0.7) * sin(pz * 0.023 + 2.2)
				var p := smoothstep(reach * 0.2, reach * 0.9, o) * (1.0 - smoothstep(0.7, 1.0, o / far + wob * 0.12))
				if wooded:
					p *= woods(px, pz)
				if _rnd(ci, cj, salt + 3.0) >= p:
					continue
				if not rivers.is_empty():
					var rv := river_at(px, pz)
					if float(rv[0]) < float(rv[2]) + 0.22 * float(rivers[int(rv[3])].depth) + 2.5:
						continue
				var y := drawn_height(px, pz, chunk, heights)
				if has_water and y < water_level + 0.25:
					continue
				if wooded and y > tree_line:
					continue
				var m := mini(int(_rnd(ci, cj, salt + 4.0) * count), count - 1) * 16
				var ang := _rnd(ci, cj, salt + 5.0) * TAU
				var ca := cos(ang)
				var sa := sin(ang)
				var kk := Vector2i(int(floor((px + hf) / chunk)), int(floor((pz + hf) / chunk)))
				if not res.has(kk):
					res[kk] = PackedFloat32Array()
				var buf: PackedFloat32Array = res[kk]
				buf.append_array([
					ca * models[m] + sa * models[m + 8], ca * models[m + 1] + sa * models[m + 9], ca * models[m + 2] + sa * models[m + 10], px,
					models[m + 4], models[m + 5], models[m + 6], y - 0.25,
					-sa * models[m] + ca * models[m + 8], -sa * models[m + 1] + ca * models[m + 9], -sa * models[m + 2] + ca * models[m + 10], pz,
					_rnd(ci, cj, salt + 6.0), models[m + 13], models[m + 14], models[m + 15]])
				res[kk] = buf
		if not res.is_empty():
			out[kind] = res


## The far country: the mean height of the map's border, how hilly it is out there, and
## how fast it climbs. A sea around the map stays a sea.
static func outer_shape(h: PackedFloat32Array, nn: int, water_level: float, map_relief: float) -> Dictionary:
	var esum := 0.0
	var esq := 0.0
	var ecount := 0
	var stride := maxi(nn / 64, 1)
	for k in range(0, nn, stride):
		for idx in [k, (nn - 1) * nn + k, k * nn, k * nn + nn - 1]:
			var v: float = h[idx]
			esum += v
			esq += v * v
			ecount += 1
	var emean := esum / maxf(ecount, 1.0)
	var edev := sqrt(maxf(esq / maxf(ecount, 1.0) - emean * emean, 0.0))
	var relief_out := clampf(edev * 1.5, 6.0, map_relief * 0.6)
	var up := 0.015
	if water_level > -999.0 and emean < water_level:
		relief_out = minf(relief_out, maxf((water_level - emean) * 0.7, 1.0))
		up = 0.0
	return {"mean": emean, "relief": relief_out, "rise": up}


func setup(h: PackedFloat32Array, nn: int, map_size: float, water_level: float, map_relief: float, blend: float, seam_sides: int) -> void:
	size = map_size
	n = nn
	seams = seam_sides
	water = water_level if water_level > -999.0 else -100000.0
	reach = reach_for(map_size, blend)
	var shape := outer_shape(h, nn, water_level, map_relief)
	mean = shape.mean
	relief = shape.relief
	rise = shape.rise
	# the same blurred copies of the height map that the shaders read
	var img := Image.create_from_data(nn, nn, false, Image.FORMAT_RF, h.to_byte_array())
	img.generate_mipmaps()
	var data := img.get_data()
	_levels.clear()
	_dims.clear()
	var count := img.get_mipmap_count() + 1
	for l in count:
		var w := maxi(nn >> l, 1)
		var from := img.get_mipmap_offset(l)
		_levels.append(data.slice(from, from + w * w * 4).to_float32_array())
		_dims.append(w)
	var e := size / float(n - 1)
	_lod_soft = clampi(int(floor(log(SOFT / e) / log(2.0) + 0.5)), 0, count - 1)
	_back = e * pow(2.0, _lod_soft) * 0.5
	var coarse := maxi(_lod_soft - 1, 0)
	var stray := 0.0
	for j in 48:
		for i in 48:
			var px := (-0.5 + (i + 0.5) / 48.0) * size
			var pz := (-0.5 + (j + 0.5) / 48.0) * size
			stray += absf(_level(0, px, pz) - _level(coarse, px, pz))
	rough = stray / (48.0 * 48.0)
	# (in round numbers, so that a small edit to the map does not shift, by a hair, every
	# tree that stands past the edge)
	rough = snappedf(rough, 0.05)
	mean = snappedf(mean, 0.25)
	relief = snappedf(relief, 0.5)


## Everything height(), keep() and river_at() read, for the native library (which works
## out the grass and plants past the edge with the same sums: see vista_native.cpp).
func native_data() -> Dictionary:
	var rv := []
	for o in rivers:
		rv.append(PackedFloat64Array([float(o.x), float(o.z), float(o.dx), float(o.dz), float(o.y), float(o.slope), float(o.half), float(o.depth)]))
	return {"size": size, "n": n, "mean": mean, "relief": relief, "rise": rise, "rough": rough, "reach": reach, "water": water,
		"lod_soft": _lod_soft, "back": _back, "river_len": river_len, "levels": _levels, "dims": _dims,
		"noise": _noise, "noise_w": _noise_w, "noise_h": _noise_h, "rivers": rv}


## What the shaders need to draw the same land (see _update_materials).
func shape() -> Dictionary:
	return {"mean": mean, "relief": relief, "rise": rise, "rough": rough, "rivers": rivers, "river_len": river_len}


## Takes the rivers that leave the map from its river surfaces.
func set_rivers(surfaces: Array) -> void:
	rivers = []
	river_len = clampf(size * 0.2, 90.0, 200.0)
	for s in surfaces:
		for o in (s as Dictionary).get("out", []):
			if rivers.size() < 4 and open_side(float(o.x) + float(o.dx) * 8.0, float(o.z) + float(o.dz) * 8.0):
				rivers.append(o)


## The middle line of river `o` at `t` metres past where it leaves the map, with the
## height of its water there. `run` is how far the rivers run (river_len). Past the middle
## of its end pool the line goes straight on.
static func river_point(o: Dictionary, t: float, run: float) -> Vector3:
	var t_end := run * 0.85
	var tc := clampf(t, 0.0, t_end)
	var wind := 7.0 * sin(tc / 30.0) * smoothstep(0.0, 30.0, tc)
	var p := Vector2(float(o.x) + float(o.dx) * tc - float(o.dz) * wind, float(o.z) + float(o.dz) * tc + float(o.dx) * wind)
	if t > t_end:
		var turn := 7.0 * cos(t_end / 30.0) / 30.0
		var along := Vector2(float(o.dx) - float(o.dz) * turn, float(o.dz) + float(o.dx) * turn).normalized()
		p += along * (t - t_end)
	return Vector3(p.x, float(o.y) + float(o.slope) * minf(tc, run * 0.62), p.y)


## Half the width of river `o`'s bed at `t` metres past where it leaves the map: it widens
## into its end pool.
static func river_half(o: Dictionary, t: float, run: float) -> float:
	return float(o.half) * (1.0 + 2.2 * smoothstep(run * 0.62, run * 0.85, clampf(t, 0.0, run * 0.85)))


## The river past the edge nearest to a spot: [metres from its middle line, the height of
## its water there, half the width of its bed there, which river]. The first is very large
## where there is none.
func river_at(x: float, z: float) -> Array:
	var best := [1.0e6, 0.0, 1.0, 0]
	var t_end := river_len * 0.85
	var t_flat := river_len * 0.62
	for k in rivers.size():
		var o: Dictionary = rivers[k]
		var rx := x - float(o.x)
		var rz := z - float(o.z)
		var t := rx * float(o.dx) + rz * float(o.dz)
		var tc := clampf(t, 0.0, t_end)
		var wind := 7.0 * sin(tc / 30.0) * smoothstep(0.0, 30.0, tc)
		var d: float
		if t >= 0.0 and t <= t_end:
			d = absf(-rx * float(o.dz) + rz * float(o.dx) - wind)
		else:
			d = Vector2(rx - float(o.dx) * tc + float(o.dz) * wind, rz - float(o.dz) * tc - float(o.dx) * wind).length()
		if d < float(best[0]):
			best = [d, float(o.y) + float(o.slope) * minf(tc, t_flat), float(o.half) * (1.0 + 2.2 * smoothstep(t_flat, t_end, tc)), k]
	return best


func _river_cut(h: float, rv: Array, o: float) -> float:
	var d: float = rv[0]
	var half_w: float = rv[2]
	var depth := float(rivers[int(rv[3])].depth)
	var vale: float = float(rv[1]) + 0.8 + maxf(d - half_w - 0.22 * depth, 0.0) * 0.14
	h = lerpf(h, minf(h, vale), (1.0 - smoothstep(45.0, 120.0, d)) * smoothstep(0.0, 50.0, o))
	var span := half_w * 3.4 + 8.0
	if d >= span:
		return h
	var bed: float = float(rv[1]) - depth * 0.82
	var u := d / half_w
	var target := bed + depth * 0.75 * u * u if d < half_w else bed + depth * 0.75 + (d - half_w) * 0.32
	h -= maxf(h - target, 0.0) * (1.0 - smoothstep(span * 0.7, span, d))
	var line := half_w + 0.22 * depth
	h += maxf(minf(target, float(rv[1]) + 0.4) - h, 0.0) * (1.0 - smoothstep(line + 2.0, line + 8.0, d))
	return h


## How far a spot lies past the edge, in metres (0 anywhere on the map).
func out_dist(x: float, z: float) -> float:
	var hf := size * 0.5
	var ox := maxf(absf(x) - hf, 0.0)
	var oz := maxf(absf(z) - hf, 0.0)
	return sqrt(ox * ox + oz * oz)


## False where a neighbouring map joins: that land is the neighbour's.
func open_side(x: float, z: float) -> bool:
	var hf := size * 0.5
	if (z < -hf and seams & 1) or (z > hf and seams & 2) or (x > hf and seams & 4) or (x < -hf and seams & 8):
		return false
	return true


## How much of the map's cover is left `o` metres past the edge: all of it at the edge,
## none beyond the reach, with a limit that wanders in and out.
func keep(x: float, z: float, o: float) -> float:
	if reach <= 0.0:
		return 0.0
	var wob := sin(x * 0.031 + 1.3) * sin(z * 0.027 + 0.4) * 0.6 + sin((x + z) * 0.011 + 2.1) * 0.4
	return 1.0 - smoothstep(0.25, 1.0, o / reach + wob * 0.28)


func _level(l: int, x: float, z: float) -> float:
	var w: int = _dims[l]
	var lv: PackedFloat32Array = _levels[l]
	var u := ((x + size * 0.5) / size * float(n - 1) / float(n) + 0.5 / float(n)) * w - 0.5
	var v := ((z + size * 0.5) / size * float(n - 1) / float(n) + 0.5 / float(n)) * w - 0.5
	u = clampf(u, 0.0, w - 1.0)
	v = clampf(v, 0.0, w - 1.0)
	var i := mini(int(u), w - 2) if w > 1 else 0
	var j := mini(int(v), w - 2) if w > 1 else 0
	if w < 2:
		return lv[0]
	var tx := u - i
	var tz := v - j
	var k := j * w + i
	return lerpf(lerpf(lv[k], lv[k + 1], tx), lerpf(lv[k + w], lv[k + w + 1], tx), tz)


## The same level read smoothly (a cubic B-spline over its samples), as the shader does.
func _level_smooth(l: int, x: float, z: float) -> float:
	var w: int = _dims[l]
	var lv: PackedFloat32Array = _levels[l]
	var u := ((x + size * 0.5) / size * float(n - 1) / float(n) + 0.5 / float(n)) * w - 0.5
	var v := ((z + size * 0.5) / size * float(n - 1) / float(n) + 0.5 / float(n)) * w - 0.5
	var i := int(floor(u))
	var j := int(floor(v))
	var f := u - i
	var g := v - j
	var f2 := f * f
	var f3 := f2 * f
	var g2 := g * g
	var g3 := g2 * g
	var wx := [(1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0, (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0, (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0, f3 / 6.0]
	var wz := [(1.0 - 3.0 * g + 3.0 * g2 - g3) / 6.0, (4.0 - 6.0 * g2 + 3.0 * g3) / 6.0, (1.0 + 3.0 * g + 3.0 * g2 - 3.0 * g3) / 6.0, g3 / 6.0]
	var acc := 0.0
	for b in 4:
		var row := clampi(j - 1 + b, 0, w - 1) * w
		var line := 0.0
		for a in 4:
			line += lv[row + clampi(i - 1 + a, 0, w - 1)] * float(wx[a])
		acc += line * float(wz[b])
	return acc


func _noise_at(u: float, v: float, channel: int, level: int) -> float:
	if _noise_w <= 0:
		return 0.5
	var l := mini(level, _noise.size() - 1)
	var w := maxi(_noise_w >> l, 1)
	var hh := maxi(_noise_h >> l, 1)
	var px: PackedByteArray = _noise[l]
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
	var a := lerpf(px[(j0 + i0) * 4 + channel], px[(j0 + i1) * 4 + channel], tx)
	var b := lerpf(px[(j1 + i0) * 4 + channel], px[(j1 + i1) * 4 + channel], tx)
	return lerpf(a, b, tz) / 255.0


## The height of the ground at a spot past the edge (on the map: the height map itself).
func height(x: float, z: float) -> float:
	var hf := size * 0.5
	var ox := maxf(absf(x) - hf, 0.0)
	var oz := maxf(absf(z) - hf, 0.0)
	var o := sqrt(ox * ox + oz * oz)
	if o <= 0.0:
		return _level(0, x, z)
	var e := size / float(n - 1)
	var pcx := clampf(x, -hf, hf)
	var pcz := clampf(z, -hf, hf)
	var dx := (x - pcx) / o
	var dz := (z - pcz) / o
	var pmx := clampf(pcx - dx * o, -hf, hf)
	var pmz := clampf(pcz - dz * o, -hf, hf)
	var lod := minf(0.5 * log(1.0 + o * o / (4.0 * e * e)) / log(2.0), float(_lod_soft))
	var l0 := mini(int(lod), _dims.size() - 1)
	var l1 := mini(l0 + 1, _dims.size() - 1)
	var detail := lerpf(_level(l0, pmx, pmz), _level(l1, pmx, pmz), lod - l0)
	var smooth_w := smoothstep(1.0, 2.5, lod)
	if smooth_w > 0.0:
		var even := lerpf(_level_smooth(l0, pmx, pmz), _level_smooth(mini(l0 + 1, _lod_soft), pmx, pmz), lod - l0)
		detail = lerpf(detail, even, smooth_w)
	var s0 := _level_smooth(_lod_soft, pcx - dx * _back, pcz - dz * _back)
	var s1 := _level_smooth(_lod_soft, clampf(pmx - dx * _back, -hf, hf), clampf(pmz - dz * _back, -hf, hf))
	var near_h := detail + 2.0 * (s0 - s1) * exp(-o / 90.0)
	var nz := _noise_at(x / 900.0, z / 900.0, 0, 3) * 0.7 + _noise_at(x / 260.0, z / 260.0, 1, 4) * 0.3
	var far_h := mean + (nz - 0.45) * relief * 2.0
	var bump := (_noise_at(x / 150.0, z / 150.0, 2, 5) - 0.5) * 3.0 \
		+ (_noise_at(x / 47.0, z / 47.0, 3, 6) - 0.5) * 1.3 * (1.0 - smoothstep(120.0, 220.0, o))
	bump += (0.5 - absf(2.0 * _noise_at(x / 110.0 + 0.31, z / 110.0 + 0.31, 0, 5) - 1.0)) * 4.0 * smoothstep(1.0, 4.0, rough)
	var hh := lerpf(near_h, far_h, smoothstep(0.0, FAR, o)) + o * rise + bump * rough * smoothstep(8.0, 70.0, o)
	if not rivers.is_empty():
		hh = _river_cut(hh, river_at(x, z), o)
	if water < -99999.0:
		return hh
	var stray := (sin(x * 0.013 + 0.7) * sin(z * 0.017 + 1.9) + 0.5 * sin((x - z) * 0.031)) * o * 0.6
	var bed := _level_smooth(_lod_soft, clampf(pcx - dx * _back - dz * stray, -hf, hf), clampf(pcz - dz * _back + dx * stray, -hf, hf))
	return lerpf(hh, minf(hh, bed), smoothstep(0.0, 2.0, water - bed))


static func _rnd(x: float, z: float, salt: float) -> float:
	var v := sin(x * 12.9898 + z * 78.233 + salt * 37.719) * 43758.5453
	return v - floor(v)


## The trees, bushes and rocks that stand past the edge: mirror images of those near it
## (so they keep to the ground cover that is mirrored out there too), each moved a little
## and turned its own way, thinning out to nothing at the reach. Returns {kind: {chunk
## key: buffer}} like VistaScatter.compute, with chunk keys outside the map. Every one is
## made from the thing it mirrors alone, so an edit elsewhere on the map leaves them be.
func outskirts(sct: Dictionary, h: PackedFloat32Array, water_level: float, chunk: float) -> Dictionary:
	var out := {}
	if reach <= 0.0:
		return out
	# (in C++ where version 5 of the native library is loaded: the same things in the same
	# places, with the far country's and the thicket's)
	var nat := VistaFast.native5()
	if nat:
		return nat.outskirts(native_data(), {"seams": seams, "far_cover": far_cover, "thicket": thicket, "tree_line": tree_line,
			"frame": frame, "ring_quads": ring_quads}, sct, h, water_level, chunk)
	var hf := size * 0.5
	var lim := reach * 1.3
	var has_water := water_level > -999.0
	for kind in sct:
		if not (sct[kind] is Dictionary) or str(kind).begins_with("_") or kind in LEFT_OUT:
			continue
		var per: Dictionary = sct[kind]
		var tall: bool = kind in TALL
		var res := {}
		for key in per:
			# (only chunks within reach of an edge)
			var cx0 := -hf + float(key.x) * chunk
			var cz0 := -hf + float(key.y) * chunk
			if minf(minf(cx0 + hf, hf - (cx0 + chunk)), minf(cz0 + hf, hf - (cz0 + chunk))) > lim:
				continue
			var arr: PackedFloat32Array = per[key]
			for i in range(0, arr.size(), 16):
				var x := arr[i + 3]
				var z := arr[i + 11]
				var mx := INF
				if x + hf < lim:
					mx = -size - x
				elif hf - x < lim:
					mx = size - x
				var mz := INF
				if z + hf < lim:
					mz = -size - z
				elif hf - z < lim:
					mz = size - z
				if mx == INF and mz == INF:
					continue
				var lift := arr[i + 7] - VistaHeightfield.sample(h, n, size, x, z)
				for c in 3:
					# across the side edge, across the top or bottom edge, across the corner
					var px := mx if c != 1 else x
					var pz := mz if c != 0 else z
					if px == INF or pz == INF:
						continue
					px += (_rnd(x, z, 1.0 + c) - 0.5) * 3.0
					pz += (_rnd(x, z, 4.0 + c) - 0.5) * 3.0
					var o := out_dist(px, pz)
					if o <= 0.3 or not open_side(px, pz):
						continue
					var k := keep(px, pz, o)
					if not tall:
						k *= 1.0 - smoothstep(0.15, 0.55, o / reach)
					if _rnd(x, z, 7.0 + c) >= k:
						continue
					if not rivers.is_empty():
						# (nothing stands in a river that carries on past the edge, or on its banks)
						var rv := river_at(px, pz)
						if float(rv[0]) < float(rv[2]) + 0.22 * float(rivers[int(rv[3])].depth) + 2.5:
							continue
					var y := height(px, pz)
					if has_water and y < water_level + 0.25:
						continue
					var ang := _rnd(x, z, 10.0 + c) * TAU
					var ca := cos(ang)
					var sa := sin(ang)
					var kk := Vector2i(int(floor((px + hf) / chunk)), int(floor((pz + hf) / chunk)))
					if not res.has(kk):
						res[kk] = PackedFloat32Array()
					var buf: PackedFloat32Array = res[kk]
					buf.append_array([
						ca * arr[i] + sa * arr[i + 8], ca * arr[i + 1] + sa * arr[i + 9], ca * arr[i + 2] + sa * arr[i + 10], px,
						arr[i + 4], arr[i + 5], arr[i + 6], y + lift,
						-sa * arr[i] + ca * arr[i + 8], -sa * arr[i + 1] + ca * arr[i + 9], -sa * arr[i + 2] + ca * arr[i + 10], pz,
						_rnd(x, z, 13.0 + c), arr[i + 13], arr[i + 14], arr[i + 15]])
					res[kk] = buf
		if not res.is_empty():
			out[kind] = res
	_far_fill(sct, out, water_level, chunk)
	_thicket(sct, out, water_level, chunk)
	return out


## Up to 160 of a kind's things on the map, as models to copy: [buffer, how many the map has].
func _models(sct: Dictionary, kind: String) -> Array:
	if not (sct.get(kind) is Dictionary):
		return [PackedFloat32Array(), 0]
	var per: Dictionary = sct[kind]
	var count := 0
	for key in per:
		count += (per[key] as PackedFloat32Array).size() / 16
	var every := maxi(count / 160, 1)
	var models := PackedFloat32Array()
	var seen := 0
	for key in per:
		var arr: PackedFloat32Array = per[key]
		for i in range(0, arr.size(), 16):
			if seen % every == 0:
				models.append_array(arr.slice(i, i + 16))
			seen += 1
	return [models, count]


## A natural barrier: a thick belt of the map's own bushes, trees and boulders from 1 to
## 9 m past the edge, just behind the edge walls, so that where the wall stops the player
## there is a thicket to see and not open ground. Bushes are a third bigger than on the
## map. Not in water or rivers; no trees above the tree line. Sparser on big maps, to
## stay within about 4,000 things.
func _thicket(sct: Dictionary, out: Dictionary, water_level: float, chunk: float) -> void:
	if thicket <= 0.0 or reach <= 0.0:
		return
	var hf := size * 0.5
	var has_water := water_level > -999.0
	# kind, lattice step in metres, share kept, how many the map must have, size
	var plans := [["shrub", 2.2, 0.62, 8, 1.35], ["broadleaf", 4.5, 0.5, 30, 1.0], ["conifer", 4.5, 0.5, 30, 1.0], ["boulder", 7.0, 0.3, 3, 1.0], ["rock", 5.0, 0.3, 3, 1.3]]
	var asked := 0.0
	for plan in plans:
		asked += size * 4.0 * 8.0 / (float(plan[1]) * float(plan[1])) * float(plan[2])
	var widen := sqrt(maxf(asked / (4000.0 * clampf(thicket, 0.25, 2.0)), 1.0)) / sqrt(clampf(thicket, 0.25, 2.0))
	var salt := 500.0
	for plan in plans:
		var kind: String = plan[0]
		var got := _models(sct, kind)
		var models: PackedFloat32Array = got[0]
		salt += 17.0
		if int(got[1]) < int(plan[3]):
			continue
		var count := models.size() / 16
		var stp := float(plan[1]) * maxf(widen, 0.6)
		var grow: float = plan[4]
		var tree: bool = kind == "broadleaf" or kind == "conifer"
		var res: Dictionary = out.get(kind, {})
		var lim := hf + 9.0
		var a0 := int(ceil(-lim / stp))
		var a1 := int(floor(lim / stp))
		for cj in range(a0, a1 + 1):
			var inside_rows: bool = absf(cj * stp) < hf - stp
			for ci in range(a0, a1 + 1):
				if inside_rows and absf(ci * stp) < hf - stp:
					continue
				var px := (float(ci) + _rnd(ci, cj, salt + 1.0) - 0.5) * stp
				var pz := (float(cj) + _rnd(ci, cj, salt + 2.0) - 0.5) * stp
				var o := out_dist(px, pz)
				if o < (2.5 if tree else 0.8) or o > 9.0 or not open_side(px, pz):
					continue
				if _rnd(ci, cj, salt + 3.0) >= float(plan[2]):
					continue
				if not rivers.is_empty():
					var rv := river_at(px, pz)
					if float(rv[0]) < float(rv[2]) + 0.22 * float(rivers[int(rv[3])].depth) + 2.5:
						continue
				var y := height(px, pz)
				if has_water and y < water_level + 0.25:
					continue
				if tree and y > tree_line:
					continue
				var m := mini(int(_rnd(ci, cj, salt + 4.0) * count), count - 1) * 16
				var ang := _rnd(ci, cj, salt + 5.0) * TAU
				var ca := cos(ang) * grow
				var sa := sin(ang) * grow
				var kk := Vector2i(int(floor((px + hf) / chunk)), int(floor((pz + hf) / chunk)))
				if not res.has(kk):
					res[kk] = PackedFloat32Array()
				var buf: PackedFloat32Array = res[kk]
				buf.append_array([
					ca * models[m] + sa * models[m + 8], ca * models[m + 1] + sa * models[m + 9], ca * models[m + 2] + sa * models[m + 10], px,
					models[m + 4] * grow, models[m + 5] * grow, models[m + 6] * grow, y - 0.1,
					-sa * models[m] + ca * models[m + 8], -sa * models[m + 1] + ca * models[m + 9], -sa * models[m + 2] + ca * models[m + 10], pz,
					_rnd(ci, cj, salt + 6.0), models[m + 13], models[m + 14], models[m + 15]])
				res[kk] = buf
		if not res.is_empty():
			out[kind] = res

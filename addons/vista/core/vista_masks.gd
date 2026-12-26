@tool
class_name VistaMasks
extends RefCounted
## Turns final heights into zones, ground layer weights and edge masks.
## Ground layers: 0 grass, 1 forest floor, 2 rock, 3 dirt, 4 sand, 5 gravel, 6 snow, 7 dry soil.

const Z_MEADOW := 0
const Z_WOODLAND := 1
const Z_SCRUB := 2
const Z_ROCK := 3
const Z_SAND := 4
const Z_WETLAND := 5
const Z_ALPINE := 6
const Z_DESERT := 7


static func mask_res(n: int) -> int:
	return mini(n, 513)


## Chamfer distance transform (metres). `seed_mask` > 0 marks sources. Optionally carries a
## value from the nearest source (used for cliff heights).
static func distance_field(seed_mask: PackedByteArray, m: int, cell: float,
		carry_src: PackedFloat32Array = PackedFloat32Array(), carry_out: PackedFloat32Array = PackedFloat32Array()) -> PackedFloat32Array:
	var nat := VistaFast.native()
	if nat:
		var res: Array = nat.distance_field(seed_mask, m, cell, carry_src, carry_out)
		if not carry_src.is_empty():
			carry_out.clear()
			carry_out.append_array(res[1])
		return res[0]
	var d := PackedFloat32Array()
	d.resize(m * m)
	var carry := not carry_src.is_empty()
	for k in m * m:
		if seed_mask[k] > 0:
			d[k] = 0.0
			if carry:
				carry_out[k] = carry_src[k]
		else:
			d[k] = 1e9
	var a := cell
	var b := cell * 1.41421
	for j in m:
		for i in m:
			var k := j * m + i
			var v := d[k]
			if i > 0 and d[k - 1] + a < v:
				v = d[k - 1] + a
				if carry: carry_out[k] = carry_out[k - 1]
			if j > 0:
				if d[k - m] + a < v:
					v = d[k - m] + a
					if carry: carry_out[k] = carry_out[k - m]
				if i > 0 and d[k - m - 1] + b < v:
					v = d[k - m - 1] + b
					if carry: carry_out[k] = carry_out[k - m - 1]
				if i < m - 1 and d[k - m + 1] + b < v:
					v = d[k - m + 1] + b
					if carry: carry_out[k] = carry_out[k - m + 1]
			d[k] = v
	for j in range(m - 1, -1, -1):
		for i in range(m - 1, -1, -1):
			var k := j * m + i
			var v := d[k]
			if i < m - 1 and d[k + 1] + a < v:
				v = d[k + 1] + a
				if carry: carry_out[k] = carry_out[k + 1]
			if j < m - 1:
				if d[k + m] + a < v:
					v = d[k + m] + a
					if carry: carry_out[k] = carry_out[k + m]
				if i < m - 1 and d[k + m + 1] + b < v:
					v = d[k + m + 1] + b
					if carry: carry_out[k] = carry_out[k + m + 1]
				if i > 0 and d[k + m - 1] + b < v:
					v = d[k + m - 1] + b
					if carry: carry_out[k] = carry_out[k + m - 1]
			d[k] = v
	return d


## Separable box blur, radius in cells.
static func blur(src: PackedFloat32Array, m: int, radius: int) -> PackedFloat32Array:
	if radius <= 0:
		return src.duplicate()
	var nat := VistaFast.native()
	if nat:
		return nat.blur(src, m, radius)
	var tmp := PackedFloat32Array()
	tmp.resize(m * m)
	var out := PackedFloat32Array()
	out.resize(m * m)
	var inv := 1.0 / float(radius * 2 + 1)
	for j in m:
		var row := j * m
		var acc := 0.0
		for o in range(-radius, radius + 1):
			acc += src[row + clampi(o, 0, m - 1)]
		for i in m:
			tmp[row + i] = acc * inv
			acc += src[row + clampi(i + radius + 1, 0, m - 1)] - src[row + clampi(i - radius, 0, m - 1)]
	for i in m:
		var acc := 0.0
		for o in range(-radius, radius + 1):
			acc += tmp[clampi(o, 0, m - 1) * m + i]
		for j in m:
			out[j * m + i] = acc * inv
			acc += tmp[clampi(j + radius + 1, 0, m - 1) * m + i] - tmp[clampi(j - radius, 0, m - 1) * m + i]
	return out


## Where two maps differ: marks the rows in `flags` and widens the span of columns `win`
## ([first, end]) to take in every cell that differs. `per`: values a cell.
static func _mark(a: Variant, b: Variant, m: int, per: int, flags: PackedByteArray, win: Array) -> void:
	if a == b:
		return
	if a.size() != b.size() or a.size() != m * m * per:
		flags.fill(1)
		win[0] = 0
		win[1] = m
		return
	var w := m * per
	for j in m:
		if a.slice(j * w, j * w + w) != b.slice(j * w, j * w + w):
			flags[j] = 1
	# the first and last column that differ, found by halving (whole blocks of columns
	# are compared at once as regions of two pictures)
	var fmt := Image.FORMAT_RF if a is PackedFloat32Array else (Image.FORMAT_RGBA8 if per == 4 else Image.FORMAT_R8)
	var ia := Image.create_from_data(m, m, false, fmt, a.to_byte_array() if a is PackedFloat32Array else a)
	var ib := Image.create_from_data(m, m, false, fmt, b.to_byte_array() if b is PackedFloat32Array else b)
	var lo := 0
	var hi := m
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		var rc := Rect2i(lo, 0, mid - lo, m)
		if ia.get_region(rc).get_data() != ib.get_region(rc).get_data():
			hi = mid
		else:
			lo = mid
	win[0] = mini(win[0], lo)
	lo = 0
	hi = m
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		var rc := Rect2i(mid, 0, hi - mid, m)
		if ia.get_region(rc).get_data() != ib.get_region(rc).get_data():
			lo = mid
		else:
			hi = mid
	win[1] = maxi(win[1], hi)


## Runs a row pass again for the flagged rows only (and, in those, for the columns
## c0..c1 only: the pass must have been told the same span) and puts what it returns into
## the previous results (`before`, one array per output; `per`: values a cell in each).
## The outcome is what the pass would give for the whole map, as long as everything
## outside the flagged rows and that span has the same inputs as when `before` was made.
static func _redo(fn: Callable, flags: PackedByteArray, m: int, before: Array, per: Array, c0: int, c1: int) -> Array:
	var out := []
	for oi in before.size():
		out.append(before[oi].slice(0, 0))
	var j := 0
	var done := 0
	var wc := c1 - c0
	while j < m:
		if flags[j] == 0:
			j += 1
			continue
		var a := j
		while j < m and flags[j] != 0:
			j += 1
		var res := VistaJobs.bands(j - a, fn, 24, a)
		for oi in before.size():
			var p: int = per[oi]
			var w := m * p
			var old = before[oi]
			var dst = out[oi]
			dst.append_array(old.slice(done * w, a * w))
			if wc == m:
				for band in res:
					dst.append_array(band[oi])
				continue
			for b in res.size():
				var part = res[b][oi]
				var r0 := a + (j - a) * b / res.size()
				var r1 := a + (j - a) * (b + 1) / res.size()
				for row in range(r0, r1):
					dst.append_array(old.slice(row * w, row * w + c0 * p))
					dst.append_array(part.slice((row - r0) * wc * p, (row - r0 + 1) * wc * p))
					dst.append_array(old.slice(row * w + c1 * p, row * w + w))
		done = j
	for oi in before.size():
		var w: int = m * int(per[oi])
		out[oi].append_array(before[oi].slice(done * w, m * w))
	return out


static func _count(flags: PackedByteArray) -> int:
	return flags.count(1)


## The same blur for rows j0..j1 and columns c0..c1 only (what blur() gives there).
static func blur_part(src: PackedFloat32Array, m: int, radius: int, j0: int, j1: int, c0: int, c1: int) -> PackedFloat32Array:
	var nat := VistaFast.native()
	if nat:
		return nat.blur_part(src, m, radius, j0, j1, c0, c1)
	var wc := c1 - c0
	var t0 := maxi(j0 - radius, 0)
	var t1 := mini(j1 + radius + 1, m)
	var tmp := PackedFloat32Array()
	tmp.resize((t1 - t0) * wc)
	var out := PackedFloat32Array()
	out.resize((j1 - j0) * wc)
	var inv := 1.0 / float(radius * 2 + 1)
	for j in range(t0, t1):
		var row := j * m
		var trow := (j - t0) * wc
		var acc := 0.0
		for o in range(c0 - radius, c0 + radius + 1):
			acc += src[row + clampi(o, 0, m - 1)]
		for i in range(c0, c1):
			tmp[trow + i - c0] = acc * inv
			acc += src[row + clampi(i + radius + 1, 0, m - 1)] - src[row + clampi(i - radius, 0, m - 1)]
	for i in wc:
		var acc := 0.0
		for o in range(j0 - radius, j0 + radius + 1):
			acc += tmp[(clampi(o, 0, m - 1) - t0) * wc + i]
		for j in range(j0, j1):
			out[(j - j0) * wc + i] = acc * inv
			acc += tmp[(clampi(j + radius + 1, 0, m - 1) - t0) * wc + i] - tmp[(clampi(j - radius, 0, m - 1) - t0) * wc + i]
	return out


## Blurs again only where `src` differs from `src_before` (and as far from there as the
## blur reaches), and takes the rest from `before`, the blur of `src_before`.
static func _reblur(src: PackedFloat32Array, src_before: PackedFloat32Array, before: PackedFloat32Array, m: int, radius: int) -> PackedFloat32Array:
	if src == src_before:
		return before
	if radius <= 0:
		return src.duplicate()
	var flags := PackedByteArray()
	flags.resize(m)
	var win := [m, 0]
	_mark(src, src_before, m, 1, flags, win)
	var wide := PackedByteArray()
	wide.resize(m)
	for j in m:
		if flags[j] != 0:
			for q in range(maxi(j - radius, 0), mini(j + radius + 1, m)):
				wide[q] = 1
	var c0 := maxi(int(win[0]) - radius, 0)
	var c1 := mini(int(win[1]) + radius, m)
	if wide.count(1) * (c1 - c0) > m * m * 6 / 10:
		return blur(src, m, radius)
	var out := PackedFloat32Array()
	var j := 0
	var done := 0
	while j < m:
		if wide[j] == 0:
			j += 1
			continue
		var a := j
		while j < m and wide[j] != 0:
			j += 1
		out.append_array(before.slice(done * m, a * m))
		var part := blur_part(src, m, radius, a, j, c0, c1)
		for row in range(a, j):
			out.append_array(before.slice(row * m, row * m + c0))
			out.append_array(part.slice((row - a) * (c1 - c0), (row - a + 1) * (c1 - c0)))
			out.append_array(before.slice(row * m + c1, row * m + m))
		done = j
	out.append_array(before.slice(done * m, m * m))
	return out


## `r._prev_masks` may hold the masks of the build before this one (with the extras this
## function adds, the names beginning with "_"). Then each pass is run again only for the
## rows whose inputs differ from last time, and the rest is taken over: an edit that
## touches one part of the map does not pay for the whole of it. The outcome is the same.
## For tests: with keep_inputs on, the last call's inputs are kept (copies) in last_inputs.
static var keep_inputs := false
static var last_inputs := []


static func compute(r: Dictionary, h: PackedFloat32Array, n: int, river_dist: PackedFloat32Array,
		path_dist: PackedFloat32Array, progress: Callable = Callable()) -> Dictionary:
	if keep_inputs:
		last_inputs = [r.duplicate(true), h.duplicate(), n, river_dist.duplicate(), path_dist.duplicate()]
	var size: float = r.map_size
	var m := mask_res(n)
	var step := (n - 1) / (m - 1)
	var cell := size / float(m - 1)
	var spn := size / float(n - 1)
	var wl: float = r.water_level
	var has_water := wl > -999.0
	var preset: String = r.preset
	var desert := preset == "desert_mesa"
	var coastal := preset == "coast"
	var off: Vector2 = r.get("world_offset", Vector2.ZERO)
	var ox := off.x
	var oz := off.y
	var road_src: PackedFloat32Array = r.get("_road_dist", PackedFloat32Array())
	var road_half: float = float(r.get("road_width", 6.0)) * 0.5
	var path_half0: float = float(r.path_width) * 0.5
	var zones: Array = r.get("custom_zones", [])
	var rock_slope: float = float(r.get("rock_slope", 28.0))
	var feat_src: PackedFloat32Array = r.get("_feature_dist", PackedFloat32Array())
	var pond_src: PackedFloat32Array = r.get("_pond_level", PackedFloat32Array())
	var has_ponds := pond_src.size() == n * n
	# everything but the maps themselves that the outcome depends on
	var sig := hash([n, m, size, r.seed, r.path_width, wl, r.tree_line, r.snow_line, r.shore_width, r.shore_look, r.river_width,
		r.river_dry, preset, r.path_look, r.moisture, off, rock_slope, road_half, zones, r.forest_edge_width, r.forest_edge_look,
		r.forest_cover, r.cliff_spread, r.cliff_look, has_ponds, road_src.size(), feat_src.size()])
	var prev: Dictionary = r.get("_prev_masks", {})
	var again: bool = not prev.is_empty() and prev.get("_sig", 0) == sig and prev.has("_fscore")
	# the span of columns the row passes below work on (all of them, unless only part of
	# the map is being worked out again), and the span found to differ so far
	var win := [0, m]
	var span := [m, 0]

	# (the row passes run in C++ where version 6 of the native library is loaded: the same
	# maps, to the last bit)
	var nat6 := VistaFast.native6()
	var basics_p := {}
	if nat6:
		basics_p = {"h": h, "n": n, "m": m, "step": step, "spn": spn, "wl": wl, "has_water": has_water, "river_dist": river_dist,
			"path_dist": path_dist, "road_src": road_src, "feat_src": feat_src, "pond_src": pond_src, "road_half": road_half,
			"path_half0": path_half0}
	# --- per-cell basics (rows shared out between the processor's cores, as below)
	var basics := func(j0: int, j1: int) -> Array:
		if nat6:
			var made: Array = nat6.mask_basics(basics_p, j0, j1)
			if made.size() == 9:
				return made
		var c := (j1 - j0) * m
		var hm := PackedFloat32Array(); hm.resize(c)
		var slope := PackedFloat32Array(); slope.resize(c)
		var rd := PackedFloat32Array(); rd.resize(c)
		var pd := PackedFloat32Array(); pd.resize(c)
		var rdd := PackedFloat32Array(); rdd.resize(c)
		var fdm := PackedFloat32Array(); fdm.resize(c); fdm.fill(1e9)
		var under := PackedByteArray(); under.resize(c)
		var steep := PackedByteArray(); steep.resize(c)
		var surf := PackedFloat32Array(); surf.resize(c); surf.fill(-1e9)
		for j in range(j0, j1):
			for i in m:
				var gi := i * step
				var gj := j * step
				var gk := gj * n + gi
				var k := j * m + i
				var kk := k - j0 * m
				var hv := h[gk]
				hm[kk] = hv
				var ia := maxi(gi - 1, 0)
				var ib := mini(gi + 1, n - 1)
				var ja := maxi(gj - 1, 0)
				var jb := mini(gj + 1, n - 1)
				var gx := (h[gj * n + ib] - h[gj * n + ia]) / (float(ib - ia) * spn)
				var gz := (h[jb * n + gi] - h[ja * n + gi]) / (float(jb - ja) * spn)
				var s := rad_to_deg(atan(sqrt(gx * gx + gz * gz)))
				slope[kk] = s
				rd[kk] = river_dist[gk]
				pd[kk] = path_dist[gk]
				rdd[kk] = road_src[gk] if road_src.size() == n * n else 1e9
				if feat_src.size() == n * n:
					fdm[kk] = feat_src[gk]
				pd[kk] = minf(pd[kk], rdd[kk] - road_half + path_half0)
				under[kk] = 0
				if has_water and hv < wl:
					under[kk] = 1
					surf[kk] = wl
				if has_ponds and pond_src[gk] > hv:
					under[kk] = 1
					surf[kk] = maxf(surf[kk], pond_src[gk])
				steep[kk] = 1 if s > 40.0 else 0
		return [hm, slope, rd, pd, rdd, fdm, under, steep, surf]
	var p1 := VistaJobs.bands(m, basics)
	var hm: PackedFloat32Array = VistaJobs.join(p1, 0)
	var slope: PackedFloat32Array = VistaJobs.join(p1, 1)
	var rd: PackedFloat32Array = VistaJobs.join(p1, 2)
	var pd: PackedFloat32Array = VistaJobs.join(p1, 3)
	var rdd: PackedFloat32Array = VistaJobs.join(p1, 4)
	var fdm: PackedFloat32Array = VistaJobs.join(p1, 5)
	var under: PackedByteArray = VistaJobs.join(p1, 6)
	var steep: PackedByteArray = VistaJobs.join(p1, 7)
	var surf: PackedFloat32Array = VistaJobs.join(p1, 8)
	if progress.is_valid(): progress.call(0.72)

	# the rows where the land itself, or what was drawn on it, differs from last time
	var dirty := PackedByteArray()
	dirty.resize(m)
	if again:
		_mark(hm, prev.heights, m, 1, dirty, span)
		_mark(slope, prev.slope, m, 1, dirty, span)
		_mark(rd, prev.river_dist, m, 1, dirty, span)
		_mark(pd, prev.path_dist, m, 1, dirty, span)
		_mark(rdd, prev.road_dist, m, 1, dirty, span)
		_mark(fdm, prev.feature_dist, m, 1, dirty, span)
		_mark(under, prev.under, m, 1, dirty, span)
		_mark(surf, prev.surf, m, 1, dirty, span)

	var any_water := has_water or has_ponds
	var water_d := PackedFloat32Array()
	if any_water:
		if again and under == prev.under and (prev.water_dist as PackedFloat32Array).size() == m * m:
			water_d = prev.water_dist
		else:
			water_d = distance_field(under, m, cell)
	var cliff_src := PackedFloat32Array()
	var cliff_d: PackedFloat32Array
	var same_cliffs: bool = again and steep == prev._steep
	if same_cliffs:
		# (the cliffs stand where they stood: are they as high as they were?)
		for j in m:
			if dirty[j] != 0 and steep.slice(j * m, j * m + m).count(1) > 0 \
					and hm.slice(j * m, j * m + m) != (prev.heights as PackedFloat32Array).slice(j * m, j * m + m):
				same_cliffs = false
				break
	if same_cliffs:
		cliff_d = prev._cliff_d
		cliff_src = prev._cliff_src
	else:
		cliff_src.resize(m * m)
		cliff_d = distance_field(steep, m, cell, hm, cliff_src)
	if again:
		_mark(water_d, prev.water_dist, m, 1, dirty, span)
		_mark(cliff_d, prev._cliff_d, m, 1, dirty, span)
		_mark(cliff_src, prev._cliff_src, m, 1, dirty, span)
		if _count(dirty) * maxi(int(span[1]) - int(span[0]), 0) > m * m * 6 / 10:
			again = false
	if progress.is_valid(): progress.call(0.76)

	var mn := FastNoiseLite.new()
	mn.seed = int(r.seed) + 211
	mn.frequency = 1.0 / 190.0
	mn.fractal_octaves = 4
	var pn := FastNoiseLite.new()
	pn.seed = int(r.seed) + 223
	pn.frequency = 1.0 / 9.0
	pn.fractal_octaves = 2

	var paint := PackedByteArray()
	if int(r.zone_paint_res) == m and not r.zone_paint.is_empty():
		paint = r.zone_paint.decompress(m * m, FileAccess.COMPRESSION_ZSTD)

	var forest_cover: float = r.forest_cover
	var moist_bias: float = r.moisture
	var tree_line: float = r.tree_line
	var snow_line: float = r.snow_line
	var shore_w: float = maxf(float(r.shore_width), 0.5)
	var river_half: float = float(r.river_width) * 0.5
	var river_dry: bool = r.river_dry
	var cliff_spread: float = maxf(float(r.cliff_spread), 0.5)
	var path_half: float = float(r.path_width) * 0.5

	var scores_p := {}
	if nat6:
		scores_p = {"slope": slope, "rd": rd, "under": under, "mn": mn, "m": m, "size": size, "cell": cell, "ox": ox, "oz": oz}
	# forest threshold chosen so the requested share of land becomes woodland
	var scoring := func(j0: int, j1: int) -> Array:
		if nat6:
			return nat6.mask_scores(scores_p, j0, j1, win[0], win[1])
		var fscore := PackedFloat32Array(); fscore.resize((j1 - j0) * (win[1] - win[0]))
		var land_scores := PackedFloat32Array()
		for j in range(j0, j1):
			var z := -size * 0.5 + j * cell
			for i in range(win[0], win[1]):
				var x := -size * 0.5 + i * cell
				var k := j * m + i
				var kk: int = (j - j0) * (win[1] - win[0]) + i - win[0]
				fscore[kk] = mn.get_noise_2d((x + ox) * 1.7 + 500.0, (z + oz) * 1.7) * 0.6 + mn.get_noise_2d((x + ox), (z + oz)) * 0.4 \
					- smoothstep(20.0, 34.0, slope[k]) * 0.3 + (0.2 if rd[k] < 60.0 else 0.0) * 0.5
				if under[k] == 0 and j % 4 == 0 and i % 4 == 0:
					# (without what a river adds: drawing a river then leaves the line between
					# wood and open ground where it was, and only the land near it changes)
					land_scores.append(fscore[kk] - (0.1 if rd[k] < 60.0 else 0.0))
		return [fscore, land_scores]
	var fscore: PackedFloat32Array
	var land_scores: PackedFloat32Array
	if again:
		win[0] = mini(span[0], span[1])
		win[1] = span[1]
		fscore = _redo(scoring, dirty, m, [prev._fscore], [1], win[0], win[1])[0]
		for j in range(0, m, 4):
			for i in range(0, m, 4):
				if under[j * m + i] == 0:
					land_scores.append(fscore[j * m + i] - (0.1 if rd[j * m + i] < 60.0 else 0.0))
	else:
		win[0] = 0
		win[1] = m
		var p2 := VistaJobs.bands(m, scoring)
		fscore = VistaJobs.join(p2, 0)
		land_scores = VistaJobs.join(p2, 1)
	land_scores.sort()
	var f_thresh := 1e9
	if land_scores.size() > 0 and forest_cover > 0.001:
		f_thresh = land_scores[clampi(int((1.0 - forest_cover) * land_scores.size()), 0, land_scores.size() - 1)]
		# (in steps: a small edit to the land then leaves the line between wood and open
		# ground where it was, so only the part of the map that was edited changes)
		f_thresh = snappedf(f_thresh, 0.004)

	var zones_p := {}
	if nat6:
		zones_p = {"hm": hm, "slope": slope, "rd": rd, "water_d": water_d, "under": under, "steep": steep, "cliff_d": cliff_d,
			"cliff_src": cliff_src, "fscore": fscore, "paint": paint, "mn": mn, "pn": pn, "m": m, "size": size, "cell": cell,
			"ox": ox, "oz": oz, "moist_bias": moist_bias, "river_half": river_half, "any_water": any_water, "shore_w": shore_w,
			"river_dry": river_dry, "cliff_spread": cliff_spread, "desert": desert, "coastal": coastal, "has_water": has_water,
			"wl": wl, "tree_line": tree_line, "snow_line": snow_line, "rock_slope": rock_slope, "f_thresh": f_thresh}
	var zoning := func(j0: int, j1: int) -> Array:
		if nat6:
			return nat6.mask_zones(zones_p, j0, j1, win[0], win[1])
		var c: int = (j1 - j0) * (win[1] - win[0])
		var zone := PackedByteArray(); zone.resize(c)
		var wood := PackedFloat32Array(); wood.resize(c)
		var wet := PackedFloat32Array(); wet.resize(c)
		var foot := PackedFloat32Array(); foot.resize(c)
		var top := PackedFloat32Array(); top.resize(c)
		var shore := PackedFloat32Array(); shore.resize(c)
		for j in range(j0, j1):
			var z := -size * 0.5 + j * cell
			for i in range(win[0], win[1]):
				var x := -size * 0.5 + i * cell
				var k := j * m + i
				var kk: int = (j - j0) * (win[1] - win[0]) + i - win[0]
				var hv := hm[k]
				var s := slope[k]
				var moist := clampf(mn.get_noise_2d((x + ox), (z + oz)) * 0.55 + 0.5 + (moist_bias - 0.5) * 0.8, 0.0, 1.0)
				var near_river := 1.0 - smoothstep(river_half, river_half + 40.0, rd[k])
				moist = clampf(moist + near_river * 0.25, 0.0, 1.0)
				var wd := water_d[k] if any_water else 1e9
				var lake_near := 1.0 - smoothstep(0.0, 30.0, wd)
				moist = clampf(moist + lake_near * 0.25, 0.0, 1.0)

				# shore and river bank wetness
				var w := 0.0
				if any_water and under[k] == 0:
					w = 1.0 - smoothstep(0.0, shore_w, wd)
					shore[kk] = 1.0 - smoothstep(0.0, shore_w * 2.5, wd)
				if not river_dry:
					w = maxf(w, 1.0 - smoothstep(river_half, river_half + shore_w, rd[k]))
				if under[k] == 1:
					w = 1.0
				wet[kk] = w

				# cliffs
				if steep[k] == 0 and cliff_d[k] < cliff_spread:
					var f := 1.0 - cliff_d[k] / cliff_spread
					if hv < cliff_src[k] - 1.5:
						foot[kk] = f * (0.6 + pn.get_noise_2d((x + ox), (z + oz)) * 0.4)
					else:
						top[kk] = f
				elif steep[k] == 1:
					top[kk] = 0.0

				# automatic zone
				var zid := Z_MEADOW
				if desert:
					zid = Z_DESERT
					if moist > 0.55 or near_river > 0.4:
						zid = Z_SCRUB
				if not desert and fscore[k] > f_thresh and s < 34.0:
					zid = Z_WOODLAND
				if not desert and moist > 0.78 and s < 6.0 and (near_river > 0.3 or lake_near > 0.3):
					zid = Z_WETLAND
				if hv > tree_line + pn.get_noise_2d((x + ox) * 0.3, (z + oz) * 0.3) * 12.0:
					zid = Z_ALPINE
				if coastal and has_water and wd < 26.0 + mn.get_noise_2d((x + ox) * 3.0, (z + oz) * 3.0) * 14.0 and hv < wl + 4.0:
					zid = Z_SAND
				if s > rock_slope + 8.0 or hv > snow_line + 30.0:
					zid = Z_ROCK
				if paint.size() == m * m and paint[k] > 0:
					zid = paint[k] - 1
				zone[kk] = zid
				wood[kk] = 1.0 if zid == Z_WOODLAND else 0.0
		return [zone, wood, wet, foot, top, shore]
	var zone: PackedByteArray
	var wood: PackedFloat32Array
	var wet: PackedFloat32Array
	var foot: PackedFloat32Array
	var top: PackedFloat32Array
	var shore: PackedFloat32Array
	var zone_all := not again
	if again:
		_mark(fscore, prev._fscore, m, 1, dirty, span)
		_mark(paint, prev._paint, m, 1, dirty, span)
		# (if the line between wood and open land moved, that can change any cell)
		if f_thresh != float(prev._thresh) or _count(dirty) * maxi(int(span[1]) - int(span[0]), 0) > m * m * 6 / 10:
			zone_all = true
	if not zone_all:
		win[0] = mini(span[0], span[1])
		win[1] = span[1]
		var z3 := _redo(zoning, dirty, m, [prev.zone, prev._wood, prev.wet, prev.foot, prev._top, prev._shore], [1, 1, 1, 1, 1, 1], win[0], win[1])
		zone = z3[0]
		wood = z3[1]
		wet = z3[2]
		foot = z3[3]
		top = z3[4]
		shore = z3[5]
	else:
		win[0] = 0
		win[1] = m
		var p3 := VistaJobs.bands(m, zoning)
		zone = VistaJobs.join(p3, 0)
		wood = VistaJobs.join(p3, 1)
		wet = VistaJobs.join(p3, 2)
		foot = VistaJobs.join(p3, 3)
		top = VistaJobs.join(p3, 4)
		shore = VistaJobs.join(p3, 5)
	if progress.is_valid(): progress.call(0.82)

	# forest density with soft edges
	var edge_look: int = r.forest_edge_look
	var edge_w: float = float(r.forest_edge_width) * [1.0, 0.35, 1.8][clampi(edge_look, 0, 2)]
	var dens_a: PackedFloat32Array
	var dens: PackedFloat32Array
	if again and (prev._dens_a as PackedFloat32Array).size() == m * m:
		dens_a = _reblur(wood, prev._wood, prev._dens_a, m, int(edge_w * 0.5 / cell))
		dens = _reblur(dens_a, prev._dens_a, prev.density, m, int(edge_w * 0.25 / cell))
	else:
		dens_a = blur(wood, m, int(edge_w * 0.5 / cell))
		dens = blur(dens_a, m, int(edge_w * 0.25 / cell))

	# --- layer weights and edge masks
	var shore_look: int = r.shore_look
	var cliff_look: int = r.cliff_look
	var path_look: int = r.path_look
	# (in C++ where the native library is loaded: the same weights, to the last bit)
	var nat := VistaFast.native()
	var natp := {}
	if nat:
		natp = {"zone": zone, "under": under, "slope": slope, "hm": hm, "dens": dens, "foot": foot, "top": top, "wet": wet,
			"surf": surf, "shore": shore, "rd": rd, "pd": pd, "rdd": rdd, "pn": pn, "zones": zones, "m": m, "size": size,
			"cell": cell, "ox": ox, "oz": oz, "rock_slope": rock_slope, "river_half": river_half, "river_dry": river_dry,
			"shore_w": shore_w, "path_half": path_half, "road_half": road_half, "snow_line": snow_line,
			"cliff_look": cliff_look, "shore_look": shore_look, "path_look": path_look}
	var weighing := func(j0: int, j1: int) -> Array:
		if nat:
			return nat.weigh(natp, j0, j1, win[0], win[1])
		var c: int = (j1 - j0) * (win[1] - win[0])
		var splat0 := PackedByteArray(); splat0.resize(c * 4)
		var splat1 := PackedByteArray(); splat1.resize(c * 4)
		var edges := PackedByteArray(); edges.resize(c * 4)
		var grass_out := PackedFloat32Array(); grass_out.resize(c)
		var wts := PackedFloat32Array(); wts.resize(8)
		for j in range(j0, j1):
			var z := -size * 0.5 + j * cell
			for i in range(win[0], win[1]):
				var x := -size * 0.5 + i * cell
				var k := j * m + i
				var kk: int = (j - j0) * (win[1] - win[0]) + i - win[0]
				var zid := zone[k]
				var s := slope[k]
				var hv := hm[k]
				wts.fill(0.0)
				var de := dens[k]
				var breakup := pn.get_noise_2d((x + ox), (z + oz))
				match zid:
					Z_MEADOW: wts[0] = 1.0
					Z_WOODLAND: wts[0] = 0.4
					Z_SCRUB:
						wts[0] = 0.4; wts[7] = 0.5; wts[3] = 0.25
					Z_ROCK:
						wts[2] = 1.0; wts[5] = 0.3
					Z_SAND: wts[4] = 1.0
					Z_WETLAND:
						wts[0] = 0.7; wts[3] = 0.35
					Z_ALPINE:
						wts[0] = 0.6; wts[5] = 0.3; wts[2] = 0.2
					Z_DESERT:
						wts[7] = 1.0; wts[4] = 0.35 + breakup * 0.3
					_:
						if zid >= 8 and zid - 8 < zones.size():
							var zw: Array = zones[zid - 8].get("weights", [1, 0, 0, 0, 0, 0, 0, 0])
							for q in 8:
								wts[q] = float(zw[q]) * (1.0 + breakup * 0.25)
				# forest floor follows the smoothed density
				wts[1] += de * 1.4
				wts[0] *= (1.0 - de * 0.85)
				# steepness exposes rock
				var rk := smoothstep(rock_slope, rock_slope + 14.0, s + breakup * 6.0)
				wts[2] += rk * 2.5
				# cliff feet and tops
				if foot[k] > 0.0:
					match cliff_look:
						0: wts[5] += foot[k] * 1.6
						1: wts[5] += foot[k] * 0.8; wts[2] += foot[k] * 0.5
						2: wts[5] += foot[k] * 0.4; wts[3] += foot[k] * 0.3
				wts[2] += top[k] * 0.35
				# shores
				var w := wet[k]
				if under[k] == 1:
					var depth_f := clampf((surf[k] - hv) / 3.0, 0.0, 1.0)
					wts.fill(0.0)
					wts[5] = 0.5 + depth_f * 0.3
					wts[4] = 0.6 - depth_f * 0.3
					wts[3] = 0.3
				elif shore[k] > 0.0:
					var sh := shore[k]
					match shore_look:
						0: wts[4] += sh * 2.0
						1: wts[5] += sh * 1.6; wts[4] += sh * 0.3
						2: wts[3] += sh * 0.8; wts[0] += sh * 0.4
				# river bed and banks
				var rdk := rd[k]
				if rdk < river_half + 2.0:
					var bedf := 1.0 - smoothstep(river_half * 0.6, river_half + 2.0, rdk)
					if river_dry:
						wts[4] += bedf * 2.5; wts[5] += bedf * 1.0
					else:
						wts[5] += bedf * 1.3; wts[3] += bedf * 1.3
				elif not river_dry and rdk < river_half + shore_w * 1.5:
					wts[3] += (1.0 - smoothstep(river_half, river_half + shore_w * 1.5, rdk)) * 0.6
				if not river_dry and rdk >= river_half + 2.0 and rdk < river_half + 26.0:
					# The sides of the river's cut are steep, and steep ground is given bare rock
					# and scree: a pale band along both banks that reads as a track beside the
					# water. River banks are earth, held by roots and overgrown: most of that
					# stone gives way to soil and the growth around it.
					var bank := (1.0 - smoothstep(river_half + 12.0, river_half + 26.0, rdk)) * 0.8
					var stone := (wts[2] + wts[5] + wts[4]) * bank
					wts[2] *= 1.0 - bank
					wts[5] *= 1.0 - bank
					wts[4] *= 1.0 - bank
					wts[3] += stone * 0.5
					wts[1] += stone * 0.25
					wts[0] += stone * 0.25
				# paths: worn tread in the middle, trampled margin
				var tread := 1.0 - smoothstep(path_half * 0.55, path_half + 0.3 + breakup * 0.4, pd[k])
				if tread > 0.0:
					match path_look:
						0: wts[3] += tread * 3.0
						1: wts[5] += tread * 3.0
						2: wts[2] += tread * 2.0; wts[5] += tread * 1.0
				# road shoulders: gravel verge, then a trodden strip
				var shoulder := 1.0 - smoothstep(road_half + 0.4, road_half + 2.6 + breakup * 0.6, rdd[k])
				if shoulder > 0.0:
					wts[5] += shoulder * 1.4
					wts[3] += shoulder * 0.5
				# snow above the snow line
				var snow := smoothstep(snow_line - 8.0, snow_line + 20.0, hv + breakup * 10.0) * (1.0 - smoothstep(38.0, 55.0, s))
				wts[6] += snow * 3.0
				var sum := 0.0
				for q in 8:
					wts[q] = maxf(wts[q], 0.0)
					sum += wts[q]
				if sum < 0.001:
					wts[0] = 1.0
					sum = 1.0
				var kk4 := kk * 4
				for q in 4:
					splat0[kk4 + q] = int(clampf(wts[q] / sum, 0.0, 1.0) * 255.0)
					splat1[kk4 + q] = int(clampf(wts[q + 4] / sum, 0.0, 1.0) * 255.0)
				# grass coverage
				var g := (wts[0] / sum) * 1.15 + (wts[7] / sum) * 0.25
				if zid >= 8 and zid - 8 < zones.size():
					g = float(zones[zid - 8].get("grass_cover", 0.8))
				g *= (1.0 - tread) * (1.0 - rk) * (1.0 - snow) * (1.0 - shoulder)
				if under[k] == 1:
					g = 0.0
				if not river_dry and rdk < river_half + 0.5:
					g = 0.0
				g *= clampf(1.0 - de * 0.7, 0.0, 1.0)
				grass_out[kk] = clampf(g, 0.0, 1.0)
				edges[kk4] = int(clampf(w, 0.0, 1.0) * 255.0)
				edges[kk4 + 1] = int(clampf(tread, 0.0, 1.0) * 255.0)
				edges[kk4 + 2] = int(clampf(de * 0.35, 0.0, 1.0) * 255.0)
				edges[kk4 + 3] = int(clampf(g, 0.0, 1.0) * 255.0)
		return [splat0, splat1, edges, grass_out]
	var splat0: PackedByteArray
	var splat1: PackedByteArray
	var edges: PackedByteArray
	var grass_out: PackedFloat32Array
	if again:
		_mark(zone, prev.zone, m, 1, dirty, span)
		_mark(wet, prev.wet, m, 1, dirty, span)
		_mark(foot, prev.foot, m, 1, dirty, span)
		_mark(top, prev._top, m, 1, dirty, span)
		_mark(shore, prev._shore, m, 1, dirty, span)
		_mark(dens, prev.density, m, 1, dirty, span)
	var cells_again := _count(dirty) * maxi(int(span[1]) - int(span[0]), 0)
	if again and cells_again <= m * m * 6 / 10:
		win[0] = mini(span[0], span[1])
		win[1] = span[1]
		var w4 := _redo(weighing, dirty, m, [prev.splat0, prev.splat1, prev.edges, prev.grass], [4, 4, 4, 1], win[0], win[1])
		splat0 = w4[0]
		splat1 = w4[1]
		edges = w4[2]
		grass_out = w4[3]
	else:
		win[0] = 0
		win[1] = m
		cells_again = m * m
		var p4 := VistaJobs.bands(m, weighing)
		splat0 = VistaJobs.join(p4, 0)
		splat1 = VistaJobs.join(p4, 1)
		edges = VistaJobs.join(p4, 2)
		grass_out = VistaJobs.join(p4, 3)
	if progress.is_valid(): progress.call(0.88)

	return {
		"m": m, "cell": cell, "zone": zone, "density": dens, "slope": slope, "wet": wet,
		"foot": foot, "under": under, "river_dist": rd, "path_dist": pd, "road_dist": rdd, "surf": surf, "feature_dist": fdm, "heights": hm,
		"water_dist": water_d, "grass": grass_out,
		"splat0": splat0, "splat1": splat1, "edges": edges,
		# (kept for the next build, which may only need to work out part of the map again)
		"_sig": sig, "_steep": steep, "_cliff_d": cliff_d, "_cliff_src": cliff_src, "_fscore": fscore, "_thresh": f_thresh,
		"_wood": wood, "_top": top, "_shore": shore, "_dens_a": dens_a, "_paint": paint,
		"_redone": cells_again,
	}


## Adds leaf litter around tree bases into the edges texture (blue channel).
static func add_litter(masks: Dictionary, trees: Array, size: float, radius: float) -> void:
	if radius <= 0.05:
		return
	var m: int = masks.m
	var cell: float = masks.cell
	var edges: PackedByteArray = masks.edges
	var rc := radius / cell
	var ir := int(ceil(rc))
	for t in trees:
		var p: Vector3 = t
		var ci := (p.x + size * 0.5) / cell
		var cj := (p.z + size * 0.5) / cell
		for j in range(int(cj) - ir, int(cj) + ir + 1):
			if j < 0 or j >= m:
				continue
			for i in range(int(ci) - ir, int(ci) + ir + 1):
				if i < 0 or i >= m:
					continue
				var d := Vector2(i - ci, j - cj).length() / maxf(rc, 0.01)
				if d >= 1.0:
					continue
				var idx := (j * m + i) * 4 + 2
				var v := edges[idx] + int((1.0 - d) * (1.0 - d) * 200.0)
				edges[idx] = mini(v, 255)


const LAYER_COLORS := [Color(0.36, 0.46, 0.2), Color(0.22, 0.3, 0.13), Color(0.52, 0.5, 0.47), Color(0.47, 0.37, 0.25),
	Color(0.82, 0.74, 0.54), Color(0.57, 0.55, 0.51), Color(0.94, 0.96, 0.99), Color(0.74, 0.54, 0.35)]


## A small top-down map for the dock: ground colours, hill shading, water, rivers and roads.
static func overview(mk: Dictionary, size: float, wl: float, res: int, river_half: float, road_half: float) -> PackedByteArray:
	var m: int = mk.m
	var hm: PackedFloat32Array = mk.heights
	var s0: PackedByteArray = mk.splat0
	var s1: PackedByteArray = mk.splat1
	var dens: PackedFloat32Array = mk.density
	var rd: PackedFloat32Array = mk.river_dist
	var pd: PackedFloat32Array = mk.path_dist
	var road: PackedFloat32Array = mk.get("road_dist", PackedFloat32Array())
	var cell: float = mk.cell
	var nat := VistaFast.native7()
	if nat != null:
		var made: PackedByteArray = nat.call("overview", mk, PackedColorArray(LAYER_COLORS), size, wl, res, river_half, road_half)
		if made.size() == res * res * 3:
			return made
	var out := PackedByteArray()
	out.resize(res * res * 3)
	var f := float(m - 1) / float(res - 1)
	var px_m := size / float(res)
	for j in res:
		var mj := clampi(int(j * f), 1, m - 2)
		for i in res:
			var mi := clampi(int(i * f), 1, m - 2)
			var k := mj * m + mi
			var c := Color(0, 0, 0)
			for q in 4:
				c += LAYER_COLORS[q] * (s0[k * 4 + q] / 255.0)
				c += LAYER_COLORS[q + 4] * (s1[k * 4 + q] / 255.0)
			c = c.lerp(Color(0.12, 0.24, 0.1), dens[k] * 0.55)
			var dx := (hm[k + 1] - hm[k - 1]) / (2.0 * cell)
			var dz := (hm[k + m] - hm[k - m]) / (2.0 * cell)
			var shade := clampf(0.85 - (dx + dz) * 0.9, 0.35, 1.3)
			c = c * shade
			if wl > -999.0 and hm[k] < wl:
				c = c.lerp(Color(0.13, 0.32, 0.45), clampf(0.55 + (wl - hm[k]) * 0.08, 0.0, 0.9))
			if river_half > 0.0 and rd[k] < maxf(river_half, px_m * 0.7):
				c = Color(0.18, 0.4, 0.55)
			if road.size() == m * m and road[k] < maxf(road_half, px_m * 0.7):
				c = Color(0.28, 0.28, 0.3)
			elif pd[k] < maxf(1.2, px_m * 0.5):
				c = c.lerp(Color(0.75, 0.62, 0.42), 0.8)
			var o := (j * res + i) * 3
			out[o] = int(clampf(c.r, 0.0, 1.0) * 255.0)
			out[o + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
			out[o + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
	return out

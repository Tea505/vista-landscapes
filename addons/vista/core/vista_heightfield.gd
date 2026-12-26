@tool
class_name VistaHeightfield
extends RefCounted
## Height generation: noise, landforms, hydraulic erosion, rivers and paths.
## Pure data, safe to run on a worker thread. Grid index = j * n + i,
## local x = -size/2 + i * spacing, z = -size/2 + j * spacing.


# ------------------------------------------------------------------ helpers
static func sample(h: PackedFloat32Array, n: int, size: float, x: float, z: float) -> float:
	var sp := size / float(n - 1)
	var fx := clampf((x + size * 0.5) / sp, 0.0, n - 1.001)
	var fz := clampf((z + size * 0.5) / sp, 0.0, n - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var k := j * n + i
	var a := lerpf(h[k], h[k + 1], tx)
	var b := lerpf(h[k + n], h[k + n + 1], tx)
	return lerpf(a, b, tz)


static func resample(h: PackedFloat32Array, from_n: int, to_n: int) -> PackedFloat32Array:
	if from_n == to_n:
		return h.duplicate()
	var img := Image.create_from_data(from_n, from_n, false, Image.FORMAT_RF, h.to_byte_array())
	img.resize(to_n, to_n, Image.INTERPOLATE_CUBIC)
	return img.get_data().to_float32_array()


## The meandering line that valleys and the automatic river follow. It is defined in world
## coordinates (see VistaRecipe.world_offset) so neighbouring maps share one river.
static func guide_curve(r: Dictionary) -> PackedVector2Array:
	var size: float = r.map_size
	var off: Vector2 = r.get("world_offset", Vector2.ZERO)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(r.seed) * 7919 + 17
	var noise := FastNoiseLite.new()
	noise.seed = int(r.seed) + 101
	noise.frequency = 2.2 / size
	noise.fractal_octaves = 3
	var amp: float = size * 0.16 * float(r.river_meander)
	var phase := rng.randf() * TAU
	var x0 := rng.randf_range(-0.12, 0.12) * size
	var pts := PackedVector2Array()
	var z_end := size * 0.5 + 30.0
	var lake: bool = r.preset == "lake_basin" and off == Vector2.ZERO
	if lake:
		z_end = -size * 0.05
	var z := -size * 0.5 - 30.0
	while z <= z_end:
		var wz := z + off.y
		var t := wz / size
		var x := x0 + sin(t * TAU * 1.1 + phase) * amp * 0.6 + noise.get_noise_1d(wz) * amp
		if lake:
			x *= clampf(-z / (size * 0.3), 0.0, 1.0)
		pts.append(Vector2(x - off.x, z))
		z += 4.0
	return pts


static func _curve_dist(curve: PackedVector2Array, x: float, z: float) -> float:
	# The curve is sampled every 4 m along z, so look up the nearest few samples.
	var z0 := curve[0].y
	var k := int((z - z0) / 4.0)
	var best := 1e9
	if k >= curve.size():
		return Vector2(x, z).distance_to(curve[curve.size() - 1])
	for o in range(-6, 7):
		var q := k + o
		if q < 0 or q >= curve.size():
			continue
		var d := Vector2(x, z).distance_to(curve[q])
		if d < best:
			best = d
	return best


# ------------------------------------------------------------------ base landform
static func generate_base(r: Dictionary, progress: Callable = Callable(), gpu: bool = false) -> PackedFloat32Array:
	var size: float = r.map_size
	var n: int = VistaRecipe.res_for(size, int(r.detail))
	var q: int = int(r.erosion_quality)
	var e: int = [193, 257, 385][clampi(q, 0, 2)]
	if size >= 1024.0 and q > 0:
		e = [193, 385, 513][clampi(q, 0, 2)]
	var use_gpu: bool = gpu and bool(r.get("gpu_erosion", true)) and float(r.erosion) > 0.001
	if use_gpu:
		# the graphics card can afford to erode at full resolution
		e = n
	var seed: int = r.seed
	var curve := guide_curve(r)
	var off: Vector2 = r.get("world_offset", Vector2.ZERO)
	var ox := off.x
	var oz := off.y

	var hills := FastNoiseLite.new()
	hills.seed = seed
	hills.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	hills.frequency = 1.0 / float(r.feature_size)
	hills.fractal_type = FastNoiseLite.FRACTAL_FBM
	hills.fractal_octaves = 6
	hills.fractal_gain = lerpf(0.35, 0.62, float(r.roughness))
	hills.domain_warp_enabled = float(r.warp) > 0.01
	hills.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	hills.domain_warp_amplitude = float(r.warp) * float(r.feature_size) * 0.35
	hills.domain_warp_frequency = 0.6 / float(r.feature_size)
	hills.domain_warp_fractal_type = FastNoiseLite.DOMAIN_WARP_FRACTAL_PROGRESSIVE
	hills.domain_warp_fractal_octaves = 3

	var ridge := FastNoiseLite.new()
	ridge.seed = seed + 11
	ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ridge.frequency = 0.9 / float(r.feature_size)
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridge.fractal_octaves = 4
	ridge.fractal_gain = 0.42
	ridge.domain_warp_enabled = true
	ridge.domain_warp_amplitude = float(r.feature_size) * 0.25
	ridge.domain_warp_frequency = 0.8 / float(r.feature_size)

	var plateau := FastNoiseLite.new()
	plateau.seed = seed + 23
	plateau.frequency = 1.4 / float(r.feature_size)
	plateau.fractal_octaves = 4
	plateau.fractal_gain = 0.45

	var coastn := FastNoiseLite.new()
	coastn.seed = seed + 31
	coastn.frequency = 3.0 / size
	coastn.fractal_octaves = 4

	var base_h: float = r.base_height
	var relief: float = r.relief
	var ridges: float = r.ridges
	var vdepth: float = r.valley_depth
	var vwidth: float = r.valley_width
	var bdepth: float = r.basin_depth
	var coast: float = r.coast_amount
	var steps: int = r.mesa_steps
	var mesa_h: float = r.mesa_height
	var alpine: bool = r.preset == "alpine_valley"
	var island: float = r.get("island_amount", 0.0)
	var volcano: float = r.get("volcano_height", 0.0)
	var crater: float = r.get("crater_depth", 0.0)
	var canyon: float = r.get("canyon_depth", 0.0)
	var canyon_w: float = r.get("canyon_width", 120.0)
	var seams0: int = int(r.get("seam_sides", 0))
	var tkey := Vector2i(roundi(ox / size), roundi(oz / size))
	var forms := landform_centres(tile_seed(seed, tkey), size, int(r.get("island_count", 1)))
	# islands in world space; a map joined to others also counts its neighbours' islands, so the
	# sea and the shores run on across the join
	var islands := world_islands(seed, size, int(r.get("island_count", 1)), tkey, seams0 != 0)
	var vcenter: Vector2 = forms.volcano
	if not has_volcano(seed, tkey):
		volcano = 0.0
	var vrad := size * 0.46
	var crad := vrad * 0.19

	var sp := size / float(e - 1)
	# (in C++ where version 6 of the native library is loaded: the same land, to the last bit)
	var nat6 := VistaFast.native6()
	var land_p := {}
	if nat6:
		land_p = {"hills": hills, "ridge": ridge, "plateau": plateau, "coastn": coastn, "curve": curve, "e": e, "size": size, "sp": sp,
			"ox": ox, "oz": oz, "base_h": base_h, "relief": relief, "ridges": ridges, "vdepth": vdepth, "vwidth": vwidth, "bdepth": bdepth,
			"coast": coast, "steps": steps, "mesa_h": mesa_h, "alpine": alpine, "island": island, "volcano": volcano, "crater": crater,
			"canyon": canyon, "canyon_w": canyon_w, "vcenter": vcenter, "vrad": vrad, "crad": crad, "islands": islands}
	# every row stands alone, so the rows are shared out between the processor's cores
	var shape_rows := func(j0: int, j1: int) -> Array:
		if nat6:
			var made: Array = nat6.land_rows(land_p, j0, j1)
			if made.size() == 1:
				return made
		var o := PackedFloat32Array()
		o.resize((j1 - j0) * e)
		for j in range(j0, j1):
			var z := -size * 0.5 + j * sp
			for i in e:
				var x := -size * 0.5 + i * sp
				var v := (hills.get_noise_2d(x + ox, z + oz) * 0.5 + 0.5)
				var hh := base_h + v * relief * (1.0 - ridges * 0.6)
				if ridges > 0.0:
					var rv := ridge.get_noise_2d(x + ox, z + oz) * 0.5 + 0.5
					hh += smoothstep(0.0, 1.0, rv) * rv * relief * ridges
				if vdepth > 0.0 or alpine:
					hh += valley_shape(_curve_dist(curve, x, z), vdepth, vwidth, alpine, relief)
				if bdepth > 0.0:
					var rr := Vector2(x, z).length() / (size * 0.4)
					hh -= bdepth * (1.0 - smoothstep(0.0, 1.0, rr))
					hh += bdepth * 0.3 * smoothstep(0.85, 1.3, rr)
				if steps > 0:
					var p := plateau.get_noise_2d(x + ox, z + oz) * 0.5 + 0.5
					for s in steps:
						var th := 0.42 + float(s) * 0.11
						hh += mesa_h / float(steps) * smoothstep(th - 0.012, th + 0.012, p)
				if coast > 0.0:
					hh = coast_shape(hh, x + ox, z + oz, size, coast, coastn)
				if volcano > 0.0:
					var vd := Vector2(x, z).distance_to(vcenter)
					var ang := atan2(z - vcenter.y, x - vcenter.x)
					var gully := coastn.get_noise_2d(ang * 120.0, vd * 0.6) * 0.18
					var outer := volcano * pow(1.0 - smoothstep(crad * 0.65, vrad, vd), 1.35) * (1.0 + gully)
					var inner := crater * pow(1.0 - smoothstep(crad * 0.2, crad, vd), 0.9)
					hh += outer - inner
				if canyon > 0.0:
					hh -= canyon_cut(_curve_dist(curve, x, z), x + ox, z + oz, canyon, canyon_w, coastn)
				if island > 0.0:
					hh = island_shape(hh, x + ox, z + oz, islands, island, coastn)
				o[(j - j0) * e + i] = hh
		return [o]
	var h: PackedFloat32Array = VistaJobs.join(VistaJobs.bands(e, shape_rows), 0)
	if progress.is_valid():
		progress.call(0.25)

	# an imported height map, blended in before or after erosion
	var imp := PackedFloat32Array()
	var imp_res: int = int(r.get("import_res", 0))
	var imp_s: float = float(r.get("import_strength", 1.0))
	if imp_res > 1 and not PackedByteArray(r.get("import_data", PackedByteArray())).is_empty():
		imp = PackedByteArray(r.import_data).decompress(imp_res * imp_res * 4, FileAccess.COMPRESSION_ZSTD).to_float32_array()
		if bool(r.get("import_erode", true)):
			var ie := resample(imp, imp_res, e)
			for k in h.size():
				h[k] = lerpf(h[k], ie[k], imp_s)

	if float(r.erosion) > 0.001:
		var gpu_done := false
		if use_gpu:
			gpu_done = VistaGpuErosion.erode(h, e, seed, float(r.erosion), q, progress)
		if not gpu_done:
			if e > 513:
				# too big for the CPU: erode a smaller copy and add back the change
				var small_e := 385 if q < 2 else 513
				var sm := resample(h, e, small_e)
				var sm0 := sm.duplicate()
				_erode(sm, small_e, seed, float(r.erosion), q, progress)
				for k in sm.size():
					sm[k] -= sm0[k]
				var dif := resample(sm, small_e, e)
				for k in h.size():
					h[k] += dif[k]
			else:
				_erode(h, e, seed, float(r.erosion), q, progress)

	var out := resample(h, e, n)
	if not imp.is_empty() and not bool(r.get("import_erode", true)):
		var inn := resample(imp, imp_res, n)
		for k in out.size():
			out[k] = lerpf(out[k], inn[k], imp_s)

	# Fine detail on top of the eroded shape, stronger on steep ground.
	var fine: float = r.fine_detail
	if fine > 0.001:
		var fn := FastNoiseLite.new()
		fn.seed = seed + 57
		fn.frequency = 1.0 / 18.0
		fn.fractal_octaves = 4
		fn.fractal_gain = 0.5
		var spn := size / float(n - 1)
		var fine_p := {}
		if nat6:
			fine_p = {"out": out, "fn": fn, "n": n, "size": size, "spn": spn, "ox": ox, "oz": oz, "fine": fine}
		var fine_rows := func(j0: int, j1: int) -> Array:
			if nat6:
				var made: Array = nat6.fine_rows(fine_p, j0, j1)
				if made.size() == 1:
					return made
			var o := PackedFloat32Array()
			o.resize((j1 - j0) * n)
			for j in range(maxi(j0, 1), mini(j1, n - 1)):
				var z := -size * 0.5 + j * spn
				for i in range(1, n - 1):
					var k := j * n + i
					var gx := (out[k + 1] - out[k - 1]) / (2.0 * spn)
					var gz := (out[k + n] - out[k - n]) / (2.0 * spn)
					var steep := clampf(sqrt(gx * gx + gz * gz), 0.0, 1.5)
					o[k - j0 * n] = fn.get_noise_2d(-size * 0.5 + i * spn + ox, z + oz) * fine * (0.35 + steep * 0.6)
			return [o]
		var add: PackedFloat32Array = VistaJobs.join(VistaJobs.bands(n, fine_rows), 0)
		if progress.is_valid():
			progress.call(0.7)
		if nat6:
			out = nat6.add_to(out, add)
		else:
			for k in n * n:
				out[k] += add[k]

	var seams: int = int(r.get("seam_sides", 0))
	if seams != 0:
		var forms_ctx := {"curve": curve, "vdepth": vdepth, "vwidth": vwidth, "alpine": alpine, "coast": coast,
			"canyon": canyon, "canyon_w": canyon_w, "island": island, "islands": islands, "coastn": coastn}
		_blend_seams(out, n, size, r, seams, hills, ridge, plateau, forms_ctx)
	unearthly_forms(out, n, size, r)
	return out


## Landforms from stories rather than from geology, set in world space (so joined maps
## agree where they meet): fields of craters and forests of stone spires.
static func unearthly_forms(h: PackedFloat32Array, n: int, size: float, r: Dictionary) -> void:
	var seed: int = int(r.seed)
	var off: Vector2 = r.get("world_offset", Vector2.ZERO)
	var sp := size / float(n - 1)
	var craters: float = float(r.get("crater_amount", 0.0))
	if craters > 0.001:
		var cs: float = maxf(float(r.get("crater_size", 60.0)), 8.0)
		# big ones, then a peppering of small ones over them
		for pass_i in 2:
			var R0: float = cs if pass_i == 0 else cs * 0.3
			var cell := R0 * 2.4
			for f in _cell_features(seed + 911 + pass_i * 37, off, size, cell, clampf(craters * (0.75 if pass_i == 0 else 0.6), 0.0, 1.0), R0 * 1.6):
				var R: float = R0 * lerpf(0.4, 1.0, f.z)
				var depth := R * lerpf(0.22, 0.32, fposmod(f.z * 7.3, 1.0))
				var c := Vector2(f.x, f.y)
				var i0 := clampi(int((c.x - R * 1.7 + size * 0.5) / sp), 0, n - 1)
				var i1 := clampi(int((c.x + R * 1.7 + size * 0.5) / sp) + 1, 0, n - 1)
				var j0 := clampi(int((c.y - R * 1.7 + size * 0.5) / sp), 0, n - 1)
				var j1 := clampi(int((c.y + R * 1.7 + size * 0.5) / sp) + 1, 0, n - 1)
				for j in range(j0, j1 + 1):
					for i in range(i0, i1 + 1):
						var d := Vector2(-size * 0.5 + i * sp, -size * 0.5 + j * sp).distance_to(c) / R
						if d >= 1.7:
							continue
						var bowl := -depth * (1.0 - d * d) if d < 1.0 else 0.0
						var rim := depth * 0.38 * exp(-pow((d - 1.0) / 0.22, 2.0))
						h[j * n + i] += bowl * (1.0 - smoothstep(0.85, 1.0, d) * 0.5) + rim
	var spires: float = float(r.get("spire_amount", 0.0))
	if spires > 0.001:
		var sh: float = maxf(float(r.get("spire_height", 45.0)), 4.0)
		var wob := FastNoiseLite.new()
		wob.seed = seed + 77
		wob.frequency = 1.0 / 9.0
		for f in _cell_features(seed + 1543, off, size, 64.0, clampf(spires, 0.0, 1.0), 26.0):
			var c := Vector2(f.x, f.y)
			var hgt := sh * lerpf(0.35, 1.0, f.z)
			var R := maxf(hgt * lerpf(0.16, 0.28, fposmod(f.z * 5.1, 1.0)), sp * 2.5)
			var flat_top := fposmod(f.z * 3.7, 1.0) < 0.35      # some are stacks with a level top
			var i0 := clampi(int((c.x - R * 1.6 + size * 0.5) / sp), 0, n - 1)
			var i1 := clampi(int((c.x + R * 1.6 + size * 0.5) / sp) + 1, 0, n - 1)
			var j0 := clampi(int((c.y - R * 1.6 + size * 0.5) / sp), 0, n - 1)
			var j1 := clampi(int((c.y + R * 1.6 + size * 0.5) / sp) + 1, 0, n - 1)
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					var px := -size * 0.5 + i * sp
					var pz := -size * 0.5 + j * sp
					var d := Vector2(px, pz).distance_to(c) / R
					d *= 1.0 + wob.get_noise_2d(px + off.x, pz + off.y) * 0.35
					if d >= 1.6:
						continue
					var up: float
					if flat_top:
						up = hgt * 0.7 * (1.0 - smoothstep(0.45, 1.0, d)) + hgt * 0.06 * (1.0 - smoothstep(1.0, 1.6, d))
					else:
						up = hgt * pow(maxf(1.0 - d / 1.05, 0.0), 1.7) + hgt * 0.07 * (1.0 - smoothstep(0.6, 1.6, d))
					h[j * n + i] += up


## Features scattered on a world-space grid of `cell` metres: those that can reach into
## this map (within `reach` of it). Each is (x, z in map space, a random 0..1).
static func _cell_features(seed: int, off: Vector2, size: float, cell: float, chance: float, reach: float) -> Array:
	var out := []
	var x0 := int(floor((off.x - size * 0.5 - reach) / cell))
	var x1 := int(floor((off.x + size * 0.5 + reach) / cell))
	var z0 := int(floor((off.y - size * 0.5 - reach) / cell))
	var z1 := int(floor((off.y + size * 0.5 + reach) / cell))
	var rng := RandomNumberGenerator.new()
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			rng.seed = hash(Vector3i(cx, cz, seed))
			if rng.randf() > chance:
				continue
			var wx := (cx + rng.randf_range(0.2, 0.8)) * cell
			var wz := (cz + rng.randf_range(0.2, 0.8)) * cell
			out.append(Vector3(wx - off.x, wz - off.y, rng.randf()))
	return out


## The seed for the landforms of one tile of a joined world (the middle tile keeps the map's own).
static func tile_seed(seed: int, key: Vector2i) -> int:
	return seed if key == Vector2i.ZERO else absi(hash([seed, key.x, key.y])) % 2147483647


## In a joined world, roughly one tile in four has a volcano (the middle one always does).
static func has_volcano(seed: int, key: Vector2i) -> bool:
	return key == Vector2i.ZERO or absi(hash([seed, key.x, key.y, 7])) % 4 == 0


## Island centres and radii in world space for the tile `key` (and its neighbours when joined).
static func world_islands(seed: int, size: float, count: int, key: Vector2i, joined: bool) -> Array:
	var out := []
	var rng := 1 if joined else 0
	for dj in range(-rng, rng + 1):
		for di in range(-rng, rng + 1):
			var k := key + Vector2i(di, dj)
			var f := landform_centres(tile_seed(seed, k), size, count)
			for isl in f.islands:
				out.append([(isl[0] as Vector2) + Vector2(k) * size, isl[1]])
	return out


static func valley_shape(d: float, vdepth: float, vwidth: float, alpine: bool, relief: float) -> float:
	var t := clampf(d / (vwidth * 0.5), 0.0, 1.0)
	var u := 1.0 - t * t
	var out := -(vdepth * u * u * (3.0 - 2.0 * u) * 0.5 + vdepth * u * 0.5)
	if alpine:
		out += relief * 0.55 * smoothstep(vwidth * 0.4, vwidth * 1.7, d)
	return out


## A coastline along the world's east-west axis (sea to the south). wx, wz are world positions.
static func coast_shape(hh: float, wx: float, wz: float, size: float, coast: float, coastn: FastNoiseLite) -> float:
	var ct := wz / (size * 0.5) + coastn.get_noise_2d(wx, wz) * 0.45
	var landf := 1.0 - smoothstep(-0.15, 0.55, ct)
	return lerpf(hh, hh * landf - 14.0 * smoothstep(0.1, 0.9, ct), coast)


static func canyon_cut(cd: float, wx: float, wz: float, canyon: float, canyon_w: float, coastn: FastNoiseLite) -> float:
	var ct2 := cd / (canyon_w * 0.5) + coastn.get_noise_2d(wx * 2.0, wz * 2.0) * 0.12
	var depth_f := 1.0 - smoothstep(0.35, 1.1, ct2)
	# ledges in the walls, like layered rock
	var steps_c := 5.0
	var stepped := (floorf(depth_f * steps_c) + smoothstep(0.7, 1.0, fposmod(depth_f * steps_c, 1.0))) / steps_c
	return canyon * stepped


static func island_shape(hh: float, wx: float, wz: float, islands: Array, island: float, coastn: FastNoiseLite) -> float:
	var m := 0.0
	var nz := coastn.get_noise_2d(wx, wz) * 0.3
	for isl in islands:
		var c: Vector2 = isl[0]
		var rr: float = Vector2(wx, wz).distance_to(c) / float(isl[1]) + nz
		m = maxf(m, 1.0 - smoothstep(0.25, 1.0, rr))
	return lerpf(hh, hh * m - 22.0 * (1.0 - m), island)


## Pulls the ground near joined edges towards a height every neighbour computes the same
## way (noise only, in world coordinates), so neighbouring maps meet without a seam.
static func _blend_seams(h: PackedFloat32Array, n: int, size: float, r: Dictionary, seams: int,
		hills: FastNoiseLite, ridge: FastNoiseLite, plateau: FastNoiseLite, f: Dictionary = {}) -> void:
	var off: Vector2 = r.get("world_offset", Vector2.ZERO)
	var band := clampf(size * 0.14, 40.0, 140.0)
	var sp := size / float(n - 1)
	var fn := FastNoiseLite.new()
	fn.seed = int(r.seed) + 57
	fn.frequency = 1.0 / 18.0
	fn.fractal_octaves = 4
	fn.fractal_gain = 0.5
	var base_h: float = r.base_height
	var relief: float = r.relief
	var ridges: float = r.ridges
	var steps: int = r.mesa_steps
	var mesa_h: float = r.mesa_height
	var fine: float = r.fine_detail
	var half := size * 0.5
	for j in n:
		var z := -half + j * sp
		for i in n:
			var x := -half + i * sp
			var d := 1e9
			if seams & 1: d = minf(d, z + half)
			if seams & 2: d = minf(d, half - z)
			if seams & 4: d = minf(d, half - x)
			if seams & 8: d = minf(d, x + half)
			if d >= band:
				continue
			var wx := x + off.x
			var wz := z + off.y
			var e := base_h + (hills.get_noise_2d(wx, wz) * 0.5 + 0.5) * relief * (1.0 - ridges * 0.6)
			if ridges > 0.0:
				var rv := ridge.get_noise_2d(wx, wz) * 0.5 + 0.5
				e += smoothstep(0.0, 1.0, rv) * rv * relief * ridges
			if steps > 0:
				var p := plateau.get_noise_2d(wx, wz) * 0.5 + 0.5
				for s in steps:
					var th := 0.42 + float(s) * 0.11
					e += mesa_h / float(steps) * smoothstep(th - 0.012, th + 0.012, p)
			# the landforms that run on across joins (valleys, canyons, the coast, islands)
			if not f.is_empty():
				if float(f.vdepth) > 0.0 or bool(f.alpine):
					e += valley_shape(_curve_dist(f.curve, x, z), f.vdepth, f.vwidth, f.alpine, relief)
				if float(f.coast) > 0.0:
					e = coast_shape(e, wx, wz, size, f.coast, f.coastn)
				if float(f.canyon) > 0.0:
					e -= canyon_cut(_curve_dist(f.curve, x, z), wx, wz, f.canyon, f.canyon_w, f.coastn)
				if float(f.island) > 0.0:
					e = island_shape(e, wx, wz, f.islands, f.island, f.coastn)
			e += fn.get_noise_2d(wx, wz) * fine * 0.6
			var w := 1.0 - smoothstep(0.0, band, d)
			h[j * n + i] = lerpf(h[j * n + i], e, w)


# ------------------------------------------------------------------ hydraulic erosion
static func _erode(h: PackedFloat32Array, e: int, seed: int, strength: float, quality: int, progress: Callable) -> void:
	# (in C++ where the native library is loaded: the same terrain, many times quicker)
	var nat := VistaFast.native()
	if nat:
		var res: PackedFloat32Array = nat.erode(h, e, seed, strength, quality)
		h.clear()
		h.append_array(res)
		if progress.is_valid():
			progress.call(0.55)
		return
	var lo := INF
	var hi := -INF
	for v in h:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var scale := maxf(hi - lo, 1.0)
	for k in h.size():
		h[k] = (h[k] - lo) / scale

	var droplets := int(e * e * [0.35, 0.7, 1.0][clampi(quality, 0, 2)] * clampf(strength, 0.0, 1.5))
	var inertia := 0.05
	var cap_factor := 4.0
	var min_cap := 0.01
	var erode_speed := 0.3
	var deposit_speed := 0.3
	var evaporate := 0.015
	var gravity := 4.0
	var max_life := 32
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 31 + 7
	# 3x3 erosion brush
	var bo := PackedInt32Array([-e - 1, -e, -e + 1, -1, 0, 1, e - 1, e, e + 1])
	var bw := PackedFloat64Array([0.05, 0.1, 0.05, 0.1, 0.4, 0.1, 0.05, 0.1, 0.05])
	var lim := float(e - 2)

	for d in droplets:
		var px := rng.randf_range(1.0, lim)
		var py := rng.randf_range(1.0, lim)
		var dx := 0.0
		var dy := 0.0
		var speed := 1.0
		var water := 1.0
		var sed := 0.0
		for life in max_life:
			var ix := int(px)
			var iy := int(py)
			var fx := px - ix
			var fy := py - iy
			var k := iy * e + ix
			var h00 := h[k]
			var h10 := h[k + 1]
			var h01 := h[k + e]
			var h11 := h[k + e + 1]
			var gx := (h10 - h00) * (1.0 - fy) + (h11 - h01) * fy
			var gy := (h01 - h00) * (1.0 - fx) + (h11 - h10) * fx
			var hcur := h00 * (1.0 - fx) * (1.0 - fy) + h10 * fx * (1.0 - fy) + h01 * (1.0 - fx) * fy + h11 * fx * fy
			dx = dx * inertia - gx * (1.0 - inertia)
			dy = dy * inertia - gy * (1.0 - inertia)
			var l := sqrt(dx * dx + dy * dy)
			if l < 1e-6:
				var a := rng.randf() * TAU
				dx = cos(a)
				dy = sin(a)
			else:
				dx /= l
				dy /= l
			px += dx
			py += dy
			if px < 1.0 or py < 1.0 or px >= lim or py >= lim:
				break
			var nix := int(px)
			var niy := int(py)
			var nfx := px - nix
			var nfy := py - niy
			var nk := niy * e + nix
			var hnew := h[nk] * (1.0 - nfx) * (1.0 - nfy) + h[nk + 1] * nfx * (1.0 - nfy) + h[nk + e] * (1.0 - nfx) * nfy + h[nk + e + 1] * nfx * nfy
			var dh := hnew - hcur
			var cap := maxf(-dh * speed * water * cap_factor, min_cap)
			if sed > cap or dh > 0.0:
				var amt := minf(dh, sed) if dh > 0.0 else (sed - cap) * deposit_speed
				sed -= amt
				h[k] += amt * (1.0 - fx) * (1.0 - fy)
				h[k + 1] += amt * fx * (1.0 - fy)
				h[k + e] += amt * (1.0 - fx) * fy
				h[k + e + 1] += amt * fx * fy
			else:
				var amt := minf((cap - sed) * erode_speed, -dh)
				for b in 9:
					var kk: int = k + bo[b]
					var take := minf(amt * bw[b], h[kk])
					h[kk] -= take
					sed += take
			speed = sqrt(maxf(speed * speed - dh * gravity, 0.0))
			water *= (1.0 - evaporate)
		if progress.is_valid() and d % 4000 == 0:
			progress.call(0.25 + 0.3 * float(d) / maxf(droplets, 1))

	# one light smoothing pass to remove droplet speckle
	var src := h.duplicate()
	for j in range(1, e - 1):
		for i in range(1, e - 1):
			var k := j * e + i
			h[k] = src[k] * 0.6 + (src[k - 1] + src[k + 1] + src[k - e] + src[k + e]) * 0.1
	for k in h.size():
		h[k] = h[k] * scale + lo


## Reads a height map file (EXR, HDR, PNG, JPG, WEBP, or 16-bit RAW/R16) and maps it to metres.
## Returns {"data": PackedByteArray (compressed float32), "res": int} or {} on failure.
## Where the islands and the volcano of a map sit (the same for a given seed and size).
static func landform_centres(seed: int, size: float, island_count: int) -> Dictionary:
	var lrng := RandomNumberGenerator.new()
	lrng.seed = seed * 31 + 5
	var islands := []
	var icount: int = maxi(island_count, 1)
	var arc_a := Vector2(lrng.randf_range(-0.36, -0.3), lrng.randf_range(-0.3, 0.3)) * size
	var arc_b := Vector2(lrng.randf_range(0.3, 0.36), lrng.randf_range(-0.3, 0.3)) * size
	for c in icount:
		var t := 0.5 if icount == 1 else float(c) / (icount - 1)
		var pos := arc_a.lerp(arc_b, t) + Vector2(0, sin(t * PI * 1.5) * size * 0.16)
		if icount == 1:
			pos = Vector2(lrng.randf_range(-0.05, 0.05), lrng.randf_range(-0.05, 0.05)) * size
		var rad := size * (0.47 if icount == 1 else lrng.randf_range(0.24, 0.34) / sqrt(float(icount)))
		islands.append([pos, rad])
	var vcenter := Vector2(lrng.randf_range(-0.06, 0.06), lrng.randf_range(-0.06, 0.06)) * size
	return {"islands": islands, "volcano": vcenter}


static func load_height_file(path: String, min_h: float, max_h: float) -> Dictionary:
	var vals := PackedFloat32Array()
	var res := 0
	var ext := path.get_extension().to_lower()
	if ext in ["r16", "raw"]:
		var bytes := FileAccess.get_file_as_bytes(path)
		var count := bytes.size() / 2
		res = int(sqrt(float(count)))
		if res * res != count or res < 2:
			return {}
		vals.resize(count)
		for k in count:
			vals[k] = bytes.decode_u16(k * 2) / 65535.0
	else:
		var img := Image.new()
		if img.load(path) != OK:
			var tex = load(path) if ResourceLoader.exists(path) else null
			if tex is Texture2D:
				img = tex.get_image()
			if img == null or img.is_empty():
				return {}
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RF)
		var w := img.get_width()
		var hgt := img.get_height()
		res = mini(w, hgt)
		if w != hgt:
			img.crop(res, res)
		vals = img.get_data().to_float32_array()
		var lo := INF
		var hi := -INF
		for v in vals:
			lo = minf(lo, v)
			hi = maxf(hi, v)
		var rr := maxf(hi - lo, 1e-6)
		for k in vals.size():
			vals[k] = (vals[k] - lo) / rr
	var target := clampi(res, 2, 1025)
	if res != target:
		vals = resample(vals, res, target)
		res = target
	for k in vals.size():
		vals[k] = lerpf(min_h, max_h, vals[k])
	return {"data": vals.to_byte_array().compress(FileAccess.COMPRESSION_ZSTD), "res": res}


# ------------------------------------------------------------------ ponds
## Finds the level at which the hollow around (x, z) would overflow. Returns a height in metres,
## or NAN if the point is not in a hollow.
static func pond_spill_level(h: PackedFloat32Array, n: int, size: float, x: float, z: float, max_cells: int = 200000) -> float:
	var sp := size / float(n - 1)
	var i0 := clampi(int(roundf((x + size * 0.5) / sp)), 0, n - 1)
	var j0 := clampi(int(roundf((z + size * 0.5) / sp)), 0, n - 1)
	var start := j0 * n + i0
	var heap := _Heap.new()
	var seen := PackedByteArray()
	seen.resize(n * n)
	heap.push(h[start], start)
	seen[start] = 1
	var level := h[start]
	var raised := false
	var count := 0
	while not heap.empty():
		var k := heap.pop()
		var hk := h[k]
		if hk > level:
			level = hk
			raised = true
		elif raised and hk < level - 0.05:
			# the water has found its way out over the lowest rim
			return level
		count += 1
		if count > max_cells:
			return NAN
		var i := k % n
		var j := k / n
		if i == 0 or j == 0 or i == n - 1 or j == n - 1:
			# spills off the map edge
			return level if raised else NAN
		for nb in [k - 1, k + 1, k - n, k + n]:
			if seen[nb] == 0:
				seen[nb] = 1
				heap.push(h[nb], nb)
	return NAN


## The cells below `level` connected to (x, z). Returns {"cells": PackedInt32Array, "rect": Rect2i}.
static func pond_cells(h: PackedFloat32Array, n: int, size: float, x: float, z: float, level: float) -> Dictionary:
	var sp := size / float(n - 1)
	var i0 := clampi(int(roundf((x + size * 0.5) / sp)), 0, n - 1)
	var j0 := clampi(int(roundf((z + size * 0.5) / sp)), 0, n - 1)
	var start := j0 * n + i0
	var cells := PackedInt32Array()
	if h[start] >= level:
		return {"cells": cells, "rect": Rect2i()}
	var seen := PackedByteArray()
	seen.resize(n * n)
	var stack := PackedInt32Array([start])
	seen[start] = 1
	var lo := Vector2i(i0, j0)
	var hi := Vector2i(i0, j0)
	while stack.size() > 0:
		var k := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		cells.append(k)
		var i := k % n
		var j := k / n
		lo = Vector2i(mini(lo.x, i), mini(lo.y, j))
		hi = Vector2i(maxi(hi.x, i), maxi(hi.y, j))
		for nb in [k - 1, k + 1, k - n, k + n]:
			if nb < 0 or nb >= n * n or seen[nb] == 1:
				continue
			if (nb == k - 1 and i == 0) or (nb == k + 1 and i == n - 1):
				continue
			seen[nb] = 1
			if h[nb] < level:
				stack.append(nb)
	return {"cells": cells, "rect": Rect2i(lo, hi - lo + Vector2i.ONE)}


class _Heap:
	var keys := PackedFloat32Array()
	var vals := PackedInt32Array()

	func empty() -> bool:
		return vals.is_empty()

	func push(key: float, val: int) -> void:
		keys.append(key)
		vals.append(val)
		var i := vals.size() - 1
		while i > 0:
			var p := (i - 1) >> 1
			if keys[p] <= keys[i]:
				break
			var tk := keys[p]; keys[p] = keys[i]; keys[i] = tk
			var tv := vals[p]; vals[p] = vals[i]; vals[i] = tv
			i = p

	func pop() -> int:
		var top := vals[0]
		var last := vals.size() - 1
		keys[0] = keys[last]
		vals[0] = vals[last]
		keys.resize(last)
		vals.resize(last)
		var i := 0
		while true:
			var l := i * 2 + 1
			var r := l + 1
			var m := i
			if l < last and keys[l] < keys[m]:
				m = l
			if r < last and keys[r] < keys[m]:
				m = r
			if m == i:
				break
			var tk := keys[m]; keys[m] = keys[i]; keys[i] = tk
			var tv := vals[m]; vals[m] = vals[i]; vals[i] = tv
			i = m
		return top


static func level_for_fill(h: PackedFloat32Array, fill: float) -> float:
	var smp := PackedFloat32Array()
	var stride := maxi(1, h.size() / 40000)
	for k in range(0, h.size(), stride):
		smp.append(h[k])
	smp.sort()
	return smp[clampi(int(fill * smp.size()), 0, smp.size() - 1)]


# ------------------------------------------------------------------ rivers and paths
static func resample_polyline(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.size() < 2:
		return pts.duplicate()
	out.append(pts[0])
	var carry := 0.0
	for s in range(1, pts.size()):
		var a := pts[s - 1]
		var b := pts[s]
		var seg := a.distance_to(b)
		var t := step - carry
		while t <= seg:
			out.append(a.lerp(b, t / seg))
			t += step
		carry = seg - (t - step)
	if out[out.size() - 1].distance_to(pts[pts.size() - 1]) > step * 0.3:
		out.append(pts[pts.size() - 1])
	return out


## Lowers the ground along each river. Returns surface lines for the water meshes:
## [{ "points": PackedVector3Array, "width": float }]. Fills river_dist (metres).
static func carve_rivers(h: PackedFloat32Array, n: int, size: float, lines: Array, width: float,
		depth: float, water_level: float, dry: bool, river_dist: PackedFloat32Array, seams: int = 0) -> Array:
	var sp := size / float(n - 1)
	var surfaces := []
	# the nearest river to each cell: distance, water surface there, waterline and ribbon edge
	var near_d := PackedFloat32Array()
	var near_y := PackedFloat32Array()
	var near_w := PackedFloat32Array()
	var near_e := PackedFloat32Array()
	if not dry:
		near_d.resize(n * n)
		near_d.fill(1e9)
		near_y.resize(n * n)
		near_w.resize(n * n)
		near_e.resize(n * n)
	for line in lines:
		var pts := resample_polyline(line, maxf(sp * 2.0, 2.0))
		if pts.size() < 2:
			continue
		# smoothed ground along the line
		var g := PackedFloat32Array()
		g.resize(pts.size())
		for s in pts.size():
			g[s] = sample(h, n, size, pts[s].x, pts[s].y)
		var gs := g.duplicate()
		for s in pts.size():
			var acc := 0.0
			var c := 0
			for o in range(-4, 5):
				var q := clampi(s + o, 0, pts.size() - 1)
				acc += g[q]
				c += 1
			gs[s] = acc / c
		# start the river at whichever end is higher
		if gs[0] < gs[gs.size() - 1]:
			pts.reverse()
			gs.reverse()
			g.reverse()
		var bed := PackedFloat32Array()
		bed.resize(pts.size())
		bed[0] = gs[0] - depth
		for s in range(1, pts.size()):
			bed[s] = minf(bed[s - 1] - 0.004 * sp * 2.0, gs[s] - depth)
		if seams != 0:
			# near an edge joined to another map, the bed follows the ground where the river
			# crosses the join, which both maps see the same, so the river and its banks meet
			# their continuation without a step
			var band := clampf(size * 0.12, 30.0, 90.0)
			var half_m := size * 0.5
			for s in pts.size():
				var q := pts[s]
				var d := 1e9
				var proj := q
				if seams & 1 and absf(q.y + half_m) < d:
					d = absf(q.y + half_m)
					proj = Vector2(q.x, -half_m)
				if seams & 2 and absf(half_m - q.y) < d:
					d = absf(half_m - q.y)
					proj = Vector2(q.x, half_m)
				if seams & 4 and absf(half_m - q.x) < d:
					d = absf(half_m - q.x)
					proj = Vector2(half_m, q.y)
				if seams & 8 and absf(q.x + half_m) < d:
					d = absf(q.x + half_m)
					proj = Vector2(-half_m, q.y)
				if d < band:
					var gp := sample(h, n, size, proj.x, proj.y)
					bed[s] = lerpf(bed[s], gp - depth, 1.0 - smoothstep(band * 0.5, band, d))
		# Steep stretches become steps of calm pools and short falls (as mountain streams
		# are), instead of one long tilted sheet of water.
		var step_len := maxf(sp * 2.0, 2.0)
		var stepped := bed.duplicate()
		for s in range(1, pts.size()):
			var s0 := maxi(s - 4, 0)
			var s1 := mini(s + 4, pts.size() - 1)
			var grade := (bed[s0] - bed[s1]) / maxf(float(s1 - s0) * step_len, 0.1)
			if grade > 0.05:
				var stp := clampf(grade * 8.0, 0.35, 1.0)
				stepped[s] = floorf(bed[s] / stp) * stp
			stepped[s] = minf(stepped[s], stepped[s - 1] - 0.0005)
		if seams == 0:
			bed = stepped
		# on coarse height maps a narrow river would fall between the samples: keep the
		# channel at least a few samples wide
		var w_eff := maxf(width, sp * 3.2)
		var half := w_eff * 0.5
		var reach := half + w_eff * 1.2 + 8.0
		var cut := {}
		var bank_slope := 0.32
		var waterline := half + 0.22 * depth
		var edge := half + 0.6 * depth + 1.0
		var wys := PackedFloat32Array()
		wys.resize(pts.size())
		# where the river reaches a lake or the sea: its own surface would be under the
		# water there, or the line has run out past the shore (the smoothed ground along
		# the line lags behind the real shore)
		var mouth_s := -1
		for s in pts.size():
			wys[s] = bed[s] + depth * 0.82
			if mouth_s < 0 and water_level > -999.0 and (wys[s] <= water_level + 0.08 or g[s] < water_level - 0.1):
				mouth_s = s
			if mouth_s >= 0:
				wys[s] = water_level - 0.06
		# (in C++ where version 6 of the native library is loaded: the same cut, to the last
		# bit. It gives back the cells it changed, which are written into the grids here.)
		var nat_r := VistaFast.native6()
		var cut_done := false
		if nat_r:
			var got: Dictionary = nat_r.river_cut({"h": h, "n": n, "size": size, "pts": pts, "bed": bed, "wys": wys, "reach": reach, "half": half,
				"depth": depth, "bank_slope": bank_slope, "waterline": waterline, "edge": edge, "dry": dry, "river_dist": river_dist,
				"near_d": near_d, "near_y": near_y, "near_w": near_w, "near_e": near_e})
			if got.has("h_idx"):
				cut_done = true
				var ri: PackedInt32Array = got.rd_idx
				var rv: PackedFloat32Array = got.rd_val
				for q in ri.size():
					river_dist[ri[q]] = rv[q]
				var hi: PackedInt32Array = got.h_idx
				var hv: PackedFloat32Array = got.h_val
				for q in hi.size():
					h[hi[q]] = hv[q]
				if not dry:
					near_d = got.near_d
					near_y = got.near_y
					near_w = got.near_w
					near_e = got.near_e
		if not cut_done:
			for s in range(1, pts.size()):
				var a := pts[s - 1]
				var b := pts[s]
				var i0 := clampi(int((minf(a.x, b.x) - reach + size * 0.5) / sp), 0, n - 1)
				var i1 := clampi(int((maxf(a.x, b.x) + reach + size * 0.5) / sp) + 1, 0, n - 1)
				var j0 := clampi(int((minf(a.y, b.y) - reach + size * 0.5) / sp), 0, n - 1)
				var j1 := clampi(int((maxf(a.y, b.y) + reach + size * 0.5) / sp) + 1, 0, n - 1)
				var ab := b - a
				var len2 := maxf(ab.length_squared(), 1e-6)
				for j in range(j0, j1 + 1):
					var z := -size * 0.5 + j * sp
					for i in range(i0, i1 + 1):
						var x := -size * 0.5 + i * sp
						var p := Vector2(x, z)
						var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
						var dist := p.distance_to(a + ab * t)
						if dist > reach:
							continue
						var k := j * n + i
						if dist < river_dist[k]:
							river_dist[k] = dist
						if not dry and dist < near_d[k]:
							near_d[k] = dist
							near_y[k] = lerpf(wys[s - 1], wys[s], t)
							near_w[k] = waterline
							near_e[k] = edge
						var bh := lerpf(bed[s - 1], bed[s], t)
						var target: float
						if dist < half:
							var u := dist / half
							target = bh + depth * 0.75 * u * u
						else:
							target = bh + depth * 0.75 + (dist - half) * bank_slope
						if target < h[k]:
							# blend into the original slope near the outer edge; the deepest cut of
							# any segment wins, so the result does not depend on the drawing direction
							var f := 1.0 - smoothstep(reach * 0.7, reach, dist)
							var amount := (h[k] - target) * f
							if amount > float(cut.get(k, 0.0)):
								cut[k] = amount
			for k in cut:
				h[k] -= cut[k]
		if dry:
			continue
		var surf := PackedVector3Array()
		var mouth := -1
		for s in pts.size():
			var wy := wys[s]
			if s == mouth_s:
				# into the lake or sea: the river surface dips just under it and ends there,
				# so the two meet without a step or a floating edge
				surf.append(Vector3(pts[s].x, water_level - 0.04, pts[s].y))
				mouth = surf.size()
				# ...and runs on a few metres under the lake's surface, where its end is out of
				# sight: the river never thins out before it has reached the still water
				var under_dir := (pts[s] - pts[maxi(s - 2, 0)]).normalized()
				var gone := 0.0
				var q := s
				var at := pts[s]
				while gone < 9.0:
					var nxt: Vector2 = pts[q + 1] if q + 1 < pts.size() else at + under_dir * 3.0
					gone += at.distance_to(nxt)
					at = nxt
					q += 1
					surf.append(Vector3(at.x, water_level - 0.3, at.y))
				break
			surf.append(Vector3(pts[s].x, wy, pts[s].y))
		# only the part on this map: past its edge there is no channel to hold the water
		var lim := size * 0.5 + 0.5
		var first := 0
		while first < surf.size() and maxf(absf(surf[first].x), absf(surf[first].z)) > lim:
			first += 1
		var last := surf.size() - 1
		while last > first and maxf(absf(surf[last].x), absf(surf[last].z)) > lim and (mouth < 0 or last < mouth - 1):
			last -= 1
		if first > 0 or last < surf.size() - 1:
			surf = surf.slice(first, last + 1)
			if mouth > 0:
				mouth -= first
		if surf.size() > 1:
			# how steeply the water falls at each point (for white water and waterfalls)
			var steep := PackedFloat32Array()
			steep.resize(surf.size())
			var falls := PackedVector3Array()
			for k in surf.size():
				var a := surf[maxi(k - 1, 0)]
				var b := surf[mini(k + 1, surf.size() - 1)]
				var run := maxf(Vector2(b.x - a.x, b.z - a.z).length(), 0.1)
				steep[k] = clampf((a.y - b.y) / run, 0.0, 3.0)
			if mouth > 0:
				for k in range(mouth - 1, surf.size()):
					steep[k] = 0.0
				# A river that comes to the lake from a height falls into it: white water
				# down the last drop, and mist where it lands.
				var top := maxi(mouth - 2, 0)
				var drop := surf[top].y - water_level
				if drop > 0.8:
					for k in range(maxi(top - 1, 0), mouth):
						steep[k] = maxf(steep[k], clampf(drop / 2.5, 0.6, 1.6))
					falls.append(Vector3(surf[mouth - 1].x, water_level, surf[mouth - 1].z))
			for k in range(1, surf.size() - 1):
				# a fall worth its mist: at least a metre and a half down
				if steep[k] > 0.45 and steep[k + 1] <= 0.45 and surf[maxi(k - 1, 0)].y - surf[k + 1].y > 1.5:
					falls.append(surf[k + 1])
			# Where the river meets the edge of the map it carries on past it (VistaEdge cuts
			# the channel in the land out there): the spot, the way it runs, and its water.
			var outs := []
			if seams == 0:
				var near_edge := size * 0.5 - maxf(6.0, sp * 3.0)
				var back := mini(6, surf.size() - 1)
				for at in 2:
					var e := surf[0] if at == 0 else surf[surf.size() - 1]
					var q := surf[back] if at == 0 else surf[surf.size() - 1 - back]
					if maxf(absf(e.x), absf(e.z)) < near_edge or (at == 1 and mouth > 0):
						continue
					var run := Vector2(e.x - q.x, e.z - q.z)
					var dirv := run.normalized()
					var outward := Vector2(signf(e.x), 0.0) if absf(e.x) > absf(e.z) else Vector2(0.0, signf(e.z))
					if dirv.dot(outward) < 0.35:
						dirv = (dirv + outward * (0.35 - dirv.dot(outward)) * 1.6).normalized()
					var fall := (e.y - q.y) / maxf(run.length(), 0.5)
					# (upstream the water rises a little, downstream it falls a little)
					fall = clampf(fall, 0.002, 0.05) if at == 0 else clampf(fall, -0.05, -0.002)
					outs.append({"at": at, "x": e.x, "z": e.z, "dx": dirv.x, "dz": dirv.y, "y": e.y, "slope": fall, "half": half, "depth": depth})
			surfaces.append({"points": surf, "width": edge * 2.0, "steep": steep, "falls": falls, "mouth": mouth, "waterline": waterline, "out": outs})
	if not dry:
		var nat_b := VistaFast.native6()
		var soft: Array = nat_b.river_soften(h, n, near_d, near_e) if nat_b else []
		if soft.size() == 2:
			var si: PackedInt32Array = soft[0]
			var sv: PackedFloat32Array = soft[1]
			for q in si.size():
				h[si[q]] = sv[q]
		else:
			_soften_river_sides(h, n, near_d, near_e)
		var banks: Array = nat_b.river_banks(h, n, near_d, near_y, near_w, near_e, water_level) if nat_b else []
		if banks.size() == 2:
			var bi: PackedInt32Array = banks[0]
			var bv: PackedFloat32Array = banks[1]
			for q in bi.size():
				h[bi[q]] = bv[q]
		else:
			_river_banks(h, n, near_d, near_y, near_w, near_e, water_level)
	return surfaces


## Where a river is cut through higher ground the sides of the cut come out as walls a few
## height samples wide, which show as steps and blocks. The ground beside the water (from
## the edge of the water outward, as far as the cut reaches) is evened out a few times so
## the sides fall to the river as slopes.
static func _soften_river_sides(h: PackedFloat32Array, n: int, near_d: PackedFloat32Array, near_e: PackedFloat32Array) -> void:
	var cells := PackedInt32Array()
	var weight := PackedFloat32Array()
	for j in range(1, n - 1):
		var row := j * n
		for i in range(1, n - 1):
			var k := row + i
			var d := near_d[k]
			if d > 1e8 or d < near_e[k]:
				continue
			cells.append(k)
			weight.append(smoothstep(near_e[k], near_e[k] + 2.5, d))
	if cells.is_empty():
		return
	var out := PackedFloat32Array()
	out.resize(cells.size())
	for pass_i in 4:
		for c in cells.size():
			var k := cells[c]
			var av := (h[k] * 2.0 + h[k - 1] + h[k + 1] + h[k - n] + h[k + n]
				+ (h[k - n - 1] + h[k - n + 1] + h[k + n - 1] + h[k + n + 1]) * 0.5) / 8.0
			out[c] = lerpf(h[k], av, weight[c])
		for c in cells.size():
			h[cells[c]] = out[c]


## Where a river runs along a slope, the lower bank can lie below its water: raise the
## banks (from the waterline out past the edge of the water surface) just above it, so
## the water always sits in a channel and never hangs over the land. Not where the river
## meets a lake or the sea.
static func _river_banks(h: PackedFloat32Array, n: int, near_d: PackedFloat32Array, near_y: PackedFloat32Array,
		near_w: PackedFloat32Array, near_e: PackedFloat32Array, water_level: float) -> void:
	for k in n * n:
		var d := near_d[k]
		if d > 1e8 or d < near_w[k] or d > near_e[k] + 2.5:
			continue
		var wy := near_y[k]
		if water_level > -999.0 and wy < water_level + 0.3:
			continue
		var need := wy + 0.12 + (d - near_w[k]) * 0.3
		if h[k] < need:
			# fade the raise out beyond the edge of the water surface
			var f := 1.0 - smoothstep(near_e[k] + 0.5, near_e[k] + 2.5, d)
			if water_level > -999.0:
				# ...and as the river comes down to a lake or the sea: there the still water
				# takes it in, and banks built up to hold it would stand in the lake as two
				# blocks of rock, one each side of the mouth
				f *= smoothstep(water_level + 0.3, water_level + 2.2, wy)
				# (nor is the lake's own bed raised into a wall)
				f *= smoothstep(water_level - 1.2, water_level + 0.2, h[k])
			h[k] = lerpf(h[k], need, f)


## Evens out the ground under each path. Fills path_dist (metres).
static func flatten_paths(h: PackedFloat32Array, n: int, size: float, lines: Array, width: float,
		path_dist: PackedFloat32Array) -> void:
	var sp := size / float(n - 1)
	for line in lines:
		var pts := resample_polyline(line, maxf(sp, 1.0))
		if pts.size() < 2:
			continue
		var g := PackedFloat32Array()
		g.resize(pts.size())
		for s in pts.size():
			g[s] = sample(h, n, size, pts[s].x, pts[s].y)
		var gs := g.duplicate()
		var win := int(6.0 / maxf(sp, 1.0)) + 2
		for s in pts.size():
			var acc := 0.0
			var c := 0
			for o in range(-win, win + 1):
				acc += g[clampi(s + o, 0, pts.size() - 1)]
				c += 1
			gs[s] = acc / c
		var half := width * 0.5
		var reach := half + width + 2.0
		var target := PackedFloat32Array()
		target.resize(n * n)
		target.fill(INF)
		var weight := PackedFloat32Array()
		weight.resize(n * n)
		var best := PackedFloat32Array()
		best.resize(n * n)
		best.fill(1e9)
		for s in range(1, pts.size()):
			var a := pts[s - 1]
			var b := pts[s]
			var i0 := clampi(int((minf(a.x, b.x) - reach + size * 0.5) / sp), 0, n - 1)
			var i1 := clampi(int((maxf(a.x, b.x) + reach + size * 0.5) / sp) + 1, 0, n - 1)
			var j0 := clampi(int((minf(a.y, b.y) - reach + size * 0.5) / sp), 0, n - 1)
			var j1 := clampi(int((maxf(a.y, b.y) + reach + size * 0.5) / sp) + 1, 0, n - 1)
			var ab := b - a
			var len2 := maxf(ab.length_squared(), 1e-6)
			for j in range(j0, j1 + 1):
				var z := -size * 0.5 + j * sp
				for i in range(i0, i1 + 1):
					var p := Vector2(-size * 0.5 + i * sp, z)
					var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
					var dist := p.distance_to(a + ab * t)
					if dist > reach:
						continue
					var k := j * n + i
					if dist < path_dist[k]:
						path_dist[k] = dist
					if dist >= best[k]:
						continue
					best[k] = dist
					weight[k] = 1.0 - smoothstep(half, reach, dist)
					target[k] = lerpf(gs[s - 1], gs[s], t)
		for k in n * n:
			if weight[k] > 0.0:
				h[k] = lerpf(h[k], target[k], weight[k] * 0.9)


# ------------------------------------------------------------------ roads and bridges
## Grades each road (smooth profile, limited slope, kept above water) and cuts or fills the
## ground under it. Returns [{ "pts": PackedVector2Array, "y": PackedFloat32Array }].
## Fills road_dist (metres from the centre line).
static func build_roads(h: PackedFloat32Array, n: int, size: float, lines: Array, width: float,
		water_level: float, road_dist: PackedFloat32Array) -> Array:
	var sp := size / float(n - 1)
	var out := []
	var step := 2.0
	var max_grade := 0.11
	for line in lines:
		var pts := resample_polyline(line, step)
		if pts.size() < 2:
			continue
		var c := pts.size()
		var g := PackedFloat32Array()
		g.resize(c)
		for k in c:
			# the lowest point across the road width, so the road sits in the land rather than on top
			var a := pts[maxi(k - 1, 0)]
			var b := pts[mini(k + 1, c - 1)]
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x) * width * 0.5
			var hc := sample(h, n, size, pts[k].x, pts[k].y)
			var hl := sample(h, n, size, pts[k].x + side.x, pts[k].y + side.y)
			var hr := sample(h, n, size, pts[k].x - side.x, pts[k].y - side.y)
			g[k] = hc * 0.6 + (hl + hr) * 0.2
		var y := g.duplicate()
		var win := 7
		for k in c:
			var acc := 0.0
			var cnt := 0
			for o in range(-win, win + 1):
				acc += g[clampi(k + o, 0, c - 1)]
				cnt += 1
			y[k] = acc / cnt
		if water_level > -999.0:
			for k in c:
				y[k] = maxf(y[k], water_level + 1.4)
		for it in 3:
			for k in range(1, c):
				y[k] = clampf(y[k], y[k - 1] - max_grade * step, y[k - 1] + max_grade * step)
			for k in range(c - 2, -1, -1):
				y[k] = clampf(y[k], y[k + 1] - max_grade * step, y[k + 1] + max_grade * step)
		# cut and fill
		var half := width * 0.5 + 1.2
		var reach := half + 9.0
		var target := PackedFloat32Array()
		target.resize(n * n)
		var weight := PackedFloat32Array()
		weight.resize(n * n)
		var best := PackedFloat32Array()
		best.resize(n * n)
		best.fill(1e9)
		for k in range(1, c):
			var a := pts[k - 1]
			var b := pts[k]
			var i0 := clampi(int((minf(a.x, b.x) - reach + size * 0.5) / sp), 0, n - 1)
			var i1 := clampi(int((maxf(a.x, b.x) + reach + size * 0.5) / sp) + 1, 0, n - 1)
			var j0 := clampi(int((minf(a.y, b.y) - reach + size * 0.5) / sp), 0, n - 1)
			var j1 := clampi(int((maxf(a.y, b.y) + reach + size * 0.5) / sp) + 1, 0, n - 1)
			var ab := b - a
			var len2 := maxf(ab.length_squared(), 1e-6)
			for j in range(j0, j1 + 1):
				var z := -size * 0.5 + j * sp
				for i in range(i0, i1 + 1):
					var p := Vector2(-size * 0.5 + i * sp, z)
					var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
					var dist := p.distance_to(a + ab * t)
					if dist > reach:
						continue
					var kk := j * n + i
					if dist < road_dist[kk]:
						road_dist[kk] = dist
					if dist >= best[kk]:
						continue
					# the nearest stretch of road decides the height here
					best[kk] = dist
					var ty := lerpf(y[k - 1], y[k], t)
					var gap := ty - h[kk]
					# bank slope: wider when the cut or fill is deep
					var bank := clampf(absf(gap) * 1.6, 1.0, reach - half)
					var f := 1.0 - smoothstep(half, half + bank, dist)
					# deep gaps become bridges, not embankments
					f *= 1.0 - smoothstep(2.6, 4.0, gap)
					weight[kk] = f
					target[kk] = ty
		for kk in n * n:
			if weight[kk] > 0.0:
				h[kk] = lerpf(h[kk], target[kk], weight[kk])
		out.append({"pts": pts, "y": y})
	return out


## After rivers are cut, finds the stretches of each road that need a bridge.
## Adds "bridge" (PackedByteArray, 1 = on a bridge) to each road.
static func find_bridges(roads: Array, h: PackedFloat32Array, n: int, size: float, water_level: float) -> void:
	for road in roads:
		var pts: PackedVector2Array = road.pts
		var y: PackedFloat32Array = road.y
		var c := pts.size()
		var flag := PackedByteArray()
		flag.resize(c)
		for k in c:
			var gnd := sample(h, n, size, pts[k].x, pts[k].y)
			var over_water := water_level > -999.0 and gnd < water_level - 0.3
			if y[k] - gnd > 1.6 or over_water:
				flag[k] = 1
		# close small holes, then widen each span so it lands on solid ground
		for k in range(1, c - 1):
			if flag[k] == 0 and flag[k - 1] == 1 and flag[k + 1] == 1:
				flag[k] = 1
		var wide := flag.duplicate()
		for k in c:
			if flag[k] == 1:
				for o in range(-2, 3):
					wide[clampi(k + o, 0, c - 1)] = 1
		# drop spans shorter than 6 m (3 samples)
		var k := 0
		while k < c:
			if wide[k] == 1:
				var e := k
				while e < c and wide[e] == 1:
					e += 1
				if e - k < 4:
					for q in range(k, e):
						wide[q] = 0
				k = e
			else:
				k += 1
		road["bridge"] = wide


## Distance (metres) from each cell to the nearest of the lines, filled in up to `reach`.
static func line_distance(n: int, size: float, lines: Array, reach: float, dist: PackedFloat32Array) -> void:
	var sp := size / float(n - 1)
	for line in lines:
		var pts := resample_polyline(line, 2.0)
		for s in range(1, pts.size()):
			var a := pts[s - 1]
			var b := pts[s]
			var i0 := clampi(int((minf(a.x, b.x) - reach + size * 0.5) / sp), 0, n - 1)
			var i1 := clampi(int((maxf(a.x, b.x) + reach + size * 0.5) / sp) + 1, 0, n - 1)
			var j0 := clampi(int((minf(a.y, b.y) - reach + size * 0.5) / sp), 0, n - 1)
			var j1 := clampi(int((maxf(a.y, b.y) + reach + size * 0.5) / sp) + 1, 0, n - 1)
			var ab := b - a
			var len2 := maxf(ab.length_squared(), 1e-6)
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					var p := Vector2(-size * 0.5 + i * sp, -size * 0.5 + j * sp)
					var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
					var d := p.distance_to(a + ab * t)
					var k := j * n + i
					if d < dist[k]:
						dist[k] = d


# ------------------------------------------------------------------ digging
## Digs (depth > 0) or raises (depth < 0) a soft-edged crater. Returns the touched rectangle.
static func dig_into(h: PackedFloat32Array, n: int, size: float, center: Vector2, radius: float, depth: float) -> Rect2i:
	var sp := size / float(n - 1)
	var ci := (center.x + size * 0.5) / sp
	var cj := (center.y + size * 0.5) / sp
	var rc := maxf(radius / sp, 1.0)
	var i0 := clampi(int(ci - rc) - 1, 0, n - 1)
	var i1 := clampi(int(ci + rc) + 1, 0, n - 1)
	var j0 := clampi(int(cj - rc) - 1, 0, n - 1)
	var j1 := clampi(int(cj + rc) + 1, 0, n - 1)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var d := Vector2(i - ci, j - cj).length() / rc
			if d >= 1.0:
				continue
			var f := 0.5 + 0.5 * cos(d * PI)
			h[j * n + i] -= depth * f
	return Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1)


# ------------------------------------------------------------------ sculpting
const BRUSH_RAISE := 0
const BRUSH_LOWER := 1
const BRUSH_SMOOTH := 2
const BRUSH_FLATTEN := 3
const BRUSH_ROUGHEN := 4
const BRUSH_TERRACE := 5
const BRUSH_ERODE := 6
const BRUSH_NOISE := 7
const BRUSH_MOUNTAIN := 8
const BRUSH_RIDGE := 9
const BRUSH_VALLEY := 10

## Brush falloff: how the strength fades from the middle to the edge.
const FALLOFF_SOFT := 0
const FALLOFF_SMOOTH := 1
const FALLOFF_HARD := 2
const FALLOFF_FLAT := 3

static var _brush_noise: FastNoiseLite
static var _ridge_noise: FastNoiseLite


## Strength of a brush at a point: d is the distance from the middle (0..1), already shaped
## for round or square tips.
static func falloff(d: float, kind: int) -> float:
	if d >= 1.0:
		return 0.0
	match kind:
		FALLOFF_SMOOTH:
			return 1.0 - smoothstep(0.0, 1.0, d)
		FALLOFF_HARD:
			return 1.0 - smoothstep(0.82, 1.0, d)
		FALLOFF_FLAT:
			return 1.0 - smoothstep(0.55, 1.0, d)
	var f := 1.0 - d * d
	return f * f


static func _tip_dist(dx: float, dy: float, rc: float, square: bool) -> float:
	if square:
		return maxf(absf(dx), absf(dy)) / maxf(rc, 0.001)
	return Vector2(dx, dy).length() / maxf(rc, 0.001)


static func _ridged(x: float, z: float, scale: float) -> float:
	if _ridge_noise == null:
		_ridge_noise = FastNoiseLite.new()
		_ridge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_ridge_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
		_ridge_noise.fractal_octaves = 4
		_ridge_noise.fractal_gain = 0.5
		_ridge_noise.frequency = 1.0
	return _ridge_noise.get_noise_2d(x / scale, z / scale) * 0.5 + 0.5


## Applies one brush dab to `delta` given the current final heights `h`. Returns the
## touched rectangle as Rect2i in grid cells.
static func brush(delta: PackedFloat32Array, h: PackedFloat32Array, n: int, size: float, mode: int,
		center: Vector2, radius: float, strength: float, flatten_to: float, terrace_step: float,
		dt: float, fall: int = FALLOFF_SOFT, square: bool = false) -> Rect2i:
	var sp := size / float(n - 1)
	var ci := (center.x + size * 0.5) / sp
	var cj := (center.y + size * 0.5) / sp
	var rc := radius / sp
	var i0 := clampi(int(ci - rc) - 1, 1, n - 2)
	var i1 := clampi(int(ci + rc) + 1, 1, n - 2)
	var j0 := clampi(int(cj - rc) - 1, 1, n - 2)
	var j1 := clampi(int(cj + rc) + 1, 1, n - 2)
	var rate := strength * dt
	if mode == BRUSH_ERODE:
		return _erode_dab(delta, h, n, i0, i1, j0, j1, ci, cj, rc, rate)
	if _brush_noise == null:
		_brush_noise = FastNoiseLite.new()
		_brush_noise.frequency = 1.0 / 9.0
		_brush_noise.fractal_octaves = 4
	var nat := VistaFast.native7()
	if nat != null:
		# (the same dab in C++: the cells under the brush come back and are written in)
		_ridged(0.0, 0.0, 1.0)
		var got: Array = nat.call("brush", delta, h, n, size, mode, center, radius, rate, flatten_to, terrace_step, fall, square,
				_brush_noise, _ridge_noise)
		if got.size() == 3:
			var at: PackedInt32Array = got[0]
			var dv: PackedFloat32Array = got[1]
			var hv: PackedFloat32Array = got[2]
			for q in at.size():
				var k2 := at[q]
				delta[k2] = dv[q]
				h[k2] = hv[q]
			return Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var d := _tip_dist(i - ci, j - cj, rc, square)
			if d >= 1.0:
				continue
			var f := falloff(d, fall)
			var k := j * n + i
			var cur := h[k]
			var change := 0.0
			match mode:
				BRUSH_MOUNTAIN:
					# a peak that grows with the stroke, with ridges and gullies running down it
					var wx := -size * 0.5 + i * sp
					var wz := -size * 0.5 + j * sp
					var rd := Vector2(i - ci, j - cj).length() / maxf(rc, 0.001)
					var peak := pow(maxf(1.0 - rd, 0.0), 1.5)
					var rg := _ridged(wx, wz, maxf(radius * 0.45, 4.0))
					change = rate * 9.0 * peak * (0.45 + 0.75 * rg) * (f if fall != FALLOFF_SOFT else 1.0)
				BRUSH_RIDGE:
					# a sharp crest: drag it along to make a ridge or a range of hills
					var wx2 := -size * 0.5 + i * sp
					var wz2 := -size * 0.5 + j * sp
					var rd2 := Vector2(i - ci, j - cj).length() / maxf(rc, 0.001)
					var crest := pow(maxf(1.0 - rd2, 0.0), 2.2)
					change = rate * 7.0 * crest * (0.75 + 0.5 * _ridged(wx2, wz2, maxf(radius * 0.3, 3.0)))
				BRUSH_VALLEY:
					# a valley with a soft floor and smooth sides; drag along its course
					var rd3 := Vector2(i - ci, j - cj).length() / maxf(rc, 0.001)
					var bowl := 1.0 - smoothstep(0.0, 1.0, rd3)
					var avg2 := (h[k - 1] + h[k + 1] + h[k - n] + h[k + n]) * 0.25
					change = -rate * 6.0 * bowl + (avg2 - cur) * clampf(rate * 1.5 * f, 0.0, 0.5)
				BRUSH_RAISE:
					change = rate * 6.0 * f
				BRUSH_LOWER:
					change = -rate * 6.0 * f
				BRUSH_SMOOTH:
					var avg := (h[k - 1] + h[k + 1] + h[k - n] + h[k + n]) * 0.25
					change = (avg - cur) * clampf(rate * 4.0 * f, 0.0, 1.0)
				BRUSH_FLATTEN:
					change = (flatten_to - cur) * clampf(rate * 2.5 * f, 0.0, 1.0)
				BRUSH_ROUGHEN:
					var hsh := sin(float(i) * 12.9898 + float(j) * 78.233) * 43758.5453
					change = (hsh - floorf(hsh) - 0.5) * rate * 3.0 * f
				BRUSH_NOISE:
					var wx := -size * 0.5 + i * sp
					var wz := -size * 0.5 + j * sp
					change = _brush_noise.get_noise_2d(wx, wz) * rate * 5.0 * f
				BRUSH_TERRACE:
					var st := maxf(terrace_step, 0.25)
					var tgt := roundf(cur / st) * st
					change = (tgt - cur) * clampf(rate * 2.5 * f, 0.0, 1.0)
			delta[k] += change
			h[k] = cur + change
	return Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1)


## Runs a small burst of water erosion inside the brush.
static func _erode_dab(delta: PackedFloat32Array, h: PackedFloat32Array, n: int, i0: int, i1: int,
		j0: int, j1: int, ci: float, cj: float, rc: float, rate: float) -> Rect2i:
	var w := maxi(i1 - i0 + 1, j1 - j0 + 1)
	if w < 6:
		return Rect2i(i0, j0, 0, 0)
	var sub := PackedFloat32Array()
	sub.resize(w * w)
	for j in w:
		for i in w:
			sub[j * w + i] = h[clampi(j0 + j, 0, n - 1) * n + clampi(i0 + i, 0, n - 1)]
	var before := sub.duplicate()
	_erode(sub, w, randi(), clampf(rate * 6.0, 0.05, 1.5), 0, Callable())
	for j in w:
		var gj := j0 + j
		if gj > j1:
			break
		for i in w:
			var gi := i0 + i
			if gi > i1:
				break
			var d := Vector2(gi - ci, gj - cj).length() / maxf(rc, 0.001)
			if d >= 1.0:
				continue
			var f := (1.0 - d * d)
			var change := (sub[j * w + i] - before[j * w + i]) * f * f
			var k := gj * n + gi
			delta[k] += change
			h[k] += change
	return Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1)


static func raycast(h: PackedFloat32Array, n: int, size: float, from: Vector3, dir: Vector3, max_dist: float = 6000.0) -> Variant:
	if h.is_empty():
		return null
	var nat := VistaFast.native4()
	if nat:
		return nat.raycast(h, n, size, from, dir, max_dist)
	var half := size * 0.5
	var step := maxf(size / float(n - 1), 0.5)
	var t := 0.0
	# skip to the map box
	var prev_above := true
	var prev_t := 0.0
	while t < max_dist:
		var p := from + dir * t
		if absf(p.x) <= half and absf(p.z) <= half:
			var gh := sample(h, n, size, p.x, p.z)
			var above := p.y > gh
			if not above and prev_above and t > 0.0:
				var a := prev_t
				var b := t
				for it in 12:
					var m := (a + b) * 0.5
					var pm := from + dir * m
					if pm.y > sample(h, n, size, pm.x, pm.z):
						a = m
					else:
						b = m
				return from + dir * ((a + b) * 0.5)
			prev_above = above
		prev_t = t
		t += step * (1.0 + t / 400.0)
	return null



# ------------------------------------------------------------------ stamps, ramps and painted lakes
const STAMP_HILL := 0
const STAMP_MOUNTAIN := 1
const STAMP_MESA := 2
const STAMP_CRATER := 3
const STAMP_VOLCANO := 4
const STAMP_ISLAND := 5
const STAMP_BASIN := 6
const STAMP_PLATEAU := 7
const STAMP_NAMES := ["Hill", "Mountain", "Mesa", "Crater", "Volcano", "Island", "Basin (for a lake)", "Plateau"]


## Presses a whole landform into the ground in one go. `height` is how tall (or deep) it is;
## `water` is the sea level (or -1000) for islands. Returns the touched rectangle.
static func stamp(delta: PackedFloat32Array, h: PackedFloat32Array, n: int, size: float, kind: int,
		center: Vector2, radius: float, height: float, water: float, seed: int) -> Rect2i:
	var sp := size / float(n - 1)
	var ci := (center.x + size * 0.5) / sp
	var cj := (center.y + size * 0.5) / sp
	var rc := radius / sp
	var i0 := clampi(int(ci - rc) - 1, 0, n - 1)
	var i1 := clampi(int(ci + rc) + 1, 0, n - 1)
	var j0 := clampi(int(cj - rc) - 1, 0, n - 1)
	var j1 := clampi(int(cj + rc) + 1, 0, n - 1)
	var nz := FastNoiseLite.new()
	nz.seed = seed
	nz.frequency = 1.0 / maxf(radius * 0.35, 3.0)
	nz.fractal_octaves = 3
	var base := sample(h, n, size, center.x, center.y)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var x := -size * 0.5 + i * sp
			var z := -size * 0.5 + j * sp
			var wob := nz.get_noise_2d(x, z)
			var d := Vector2(i - ci, j - cj).length() / maxf(rc, 0.001) + wob * 0.08
			if d >= 1.0:
				continue
			var k := j * n + i
			var cur := h[k]
			var edge := 1.0 - smoothstep(0.8, 1.0, d)  # blend the rim into the ground
			var change := 0.0
			match kind:
				STAMP_HILL:
					var f := 1.0 - d * d
					change = height * f * f
				STAMP_MOUNTAIN:
					var peak := pow(maxf(1.0 - d, 0.0), 1.4)
					change = height * peak * (0.6 + 0.55 * _ridged(x, z, maxf(radius * 0.4, 4.0)))
				STAMP_MESA:
					var top := 1.0 - smoothstep(0.62, 0.8, d)
					change = height * (top * 0.92 + 0.08 * (1.0 - d)) + wob * height * 0.03 * top
				STAMP_CRATER:
					var rim := exp(-pow((d - 0.72) / 0.13, 2.0)) * height * 0.45
					var bowl := -height * (1.0 - smoothstep(0.0, 0.72, d))
					change = (rim + bowl) * edge
				STAMP_VOLCANO:
					var cone := height * pow(maxf(1.0 - d, 0.0), 1.25)
					var crater := height * 0.32 * (1.0 - smoothstep(0.05, 0.2, d))
					change = (cone - crater) * (1.0 + 0.15 * _ridged(x, z, maxf(radius * 0.3, 4.0)))
				STAMP_ISLAND:
					var dome := pow(1.0 - smoothstep(0.15, 1.0, d), 0.8)
					var sea := water if water > -999.0 else base
					var target := sea - 2.5 + (height + 2.5) * dome + wob * 1.5 * dome
					change = maxf(target - cur, 0.0) * edge
				STAMP_BASIN:
					var f2 := 1.0 - smoothstep(0.0, 1.0, d)
					change = -height * f2
				STAMP_PLATEAU:
					# lifts the ground to one level, keeping its small bumps
					var top2 := 1.0 - smoothstep(0.7, 1.0, d)
					change = (base + height - cur) * top2
			delta[k] += change
			h[k] = cur + change
	return Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1)


## Makes an even slope from a to b (x, y = height, z) with the given width; the sides blend into
## the ground. Raises or lowers as needed. Returns the touched rectangle.
static func ramp(delta: PackedFloat32Array, h: PackedFloat32Array, n: int, size: float, a: Vector3, b: Vector3,
		width: float) -> Rect2i:
	var sp := size / float(n - 1)
	var half := width * 0.5
	var blend := maxf(width * 0.6, 3.0)
	var lo := Vector2(minf(a.x, b.x), minf(a.z, b.z)) - Vector2.ONE * (half + blend)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.z, b.z)) + Vector2.ONE * (half + blend)
	var i0 := clampi(int((lo.x + size * 0.5) / sp), 0, n - 1)
	var i1 := clampi(int((hi.x + size * 0.5) / sp) + 1, 0, n - 1)
	var j0 := clampi(int((lo.y + size * 0.5) / sp), 0, n - 1)
	var j1 := clampi(int((hi.y + size * 0.5) / sp) + 1, 0, n - 1)
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var ab := b2 - a2
	var len2 := maxf(ab.length_squared(), 0.0001)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var q := Vector2(-size * 0.5 + i * sp, -size * 0.5 + j * sp)
			var t := clampf((q - a2).dot(ab) / len2, 0.0, 1.0)
			var on := a2 + ab * t
			var dist := q.distance_to(on)
			# round the ends a little less than the sides
			var end_d := 0.0
			var raw_t := (q - a2).dot(ab) / len2
			if raw_t < 0.0 or raw_t > 1.0:
				end_d = absf(raw_t - t) * sqrt(len2)
			dist = maxf(dist, end_d)
			if dist >= half + blend:
				continue
			var k := j * n + i
			var target := lerpf(a.y, b.y, t)
			var w := 1.0 - smoothstep(half, half + blend, dist)
			var change := (target - h[k]) * w
			delta[k] += change
			h[k] += change
	return Rect2i(i0, j0, i1 - i0 + 1, j1 - j0 + 1)


## Digs a bed for a painted lake. `mask` marks the painted cells (n × n). The water level is a
## little under the lowest ground around the painted area, so the lake never spills. Returns
## {"rect": Rect2i, "level": float, "center": Vector2} or {} when nothing was painted.
static func lake_bed(delta: PackedFloat32Array, h: PackedFloat32Array, n: int, size: float, mask: PackedByteArray,
		depth: float, shore: float) -> Dictionary:
	var sp := size / float(n - 1)
	var i0 := n
	var j0 := n
	var i1 := -1
	var j1 := -1
	for j in n:
		for i in n:
			if mask[j * n + i] != 0:
				i0 = mini(i0, i)
				i1 = maxi(i1, i)
				j0 = mini(j0, j)
				j1 = maxi(j1, j)
	if i1 < 0:
		return {}
	# the rim: unpainted cells touching painted ones
	var rim_min := INF
	for j in range(maxi(j0 - 1, 0), mini(j1 + 2, n)):
		for i in range(maxi(i0 - 1, 0), mini(i1 + 2, n)):
			var k := j * n + i
			if mask[k] != 0:
				if i == 0 or j == 0 or i == n - 1 or j == n - 1:
					rim_min = minf(rim_min, h[k])
				continue
			var touches := false
			for o in [-1, 1, -n, n]:
				var kk: int = k + o
				if kk >= 0 and kk < n * n and mask[kk] != 0:
					touches = true
			if touches:
				rim_min = minf(rim_min, h[k])
	if rim_min == INF:
		return {}
	var level := rim_min - 0.25
	# distance of each painted cell from the edge of the painting (chamfer, in metres)
	var w := i1 - i0 + 1
	var hgt := j1 - j0 + 1
	var dist := PackedFloat32Array()
	dist.resize(w * hgt)
	for jj in hgt:
		for ii in w:
			dist[jj * w + ii] = 0.0 if mask[(j0 + jj) * n + i0 + ii] == 0 else 1e9
	for pass_ in 2:
		var order_j := range(hgt) if pass_ == 0 else range(hgt - 1, -1, -1)
		var order_i := range(w) if pass_ == 0 else range(w - 1, -1, -1)
		var dj_s := -1 if pass_ == 0 else 1
		for jj: int in order_j:
			for ii: int in order_i:
				var k := jj * w + ii
				if dist[k] == 0.0:
					continue
				var best := dist[k]
				for o in [[dj_s, 0, 1.0], [0, dj_s, 1.0], [dj_s, dj_s, 1.414], [dj_s, -dj_s, 1.414]]:
					var nj: int = jj + o[0]
					var ni: int = ii + o[1]
					if nj < 0 or ni < 0 or nj >= hgt or ni >= w:
						# outside the box counts as the edge
						best = minf(best, o[2])
						continue
					best = minf(best, dist[nj * w + ni] + o[2])
				dist[k] = best
	var deepest := -1.0
	var center := Vector2.ZERO
	for jj in hgt:
		for ii in w:
			var dk := dist[jj * w + ii]
			if dk <= 0.0:
				continue
			var dm := dk * sp
			var k := (j0 + jj) * n + i0 + ii
			var bed := level - 0.15 - depth * smoothstep(0.0, maxf(shore, 0.5), dm)
			if h[k] > bed:
				var change := bed - h[k]
				delta[k] += change
				h[k] = bed
			if dm > deepest:
				deepest = dm
				center = Vector2(-size * 0.5 + (i0 + ii) * sp, -size * 0.5 + (j0 + jj) * sp)
	return {"rect": Rect2i(i0, j0, w, hgt), "level": level, "center": center}

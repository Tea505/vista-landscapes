@tool
class_name VistaScatter
extends RefCounted
## Places trees, shrubs, rocks, reeds and logs by the zone rules. Deterministic per seed.

static var CHUNK := 128.0
const KINDS := ["conifer", "broadleaf", "shrub", "rock", "talus", "reed", "log", "cliff",
	"stump", "snag", "branch", "driftwood", "boulder", "arch", "shelter", "tor", "cave"]


static func _push(out: Dictionary, kind: String, size: float, xf: Transform3D, custom: Color) -> void:
	var o := xf.origin
	if out.has("_holes"):
		# nothing grows or lies where the ground is cut away (nor right at the rim)
		var hl: PackedByteArray = out["_holes"]
		var hm: int = out["_holes_m"]
		var hi := clampi(roundi((o.x + size * 0.5) / size * (hm - 1)), 0, hm - 1)
		var hj := clampi(roundi((o.z + size * 0.5) / size * (hm - 1)), 0, hm - 1)
		for dj in range(-1, 2):
			for di in range(-1, 2):
				if hl[clampi(hj + dj, 0, hm - 1) * hm + clampi(hi + di, 0, hm - 1)] != 0:
					return
	var key := Vector2i(int((o.x + size * 0.5) / CHUNK), int((o.z + size * 0.5) / CHUNK))
	var per: Dictionary = out[kind]
	if not per.has(key):
		per[key] = PackedFloat32Array()
	var arr: PackedFloat32Array = per[key]
	var b := xf.basis
	arr.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
		custom.r, custom.g, custom.b, custom.a])
	per[key] = arr


static func _normal(h: PackedFloat32Array, n: int, size: float, x: float, z: float) -> Vector3:
	var e := size / float(n - 1)
	var hl := VistaHeightfield.sample(h, n, size, x - e, z)
	var hr := VistaHeightfield.sample(h, n, size, x + e, z)
	var hd := VistaHeightfield.sample(h, n, size, x, z - e)
	var hu := VistaHeightfield.sample(h, n, size, x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


## Tree kinds: the variant is the species (VistaTrees.CONIFERS / BROADLEAVES) plus 32 x
## its shape. Grouping and meshes go through VistaTrees.
const VARIANTS := {"conifer": 1, "broadleaf": 1}


## The slope of the ground under a tree, packed into one number for the tree shaders
## (2 + 32 x qx + qz, each 0..31 covering a gradient of -1..1): they bend the trunk base
## and roots onto it.
static func pack_slope(nrm: Vector3) -> float:
	var ny := maxf(nrm.y, 0.2)
	var gx := clampf(-nrm.x / ny, -1.0, 1.0)
	var gz := clampf(-nrm.z / ny, -1.0, 1.0)
	return 2.0 + float(clampi(roundi(gx * 15.5 + 15.5), 0, 31) * 32 + clampi(roundi(gz * 15.5 + 15.5), 0, 31))


## For tests: with keep_inputs on, the last call's inputs are kept (copies) in last_inputs.
static var keep_inputs := false
static var last_inputs := []


## The ground that is cut away (painted holes and the mouths of tunnels), as one byte a
## cell: [bytes, cells a side], or [empty, 0] where nothing is cut.
static func _holes_of(r: Dictionary, masks: Dictionary) -> Array:
	var m: int = masks.m
	var holes := PackedByteArray()
	var hm := 0
	var hres := int(r.get("holes_res", 0))
	if hres > 1 and not PackedByteArray(r.get("holes", PackedByteArray())).is_empty():
		holes = PackedByteArray(r.holes).decompress(hres * hres, FileAccess.COMPRESSION_ZSTD)
		hm = hres
	# (and where a tunnel's mouth is cut: see VistaTunnels)
	var th: PackedByteArray = r.get("_tunnel_holes", PackedByteArray())
	if th.size() == m * m:
		if hm == m:
			for q in m * m:
				if th[q] != 0:
					holes[q] = 255
		elif hm == 0:
			holes = th
			hm = m
	return [holes, hm]


static func compute(r: Dictionary, h: PackedFloat32Array, n: int, masks: Dictionary) -> Dictionary:
	var size: float = r.map_size
	CHUNK = VistaRecipe.chunk_size_for(size)
	if keep_inputs:
		last_inputs = [r.duplicate(true), h.duplicate(), n, masks.duplicate(true)]
	# (in C++ where version 5 of the native library is loaded: the same things in the same
	# places, to the last bit. A tree's species is still picked here, by VistaTrees.)
	var nat := VistaFast.native5()
	if nat:
		var cut := _holes_of(r, masks)
		var res: Dictionary = nat.scatter(r, h, n, masks, CHUNK, cut[0], cut[1], VistaTrees.pick, VistaTrees.variant_of, VistaTrees.SHAPES)
		if not res.is_empty():
			return res
	var m: int = masks.m
	var cell: float = masks.cell
	var zone: PackedByteArray = masks.zone
	var dens: PackedFloat32Array = masks.density
	var slope: PackedFloat32Array = masks.slope
	var wet: PackedFloat32Array = masks.wet
	var foot: PackedFloat32Array = masks.foot
	var under: PackedByteArray = masks.under
	var rd: PackedFloat32Array = masks.river_dist
	var pd: PackedFloat32Array = masks.path_dist
	var wl: float = r.water_level
	var has_water := wl > -999.0
	var river_half: float = float(r.river_width) * 0.5
	var path_half: float = float(r.path_width) * 0.5
	var conifer_share: float = r.conifer_share
	var tree_line: float = r.tree_line
	var preset: String = r.preset

	var out := {}
	for kd in KINDS:
		out[kd] = {}
	var cut_gd := _holes_of(r, masks)
	if int(cut_gd[1]) > 0:
		out["_holes"] = cut_gd[0]
		out["_holes_m"] = cut_gd[1]
	var zones: Array = r.get("custom_zones", [])
	var palm_share: float = r.get("palm_share", 0.0)
	var tree_kinds: PackedStringArray = r.get("tree_kinds", PackedStringArray())
	var fdist: PackedFloat32Array = masks.get("feature_dist", PackedFloat32Array())
	var has_fd := fdist.size() == m * m
	var trees_pos := []
	var rng := RandomNumberGenerator.new()

	var cellof := func(x: float, z: float) -> int:
		var i := clampi(int(roundf((x + size * 0.5) / cell)), 0, m - 1)
		var j := clampi(int(roundf((z + size * 0.5) / cell)), 0, m - 1)
		return j * m + i

	# ---------------- trees
	rng.seed = int(r.seed) * 13 + 1
	var td: float = r.tree_density
	if td > 0.0:
		var sp := 4.6
		var cnt := int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var k: int = cellof.call(x, z)
				var zid := zone[k]
				var de := dens[k]
				var p := pow(de, 1.3) * 0.62
				if zid == VistaMasks.Z_MEADOW:
					p += 0.004
				elif zid == VistaMasks.Z_SCRUB:
					p += 0.02 if preset == "desert_mesa" else 0.03
				elif zid == VistaMasks.Z_WETLAND:
					p += 0.02
				elif zid == VistaMasks.Z_ALPINE:
					p = p * 0.15 + 0.006
				elif zid == VistaMasks.Z_SAND:
					p += 0.05 * palm_share
				elif zid >= 8 and zid - 8 < zones.size():
					p = float(zones[zid - 8].get("trees", 0.0)) * 0.45
				if preset == "frostspire":
					# crystal spires and a few firs stand in the snow, where nothing else grows
					p = maxf(p, 0.035)
				p *= td * (1.0 - smoothstep(28.0, 38.0, slope[k]))
				if under[k] == 1 or wet[k] > 0.6 or rd[k] < river_half + 2.5 or pd[k] < path_half + 1.2:
					p = 0.0
				if has_fd and fdist[k] < 1.8:
					p = 0.0
				if roll >= p:
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var share := conifer_share
				if y > tree_line - 40.0:
					share = lerpf(share, 1.0, 0.7)
				if zid >= 8 and zid - 8 < zones.size():
					share = float(zones[zid - 8].get("conifer_share", share))
				var conifer := rng.randf() < share
				var chosen: PackedStringArray = tree_kinds
				if zid >= 8 and zid - 8 < zones.size():
					var zk = zones[zid - 8].get("tree_kinds", PackedStringArray())
					if zk is PackedStringArray and not (zk as PackedStringArray).is_empty():
						chosen = zk
				var palm := false
				# palms like warm, low ground near the sea
				var palm_here := palm_share * ((1.0 - smoothstep(wl + 8.0, wl + 30.0, y)) if has_water else 0.5)
				if palm_share > 0.0 and (zid == VistaMasks.Z_SAND or rng.randf() < palm_here) and (chosen.is_empty() or "palm" in chosen):
					palm = true
					conifer = false
				var near_water := (has_water and y < wl + 2.2) or rd[k] < river_half + 6.0
				var species := "palm" if palm else VistaTrees.pick(rng, conifer, preset, zid, y, tree_line, near_water, chosen)
				# every age stands in a wood: saplings, trees in their prime, a few old giants
				var sc := lerpf(0.58, 1.42, pow(rng.randf(), 0.85)) * lerpf(0.55, 1.0, smoothstep(0.15, 0.65, de))
				if zid == VistaMasks.Z_ALPINE and not species in ["dwarf pine", "larch"]:
					sc *= 0.6
				# some grow tall and slender, some broad and low; most stand straight, a few lean
				var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.8, 1.3), sc))
				var tilt := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), 0.008 + pow(rng.randf(), 4.0) * 0.15)
				var xf := Transform3D(tilt * b, Vector3(x, y - 0.12, z))
				var kv := VistaTrees.variant_of(species, rng.randi() % VistaTrees.SHAPES)
				var custom := Color(rng.randf(), pack_slope(_normal(h, n, size, x, z)), float(kv[1]), sc)
				_push(out, kv[0], size, xf, custom)
				trees_pos.append(Vector3(x, y, z))

	# ---------------- shrubs
	rng.seed = int(r.seed) * 17 + 3
	var sd: float = r.shrub_density
	var edge_look: int = r.forest_edge_look
	if sd > 0.0:
		var sp := 3.2
		var cnt := int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var k: int = cellof.call(x, z)
				var zid := zone[k]
				var de := dens[k]
				var p := 0.0
				var fringe := smoothstep(0.05, 0.3, de) * (1.0 - smoothstep(0.35, 0.65, de))
				p += fringe * [0.55, 0.12, 0.25][clampi(edge_look, 0, 2)]
				p += de * 0.05
				if zid == VistaMasks.Z_SCRUB: p += 0.3
				elif zid == VistaMasks.Z_WETLAND: p += 0.08
				elif zid == VistaMasks.Z_DESERT: p += 0.02
				elif zid == VistaMasks.Z_ALPINE: p += 0.04
				elif zid == VistaMasks.Z_MEADOW: p += 0.01
				elif zid == VistaMasks.Z_SAND: p += 0.01
				elif zid >= 8 and zid - 8 < zones.size(): p += float(zones[zid - 8].get("shrubs", 0.0)) * 0.3
				if has_fd and fdist[k] < 1.2:
					p = 0.0
				p *= sd * (1.0 - smoothstep(30.0, 40.0, slope[k]))
				if under[k] == 1 or rd[k] < river_half + 1.0 or pd[k] < path_half + 0.4:
					p = 0.0
				if roll >= p:
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var sc := rng.randf_range(0.6, 1.3)
				if zid == VistaMasks.Z_DESERT or zid == VistaMasks.Z_ALPINE:
					sc *= 0.7
				var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.8, 1.2), sc)), Vector3(x, y - 0.05, z))
				_push(out, "shrub", size, xf, Color(rng.randf(), 1.0, rng.randf(), sc))

	# ---------------- rocks and boulders
	rng.seed = int(r.seed) * 19 + 5
	var rdn: float = r.rock_density
	var cliff_look: int = r.cliff_look
	var shore_look: int = r.shore_look
	if rdn > 0.0:
		var sp := 5.5
		var cnt := int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var k: int = cellof.call(x, z)
				var zid := zone[k]
				var p := 0.0
				match zid:
					VistaMasks.Z_ROCK: p = 0.1
					VistaMasks.Z_ALPINE: p = 0.06
					VistaMasks.Z_DESERT: p = 0.02
					VistaMasks.Z_MEADOW: p = 0.006
					VistaMasks.Z_WOODLAND: p = 0.012
					VistaMasks.Z_SCRUB: p = 0.02
					VistaMasks.Z_SAND: p = 0.004
				if zid >= 8 and zid - 8 < zones.size():
					p = float(zones[zid - 8].get("rocks", 0.0)) * 0.1
				if has_fd and fdist[k] < 1.5:
					p = 0.0
				if foot[k] > 0.0 and cliff_look == 1:
					p += foot[k] * 0.35
				p *= rdn
				if rd[k] < river_half or pd[k] < path_half + 0.5 or slope[k] > 48.0:
					p = 0.0
				if roll >= p:
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var big := 1.0
				if foot[k] > 0.0 and cliff_look == 1:
					big = 1.8
				var sc := rng.randf_range(0.5, 1.6) * big
				if rng.randf() < 0.08:
					sc *= 2.2
				var nrm := _normal(h, n, size, x, z)
				var up := Vector3.UP.lerp(nrm, 0.7).normalized()
				var b := Basis(Vector3.UP, rng.randf() * TAU)
				var align := Basis(Quaternion(Vector3.UP, up))
				b = (align * b).scaled(Vector3(sc * rng.randf_range(0.8, 1.3), sc * rng.randf_range(0.55, 0.95), sc * rng.randf_range(0.8, 1.3)))
				var xf := Transform3D(b, Vector3(x, y - sc * 0.22, z))
				_push(out, "rock", size, xf, Color(rng.randf(), 0.0, rng.randf(), sc))

		# talus and pebbles: small stones at cliff feet and pebbly shores
		rng.seed = int(r.seed) * 23 + 7
		sp = 2.0
		cnt = int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var k: int = cellof.call(x, z)
				if foot[k] <= 0.0 and wet[k] <= 0.0 and zone[k] != VistaMasks.Z_ROCK and rd[k] > river_half + 1.5:
					continue
				var p := 0.0
				if foot[k] > 0.0:
					p += foot[k] * [0.55, 0.15, 0.06][clampi(cliff_look, 0, 2)]
				if has_water and shore_look == 1 and under[k] == 0 and wet[k] > 0.05:
					p += wet[k] * 0.3
				if zone[k] == VistaMasks.Z_ROCK:
					p += 0.04
				if not bool(r.river_dry) and rd[k] < river_half + 1.5 and rd[k] > river_half * 0.5:
					p += 0.15
				p *= rdn
				if pd[k] < path_half or roll >= p:
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var sc := rng.randf_range(0.12, 0.45)
				var nrm := _normal(h, n, size, x, z)
				var b := Basis(Quaternion(Vector3.UP, nrm)) * Basis(Vector3.UP, rng.randf() * TAU)
				b = b.scaled(Vector3(sc, sc * rng.randf_range(0.5, 0.9), sc * rng.randf_range(0.8, 1.2)))
				_push(out, "talus", size, Transform3D(b, Vector3(x, y - sc * 0.2, z)), Color(rng.randf(), 0.0, rng.randf(), sc))

	# ---------------- reeds
	rng.seed = int(r.seed) * 29 + 11
	var reedy := shore_look == 2
	var hm: PackedFloat32Array = masks.heights
	if sd > 0.0:
		var sp := 1.5
		var cnt := int(size / sp)
		var mfull := m * m
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var k: int = cellof.call(x, z)
				if k >= mfull:
					continue
				if wet[k] <= 0.0 and zone[k] != VistaMasks.Z_WETLAND and rd[k] > river_half + 2.0:
					continue
				var p := 0.0
				var surf: PackedFloat32Array = masks.surf
				if under[k] == 1:
					var depth := surf[k] - hm[k]
					# (reeds stand in the shallows, never out in a river's current)
					if rd[k] < river_half * 0.75 and not bool(r.river_dry):
						p = 0.0
					elif reedy and depth < 0.7:
						p += 0.55
					elif depth < 0.3:
						p += 0.05
				elif wet[k] > 0.5 and rd[k] > river_half + 0.5:
					p += 0.35 if reedy else 0.04
				if zone[k] == VistaMasks.Z_WETLAND:
					p += 0.12
				if not bool(r.river_dry) and rd[k] > river_half - 0.5 and rd[k] < river_half + 2.0:
					p += 0.25 if reedy else 0.08
				p *= sd
				if roll >= p:
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var sc := rng.randf_range(0.7, 1.3)
				_push(out, "reed", size, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(x, y - 0.05, z)), Color(rng.randf(), 0.0, rng.randf(), sc))

	# ---------------- fallen logs in the forest
	rng.seed = int(r.seed) * 31 + 13
	if td > 0.0:
		var sp := 15.0
		var cnt := int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var k: int = cellof.call(x, z)
				if dens[k] < 0.55 or slope[k] > 25.0 or roll > 0.22 * td or rd[k] < river_half + 3.5 or under[k] == 1:
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var nrm := _normal(h, n, size, x, z)
				var b := Basis(Quaternion(Vector3.UP, nrm)) * Basis(Vector3.UP, rng.randf() * TAU)
				var sc := rng.randf_range(0.7, 1.3)
				b = b.scaled(Vector3(sc, sc, sc))
				_push(out, "log", size, Transform3D(b, Vector3(x, y + 0.1 * sc, z)), Color(rng.randf(), 0.0, rng.randf(), sc))

	# ---------------- rock faces on cliffs
	rng.seed = int(r.seed) * 37 + 17
	var cd: float = r.get("cliff_density", 1.0)
	if cd > 0.0:
		var sp := 6.5
		var cnt := int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var k: int = cellof.call(x, z)
				var p := smoothstep(40.0, 58.0, slope[k]) * 0.5 * cd
				# (a big rock face would reach into a river's channel)
				if under[k] == 1 or rd[k] < river_half + 6.0 or pd[k] < path_half + 1.0 or roll >= p:
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var nrm := _normal(h, n, size, x, z)
				var up := (Vector3.UP - nrm * nrm.y).normalized()
				if up.length() < 0.1:
					continue
				var xa := up.cross(nrm).normalized()
				var sc := rng.randf_range(3.5, 8.0)
				# scale along the rock's own axes: wide and tall across the slope, shallow out of it
				var b := Basis(xa, up, nrm) * Basis(Vector3(0, 0, 1), rng.randf_range(-0.25, 0.25))
				b = b * Basis.from_scale(Vector3(sc * rng.randf_range(0.8, 1.3), sc * rng.randf_range(0.7, 1.1), sc * 0.5))
				var org := Vector3(x, y, z) - nrm * sc * 0.06
				_push(out, "cliff", size, Transform3D(b, org), Color(rng.randf(), 0.0, rng.randf(), sc))

	# ---------------- deadwood: what a wood leaves lying about, and what the water throws up
	var dw: float = float(r.get("deadwood", 1.0))
	var any_water: bool = (masks.get("water_dist", PackedFloat32Array()) as PackedFloat32Array).size() == m * m
	if dw > 0.0 and td > 0.0:
		# old stumps and dead trees left standing
		rng.seed = int(r.seed) * 43 + 19
		var sp := 12.0
		var cnt := int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var pick := rng.randf()
				var turn := rng.randf() * TAU
				var sc := rng.randf_range(0.7, 1.25)
				var k: int = cellof.call(x, z)
				var wetland := zone[k] == VistaMasks.Z_WETLAND
				if (dens[k] < 0.4 and not wetland) or slope[k] > 28.0 or under[k] == 1 or rd[k] < river_half + 2.5 or pd[k] < path_half + 1.5:
					continue
				if has_fd and fdist[k] < 2.0:
					continue
				if roll > (0.2 if wetland else 0.13) * dw * minf(td, 1.5):
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				if pick < (0.6 if wetland else 0.3):
					var lean := Basis(Vector3(cos(turn), 0, sin(turn)), rng.randf_range(-0.09, 0.09))
					_push(out, "snag", size, Transform3D((lean * Basis(Vector3.UP, turn)).scaled(Vector3(sc, sc * rng.randf_range(0.7, 1.3), sc)), Vector3(x, y, z)), Color(rng.randf(), 0.0, 0.0, sc))
				else:
					_push(out, "stump", size, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(sc, sc * rng.randf_range(0.5, 1.0), sc)), Vector3(x, y, z)), Color(rng.randf(), 0.0, 0.0, sc))
		# fallen branches under the trees
		rng.seed = int(r.seed) * 47 + 23
		sp = 5.0
		cnt = int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var turn := rng.randf() * TAU
				var sc := rng.randf_range(0.6, 1.5)
				var k: int = cellof.call(x, z)
				if dens[k] < 0.3 or slope[k] > 30.0 or under[k] == 1 or rd[k] < river_half + 1.0 or pd[k] < path_half + 0.3:
					continue
				if roll > 0.3 * dens[k] * dw * minf(td, 1.5):
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var nrm := _normal(h, n, size, x, z)
				var b := (Basis(Quaternion(Vector3.UP, nrm)) * Basis(Vector3.UP, turn)).scaled(Vector3(sc, sc, sc))
				_push(out, "branch", size, Transform3D(b, Vector3(x, y, z)), Color(rng.randf(), 0.0, 0.0, sc))
	if dw > 0.0 and any_water and not bool(r.get("airless", false)):
		# driftwood along the strand line
		rng.seed = int(r.seed) * 53 + 29
		var water_d: PackedFloat32Array = masks.water_dist
		var shore_w: float = maxf(float(r.shore_width), 0.5)
		var sp := 3.5
		var cnt := int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var turn := rng.randf() * TAU
				var sc := rng.randf_range(0.5, 1.4)
				var k: int = cellof.call(x, z)
				if under[k] == 1 or water_d[k] > maxf(shore_w * 1.6 + 1.5, cell * 1.5) or water_d[k] < 0.8 or slope[k] > 26.0 or pd[k] < path_half + 0.5:
					continue
				# (more of it where trees grow to shed it; a bare coast still gets a little)
				if roll > (0.1 + minf(td, 1.0) * 0.14) * dw:
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var nrm := _normal(h, n, size, x, z)
				var b := (Basis(Quaternion(Vector3.UP, nrm)) * Basis(Vector3.UP, turn)).scaled(Vector3(sc, sc, sc))
				_push(out, "driftwood", size, Transform3D(b, Vector3(x, y - 0.04 * sc, z)), Color(rng.randf(), 0.0, 0.0, sc))

	# ---------------- great boulders standing alone, each with a few stones fallen from it
	if rdn > 0.0:
		rng.seed = int(r.seed) * 59 + 31
		var sp := 30.0
		var cnt := int(size / sp)
		for gj in cnt:
			for gi in cnt:
				var x := -size * 0.5 + (gi + rng.randf()) * sp
				var z := -size * 0.5 + (gj + rng.randf()) * sp
				var roll := rng.randf()
				var sc := rng.randf_range(1.6, 3.4)
				var turn := rng.randf() * TAU
				var squash := Vector3(rng.randf_range(0.8, 1.25), rng.randf_range(0.6, 1.0), rng.randf_range(0.8, 1.25))
				var mates := rng.randi_range(0, 3)
				var mate_rolls := [rng.randf(), rng.randf(), rng.randf(), rng.randf(), rng.randf(), rng.randf(), rng.randf(), rng.randf(), rng.randf()]
				var k: int = cellof.call(x, z)
				var zid := zone[k]
				var p := 0.0
				match zid:
					VistaMasks.Z_MEADOW: p = 0.07
					VistaMasks.Z_ALPINE: p = 0.3
					VistaMasks.Z_SCRUB: p = 0.14
					VistaMasks.Z_DESERT: p = 0.1
					VistaMasks.Z_WOODLAND: p = 0.06
					VistaMasks.Z_ROCK: p = 0.2
				if zid >= 8 and zid - 8 < zones.size():
					p = float(zones[zid - 8].get("rocks", 0.0)) * 0.25
				if foot[k] > 0.0:
					p += foot[k] * 0.3
				if under[k] == 1 or slope[k] > 30.0 or rd[k] < river_half + 4.0 or pd[k] < path_half + 4.0 or (has_fd and fdist[k] < 5.0):
					p = 0.0
				if roll >= p * minf(rdn, 2.0):
					continue
				var y := VistaHeightfield.sample(h, n, size, x, z)
				var b := Basis(Vector3.UP, turn).scaled(squash * sc)
				_push(out, "boulder", size, Transform3D(b, Vector3(x, y - sc * 0.25, z)), Color(rng.randf(), 0.0, rng.randf(), sc))
				for mi in mates:
					var a2: float = mate_rolls[mi * 3] * TAU
					var d2: float = sc * (1.1 + float(mate_rolls[mi * 3 + 1]) * 1.6)
					var s2: float = sc * (0.18 + float(mate_rolls[mi * 3 + 2]) * 0.25)
					var mx := x + cos(a2) * d2
					var mz := z + sin(a2) * d2
					var mk: int = cellof.call(mx, mz)
					if under[mk] == 1 or pd[mk] < path_half + 0.5 or rd[mk] < river_half + 1.0:
						continue
					var my := VistaHeightfield.sample(h, n, size, mx, mz)
					_push(out, "boulder", size, Transform3D(Basis(Vector3.UP, a2 * 3.0).scaled(Vector3(s2, s2 * 0.75, s2)), Vector3(mx, my - s2 * 0.25, mz)), Color(mate_rolls[mi * 3 + 1], 0.0, mate_rolls[mi * 3], s2))

	# ---------------- rock formations: an arch, a leaning slab, a tor. A few to a map, each a
	# landmark, on open ground that is not too steep and well clear of water and paths.
	var fdn := float(r.get("rock_formations", 1.0))
	if fdn > 0.0:
		rng.seed = int(r.seed) * 83 + 7
		var fsp := clampf(size / 5.0, 48.0, 110.0)
		var fcnt := maxi(int(size / fsp), 1)
		var fkinds := ["tor", "shelter", "arch", "cave"]
		for gj in fcnt:
			for gi in fcnt:
				var x := -size * 0.5 + (gi + rng.randf_range(0.15, 0.85)) * fsp
				var z := -size * 0.5 + (gj + rng.randf_range(0.15, 0.85)) * fsp
				var roll := rng.randf()
				var which := rng.randi_range(0, 3)
				var sc := rng.randf_range(0.75, 1.25)
				var turn := rng.randf() * TAU
				var tint := rng.randf()
				if absf(x) > size * 0.5 - 12.0 or absf(z) > size * 0.5 - 12.0:
					continue
				var k: int = cellof.call(x, z)
				var zid := zone[k]
				var p := 0.0
				match zid:
					VistaMasks.Z_MEADOW: p = 0.16
					VistaMasks.Z_ALPINE: p = 0.5
					VistaMasks.Z_SCRUB: p = 0.4
					VistaMasks.Z_DESERT: p = 0.45
					VistaMasks.Z_WOODLAND: p = 0.1
					VistaMasks.Z_ROCK: p = 0.4
				if zid >= 8 and zid - 8 < zones.size():
					p = float(zones[zid - 8].get("rocks", 0.0)) * 0.4
				if under[k] == 1 or slope[k] > 22.0 or rd[k] < river_half + 12.0 or pd[k] < path_half + 9.0 or (has_fd and fdist[k] < 12.0):
					p = 0.0
				if roll >= p * minf(fdn, 2.5):
					continue
				# the lowest ground under its feet, so no foot hangs in the air on a slope
				var y := VistaHeightfield.sample(h, n, size, x, z)
				for a in 6:
					var ang := float(a) / 6.0 * TAU
					y = minf(y, VistaHeightfield.sample(h, n, size, x + cos(ang) * 4.5 * sc, z + sin(ang) * 4.5 * sc))
				_push(out, fkinds[which], size, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(sc, sc, sc)), Vector3(x, y - 0.5 * sc, z)), Color(tint, 0.0, turn, sc))

	# ---------------- plant layers of your own zones
	for zi in zones.size():
		var zd: Dictionary = zones[zi]
		var layers: Array = zd.get("layers", [])
		for li in layers.size():
			var ld: Dictionary = layers[li]
			if ld.is_empty() or float(ld.get("density", 0.0)) <= 0.0:
				continue
			var kind := "z%d_%d" % [zi, li]
			out[kind] = {}
			rng.seed = int(r.seed) * 41 + zi * 101 + li * 7
			var sp := sqrt(100.0 / float(ld.density))
			var cnt := int(size / sp)
			var clump: float = ld.get("clumping", 0.3)
			var cn := FastNoiseLite.new()
			cn.seed = int(r.seed) + zi * 13 + li
			cn.frequency = 1.0 / 14.0
			for gj in cnt:
				for gi in cnt:
					var x := -size * 0.5 + (gi + rng.randf()) * sp
					var z := -size * 0.5 + (gj + rng.randf()) * sp
					var roll := rng.randf()
					var k: int = cellof.call(x, z)
					if zone[k] != 8 + zi or under[k] == 1 or slope[k] > float(ld.get("max_slope", 35.0)):
						continue
					if pd[k] < path_half + 0.5 or (has_fd and fdist[k] < 1.0):
						continue
					var keep := 1.0 - clump * (1.0 - smoothstep(-0.2, 0.4, cn.get_noise_2d(x, z)))
					if roll >= keep:
						continue
					var y := VistaHeightfield.sample(h, n, size, x, z)
					var sc := rng.randf_range(float(ld.get("min_scale", 0.8)), maxf(float(ld.get("min_scale", 0.8)), float(ld.get("max_scale", 1.2))))
					var nrm := _normal(h, n, size, x, z)
					var up := Vector3.UP.lerp(nrm, float(ld.get("align", 0.0))).normalized()
					var b := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, rng.randf() * TAU)
					b = b.scaled(Vector3(sc, sc, sc))
					_push(out, kind, size, Transform3D(b, Vector3(x, y - float(ld.get("sink", 0.05)), z)), Color(rng.randf(), 0.0, rng.randf(), sc))

	out["trees_pos"] = trees_pos
	out.erase("_holes")
	out.erase("_holes_m")
	return out

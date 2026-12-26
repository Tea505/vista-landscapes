@tool
class_name VistaTreeBuilder
extends RefCounted
## Procedural trees with real branch geometry. A trunk is a curved, tapered
## tube; limbs leave it and divide again (rotated by the golden angle, or in
## opposite pairs; light-seeking or drooping per species), each one bending
## slowly, thinning to a twig as its own branches leave it and swelling into a
## collar where it joins its parent; foliage cards sit at the twig ends.
## Palms, saguaro cacti and the savanna's umbrella-thorn acacias and baobabs
## have builders of their own.
##
## build() returns plain arrays (no RenderingServer calls), so it can run
## on worker threads: {"bark": arrays, "leaf": arrays or null}.
##
## SPECIES, per level of branching where a value is a list (trunk first):
## children / child_start / angle: side branches of a limb, where along it they
## begin, and how far they swing from it; len_ratio / rad_ratio: their length
## and thickness against their parent's; up_bias: turning to the light (negative:
## hanging); droop, gnarl, taper: sag, wander and thinning of every limb.
## fork: the limb ends by dividing into this many (a trunk that opens into a
## crown) instead of carrying on to a tip; even_fork: all its prongs swing out
## alike (a flat crown); opposite: side branches in pairs; broken: the share of
## limbs that snapped; twigs: fine twigs on a branch end, up close;
## depth: levels of branching [far mesh, near mesh].

const SPECIES := {
	"broadleaf": {
		"trunk_len": Vector2(3.5, 5.0), "trunk_radius": Vector2(0.26, 0.36), "lean": 0.12, "crown_y": 1.7,
		"depth": [2, 3], "layout": "spread",
		"children": [1, 4, 3], "child_start": [0.72, 0.25, 0.2], "angle": [36.0, 45.0, 50.0],
		"len_ratio": [1.0, 0.62, 0.55], "rad_ratio": [0.62, 0.55, 0.55],
		"up_bias": [0.25, 0.12, 0.05], "droop": 0.06, "gnarl": 0.35, "taper": 0.6,
		"leaf": "cluster", "leaf_size": Vector2(0.9, 1.5), "leaf_count": [12, 22], "leaf_from": 0.2, "roots": 5,
		"fork": [3], "twigs": 3,
	},
	"maple": {
		"trunk_len": Vector2(3.0, 4.2), "trunk_radius": Vector2(0.24, 0.32), "lean": 0.08, "crown_y": 1.9,
		"depth": [2, 3], "layout": "spread",
		"children": [1, 4, 4], "child_start": [0.6, 0.25, 0.2], "angle": [28.0, 38.0, 45.0],
		"len_ratio": [1.05, 0.6, 0.55], "rad_ratio": [0.6, 0.55, 0.55],
		"up_bias": [0.4, 0.2, 0.08], "droop": 0.04, "gnarl": 0.28, "taper": 0.55,
		"leaf": "cluster", "leaf_size": Vector2(0.9, 1.45), "leaf_count": [12, 22], "leaf_from": 0.2, "roots": 4,
		"fork": [3], "opposite": true, "twigs": 2,
	},
	"birch": {
		"trunk_len": Vector2(7.0, 9.0), "trunk_radius": Vector2(0.12, 0.17), "lean": 0.08, "crown_y": 0.72,
		"depth": [2, 3], "layout": "spread",
		"children": [8, 4, 3], "child_start": [0.35, 0.3, 0.3], "angle": [42.0, 35.0, 40.0],
		"len_ratio": [0.42, 0.62, 0.6], "rad_ratio": [0.45, 0.5, 0.5],
		"up_bias": [0.22, 0.02, -0.06], "droop": 0.16, "gnarl": 0.2, "taper": 0.3,
		"leaf": "cluster", "leaf_size": Vector2(0.85, 1.3), "leaf_count": [8, 13], "leaf_from": 0.2, "roots": 0, "twigs": 1,
	},
	"pine": {
		"trunk_len": Vector2(8.0, 11.0), "trunk_radius": Vector2(0.24, 0.33), "lean": 0.22, "crown_y": 1.0,
		"depth": [2, 2], "layout": "spread",
		"children": [4, 3], "child_start": [0.58, 0.4], "angle": [72.0, 32.0],
		"len_ratio": [0.42, 0.55], "rad_ratio": [0.45, 0.5],
		"up_bias": [-0.04, 0.22], "droop": 0.0, "gnarl": 0.28, "taper": 0.45,
		"leaf": "pad", "leaf_size": Vector2(1.8, 2.6), "leaf_count": [1, 2], "leaf_from": 0.6, "roots": 4, "pad_dome": 0.55,
		"fork": [3], "even_fork": true,
	},
	"spruce": {
		"trunk_len": Vector2(12.0, 16.0), "trunk_radius": Vector2(0.22, 0.3), "lean": 0.03, "crown_y": 0.5,
		"depth": [1, 2], "layout": "whorl", "whorls": [10, 15], "reach": 0.24, "weep": 0.5,
		"children": [0, 3], "child_start": [0.0, 0.3], "angle": [95.0, 55.0],
		"len_ratio": [0.0, 0.38], "rad_ratio": [0.0, 0.5],
		"up_bias": [0.4, -0.05, 0.0], "droop": 0.3, "gnarl": 0.06, "taper": 0.12,
		"leaf": "needle", "leaf_size": Vector2(0.5, 0.6), "leaf_count": [1, 2], "leaf_from": 0.0, "roots": 4,
		"root_len": 0.8, "fine_trunk": 0.07,
	},
	"fir": {
		"trunk_len": Vector2(15.0, 19.0), "trunk_radius": Vector2(0.2, 0.27), "lean": 0.02, "crown_y": 0.5,
		"depth": [1, 2], "layout": "whorl", "whorls": [11, 15], "reach": 0.16,
		"children": [0, 3], "child_start": [0.0, 0.3], "angle": [95.0, 50.0],
		"len_ratio": [0.0, 0.35], "rad_ratio": [0.0, 0.5],
		"up_bias": [0.4, -0.02, 0.0], "droop": 0.18, "gnarl": 0.05, "taper": 0.12,
		"leaf": "needle", "leaf_size": Vector2(0.5, 0.6), "leaf_count": [1, 2], "leaf_from": 0.0, "roots": 4,
		"root_len": 0.75, "fine_trunk": 0.06,
	},
	"dwarf_pine": {
		"trunk_len": Vector2(1.4, 2.4), "trunk_radius": Vector2(0.16, 0.22), "lean": 0.45, "crown_y": 0.8,
		"depth": [2, 2], "layout": "spread",
		"children": [6, 3], "child_start": [0.25, 0.35], "angle": [70.0, 35.0],
		"len_ratio": [1.1, 0.6], "rad_ratio": [0.55, 0.5],
		"up_bias": [0.05, 0.25], "droop": 0.0, "gnarl": 0.6, "taper": 0.4,
		"leaf": "pad", "leaf_size": Vector2(0.9, 1.4), "leaf_count": [1, 2], "leaf_from": 0.6, "roots": 3,
	},
	"dead": {
		"trunk_len": Vector2(5.0, 7.5), "trunk_radius": Vector2(0.22, 0.32), "lean": 0.12, "crown_y": 1.0,
		"depth": [2, 3], "layout": "spread",
		"children": [3, 3, 2], "child_start": [0.45, 0.3, 0.3], "angle": [40.0, 45.0, 45.0],
		"len_ratio": [0.7, 0.6, 0.5], "rad_ratio": [0.5, 0.5, 0.5],
		"up_bias": [0.2, 0.1, 0.0], "droop": 0.05, "gnarl": 0.55, "taper": 0.35,
		"leaf": "none", "leaf_size": Vector2(1, 1), "leaf_count": [0, 0], "leaf_from": 0.0, "roots": 4,
		"fork": [2], "broken": 0.2, "twigs": 3,
	},
	"willow": {
		"trunk_len": Vector2(2.2, 3.2), "trunk_radius": Vector2(0.34, 0.48), "lean": 0.12, "crown_y": 1.9,
		"depth": [2, 3], "layout": "spread",
		"children": [1, 4, 3], "child_start": [0.8, 0.35, 0.3], "angle": [32.0, 34.0, 40.0],
		"len_ratio": [1.25, 0.7, 0.6], "rad_ratio": [0.6, 0.55, 0.5],
		"up_bias": [0.55, 0.2, -0.35], "droop": 0.35, "gnarl": 0.3, "taper": 0.45,
		"leaf": "strand", "leaf_size": Vector2(3.5, 6.0), "leaf_count": [5, 9], "leaf_from": 0.3, "roots": 5,
		"fork": [3], "twigs": 2,
	},
	"scots": {
		"trunk_len": Vector2(13.0, 18.0), "trunk_radius": Vector2(0.24, 0.32), "lean": 0.1, "crown_y": 0.92,
		"depth": [2, 2], "layout": "spread",
		"children": [8, 4], "child_start": [0.6, 0.35], "angle": [62.0, 32.0],
		"len_ratio": [0.32, 0.6], "rad_ratio": [0.42, 0.5],
		"up_bias": [0.1, 0.3], "droop": 0.0, "gnarl": 0.3, "taper": 0.4,
		"leaf": "pad", "leaf_size": Vector2(1.3, 2.0), "leaf_count": [1, 2], "leaf_from": 0.6, "roots": 3,
		"fine_trunk": 0.08,
	},
	"larch": {
		"trunk_len": Vector2(13.0, 17.0), "trunk_radius": Vector2(0.2, 0.27), "lean": 0.04, "crown_y": 0.55,
		"depth": [1, 2], "layout": "whorl", "whorls": [8, 12], "reach": 0.22, "weep": 0.28,
		"children": [0, 3], "child_start": [0.0, 0.35], "angle": [95.0, 45.0],
		"len_ratio": [0.0, 0.4], "rad_ratio": [0.0, 0.5],
		"up_bias": [0.4, 0.05, 0.0], "droop": 0.12, "gnarl": 0.1, "taper": 0.14,
		"leaf": "needle", "leaf_size": Vector2(0.5, 0.6), "leaf_count": [1, 2], "leaf_from": 0.0, "roots": 3,
		"root_len": 0.8, "fine_trunk": 0.08,
		"far_boughs": true,      # bare in winter: its boughs are all there is to see
	},
	# Vista's undergrowth: a many-stemmed bush (leafy, or the dry kind).
	"blight": {
		"trunk_len": Vector2(4.0, 6.5), "trunk_radius": Vector2(0.24, 0.34), "lean": 0.25, "crown_y": 1.0,
		"depth": [2, 3], "layout": "spread",
		"children": [3, 3, 2], "child_start": [0.4, 0.3, 0.3], "angle": [48.0, 50.0, 50.0],
		"len_ratio": [0.75, 0.6, 0.5], "rad_ratio": [0.5, 0.5, 0.5],
		"up_bias": [0.05, -0.1, -0.2], "droop": 0.28, "gnarl": 0.8, "taper": 0.35,
		"leaf": "strand", "leaf_size": Vector2(2.2, 4.0), "leaf_count": [2, 5], "leaf_from": 0.4, "roots": 6,
		"root_len": 1.6,
		"fork": [2], "broken": 0.1, "twigs": 3,
	},
	"bush": {
		"trunk_len": Vector2(0.25, 0.4), "trunk_radius": Vector2(0.05, 0.07), "lean": 0.3, "crown_y": 2.4,
		# (since 2.32 a twiggier bush with small leaf sprays: a third level of twigs, and
		# sprays of 0.24 to 0.4 m where there were 0.45 to 0.7 m cards. Seen close it is
		# leaves on twigs, not a few large cards; further off it is drawn thinned, see
		# VistaTrees.species_lite.)
		"depth": [3, 3], "layout": "spread",
		"children": [7, 3, 2], "child_start": [0.05, 0.3, 0.35], "angle": [52.0, 38.0, 34.0],
		"len_ratio": [3.3, 0.55, 0.5], "rad_ratio": [0.6, 0.5, 0.5],
		"up_bias": [0.3, 0.1, 0.05], "droop": 0.1, "gnarl": 0.6, "taper": 0.5,
		"leaf": "cluster", "leaf_size": Vector2(0.24, 0.4), "leaf_count": [8, 12], "leaf_from": 0.12, "roots": 0,
		# (bushes are seen in their far mesh from fifty metres: it keeps most of its leaves, and its main stems)
		"leaf_far": 0.85, "far_min": 0.012, "ground_clear": 0.1,
	},
	"jungle": {
		"trunk_len": Vector2(7.0, 10.0), "trunk_radius": Vector2(0.3, 0.42), "lean": 0.06, "crown_y": 1.15,
		"depth": [2, 3], "layout": "spread",
		"children": [1, 4, 3], "child_start": [0.8, 0.3, 0.25], "angle": [55.0, 45.0, 45.0],
		"len_ratio": [0.65, 0.6, 0.55], "rad_ratio": [0.55, 0.5, 0.5],
		"up_bias": [0.18, 0.1, 0.05], "droop": 0.05, "gnarl": 0.25, "taper": 0.5,
		"leaf": "cluster", "leaf_size": Vector2(1.2, 1.9), "leaf_count": [11, 18], "leaf_from": 0.25, "roots": 7,
		"root_len": 2.0,
		"fork": [3], "twigs": 0,
	},
}

var _p: Dictionary
var _detail := 1
var _rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()
var _wander := FastNoiseLite.new()   # the slow bends of each limb
var _seed0 := 0
var _bark := SurfaceTool.new()
var _leaf := SurfaceTool.new()
var _bark_n := 0
var _leaf_n := 0
var _crown := Vector3.ZERO
var _height := 10.0
var _uv_rect := Rect2(0, 0, 1, 1)   # part of the leaf texture new leaf quads use
var _rough := 0.0                    # lumpy, furrowed bark on the tube being made (0 = smooth)
var _frame := Vector3.ZERO           # where the last tube's ring of vertices ended up turned, and
var _frame_rep := 0.0                # how often the bark picture went round it
var _carry := Vector3.ZERO           # (set: the next tube starts from these, see _tube_auto)
var _carry_rep := 0.0


## `leaf_scale`: how much larger each leaf spray is made (photo leaves cover less of their
## picture than the painted ones did, so the crown would thin without it).
static func build(species: String, seed_value: int, high_detail: bool, leaf_scale := 1.0) -> Dictionary:
	var b := VistaTreeBuilder.new()
	b._leaf_k = leaf_scale
	return b._build(species, seed_value, high_detail)


## Makes an ArrayMesh from build() output (main thread).
static func to_mesh(data: Dictionary, bark_mat: Material, leaf_mat: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if data.bark != null:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data.bark)
		mesh.surface_set_material(mesh.get_surface_count() - 1, bark_mat)
	if data.leaf != null:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data.leaf)
		mesh.surface_set_material(mesh.get_surface_count() - 1, leaf_mat)
	return mesh


var _leaf_k := 1.0


func _build(species: String, seed_value: int, high_detail: bool) -> Dictionary:
	_detail = 1 if high_detail else 0
	_seed0 = seed_value
	_rng.seed = seed_value
	_noise.seed = seed_value
	_noise.frequency = 0.35
	_noise.fractal_octaves = 2
	_bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	_leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	match species:
		"palm":
			_palm()
		"saguaro":
			_saguaro()
		"acacia":
			_acacia(false)
		"fever":
			_acacia(true)
		"baobab":
			_baobab()
		"kapok":
			_kapok()
		"banana":
			_banana()
		"cypress":
			_cypress()
		"mangrove":
			_mangrove()
		"lantern":
			_lantern()
		"spiral":
			_spiral()
		"mushroom":
			_mushroom()
		"crystal":
			_crystal()
		_:
			_branching(species)
	_bark.generate_tangents()
	var out := {"bark": _bark.commit_to_arrays(), "leaf": null}
	if _leaf_n > 0:
		_leaf.index()
		out.leaf = _leaf.commit_to_arrays()
		_crown_data(out.leaf)
	return out


## Two things the leaf shader lights the crown with, worked out once the tree is built:
## how deep inside the crown every leaf card sits (vertex colour, red: 0 at the heart,
## 1 at the outside), and which way the card itself faces (second UV, packed), so cards
## catch the light a little differently instead of the crown shading like one smooth ball.
static func _crown_data(arrays: Array) -> void:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var n := verts.size()
	if n == 0:
		return
	var nat := VistaFast.native8()
	if nat != null and idx != null:
		var got: Array = nat.call("crown_data", verts, normals, idx)
		if got.size() == 2:
			arrays[Mesh.ARRAY_COLOR] = got[0]
			arrays[Mesh.ARRAY_TEX_UV2] = got[1]
			return
	var lo := INF
	var hi := -INF
	var mid := Vector3.ZERO
	for v in verts:
		lo = minf(lo, v.y)
		hi = maxf(hi, v.y)
		mid += v
	mid /= n
	var bands := 10
	var span := maxf(hi - lo, 0.01)
	var widest := PackedFloat32Array()
	widest.resize(bands)
	for v in verts:
		var b := clampi(int((v.y - lo) / span * bands), 0, bands - 1)
		widest[b] = maxf(widest[b], Vector2(v.x - mid.x, v.z - mid.z).length())
	var soft := widest.duplicate()
	for b in bands:
		soft[b] = maxf(widest[b], maxf(widest[maxi(b - 1, 0)], widest[mini(b + 1, bands - 1)]) * 0.8)
	var colors := PackedColorArray()
	colors.resize(n)
	for i in n:
		var v := verts[i]
		var hn := (v.y - lo) / span
		var f := clampf(hn * bands - 0.5, 0.0, bands - 1.0)
		var b0 := int(f)
		var w := lerpf(soft[b0], soft[mini(b0 + 1, bands - 1)], f - b0)
		var d := clampf(Vector2(v.x - mid.x, v.z - mid.z).length() / maxf(w, 0.05), 0.0, 1.0)
		colors[i] = Color(maxf(d, smoothstep(0.72, 1.0, hn)), 0.0, 0.0, 1.0)
	var faces := PackedVector2Array()
	faces.resize(n)
	if idx != null:
		for t in range(0, idx.size(), 3):
			var a := idx[t]
			var b := idx[t + 1]
			var c := idx[t + 2]
			var fn := (verts[b] - verts[a]).cross(verts[c] - verts[a])
			if fn.length_squared() < 1e-12:
				continue
			fn = fn.normalized()
			if fn.dot(normals[a] + normals[b] + normals[c]) < 0.0:
				fn = -fn
			# octahedral packing
			fn /= absf(fn.x) + absf(fn.y) + absf(fn.z)
			var e := Vector2(fn.x, fn.z)
			if fn.y < 0.0:
				e = Vector2((1.0 - absf(fn.z)) * (1.0 if fn.x >= 0.0 else -1.0), (1.0 - absf(fn.x)) * (1.0 if fn.z >= 0.0 else -1.0))
			e = (e * 0.5 + Vector2(0.5, 0.5)).clamp(Vector2(0.004, 0.004), Vector2(1, 1))
			faces[a] = e
			faces[b] = e
			faces[c] = e
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV2] = faces


func _branching(species: String) -> void:
	_p = SPECIES[species]
	_wander.seed = _seed0 + 5
	_wander.frequency = 1.0
	_wander.fractal_type = FastNoiseLite.FRACTAL_NONE
	var tl := _rng.randf_range(_p.trunk_len.x, _p.trunk_len.y)
	var tr := _rng.randf_range(_p.trunk_radius.x, _p.trunk_radius.y)
	_height = tl
	_crown = Vector3(0, tl * _p.crown_y, 0)
	var lean: float = _p.lean
	var dir := Vector3(_rng.randf_range(-lean, lean), 1.0, _rng.randf_range(-lean, lean)).normalized()
	_branch(Vector3(0, -0.5, 0), dir, dir, tl + 0.5, tr, 0, _seed0 * 31 + 17, 0.0)

	# Surface roots spreading from the base of the trunk.
	_rng.seed = _seed0 + 7919
	var rl: float = _p.get("root_len", 1.2)
	if int(_p.roots) > 0:
		_root_system(tr, int(_p.roots), Vector2(rl * 1.3, rl * 2.4), Vector2(0.25, 0.55) * (rl / 1.2), 0.55)


func _val(key: String, depth: int):
	var arr: Array = _p[key]
	return arr[mini(depth, arr.size() - 1)]


## How thick a limb of base `radius` is at `t` along it. It keeps most of its thickness
## up to where its own branches begin (`start_t`), then thins toward a twig tip as they
## leave it. A limb that ends by dividing (`holds`) keeps its thickness to the fork.
func _profile(t: float, radius: float, start_t: float, holds: bool) -> float:
	var taper: float = _p.taper
	if holds:
		return radius * lerpf(1.0, 0.5 + 0.5 * taper, t)
	if t <= start_t:
		return radius * lerpf(1.0, taper, t)
	var tip := clampf(radius * 0.1, 0.005, 0.02)
	var rs := radius * lerpf(1.0, taper, start_t)
	var u := (t - start_t) / maxf(1.0 - start_t, 0.001)
	return tip + (rs - tip) * pow(1.0 - u, 0.8)


## One limb and everything that grows from it.
##
## The limb is walked in short steps from `start`: it leaves its parent near `dir0`,
## swings to `aim`, wanders (smoothly: one slow bend or two, not a kink per step), sags
## with its own weight and turns to the light at the tip. Where a side branch leaves, the
## limb bends a little the other way, as real ones do. Its thickness follows _profile(),
## with a swollen collar where it joins its parent.
##
## Everything random about a limb comes from `seed_v` alone, so the near and the far
## mesh of a tree are the same tree: the far one only leaves the finest levels out and
## uses fewer rings and sides.
func _branch(start: Vector3, dir0: Vector3, aim: Vector3, length: float, radius: float, depth: int, seed_v: int, host_r: float) -> void:
	var max_depth: int = _p.depth[_detail]
	var needles: bool = _p.leaf == "needle"
	var whorl: bool = _p.layout == "whorl" and depth == 0
	var terminal := depth >= max_depth
	var last_level := depth >= int(_p.depth[1])      # bears no branches even up close
	_rng.seed = seed_v

	# A dead limb that snapped part-way: it ends blunt where it broke.
	var cut := 1.0
	if depth > 0 and _rng.randf() < float(_p.get("broken", 0.0)):
		cut = _rng.randf_range(0.3, 0.65)

	var forks := 0
	var fork_list: Array = _p.get("fork", [])
	if depth < fork_list.size() and not last_level and cut == 1.0:
		forks = int(fork_list[depth])
		if forks > 0 and _rng.randf() < 0.35:
			forks += 1

	# Where the side branches leave (ring number -> their rolls).
	var steps: int = 12 if (depth == 0 and _p.has("fine_trunk")) else [8, 7, 5, 3][mini(depth, 3)]
	if needles and depth > 0:
		steps = 5
	steps = mini(steps, maxi(2, int(ceil(length * cut / 0.5))))
	var count := 0
	if not last_level and not whorl:
		count = int(_val("children", depth))
	var start_t: float = _val("child_start", depth)
	var end_t := 0.88 if forks > 0 else 0.93
	var opposite: bool = _p.get("opposite", false) and depth > 0
	var nodes := {}
	var phi := _rng.randf() * TAU
	var t_node := 0.0
	for c in count:
		if opposite and c % 2 == 1:
			phi += PI
		else:
			var slots := (count + 1) / 2 if opposite else count
			var slot := c / 2 if opposite else c
			t_node = lerpf(start_t, end_t, (slot + _rng.randf_range(0.1, 0.9)) / slots)
			phi += (PI * 0.5 if opposite else 2.39996) + _rng.randf_range(-0.35, 0.35)
		var roll := [t_node, phi, deg_to_rad(_val("angle", depth) + _rng.randf_range(-10.0, 10.0)),
			_rng.randf_range(0.75, 1.1), _rng.randf_range(0.8, 1.05), _rng.randi()]
		if t_node > cut * 0.95:
			continue
		var ring := clampi(roundi(t_node / cut * steps), 1, steps - 1)
		if not nodes.has(ring):
			nodes[ring] = []
		nodes[ring].append(roll)

	var pts: Array[Vector3] = [start]
	var kids: Array = []      # [start, first direction, aim, length, radius, seed, host radius]
	var d := dir0
	var up: float = _val("up_bias", depth)
	var gnarl: float = _p.gnarl * (0.25 if depth == 0 else 1.0)
	var droopy: bool = _val("up_bias", depth + 1) < 0.0
	# (a snapped limb is a shorter walk: it bends no more per metre than a whole one)
	var k := (6.0 if depth == 0 else (4.0 if depth == 1 else 2.5)) / steps * cut
	var noff := float(seed_v % 8191) * 0.61
	var bends := (1.1 if depth == 0 else 1.5 + 0.5 * depth) * cut
	var step_len := length * cut / steps
	var sway := 0.2 if depth == 0 else 0.9
	var clear: float = _p.get("ground_clear", 0.0)
	for i in steps:
		var t := float(i + 1) / steps
		var n := Vector3(_wander.get_noise_2d(t * bends + noff, 0.0), _wander.get_noise_2d(t * bends + noff, 37.0),
			_wander.get_noise_2d(t * bends + noff, 71.0))
		if depth > 0 and t <= 0.34:
			d = d.lerp(aim, 0.4)
		d = (d + (n * gnarl * 1.5 + Vector3.UP * up * 0.5 * (0.4 + 1.2 * t) + Vector3.DOWN * _p.droop * t * cut) * k).normalized()
		if depth == 0:
			# (a trunk that was pushed off the upright grows back toward it)
			d = (d + Vector3.UP * 0.12).normalized()
		var np := pts[-1] + d * step_len
		if clear > 0.0 and depth > 0 and np.y < clear:
			# (a bush's stems do not dive into the ground and leave their leaves lying
			# loose on it: one that heads down turns along the ground and up again)
			d = Vector3(d.x, absf(d.y) * 0.5 + 0.12, d.z).normalized()
			np = pts[-1] + d * step_len
			np.y = maxf(np.y, clear)
		pts.append(np)
		if not nodes.has(i + 1):
			continue
		var tf := t * cut
		var rp := _profile(tf, radius, start_t, forks > 0)
		var pd := d
		var ref := Vector3.UP if absf(pd.y) < 0.95 else Vector3.RIGHT
		var perp := pd.cross(ref).normalized()
		for roll: Array in nodes[i + 1]:
			var cdir := pd.rotated(perp, roll[2]).rotated(pd, roll[1])
			if cdir.y < -0.1 and not droopy and depth > 0:
				# (side branches of a leaning limb grow out and up, seldom straight down)
				cdir = Vector3(cdir.x, cdir.y * 0.3, cdir.z).normalized()
			var crad := minf(rp * float(_val("rad_ratio", depth)) * float(roll[4]), rp * 0.85)
			var clen: float = length * _val("len_ratio", depth) * float(roll[3]) * (1.0 - (tf - start_t) * 0.35)
			clen = minf(clen, crad * 150.0 + 0.3)
			kids.append([pts[-1], pd.lerp(cdir, 0.75).normalized(), cdir, clen, crad, roll[5], rp])
			var side := cdir - pd * cdir.dot(pd)
			var share := crad / rp
			d = (d - side * share * share * sway).normalized()

	var r_end := _profile(cut, radius, start_t, forks > 0)
	if forks > 0:
		# The limb divides: one prong carries on more upright, the others swing out.
		var pd := d
		var ref := Vector3.UP if absf(pd.y) < 0.95 else Vector3.RIGHT
		var perp := pd.cross(ref).normalized()
		var phi0 := _rng.randf() * TAU
		for f in forks:
			var a := phi0 + TAU * f / forks + _rng.randf_range(-0.35, 0.35)
			var lead := f == 0 and not bool(_p.get("even_fork", false))
			var ang := deg_to_rad(_val("angle", depth) + 8.0 + _rng.randf_range(-8.0, 8.0)) * (0.5 if lead else 1.0)
			var cdir := pd.rotated(perp, ang).rotated(pd, a)
			var crad := r_end * pow(float(forks), -1.0 / 2.4) * _rng.randf_range(0.88, 1.08) * (1.1 if lead else 1.0)
			var clen: float = length * _val("len_ratio", depth) * _rng.randf_range(0.8, 1.1) * (1.15 if lead else 1.0)
			kids.append([pts[-1], pd.lerp(cdir, 0.6).normalized(), cdir, clen, crad, _rng.randi(), r_end])
	elif whorl:
		_whorls(pts, length, radius, start_t, kids)

	# Thickness at every ring, with the collar where the limb joins its parent.
	var radii: Array[float] = []
	var bare: Array[float] = []      # without the collar (decides how many sides a stretch gets)
	for i in pts.size():
		var r := maxf(_profile(float(i) / steps * cut, radius, start_t, forks > 0), 0.004)
		bare.append(r)
		if host_r > 0.0:
			var s := i * step_len
			r = minf(r * (1.0 + 0.5 * exp(-maxf(s - host_r, 0.0) / (1.6 * radius))), maxf(host_r * 0.92, r))
		radii.append(r)

	# The far mesh follows the limb through fewer rings, and its branches leave from
	# that simpler line (or they would hang in the air beside it).
	var lp: Array[Vector3] = []
	var lr: Array[float] = []
	var lb: Array[float] = []
	if _detail == 0:
		var stride := 2 if depth == 0 else 3
		var end := pts.size() - 1
		for i in pts.size():
			if i % stride == 0 or i == end:
				if i == end and i % stride != 0 and lp.size() > 1 and i % stride * 2 < stride:
					lp.pop_back()
					lr.pop_back()
					lb.pop_back()
				lp.append(pts[i])
				# (seen from far off: a limb thinner than this would flicker in and out)
				lr.append(maxf(radii[i], 0.03))
				lb.append(bare[i])
		for kd: Array in kids:
			kd[0] = _nearest_on(lp, kd[0])

	var fine := depth == 0 and _detail == 1 and _p.has("fine_trunk")
	if fine:
		# Conifer trunks up close: more sides and rings, lumpy furrowed bark and
		# a base that flares into the roots.
		_fine_trunk(pts, radii, 16)
	elif not (_detail == 0 and radius < float(_p.get("far_min", 0.03))) and not (needles and depth >= 2) \
			and not (_detail == 0 and needles and depth == 1 and not _p.get("far_boughs", false)):
		# (a conifer's finest twigs are in its spray picture: no tubes for them. Nor, from
		# far off, for the boughs of an evergreen: its needle sprays hide them, and they
		# were half of the far tree's bark.)
		if _detail == 1:
			_tube_auto(pts, radii, bare, 4 if (needles and depth > 0) else 10)
		else:
			_tube_auto(lp, lr, lb, 6)

	# (a needle bough's spray pictures follow it in a few long quads)
	var fol := pts
	if needles and pts.size() > 5:
		fol = []
		for i in 5:
			fol.append(_at(pts, i / 4.0))

	_rng.seed = seed_v ^ 0x2545F491
	if terminal:
		_foliage(fol, length * cut, depth)
		if _detail == 1 and not needles and _p.leaf != "pad":
			_twigs(pts, bare, length * cut, int(_p.get("twigs", 3)), 0.2)
		return
	if not whorl:
		if needles and depth > 0:
			_foliage(fol, length, depth)
		elif depth > 0 and forks == 0 and cut == 1.0 and _detail == 1:
			_tip_foliage(pts, bare, length)
		if _p.leaf == "pad" and depth == max_depth - 1:
			_pad(pts[-1], _rng.randf_range(_p.leaf_size.x, _p.leaf_size.y) * 0.85)
	for kd: Array in kids:
		_branch(kd[0], kd[1], kd[2], kd[3], kd[4], depth + 1, kd[5], kd[6])


## A close-up conifer trunk: the rings are thickened near the ground (the
## flare into the roots, with extra rings there), and the surface is lumpy
## and furrowed. Only the mesh changes: branch placement still uses `pts`.
func _fine_trunk(pts: Array[Vector3], radii: Array[float], sides: int) -> void:
	var mp: Array[Vector3] = []
	var mr: Array[float] = []
	for i in pts.size():
		if i == 1:
			# extra rings through the first segment, where the flare is
			for f: float in [0.12, 0.28, 0.5, 0.75]:
				mp.append(pts[0].lerp(pts[1], f))
				mr.append(lerpf(radii[0], radii[1], f))
		mp.append(pts[i])
		mr.append(radii[i])
	for i in mp.size():
		var above := mp[i].y
		mr[i] *= 1.0 + 0.55 * (1.0 - smoothstep(-0.2, 1.4, above)) * (1.0 - smoothstep(-0.2, 1.4, above))
	_rough = float(_p.fine_trunk)
	_tube(mp, mr, sides, 0.0)
	_rough = 0.0


func _at(pts: Array[Vector3], t: float) -> Vector3:
	var f := clampf(t, 0.0, 1.0) * (pts.size() - 1)
	var i := mini(int(f), pts.size() - 2)
	return pts[i].lerp(pts[i + 1], f - i)


func _dir_at(pts: Array[Vector3], t: float) -> Vector3:
	var f := clampf(t, 0.0, 1.0) * (pts.size() - 1)
	var i := mini(int(f), pts.size() - 2)
	return (pts[i + 1] - pts[i]).normalized()


func _nearest_on(pts: Array[Vector3], p: Vector3) -> Vector3:
	var best := pts[0]
	var best_d := INF
	for i in pts.size() - 1:
		var ab := pts[i + 1] - pts[i]
		var q := pts[i] + ab * clampf((p - pts[i]).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
		var dd := q.distance_squared_to(p)
		if dd < best_d:
			best_d = dd
			best = q
	return best


func _r_at(radii: Array[float], t: float) -> float:
	var f := clampf(t, 0.0, 1.0) * (radii.size() - 1)
	var i := mini(int(f), radii.size() - 2)
	return lerpf(radii[i], radii[i + 1], f - i)


## Conifers: whorls of near-horizontal branches whose reach shrinks with
## height (the conical silhouette), plus a needle tuft on the leader.
func _whorls(pts: Array[Vector3], length: float, radius: float, start_t: float, kids: Array) -> void:
	# (the far mesh has fewer whorls, of fewer boughs, evenly spread: its cone is the same)
	var n: int = _p.whorls[_detail]
	var per := 5 if _detail == 1 else 4
	var max_len: float = length * _p.reach
	for w in n:
		var t := lerpf(0.12, 0.96, float(w) / (n - 1))
		var pos := _at(pts, t)
		var reach := max_len * pow(1.0 - t, 0.85) + 0.4
		var phi0 := _rng.randf() * TAU
		var host := _profile(t, radius, start_t, false)
		for b in per:
			var phi := phi0 + TAU * b / per + _rng.randf_range(-0.25, 0.25)
			var cdir := Vector3(cos(phi), lerpf(-0.3, 0.35, t) + _rng.randf_range(-0.1, 0.1), sin(phi)).normalized()
			kids.append([pos, cdir, cdir, reach * _rng.randf_range(0.68, 1.12), host * 0.32 + 0.015, _rng.randi(), host])
	var top := pts[-1]
	for i in 3:
		var a := i * TAU / 3.0
		_card_along(top + Vector3.DOWN * 1.5, top + Vector3(cos(a) * 0.15, 0.3, sin(a) * 0.15), 0.55, 0.0)


## The fine twigs of a branch end, each a thin three-sided spike: a few along the branch,
## alternating from side to side.
func _twigs(pts: Array[Vector3], radii: Array[float], length: float, n: int, from: float) -> void:
	var phi := _rng.randf() * TAU
	var droopy: bool = _val("up_bias", 9) < 0.0
	for i in n:
		var t := lerpf(from, 0.95, (i + _rng.randf()) / n)
		var pd := _dir_at(pts, t)
		phi += PI + _rng.randf_range(-0.7, 0.7)
		var ref := Vector3.UP if absf(pd.y) < 0.95 else Vector3.RIGHT
		var perp := pd.cross(ref).normalized()
		var dir := pd.rotated(perp, deg_to_rad(_rng.randf_range(28.0, 55.0))).rotated(pd, phi)
		dir = (dir + Vector3.UP * (-0.25 if droopy else 0.25)).normalized()
		var r := maxf(_r_at(radii, t) * 0.6, 0.004)
		_twig(_at(pts, t), dir, length * _rng.randf_range(0.16, 0.38) * (1.0 - t * 0.4), r)


func _twig(base: Vector3, dir: Vector3, length: float, r: float) -> void:
	var ref := Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT
	var a := dir.cross(ref).normalized()
	var b := dir.cross(a)
	var i0 := _bark_n
	for s in 3:
		var ang := TAU * s / 3.0
		var out := a * cos(ang) + b * sin(ang)
		_bark.set_normal(out)
		_bark.set_uv(Vector2(s / 3.0, 0.0))
		_bark.set_uv2(Vector2(r, 0.0))
		_bark.add_vertex(base + out * r)
	_bark.set_normal(dir)
	_bark.set_uv(Vector2(0.5, length * 0.5))
	_bark.set_uv2(Vector2(0.004, 0.0))
	_bark.add_vertex(base + dir * length)
	for s in 3:
		_bark.add_index(i0 + s)
		_bark.add_index(i0 + 3)
		_bark.add_index(i0 + (s + 1) % 3)
	_bark_n += 4


## Leaves (and twigs) on the thin outer end of a limb that also bears branches.
func _tip_foliage(pts: Array[Vector3], radii: Array[float], length: float) -> void:
	match _p.leaf:
		"cluster":
			var n := maxi(2, int(_p.leaf_count[_detail]) / 4)
			for i in n:
				var t := lerpf(0.72, 1.0, _rng.randf())
				var c := _at(pts, t)
				var s := _rng.randf_range(_p.leaf_size.x, _p.leaf_size.y)
				var off := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
				_cluster_card(c, (_dir_at(pts, t) * 0.75 + off * 0.8 + _crown_normal(c) * 0.25).normalized(), s * (1.4 if _detail == 0 else 1.0))
		"strand":
			for i in 2:
				_strand(_at(pts, lerpf(0.75, 1.0, _rng.randf())), _rng.randf_range(_p.leaf_size.x, _p.leaf_size.y))
	if _detail == 1 and _p.leaf != "needle" and _p.leaf != "pad" and int(_p.get("twigs", 3)) > 0:
		_twigs(pts, radii, length * 0.5, 2, 0.6)


# --------------------------------------------------------------------------
# Palms and cacti
# --------------------------------------------------------------------------

func _palm() -> void:
	var h := _rng.randf_range(7.0, 11.0)
	_height = h
	var lean_dir := Vector2.from_angle(_rng.randf() * TAU)
	var lean := _rng.randf_range(0.15, 0.4)
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var segs := 12 if _detail == 1 else 6
	for i in segs + 1:
		var t := float(i) / segs
		# Coconut palms lean out, then curve back up toward the light.
		var off := lean_dir * lean * h * (t * 1.6 - t * t * 0.75)
		pts.append(Vector3(off.x, -0.4 + (h + 0.4) * t, off.y))
		radii.append(0.22 * (1.0 - 0.35 * t) + 0.12 * (1.0 - smoothstep(0.0, 0.12, t)))
	_tube(pts, radii, 8 if _detail == 1 else 5, 0.0)
	var top := pts[-1]
	# Closing cap where the fronds start.
	var cap: Array[Vector3] = [top - Vector3.UP * 0.1, top + Vector3.UP * 0.25]
	var cap_r: Array[float] = [radii[-1] * 1.2, 0.03]
	_tube(cap, cap_r, 6, 0.0)
	_crown = top + Vector3.UP * 0.5
	var fronds := 20 if _detail == 1 else 11
	for k in fronds:
		var phi := k * 2.39996 + _rng.randf_range(-0.2, 0.2)
		# Young fronds stand up, old ones arch over and hang.
		var age := float(k) / fronds
		var e0 := lerpf(1.1, -0.1, age) + _rng.randf_range(-0.15, 0.15)
		var L := _rng.randf_range(3.6, 5.2)
		var d := Vector3(cos(phi) * cos(e0), sin(e0), sin(phi) * cos(e0))
		var spine: Array[Vector3] = [top]
		var nseg := 8 if _detail == 1 else 4
		var sag := lerpf(0.18, 0.42, age)
		for i in nseg:
			d = (d + Vector3(0, -sag, 0)).normalized()
			spine.append(spine[-1] + d * L / nseg)
		_frond(spine, L * 0.24)
	# A cluster of coconuts under the crown.
	if _detail == 1:
		for c in _rng.randi_range(4, 9):
			var a := _rng.randf() * TAU
			var cpos := top + Vector3(cos(a) * 0.3, -0.35 - _rng.randf() * 0.25, sin(a) * 0.3)
			var cr := _rng.randf_range(0.11, 0.14)
			var cp: Array[Vector3] = [cpos - Vector3.UP * cr, cpos, cpos + Vector3.UP * cr]
			var crr: Array[float] = [0.02, cr, 0.02]
			_tube(cp, crr, 6, 0.0)


## A folded frond strip along `spine`, widest in the middle.
func _frond(spine: Array[Vector3], max_w: float) -> void:
	var n := spine.size()
	var lefts: Array[Vector3] = []
	var rights: Array[Vector3] = []
	var mids: Array[Vector3] = []
	for i in n:
		var t := float(i) / (n - 1)
		var d := (spine[mini(i + 1, n - 1)] - spine[maxi(i - 1, 0)]).normalized()
		var side := d.cross(Vector3.UP)
		if side.length() < 0.01:
			side = Vector3.RIGHT
		side = side.normalized()
		var fold := side.cross(d).normalized()
		var w := max_w * pow(sin(PI * clampf(t * 0.95 + 0.05, 0.0, 1.0)), 0.7)
		mids.append(spine[i])
		lefts.append(spine[i] - side * w - fold * w * 0.25)
		rights.append(spine[i] + side * w - fold * w * 0.25)
	for i in n - 1:
		var u0 := float(i) / (n - 1)
		var u1 := float(i + 1) / (n - 1)
		_quad([lefts[i], mids[i], mids[i + 1], lefts[i + 1]],
			[Vector2(u0, 0.0), Vector2(u0, 0.5), Vector2(u1, 0.5), Vector2(u1, 0.0)],
			[_crown_normal(lefts[i]), _crown_normal(mids[i]), _crown_normal(mids[i + 1]), _crown_normal(lefts[i + 1])])
		_quad([mids[i], rights[i], rights[i + 1], mids[i + 1]],
			[Vector2(u0, 0.5), Vector2(u0, 1.0), Vector2(u1, 1.0), Vector2(u1, 0.5)],
			[_crown_normal(mids[i]), _crown_normal(rights[i]), _crown_normal(rights[i + 1]), _crown_normal(mids[i + 1])])


func _saguaro() -> void:
	var h := _rng.randf_range(4.5, 8.5)
	var r := _rng.randf_range(0.32, 0.42)
	_height = h
	var sides := 18 if _detail == 1 else 9
	var ribs := 12 if _detail == 1 else 0
	_column(Vector3(0, -0.4, 0), Vector3(_rng.randf_range(-0.03, 0.03), 1.0, _rng.randf_range(-0.03, 0.03)).normalized(),
		h + 0.4, r, sides, ribs)
	var roll := _rng.randf()
	var arms := 0 if roll < 0.08 else (1 if roll < 0.28 else (2 if roll < 0.68 else (3 if roll < 0.93 else 4)))
	var phi := _rng.randf_range(-0.6, 0.6)
	for k in arms:
		phi += _rng.randf_range(2.2, 3.6) if k > 0 else 0.0
		var h0 := h * _rng.randf_range(0.35, 0.6)
		var out := Vector3(cos(phi), 0.0, sin(phi))
		var ar := r * _rng.randf_range(0.6, 0.75)
		var reach := _rng.randf_range(0.75, 1.25)
		var rise := minf(_rng.randf_range(1.2, 2.6), h - h0 - 0.3)
		var pts: Array[Vector3] = []
		var radii: Array[float] = []
		var base := Vector3(0, h0, 0)
		for i in 7:
			var a := float(i) / 6.0 * PI * 0.5
			pts.append(base + out * (r * 0.6 + reach * sin(a)) + Vector3.UP * (reach * (1.0 - cos(a))))
			radii.append(ar)
		var elbow := pts[-1]
		_tube_ribbed(pts, radii, maxi(sides - 6, 6), ribs)
		_column(elbow, Vector3.UP, rise, ar, maxi(sides - 6, 6), ribs)


## Vertical ribbed column with a rounded top.
func _column(base: Vector3, dir: Vector3, length: float, r: float, sides: int, ribs: int) -> void:
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var segs := 6
	for i in segs + 1:
		pts.append(base + dir * length * float(i) / segs)
		radii.append(r)
	for i in range(1, 4):
		var a := float(i) / 4.0 * PI * 0.5
		pts.append(base + dir * (length + sin(a) * r * 0.9))
		radii.append(maxf(r * cos(a), 0.03))
	_tube_ribbed(pts, radii, sides, ribs)


# --------------------------------------------------------------------------
# Savanna trees
# --------------------------------------------------------------------------

var _canopy_r := 5.0

## Umbrella-thorn acacia: a short trunk that forks low into a few thick
## limbs. They climb steeply, then bend outward and fork again, all ending
## at about the same height under a wide, thin, flat-topped canopy that is
## built from overlapping layers of fine-leaved sprays.
func _acacia(fever: bool) -> void:
	# The fever tree is taller and more upright, its limbs climbing steeply
	# to a smaller, layered crown.
	var H := _rng.randf_range(8.0, 11.5) if fever else _rng.randf_range(4.8, 7.2)
	var R := _rng.randf_range(3.0, 4.4) if fever else _rng.randf_range(3.6, 5.6)
	_canopy_r = R
	_height = H + 0.8
	var fork_h := _rng.randf_range(2.8, 4.5) if fever else _rng.randf_range(1.1, 2.3)
	var tr := _rng.randf_range(0.24, 0.32) if fever else _rng.randf_range(0.17, 0.25)
	var sides := 8 if _detail == 1 else 5
	var lean := Vector3(_rng.randf_range(-0.3, 0.3), 1.0, _rng.randf_range(-0.3, 0.3)).normalized()
	var base := Vector3(0, -0.4, 0)
	var top := base + lean * (fork_h + 0.4)
	var mid := base.lerp(top, 0.5) + Vector3(_rng.randf_range(-0.08, 0.08), 0, _rng.randf_range(-0.08, 0.08))
	var tpts: Array[Vector3] = [base, mid, top]
	var trad: Array[float] = [tr * 1.25, tr * 1.02, tr * 0.92]
	_tube(tpts, trad, sides, 0.0)
	# The canopy drifts the way the trunk leans, as wind-shaped acacias do.
	var cc := Vector3(top.x * 1.6, H, top.z * 1.6)
	_crown = cc
	var limbs := _rng.randi_range(2, 4)
	var phi := _rng.randf() * TAU
	var tips: Array[Vector3] = []
	for l in limbs:
		phi += TAU / limbs + _rng.randf_range(-0.45, 0.45)
		var reach := R * _rng.randf_range(0.35, 0.65)
		var end := cc + Vector3(cos(phi) * reach, _rng.randf_range(-0.35, 0.15), sin(phi) * reach)
		var lr := tr * _rng.randf_range(0.62, 0.78)
		var lp := _limb(top, end, lr, sides, 0.35)
		tips.append(end)
		var subs := _rng.randi_range(2, 3) if _detail == 1 else 2
		for k in subs:
			var t := _rng.randf_range(0.45, 0.78)
			var a := phi + _rng.randf_range(-1.2, 1.2)
			var r2 := R * _rng.randf_range(0.6, 1.0)
			var e2 := cc + Vector3(cos(a) * r2, _rng.randf_range(-0.25, 0.25), sin(a) * r2)
			var sp := _limb(_at(lp, t), e2, lr * 0.5, maxi(sides - 3, 3), 0.15)
			tips.append(e2)
			if _detail == 1:
				# A few twigs fanning up into the canopy from each branch.
				for q in 2:
					var a3 := a + _rng.randf_range(-0.8, 0.8)
					var r3 := R * _rng.randf_range(0.4, 0.95)
					var e3 := cc + Vector3(cos(a3) * r3, _rng.randf_range(-0.1, 0.3), sin(a3) * r3)
					_limb(_at(sp, _rng.randf_range(0.4, 0.8)), e3, lr * 0.22, 3, 0.1)
					tips.append(e3)
	# Canopy: sprays at every tip plus infill so it reads as one flat sheet.
	for tip in tips:
		_flat_pad(tip + Vector3.UP * 0.2, _rng.randf_range(1.5, 2.3))
	var fill := 16 if _detail == 1 else 8
	for i in fill:
		var a := _rng.randf() * TAU
		var rr := sqrt(_rng.randf()) * R * 0.9
		var y := 0.35 * (1.0 - (rr / R) * (rr / R)) + _rng.randf_range(-0.12, 0.12)
		if fever and i % 3 == 0:
			y -= _rng.randf_range(1.2, 2.2)   # a lower tier
		_flat_pad(cc + Vector3(cos(a) * rr, y, sin(a) * rr), _rng.randf_range(1.4, 2.1))


## A limb from `a` to `b` that rises first, then bends outward (`arch` lifts
## the middle). Returns its points.
func _limb(a: Vector3, b: Vector3, r: float, sides: int, arch: float) -> Array[Vector3]:
	var segs := 7 if _detail == 1 else 3
	var d := b - a
	var span := d.length()
	var c := a + Vector3(d.x * 0.25, d.y * 0.8, d.z * 0.25) + Vector3.UP * span * arch * 0.3
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var bare: Array[float] = []
	for i in segs + 1:
		var t := float(i) / segs
		var p := a.lerp(c, t).lerp(c.lerp(b, t), t)
		if i > 0 and i < segs:
			# (slow bends: the limb wanders, it doesn't kink at every ring)
			p += Vector3(_noise.get_noise_3dv(p * 0.9), _noise.get_noise_3dv(p * 0.9 + Vector3(9, 0, 0)) * 0.5,
				_noise.get_noise_3dv(p * 0.9 + Vector3(0, 0, 13))) * 0.4 * sin(PI * t)
		pts.append(p)
		# thins toward a twig end, with a swollen collar where it leaves the trunk
		var rr := maxf(r * (0.2 + 0.8 * pow(1.0 - t, 0.85)), 0.012)
		bare.append(rr)
		radii.append(rr * (1.0 + 0.3 * exp(-t * span / maxf(1.6 * r, 0.01))))
	_tube_auto(pts, radii, bare, sides)
	return pts


## Flat, slightly domed layer of leaf sprays around `c` (acacia canopy),
## with drooping edge sprays that give the sheet its thickness.
func _flat_pad(c: Vector3, r: float) -> void:
	var layers := 3 if _detail == 1 else 2
	for i in layers:
		var a := _rng.randf() * TAU
		var u := Vector3(cos(a), _rng.randf_range(-0.08, 0.08), sin(a)).normalized()
		var v := Vector3(-sin(a), _rng.randf_range(-0.08, 0.08), cos(a)).normalized()
		var p := c + Vector3.UP * (i * 0.12 - 0.1)
		var s := r * _rng.randf_range(0.8, 1.05)
		var q := [p - u * s - v * s * 0.6, p + u * s - v * s * 0.6, p + u * s + v * s * 0.6, p - u * s + v * s * 0.6]
		_quad(q, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)],
			[_canopy_n(q[0]), _canopy_n(q[1]), _canopy_n(q[2]), _canopy_n(q[3])])
	var edges := 4 if _detail == 1 else 2
	for i in edges:
		var a := _rng.randf() * TAU
		var out := Vector3(cos(a), -0.45, sin(a)).normalized()
		var side := Vector3(-sin(a), 0, cos(a))
		var p0 := c + Vector3(cos(a), 0, sin(a)) * r * 0.35
		var w := r * 0.4
		var q := [p0 - side * w, p0 + side * w, p0 + out * r * 0.8 + side * w, p0 + out * r * 0.8 - side * w]
		_quad(q, [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)],
			[_canopy_n(q[0]), _canopy_n(q[1]), _canopy_n(q[2]), _canopy_n(q[3])])


## Canopy normals: mostly up, turning outward toward the rim.
func _canopy_n(p: Vector3) -> Vector3:
	var o := Vector3(p.x - _crown.x, 0.0, p.z - _crown.z) / maxf(_canopy_r, 0.5)
	return (Vector3.UP + o * 0.6).normalized()


## Baobab: a massive bottle-shaped trunk with a crown of short, thick,
## root-like branches carrying sparse leaves.
func _baobab() -> void:
	var h := _rng.randf_range(5.0, 7.5)
	var R0 := _rng.randf_range(1.15, 1.6)
	_height = h + 3.0
	var sides := 14 if _detail == 1 else 8
	var segs := 9 if _detail == 1 else 5
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var lean := Vector2(_rng.randf_range(-0.15, 0.15), _rng.randf_range(-0.15, 0.15))
	for i in segs + 1:
		var t := float(i) / segs
		pts.append(Vector3(lean.x * t * t * h, -0.6 + (h + 0.6) * t, lean.y * t * t * h))
		# Flared foot, swollen belly, then a quick taper into the branches.
		var bulge := 1.0 + 0.12 * sin(PI * clampf(t * 1.3, 0.0, 1.0)) + 0.25 * (1.0 - smoothstep(0.0, 0.12, t))
		radii.append(R0 * bulge * lerpf(1.0, 0.55, smoothstep(0.6, 1.0, t)))
	_tube(pts, radii, sides, 0.0)
	var top := pts[-1]
	_crown = top + Vector3.UP * 2.0
	var cap: Array[Vector3] = [top - Vector3.UP * 0.2, top + Vector3.UP * 0.35]
	var cap_r: Array[float] = [radii[-1], radii[-1] * 0.3]
	_tube(cap, cap_r, sides, 0.0)
	var n := _rng.randi_range(5, 8)
	var phi := _rng.randf() * TAU
	var br := radii[-1] * 0.42
	for k in n:
		phi += TAU / n + _rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(phi), 0, sin(phi))
		var start := top + out * radii[-1] * 0.5 + Vector3.UP * _rng.randf_range(-0.6, 0.1)
		var L := _rng.randf_range(2.6, 4.4)
		var end := start + out * L * 0.92 + Vector3.UP * L * _rng.randf_range(0.25, 0.65)
		var bp := _limb(start, end, br * _rng.randf_range(0.85, 1.1), maxi(sides / 2, 5), 0.12)
		for m in 3:
			var a := phi + _rng.randf_range(-1.0, 1.0)
			var tip := end + Vector3(cos(a), _rng.randf_range(0.2, 0.7), sin(a)) * _rng.randf_range(0.8, 1.5)
			_limb(_at(bp, _rng.randf_range(0.55, 0.95)), tip, br * 0.42, 4 if _detail == 1 else 3, 0.05)
			for c in (2 if _detail == 1 else 1):
				var cpos := tip + Vector3(_rng.randfn(), _rng.randfn() * 0.4, _rng.randfn()) * 0.3
				_cluster_card(tip, ((tip - end).normalized() + (cpos - tip) * 2.0).normalized(), _rng.randf_range(0.6, 1.0))


# --------------------------------------------------------------------------
# Tropical and wetland trees
# --------------------------------------------------------------------------

## Rainforest giant (kapok): a tall, straight, pale trunk on wide plank
## buttresses, a few huge near-horizontal limbs high up carrying a broad,
## layered umbrella crown, and lianas hanging from the limbs.
func _kapok() -> void:
	var h := _rng.randf_range(16.0, 22.0)
	var r0 := _rng.randf_range(0.5, 0.7)
	_height = h + 5.0
	var sides := 12 if _detail == 1 else 7
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var segs := 10 if _detail == 1 else 5
	for i in segs + 1:
		var t := float(i) / segs
		pts.append(Vector3(_rng.randf_range(-0.1, 0.1) * t, -0.5 + (h + 0.5) * t, _rng.randf_range(-0.1, 0.1) * t))
		# The trunk widens into its root collar over the lowest few metres.
		var flare := 1.0 + 0.35 * pow(1.0 - smoothstep(0.0, 0.14, t), 2.0)
		radii.append(r0 * lerpf(1.0, 0.55, t) * flare)
	_tube(pts, radii, sides, 0.0)
	# A big sprawling root system: thick roots leave the trunk a metre or two
	# up, arch down into the soil and snake away across the forest floor.
	_root_system(r0, _rng.randi_range(7, 9), Vector2(2.6, 4.4), Vector2(0.9, 1.9), 0.62)
	var top := pts[-1]
	_crown = top + Vector3.UP * 2.5
	var limbs := _rng.randi_range(4, 6)
	var phi := _rng.randf() * TAU
	for l in limbs:
		phi += TAU / limbs + _rng.randf_range(-0.4, 0.4)
		var start := _at(pts, _rng.randf_range(0.8, 0.98))
		var reach := _rng.randf_range(5.0, 8.0)
		var end := start + Vector3(cos(phi) * reach, _rng.randf_range(1.0, 3.0), sin(phi) * reach)
		var lp := _limb(start, end, r0 * 0.38, maxi(sides / 2, 4), 0.2)
		for k in (4 if _detail == 1 else 3):
			var a2 := phi + _rng.randf_range(-1.1, 1.1)
			var e2 := end + Vector3(cos(a2), _rng.randf_range(0.0, 0.8), sin(a2)) * _rng.randf_range(2.0, 3.8)
			_limb(_at(lp, _rng.randf_range(0.5, 0.95)), e2, r0 * 0.14, 4, 0.1)
			# A broad, flat-bottomed mass of leaves at each branch end.
			for c in (9 if _detail == 1 else 5):
				var cpos := e2 + Vector3(_rng.randfn() * 1.6, _rng.randf_range(-0.2, 1.0), _rng.randfn() * 1.6)
				# (each spray springs from the branch end, fanning out toward where it used to float)
				_cluster_card(e2, ((e2 - start).normalized() * 0.5 + (cpos - e2).normalized()).normalized(), _rng.randf_range(2.2, 3.2) * (1.3 if _detail == 0 else 1.0))
		# Lianas.
		if _detail == 1:
			for k in 2:
				var hang := _at(lp, _rng.randf_range(0.3, 0.9))
				var drop := _rng.randf_range(6.0, minf(hang.y - 1.0, 14.0))
				var lpts: Array[Vector3] = [hang, hang + Vector3(_rng.randf_range(-0.4, 0.4), -drop * 0.5, _rng.randf_range(-0.4, 0.4)),
					hang + Vector3(_rng.randf_range(-0.8, 0.8), -drop, _rng.randf_range(-0.8, 0.8))]
				var lr: Array[float] = [0.03, 0.025, 0.02]
				_tube(lpts, lr, 3, 0.0)


## Roots fanning out around a trunk of radius `r0`: `count` main roots
## of `reach` length leaving the trunk at `start_h` height.
func _root_system(r0: float, count: int, reach: Vector2, start_h: Vector2, radius_k: float) -> void:
	var a0 := _rng.randf() * TAU
	for i in count:
		var a := a0 + TAU * i / count + _rng.randf_range(-0.3, 0.3)
		var heading := Vector3(cos(a), 0.0, sin(a))
		var h0 := _rng.randf_range(start_h.x, start_h.y)
		_root(heading * r0 * 0.4 + Vector3.UP * h0, heading, _rng.randf_range(reach.x, reach.y),
			r0 * radius_k * _rng.randf_range(0.8, 1.15), 0, false)


## One root: from `start` it arches down into the ground (unless it already
## starts there), then wanders along the surface, half buried, sinking out
## of sight and surfacing again, knotted and tapering, forking into smaller
## roots.
func _root(start: Vector3, heading: Vector3, length: float, radius: float, depth: int, on_ground: bool) -> void:
	# (the far mesh keeps only the stretch that flares from the trunk: three rings of three
	# sides and no forks. Further out a root is under the grass, and at that distance
	# roots were a third of a far tree's bark.)
	var segs := (12 if depth == 0 else 7) if _detail == 1 else 3
	var sides := (8 if depth == 0 else 5) if _detail == 1 else 3
	var phase := _rng.randf() * TAU
	var knots := _rng.randf() * TAU
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var p := Vector3(start.x, 0.0, start.z)
	var dir := heading
	var step := length / segs
	for i in segs + 1:
		var t := float(i) / segs
		if i > 0:
			dir = dir.rotated(Vector3.UP, _rng.randf_range(-0.38, 0.38))
			p += dir * step * (0.6 if (i == 1 and not on_ground) else 1.0)
		# Thick where it leaves the trunk, thinning fast, with knots along it.
		var r := maxf(radius * lerpf(1.0, 0.14, pow(t, 0.6)) * (1.0 + 0.16 * sin(t * 13.0 + knots)), 0.015)
		# Height: an arch from the trunk down to the soil, then half buried,
		# rising and dipping along its run.
		# Further out it dives under the soil (so it never floats over a slope).
		var surface := -r * 0.35 + r * 0.4 * sin(t * 8.0 + phase) - pow(t, 1.6) * (radius * 0.9 + 0.3)
		var y := surface
		if not on_ground:
			var drop := 1.0 - smoothstep(0.0, 0.32, t)
			y = lerpf(surface, start.y, drop * drop * (3.0 - 2.0 * drop))
		pts.append(Vector3(p.x, y, p.z))
		radii.append(r)
	_tube(pts, radii, sides, 0.0)
	if depth >= 1:
		return
	# Forks.
	for k in (_rng.randi_range(1, 3) if _detail == 1 else 0):
		var tb := _rng.randf_range(0.3, 0.75)
		var idx := int(tb * segs)
		var bdir := (pts[mini(idx + 1, segs)] - pts[idx])
		bdir.y = 0.0
		bdir = bdir.normalized().rotated(Vector3.UP, _rng.randf_range(0.5, 1.1) * (-1.0 if _rng.randf() < 0.5 else 1.0))
		_root(pts[idx], bdir, length * (1.0 - tb) * _rng.randf_range(0.5, 0.9), radii[idx] * 0.6, depth + 1, true)


## Banana clump: a few soft pseudostems, each crowned by huge paddle leaves
## that arch out and droop.
func _banana() -> void:
	_height = 5.0
	var stems := _rng.randi_range(2, 4) if _detail == 1 else 2
	for st in stems:
		var base := Vector3(_rng.randf_range(-0.6, 0.6), 0.0, _rng.randf_range(-0.6, 0.6)) if st > 0 else Vector3.ZERO
		var h := _rng.randf_range(2.4, 3.8) * (1.0 if st == 0 else _rng.randf_range(0.5, 0.85))
		var r := _rng.randf_range(0.11, 0.16) * (h / 3.2)
		var tip := base + Vector3(_rng.randf_range(-0.2, 0.2), h, _rng.randf_range(-0.2, 0.2))
		var spts: Array[Vector3] = [base + Vector3.DOWN * 0.3, base.lerp(tip, 0.5), tip]
		var srad: Array[float] = [r * 1.2, r, r * 0.75]
		_tube(spts, srad, 7 if _detail == 1 else 5, 0.0)
		_crown = tip
		var leaves := (_rng.randi_range(7, 10) if _detail == 1 else 5) if st == 0 else 5
		for k in leaves:
			var phi := k * 2.39996 + _rng.randf_range(-0.3, 0.3)
			var age := float(k) / leaves
			var e0 := lerpf(1.25, 0.2, age)
			var L := _rng.randf_range(1.8, 2.6) * clampf(h / 3.2, 0.6, 1.0)
			var d := Vector3(cos(phi) * cos(e0), sin(e0), sin(phi) * cos(e0))
			var spine: Array[Vector3] = [tip]
			var nseg := 6 if _detail == 1 else 3
			for i in nseg:
				d = (d + Vector3(0, -lerpf(0.12, 0.35, age), 0)).normalized()
				spine.append(spine[-1] + d * L / nseg)
			_frond(spine, L * 0.2)


## Bald cypress: a tall, tapering trunk on a broad fluted base, "knees"
## poking up around it, a narrow, flat-topped crown of feathery sprays and
## grey Spanish moss hanging from the branches.
func _cypress() -> void:
	var h := _rng.randf_range(12.0, 17.0)
	var r := _rng.randf_range(0.28, 0.38)
	_height = h
	var sides := 12 if _detail == 1 else 7
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var segs := 9 if _detail == 1 else 5
	for i in segs + 1:
		var t := float(i) / segs
		pts.append(Vector3(0, -0.5 + (h + 0.5) * t, 0))
		var flare := 1.0 + 1.6 * pow(1.0 - smoothstep(0.0, 0.16, t), 2.0)
		radii.append(r * flare * lerpf(1.0, 0.3, t))
	_tube_ribbed(pts, radii, sides, 6 if _detail == 1 else 0)
	# Knees.
	if _detail == 1:
		for k in _rng.randi_range(5, 9):
			var a := _rng.randf() * TAU
			var d := _rng.randf_range(1.2, 3.2)
			var kb := Vector3(cos(a) * d, -0.2, sin(a) * d)
			var kh := _rng.randf_range(0.25, 0.7)
			var kp: Array[Vector3] = [kb, kb + Vector3.UP * kh * 0.6, kb + Vector3.UP * kh]
			var kr: Array[float] = [0.14, 0.09, 0.03]
			_tube(kp, kr, 5, 0.0)
	_crown = Vector3(0, h * 0.7, 0)
	var n := 24 if _detail == 1 else 12
	for b in n:
		var t := lerpf(0.35, 0.97, float(b) / (n - 1))
		var pos := _at(pts, t)
		var a := b * 2.39996 + _rng.randf_range(-0.3, 0.3)
		var reach := lerpf(2.4, 1.3, t) * _rng.randf_range(0.8, 1.15)
		var end := pos + Vector3(cos(a) * reach, _rng.randf_range(0.0, 0.5), sin(a) * reach)
		var bpts := _limb(pos, end, r * 0.22, 4 if _detail == 1 else 3, 0.05)
		var dir := (end - pos).normalized()
		# Several short feathery sprays along each branch, fanned out.
		_uv_rect = Rect2(0, 0, 1, 0.5)
		for k in (4 if _detail == 1 else 2):
			var st := _at(bpts, _rng.randf_range(0.15, 0.75))
			var side := dir.cross(Vector3.UP).normalized() * _rng.randf_range(-0.6, 0.6)
			_card_along(st, st + (dir + side + Vector3.UP * _rng.randf_range(-0.1, 0.25)).normalized() * _rng.randf_range(1.0, 1.4),
				_rng.randf_range(0.8, 1.05), _rng.randf_range(-0.4, 0.4))
		_card_along(bpts[-2], end + dir * 0.6, 0.9, _rng.randf_range(-0.3, 0.3))
		# Spanish moss.
		_uv_rect = Rect2(0, 0.5, 1, 0.5)
		if _rng.randf() < 0.45:
			_moss(_at(bpts, _rng.randf_range(0.3, 0.9)), _rng.randf_range(1.0, 2.2))
		_uv_rect = Rect2(0, 0, 1, 1)
	# Flat top.
	_uv_rect = Rect2(0, 0, 1, 0.5)
	for k in 3:
		var a := k * TAU / 3.0
		_card_along(pts[-1] + Vector3.DOWN * 1.2, pts[-1] + Vector3(cos(a) * 1.4, 0.2, sin(a) * 1.4), 1.4, 0.0)
	_uv_rect = Rect2(0, 0, 1, 1)


## A hanging curtain of moss (uses the lower half of the cypress texture).
func _moss(top: Vector3, length: float) -> void:
	var side := Vector3(cos(_rng.randf() * TAU), 0, sin(_rng.randf() * TAU)).normalized()
	var w := 0.35
	var bot := top + Vector3.DOWN * length + Vector3(_rng.randf_range(-0.2, 0.2), 0, _rng.randf_range(-0.2, 0.2))
	var nrm := side.cross(Vector3.UP).normalized()
	nrm = (nrm + Vector3.UP * 0.3).normalized()
	_quad([top - side * w, top + side * w, bot + side * w * 0.5, bot - side * w * 0.5],
		[Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)], [nrm, nrm, nrm, nrm])


## Mangrove (red mangrove): a crooked trunk standing on a dense tangle of
## stilt roots. They leave the lower trunk at many heights, the higher ones
## arching further out before they bend and plunge into the mud, some
## forking near the ground. A few thin drop roots curve down from the low
## branches, and the crown is a dense, rounded dome of leathery leaves.
func _mangrove() -> void:
	var junction := _rng.randf_range(1.3, 2.1)     # where the trunk sits on its roots
	var h := _rng.randf_range(3.2, 5.2)
	var r := _rng.randf_range(0.13, 0.19)
	_height = junction + h + 3.0
	var sides := 8 if _detail == 1 else 5
	var lean := Vector3(_rng.randf_range(-0.35, 0.35), 0.0, _rng.randf_range(-0.35, 0.35))
	# The trunk runs right down into the mud (no gap under the tree), the
	# stilt roots growing out around it.
	var tpts: Array[Vector3] = [Vector3(0, -0.5, 0), Vector3(0, junction * 0.5, 0), Vector3(0, junction, 0) + lean * 0.1,
		Vector3(0, junction + h * 0.45, 0) + lean * 0.6, Vector3(0, junction + h, 0) + lean]
	var trad: Array[float] = [r * 1.35, r * 1.2, r * 1.1, r * 0.9, r * 0.62]
	_tube(tpts, trad, sides, 0.0)

	# Stilt roots.
	var count := _rng.randi_range(18, 24) if _detail == 1 else 9
	var phi := _rng.randf() * TAU
	for k in count:
		phi += 2.39996 + _rng.randf_range(-0.25, 0.25)
		var out := Vector3(cos(phi), 0.0, sin(phi))
		var side := Vector3(-out.z, 0.0, out.x)
		var h0 := _rng.randf_range(0.35, junction + 0.7)
		var start := Vector3(0, h0, 0) + lean * clampf((h0 - junction + 0.6) / h, 0.0, 1.0) * 0.6 + out * r * 0.5
		var reach := (0.7 + h0 * 0.85) * _rng.randf_range(0.8, 1.15)
		var foot := out * reach + side * _rng.randf_range(-0.35, 0.35) + Vector3.DOWN * 0.45
		var segs := 8 if _detail == 1 else 4
		var rp: Array[Vector3] = []
		var rr: Array[float] = []
		var rr0 := r * _rng.randf_range(0.24, 0.36)
		for i in segs + 1:
			var t := float(i) / segs
			# Drops steeply from the trunk, then from about the middle it
			# bends outward and runs at a gentler slope into the mud.
			var u := 1.0 - t
			var q := start.lerp(foot, t)
			q.y = lerpf(start.y, foot.y, 1.0 - (0.5 * u + 0.5 * smoothstep(0.4, 1.0, u)))
			if i > 0 and i < segs:
				q += Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.5, 0.5), _rng.randf_range(-1, 1)) * reach * 0.012
			rp.append(q)
			rr.append(rr0 * lerpf(1.0, 0.72, t) * (1.0 + 0.25 * smoothstep(0.85, 1.0, t)))
		_tube(rp, rr, 5 if _detail == 1 else 4, 0.0)
		# Some fork near the mud.
		if _detail == 1 and _rng.randf() < 0.35:
			var fp := _at(rp, 0.72)
			var f2 := fp + (out + side * _rng.randf_range(-1.0, 1.0)).normalized() * reach * 0.25
			f2.y = -0.45
			var fpts: Array[Vector3] = [fp, fp.lerp(f2, 0.5), f2]
			var frad: Array[float] = [rr0 * 0.6, rr0 * 0.5, rr0 * 0.55]
			_tube(fpts, frad, 4, 0.0)

	# Crown: crooked limbs carrying dense clusters of leaves.
	var top := tpts[-1]
	_crown = top + Vector3.UP * 0.8
	var limbs := 8 if _detail == 1 else 5
	for b in limbs:
		var a := b * 2.39996 + _rng.randf_range(-0.3, 0.3)
		var st := _at(tpts, _rng.randf_range(0.72, 1.0))
		var reach := _rng.randf_range(1.6, 3.0)
		var end := top + Vector3(cos(a) * reach, _rng.randf_range(0.2, 1.5), sin(a) * reach)
		var bp := _limb(st, end, r * 0.42, 4, 0.2)
		var ends: Array[Vector3] = [end]
		if _detail == 1:
			for k in 2:
				var a2 := a + _rng.randf_range(-0.9, 0.9)
				var e2 := end + Vector3(cos(a2), _rng.randf_range(-0.1, 0.6), sin(a2)) * _rng.randf_range(0.7, 1.3)
				_limb(_at(bp, _rng.randf_range(0.5, 0.9)), e2, r * 0.18, 3, 0.1)
				ends.append(e2)
		for e in ends:
			for c in (8 if _detail == 1 else 4):
				var cpos: Vector3 = e + Vector3(_rng.randfn() * 0.7, _rng.randfn() * 0.4 + 0.2, _rng.randfn() * 0.7)
				_cluster_card(e, ((e - top).normalized() * 0.5 + (cpos - e).normalized()).normalized(), _rng.randf_range(1.2, 1.7) * (1.4 if _detail == 0 else 1.0))
		# Thin drop roots curving down from the lowest limbs.
		if _detail == 1 and st.y < junction + h * 0.75 and _rng.randf() < 0.5:
			var hp := _at(bp, _rng.randf_range(0.4, 0.8))
			var away := Vector3(hp.x, 0.0, hp.z).normalized()
			var dpts: Array[Vector3] = [hp, hp + away * 0.4 + Vector3.DOWN * hp.y * 0.35,
				hp + away * 0.7 + Vector3.DOWN * hp.y * 0.75, Vector3(hp.x, -0.4, hp.z) + away * 0.85]
			var drad: Array[float] = [0.022, 0.02, 0.02, 0.026]
			_tube(dpts, drad, 3, 0.0)

# --------------------------------------------------------------------------
# Geometry
# --------------------------------------------------------------------------

# ---------------------------------------------------------------- trees that grow nowhere on Earth
## Lantern tree: a pale, smooth trunk opening into long branches that arc
## up and over, trailing curtains of dark leaves hung with glowing pods.
func _lantern() -> void:
	var h := _rng.randf_range(4.5, 6.5)
	var r := _rng.randf_range(0.2, 0.28)
	_height = h + 2.0
	var sides := 9 if _detail == 1 else 5
	var pts: Array[Vector3] = [Vector3(0, -0.5, 0), Vector3(0.1, h * 0.5, 0.05), Vector3(0, h, 0)]
	var radii: Array[float] = [r * 1.3, r, r * 0.7]
	_tube(pts, radii, sides, 0.0)
	_root_system(r, 5, Vector2(1.2, 2.2), Vector2(0.2, 0.4), 0.5)
	_crown = Vector3(0, h + 0.5, 0)
	var arms := 7 if _detail == 1 else 5
	for k in arms:
		var a := TAU * k / arms + _rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0, sin(a))
		var reach := _rng.randf_range(2.5, 4.0)
		var top := Vector3(0, h, 0) + out * reach * 0.5 + Vector3.UP * _rng.randf_range(1.2, 2.0)
		var end := Vector3(0, h, 0) + out * reach + Vector3.UP * _rng.randf_range(0.0, 0.6)
		var bp: Array[Vector3] = []
		var br: Array[float] = []
		var st := Vector3(0, h * 0.92, 0)
		for i in 7:
			var t := i / 6.0
			bp.append(st.lerp(top, t).lerp(top.lerp(end, t), t))
			br.append(maxf(r * 0.45 * (1.0 - t * 0.8), 0.02))
		_tube(bp, br, 5 if _detail == 1 else 3, 0.0)
		for i in (6 if _detail == 1 else 3):
			var t := _rng.randf_range(0.35, 1.0)
			_strand(_at(bp, t), _rng.randf_range(2.0, 3.6))


## Spiral tree: a trunk that twists as it rises, crowned by a fountain of
## long violet fronds whose tips curl and glow.
func _spiral() -> void:
	var h := _rng.randf_range(6.0, 9.0)
	var r := _rng.randf_range(0.22, 0.3)
	_height = h + 3.0
	var sides := 9 if _detail == 1 else 5
	var pts: Array[Vector3] = []
	var radii: Array[float] = []
	var turns := _rng.randf_range(0.8, 1.4)
	var segs := 12 if _detail == 1 else 6
	for i in segs + 1:
		var t := float(i) / segs
		var a := t * TAU * turns
		var sway := 0.35 * sin(t * PI)
		pts.append(Vector3(cos(a) * sway, -0.5 + (h + 0.5) * t, sin(a) * sway))
		radii.append(r * lerpf(1.3, 0.6, t))
	_tube(pts, radii, sides, 0.0)
	_root_system(r, 4, Vector2(1.0, 1.8), Vector2(0.2, 0.35), 0.5)
	var top := pts[-1]
	_crown = top + Vector3.UP * 0.6
	var fronds := 16 if _detail == 1 else 9
	for k in fronds:
		var phi := k * 2.39996
		var age := float(k) / fronds
		var e0 := lerpf(1.2, 0.0, age) + _rng.randf_range(-0.1, 0.1)
		var L := _rng.randf_range(3.2, 4.8)
		var d := Vector3(cos(phi) * cos(e0), sin(e0), sin(phi) * cos(e0))
		var spine: Array[Vector3] = [top]
		var nseg := 8 if _detail == 1 else 4
		for i in nseg:
			var t := float(i + 1) / nseg
			# Droop, then curl back up at the tip.
			d = (d + Vector3(0, -0.28 + 0.5 * smoothstep(0.7, 1.0, t), 0)).normalized()
			spine.append(spine[-1] + d * L / nseg)
		_frond(spine, L * 0.22)



## Giant glowing mushrooms: one tall one (7-13 m), often with a smaller one or
## two at its foot. Pale fibrous stems (bark); the caps are solid domes on
## the leaf surface, so their spots, rim and gills glow (foliage emissive).
## The cap texture runs from the crown (u 0) over the rim (u 0.75) to the
## gills underneath (u 1); v goes round.
func _mushroom() -> void:
	var count := 1 + (1 if _rng.randf() < 0.6 else 0) + (1 if _rng.randf() < 0.3 else 0)
	var main_h := _rng.randf_range(7.0, 13.0)
	_height = main_h + 1.5
	_crown = Vector3(0, main_h, 0)
	var sides := 12 if _detail == 1 else 6
	var segs := 22 if _detail == 1 else 10
	for k in count:
		var hh := main_h * (1.0 if k == 0 else _rng.randf_range(0.3, 0.55))
		var off := Vector3.ZERO
		if k > 0:
			var a := _rng.randf() * TAU
			off = Vector3(cos(a), 0, sin(a)) * _rng.randf_range(1.6, 2.8)
		var la := _rng.randf() * TAU
		var lean := Vector3(cos(la), 0, sin(la)) * hh * _rng.randf_range(0.05, 0.16)
		var r := hh * _rng.randf_range(0.05, 0.065)
		var pts: Array[Vector3] = []
		var radii: Array[float] = []
		for i in 7:
			var t := i / 6.0
			pts.append(off + lean * sin(t * PI * 0.5) + Vector3.UP * (-0.5 + (hh + 0.5) * t))
			radii.append(r * (1.0 + 0.7 * pow(1.0 - t, 3.0)) * (0.85 + 0.15 * t))
		_tube(pts, radii, sides, 0.0)
		_cap(pts[-1] + Vector3.UP * 0.1, hh * _rng.randf_range(0.36, 0.5), segs)


## A mushroom cap round `top`: a dome, a rolled rim and gills underneath.
func _cap(top: Vector3, R: float, segs: int) -> void:
	# profile: (radius, height, u)
	var prof := [Vector2(0.0, 0.34), Vector2(0.3, 0.31), Vector2(0.55, 0.24), Vector2(0.76, 0.14),
		Vector2(0.92, 0.03), Vector2(1.0, -0.06), Vector2(0.94, -0.11), Vector2(0.7, -0.07),
		Vector2(0.4, -0.03), Vector2(0.08, 0.0)]
	var us := [0.0, 0.16, 0.32, 0.48, 0.64, 0.75, 0.8, 0.88, 0.95, 1.0]
	var tilt := Vector3(_rng.randf_range(-0.08, 0.08), 0, _rng.randf_range(-0.08, 0.08))
	var vs: Array[Vector3] = []
	var ns: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	for i in prof.size():
		var p: Vector2 = prof[i]
		var pa: Vector2 = prof[maxi(i - 1, 0)]
		var pb: Vector2 = prof[mini(i + 1, prof.size() - 1)]
		var tng := (pb - pa).normalized()
		var nn := Vector2(tng.y, -tng.x)          # outward: up on the dome, down under it
		for sgi in segs + 1:
			var a := TAU * sgi / segs
			var dir := Vector3(cos(a), 0, sin(a))
			var wav := 1.0 + 0.04 * sin(a * 5.0 + R)
			vs.append(top + dir * p.x * R * wav + Vector3.UP * (p.y * R + dir.dot(tilt) * p.x * R))
			ns.append(Vector3.UP if i == 0 else (dir * nn.x + Vector3.UP * nn.y).normalized())
			uvs.append(Vector2(us[i], float(sgi) / segs))
	for i in prof.size() - 1:
		for sgi in segs:
			var a := i * (segs + 1) + sgi
			var b := a + 1
			var c := a + segs + 1
			var d := c + 1
			for k in [a, c, b, b, c, d]:
				_leaf.set_normal(ns[k])
				_leaf.set_uv(uvs[k])
				_leaf.add_vertex(vs[k])
			_leaf_n += 6


## A crystal cluster: hexagonal prisms with pointed tips fanning out of a
## quartz boulder, the middle one tallest (2-10 m). Faceted (flat normals),
## on the leaf surface so their tips glow; the boulder is the bark.
func _crystal() -> void:
	var base_r := _rng.randf_range(1.0, 1.6)
	var rock_pts: Array[Vector3] = [Vector3(0, -0.6, 0), Vector3(0, 0.2, 0), Vector3(0, 0.6, 0), Vector3(0, 0.8, 0)]
	var rock_r: Array[float] = [base_r * 1.15, base_r, base_r * 0.6, 0.05]
	_tube(rock_pts, rock_r, 7 if _detail == 1 else 5, 0.0)
	var n := _rng.randi_range(5, 9)
	var tallest := _rng.randf_range(5.0, 10.0)
	_height = tallest + 1.0
	_crown = Vector3(0, tallest * 0.6, 0)
	for k in n:
		var lead := k == 0
		var L := tallest if lead else tallest * _rng.randf_range(0.25, 0.7)
		var r := L * _rng.randf_range(0.07, 0.1)
		var a := _rng.randf() * TAU
		var tilt := 0.0 if lead else _rng.randf_range(0.25, 0.75)
		var dir := (Vector3.UP * cos(tilt) + Vector3(cos(a), 0, sin(a)) * sin(tilt)).normalized()
		var at := Vector3(cos(a), 0, sin(a)) * (0.0 if lead else _rng.randf_range(0.2, base_r * 0.7)) + Vector3.UP * 0.2
		_prism(at - dir * 0.6, dir, L + 0.6, r, _rng.randf() * TAU)


## One hexagonal crystal: six flat sides and a six-faced point (u along it).
func _prism(base: Vector3, dir: Vector3, L: float, r: float, roll: float) -> void:
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized().rotated(dir, roll)
	var fwd := dir.cross(side).normalized()
	var body := L - r * 1.6
	var tip := base + dir * L
	for f in 6:
		var a0 := TAU * f / 6.0
		var a1 := TAU * (f + 1) / 6.0
		var p0 := side * cos(a0) * r + fwd * sin(a0) * r
		var p1 := side * cos(a1) * r + fwd * sin(a1) * r
		var b0 := base + p0
		var b1 := base + p1
		var t0 := base + dir * body + p0
		var t1 := base + dir * body + p1
		var n := (p0 + p1).normalized()
		var v := (f + 0.5) / 6.0
		_quad([b0, b1, t1, t0], [Vector2(0.0, v), Vector2(0.0, v), Vector2(0.8, v), Vector2(0.8, v)], [n, n, n, n])
		var tn := ((t1 - t0).cross(tip - t0)).normalized()
		if tn.dot(n) < 0.0:
			tn = -tn
		_leaf.set_normal(tn)
		_leaf.set_uv(Vector2(0.8, v))
		_leaf.add_vertex(t0)
		_leaf.set_normal(tn)
		_leaf.set_uv(Vector2(0.8, v))
		_leaf.add_vertex(t1)
		_leaf.set_normal(tn)
		_leaf.set_uv(Vector2(1.0, v))
		_leaf.add_vertex(tip)
		_leaf_n += 3


func _tube(pts: Array[Vector3], radii: Array[float], sides: int, v0: float) -> void:
	_tube_ribbed(pts, radii, sides, 0, v0)


## How many sides a limb this thick needs.
func _sides_for(r: float, most: int) -> int:
	var n := 3
	if _detail == 1:
		n = 9 if r >= 0.22 else (7 if r >= 0.12 else (5 if r >= 0.06 else (4 if r >= 0.025 else 3)))
	else:
		n = 6 if r >= 0.22 else (4 if r >= 0.1 else 3)
	return mini(n, most)


## A limb as a run of tubes with fewer sides as it thins (`thick` decides: the limb's
## radii without its collar), so a bough that ends in a twig doesn't carry a trunk's
## worth of triangles to its tip.
func _tube_auto(pts: Array[Vector3], radii: Array[float], thick: Array[float], most: int) -> void:
	var last := pts.size() - 1
	var i := 0
	var v := 0.0
	_carry = Vector3.ZERO
	_carry_rep = 0.0
	while i < last:
		var sides := _sides_for(thick[i], most)
		var j := i + 1
		while j < last and _sides_for(thick[j], most) == sides:
			j += 1
		var rp: Array[Vector3] = []
		var rr: Array[float] = []
		for q in range(i, j + 1):
			rp.append(pts[q])
			rr.append(radii[q])
		_tube_ribbed(rp, rr, sides, 0, v, j == last)
		_carry = _frame
		_carry_rep = _frame_rep
		for q in range(i, j):
			v += pts[q + 1].distance_to(pts[q]) * 0.5
		i = j
	_carry = Vector3.ZERO
	_carry_rep = 0.0


## Tapered tube along `pts` with parallel-transported frames. `ribs` > 0
## adds vertical ribs (cacti).
func _tube_ribbed(pts: Array[Vector3], radii: Array[float], sides: int, ribs: int, v0 := 0.0, cap := true) -> void:
	var base := _bark_n
	var tangent := (pts[1] - pts[0]).normalized()
	var ref := Vector3.UP if absf(tangent.y) < 0.9 else Vector3.RIGHT
	var nrm := tangent.cross(ref).normalized()
	if _carry != Vector3.ZERO:
		# (the next stretch of the same limb: its bark carries straight on)
		nrm = (_carry - tangent * _carry.dot(tangent)).normalized()
	var v := v0
	var u_rep := maxf(1.0, round(radii[0] * TAU / 0.6))
	if _carry_rep > 0.0:
		u_rep = _carry_rep
	if ribs > 0:
		u_rep = 1.0
	for i in pts.size():
		if i > 0:
			var new_t := (pts[mini(i + 1, pts.size() - 1)] - pts[i - 1]).normalized()
			nrm = (nrm - new_t * nrm.dot(new_t)).normalized()
			tangent = new_t
			v += pts[i].distance_to(pts[i - 1]) * 0.5
		var bin := tangent.cross(nrm)
		for s in sides + 1:
			var a := TAU * s / sides
			var out := nrm * cos(a) + bin * sin(a)
			var rr := radii[i]
			if ribs > 0:
				rr *= 1.0 + 0.07 * cos(a * ribs)
			if _rough > 0.0:
				# lumps, plus long shallow furrows running up the trunk
				var q := pts[i]
				var lump := _noise.get_noise_3d(cos(a) * 1.6 + q.x, q.y * 0.9, sin(a) * 1.6 + q.z)
				var furrow := _noise.get_noise_3d(cos(a) * 5.0, q.y * 0.12, sin(a) * 5.0)
				rr *= 1.0 + _rough * (lump + 0.6 * absf(furrow) - 0.3)
			_bark.set_normal(out)
			_bark.set_uv(Vector2(float(s) / sides * u_rep, v))
			# (how thick the limb is here: Trees leaves thin branches out of the collision)
			_bark.set_uv2(Vector2(radii[i], 0.0))
			_bark.add_vertex(pts[i] + out * rr)
	var count := (sides + 1) * pts.size()
	var flip := _inward(sides, pts, radii)
	_frame = nrm
	_frame_rep = u_rep
	# Close the far end with a blunt tip. Tubes used to be left open: on a
	# bare tree (dead, charred) you looked straight into the ends of the
	# trunk and every branch, and with the inside faces not drawn the tree
	# read as broken shells.
	var last := pts.size() - 1
	if cap:
		var tip_dir := (pts[last] - pts[last - 1]).normalized()
		_bark.set_normal(tip_dir)
		_bark.set_uv(Vector2(0.5 * u_rep, v + radii[last] * 0.5))
		_bark.set_uv2(Vector2(radii[last], 0.0))
		_bark.add_vertex(pts[last] + tip_dir * radii[last] * 0.7)
		var tip := base + count
		for s in sides:
			var ra := base + last * (sides + 1) + s
			if flip:
				_bark.add_index(ra)
				_bark.add_index(tip)
				_bark.add_index(ra + 1)
			else:
				_bark.add_index(ra)
				_bark.add_index(ra + 1)
				_bark.add_index(tip)
		count += 1
	for i in pts.size() - 1:
		for s in sides:
			var a := base + i * (sides + 1) + s
			var b := a + 1
			var c := a + sides + 1
			var d := c + 1
			if flip:
				_bark.add_index(a)
				_bark.add_index(c)
				_bark.add_index(b)
				_bark.add_index(b)
				_bark.add_index(c)
				_bark.add_index(d)
			else:
				_bark.add_index(a)
				_bark.add_index(b)
				_bark.add_index(c)
				_bark.add_index(b)
				_bark.add_index(d)
				_bark.add_index(c)
	_bark_n += count


## True when the default winding of the first quad faces inward.
func _inward(sides: int, pts: Array[Vector3], radii: Array[float]) -> bool:
	var tangent := (pts[1] - pts[0]).normalized()
	var ref := Vector3.UP if absf(tangent.y) < 0.9 else Vector3.RIGHT
	var nrm := tangent.cross(ref).normalized()
	var bin := tangent.cross(nrm)
	var a := pts[0] + nrm * radii[0]
	var b := pts[0] + (nrm * cos(TAU / sides) + bin * sin(TAU / sides)) * radii[0]
	var c := pts[1] + nrm * radii[1]
	var face := (c - a).cross(b - a)
	return face.dot(nrm) < 0.0


# --------------------------------------------------------------------------
# Foliage
# --------------------------------------------------------------------------

func _foliage(pts: Array[Vector3], length: float, depth: int) -> void:
	match _p.leaf:
		"cluster":
			var n := _leaves_here()
			for i in n:
				var t := lerpf(_p.leaf_from, 1.0, _rng.randf())
				# Every spray grows from its branch: its foot on the wood, and the spray itself
				# standing off at an angle as a side twig does (which is what fills the crown,
				# where sprays used to be scattered loose around the branch).
				var c := _at(pts, t)
				var s := _rng.randf_range(_p.leaf_size.x, _p.leaf_size.y)
				var off := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
				var heading := (_dir_at(pts, t) * 0.75 + off * 0.8 + _crown_normal(c) * 0.25).normalized()
				_cluster_card(c, heading, s * (1.4 if _detail == 0 else 1.0))
		"pad":
			_pad(pts[-1], _rng.randf_range(_p.leaf_size.x, _p.leaf_size.y) * (1.2 if _detail == 0 else 1.0))
			if _detail == 1:
				_pad(_at(pts, 0.65) + Vector3.UP * 0.1, _rng.randf_range(_p.leaf_size.x, _p.leaf_size.y) * 0.7)
		"needle":
			var w := length * (0.75 if depth == 1 else 0.95) + 0.2
			if _detail == 1 and depth == 1:
				# the bough bends with its branch, and its side twigs hang from it
				_card_curve(pts, w, _rng.randf_range(-0.3, 0.3))
				_card_curve(pts, w * 0.9, 1.1 + _rng.randf_range(-0.2, 0.2))
				_card_curve(pts, w * 0.85, -1.1 + _rng.randf_range(-0.2, 0.2))
				var weep: float = _p.get("weep", 0.0)
				if weep > 0.0:
					_card_hang(pts, w * weep * _rng.randf_range(0.8, 1.2))
			else:
				_card_along(pts[0], pts[-1], w, _rng.randf_range(-0.3, 0.3))
				_card_along(pts[0], pts[-1], w * 0.9, 1.1 + _rng.randf_range(-0.2, 0.2))
				if _detail == 1:
					_card_along(pts[0], pts[-1], w * 0.85, -1.1 + _rng.randf_range(-0.2, 0.2))
		"strand":
			var n := _leaves_here()
			for i in n:
				var t := lerpf(_p.leaf_from, 1.0, _rng.randf())
				_strand(_at(pts, t), _rng.randf_range(_p.leaf_size.x, _p.leaf_size.y))


## Leaf cards on one branch end. (The far mesh keeps every branch of its last level,
## so it shares its cards among more of them than the counts in SPECIES were set for.)
func _leaves_here() -> int:
	var n: int = _p.leaf_count[_detail]
	return maxi(2, int(round(n * (float(_p.get("leaf_far", 0.55)) if _detail == 0 else 0.92))))


func _crown_normal(p: Vector3) -> Vector3:
	var o := p - _crown
	if o.length() < 0.01:
		o = Vector3.UP
	return (o.normalized() + Vector3.UP * 0.45).normalized()


func _quad(q: Array, uvs: Array, normals: Array) -> void:
	for tri in [[0, 1, 2], [0, 2, 3]]:
		for k in tri:
			_leaf.set_normal(normals[k])
			_leaf.set_uv(_uv_rect.position + (uvs[k] as Vector2) * _uv_rect.size)
			_leaf.add_vertex(q[k])
	_leaf_n += 6


## A twig spray facing outward from the crown, its twig pointing along `along` and its
## foot at `c` (on the branch that carries it: the picture's twig starts at the middle of
## its left edge). In the close-up mesh the spray is not flat: it is folded along its
## twig like an open book, the two halves rising to either side, and its tip droops.
func _cluster_card(c: Vector3, along: Vector3, s: float) -> void:
	s *= _leaf_k
	var out := _crown_normal(c)
	var face := (out + Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * 0.5).normalized()
	var u := (along - face * along.dot(face))
	if u.length() < 0.01:
		u = face.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := face.cross(u).normalized()
	if _detail != 1:
		var q := [c - v * s * 0.5, c + u * s - v * s * 0.5, c + u * s + v * s * 0.5, c + v * s * 0.5]
		_quad(q, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)],
			[_crown_normal(q[0]), _crown_normal(q[1]), _crown_normal(q[2]), _crown_normal(q[3])])
		return
	var lift := s * _rng.randf_range(0.14, 0.26)
	var droop := s * _rng.randf_range(0.05, 0.2)
	var tip := c + u * s - face * droop
	var cn := _crown_normal(c)
	for side: float in [-1.0, 1.0]:
		var edge: Vector3 = v * side * s * 0.5 + face * lift
		# (corners in the flat card's order, so its picture is not mirrored)
		var q2: Array
		var uv2: Array
		if side < 0.0:
			q2 = [c + edge, tip + edge, tip, c]
			uv2 = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 0.5), Vector2(0, 0.5)]
		else:
			q2 = [c, tip, tip + edge, c + edge]
			uv2 = [Vector2(0, 0.5), Vector2(1, 0.5), Vector2(1, 1), Vector2(0, 1)]
		# each half is lit a little from its own side
		var hn: Vector3 = (cn + v * side * -0.3).normalized()
		_quad(q2, uv2, [hn, hn, hn, hn])


## A puff of needle tufts at a twig tip (pines): tufts radiating round the rim, more
## standing up through the middle so it has body from every side, and one lying flat.
func _pad(c: Vector3, r: float) -> void:
	var rim := 8 if _detail == 1 else 5
	var n := rim + (7 if _detail == 1 else 3)
	var lift: Vector2 = _p.get("pad_lift", Vector2(0.08, 0.3))
	var dome: float = _p.get("pad_dome", 1.0)
	var below := c - Vector3.UP * r * 1.3
	for i in n:
		var a := TAU * i / rim + _rng.randf_range(-0.25, 0.25)
		var up := _rng.randf_range(lift.x, lift.y)
		var reach := r * _rng.randf_range(0.88, 1.08)
		var roll := 0.0
		if i >= rim:
			a = _rng.randf() * TAU
			up = _rng.randf_range(0.5, 1.2) * dome
			reach = r * _rng.randf_range(0.68, 0.95)
			roll = _rng.randf_range(-1.2, 1.2)
		var out := Vector3(cos(a), up, sin(a)).normalized()
		var side := Vector3(-sin(a), 0, cos(a)).rotated(out, roll)
		var w := reach * 0.44
		var q := [c - side * w * 0.3, c + out * reach - side * w, c + out * reach + side * w, c + side * w * 0.3]
		var nrm := []
		for p in q:
			nrm.append(((p as Vector3) - below).normalized())
		_quad(q, [Vector2(0, 0.35), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0.65)], nrm)
	var t := r * 0.55
	var q2 := [c + Vector3(-t, 0.12, -t), c + Vector3(t, 0.12, -t), c + Vector3(t, 0.12, t), c + Vector3(-t, 0.12, t)]
	var nrm2 := []
	for p in q2:
		nrm2.append(((p as Vector3) - below).normalized())
	_quad(q2, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)], nrm2)


## Willow: a curtain of leaves hanging from `top`, bowing slightly outward.
func _strand(top: Vector3, length: float) -> void:
	var out := Vector3(top.x - _crown.x, 0.0, top.z - _crown.z)
	out = out.normalized() if out.length() > 0.05 else Vector3.RIGHT
	var side := out.cross(Vector3.UP).normalized().rotated(Vector3.UP, _rng.randf_range(-0.6, 0.6))
	var w := 0.42
	length = minf(length, maxf(top.y - 0.4, 1.0))   # reach down toward, never into, the ground
	var mid := top + Vector3.DOWN * length * 0.5 + out * 0.2
	var bot := top + Vector3.DOWN * length + out * 0.3
	var nrm := (out + Vector3.UP * 0.3).normalized()
	_quad([top - side * w * 0.3, top + side * w * 0.3, mid + side * w, mid - side * w],
		[Vector2(0, 0.35), Vector2(0, 0.65), Vector2(0.5, 1), Vector2(0.5, 0)], [nrm, nrm, nrm, nrm])
	_quad([mid - side * w, mid + side * w, bot + side * w * 0.8, bot - side * w * 0.8],
		[Vector2(0.5, 0), Vector2(0.5, 1), Vector2(1, 1), Vector2(1, 0)], [nrm, nrm, nrm, nrm])


## A needle spray lying along a branch from `a` to `b`, rolled around it.
func _card_along(a: Vector3, b: Vector3, width: float, roll: float) -> void:
	var dir := (b - a).normalized()
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized().rotated(dir, roll)
	var hw := width * 0.5
	var mid := a.lerp(b, 0.5)
	var q := [a - side * hw * 0.4, a + side * hw * 0.4, mid + side * hw, mid - side * hw]
	var q2 := [mid - side * hw, mid + side * hw, b + side * hw * 0.85, b - side * hw * 0.85]
	_quad([q[0], q[1], q[2], q[3]], [Vector2(0, 0), Vector2(0, 1), Vector2(0.5, 1), Vector2(0.5, 0)],
		[_needle_n(q[0]), _needle_n(q[1]), _needle_n(q[2]), _needle_n(q[3])])
	_quad([q2[0], q2[1], q2[2], q2[3]], [Vector2(0.5, 0), Vector2(0.5, 1), Vector2(1, 1), Vector2(1, 0)],
		[_needle_n(q2[0]), _needle_n(q2[1]), _needle_n(q2[2]), _needle_n(q2[3])])


## A needle spray following a bent branch (its points), rolled around it.
func _card_curve(pts: Array[Vector3], width: float, roll: float) -> void:
	var last := pts.size() - 1
	var hw := width * 0.5
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	for i in pts.size():
		var t := float(i) / last
		var dir := (pts[mini(i + 1, last)] - pts[maxi(i - 1, 0)]).normalized()
		var side := dir.cross(Vector3.UP)
		if side.length() < 0.01:
			side = Vector3.RIGHT
		side = side.normalized().rotated(dir, roll)
		# narrow at the trunk, widest at the middle, a little less at the tip
		var w := hw * (lerpf(0.4, 1.0, t * 2.0) if t < 0.5 else lerpf(1.0, 0.85, t * 2.0 - 1.0))
		var l := pts[i] - side * w
		var r := pts[i] + side * w
		if i > 0:
			var t0 := float(i - 1) / last
			_quad([prev_l, prev_r, r, l], [Vector2(t0, 0), Vector2(t0, 1), Vector2(t, 1), Vector2(t, 0)],
				[_needle_n(prev_l), _needle_n(prev_r), _needle_n(r), _needle_n(l)])
		prev_l = l
		prev_r = r


## The side twigs of a spruce bough hanging below it like a curtain (the lower half of
## the spray picture).
func _card_hang(pts: Array[Vector3], drop: float) -> void:
	var last := pts.size() - 1
	var first := 1 if last >= 3 else 0
	var step := 2 if last - first >= 4 else 1
	var i := first
	while i < last:
		var j := mini(i + step, last)
		var t0 := float(i) / last
		var t1 := float(j) / last
		var d0 := drop * sin(PI * clampf(t0 * 0.85 + 0.1, 0.0, 1.0))
		var d1 := drop * sin(PI * clampf(t1 * 0.85 + 0.1, 0.0, 1.0))
		var a := pts[i]
		var b := pts[j]
		var out := Vector3(a.x + b.x, 0.0, a.z + b.z).normalized() * 0.06
		var q := [a, b, b + Vector3.DOWN * d1 + out, a + Vector3.DOWN * d0 + out]
		_quad(q, [Vector2(t0, 0.5), Vector2(t1, 0.5), Vector2(t1, 1.0), Vector2(t0, 1.0)],
			[_needle_n(q[0]), _needle_n(q[1]), _needle_n(q[2]), _needle_n(q[3])])
		i = j


func _needle_n(v: Vector3) -> Vector3:
	var radial := Vector3(v.x, 0, v.z)
	radial = radial.normalized() if radial.length() > 0.05 else Vector3.ZERO
	return (radial + Vector3(0, 0.5 + (v.y / _height - 0.5) * 0.8, 0)).normalized()

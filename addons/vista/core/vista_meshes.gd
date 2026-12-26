@tool
class_name VistaMeshes
extends RefCounted
## Built-in procedural meshes used when you have not assigned your own models (trees
## and bushes come from VistaTrees; grass and small plants from VistaPlants).
## Vertex colour: r = foliage (1) or wood/stone (0), g = ambient occlusion, b = wind sway,
## a = 1 for leaf cards (alpha cut out in the shader), 0 for solid surfaces.

static var _cache := {}


static func get_mesh(kind: String) -> Mesh:
	if _cache.has(kind):
		return _cache[kind]
	var m: Mesh
	if SCANS.has(kind):
		m = _scan(kind)
		if m:
			_cache[kind] = m
			return m
	if kind.begins_with("plant_"):
		m = VistaPlants.build(kind.substr(6))
		_cache[kind] = m
		return m
	match kind:
		"cliff": m = _cliff_face()
		"bird": m = _bird()
		"butterfly": m = _butterfly()
		"fish": m = _fish()
		"shrub": m = _shrub()
		"rock": m = _rock(3, 11)
		"talus": m = _rock(1, 23)
		"islet": m = _rock(3, 41, true)
		"islet_b": m = _rock(3, 77, true)
		"reed": m = _reeds()
		"log": m = _log()
		"grass", "grass_mid", "grass_lo", "grass_far": m = VistaPlants.build(kind)
		"grass_low": m = VistaPlants.build("grass_lo")
		"stump": m = _stump()
		"boulder": m = _rock(3, 41)
		"arch": m = _arch()
		"cave": m = _shelter()
		"shelter": m = _shelter()
		"tor": m = _tor()
		"cairn": m = _cairn()
		"snag": m = _snag()
		"driftwood": m = _driftwood()
		"branch": m = _branch()
	# Rocks, logs and the like carry lighter versions of themselves, which Godot draws when
	# the difference is under its mesh threshold (see VistaTrees._bark_lods), in the picture
	# and in the shadows (since 2.31).
	if kind in LOD_KINDS and m is ArrayMesh and (m as ArrayMesh).get_surface_count() == 1:
		var am := m as ArrayMesh
		var arrays := am.surface_get_arrays(0)
		var lods := VistaTrees._bark_lods(arrays)
		if not lods.is_empty():
			var mat := am.surface_get_material(0)
			var out := ArrayMesh.new()
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
			out.surface_set_material(0, mat)
			m = out
	_cache[kind] = m
	return m


## Rocks whose shape is a scan or a model (art/rocks: scanned boulders from Poly Haven,
## and modelled formations) in place of the lump built here: [file, scale, lift].
## They are drawn with the same rock material as before (the ground's rock photograph
## on three sides, moss, snow, wet), so they take each biome's stone colour. Delete a
## file and the built shape comes back.
const SCANS := {
	"rock": ["boulder_moss_2", 0.86, -0.12],
	"boulder": ["boulder_dry_2", 0.72, -0.05],
	"arch": ["arch_a", 0.5, 0.0],
	"shelter": ["overhang_a", 0.33, 0.0],
	"cave": ["cave_a", 0.4, 0.0],
}
const SCAN_DIR := "res://addons/vista/art/rocks/"


static func _scan(kind: String) -> ArrayMesh:
	var spec: Array = SCANS[kind]
	var path := SCAN_DIR + String(spec[0]) + ".glb"
	if not ResourceLoader.exists(path):
		return null
	var scene := ResourceLoader.load(path) as PackedScene
	if scene == null:
		return null
	var root := scene.instantiate()
	# (a file may hold a lighter copy as well: the one with the most points is the shape)
	var src: Array = []
	var most := 0
	var todo: Array = [root]
	while not todo.is_empty():
		var nd: Node = todo.pop_back()
		if nd is MeshInstance3D and (nd as MeshInstance3D).mesh and (nd as MeshInstance3D).mesh.get_surface_count() > 0:
			var arr := (nd as MeshInstance3D).mesh.surface_get_arrays(0)
			if (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > most:
				most = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
				src = arr
		todo.append_array(nd.get_children())
	root.free()
	if src.is_empty() or src[Mesh.ARRAY_INDEX] == null or src[Mesh.ARRAY_NORMAL] == null:
		return null
	var k := float(spec[1])
	var lift := float(spec[2])
	var pos: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var top := 0.001
	for p in pos:
		top = maxf(top, p.y)
	var npos := PackedVector3Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	npos.resize(pos.size())
	col.resize(pos.size())
	uv.resize(pos.size())
	for i in pos.size():
		npos[i] = pos[i] * k + Vector3(0.0, lift, 0.0)
		# shade for hollows (green), as the built rocks carry it: undersides and the foot
		# of the rock are darker
		var ao := clampf(0.35 + 0.4 * (nrm[i].y * 0.5 + 0.5) + 0.3 * clampf(pos[i].y / top, 0.0, 1.0), 0.0, 1.0)
		col[i] = Color(0.0, ao, 0.0, 0.0)
		uv[i] = Vector2(pos[i].x, pos[i].z) * 0.2
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = npos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = src[Mesh.ARRAY_INDEX]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], VistaTrees._bark_lods(arrays))
	return mesh


const LOD_KINDS := ["rock", "talus", "islet", "islet_b", "boulder", "cliff", "log", "stump", "snag", "driftwood", "cairn", "arch", "shelter", "tor", "cave"]


static func clear_cache() -> void:
	_cache.clear()


# ------------------------------------------------------------------ building blocks
class Builder:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()

	func vert(p: Vector3, n: Vector3, c: Color, uv: Vector2) -> int:
		verts.append(p)
		norms.append(n.normalized())
		cols.append(c)
		uvs.append(uv)
		return verts.size() - 1

	func tri(a: int, b: int, c: int) -> void:
		idx.append_array([a, c, b])

	func quad(a: int, b: int, c: int, d: int) -> void:
		tri(a, b, c)
		tri(a, c, d)

	func arrays() -> Array:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = norms
		arr[Mesh.ARRAY_COLOR] = cols
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_INDEX] = idx
		return arr

	func mesh(lods: bool = true) -> ArrayMesh:
		var arr := arrays()
		if lods and ClassDB.class_exists("ImporterMesh"):
			var im := ImporterMesh.new()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
			im.generate_lods(60.0, 0.0, [])
			var am: ArrayMesh = im.get_mesh()
			if am and am.get_surface_count() > 0:
				return am
		var out := ArrayMesh.new()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return out


static func _cylinder(b: Builder, a: Vector3, top: Vector3, r0: float, r1: float, sides: int, rings: int,
		flare: float = 0.0, sway0: float = 0.0, sway1: float = 0.0) -> void:
	var axis := (top - a)
	var length := axis.length()
	var dir := axis / maxf(length, 0.0001)
	var side := dir.cross(Vector3.FORWARD if absf(dir.y) > 0.9 else Vector3.UP).normalized()
	if side.length() < 0.1:
		side = Vector3.RIGHT
	var fwd := dir.cross(side).normalized()
	var start := b.verts.size()
	for r in rings + 1:
		var t := float(r) / rings
		var rad := lerpf(r0, r1, t)
		if flare > 0.0:
			rad *= 1.0 + flare * pow(1.0 - t, 6.0)
		var c := a + axis * t
		for s in sides + 1:
			var ang := TAU * float(s) / sides
			var lobe := 1.0
			if flare > 0.0:
				lobe = 1.0 + flare * 0.45 * pow(1.0 - t, 8.0) * maxf(cos(ang * 5.0), 0.0)
			var off := (side * cos(ang) + fwd * sin(ang))
			var ao := lerpf(0.55, 1.0, clampf(t * 3.0, 0.0, 1.0))
			b.vert(c + off * rad * lobe, off, Color(0.0, ao, lerpf(sway0, sway1, t), 0.0), Vector2(float(s) / sides * 2.0, t * length * 0.5))
	for r in rings:
		for s in sides:
			var i0 := start + r * (sides + 1) + s
			var i1 := i0 + sides + 1
			b.quad(i0, i0 + 1, i1 + 1, i1)


static func _ico(subdiv: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v := [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for i in v.size():
		v[i] = v[i].normalized()
	var f := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
		[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11],
		[6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for s in subdiv:
		var mid := {}
		var nf := []
		for tri in f:
			var m := []
			for e in 3:
				var a: int = tri[e]
				var b: int = tri[(e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not mid.has(key):
					v.append(((v[a] + v[b]) * 0.5).normalized())
					mid[key] = v.size() - 1
				m.append(mid[key])
			nf.append([tri[0], m[0], m[2]])
			nf.append([tri[1], m[1], m[0]])
			nf.append([tri[2], m[2], m[1]])
			nf.append([m[0], m[1], m[2]])
		f = nf
	return [v, f]


static func _blob(b: Builder, center: Vector3, radius: Vector3, noise: FastNoiseLite, canopy_center: Vector3, subdiv: int, color_r: float) -> void:
	var ico := _ico(subdiv)
	var start := b.verts.size()
	for p in ico[0]:
		var d: Vector3 = p
		var n := noise.get_noise_3dv(center + d * 3.0) * 0.35 + 1.0
		var pos: Vector3 = center + d * radius * n
		var nrm := (pos - canopy_center).normalized().lerp(d, 0.4)
		var ao := clampf(0.45 + (d.y * 0.5 + 0.5) * 0.55, 0.0, 1.0)
		b.vert(pos, nrm, Color(color_r, ao, 1.0, 0.0), Vector2(d.x, d.z) * 0.5 + Vector2(0.5, 0.5))
	for tri in ico[1]:
		b.tri(start + tri[0], start + tri[1], start + tri[2])


static func _cards(b: Builder, center: Vector3, radius: Vector3, count: int, size: float, rng: RandomNumberGenerator, canopy_center: Vector3, droop: float = 0.0) -> void:
	for c in count:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1), rng.randf_range(-1, 1)).normalized()
		var p := center + d * radius * rng.randf_range(0.75, 1.1)
		var nrm := (p - canopy_center).normalized()
		var right := nrm.cross(Vector3.UP).normalized()
		if right.length() < 0.1:
			right = Vector3.RIGHT
		right = right.rotated(nrm, rng.randf_range(-0.6, 0.6))
		var up := right.cross(nrm).normalized()
		up = (up + Vector3.DOWN * droop).normalized()
		var s := size * rng.randf_range(0.7, 1.3)
		var ao := clampf(0.5 + (d.y * 0.5 + 0.5) * 0.5, 0.0, 1.0)
		var col := Color(1.0, ao, 1.0, 1.0)
		var i0 := b.vert(p - right * s - up * s, nrm, col, Vector2(0, 1))
		var i1 := b.vert(p + right * s - up * s, nrm, col, Vector2(1, 1))
		var i2 := b.vert(p + right * s + up * s, nrm, col, Vector2(1, 0))
		var i3 := b.vert(p - right * s + up * s, nrm, col, Vector2(0, 0))
		b.quad(i0, i1, i2, i3)


# ------------------------------------------------------------------ the old shrub (used if a scene asks for "shrub")
static func _shrub() -> ArrayMesh:
	var b := Builder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	var noise := FastNoiseLite.new()
	noise.seed = 9
	noise.frequency = 0.8
	var cc := Vector3(0, 0.6, 0)
	for i in 4:
		var c := Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(0.5, 0.9), rng.randf_range(-0.6, 0.6))
		var r := Vector3(0.75, 0.6, 0.75) * rng.randf_range(0.7, 1.1)
		_blob(b, c, r * 0.55, noise, cc, 1, 1.0)
		_cards(b, c, r, 22, 0.36, rng, cc, 0.1)
	return b.mesh()


# ------------------------------------------------------------------ rocks
static func _rock(subdiv: int, seed: int, islet := false) -> ArrayMesh:
	var b := Builder.new()
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.9
	noise.fractal_octaves = 4
	noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	var ico := _ico(subdiv)
	var start := 0
	var pts: Array = ico[0]
	var pos := PackedVector3Array()
	for p in pts:
		var d: Vector3 = p
		var n := 1.0 + noise.get_noise_3dv(d * 1.3) * 0.28
		var q := d * n
		if islet:
			# a rock that hangs in the air: a nearly level top, a long ragged root below
			var rr := Vector2(d.x, d.z).length()
			if q.y > 0.0:
				q.y = q.y * 0.22 + noise.get_noise_3dv(d * 2.1 + Vector3(9, 0, 0)) * 0.05
			else:
				q.y = q.y * (1.5 + noise.get_noise_3dv(d * 1.7) * 0.5) * (1.0 - rr * 0.35)
				q.x *= 1.0 + q.y * 0.28
				q.z *= 1.0 + q.y * 0.28
		else:
			q.y = q.y * 0.75 if q.y > 0.0 else q.y * 0.35
			# a few flat facets
			q.x = clampf(q.x, -0.92, 0.95)
			q.z = clampf(q.z, -0.9, 0.88)
		pos.append(q)
	# smooth normals by accumulating faces
	var acc := []
	acc.resize(pos.size())
	for i in acc.size():
		acc[i] = Vector3.ZERO
	for tri in ico[1]:
		var a := pos[tri[0]]
		var c := pos[tri[1]]
		var e := pos[tri[2]]
		var fn := (c - a).cross(e - a)
		for k in 3:
			acc[tri[k]] += fn
	for i in pos.size():
		var d: Vector3 = pts[i]
		var ao := clampf(0.35 + (d.y * 0.5 + 0.5) * 0.65, 0.0, 1.0)
		b.vert(pos[i], acc[i], Color(0, ao, 0, 0), Vector2(d.x, d.z) * 0.5 + Vector2(0.5, 0.5))
	for tri in ico[1]:
		b.tri(start + tri[0], start + tri[1], start + tri[2])
	return b.mesh(subdiv > 1)


# ------------------------------------------------------------------ rock formations
# Landmarks of bare rock, each some metres across at scale 1: an arch to walk under, a
# leaning slab with shelter beneath it, and a tor of stacked stones.

static func _rock_noise(seed: int) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.9
	noise.fractal_octaves = 4
	noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	return noise


## Adds a closed lump (points and triangles of an icosphere, already shaped) to b, with
## normals smoothed over its faces and the shade of hollows (green) from `ao`.
static func _lump(b: Builder, pos: PackedVector3Array, tris: Array, ao: PackedFloat32Array) -> void:
	var acc := []
	acc.resize(pos.size())
	for i in acc.size():
		acc[i] = Vector3.ZERO
	for tri in tris:
		var fn := (pos[tri[1]] - pos[tri[0]]).cross(pos[tri[2]] - pos[tri[0]])
		for k in 3:
			acc[tri[k]] += fn
	var start := b.verts.size()
	for i in pos.size():
		b.vert(pos[i], acc[i], Color(0, ao[i], 0, 0), Vector2(pos[i].x, pos[i].z) * 0.2)
	for tri in tris:
		b.tri(start + tri[0], start + tri[1], start + tri[2])


## A natural arch: a span of rock 8 m wide and 5 m high inside, its feet in the ground.
static func _arch() -> ArrayMesh:
	var b := Builder.new()
	var noise := _rock_noise(131)
	var sections := 40
	var sides := 16
	var pos := PackedVector3Array()
	var ao := PackedFloat32Array()
	for si in sections + 1:
		var t := float(si) / float(sections)
		var th := lerpf(-0.3, PI + 0.3, t)
		var up := clampf(sin(th), 0.0, 1.0)
		# piers that stand nearly upright and a flattened span between them, not a hoop:
		# the path is a rounded square
		var cx := signf(cos(th)) * pow(absf(cos(th)), 0.55) * 4.4
		var cy := signf(sin(th)) * pow(absf(sin(th)), 0.6) * 5.4
		var c := Vector3(cx + sin(th * 2.0) * 0.4, cy - 0.2, sin(th * 1.5) * 0.6)
		# (one pier broader than the other; the span thinnest, and lumpy along its length)
		var r := lerpf(2.3 if t < 0.5 else 1.7, 1.0, pow(up, 0.8))
		r *= 1.0 + noise.get_noise_3dv(c * 0.22) * 0.4
		var out := Vector3(cos(th), sin(th), 0.0)
		for k in sides:
			var a := float(k) / float(sides) * TAU
			var d := out * cos(a) + Vector3(0, 0, 1) * sin(a)
			# a squarish section, deeper than it is thick
			var sq := 1.0 / pow(pow(absf(cos(a)), 4.0) + pow(absf(sin(a)), 4.0), 0.25)
			var q := c + d * r * sq * Vector3(1.0, 1.0, 1.35)
			var nz := noise.get_noise_3dv(q * 0.3)
			q += d * r * nz * 0.42
			# strata: the rock steps in and out in level beds
			var bed := sin(q.y * 2.4 + nz * 1.5)
			q += Vector3(d.x, 0.0, d.z).normalized() * signf(bed) * pow(absf(bed), 0.4) * 0.13
			pos.append(q)
			# darker inside the span and near the ground
			ao.append(clampf(0.55 + cos(a) * 0.3 + q.y * 0.03 + nz * 0.2, 0.2, 1.0))
	var tris := []
	for si in sections:
		for k in sides:
			var a0 := si * sides + k
			var a1 := si * sides + (k + 1) % sides
			var b0 := a0 + sides
			var b1 := a1 + sides
			tris.append([a0, b0, a1])
			tris.append([a1, b0, b1])
	_lump(b, pos, tris, ao)
	return b.mesh(false)


## A great leaning slab: 7 m of rock with a dry hollow under its overhanging side.
static func _shelter() -> ArrayMesh:
	var b := Builder.new()
	var noise := _rock_noise(173)
	var ico := _ico(4)
	var pos := PackedVector3Array()
	var ao := PackedFloat32Array()
	for p in ico[0]:
		var d: Vector3 = p
		var q := d * (1.0 + noise.get_noise_3dv(d * 1.2) * 0.26)
		q = q * Vector3(3.4, 3.0, 3.0)
		if q.y < 0.0:
			q.y *= 0.4
		# the top leans far out over one side
		var lean := maxf(q.y, 0.0) / 3.0
		q.x += pow(lean, 1.4) * 3.0
		# and under it the rock is cut back and up into a ceiling
		var under := smoothstep(0.6, 2.6, q.x)
		var ceil_y := lerpf(-1.0, 1.75, under) + noise.get_noise_3dv(q * 0.4) * 0.3
		var shade := 1.0
		if q.y < ceil_y:
			shade = 0.3
			q.y = ceil_y
			q.x -= under * 0.6
		q.x = minf(q.x, 4.9 + noise.get_noise_3dv(q * 0.5) * 0.5)
		q.z *= 1.0 - 0.12 * smoothstep(1.8, 3.2, absf(q.z))
		q.y += sin(q.y * 2.2 + q.x) * 0.05
		pos.append(q)
		ao.append(clampf((0.35 + (d.y * 0.5 + 0.5) * 0.65) * shade, 0.12, 1.0))
	_lump(b, pos, ico[1], ao)
	return b.mesh(false)


## A tor: weathered blocks stacked five metres high, as frost leaves them on a moor.
static func _tor() -> ArrayMesh:
	var b := Builder.new()
	var ico := _ico(3)
	# centre, half-size, turn
	var blocks := [
		[Vector3(0.0, 0.5, 0.0), Vector3(3.0, 1.3, 2.5), 0.0],
		[Vector3(2.2, 0.3, 1.4), Vector3(1.7, 0.9, 1.5), 0.7],
		[Vector3(-0.3, 2.0, 0.2), Vector3(2.4, 0.85, 2.0), 0.5],
		[Vector3(0.4, 3.3, -0.2), Vector3(1.9, 0.75, 1.6), 1.3],
		[Vector3(-0.2, 4.4, 0.1), Vector3(1.35, 0.6, 1.2), 2.2],
		[Vector3(-2.6, 0.2, -1.2), Vector3(1.2, 0.7, 1.0), 1.9],
	]
	for bi in blocks.size():
		var noise := _rock_noise(211 + bi * 17)
		var c: Vector3 = blocks[bi][0]
		var half: Vector3 = blocks[bi][1]
		var turn := Basis(Vector3.UP, float(blocks[bi][2])) * Basis(Vector3.RIGHT, (bi % 3 - 1) * 0.06)
		var pos := PackedVector3Array()
		var ao := PackedFloat32Array()
		for p in ico[0]:
			var d: Vector3 = p
			# rounded blocks: a sphere pushed towards a box
			var m := maxf(absf(d.x), maxf(absf(d.y), absf(d.z)))
			var q := d.lerp(d / m, 0.55) * (1.0 + noise.get_noise_3dv(d * 1.5) * 0.14)
			pos.append(c + turn * (q * half))
			ao.append(clampf(0.3 + (d.y * 0.5 + 0.5) * 0.7, 0.0, 1.0))
		_lump(b, pos, ico[1], ao)
	return b.mesh(false)


# ------------------------------------------------------------------ small things
static func _reeds() -> ArrayMesh:
	# A clump of reeds. Each blade is folded along its midrib (two narrow faces, which
	# catch the light differently) and has a number of its own in its colour's red, 0.3
	# to 0.7, from which the shader takes its green and whether it is dead; the tall ones
	# arch over. A few stalks carry a bulrush head (red 0.74) with a spike above it.
	var b := Builder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	for i in 16:
		var ang := rng.randf() * TAU
		var base := Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(0.0, 0.35)
		var h := rng.randf_range(0.9, 1.75)
		var face := rng.randf() * TAU
		var side := Vector3(cos(face), 0, sin(face))
		var back := Vector3(-side.z, 0, side.x)
		var lean := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * rng.randf_range(0.18, 0.42) * (h / 1.4)
		var wide := rng.randf_range(0.009, 0.016)
		var tone := 0.3 + 0.4 * rng.randf()
		var prev := []
		for s in 4:
			var t := float(s) / 3.0
			# (the tip droops a little as it leans out)
			var c := base + Vector3(0, t * h, 0) + lean * t * t - Vector3(0, lean.length() * 0.35 * t * t * t, 0)
			var ww := wide * (1.0 - t * 0.9)
			var fold := ww * 0.6
			var col := Color(tone, t, t, 0.0)
			var nl := (back * ww + side * fold).normalized().lerp(Vector3.UP, 0.3)
			var nr := (back * ww - side * fold).normalized().lerp(Vector3.UP, 0.3)
			var mid := c - back * fold
			var l := b.vert(c - side * ww, nl, col, Vector2(0.0, 1.0 - t))
			var ml := b.vert(mid, nl, col, Vector2(0.5, 1.0 - t))
			var mr := b.vert(mid, nr, col, Vector2(0.5, 1.0 - t))
			var r := b.vert(c + side * ww, nr, col, Vector2(1.0, 1.0 - t))
			if s > 0:
				b.quad(prev[0], prev[1], ml, l)
				b.quad(prev[2], prev[3], r, mr)
			prev = [l, ml, mr, r]
		if i % 3 == 0:
			var foot := base + Vector3(0, h * 0.8, 0) + lean * 0.64
			var from := b.verts.size()
			_cylinder(b, foot, foot + Vector3(0, 0.19, 0), 0.02, 0.024, 5, 1, 0.0, 0.9, 1.0)
			_cylinder(b, foot + Vector3(0, 0.19, 0), foot + Vector3(0, 0.3, 0), 0.005, 0.002, 3, 1, 0.0, 1.0, 1.0)
			for q in range(from, b.verts.size()):
				b.cols[q].r = 0.74
	return b.mesh(false)


static func _log() -> ArrayMesh:
	var b := Builder.new()
	_cylinder(b, Vector3(-2.6, 0.0, 0.0), Vector3(2.6, 0.12, 0.0), 0.3, 0.22, 9, 5)
	# end caps
	for side in [-1.0, 1.0]:
		var c := Vector3(2.6 * side, 0.06 * (side + 1.0), 0)
		var r := 0.3 if side < 0 else 0.22
		var center := b.vert(c, Vector3(side, 0, 0), Color(0, 0.8, 0, 0), Vector2(0.5, 0.5))
		var ring := []
		for s in 10:
			var a := TAU * s / 9.0
			ring.append(b.vert(c + Vector3(0, cos(a) * r, sin(a) * r), Vector3(side, 0, 0), Color(0, 0.6, 0, 0), Vector2(cos(a), sin(a)) * 0.5 + Vector2(0.5, 0.5)))
		for s in 9:
			if side > 0:
				b.tri(center, ring[s], ring[s + 1])
			else:
				b.tri(center, ring[s + 1], ring[s])
	return b.mesh()


static func _stump() -> ArrayMesh:
	var b := Builder.new()
	_cylinder(b, Vector3(0, -0.2, 0), Vector3(0, 0.7, 0), 0.42, 0.36, 10, 4, 0.8)
	var c := Vector3(0, 0.7, 0)
	var center := b.vert(c + Vector3(0, 0.04, 0), Vector3.UP, Color(0, 0.9, 0, 0), Vector2(0.5, 0.5))
	var ring := []
	for s in 11:
		var a := TAU * s / 10.0
		ring.append(b.vert(c + Vector3(cos(a), 0, sin(a)) * 0.36, Vector3.UP, Color(0, 0.8, 0, 0), Vector2(cos(a), sin(a)) * 0.5 + Vector2(0.5, 0.5)))
	for s in 10:
		b.tri(center, ring[s + 1], ring[s])
	return b.mesh()


## Marks the wood made since `from` as weathered: 0 fresh bark to 1 bleached grey (the wood
## shader reads it from the vertex colour's red, kept under the value that means "leaf").
static func _weather(b: Builder, from: int, amount: float) -> void:
	for i in range(from, b.cols.size()):
		var c := b.cols[i]
		c.r = clampf(amount, 0.0, 1.0) * 0.2
		b.cols[i] = c


## A dead tree left standing: a bare trunk broken off at the top, with a few stubs of branches.
static func _snag() -> ArrayMesh:
	var b := Builder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 61
	var top := Vector3(0.18, 5.2, -0.1)
	_cylinder(b, Vector3(0, -0.3, 0), top, 0.3, 0.15, 9, 6, 0.6)
	# the splintered break
	for k in 4:
		var ang := TAU * k / 4.0 + 0.4
		var foot := top + Vector3(cos(ang), 0, sin(ang)) * 0.08
		_cylinder(b, foot - Vector3(0, 0.1, 0), foot + Vector3(cos(ang) * 0.05, rng.randf_range(0.3, 0.9), sin(ang) * 0.05), 0.07, 0.008, 5, 1)
	# stubs where branches broke away
	for k in 5:
		var h := rng.randf_range(1.6, 4.6)
		var ang := rng.randf() * TAU
		var out := Vector3(cos(ang), rng.randf_range(0.15, 0.5), sin(ang)).normalized()
		var at := Vector3(0, -0.3, 0).lerp(top, (h + 0.3) / 5.5)
		var length := rng.randf_range(0.35, 1.3)
		var mid := at + out * length * 0.6
		_cylinder(b, at, mid, 0.07, 0.045, 5, 1)
		_cylinder(b, mid, mid + (out + Vector3(0, rng.randf_range(-0.3, 0.3), 0)).normalized() * length * 0.4, 0.045, 0.012, 5, 1)
	_weather(b, 0, 0.6)
	return b.mesh()


## Driftwood: a bleached, barkless trunk thrown up on a shore, with the stumps of two limbs.
static func _driftwood() -> ArrayMesh:
	var b := Builder.new()
	var pts := [Vector3(-1.5, 0.08, 0.0), Vector3(-0.5, 0.14, 0.12), Vector3(0.6, 0.12, 0.05), Vector3(1.5, 0.06, -0.2)]
	var rad := [0.17, 0.15, 0.12, 0.07]
	for i in pts.size() - 1:
		_cylinder(b, pts[i], pts[i + 1], rad[i], rad[i + 1], 8, 2)
	_cylinder(b, pts[1], pts[1] + Vector3(0.25, 0.3, 0.55), 0.07, 0.02, 5, 1)
	_cylinder(b, pts[2], pts[2] + Vector3(0.3, 0.22, -0.5), 0.06, 0.015, 5, 1)
	# the butt end
	var c: Vector3 = pts[0]
	var center := b.vert(c, Vector3(-1, 0, 0), Color(0, 0.8, 0, 0), Vector2(0.5, 0.5))
	var ring := []
	for sd in 9:
		var a := TAU * sd / 8.0
		ring.append(b.vert(c + Vector3(0, cos(a), sin(a)) * 0.17, Vector3(-1, 0, 0), Color(0, 0.6, 0, 0), Vector2(cos(a), sin(a)) * 0.5 + Vector2(0.5, 0.5)))
	for sd in 8:
		b.tri(center, ring[sd + 1], ring[sd])
	_weather(b, 0, 1.0)
	return b.mesh()


## A fallen branch: a thin limb lying on the forest floor with a couple of forks.
static func _branch() -> ArrayMesh:
	var b := Builder.new()
	var pts := [Vector3(-0.9, 0.035, 0.0), Vector3(-0.2, 0.06, 0.06), Vector3(0.5, 0.05, -0.04), Vector3(1.0, 0.03, 0.1)]
	var rad := [0.04, 0.032, 0.022, 0.008]
	for i in pts.size() - 1:
		_cylinder(b, pts[i], pts[i + 1], rad[i], rad[i + 1], 5, 1)
	_cylinder(b, pts[1], pts[1] + Vector3(0.35, 0.04, 0.4), 0.02, 0.005, 4, 1)
	_cylinder(b, pts[2], pts[2] + Vector3(0.3, 0.05, -0.32), 0.015, 0.004, 4, 1)
	_cylinder(b, pts[1], pts[1] + Vector3(0.2, 0.12, -0.3), 0.014, 0.004, 4, 1)
	_weather(b, 0, 0.3)
	return b.mesh(false)


static func _cairn() -> ArrayMesh:
	var rock := _rock(2, 57)
	var arr := rock.surface_get_arrays(0)
	var b := Builder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var y := 0.0
	for i in 5:
		var s := lerpf(0.55, 0.2, float(i) / 4.0)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 0.7, s)), Vector3(rng.randf_range(-0.05, 0.05), y + s * 0.35, rng.randf_range(-0.05, 0.05)))
		var base := b.verts.size()
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var us: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		for k in vs.size():
			b.vert(xf * vs[k], xf.basis * ns[k], cs[k], us[k])
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for k in ix.size():
			b.idx.append(base + ix[k])
		y += s * 0.62
	return b.mesh()


# ------------------------------------------------------------------ roads and bridges
## A ribbon that follows the road. UV.x is metres across (0 = centre), UV.y metres along.
## `ground` is a Callable(x, z) -> height used where the road lies on the land.
static func road_mesh(pts: PackedVector2Array, y: PackedFloat32Array, bridge: PackedByteArray, width: float, ground: Callable) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	var across := 7
	var c := pts.size()
	var along := 0.0
	for k in c:
		var a := pts[maxi(k - 1, 0)]
		var bb := pts[mini(k + 1, c - 1)]
		var dir := (bb - a).normalized()
		var side := Vector2(-dir.y, dir.x)
		if k > 0:
			along += pts[k].distance_to(pts[k - 1])
		for e in across:
			var u := (float(e) / (across - 1) - 0.5) * width
			var q := pts[k] + side * u
			var yy: float
			if bridge.size() == c and bridge[k] == 1:
				yy = y[k] + 0.02
			else:
				yy = maxf(float(ground.call(q.x, q.y)), y[k] - 0.4) + 0.07
			verts.append(Vector3(q.x, yy, q.y))
			uvs.append(Vector2(u, along))
			nrm.append(Vector3.UP)
		if k > 0:
			var r0 := (k - 1) * across
			var r1 := k * across
			for e in across - 1:
				idx.append_array([r0 + e, r1 + e, r0 + e + 1, r0 + e + 1, r1 + e, r1 + e + 1])
	# smooth normals from the surface
	for k in c:
		for e in across:
			var i := k * across + e
			var px := verts[k * across + mini(e + 1, across - 1)] - verts[k * across + maxi(e - 1, 0)]
			var pz := verts[mini(k + 1, c - 1) * across + e] - verts[maxi(k - 1, 0) * across + e]
			var nn := pz.cross(px).normalized()
			if nn.y < 0.0:
				nn = -nn
			nrm[i] = nn
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


static func _box(b: Builder, center: Vector3, half: Vector3, basis: Basis, col: Color) -> void:
	# six faces, UVs in metres so the shader can draw planks and blocks
	var faces := [
		[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
		[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
		[Vector3.BACK, Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var hn := absf(n.dot(half))
		var hu := absf(u.dot(half))
		var hv := absf(v.dot(half))
		var c := center + basis * (n * hn)
		var wn := (basis * n).normalized()
		var corners := [[-1, -1], [1, -1], [1, 1], [-1, 1]]
		var ids := []
		for cr in corners:
			var p: Vector3 = c + basis * (u * hu * cr[0] + v * hv * cr[1])
			ids.append(b.vert(p, wn, col, Vector2(hu * cr[0], hv * cr[1]) + Vector2(center.x + center.z, center.y) * 0.37))
		b.quad(ids[0], ids[3], ids[2], ids[1])


## The bridges along one road: deck, railings or parapets, and piers down to the ground.
static func bridge_mesh(pts: PackedVector2Array, y: PackedFloat32Array, bridge: PackedByteArray, width: float,
		stone: bool, ground: Callable) -> ArrayMesh:
	var b := Builder.new()
	var c := pts.size()
	var deck_w := width + (1.6 if stone else 1.0)
	var thick := 0.9 if stone else 0.45
	var k := 0
	var any := false
	while k < c:
		if bridge.size() != c or bridge[k] == 0:
			k += 1
			continue
		var e := k
		while e < c and bridge[e] == 1:
			e += 1
		var k0 := maxi(k - 1, 0)
		var k1 := mini(e, c - 1)
		any = true
		for s in range(k0, k1):
			var a := Vector3(pts[s].x, y[s], pts[s].y)
			var bb := Vector3(pts[s + 1].x, y[s + 1], pts[s + 1].y)
			var mid := (a + bb) * 0.5
			var seg := bb - a
			var length := seg.length() + 0.05
			var fwd := seg.normalized()
			var right := fwd.cross(Vector3.UP).normalized()
			# deck
			_box(b, mid - Vector3(0, thick * 0.5, 0), Vector3(deck_w * 0.5, thick * 0.5, length * 0.5), _flat_basis(fwd), Color(0, 1, 0, 0))
			# railings or parapets
			for side in [-1.0, 1.0]:
				var off: Vector3 = right * (deck_w * 0.5 - (0.2 if stone else 0.07)) * side
				if stone:
					_box(b, mid + off + Vector3(0, 0.45, 0), Vector3(0.2, 0.47, length * 0.5), _flat_basis(fwd), Color(0, 0.95, 0, 0))
					_box(b, mid + off + Vector3(0, 0.95, 0), Vector3(0.26, 0.05, length * 0.5), _flat_basis(fwd), Color(0, 1, 0, 0))
				else:
					_box(b, mid + off + Vector3(0, 1.0, 0), Vector3(0.06, 0.06, length * 0.5), _flat_basis(fwd), Color(0, 1, 0, 0))
					_box(b, mid + off + Vector3(0, 0.52, 0), Vector3(0.04, 0.05, length * 0.5), _flat_basis(fwd), Color(0, 0.9, 0, 0))
					if s % 2 == 0:
						_box(b, a + off + Vector3(0, 0.55, 0), Vector3(0.08, 0.55, 0.08), _flat_basis(fwd), Color(0, 0.9, 0, 0))
			# piers every few samples, and at both ends
			var pier := (s - k0) % (5 if stone else 4) == 0 or s == k1 - 1
			if pier:
				var p := a if s != k1 - 1 else bb
				var gy: float = ground.call(p.x, p.z)
				var bottom := gy - 1.5
				var top_y := p.y - thick
				if top_y - bottom > 0.3:
					var hh := (top_y - bottom) * 0.5
					if stone:
						_box(b, Vector3(p.x, bottom + hh, p.z), Vector3(deck_w * 0.5 - 0.2, hh, 0.7), _flat_basis(fwd), Color(0, 0.75, 0, 0))
					else:
						for sd in [-1.0, 1.0]:
							var po: Vector3 = right * (deck_w * 0.5 - 0.35) * sd
							_box(b, Vector3(p.x, bottom + hh, p.z) + po, Vector3(0.16, hh, 0.16), _flat_basis(fwd), Color(0, 0.7, 0, 0))
						_box(b, Vector3(p.x, top_y - 0.35, p.z), Vector3(deck_w * 0.5 - 0.2, 0.1, 0.12), _flat_basis(fwd), Color(0, 0.8, 0, 0))
		k = e
	if not any:
		return null
	return b.mesh(false)


static func _flat_basis(fwd: Vector3) -> Basis:
	# x across, y up, z along the segment (with slope)
	var z := fwd.normalized()
	var x := Vector3.UP.cross(z).normalized()
	if x.length() < 0.1:
		x = Vector3.RIGHT
	var yv := z.cross(x).normalized()
	return Basis(x, yv, z)


## A little footprint for the trail decals (RGBA, alpha is the print).
static func footprint_image() -> Image:
	var w := 32
	var h := 64
	var img := Image.create_empty(w, h, true, Image.FORMAT_RGBA8)
	for j in h:
		for i in w:
			var p := Vector2((i + 0.5) / w - 0.5, (j + 0.5) / h)
			var sole := Vector2(p.x / 0.36, (p.y - 0.32) / 0.27)
			var heel := Vector2(p.x / 0.3, (p.y - 0.8) / 0.15)
			var a := maxf(1.0 - smoothstep(0.75, 1.0, sole.length()), 1.0 - smoothstep(0.7, 1.0, heel.length()))
			img.set_pixel(i, j, Color(0.0, 0.0, 0.0, a))
	img.generate_mipmaps()
	return img


# ------------------------------------------------------------------ palm
static func _cliff_face() -> ArrayMesh:
	var b := Builder.new()
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 1.1
	noise.fractal_octaves = 5
	noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	var ico := _ico(3)
	var pts: Array = ico[0]
	var pos := PackedVector3Array()
	for p in pts:
		var d: Vector3 = p
		var q := Vector3(d.x * 0.6, d.y * 0.5, d.z * 0.35)
		var n := noise.get_noise_3dv(d * 1.4) * 0.12
		# horizontal bedding planes
		var strata := sin(d.y * 22.0 + noise.get_noise_3d(d.x * 3.0, 0.0, d.z * 3.0) * 3.0) * 0.025
		q += d * (n + strata)
		if q.z < 0.0:
			q.z *= 0.3
		pos.append(q)
	var acc := []
	acc.resize(pos.size())
	for i in acc.size():
		acc[i] = Vector3.ZERO
	for tri in ico[1]:
		var fn := (pos[tri[1]] - pos[tri[0]]).cross(pos[tri[2]] - pos[tri[0]])
		for k in 3:
			acc[tri[k]] += fn
	for i in pos.size():
		var d: Vector3 = pts[i]
		b.vert(pos[i], acc[i], Color(0, clampf(0.4 + d.z * 0.6, 0.2, 1.0), 0, 0), Vector2(d.x, d.y) * 0.5 + Vector2(0.5, 0.5))
	for tri in ico[1]:
		b.tri(tri[0], tri[1], tri[2])
	return b.mesh()


# ------------------------------------------------------------------ wildlife
static func _bird() -> ArrayMesh:
	# a simple gull shape: body and two wings; COLOR.b marks how far along the wing (for flapping)
	var b := Builder.new()
	var body := Color(0.2, 1, 0, 0)
	var n := Vector3.UP
	var nose := b.vert(Vector3(0, 0, 0.22), n, body, Vector2.ZERO)
	var tail := b.vert(Vector3(0, 0.02, -0.25), n, body, Vector2.ZERO)
	var l0 := b.vert(Vector3(-0.05, 0, 0.0), n, body, Vector2.ZERO)
	var r0 := b.vert(Vector3(0.05, 0, 0.0), n, body, Vector2.ZERO)
	b.tri(nose, r0, tail)
	b.tri(nose, tail, l0)
	for side in [-1.0, 1.0]:
		var root_f := b.vert(Vector3(0.04 * side, 0, 0.08), n, Color(0.2, 1, 0.0, 0), Vector2.ZERO)
		var root_b := b.vert(Vector3(0.04 * side, 0, -0.06), n, Color(0.2, 1, 0.0, 0), Vector2.ZERO)
		var mid_f := b.vert(Vector3(0.3 * side, 0.03, 0.05), n, Color(0.2, 1, 0.5, 0), Vector2.ZERO)
		var mid_b := b.vert(Vector3(0.3 * side, 0.03, -0.06), n, Color(0.2, 1, 0.5, 0), Vector2.ZERO)
		var tip := b.vert(Vector3(0.55 * side, 0.0, -0.06), n, Color(0.2, 1, 1.0, 0), Vector2.ZERO)
		b.quad(root_f, mid_f, mid_b, root_b)
		b.tri(mid_f, tip, mid_b)
	return b.mesh(false)


static func _butterfly() -> ArrayMesh:
	var b := Builder.new()
	var n := Vector3.UP
	for side in [-1.0, 1.0]:
		var c := Color(0, 1, 0, 1)
		var a := b.vert(Vector3(0, 0, 0.03), n, Color(0, 1, 0.0, 1), Vector2(0.5, 0.0))
		var bb := b.vert(Vector3(0, 0, -0.03), n, Color(0, 1, 0.0, 1), Vector2(0.5, 1.0))
		var c1 := b.vert(Vector3(0.05 * side, 0, 0.04), n, Color(0, 1, 1.0, 1), Vector2(0.5 + 0.5 * side, 0.0))
		var c2 := b.vert(Vector3(0.05 * side, 0, -0.04), n, Color(0, 1, 1.0, 1), Vector2(0.5 + 0.5 * side, 1.0))
		b.quad(a, c1, c2, bb)
	return b.mesh(false)


static func _fish() -> ArrayMesh:
	var b := Builder.new()
	_cylinder(b, Vector3(0, 0, -0.18), Vector3(0, 0, 0.16), 0.035, 0.012, 6, 3, 0.0, 1.0, 0.0)
	var n := Vector3.RIGHT
	var t0 := b.vert(Vector3(0, 0, -0.17), n, Color(0, 1, 1, 0), Vector2.ZERO)
	var t1 := b.vert(Vector3(0, 0.06, -0.27), n, Color(0, 1, 1, 0), Vector2.ZERO)
	var t2 := b.vert(Vector3(0, -0.06, -0.27), n, Color(0, 1, 1, 0), Vector2.ZERO)
	b.tri(t0, t1, t2)
	b.tri(t0, t2, t1)
	return b.mesh(false)


# ------------------------------------------------------------------ walls, fences, hedges, power lines
const FEATURE_NAMES := ["Stone wall", "Timber fence", "Hedge", "Power line"]


## Builds the meshes for one line feature. Returns [{"mesh": ArrayMesh, "mat": "rock"|"bridge"|"broadleaf"|"cable"}].
static func feature_meshes(kind: int, line: PackedVector2Array, ground: Callable, seed: int) -> Array:
	var pts := VistaHeightfield.resample_polyline(line, 0.5 if kind == 0 else (2.5 if kind == 1 else (1.0 if kind == 2 else 40.0)))
	if pts.size() < 2:
		return []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out := []
	match kind:
		0:
			var b := Builder.new()
			for k in range(pts.size() - 1):
				var a := pts[k]
				var c := pts[k + 1]
				var dir := (c - a).normalized()
				var fwd := Vector3(dir.x, 0, dir.y)
				var basis := Basis(fwd.cross(Vector3.UP).normalized(), Vector3.UP, fwd)
				var gy: float = ground.call(a.x, a.y)
				for course in 3:
					var w := 0.62 - course * 0.1
					var hgt := rng.randf_range(0.22, 0.3)
					var y := gy + course * 0.28 + hgt * 0.5 - 0.08
					for s2 in 2:
						var off := basis.x * (rng.randf_range(-0.08, 0.08) + (s2 - 0.5) * w * 0.5)
						var ctr := Vector3(a.x, y, a.y) + off + fwd * rng.randf_range(0.0, 0.3)
						var rb := basis * Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)) * Basis(Vector3.RIGHT, rng.randf_range(-0.1, 0.1))
						_box(b, ctr, Vector3(w * 0.28, hgt * 0.5, rng.randf_range(0.18, 0.3)), rb, Color(0, rng.randf_range(0.6, 1.0), 0, 0))
			out.append({"mesh": b.mesh(false), "mat": "rock"})
		1:
			var b := Builder.new()
			for k in pts.size():
				var p := pts[k]
				var gy: float = ground.call(p.x, p.y)
				var dir := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
				var fwd := Vector3(dir.x, 0, dir.y)
				var basis := Basis(fwd.cross(Vector3.UP).normalized(), Vector3.UP, fwd)
				_box(b, Vector3(p.x, gy + 0.55, p.y), Vector3(0.07, 0.65, 0.07), basis, Color(0, 0.9, 0, 0))
				if k > 0:
					var q := pts[k - 1]
					var qy: float = ground.call(q.x, q.y)
					var a3 := Vector3(q.x, qy, q.y)
					var b3 := Vector3(p.x, gy, p.y)
					var seg := b3 - a3
					var sb := _flat_basis(seg.normalized())
					for rail_h in [0.45, 0.95]:
						_box(b, (a3 + b3) * 0.5 + Vector3(0, rail_h, 0), Vector3(0.035, 0.06, seg.length() * 0.5 + 0.05), sb, Color(0, 0.95, 0, 0))
			out.append({"mesh": b.mesh(false), "mat": "bridge"})
		2:
			var b := Builder.new()
			var noise := FastNoiseLite.new()
			noise.seed = seed
			noise.frequency = 0.9
			for k in pts.size():
				var p := pts[k]
				var gy: float = ground.call(p.x, p.y)
				var c := Vector3(p.x, gy + 0.85, p.y)
				var r3 := Vector3(0.75, 0.85, 0.75) * rng.randf_range(0.85, 1.15)
				_blob(b, c, r3 * 0.6, noise, c - Vector3(0, 0.6, 0), 0, 1.0)
				_cards(b, c, r3, 16, 0.32, rng, c - Vector3(0, 0.6, 0), 0.1)
			out.append({"mesh": b.mesh(), "mat": "broadleaf"})
		3:
			var b := Builder.new()
			var cb := Builder.new()
			var tops := []
			for k in pts.size():
				var p := pts[k]
				var gy: float = ground.call(p.x, p.y)
				var dir := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
				var fwd := Vector3(dir.x, 0, dir.y)
				var across := fwd.cross(Vector3.UP).normalized()
				_cylinder(b, Vector3(p.x, gy - 1.0, p.y), Vector3(p.x, gy + 9.0, p.y), 0.16, 0.12, 7, 2)
				var basis := Basis(across, Vector3.UP, fwd)
				_box(b, Vector3(p.x, gy + 8.6, p.y), Vector3(1.3, 0.07, 0.07), basis, Color(0, 0.9, 0, 0))
				var t3 := []
				for o in [-1.15, 0.0, 1.15]:
					t3.append(Vector3(p.x, gy + 8.72, p.y) + across * o)
				tops.append(t3)
			for k in range(1, tops.size()):
				for wire in 3:
					var a3: Vector3 = tops[k - 1][wire]
					var b3: Vector3 = tops[k][wire]
					var segs := 12
					for sgi in segs:
						var t0 := float(sgi) / segs
						var t1 := float(sgi + 1) / segs
						var sag := a3.distance_to(b3) * 0.035
						var p0 := a3.lerp(b3, t0) - Vector3(0, sag * 4.0 * t0 * (1.0 - t0), 0)
						var p1 := a3.lerp(b3, t1) - Vector3(0, sag * 4.0 * t1 * (1.0 - t1), 0)
						_cylinder(cb, p0, p1, 0.018, 0.018, 4, 1)
			out.append({"mesh": b.mesh(false), "mat": "bridge"})
			out.append({"mesh": cb.mesh(false), "mat": "cable"})
	return out


## Collision boxes for a line feature: [Transform3D, Vector3 size] pairs.
static func feature_boxes(kind: int, line: PackedVector2Array, ground: Callable) -> Array:
	var out := []
	if kind == 3:
		for p in VistaHeightfield.resample_polyline(line, 40.0):
			var gy: float = ground.call(p.x, p.y)
			out.append([Transform3D(Basis(), Vector3(p.x, gy + 4.5, p.y)), Vector3(0.35, 9.0, 0.35)])
		return out
	var pts := VistaHeightfield.resample_polyline(line, 2.0)
	var hgt: float = [0.85, 1.1, 1.7][kind]
	var thick: float = [0.65, 0.15, 1.3][kind]
	for k in range(1, pts.size()):
		var a := pts[k - 1]
		var b := pts[k]
		var ya: float = ground.call(a.x, a.y)
		var yb: float = ground.call(b.x, b.y)
		var a3 := Vector3(a.x, ya, a.y)
		var b3 := Vector3(b.x, yb, b.y)
		var basis := _flat_basis((b3 - a3).normalized())
		out.append([Transform3D(basis, (a3 + b3) * 0.5 + Vector3(0, hgt * 0.5, 0)), Vector3(thick, hgt, a3.distance_to(b3) + 0.1)])
	return out

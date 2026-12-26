@tool
class_name VistaPlantScans
extends RefCounted
## Scanned small plants (art/plants/scans, from Poly Haven, CC0): ferns, broad-leaved
## plants, nettles and celandines, dandelions and grass tufts, as leaf cards cut out of
## photographs. They stand in for the plants of the same name that VistaPlants builds from
## coloured triangles, two or three different ones to a kind, and are drawn by a variant
## of grass.gdshader that reads the photograph (the grass itself keeps the plain shader:
## a cut-out shader costs the early depth test, which the grass cannot spare).
##
## Delete the scans folder and the built plants come back (art/debris likewise, for the
## stones and sticks).

const DIR := "res://addons/vista/art/plants/scans/"
## The photographs, in the order of their layers in the texture array.
const TEX := ["fern_02", "calathea_orbifolia_01", "nettle_plant", "celandine_01", "dandelion_01", "grass_medium_01", "shrub_03"]
## kind → its variants, each [mesh file, photograph].
const KINDS := {
	"fern": [["fern_0", "fern_02"], ["fern_1", "fern_02"], ["fern_2", "fern_02"]],
	"big_leaf": [["big_leaf_0", "calathea_orbifolia_01"], ["big_leaf_1", "calathea_orbifolia_01"]],
	"forb": [["forb_0", "shrub_03"], ["forb_1", "nettle_plant"], ["forb_2", "celandine_01"]],
	"seed": [["seed_0", "dandelion_01"], ["seed_1", "dandelion_01"]],
	# (the meadow's yellow flowers: dandelions in bloom and lesser celandine. A flowering
	# layer, so they are gone in autumn and winter like the drawn ones they replace.)
	"dandelion": [["seed_1", "dandelion_01"], ["forb_2", "celandine_01"], ["seed_0", "dandelion_01"]],
	# (the berry bushes of the woods: a leafy sprig and a nettle, half as large again as
	# life. No berries on them: the built bush, with its berries, comes back if this line
	# is taken out.)
	"berry": [["forb_0", "shrub_03"], ["forb_1", "nettle_plant"]],
	"tuft": [["tuft_0", "grass_medium_01"], ["tuft_1", "grass_medium_01"], ["tuft_2", "grass_medium_01"]],
}

const SCALE := {"fern": 1.35, "big_leaf": 1.3, "forb": 1.0, "seed": 1.0, "tuft": 1.25, "dandelion": 1.1, "berry": 1.5}

## What lies about on the ground, scanned too (art/debris, Poly Haven, CC0): stones,
## sticks and pieces of bark. Whole shapes, not cut-outs, drawn by the same
## shader with PHOTO_SOLID. The stones' photographs are stored mostly drained of colour and
## brought to a middle grey on average: the shader gives each stone the layer's own greys.
const DEBRIS_DIR := "res://addons/vista/art/debris/"
const DEBRIS_TEX := ["rock_07", "namaqualand_rocks_02", "rock_moss_set_02", "rock_09", "dry_branches_medium_01", "bark_debris_01"]
const DEBRIS := {
	"stones": [["stone_a", "rock_07"], ["stone_b", "namaqualand_rocks_02"], ["stone_c", "namaqualand_rocks_02"], ["stone_d", "rock_moss_set_02"],
		["stone_e", "rock_09"]],
	"twigs": [["twig_a", "dry_branches_medium_01"], ["twig_b", "dry_branches_medium_01"], ["bark_a", "bark_debris_01"], ["bark_b", "bark_debris_01"]],
}

static var _meshes := {}
static var _tex := {}
static var _nrm := {}
static var _shader: Shader
static var _shader_solid: Shader


## Whether a kind is one of the solid things (DEBRIS) rather than a plant.
static func is_debris(kind: String) -> bool:
	return DEBRIS.has(kind)


static func has(kind: String) -> bool:
	var solid := DEBRIS.has(kind)
	if not solid and not KINDS.has(kind):
		return false
	var dir := DEBRIS_DIR if solid else DIR
	for v in (DEBRIS[kind] if solid else KINDS[kind]):
		if not ResourceLoader.exists(dir + String(v[0]) + ".glb") or not ResourceLoader.exists(dir + String(v[1]) + ".webp"):
			return false
	return true


## How many different scans a kind has (0: none).
static func count(kind: String) -> int:
	if DEBRIS.has(kind):
		return (DEBRIS[kind] as Array).size()
	return (KINDS.get(kind, []) as Array).size()


## The variants of a kind (`like`, the built plant's bounds, is not used at present: the
## scans keep their own proportions). Each mesh carries: UV = (0, height on the plant, for the wind), UV2 =
## where on the photograph, COLOR.a = which photograph, and lighter versions of itself
## that the engine switches to with distance.
static func variants(kind: String, like: AABB) -> Array:
	if _meshes.has(kind):
		return _meshes[kind]
	var raw := []
	var tall := 0.0
	var wide := 0.0
	var solid := DEBRIS.has(kind)
	var dir := DEBRIS_DIR if solid else DIR
	var TEX_OF: Array = DEBRIS_TEX if solid else TEX
	for v in (DEBRIS[kind] if solid else KINDS.get(kind, [])):
		var arrays := _read(dir + String(v[0]) + ".glb")
		if arrays.is_empty():
			continue
		var bb := AABB()
		var first := true
		for p: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			bb = AABB(p, Vector3.ZERO) if first else bb.expand(p)
			first = false
		tall = maxf(tall, bb.end.y)
		wide = maxf(wide, maxf(maxf(absf(bb.position.x), absf(bb.end.x)), maxf(absf(bb.position.z), absf(bb.end.z))))
		raw.append([arrays, TEX_OF.find(String(v[1]))])
	var out := []
	if raw.is_empty() or tall <= 0.0:
		_meshes[kind] = out
		return out
	# (the scans are life size; ferns, broad leaves and tufts a little larger, to fill
	# the place of the built plants they stand in for. The shader then varies each plant
	# from three quarters to one and a third of this.)
	var k: float = SCALE.get(kind, 1.0)
	for r in raw:
		var src: Array = r[0]
		var pos: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = src[Mesh.ARRAY_TEX_UV]
		var uv2: PackedVector2Array = src[Mesh.ARRAY_TEX_UV2] if src[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		var n := pos.size()
		var npos := PackedVector3Array()
		var nuv := PackedVector2Array()
		var col := PackedColorArray()
		npos.resize(n)
		nuv.resize(n)
		col.resize(n)
		var top := 0.0001
		for p in pos:
			top = maxf(top, p.y)
		var tint := Color(1.0, 1.0, 1.0, (float(r[1]) + 0.5) / 8.0)
		for i in n:
			npos[i] = pos[i] * k
			nuv[i] = Vector2(0.0, uv2[i].y if uv2.size() == n else clampf(pos[i].y / top, 0.0, 1.0))
			col[i] = tint
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = npos
		arrays[Mesh.ARRAY_NORMAL] = src[Mesh.ARRAY_NORMAL]
		arrays[Mesh.ARRAY_TEX_UV] = nuv
		arrays[Mesh.ARRAY_TEX_UV2] = uv
		arrays[Mesh.ARRAY_COLOR] = col
		arrays[Mesh.ARRAY_INDEX] = src[Mesh.ARRAY_INDEX]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], VistaTrees._bark_lods(arrays))
		out.append(mesh)
	_meshes[kind] = out
	return out


## A lighter mesh of each variant of a kind, for the plants further than a few metres
## from the camera (null where a variant has none): the same corners, with one of the
## lighter index lists the engine makes for it as its full mesh, and the lists lighter
## than that kept for further off. Which list: the one nearest to a third of the
## triangles.
##
## The engine picks a list for a whole patch of plants by how large the patch is on
## screen, so the patch the camera stands in (thirty metres wide) was drawn in full to
## its far side: at 1440p the small plants were a fifth of the picture's triangles.
static func far_variants(kind: String) -> Array:
	var key := kind + "|far"
	if _meshes.has(key):
		return _meshes[key]
	var out := []
	for m: ArrayMesh in variants(kind, AABB()):
		var arrays := m.surface_get_arrays(0)
		var full := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
		var lods: Dictionary = VistaTrees._bark_lods(arrays)
		var best: Variant = null
		var best_off := 1e9
		for k in lods:
			var share := float((lods[k] as PackedInt32Array).size()) / maxf(float(full), 1.0)
			var off := absf(log(share / 0.33))
			if share < 0.75 and off < best_off:
				best_off = off
				best = k
		var lite := arrays.duplicate()
		if best == null:
			# (a scan the engine cannot make lighter, being many small pieces, such as a
			# handful of sticks: every other piece of it instead)
			var fewer := _thin_pieces(arrays, 0.5)
			if fewer.size() >= full * 3 / 4 or fewer.size() < 3:
				out.append(null)
				continue
			lite[Mesh.ARRAY_INDEX] = fewer
			var one := ArrayMesh.new()
			one.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lite)
			out.append(one)
			continue
		lite[Mesh.ARRAY_INDEX] = lods[best]
		var rest := {}
		for k in lods:
			if (lods[k] as PackedInt32Array).size() < (lods[best] as PackedInt32Array).size():
				rest[k] = lods[k]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lite, [], rest)
		out.append(mesh)
	_meshes[key] = out
	return out


## The index list of a mesh with only `keep` of its separate pieces (triangles joined by
## shared corners, or by corners at the same spot), the largest first among those kept.
static func _thin_pieces(arrays: Array, keep: float) -> PackedInt32Array:
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ix: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var parent := PackedInt32Array()
	parent.resize(pos.size())
	for i in pos.size():
		parent[i] = i
	var find := func(a: int) -> int:
		while parent[a] != a:
			parent[a] = parent[parent[a]]
			a = parent[a]
		return a
	# corners at the same spot count as one
	var at := {}
	for i in pos.size():
		var k := Vector3i(roundi(pos[i].x * 2000.0), roundi(pos[i].y * 2000.0), roundi(pos[i].z * 2000.0))
		if at.has(k):
			parent[find.call(i)] = find.call(at[k])
		else:
			at[k] = i
	for q in range(0, ix.size() - 2, 3):
		var a: int = find.call(ix[q])
		parent[find.call(ix[q + 1])] = a
		parent[find.call(ix[q + 2])] = a
	var sizes := {}
	for q in range(0, ix.size() - 2, 3):
		var r: int = find.call(ix[q])
		sizes[r] = int(sizes.get(r, 0)) + 1
	var roots: Array = sizes.keys()
	if roots.size() < 3:
		return ix
	roots.sort_custom(func(a: int, b: int) -> bool: return int(sizes[a]) > int(sizes[b]) or (int(sizes[a]) == int(sizes[b]) and a < b))
	var kept := {}
	var want := int(ix.size() / 3 * keep)
	var have := 0
	# (every other piece down the list by size, so large and small ones both stay)
	for i in range(0, roots.size(), 2):
		kept[roots[i]] = true
		have += int(sizes[roots[i]])
	for i in range(1, roots.size(), 2):
		if have >= want:
			break
		kept[roots[i]] = true
		have += int(sizes[roots[i]])
	var out := PackedInt32Array()
	for q in range(0, ix.size() - 2, 3):
		if kept.has(find.call(ix[q])):
			out.append(ix[q])
			out.append(ix[q + 1])
			out.append(ix[q + 2])
	return out


static func _read(path: String) -> Array:
	var scene := ResourceLoader.load(path) as PackedScene
	if scene == null:
		return []
	var root := scene.instantiate()
	var found: Array = []
	var todo: Array = [root]
	while not todo.is_empty():
		var nd: Node = todo.pop_back()
		if nd is MeshInstance3D and (nd as MeshInstance3D).mesh and (nd as MeshInstance3D).mesh.get_surface_count() > 0:
			found = (nd as MeshInstance3D).mesh.surface_get_arrays(0)
			break
		todo.append_array(nd.get_children())
	root.free()
	if found.is_empty() or found[Mesh.ARRAY_TEX_UV] == null or found[Mesh.ARRAY_INDEX] == null:
		return []
	return found


## The photographs as one texture array (a layer each: the plants' at 1024 px, the
## debris' at 512).
static func texture(solid: bool = false) -> Texture2DArray:
	if _tex.has(solid):
		return _tex[solid]
	var ready := _made(solid)
	var imgs: Array[Image] = ready[0] if not ready.is_empty() and ready[0] != null else _layers(solid)
	var t := Texture2DArray.new()
	t.create_from_images(imgs)
	_tex[solid] = t
	_used(solid, 0)
	return t


# The photographs got ready ahead of time: decoding them and mending their edges takes
# most of a second, which used to be spent on the main thread while a landscape was put
# in place (its loading screen stood still). prepare() starts it on a worker thread when
# the building starts; by the time the plants are set up the pictures are there.
static var _ready_layers := {}
static var _ready_task := -1
static var _ready_mutex := Mutex.new()


## Starts getting the photographs and their normal maps ready on a worker thread. Call
## from the main thread; calling it again while it runs, or once they are made, does nothing.
static func prepare() -> void:
	if _ready_task >= 0:
		return
	# (only those not yet on the graphics card, nor made and waiting to be put there)
	var todo := []
	_ready_mutex.lock()
	for solid in [false, true]:
		if not (_tex.has(solid) and _nrm.has(solid)) and not _ready_layers.has(solid):
			todo.append(solid)
	_ready_mutex.unlock()
	if todo.is_empty():
		return
	# (the files are loaded by the engine's loading threads, asked from here: see
	# VistaJobs.request)
	var paths := []
	for solid in todo:
		for name in (DEBRIS_TEX if solid else TEX):
			paths.append((DEBRIS_DIR if solid else DIR) + String(name) + ".webp")
			paths.append((DEBRIS_DIR if solid else DIR) + String(name) + "_normal.webp")
	_ready_task = WorkerThreadPool.add_task(_prepare_all.bind(todo, VistaJobs.request(paths)), false, "Vista plant photographs")


static func _prepare_all(todo: Array, have: Dictionary) -> void:
	for solid in todo:
		var a := _layers(solid, have)
		var b := _normal_layers(solid, have)
		_ready_mutex.lock()
		_ready_layers[solid] = [a, b]
		_ready_mutex.unlock()


## What prepare() made for these, waiting for it if it is still at work (main thread
## only): [photographs, normal maps], or [] when it was never started.
static func _made(solid: bool) -> Array:
	if _ready_task >= 0:
		VistaJobs.finish(_ready_task)
		_ready_task = -1
	_ready_mutex.lock()
	var got: Array = _ready_layers.get(solid, [])
	_ready_mutex.unlock()
	return got


# Lets go of the pictures prepare() made once they are on the graphics card (0: the
# photographs, 1: their normal maps).
static func _used(solid: bool, which: int) -> void:
	_ready_mutex.lock()
	if _ready_layers.has(solid):
		var pair: Array = _ready_layers[solid]
		pair[which] = null
		if pair[0] == null and pair[1] == null:
			_ready_layers.erase(solid)
	_ready_mutex.unlock()


## The photographs' layers, ready for a texture array (any thread).
static func _layers(solid: bool, have: Variant = null) -> Array[Image]:
	var px := 512 if solid else 1024
	var imgs: Array[Image] = []
	for name in (DEBRIS_TEX if solid else TEX):
		var img := _image((DEBRIS_DIR if solid else DIR) + String(name) + ".webp", have)
		if img == null:
			img = Image.create(px, px, false, Image.FORMAT_RGBA8)
		img.convert(Image.FORMAT_RGBA8)
		if img.get_width() != px or img.get_height() != px:
			img.resize(px, px, Image.INTERPOLATE_LANCZOS)
		if not solid:
			img.fix_alpha_edges()
		img.generate_mipmaps()
		imgs.append(img)
	return imgs


## The normal maps that came with the photographs, in the same order (512 px, red and
## green only). A photograph without one gets a flat layer.
static func normals(solid: bool = false) -> Texture2DArray:
	if _nrm.has(solid):
		return _nrm[solid]
	var ready := _made(solid)
	var imgs: Array[Image] = ready[1] if not ready.is_empty() and ready[1] != null else _normal_layers(solid)
	var t := Texture2DArray.new()
	t.create_from_images(imgs)
	_nrm[solid] = t
	_used(solid, 1)
	return t


## The normal maps' layers, ready for a texture array (any thread).
static func _normal_layers(solid: bool, have: Variant = null) -> Array[Image]:
	var imgs: Array[Image] = []
	for name in (DEBRIS_TEX if solid else TEX):
		var img := _image((DEBRIS_DIR if solid else DIR) + String(name) + "_normal.webp", have)
		if img == null:
			img = Image.create(512, 512, false, Image.FORMAT_RGB8)
			img.fill(Color(0.5, 0.5, 1.0))
		img.convert(Image.FORMAT_RGB8)
		if img.get_width() != 512 or img.get_height() != 512:
			img.resize(512, 512, Image.INTERPOLATE_LANCZOS)
		img.convert(Image.FORMAT_RG8)
		img.generate_mipmaps()
		imgs.append(img)
	return imgs


# `have`: what VistaJobs.request answered, when this runs on a worker thread (the file
# is then taken from the loading threads); null on the main thread, which loads it.
static func _image(path: String, have: Variant = null) -> Image:
	var tex: Texture2D = null
	if have is Dictionary:
		tex = VistaJobs.take(path, have) as Texture2D
	elif ResourceLoader.exists(path):
		tex = ResourceLoader.load(path) as Texture2D
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	return img


## A material that draws the scans: grass.gdshader with its PLANT_PHOTO part switched on
## (and PHOTO_SOLID for the debris). Its settings are copied from `base` (the grass
## material) with `sync`.
static func material(base: ShaderMaterial, solid: bool = false) -> ShaderMaterial:
	if (_shader_solid if solid else _shader) == null:
		var code: String = base.shader.code
		var at := code.find("\n", code.find("render_mode"))
		var sh := Shader.new()
		sh.code = code.substr(0, at + 1) + "#define PLANT_PHOTO\n" + ("#define PHOTO_SOLID\n" if solid else "") + code.substr(at + 1)
		if solid:
			_shader_solid = sh
		else:
			_shader = sh
	var m := ShaderMaterial.new()
	m.shader = _shader_solid if solid else _shader
	m.set_meta("solid", solid)
	sync(m, base)
	return m


## Copies the settings of the grass material to the scans' material: all of them on a
## full pass, otherwise only those seen to change (see VistaScanProps.follow).
static func sync(m: ShaderMaterial, base: ShaderMaterial, full: bool = true) -> void:
	VistaScanProps.follow(m, base, {}, full)
	if full:
		var solid: bool = m.get_meta("solid", false)
		if m.get_shader_parameter("plant_tex") != texture(solid):
			m.set_shader_parameter("plant_tex", texture(solid))
			m.set_shader_parameter("plant_nrm", normals(solid))

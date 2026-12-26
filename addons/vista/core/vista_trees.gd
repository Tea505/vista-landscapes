@tool
class_name VistaTrees
extends RefCounted
## The trees Vista grows: real branching trees (VistaTreeBuilder) with painted bark and
## leaves (VistaTreeTextures), in two shapes per kind, each with a close-up mesh and a
## lighter one for the middle distance.
##
## A tree in the scatter is (kind, variant): kind "conifer" or "broadleaf", variant =
## the index of its species in CONIFERS or BROADLEAVES + 32 x its shape. Old landscapes'
## variants (0 spruce, 1 pine; 0 oak, 1 birch, 2 maple, 3 palm) mean the same trees.
##
## Generated textures and meshes are kept on disk (user://vista_tree_cache/), so each
## kind is painted once per computer, not on every load. Drop your own pictures in
## res://vista_trees/ to replace the painted ones: bark_<bark>.png (+ bark_<bark>_normal.png)
## and leaves_<leaf>.png (RGBA, the twig running along +x from the left edge).

const SHAPES := 3
const SHAPE_STEP := 32
const CACHE_VERSION := 16
const CACHE_DIR := "user://vista_tree_cache/"
const SHADERS := "res://addons/vista/shaders/"

const CONIFERS := ["spruce", "umbrella pine", "fir", "scots pine", "larch", "dwarf pine"]
const BROADLEAVES := ["oak", "birch", "maple", "palm", "willow", "jungle tree", "kapok", "banana",
	"bald cypress", "mangrove", "acacia", "baobab", "dead tree", "saguaro", "fever tree",
	# trees that grow nowhere on Earth (see FICTIONAL)
	"giant mushroom", "crystal spire", "lantern tree", "spiral tree", "blighted tree", "charred tree"]

## The invented ones (the dock lists them apart). They glow, most of all after dark.
const FICTIONAL := ["giant mushroom", "crystal spire", "lantern tree", "spiral tree", "blighted tree", "charred tree"]

## geo: VistaTreeBuilder species; bark / leaf: VistaTreeTextures kinds; autumn: the leaf
## texture in autumn (a kind, or [summer kind, recolour tone, first row, last row]);
## deciduous: bare in winter; radius: trunk collider at scale 1; glow: light through the
## leaves; snow: how much snow the boughs hold in winter; drop_v: leaves above this
## texture row (0..1) fall in winter (the cypress keeps its moss).
const SPECIES := {
	"spruce": {"geo": "spruce", "bark": "spruce", "leaf": "spruce", "radius": 0.32, "glow": Color(0.35, 0.45, 0.18), "snow": 1.0},
	"umbrella pine": {"geo": "pine", "bark": "pine", "leaf": "pine_tuft", "radius": 0.3, "glow": Color(0.35, 0.45, 0.2), "snow": 0.8},
	"fir": {"geo": "fir", "bark": "spruce", "leaf": "fir", "radius": 0.3, "glow": Color(0.3, 0.42, 0.25), "snow": 1.0},
	"scots pine": {"geo": "scots", "bark": "scots", "leaf": "scots_tuft", "radius": 0.3, "glow": Color(0.35, 0.45, 0.2), "snow": 0.8},
	"larch": {"geo": "larch", "bark": "larch", "leaf": "larch_summer", "autumn": "larch", "deciduous": true, "radius": 0.28, "glow": Color(0.6, 0.55, 0.15), "snow": 0.5},
	"dwarf pine": {"geo": "dwarf_pine", "bark": "pine", "leaf": "pine_tuft", "radius": 0.2, "glow": Color(0.35, 0.45, 0.2), "snow": 1.0},
	"oak": {"geo": "broadleaf", "bark": "oak", "leaf": "oak", "autumn": "oak_autumn", "deciduous": true, "radius": 0.32, "glow": Color(0.5, 0.6, 0.2), "flutter": 0.05, "snow": 0.4},
	"birch": {"geo": "birch", "bark": "birch", "leaf": "birch", "autumn": "birch_autumn", "deciduous": true, "radius": 0.18, "glow": Color(0.6, 0.65, 0.22), "flutter": 0.05, "snow": 0.4},
	"maple": {"geo": "maple", "bark": "maple", "leaf": "maple_summer", "autumn": "maple", "deciduous": true, "radius": 0.3, "glow": Color(0.7, 0.35, 0.1), "flutter": 0.05, "snow": 0.4},
	"palm": {"geo": "palm", "bark": "palm", "leaf": "palm", "radius": 0.22, "glow": Color(0.5, 0.6, 0.2), "snow": 0.3},
	"willow": {"geo": "willow", "bark": "willow", "leaf": "willow", "autumn": ["willow", Color(0.72, 0.6, 0.16), 0, 256], "deciduous": true, "radius": 0.35, "glow": Color(0.55, 0.62, 0.2), "flutter": 0.05, "snow": 0.3},
	"jungle tree": {"geo": "jungle", "bark": "jungle", "leaf": "jungle", "radius": 0.38, "glow": Color(0.35, 0.55, 0.15), "flutter": 0.05, "snow": 0.4},
	"kapok": {"geo": "kapok", "bark": "jungle", "leaf": "jungle", "radius": 0.75, "glow": Color(0.35, 0.55, 0.15), "snow": 0.4},
	"banana": {"geo": "banana", "bark": "banana", "leaf": "banana", "radius": 0.18, "glow": Color(0.55, 0.7, 0.2), "snow": 0.2},
	"bald cypress": {"geo": "cypress", "bark": "cypress", "leaf": "cypress", "autumn": ["cypress", Color(0.66, 0.32, 0.1), 0, 128], "deciduous": true, "drop_v": 0.5, "radius": 0.5, "glow": Color(0.4, 0.5, 0.2), "snow": 0.5},
	"mangrove": {"geo": "mangrove", "bark": "mangrove", "leaf": "mangrove", "radius": 0.4, "glow": Color(0.3, 0.45, 0.15), "snow": 0.4},
	"acacia": {"geo": "acacia", "bark": "acacia", "leaf": "acacia", "radius": 0.24, "glow": Color(0.5, 0.55, 0.2), "snow": 0.5},
	"baobab": {"geo": "baobab", "bark": "baobab", "leaf": "acacia", "radius": 1.3, "glow": Color(0.5, 0.55, 0.2), "snow": 0.5},
	"dead tree": {"geo": "dead", "bark": "dead", "leaf": "", "radius": 0.25, "glow": Color(0, 0, 0), "snow": 0.5},
	"saguaro": {"geo": "saguaro", "bark": "cactus", "leaf": "", "radius": 0.36, "glow": Color(0, 0, 0), "snow": 0.3},
	"bush": {"geo": "bush", "bark": "oak", "leaf": "oak", "autumn": "oak_autumn", "deciduous": true, "radius": 0.1, "glow": Color(0.5, 0.6, 0.2), "flutter": 0.05, "snow": 0.4, "gloss": 0.18, "fresh": 1.0},
	"dry bush": {"geo": "bush", "bark": "dead", "leaf": "acacia", "radius": 0.1, "glow": Color(0.5, 0.55, 0.2), "flutter": 0.04, "snow": 0.4, "gloss": 0.1, "fresh": 0.5},
	# emissive: the bright parts of the leaf picture glow; bark_glow: so do the bark's see-through pixels
	"giant mushroom": {"geo": "mushroom", "bark": "stalk", "leaf": "mushroom_cap", "radius": 0.55, "glow": Color(0.2, 0.5, 0.6), "emissive": 1.0, "flutter": 0.0, "sway": 0.15, "snow": 0.6, "solid": true},
	"crystal spire": {"geo": "crystal", "bark": "quartz", "leaf": "crystal", "radius": 1.1, "glow": Color(0.6, 0.5, 0.8), "emissive": 0.9, "flutter": 0.0, "sway": 0.0, "snow": 0.3, "solid": true},
	"lantern tree": {"geo": "lantern", "bark": "alien", "leaf": "lantern", "radius": 0.28, "glow": Color(0.3, 0.6, 0.55), "emissive": 1.0, "snow": 0.3},
	"spiral tree": {"geo": "spiral", "bark": "alien", "leaf": "spiral", "radius": 0.3, "glow": Color(0.6, 0.3, 0.6), "emissive": 1.0, "snow": 0.3},
	"blighted tree": {"geo": "blight", "bark": "flesh", "leaf": "blight", "radius": 0.3, "glow": Color(0.5, 0.2, 0.15), "emissive": 0.8, "bark_glow": 0.9, "snow": 0.3},
	"charred tree": {"geo": "dead", "bark": "charred", "leaf": "", "radius": 0.26, "glow": Color(0, 0, 0), "bark_glow": 1.6, "snow": 0.4},
	"fever tree": {"geo": "fever", "bark": "fever", "leaf": "fever", "radius": 0.3, "glow": Color(0.5, 0.6, 0.2), "snow": 0.5},
}

## Seen by the billboards' autumn colouring (when a far tree's picture has to turn).
const AUTUMN_TINT := {"oak": Color(1.7, 1.0, 0.35), "birch": Color(2.0, 1.6, 0.35), "maple": Color(2.4, 0.75, 0.25),
	"larch": Color(2.0, 1.35, 0.35), "willow": Color(1.9, 1.5, 0.4), "bald cypress": Color(1.9, 0.9, 0.35)}

static var _mutex := Mutex.new()
const PHOTO_SPREAD := {"oak": 1.25, "birch": 1.18, "mangrove": 1.25, "jungle": 1.07}

static var _data := {}        # species -> {"bark": [albedo, normal], "leaf": Image, "autumn": Image, "meshes": [hi0, lo0, hi1, lo1]}
static var _mats := {}        # species -> [bark ShaderMaterial, leaf ShaderMaterial or null]
static var _meshes := {}      # "species|shape|far" -> ArrayMesh
static var _look := {"autumn": 0.0, "winter": 0.0, "snow": 0.0, "wetness": 0.0, "wind": 0.8}
static var made := 0          # kinds painted this session (the rest came from the cache)
static var cached := 0


static func species_of(kind: String, variant: int) -> String:
	var list: Array = CONIFERS if kind == "conifer" else BROADLEAVES
	return list[clampi(variant % SHAPE_STEP, 0, list.size() - 1)]


static func shape_of(variant: int) -> int:
	return clampi(variant / SHAPE_STEP, 0, SHAPES - 1)


## The (kind, variant) of a species in a given shape.
static func variant_of(species: String, shape := 0) -> Array:
	var i := CONIFERS.find(species)
	if i >= 0:
		return ["conifer", i + SHAPE_STEP * shape]
	i = BROADLEAVES.find(species)
	return ["broadleaf", maxi(i, 0) + SHAPE_STEP * shape]


static func is_deciduous(kind: String, variant: int) -> bool:
	return bool(SPECIES[species_of(kind, variant)].get("deciduous", false))


static func trunk_radius(kind: String, variant: int) -> float:
	return float(SPECIES[species_of(kind, variant)].radius)


static func all_names() -> Array:
	return CONIFERS + BROADLEAVES


## Paints and builds everything the trees in `scatter` need (any thread). Later mesh()
## calls on the main thread are then quick.
static func prepare_for(scatter: Dictionary) -> void:
	var want := {}
	for kind in ["conifer", "broadleaf"]:
		for key in scatter.get(kind, {}):
			var arr: PackedFloat32Array = scatter[kind][key]
			for i in range(0, arr.size(), 16):
				want[species_of(kind, int(arr[i + 14] + 0.5))] = true
	for sp in want:
		if halt:
			return
		prepare(sp)


## Set while a landscape that is still being made leaves the scene (the game is closed
## during the first load): painting stops at the next step, and nothing half-made is kept.
static var halt := false

## Paints and builds one species (any thread; cheap once done).
static func prepare(species: String) -> void:
	_mutex.lock()
	var have := _data.has(species)
	_mutex.unlock()
	if have or not SPECIES.has(species):
		return
	var d := _read_cache(species)
	if d.is_empty():
		if halt and not Thread.is_main_thread():
			return
		d = _generate(species)
		if d.is_empty():
			return
		_write_cache(species, d)
		_mutex.lock()
		made += 1
		_mutex.unlock()
	else:
		_mutex.lock()
		cached += 1
		_mutex.unlock()
	_mutex.lock()
	if not _data.has(species):
		_data[species] = d
	_mutex.unlock()


static func _seed(species: String) -> int:
	return absi(hash(species)) % 100000 + 7


static func _generate(species: String) -> Dictionary:
	var s: Dictionary = SPECIES[species]
	var sd := _seed(species)
	var off_main := not Thread.is_main_thread()
	var d := {"bark": VistaTreeTextures.bark(s.bark, sd), "leaf": null, "autumn": null, "meshes": []}
	if halt and off_main:
		return {}
	if s.leaf != "":
		d.leaf = VistaTreeTextures.leaves(s.leaf, sd + 7)
		if halt and off_main:
			return {}
		var au = s.get("autumn", null)
		if au is String:
			d.autumn = VistaTreeTextures.leaves(au, sd + 7)
		elif au is Array:
			d.autumn = VistaTreeTextures.recolor(d.leaf, au[1], sd + 11, int(au[2]), int(au[3]))
	# (photo leaves fill less of their picture than the painted ones: larger sprays make up for it)
	var lk: float = PHOTO_SPREAD.get(s.leaf, 1.0) if s.leaf != "" and VistaTreeTextures.has_photo("leaves_" + s.leaf) else 1.0
	for v in SHAPES:
		if halt and off_main:
			return {}
		d.meshes.append(VistaTreeBuilder.build(s.geo, sd + v * 17, true, lk))
		d.meshes.append(VistaTreeBuilder.build(s.geo, sd + v * 17, false, lk))
	return d


static func _cache_path(species: String) -> String:
	return CACHE_DIR + "%s_v%d.bin" % [species.replace(" ", "_"), CACHE_VERSION]


static func _read_cache(species: String) -> Dictionary:
	var path := _cache_path(species)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var v = f.get_var(false)
	if not v is Dictionary or not (v as Dictionary).has("meshes"):
		return {}
	var d: Dictionary = v
	d.bark = [_img_from(d.bark[0]), _img_from(d.bark[1])]
	d.leaf = _img_from(d.leaf)
	d.autumn = _img_from(d.autumn)
	if d.bark[0] == null or d.meshes.size() < SHAPES * 2:
		return {}
	return d


static var _swept := false

## Trees kept by earlier versions are of no use to this one: their files go.
static func _sweep_old_cache() -> void:
	if _swept:
		return
	_swept = true
	var dir := DirAccess.open(CACHE_DIR)
	if dir == null:
		return
	var keep := "_v%d.bin" % CACHE_VERSION
	for f in dir.get_files():
		if f.ends_with(".bin") and not f.ends_with(keep):
			dir.remove(f)


static func _write_cache(species: String, d: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	_sweep_old_cache()
	var f := FileAccess.open_compressed(_cache_path(species), FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return
	f.store_var({"bark": [_img_to(d.bark[0]), _img_to(d.bark[1])], "leaf": _img_to(d.leaf), "autumn": _img_to(d.autumn),
		"meshes": d.meshes}, false)


static func _img_to(img: Variant) -> Variant:
	if not img is Image:
		return null
	var i := img as Image
	return {"w": i.get_width(), "h": i.get_height(), "f": i.get_format(), "m": i.has_mipmaps(), "d": i.get_data()}


static func _img_from(v: Variant) -> Image:
	if not v is Dictionary:
		return null
	return Image.create_from_data(int(v.w), int(v.h), bool(v.m), int(v.f), v.d)


## The bark and leaf materials of a species (main thread; shared by every landscape).
static func materials(species: String) -> Array:
	if _mats.has(species):
		return _mats[species]
	prepare(species)
	var s: Dictionary = SPECIES[species]
	_mutex.lock()
	var d: Dictionary = _data[species]
	_mutex.unlock()
	var bark := ShaderMaterial.new()
	bark.shader = load(SHADERS + "tree_bark.gdshader")
	bark.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(d.bark[0]))
	bark.set_shader_parameter("normal_tex", ImageTexture.create_from_image(d.bark[1]))
	bark.set_shader_parameter("roughness", 0.7 if s.bark == "cactus" else 0.95)
	bark.set_shader_parameter("normal_depth", 2.2 if s.bark in VistaTreeTextures.FINE_BARK else 1.3)
	bark.set_shader_parameter("snow_hold", float(s.snow))
	bark.set_shader_parameter("glow", float(s.get("bark_glow", 0.0)))
	var leaf: ShaderMaterial = null
	if d.leaf != null:
		leaf = ShaderMaterial.new()
		leaf.shader = load(SHADERS + "tree_leaf.gdshader")
		leaf.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(d.leaf))
		if d.autumn != null:
			leaf.set_shader_parameter("autumn_tex", ImageTexture.create_from_image(d.autumn))
			leaf.set_shader_parameter("has_autumn", true)
		leaf.set_shader_parameter("translucency", s.glow)
		leaf.set_shader_parameter("flutter", float(s.get("flutter", 0.03)))
		leaf.set_shader_parameter("gloss", float(s.get("gloss", 0.0)))
		leaf.set_shader_parameter("fresh", float(s.get("fresh", 0.0)))
		leaf.set_shader_parameter("deciduous", bool(s.get("deciduous", false)))
		leaf.set_shader_parameter("drop_v", float(s.get("drop_v", 1.0)))
		leaf.set_shader_parameter("snow_hold", float(s.snow))
		leaf.set_shader_parameter("emissive", float(s.get("emissive", 0.0)))
		leaf.set_shader_parameter("solid", bool(s.get("solid", false)))
		if s.has("sway"):
			leaf.set_shader_parameter("sway", float(s.sway))
	# (the shadow stand-ins' material: the leaf material with trunks let through, see
	# species_shadow; third in the list, so it takes the season and the wind with the rest)
	var shade: ShaderMaterial = null
	if leaf != null:
		if _trunk_shader == null:
			var code: String = (leaf.shader as Shader).code
			var at := code.find("\n", code.find("render_mode"))
			_trunk_shader = Shader.new()
			_trunk_shader.code = code.substr(0, at + 1) + "#define TRUNKS\n" + code.substr(at + 1)
		shade = leaf.duplicate()
		shade.shader = _trunk_shader
		shade.set_meta("vista_tree", true)
	var out := [bark, leaf, shade]
	_mats[species] = out
	_apply_look(out)
	_apply_biome(species, out)
	for mm in out:
		if mm != null:
			(mm as ShaderMaterial).set_shader_parameter("fade_start", _fade.x)
			(mm as ShaderMaterial).set_shader_parameter("fade_end", _fade.y)
	return out


## The mesh of one tree (main thread). far = the lighter middle-distance mesh.
static func mesh(kind: String, variant: int, far := false) -> ArrayMesh:
	return species_mesh(species_of(kind, variant), shape_of(variant), far)


## The in-between mesh of a tree, for the close-up trees past the nearest few (see
## species_lite).
static func mesh_lite(kind: String, variant: int, far := false, keep := 0.0) -> ArrayMesh:
	return species_lite(species_of(kind, variant), shape_of(variant), far, keep)


## The close-up mesh made lighter, for the close-up trees from about 30 m: trunk and boughs
## at their first lighter version (about half the triangles), and 55% of the leaf cards,
## each grown about its middle so the crown covers as much as before. Leaves that are not
## single cards (spruce needle sprays) stay as they are. Between the full close-up tree
## (5,000 to 9,000 triangles) and the middle-distance one (300 to 1,100) there was nothing.
##
## far: the same made of the middle-distance mesh (60% of its cards), for Ultra's trees
## from 70 m, which are 25 to 100 pixels tall at 1440p (since 2.23).
## keep: the share of the leaf cards kept (0: the usual 0.55, or 0.6 for far). Under 0.5
## the trunk and boughs are at their lightest version too: that is the mesh for trees
## from 150 m (since 2.49), which are 60 pixels tall or less at 1440p.
static func species_lite(sp: String, shape := 0, far := false, keep := 0.0) -> ArrayMesh:
	if keep <= 0.0:
		keep = 0.6 if far else 0.55
	var lightest := keep < 0.5
	var key := "%s|%d|%s|%.2f" % [sp, shape, "farlite" if far else "lite", keep]
	if _meshes.has(key):
		return _meshes[key]
	var m := materials(sp)
	_mutex.lock()
	var data: Dictionary = (_data[sp].meshes as Array)[shape * 2 + (1 if far else 0)]
	_mutex.unlock()
	var am := ArrayMesh.new()
	if data.bark != null:
		var bark: Array = (data.bark as Array).duplicate()
		var lods := _lods_of(sp, shape, far)
		var sizes: Array = lods.keys()
		sizes.sort()
		var rest := {}
		if not sizes.is_empty():
			bark[Mesh.ARRAY_INDEX] = lods[sizes[-1] if lightest else sizes[0]]
			if not lightest:
				for k in sizes.slice(1):
					rest[k] = lods[k]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bark, [], rest, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		am.surface_set_material(am.get_surface_count() - 1, m[0])
	if data.leaf != null and m[1] != null:
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _thin_of(sp, shape, far, keep), [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		am.surface_set_material(am.get_surface_count() - 1, m[1])
	_meshes[key] = am
	return am


## A leaf mesh with only `keep` of its single cards (four corners of their own, two
## triangles), each grown about its middle by 1/sqrt(keep) so the cover is the same.
## Which cards stay is fixed by their order, so every tree of a shape thins alike.
static func thin_cards(arrays: Array, keep: float) -> Array:
	var out := arrays.duplicate()
	var v := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	var ix := arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
	var nix := PackedInt32Array()
	var grow := 1.0 / sqrt(keep)
	var uvs := PackedVector2Array()
	if arrays[Mesh.ARRAY_TEX_UV] != null:
		uvs = arrays[Mesh.ARRAY_TEX_UV]
	var nat := VistaFast.native7()
	if nat != null:
		var got: Array = nat.call("thin_cards", v, ix, uvs, keep)
		if got.size() == 2:
			out[Mesh.ARRAY_VERTEX] = got[0]
			out[Mesh.ARRAY_INDEX] = got[1]
			return out
	var q := 0
	while q + 6 <= ix.size():
		var b := (ix[q] / 4) * 4
		var card := true
		for j in 6:
			if ix[q + j] < b or ix[q + j] > b + 3:
				card = false
				break
		if not card:
			# (not a single card: these three corners as they are)
			nix.append(ix[q])
			nix.append(ix[q + 1])
			nix.append(ix[q + 2])
			q += 3
			continue
		var h := ((b / 4) * 2654435761) % 1000
		# A spray folded along its twig is two cards sharing that edge (the close-up mesh):
		# they are kept or dropped together, growing from the foot of the twig. A little
		# fewer of them are kept, each being twice the triangles of a flat card.
		if q + 12 <= ix.size() and b + 7 < v.size() and v[b + 3].distance_squared_to(v[b + 4]) < 1e-8 \
				and v[b + 2].distance_squared_to(v[b + 5]) < 1e-8:
			var pair := true
			for j in range(6, 12):
				if ix[q + j] < b + 4 or ix[q + j] > b + 7:
					pair = false
					break
			if pair:
				# Thinned for the middle distance, a kept pair is laid open into one flat card
				# again (its two outer edges joined: half the triangles). The fold is a thing
				# of the close-up mesh, not seen from 18 m.
				if float(h) < keep * 1000.0:
					var foot2 := v[b + 3]
					for j in 8:
						v[b + j] = foot2 + (v[b + j] - foot2) * grow
					if uvs.size() == v.size():
						# the left half's outer edge is the picture's top, the right half's its bottom
						var o0 := b
						var o1 := b + 1
						var o2 := b + 6
						var o3 := b + 7
						nix.append_array(PackedInt32Array([o0, o1, o2, o0, o2, o3]))
					else:
						for j in 12:
							nix.append(ix[q + j])
				q += 12
				continue
		if float(h) < keep * 1000.0:
			# a kept card grows from its foot (the edge at the picture's left, where its
			# twig joins the branch), so it stays on its branch
			var c := (v[b] + v[b + 1] + v[b + 2] + v[b + 3]) * 0.25
			if uvs.size() == v.size():
				var foot := Vector3.ZERO
				var feet := 0
				var least := minf(minf(uvs[b].x, uvs[b + 1].x), minf(uvs[b + 2].x, uvs[b + 3].x))
				for j in 4:
					if uvs[b + j].x < least + 0.002:
						foot += v[b + j]
						feet += 1
				if feet == 2:
					c = foot * 0.5
			for j in 4:
				v[b + j] = c + (v[b + j] - c) * grow
			for j in 6:
				nix.append(ix[q + j])
		q += 6
	while q < ix.size():
		nix.append(ix[q])
		q += 1
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_INDEX] = nix
	return out


# The costly parts of the tree meshes, worked out once each and kept: the wood's lighter
# versions (the engine's mesh simplifier) and the thinned leaves. They are plain data, so
# the thread that builds a landscape makes them ahead (warm_for) and the main thread,
# which used to work them all out while the landscape was put in place (a third of a
# second on a slow computer), only hands them to the meshes.
static var _lods := {}     # "species|shape|far" -> _bark_lods of that mesh's wood
static var _thin := {}     # "species|shape|far|keep" -> thin_cards of that mesh's leaves


static func _lods_of(sp: String, shape: int, far: bool) -> Dictionary:
	var key := "%s|%d|%d" % [sp, shape, 1 if far else 0]
	_mutex.lock()
	var have: Variant = _lods.get(key)
	var data: Dictionary = (_data[sp].meshes as Array)[shape * 2 + (1 if far else 0)]
	_mutex.unlock()
	if have != null:
		return have
	var lods := _bark_lods(data.bark) if data.bark != null else {}
	_mutex.lock()
	_lods[key] = lods
	_mutex.unlock()
	return lods


static func _thin_of(sp: String, shape: int, far: bool, keep: float) -> Array:
	var key := "%s|%d|%d|%.2f" % [sp, shape, 1 if far else 0, keep]
	_mutex.lock()
	var have: Variant = _thin.get(key)
	var data: Dictionary = (_data[sp].meshes as Array)[shape * 2 + (1 if far else 0)]
	_mutex.unlock()
	if have != null:
		return have
	var thinned := thin_cards(data.leaf, keep)
	_mutex.lock()
	_thin[key] = thinned
	_mutex.unlock()
	return thinned


## Works out, on any thread, the parts of the meshes that the trees of this scatter will
## be shown with (see _lods_of). Call after prepare_for.
static func warm_for(scatter: Dictionary) -> void:
	for kind in ["conifer", "broadleaf"]:
		var seen := {}
		for key in scatter.get(kind, {}):
			var arr: PackedFloat32Array = scatter[kind][key]
			for i in range(0, arr.size(), 16):
				seen[int(arr[i + 14] + 0.5)] = true
		for vi in seen:
			if halt:
				return
			var sp := species_of(kind, vi)
			var shape := shape_of(vi)
			_mutex.lock()
			var ready := _data.has(sp)
			var leafy := ready and (_data[sp].meshes as Array)[shape * 2].leaf != null
			_mutex.unlock()
			if not ready:
				continue
			_lods_of(sp, shape, false)
			_lods_of(sp, shape, true)
			if leafy:
				_thin_of(sp, shape, false, 0.55)
				_thin_of(sp, shape, true, 0.6)
				_thin_of(sp, shape, true, 0.32)


## Lets go of the thinned leaves kept for the meshes (they are in the meshes now).
static func drop_parts() -> void:
	_mutex.lock()
	_thin.clear()
	_mutex.unlock()


## The undergrowth bush for a preset (the shrubs).
static func bush_for(preset: String) -> String:
	return "dry bush" if preset in ["desert_mesa", "canyon", "volcanic"] else "bush"


static func species_mesh(sp: String, shape := 0, far := false) -> ArrayMesh:
	var key := "%s|%d|%d" % [sp, shape, 1 if far else 0]
	if _meshes.has(key):
		return _meshes[key]
	var m := materials(sp)
	_mutex.lock()
	var data: Dictionary = (_data[sp].meshes as Array)[shape * 2 + (1 if far else 0)]
	_mutex.unlock()
	var am := ArrayMesh.new()
	# (stored compressed: positions and texture coordinates in 16 bits instead of 32,
	# normals and tangents in two 16-bit numbers. A tree is drawn up to six times a frame,
	# once for the picture and once into each shadow split it touches, and each time every
	# corner is read from video memory; this halves that reading. On a 30 m tree a 16-bit
	# position is within half a millimetre.)
	if data.bark != null:
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data.bark, [], _lods_of(sp, shape, far), Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		am.surface_set_material(am.get_surface_count() - 1, m[0])
	if data.leaf != null and m[1] != null:
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data.leaf, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		am.surface_set_material(am.get_surface_count() - 1, m[1])
	_meshes[key] = am
	return am


static var _trunk_shader: Shader = null


## A tree's shadow stand-in: its middle-distance mesh (leaves thinned to `keep`, 0: all of
## them) as ONE surface, trunk and leaves together, with the stand-in material. A tree
## was two draw calls in every shadow split it touched, one for the wood and one for the
## leaves; drawn into the shadows only, nothing of the wood's own material is needed. The
## same triangles as species_lite(sp, shape, true, keep), so the same shadow. Null where
## the kind has no leaves (it keeps its two-surface mesh).
static func species_shadow(sp: String, shape := 0, keep := 0.0) -> ArrayMesh:
	var key := "%s|%d|shadow|%.2f" % [sp, shape, keep]
	if _meshes.has(key):
		return _meshes[key]
	var m := materials(sp)
	_mutex.lock()
	var data: Dictionary = (_data[sp].meshes as Array)[shape * 2 + 1]
	_mutex.unlock()
	var am: ArrayMesh = null
	if data.bark != null and data.leaf != null and m.size() > 2 and m[2] != null:
		var bark: Array = data.bark
		var leaf: Array = _thin_of(sp, shape, true, keep) if keep > 0.0 else data.leaf
		var bv: PackedVector3Array = bark[Mesh.ARRAY_VERTEX]
		var lv: PackedVector3Array = leaf[Mesh.ARRAY_VERTEX]
		var nb := bv.size()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = bv + lv
		arrays[Mesh.ARRAY_NORMAL] = (bark[Mesh.ARRAY_NORMAL] as PackedVector3Array) + (leaf[Mesh.ARRAY_NORMAL] as PackedVector3Array)
		# (the wood: the foot of the picture's row, where nothing flutters or hangs; no
		# card's facing; green for "trunk")
		var uv := PackedVector2Array()
		uv.resize(nb)
		uv.fill(Vector2(0.0, 1.0))
		arrays[Mesh.ARRAY_TEX_UV] = uv + (leaf[Mesh.ARRAY_TEX_UV] as PackedVector2Array)
		var uv2 := PackedVector2Array()
		uv2.resize(nb)
		var luv2: PackedVector2Array = leaf[Mesh.ARRAY_TEX_UV2] if leaf[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		if luv2.size() != lv.size():
			luv2.resize(lv.size())
		arrays[Mesh.ARRAY_TEX_UV2] = uv2 + luv2
		var col := PackedColorArray()
		col.resize(nb)
		col.fill(Color(0.0, 1.0, 0.0, 1.0))
		var lcol: PackedColorArray = leaf[Mesh.ARRAY_COLOR] if leaf[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		if lcol.size() != lv.size():
			lcol.resize(lv.size())
			lcol.fill(Color(1.0, 0.0, 0.0, 1.0))
		arrays[Mesh.ARRAY_COLOR] = col + lcol
		var lix := (leaf[Mesh.ARRAY_INDEX] as PackedInt32Array).duplicate()
		for i in lix.size():
			lix[i] += nb
		# (the wood as in species_lite: its first lighter version, and the lighter ones
		# after it for the engine to switch to, each with the leaves added on, which have
		# no lighter versions)
		var lods := _lods_of(sp, shape, true)
		var sizes: Array = lods.keys()
		sizes.sort()
		var rest := {}
		var bix: PackedInt32Array = bark[Mesh.ARRAY_INDEX]
		if keep <= 0.0:
			# (unthinned: the wood whole, as in species_mesh)
			for k in sizes:
				rest[k] = (lods[k] as PackedInt32Array) + lix
		elif not sizes.is_empty():
			bix = lods[sizes[0]]
			for k in sizes.slice(1):
				rest[k] = (lods[k] as PackedInt32Array) + lix
		arrays[Mesh.ARRAY_INDEX] = bix + lix
		am = ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], rest, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		am.surface_set_material(0, m[2])
	_meshes[key] = am
	return am


## A tree's shadow stand-in by kind and variant (see species_shadow).
static func mesh_shadow(kind: String, variant: int, keep := 0.0) -> ArrayMesh:
	return species_shadow(species_of(kind, variant), shape_of(variant), keep)


## Lighter versions of a bark mesh (trunk, boughs and twigs) for Godot to draw instead
## when a block of trees is far enough that the difference is under a pixel: each about
## half the triangles of the one before. Godot picks one per block from its distance and
## the size of the picture, so at a lower render scale the lighter ones come in sooner,
## and the same goes for the passes that draw the shadows. Leaves get none: they are
## separate cards, which leave holes when simplified. (Returns {size: indices}, as
## add_surface_from_arrays takes it; the vertices are shared, so this costs only the
## extra index lists.)
static func _bark_lods(arrays: Array) -> Dictionary:
	var idx = arrays[Mesh.ARRAY_INDEX]
	if idx == null or (idx as PackedInt32Array).size() < 600:
		return {}
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# (no merging or splitting of normals: the vertices must stay as they are, since the
	# lighter versions index the same ones)
	im.generate_lods(0.0, 180.0, [])
	var lods := {}
	var verts := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	if (im.get_surface_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != verts:
		return {}
	for j in im.get_surface_lod_count(0):
		lods[im.get_surface_lod_size(0, j)] = im.get_surface_lod_indices(0, j)
	return lods


## A copy of a tree's mesh with its own materials in plain summer light, for taking
## billboard pictures without touching the trees in the scene.
static func capture_mesh(kind: String, variant: int) -> ArrayMesh:
	var src := mesh(kind, variant, false)
	var am := ArrayMesh.new()
	for i in src.get_surface_count():
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(i))
		var mat := (src.surface_get_material(i) as ShaderMaterial).duplicate() as ShaderMaterial
		for p in ["autumn", "winter", "snow", "wetness"]:
			mat.set_shader_parameter(p, 0.0)
		mat.set_shader_parameter("wind", 0.0)
		mat.set_shader_parameter("fade_start", 100000.0)
		mat.set_shader_parameter("fade_end", 100001.0)
		am.surface_set_material(i, mat)
	return am


## Every tree material made so far (for the season and weather).
static func all_materials() -> Array:
	var out := []
	for sp in _mats:
		for m in _mats[sp]:
			if m != null:
				out.append(m)
	return out


## Season and weather on every tree.
static func set_look(autumn: float, winter: float, snow: float, wetness: float, wind: float, spring: float = 0.0) -> void:
	_look = {"autumn": autumn, "winter": winter, "snow": snow, "wetness": wetness, "wind": wind, "spring": spring, "shade_boost": _shade}
	for sp in _mats:
		_apply_look(_mats[sp])


static var _shade := 0.0


## How much darker the inside and underside of crowns are made (0: as lit; High and Ultra
## with fast lighting use it to stand in for the sky's light that SDFGI shuts out).
static func set_shade(k: float) -> void:
	if is_equal_approx(k, _shade) and _look.has("shade_boost"):
		return
	_shade = k
	_look["shade_boost"] = k
	for sp in _mats:
		_apply_look(_mats[sp])


static func _apply_look(mats: Array) -> void:
	for m in mats:
		if m == null:
			continue
		for p in _look:
			(m as ShaderMaterial).set_shader_parameter(p, _look[p])


## The biome's colouring of all foliage and bark (a colour matrix each, identity = as
## painted), how strongly the glowing kinds glow, and how dark it is (0 day .. 1 night).
static var _biome := {"foliage_grade": Basis.IDENTITY, "bark_grade": Basis.IDENTITY, "glow_boost": 1.0, "night": 0.0}


static func set_biome(foliage: Basis, bark: Basis, glow: float) -> void:
	_biome.foliage_grade = foliage
	_biome.bark_grade = bark
	_biome.glow_boost = glow
	for sp in _mats:
		_apply_biome(sp, _mats[sp])


static func set_night(n: float) -> void:
	if absf(n - float(_biome.night)) < 0.01:
		return
	_biome.night = n
	for sp in _mats:
		for m in _mats[sp]:
			if m != null:
				(m as ShaderMaterial).set_shader_parameter("night", n)


static func _apply_biome(species: String, mats: Array) -> void:
	# the invented kinds keep their own colours
	var own: bool = species in FICTIONAL
	if mats[0] != null:
		(mats[0] as ShaderMaterial).set_shader_parameter("grade", Basis.IDENTITY if own else _biome.bark_grade)
	if mats.size() > 1 and mats[1] != null:
		(mats[1] as ShaderMaterial).set_shader_parameter("grade", Basis.IDENTITY if own else _biome.foliage_grade)
	for m in mats:
		if m != null:
			(m as ShaderMaterial).set_shader_parameter("glow_boost", _biome.glow_boost)
			(m as ShaderMaterial).set_shader_parameter("night", _biome.night)


## A colour matrix that turns hues by `hue` (turns, -0.5..0.5), scales saturation and
## multiplies by `tint`. Shaders apply it as `grade * colour`.
static func grade(hue: float, saturation: float, tint: Color) -> Basis:
	var a := hue * TAU
	var c := cos(a)
	var s := sin(a)
	# rotation about the grey axis, then saturation about luma, then the tint
	var k := (1.0 - c) / 3.0
	var q := s * 0.57735
	var rot := Basis(Vector3(c + k, k + q, k - q), Vector3(k - q, c + k, k + q), Vector3(k + q, k - q, c + k))
	var l := Vector3(0.299, 0.587, 0.114)
	var sat := Basis(Vector3(l.x + (1.0 - l.x) * saturation, l.x * (1.0 - saturation), l.x * (1.0 - saturation)),
		Vector3(l.y * (1.0 - saturation), l.y + (1.0 - l.y) * saturation, l.y * (1.0 - saturation)),
		Vector3(l.z * (1.0 - saturation), l.z * (1.0 - saturation), l.z + (1.0 - l.z) * saturation))
	var tn := Basis(Vector3(tint.r, 0, 0), Vector3(0, tint.g, 0), Vector3(0, 0, tint.b))
	return tn * sat * rot


## Trees dissolve between these distances (into their billboards).
static func set_fade(start: float, end: float) -> void:
	_fade = Vector2(start, end)
	for sp in _mats:
		for m in _mats[sp]:
			if m != null:
				(m as ShaderMaterial).set_shader_parameter("fade_start", start)
				(m as ShaderMaterial).set_shader_parameter("fade_end", end)


static var _fade := Vector2(100000.0, 100001.0)


## How many of each kind are painted or loaded (for the debug overlay).
static func stats() -> Dictionary:
	return {"species": _data.size(), "made": made, "cached": cached, "meshes": _meshes.size()}


static func clear_cache() -> void:
	_meshes.clear()
	_mats.clear()
	_mutex.lock()
	_data.clear()
	_lods.clear()
	_thin.clear()
	_mutex.unlock()


# ------------------------------------------------------------ which trees grow where
## Per preset: [[conifer species, weight], ...] and [[broadleaf species, weight], ...].
const MIX := {
	"temperate_forest": [[["scots pine", 0.45], ["spruce", 0.35], ["larch", 0.2]], [["oak", 0.42], ["birch", 0.25], ["maple", 0.33]]],
	"alpine_valley": [[["spruce", 0.45], ["fir", 0.3], ["larch", 0.15], ["scots pine", 0.1]], [["birch", 0.7], ["maple", 0.15], ["oak", 0.15]]],
	"lake_basin": [[["spruce", 0.4], ["scots pine", 0.35], ["larch", 0.25]], [["birch", 0.45], ["oak", 0.3], ["maple", 0.25]]],
	"coast": [[["umbrella pine", 0.6], ["scots pine", 0.4]], [["oak", 0.6], ["birch", 0.15], ["maple", 0.25]]],
	"desert_mesa": [[["dwarf pine", 0.75], ["umbrella pine", 0.25]], [["saguaro", 0.5], ["acacia", 0.3], ["dead tree", 0.2]]],
	"island_chain": [[["umbrella pine", 0.55], ["scots pine", 0.45]], [["oak", 0.55], ["maple", 0.2], ["birch", 0.25]]],
	"canyon": [[["dwarf pine", 0.5], ["scots pine", 0.3], ["umbrella pine", 0.2]], [["dead tree", 0.35], ["saguaro", 0.3], ["acacia", 0.35]]],
	"volcanic": [[["scots pine", 0.5], ["umbrella pine", 0.3], ["dwarf pine", 0.2]], [["dead tree", 0.55], ["birch", 0.45]]],
	"tundra": [[["spruce", 0.5], ["dwarf pine", 0.3], ["larch", 0.2]], [["birch", 0.7], ["dead tree", 0.3]]],
	"tropical": [[["umbrella pine", 1.0]], [["jungle tree", 0.4], ["kapok", 0.16], ["banana", 0.26], ["palm", 0.18]]],
	"swamp": [[["larch", 0.5], ["spruce", 0.5]], [["bald cypress", 0.42], ["willow", 0.33], ["birch", 0.15], ["dead tree", 0.1]]],
	"blank": [[["spruce", 0.5], ["scots pine", 0.5]], [["oak", 0.45], ["birch", 0.3], ["maple", 0.25]]],
}


static func _roll(list: Array, x: float) -> String:
	var tot := 0.0
	for e in list:
		tot += float(e[1])
	var acc := 0.0
	for e in list:
		acc += float(e[1]) / maxf(tot, 0.0001)
		if x < acc:
			return e[0]
	return list[-1][0] if not list.is_empty() else ""


## Picks the species of one tree. `chosen` = the trees you ticked (empty: the preset's
## mix); zone rules put willows and cypresses in wet ground, mangroves at tropical
## shores, stunted pines and larches near the tree line.
static func pick(rng: RandomNumberGenerator, conifer: bool, preset: String, zone: int, y: float, tree_line: float,
		near_water: bool, chosen: PackedStringArray) -> String:
	var roll := rng.randf()
	var mix: Array = MIX.get(preset, MIX.blank)
	var list: Array = mix[0] if conifer else mix[1]
	if not chosen.is_empty():
		list = []
		for sp in chosen:
			if SPECIES.has(sp) and (sp in CONIFERS) == conifer:
				list.append([sp, 1.0])
		if list.is_empty():
			# only kinds of the other sort were ticked: use those
			for sp in chosen:
				if SPECIES.has(sp):
					list.append([sp, 1.0])
		return _roll(list, roll) if not list.is_empty() else ("spruce" if conifer else "oak")
	var high := y > tree_line - 60.0
	if conifer:
		if high:
			list = [["dwarf pine", 0.45], ["larch", 0.3], [list[0][0], 0.25]]
		elif zone == VistaMasks.Z_SAND or zone == VistaMasks.Z_SCRUB:
			list = [["umbrella pine", 0.6], ["scots pine", 0.25], ["dwarf pine", 0.15]] if preset != "desert_mesa" and preset != "canyon" else list
		return _roll(list, roll)
	if preset == "tropical":
		if near_water or zone == VistaMasks.Z_WETLAND:
			list = [["mangrove", 0.7], ["palm", 0.15], ["banana", 0.15]]
		elif high:
			list = [["jungle tree", 0.7], ["kapok", 0.3]]
	elif zone == VistaMasks.Z_WETLAND:
		list = [["willow", 0.4], ["bald cypress", 0.35], ["birch", 0.25]]
	elif near_water and preset in ["temperate_forest", "lake_basin", "swamp", "blank"]:
		list = [["willow", 0.45], ["birch", 0.3], [list[0][0], 0.25]]
	elif high:
		list = [["birch", 0.75], ["dead tree", 0.25]]
	return _roll(list, roll)

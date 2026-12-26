@tool
class_name VistaScanProps
extends RefCounted
## Scanned logs, stumps, fallen branches and cliff faces (art/props and art/rocks, from
## Poly Haven, CC0). They stand in for the built pieces of the same kind, two or three
## different ones to a kind; each thing on the land picks one by its own random number,
## so it keeps its shape from one visit to the next.
##
## The logs, stumps and branches are drawn in their own photographs, the cliff faces in
## the land's rock with the photograph laid over it as light and dark: both by variants
## of rock.gdshader (SCAN_PHOTO, SCAN_DETAIL), so they take its moss, snow and rain and
## blend into the ground they stand on. Their materials copy the rock material's
## settings a few times a second (see sync).
##
## Delete art/props (or the cliff files in art/rocks) and the built pieces come back.

const DIR := "res://addons/vista/art/props/"
const ROCKS := "res://addons/vista/art/rocks/"
## kind → its variants, each [mesh file, photograph].
const KINDS := {
	"log": [["log_a", "dead_tree_trunk"], ["log_b", "dead_tree_trunk_02"]],
	"stump": [["stump_a", "tree_stump_01"], ["stump_b", "tree_stump_02"]],
	"branch": [["branch_a", "dry_branches_medium_01"], ["branch_b", "dry_branches_medium_01"]],
}
## A photograph's own settings: a tint (the first log's wood is near black as it was
## photographed; the stumps came with a mound of pale earth), and how high up it the
## ground's colour reaches (a stump's mound takes the colour of the ground it rises from).
const PHOTO := {
	"dead_tree_trunk": {"scan_tint": Vector3(1.7, 1.7, 1.7), "contact_height": 0.1},
	"dead_tree_trunk_02": {"contact_height": 0.1},
	"tree_stump_01": {"scan_tint": Vector3(0.8, 0.8, 0.8), "contact_height": 0.3},
	"tree_stump_02": {"scan_tint": Vector3(0.85, 0.85, 0.85), "contact_height": 0.3},
	"dry_branches_medium_01": {"contact_height": 0.03},
}
## The cliff faces: [mesh file, photograph, the photograph's brightness on average].
const CLIFFS := [["cliff_a", "rock_face_01", 0.125], ["cliff_b", "rock_face_02", 0.148], ["cliff_c", "drone_rock_01", 0.098]]

static var _meshes := {}
static var _shaders := {}


static func has(kind: String) -> bool:
	if not KINDS.has(kind):
		return false
	for v in KINDS[kind]:
		if not ResourceLoader.exists(DIR + String(v[0]) + ".glb") or not ResourceLoader.exists(DIR + String(v[1]) + "_albedo.jpg"):
			return false
	return true


static func has_cliffs() -> bool:
	for c in CLIFFS:
		if not ResourceLoader.exists(ROCKS + String(c[0]) + ".glb") or not ResourceLoader.exists(ROCKS + String(c[1]) + "_albedo.jpg"):
			return false
	return true


## The variants of a kind: [{mesh, mat}]. `made` holds the materials made so far for
## this landscape (photograph → material), `base` is its rock material.
static func variants(kind: String, base: ShaderMaterial, made: Dictionary) -> Array:
	var out := []
	for v in KINDS.get(kind, []):
		var mesh := _mesh(DIR + String(v[0]) + ".glb")
		if mesh == null:
			return []
		var photo := String(v[1])
		if not made.has(photo):
			var own: Dictionary = (PHOTO.get(photo, {}) as Dictionary).duplicate()
			own["scan_albedo"] = load(DIR + photo + "_albedo.jpg")
			own["scan_normal"] = load(DIR + photo + "_normal.jpg") if ResourceLoader.exists(DIR + photo + "_normal.jpg") else null
			if own["scan_normal"] == null:
				own["scan_relief"] = 0.0
			made[photo] = _material(base, "SCAN_PHOTO", own)
		out.append({"mesh": mesh, "mat": made[photo]})
	return out


## The scanned cliff faces: [{mesh, mat}], or nothing if the files are not there.
static func cliffs(base: ShaderMaterial, made: Dictionary) -> Array:
	var out := []
	if not has_cliffs():
		return out
	for c in CLIFFS:
		var mesh := _mesh(ROCKS + String(c[0]) + ".glb")
		if mesh == null:
			return []
		var photo := String(c[1])
		if not made.has(photo):
			var own := {"scan_albedo": load(ROCKS + photo + "_albedo.jpg"), "scan_mean": float(c[2])}
			own["scan_normal"] = load(ROCKS + photo + "_normal.jpg") if ResourceLoader.exists(ROCKS + photo + "_normal.jpg") else null
			if own["scan_normal"] == null:
				own["scan_relief"] = 0.0
			made[photo] = _material(base, "SCAN_DETAIL", own)
		out.append({"mesh": mesh, "mat": made[photo]})
	return out


## Which variant (of `count`) the thing with this random number takes.
static func pick(rnd: float, count: int) -> int:
	return clampi(int(fposmod(rnd * 37.7 + 0.31, 1.0) * count), 0, count - 1)


## Copies every setting of the rock material to the scans' materials (the settings that
## are a scan's own are put back after).
static func sync(made: Dictionary, base: ShaderMaterial) -> void:
	if made.is_empty() or base == null:
		return
	for photo in made:
		sync_one(made[photo], base, true)


## The same for one material.
static func sync_one(m: ShaderMaterial, base: ShaderMaterial, full: bool = true) -> void:
	if m == null or base == null:
		return
	follow(m, base, m.get_meta("own", {}), full)


## The names of a shader's settings (asked once: the list is long), and those of them
## seen to change while a game runs, by the shader they belong to: name -> the full pass
## at which it last changed.
static var _names := {}
static var _hot := {}
static var _pass := 0


## Brings a material that is a variant of `base`'s shader up to date with it. `own`: the
## settings that are the variant's own and are not copied. A full pass goes through every
## setting and sets those that differ; the ones it finds changed are remembered, and the
## passes in between (`full` false) look at those alone. So following a material costs a
## few comparisons a frame, not a few hundred, and a setting changed from anywhere is
## still picked up at the next full pass. What has stopped changing is forgotten again.
static func follow(m: ShaderMaterial, base: ShaderMaterial, own: Dictionary, full: bool) -> void:
	var sid := base.shader.get_instance_id()
	if not _names.has(sid):
		var list: Array[StringName] = []
		for u in base.shader.get_shader_uniform_list():
			list.append(StringName(u.name))
		_names[sid] = list
		_hot[sid] = {}
	var hot: Dictionary = _hot[sid]
	if not full:
		for name in hot:
			var want: Variant = base.get_shader_parameter(name)
			if m.get_shader_parameter(name) != want:
				m.set_shader_parameter(name, want)
				hot[name] = _pass
		return
	_pass += 1
	var learn: bool = m.get_meta("followed", false)
	for name in _names[sid]:
		var want: Variant = own[name] if own.has(name) else base.get_shader_parameter(name)
		if m.get_shader_parameter(name) != want:
			m.set_shader_parameter(name, want)
			if learn and not own.has(name):
				hot[name] = _pass
	for k in own:
		if m.get_shader_parameter(k) != own[k]:
			m.set_shader_parameter(k, own[k])
	m.set_meta("followed", true)
	for name in hot.keys():
		if _pass - int(hot[name]) > 400:
			hot.erase(name)


## A material that draws with a variant of `base`'s shader (the shader with `define`
## switched on) and follows its settings, but for `own`.
static func variant(base: ShaderMaterial, define: String, own: Dictionary) -> ShaderMaterial:
	return _material(base, define, own)


static func _material(base: ShaderMaterial, define: String, own: Dictionary) -> ShaderMaterial:
	if not _shaders.has(define):
		var code: String = base.shader.code
		var at := code.find("\n", code.find("render_mode"))
		var sh := Shader.new()
		sh.code = code.substr(0, at + 1) + "#define " + define + "\n" + code.substr(at + 1)
		_shaders[define] = sh
	var m := ShaderMaterial.new()
	m.shader = _shaders[define]
	m.set_meta("own", own)
	sync_one(m, base, true)
	return m


## A scan's mesh as it is in its file (already sized, seated and shaded: see
## art/README.md), with lighter versions of itself that the engine switches to with
## distance.
static func _mesh(path: String) -> ArrayMesh:
	if _meshes.has(path):
		return _meshes[path]
	var mesh: ArrayMesh = null
	var scene: PackedScene = null
	if ResourceLoader.exists(path):
		scene = ResourceLoader.load(path) as PackedScene
	if scene:
		var root := scene.instantiate()
		var src: Array = []
		var todo: Array = [root]
		while not todo.is_empty():
			var nd: Node = todo.pop_back()
			if nd is MeshInstance3D and (nd as MeshInstance3D).mesh and (nd as MeshInstance3D).mesh.get_surface_count() > 0:
				src = (nd as MeshInstance3D).mesh.surface_get_arrays(0)
				break
			todo.append_array(nd.get_children())
		root.free()
		if not src.is_empty() and src[Mesh.ARRAY_INDEX] != null and src[Mesh.ARRAY_NORMAL] != null and src[Mesh.ARRAY_TEX_UV] != null:
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = src[Mesh.ARRAY_VERTEX]
			arrays[Mesh.ARRAY_NORMAL] = src[Mesh.ARRAY_NORMAL]
			arrays[Mesh.ARRAY_TEX_UV] = src[Mesh.ARRAY_TEX_UV]
			var n := (src[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var col: PackedColorArray = src[Mesh.ARRAY_COLOR] if src[Mesh.ARRAY_COLOR] != null else PackedColorArray()
			if col.size() != n:
				col.resize(n)
				col.fill(Color(0.0, 1.0, 0.0, 1.0))
			arrays[Mesh.ARRAY_COLOR] = col
			arrays[Mesh.ARRAY_INDEX] = src[Mesh.ARRAY_INDEX]
			mesh = ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], VistaTrees._bark_lods(arrays))
	_meshes[path] = mesh
	return mesh

@tool
@icon("res://addons/vista/icon.svg")
class_name VistaGroundPad
extends Node3D
## Put one where a building or a set piece of your own stands on a Vista landscape
## (anywhere in the scene: under the landscape, or inside the building's own scene). Within
## `radius` the ground is levelled to this node's height, nothing grows, and it can be
## surfaced as a path is; over `blend` metres it goes back to the land as it was. The
## landscape reads its pads when it builds, and builds again when one is moved or changed.
## The ring in the editor shows the levelled part and the blend.

## The part that is levelled and cleared.
@export_range(1.0, 400.0, 0.5, "suffix:m") var radius := 12.0:
	set(v):
		radius = v
		_changed()
## The width of the slope back to the natural ground round it.
@export_range(0.0, 150.0, 0.5, "suffix:m") var blend := 8.0:
	set(v):
		blend = v
		_changed()
## Off: the pad is passed over (the ground is left as it is, plants grow), for a building
## that is out of the level for now.
@export var enabled := true:
	set(v):
		enabled = v
		_changed()
## Levels the ground to this node's height.
@export var flatten := true:
	set(v):
		flatten = v
		_changed()
## No trees, bushes, rocks, grass or small plants on the pad.
@export var clear_plants := true:
	set(v):
		clear_plants = v
		_changed()
## The pad's ground is surfaced as the landscape's footpaths are (the recipe's path look).
@export var pave := false:
	set(v):
		pave = v
		_changed()

const GROUP := "vista_ground_pad"

var _gizmo: MeshInstance3D
var _was := Transform3D()


func _enter_tree() -> void:
	add_to_group(GROUP)
	set_notify_transform(true)
	_was = global_transform if is_inside_tree() else Transform3D()
	_update_gizmo()
	_tell()


func _exit_tree() -> void:
	_tell.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
		if not global_transform.origin.is_equal_approx(_was.origin):
			_was = global_transform
			_tell()


func _changed() -> void:
	_update_gizmo()
	_tell()


## Asks the landscapes of this scene to read their pads again.
func _tell() -> void:
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	for land in tree.get_nodes_in_group("vista_landscape"):
		if land.has_method("pads_changed"):
			land.call("pads_changed")


## The pads of a scene tree that lie on `land`, in the landscape's own space, as plain
## numbers a worker thread can read: [Vector3 centre, radius, blend, flatten, clear, pave].
static func collect(land: Node3D) -> Array:
	var out := []
	if not land.is_inside_tree():
		return out
	var half: float = float(land.get("size")) * 0.5
	var inv := land.global_transform.affine_inverse()
	for nd in land.get_tree().get_nodes_in_group(GROUP):
		var pad := nd as VistaGroundPad
		if pad == null or not pad.enabled or not pad.is_inside_tree():
			continue
		var c: Vector3 = inv * pad.global_position
		var reach := pad.radius + pad.blend
		if absf(c.x) > half + reach or absf(c.z) > half + reach:
			continue
		out.append([c, pad.radius, pad.blend, pad.flatten, pad.clear_plants, pad.pave])
	# (in a fixed order, so that the same pads always make the same land)
	out.sort_custom(func(a: Array, b: Array) -> bool:
		var pa: Vector3 = a[0]
		var pb: Vector3 = b[0]
		return pa.x < pb.x if pa.x != pb.x else pa.z < pb.z)
	return out


## Levels the heights (n x n over a map `size` metres wide) under the pads that flatten.
static func level(h: PackedFloat32Array, n: int, size: float, pads: Array) -> void:
	var sp := size / float(n - 1)
	for pd in pads:
		if not bool(pd[3]):
			continue
		var c: Vector3 = pd[0]
		var r: float = pd[1]
		var b: float = pd[2]
		var i0 := maxi(floori((c.x - r - b + size * 0.5) / sp), 0)
		var i1 := mini(ceili((c.x + r + b + size * 0.5) / sp), n - 1)
		var j0 := maxi(floori((c.z - r - b + size * 0.5) / sp), 0)
		var j1 := mini(ceili((c.z + r + b + size * 0.5) / sp), n - 1)
		for j in range(j0, j1 + 1):
			var dz := j * sp - size * 0.5 - c.z
			for i in range(i0, i1 + 1):
				var dx := i * sp - size * 0.5 - c.x
				var d := sqrt(dx * dx + dz * dz)
				if d >= r + b:
					continue
				var k := 1.0 - smoothstep(r, r + b, d) if b > 0.001 else 1.0
				h[j * n + i] = lerpf(h[j * n + i], c.y, k)


## Marks the pads that are paved in the landscape's map of distances to its footpaths
## (n x n, metres), so that they are surfaced, and kept clear, as a path is.
static func surface(path_dist: PackedFloat32Array, n: int, size: float, pads: Array, path_half: float) -> void:
	var sp := size / float(n - 1)
	for pd in pads:
		if not bool(pd[5]):
			continue
		var c: Vector3 = pd[0]
		var r: float = pd[1]
		var reach := r + path_half + sp
		var i0 := maxi(floori((c.x - reach + size * 0.5) / sp), 0)
		var i1 := mini(ceili((c.x + reach + size * 0.5) / sp), n - 1)
		var j0 := maxi(floori((c.z - reach + size * 0.5) / sp), 0)
		var j1 := mini(ceili((c.z + reach + size * 0.5) / sp), n - 1)
		for j in range(j0, j1 + 1):
			var dz := j * sp - size * 0.5 - c.z
			for i in range(i0, i1 + 1):
				var dx := i * sp - size * 0.5 - c.x
				# (a path's surface reaches path_half from its line: the pad's ends at its radius)
				var d := maxf(sqrt(dx * dx + dz * dz) - (r - path_half), 0.0)
				var k := j * n + i
				if d < path_dist[k]:
					path_dist[k] = d


## Whether a point lies on a pad that is kept clear (to halfway down its blend).
static func clears(pads: Array, x: float, z: float) -> bool:
	for pd in pads:
		if not bool(pd[4]):
			continue
		var c: Vector3 = pd[0]
		var lim: float = float(pd[1]) + float(pd[2]) * 0.5
		var dx := x - c.x
		var dz := z - c.z
		if dx * dx + dz * dz < lim * lim:
			return true
	return false


# A flat ring over the levelled part and a fainter one over the blend (editor only, never saved).
func _update_gizmo() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _gizmo == null:
		_gizmo = MeshInstance3D.new()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.no_depth_test = true
		_gizmo.material_override = m
		_gizmo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_gizmo, false, Node.INTERNAL_MODE_BACK)
	var tm := TorusMesh.new()
	tm.inner_radius = radius
	tm.outer_radius = radius + maxf(blend, 0.3)
	tm.rings = 64
	tm.ring_segments = 3
	_gizmo.mesh = tm
	_gizmo.scale = Vector3(1, 0.02, 1)
	(_gizmo.material_override as StandardMaterial3D).albedo_color = Color(0.35, 0.95, 1.0, 0.35) if enabled else Color(0.6, 0.6, 0.6, 0.15)

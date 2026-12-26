class_name VistaTrails
extends Node3D
## Trampled grass, worn ground and footprints behind whoever walks the map, plus the dug-soil
## marks left by digging. Call track(node) for every character that should leave a trail.

const RES := 1024
const MAX_PRINTS := 180

var map_size := 512.0
var image: Image
var texture: ImageTexture
## Callable(x, z) -> ground height in landscape space.
var height_fn: Callable
## Callable(local_position: Vector3) -> 0..1, how well the ground takes a footprint.
var softness_fn: Callable
## The landscape (or baked root) whose space positions are measured in.
var land: Node3D

var _dirty := false
var _timer := 0.0
var _fade_timer := 0.0
var _trackers := {}
var _prints: Array[Decal] = []
var _print_age: Array[float] = []
var _print_alpha: Array[float] = []
var _next := 0
var _foot_tex: ImageTexture


func setup(size_m: float, materials: Array) -> void:
	map_size = size_m
	image = Image.create_empty(RES, RES, false, Image.FORMAT_RG8)
	texture = ImageTexture.create_from_image(image)
	for m in materials:
		if m:
			m.set_shader_parameter("trample", texture)
	_foot_tex = ImageTexture.create_from_image(VistaMeshes.footprint_image())


func track(node: Node3D) -> void:
	_trackers[node] = {"last": Vector3.INF, "dist": 0.0, "left": false}


## Adds to the trample (channel 0) or dug soil (channel 1) map around a landscape-space point.
func stamp(local_pos: Vector3, radius: float, amount: float, channel: int) -> void:
	if image == null:
		return
	var px := (local_pos.x + map_size * 0.5) / map_size * RES
	var pz := (local_pos.z + map_size * 0.5) / map_size * RES
	var rp := maxf(radius / map_size * RES, 0.8)
	for j in range(int(pz - rp) - 1, int(pz + rp) + 2):
		if j < 0 or j >= RES:
			continue
		for i in range(int(px - rp) - 1, int(px + rp) + 2):
			if i < 0 or i >= RES:
				continue
			var d := Vector2(i + 0.5 - px, j + 0.5 - pz).length() / rp
			if d >= 1.0:
				continue
			var c := image.get_pixel(i, j)
			var add := amount * (1.0 - d * d)
			if channel == 0:
				c.r = minf(c.r + add, 1.0)
			else:
				c.g = minf(c.g + add, 1.0)
			image.set_pixel(i, j, c)
	_dirty = true


func _physics_process(_delta: float) -> void:
	if land == null or not is_instance_valid(land):
		return
	var inv := land.global_transform.affine_inverse()
	for node in _trackers.keys():
		if not is_instance_valid(node):
			_trackers.erase(node)
			continue
		var t: Dictionary = _trackers[node]
		var lp: Vector3 = inv * (node as Node3D).global_position
		var last: Vector3 = t.last
		if last != Vector3.INF:
			var step := Vector2(lp.x - last.x, lp.z - last.z)
			var moved := step.length()
			var grounded := not (node is CharacterBody3D) or (node as CharacterBody3D).is_on_floor()
			if moved > 0.002 and moved < 4.0 and grounded:
				stamp(lp, 0.5, clampf(moved * 0.25, 0.0, 0.15), 0)
				t.dist += moved
				if t.dist > 0.72:
					t.dist = 0.0
					t.left = not t.left
					_place_print(lp, Vector3(step.x, 0, step.y).normalized(), t.left)
		t.last = lp


func _place_print(lp: Vector3, fwd: Vector3, left: bool) -> void:
	var soft := 0.3
	if softness_fn.is_valid():
		soft = softness_fn.call(lp)
	if soft < 0.12:
		return
	var d: Decal
	if _prints.size() < MAX_PRINTS:
		d = Decal.new()
		d.texture_albedo = _foot_tex
		d.size = Vector3(0.13, 0.6, 0.29)
		d.upper_fade = 0.2
		d.lower_fade = 0.2
		d.cull_mask = 1
		add_child(d)
		_prints.append(d)
		_print_age.append(0.0)
		_print_alpha.append(0.0)
	d = _prints[_next]
	var side := fwd.cross(Vector3.UP).normalized() * (0.1 if left else -0.1)
	var p := lp + side
	if height_fn.is_valid():
		p.y = height_fn.call(p.x, p.z)
	d.position = p + Vector3(0, 0.05, 0)
	d.basis = Basis(Vector3.UP, atan2(fwd.x, fwd.z))
	var a := clampf(soft, 0.0, 1.0) * 0.7
	d.modulate = Color(0.45, 0.42, 0.4, a)
	_print_age[_next] = 0.0
	_print_alpha[_next] = a
	_next = (_next + 1) % MAX_PRINTS


func _process(delta: float) -> void:
	_timer += delta
	if _dirty and _timer > 0.12 and texture:
		texture.update(image)
		_dirty = false
		_timer = 0.0
	# footprints fade over a couple of minutes
	_fade_timer += delta
	if _fade_timer > 1.0:
		for i in _prints.size():
			_print_age[i] += _fade_timer
			var f := 1.0 - smoothstep(60.0, 150.0, _print_age[i])
			_prints[i].modulate.a = _print_alpha[i] * f
		_fade_timer = 0.0

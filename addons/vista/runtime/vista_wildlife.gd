class_name VistaWildlife
extends Node3D
## Birds wheeling overhead, butterflies over meadows, fish in the water and fireflies at dusk
## near the camera; leaves coming down in a wood and seed-fluff adrift over a meadow.
## Lives in the space of `source` (landscape or baked root), which provides height_at(x, z),
## water_surface_at(x, z) and ambience_sample(local_pos).

var source: Node3D
var atmosphere: Node
var amount := 1.0
var map_size := 512.0

var _birds: MultiMeshInstance3D
var _flies: MultiMeshInstance3D
var _fish: MultiMeshInstance3D
var _glow: MultiMeshInstance3D
var _leaves: GPUParticles3D
var _fluff: GPUParticles3D
var _leaf_mat: StandardMaterial3D
var _air_t := 0.0
var _glow_state := []
var _flocks := []
var _fly_state := []
var _fish_state := []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_birds = _mm("bird", 0, int(30 * amount))
	_flies = _mm("butterfly", 1, int(24 * amount))
	_fish = _mm("fish", 2, int(12 * amount))
	_glow = _fireflies(int(40 * amount))
	if amount > 0.01:
		_leaves = _falling(true)
		_fluff = _falling(false)
	for f in 3:
		_flocks.append({"center": Vector2(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.3, 0.3)) * map_size,
			"vel": Vector2.from_angle(_rng.randf() * TAU) * 4.0, "alt": _rng.randf_range(35.0, 70.0), "radius": _rng.randf_range(12.0, 25.0)})
	for i in _flies.multimesh.instance_count:
		_fly_state.append({"anchor": Vector3.INF, "pos": Vector3.ZERO, "vel": Vector3.ZERO})
	for i in _fish.multimesh.instance_count:
		_fish_state.append({"anchor": Vector3.INF, "phase": _rng.randf() * TAU, "r": _rng.randf_range(0.8, 2.5), "speed": _rng.randf_range(0.3, 0.7)})


func _mm(mesh_name: String, kind: int, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = VistaMeshes.get_mesh(mesh_name)
	mm.instance_count = maxi(count, 0)
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -1000, 0)))
		mm.set_instance_custom_data(i, Color(_rng.randf(), _rng.randf(), 0, 0))
	var m := ShaderMaterial.new()
	m.shader = load("res://addons/vista/shaders/wildlife.gdshader")
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("flap_speed", [5.5, 6.0, 7.0][kind])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# (moving things have no place in the global light's volumes, and with a box this
	# size they were drawn into every piece of them)
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 2000, 10000))
	add_child(mmi)
	return mmi


func _process(delta: float) -> void:
	if source == null or not is_instance_valid(source):
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_t += delta
	var night := 0.0
	var rain := 0.0
	var winter := false
	var autumn := false
	if atmosphere:
		night = atmosphere.night_amount()
		rain = atmosphere.rain_amount()
		winter = atmosphere._cur.winter > 0.5
		autumn = atmosphere._cur.autumn > 0.5
	var cp := source.global_transform.affine_inverse() * cam.global_position
	_frame += 1
	# (the birds are tens of metres up: above 100 frames a second they are moved every
	# other frame, which is still 50 times a second or more)
	_bird_dt += delta
	if delta > 0.01 or _frame & 1 == 0:
		_update_birds(_bird_dt, night, rain)
		_bird_dt = 0.0
	_seeks = 0
	_update_glow(delta, cp, night < 0.6 or rain > 0.1 or winter)
	_seeks = 0
	_update_flies(delta, cp, night > 0.3 or rain > 0.1 or winter or autumn)
	_seeks = 0
	_update_fish(delta, cp)
	_update_air(delta, cam, cp, night, rain, winter, autumn)


const PARKED := Transform3D(Basis(Vector3(0.001, 0, 0), Vector3(0, 0.001, 0), Vector3(0, 0, 0.001)), Vector3(0, -1000, 0))
## Looking for a place to be (a meadow, deep enough water) reads the land's maps, which
## costs far more than moving a creature. A creature that finds none waits before it looks
## again, and only this many of a kind look in one frame: in a wood, every butterfly used
## to look every frame.
const SEEKS_A_FRAME := 2
var _seeks := 0
var _frame := 0
var _birds_shown := -1
var _flies_parked := false
var _glow_parked := false


## How wooded (x) and how grassy (y) it is at a spot. A source that has cover_sample is
## asked that (the landscape: it leaves out the search for rivers and shores that
## ambience_sample also makes); any other is asked ambience_sample, as before.
func _cover(p: Vector3) -> Vector2:
	if _has_cover < 0:
		_has_cover = 1 if source.has_method("cover_sample") else 0
	if _has_cover == 1:
		return source.cover_sample(p)
	var smp: Dictionary = source.ambience_sample(p)
	return Vector2(float(smp.get("forest", 0.0)), float(smp.get("meadow", 0.0)))


var _has_cover := -1
var _bird_dt := 0.0


func _update_birds(delta: float, night: float, rain: float) -> void:
	var mm := _birds.multimesh
	var visible_n := int(mm.instance_count * (1.0 - night) * (1.0 - rain * 0.8))
	var per := maxi(mm.instance_count / maxi(_flocks.size(), 1), 1)
	for f in _flocks.size():
		var fl: Dictionary = _flocks[f]
		var c: Vector2 = fl.center
		var v: Vector2 = fl.vel
		v = v.rotated(sin(_t * 0.1 + f) * delta * 0.3)
		c += v * delta
		if c.length() > map_size * 0.45:
			v = v.lerp(-c.normalized() * 4.0, delta)
		fl.center = c
		fl.vel = v
		# (the ground under the flock: once for the flock, not once for each bird)
		fl["ground"] = source.height_at(c.x, c.y)
	# (the birds that are not out are put away once, not every frame)
	if visible_n != _birds_shown:
		for i in range(visible_n, mm.instance_count):
			mm.set_instance_transform(i, PARKED)
		_birds_shown = visible_n
	for i in visible_n:
		var f: int = mini(i / per, _flocks.size() - 1)
		var fl: Dictionary = _flocks[f]
		var k := float(i % per)
		var ang := _t * (0.35 + k * 0.01) + k * 0.7
		var rr: float = fl.radius * (0.6 + 0.4 * sin(k * 1.3))
		var c: Vector2 = fl.center
		var x := c.x + cos(ang) * rr
		var z := c.y + sin(ang) * rr
		var y: float = fl.ground + fl.alt + sin(_t * 0.5 + k) * 3.0
		var dir := Vector3(-sin(ang), 0, cos(ang))
		var basis := Basis.looking_at(-dir, Vector3.UP).scaled(Vector3.ONE * 1.6)
		basis = basis * Basis(Vector3.FORWARD, sin(ang * 2.0) * 0.25)
		mm.set_instance_transform(i, Transform3D(basis, Vector3(x, y, z)))


func _update_flies(delta: float, cp: Vector3, hidden: bool) -> void:
	var mm := _flies.multimesh
	if hidden:
		if not _flies_parked:
			_flies_parked = true
			for i in mm.instance_count:
				mm.set_instance_transform(i, PARKED)
				_fly_state[i].anchor = Vector3.INF
		return
	_flies_parked = false
	for i in mm.instance_count:
		var st: Dictionary = _fly_state[i]
		var anchor: Vector3 = st.anchor
		if anchor == Vector3.INF or Vector2(anchor.x - cp.x, anchor.z - cp.z).length() > 40.0:
			if anchor != Vector3.INF:
				mm.set_instance_transform(i, PARKED)
				st.anchor = Vector3.INF
			st.wait = float(st.get("wait", 0.0)) - delta
			if st.wait > 0.0 or _seeks >= SEEKS_A_FRAME:
				continue
			_seeks += 1
			# find a meadow spot near the camera
			var ang := _rng.randf() * TAU
			var dist := _rng.randf_range(4.0, 30.0)
			var p := Vector3(cp.x + cos(ang) * dist, 0, cp.z + sin(ang) * dist)
			if _cover(p).y < 0.4:
				st.wait = _rng.randf_range(0.5, 1.2)
				continue
			p.y = source.height_at(p.x, p.z) + 0.6
			st.anchor = p
			st.pos = p
			st.gy = p.y - 0.6
			anchor = p
		var pos: Vector3 = st.pos
		var vel: Vector3 = st.vel
		vel += Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.6, 0.6), _rng.randf_range(-1, 1)) * delta * 6.0
		vel += (anchor - pos) * delta * 0.6
		vel = vel.limit_length(1.4)
		pos += vel * delta
		# (the ground under a butterfly is read every fourth frame: it moves a few
		# centimetres in between)
		if (i + _frame) & 3 == 0:
			st.gy = source.height_at(pos.x, pos.z)
		var gy: float = st.gy
		pos.y = clampf(pos.y, gy + 0.25, gy + 1.8)
		st.pos = pos
		st.vel = vel
		var b := Basis.looking_at(-Vector3(vel.x, 0, vel.z).normalized() if Vector2(vel.x, vel.z).length() > 0.01 else Vector3.FORWARD, Vector3.UP)
		mm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * 1.2), pos))


func _update_fish(delta: float, cp: Vector3) -> void:
	var mm := _fish.multimesh
	for i in mm.instance_count:
		var st: Dictionary = _fish_state[i]
		var anchor: Vector3 = st.anchor
		if anchor == Vector3.INF or Vector2(anchor.x - cp.x, anchor.z - cp.z).length() > 35.0:
			if anchor != Vector3.INF:
				mm.set_instance_transform(i, PARKED)
				st.anchor = Vector3.INF
			st.wait = float(st.get("wait", 0.0)) - delta
			if st.wait > 0.0 or _seeks >= SEEKS_A_FRAME:
				continue
			_seeks += 1
			var ang := _rng.randf() * TAU
			var dist := _rng.randf_range(3.0, 25.0)
			var x := cp.x + cos(ang) * dist
			var z := cp.z + sin(ang) * dist
			var ws: float = source.water_surface_at(x, z)
			var gy: float = source.height_at(x, z) if ws != -INF else 0.0
			if ws == -INF or ws - gy < 0.9:
				st.wait = _rng.randf_range(0.5, 1.2)
				continue
			st.anchor = Vector3(x, ws - _rng.randf_range(0.35, minf(1.2, (ws - gy) * 0.6)), z)
			anchor = st.anchor
		st.phase += delta * st.speed
		var a: float = st.phase
		var r: float = st.r
		var pos := anchor + Vector3(cos(a) * r, sin(a * 0.7) * 0.1, sin(a) * r)
		var dir := Vector3(-sin(a), 0, cos(a))
		mm.set_instance_transform(i, Transform3D(Basis.looking_at(-dir, Vector3.UP).scaled(Vector3.ONE * 1.3), pos))



# ------------------------------------------------------------------ fireflies on summer nights
func _fireflies(count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.09)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _dot_texture()
	q.material = m
	mm.mesh = q
	mm.instance_count = maxi(count, 0)
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(0, -1000, 0)))
		mm.set_instance_color(i, Color(0, 0, 0, 0))
		_glow_state.append({"anchor": Vector3.INF, "pos": Vector3.ZERO, "phase": _rng.randf() * TAU, "rate": _rng.randf_range(0.5, 1.4)})
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 2000, 10000))
	add_child(mmi)
	return mmi


static func _dot_texture() -> Texture2D:
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var d := Vector2(x - 7.5, y - 7.5).length() / 7.5
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)


func _update_glow(delta: float, cp: Vector3, hidden: bool) -> void:
	var mm := _glow.multimesh
	if hidden:
		if not _glow_parked:
			_glow_parked = true
			for i in mm.instance_count:
				var hs: Dictionary = _glow_state[i]
				if hs.anchor != Vector3.INF:
					hs.anchor = Vector3.INF
					mm.set_instance_color(i, Color(0, 0, 0, 0))
		return
	_glow_parked = false
	for i in mm.instance_count:
		var st: Dictionary = _glow_state[i]
		var anchor: Vector3 = st.anchor
		if anchor == Vector3.INF or Vector2(anchor.x - cp.x, anchor.z - cp.z).length() > 30.0:
			if anchor != Vector3.INF:
				mm.set_instance_color(i, Color(0, 0, 0, 0))
				st.anchor = Vector3.INF
			st.wait = float(st.get("wait", 0.0)) - delta
			if st.wait > 0.0 or _seeks >= SEEKS_A_FRAME:
				continue
			_seeks += 1
			var ang := _rng.randf() * TAU
			var dist := _rng.randf_range(3.0, 25.0)
			var p := Vector3(cp.x + cos(ang) * dist, 0, cp.z + sin(ang) * dist)
			var cov := _cover(p)
			if cov.x + cov.y < 0.35 or source.water_surface_at(p.x, p.z) > -INF:
				st.wait = _rng.randf_range(0.4, 1.0)
				continue
			p.y = source.height_at(p.x, p.z) + _rng.randf_range(0.4, 1.6)
			st.anchor = p
			st.pos = p
			anchor = p
		st.phase += delta * st.rate
		var pos: Vector3 = anchor + Vector3(sin(st.phase * 0.7) * 1.2, sin(st.phase * 1.3) * 0.3, cos(st.phase * 0.5) * 1.2)
		var blink := pow(maxf(sin(st.phase * 2.2), 0.0), 6.0)
		mm.set_instance_transform(i, Transform3D(Basis(), pos))
		mm.set_instance_color(i, Color(0.75, 1.0, 0.35) * (0.2 + blink * 2.5))


## Things adrift in the air round the camera: leaves coming down (is_leaves) or seed-fluff.
func _falling(is_leaves: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "FallingLeaves" if is_leaves else "SeedFluff"
	p.amount = maxi(int((70 if is_leaves else 160) * clampf(amount, 0.1, 2.0)), 4)
	p.lifetime = 9.0 if is_leaves else 16.0
	p.preprocess = p.lifetime
	p.local_coords = false
	p.emitting = false
	p.amount_ratio = 0.0
	p.visibility_aabb = AABB(Vector3(-45, -30, -45), Vector3(90, 60, 90))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(26, 3, 26) if is_leaves else Vector3(30, 5, 30)
	pm.direction = Vector3(0.4, -1, 0.15) if is_leaves else Vector3(1, 0.1, 0.35)
	pm.spread = 25.0 if is_leaves else 60.0
	pm.initial_velocity_min = 0.4 if is_leaves else 0.1
	pm.initial_velocity_max = 1.1 if is_leaves else 0.5
	pm.gravity = Vector3(0.25, -0.75, 0.1) if is_leaves else Vector3(0.12, 0.0, 0.04)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.3 if is_leaves else 0.5
	pm.turbulence_noise_scale = 4.0
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -160.0 if is_leaves else -20.0
	pm.angular_velocity_max = 160.0 if is_leaves else 20.0
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	var fade := Curve.new()
	fade.add_point(Vector2(0, 0))
	fade.add_point(Vector2(0.1, 1))
	fade.add_point(Vector2(0.85, 1))
	fade.add_point(Vector2(1, 0))
	var ct := CurveTexture.new()
	ct.curve = fade
	pm.scale_curve = ct
	if is_leaves:
		# every leaf its own brown, between the two ends of this ramp
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		g.colors = PackedColorArray([Color(0.75, 0.75, 0.75), Color(1, 1, 1), Color(1.2, 1.05, 0.8)])
		var gt := GradientTexture1D.new()
		gt.gradient = g
		pm.color_initial_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.085) if is_leaves else Vector2(0.03, 0.03)
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	if is_leaves:
		# a real little leaf turning in the light: lit by the sun, cut to a leaf's outline
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.albedo_texture = _leaf_texture()
		m.roughness = 0.8
		m.backlight_enabled = true
		m.backlight = Color(0.5, 0.4, 0.15)
		m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
		_leaf_mat = m
	else:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = _dot_texture()
		m.albedo_color = Color(1.0, 0.98, 0.9, 0.7)
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
	q.material = m
	p.draw_pass_1 = q
	if is_leaves:
		# leaves tumble: their own turning about a tilted axis, not always facing the camera
		pm.particle_flag_rotate_y = true
	add_child(p)
	return p


static func _leaf_texture() -> Texture2D:
	var img := Image.create_empty(32, 48, true, Image.FORMAT_RGBA8)
	for y in 48:
		for x in 32:
			var u := (x - 15.5) / 15.5
			var v := y / 47.0
			# a pointed oval with a midrib
			var half := sin(PI * clampf(v * 0.96 + 0.02, 0.0, 1.0)) * (0.95 - v * 0.25)
			var inside := absf(u) < half
			var rib := 1.0 - 0.25 * (1.0 - smoothstep(0.0, 0.12, absf(u)))
			img.set_pixel(x, y, Color(rib, rib, rib, 1.0 if inside else 0.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _update_air(delta: float, cam: Camera3D, cp: Vector3, night: float, rain: float, winter: bool, autumn: bool) -> void:
	if _leaves == null:
		return
	# the emitters ride above and ahead of the camera
	var ahead := -cam.global_basis.z
	ahead.y = 0.0
	_leaves.global_position = cam.global_position + ahead * 8.0 + Vector3(0, 9.0, 0)
	_fluff.global_position = cam.global_position + ahead * 10.0 + Vector3(0, 2.5, 0)
	_air_t -= delta
	if _air_t > 0.0:
		return
	_air_t = 0.7
	var cov := _cover(cp)
	var forest := cov.x
	var meadow := cov.y
	var airless := false
	if atmosphere and "settings" in atmosphere:
		airless = bool(atmosphere.settings.get("airless", false))
	# leaves: a few all year under trees, a steady fall in autumn, none from bare winter boughs
	var fall := smoothstep(0.25, 0.7, forest) * (1.0 if autumn else 0.22) * (0.0 if winter or airless else 1.0)
	_leaves.amount_ratio = clampf(fall, 0.0, 1.0)
	_leaves.emitting = fall > 0.02
	if _leaf_mat:
		_leaf_mat.albedo_color = Color(0.7, 0.36, 0.1) if autumn else Color(0.42, 0.4, 0.14)
	# seed-fluff and pollen: over grass on a dry day in the growing months
	var drift := smoothstep(0.3, 0.7, meadow) * (1.0 - night) * (0.0 if rain > 0.1 or winter or airless else 1.0) * (0.5 if autumn else 1.0)
	_fluff.amount_ratio = clampf(drift, 0.0, 1.0)
	_fluff.emitting = drift > 0.02

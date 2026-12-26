extends SceneTree
## Checks the native library where it was built: that it loads in this Godot, and that a
## handful of its kernels give the GDScript's numbers to the last bit on a small made-up
## map. Run it from any project that holds the addon (after one `--import`, so that the
## addon's classes are known):
##
##   godot --headless --path <project> -s addons/vista/native/check.gd
##
## It ends with exit code 0 when everything is the same and 1 otherwise, so a build
## machine can tell. The demo project's tests/native.gd compares every kernel on whole
## landscapes; this one needs nothing but the addon.

const N := 129
const SIZE := 256.0


func _initialize() -> void:
	var nat := VistaFast.native()
	print("check: Godot ", Engine.get_version_info().string, ", library version ", VistaFast.version, ", loaded ", nat != null)
	if nat == null:
		print("check: the library is not in use here: ", VistaFast.status)
		quit(1)
		return
	var bad := 0
	# a small land of hills
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var land := PackedFloat32Array()
	land.resize(N * N)
	for j in N:
		for i in N:
			land[j * N + i] = noise.get_noise_2d(i * 2.0, j * 2.0) * 30.0 + 12.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3

	# erosion
	var ea := land.duplicate()
	var eb := land.duplicate()
	VistaHeightfield._erode(ea, N, 7, 0.6, 0, Callable())
	VistaFast.enabled = false
	VistaHeightfield._erode(eb, N, 7, 0.6, 0, Callable())
	VistaFast.enabled = true
	bad += _report("erosion", ea.to_byte_array() == eb.to_byte_array() and ea.to_byte_array() != land.to_byte_array())

	# distance field and blur
	var seeds := PackedByteArray()
	seeds.resize(N * N)
	for k in 40:
		seeds[rng.randi_range(0, N * N - 1)] = 1
	var da := VistaMasks.distance_field(seeds, N, 2.0)
	var ba := VistaMasks.blur(land, N, 5)
	VistaFast.enabled = false
	var db := VistaMasks.distance_field(seeds, N, 2.0)
	var bb := VistaMasks.blur(land, N, 5)
	VistaFast.enabled = true
	bad += _report("distance field", da.to_byte_array() == db.to_byte_array())
	bad += _report("blur", ba.to_byte_array() == bb.to_byte_array())

	# rays against the ground
	var rays_same := true
	var hits := 0
	for k in 300:
		var from := Vector3(rng.randf_range(-120.0, 120.0), rng.randf_range(20.0, 90.0), rng.randf_range(-120.0, 120.0))
		var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.7, 0.1), rng.randf_range(-1.0, 1.0)).normalized()
		var ra: Variant = VistaHeightfield.raycast(land, N, SIZE, from, dir, 500.0)
		VistaFast.enabled = false
		var rb: Variant = VistaHeightfield.raycast(land, N, SIZE, from, dir, 500.0)
		VistaFast.enabled = true
		rays_same = rays_same and ra == rb
		if rb != null:
			hits += 1
	bad += _report("rays (%d of 300 hit the ground)" % hits, rays_same and hits > 0)

	# the editor's brushes
	var brushes_same := true
	for mode in [VistaHeightfield.BRUSH_RAISE, VistaHeightfield.BRUSH_LOWER, VistaHeightfield.BRUSH_SMOOTH, VistaHeightfield.BRUSH_FLATTEN,
			VistaHeightfield.BRUSH_ROUGHEN, VistaHeightfield.BRUSH_TERRACE, VistaHeightfield.BRUSH_NOISE, VistaHeightfield.BRUSH_MOUNTAIN,
			VistaHeightfield.BRUSH_RIDGE, VistaHeightfield.BRUSH_VALLEY]:
		for fall in 4:
			var sa := PackedFloat32Array()
			sa.resize(N * N)
			var sb := sa.duplicate()
			var ha := land.duplicate()
			var hb := land.duplicate()
			for dab in 4:
				var at := Vector2(rng.randf_range(-130.0, 130.0), rng.randf_range(-130.0, 130.0))
				var radius := rng.randf_range(3.0, 40.0)
				var strength := rng.randf_range(0.3, 3.0)
				var square := dab % 2 == 1
				VistaHeightfield.brush(sa, ha, N, SIZE, mode, at, radius, strength, 14.0, 2.5, 0.016, fall, square)
				VistaFast.enabled = false
				VistaHeightfield.brush(sb, hb, N, SIZE, mode, at, radius, strength, 14.0, 2.5, 0.016, fall, square)
				VistaFast.enabled = true
			if sa.to_byte_array() != sb.to_byte_array() or ha.to_byte_array() != hb.to_byte_array():
				brushes_same = false
	bad += _report("brushes", brushes_same)

	print("check: ", "all the same" if bad == 0 else "%d differing" % bad)
	quit(0 if bad == 0 else 1)


func _report(what: String, same: bool) -> int:
	print("check: %-34s %s" % [what, "same" if same else "DIFFERS"])
	return 0 if same else 1

@tool
class_name VistaGpuErosion
extends RefCounted
## Hydraulic erosion on the graphics card (compute shader). Falls back to the CPU when no
## local RenderingDevice is available (Compatibility renderer, headless, some drivers).
## The same seed gives the same land on every run on one computer (see erosion.glsl). Two
## different graphics cards may still round a sum differently now and then, and the card's
## result is not the CPU's: for land that must match exactly on every computer (a seed
## shared between players), switch VistaRecipe.gpu_erosion off.

const SCALE := 1048576.0

static var _ok := -1


## Whether this computer can run erosion on the graphics card. Call on the main thread.
static func available() -> bool:
	if _ok < 0:
		_ok = 0
		if DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() != "gl_compatibility":
			var rd := RenderingServer.create_local_rendering_device()
			if rd:
				_ok = 1
				rd.free()
	return _ok == 1


## Erodes h in place (metres). Returns false if the GPU path could not run. A device is made
## on the calling thread (a local device can only be used from the thread that made it).
static func erode(h: PackedFloat32Array, e: int, seed: int, strength: float, quality: int, progress: Callable = Callable()) -> bool:
	var rd := RenderingServer.create_local_rendering_device()
	if rd == null:
		return false
	var ok := _run(rd, h, e, seed, strength, quality, progress)
	rd.free()
	return ok


static func _run(rd: RenderingDevice, h: PackedFloat32Array, e: int, seed: int, strength: float, quality: int, progress: Callable) -> bool:
	var file: RDShaderFile = load("res://addons/vista/shaders/erosion.glsl")
	if file == null:
		return false
	var spirv := file.get_spirv()
	if spirv == null or spirv.compile_error_compute != "":
		push_warning("Vista: GPU erosion shader did not compile, using the CPU instead.")
		return false
	var lo := INF
	var hi := -INF
	for v in h:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	var rng := maxf(hi - lo, 1.0)
	var ints := PackedInt32Array()
	ints.resize(h.size())
	for k in h.size():
		ints[k] = int((h[k] - lo) / rng * SCALE)
	var shader := rd.shader_create_from_spirv(spirv)
	var pipeline := rd.compute_pipeline_create(shader)
	var bytes := ints.to_byte_array()
	var buf := rd.storage_buffer_create(bytes.size(), bytes)
	var zero := PackedByteArray()
	zero.resize(bytes.size())
	var changes := rd.storage_buffer_create(zero.size(), zero)
	# two copies of the heights: each batch reads one and writes the other
	var buf2 := rd.storage_buffer_create(bytes.size(), bytes)
	var sets := []
	for flip in 2:
		var us := []
		var ids := [buf if flip == 0 else buf2, changes, buf2 if flip == 0 else buf]
		for b in 3:
			var u := RDUniform.new()
			u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
			u.binding = b
			u.add_id(ids[b])
			us.append(u)
		sets.append(rd.uniform_set_create(us, shader, 0))
	var side := 0
	var total := int(e * e * [0.9, 1.6, 2.6][clampi(quality, 0, 2)] * clampf(strength, 0.0, 1.5))
	# Small batches (see the shader): about one droplet to every 64 cells of the map.
	var batch := clampi(int(e * e / 128.0 / 64.0) * 64, 1024, 65536)
	var done := 0
	var since_sync := 0
	var cl := -1
	while done < total:
		var count := mini(batch, total - done)
		var pc := PackedByteArray()
		pc.resize(64)
		pc.encode_s32(0, e)
		pc.encode_s32(4, count)
		pc.encode_s32(8, done)
		pc.encode_u32(12, seed * 2654435761 % 4294967296)
		pc.encode_float(16, 0.05)
		pc.encode_float(20, 4.0)
		pc.encode_float(24, 0.01)
		pc.encode_float(28, 0.3)
		pc.encode_float(32, 0.3)
		pc.encode_float(36, 0.015)
		pc.encode_float(40, 4.0)
		pc.encode_s32(44, 40)
		pc.encode_float(48, SCALE)
		pc.encode_s32(52, 0)
		if cl < 0:
			cl = rd.compute_list_begin()
			rd.compute_list_bind_compute_pipeline(cl, pipeline)
		rd.compute_list_bind_uniform_set(cl, sets[side], 0)
		# the droplets of this batch...
		rd.compute_list_set_push_constant(cl, pc, pc.size())
		rd.compute_list_dispatch(cl, int(ceil(count / 64.0)), 1, 1)
		rd.compute_list_add_barrier(cl)
		# ...then what they dug and dropped goes into the heights
		pc.encode_s32(52, 1)
		rd.compute_list_set_push_constant(cl, pc, pc.size())
		rd.compute_list_dispatch(cl, int(ceil(e * e / 64.0)), 1, 1)
		rd.compute_list_add_barrier(cl)
		side = 1 - side
		done += count
		since_sync += 1
		if since_sync >= 12 or done >= total:
			rd.compute_list_end()
			rd.submit()
			rd.sync()
			cl = -1
			since_sync = 0
			if progress.is_valid():
				progress.call(0.25 + 0.3 * float(done) / total)
	var out := rd.buffer_get_data(buf if side == 0 else buf2).to_int32_array()
	for us in sets:
		rd.free_rid(us)
	rd.free_rid(buf)
	rd.free_rid(buf2)
	rd.free_rid(changes)
	rd.free_rid(pipeline)
	rd.free_rid(shader)
	for k in h.size():
		h[k] = out[k] / SCALE * rng + lo
	# one light smoothing pass, as on the CPU
	var src := h.duplicate()
	for j in range(1, e - 1):
		for i in range(1, e - 1):
			var k := j * e + i
			h[k] = src[k] * 0.6 + (src[k - 1] + src[k + 1] + src[k - e] + src[k + e]) * 0.1
	return true

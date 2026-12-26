@tool
class_name VistaImpostors
extends RefCounted
## Takes pictures of each built-in tree from several angles around it, for the far-away
## billboards. Needs a working renderer (not headless); results are kept for the session.

const FRAMES := 8
const RES := 192

static var _cache := {}
static var _busy := {}


static func get_atlas(key: String) -> Dictionary:
	return _cache.get(key, {})


static func can_bake() -> bool:
	return DisplayServer.get_name() != "headless"


## Renders `mesh` (with `material`, as a one-instance MultiMesh so instance data works) from
## FRAMES angles into one strip. Await it. Returns {"tex", "w", "h", "y0"} or {}.
static func bake(host: Node, key: String, mesh: Mesh, material: Material, custom: Color) -> Dictionary:
	if _cache.has(key):
		return _cache[key]
	if not can_bake() or host == null or not host.is_inside_tree() or _busy.has(key):
		return {}
	_busy[key] = true
	var aabb := mesh.get_aabb()
	var w := maxf(aabb.size.x, aabb.size.z) * 1.06
	var h := aabb.size.y * 1.04
	var px_h := clampi(int(RES * h / maxf(w, 0.01)), 32, RES * 3)
	var vp := SubViewport.new()
	vp.size = Vector2i(RES, px_h)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D())
	mm.set_instance_custom_data(0, custom)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	vp.add_child(mmi)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = h
	cam.near = 0.1
	cam.far = 400.0
	vp.add_child(cam)
	host.add_child(vp, false, Node.INTERNAL_MODE_BACK)
	var atlas := Image.create_empty(RES * FRAMES, px_h, false, Image.FORMAT_RGBA8)
	var center := aabb.get_center()
	for f in FRAMES:
		var ang := TAU * float(f) / FRAMES
		if not is_instance_valid(vp) or not vp.is_inside_tree():
			# the landscape left the scene (for example the editor switched scenes)
			if is_instance_valid(vp):
				vp.queue_free()
			_busy.erase(key)
			return {}
		cam.transform = Transform3D(Basis(), center + Vector3(sin(ang), 0.0, cos(ang)) * 150.0).looking_at(center, Vector3.UP)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		if not is_instance_valid(vp) or not vp.is_inside_tree():
			if is_instance_valid(vp):
				vp.queue_free()
			_busy.erase(key)
			return {}
		var img := vp.get_texture().get_image()
		if img == null:
			continue
		img.convert(Image.FORMAT_RGBA8)
		atlas.blit_rect(img, Rect2i(0, 0, RES, px_h), Vector2i(f * RES, 0))
	vp.queue_free()
	# spread colour into the transparent pixels so mipmaps do not get dark rims
	atlas.fix_alpha_edges()
	atlas.generate_mipmaps()
	var out := {"tex": ImageTexture.create_from_image(atlas), "w": w, "h": h, "y0": aabb.position.y}
	_cache[key] = out
	_busy.erase(key)
	return out


static func quad_for(info: Dictionary) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(info.w, info.h)
	q.center_offset = Vector3(0, float(info.y0) + float(info.h) * 0.5, 0)
	return q

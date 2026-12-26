@tool
class_name VistaBaker
extends RefCounted
## "Bake for game" and "Export for other engines".


static func _clone_tex(t: Texture) -> Texture:
	if t == null:
		return null
	if t is ImageTexture:
		var img := (t as ImageTexture).get_image()
		return ImageTexture.create_from_image(img) if img else t
	if t is Texture2DArray:
		var imgs: Array[Image] = []
		for i in (t as Texture2DArray).get_layers():
			var li := (t as Texture2DArray).get_layer_data(i)
			if li == null:
				return t
			imgs.append(li)
		var out := Texture2DArray.new()
		out.create_from_images(imgs)
		return out
	return t


static func _clone_mat(m: ShaderMaterial, tex_map: Dictionary) -> ShaderMaterial:
	var c := ShaderMaterial.new()
	c.shader = m.shader
	for u in m.shader.get_shader_uniform_list():
		var v = m.get_shader_parameter(u.name)
		if v is Texture and not (v as Texture).resource_path.begins_with("res://"):
			if not tex_map.has(v):
				tex_map[v] = _clone_tex(v)
			v = tex_map[v]
		if v != null:
			c.set_shader_parameter(u.name, v)
	return c


static func _own(node: Node, owner: Node) -> void:
	for c in node.get_children():
		c.owner = owner
		# (a tree LOD node makes its own MultiMeshes when the scene loads)
		if c.scene_file_path.is_empty() and not c is VistaTreeLod:
			_own(c, owner)


## Saves an ordinary scene with ground, water, plants, rocks, props, collision and a
## navigation mesh. Returns the saved scene path, or "" on failure.
## A navigation mesh set up for a person-sized agent, and empty source geometry for it.
static func nav_source(land: VistaLandscape) -> Array:
	var nav := NavigationMesh.new()
	nav.cell_size = 0.5 if land.size <= 1024.0 else 1.0
	nav.cell_height = 0.25
	nav.agent_height = 1.8
	nav.agent_radius = nav.cell_size
	nav.agent_max_climb = 0.6
	nav.agent_max_slope = 40.0
	return [nav, NavigationMeshSourceGeometryData3D.new()]


## Fills the source geometry: the ground (not under deep water), trunks and big rocks as
## obstacles, walls and bridge decks. Safe to run on a worker thread.
static func fill_nav_source(land: VistaLandscape, nav: NavigationMesh, geo: NavigationMeshSourceGeometryData3D) -> void:
	var step := maxi(1, int(round(nav.cell_size * 2.0 / (land.size / float(land.n - 1)))))
	var faces := PackedVector3Array()
	var nn := land.n
	var sp := land.size / float(nn - 1)
	var hts := land.heights
	for j in range(0, nn - step, step):
		for i in range(0, nn - step, step):
			var a := Vector3(-land.size * 0.5 + i * sp, hts[j * nn + i], -land.size * 0.5 + j * sp)
			var b := Vector3(a.x + step * sp, hts[j * nn + i + step], a.z)
			var c := Vector3(a.x, hts[(j + step) * nn + i], a.z + step * sp)
			var d := Vector3(b.x, hts[(j + step) * nn + i + step], c.z)
			var mx := maxf(maxf(a.y, b.y), maxf(c.y, d.y))
			var ws := land.water_surface_at(a.x + step * sp * 0.5, a.z + step * sp * 0.5)
			if ws > -INF and mx < ws - 0.6:
				continue
			faces.append_array([a, b, c, b, d, c])
	geo.add_faces(faces, Transform3D())
	var obst := PackedVector3Array()
	for kind in ["conifer", "broadleaf", "rock"]:
		var per: Dictionary = land.scatter.get(kind, {})
		for key in per:
			var arr: PackedFloat32Array = per[key]
			for i in range(0, arr.size(), 16):
				var s: float = arr[i + 15]
				if kind == "rock" and s < 0.9:
					continue
				var o := Vector3(arr[i + 3], arr[i + 7], arr[i + 11])
				var gone := false
				for h in land.harvested:
					if (h[1] as Vector3).distance_squared_to(o) < 0.01:
						gone = true
						break
				if gone:
					continue
				var w := 0.6 * s if kind != "rock" else 1.4 * s
				obst.append_array(_box_faces(o + Vector3(0, 1.5, 0), Vector3(w, 4.0, w)))
	for f in land.recipe.features:
		var pts: PackedVector2Array = f.get("points", PackedVector2Array())
		if int(f.get("type", 0)) == 3:
			continue
		for k in range(1, pts.size()):
			var a2 := pts[k - 1]
			var b2 := pts[k]
			var segs := maxi(1, int(a2.distance_to(b2) / 1.5))
			for q in segs:
				var m2 := a2.lerp(b2, (q + 0.5) / segs)
				obst.append_array(_box_faces(Vector3(m2.x, land.height_at(m2.x, m2.y) + 0.8, m2.y), Vector3(1.4, 1.6, 1.4)))
	if obst.size() > 0:
		geo.add_faces(obst, Transform3D())
	var decks := land._bridge_collision()
	if decks:
		for c in decks.get_children():
			var cs := c as CollisionShape3D
			var bs := cs.shape as BoxShape3D
			if bs and bs.size.x > 1.0:
				geo.add_faces(_box_faces(Vector3.ZERO, bs.size), cs.transform)
		decks.free()


static func _box_faces(c: Vector3, sz: Vector3) -> PackedVector3Array:
	var h := sz * 0.5
	var v := [c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(-h.x, -h.y, h.z),
		c + Vector3(-h.x, h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
	var out := PackedVector3Array()
	for q in [[0, 1, 2, 3], [4, 7, 6, 5], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]]:
		out.append_array([v[q[0]], v[q[1]], v[q[2]], v[q[0]], v[q[2]], v[q[3]]])
	return out


static func bake(land: VistaLandscape, dir: String, with_navigation: bool, progress: Callable = Callable()) -> String:
	if land.heights.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var tex_map := {}
	var mats := {}
	for k in ["terrain", "water", "river", "conifer", "broadleaf", "rock", "grass", "road", "bridge"]:
		mats[k] = _clone_mat(land.mats[k], tex_map)
	(mats.terrain as ShaderMaterial).set_shader_parameter("view_mode", 0)
	# (the baked scene works the slope out from the height map itself, as before version 0: the
	# landscape's ground-info picture is drawn live and cannot be saved with it)
	(mats.terrain as ShaderMaterial).set_shader_parameter("info_on", 0.0)
	(mats.terrain as ShaderMaterial).set_shader_parameter("ground_info", null)
	mats["cable"] = land.mats.cable
	var remap := {}
	for k in mats:
		remap[land.mats[k]] = mats[k]
	for im in land._impostor_mats.values():
		remap[im] = im.duplicate()
	# the caves that go into the hillsides, with their own collision (made before the
	# materials are gone through: they have one of their own)
	var tunnel_nodes: Node3D = land.make_tunnels(true) if not land.tunnels.is_empty() else null
	# (the scanned logs, stumps and cliff faces: their materials share the rock's textures)
	var scan_list: Array[ShaderMaterial] = []
	for sm in land._scan_mats.values():
		remap[sm] = _clone_mat(sm, tex_map)
		scan_list.append(remap[sm])

	var root := Node3D.new()
	root.set("name", String(land.name) + "Baked")
	root.set_script(load("res://addons/vista/runtime/vista_baked_runtime.gd"))
	root.set("terrain_mat", mats.terrain)
	root.set("conifer_mat", mats.conifer)
	root.set("broadleaf_mat", mats.broadleaf)
	root.set("rock_mat", mats.rock)
	root.set("scan_mats", scan_list)
	root.set("grass_mat", mats.grass)
	root.set("water_mat", mats.water)
	root.set("river_mat", mats.river)
	root.set("road_mat", mats.road)
	root.set("bridge_mat", mats.bridge)
	root.set("allow_digging", land.allow_digging)
	root.set("trails", land.trails_in_game)
	root.set("map_size", land.size)
	root.set("mist_height", land._mist_height())
	root.set("spawn", land.spawn_point())
	root.set("own_sky_and_light", land.own_sky_and_light)
	var rc := land.recipe
	root.set("time_of_day", rc.time_of_day)
	root.set("season", rc.season)
	root.set("weather", rc.weather)
	root.set("mist", rc.mist)
	root.set("fog_distance", rc.fog_distance)
	root.set("quality", rc.quality if rc.quality < 3 else land.quality_level())
	root.set("player_scene", land.player_scene)
	root.set("day_length", rc.day_length)
	root.set("weather_changes", rc.weather_changes)
	root.set("weather_minutes", rc.weather_minutes)
	root.set("sound_volume", rc.sound_volume)
	root.set("wildlife_amount", rc.wildlife)
	root.set("harvest", land.harvest_in_game)
	root.set("sounds", land.sounds_in_game)
	root.set("sound_set", rc.sounds.duplicate())
	root.set("sound_levels", rc.sound_levels.duplicate())
	var spots := []
	for pt in land.sound_points():
		if not str(pt[0]).begins_with("place:"):
			spots.append(pt)
	root.set("sound_spots", spots)
	var zn := PackedStringArray()
	for z in rc.custom_zones:
		zn.append(z.name if z else "")
	root.set("zone_names", zn)
	root.set("wildlife", land.wildlife_in_game)
	root.set("minimap", land.minimap_in_game)
	root.set("debug_in_game", land.debug_in_game)
	root.set("water_level", land.water_level)
	root.set("places", land.recipe.places.duplicate(true))
	root.set("place_radius", land.place_radius)
	root.set("water_color", rc.water_color)
	var look: Dictionary = rc.sky_look()
	# (with the ground's own colour, for the light it throws back up)
	look["ground_albedo"] = land.ground_albedo()
	root.set("biome", look)
	var pl := []
	var sp_m := land.size / float(land.n - 1)
	for pd in land.ponds:
		var rr: Rect2i = pd.rect
		pl.append({"level": pd.level, "rect": Rect2(Vector2(rr.position) * sp_m - Vector2.ONE * land.size * 0.5, Vector2(rr.size) * sp_m)})
	root.set("ponds", pl)
	var rp := PackedVector3Array()
	for srf in land.river_surfaces:
		var pts: PackedVector3Array = srf.points
		for k in range(0, pts.size(), 2):
			rp.append(pts[k])
	root.set("river_points", rp)
	if land.overview:
		root.set("overview", land.overview.duplicate())
	if not land.masks.is_empty():
		var m: int = land.masks.m
		var life := PackedByteArray()
		life.resize(m * m * 3)
		var zmap: PackedByteArray = land.masks.get("zone", PackedByteArray())
		var dens: PackedFloat32Array = land.masks.density
		var grass: PackedFloat32Array = land.masks.grass
		for k in m * m:
			life[k * 3] = int(clampf(dens[k], 0.0, 1.0) * 255.0)
			life[k * 3 + 1] = int(clampf(grass[k] * (1.0 - dens[k]), 0.0, 1.0) * 255.0) if grass.size() == m * m else 0
			life[k * 3 + 2] = zmap[k] if zmap.size() == m * m else 0
		root.set("life_map", Image.create_from_data(m, m, false, Image.FORMAT_RGB8, life))

	var groups := {"Terrain": land._terrain, "Water": land._water, "Roads": land._roads, "Walls and fences": land._features, "Plants and rocks": land._scatter, "Props": land._props}
	for gname in groups:
		var src: Node3D = groups[gname]
		var g := Node3D.new()
		g.name = gname
		root.add_child(g)
		for c in src.get_children():
			if c.is_queued_for_deletion():
				continue
			var d: Node = c.duplicate()
			if d is GeometryInstance3D and (d as GeometryInstance3D).material_override in remap:
				(d as GeometryInstance3D).material_override = remap[(d as GeometryInstance3D).material_override]
			if d is MultiMeshInstance3D:
				(d as MultiMeshInstance3D).multimesh = (d as MultiMeshInstance3D).multimesh.duplicate()
			g.add_child(d)
	# (the lattice that follows the camera, with the shader working out each clump: the
	# baked scene works without any of the landscape's code)
	var gr: MultiMeshInstance3D = land._lattice_grass() if land._grass else null
	(mats.grass as ShaderMaterial).set_shader_parameter("baked", false)
	if gr:
		gr.name = "Grass"
		gr.material_override = mats.grass
		for c in gr.get_children():
			if c is GeometryInstance3D:
				(c as GeometryInstance3D).material_override = mats.grass
			# (the tiles' boxes were fitted to the land round the editor's camera: saved,
			# they hold any land, and the baked scene fits them again as the game runs)
			if c is MultiMeshInstance3D:
				var cb: AABB = (c as MultiMeshInstance3D).custom_aabb
				(c as MultiMeshInstance3D).custom_aabb = AABB(Vector3(cb.position.x, -2000.0, cb.position.z), Vector3(cb.size.x, 4000.0, cb.size.z))
		gr.position = Vector3.ZERO
		root.add_child(gr)
		root.set("grass_spacing", gr.get_meta("spacing", 0.6))
	if progress.is_valid(): progress.call(0.3)

	var col := land.build_collision(true)
	root.add_child(col)
	if tunnel_nodes:
		for c in tunnel_nodes.get_children():
			if c is GeometryInstance3D and remap.has((c as GeometryInstance3D).material_override):
				(c as GeometryInstance3D).material_override = remap[(c as GeometryInstance3D).material_override]
		root.add_child(tunnel_nodes)
	# the sheet under the ground that lets hills hide what is behind them
	if land.occlusion_in_game and not land.heights.is_empty():
		var surf := VistaLandscape._occluder_surface(land.heights, land.n, land.size)
		# (its squares over a cave's mouth or a tunnel are left out: what is inside must show)
		var idx: PackedInt32Array = land.occluder_squares(surf)
		if idx.size() > 0:
			var occ := ArrayOccluder3D.new()
			occ.set_arrays(surf[0], idx)
			var oi := OccluderInstance3D.new()
			oi.name = "HillOccluder"
			oi.occluder = occ
			root.add_child(oi)

	if with_navigation:
		var region := NavigationRegion3D.new()
		region.name = "Navigation"
		var src := nav_source(land)
		fill_nav_source(land, src[0], src[1])
		if progress.is_valid(): progress.call(0.5)
		NavigationServer3D.bake_from_source_geometry_data(src[0], src[1])
		region.navigation_mesh = src[0]
		root.add_child(region)
	if progress.is_valid(): progress.call(0.85)

	_own(root, root)
	var ps := PackedScene.new()
	var err := ps.pack(root)
	var path := dir.path_join("landscape.scn")
	if err == OK:
		err = ResourceSaver.save(ps, path, ResourceSaver.FLAG_COMPRESS)
	root.free()
	return path if err == OK else ""


## Writes a height map, masks and a list of every tree and rock for use in other engines.
static func export_data(land: VistaLandscape, dir: String) -> String:
	if land.heights.is_empty():
		return ""
	var gdir := ProjectSettings.globalize_path(dir)
	DirAccess.make_dir_recursive_absolute(gdir)
	var nn := land.n
	var lo := INF
	var hi := -INF
	for v in land.heights:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	# float EXR
	var img := Image.create_from_data(nn, nn, false, Image.FORMAT_RF, land.heights.to_byte_array())
	img.save_exr(gdir.path_join("heightmap.exr"), true)
	# 16-bit RAW (little endian), the format Unity and Unreal import
	var raw := PackedByteArray()
	raw.resize(nn * nn * 2)
	var rng := maxf(hi - lo, 0.001)
	for k in nn * nn:
		raw.encode_u16(k * 2, int(clampf((land.heights[k] - lo) / rng, 0.0, 1.0) * 65535.0))
	var f := FileAccess.open(gdir.path_join("heightmap_16bit.r16"), FileAccess.WRITE)
	f.store_buffer(raw)
	f.close()
	var prev := Image.create_empty(nn, nn, false, Image.FORMAT_L8)
	for j in nn:
		for i in nn:
			var v := (land.heights[j * nn + i] - lo) / rng
			prev.set_pixel(i, j, Color(v, v, v))
	prev.save_png(gdir.path_join("heightmap_preview.png"))
	var m: int = land.masks.m
	Image.create_from_data(m, m, false, Image.FORMAT_RGBA8, land.masks.splat0).save_png(gdir.path_join("ground_weights_grass_forest_rock_dirt.png"))
	Image.create_from_data(m, m, false, Image.FORMAT_RGBA8, land.masks.splat1).save_png(gdir.path_join("ground_weights_sand_gravel_snow_drysoil.png"))
	Image.create_from_data(m, m, false, Image.FORMAT_RGBA8, land.masks.edges).save_png(gdir.path_join("edges_wet_path_litter_grass.png"))
	var zimg := Image.create_from_data(m, m, false, Image.FORMAT_L8, land.masks.zone)
	zimg.save_png(gdir.path_join("zones_index.png"))
	# instances
	var csv := FileAccess.open(gdir.path_join("instances.csv"), FileAccess.WRITE)
	csv.store_line("kind,x,y,z,yaw_degrees,scale")
	var count := 0
	for kind in VistaScatter.KINDS:
		var per: Dictionary = land.scatter.get(kind, {})
		for key in per:
			var arr: PackedFloat32Array = per[key]
			for i in range(0, arr.size(), 16):
				var yaw := rad_to_deg(atan2(arr[i + 2], arr[i + 10]))
				csv.store_line("%s,%.3f,%.3f,%.3f,%.1f,%.3f" % [kind, arr[i + 3], arr[i + 7], arr[i + 11], yaw, arr[i + 15]])
				count += 1
	for p in land.recipe.props:
		var xf: Transform3D = p.get("xform", Transform3D())
		csv.store_line("prop:%s,%.3f,%.3f,%.3f,%.1f,%.3f" % [str(p.get("scene", "")).get_file(), xf.origin.x, xf.origin.y, xf.origin.z, rad_to_deg(xf.basis.get_euler().y), xf.basis.get_scale().x])
	csv.close()
	var meta := {
		"map_size_m": land.size, "resolution": nn, "metres_per_sample": land.size / float(nn - 1),
		"height_min_m": lo, "height_max_m": hi, "water_level_m": land.water_level if land.water_level > -999.0 else null,
		"origin": "map centre at 0,0; +x east, +z south; row 0 of every image is z = -size/2",
		"zones": VistaRecipe.ZONE_NAMES, "instances": count,
		"r16_note": "height = height_min_m + value / 65535 * (height_max_m - height_min_m)",
	}
	var jf := FileAccess.open(gdir.path_join("landscape.json"), FileAccess.WRITE)
	jf.store_string(JSON.stringify(meta, "  "))
	jf.close()
	return dir

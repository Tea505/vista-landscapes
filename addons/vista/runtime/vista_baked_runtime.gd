extends Node3D
## Root script of a scene made with "Bake for game". Brings back the sky, sun, weather and
## grass that follows the camera, sound, wildlife, picking up rocks and the minimap, and puts in your character
## if the scene has no camera.
## Change the weather from your own code: set_weather(4), set_season(1), set_time_of_day(19.0).

## A rock was picked up.
signal rock_gathered(position: Vector3)
signal place_reached(place_name: String)
signal place_left(place_name: String)
signal weather_changed(index: int)

@export var terrain_mat: ShaderMaterial
@export var conifer_mat: ShaderMaterial
@export var broadleaf_mat: ShaderMaterial
@export var rock_mat: ShaderMaterial
## The materials of the scanned logs, stumps and cliff faces (variants of the rock
## material: they take the same weather and light).
@export var scan_mats: Array[ShaderMaterial] = []
@export var grass_mat: ShaderMaterial
@export var water_mat: ShaderMaterial
@export var river_mat: ShaderMaterial
@export var road_mat: ShaderMaterial
@export var bridge_mat: ShaderMaterial
@export var map_size := 512.0
@export var mist_height := 30.0
@export var spawn := Vector3.ZERO
@export var grass_spacing := 0.6
@export_range(0.0, 24.0) var time_of_day := 14.0
@export_enum("Summer", "Autumn", "Winter") var season := 0
@export_enum("Clear", "Hazy", "Overcast", "Rain", "Storm", "Snowfall", "Fair", "Mist", "Drizzle", "Heavy storm", "Blizzard", "Heavy snow", "Dust storm", "Toxic fog") var weather := 0
@export_range(0.0, 1.0) var mist := 0.0
@export var fog_distance := 900.0
@export_enum("Low", "Medium", "High", "Ultra") var quality := 2
@export var own_sky_and_light := true
@export var spawn_player_if_no_camera := true
## Your character (see VistaPlayer). Empty: nothing is spawned.
@export var player_scene: PackedScene
var spawn_walker_if_no_camera: bool:
	set(v): spawn_player_if_no_camera = v
	get: return spawn_player_if_no_camera
## Lets dig() change the ground (the spawned_player digs with the mouse buttons).
@export var allow_digging := false
## Trampled grass and footprints behind the spawned_player (call track_player for your own characters).
@export var trails := true
## Rocks can be picked up (E on the spawned_player, or call harvest_hit).
@export var harvest := true
@export var sounds := true
@export var wildlife := true
@export var minimap := true
## F3 in the game: the debug overlay and menu (see VistaDebug).
@export var debug_in_game := true
## Minutes for a full day (0 = still), and weather that changes by itself.
@export var day_length := 0.0
@export var weather_changes := false
@export var weather_minutes := 6.0
@export_range(0.0, 1.0) var sound_volume := 0.8
## The sounds attached to the parts of the landscape (part id -> AudioStream), their
## loudness, where the ones that come from a place are ([[id, position], …]) and the
## names of your own zones (for "zone:<name>" sounds).
@export var sound_set := {}
@export var sound_levels := {}
@export var sound_spots: Array = []
@export var zone_names := PackedStringArray()
@export_range(0.0, 2.0) var wildlife_amount := 1.0
@export_group("Baked data")
@export var water_level := -1000.0
@export var water_color := Color(0.09, 0.2, 0.18)
## The biome's sky and light (VistaRecipe.sky_look() at the time of the bake).
@export var biome := {}
## Ponds: each {"level": float, "rect": Rect2 in metres}.
@export var ponds: Array = []
@export var river_points := PackedVector3Array()
## Overview picture for the minimap, and forest (R) and meadow (G) amounts for sound and wildlife.
@export var overview: Image
@export var life_map: Image
## Named places: each {"name", "pos": Vector2 (x, z), "icon"}.
@export var places: Array = []
@export var place_radius := 10.0
@export_group("")

var trail_node: Node3D
var _heights := PackedFloat32Array()
var _hm_image: Image
var _hm_tex: ImageTexture
var _shape: HeightMapShape3D
var _coll := PackedFloat32Array()
var _n := 0
var _splat0: Image
var _splat1: Image
var _edges: Image

var atmosphere: Node3D
var spawned_player: Node3D
var _grass: Node3D
var _grass_boxes := VistaGrassBoxes.new()
var _tracked: Node3D
var _minimap: CanvasLayer
var _underwater := false
var _life := PackedByteArray()
var _life_n := 0
var harvested := []
var dug := []
var _near_places := {}
var _place_t := 0.0


func _ready() -> void:
	add_to_group("vista_baked")
	if debug_in_game:
		VistaDebug.ensure(self)
	var cell := 0.5 if map_size <= 1024.0 else 1.0
	NavigationServer3D.map_set_cell_size(get_world_3d().navigation_map, cell)
	NavigationServer3D.map_set_cell_height(get_world_3d().navigation_map, 0.25)
	_grass = get_node_or_null("Grass")
	var blade: Variant = grass_mat.get_shader_parameter("grass_height") if grass_mat else null
	_grass_boxes.setup(_grass, (float(blade) if blade != null else 0.6) / 0.6 * 1.5)
	if get_node_or_null("HillOccluder") and not Engine.is_editor_hint():
		get_viewport().use_occlusion_culling = true
	for m in [terrain_mat, rock_mat, grass_mat] + scan_mats:
		if m:
			m.set_shader_parameter("land_inv", Projection(global_transform.affine_inverse()))
			m.set_shader_parameter("land_mat", Projection(global_transform))
	if own_sky_and_light:
		atmosphere = load("res://addons/vista/core/vista_atmosphere.gd").new()
		atmosphere.name = "Atmosphere"
		atmosphere.camera_provider = func(): return get_viewport().get_camera_3d()
		add_child(atmosphere)
		atmosphere.look_changed.connect(_on_look)
		atmosphere.weather_changed.connect(func(i): weather_changed.emit(i))
		atmosphere.configure(map_size, mist_height)
		_apply(true)
	_prepare_ground()
	if trails and terrain_mat:
		trail_node = load("res://addons/vista/runtime/vista_trails.gd").new()
		trail_node.name = "Trails"
		trail_node.land = self
		trail_node.height_fn = height_at
		trail_node.softness_fn = ground_softness
		add_child(trail_node)
		trail_node.setup(map_size, [terrain_mat, grass_mat])
	if spawn_player_if_no_camera and get_viewport().get_camera_3d() == null:
		spawned_player = VistaPlayer.spawn(self, player_scene, spawn)
		if spawned_player == null:
			VistaPlayer.lookout(self, spawn)
		elif trail_node:
			trail_node.track(spawned_player)
	if life_map:
		var lm := life_map.duplicate()
		lm.convert(Image.FORMAT_RGB8)
		_life = lm.get_data()
		_life_n = lm.get_width()
	if sounds and sound_volume > 0.0 and not sound_set.is_empty():
		var a := VistaAmbience.new()
		a.source = self
		a.atmosphere = atmosphere
		a.volume = sound_volume
		a.sounds = sound_set
		a.levels = sound_levels
		add_child(a)
	if wildlife and wildlife_amount > 0.0:
		var w := VistaWildlife.new()
		w.source = self
		w.atmosphere = atmosphere
		w.amount = wildlife_amount
		w.map_size = map_size
		add_child(w)
	if minimap and overview:
		_minimap = VistaMinimap.new()
		_minimap.source = self
		_minimap.player = spawned_player if spawned_player else _tracked
		add_child(_minimap)


func set_weather(w: int) -> void:
	weather = w
	_apply(false)


func set_season(s: int) -> void:
	season = s
	_apply(false)


func set_time_of_day(h: float) -> void:
	time_of_day = h
	_apply(true)


func _apply(instant: bool) -> void:
	if atmosphere:
		atmosphere.apply({"time_of_day": time_of_day, "season": season, "weather": weather,
			"mist": mist, "fog_distance": fog_distance, "quality": quality,
			"day_length": day_length, "weather_changes": weather_changes, "weather_minutes": weather_minutes}.merged(biome), instant)


var _tree_mats: Array = []
var _tree_mats_found := false


## The bark and leaf materials of the baked trees (they live on the tree meshes).
func _find_tree_mats() -> void:
	_tree_mats_found = true
	var seen := {}
	var meshes: Array = []
	for n in find_children("*", "MultiMeshInstance3D", true, false):
		var mm := (n as MultiMeshInstance3D).multimesh
		if mm and mm.mesh:
			meshes.append(mm.mesh)
	# (the trees' MultiMeshes come and go with the camera: take the meshes from the list of trees)
	for n in find_children("*", "Node3D", true, false):
		if n is VistaTreeLod:
			for g in (n as VistaTreeLod).groups:
				for key in ["hi", "lo", "shadow_one", "near_shadow_one"]:
					if g.get(key) is Mesh:
						meshes.append(g[key])
	for mesh in meshes:
		for i in (mesh as Mesh).get_surface_count():
			var m := (mesh as Mesh).surface_get_material(i) as ShaderMaterial
			if m and m.shader and not seen.has(m) and (m.shader.resource_path.get_file().begins_with("tree_") or m.has_meta("vista_tree")):
				seen[m] = true
				_tree_mats.append(m)


var _night_seen := -1.0


## Glowing plants and trees brighten as it gets dark.
func _track_night() -> void:
	var n: float = atmosphere.night_amount() if atmosphere else 0.0
	if absf(n - _night_seen) < 0.01:
		return
	_night_seen = n
	if not _tree_mats_found:
		_find_tree_mats()
	for m in _tree_mats:
		m.set_shader_parameter("night", n)
	if grass_mat:
		grass_mat.set_shader_parameter("night", n)


func _on_look(wet: float, snow: float, autumn: float, winter: float, wind: float) -> void:
	if not _tree_mats_found:
		_find_tree_mats()
	for m in _tree_mats:
		m.set_shader_parameter("autumn", autumn)
		m.set_shader_parameter("winter", winter)
		m.set_shader_parameter("snow", snow)
		m.set_shader_parameter("wetness", wet)
		m.set_shader_parameter("wind", wind)
	if terrain_mat:
		terrain_mat.set_shader_parameter("wetness", wet)
		terrain_mat.set_shader_parameter("snow_cover", snow)
		terrain_mat.set_shader_parameter("autumn", autumn)
	for m in [conifer_mat, broadleaf_mat]:
		if m:
			m.set_shader_parameter("autumn", autumn)
			m.set_shader_parameter("winter", winter)
			m.set_shader_parameter("snow", snow)
			m.set_shader_parameter("wetness", wet)
			m.set_shader_parameter("wind", wind)
	for m in [rock_mat, road_mat, bridge_mat] + scan_mats:
		if m:
			m.set_shader_parameter("snow", snow)
			m.set_shader_parameter("wetness", wet)
	if grass_mat:
		grass_mat.set_shader_parameter("autumn", autumn)
		grass_mat.set_shader_parameter("snow", snow)
		grass_mat.set_shader_parameter("wetness", wet)
		grass_mat.set_shader_parameter("wind", wind)
		grass_mat.set_shader_parameter("flowers", 0.0 if autumn > 0.5 or winter > 0.5 else 1.0)
	var w_now := int(atmosphere.settings.get("weather", weather)) if atmosphere else weather
	var rain := 1.0 if w_now in [3, 4] else 0.0
	for m in [water_mat, river_mat]:
		if m:
			m.set_shader_parameter("rain", rain)


var _sun_seen := Vector3.ZERO
var _water_seen := Vector3.ZERO


## Where the sun stands, for the shade far ridges throw on the ground and the rocks.
func _track_sun() -> void:
	if atmosphere == null or atmosphere.sun == null or terrain_mat == null:
		return
	var to_sun: Vector3 = (global_basis.inverse() * atmosphere.sun.global_basis.z).normalized()
	var w: Dictionary = atmosphere.water_light(to_sun, quality)
	if (w.mark as Vector3).distance_squared_to(_water_seen) > 0.00002:
		_water_seen = w.mark
		for m in [water_mat, river_mat]:
			if m:
				for p in ["reflect_light", "haze_color", "haze_density", "caustics", "land_reflect"]:
					m.set_shader_parameter(p, w[p])
	var from: float = atmosphere.sun.directional_shadow_max_distance
	var on := 1.0 if quality >= 1 and atmosphere.sun.shadow_enabled else 0.0
	var mark := to_sun * (from if on > 0.0 else -1.0)
	if mark.distance_squared_to(_sun_seen) < 0.0004:
		return
	_sun_seen = mark
	for m in [water_mat, river_mat]:
		if m:
			m.set_shader_parameter("sun_dir_land", to_sun)
			m.set_shader_parameter("land_inv", Projection(global_transform.affine_inverse()))
			m.set_shader_parameter("map_size", map_size)
			if terrain_mat.get_shader_parameter("heightmap") != null:
				var hm: Texture2D = terrain_mat.get_shader_parameter("heightmap")
				m.set_shader_parameter("heightmap", hm)
				m.set_shader_parameter("hm_res", float(hm.get_width()))
	for m in [terrain_mat, rock_mat] + scan_mats:
		if m:
			m.set_shader_parameter("sun_dir_land", to_sun)
			m.set_shader_parameter("far_shadow", on)
			m.set_shader_parameter("far_shadow_from", from)


func _process(delta: float) -> void:
	_track_night()
	_track_sun()
	_tick_places(delta)
	var cam := get_viewport().get_camera_3d()
	if cam and _grass:
		var lp := global_transform.affine_inverse() * cam.global_position
		_grass.position = Vector3(snappedf(lp.x, grass_spacing), 0.0, snappedf(lp.z, grass_spacing))
		_grass_boxes.update(_grass.position, _heights, _n, map_size)
	if cam and atmosphere:
		var lp := global_transform.affine_inverse() * cam.global_position
		var ws := water_surface_at(lp.x, lp.z)
		var under := ws > -INF and lp.y < ws - 0.05
		if under != _underwater:
			_underwater = under
			atmosphere.set_underwater(under, water_color)


func _prepare_ground() -> void:
	var cs := get_node_or_null("Collision/Ground")
	if cs and cs.get_child_count() > 0:
		_shape = (cs.get_child(0) as CollisionShape3D).shape as HeightMapShape3D
	if terrain_mat:
		_hm_tex = terrain_mat.get_shader_parameter("heightmap")
		if _hm_tex:
			_hm_image = _hm_tex.get_image()
		for pair in [["splat0", "_splat0"], ["splat1", "_splat1"], ["edges", "_edges"]]:
			var t: Texture2D = terrain_mat.get_shader_parameter(pair[0])
			if t:
				set(pair[1], t.get_image())
	if _hm_image:
		_n = _hm_image.get_width()
		_heights = _hm_image.get_data().slice(0, _n * _n * 4).to_float32_array()
	if _shape:
		_coll = _shape.map_data


func height_at(x: float, z: float) -> float:
	if _heights.is_empty():
		return 0.0
	return VistaHeightfield.sample(_heights, _n, map_size, x, z)


## Makes a character leave trampled grass and footprints (and shows it on the minimap).
func track_player(node: Node3D) -> void:
	_tracked = node
	if trail_node:
		trail_node.track(node)
	if _minimap:
		_minimap.player = node


## Height of the water surface at a local point (sea, lakes and ponds), or -INF.
func water_surface_at(x: float, z: float) -> float:
	var g := height_at(x, z)
	var best := -INF
	if water_level > -999.0 and g < water_level:
		best = water_level
	for p in ponds:
		var r: Rect2 = p.rect
		if r.has_point(Vector2(x, z)) and g < float(p.level):
			best = maxf(best, float(p.level))
	return best


func minimap_info(_world_pos: Vector3) -> Dictionary:
	if overview == null:
		return {}
	return {"image": overview, "center": global_position, "size": map_size, "basis": global_basis.orthonormalized()}


## The sound attached to a part of the landscape (see VistaAmbience.SLOTS), or null.
func sound_for(id: String) -> AudioStream:
	return sound_set.get(id) as AudioStream if sounds else null


func sound_level(id: String) -> float:
	return float(sound_levels.get(id, 1.0)) * sound_volume


## Where sounds come from (local space): waterfalls and props as baked, places as they are now.
func sound_points() -> Array:
	var out := sound_spots.duplicate()
	for pl in places:
		var pp: Vector2 = pl.get("pos", Vector2.ZERO)
		out.append(["place:" + str(pl.get("name", "")), Vector3(pp.x, height_at(pp.x, pp.y) + 1.0, pp.y)])
	return out


func ambience_sample(lp: Vector3) -> Dictionary:
	var out := {"forest": 0.0, "meadow": 0.0, "river": Vector3.INF, "shore": Vector3.INF, "zone": ""}
	if _life_n > 0:
		var zi := clampi(int((lp.x + map_size * 0.5) / map_size * (_life_n - 1) + 0.5), 0, _life_n - 1)
		var zj := clampi(int((lp.z + map_size * 0.5) / map_size * (_life_n - 1) + 0.5), 0, _life_n - 1)
		var zid := int(_life[(zj * _life_n + zi) * 3 + 2]) - 8
		if zid >= 0 and zid < zone_names.size():
			out.zone = zone_names[zid]
		var f := 0.0
		var g := 0.0
		var cnt := 0
		for dj in range(-2, 3):
			for di in range(-2, 3):
				var i := int((lp.x + di * 8.0 + map_size * 0.5) / map_size * (_life_n - 1))
				var j := int((lp.z + dj * 8.0 + map_size * 0.5) / map_size * (_life_n - 1))
				if i < 0 or j < 0 or i >= _life_n or j >= _life_n:
					continue
				f += _life[(j * _life_n + i) * 3] / 255.0
				g += _life[(j * _life_n + i) * 3 + 1] / 255.0
				cnt += 1
		if cnt > 0:
			out.forest = clampf(f / cnt * 1.4, 0.0, 1.0)
			out.meadow = clampf(g / cnt * 1.3, 0.0, 1.0)
	var best := 60.0 * 60.0
	for k in range(0, river_points.size()):
		var d2 := Vector2(river_points[k].x - lp.x, river_points[k].z - lp.z).length_squared()
		if d2 < best:
			best = d2
			out.river = river_points[k]
	if water_level > -999.0:
		for ring in [4.0, 10.0, 20.0, 35.0, 55.0, 80.0]:
			for a in 16:
				var ang := TAU * a / 16.0
				var x: float = lp.x + cos(ang) * ring
				var z: float = lp.z + sin(ang) * ring
				if height_at(x, z) < water_level - 0.3:
					out.shore = Vector3(x, water_level, z)
					return out
	return out


func harvest_kind(hit: Dictionary) -> String:
	if not harvest or hit.is_empty():
		return ""
	var body := hit.get("collider") as CollisionObject3D
	if body == null or not body.has_meta("harvest_body"):
		return ""
	var cs := body.shape_owner_get_owner(body.shape_find_owner(int(hit.get("shape", 0)))) as Node
	if cs == null or not cs.has_meta("harvest") or cs.is_queued_for_deletion():
		return ""
	return "rock" if str(cs.get_meta("harvest")) == "rock" else ""


## Picks up a rock that a ray hit (a result of intersect_ray).
func harvest_hit(hit: Dictionary, _push: Vector3 = Vector3.ZERO) -> bool:
	if not harvest or hit.is_empty():
		return false
	var body := hit.get("collider") as CollisionObject3D
	if body == null or not body.has_meta("harvest_body"):
		return false
	var cs := body.shape_owner_get_owner(body.shape_find_owner(int(hit.get("shape", 0)))) as Node3D
	if cs == null or not cs.has_meta("harvest"):
		return false
	var kind: String = cs.get_meta("harvest")
	if kind != "rock":
		# (trees cannot be chopped; a scene baked before version 0 may still mark its trunks)
		return false
	var origin: Vector3 = cs.get_meta("origin")
	cs.queue_free()
	harvested.append([kind, origin])
	var plants := get_node_or_null("Plants and rocks")
	if plants:
		VistaHarvest.hide_instance(plants, kind, origin)
	rock_gathered.emit(global_transform * origin)
	return true


## Digs a hole (depth > 0) or raises a mound (depth < 0) at a world position.
func dig(world_pos: Vector3, radius: float = 1.2, depth: float = 0.6) -> void:
	if not allow_digging or _heights.is_empty():
		return
	var lp := to_local(world_pos)
	dug.append([Vector2(lp.x, lp.z), radius, depth])
	_dig_local(Vector2(lp.x, lp.z), radius, depth)


func _dig_local(p2: Vector2, radius: float, depth: float) -> void:
	_grass_boxes.touch()
	var lp := Vector3(p2.x, 0.0, p2.y)
	var rect := VistaHeightfield.dig_into(_heights, _n, map_size, p2, radius, depth)
	var sp := map_size / float(_n - 1)
	for j in range(rect.position.y, rect.end.y):
		for i in range(rect.position.x, rect.end.x):
			var v := _heights[j * _n + i]
			_hm_image.set_pixel(i, j, Color(v, 0, 0))
			# (not where the collision is cut for a hole or sunk under a tunnel)
			if _coll.size() == _n * _n and not (is_nan(_coll[j * _n + i]) or _coll[j * _n + i] * sp < v - 2.0):
				_coll[j * _n + i] = v / sp
	_hm_tex.update(_hm_image)
	if _shape and _coll.size() == _n * _n:
		_shape.map_data = _coll
	if trail_node:
		trail_node.stamp(lp, radius * 0.95, 1.0, 1)
	# plants left floating over the hole go
	var plants := get_node_or_null("Plants and rocks")
	if plants == null:
		return
	var r := radius + 0.5
	var hidden := Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -1000, 0))
	for mmi in plants.get_children():
		var mm: MultiMesh = mmi.multimesh if mmi is MultiMeshInstance3D else null
		if mm == null:
			continue
		for i in mm.instance_count:
			var o := mm.get_instance_transform(i).origin
			if Vector2(o.x - p2.x, o.z - p2.y).length_squared() > r * r:
				continue
			var g := height_at(o.x, o.z)
			if o.y > g + 0.15 or o.y < g - 1.5:
				mm.set_instance_transform(i, hidden)


## What the ground is at a local point: "grass", "forest", "rock", "dirt", "sand", "gravel",
## "snow", "dry" or "water" (for footsteps and your own game).
func surface_at(lp: Vector3) -> String:
	var ws := water_surface_at(lp.x, lp.z)
	if ws > -INF and lp.y < ws + 0.25:
		return "water"
	if _splat0 == null or _splat1 == null:
		return "grass"
	var m := _splat0.get_width()
	var i := clampi(int(roundf((lp.x + map_size * 0.5) / map_size * (m - 1))), 0, m - 1)
	var j := clampi(int(roundf((lp.z + map_size * 0.5) / map_size * (m - 1))), 0, m - 1)
	var a := _splat0.get_pixel(i, j)
	var b := _splat1.get_pixel(i, j)
	var w := [a.r, a.g, a.b, a.a, b.r, b.g, b.b, b.a]
	if atmosphere and atmosphere._cur.snow > 0.5:
		w[6] = maxf(w[6], 0.8)
	var best := 0
	for q in 8:
		if w[q] > w[best]:
			best = q
	return ["grass", "forest", "rock", "dirt", "sand", "gravel", "snow", "dry"][best]


func get_places() -> Array:
	var out := []
	for pl in places:
		var pp: Vector2 = pl.get("pos", Vector2.ZERO)
		out.append({"name": str(pl.get("name", "")), "icon": int(pl.get("icon", 0)),
			"position": to_global(Vector3(pp.x, height_at(pp.x, pp.y), pp.y))})
	return out


func get_place(place_name: String) -> Vector3:
	for pl in get_places():
		if pl.name == place_name:
			return pl.position
	return Vector3.INF


## Gathered rocks, holes, the clock and the spawned_player, ready to save.
func get_state() -> Dictionary:
	var st := {"version": 1, "harvested": harvested.duplicate(true), "dug": dug.duplicate(true)}
	if atmosphere:
		st["time_of_day"] = float(atmosphere.settings.get("time_of_day", time_of_day))
		st["weather"] = int(atmosphere.settings.get("weather", weather))
	if spawned_player:
		st["player"] = spawned_player.global_transform
	return st


## Puts back a state from get_state(). Call it right after the scene starts.
func set_state(st: Dictionary) -> void:
	var plants := get_node_or_null("Plants and rocks")
	for h in st.get("harvested", []):
		if str(h[0]) != "rock":
			continue
		harvested.append(h)
		if plants:
			VistaHarvest.hide_instance(plants, h[0], h[1])
		var col := get_node_or_null("Collision")
		if col:
			for body in col.get_children():
				if body.has_meta("harvest_body"):
					for cs in body.get_children():
						if cs.has_meta("origin") and (cs.get_meta("origin") as Vector3).distance_squared_to(h[1]) < 0.01:
							cs.queue_free()
	for d in st.get("dug", []):
		dug.append(d)
		_dig_local(d[0], d[1], d[2])
	if atmosphere and st.has("time_of_day"):
		atmosphere.set_clock(float(st.time_of_day), int(st.get("weather", weather)))
	if spawned_player and st.has("player"):
		spawned_player.global_transform = st.player


func save_state(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_var(get_state())
	return OK


func load_state(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var st = FileAccess.open(path, FileAccess.READ).get_var()
	if not (st is Dictionary):
		return ERR_FILE_CORRUPT
	set_state(st)
	return OK


func _tick_places(delta: float) -> void:
	_place_t -= delta
	if _place_t > 0.0 or places.is_empty():
		return
	_place_t = 0.4
	var who: Node3D = _tracked if _tracked else spawned_player
	if who == null:
		return
	var lp := to_local(who.global_position)
	for pl in places:
		var nm := str(pl.get("name", ""))
		var d := Vector2(lp.x, lp.z).distance_to(pl.get("pos", Vector2.ZERO))
		if d < place_radius and not _near_places.has(nm):
			_near_places[nm] = true
			place_reached.emit(nm)
		elif d > place_radius * 1.5 and _near_places.has(nm):
			_near_places.erase(nm)
			place_left.emit(nm)


func ground_softness(lp: Vector3) -> float:
	if _splat0 == null or _splat1 == null:
		return 0.3
	var m := _splat0.get_width()
	var i := clampi(int(roundf((lp.x + map_size * 0.5) / map_size * (m - 1))), 0, m - 1)
	var j := clampi(int(roundf((lp.z + map_size * 0.5) / map_size * (m - 1))), 0, m - 1)
	var a := _splat0.get_pixel(i, j)
	var b := _splat1.get_pixel(i, j)
	var wet := _edges.get_pixel(i, j).r if _edges else 0.0
	var snow := b.b
	if atmosphere:
		snow = maxf(snow, atmosphere._cur.snow)
	return clampf(maxf(maxf(snow * 1.1, b.r), maxf(a.a * 0.8 + wet * 0.3, a.g * 0.35)), 0.0, 1.0)

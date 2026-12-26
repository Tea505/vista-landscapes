@tool
class_name VistaWorldStreamer
extends Node3D
## An endless (or very large) world: landscape tiles made from one recipe are built around the
## player as they walk and dropped again behind them. Every tile continues the same land, so the
## joins are seamless. In the editor only the middle tile is shown.

signal build_finished
signal tile_loaded(key: Vector2i)
signal tile_unloaded(key: Vector2i)

## The recipe every tile is made from (each tile gets its own place in the same world).
@export var recipe: VistaRecipe:
	set(v):
		if recipe and recipe.changed.is_connected(_on_recipe_changed):
			recipe.changed.disconnect(_on_recipe_changed)
		recipe = v
		if recipe and is_inside_tree():
			recipe.changed.connect(_on_recipe_changed)
			_on_recipe_changed()
## How many tiles around the player stay built (1 = a 3 × 3 block).
@export_range(1, 3) var view_tiles := 1
## The node to follow: your character, already in the scene. Empty: Player Scene is spawned.
@export var player: NodePath
## Limit the world to this many tiles from the middle (0 = endless).
@export_range(0, 64) var world_radius := 0
## A new world every time the game starts.
@export var randomize_on_start := false
@export var sounds_in_game := true
@export var wildlife_in_game := true
@export var minimap_in_game := true
@export var loading_screen := true
## Your own loading screen (see VistaLoading). Empty: none.
@export var loading_screen_scene: PackedScene
## F3 in the game: the debug overlay and menu (see VistaDebug).
@export var debug_in_game := true

var tiles := {}
var atmosphere: VistaAtmosphere
## Your character, spawned at the start point when Player is empty (see VistaPlayer).
@export var player_scene: PackedScene
var spawned_player: Node3D
var progress := 0.0
var status := "Starting"
var built_once := false
var building := false
var _water_level := -1000.0
var _queue: Array[Vector2i] = []
var _current: Vector2i = Vector2i(999999, 999999)
var _check_t := 0.0
var _player_node: Node3D
var _ambience: Node3D
var _wildlife: Node3D
var _minimap: CanvasLayer
var _last_q := -1
## Saved changes of tiles that were dropped (gathered rocks, holes), put back when they return.
var tile_states := {}
var _prev_focus := Vector3.INF
var _underwater := false


func _ready() -> void:
	add_to_group("vista_streamer")
	if debug_in_game and not Engine.is_editor_hint():
		VistaDebug.ensure(self)
	if recipe == null:
		recipe = VistaRecipe.new()
		VistaPresets.apply(recipe, "temperate_forest")
	if not Engine.is_editor_hint() and randomize_on_start:
		recipe = recipe.duplicate(true)
		recipe.seed = randi()
		recipe.world_offset = Vector2(randi_range(-40, 40), randi_range(-40, 40)) * recipe.map_size
	if not recipe.changed.is_connected(_on_recipe_changed):
		recipe.changed.connect(_on_recipe_changed)
	atmosphere = VistaAtmosphere.new()
	atmosphere.name = "Atmosphere"
	atmosphere.camera_provider = _camera
	add_child(atmosphere, false, Node.INTERNAL_MODE_BACK)
	if not Engine.is_editor_hint() and loading_screen and loading_screen_scene:
		var ls := VistaLoading.new()
		ls.source = self
		ls.scene = loading_screen_scene
		ls.title = recipe.biome_name if recipe.biome_name != "" else "An endless " + str(VistaPresets.NAMES.get(recipe.preset, "world")).to_lower()
		add_child(ls, false, Node.INTERNAL_MODE_BACK)
	_want(Vector2i.ZERO)


func shared_atmosphere() -> VistaAtmosphere:
	return atmosphere


func tile_size() -> float:
	return float(recipe.map_size) if recipe else 512.0


func _camera() -> Camera3D:
	if Engine.is_editor_hint():
		var ei := Engine.get_singleton("EditorInterface")
		if ei:
			var vp = ei.get_editor_viewport_3d(0)
			if vp:
				return vp.get_camera_3d()
		return null
	return get_viewport().get_camera_3d() if is_inside_tree() else null


func _on_recipe_changed() -> void:
	# rebuild everything from the changed recipe (tiles keep their places)
	for key in tiles.keys():
		var t: VistaLandscape = tiles[key]
		t.replace_recipe(_recipe_for(key))
	_apply_sky()


func _recipe_for(key: Vector2i) -> VistaRecipe:
	var r: VistaRecipe = recipe.duplicate(true)
	r.world_offset = recipe.world_offset + Vector2(key) * tile_size()
	r.seam_sides = 15
	if key != Vector2i.ZERO:
		# hand edits belong to the middle tile only
		r.sculpt_data = PackedByteArray()
		r.sculpt_res = 0
		r.zone_paint = PackedByteArray()
		r.zone_paint_res = 0
		r.paths = [] as Array[PackedVector2Array]
		r.roads = [] as Array[PackedVector2Array]
		r.rivers = [] as Array[PackedVector2Array]
		r.props = []
		r.ponds = [] as Array[Vector3]
		r.features = []
		r.import_data = PackedByteArray()
		if _water_level > -999.0:
			r.water_fill = 0.0
			r.water_level = _water_level
	return r


func _want(key: Vector2i) -> void:
	if tiles.has(key) or key in _queue:
		return
	if world_radius > 0 and maxi(absi(key.x), absi(key.y)) > world_radius:
		return
	_queue.append(key)


func _make_tile(key: Vector2i) -> VistaLandscape:
	var t := VistaLandscape.new()
	t.name = "Tile_%d_%d" % [key.x, key.y]
	t.own_sky_and_light = false
	t.show_surroundings = false
	t.spawn_player_in_game = false
	t.sounds_in_game = false
	t.wildlife_in_game = false
	t.minimap_in_game = false
	t.loading_screen = false
	t.recipe = _recipe_for(key)
	t.position = Vector3(key.x, 0, key.y) * tile_size()
	if tile_states.has(key):
		t.set_state(tile_states[key])
	if key != Vector2i.ZERO:
		# only the middle tile measures the frame rate; the others follow its detail level
		t._fps_checked = true
		var mid: VistaLandscape = tiles.get(Vector2i.ZERO)
		if mid:
			t._auto_q = mid._auto_q
	tiles[key] = t
	t.build_finished.connect(_on_tile_built.bind(key))
	add_child(t, false, Node.INTERNAL_MODE_BACK)
	return t


func _on_tile_built(key: Vector2i) -> void:
	var t: VistaLandscape = tiles.get(key)
	if t == null:
		return
	if key == Vector2i.ZERO and _water_level < -999.0 and t.water_level > -999.0:
		_water_level = t.water_level
	if _player_node and is_instance_valid(_player_node):
		t.track_player(_player_node)
	tile_loaded.emit(key)
	if not built_once:
		built_once = true
		_apply_sky()
		if not Engine.is_editor_hint():
			_start_game()
		build_finished.emit()


func _apply_sky() -> void:
	if atmosphere == null or recipe == null:
		return
	var span := tile_size() * (view_tiles * 2 + 1)
	var mid: VistaLandscape = tiles.get(Vector2i.ZERO)
	atmosphere.configure(span, mid._mist_height() if mid and mid.built_once else 30.0)
	var s := {
		"time_of_day": recipe.time_of_day, "season": recipe.season, "weather": recipe.weather,
		"mist": recipe.mist, "fog_distance": recipe.fog_distance, "quality": mid.quality_level() if mid else 2,
		"day_length": recipe.day_length, "weather_changes": recipe.weather_changes, "weather_minutes": recipe.weather_minutes,
	}
	s.merge(recipe.sky_look())
	if mid:
		s["ground_albedo"] = mid.ground_albedo()
	atmosphere.apply(s, true)


func _start_game() -> void:
	_player_node = get_node_or_null(player) as Node3D
	if _player_node == null:
		spawned_player = VistaPlayer.spawn(self, player_scene, spawn_point())
		_player_node = spawned_player
		if _player_node == null:
			# no character at all: a still view, and the world stays where it starts
			_player_node = VistaPlayer.lookout(self, spawn_point())
	for t in tiles.values():
		t.track_player(_player_node)
	if sounds_in_game and recipe.sound_volume > 0.0 and not recipe.sounds.is_empty():
		_ambience = VistaAmbience.new()
		_ambience.source = self
		_ambience.atmosphere = atmosphere
		_ambience.volume = recipe.sound_volume
		_ambience.sounds = recipe.sounds
		_ambience.levels = recipe.sound_levels
		add_child(_ambience, false, Node.INTERNAL_MODE_BACK)
	if wildlife_in_game and recipe.wildlife > 0.0:
		_wildlife = VistaWildlife.new()
		_wildlife.source = self
		_wildlife.atmosphere = atmosphere
		_wildlife.amount = recipe.wildlife
		_wildlife.map_size = tile_size() * (view_tiles * 2 + 1)
		add_child(_wildlife, false, Node.INTERNAL_MODE_BACK)
	if minimap_in_game:
		_minimap = VistaMinimap.new()
		_minimap.source = self
		_minimap.player = _player_node
		add_child(_minimap, false, Node.INTERNAL_MODE_BACK)


func _process(delta: float) -> void:
	if recipe == null:
		return
	# start the next tile when nothing is building (one at a time keeps the game smooth)
	building = false
	for t in tiles.values():
		if t.building or t.is_busy() or not t.built_once:
			building = true
			break
	if not building and not _queue.is_empty():
		var key: Vector2i = _queue.pop_front()
		_make_tile(key)
		building = true
	var total := tiles.size() + _queue.size()
	var done := 0
	for t in tiles.values():
		if t.built_once:
			done += 1
	var mid: VistaLandscape = tiles.get(Vector2i.ZERO)
	if mid and mid._auto_q != _last_q:
		_last_q = mid._auto_q
		for t in tiles.values():
			if t != mid and t.built_once:
				t._auto_q = _last_q
				t._apply_quality()
	if not built_once and mid:
		progress = mid.progress
		status = mid.status
	else:
		progress = float(done) / maxf(total, 1)
		status = "Building %d of %d" % [mini(done + 1, total), total] if building else "Ready"
	if Engine.is_editor_hint() or not built_once:
		return
	_check_underwater()
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = 0.5
	var p := _focus_point()
	var ts := tile_size()
	var key := Vector2i(roundi(p.x / ts), roundi(p.z / ts))
	# look ahead along the way the player is going, so tiles are ready before they are needed
	var ahead := key
	if _prev_focus != Vector3.INF:
		var v := (p - _prev_focus) / 0.5
		var pa := p + Vector3(v.x, 0, v.z) * 8.0
		ahead = Vector2i(roundi(pa.x / ts), roundi(pa.z / ts))
	_prev_focus = p
	var ahead_new := ahead != key and not tiles.has(ahead) and not ahead in _queue
	if key != _current or ahead_new:
		_current = key
		_queue.clear()
		var want := []
		for dj in range(-view_tiles, view_tiles + 1):
			for di in range(-view_tiles, view_tiles + 1):
				want.append(key + Vector2i(di, dj))
				var k2 := ahead + Vector2i(di, dj)
				if maxi(absi(k2.x - key.x), absi(k2.y - key.y)) <= view_tiles + 1 and not k2 in want:
					want.append(k2)
		want.sort_custom(func(a, b): return (a - key).length_squared() < (b - key).length_squared())
		for k in want:
			_want(k)
		# drop tiles well behind the player
		for k in tiles.keys():
			if maxi(absi(k.x - key.x), absi(k.y - key.y)) > view_tiles + 1:
				var t: VistaLandscape = tiles[k]
				if t.built_once:
					var st := t.get_state()
					st.erase("player")
					st.erase("time_of_day")
					st.erase("weather")
					if not (st.harvested as Array).is_empty() or not (st.dug as Array).is_empty():
						tile_states[k] = st
				tiles.erase(k)
				if not t.is_busy():
					t.queue_free()
				else:
					t.build_finished.connect(t.queue_free, CONNECT_ONE_SHOT)
				tile_unloaded.emit(k)


func _focus_point() -> Vector3:
	var node := _player_node
	if node == null or not is_instance_valid(node):
		var cam := _camera()
		if cam == null:
			return Vector3.ZERO
		return global_transform.affine_inverse() * cam.global_position
	return global_transform.affine_inverse() * node.global_position


## The tile under a point in the streamer's space, or null.
func tile_at(lp: Vector3) -> VistaLandscape:
	var ts := tile_size()
	var t: VistaLandscape = tiles.get(Vector2i(roundi(lp.x / ts), roundi(lp.z / ts)))
	return t if t and t.built_once else null


func spawn_point() -> Vector3:
	var t: VistaLandscape = tiles.get(Vector2i.ZERO)
	if t == null:
		return Vector3.ZERO
	return t.position + t.spawn_point()


func height_at(x: float, z: float) -> float:
	var t := tile_at(Vector3(x, 0, z))
	if t == null:
		return 0.0
	return t.height_at(x - t.position.x, z - t.position.z)


func water_surface_at(x: float, z: float) -> float:
	var t := tile_at(Vector3(x, 0, z))
	if t == null:
		return -INF
	return t.water_surface_at(x - t.position.x, z - t.position.z)


## The sound attached to a part of the world (see VistaAmbience.SLOTS), or null.
func sound_for(id: String) -> AudioStream:
	return recipe.sounds.get(id) as AudioStream if sounds_in_game and recipe else null


func sound_level(id: String) -> float:
	return float(recipe.sound_levels.get(id, 1.0)) * recipe.sound_volume if recipe else 0.0


## Where sounds come from, over every loaded map (see VistaLandscape.sound_points).
func sound_points() -> Array:
	var out := []
	for c in get_children():
		if c is VistaLandscape and not (c as VistaLandscape).heights.is_empty():
			for pt in (c as VistaLandscape).sound_points():
				out.append([pt[0], (pt[1] as Vector3) + (c as VistaLandscape).position])
	return out


func ambience_sample(lp: Vector3) -> Dictionary:
	var t := tile_at(lp)
	if t == null:
		return {}
	var d := t.ambience_sample(lp - t.position)
	for k in ["river", "shore"]:
		if d[k] != Vector3.INF:
			d[k] += t.position
	return d


func minimap_info(world_pos: Vector3) -> Dictionary:
	var t := tile_at(global_transform.affine_inverse() * world_pos)
	return t.minimap_info(world_pos) if t else {}


func allow_digging_at(_p: Vector3) -> bool:
	return true



func _check_underwater() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or atmosphere == null:
		return
	var lp := global_transform.affine_inverse() * cam.global_position
	var ws := water_surface_at(lp.x, lp.z)
	var under := ws > -INF and lp.y < ws - 0.05
	if under != _underwater:
		_underwater = under
		atmosphere.set_underwater(under, recipe.water_color)


func surface_at(lp: Vector3) -> String:
	var t := tile_at(lp)
	return t.surface_at(lp - t.position) if t else "grass"


func ground_softness(lp: Vector3) -> float:
	var t := tile_at(lp)
	return t.ground_softness(lp - t.position) if t else 0.0


## Named places of the middle tile, in world space.
func get_places() -> Array:
	var t: VistaLandscape = tiles.get(Vector2i.ZERO)
	return t.get_places() if t else []


## The whole world's changes (every tile, the clock and the player), ready to save.
func get_state() -> Dictionary:
	var all := tile_states.duplicate(true)
	for k in tiles:
		var t: VistaLandscape = tiles[k]
		if t.built_once:
			var st := t.get_state()
			st.erase("player")
			all[k] = st
	var out := {"version": 1, "tiles": all}
	if atmosphere:
		out["time_of_day"] = float(atmosphere.settings.get("time_of_day", recipe.time_of_day))
		out["weather"] = int(atmosphere.settings.get("weather", recipe.weather))
	if _player_node and is_instance_valid(_player_node):
		out["player"] = _player_node.global_transform
	return out


func set_state(st: Dictionary) -> void:
	tile_states = (st.get("tiles", {}) as Dictionary).duplicate(true)
	for k in tiles:
		if tile_states.has(k):
			tiles[k].set_state(tile_states[k])
	if atmosphere and st.has("time_of_day"):
		atmosphere.set_clock(float(st.time_of_day), int(st.get("weather", recipe.weather)))
	if st.has("player"):
		var apply_player := func():
			if _player_node and is_instance_valid(_player_node):
				_player_node.global_transform = st.player
		if built_once:
			apply_player.call()
		else:
			build_finished.connect(apply_player, CONNECT_ONE_SHOT)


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

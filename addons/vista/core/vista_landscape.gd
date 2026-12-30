@tool
@icon("res://addons/vista/icon.svg")
class_name VistaLandscape
extends Node3D
## A whole landscape rebuilt from a small recipe. Add one with the Landscape dock, or add
## this node yourself and press Create landscape.

signal build_started
var _job_t0 := 0
signal build_finished
## A rock was picked up in game.
signal rock_gathered(position: Vector3)
## The weather changed by itself in game (index: 0 clear … 5 snow).
signal weather_changed(index: int)
## Evening and morning in game (when the day length is set).
signal night_fell
signal day_broke
## The tracked player came near a named place (see the Places tool), or left it again.
signal place_reached(place_name: String)
signal place_left(place_name: String)
## The navigation mesh for your NPCs is ready (when Navigation In Game is on).
signal navigation_ready(region: NavigationRegion3D)

var CHUNK := 128.0
const WALK_REQUEST := "user://vista_walk_request"
const SHADERS := "res://addons/vista/shaders/"

@export var recipe: VistaRecipe
## Adds its own sky, sun, fog and weather. Turn off if your scene has its own WorldEnvironment.
@export var own_sky_and_light := true
## Continues the ground past the map edge so the horizon is not a cliff.
@export var show_surroundings := true
## In the running game, puts your Player Scene at the start point if the scene has no camera.
@export var spawn_player_in_game := true
## Your character: a scene of your own whose root is a Node3D. Vista has no character of
## its own (see VistaPlayer for what it does with yours; the demo project's res://player/
## is an example). Empty: nothing is spawned; put your character in the scene yourself.
@export var player_scene: PackedScene
## (the name this had before version 0)
var spawn_walker_in_game: bool:
	set(v): spawn_player_in_game = v
	get: return spawn_player_in_game
## In the running game, adds ground, trunk and rock collision.
@export var collision_in_game := true
## How far from the player tree trunks, rocks and deadwood have collision, in metres. 0:
## everywhere on the map, made once when the game starts. Above 0: only that near the
## player and any node given to collide_near(), made and freed as they move (see
## VistaNearCollision): a big map then starts much sooner and holds far less in memory.
## -1 picks for you: everywhere on maps under 2 km, 60 m on bigger ones. The ground itself
## always has collision everywhere.
@export var obstacle_reach := -1.0
## In the running game, hills hide what lies behind them: trees, rocks and ground covered
## by a ridge are not drawn. (Turns on occlusion culling for the game's viewport.) Off by
## default: on the bundled landscapes it saved under 1% of the triangles, because trees
## stand in blocks 128 m wide and a block is skipped only when all of it is hidden. Worth
## trying on a land of deep, narrow valleys.
@export var occlusion_in_game := false
## In the running game, a freshly built landscape is put in place over several frames
## instead of in one long one (so a tile arriving in an endless world does not hitch).
@export var spread_placing := true
## In the running game, lets dig() change the ground. Off unless you switch it on (since
## 2.51; it was on): the land is shaped in the editor, and a game that wants its player
## to dig says so here.
@export var allow_digging := false
## In the running game, grass is trampled and soft ground takes footprints.
@export var trails_in_game := true
## Rocks can be picked up in game (call harvest_hit from your character). Trees cannot be
## chopped down: they stand for good.
@export var harvest_in_game := true
## Plays the sounds you attached in the Vista Sounds panel (Vista has none of its own).
@export var sounds_in_game := true
## Birds, butterflies and fish near the camera.
@export var wildlife_in_game := true
## A small map in the corner (M switches size).
@export var minimap_in_game := true
## Shows your loading screen (loading_screen_scene) while the landscape builds when the game starts.
@export var loading_screen := true
## Your own loading screen: any scene. See VistaLoading for what it is told (progress, status,
## the landscape's name) and the demo project's res://loading/ for an example. Empty: none.
@export var loading_screen_scene: PackedScene
## Builds a navigation mesh in the background when the game starts, so NavigationAgent3D works
## on the landscape without baking (see the navigation_ready signal).
@export var navigation_in_game := false
## Shows the named places as markers in the game too (they always show in the editor).
@export var place_markers_in_game := false
## Invisible walls along the map's edges, as high as the sky, so the player cannot walk,
## swim or fly off the map. The sides joined to a neighbouring map (seam_sides) stay open.
## Made with the ground's collision (and kept in a baked scene).
@export var map_boundary := true:
	set(v):
		map_boundary = v
		if is_inside_tree() and _collision:
			_place_boundary(_collision)
## Draws the play area's edge on the ground in the game as well (it is always drawn in the editor).
@export var show_play_area_in_game := false
## In the game, keeps the frame rate at or above this many frames a second by drawing the
## 3D picture at a lower resolution where the view is heavy (scaled up to the screen with
## FSR, see hold_upscaler), and back at full resolution where it is light. The lights, shadows and effects
## are not changed, only how many pixels they are worked out for; tree and ground detail
## follow the resolution (see _check_lod_scale). 0: off, the render scale is left as the
## project sets it. Only the first landscape in the scene steers it.
@export_range(0, 360) var hold_frame_rate := 0
## The lowest render scale hold_frame_rate goes down to (0.67 is FSR's "quality", 0.59 its
## "balanced").
@export_range(0.5, 1.0, 0.01) var hold_min_scale := 0.67
## How close the player must come for place_reached.
@export var place_radius := 10.0
## In the game, F3 shows the debug overlay and menu (frame times, draw calls, what is drawn,
## and a measurement of what each part of the world costs). See VistaDebug.
@export var debug_in_game := true
@export_group("Random world")
## A new world every time the game starts: a fresh seed, and a landscape picked from the list (if any).
@export var randomize_on_start := false
## Preset ids to pick from, e.g. temperate_forest, island_chain. Empty keeps the current landscape.
@export var random_presets: PackedStringArray = []
@export_group("")

# ---------------------------------------------------------------- data
var n := 0
var size := 512.0
var heights := PackedFloat32Array()
var base := PackedFloat32Array()
var base_key := ""
var sculpt := PackedFloat32Array()
var zone_paint := PackedByteArray()
var masks := {}
var scatter := {}
## What stands past the map's edge (see VistaEdge): {kind: {chunk key: buffer}} like
## `scatter`, with chunk keys outside the map. For looking at only.
var outskirts := {}
var river_surfaces := []
var water_level := -1000.0
var chunk_range := {}
var last_snapshot := {}
var roads := []
var ponds := []
var overview: Image
var auto_reason := ""
var _auto_q := -1
# With the detail on Auto, the running game checks its own frame rate (see _probe_frame_rate).
var _probe_n := 0
var _probe_from := 0
var _probe_left := 2
## How long each part of the last build took, in microseconds: land, water, ground, scatter,
## trees, finish (all on the worker thread) and place (on the main thread).
var build_times := {}
## Keeps the shaped ground between builds, so changing only the details (trees, rocks,
## plants) skips the slow part. Turn off to work everything out again on every build.
var reuse_ground := true
var _kept_ground := {}
var _placing := false
var _occluder: OccluderInstance3D

# ---------------------------------------------------------------- render resources
var hm_image: Image
var hm_tex: ImageTexture
var splat0_tex: ImageTexture
var splat1_tex: ImageTexture
var edges_tex: ImageTexture
var _terrain_layout := 0
var _collide_near: Array = []
var _edge_shape := {}
var layer_arrays := []
var _layer_key := ""
var mats := {}

# ---------------------------------------------------------------- nodes (internal, never saved)
var _terrain: Node3D
var _water: Node3D
var _scatter: Node3D
var _grass: MultiMeshInstance3D
var _grass_field := VistaGrassField.new()
var _grass_flush := false
var _ground_info: VistaGroundInfo
var _hole_key := 0
var _ring_center := Vector2(INF, INF)
var _props: Node3D
var _collision: Node3D
var atmosphere: VistaAtmosphere
var spawned_player: Node3D
var trails: VistaTrails
var _roads: Node3D
var _features: Node3D
var _ground_shape: HeightMapShape3D
var _coll_data := PackedFloat32Array()
var _zone_img: Image
var _zone_tex: ImageTexture
var _sky_source: VistaLandscape
var _fps_time := 0.0
var _fps_frames := 0
var _fps_checked := false

# ---------------------------------------------------------------- build state
var _task := -1
var _job := {}
var _pending_stage := 99
var _debounce := -1.0
var progress := 0.0
var status := ""
var building := false
var built_once := false
var _stroke_rect := Rect2i()
var _walk_forced := false
var _walk_from := Vector3.INF
var _shared_atmo: VistaAtmosphere
var harvested := []
var ambience: Node3D
var wildlife: Node3D
var minimap: CanvasLayer
var _tracked: Node3D
## Holes dug in game: each [Vector2 (x, z), radius, depth]. Kept through rebuilds and in get_state().
var dug := []
var nav_region: NavigationRegion3D
var _nav_task := -1
var _nav_mesh: NavigationMesh
var _nav_geo: NavigationMeshSourceGeometryData3D
var _pending_state := {}
var _places_node: Node3D
var _near_places := {}
var _place_t := 0.0
var _was_night := -1


func _ready() -> void:
	# (the native maths library, loaded here on the main thread if the project's list of
	# extensions does not have it yet; the builds run on other threads)
	VistaFast.native()
	# (meshes with lighter versions change to them at 2 pixels of difference, not 1)
	if not Engine.is_editor_hint():
		get_viewport().mesh_lod_threshold = maxf(get_viewport().mesh_lod_threshold, 2.0)
	set_notify_transform(true)
	add_to_group("vista_landscape")
	if debug_in_game and not Engine.is_editor_hint() and not _is_streamed_tile():
		VistaDebug.ensure(self)
	if recipe == null:
		recipe = VistaRecipe.new()
		VistaPresets.apply(recipe, "temperate_forest")
	_ensure_nodes()
	_load_edits_from_recipe()
	_watch_zones()
	if not Engine.is_editor_hint() and FileAccess.file_exists(WALK_REQUEST):
		_walk_forced = true
		# "walk x z yaw": start under the editor camera, facing where it looked
		var req := FileAccess.get_file_as_string(WALK_REQUEST).split(" ", false)
		if req.size() >= 4 and req[0] == "walk":
			_walk_from = Vector3(float(req[1]), float(req[3]), float(req[2]))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(WALK_REQUEST))
	if not Engine.is_editor_hint():
		if randomize_on_start:
			var preset := ""
			if random_presets.size() > 0:
				preset = random_presets[randi() % random_presets.size()]
			generate_random(preset, randi())
			return
		if loading_screen:
			_show_loading()
	request_rebuild(0, true)


func _is_streamed_tile() -> bool:
	return get_parent() != null and get_parent().is_in_group("vista_streamer")


func _show_loading() -> void:
	if loading_screen_scene == null:
		return
	var ls := VistaLoading.new()
	ls.source = self
	ls.scene = loading_screen_scene
	ls.title = recipe.biome_name if recipe.biome_name != "" else str(VistaPresets.NAMES.get(recipe.preset, "A landscape of your own"))
	add_child(ls, false, Node.INTERNAL_MODE_BACK)


## Makes a new world from a preset (empty keeps the current landscape type) and a seed (-1: random).
## Hand edits (sculpting, painted zones, drawn lines, props) are dropped because they belong to the old world.
func generate_random(preset: String = "", new_seed: int = -1) -> void:
	var r: VistaRecipe = recipe.duplicate(true) if recipe else VistaRecipe.new()
	if preset != "":
		VistaPresets.apply(r, preset)
	r.seed = new_seed if new_seed >= 0 else randi()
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
	harvested.clear()
	dug.clear()
	if not Engine.is_editor_hint() and loading_screen and (not built_once or randomize_on_start):
		_show_loading()
	replace_recipe(r)


var _leaving := false   # leaving the scene: the worker gives up (read by the worker)

func _exit_tree() -> void:
	if _task >= 0:
		# (a landscape still being made is given up: its worker stops at the next step,
		# and the trees it was painting are left for another time)
		_leaving = true
		VistaTrees.halt = true
		VistaJobs.finish(_task)
		VistaTrees.halt = false
		_leaving = false
		_task = -1
	if _nav_task >= 0:
		VistaJobs.finish(_nav_task)
		_nav_task = -1
	_grass_field.stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_update_land_matrix()


# ================================================================== public API
func create(preset: String) -> void:
	if recipe == null:
		recipe = VistaRecipe.new()
	var keep_seed := recipe.seed
	VistaPresets.apply(recipe, preset)
	recipe.seed = keep_seed
	sculpt = PackedFloat32Array()
	zone_paint = PackedByteArray()
	base_key = ""
	request_rebuild(0, true)


func replace_recipe(r: VistaRecipe) -> void:
	# the sounds you attached stay with the landscape when its land is replaced
	if recipe and r and r.sounds.is_empty() and not recipe.sounds.is_empty():
		r.sounds = recipe.sounds.duplicate()
		r.sound_levels = recipe.sound_levels.duplicate()
	recipe = r
	_watch_zones()
	_load_edits_from_recipe()
	base_key = ""
	_layer_key = ""
	request_rebuild(0, true)


## Draws an editor guide line (paths and rivers being drawn). Points in local space.
var _line_node: MeshInstance3D
func show_line(points: PackedVector3Array, color: Color) -> void:
	show_lines([{"pts": points, "color": color}] if points.size() > 0 else [])


## Draws several guide lines with a cross at every point. Each entry: {"pts": PackedVector3Array
## (local space), "color": Color, "sel": index of a highlighted point or -1}.
func show_lines(lines: Array) -> void:
	if _line_node == null:
		_line_node = MeshInstance3D.new()
		_line_node.mesh = ImmediateMesh.new()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.no_depth_test = true
		m.vertex_color_use_as_albedo = true
		m.render_priority = 10
		_line_node.material_override = m
		_line_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_line_node, false, Node.INTERNAL_MODE_BACK)
	var im: ImmediateMesh = _line_node.mesh
	im.clear_surfaces()
	var any := false
	for ln in lines:
		if (ln.pts as PackedVector3Array).size() > 0:
			any = true
	if not any:
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for ln in lines:
		var points: PackedVector3Array = ln.pts
		var color: Color = ln.color
		var sel: int = ln.get("sel", -1)
		for i in points.size():
			var p := points[i]
			p.y = height_at(p.x, p.z)
			var big := 2.0 if i == sel else 0.8
			var col := Color(1, 1, 1) if i == sel else color
			for o in [Vector3(big, 0, 0), Vector3(0, 0, big), Vector3(0, big, 0)]:
				im.surface_set_color(col)
				im.surface_add_vertex(p - o + Vector3(0, 0.3, 0))
				im.surface_set_color(col)
				im.surface_add_vertex(p + o + Vector3(0, 0.3, 0))
			if i > 0:
				var a := points[i - 1]
				var segs := maxi(1, int(Vector2(a.x - p.x, a.z - p.z).length() / 2.0))
				for sg in segs:
					var q0 := a.lerp(p, float(sg) / segs)
					var q1 := a.lerp(p, float(sg + 1) / segs)
					q0.y = height_at(q0.x, q0.z) + 0.4
					q1.y = height_at(q1.x, q1.z) + 0.4
					im.surface_set_color(color)
					im.surface_add_vertex(q0)
					im.surface_set_color(color)
					im.surface_add_vertex(q1)
	im.surface_end()


func set_param(prop: String, value: Variant) -> void:
	if recipe == null:
		return
	recipe.set(prop, value)
	if prop == "custom_zones":
		_watch_zones()
	var stage := VistaRecipe.stage_of(prop)
	if prop in ["ground_textures", "ground_normals"]:
		_layer_key = ""
	if prop == "quality":
		_auto_q = -1
		_apply_quality()
	elif prop in ["road_look", "bridge_look"]:
		_build_roads()
	if stage == 2:
		apply_live(true)
	else:
		request_rebuild(stage)


func request_rebuild(stage: int, immediate: bool = false) -> void:
	_pending_stage = mini(_pending_stage, stage)
	_debounce = 0.0 if immediate else 0.15
	set_process(true)


## In the game, the grass and small plants of the whole map are worked out before play
## begins and kept, so walking only shows and hides patches and nothing is worked out
## while playing. Off: each patch is worked out as the camera nears it (less memory, a
## shorter load). Maps whose grass would take more than `build_all_budget_mb` of memory
## are made as you go whatever this says.
@export var build_all_first := true
## Ferns, broad-leaved plants, forbs, dandelions and grass tufts as scanned plants (leaf
## cards cut out of photographs) in place of the ones built from coloured triangles; and
## scanned stones, sticks and pieces of bark on the ground.
@export var scanned_plants := true
## Fallen logs, stumps, branches and cliff faces as scans, in place of the built ones
## (from Medium graphics up).
@export var scanned_props := true
## Worker threads the up-front work may use. One leaves the rest of the machine to the game.
@export_range(1, 8) var build_threads := 1
@export var build_all_budget_mb := 600.0

var _prepare_total := 0
var _scan_turn := 0
var _scan_full := 0
var _scan_skip := false
var _scan_full_i := 0
## The materials of the scanned props, by photograph (see VistaScanProps).
var _scan_mats := {}


## Whether the up-front work on the whole map is still going on (a loading screen waits
## for it; VistaLoading does).
func still_preparing() -> bool:
	return _grass_field.keep_all and _grass_field.core_left > 0


## How far the up-front work is, 0 to 1.
func preparing_progress() -> float:
	if _prepare_total <= 0 or not _grass_field.keep_all:
		return 1.0
	return clampf(1.0 - float(_grass_field.core_left) / float(_prepare_total), 0.0, 1.0)


func is_busy() -> bool:
	return _task >= 0 or _pending_stage < 99 or _placing


func height_at(x: float, z: float) -> float:
	if heights.is_empty():
		return 0.0
	return VistaHeightfield.sample(heights, n, size, x, z)


## The ground's normal at a local x, z (up on level ground).
func normal_at(x: float, z: float) -> Vector3:
	if heights.is_empty():
		return Vector3.UP
	var e := size / float(n - 1)
	return Vector3(height_at(x - e, z) - height_at(x + e, z), 2.0 * e, height_at(x, z - e) - height_at(x, z + e)).normalized()


## The ground's height at many local points at once (each a Vector2 of x, z): the same
## numbers as height_at gives one by one, in one call (in C++ where the native library
## is loaded). For placing many things, or for a crowd that asks where the ground is.
func heights_at(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if heights.is_empty():
		out.resize(points.size())
		return out
	var nat := VistaFast.native4()
	if nat:
		return nat.heights_at(heights, n, size, points)
	out.resize(points.size())
	for k in points.size():
		out[k] = VistaHeightfield.sample(heights, n, size, points[k].x, points[k].y)
	return out


## The ground's normal at many local points at once: normal_at for each.
func normals_at(points: PackedVector2Array) -> PackedVector3Array:
	var nat := VistaFast.native4()
	if nat and not heights.is_empty():
		return nat.normals_at(heights, n, size, points)
	var out := PackedVector3Array()
	out.resize(points.size())
	for k in points.size():
		out[k] = normal_at(points[k].x, points[k].y)
	return out


## The ground's slope in degrees at a local x, z (0 level, 90 a wall).
func slope_at(x: float, z: float) -> float:
	return rad_to_deg(acos(clampf(normal_at(x, z).y, 0.0, 1.0)))


## Ray in world space. Returns a world-space hit or null.
func raycast(from: Vector3, dir: Vector3) -> Variant:
	var inv := global_transform.affine_inverse()
	var lf := inv * from
	var ld := (inv.basis * dir).normalized()
	var hit = VistaHeightfield.raycast(heights, n, size, lf, ld)
	if hit == null:
		return null
	return global_transform * (hit as Vector3)


func set_brush(local_pos: Vector3, radius: float, on: bool, color: Color = Color(1.0, 0.75, 0.2), square: bool = false) -> void:
	if mats.has("terrain"):
		mats.terrain.set_shader_parameter("brush", Vector4(local_pos.x, local_pos.z, radius, (2.0 if square else 1.0) if on else 0.0))
		mats.terrain.set_shader_parameter("brush_color", color)


func zone_at(x: float, z: float) -> int:
	if masks.is_empty():
		return -1
	var m: int = masks.m
	var i := clampi(int(roundf((x + size * 0.5) / masks.cell)), 0, m - 1)
	var j := clampi(int(roundf((z + size * 0.5) / masks.cell)), 0, m - 1)
	return masks.zone[j * m + i]


# ---------------------------------------------------------------- sculpting
func begin_stroke() -> PackedFloat32Array:
	if sculpt.size() != n * n:
		sculpt = PackedFloat32Array()
		sculpt.resize(n * n)
	_stroke_rect = Rect2i()
	return sculpt.duplicate()


func sculpt_dab(mode: int, local_pos: Vector3, radius: float, strength: float, flatten_to: float, terrace_step: float, dt: float,
		fall: int = 0, square: bool = false) -> void:
	if heights.is_empty():
		return
	var rect := VistaHeightfield.brush(sculpt, heights, n, size, mode, Vector2(local_pos.x, local_pos.z), radius, strength, flatten_to, terrace_step, dt, fall, square)
	_touched(rect)


func _touched(rect: Rect2i) -> void:
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	_stroke_rect = rect if _stroke_rect.size == Vector2i.ZERO else _stroke_rect.merge(rect)
	for j in range(rect.position.y, rect.end.y):
		for i in range(rect.position.x, rect.end.x):
			hm_image.set_pixel(i, j, Color(heights[j * n + i], 0, 0))
	hm_image.generate_mipmaps()
	hm_tex.update(hm_image)
	_grass_land_changed(rect)
	_draw_ground_info()


## Presses a whole landform (VistaHeightfield.STAMP_*) into the ground. Use between
## begin_stroke() and end_stroke() like a brush.
func apply_stamp(kind: int, local_pos: Vector3, radius: float, height: float) -> void:
	if heights.is_empty():
		return
	_touched(VistaHeightfield.stamp(sculpt, heights, n, size, kind, Vector2(local_pos.x, local_pos.z), radius, height, water_level, randi()))


## An even slope between two local points (heights taken from the ground there), width in metres.
func apply_ramp(a: Vector3, b: Vector3, width: float) -> void:
	if heights.is_empty():
		return
	var a3 := Vector3(a.x, height_at(a.x, a.z), a.z)
	var b3 := Vector3(b.x, height_at(b.x, b.z), b.z)
	_touched(VistaHeightfield.ramp(sculpt, heights, n, size, a3, b3, width))


# ---------------------------------------------------------------- painted lakes
var _lake_mask := PackedByteArray()


## Marks where a painted lake goes (shown in blue until the stroke ends).
func lake_paint(local_pos: Vector3, radius: float, square: bool = false) -> void:
	if heights.is_empty():
		return
	if _lake_mask.size() != n * n:
		_lake_mask = PackedByteArray()
		_lake_mask.resize(n * n)
		set_zone_overlay(true)
	var sp := size / float(n - 1)
	var ci := (local_pos.x + size * 0.5) / sp
	var cj := (local_pos.z + size * 0.5) / sp
	var rc := radius / sp
	for j in range(maxi(int(cj - rc), 0), mini(int(cj + rc) + 1, n)):
		for i in range(maxi(int(ci - rc), 0), mini(int(ci + rc) + 1, n)):
			var d := maxf(absf(i - ci), absf(j - cj)) if square else Vector2(i - ci, j - cj).length()
			if d <= rc:
				_lake_mask[j * n + i] = 1
	# preview on the overlay (mask resolution)
	if _zone_img:
		var m := _zone_img.get_width()
		var cell := size / float(m - 1)
		var mi := (local_pos.x + size * 0.5) / cell
		var mj := (local_pos.z + size * 0.5) / cell
		var mr := radius / cell
		for j in range(maxi(int(mj - mr), 0), mini(int(mj + mr) + 1, m)):
			for i in range(maxi(int(mi - mr), 0), mini(int(mi + mr) + 1, m)):
				var d2 := maxf(absf(i - mi), absf(j - mj)) if square else Vector2(i - mi, j - mj).length()
				if d2 <= mr:
					_zone_img.set_pixel(i, j, Color(0.15, 0.45, 1.0, 0.7))
		if _zone_tex:
			_zone_tex.update(_zone_img)


## Digs the painted lake's bed. Returns {"level", "center"} for the pond to add, or {} if the
## painting could not hold water. Use between begin_stroke() and end_stroke().
func lake_finish(depth: float, shore: float) -> Dictionary:
	if _lake_mask.size() != n * n:
		return {}
	var res := VistaHeightfield.lake_bed(sculpt, heights, n, size, _lake_mask, depth, shore)
	_lake_mask = PackedByteArray()
	set_zone_overlay(false)
	if res.is_empty():
		return {}
	_touched(res.rect)
	return res


## Ends a stroke. Returns the touched rectangle so the caller can store undo data.
func end_stroke() -> Rect2i:
	_store_sculpt_in_recipe()
	request_rebuild(1)
	return _stroke_rect


func get_sculpt_rect(rect: Rect2i, source: PackedFloat32Array = PackedFloat32Array()) -> PackedFloat32Array:
	var src := sculpt if source.is_empty() else source
	var out := PackedFloat32Array()
	for j in range(rect.position.y, rect.end.y):
		for i in range(rect.position.x, rect.end.x):
			out.append(src[j * n + i])
	return out


func set_sculpt_rect(rect: Rect2i, data: PackedFloat32Array) -> void:
	if sculpt.size() != n * n:
		sculpt.resize(n * n)
	var k := 0
	for j in range(rect.position.y, rect.end.y):
		for i in range(rect.position.x, rect.end.x):
			sculpt[j * n + i] = data[k]
			k += 1
	_store_sculpt_in_recipe()
	request_rebuild(1, true)


func clear_sculpt() -> void:
	sculpt = PackedFloat32Array()
	_store_sculpt_in_recipe()
	request_rebuild(1, true)


func _store_sculpt_in_recipe() -> void:
	var any := false
	for v in sculpt:
		if v != 0.0:
			any = true
			break
	if not any:
		recipe.sculpt_data = PackedByteArray()
		recipe.sculpt_res = 0
		return
	recipe.sculpt_data = sculpt.to_byte_array().compress(FileAccess.COMPRESSION_ZSTD)
	recipe.sculpt_res = n


# ---------------------------------------------------------------- zone painting
func zone_paint_res() -> int:
	return VistaMasks.mask_res(n)


func get_zone_paint() -> PackedByteArray:
	var m := zone_paint_res()
	if zone_paint.size() != m * m:
		zone_paint = PackedByteArray()
		zone_paint.resize(m * m)
	return zone_paint.duplicate()


## filt (optional): {"slope_min", "slope_max" (degrees), "height_min", "height_max" (metres)} so the
## paint only lands where the ground matches; "square": true for a square tip.
func paint_zone(local_pos: Vector3, radius: float, value: int, filt: Dictionary = {}) -> void:
	var m := zone_paint_res()
	if zone_paint.size() != m * m:
		zone_paint.resize(m * m)
	var cell := size / float(m - 1)
	var ci := (local_pos.x + size * 0.5) / cell
	var cj := (local_pos.z + size * 0.5) / cell
	var rc := radius / cell
	var sq: bool = filt.get("square", false)
	var s0: float = filt.get("slope_min", 0.0)
	var s1: float = filt.get("slope_max", 90.0)
	var h0: float = filt.get("height_min", -1e9)
	var h1: float = filt.get("height_max", 1e9)
	var use_slope := (s0 > 0.0 or s1 < 90.0) and not masks.is_empty() and int(masks.m) == m
	var use_h := h0 > -1e8 or h1 < 1e8
	for j in range(maxi(int(cj - rc), 0), mini(int(cj + rc) + 1, m)):
		for i in range(maxi(int(ci - rc), 0), mini(int(ci + rc) + 1, m)):
			var dd := maxf(absf(i - ci), absf(j - cj)) if sq else Vector2(i - ci, j - cj).length()
			if dd > rc:
				continue
			if use_slope:
				var sl: float = masks.slope[j * m + i]
				if sl < s0 or sl > s1:
					continue
			if use_h:
				var hh := height_at(-size * 0.5 + i * cell, -size * 0.5 + j * cell)
				if hh < h0 or hh > h1:
					continue
			if true:
				zone_paint[j * m + i] = value
				if _zone_img and _zone_img.get_width() == m:
					_zone_img.set_pixel(i, j, zone_color(value - 1) if value > 0 else Color(0, 0, 0, 0))
	if _zone_tex and _zone_img:
		_zone_tex.update(_zone_img)


const ZONE_COLORS := [Color(0.75, 0.9, 0.35), Color(0.1, 0.45, 0.12), Color(0.6, 0.55, 0.25), Color(0.55, 0.55, 0.58),
	Color(0.95, 0.85, 0.55), Color(0.3, 0.6, 0.55), Color(0.8, 0.85, 0.95), Color(0.85, 0.5, 0.3)]


## Shows painted zones as a tint on the ground (used while the zone tool is active).
## Overlay colour of a zone id (built-in zones 0..7, your own zones from 8).
func zone_color(id: int) -> Color:
	if id < ZONE_COLORS.size():
		return ZONE_COLORS[id]
	var ci := id - ZONE_COLORS.size()
	if recipe and ci < recipe.custom_zones.size() and recipe.custom_zones[ci]:
		var c: Color = recipe.custom_zones[ci].color
		return Color(c.r, c.g, c.b, 0.6)
	return Color(1, 0, 1, 0.6)


## Every zone's name: the built-in ones, then your own.
func zone_names() -> PackedStringArray:
	var out := PackedStringArray(VistaRecipe.ZONE_NAMES)
	if recipe:
		for z in recipe.custom_zones:
			out.append(z.name if z else "(empty)")
	return out


func _watch_zones() -> void:
	if recipe == null:
		return
	for z in recipe.custom_zones:
		if z and not z.changed.is_connected(_on_zone_edited):
			z.changed.connect(_on_zone_edited)


# ---------------------------------------------------------------- painted surface: colour, wetness, holes
var surface_paint := PackedByteArray()     # RGBA per zone-map cell: colour (white = none), wetness
var hole_paint := PackedByteArray()        # 255 where the ground is cut away
## The caves that go into the hillsides (see VistaTunnels), the ground cut away at their
## mouths, and the two kinds of hole together (see holes_all).
var tunnels: Array = []
var _auto_holes := PackedByteArray()
var _holes := PackedByteArray()
var _tunnel_root: Node3D
var _tunnel_boxes: Array = []
var _surface_img: Image
var _surface_tex: ImageTexture
var _hole_img: Image
var _hole_tex: ImageTexture

const PAINT_COLOR := 0
const PAINT_WET := 1
const PAINT_CLEAN := 2      # back to unpainted and dry
const PAINT_HOLE := 3
const PAINT_FILL := 4       # close a hole


func get_surface_paint() -> Array:
	return [surface_paint.duplicate(), hole_paint.duplicate()]


func _ensure_surface() -> void:
	var m := zone_paint_res()
	if surface_paint.size() != m * m * 4:
		surface_paint = PackedByteArray()
		surface_paint.resize(m * m * 4)
		for k in m * m:
			surface_paint[k * 4] = 255
			surface_paint[k * 4 + 1] = 255
			surface_paint[k * 4 + 2] = 255
	if hole_paint.size() != m * m:
		hole_paint = PackedByteArray()
		hole_paint.resize(m * m)


## One dab of the surface brush (local position, radius in metres). mode: PAINT_COLOR
## (toward `color`), PAINT_WET, PAINT_CLEAN, PAINT_HOLE or PAINT_FILL. Shows at once.
func paint_surface(local_pos: Vector3, radius: float, mode: int, color: Color = Color.WHITE, strength: float = 0.5, square: bool = false) -> void:
	_ensure_surface()
	var m := zone_paint_res()
	var cell := size / float(m - 1)
	var ci := (local_pos.x + size * 0.5) / cell
	var cj := (local_pos.z + size * 0.5) / cell
	var rc := maxf(radius / cell, 0.75)
	var cr := int(clampf(color.r, 0.0, 1.0) * 255.0)
	var cg := int(clampf(color.g, 0.0, 1.0) * 255.0)
	var cb := int(clampf(color.b, 0.0, 1.0) * 255.0)
	for j in range(maxi(int(cj - rc), 0), mini(int(cj + rc) + 2, m)):
		for i in range(maxi(int(ci - rc), 0), mini(int(ci + rc) + 2, m)):
			var dd := maxf(absf(i - ci), absf(j - cj)) if square else Vector2(i - ci, j - cj).length()
			if dd > rc:
				continue
			var k := j * m + i
			var f := clampf(strength * (1.0 - smoothstep(0.35, 1.0, dd / rc)), 0.0, 1.0)
			match mode:
				PAINT_COLOR:
					surface_paint[k * 4] = int(lerpf(surface_paint[k * 4], cr, f))
					surface_paint[k * 4 + 1] = int(lerpf(surface_paint[k * 4 + 1], cg, f))
					surface_paint[k * 4 + 2] = int(lerpf(surface_paint[k * 4 + 2], cb, f))
				PAINT_WET:
					surface_paint[k * 4 + 3] = int(minf(surface_paint[k * 4 + 3] + f * 60.0 + 1.0, 255.0))
				PAINT_CLEAN:
					surface_paint[k * 4] = int(lerpf(surface_paint[k * 4], 255.0, f) + 0.9)
					surface_paint[k * 4 + 1] = int(lerpf(surface_paint[k * 4 + 1], 255.0, f) + 0.9)
					surface_paint[k * 4 + 2] = int(lerpf(surface_paint[k * 4 + 2], 255.0, f) + 0.9)
					surface_paint[k * 4 + 3] = int(maxf(surface_paint[k * 4 + 3] - f * 60.0 - 1.0, 0.0))
				PAINT_HOLE:
					hole_paint[k] = 255
				PAINT_FILL:
					hole_paint[k] = 0
	_show_surface()


## Sends the painted surface to the ground and grass materials.
func _show_surface() -> void:
	if mats.is_empty():
		return
	var m := zone_paint_res()
	var have := surface_paint.size() == m * m * 4
	_merge_holes()
	var any_hole := _holes.size() == m * m
	if have:
		_surface_img = Image.create_from_data(m, m, false, Image.FORMAT_RGBA8, surface_paint)
		if _surface_tex and _surface_tex.get_width() == m:
			_surface_tex.update(_surface_img)
		else:
			_surface_tex = ImageTexture.create_from_image(_surface_img)
		mats.terrain.set_shader_parameter("surface_map", _surface_tex)
	mats.terrain.set_shader_parameter("surface_on", 1.0 if have else 0.0)
	if any_hole:
		_hole_img = Image.create_from_data(m, m, false, Image.FORMAT_R8, _holes)
		if _hole_tex and _hole_tex.get_width() == m:
			_hole_tex.update(_hole_img)
		else:
			_hole_tex = ImageTexture.create_from_image(_hole_img)
		for k in ["terrain", "grass"]:
			mats[k].set_shader_parameter("hole_map", _hole_tex)
	for k in ["terrain", "grass"]:
		mats[k].set_shader_parameter("holes_on", 1.0 if any_hole else 0.0)
	# (no grass grows over a hole: the patches are worked out again when the holes change)
	var hole_key := hash(_holes) if any_hole else 0
	if hole_key != _hole_key:
		_hole_key = hole_key
		_grass_land_changed()


## Every hole in the ground: those painted (hole_paint) and those cut for the tunnels'
## mouths, as one map (255 = cut away). Empty when there is none.
func holes_all() -> PackedByteArray:
	return _holes


func _merge_holes() -> void:
	var m := zone_paint_res()
	var painted := hole_paint.size() == m * m and hole_paint.count(0) != m * m
	var cut := _auto_holes.size() == m * m
	if not painted and not cut:
		_holes = PackedByteArray()
	elif not cut:
		_holes = hole_paint
	elif not painted:
		_holes = _auto_holes
	else:
		var both := hole_paint.duplicate()
		for k in m * m:
			if _auto_holes[k] != 0:
				both[k] = 255
		_holes = both


## True where a hole is cut through the ground (local x, z).
func is_hole(x: float, z: float) -> bool:
	var m := zone_paint_res()
	if _holes.size() != m * m:
		return false
	var i := clampi(roundi((x + size * 0.5) / size * (m - 1)), 0, m - 1)
	var j := clampi(roundi((z + size * 0.5) / size * (m - 1)), 0, m - 1)
	return _holes[j * m + i] != 0


func set_surface_paint(data: Array) -> void:
	surface_paint = (data[0] as PackedByteArray).duplicate()
	var holes_changed := hole_paint != (data[1] as PackedByteArray)
	hole_paint = (data[1] as PackedByteArray).duplicate()
	_store_surface_in_recipe()
	_show_surface()
	if holes_changed:
		request_rebuild(1, true)


## Ends a stroke of the surface brush: stores it; holes regrow the plants round them.
func end_surface_stroke(holes_changed: bool) -> void:
	_store_surface_in_recipe()
	if holes_changed:
		request_rebuild(1, true)


func _store_surface_in_recipe() -> void:
	var m := zone_paint_res()
	var plain := true
	if surface_paint.size() == m * m * 4:
		for k in m * m:
			if surface_paint[k * 4] != 255 or surface_paint[k * 4 + 1] != 255 or surface_paint[k * 4 + 2] != 255 or surface_paint[k * 4 + 3] != 0:
				plain = false
				break
	recipe.surface_paint = PackedByteArray() if plain else surface_paint.compress(FileAccess.COMPRESSION_ZSTD)
	recipe.surface_res = 0 if plain else m
	var any := false
	if hole_paint.size() == m * m:
		for v in hole_paint:
			if v != 0:
				any = true
				break
	recipe.holes = hole_paint.compress(FileAccess.COMPRESSION_ZSTD) if any else PackedByteArray()
	recipe.holes_res = m if any else 0


## An editor view of the ground: 0 as it is, 1 contour lines every `step` metres,
## 2 slopes in colour (green walkable, red a cliff). Never saved.
func set_ground_view(mode: int, step: float = 5.0) -> void:
	if mats.is_empty():
		return
	mats.terrain.set_shader_parameter("view_mode", mode)
	mats.terrain.set_shader_parameter("contour_step", maxf(step, 0.25))


func _on_zone_edited() -> void:
	request_rebuild(1)


func set_zone_overlay(on: bool) -> void:
	if mats.is_empty():
		return
	if on:
		var m := zone_paint_res()
		_zone_img = Image.create_empty(m, m, false, Image.FORMAT_RGBA8)
		if zone_paint.size() == m * m:
			for j in m:
				for i in m:
					var v := zone_paint[j * m + i]
					if v > 0:
						_zone_img.set_pixel(i, j, zone_color(v - 1))
		_zone_tex = ImageTexture.create_from_image(_zone_img)
		mats.terrain.set_shader_parameter("zone_overlay", _zone_tex)
	mats.terrain.set_shader_parameter("overlay_on", 1.0 if on else 0.0)


func set_zone_paint(data: PackedByteArray) -> void:
	zone_paint = data.duplicate()
	_store_zone_in_recipe()
	request_rebuild(1, true)


func end_zone_stroke() -> void:
	_store_zone_in_recipe()
	request_rebuild(1, true)


func _store_zone_in_recipe() -> void:
	var any := false
	for v in zone_paint:
		if v != 0:
			any = true
			break
	if not any:
		recipe.zone_paint = PackedByteArray()
		recipe.zone_paint_res = 0
		return
	recipe.zone_paint = zone_paint.compress(FileAccess.COMPRESSION_ZSTD)
	recipe.zone_paint_res = zone_paint_res()


func _load_edits_from_recipe() -> void:
	var nn := recipe.height_res()
	sculpt = PackedFloat32Array()
	if recipe.sculpt_res > 0 and not recipe.sculpt_data.is_empty():
		var raw := recipe.sculpt_data.decompress(recipe.sculpt_res * recipe.sculpt_res * 4, FileAccess.COMPRESSION_ZSTD)
		sculpt = raw.to_float32_array()
		if recipe.sculpt_res != nn:
			sculpt = VistaHeightfield.resample(sculpt, recipe.sculpt_res, nn)
	zone_paint = PackedByteArray()
	var m := VistaMasks.mask_res(nn)
	if recipe.zone_paint_res == m and not recipe.zone_paint.is_empty():
		zone_paint = recipe.zone_paint.decompress(m * m, FileAccess.COMPRESSION_ZSTD)
	surface_paint = PackedByteArray()
	if recipe.surface_res == m and not recipe.surface_paint.is_empty():
		surface_paint = recipe.surface_paint.decompress(m * m * 4, FileAccess.COMPRESSION_ZSTD)
	hole_paint = PackedByteArray()
	if recipe.holes_res == m and not recipe.holes.is_empty():
		hole_paint = recipe.holes.decompress(m * m, FileAccess.COMPRESSION_ZSTD)


# ================================================================== building
func _process(delta: float) -> void:
	if _debounce >= 0.0:
		_debounce -= delta
		if _debounce < 0.0 and _task < 0 and not _placing:
			_start_build()
		elif _debounce < 0.0:
			_debounce = 0.05
	if _task >= 0:
		VistaTreeTextures.serve()
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_apply_result(_job)
	_follow_camera()
	_track_ssr(delta)
	_sync_scans()
	_check_lod_scale()
	_hold_rate(delta)
	_track_sun()
	if _probe_left > 0 and not Engine.is_editor_hint():
		_probe_frame_rate()
	_check_underwater()
	if not Engine.is_editor_hint() and recipe and recipe.quality == VistaRecipe.QUALITY_AUTO and built_once and not _fps_checked:
		_measure_fps(delta)
	if not Engine.is_editor_hint() and built_once:
		_game_tick(delta)


## The scans' materials follow the settings of the material they are a variant of (the
## grass material for plants and litter, the rock material for logs, stumps, cliff faces
## and tunnels: light, season, wet, wind...). One of them a frame, in turn, and only the
## settings seen to change; every half second or so one of them is gone through in full,
## and all of them are after the materials have been set up again (_scan_full).
func _sync_scans() -> void:
	# (every other frame is plenty)
	_scan_skip = not _scan_skip
	if _scan_skip and _scan_full <= 0:
		return
	var follow: Array = []
	for mk in ["plant_photo", "debris_photo"]:
		if mats.get(mk):
			follow.append(mats[mk])
	follow.append_array(_scan_mats.values())
	if follow.is_empty():
		return
	_scan_turn += 1
	var fm: ShaderMaterial = follow[_scan_turn % follow.size()]
	var full := _scan_full > 0
	if full:
		_scan_full -= 1
	elif _scan_turn % 72 == 0:
		_scan_full_i += 1
		fm = follow[_scan_full_i % follow.size()]
		full = true
	if fm.has_meta("solid"):
		VistaPlantScans.sync(fm, mats.grass, full)
	else:
		VistaScanProps.sync_one(fm, mats.rock, full)


func _base_key_of(snap: Dictionary) -> String:
	var parts := []
	for k in VistaRecipe.STAGE_BASE:
		parts.append(str(snap[k]))
	return ",".join(parts)


func _start_build() -> void:
	var stage := _pending_stage
	_pending_stage = 99
	if recipe == null:
		return
	var snap := recipe.snapshot()
	var key := _base_key_of(snap)
	var nn := recipe.height_res()
	if sculpt.size() != 0 and sculpt.size() != nn * nn:
		sculpt = VistaHeightfield.resample(sculpt, int(sqrt(float(sculpt.size()))), nn)
	var m := VistaMasks.mask_res(nn)
	if zone_paint.size() != 0 and zone_paint.size() != m * m:
		zone_paint = PackedByteArray()
	snap["zone_paint"] = zone_paint.compress(FileAccess.COMPRESSION_ZSTD) if zone_paint.size() == m * m else PackedByteArray()
	snap["zone_paint_res"] = m if zone_paint.size() == m * m else 0
	# (the ground pads of the scene: where buildings stand, the land is levelled and cleared)
	snap["pads"] = VistaGroundPad.collect(self)
	_pads_key = hash(snap["pads"])
	# everything that shapes the ground, the water and the zones, as one number: while it
	# stays the same, a rebuild only has to place the details again
	var ground_parts := [key, hash(sculpt)]
	var names: Array = snap.keys()
	names.sort()
	for k in names:
		if not (k in VistaRecipe.STAGE_DETAILS or k in VistaRecipe.STAGE_LIVE or k in VistaRecipe.STAGE_BASE):
			ground_parts.append(k)
			ground_parts.append(hash(snap[k]))
	var ground_key := hash(ground_parts)
	_job = {
		"r": snap,
		"need_base": key != base_key or base.size() != nn * nn,
		"base": base,
		"key": key,
		"sculpt": sculpt.duplicate(),
		"stage": stage,
		"gpu": VistaGpuErosion.available(),
		"ground_key": ground_key,
		"occlusion": occlusion_in_game and not Engine.is_editor_hint(),
		"kept": _kept_ground if _kept_ground.get("key", -1) == ground_key and reuse_ground else {},
		"outskirts": show_surroundings,
		"prev": _kept_ground if reuse_ground else {},
	}
	VistaEdge.warm()
	VistaTextures.warm_up(recipe.ground_textures, recipe.ground_normals)
	if scanned_plants and quality_level() >= 1 and recipe.plant_density > 0.01:
		# (the scanned plants' photographs are got ready on a worker thread meanwhile)
		VistaPlantScans.prepare()
	building = true
	_job_t0 = Time.get_ticks_usec()
	progress = 0.02
	status = "Shaping the land" if _job.need_base else "Growing the details"
	build_started.emit()
	_task = WorkerThreadPool.add_task(_worker.bind(_job), false, "Vista landscape build")


func _set_progress(f: float) -> void:
	progress = f


var _pads_key := hash([])


## A VistaGroundPad of this scene was added, moved, changed or taken away: the land under
## it is shaped again (nothing happens when the pads are as the last build read them).
func pads_changed() -> void:
	if recipe == null or not is_inside_tree() or _leaving:
		return
	if hash(VistaGroundPad.collect(self)) != _pads_key:
		request_rebuild(1)


func _worker(job: Dictionary) -> void:
	var r: Dictionary = job.r
	var sz: float = r.map_size
	var nn: int = VistaRecipe.res_for(sz, int(r.detail))
	var b: PackedFloat32Array
	var times := {}
	var t0 := Time.get_ticks_usec()
	if job.need_base:
		b = VistaHeightfield.generate_base(r, _set_progress, bool(job.gpu))
	else:
		b = job.base
	if _leaving:
		return
	times["land"] = Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	progress = 0.62
	var kept: Dictionary = job.get("kept", {})
	var wl: float
	var h: PackedFloat32Array
	var mk: Dictionary
	var surfaces: Array
	var road_list: Array
	var pond_list: Array
	var ranges: Dictionary
	var ov: PackedByteArray
	var occl: Array = []
	if not kept.is_empty() and not job.need_base:
		# only the details changed: the ground, water and zones are taken as they were
		wl = kept.water_level
		r.water_level = wl
		r.river_width = kept.river_width
		h = (kept.heights as PackedFloat32Array).duplicate()
		mk = (kept.masks as Dictionary).duplicate()
		mk.edges = (kept.edges as PackedByteArray).duplicate()
		surfaces = kept.surfaces
		road_list = kept.roads
		pond_list = kept.ponds
		ranges = kept.ranges
		ov = kept.overview
		occl = kept.get("occluder", [])
		times["water"] = 0
		times["ground"] = 0
		job["kept_used"] = true
	else:
		var made := _shape_ground(job, b, nn, times)
		wl = made.water_level
		h = made.heights
		mk = made.masks
		surfaces = made.surfaces
		road_list = made.roads
		pond_list = made.ponds
		ranges = made.ranges
		ov = made.overview
		occl = made.occluder
		job["keep"] = {"occluder": occl, "key": job.ground_key, "water_level": wl, "river_width": r.river_width, "heights": h.duplicate(),
			"masks": mk, "edges": (mk.edges as PackedByteArray).duplicate(), "surfaces": surfaces, "roads": road_list,
			"ponds": pond_list, "ranges": ranges, "overview": ov}
	t0 = Time.get_ticks_usec()
	# caves that go into the hillsides, and the ground cut away at their mouths (nothing
	# is placed there)
	if _leaving:
		return
	var tunnels := VistaTunnels.find(r, h, nn, mk)
	var tunnel_holes := VistaTunnels.holes(tunnels, h, nn, sz, int(mk.m))
	r["_tunnel_holes"] = VistaTunnels.keep_clear(tunnels, tunnel_holes, sz, int(mk.m))
	var sct := VistaScatter.compute(r, h, nn, mk)
	# a level laid over the map, and the pads buildings stand on: nothing is put outside
	# the one (and its margins) or on the others
	var area := VistaPlayArea.of(r)
	var clear_pads: Array = r.get("pads", [])
	var bare := PackedByteArray()
	var bare_m := 0
	if area != null or not clear_pads.is_empty():
		VistaPlayArea.thin(sct, area, float(r.get("play_area_margin", 60.0)), float(r.get("play_area_trees", 600.0)), clear_pads, sz)
		bare_m = VistaPlayArea.bare_res(sz)
		bare = VistaPlayArea.bare(area, float(r.get("play_area_margin", 60.0)), clear_pads, sz, bare_m)
	# how much of the ground that can grow anything is grass (for the guess of what making
	# all of it up front would take): every third cell of the grass map, bare ground left out
	var grass_mean := 0.6
	var gmask: PackedFloat32Array = mk.get("grass", PackedFloat32Array())
	var gm_m := int(mk.m)
	if gmask.size() == gm_m * gm_m:
		var gsum := 0.0
		var gcount := 0
		for gj in range(0, gm_m, 3):
			var brow := clampi(roundi(float(gj) / (gm_m - 1) * (bare_m - 1)), 0, maxi(bare_m - 1, 0)) * bare_m
			for gi in range(0, gm_m, 3):
				if bare_m > 1 and bare[brow + clampi(roundi(float(gi) / (gm_m - 1) * (bare_m - 1)), 0, bare_m - 1)] != 0:
					continue
				gsum += gmask[gj * gm_m + gi]
				gcount += 1
		if gcount > 0:
			grass_mean = gsum / gcount
	# what stands past the map's edge, so that the edge is not a line
	var beyond := {}
	var edge := VistaEdge.new()
	edge.setup(h, nn, sz, wl, float(r.get("relief", 40.0)), float(r.get("edge_blend", 1.0)), int(r.get("seam_sides", 0)))
	if bool(job.get("outskirts", true)):
		edge.set_rivers(surfaces)
	if bool(job.get("outskirts", true)) and float(r.get("edge_blend", 1.0)) > 0.0:
		var chk := VistaRecipe.chunk_size_for(sz)
		edge.far_cover = float(r.get("edge_cover", 1.0))
		edge.thicket = float(r.get("edge_thicket", 1.0))
		edge.tree_line = float(r.get("tree_line", 1000.0))
		edge.frame = edge.frame_for(chk)
		edge.ring_quads = VistaEdge.ring_quads_for(sz + 2.0 * edge.frame * chk)
		beyond = edge.outskirts(sct, h, wl, chk)
	times["scatter"] = Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	# paint and build the trees in use here, off the main thread
	if _leaving:
		return
	VistaTrees.prepare_for(sct)
	# (and the costly parts of their meshes, so that putting the trees in place is quick)
	VistaTrees.warm_for(sct)
	if float(r.shrub_density) > 0.0:
		VistaTrees.prepare(VistaTrees.bush_for(str(r.preset)))
	if _leaving:
		return
	times["trees"] = Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	var litter: float = float(r.litter_radius) * [1.0, 0.0, 1.8][clampi(int(r.base_look), 0, 2)]
	VistaMasks.add_litter(mk, sct.trees_pos, sz, litter)
	progress = 0.93
	times["finish"] = Time.get_ticks_usec() - t0
	job["times"] = times
	job["result"] = {
		"n": nn, "size": sz, "base": b, "heights": h, "masks": mk, "scatter": sct, "outskirts": beyond, "edge": edge.shape(),
		"surfaces": surfaces, "water_level": wl, "ranges": ranges, "roads": road_list, "overview": ov, "ponds": pond_list,
		"occluder": occl, "tunnels": tunnels, "tunnel_holes": tunnel_holes, "play_area": area, "bare": bare, "bare_m": bare_m, "grass_mean": grass_mean,
	}


## The part of a build that shapes the ground for good: sculpting, paths, roads, rivers and
## ponds cut into the land, then the zones and ground cover worked out from the result.
func _shape_ground(job: Dictionary, b: PackedFloat32Array, nn: int, times: Dictionary) -> Dictionary:
	var r: Dictionary = job.r
	var sz: float = r.map_size
	var t0 := Time.get_ticks_usec()
	var wl: float = r.water_level
	if float(r.water_fill) > 0.0:
		wl = VistaHeightfield.level_for_fill(b, float(r.water_fill))
	r.water_level = wl
	var h := b.duplicate()
	var sc: PackedFloat32Array = job.sculpt
	if sc.size() == nn * nn:
		for k in nn * nn:
			h[k] += sc[k]
	var pads: Array = r.get("pads", [])
	VistaGroundPad.level(h, nn, sz, pads)
	var rdist := PackedFloat32Array(); rdist.resize(nn * nn); rdist.fill(1e9)
	var pdist := PackedFloat32Array(); pdist.resize(nn * nn); pdist.fill(1e9)
	VistaHeightfield.flatten_paths(h, nn, sz, r.paths, float(r.path_width), pdist)
	VistaGroundPad.surface(pdist, nn, sz, pads, float(r.path_width) * 0.5)
	var road_d := PackedFloat32Array(); road_d.resize(nn * nn); road_d.fill(1e9)
	var road_list := VistaHeightfield.build_roads(h, nn, sz, r.roads, float(r.road_width), wl, road_d)
	r["_road_dist"] = road_d
	if r.features.size() > 0:
		var fd := PackedFloat32Array(); fd.resize(nn * nn); fd.fill(1e9)
		var flines := []
		for f in r.features:
			flines.append(f.get("points", PackedVector2Array()))
		VistaHeightfield.line_distance(nn, sz, flines, 4.0, fd)
		r["_feature_dist"] = fd
	var lines := []
	if bool(r.auto_river):
		lines.append(VistaHeightfield.guide_curve(r))
	for l in r.rivers:
		lines.append(l)
	# a river never narrower than a few height samples (it would vanish between them)
	r.river_width = maxf(float(r.river_width), sz / float(nn - 1) * 3.2)
	var surfaces := VistaHeightfield.carve_rivers(h, nn, sz, lines, float(r.river_width), float(r.river_depth), wl, bool(r.river_dry), rdist, int(r.get("seam_sides", 0)))
	VistaHeightfield.find_bridges(road_list, h, nn, sz, wl)
	# ponds and lakes at their own heights
	var pond_list := []
	if r.ponds.size() > 0:
		var pond_level := PackedFloat32Array(); pond_level.resize(nn * nn); pond_level.fill(-1e9)
		for pd_v in r.ponds:
			var pv: Vector3 = pd_v
			var info := VistaHeightfield.pond_cells(h, nn, sz, pv.x, pv.y, pv.z)
			var cells: PackedInt32Array = info.cells
			if cells.is_empty():
				continue
			for c in cells:
				pond_level[c] = maxf(pond_level[c], pv.z)
			pond_list.append({"level": pv.z, "cells": cells, "rect": info.rect})
		r["_pond_level"] = pond_level
	progress = 0.68
	times["water"] = Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	# (with the ground cover of the build before: only the part that differs is worked out)
	var before: Dictionary = job.get("prev", {})
	if before.has("masks") and not bool(job.need_base):
		var pm: Dictionary = (before.masks as Dictionary).duplicate()
		pm["edges"] = before.edges
		r["_prev_masks"] = pm
	var mk := VistaMasks.compute(r, h, nn, rdist, pdist, _set_progress)
	r.erase("_prev_masks")
	r.erase("_road_dist")
	r.erase("_pond_level")
	r.erase("_feature_dist")
	times["ground"] = Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	# height range of each chunk for culling boxes
	var ranges := {}
	var ck := VistaRecipe.chunk_size_for(sz)
	var cn := int(ceil(sz / ck))
	var sp := sz / float(nn - 1)
	for cj in cn:
		for ci in cn:
			var lo := INF
			var hi := -INF
			var i0 := int(ci * ck / sp)
			var i1 := mini(int((ci + 1) * ck / sp) + 1, nn - 1)
			var j0 := int(cj * ck / sp)
			var j1 := mini(int((cj + 1) * ck / sp) + 1, nn - 1)
			var stepc := maxi(1, (i1 - i0) / 32)
			for j in range(j0, j1 + 1, stepc):
				for i in range(i0, i1 + 1, stepc):
					var v := h[j * nn + i]
					lo = minf(lo, v)
					hi = maxf(hi, v)
			ranges[Vector2i(ci, cj)] = Vector2(lo, hi)
	var ov := VistaMasks.overview(mk, sz, wl, 256, float(r.river_width) * 0.5 if not bool(r.river_dry) else -1.0, float(r.road_width) * 0.5)
	var occl: Array = _occluder_surface(h, nn, sz) if bool(job.get("occlusion", false)) else []
	times["ground"] += Time.get_ticks_usec() - t0
	return {"water_level": wl, "heights": h, "masks": mk, "surfaces": surfaces, "roads": road_list, "ponds": pond_list,
		"ranges": ranges, "overview": ov, "occluder": occl}


## A coarse sheet lying wholly under the ground, for hiding what hills cover: each corner
## is the lowest ground of the squares that meet at it, less a margin, so the sheet can
## never rise above the real surface (and so never hides what can be seen).
static func _occluder_surface(h: PackedFloat32Array, nn: int, sz: float) -> Array:
	var cells := 64 if (nn - 1) % 64 == 0 else 32
	var stp := (nn - 1) / cells
	var low := PackedFloat32Array()
	low.resize(cells * cells)
	for cj in cells:
		for ci in cells:
			var v := INF
			for j in range(cj * stp, (cj + 1) * stp + 1):
				var row := j * nn
				for i in range(ci * stp, (ci + 1) * stp + 1):
					v = minf(v, h[row + i])
			low[cj * cells + ci] = v
	var verts := PackedVector3Array()
	var sp := sz / float(cells)
	for j in cells + 1:
		for i in cells + 1:
			var v := INF
			for dj in [-1, 0]:
				for di in [-1, 0]:
					var ci: int = i + int(di)
					var cj: int = j + int(dj)
					if ci >= 0 and cj >= 0 and ci < cells and cj < cells:
						v = minf(v, low[cj * cells + ci])
			verts.append(Vector3(-sz * 0.5 + i * sp, v - 2.5, -sz * 0.5 + j * sp))
	var idx := PackedInt32Array()
	var row_n := cells + 1
	for j in cells:
		for i in cells:
			var a := j * row_n + i
			idx.append_array([a, a + 1, a + row_n, a + 1, a + row_n + 1, a + row_n])
	return [verts, idx, cells]


var _built_parts := {}

## True when a part of the landscape has to be made again: what it is made from (`from`)
## differs from the last time it was made here.
func _part_changed(part: String, from: Array) -> bool:
	var mark := hash(from)
	if _built_parts.get(part) == mark:
		return false
	_built_parts[part] = mark
	return true


func _apply_result(job: Dictionary) -> void:
	if not job.has("result"):
		building = false
		return
	_placing = true
	var res: Dictionary = job.result
	var resized: bool = res.n != n or res.size != size
	n = res.n
	size = res.size
	CHUNK = VistaRecipe.chunk_size_for(size)
	base = res.base
	base_key = job.key
	heights = res.heights
	masks = res.masks
	scatter = res.scatter
	tunnels = res.get("tunnels", [])
	_auto_holes = res.get("tunnel_holes", PackedByteArray())
	_merge_holes()
	play_area = res.get("play_area")
	_area_line = PackedVector2Array()
	_bare = res.get("bare", PackedByteArray())
	_bare_m = int(res.get("bare_m", 0))
	_bare_mark += 1
	_grass_mean = float(res.get("grass_mean", 0.6))
	_show_play_area()
	outskirts = res.get("outskirts", {})
	_edge_shape = res.get("edge", {})
	river_surfaces = res.surfaces
	water_level = res.water_level
	chunk_range = res.ranges
	roads = res.roads
	ponds = res.ponds
	overview = Image.create_from_data(256, 256, false, Image.FORMAT_RGB8, res.overview)
	# (the water mirrors the land in these colours)
	var mirror := overview.duplicate() as Image
	mirror.generate_mipmaps()
	var mirror_tex := ImageTexture.create_from_image(mirror)
	# (and the woods stand in it where they stand on the land)
	var woods: Image = null
	if masks.has("density") and (masks.density as PackedFloat32Array).size() == int(masks.m) * int(masks.m):
		woods = Image.create_from_data(masks.m, masks.m, false, Image.FORMAT_RF, (masks.density as PackedFloat32Array).to_byte_array())
		woods.convert(Image.FORMAT_R8)
		woods.generate_mipmaps()
	var woods_tex: ImageTexture = ImageTexture.create_from_image(woods) if woods else null
	# (and where still water lies, and how high: rivers hand over to it)
	var still: PackedFloat32Array = masks.get("surf", PackedFloat32Array())
	if still.size() == int(masks.m) * int(masks.m) and (water_level > -999.0 or not ponds.is_empty()):
		var lv := still.duplicate()
		for q in lv.size():
			if lv[q] < -99999.0:
				lv[q] = -100000.0
		mats.river.set_shader_parameter("still_tex", ImageTexture.create_from_image(Image.create_from_data(masks.m, masks.m, false, Image.FORMAT_RF, lv.to_byte_array())))
		mats.river.set_shader_parameter("still_on", 1.0)
	else:
		mats.river.set_shader_parameter("still_on", 0.0)
	for k in ["water", "river"]:
		mats[k].set_shader_parameter("land_tex", mirror_tex)
		mats[k].set_shader_parameter("canopy", clampf(recipe.tree_density, 0.0, 1.0) * 2.5)
		mats[k].set_shader_parameter("forest_tex", woods_tex)
		mats[k].set_shader_parameter("canopy_tall", clampf(recipe.tree_density, 0.0, 1.2) * 13.0)
	last_snapshot = job.r
	if job.has("keep"):
		_kept_ground = job.keep
	status = "Placing everything"
	var t_place := Time.get_ticks_usec()
	# In the running game a new landscape is put in place a stage a frame, so the longest
	# single step is short (see spread_placing). In the editor, and when a landscape that
	# is already standing is rebuilt, it all happens at once so nothing is ever half there.
	var spread := spread_placing and not Engine.is_editor_hint() and not built_once and is_inside_tree()
	_ensure_nodes()
	_update_textures()
	_update_materials()
	_update_bounds()
	_build_terrain(resized or not built_once)
	if spread and not await _next_frame():
		return
	# An edit to a landscape that is already standing changes only what it touched: each
	# part is made again only if what it is made from differs from last time.
	var hh := hash(heights)
	if _part_changed("water", [_water, water_level, hash(var_to_bytes(river_surfaces)), hash(var_to_bytes(ponds)), recipe.waterfalls,
			recipe.volcano_height, recipe.crater_depth, recipe.preset, size, recipe.seed, recipe.world_offset, _edge_min_height(), show_surroundings]):
		_build_water()
	if _part_changed("roads", [_roads, hash(var_to_bytes(roads)), recipe.road_look, recipe.bridge_look, recipe.road_width]):
		_build_roads()
	if _part_changed("features", [_features, hash(var_to_bytes(recipe.features)), hh]):
		_build_features()
	_build_occluder(res.get("occluder", []))
	if spread and not await _next_frame():
		return
	_build_scatter()
	_build_tunnels()
	if spread and not await _next_frame():
		return
	_ensure_impostors()
	# (grass and small plants follow the camera and read the land from its maps: they are
	# only made again when how much of them there is changes)
	var want_grass := recipe.grass_density > 0.01 or recipe.plant_density > 0.01
	if _part_changed("grass", [quality_level(), recipe.grass_density, recipe.plant_density, recipe.preset, size]) \
			or (want_grass and (_grass == null or not is_instance_valid(_grass))):
		_build_grass()
	if _part_changed("props", [_props, hash(var_to_bytes(recipe.props)), hh]):
		_build_props()
	if atmosphere:
		atmosphere.configure(size, _mist_height())
	apply_live(not built_once)
	_show_surface()
	if not Engine.is_editor_hint():
		if spread and not await _next_frame():
			return
		if collision_in_game:
			if _collision:
				_collision.queue_free()
			_collision = build_collision()
			_ground_shape = _collision.get_meta("ground_shape")
			_coll_data = _ground_shape.map_data
			add_child(_collision, false, Node.INTERNAL_MODE_BACK)
		if spread and not await _next_frame():
			return
		if trails_in_game and trails == null:
			trails = VistaTrails.new()
			trails.name = "Trails"
			trails.land = self
			trails.height_fn = height_at
			trails.softness_fn = ground_softness
			add_child(trails, false, Node.INTERNAL_MODE_BACK)
			trails.setup(size, [mats.terrain, mats.grass])
		_maybe_spawn_walker()
		for d in dug:
			_dig_local(d[0], d[1], d[2])
		if not _pending_state.is_empty():
			var st := _pending_state
			_pending_state = {}
			_apply_state(st)
		if not built_once:
			_start_game_extras()
	built_once = true
	_build_places()
	build_times = job.get("times", {})
	build_times["place"] = Time.get_ticks_usec() - t_place
	# (from the start of the building to this moment, the worker's stages and the waits
	# between them included)
	build_times["total"] = Time.get_ticks_usec() - _job_t0
	_placing = false
	building = false
	progress = 1.0
	status = "Ready"
	build_finished.emit()
	if _pending_stage < 99 and _debounce < 0.0:
		_debounce = 0.05


## Lets one frame go by. False if the landscape left the scene meanwhile.
func _next_frame() -> bool:
	await get_tree().process_frame
	if not is_inside_tree():
		_placing = false
		building = false
		return false
	return true


## The triangles of the sheet under the ground (surface = _occluder_surface's result) with
## the squares over a hole or a tunnel left out. Also used by the baker.
func occluder_squares(surface: Array) -> PackedInt32Array:
	var idx: PackedInt32Array = surface[1]
	if _holes.size() > 0 or not tunnels.is_empty():
		var cells: int = surface[2]
		var row_n := cells + 1
		var open := PackedInt32Array()
		var sp := size / float(cells)
		for j in cells:
			for i in cells:
				# (nor over a tunnel, along its whole length: from deep inside, the way out
				# is seen through the ground the sheet stands for)
				var holed := VistaTunnels.near(tunnels, -size * 0.5 + (i + 0.5) * sp, -size * 0.5 + (j + 0.5) * sp, sp * 0.5 + 6.0)
				for q in (0 if holed or _holes.is_empty() else 25):
					if is_hole(-size * 0.5 + (i + (q % 5) * 0.25) * sp, -size * 0.5 + (j + (q / 5) * 0.25) * sp):
						holed = true
						break
				if not holed:
					var a := j * row_n + i
					open.append_array([a, a + 1, a + row_n, a + 1, a + row_n + 1, a + row_n])
		idx = open
	return idx


## The sheet under the ground that hides what hills cover (see occlusion_in_game). Squares
## over a hole cut for a cave are left out, so what is inside can be seen.
func _build_occluder(surface: Array) -> void:
	if _occluder:
		_occluder.queue_free()
		_occluder = null
	if Engine.is_editor_hint() or not occlusion_in_game or surface.size() < 3 or not is_inside_tree():
		return
	var verts: PackedVector3Array = surface[0]
	var idx := occluder_squares(surface)
	var occ := ArrayOccluder3D.new()
	occ.set_arrays(verts, idx)
	_occluder = OccluderInstance3D.new()
	_occluder.name = "HillOccluder"
	_occluder.occluder = occ
	add_child(_occluder, false, Node.INTERNAL_MODE_BACK)
	get_viewport().use_occlusion_culling = true


var _bounds: MeshInstance3D
## An invisible marker so that F (focus) in the editor frames the whole map.
func _update_bounds() -> void:
	if not Engine.is_editor_hint():
		return
	if _bounds == null:
		_bounds = MeshInstance3D.new()
		_bounds.name = "_VistaBounds"
		_bounds.layers = 0
		_bounds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_bounds)
	var lo := INF
	var hi := -INF
	for k in range(0, heights.size(), 53):
		lo = minf(lo, heights[k])
		hi = maxf(hi, heights[k])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-size * 0.5, lo, -size * 0.5), Vector3(size * 0.5, hi, size * 0.5)])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arr)
	_bounds.mesh = m


func _mist_height() -> float:
	if water_level > -999.0:
		return water_level + 4.0
	var lo := INF
	for k in range(0, heights.size(), 97):
		lo = minf(lo, heights[k])
	return lo + 12.0


# ================================================================== nodes and materials
func _ensure_nodes() -> void:
	if _terrain == null:
		_terrain = _internal("Terrain")
		_water = _internal("Water")
		_scatter = _internal("Scatter")
		_props = _internal("Props")
		_roads = _internal("Roads")
		_features = _internal("Features")
	if own_sky_and_light and atmosphere == null:
		atmosphere = VistaAtmosphere.new()
		atmosphere.name = "Atmosphere"
		atmosphere.camera_provider = current_camera
		atmosphere.look_changed.connect(_on_look_changed)
		atmosphere.clouds_changed.connect(_on_clouds)
		add_child(atmosphere, false, Node.INTERNAL_MODE_BACK)
	if mats.is_empty():
		_make_materials()
	if _ground_info == null:
		_ground_info = VistaGroundInfo.new()
		_ground_info.name = "GroundInfo"
		add_child(_ground_info, false, Node.INTERNAL_MODE_BACK)
	if not own_sky_and_light and atmosphere == null and _sky_source == null and _shared_atmo == null and is_inside_tree() \
			and get_parent().has_method("shared_atmosphere") and get_parent().shared_atmosphere() != null:
		_shared_atmo = get_parent().shared_atmosphere()
		_shared_atmo.look_changed.connect(_on_look_changed)
		_shared_atmo.clouds_changed.connect(_on_clouds)
	if not own_sky_and_light and atmosphere == null and _sky_source == null and _shared_atmo == null and is_inside_tree():
		# share the sky of a neighbouring map, so weather and seasons match
		for sib in get_parent().get_children():
			if sib != self and sib is VistaLandscape and sib.atmosphere:
				_sky_source = sib
				sib.atmosphere.look_changed.connect(_on_look_changed)
				sib.atmosphere.clouds_changed.connect(_on_clouds)
				break


func _internal(nm: String) -> Node3D:
	var node := Node3D.new()
	node.name = nm
	add_child(node, false, Node.INTERNAL_MODE_BACK)
	return node


func _shader_mat(file: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADERS + file)
	m.set_shader_parameter("noise_tex", VistaTextures.noise())
	var blade := VistaTextures.blade_detail() if file == "grass.gdshader" else null
	if blade:
		m.set_shader_parameter("blade_tex", blade)
	return m


func _make_materials() -> void:
	mats.terrain = _shader_mat("terrain.gdshader")
	mats.water = _shader_mat("water.gdshader")
	mats.river = _shader_mat("water.gdshader")
	mats.river.set_shader_parameter("is_river", true)
	var wn := VistaTextures.water_normals()
	for k in ["water", "river"]:
		mats[k].set_shader_parameter("normal_a", wn[0])
		mats[k].set_shader_parameter("normal_b", wn[1])
	mats.conifer = _shader_mat("foliage.gdshader")
	mats.conifer.set_shader_parameter("is_conifer", true)
	mats.broadleaf = _shader_mat("foliage.gdshader")
	mats.rock = _shader_mat("rock.gdshader")
	mats.grass = _shader_mat("grass.gdshader")
	mats.plant_photo = null
	mats.debris_photo = null
	_scan_mats = {}
	mats.road = _shader_mat("road.gdshader")
	mats.cable = _shader_mat("cable.gdshader")
	mats.bridge = _shader_mat("structure.gdshader")
	mats.prop_rock = mats.rock


func _update_textures() -> void:
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RF, heights.to_byte_array())
	# with mipmaps: the ground shader reads the lie of the land from these blurred copies
	img.generate_mipmaps()
	hm_image = img
	if hm_tex and hm_tex.get_width() == n:
		hm_tex.update(img)
	else:
		hm_tex = ImageTexture.create_from_image(img)
	var m: int = masks.m
	var s0 := Image.create_from_data(m, m, false, Image.FORMAT_RGBA8, masks.splat0)
	var s1 := Image.create_from_data(m, m, false, Image.FORMAT_RGBA8, masks.splat1)
	var ed := Image.create_from_data(m, m, false, Image.FORMAT_RGBA8, masks.edges)
	splat0_tex = _upd(splat0_tex, s0)
	splat1_tex = _upd(splat1_tex, s1)
	edges_tex = _upd(edges_tex, ed)
	var key := str(recipe.ground_textures) + str(recipe.ground_normals)
	if key != _layer_key or layer_arrays.is_empty():
		layer_arrays = VistaTextures.arrays_for(recipe.ground_textures, recipe.ground_normals)
		_layer_key = key
	# (the grass patches are worked out from these maps: all of them again)
	_grass_land_changed()
	_draw_ground_info()


func _upd(tex: ImageTexture, img: Image) -> ImageTexture:
	if tex and tex.get_width() == img.get_width():
		tex.update(img)
		return tex
	return ImageTexture.create_from_image(img)


func _update_materials() -> void:
	_scan_full = 24
	var t: ShaderMaterial = mats.terrain
	t.set_shader_parameter("heightmap", hm_tex)
	t.set_shader_parameter("splat0", splat0_tex)
	t.set_shader_parameter("splat1", splat1_tex)
	t.set_shader_parameter("edges", edges_tex)
	t.set_shader_parameter("albedo_layers", layer_arrays[0])
	t.set_shader_parameter("albedo_layers_soft", layer_arrays[0])
	t.set_shader_parameter("normal_layers", layer_arrays[1])
	t.set_shader_parameter("map_size", size)
	t.set_shader_parameter("hm_res", float(n))
	t.set_shader_parameter("layer_scale", PackedFloat32Array(VistaTextures.SCALES))
	t.set_shader_parameter("layer_rough", PackedFloat32Array(VistaTextures.ROUGH))
	t.set_shader_parameter("layer_mean", layer_arrays[2] if layer_arrays.size() > 2 else PackedFloat32Array([0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5]))
	t.set_shader_parameter("water_level", water_level)
	# the land past the edge continues from the map's border (see VistaEdge)
	var far := _edge_shape
	if far.is_empty():
		far = VistaEdge.outer_shape(heights, n, water_level, float(last_snapshot.get("relief", 40.0)))
	var emean: float = far.mean
	var relief_out: float = far.relief
	var rise: float = far.rise
	t.set_shader_parameter("outer_rise", rise)
	# the ground mix past the edge: the map's average, without its roads, rivers and patches
	if not masks.is_empty():
		var a0 := PackedFloat32Array([0, 0, 0, 0])
		var a1 := PackedFloat32Array([0, 0, 0, 0])
		var sp0: PackedByteArray = masks.splat0
		var sp1: PackedByteArray = masks.splat1
		var cnt := 0
		for k in range(0, sp0.size(), 4 * 7):
			for q in 4:
				a0[q] += sp0[k + q]
				a1[q] += sp1[k + q]
			cnt += 1
		var f := 1.0 / maxf(cnt * 255.0, 1.0)
		t.set_shader_parameter("outer_mix0", Vector4(a0[0], a0[1], a0[2], a0[3]) * f)
		# no sand, gravel or road stripes out there; keep snow and dry soil
		t.set_shader_parameter("outer_mix1", Vector4(a1[0] * 0.3, a1[1] * 0.2, a1[2], a1[3]) * f)
		# (forest floor under the far country's woods, where there are trees to stand on it)
		var wooded := false
		for tk in ["conifer", "broadleaf"]:
			if not (outskirts.get(tk, {}) as Dictionary).is_empty():
				wooded = true
		t.set_shader_parameter("outer_far", VistaEdge.far_reach(size))
		t.set_shader_parameter("outer_woods", clampf(recipe.edge_cover, 0.0, 1.0) if wooded and show_surroundings and recipe.edge_blend > 0.0 else 0.0)
	_ground_albedo = ground_albedo()
	_sun_dirty = true
	t.set_shader_parameter("outer_relief", relief_out)
	t.set_shader_parameter("outer_hills", horizon_height())
	t.set_shader_parameter("mean_height", emean)
	t.set_shader_parameter("edge_reach", edge_reach())
	t.set_shader_parameter("outer_rough", float(far.get("rough", 0.5)))
	# rivers that carry on past the edge
	var ra := PackedVector4Array()
	var rb := PackedVector4Array()
	var rivers_out: Array = far.get("rivers", []) if show_surroundings else []
	for o in rivers_out:
		ra.append(Vector4(o.x, o.z, o.dx, o.dz))
		rb.append(Vector4(o.y, o.slope, o.half, o.depth))
	while ra.size() < 4:
		ra.append(Vector4(0, 0, 1, 0))
		rb.append(Vector4(0, 0, 1, 1))
	for rm in [mats.terrain, mats.grass]:
		(rm as ShaderMaterial).set_shader_parameter("river_out_n", rivers_out.size())
		(rm as ShaderMaterial).set_shader_parameter("river_out_a", ra)
		(rm as ShaderMaterial).set_shader_parameter("river_out_b", rb)
		(rm as ShaderMaterial).set_shader_parameter("river_out_len", float(far.get("river_len", 120.0)))
	t.set_shader_parameter("skirt_depth", 3.0 + size / float(n - 1) * 2.0)
	var r: ShaderMaterial = mats.rock
	r.set_shader_parameter("albedo_layers", layer_arrays[0])
	r.set_shader_parameter("normal_layers", layer_arrays[1])
	r.set_shader_parameter("heightmap", hm_tex)
	r.set_shader_parameter("map_size", size)
	r.set_shader_parameter("hm_res", float(n))
	r.set_shader_parameter("ground_layer", 7.0 if recipe.preset == "desert_mesa" else 3.0)
	r.set_shader_parameter("moss", 0.0 if recipe.preset == "desert_mesa" else 0.35)
	var g: ShaderMaterial = mats.grass
	g.set_shader_parameter("heightmap", hm_tex)
	g.set_shader_parameter("edges", edges_tex)
	g.set_shader_parameter("splat0", splat0_tex)
	g.set_shader_parameter("splat1", splat1_tex)
	g.set_shader_parameter("map_size", size)
	g.set_shader_parameter("hm_res", float(n))
	g.set_shader_parameter("density", clampf(recipe.grass_density, 0.0, 1.5))
	g.set_shader_parameter("tip_color", VistaPlants.GRASS_TIP.get(recipe.preset, VistaPlants.GRASS_TIP.blank))
	g.set_shader_parameter("water_level", water_level if water_level > -999.0 else -100000.0)
	(mats.river as ShaderMaterial).set_shader_parameter("lake_level", water_level if water_level > -999.0 else -100000.0)
	g.set_shader_parameter("outer_rise", rise)
	g.set_shader_parameter("outer_relief", relief_out)
	g.set_shader_parameter("mean_height", emean)
	g.set_shader_parameter("outer_rough", float(far.get("rough", 0.5)))
	# (where maps join, each grows its own grass: none of this one's goes over the seam)
	g.set_shader_parameter("edge_reach", edge_reach() if recipe.seam_sides == 0 else 0.0)
	_update_land_matrix()


## How far the map's own cover carries on past its edge, in metres (0: it stops there).
func edge_reach() -> float:
	if recipe == null or not show_surroundings:
		return 0.0
	return VistaEdge.reach_for(size, recipe.edge_blend)


func _update_land_matrix() -> void:
	if mats.is_empty() or not is_inside_tree():
		return
	var xf := global_transform
	var inv := Projection(xf.affine_inverse())
	var fwd := Projection(xf)
	for k in ["terrain", "rock", "grass"]:
		mats[k].set_shader_parameter("land_inv", inv)
		if k != "terrain":
			mats[k].set_shader_parameter("land_mat", fwd)


# ---------------------------------------------------------------- terrain chunks
static var _grid_cache := {}


static func grid_mesh(extent: float, quads: int) -> ArrayMesh:
	var key := Vector2(extent, quads)
	if _grid_cache.has(key):
		return _grid_cache[key]
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var stp := extent / quads
	var row := quads + 1
	for j in row:
		for i in row:
			verts.append(Vector3(i * stp, 0.0, j * stp))
	for j in quads:
		for i in quads:
			var a := j * row + i
			idx.append_array([a, a + 1, a + row, a + 1, a + row + 1, a + row])
	# skirt: a ring of vertices pushed down in the shader, hides LOD cracks
	var ring := []
	for i in row: ring.append(i)
	for j in range(1, row): ring.append(j * row + quads)
	for i in range(quads - 1, -1, -1): ring.append(quads * row + i)
	for j in range(quads - 1, -1, -1): ring.append(j * row)
	var start := verts.size()
	for k in ring:
		var v: Vector3 = verts[k]
		verts.append(Vector3(v.x, -1.0, v.z))
	for s in ring.size():
		var a: int = ring[s]
		var b: int = ring[(s + 1) % ring.size()]
		var a2 := start + s
		var b2 := start + (s + 1) % ring.size()
		idx.append_array([a, a2, b, b, a2, b2])
		idx.append_array([a, b, a2, b, b2, a2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	var nrm := PackedVector3Array()
	nrm.resize(verts.size())
	nrm.fill(Vector3.UP)
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_grid_cache[key] = m
	return m


func _lod_ranges() -> Array:
	# (the ground's shading is worked out for every pixel from the height map, so these only
	# set how fine the outline of the land is; at these distances a triangle of the finer
	# mesh would be under three or four pixels wide at 1080p)
	# (Ultra: 200, 530 and 1300 m at first, 160, 430 and 1050 at first. The ground is
	# drawn in these meshes into the shadows too, and its shading comes from the ground
	# info picture, not the mesh: past 100 m the 2 m mesh only shapes the skyline.)
	var r: Array = [[80.0, 210.0, 520.0], [110.0, 300.0, 760.0], [160.0, 430.0, 1050.0], [80.0, 240.0, 600.0]][quality_level()]
	var out: Array = r.map(func(v: float) -> float: return v * _lod_scale)
	# (the piece under the player's feet is always the finest: its middle can be 0.71 of a
	# piece away, and the camera above it)
	out[0] = maxf(out[0], _piece_size() * 0.8 + 20.0)
	return out


## Set while something measures the frame (the debug overlay's Shift+F3), so the
## resolution holds still under it.
var hold_paused := false
var _hold_gpu := PackedFloat32Array()
var _hold_t := 0.0
var _hold_easy := 0


## hold_frame_rate's steering: twice a second, the median time the graphics card took for
## a frame. Over the budget, the render scale goes down at once by as much as the pixels
## would need (in steps of 0.05, so the trees are not re-sorted every moment); well under
## it for a whole second, it goes up a step, if that step would still fit. The budget is 0.95 of the frame, leaving room
## for hitches.
## How far the sun's shadows reach, as a share of the quality level's distance (0.4 to 1).
## Past it the ground's own hill shadows take over.
var shadow_distance_scale := 1.0
var _hold_settle := 0.0
var _hold_no_up := 0.0


## How the smaller picture is brought up to the screen's size while hold_frame_rate is
## at work. FSR 1 works on the finished picture and leaves the edges as they are at full
## size (the same smoothing, a little softer). FSR 2 also smooths over time, but to do so
## the engine draws everything that can move a second time each frame, and in a Vista
## world that is nearly everything (grass, plants, trees). Measured on an RTX 3080 Ti on
## Ultra at 2560x1440: 77% with FSR 1 took 1.9 ms off the card's frame, 77% with FSR 2
## took 0.7 ms off and added 828 draw calls. FSR 2 was the only one used at first.
@export_enum("FSR 1", "FSR 2") var hold_upscaler := 0


## The render scale hold_frame_rate wants, from the card's time for a frame (ms, the
## middle one of the last half second) at the scale it is at now. Down at once when the
## card is over its time, by as much as the pixels would account for; up a step only after
## a while of having room to spare, because every change of size is a hitch of its own
## and a walk goes through heavier and lighter views all the time.
## (2.47 also tried to work out, from two sizes, when the rate was out of reach, and to
## give the picture back in that case. Two measurements a second apart differ more by
## what is in view than by the size, so it could settle at full size on a card that only
## needed 75%: it did, on the one it was written for. With FSR 1 a smaller picture always
## buys time, so the lowest scale is simply where it stays when the rate is out of reach.)
func _hold_want(cur: float, gpu: float, budget: float) -> float:
	var want := cur
	if gpu > budget:
		_hold_easy = 0
		want = floorf(cur * sqrt(budget / gpu) * 20.0) / 20.0
		want = minf(want, cur - 0.05)
	elif cur < 0.999 and _hold_no_up <= 0.0 and gpu * pow((cur + 0.05) / cur, 2.0) < budget * 0.88:
		# (only when the next step up would still fit, with room to spare, three times
		# running, so it does not go up and down between two steps)
		_hold_easy += 1
		if _hold_easy >= 3:
			_hold_easy = 0
			want = cur + 0.05
	else:
		_hold_easy = 0
	return clampf(want, hold_min_scale, 1.0)


## How many times hold_frame_rate has changed the render scale (or its lighter shadows
## and fog) since the game started.
var hold_changes := 0
var _hold_before := 0.0
var _hold_saves := 1.5
## Before hold_frame_rate makes the picture smaller, it halves the sun's shadow map and
## (on Ultra) works the volumetric fog out in 64 cells instead of 96, and gives both back
## when there is room. Shadows a little softer at their edges and fog a little coarser
## are harder to see than a smaller picture, and on the card this was measured on they
## are most of what holding 144 a second takes.
@export var hold_lighter := true


## What hold_frame_rate does next: [the render scale, whether the shadow map and the fog
## are at their lighter settings]. Over the card's time at full size, the lighter
## settings come first (see hold_lighter), then the smaller picture; with room to spare,
## the picture comes back first, then the full settings.
func _hold_decide(cur: float, gpu: float, budget: float, lighter: bool, can_lighten: bool) -> Array:
	if hold_lighter and can_lighten:
		if not lighter:
			if gpu > budget and cur >= 0.999:
				_hold_before = gpu
				_hold_easy = 0
				return [cur, true]
		else:
			if _hold_before > 0.0:
				# (what that saved here, as far as two views a second apart can tell)
				_hold_saves = clampf(_hold_before - gpu, 0.5, 3.0)
				_hold_before = 0.0
			if cur >= 0.999 and gpu <= budget:
				if _hold_no_up <= 0.0 and gpu + _hold_saves < budget * 0.88:
					_hold_easy += 1
					if _hold_easy >= 3:
						_hold_easy = 0
						return [cur, false]
				else:
					_hold_easy = 0
				return [cur, true]
	return [_hold_want(cur, gpu, budget), lighter]


func _hold_rate(delta: float) -> void:
	if hold_frame_rate <= 0 and atmosphere != null and is_instance_valid(atmosphere) and atmosphere.lighter:
		# (holding was switched off: the full shadow map and fog come back)
		atmosphere.set_lighter(false)
	if hold_frame_rate <= 0 or Engine.is_editor_hint() or hold_paused or not is_inside_tree():
		return
	if get_tree().get_first_node_in_group("vista_landscape") != self:
		return
	var vp := get_viewport()
	var rid := vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var g := RenderingServer.viewport_get_measured_render_time_gpu(rid)
	if g > 0.0:
		_hold_gpu.append(g)
	_hold_t += delta
	_hold_settle -= delta
	_hold_no_up -= delta
	if _hold_settle > 0.0:
		# (the frames straight after a change are spent rebuilding the picture's buffers:
		# they say nothing about the new size)
		_hold_gpu.clear()
		_hold_t = 0.0
		return
	if _hold_t < 0.5 or _hold_gpu.size() < 8:
		return
	_hold_t = 0.0
	_hold_gpu.sort()
	var gpu := _hold_gpu[_hold_gpu.size() / 2]
	_hold_gpu.clear()
	var budget := 1000.0 / float(hold_frame_rate) * 0.95
	var cur := vp.scaling_3d_scale
	var has_atmo := atmosphere != null and is_instance_valid(atmosphere)
	var was_lighter: bool = has_atmo and atmosphere.lighter
	var d := _hold_decide(cur, gpu, budget, was_lighter, has_atmo)
	var want: float = d[0]
	if bool(d[1]) != was_lighter:
		_hold_settle = 1.2
		_hold_no_up = 8.0
		hold_changes += 1
		atmosphere.set_lighter(bool(d[1]))
		return
	if absf(want - cur) < 0.01:
		return
	# Every change of size makes the renderer build its buffers again, a hitch of its own.
	# So: a pause after each change before measuring again, and a longer one before going
	# back up, which is the change that can wait.
	_hold_settle = 1.2
	_hold_no_up = 8.0
	hold_changes += 1
	vp.scaling_3d_scale = want
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if want >= 0.999 else (
		Viewport.SCALING_3D_MODE_FSR if hold_upscaler == 0 else Viewport.SCALING_3D_MODE_FSR2)
	_lod_scale_wait = 0


## How the distances at which finer meshes give way to lighter ones are scaled for the
## resolution the 3D picture is drawn at (see _check_lod_scale): 1 at 1080 lines or more,
## down to 0.6.
var _lod_scale := 1.0
var _lod_scale_wait := 0


## The distances where the close-up trees, the full bushes and the ground's finer meshes
## give way to lighter ones, and the trees to their billboards, were chosen so that the change is under a few pixels at 1080
## lines. When the 3D picture is drawn at fewer lines (a lower render scale, or a small
## window), the same change is that much smaller on screen, so the swap comes in closer by
## as much: a tree changes mesh when it is as many pixels tall as before. (Draw distances,
## grass and the light are not changed.)
func _check_lod_scale() -> void:
	_lod_scale_wait -= 1
	if _lod_scale_wait > 0:
		return
	_lod_scale_wait = 30
	var want := 1.0
	if not Engine.is_editor_hint() and is_inside_tree():
		var vp := get_viewport()
		want = clampf(vp.get_visible_rect().size.y * vp.scaling_3d_scale / 1080.0, 0.6, 1.0)
	if absf(want - _lod_scale) < 0.02:
		return
	_lod_scale = want
	if _terrain:
		var ranges := _lod_ranges()
		for c in _terrain.get_children():
			if c.has_meta("chunk"):
				_set_chunk_range(c, c.get_meta("lod"), ranges)
	for lod in find_children("*", "", true, false):
		if lod is VistaTreeLod and lod.has_meta("base_hi"):
			var t := lod as VistaTreeLod
			t.hi_dist = maxf(float(lod.get_meta("base_hi")) * _lod_scale, t.proxy_from + 4.0)
			if lod.has_meta("base_lo"):
				t.lo_dist = float(lod.get_meta("base_lo")) * _lod_scale
			t._dirty = true
	if _bill_cut > 0.0:
		_set_bill_cut(_bill_cut * _lod_scale)


const QUALITY_NAMES := ["Low", "Medium", "High", "Ultra"]


## The detail level in use, 0 Low to 3 Ultra: the one chosen, or for Auto the one picked for
## this computer (Auto never picks Ultra; that is for you to choose).
func quality_level() -> int:
	if recipe == null:
		return 2
	if recipe.quality >= VistaRecipe.QUALITY_ULTRA:
		return 3
	if recipe.quality < 3:
		return clampi(recipe.quality, 0, 2)
	if _auto_q < 0:
		_auto_q = guess_quality()
	return _auto_q


## With the detail on Auto, the level is first guessed from the graphics adapter's name.
## Here the running game checks the guess: once the land is built and a couple of seconds
## have passed, it times 150 frames, and if they came at under 27 a second it drops one
## level (at most twice). It never raises the level, and does nothing when you have set a
## level yourself.
func _probe_frame_rate() -> void:
	if recipe == null or recipe.quality != 3 or not built_once or is_busy() or DisplayServer.get_name() == "headless":
		_probe_n = 0
		return
	_probe_n += 1
	if _probe_n == 120:
		_probe_from = Time.get_ticks_usec()
	elif _probe_n >= 270:
		var fps := 150.0 * 1000000.0 / maxf(float(Time.get_ticks_usec() - _probe_from), 1.0)
		_probe_n = 0
		if fps < 27.0 and quality_level() > 0:
			_probe_left -= 1
			_auto_q = quality_level() - 1
			print("Vista Landscapes: about %d frames a second at this detail; using %s." % [int(round(fps)), ["Low", "Medium", "High"][_auto_q]])
			_apply_quality()
			apply_live(true)
		else:
			_probe_left = 0


## Picks a detail level from the graphics adapter, and says why.
func guess_quality() -> int:
	var name := RenderingServer.get_video_adapter_name()
	var lname := name.to_lower()
	var kind := RenderingServer.get_video_adapter_type()
	var method := RenderingServer.get_current_rendering_method()
	var q := 1
	var why := "a mid-range graphics card"
	if method == "gl_compatibility":
		q = 0
		why = "the Compatibility renderer"
	elif kind == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU or kind == RenderingDevice.DEVICE_TYPE_CPU:
		q = 0
		why = "integrated graphics"
		if lname.contains("apple m") and (lname.contains("pro") or lname.contains("max") or lname.contains("ultra")):
			q = 1
			why = "an Apple Pro/Max chip"
	elif kind == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		q = 2
		why = "a dedicated graphics card"
		for weak in ["gtx 9", "gtx 10", "gtx 1650", "gtx 1630", "mx1", "mx2", "mx3", "mx4", "mx5", "rx 4", "rx 5", "rx 6400", "rx 6500", "arc a3"]:
			if lname.contains(weak):
				q = 1
				why = "an older or entry-level graphics card"
				break
	if method == "mobile" and q > 1:
		q = 1
		why += " (Mobile renderer)"
	auto_reason = "Auto picked %s for %s%s." % [["Low", "Medium", "High"][q], why, (" (" + name + ")") if name != "" else ""]
	return q


func _apply_quality() -> void:
	_sun_dirty = true
	if heights.is_empty():
		return
	_build_scatter()
	_build_grass()
	apply_live(true)


## The size of the ground's pieces, each drawn at one level of detail: half the scatter's
## chunks on maps up to 1 km, so the finest mesh can end closer without the
## piece under the player's feet ever being a coarse one.
func _piece_size() -> float:
	return CHUNK * 0.5 if size <= 1024.0 else CHUNK


func _build_terrain(full: bool) -> void:
	var ranges := _lod_ranges()
	var sp := size / float(n - 1)
	var piece := _piece_size()
	# (the mesh no finer than 0.5 m: a small map's height map can be finer than that, and
	# the ground's shading comes from the ground info picture anyway)
	var base_q := int(piece / clampf(sp, 0.5, 2.0))
	var pn := int(ceil(size / piece))
	var cn := int(ceil(size / CHUNK))
	# a frame of ground past the edge, as finely meshed as the map's middle distance: the
	# trees and plants that carry on out there (VistaEdge) stand on it
	var frame := int(ceil(edge_reach() * 1.3 / CHUNK)) if show_surroundings else 0
	if show_surroundings and not (_edge_shape.get("rivers", []) as Array).is_empty():
		# (far enough for the rivers that carry on past the edge)
		frame = maxi(frame, int(ceil(float(_edge_shape.get("river_len", 120.0)) / CHUNK)))
	var layout := hash([show_surroundings, frame, recipe.seam_sides, cn, pn, 2])
	if layout != _terrain_layout:
		full = true
	_terrain_layout = layout
	if not full and _terrain.get_child_count() > 0:
		for c in _terrain.get_children():
			if c.has_meta("chunk"):
				_set_chunk_aabb(c, c.get_meta("chunk"))
				_set_chunk_range(c, c.get_meta("lod"), ranges)
			elif c.has_meta("frame"):
				_set_frame_range(c, c.get_meta("lod"), ranges)
				var fb := _outer_bounds()
				(c as MeshInstance3D).custom_aabb = AABB(Vector3(-2, fb.x, -2), Vector3(CHUNK + 4, fb.y, CHUNK + 4))
			elif c.has_meta("ring"):
				var rb := _outer_bounds()
				var was: AABB = (c as MeshInstance3D).custom_aabb
				(c as MeshInstance3D).custom_aabb = AABB(Vector3(0, rb.x, 0), Vector3(was.size.x, rb.y, was.size.z))
		return
	for c in _terrain.get_children():
		c.queue_free()
	for cj in pn:
		for ci in pn:
			for lod in 4:
				var q := maxi(base_q >> lod, 4)
				var mi := MeshInstance3D.new()
				mi.mesh = grid_mesh(piece, q)
				mi.material_override = mats.terrain
				mi.position = Vector3(-size * 0.5 + ci * piece, 0, -size * 0.5 + cj * piece)
				# (the scatter chunk it lies in, whose heights bound it)
				mi.set_meta("chunk", Vector2i(floori(ci * piece / CHUNK), floori(cj * piece / CHUNK)))
				mi.set_meta("piece", piece)
				mi.set_meta("lod", lod)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod < 3 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_set_chunk_aabb(mi, Vector2i(ci, cj))
				_set_chunk_range(mi, lod, ranges)
				_terrain.add_child(mi)
	if show_surroundings:
		var seams := recipe.seam_sides
		var ob := _outer_bounds()
		var low := ob.x
		var tall := ob.y
		for cj in range(-frame, cn + frame):
			for ci in range(-frame, cn + frame):
				if ci >= 0 and ci < cn and cj >= 0 and cj < cn:
					continue
				if (cj < 0 and seams & 1) or (cj >= cn and seams & 2) or (ci >= cn and seams & 4) or (ci < 0 and seams & 8):
					continue
				for lod in range(1, 4):
					var mi := MeshInstance3D.new()
					mi.mesh = grid_mesh(CHUNK, maxi(base_q >> lod, 4))
					mi.material_override = mats.terrain
					mi.position = Vector3(-size * 0.5 + ci * CHUNK, 0, -size * 0.5 + cj * CHUNK)
					mi.set_meta("frame", Vector2i(ci, cj))
					mi.set_meta("lod", lod)
					mi.custom_aabb = AABB(Vector3(-2, low, -2), Vector3(CHUNK + 4, tall, CHUNK + 4))
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					# (drawn at the second level of detail from right up close)
					_set_frame_range(mi, lod, ranges)
					_terrain.add_child(mi)
		# and the open country beyond that, out to the horizon
		var ring := size + 2.0 * frame * CHUNK
		for oj in range(-1, 2):
			for oi in range(-1, 2):
				if oi == 0 and oj == 0:
					continue
				if (oj == -1 and seams & 1) or (oj == 1 and seams & 2) or (oi == 1 and seams & 4) or (oi == -1 and seams & 8):
					continue
				var mi := MeshInstance3D.new()
				mi.mesh = grid_mesh(ring, VistaEdge.ring_quads_for(ring))
				mi.material_override = mats.terrain
				mi.position = Vector3(-ring * 0.5 + oi * ring, 0, -ring * 0.5 + oj * ring)
				mi.custom_aabb = AABB(Vector3(0, low, 0), Vector3(ring, tall, ring))
				mi.set_meta("ring", true)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_terrain.add_child(mi)
		# and a wider ring still, three times the size, for the hills on the horizon
		var wide := ring * 3.0
		for oj in range(-1, 2):
			for oi in range(-1, 2):
				if oi == 0 and oj == 0:
					continue
				if (oj == -1 and seams & 1) or (oj == 1 and seams & 2) or (oi == 1 and seams & 4) or (oi == -1 and seams & 8):
					continue
				var mi := MeshInstance3D.new()
				mi.mesh = grid_mesh(wide, 64)
				mi.material_override = mats.terrain
				mi.position = Vector3(-wide * 0.5 + oi * wide, 0, -wide * 0.5 + oj * wide)
				mi.custom_aabb = AABB(Vector3(0, low, 0), Vector3(wide, tall, wide))
				mi.set_meta("ring", true)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_terrain.add_child(mi)


func _set_chunk_aabb(mi: MeshInstance3D, key: Vector2i) -> void:
	var rr: Vector2 = chunk_range.get(key, Vector2(-100, 400))
	var w: float = mi.get_meta("piece", CHUNK)
	mi.custom_aabb = AABB(Vector3(-2, rr.x - 40.0, -2), Vector3(w + 4, rr.y - rr.x + 80.0, w + 4))


## A piece of ground is drawn at one level of detail out to a distance and at the next
## beyond it, with some slack so it does not flicker between the two on the line. The
## engine's slack works on what was showing the frame before: something not yet showing
## must come a margin INSIDE its range to appear. With both levels' ranges meeting at the
## same distance, a piece first seen from within a margin of that distance (the camera
## placed there: the start of the game, a teleport, a cut) got neither level, and stayed a
## hole in the ground until the camera moved. So each range is set a margin wider than it
## is meant to be: a first look always finds one of the two, and the slack still holds.
func _set_chunk_range(mi: MeshInstance3D, lod: int, ranges: Array) -> void:
	var margin := 6.0
	mi.visibility_range_begin = 0.0 if lod == 0 else float(ranges[lod - 1]) - margin
	mi.visibility_range_begin_margin = margin if lod > 0 else 0.0
	mi.visibility_range_end = float(ranges[lod]) + margin if lod < 3 else 0.0
	mi.visibility_range_end_margin = margin if lod < 3 else 0.0


## How low the land past the edge can lie, and how tall a box holds all of it (x: the
## bottom, y: the height), from the heights of the map.
## How tall the hills on the horizon are, in metres (see VistaRecipe.horizon_hills).
func horizon_height() -> float:
	if recipe == null or not show_surroundings:
		return 0.0
	var rel: float = float(last_snapshot.get("relief", recipe.relief)) if not last_snapshot.is_empty() else recipe.relief
	return clampf(rel * 1.3 + 25.0, 30.0, 280.0) * clampf(recipe.horizon_hills, 0.0, 2.0)


func _outer_bounds() -> Vector2:
	var low := INF
	var high := -INF
	for rr in chunk_range.values():
		low = minf(low, (rr as Vector2).x)
		high = maxf(high, (rr as Vector2).y)
	if low > high:
		low = -100.0
		high = 400.0
	return Vector2(low - (high - low) * 0.5 - 250.0, (high - low) * 2.0 + 500.0 + horizon_height() * 1.4)


## The ground past the edge has no finest level: its second level is drawn from right up close.
func _set_frame_range(mi: MeshInstance3D, lod: int, ranges: Array) -> void:
	_set_chunk_range(mi, lod, ranges)
	if lod <= 1:
		mi.visibility_range_begin = 0.0
		mi.visibility_range_begin_margin = 0.0


# ---------------------------------------------------------------- water
func _build_water() -> void:
	for c in _water.get_children():
		c.queue_free()
	var vkey := Vector2i(roundi(recipe.world_offset.x / size), roundi(recipe.world_offset.y / size))
	if recipe.volcano_height > 0.0 and recipe.crater_depth > 5.0 and VistaHeightfield.has_volcano(recipe.seed, vkey):
		_water.add_child(_crater_smoke())
		_water.add_child(_lava_pool())
	if water_level > -999.0:
		var big := recipe.preset == "coast" or water_level > _edge_min_height()
		var pm := PlaneMesh.new()
		var ext := size * (8.0 if big else 1.0)
		pm.size = Vector2(ext, ext)
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.position = Vector3(0, water_level, 0)
		mi.material_override = mats.water
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = "Lake"
		_water.add_child(mi)
	for s in river_surfaces:
		var mi := MeshInstance3D.new()
		var rpts: PackedVector3Array = s.points
		var rsteep: PackedFloat32Array = s.get("steep", PackedFloat32Array()) if recipe.waterfalls else PackedFloat32Array()
		var line0: float = float(s.get("waterline", s.width * 0.34))
		var lines := PackedFloat32Array()
		var fade_a := -1.0
		var fade_b := -1.0
		if show_surroundings:
			# where the river leaves the map its water carries on past the edge, in the
			# channel cut for it out there (VistaEdge), and ends in a pool
			var run: float = float(_edge_shape.get("river_len", 120.0))
			for o in _edge_shape.get("rivers", []):
				var at := -1
				if Vector2(o.x, o.z).distance_to(Vector2(rpts[0].x, rpts[0].z)) < 0.01:
					at = 0
				elif Vector2(o.x, o.z).distance_to(Vector2(rpts[rpts.size() - 1].x, rpts[rpts.size() - 1].z)) < 0.01:
					at = 1
				if at < 0:
					continue
				if lines.is_empty():
					lines.resize(rpts.size())
					lines.fill(line0)
				var t_end := run * 0.85
				var pool: float = VistaEdge.river_half(o, t_end, run) + 0.22 * float(o.depth)
				var more := PackedVector3Array()
				var more_l := PackedFloat32Array()
				var tt := 2.5
				while tt < t_end + pool:
					more.append(VistaEdge.river_point(o, tt, run))
					# (the pool's far end is round)
					more_l.append(VistaEdge.river_half(o, tt, run) + 0.22 * float(o.depth) if tt <= t_end
						else sqrt(maxf(pool * pool - (tt - t_end) * (tt - t_end), 0.0)))
					tt += 2.5
				more.append(VistaEdge.river_point(o, t_end + pool, run))
				more_l.append(0.0)
				var calm := PackedFloat32Array()
				calm.resize(more.size())
				if at == 1:
					rpts = rpts + more
					lines = lines + more_l
					if not rsteep.is_empty():
						rsteep = rsteep + calm
					fade_b = 1.0
				else:
					more.reverse()
					more_l.reverse()
					rpts = more + rpts
					lines = more_l + lines
					if not rsteep.is_empty():
						rsteep = calm + rsteep
					fade_a = 1.0
		mi.mesh = _ribbon(rpts, s.width, rsteep, line0, int(s.get("mouth", -1)) > 0, fade_a, fade_b, lines)
		mi.material_override = mats.river
		# (rivers are always drawn after lakes and the sea, whatever the camera's place:
		# drawn before them, a river lying over still water would hide it)
		mi.sorting_offset = 60.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = "River"
		_water.add_child(mi)
		if recipe.waterfalls:
			for f in s.get("falls", PackedVector3Array()):
				_water.add_child(_fall_mist(f, s.width))
	for pond in ponds:
		var mi := MeshInstance3D.new()
		mi.mesh = _pond_mesh(pond)
		mi.material_override = mats.water
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.name = "Pond"
		_water.add_child(mi)


func _pond_mesh(pond: Dictionary) -> ArrayMesh:
	var sp := size / float(n - 1)
	var rect: Rect2i = pond.rect
	var inside := {}
	for c in pond.cells:
		inside[c] = true
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var y: float = pond.level
	# one quad per cell that touches the water, a cell wider so the shore is covered
	for j in range(maxi(rect.position.y - 1, 0), mini(rect.end.y + 1, n - 1)):
		for i in range(maxi(rect.position.x - 1, 0), mini(rect.end.x + 1, n - 1)):
			var k := j * n + i
			if not (inside.has(k) or inside.has(k + 1) or inside.has(k + n) or inside.has(k + n + 1)):
				continue
			var x0 := -size * 0.5 + i * sp
			var z0 := -size * 0.5 + j * sp
			var b := verts.size()
			verts.append_array([Vector3(x0, y, z0), Vector3(x0 + sp, y, z0), Vector3(x0, y, z0 + sp), Vector3(x0 + sp, y, z0 + sp)])
			idx.append_array([b, b + 1, b + 2, b + 1, b + 3, b + 2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	var nrm := PackedVector3Array()
	nrm.resize(verts.size())
	nrm.fill(Vector3.UP)
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	if verts.size() > 0:
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## A glowing lava pool on the crater floor, with a warm light that shows best at night.
func _lava_pool() -> Node3D:
	var key := Vector2i(roundi(recipe.world_offset.x / size), roundi(recipe.world_offset.y / size))
	var c: Vector2 = VistaHeightfield.landform_centres(VistaHeightfield.tile_seed(recipe.seed, key), size, recipe.island_count).volcano
	var floor_y := height_at(c.x, c.y)
	var r := size * 0.46 * 0.19 * 0.45
	var root := Node3D.new()
	root.name = "Lava"
	root.position = Vector3(c.x, floor_y + 1.2, c.y)
	var mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = r
	disc.bottom_radius = r
	disc.height = 0.4
	disc.radial_segments = 32
	disc.rings = 1
	var m := ShaderMaterial.new()
	m.shader = load("res://addons/vista/shaders/lava.gdshader")
	disc.material = m
	mi.mesh = disc
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.42, 0.12)
	light.light_energy = 6.0
	light.omni_range = r * 4.0
	light.position = Vector3(0, r * 0.6, 0)
	light.shadow_enabled = false
	root.add_child(light)
	return root


## Smoke rising from a volcano's crater.
func _crater_smoke() -> GPUParticles3D:
	var key := Vector2i(roundi(recipe.world_offset.x / size), roundi(recipe.world_offset.y / size))
	var c: Vector2 = VistaHeightfield.landform_centres(VistaHeightfield.tile_seed(recipe.seed, key), size, recipe.island_count).volcano
	var p := _fall_mist(Vector3(c.x, height_at(c.x, c.y), c.y), size * 0.04)
	p.name = "CraterSmoke"
	p.amount = 110
	p.lifetime = 20.0
	p.preprocess = 20.0
	p.visibility_aabb = AABB(Vector3(-200, -20, -200), Vector3(400, 400, 400))
	var pm: ParticleProcessMaterial = p.process_material
	pm.spread = 18.0
	pm.initial_velocity_min = 6.0
	pm.initial_velocity_max = 10.0
	pm.gravity = Vector3(0.6, 0.4, 0.25)
	pm.damping_min = 0.15
	pm.damping_max = 0.3
	pm.scale_min = 10.0
	pm.scale_max = 22.0
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.4))
	sc.add_point(Vector2(1, 1.8))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var q: QuadMesh = p.draw_pass_1
	var m: StandardMaterial3D = q.material
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.albedo_color = Color(0.66, 0.64, 0.61, 0.55)
	return p


func _fall_mist(pos: Vector3, width: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "WaterfallMist"
	p.amount = 48
	p.lifetime = 3.0
	p.preprocess = 2.0
	p.position = pos + Vector3(0, 0.3, 0)
	p.visibility_aabb = AABB(Vector3(-12, -4, -12), Vector3(24, 16, 24))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = width * 0.4
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 60.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.8
	pm.gravity = Vector3(0, 0.15, 0)
	pm.scale_min = 1.5
	pm.scale_max = 3.5
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.0))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 0.0))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.alpha_curve = ct
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1.6, 1.6)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.92, 0.95, 0.97, 0.22)
	m.albedo_texture = VistaTextures.soft_dot()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.draw_pass_1 = q
	return p


func _edge_min_height() -> float:
	var lo := INF
	for i in n:
		lo = minf(lo, minf(heights[i], heights[(n - 1) * n + i]))
		lo = minf(lo, minf(heights[i * n], heights[i * n + n - 1]))
	return lo


## The water surface of a river: a strip along its line, wider than the water. The water's
## edge is drawn by the shader as a soft line `waterline` metres from the middle (a smooth
## curve along the river, whatever the ground mesh under it is doing), and the river fades
## in at its source and out where it ends or runs into a lake or the sea. Second UV: x the
## waterline, y how much of the river is there (0 at an end .. 1).
func _ribbon(pts: PackedVector3Array, width: float, steep: PackedFloat32Array = PackedFloat32Array(), waterline := -1.0,
		into_water := false, fade_a := -1.0, fade_b := -1.0, lines := PackedFloat32Array()) -> ArrayMesh:
	if waterline <= 0.0:
		waterline = width * 0.34
	var cols := PackedColorArray()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var total := 0.0
	for s in range(1, pts.size()):
		total += Vector2(pts[s].x - pts[s - 1].x, pts[s].z - pts[s - 1].z).length()
	var fade_in := minf(14.0, total * 0.25)
	var fade_out := minf(11.0 if into_water else 7.0, total * 0.25)
	# (an end that runs on past the map's edge thins out over a longer stretch)
	if fade_a > 0.0:
		fade_in = fade_a
	if fade_b > 0.0:
		fade_out = fade_b
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	# How steeply the water falls at each point (0 calm .. 1 a waterfall), carried a little
	# downstream so the foam spreads below a fall, then eased along the river so the
	# water quickens and slows over a few metres instead of from one strip to the next.
	var fall := PackedFloat32Array()
	if steep.size() == pts.size():
		fall.resize(pts.size())
		for s in pts.size():
			fall[s] = clampf(maxf(steep[s], maxf(steep[maxi(s - 1, 0)], steep[maxi(s - 2, 0)] * 0.6)) / 1.1, 0.0, 1.0)
		for pass_i in 2:
			var prev := fall.duplicate()
			for s in pts.size():
				var av := (prev[maxi(s - 1, 0)] + prev[s] * 2.0 + prev[mini(s + 1, pts.size() - 1)]) * 0.25
				# (a waterfall keeps its full white; only the gentler water is eased)
				fall[s] = maxf(av, prev[s]) if prev[s] > 0.45 else av
	var along := 0.0
	for s in pts.size():
		var p := pts[s]
		var a := pts[maxi(s - 1, 0)]
		var b := pts[mini(s + 1, pts.size() - 1)]
		var dir := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var side := Vector3(-dir.z, 0, dir.x)
		if s > 0:
			along += Vector2(p.x - pts[s - 1].x, p.z - pts[s - 1].z).length()
		# (the water's edge can be given point by point: a river widening into a pool)
		var wl: float = lines[s] if lines.size() == pts.size() else waterline
		var wide: float = width + (wl - waterline) * 2.0
		for e in 2:
			var o := -0.5 if e == 0 else 0.5
			verts.append(p + side * wide * o)
			uvs.append(Vector2(o * wide, along))
			uv2.append(Vector2(wl, smoothstep(0.0, fade_in, along) * (1.0 - smoothstep(total - fade_out, total - 0.5, along))))
			nrm.append(Vector3.UP)
			cols.append(Color(fall[s] if not fall.is_empty() else 0.0, 0, 0))
		if s > 0:
			var k := s * 2
			idx.append_array([k - 2, k, k - 1, k - 1, k, k + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## The water surface height at a landscape-space point (lakes, sea and ponds), or -INF.
func water_surface_at(x: float, z: float) -> float:
	var best := -INF
	var gy := height_at(x, z)
	if water_level > -999.0 and gy < water_level:
		best = water_level
	if not masks.is_empty() and masks.has("surf"):
		var m: int = masks.m
		var i := clampi(int(roundf((x + size * 0.5) / masks.cell)), 0, m - 1)
		var j := clampi(int(roundf((z + size * 0.5) / masks.cell)), 0, m - 1)
		var sv: float = masks.surf[j * m + i]
		if sv > -1e8 and sv > gy:
			best = maxf(best, sv)
	return best


# ---------------------------------------------------------------- scatter
func _user_mesh(res: Resource) -> Mesh:
	if res == null:
		return null
	if res is Mesh:
		return res
	if res is PackedScene:
		var inst := (res as PackedScene).instantiate()
		var found := _find_mesh_instance(inst)
		var out: Mesh = null
		if found:
			out = found.mesh.duplicate() as Mesh
			if out is ArrayMesh:
				for s in out.get_surface_count():
					var mat := found.get_active_material(s)
					if mat:
						(out as ArrayMesh).surface_set_material(s, mat)
		inst.free()
		return out
	return null


func _find_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		return node
	for c in node.get_children():
		var f := _find_mesh_instance(c)
		if f:
			return f
	return null


func _kind_setup(kind: String) -> Dictionary:
	# returns mesh, far mesh, material, near range, far range, shadows
	var q := quality_level()
	var tree_near: float = [80.0, 120.0, 170.0, 240.0][q]
	var tree_far: float = [700.0, 1100.0, 1700.0, 2500.0][q]
	var d := {"mesh": null, "far": null, "mat": null, "near": 0.0, "far_end": 0.0, "shadow": true, "builtin": false, "mid": 0.0}
	# how far from the camera each kind of thing still throws a shadow (on High; less below, twice as far on Ultra)
	var reach: Dictionary = {"shrub": 70.0, "rock": 130.0, "talus": 40.0, "reed": 40.0, "log": 70.0, "stump": 60.0,
		"snag": 150.0, "branch": 30.0, "driftwood": 60.0}
	# (Ultra used to have no limit: every bush, reed and fallen branch in sight was drawn
	# into the shadow maps, hundreds of metres off, where its shadow is smaller than a texel)
	if reach.has(kind):
		d["shadow_reach"] = float(reach[kind]) * [0.7, 0.85, 1.0, 2.0][q]
	match kind:
		"conifer", "broadleaf":
			var user: Mesh = null
			var ti := 0 if kind == "conifer" else 1
			if recipe.tree_meshes.size() > ti:
				user = _user_mesh(recipe.tree_meshes[ti])
			if user:
				d.mesh = user
				d.near = tree_far
			else:
				# Vista's own trees (VistaTrees): the close-up mesh, a lighter one further
				# out, then billboards. Their materials are on the meshes.
				d.builtin = true
				# (a tenth nearer than before version 0: the close-up trees have more branches now,
				# and this keeps what they cost where it was)
				# (Ultra at first: 100 and 380 m; past 200 m a tree is under 30 pixels tall at 1440p,
				# where its 300 to 1,100 triangles are mostly smaller than a pixel. Together with the shadows below, that was
				# about 9 million triangles a frame in a forest at 1440p, more than the light
				# and every effect together cost.)
				d.near = [40.0, 55.0, 60.0, 50.0][q]
				d.mid = [140.0, 190.0, 260.0, 200.0][q]
				d.far_end = tree_far
		"shrub":
			d.mesh = _user_mesh(recipe.shrub_mesh)
			if d.mesh == null:
				# leafy bushes from VistaTrees (their materials are on the mesh): the full bush
				# close by, and past `split` metres a lighter one (see _build_shrub_lod)
				# (both thinned: 55 and 60% of the leaf cards, each grown to cover
				# as much, and the stems' lighter version; see VistaTrees.species_lite)
				d.mesh = VistaTrees.species_mesh(VistaTrees.bush_for(recipe.preset))
				d.far = VistaTrees.species_lite(VistaTrees.bush_for(recipe.preset), 0, true, 0.3)
				d["bush"] = VistaTrees.bush_for(recipe.preset)
				d["split"] = [24.0, 30.0, 36.0, 36.0][q]
			# (Ultra: 64 and 330 m at first)
			d.near = [120.0, 180.0, 260.0, 250.0][q]
		"rock":
			d.mesh = _user_mesh(recipe.rock_mesh)
			if d.mesh == null:
				d.mesh = VistaMeshes.get_mesh("rock")
				d.mat = mats.rock
			d.near = [350.0, 550.0, 900.0, 1400.0][q]
		"talus":
			d.mesh = VistaMeshes.get_mesh("talus")
			d.mat = mats.rock
			d.near = [60.0, 90.0, 140.0, 230.0][q]
			d.shadow = q >= 2
		"reed":
			d.mesh = VistaMeshes.get_mesh("reed")
			d.mat = mats.broadleaf
			d.near = [60.0, 90.0, 140.0, 230.0][q]
			d.shadow = q >= 3
		"log":
			d.mesh = VistaMeshes.get_mesh("log")
			d.mat = mats.broadleaf
			d.near = [100.0, 150.0, 220.0, 340.0][q]
			_scan_variants(d, kind)
		"cliff":
			d.mesh = VistaMeshes.get_mesh("cliff")
			d.mat = mats.rock
			d.near = [600.0, 900.0, 1500.0, 2300.0][q]
			_scan_variants(d, kind)
		"stump":
			d.mesh = VistaMeshes.get_mesh("stump")
			d.mat = mats.broadleaf
			d.near = [80.0, 120.0, 180.0, 280.0][q]
			_scan_variants(d, kind)
		"snag":
			d.mesh = VistaMeshes.get_mesh("snag")
			d.mat = mats.broadleaf
			d.near = [260.0, 420.0, 700.0, 1100.0][q]
		"branch":
			d.mesh = VistaMeshes.get_mesh("branch")
			d.mat = mats.broadleaf
			d.near = [35.0, 55.0, 85.0, 140.0][q]
			d.shadow = q >= 2
			_scan_variants(d, kind)
		"driftwood":
			d.mesh = VistaMeshes.get_mesh("driftwood")
			d.mat = mats.broadleaf
			d.near = [90.0, 140.0, 210.0, 330.0][q]
		"boulder":
			d.mesh = VistaMeshes.get_mesh("boulder")
			d.mat = mats.rock
			d.near = [500.0, 800.0, 1300.0, 2000.0][q]
		"arch", "shelter", "tor", "cave":
			d.mesh = VistaMeshes.get_mesh(kind)
			d.mat = mats.rock
			d.near = [600.0, 900.0, 1400.0, 2000.0][q]
		_:
			# a plant layer of one of your own zones: "z<zone>_<layer>"
			var parts := kind.substr(1).split("_")
			if parts.size() == 2:
				var zi := int(parts[0])
				var li := int(parts[1])
				if zi < recipe.custom_zones.size() and recipe.custom_zones[zi] and li < recipe.custom_zones[zi].plant_layers.size():
					var layer: VistaPlantLayer = recipe.custom_zones[zi].plant_layers[li]
					if layer:
						d.mesh = _user_mesh(layer.mesh)
						d.near = layer.draw_distance * [0.6, 0.8, 1.0, 1.4][q]
						d.shadow = layer.cast_shadows
						if d.mesh:
							# Small things are drawn no further than they can be made out (about
							# three pixels tall at 1080 lines), and ones under 35 cm throw no
							# shadow: it would be a speck, drawn into every shadow split.
							var big: float = d.mesh.get_aabb().get_longest_axis_size() * maxf(layer.max_scale if "max_scale" in layer else 1.0, 0.1)
							d.near = minf(d.near, maxf(big * 350.0, 25.0))
							if big < 0.35:
								d.shadow = false
	return d


## The caves that go into the hillsides: a mesh and a collision shape each, and the stones
## round their mouths (see VistaTunnels). Made again when the land or the caves change.
func _build_tunnels() -> void:
	var mark := hash([hash(var_to_bytes(tunnels)), hash(heights), quality_level() >= 1])
	if _tunnel_root and is_instance_valid(_tunnel_root) and int(_tunnel_root.get_meta("mark", 0)) == mark:
		return
	if _tunnel_root and is_instance_valid(_tunnel_root):
		_tunnel_root.queue_free()
	_tunnel_root = null
	_tunnel_boxes = []
	if tunnels.is_empty() or mats.get("rock") == null:
		return
	_tunnel_root = make_tunnels(not Engine.is_editor_hint())
	_tunnel_root.set_meta("mark", mark)
	add_child(_tunnel_root, false, Node.INTERNAL_MODE_BACK)


## Where the caves' mouths are (world positions, on their floors), for a marker, a quest
## or a spawn point. `tunnels` holds the rest (the way in, the length).
func tunnel_mouths() -> PackedVector3Array:
	var out := PackedVector3Array()
	for t in tunnels:
		out.append(global_transform * Vector3(t.x, t.y, t.z))
	return out


## Puts the player (or `who`) a few steps in front of a cave's mouth, facing it.
func go_to_tunnel(index: int = 0, who: Node3D = null) -> bool:
	if who == null:
		who = spawned_player
	if who == null or tunnels.is_empty():
		return false
	var t: Dictionary = tunnels[posmod(index, tunnels.size())]
	var d: Vector2 = t.dir
	var at := Vector2(t.x, t.z) - d * 5.0
	who.global_position = global_transform * Vector3(at.x, height_at(at.x, at.y) + 1.0, at.y)
	who.global_rotation = Vector3(0.0, atan2(-d.x, -d.y), 0.0)
	if who is CharacterBody3D:
		(who as CharacterBody3D).velocity = Vector3.ZERO
	return true


## The tunnels as nodes: "Tunnels" > a mesh each, the stones at the mouths, and (with
## `solid`) a body to walk in. Also used by the baker.
func make_tunnels(solid: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Tunnels"
	if not _scan_mats.has("tunnel"):
		_scan_mats["tunnel"] = VistaScanProps.variant(mats.rock, "TUNNEL", {"contact_height": 0.001})
	var body: StaticBody3D = null
	if solid:
		body = StaticBody3D.new()
		body.name = "TunnelWalls"
		root.add_child(body)
	var stone: Mesh = VistaMeshes.get_mesh("rock")
	var stone_w := maxf(stone.get_aabb().size.x, 0.1)
	var spots: Array = []
	_tunnel_boxes = []
	for ti in tunnels.size():
		var made := VistaTunnels.build(tunnels[ti], heights, n, size)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made.arrays)
		var mi := MeshInstance3D.new()
		mi.name = "Tunnel%d" % ti
		mi.mesh = mesh
		mi.material_override = _scan_mats["tunnel"]
		mi.custom_aabb = made.box
		_tunnel_boxes.append(made.box)
		# (it is under the ground: it throws no shadow that could be seen)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		spots.append_array(made.rocks)
		if body:
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(made.faces)
			var cs := CollisionShape3D.new()
			cs.shape = shape
			body.add_child(cs)
			for xf in made.rocks:
				var ball := SphereShape3D.new()
				ball.radius = 0.42 * (xf as Transform3D).basis.get_scale().x
				var bs := CollisionShape3D.new()
				bs.shape = ball
				bs.position = (xf as Transform3D).origin + Vector3(0, ball.radius * 0.5, 0)
				body.add_child(bs)
	if not spots.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = stone
		mm.instance_count = spots.size()
		for i in spots.size():
			var xf: Transform3D = spots[i]
			mm.set_instance_transform(i, Transform3D(xf.basis.scaled(Vector3.ONE / stone_w), xf.origin))
			mm.set_instance_custom_data(i, Color(fposmod(xf.origin.x * 0.37 + xf.origin.z * 0.11, 1.0), 0.0, 0.0, 1.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MouthStones"
		mmi.multimesh = mm
		mmi.material_override = mats.rock
		root.add_child(mmi)
	return root


## The scanned pieces that stand in for a kind's built mesh, where their files are there:
## d.variants = [{mesh, mat}], and each thing takes one by its own random number.
func _scan_variants(d: Dictionary, kind: String) -> void:
	if not scanned_props or quality_level() < 1 or mats.get("rock") == null:
		return
	var v: Array = []
	if kind == "cliff":
		v = VistaScanProps.cliffs(mats.rock, _scan_mats)
	elif VistaScanProps.has(kind):
		v = VistaScanProps.variants(kind, mats.rock, _scan_mats)
	if not v.is_empty():
		d["variants"] = v


## What is standing on the land now, by slot ("kind|chunk"): {mark, nodes}. A rebuild
## makes again only the slots whose contents differ, so an edit changes the part of the
## land it touched and everything else stays where it is, without a flicker.
var _standing := {}
var _standing_now := {}

func _slot_same(id: String, mark: int) -> bool:
	var old = _standing.get(id)
	if old == null or old.mark != mark:
		return false
	for nd in old.nodes:
		if not is_instance_valid(nd) or (nd as Node).is_queued_for_deletion() or (nd as Node).get_parent() != _scatter:
			return false
	_standing_now[id] = old
	return true


func _slot_begin(id: String) -> int:
	var old = _standing.get(id)
	if old != null:
		for nd in old.nodes:
			if is_instance_valid(nd):
				(nd as Node).queue_free()
	return _scatter.get_child_count()


func _slot_end(id: String, mark: int, from: int) -> void:
	var nodes := []
	for i in range(from, _scatter.get_child_count()):
		nodes.append(_scatter.get_child(i))
	_standing_now[id] = {"mark": mark, "nodes": nodes}


func _build_scatter() -> void:
	# (anything standing that this landscape did not put in a slot goes)
	var known := {}
	for id in _standing:
		for nd in _standing[id].nodes:
			known[nd] = true
	for c in _scatter.get_children():
		if not known.has(c):
			c.queue_free()
	_standing_now = {}
	var f0 := _slot_begin("floaters")
	_build_floaters()
	_slot_end("floaters", 0, f0)
	var kinds: Array = VistaScatter.KINDS.duplicate()
	for k in scatter:
		if str(k).begins_with("z") and not k in kinds:
			kinds.append(k)
	var bill := recipe.tree_billboards
	for kind in kinds:
		var setup := _kind_setup(kind)
		if setup.mesh == null and not setup.builtin:
			continue
		var per: Dictionary = scatter.get(kind, {})
		if show_surroundings and outskirts.has(kind):
			# (with what stands past the edge: its chunk keys lie outside the map's)
			per = per.duplicate()
			per.merge(outskirts[kind])
		var builtin: bool = setup.builtin
		if builtin:
			_build_tree_lod(kind, per, setup, bill)
			continue
		if kind == "shrub" and setup.far != null:
			_build_shrub_lod(per, setup)
			continue
		var vars: Array = setup.get("variants", [])
		var vmeshes := []
		for v in vars:
			vmeshes.append(v.mesh)
			vmeshes.append(v.mat)
		var look := hash([setup.mesh, setup.mat, setup.near, setup.shadow, float(setup.get("shadow_reach", 0.0)), vmeshes])
		for key in per:
			var arr: PackedFloat32Array = per[key]
			if arr.size() == 0:
				continue
			var id := "%s|%s" % [kind, key]
			var mark := hash([hash(arr), look])
			if _slot_same(id, mark):
				continue
			var from := _slot_begin(id)
			_mm_key = key
			if vars.is_empty():
				_add_mm(kind, setup.mesh, setup.mat, arr, arr.size() / 16, 0.0, setup.near, setup.shadow, float(setup.get("shadow_reach", 0.0)))
			else:
				# scanned pieces: each thing takes one of them, by its own random number
				var share := []
				for v in vars:
					share.append(PackedFloat32Array())
				for i in range(0, arr.size(), 16):
					# (not through a cast: that would fill a copy)
					share[VistaScanProps.pick(arr[i + 12], vars.size())].append_array(arr.slice(i, i + 16))
				for vi in vars.size():
					var part: PackedFloat32Array = share[vi]
					if part.size() > 0:
						_add_mm(kind, vars[vi].mesh, vars[vi].mat, part, part.size() / 16, 0.0, setup.near, setup.shadow, float(setup.get("shadow_reach", 0.0)))
			_slot_end(id, mark, from)
	for id in _standing:
		if not _standing_now.has(id):
			for nd in _standing[id].nodes:
				if is_instance_valid(nd):
					(nd as Node).queue_free()
	_standing = _standing_now
	_standing_now = {}
	VistaTrees.drop_parts()
	# rocks already gathered stay gone
	for hv in harvested:
		VistaHarvest.hide_instance(_scatter, hv[0], hv[1])


## Vista's own trees: every tree picks its mesh by its own distance (VistaTreeLod), and
## the billboards beyond are chunk MultiMeshes whose shader hides them close by.
func _build_tree_lod(kind: String, per: Dictionary, setup: Dictionary, bill: bool) -> void:
	var by_variant := {}
	var imps := {}
	for key in per:
		var arr: PackedFloat32Array = per[key]
		var chunk := {}
		for i in range(0, arr.size(), 16):
			var vi := int(arr[i + 14] + 0.5)
			if not by_variant.has(vi):
				by_variant[vi] = PackedFloat32Array()
			by_variant[vi].append_array(arr.slice(i, i + 16))
			if not chunk.has(vi):
				chunk[vi] = PackedFloat32Array()
			chunk[vi].append_array(arr.slice(i, i + 16))
		if not bill:
			continue
		for vi in chunk:
			# (both shapes of a kind share the billboard picture of the first)
			var base := int(vi) % VistaTrees.SHAPE_STEP
			if not imps.has(base):
				imps[base] = VistaImpostors.get_atlas("%s_%d" % [kind, base])
			var imp: Dictionary = imps[base]
			if imp.is_empty():
				continue
			var garr: PackedFloat32Array = chunk[vi]
			var bid := "%s_billboard|%s|%d" % [kind, key, vi]
			var bmat := _impostor_mat(kind, base, imp)
			var bmark := hash([hash(garr), bmat, float(setup.far_end)])
			if _slot_same(bid, bmark):
				continue
			var bfrom := _slot_begin(bid)
			_mm_key = key
			_add_mm(kind + "_billboard", VistaImpostors.quad_for(imp), bmat, garr, garr.size() / 16, 0.0, setup.far_end * 1.5, false)
			_slot_end(bid, bmark, bfrom)
	var have_bill := false
	for vi in imps:
		if not (imps[vi] as Dictionary).is_empty():
			have_bill = true
	var lo_end: float = setup.mid if have_bill else setup.far_end
	var gs := []
	var shapes: Array = by_variant.keys()
	shapes.sort()
	for vi in shapes:
		var g := {"kind": kind, "variant": vi, "data": by_variant[vi], "hi": VistaTrees.mesh(kind, vi), "lo": VistaTrees.mesh(kind, vi, true)}
		# (Ultra: the close-up trees past proxy_from in a lighter mesh; the other qualities
		# already start the middle-distance mesh about there)
		# (every quality; Ultra only before)
		g["mid"] = VistaTrees.mesh_lite(kind, vi)
		g["near_shadow"] = g["lo"]
		g["lo"] = VistaTrees.mesh_lite(kind, vi, true)
		# (and from 150 m a lighter one again: see VistaTreeLod.lite_from)
		if lo_end > 160.0:
			g["lo2"] = VistaTrees.mesh_lite(kind, vi, true, 0.32)
		# (the shadow stand-ins as one surface each: the same two meshes, trunk and leaves
		# in one draw call)
		var near_one := VistaTrees.mesh_shadow(kind, vi)
		var far_one := VistaTrees.mesh_shadow(kind, vi, 0.6)
		if near_one != null and far_one != null:
			g["near_shadow_one"] = near_one
			g["shadow_one"] = far_one
		gs.append(g)
	var lid := "lod|" + kind
	var lmark := hash([float(setup.near), lo_end, setup.shadow, quality_level()])
	# The trees of this kind already standing take the new list: only the blocks of
	# forest that differ are made again.
	var kept := false
	if _slot_same(lid, lmark):
		var standing: VistaTreeLod = _standing_now[lid].nodes[0] if _standing_now[lid].nodes.size() == 1 else null
		if standing != null and standing.update_groups(gs):
			kept = true
		else:
			_standing_now.erase(lid)
	if not kept:
		var lfrom := _slot_begin(lid)
		var lod := VistaTreeLod.new()
		lod.name = kind.capitalize() + "Lod"
		lod.set_meta("base_hi", setup.near)
		lod.hi_dist = setup.near * _lod_scale
		lod.lo_dist = lo_end
		if have_bill:
			lod.set_meta("base_lo", lo_end)
			lod.lo_dist = lo_end * _lod_scale
		lod.hi_shadows = setup.shadow
		lod.lite_from = 150.0 if lo_end > 160.0 else 0.0
		lod.lo_shadows = setup.shadow and quality_level() >= 2
		# (close by, a tree's shadow comes from its full mesh; Ultra keeps that at any distance)
		# (Ultra used to throw every close-up tree's shadow with its full mesh, out to 120 m:
		# more triangles in the shadow maps than in the picture. Past 60 m the shadow map
		# cannot show the difference between the full tree and the lighter one.)
		# (Ultra: 18 m. 12 m was tried: the benchmark's price row promised 0.5 ms of a
		# frame on an RTX 3080 Ti at 1440p, and the lap came out the same, 7.73 ms against
		# 7.75. Few trees stand between 12 and 18 m of the camera.)
		lod.proxy_from = [20.0, 22.0, 24.0, 18.0][quality_level()]
		# Ultra: middle-distance trees further than this throw no shadow of their own (the
		# ground's hill shadows go on past it); in the last shadow step a tree's shadow is a
		# soft smudge a few texels wide, and drawing them was a third of the shadow cost.
		if quality_level() >= 3:
			lod.lo_shadow_dist = 105.0
		lod.camera_fn = current_camera
		lod.groups = gs
		_scatter.add_child(lod)
		_slot_end(lid, lmark, lfrom)
	if have_bill:
		_bill_cut = lo_end
		_set_bill_cut(lo_end * _lod_scale)
	else:
		_set_bill_cut(lo_end)


## Where the trees' lighter meshes dissolve into their billboards (the trees' own fade
## and the billboards' near cut).
func _set_bill_cut(d: float) -> void:
	VistaTrees.set_fade(d - FADE_BAND, d)
	for im in _impostor_mats.values():
		im.set_shader_parameter("near_cut", d)
		im.set_shader_parameter("near_band", FADE_BAND)


# the billboard distance before _lod_scale (0: no billboards)
var _bill_cut := 0.0


const FADE_BAND := 18.0


## Vista's own bushes pick their mesh by their own distance, as its trees do: the full
## bush close by, and further out a lighter one of about a seventh of the triangles.
## (They used to be drawn in full as far as they were seen: in a forest that was more
## triangles than all the close-up trees together.) Their shadows reach as far as before.
func _build_shrub_lod(per: Dictionary, setup: Dictionary) -> void:
	var data := PackedFloat32Array()
	for key in per:
		data.append_array(per[key])
	if data.is_empty():
		return
	var gs := [{"kind": "shrub", "variant": 0, "data": data, "hi": setup.mesh, "lo": setup.far}]
	if setup.has("bush"):
		# The built-in bushes come in three shapes (each bush takes one by its own random
		# number), and in three weights: the full twiggy bush within 12 m, the same thinned
		# to 35% of its leaf sprays, each grown to cover as much, to `split`, and the far
		# mesh thinned beyond. (Since 2.32; one shape in two weights before.)
		var sp: String = setup.bush
		var by_shape := [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
		for i in range(0, data.size(), 16):
			var sh := clampi(int(fposmod(data[i + 12] * 7.31, 1.0) * VistaTrees.SHAPES), 0, VistaTrees.SHAPES - 1)
			by_shape[sh].append_array(data.slice(i, i + 16))
		gs = []
		for sh in VistaTrees.SHAPES:
			if (by_shape[sh] as PackedFloat32Array).is_empty():
				continue
			var sg := {"kind": "shrub", "variant": sh, "data": by_shape[sh], "hi": VistaTrees.species_mesh(sp, sh),
				"mid": VistaTrees.species_lite(sp, sh, false, 0.35), "near_shadow": VistaTrees.species_lite(sp, sh, true, 0.3),
				"lo": VistaTrees.species_lite(sp, sh, true, 0.3)}
			var s_one := VistaTrees.species_shadow(sp, sh, 0.3)
			if s_one != null:
				sg["near_shadow_one"] = s_one
				sg["shadow_one"] = s_one
			gs.append(sg)
	var reach := float(setup.get("shadow_reach", 0.0))
	var lid := "lod|shrub"
	var lmark := hash([float(setup.split), float(setup.near), setup.shadow, reach, quality_level(), gs.size(), 232])
	if _slot_same(lid, lmark):
		var standing: VistaTreeLod = _standing_now[lid].nodes[0] if _standing_now[lid].nodes.size() == 1 else null
		if standing != null and standing.update_groups(gs):
			return
		_standing_now.erase(lid)
	var lfrom := _slot_begin(lid)
	var lod := VistaTreeLod.new()
	lod.name = "ShrubLod"
	lod.set_meta("base_hi", setup.split)
	lod.hi_dist = setup.split * _lod_scale
	lod.lo_dist = setup.near
	lod.hi_shadows = setup.shadow
	lod.lo_shadows = setup.shadow
	lod.lo_shadow_dist = reach if reach > 0.0 else INF
	# (Ultra: no bush shadows of their own past 90 m, where one is a few texels of the last
	# shadow step)
	if quality_level() >= 3:
		lod.lo_shadow_dist = minf(lod.lo_shadow_dist, 60.0)
	lod.proxy_from = 12.0 if setup.has("bush") else [16.0, 20.0, 26.0, 20.0][quality_level()]
	lod.camera_fn = current_camera
	lod.groups = gs
	_scatter.add_child(lod)
	_slot_end(lid, lmark, lfrom)


## Rocks and islets hanging in the air (recipe.floating_rocks): big ones with a few
## small companions, higher over low ground, mossy on top.
func _build_floaters() -> void:
	var amount := clampf(recipe.floating_rocks, 0.0, 1.0)
	if amount <= 0.001 or heights.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(recipe.seed, roundi(recipe.world_offset.x), roundi(recipe.world_offset.y))) + 5
	var groups := maxi(int(round(amount * 14.0 * pow(size / 512.0, 2.0))), 1)
	var per_mesh := [PackedFloat32Array(), PackedFloat32Array()]
	for g in groups:
		var c := Vector2(rng.randf_range(-0.46, 0.46), rng.randf_range(-0.46, 0.46)) * size
		var big := rng.randf_range(5.0, 15.0)
		var base_y := maxf(height_at(c.x, c.y), water_level) + rng.randf_range(16.0, 30.0) + big * 2.2
		for k in 1 + rng.randi_range(2, 5):
			var s := big if k == 0 else big * rng.randf_range(0.12, 0.45)
			var o := Vector2.ZERO if k == 0 else Vector2.from_angle(rng.randf() * TAU) * big * rng.randf_range(1.1, 2.6)
			var y := base_y + (0.0 if k == 0 else rng.randf_range(-big * 1.2, big * 0.9))
			var p := Vector3(c.x + o.x, maxf(y, height_at(c.x + o.x, c.y + o.y) + s * 2.0 + 3.0), c.y + o.y)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * rng.randf_range(0.8, 1.25), s * rng.randf_range(0.7, 1.1), s * rng.randf_range(0.8, 1.25)))
			per_mesh[rng.randi() % 2].append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, p.x, b.x.y, b.y.y, b.z.y, p.y,
				b.x.z, b.y.z, b.z.z, p.z, rng.randf(), 0.0, 0.0, 1.0]))
	for i in 2:
		var arr: PackedFloat32Array = per_mesh[i]
		if arr.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = VistaMeshes.get_mesh("islet" if i == 0 else "islet_b")
		mm.instance_count = arr.size() / 16
		mm.buffer = arr
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FloatingRocks%d" % i
		mmi.multimesh = mm
		mmi.material_override = mats.rock
		mmi.set_meta("kind", "floating_rock")
		mmi.set_meta("near", true)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi.custom_aabb = AABB(Vector3(-size * 0.5, -50, -size * 0.5), Vector3(size, 600, size))
		_scatter.add_child(mmi)


var _mm_key: Variant = null
func _add_mm(nm: String, mesh: Mesh, mat: Material, arr: PackedFloat32Array, count: int, begin: float, end: float, shadow: bool, shadow_reach: float = 0.0) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	mm.buffer = arr
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	var kind := nm.trim_suffix("_far").trim_suffix("_billboard")
	mmi.set_meta("kind", kind)
	mmi.set_meta("key", _mm_key)
	if not Engine.is_editor_hint():
		mmi.set_meta("data", arr)  # shares memory with the scatter arrays; used for gathering and digging
	mmi.set_meta("near", not (nm.ends_with("_far") or nm.ends_with("_billboard")))
	if mat:
		mmi.material_override = mat
	# (ranges a margin wider than meant, so a first look from near the line finds the
	# thing: see _set_chunk_range)
	mmi.visibility_range_begin = maxf(begin - 10.0, 0.01) if begin > 0.0 else 0.0
	mmi.visibility_range_begin_margin = 10.0 if begin > 0.0 else 0.0
	mmi.visibility_range_end = end + 10.0 if end > 0.0 else 0.0
	mmi.visibility_range_end_margin = 10.0 if end > 0.0 else 0.0
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scatter.add_child(mmi)
	if shadow and shadow_reach > 0.0 and (end <= 0.0 or shadow_reach < end):
		# Seen from far off, but its shadow matters only close by: the thing itself is
		# drawn without a shadow, and a twin that is nothing but shadow (the same
		# MultiMesh, no extra memory) is drawn within the shadow's reach.
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var twin := MultiMeshInstance3D.new()
		twin.name = nm + "_shadow"
		twin.multimesh = mm
		if mat:
			twin.material_override = mat
		twin.set_meta("shadow_twin", true)
		twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		twin.visibility_range_end = shadow_reach
		twin.visibility_range_end_margin = 8.0
		_scatter.add_child(twin)


# ---------------------------------------------------------------- grass
## Lattice offsets (x, z) whose larger coordinate lies in (r_in, r_out], `step` apart.
static func _ring(step: float, r_in: float, r_out: float) -> PackedFloat32Array:
	var n := int(r_out / step)
	var buf := PackedFloat32Array()
	for j in range(-n, n + 1):
		for i in range(-n, n + 1):
			var x := i * step
			var z := j * step
			var m := maxf(absf(x), absf(z))
			if m <= r_in or m > r_out:
				continue
			buf.append_array([1.0, 0.0, 0.0, x, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, z])
	return buf


func _lattice_mmi(nm: String, mesh: Mesh, buf: PackedFloat32Array, extent: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = buf.size() / 12
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.name = nm
	mmi.multimesh = mm
	mmi.material_override = mats.grass
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-extent - 5, -2000, -extent - 5), Vector3(extent * 2 + 10, 4000, extent * 2 + 10))
	return mmi


## A lattice round the camera cut into square tiles, each its own MultiMesh with its own
## box. The lattice surrounds the camera, so as one piece it is always on screen and every
## blade in it is worked out every frame; in tiles, those behind and beside the view are
## not drawn at all. Small lattices stay in one piece (a tile costs a draw call).
func _lattice_tiles(nm: String, mesh: Mesh, buf: PackedFloat32Array, extent: float, margin: float, across: float = 3.0, least: int = 1200, min_tile: float = 9.0) -> Array:
	var count := buf.size() / 12
	if count < least:
		return [_lattice_mmi(nm, mesh, buf, extent)]
	var reach := 0.0
	for k in range(0, buf.size(), 12):
		reach = maxf(reach, maxf(absf(buf[k + 3]), absf(buf[k + 11])))
	var tile := maxf(reach / across, min_tile)
	var groups := {}
	for k in range(0, buf.size(), 12):
		var key := Vector2i(floori(buf[k + 3] / tile), floori(buf[k + 11] / tile))
		if not groups.has(key):
			groups[key] = PackedFloat32Array()
		# (not through a cast: that appends to a copy, and for a long time left every tiled
		# ring empty, so that grass was drawn in its nearest ring only)
		groups[key].append_array(buf.slice(k, k + 12))
	var out := []
	for key in groups:
		var mmi := _lattice_mmi("%s_%d_%d" % [nm, key.x + 8, key.y + 8], mesh, groups[key], extent)
		# (tall enough for any land here; VistaGrassBoxes then keeps each box only as tall
		# as the land under the tile, or a box this tall would cross every side of the
		# view and no tile would ever be left out)
		mmi.custom_aabb = AABB(Vector3(key.x * tile - margin, -2000.0, key.y * tile - margin), Vector3(tile + margin * 2.0, 4000.0, tile + margin * 2.0))
		out.append(mmi)
	return out


## A ring is cut into tiles this many to its half-width (so 6 by 6 over the whole ring).
const TILES_ACROSS := 3.0

## Plant rings are cut 4 by 4: they hold far fewer triangles than the grass, so finer
## tiles would cost more in draw calls than they leave out.
const PLANT_TILES_ACROSS := 2.0

## How many plants a ring must hold before it is cut into tiles: enough that the ring is
## 25,000 triangles or more (below that, the extra draw calls cost more than they save).
func _tile_from(mesh: Mesh) -> int:
	var tris := 1
	if mesh is ArrayMesh and mesh.get_surface_count() > 0:
		var ic: int = (mesh as ArrayMesh).surface_get_array_index_len(0)
		tris = maxi((ic if ic > 0 else (mesh as ArrayMesh).surface_get_array_len(0)) / 3, 1)
	return maxi(60, int(25000.0 / tris))


## Grass in four rings round the camera (full clumps close up, lighter ones further
## out), and the small plants (ferns, flowers, mushrooms, stones...) as layers of their
## own, all drawn by grass.gdshader from the landscape textures.
## Grass and small plants (see VistaGrassField): rings round the camera, as before, but
## kept in patches of ground worked out once on worker threads, and only where something
## grows. Four rings of grass: full clumps to r1, lighter ones to r2, then a lattice of
## twice the step to r3 and of four times the step to `radius`, with broad one-triangle
## blades. Each small-plant layer is its own lattice, drawn in full in the inner part of
## its ring and with a lighter mesh further out.
func _build_grass() -> void:
	var q := quality_level()
	var radius: float = [30.0, 50.0, 70.0, 80.0][q]
	var spacing: float = [0.75, 0.6, 0.5, 0.48][q] / clampf(sqrt(maxf(recipe.grass_density, 0.05)), 0.6, 1.3)
	var plants_on := recipe.plant_density > 0.01
	_grass_field.clear()
	if _grass:
		remove_child(_grass)
		_grass.queue_free()
		_grass = null
	if recipe.grass_density <= 0.01 and not plants_on:
		return
	var r1: float = [5.0, 8.0, 10.0, 8.0][q]
	var r2: float = [9.0, 16.0, 20.0, 20.0][q]
	var r3: float = [18.0, 30.0, 40.0, 44.0][q]
	var grass_on := recipe.grass_density > 0.01
	# (the parent of the patches; it holds no grass itself and stays at the land's origin)
	_grass = _lattice_mmi("Grass", VistaMeshes.get_mesh("grass"), PackedFloat32Array(), radius)
	add_child(_grass, false, Node.INTERNAL_MODE_BACK)
	var tall := recipe.grass_height / 0.6 * 1.5
	var layers := []
	if grass_on:
		var s2 := spacing * 2.0
		var s4 := spacing * 4.0
		# (the nearest ring, the heaviest, in patches of 5 m so that little of a patch lies
		# outside it; the same lattice again for the second ring, in patches of 8 m)
		layers.append({"kind": 0, "step": spacing, "salt": Vector2.ZERO, "size": 5.0, "parts": [
			# (on Ultra the grass within 7 m throws a shadow; further out a blade's shadow is
			# under a pixel wide)
			{"name": "GrassNear", "mesh": VistaMeshes.get_mesh("grass"), "band": Vector2(-1.0, r1), "grow": tall,
				"params": {"layer": 0.0, "layer_reach": 1.0}},
			# (its shadow, in the clumps of the next ring: 66 triangles to the near clump's
			# 238, and a blade's shadow is soft at the edges whichever throws it)
			{"name": "GrassNearShadow", "mesh": VistaMeshes.get_mesh("grass_mid"), "band": Vector2(-1.0, r1), "grow": tall,
				"params": {"layer": 0.0, "layer_reach": 1.0}, "shadow_within": 7.0 if q >= 3 else 0.0, "shadow_only": true}]})
		layers.append({"kind": 0, "step": spacing, "salt": Vector2.ZERO, "size": 8.0, "parts": [
			{"name": "GrassMid", "mesh": VistaMeshes.get_mesh("grass_mid"), "band": Vector2(r1, r2), "grow": tall,
				"params": {"layer": 0.0, "layer_reach": 1.0}}]})
		# (a coarse ring's lattice does not move in step with the finer one inside it: it
		# starts a little inside that one's edge, so there is never a bare strip between)
		layers.append({"kind": 0, "step": s2, "salt": Vector2(2.0 * 7.1, 2.0 * 2.9), "size": 16.0, "parts": [
			{"name": "GrassFar", "mesh": VistaMeshes.get_mesh("grass_far"), "band": Vector2(r2 - s2 * 0.5, r3), "grow": tall * 2.0,
				"params": {"layer": 0.0, "layer_reach": 2.0}}]})
		layers.append({"kind": 0, "step": s4, "salt": Vector2(4.0 * 7.1, 4.0 * 2.9), "size": 32.0, "parts": [
			{"name": "GrassEdge", "mesh": VistaMeshes.get_mesh("grass_far"), "band": Vector2(r3 - s4 * 0.75, radius + s4), "grow": tall * 4.0,
				"params": {"layer": 0.0, "layer_reach": 4.0}}]})
	# (scanned plants from Medium up: on Low the built ones are a fraction of the triangles)
	var use_scans := scanned_plants and q >= 1
	if plants_on:
		var prange: float = [26.0, 36.0, 46.0, 46.0][q]
		var li := 0
		for L in VistaPlants.layers_for(recipe.preset):
			li += 1
			# (the layer's number is kept even when it is left out, so every plant stays put)
			if q == 0 and String(L.mesh) in VistaPlants.LITTER:
				continue
			if use_scans and VistaPlantScans.has(String(L.mesh)):
				# One scan stands at each spot (see VistaGrassField._share), where
				# every scan of the kind used to stand in the others. Twice the spots for a
				# kind of three or more, half as many again for a kind of two: the ground is
				# as covered as it was, by separate plants, with fewer triangles.
				var kinds := VistaPlantScans.count(String(L.mesh))
				var more := 2.0 if kinds >= 3 else (1.5 if kinds == 2 else 1.0)
				L.w0 = (L.w0 as Vector4) * more
				L.w1 = (L.w1 as Vector4) * more
				L.wk = (L.wk as Vector4) * more
				L.max = float(L.max) * more
			var reach: float = prange * float(L.reach)
			var step := clampf(1.0 / sqrt(float(L.max) * maxf(recipe.plant_density, 1.0)), 0.8, 6.0)
			var pname := "Plants" + String(L.mesh).to_pascal_case()
			var params := {"layer": float(li), "layer_spacing": step, "layer_reach": reach / radius, "layer_w0": L.w0, "layer_w1": L.w1,
				"layer_wk": L.wk, "layer_sway": L.sway, "layer_tint_a": L.tint_a, "layer_tint_b": L.tint_b}
			var lname := String(L.mesh)
			if lname == "stones":
				# Stones take the hue of the land's rock (a red land has red stones), at
				# their own brightness.
				var gc2: Color = recipe.ground_colors[2] if recipe.ground_colors.size() > 2 else Color.WHITE
				var hue := Vector3(recipe.ground_tint.r * recipe.rock_tint.r * gc2.r, recipe.ground_tint.g * recipe.rock_tint.g * gc2.g,
					recipe.ground_tint.b * recipe.rock_tint.b * gc2.b)
				hue /= maxf(hue.dot(Vector3(0.3, 0.55, 0.15)), 0.05)
				hue = Vector3.ONE.lerp(hue.clamp(Vector3.ONE * 0.4, Vector3.ONE * 1.8), 0.75)
				for tk in ["layer_tint_a", "layer_tint_b"]:
					var tv: Variant = params[tk]
					if tv is Vector4:
						params[tk] = Vector4(tv.x * hue.x, tv.y * hue.y, tv.z * hue.z, tv.w)
					elif tv is Color:
						params[tk] = Color(tv.r * hue.x, tv.g * hue.y, tv.b * hue.z, tv.a)
			var scans: Array = VistaPlantScans.variants(lname, AABB()) if use_scans and VistaPlantScans.has(lname) else []
			if scans.is_empty() and lname in VistaPlants.SCAN_ONLY:
				continue
			var pmesh: Mesh = null if lname in VistaPlants.SCAN_ONLY else VistaMeshes.get_mesh("plant_" + lname)
			# The plants with the most triangles are drawn in full only in the inner part of
			# their ring; further out the same plant stands in a lighter mesh. The full plants
			# have patches sized to their ring (about a third of its width, at least four
			# steps of the lattice): a patch reaching far outside its ring has the shader turn
			# away most of its plants, corner by corner, and the first 32 m patches had the
			# heaviest meshes worked through about four times over. The lighter meshes
			# further out keep larger patches, which cost fewer draw calls.
			var split := maxf(reach * 0.2, 8.0)
			var parts := []
			if not scans.is_empty():
				# Scanned plants: two or three different ones to a kind, each a part of its
				# own that draws its share of the spots, right out to the ring's edge (the
				# engine switches each to lighter versions of itself with distance, so a
				# photographed fern does not turn into a drawn one ten metres off).
				# Scanned stones, sticks and bark likewise, in a material of their own
				# (whole shapes: nothing is cut out of them).
				var solid := VistaPlantScans.is_debris(lname)
				var mkey := "debris_photo" if solid else "plant_photo"
				if mats.get(mkey) == null:
					mats[mkey] = VistaPlantScans.material(mats.grass, solid)
				# (since 2.49 the full scan only within the first metres, in small patches, and
				# a lighter mesh of the same plant from there to the ring's edge: see
				# VistaPlantScans.far_variants)
				var lite: Array = VistaPlantScans.far_variants(lname)
				# (the triangles of one plant of this kind, on average)
				var scan_tris := 0.0
				for sm: Mesh in scans:
					scan_tris += float(sm.surface_get_array_index_len(0)) / 3.0 / float(scans.size())
				for vi in scans.size():
					var vparams := params.duplicate()
					vparams["layer_variant"] = Vector2(vi, scans.size())
					# (the taller the plant, the further out it is drawn in full: a fern to
					# 20 m, where it is under thirty pixels tall at 1440p; a dandelion or a
					# stone to 10 m)
					var near_to := minf(clampf((scans[vi] as Mesh).get_aabb().end.y * 24.0, 10.0, 20.0), reach * 0.5)
					# (only the kinds there are many of: each split is two sets of patches to
					# work out and keep, and a kind with a few hundred plants in reach is not
					# worth its second set)
					var many := PI * reach * reach * float(L.max) * maxf(recipe.plant_density, 0.0) * scan_tris >= 250000.0
					if many and vi < lite.size() and lite[vi] != null and near_to + step * 2.0 < reach:
						parts.append([{"name": pname + "Scan%d" % vi, "mesh": scans[vi], "band": Vector2(-1.0, near_to), "grow": 1.4,
							"params": vparams, "material": mats[mkey], "variant": Vector2(vi, scans.size())}, maxf(near_to, 16.0)])
						parts.append([{"name": pname + "Scan%dFar" % vi, "mesh": lite[vi], "band": Vector2(near_to, reach + step), "grow": 1.4,
							"params": vparams, "material": mats[mkey], "variant": Vector2(vi, scans.size())}, reach * 2.0 / 3.0])
						continue
					var part := {"name": pname + "Scan%d" % vi, "mesh": scans[vi], "band": Vector2(-1.0, reach + step), "grow": 1.4,
						"params": vparams, "material": mats[mkey], "variant": Vector2(vi, scans.size())}
					parts.append([part, reach * 2.0 / 3.0])
			elif split + step * 2.0 < reach and VistaPlants.has_far(String(L.mesh)):
				parts.append([{"name": pname, "mesh": pmesh, "band": Vector2(-1.0, split), "grow": 1.4, "params": params}, split * 2.0 / 3.0])
				parts.append([{"name": pname + "Far", "mesh": VistaMeshes.get_mesh("plant_" + String(L.mesh) + "_lo"), "band": Vector2(split, reach + step),
					"grow": 1.4, "params": params}, 32.0 if step < 2.0 else 64.0])
			else:
				parts.append([{"name": pname, "mesh": pmesh, "band": Vector2(-1.0, reach + step), "grow": 1.4, "params": params}, reach * 2.0 / 3.0])
			for pp in parts:
				# (the same lattice and roll for both parts: a plant keeps its spot as it
				# passes from one to the other)
				var psize := clampf(snappedf(float(pp[1]), 4.0), maxf(step * 4.0, 8.0), 32.0 if step < 2.0 else 64.0)
				layers.append({"kind": 1, "step": step, "salt": Vector2(li * 13.7, li * 5.3), "size": psize,
					"plant": {"w0": L.w0, "w1": L.w1, "wk": L.wk, "sway": float(L.sway)}, "parts": [pp[0]]})
	_grass.set_meta("spacing", spacing)
	mats.grass.set_shader_parameter("baked", true)
	# (the scans' materials too, now: they copied the grass material's settings before
	# this one was set, and went on working out every plant in the shader until their
	# next full copy)
	for mk in ["plant_photo", "debris_photo"]:
		if mats.get(mk):
			(mats[mk] as ShaderMaterial).set_shader_parameter("baked", true)
	mats.grass.set_shader_parameter("spacing", spacing)
	mats.grass.set_shader_parameter("radius", radius)
	mats.grass.set_shader_parameter("plant_density", minf(recipe.plant_density, 1.0))
	VistaEdge.warm()
	_grass_field.setup(_grass, mats.grass, layers, _grass_source())
	_grass_field.keep_all = false
	_prepare_total = 0
	if build_all_first and not Engine.is_editor_hint():
		# the grass and plants of the whole map, worked out now and kept (nearest first)
		_prepare_total = _grass_field.prebuild(build_threads, build_all_budget_mb)
	_ring_center = Vector2(INF, INF)
	# (in the game, the first time: everything in reach is there before the first picture)
	_grass_flush = not Engine.is_editor_hint()
	_follow_camera()


## What the grass patches are worked out from: the land and its maps as they are now.
func _grass_source() -> Dictionary:
	if heights.is_empty() or masks.is_empty():
		return {}
	var holes := PackedByteArray()
	var hm := zone_paint_res()
	if _holes.size() == hm * hm:
		holes = _holes
	var grow_share := 1.0
	if _bare.size() == _bare_m * _bare_m and _bare_m > 1:
		# (nothing grows past the play area's margin or on a cleared pad: to the grass that
		# is ground cut away, on a finer map than the holes are painted on)
		var both := _bare_with_holes(holes, hm)
		holes = both[0]
		hm = _bare_m
		grow_share = both[1]
	var edge: VistaEdge = null
	var reach := edge_reach() if recipe.seam_sides == 0 else 0.0
	if reach > 0.0:
		edge = VistaEdge.new()
		edge.setup(heights, n, size, water_level, float(last_snapshot.get("relief", recipe.relief)) if not last_snapshot.is_empty() else recipe.relief, recipe.edge_blend, recipe.seam_sides)
		edge.set_rivers(river_surfaces)
	var out := {"h": heights, "n": n, "size": size, "m": int(masks.m), "s0": masks.splat0, "s1": masks.splat1, "ed": masks.edges,
		"holes": holes, "hole_m": hm, "water": water_level if water_level > -999.0 else -100000.0,
		"density": clampf(recipe.grass_density, 0.0, 1.5), "plant_density": minf(recipe.plant_density, 1.0), "edge": edge, "reach": reach,
		"grow_share": grow_share, "grass_mean": _grass_mean}
	if edge != null and VistaFast.does_edge():
		# (what the native library reads to work out the patches past the edge itself)
		out["edge_data"] = edge.native_data()
	return out


var _bare := PackedByteArray()
var _grass_mean := 0.6
var _bare_m := 0
var _bare_mark := 0
var _bare_kept := []


# The map of where nothing small grows (see VistaPlayArea.bare) with the holes cut in the
# ground added to it, and the share of the map that is left to grow on. Kept until either changes.
func _bare_with_holes(holes: PackedByteArray, hm: int) -> Array:
	var key := [_bare_mark, hash(holes) if not holes.is_empty() else 0]
	if _bare_kept.size() == 3 and _bare_kept[0] == key:
		return [_bare_kept[1], _bare_kept[2]]
	var out := _bare.duplicate()
	var m := _bare_m
	if holes.size() == hm * hm and hm > 1:
		for j in m:
			var hj := clampi(roundi(float(j) / (m - 1) * (hm - 1)), 0, hm - 1) * hm
			for i in m:
				if holes[hj + clampi(roundi(float(i) / (m - 1) * (hm - 1)), 0, hm - 1)] != 0:
					out[j * m + i] = 255
	var share := float(out.count(0)) / float(m * m)
	_bare_kept = [key, out, share]
	return [out, share]


## The ground's slope and hollows per height-map cell, worked out on the graphics card
## (see VistaGroundInfo): again whenever the heights change.
func _draw_ground_info() -> void:
	if _ground_info == null or hm_tex == null or mats.is_empty():
		return
	_ground_info.draw(hm_tex, n, size)
	mats.terrain.set_shader_parameter("ground_info", _ground_info.get_texture())
	mats.terrain.set_shader_parameter("info_on", 1.0)


## The land under the grass changed (a rectangle of height-map cells, or all of it).
func _grass_land_changed(rect: Rect2i = Rect2i()) -> void:
	if _grass == null or _grass_field.layers.is_empty():
		return
	var src := _grass_source()
	if src.is_empty():
		return
	if rect.size == Vector2i.ZERO:
		_grass_field.set_source(src)
		return
	_grass_field.src = src
	var sp := size / float(n - 1)
	_grass_field.touch_rect(Rect2(-size * 0.5 + rect.position.x * sp, -size * 0.5 + rect.position.y * sp, rect.size.x * sp, rect.size.y * sp))


## The grass as a lattice that follows the camera, with the shader working out every clump
## (Vista before version 0). Baked scenes still use it: they have no worker threads of Vista's
## to work out patches, and saved this way they need nothing but the map's pictures.
## Returns the parent node (not added to the scene), or null when there is no grass.
func _lattice_grass() -> MultiMeshInstance3D:
	var q := quality_level()
	# Four rings: full clumps to r1, lighter ones to r2, then a lattice of twice the step to
	# r3 and of four times the step to `radius`, with broad one-triangle blades. A ring four
	# times coarser costs a sixteenth for the same ground, which is what lets grass reach
	# 30 to 95 m for about what the nearest ring alone used to cost.
	var radius: float = [30.0, 50.0, 70.0, 80.0][q]
	var spacing: float = [0.75, 0.6, 0.5, 0.48][q] / clampf(sqrt(maxf(recipe.grass_density, 0.05)), 0.6, 1.3)
	var plants_on := recipe.plant_density > 0.01
	if recipe.grass_density <= 0.01 and not plants_on:
		return null
	var r1: float = [5.0, 8.0, 10.0, 8.0][q]
	var r2: float = [9.0, 16.0, 20.0, 20.0][q]
	var r3: float = [18.0, 30.0, 40.0, 44.0][q]
	var grass_on := recipe.grass_density > 0.01
	# (the parent of the rings; it holds no grass itself)
	var root := _lattice_mmi("Grass", VistaMeshes.get_mesh("grass"), PackedFloat32Array(), radius)
	if grass_on:
		# (the nearest ring is the heaviest: in tiles too, so the part of it behind the view is skipped)
		for tile_mmi in _lattice_tiles("GrassNear", VistaMeshes.get_mesh("grass"), _ring(spacing, -1.0, r1), radius, spacing + 1.0, TILES_ACROSS, 600, 3.0):
			if q >= 3:
				# On Ultra the nearest grass shades the ground under it: the tiles within
				# 7 m. A blade's shadow is a centimetre or two wide; further out than that
				# it is under a pixel, and the sun's softening has blurred it into the
				# ground's own shade (at first the whole 13 m ring threw one).
				var tb: AABB = tile_mmi.custom_aabb
				var near := Vector2(clampf(0.0, tb.position.x, tb.end.x), clampf(0.0, tb.position.z, tb.end.z)).length()
				if near < 7.0:
					tile_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			root.add_child(tile_mmi)
		# (a blade can stand half a step from its lattice point and lean a little further)
		for tile_mmi in _lattice_tiles("GrassMid", VistaMeshes.get_mesh("grass_mid"), _ring(spacing, r1, r2), radius, spacing + 1.5, TILES_ACROSS):
			root.add_child(tile_mmi)
		# (a coarse ring's lattice does not move in step with the finer one inside it: it
		# starts a little inside that one's edge, so there is never a bare strip between)
		var s2 := spacing * 2.0
		var s4 := spacing * 4.0
		for tile_mmi in _lattice_tiles("GrassFar", VistaMeshes.get_mesh("grass_far"), _ring(s2, r2 - s2 * 0.5, r3), radius, s2 + 2.5, TILES_ACROSS):
			tile_mmi.set_instance_shader_parameter("layer_reach", 2.0)
			root.add_child(tile_mmi)
		for tile_mmi in _lattice_tiles("GrassEdge", VistaMeshes.get_mesh("grass_far"), _ring(s4, r3 - s4 * 0.75, radius + s4), radius, s4 + 4.5, TILES_ACROSS):
			tile_mmi.set_instance_shader_parameter("layer_reach", 4.0)
			root.add_child(tile_mmi)
	if plants_on:
		var prange: float = [26.0, 36.0, 46.0, 46.0][q]
		var li := 0
		for L in VistaPlants.layers_for(recipe.preset):
			li += 1
			# (the layer's number is kept even when it is left out, so every plant stays put)
			if q == 0 and String(L.mesh) in VistaPlants.LITTER:
				continue
			var reach: float = prange * float(L.reach)
			var step := clampf(1.0 / sqrt(float(L.max) * maxf(recipe.plant_density, 1.0)), 0.8, 6.0)
			var pname := "Plants" + String(L.mesh).to_pascal_case()
			var parts: Array = []
			if String(L.mesh) in VistaPlants.SCAN_ONLY:
				continue
			# The plants with the most triangles are drawn in full only in the inner part of
			# their ring; further out the same plant stands in a lighter mesh.
			var split := maxf(reach * 0.2, 8.0)
			# A ring in one piece surrounds the camera, so all of it is worked out every frame,
			# what is behind the view too. A ring with enough triangles to matter is cut
			# into tiles (see _lattice_tiles), and the tiles out of view are skipped.
			var pmesh: Mesh = VistaMeshes.get_mesh("plant_" + String(L.mesh))
			if split + step * 2.0 < reach and VistaPlants.has_far(String(L.mesh)):
				var fmesh: Mesh = VistaMeshes.get_mesh("plant_" + String(L.mesh) + "_lo")
				parts = _lattice_tiles(pname, pmesh, _ring(step, -1.0, split), reach, step + 1.5, PLANT_TILES_ACROSS, _tile_from(pmesh))
				parts.append_array(_lattice_tiles(pname + "Far", fmesh, _ring(step, split, reach + step), reach, step + 1.5, PLANT_TILES_ACROSS, _tile_from(fmesh)))
			else:
				parts = _lattice_tiles(pname, pmesh, _ring(step, -1.0, reach + step), reach, step + 1.5, PLANT_TILES_ACROSS, _tile_from(pmesh))
			for mmi in parts:
				mmi.set_instance_shader_parameter("layer", float(li))
				mmi.set_instance_shader_parameter("layer_spacing", step)
				mmi.set_instance_shader_parameter("layer_reach", reach / radius)
				mmi.set_instance_shader_parameter("layer_w0", L.w0)
				mmi.set_instance_shader_parameter("layer_w1", L.w1)
				mmi.set_instance_shader_parameter("layer_wk", L.wk)
				mmi.set_instance_shader_parameter("layer_sway", L.sway)
				mmi.set_instance_shader_parameter("layer_tint_a", L.tint_a)
				mmi.set_instance_shader_parameter("layer_tint_b", L.tint_b)
				root.add_child(mmi)
	root.set_meta("spacing", spacing)
	return root


func current_camera() -> Camera3D:
	if Engine.is_editor_hint():
		var ei = Engine.get_singleton("EditorInterface")
		if ei:
			var vp = ei.get_editor_viewport_3d(0)
			if vp:
				return vp.get_camera_3d()
		return null
	return get_viewport().get_camera_3d() if is_inside_tree() else null


func _follow_camera() -> void:
	if _grass == null or not is_inside_tree():
		return
	var cam := current_camera()
	if cam == null:
		_grass_field.pump()
		return
	var lp := global_transform.affine_inverse() * cam.global_position
	var sp: float = _grass.get_meta("spacing", 0.6)
	# The rings are centred on the camera's spot, in whole steps of the grass lattice; the
	# patches stay where they are (the parent sits at the land's origin).
	var c := Vector2(snappedf(lp.x, sp), snappedf(lp.z, sp))
	if c != _ring_center:
		# (after a jump, travel or a respawn, the grass round the new spot is all there in
		# the first picture, not filled in over the next few frames)
		if not Engine.is_editor_hint() and _ring_center.x < INF and c.distance_to(_ring_center) > 40.0:
			_grass_flush = true
		_ring_center = c
		mats.grass.set_shader_parameter("ring_center", c)
		for mk in ["plant_photo", "debris_photo"]:
			if mats.get(mk):
				mats[mk].set_shader_parameter("ring_center", c)
	_grass_field.update(c, _grass_flush)
	_grass_flush = false


# ---------------------------------------------------------------- props
func _build_props() -> void:
	for c in _props.get_children():
		c.queue_free()
	for i in recipe.props.size():
		var p: Dictionary = recipe.props[i]
		var node := make_prop_node(str(p.get("scene", "")))
		if node == null:
			continue
		node.transform = p.get("xform", Transform3D())
		node.set_meta("prop_index", i)
		_props.add_child(node)


func make_prop_node(scene: String) -> Node3D:
	if scene.begins_with("builtin:"):
		var kind := scene.substr(8)
		var mi := MeshInstance3D.new()
		mi.mesh = VistaMeshes.get_mesh(kind)
		mi.material_override = mats.rock if kind in ["boulder", "cairn"] else mats.broadleaf
		mi.name = kind.capitalize()
		return mi
	if ResourceLoader.exists(scene):
		var ps = load(scene)
		if ps is PackedScene:
			return ps.instantiate() as Node3D
		if ps is Mesh:
			var mi := MeshInstance3D.new()
			mi.mesh = ps
			return mi
	return null


func add_prop(scene: String, xform: Transform3D) -> void:
	var list := recipe.props.duplicate()
	list.append({"scene": scene, "xform": xform})
	recipe.props = list
	_build_props()


func set_props(list: Array) -> void:
	recipe.props = list.duplicate(true)
	_build_props()


func nearest_prop(local_pos: Vector3, max_dist: float) -> int:
	var best := -1
	var bd := max_dist
	for i in recipe.props.size():
		var xf: Transform3D = recipe.props[i].get("xform", Transform3D())
		var d := xf.origin.distance_to(local_pos)
		if d < bd:
			bd = d
			best = i
	return best


# ---------------------------------------------------------------- live look
## The average colour of this landscape's ground (linear light), for the light it throws
## back up: each kind of ground's own colour by how much of the map it covers, and dark
## water where the map is under water.
func ground_albedo() -> Color:
	if masks.is_empty():
		return Color(0.045, 0.065, 0.02)
	var sp0: PackedByteArray = masks.splat0
	var sp1: PackedByteArray = masks.splat1
	var under: PackedByteArray = masks.under
	var acc := Color(0, 0, 0)
	var count := 0
	var gc := recipe.ground_colors
	for k in range(0, under.size(), 97):
		count += 1
		if under[k] == 1:
			acc += Color(0.02, 0.05, 0.06)
			continue
		for q in 8:
			var w := (sp0[k * 4 + q] if q < 4 else sp1[k * 4 + q - 4]) / 255.0
			if w > 0.0:
				var c: Color = VistaTextures.MEAN_COLORS[q].srgb_to_linear()
				if q < gc.size():
					var tint := gc[q].srgb_to_linear()
					c = Color(c.r * tint.r, c.g * tint.g, c.b * tint.b)
				acc += c * w
	acc = acc / maxf(count, 1.0)
	var gt := recipe.ground_tint
	return Color(acc.r * gt.r, acc.g * gt.g, acc.b * gt.b)


var _ground_albedo := Color(0.045, 0.065, 0.02)
var _sun_seen := Vector3.ZERO
var _sun_dirty := true


## Tells the ground, the rocks and the tree billboards where the sun stands, for the shade
## far ridges throw (past the distance the sun's shadow maps reach).
var _water_seen := Vector3.ZERO

## The water's share of the light: what the land mirrored in it looks like, and how
## strongly the sun draws bright lines on the bed.
var _ssr_wait := 0.0
var _ssr_dry := 0.0


## Screen reflections cost their share of every frame whether or not anything on screen
## reflects. They are kept on within 100 m of water and while the ground is wet, and
## turned off elsewhere (after four seconds away, so walking a shore does not flicker).
func _track_ssr(delta: float) -> void:
	_ssr_wait -= delta
	if _ssr_wait > 0.0 or Engine.is_editor_hint():
		return
	_ssr_wait = 0.5
	var a := sky()
	var cam := current_camera()
	if a == null or cam == null or masks.is_empty():
		return
	var lp := global_transform.affine_inverse() * cam.global_position
	var wet: Variant = (mats.terrain as ShaderMaterial).get_shader_parameter("wetness") if mats.get("terrain") else null
	var near := wet != null and float(wet) > 0.15
	if not near and masks.has("river_dist"):
		# a river within 100 m
		var mm: int = masks.m
		var ci := clampi(int(roundf((lp.x + size * 0.5) / masks.cell)), 0, mm - 1)
		var cj := clampi(int(roundf((lp.z + size * 0.5) / masks.cell)), 0, mm - 1)
		near = float(masks.river_dist[cj * mm + ci]) < 100.0 + float(recipe.river_width)
	if not near:
		for ring: float in [0.0, 25.0, 50.0, 75.0, 100.0]:
			var n := 1 if ring == 0.0 else 10
			for i in n:
				var ang := TAU * float(i) / float(n) + ring
				if water_surface_at(lp.x + cos(ang) * ring, lp.z + sin(ang) * ring) > -1e8:
					near = true
					break
			if near:
				break
	_ssr_dry = 0.0 if near else _ssr_dry + 0.5
	a.want_ssr(near or _ssr_dry < 4.0)


func _track_water(a: VistaAtmosphere, to_sun: Vector3) -> void:
	var w := a.water_light(to_sun, quality_level())
	if (w.mark as Vector3).distance_squared_to(_water_seen) < 0.00002:
		return
	_water_seen = w.mark
	for k in ["water", "river"]:
		for p in ["reflect_light", "haze_color", "haze_density", "caustics", "land_reflect"]:
			(mats[k] as ShaderMaterial).set_shader_parameter(p, w[p])


func _track_sun() -> void:
	var a := sky()
	if a == null or a.sun == null or mats.is_empty() or hm_tex == null:
		return
	var to_sun: Vector3 = (global_basis.inverse() * a.sun.global_basis.z).normalized()
	_track_water(a, to_sun)
	var from: float = a.sun.directional_shadow_max_distance
	var on := 1.0 if quality_level() >= 1 and a.sun.shadow_enabled else 0.0
	var mark := to_sun * (from if on > 0.0 else -1.0)
	if not _sun_dirty and mark.distance_squared_to(_sun_seen) < 0.0004:
		return
	_sun_seen = mark
	_sun_dirty = false
	var list: Array = [mats.terrain, mats.rock]
	var inv := Projection(global_transform.affine_inverse())
	for k in ["water", "river"]:
		var wm: ShaderMaterial = mats[k]
		wm.set_shader_parameter("heightmap", hm_tex)
		wm.set_shader_parameter("land_inv", inv)
		wm.set_shader_parameter("map_size", size)
		wm.set_shader_parameter("hm_res", float(n))
		wm.set_shader_parameter("sun_dir_land", to_sun)
	for im in _impostor_mats.values():
		(im as ShaderMaterial).set_shader_parameter("heightmap", hm_tex)
		(im as ShaderMaterial).set_shader_parameter("land_inv", inv)
		(im as ShaderMaterial).set_shader_parameter("map_size", size)
		(im as ShaderMaterial).set_shader_parameter("hm_res", float(n))
		list.append(im)
	for m in list:
		(m as ShaderMaterial).set_shader_parameter("sun_dir_land", to_sun)
		(m as ShaderMaterial).set_shader_parameter("far_shadow", on)
		(m as ShaderMaterial).set_shader_parameter("far_shadow_from", from)


func live_settings() -> Dictionary:
	return {
		"ground_albedo": _ground_albedo,
		"time_of_day": recipe.time_of_day, "season": recipe.season, "weather": recipe.weather,
		"mist": recipe.mist, "fog_distance": recipe.fog_distance, "quality": quality_level(),
		"fast_light": recipe.quality == VistaRecipe.QUALITY_ULTRA_FAST,
		"shadow_scale": shadow_distance_scale,
		"day_length": recipe.day_length, "weather_changes": recipe.weather_changes, "weather_minutes": recipe.weather_minutes,
	}.merged(recipe.sky_look())


## The sky this map uses: its own, a neighbour's, or one shared by a parent (a world streamer).
func sky() -> VistaAtmosphere:
	if atmosphere:
		return atmosphere
	if _sky_source and is_instance_valid(_sky_source):
		return _sky_source.atmosphere
	return _shared_atmo


func apply_live(instant: bool) -> void:
	if mats.is_empty():
		return
	_build_places()
	var instant_now := instant or Engine.is_editor_hint()
	if atmosphere:
		atmosphere.apply(live_settings(), instant_now)
	elif sky():
		var c: Dictionary = sky()._cur
		_on_look_changed(c.wet, c.snow, c.autumn, c.winter, c.wind)
		_on_clouds(sky()._cloud_cover, sky()._cloud_off)
	else:
		_on_look_changed(0.0, 0.85 if recipe.season == 2 else 0.0, 1.0 if recipe.season == 1 else 0.0, 1.0 if recipe.season == 2 else 0.0, 1.0)
	for k in ["water", "river"]:
		mats[k].set_shader_parameter("water_color", recipe.water_color)
		mats[k].set_shader_parameter("deep_color", recipe.water_color.darkened(0.7))
		mats[k].set_shader_parameter("clarity", recipe.water_clarity)
	mats.river.set_shader_parameter("foam_amount", 1.0)
	mats.water.set_shader_parameter("shore_waves", recipe.shore_waves)
	mats.terrain.set_shader_parameter("cloud_shadow", recipe.cloud_shadows)
	mats.grass.set_shader_parameter("cloud_shadow", recipe.cloud_shadows)
	mats.terrain.set_shader_parameter("ground_tint", recipe.ground_tint)
	_apply_biome()
	mats.grass.set_shader_parameter("grass_tint", recipe.grass_tint)
	mats.grass.set_shader_parameter("grass_height", recipe.grass_height * 1.2)
	var ql := quality_level()
	mats.terrain.set_shader_parameter("anti_tiling", ql >= 1)
	mats.terrain.set_shader_parameter("ground_detail", [0, 1, 1, 2][ql])
	mats.terrain.set_shader_parameter("parallax_depth", 0.05 if ql >= 3 else 0.0)
	if _terrain:
		var ranges := _lod_ranges()
		for c in _terrain.get_children():
			if c.has_meta("frame"):
				_set_frame_range(c, c.get_meta("lod"), ranges)
			elif c.has_meta("lod"):
				_set_chunk_range(c, c.get_meta("lod"), ranges)


## The biome's colours on every material: greenery, bark, rock and each kind of ground.
func _apply_biome() -> void:
	var fol := VistaTrees.grade(recipe.foliage_hue, recipe.foliage_saturation, recipe.foliage_tint)
	var bark := VistaTrees.grade(0.0, 1.0, recipe.bark_tint)
	VistaTrees.set_biome(fol, bark, recipe.glow)
	for k in ["grass", "terrain", "conifer", "broadleaf", "shrub", "billboard"]:
		if mats.has(k) and mats[k] is ShaderMaterial:
			(mats[k] as ShaderMaterial).set_shader_parameter("foliage_grade", fol)
	mats.grass.set_shader_parameter("grass_glow", recipe.grass_glow)
	mats.grass.set_shader_parameter("glow_color", recipe.glow_color)
	mats.grass.set_shader_parameter("glow_boost", recipe.glow)
	_night_seen = -1.0
	_track_night(sky())
	var tints := PackedVector3Array()
	var gc := recipe.ground_colors
	for i in 8:
		var c: Color = (gc[i] if i < gc.size() else Color.WHITE).srgb_to_linear()
		tints.append(Vector3(c.r, c.g, c.b))
	mats.terrain.set_shader_parameter("layer_tint", tints)
	mats.terrain.set_shader_parameter("layer_tint_on", 1.0 if gc.size() > 0 else 0.0)
	var gt := recipe.ground_tint
	var rt := recipe.rock_tint
	var rl: Vector3 = tints[2] if gc.size() > 2 else Vector3.ONE
	mats.rock.set_shader_parameter("tint", Vector3(gt.r * rt.r, gt.g * rt.g, gt.b * rt.b) * rl)
	mats.terrain.set_shader_parameter("rock_tint", Vector3(rt.r, rt.g, rt.b))
	mats.terrain.set_shader_parameter("ground_saturation", recipe.ground_saturation)
	mats.rock.set_shader_parameter("saturation", recipe.ground_saturation)
	mats.rock.set_shader_parameter("moss_color", fol * Vector3(0.2, 0.27, 0.09))
	# moss needs air and water
	var mossy := 0.0 if recipe.preset == "desert_mesa" or recipe.airless or recipe.moisture < 0.05 else 0.35
	mats.rock.set_shader_parameter("moss", mossy)
	mats.rock.set_shader_parameter("strata", recipe.rock_beds)
	mats.terrain.set_shader_parameter("strata", recipe.rock_beds)
	mats.terrain.set_shader_parameter("rock_moss", mossy * 0.85)
	mats.terrain.set_shader_parameter("sand_ripples", 0.0 if recipe.airless else recipe.sand_ripples)
	for m in _impostor_mats.values():
		(m as ShaderMaterial).set_shader_parameter("foliage_grade", fol)


func _on_look_changed(wet: float, snow: float, autumn: float, winter: float, wind: float) -> void:
	var t: ShaderMaterial = mats.terrain
	t.set_shader_parameter("wetness", wet)
	t.set_shader_parameter("snow_cover", snow)
	t.set_shader_parameter("autumn", autumn)
	# spring: blossom on the broadleaved trees, fresh grass, more flowers
	var spring: float = float(sky()._cur.get("spring", 0.0)) if sky() else (1.0 if recipe.season == 3 else 0.0)
	# (puddles fill and dry more slowly than the ground wets)
	t.set_shader_parameter("puddles", float(sky()._cur.get("puddle", wet)) if sky() else wet)
	for k in ["conifer", "broadleaf"]:
		var m: ShaderMaterial = mats[k]
		m.set_shader_parameter("autumn", autumn)
		m.set_shader_parameter("winter", winter)
		m.set_shader_parameter("snow", snow)
		m.set_shader_parameter("wetness", wet)
		m.set_shader_parameter("wind", wind)
		m.set_shader_parameter("spring", spring)
	VistaTrees.set_look(autumn, winter, snow, wet, wind, spring)
	# High and Ultra with fast lighting: woods and the insides of crowns shut out the sky's
	# light, as SDFGI does on Ultra
	var like_ultra := (recipe.quality == VistaRecipe.QUALITY_ULTRA_FAST or quality_level() == 2) and not recipe.airless
	# (Ultra has a share of it too: its woods read as lit from within)
	var deep := quality_level() == 3 and not recipe.airless
	VistaTrees.set_shade(0.8 if like_ultra else (0.45 if deep else 0.0))
	t.set_shader_parameter("woods_shade", 0.75 if like_ultra else (0.5 if deep else 0.0))
	mats.rock.set_shader_parameter("snow", snow)
	mats.rock.set_shader_parameter("wetness", wet)
	for k in ["road", "bridge"]:
		mats[k].set_shader_parameter("snow", snow)
		mats[k].set_shader_parameter("wetness", wet)
	for im in _impostor_mats.values():
		im.set_shader_parameter("autumn", autumn)
		im.set_shader_parameter("winter", winter)
		im.set_shader_parameter("snow", snow)
		im.set_shader_parameter("wetness", wet)
		im.set_shader_parameter("spring", spring)
	var g: ShaderMaterial = mats.grass
	g.set_shader_parameter("autumn", autumn)
	g.set_shader_parameter("snow", snow)
	g.set_shader_parameter("wetness", wet)
	g.set_shader_parameter("wind", wind)
	g.set_shader_parameter("flowers", 0.0 if autumn > 0.5 or winter > 0.5 else 1.0 + spring * 0.8)
	g.set_shader_parameter("spring", spring)
	var weather := recipe.weather
	if sky():
		weather = int(sky().settings.get("weather", weather))
	var rain := 1.0 if weather in VistaAtmosphere.RAINING else 0.0
	mats.water.set_shader_parameter("rain", rain)
	mats.river.set_shader_parameter("rain", rain)
	# winter: lakes, ponds and calm rivers freeze over (and frozen water does not move)
	var ice: float = float(sky()._cur.get("ice", winter)) if sky() else winter
	mats.water.set_shader_parameter("ice", ice)
	mats.river.set_shader_parameter("ice", ice)
	mats.water.set_shader_parameter("wave_strength", 0.6 * wind * (1.0 - ice * 0.95))


# ================================================================== game-time helpers
## Ground, trunk and rock collision as a node tree (used in game and by Bake for game).
## Leaves the ground's collision open where holes are cut, and returns the triangles
## (three points each, local space) that go over it again as a shape of their own.
##
## A painted hole is a gap in the height map (a height that is not a number). Jolt
## Physics takes that as a hole; Godot Physics does too, but prints a warning for every
## contact near it. So the ground over a tunnel is not done that way: the height map is
## sunk under the tunnel's floor along its whole length, and the ground is laid over it
## again as triangles, leaving out the squares that touch the cut. Nothing is different
## to stand on, and neither engine has anything to warn about.
func _cut_holes(data: PackedFloat32Array) -> PackedVector3Array:
	var cover := PackedVector3Array()
	var m := zone_paint_res()
	var masked := _holes.size() == m * m
	if data.size() != n * n or (not masked and tunnels.is_empty()):
		return cover
	var sp := size / float(n - 1)
	var cut := {}
	if masked:
		for j in n:
			var hj := clampi(roundi(float(j) / (n - 1) * (m - 1)), 0, m - 1)
			for i in n:
				if _holes[hj * m + clampi(roundi(float(i) / (n - 1) * (m - 1)), 0, m - 1)] != 0:
					cut[j * n + i] = true
	var low: Dictionary = VistaTunnels.under(tunnels, n, size, maxf(2.0, 2.0 * sp)) if not tunnels.is_empty() else {}
	if not low.is_empty():
		var deepest := 1e9
		for k in low:
			deepest = minf(deepest, float(low[k]))
		# (the points of a tunnel's cut, and those next to them, go down with it)
		var auto := _auto_holes.size() == m * m
		for k in cut.keys():
			var ci: int = int(k) % n
			var cj: int = int(k) / n
			if auto and _auto_holes[clampi(roundi(float(cj) / (n - 1) * (m - 1)), 0, m - 1) * m + clampi(roundi(float(ci) / (n - 1) * (m - 1)), 0, m - 1)] == 0:
				continue
			for dj in [-1, 0, 1]:
				for di in [-1, 0, 1]:
					var qi: int = ci + int(di)
					var qj: int = cj + int(dj)
					if qi >= 0 and qj >= 0 and qi < n and qj < n and not low.has(qj * n + qi):
						low[qj * n + qi] = deepest
	for k in cut:
		if not low.has(k):
			data[k] = NAN
	var done := {}
	for k in low:
		data[k] = float(low[k]) / sp
		var ci: int = int(k) % n
		var cj: int = int(k) / n
		for dj in [-1, 0]:
			for di in [-1, 0]:
				var qi: int = ci + int(di)
				var qj: int = cj + int(dj)
				if qi < 0 or qj < 0 or qi >= n - 1 or qj >= n - 1 or done.has(qj * n + qi):
					continue
				done[qj * n + qi] = true
				var a := qj * n + qi
				var x0 := -size * 0.5 + qi * sp
				var z0 := -size * 0.5 + qj * sp
				var p00 := Vector3(x0, heights[a], z0)
				var p10 := Vector3(x0 + sp, heights[a + 1], z0)
				var p01 := Vector3(x0, heights[a + n], z0 + sp)
				var p11 := Vector3(x0 + sp, heights[a + n + 1], z0 + sp)
				# (a triangle is left out when one of its corners is cut, as in a height map)
				if not (cut.has(a) or cut.has(a + 1) or cut.has(a + n)):
					cover.append_array([p00, p10, p01])
				if not (cut.has(a + 1) or cut.has(a + n + 1) or cut.has(a + n)):
					cover.append_array([p10, p11, p01])
	_coll_sunk = not low.is_empty() or not cut.is_empty()
	return cover


## Whether the ground's collision has points that are not the ground's height (cut or sunk).
var _coll_sunk := false


## Also gives collision (to trunks, rocks and deadwood) near this node, when they only
## have it near the player (see obstacle_reach): for a companion, an enemy, a vehicle.
func collide_near(node: Node3D) -> void:
	if not node in _collide_near:
		_collide_near.append(node)


func _collision_spots() -> Array:
	var out := []
	var inv := global_transform.affine_inverse()
	if _tracked and is_instance_valid(_tracked):
		out.append(inv * (_tracked as Node3D).global_position)
	else:
		var cam := current_camera()
		if cam:
			out.append(inv * cam.global_position)
	for nd in _collide_near:
		if is_instance_valid(nd) and (nd as Node3D).is_inside_tree():
			out.append(inv * (nd as Node3D).global_position)
	return out


func _is_gathered(origin: Vector3) -> bool:
	for hv in harvested:
		if (hv[1] as Vector3).distance_squared_to(origin) < 0.01:
			return true
	return false


## The map's edge walls (see map_boundary), under `parent`: one infinite plane on each side
## that is not joined to a neighbour, facing in, half a metre inside the edge.
func _place_boundary(parent: Node) -> void:
	var old := parent.get_node_or_null("Boundary")
	if old:
		parent.remove_child(old)
		old.free()
	if not map_boundary:
		return
	var seams := recipe.seam_sides if recipe else 0
	var at := size * 0.5 - 0.5
	var body := StaticBody3D.new()
	body.name = "Boundary"
	# (north -z: 1, south +z: 2, east +x: 4, west -x: 8; the plane's normal points into the map)
	for side in [[1, Vector3(0, 0, 1)], [2, Vector3(0, 0, -1)], [4, Vector3(-1, 0, 0)], [8, Vector3(1, 0, 0)]]:
		if seams & int(side[0]):
			continue
		var shape := WorldBoundaryShape3D.new()
		shape.plane = Plane(side[1], -at)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
	if body.get_child_count() == 0:
		body.free()
		return
	parent.add_child(body)
	if parent.owner:
		body.owner = parent.owner
		for c in body.get_children():
			c.owner = parent.owner


## The level laid over this map (the recipe's play area), or null when the whole map is played.
var play_area: VistaPlayArea


## Sets the play area from a picture (white, or opaque, is inside; the picture covers the
## whole map, north at the top) or from a mask of `res` x `res` bytes. `res` cells a side:
## 0 takes a cell of about 16 m.
func set_play_area(from: Variant, res: int = 0) -> void:
	if recipe == null:
		return
	if res <= 0:
		res = clampi(roundi(recipe.map_size / (16.0 if recipe.map_size > 1024.0 else 8.0)), 16, 1024)
	var mask := PackedByteArray()
	if from is Image:
		mask = VistaPlayArea.mask_from_image(from, res)
	elif from is Texture2D:
		mask = VistaPlayArea.mask_from_image((from as Texture2D).get_image(), res)
	elif from is PackedByteArray and (from as PackedByteArray).size() == res * res:
		mask = from
	if mask.is_empty() or mask.count(0) == mask.size():
		push_warning("Vista: that play area has nothing inside it.")
		return
	recipe.play_area = VistaPlayArea.pack(mask)
	recipe.play_area_res = res
	request_rebuild(1)


## Takes the play area away: the whole map is played again.
func clear_play_area() -> void:
	if recipe == null:
		return
	recipe.play_area = PackedByteArray()
	recipe.play_area_res = 0
	request_rebuild(1)


## Metres from the play area's edge at a local point: positive inside, negative outside.
## Without a play area, the distance to the map's own edge.
func play_area_depth(x: float, z: float) -> float:
	if play_area != null:
		return play_area.depth(x, z)
	return size * 0.5 - maxf(absf(x), absf(z))


# ---- painting the play area by hand (the Vista panel's brush)
## The mask being painted: one byte a cell (255 inside), area_paint_res() cells a side.
var area_paint := PackedByteArray()


## Cells a side of the play area's mask: the recipe's, or about 16 m a cell for a new one
## (8 m on maps of 1024 m and less, so a small level's edge is as fine).
func area_paint_res() -> int:
	if recipe != null and recipe.play_area_res > 1 and not recipe.play_area.is_empty():
		return recipe.play_area_res
	var cell := 16.0 if size > 1024.0 else 8.0
	return clampi(roundi((recipe.map_size if recipe else size) / cell), 16, 1024)


## The play area's mask as it stands in the recipe (all outside when there is none yet).
func get_area_paint() -> PackedByteArray:
	var n := area_paint_res()
	var out := PackedByteArray()
	if recipe != null and recipe.play_area_res == n and not recipe.play_area.is_empty():
		out = recipe.play_area.decompress(n * n, FileAccess.COMPRESSION_ZSTD)
	if out.size() != n * n:
		out = PackedByteArray()
		out.resize(n * n)
	return out


## Starts a stroke: the mask is read from the recipe. Returns it as it was (for undo).
func begin_area_stroke() -> PackedByteArray:
	area_paint = get_area_paint()
	return area_paint.duplicate()


## One dab of the play area's brush at a local point: `inside` adds to the area, else
## takes away from it. Shows on the overlay at once; the land regrows on end_area_stroke().
func paint_area(local_pos: Vector3, radius: float, inside: bool, square: bool = false) -> void:
	var n := area_paint_res()
	if area_paint.size() != n * n:
		area_paint = get_area_paint()
	var cell := size / float(n)
	var ci := (local_pos.x + size * 0.5) / cell - 0.5
	var cj := (local_pos.z + size * 0.5) / cell - 0.5
	var rc := maxf(radius / cell, 0.6)
	var v := 255 if inside else 0
	for j in range(maxi(floori(cj - rc), 0), mini(ceili(cj + rc) + 1, n)):
		for i in range(maxi(floori(ci - rc), 0), mini(ceili(ci + rc) + 1, n)):
			var dd := maxf(absf(i - ci), absf(j - cj)) if square else Vector2(i - ci, j - cj).length()
			if dd <= rc:
				area_paint[j * n + i] = v
	_area_overlay_rect(Rect2(local_pos.x - radius - cell, local_pos.z - radius - cell, (radius + cell) * 2.0, (radius + cell) * 2.0))


## Ends a stroke: the mask goes into the recipe and the land regrows to it.
func end_area_stroke() -> void:
	set_area_paint(area_paint)


## Sets the whole mask (undo and redo of a stroke, and the fill buttons). A mask with
## nothing inside takes the play area away.
func set_area_paint(data: PackedByteArray) -> void:
	if recipe == null:
		return
	var n := area_paint_res()
	if data.size() != n * n:
		return
	area_paint = data.duplicate()
	if area_paint.count(0) == area_paint.size():
		recipe.play_area = PackedByteArray()
		recipe.play_area_res = 0
	else:
		recipe.play_area = VistaPlayArea.pack(area_paint)
		recipe.play_area_res = n
	if _area_overlay:
		set_area_overlay(true)
	request_rebuild(1, true)


## A mask made in one go: 0 the whole map, 1 all land that is above the water, 2 the
## present area turned inside out, 3 the present area grown by a cell, 4 shrunk by a cell.
func area_fill(kind: int, from: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var n := area_paint_res()
	var cur := from if from.size() == n * n else get_area_paint()
	var out := PackedByteArray()
	out.resize(n * n)
	var cell := size / float(n)
	match kind:
		0:
			out.fill(255)
		1:
			for j in n:
				for i in n:
					var x := (i + 0.5) * cell - size * 0.5
					var z := (j + 0.5) * cell - size * 0.5
					var dry := (water_level < -999.0 or height_at(x, z) > water_level + 0.3) and water_surface_at(x, z) == -INF
					out[j * n + i] = 255 if dry else 0
		2:
			for k in n * n:
				out[k] = 0 if cur[k] != 0 else 255
		_:
			var grow := kind == 3
			for j in n:
				for i in n:
					var hit := cur[j * n + i] != 0
					for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var ii: int = clampi(i + d.x, 0, n - 1)
						var jj: int = clampi(j + d.y, 0, n - 1)
						var other := cur[jj * n + ii] != 0
						hit = (hit or other) if grow else (hit and other)
					out[j * n + i] = 255 if hit else 0
	return out


var _area_overlay := false


## Shows the play area as a tint on the ground while its brush is in hand: what is outside
## is darkened red, the inside is left as it is.
func set_area_overlay(on: bool) -> void:
	_area_overlay = on
	if mats.is_empty():
		return
	if on:
		var m := zone_paint_res()
		_zone_img = Image.create_empty(m, m, false, Image.FORMAT_RGBA8)
		_zone_img.fill(Color(0.75, 0.08, 0.05, 0.75))
		_zone_tex = ImageTexture.create_from_image(_zone_img)
		mats.terrain.set_shader_parameter("zone_overlay", _zone_tex)
		if area_paint.size() != area_paint_res() * area_paint_res():
			area_paint = get_area_paint()
		_area_overlay_rect(Rect2(-size * 0.5, -size * 0.5, size, size))
	mats.terrain.set_shader_parameter("overlay_on", 1.0 if on else 0.0)


# Redraws the overlay over a rectangle of the map (local x and z) from the mask in hand.
func _area_overlay_rect(rect: Rect2) -> void:
	if not _area_overlay or _zone_img == null:
		return
	var m := _zone_img.get_width()
	var n := area_paint_res()
	if area_paint.size() != n * n:
		return
	var step := size / float(m - 1)
	var cell := size / float(n)
	var i0 := clampi(floori((rect.position.x + size * 0.5) / step), 0, m - 1)
	var i1 := clampi(ceili((rect.end.x + size * 0.5) / step), 0, m - 1)
	var j0 := clampi(floori((rect.position.y + size * 0.5) / step), 0, m - 1)
	var j1 := clampi(ceili((rect.end.y + size * 0.5) / step), 0, m - 1)
	var out_col := Color(0.75, 0.08, 0.05, 0.75)
	var in_col := Color(0, 0, 0, 0)
	for j in range(j0, j1 + 1):
		var aj := clampi(int(j * step / cell), 0, n - 1) * n
		for i in range(i0, i1 + 1):
			_zone_img.set_pixel(i, j, in_col if area_paint[aj + clampi(int(i * step / cell), 0, n - 1)] != 0 else out_col)
	if _zone_tex:
		_zone_tex.update(_zone_img)


## What a level still needs, in plain words: each entry {"ok": bool, "text": String}. For
## the Check button on the Vista panel, and for a game's own start-up check.
func level_check() -> Array:
	var out := []
	if recipe == null or heights.is_empty():
		return [{"ok": false, "text": "The landscape is not built yet."}]
	var start := Vector2.INF
	for pl in recipe.places:
		if int(pl.get("icon", 0)) == 1:
			start = pl.get("pos", Vector2.ZERO)
	if play_area == null:
		out.append({"ok": true, "text": "No level painted: the player can walk the whole map."})
	else:
		var m2 := play_area.share * size * size
		if m2 < 400.0:
			out.append({"ok": false, "text": "The level is very small: paint more of the ground."})
		elif m2 < 10000.0:
			out.append({"ok": true, "text": "The level covers %d m²." % roundi(m2)})
		else:
			out.append({"ok": true, "text": "The level covers %.2f km²." % (m2 / 1e6)})
	if start == Vector2.INF:
		out.append({"ok": false, "text": "No start yet: pick Start here and click the ground."})
	else:
		var y := height_at(start.x, start.y)
		var wet := (water_level > -999.0 and y < water_level) or water_surface_at(start.x, start.y) != -INF
		out.append({"ok": not wet, "text": "The start is on dry ground." if not wet else "The start is under water: move it."})
		if play_area != null:
			var deep := play_area.depth(start.x, start.y)
			out.append({"ok": deep > 3.0, "text": "The start is inside the level." if deep > 3.0 else "The start is outside the level (or right on its edge): move it, or paint the level round it."})
		var steep := slope_at(start.x, start.y)
		out.append({"ok": steep < 30.0, "text": "The start is on ground you can stand on." if steep < 30.0 else "The start is on a steep slope: move it."})
	var has_cam := false
	if is_inside_tree():
		var top: Node = owner if owner != null else self
		has_cam = not top.find_children("*", "Camera3D", true, false).is_empty()
	var has_player := player_scene != null or has_cam
	out.append({"ok": has_player, "text": "There is a character to walk with." if has_player else "No character: give the landscape a Player Scene (Vista Game panel), or put your own in the scene."})
	out.append({"ok": collision_in_game, "text": "The ground is solid." if collision_in_game else "Collision is off: the player would fall through the ground."})
	return out


## Spots for the things of a level (cover, supplies, where enemies stand): up to `count`
## points of the play area (of the whole map when there is none) on dry ground, `apart`
## metres from each other at least. The same `seed_value` gives the same spots on the
## same land. `opts`: "max_slope" (degrees, 14), "depth" (metres inside the edge, 15),
## "avoid" (PackedVector2Array of x, z to keep `apart` from as well), "near" (Vector2) and
## "radius" (only spots within that distance of that point). Local points on the ground.
func find_sites(count: int, apart: float = 40.0, seed_value: int = 1, opts: Dictionary = {}) -> PackedVector3Array:
	var out := PackedVector3Array()
	if heights.is_empty() or count <= 0:
		return out
	var max_slope: float = opts.get("max_slope", 14.0)
	var deep: float = opts.get("depth", 15.0)
	var taken := PackedVector2Array(opts.get("avoid", PackedVector2Array()))
	var box := Rect2(-size * 0.5, -size * 0.5, size, size)
	if play_area != null and play_area.bounds.size.x > 0.0:
		box = play_area.bounds
	if opts.has("near"):
		var c: Vector2 = opts["near"]
		var rr: float = opts.get("radius", 100.0)
		box = box.intersection(Rect2(c.x - rr, c.y - rr, rr * 2.0, rr * 2.0))
		if box.size.x <= 0.0 or box.size.y <= 0.0:
			return out
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919 + 13
	var tries := count * 600
	var a2 := apart * apart
	while out.size() < count and tries > 0:
		tries -= 1
		var x := rng.randf_range(box.position.x, box.end.x)
		var z := rng.randf_range(box.position.y, box.end.y)
		if play_area_depth(x, z) < deep:
			continue
		if opts.has("near") and Vector2(x, z).distance_to(opts["near"]) > float(opts.get("radius", 100.0)):
			continue
		var y := height_at(x, z)
		if (water_level > -999.0 and y < water_level + 0.3) or water_surface_at(x, z) != -INF or is_hole(x, z):
			continue
		if slope_at(x, z) > max_slope:
			continue
		var ok := true
		for t in taken:
			if (t.x - x) * (t.x - x) + (t.y - z) * (t.y - z) < a2:
				ok = false
				break
		if not ok:
			continue
		taken.append(Vector2(x, z))
		out.append(Vector3(x, y, z))
	return out


# Walls along the play area's edge: upright faces from below the lowest ground to well
# above the highest, hit from either side.
func _place_area_walls(parent: Node) -> void:
	var old := parent.get_node_or_null("PlayAreaWalls")
	if old:
		parent.remove_child(old)
		old.free()
	if play_area == null or recipe == null or not recipe.play_area_walls or heights.is_empty():
		return
	var line := play_area.outline()
	if line.is_empty():
		return
	var lo := INF
	var hi := -INF
	for cr in chunk_range.values():
		lo = minf(lo, (cr as Vector2).x)
		hi = maxf(hi, (cr as Vector2).y)
	if lo > hi:
		lo = 0.0
		hi = 100.0
	lo -= 30.0
	hi += 250.0
	var faces := PackedVector3Array()
	faces.resize(line.size() * 3)
	for q in line.size() / 2:
		var a := line[q * 2]
		var b := line[q * 2 + 1]
		var w := q * 6
		faces[w] = Vector3(a.x, lo, a.y)
		faces[w + 1] = Vector3(b.x, lo, b.y)
		faces[w + 2] = Vector3(b.x, hi, b.y)
		faces[w + 3] = Vector3(a.x, lo, a.y)
		faces[w + 4] = Vector3(b.x, hi, b.y)
		faces[w + 5] = Vector3(a.x, hi, a.y)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "PlayAreaWalls"
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	if parent.owner:
		body.owner = parent.owner
		cs.owner = parent.owner


var _area_node: MeshInstance3D
var _area_line := PackedVector2Array()


# The play area's edge drawn on the ground, in the editor.
func _show_play_area() -> void:
	if not Engine.is_editor_hint() and not show_play_area_in_game:
		return
	if play_area == null:
		if _area_node:
			_area_node.visible = false
		return
	if _area_node == null:
		_area_node = MeshInstance3D.new()
		_area_node.mesh = ImmediateMesh.new()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.82, 0.25)
		m.no_depth_test = true
		m.render_priority = 9
		_area_node.material_override = m
		_area_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_area_node.extra_cull_margin = 16384.0
		add_child(_area_node, false, Node.INTERNAL_MODE_BACK)
	_area_node.visible = true
	var im: ImmediateMesh = _area_node.mesh
	im.clear_surfaces()
	var line := play_area.outline()
	if line.is_empty():
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for p in line:
		im.surface_add_vertex(Vector3(p.x, height_at(p.x, p.y) + 1.5, p.y))
	im.surface_end()


## The collision for this landscape: the ground, bridges, walls, and the trunks, rocks and
## deadwood. `everywhere` makes a shape for every trunk and rock whatever obstacle_reach
## says (a baked scene needs them all).
func build_collision(everywhere: bool = false) -> Node3D:
	var near_only := obstacle_reach
	if near_only < 0.0:
		near_only = 60.0 if size >= 2048.0 else 0.0
	if everywhere:
		near_only = 0.0
	var root := Node3D.new()
	root.name = "Collision"
	var body := StaticBody3D.new()
	body.name = "Ground"
	var shape := HeightMapShape3D.new()
	var sp := size / float(n - 1)
	shape.map_width = n
	shape.map_depth = n
	var data: PackedFloat32Array
	var nat := VistaFast.native7()
	if nat != null:
		data = nat.call("divided", heights, sp)
	if data.size() != heights.size():
		data = heights.duplicate()
		for k in data.size():
			data[k] /= sp
	var cover := _cut_holes(data)
	shape.map_data = data
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(sp, sp, sp)
	body.add_child(cs)
	if not cover.is_empty():
		# (the ground over the tunnels: see _cut_holes)
		var lid := ConcavePolygonShape3D.new()
		lid.backface_collision = true
		lid.set_faces(cover)
		var lid_cs := CollisionShape3D.new()
		lid_cs.name = "OverTunnels"
		lid_cs.shape = lid
		body.add_child(lid_cs)
	root.add_child(body)
	root.set_meta("ground_shape", shape)
	_place_boundary(root)
	_place_area_walls(root)
	var decks := _bridge_collision()
	if decks:
		root.add_child(decks)
	var walls := _feature_collision()
	if walls:
		root.add_child(walls)
	if recipe.season == 2 and water_level > -999.0:
		# a game that starts in winter: the lake or sea is frozen and bears your weight
		var ice_body := StaticBody3D.new()
		ice_body.name = "Ice"
		var ice_shape := CollisionShape3D.new()
		var slab := BoxShape3D.new()
		slab.size = Vector3(size, 0.5, size)
		ice_shape.shape = slab
		ice_shape.position = Vector3(0, water_level - 0.25, 0)
		ice_body.add_child(ice_shape)
		root.add_child(ice_body)
	var obstacles: StaticBody3D = VistaNearCollision.new() if near_only > 0.0 else StaticBody3D.new()
	if obstacles is VistaNearCollision:
		(obstacles as VistaNearCollision).reach = near_only
		(obstacles as VistaNearCollision).spots_fn = _collision_spots
		(obstacles as VistaNearCollision).gone_fn = _is_gathered
	obstacles.name = "TrunksAndRocks"
	obstacles.set_meta("harvest_body", true)
	var trunk := CylinderShape3D.new()
	trunk.radius = 0.3
	trunk.height = 6.0
	var stone := SphereShape3D.new()
	stone.radius = 0.75
	var trunks := {}
	# Where every trunk gets a shape (not only those near the player) and the scene is
	# not being baked, the shapes of trunks, boulders and deadwood go straight into the
	# physics server: thousands of them, each of which used to be a node of its own.
	var server_side := not everywhere and near_only <= 0.0
	var nat8 := VistaFast.native8()
	var trunk_body: StaticBody3D = null
	var kept_shapes := []
	for kind in ["conifer", "broadleaf", "rock"]:
		var builtin_trees: bool = kind != "rock" and _kind_setup(kind).builtin
		var per: Dictionary = scatter.get(kind, {})
		if server_side and kind != "rock":
			if per.is_empty():
				continue
			if trunk_body == null:
				trunk_body = StaticBody3D.new()
				trunk_body.name = "Trunks"
			# the shape of every variant of this kind of tree
			var by_variant: Array[RID] = []
			if builtin_trees:
				for vi in VistaTrees.SHAPE_STEP * VistaTrees.SHAPES:
					var rad := VistaTrees.trunk_radius(kind, vi)
					if not trunks.has(rad):
						var cyl := CylinderShape3D.new()
						cyl.radius = rad
						cyl.height = 6.0
						trunks[rad] = cyl
					by_variant.append((trunks[rad] as Shape3D).get_rid())
			for key in per:
				var arr: PackedFloat32Array = per[key]
				if nat8 != null:
					nat8.call("collision_trunks", trunk_body.get_rid(), arr, by_variant, trunk.get_rid())
					continue
				for i in range(0, arr.size(), 16):
					var vi := int(arr[i + 14] + 0.5)
					var shape_rid: RID = by_variant[vi] if vi >= 0 and vi < by_variant.size() else trunk.get_rid()
					var s := clampf(arr[i + 15], 0.5, 3.0)
					PhysicsServer3D.body_add_shape(trunk_body.get_rid(), shape_rid,
						Transform3D(Basis().scaled(Vector3(s, 1.0, s)), Vector3(arr[i + 3], arr[i + 7] + 3.0 * s, arr[i + 11])))
			continue
		for key in per:
			var arr: PackedFloat32Array = per[key]
			for i in range(0, arr.size(), 16):
				var sc: float = arr[i + 15]
				if kind == "rock" and sc < 0.9:
					continue
				var c := CollisionShape3D.new()
				c.shape = stone if kind == "rock" else trunk
				if kind != "rock" and builtin_trees:
					var rad := VistaTrees.trunk_radius(kind, int(arr[i + 14] + 0.5))
					if not trunks.has(rad):
						var cyl := CylinderShape3D.new()
						cyl.radius = rad
						cyl.height = 6.0
						trunks[rad] = cyl
					c.shape = trunks[rad]
				var s := clampf(sc, 0.5, 3.0)
				c.position = Vector3(arr[i + 3], arr[i + 7] + (s * 0.3 if kind == "rock" else 3.0 * s), arr[i + 11])
				c.scale = Vector3(s, s, s) if kind == "rock" else Vector3(s, 1.0, s)
				var origin := Vector3(arr[i + 3], arr[i + 7], arr[i + 11])
				# (only rocks can be gathered: a trunk is an obstacle and nothing more)
				if obstacles is VistaNearCollision:
					(obstacles as VistaNearCollision).note(c.shape, c.position, c.scale, "rock" if kind == "rock" else "", origin)
					c.free()
					continue
				if kind == "rock":
					var gone := false
					for h in harvested:
						if h[1].distance_squared_to(origin) < 0.01:
							gone = true
							break
					if gone:
						c.free()
						continue
					c.set_meta("harvest", kind)
					c.set_meta("origin", origin)
				obstacles.add_child(c)
	root.add_child(obstacles)
	if trunk_body != null:
		# (the shapes belong to the server's body, not to nodes: they are kept alive here)
		kept_shapes.append(trunk)
		kept_shapes.append_array(trunks.values())
		trunk_body.set_meta("shapes", kept_shapes)
		root.add_child(trunk_body)
	# things that stand in the way but are not there to be gathered
	var fixed: StaticBody3D = VistaNearCollision.new() if near_only > 0.0 else StaticBody3D.new()
	if fixed is VistaNearCollision:
		(fixed as VistaNearCollision).reach = near_only
		(fixed as VistaNearCollision).spots_fn = _collision_spots
	fixed.name = "BouldersAndDeadwood"
	var post := CylinderShape3D.new()
	post.radius = 0.3
	post.height = 1.0
	for kind in ["boulder", "stump", "snag"]:
		var per2: Dictionary = scatter.get(kind, {})
		for key in per2:
			var arr2: PackedFloat32Array = per2[key]
			if server_side:
				if nat8 != null:
					nat8.call("collision_fixed", fixed.get_rid(), arr2, ["boulder", "stump", "snag"].find(kind), stone.get_rid(), stone.radius, post.get_rid())
					continue
				for i in range(0, arr2.size(), 16):
					var sc3: float = arr2[i + 15]
					if kind == "boulder" and sc3 < 0.6:
						continue
					var at3 := Vector3(arr2[i + 3], arr2[i + 7], arr2[i + 11])
					if kind == "boulder":
						var f3 := sc3 / 0.75 * 0.82
						PhysicsServer3D.body_add_shape(fixed.get_rid(), stone.get_rid(),
							Transform3D(Basis().scaled(Vector3(f3, f3, f3)), at3 + Vector3(0, sc3 * 0.3 - 0.2 * f3 * stone.radius, 0)))
					else:
						var tall3 := 5.0 if kind == "snag" else 0.8
						var wide3 := sc3 * (0.9 if kind == "snag" else 1.3)
						PhysicsServer3D.body_add_shape(fixed.get_rid(), post.get_rid(),
							Transform3D(Basis().scaled(Vector3(wide3, tall3 * sc3, wide3)), at3 + Vector3(0, tall3 * 0.5 * sc3, 0)))
				continue
			for i in range(0, arr2.size(), 16):
				var sc2: float = arr2[i + 15]
				if kind == "boulder" and sc2 < 0.6:
					continue
				var c2 := CollisionShape3D.new()
				var at := Vector3(arr2[i + 3], arr2[i + 7], arr2[i + 11])
				if kind == "boulder":
					c2.shape = stone
					var f := sc2 / 0.75 * 0.82
					# (the same size every way: Jolt Physics does not take a ball squashed
					# by its scale. Set lower instead, so its top is where it was.)
					c2.position = at + Vector3(0, sc2 * 0.3 - 0.2 * f * stone.radius, 0)
					c2.scale = Vector3(f, f, f)
				else:
					c2.shape = post
					var tall := 5.0 if kind == "snag" else 0.8
					c2.position = at + Vector3(0, tall * 0.5 * sc2, 0)
					c2.scale = Vector3(sc2 * (0.9 if kind == "snag" else 1.3), tall * sc2, sc2 * (0.9 if kind == "snag" else 1.3))
				if fixed is VistaNearCollision:
					(fixed as VistaNearCollision).note(c2.shape, c2.position, c2.scale, "", at)
					c2.free()
				else:
					fixed.add_child(c2)
	if server_side:
		fixed.set_meta("shapes", [stone, post])
	root.add_child(fixed)
	# rock formations: few and large, each with the shape of its own mesh (an arch is
	# walked under, a slab sheltered beneath)
	var forms := StaticBody3D.new()
	forms.name = "RockFormations"
	var form_shapes := {}
	for kind in ["arch", "shelter", "tor", "cave"]:
		var per3: Dictionary = scatter.get(kind, {})
		for key in per3:
			var arr3: PackedFloat32Array = per3[key]
			for i in range(0, arr3.size(), 16):
				if not form_shapes.has(kind):
					form_shapes[kind] = VistaMeshes.get_mesh(kind).create_trimesh_shape()
				var c3 := CollisionShape3D.new()
				c3.shape = form_shapes[kind]
				c3.transform = Transform3D(Basis(Vector3(arr3[i], arr3[i + 4], arr3[i + 8]), Vector3(arr3[i + 1], arr3[i + 5], arr3[i + 9]),
					Vector3(arr3[i + 2], arr3[i + 6], arr3[i + 10])), Vector3(arr3[i + 3], arr3[i + 7], arr3[i + 11]))
				forms.add_child(c3)
	if forms.get_child_count() > 0:
		root.add_child(forms)
	else:
		forms.free()
	return root


func spawn_point() -> Vector3:
	for pl in recipe.places:
		if int(pl.get("icon", 0)) == 1:
			var sp2: Vector2 = pl.get("pos", Vector2.ZERO)
			return Vector3(sp2.x, maxf(height_at(sp2.x, sp2.y), water_surface_at(sp2.x, sp2.y)) + 1.0, sp2.y)
	for ring in 40:
		for a in 12:
			var ang := TAU * a / 12.0
			var rr := ring * size * 0.012
			var x := cos(ang) * rr
			var z := sin(ang) * rr
			var y := height_at(x, z)
			var ok := (water_level < -999.0 or y > water_level + 0.5) and water_surface_at(x, z) == -INF
			if ok and not masks.is_empty():
				var m: int = masks.m
				var i := clampi(int((x + size * 0.5) / masks.cell), 0, m - 1)
				var j := clampi(int((z + size * 0.5) / masks.cell), 0, m - 1)
				ok = masks.slope[j * m + i] < 25.0 and masks.river_dist[j * m + i] > float(recipe.river_width) + 2.0 \
					and masks.density[j * m + i] < 0.2
			if ok:
				return Vector3(x, y + 1.0, z)
	return Vector3(0, height_at(0, 0) + 2.0, 0)


## Which way the player faces at the start: towards the Start place's "look" (a point of
## the map, x and z) when it has one, else north.
func spawn_yaw() -> float:
	for pl in recipe.places:
		if int(pl.get("icon", 0)) == 1 and pl.has("look"):
			var to: Vector2 = pl["look"]
			var from: Vector2 = pl.get("pos", Vector2.ZERO)
			var d := to - from
			if d.length() > 0.01:
				return atan2(-d.x, -d.y)
	return 0.0


func _maybe_spawn_walker() -> void:
	if spawned_player != null or not spawn_player_in_game:
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null and not (_walk_forced and player_scene != null):
		return
	var at := spawn_point()
	var yaw := spawn_yaw()
	if _walk_from != Vector3.INF:
		var y := maxf(height_at(_walk_from.x, _walk_from.y), water_surface_at(_walk_from.x, _walk_from.y))
		at = Vector3(_walk_from.x, y + 1.0, _walk_from.y)
		yaw = _walk_from.z
	spawned_player = VistaPlayer.spawn(self, player_scene, at, yaw)
	if spawned_player == null:
		if cam == null:
			VistaPlayer.lookout(self, at)
		return
	if trails:
		trails.track(spawned_player)


# ================================================================== roads and bridges
func _build_roads() -> void:
	if _roads == null:
		return
	for c in _roads.get_children():
		c.queue_free()
	mats.road.set_shader_parameter("look", recipe.road_look)
	mats.road.set_shader_parameter("half_width", recipe.road_width * 0.5)
	mats.bridge.set_shader_parameter("style", recipe.bridge_look)
	for road in roads:
		var mi := MeshInstance3D.new()
		mi.name = "Road"
		mi.mesh = VistaMeshes.road_mesh(road.pts, road.y, road.get("bridge", PackedByteArray()), recipe.road_width, height_at)
		mi.material_override = mats.road
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_roads.add_child(mi)
		var bm := VistaMeshes.bridge_mesh(road.pts, road.y, road.get("bridge", PackedByteArray()), recipe.road_width, recipe.bridge_look == 1, height_at)
		if bm:
			var bi := MeshInstance3D.new()
			bi.name = "Bridge"
			bi.mesh = bm
			bi.material_override = mats.bridge
			_roads.add_child(bi)


func _bridge_collision() -> StaticBody3D:
	var body: StaticBody3D = null
	for road in roads:
		var flags: PackedByteArray = road.get("bridge", PackedByteArray())
		var pts: PackedVector2Array = road.pts
		var y: PackedFloat32Array = road.y
		if flags.size() != pts.size():
			continue
		var deck_w := recipe.road_width + (1.6 if recipe.bridge_look == 1 else 1.0)
		for s in range(pts.size() - 1):
			if flags[s] == 0 and flags[s + 1] == 0:
				continue
			if body == null:
				body = StaticBody3D.new()
				body.name = "Bridges"
			var a := Vector3(pts[s].x, y[s], pts[s].y)
			var b := Vector3(pts[s + 1].x, y[s + 1], pts[s + 1].y)
			var fwd := (b - a).normalized()
			var basis := VistaMeshes._flat_basis(fwd)
			var length := a.distance_to(b) + 0.1
			var deck := BoxShape3D.new()
			deck.size = Vector3(deck_w, 0.5, length)
			var cs := CollisionShape3D.new()
			cs.shape = deck
			cs.transform = Transform3D(basis, (a + b) * 0.5 - Vector3(0, 0.25, 0))
			body.add_child(cs)
			for side in [-1.0, 1.0]:
				var rail := BoxShape3D.new()
				rail.size = Vector3(0.25, 1.2, length)
				var rc := CollisionShape3D.new()
				rc.shape = rail
				rc.transform = Transform3D(basis, (a + b) * 0.5 + basis.x * (deck_w * 0.5 - 0.12) * side + Vector3(0, 0.6, 0))
				body.add_child(rc)
	return body


# ================================================================== digging and trails
## Digs a hole (depth > 0) or raises a mound (depth < 0) at a world position. Updates the
## ground, its collision and the grass. Only works in the running game.
func dig(world_pos: Vector3, radius: float = 1.2, depth: float = 0.6) -> void:
	if heights.is_empty() or not allow_digging:
		return
	var lp := to_local(world_pos)
	dug.append([Vector2(lp.x, lp.z), radius, depth])
	_dig_local(Vector2(lp.x, lp.z), radius, depth)
	if ambience:
		ambience.call("play_at", "dig", world_pos)


func _dig_local(p2: Vector2, radius: float, depth: float) -> void:
	var lp := Vector3(p2.x, 0.0, p2.y)
	var rect := VistaHeightfield.dig_into(heights, n, size, p2, radius, depth)
	var sp := size / float(n - 1)
	for j in range(rect.position.y, rect.end.y):
		for i in range(rect.position.x, rect.end.x):
			var v := heights[j * n + i]
			hm_image.set_pixel(i, j, Color(v, 0, 0))
			# (not where the collision is cut for a hole or sunk under a tunnel)
			if _coll_data.size() == n * n and not (_coll_sunk and (is_nan(_coll_data[j * n + i]) or _coll_data[j * n + i] * sp < v - 2.0)):
				_coll_data[j * n + i] = v / sp
	hm_tex.update(hm_image)
	_grass_land_changed(rect)
	_draw_ground_info()
	if _ground_shape and _coll_data.size() == n * n:
		_ground_shape.map_data = _coll_data
	if trails:
		trails.stamp(lp, radius * 0.95, 1.0, 1)
	_clear_plants_near(p2, radius + 0.5)


## Hides plants and rocks left floating (or buried) by digging, with their collision.
func _clear_plants_near(p2: Vector2, r: float) -> void:
	var ck: float = VistaRecipe.chunk_size_for(size)
	var keys := {}
	for dx in [-r, r]:
		for dz in [-r, r]:
			keys[Vector2i(int((p2.x + dx + size * 0.5) / ck), int((p2.y + dz + size * 0.5) / ck))] = true
	var gone := []
	for lod in _scatter.get_children():
		if lod is VistaTreeLod:
			gone.append_array((lod as VistaTreeLod).hide_near(p2, r, height_at))
	for mmi in _scatter.get_children():
		if not mmi.has_meta("data") or not keys.has(mmi.get_meta("key", null)):
			continue
		var data: PackedFloat32Array = mmi.get_meta("data")
		var mm: MultiMesh = mmi.multimesh
		for k in range(0, data.size(), 16):
			var dx := data[k + 3] - p2.x
			var dz := data[k + 11] - p2.y
			if dx * dx + dz * dz > r * r:
				continue
			var g := height_at(data[k + 3], data[k + 11])
			var y := data[k + 7]
			if y > g + 0.15 or y < g - 1.5:
				mm.set_instance_transform(k / 16, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(data[k + 3], y - 500.0, data[k + 11])))
				if mmi.get_meta("near", false):
					gone.append(Vector3(data[k + 3], y, data[k + 11]))
	if gone.is_empty():
		return
	for body in _collision.get_children():
		if not body.has_meta("harvest_body"):
			continue
		for cs in body.get_children():
			if cs.has_meta("origin"):
				var o: Vector3 = cs.get_meta("origin")
				for gp in gone:
					if o.distance_squared_to(gp) < 0.01:
						cs.queue_free()
						break


## How well the ground at a landscape-space point takes a footprint (0..1).
func ground_softness(lp: Vector3) -> float:
	if masks.is_empty():
		return 0.0
	var m: int = masks.m
	var i := clampi(int(roundf((lp.x + size * 0.5) / masks.cell)), 0, m - 1)
	var j := clampi(int(roundf((lp.z + size * 0.5) / masks.cell)), 0, m - 1)
	var k := (j * m + i) * 4
	var dirt: float = masks.splat0[k + 3] / 255.0
	var forest: float = masks.splat0[k + 1] / 255.0
	var sand: float = masks.splat1[k] / 255.0
	var snow_m: float = masks.splat1[k + 2] / 255.0
	var wet: float = masks.edges[k] / 255.0
	var snow := snow_m
	if sky():
		snow = maxf(snow, sky()._cur.snow)
	if road_dist_at(lp) < recipe.road_width * 0.5 and recipe.road_look != 2:
		return snow * 0.8
	return clampf(maxf(maxf(snow * 1.1, sand), maxf(dirt * 0.8 + wet * 0.3, forest * 0.35)), 0.0, 1.0)


func road_dist_at(lp: Vector3) -> float:
	if masks.is_empty() or not masks.has("road_dist"):
		return 1e9
	var m: int = masks.m
	var i := clampi(int(roundf((lp.x + size * 0.5) / masks.cell)), 0, m - 1)
	var j := clampi(int(roundf((lp.z + size * 0.5) / masks.cell)), 0, m - 1)
	return masks.road_dist[j * m + i]


## Makes a character leave trampled grass and footprints (the spawned_player is tracked for you).
func track_player(node: Node3D) -> void:
	_tracked = node
	if trails:
		trails.track(node)
	if minimap:
		minimap.player = node


## Sound, wildlife and the minimap in the running game.
func _start_game_extras() -> void:
	var atmo := sky()
	if sounds_in_game and recipe.sound_volume > 0.0 and not recipe.sounds.is_empty():
		ambience = VistaAmbience.new()
		ambience.name = "Ambience"
		ambience.source = self
		ambience.atmosphere = atmo
		ambience.volume = recipe.sound_volume
		ambience.sounds = recipe.sounds
		ambience.levels = recipe.sound_levels
		add_child(ambience, false, Node.INTERNAL_MODE_BACK)
	if wildlife_in_game and recipe.wildlife > 0.0:
		wildlife = VistaWildlife.new()
		wildlife.name = "Wildlife"
		wildlife.source = self
		wildlife.atmosphere = atmo
		wildlife.amount = recipe.wildlife
		wildlife.map_size = size
		add_child(wildlife, false, Node.INTERNAL_MODE_BACK)
	if navigation_in_game:
		_start_navigation()
	if atmo and not atmo.weather_changed.is_connected(_on_weather_changed):
		atmo.weather_changed.connect(_on_weather_changed)
	if minimap_in_game:
		minimap = VistaMinimap.new()
		minimap.name = "Minimap"
		minimap.source = self
		var who: Node3D = _tracked if _tracked else spawned_player
		if who == null:
			who = current_camera()
		minimap.player = who
		add_child(minimap, false, Node.INTERNAL_MODE_BACK)


## For the minimap: the overview picture and where it lies in the world.
func minimap_info(_world_pos: Vector3) -> Dictionary:
	if overview == null:
		return {}
	var info := {"image": overview, "center": global_position, "size": size, "basis": global_basis.orthonormalized()}
	if play_area != null and play_area.bounds.size.x > 0.0:
		# (a level: the map shows the level's own square, with its edge drawn)
		var b := play_area.bounds.grow(40.0)
		var side := minf(maxf(b.size.x, b.size.y), size)
		var mid := b.get_center()
		var corner := Vector2(clampf(mid.x - side * 0.5, -size * 0.5, size * 0.5 - side), clampf(mid.y - side * 0.5, -size * 0.5, size * 0.5 - side))
		info["view"] = Rect2(corner, Vector2(side, side))
		if _area_line.is_empty():
			_area_line = play_area.outline()
		info["outline"] = _area_line
	return info


## The sound attached to a part of the landscape (see VistaAmbience.SLOTS), or null.
func sound_for(id: String) -> AudioStream:
	return recipe.sounds.get(id) as AudioStream if sounds_in_game else null


## How loud that part's sound plays (its own level times the overall volume).
func sound_level(id: String) -> float:
	return float(recipe.sound_levels.get(id, 1.0)) * recipe.sound_volume


## Where sounds come from (local space): [[id, position], …] for every waterfall
## ("waterfall"), named place ("place:<name>") and prop ("prop:<scene>").
func sound_points() -> Array:
	var out := []
	for srf in river_surfaces:
		for f in srf.get("falls", PackedVector3Array()):
			out.append(["waterfall", f])
	for pl in recipe.places:
		var pp: Vector2 = pl.get("pos", Vector2.ZERO)
		out.append(["place:" + str(pl.get("name", "")), Vector3(pp.x, height_at(pp.x, pp.y) + 1.0, pp.y)])
	for p in recipe.props:
		out.append(["prop:" + str(p.get("scene", "")), (p.get("xform", Transform3D()) as Transform3D).origin])
	return out


## What is around a point (local space), for sounds and wildlife: forest and meadow amounts (0..1)
## and the nearest river and shore points (Vector3.INF when there are none close by).
## How wooded (x) and how grassy (y) it is round a local position, 0 to 1 each: the part
## of ambience_sample that is cheap (it reads 25 cells of the land's maps), without its
## search for the nearest river and shore. The wildlife asks this when a butterfly or a
## firefly looks for somewhere to be.
func cover_sample(lp: Vector3) -> Vector2:
	if masks.is_empty():
		return Vector2.ZERO
	var m: int = masks.m
	var cell: float = masks.cell
	var dens: PackedFloat32Array = masks.density
	var grass: PackedFloat32Array = masks.grass
	var has_grass := grass.size() == m * m
	var f := 0.0
	var g := 0.0
	var cnt := 0
	for dj in range(-2, 3):
		for di in range(-2, 3):
			var i := int((lp.x + di * 8.0 + size * 0.5) / cell)
			var j := int((lp.z + dj * 8.0 + size * 0.5) / cell)
			if i < 0 or j < 0 or i >= m or j >= m:
				continue
			var d := dens[j * m + i]
			f += d
			if has_grass:
				g += grass[j * m + i] * (1.0 - d)
			cnt += 1
	if cnt == 0:
		return Vector2.ZERO
	return Vector2(clampf(f / cnt * 1.4, 0.0, 1.0), clampf(g / cnt * 1.3, 0.0, 1.0))


func ambience_sample(lp: Vector3) -> Dictionary:
	var out := {"forest": 0.0, "meadow": 0.0, "river": Vector3.INF, "shore": Vector3.INF, "zone": ""}
	if masks.is_empty():
		return out
	var zid := zone_at(lp.x, lp.z)
	if zid >= 8 and zid - 8 < recipe.custom_zones.size() and recipe.custom_zones[zid - 8] != null:
		out.zone = recipe.custom_zones[zid - 8].name
	var cover := cover_sample(lp)
	out.forest = cover.x
	out.meadow = cover.y
	# nearest running water
	var best := 60.0 * 60.0
	for srf in river_surfaces:
		var pts: PackedVector3Array = srf.points
		for k in range(0, pts.size(), 2):
			var d2 := Vector2(pts[k].x - lp.x, pts[k].z - lp.z).length_squared()
			if d2 < best:
				best = d2
				out.river = pts[k]
	# nearest shore of the lake or sea
	if water_level > -999.0:
		var found := false
		for ring in [4.0, 10.0, 20.0, 35.0, 55.0, 80.0]:
			for a in 16:
				var ang := TAU * a / 16.0
				var x: float = lp.x + cos(ang) * ring
				var z: float = lp.z + sin(ang) * ring
				if height_at(x, z) < water_level - 0.3:
					out.shore = Vector3(x, water_level, z)
					found = true
					break
			if found:
				break
	return out


## What harvest_hit would take for this ray result: "rock" or "" (nothing).
func harvest_kind(hit: Dictionary) -> String:
	if not harvest_in_game or hit.is_empty():
		return ""
	var body := hit.get("collider") as CollisionObject3D
	if body == null or not body.has_meta("harvest_body"):
		return ""
	var cs := body.shape_owner_get_owner(body.shape_find_owner(int(hit.get("shape", 0)))) as Node
	if cs == null or not cs.has_meta("harvest") or cs.is_queued_for_deletion():
		return ""
	return "rock" if str(cs.get_meta("harvest")) == "rock" else ""


## Picks up a rock that a ray hit (a result of intersect_ray). Returns true when one was
## taken. (`_push` is not used: it was the way a chopped tree fell, before version 0.)
func harvest_hit(hit: Dictionary, _push: Vector3 = Vector3.ZERO) -> bool:
	if not harvest_in_game or hit.is_empty():
		return false
	var body := hit.get("collider") as CollisionObject3D
	if body == null or not body.has_meta("harvest_body"):
		return false
	var owner_id := body.shape_find_owner(int(hit.get("shape", 0)))
	var cs := body.shape_owner_get_owner(owner_id) as Node3D
	if cs == null or not cs.has_meta("harvest"):
		return false
	var kind: String = cs.get_meta("harvest")
	if kind != "rock":
		return false
	var origin: Vector3 = cs.get_meta("origin")
	cs.queue_free()
	harvested.append([kind, origin])
	VistaHarvest.hide_instance(_scatter, kind, origin)
	rock_gathered.emit(global_transform * origin)
	return true


func _measure_fps(delta: float) -> void:
	_fps_time += delta
	_fps_frames += 1
	if _fps_time < 1.5:
		_fps_frames = 0
		return
	if _fps_time < 6.0:
		return
	var fps := (_fps_frames) / (_fps_time - 1.5)
	_fps_checked = true
	var q := quality_level()
	if fps < 32.0 and q > 0:
		_auto_q = q - 1
		auto_reason += " Lowered to %s after measuring %d fps." % [["Low", "Medium", "High"][_auto_q], int(fps)]
		_apply_quality()
	elif fps > 110.0 and q < 2:
		_auto_q = q + 1
		auto_reason += " Raised to %s after measuring %d fps." % [["Low", "Medium", "High"][_auto_q], int(fps)]
		_apply_quality()
	print("Vista: ", auto_reason if auto_reason != "" else "detail level kept")


var _underwater := false
func _check_underwater() -> void:
	var atmo := sky()
	if atmo == null or heights.is_empty() or _shared_atmo:
		return
	var cam := current_camera()
	if cam == null:
		return
	var lp := global_transform.affine_inverse() * cam.global_position
	var ws := water_surface_at(lp.x, lp.z)
	var under := ws > -INF and lp.y < ws - 0.05
	if absf(lp.x) > size * 0.5 or absf(lp.z) > size * 0.5:
		under = false  # the camera is over another map
	if under != _underwater:
		_underwater = under
		atmo.set_underwater(under, recipe.water_color)
	# (and inside a tunnel: no rain or snow falls there)
	var roofed := false
	for box in _tunnel_boxes:
		if (box as AABB).has_point(lp) and lp.y < height_at(lp.x, lp.z) - 1.2:
			roofed = true
			break
	atmo.set_sheltered(roofed)


func _on_clouds(cover: float, offset: Vector2) -> void:
	for k in ["terrain", "grass"]:
		mats[k].set_shader_parameter("cloud_cover", cover)
		mats[k].set_shader_parameter("cloud_offset", offset)


# ================================================================== far-tree billboards
var _impostor_mats := {}
var _baking_impostors := false


func _impostor_mat(kind: String, vi: int, info: Dictionary) -> ShaderMaterial:
	var key := "%s_%d" % [kind, vi]
	if _impostor_mats.has(key) and _impostor_mats[key].get_shader_parameter("atlas") == info.tex:
		return _impostor_mats[key]
	var m := ShaderMaterial.new()
	m.shader = load(SHADERS + "impostor.gdshader")
	m.set_shader_parameter("atlas", info.tex)
	m.set_shader_parameter("frames", float(VistaImpostors.FRAMES))
	m.set_shader_parameter("deciduous", VistaTrees.is_deciduous(kind, vi))
	var sp := VistaTrees.species_of(kind, vi)
	var tint: Color = VistaTrees.AUTUMN_TINT.get(sp, Color(2.1, 1.1, 0.35))
	m.set_shader_parameter("autumn_tint", Vector3(tint.r, tint.g, tint.b))
	_impostor_mats[key] = m
	_sun_dirty = true
	return m


## Takes the billboard pictures of the tree kinds in use, then rebuilds the plants.
func _ensure_impostors() -> void:
	if _baking_impostors or not recipe.tree_billboards or not VistaImpostors.can_bake() or not is_inside_tree():
		return
	var todo := []
	for kind in ["conifer", "broadleaf"]:
		if not _kind_setup(kind).builtin:
			continue
		var used := {}
		for key in scatter.get(kind, {}):
			var arr: PackedFloat32Array = scatter[kind][key]
			for i in range(0, arr.size(), 16):
				used[int(arr[i + 14] + 0.5) % VistaTrees.SHAPE_STEP] = true
		for vi in used:
			if VistaImpostors.get_atlas("%s_%d" % [kind, vi]).is_empty():
				todo.append([kind, vi])
	if todo.is_empty():
		return
	_baking_impostors = true
	for t in todo:
		var kind: String = t[0]
		var vi: int = t[1]
		var custom := Color(0.5, 0.0, float(vi), 1.0)
		await VistaImpostors.bake(self, "%s_%d" % [kind, vi], VistaTrees.capture_mesh(kind, vi), null, custom)
		if not is_inside_tree():
			_baking_impostors = false
			return
	_baking_impostors = false
	_build_scatter()
	if _sky_source == null and atmosphere:
		_on_look_changed(atmosphere._cur.wet, atmosphere._cur.snow, atmosphere._cur.autumn, atmosphere._cur.winter, atmosphere._cur.wind)


# ================================================================== walls, fences, hedges, power lines
func _build_features() -> void:
	if _features == null:
		return
	for c in _features.get_children():
		c.queue_free()
	for i in recipe.features.size():
		var f: Dictionary = recipe.features[i]
		var parts := VistaMeshes.feature_meshes(int(f.get("type", 0)), f.get("points", PackedVector2Array()), height_at, recipe.seed + i * 17)
		for part in parts:
			var mi := MeshInstance3D.new()
			mi.name = VistaMeshes.FEATURE_NAMES[clampi(int(f.get("type", 0)), 0, 3)]
			mi.mesh = part.mesh
			mi.material_override = mats[part.mat]
			mi.visibility_range_end = [500.0, 800.0, 1300.0, 2000.0][quality_level()]
			_features.add_child(mi)


func _feature_collision() -> StaticBody3D:
	if recipe.features.is_empty():
		return null
	var body := StaticBody3D.new()
	body.name = "WallsAndFences"
	for f in recipe.features:
		for box in VistaMeshes.feature_boxes(int(f.get("type", 0)), f.get("points", PackedVector2Array()), height_at):
			var bs := BoxShape3D.new()
			bs.size = box[1]
			var cs := CollisionShape3D.new()
			cs.shape = bs
			cs.transform = box[0]
			body.add_child(cs)
	return body



# ================================================================== game: state, places, navigation
func _on_weather_changed(i: int) -> void:
	weather_changed.emit(i)


var _night_seen := -1.0


## Glowing plants and trees brighten as it gets dark.
func _track_night(a: VistaAtmosphere) -> void:
	var n := a.night_amount() if a else 0.0
	if absf(n - _night_seen) < 0.01:
		return
	_night_seen = n
	VistaTrees.set_night(n)
	if mats.has("grass"):
		mats.grass.set_shader_parameter("night", n)


func _game_tick(delta: float) -> void:
	var a := sky()
	_track_night(a)
	if a and float(recipe.day_length) > 0.0:
		var night := 1 if a.night_amount() > 0.5 else 0
		if _was_night >= 0 and night != _was_night:
			if night == 1:
				night_fell.emit()
			else:
				day_broke.emit()
		_was_night = night
	_place_t -= delta
	if _place_t <= 0.0 and not recipe.places.is_empty():
		_place_t = 0.4
		var who: Node3D = _tracked if _tracked and is_instance_valid(_tracked) else spawned_player
		if who == null:
			who = current_camera()
		if who:
			var lp := to_local(who.global_position)
			for pl in recipe.places:
				var nm := str(pl.get("name", ""))
				var pp: Vector2 = pl.get("pos", Vector2.ZERO)
				var d := Vector2(lp.x, lp.z).distance_to(pp)
				if d < place_radius and not _near_places.has(nm):
					_near_places[nm] = true
					place_reached.emit(nm)
				elif d > place_radius * 1.5 and _near_places.has(nm):
					_near_places.erase(nm)
					place_left.emit(nm)


## Everything the player changed in this world, ready to save (store_var, var_to_str or JSON-like).
func get_state() -> Dictionary:
	var hv := []
	for h in harvested:
		hv.append([h[0], h[1]])
	var st := {"version": 1, "seed": recipe.seed, "harvested": hv, "dug": dug.duplicate(true)}
	var a := sky()
	if a:
		st["time_of_day"] = float(a.settings.get("time_of_day", recipe.time_of_day))
		st["weather"] = int(a.settings.get("weather", recipe.weather))
	if spawned_player and is_instance_valid(spawned_player):
		st["player"] = spawned_player.global_transform
	return st


## Puts back a state from get_state(): gathered rocks, holes, time, weather and
## where the spawned_player stood. Safe to call before the landscape has finished building.
func set_state(st: Dictionary) -> void:
	if st.is_empty():
		return
	if not built_once or building:
		_pending_state = st
		return
	if not harvested.is_empty() or not dug.is_empty():
		# undo what this session changed by building again, then apply the saved state
		harvested.clear()
		dug.clear()
		_pending_state = st
		request_rebuild(0, true)
		return
	_apply_state(st)


func _apply_state(st: Dictionary) -> void:
	for h in st.get("harvested", []):
		var kind: String = h[0]
		if kind != "rock":
			# (a save from before version 0 may list chopped trees: they stand again)
			continue
		var origin: Vector3 = h[1]
		harvested.append([kind, origin])
		VistaHarvest.hide_instance(_scatter, kind, origin)
		for body in _collision.get_children():
			if body.has_meta("harvest_body"):
				for cs in body.get_children():
					if cs.has_meta("origin") and (cs.get_meta("origin") as Vector3).distance_squared_to(origin) < 0.01:
						cs.queue_free()
	for d in st.get("dug", []):
		dug.append(d)
		_dig_local(d[0], d[1], d[2])
	var a := sky()
	if a and st.has("time_of_day"):
		a.set_clock(float(st.time_of_day), int(st.get("weather", recipe.weather)))
	if spawned_player and st.has("player"):
		spawned_player.global_transform = st.player
		if "velocity" in spawned_player:
			spawned_player.set("velocity", Vector3.ZERO)


## Saves get_state() to a file (for example "user://world.save").
func save_state(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_var(get_state())
	return OK


## Loads a file written by save_state() and applies it.
func load_state(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var f := FileAccess.open(path, FileAccess.READ)
	var st = f.get_var()
	if not (st is Dictionary):
		return ERR_FILE_CORRUPT
	set_state(st)
	return OK


## What the ground is at a local point: "grass", "forest", "rock", "dirt", "sand", "gravel", "snow",
## "dry", "road", "bridge" or "water". Used for footsteps; handy for your own game too.
func surface_at(lp: Vector3) -> String:
	if masks.is_empty():
		return "grass"
	var ws := water_surface_at(lp.x, lp.z)
	if ws > -INF and lp.y < ws + 0.25:
		return "water"
	var g := height_at(lp.x, lp.z)
	var rd := road_dist_at(lp)
	if rd < recipe.road_width * 0.5 + 1.0 and lp.y > g + 0.6:
		return "bridge"
	if rd < recipe.road_width * 0.5:
		return ["road", "road", "dirt"][clampi(recipe.road_look, 0, 2)]
	var m: int = masks.m
	var i := clampi(int(roundf((lp.x + size * 0.5) / masks.cell)), 0, m - 1)
	var j := clampi(int(roundf((lp.z + size * 0.5) / masks.cell)), 0, m - 1)
	var k := (j * m + i) * 4
	var w := [masks.splat0[k], masks.splat0[k + 1], masks.splat0[k + 2], masks.splat0[k + 3],
		masks.splat1[k], masks.splat1[k + 1], masks.splat1[k + 2], masks.splat1[k + 3]]
	if sky() and sky()._cur.snow > 0.5:
		w[6] = maxi(w[6], 200)
	var best := 0
	for q in 8:
		if w[q] > w[best]:
			best = q
	return ["grass", "forest", "rock", "dirt", "sand", "gravel", "snow", "dry"][best]


## A named place's position in world space (Vector3.INF when there is none).
func get_place(place_name: String) -> Vector3:
	for pl in recipe.places:
		if str(pl.get("name", "")) == place_name:
			var pp: Vector2 = pl.get("pos", Vector2.ZERO)
			return to_global(Vector3(pp.x, height_at(pp.x, pp.y), pp.y))
	return Vector3.INF


## Every named place: [{"name", "icon", "position" (world)}].
func get_places() -> Array:
	var out := []
	for pl in recipe.places:
		var pp: Vector2 = pl.get("pos", Vector2.ZERO)
		out.append({"name": str(pl.get("name", "")), "icon": int(pl.get("icon", 0)),
			"position": to_global(Vector3(pp.x, height_at(pp.x, pp.y), pp.y))})
	return out


const PLACE_COLORS := [Color(0.95, 0.3, 0.25), Color(0.3, 0.9, 0.35), Color(1.0, 0.6, 0.15), Color(0.55, 0.5, 0.45),
	Color(0.7, 0.75, 0.95), Color(1.0, 0.85, 0.2), Color(0.85, 0.85, 0.85), Color(0.9, 0.1, 0.1)]


func _build_places() -> void:
	if _places_node == null:
		_places_node = Node3D.new()
		_places_node.name = "Places"
		add_child(_places_node, false, Node.INTERNAL_MODE_BACK)
	for c in _places_node.get_children():
		c.queue_free()
	if not Engine.is_editor_hint() and not place_markers_in_game:
		return
	for pl in recipe.places:
		var pp: Vector2 = pl.get("pos", Vector2.ZERO)
		var col: Color = PLACE_COLORS[clampi(int(pl.get("icon", 0)), 0, PLACE_COLORS.size() - 1)]
		var y := maxf(height_at(pp.x, pp.y), water_surface_at(pp.x, pp.y))
		var mi := MeshInstance3D.new()
		var pole := CylinderMesh.new()
		pole.top_radius = 0.08
		pole.bottom_radius = 0.08
		pole.height = 6.0
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 0.6
		pole.material = m
		mi.mesh = pole
		mi.position = Vector3(pp.x, y + 3.0, pp.y)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_places_node.add_child(mi)
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.6
		sm.height = 1.2
		sm.material = m
		ball.mesh = sm
		ball.position = Vector3(pp.x, y + 6.4, pp.y)
		ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_places_node.add_child(ball)
		var lb := Label3D.new()
		lb.text = str(pl.get("name", ""))
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.no_depth_test = true
		lb.fixed_size = true
		lb.pixel_size = 0.0012
		lb.font_size = 26
		lb.outline_size = 8
		lb.position = Vector3(pp.x, y + 8.0, pp.y)
		_places_node.add_child(lb)


# ---------------------------------------------------------------- navigation for NPCs
func _start_navigation() -> void:
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Navigation"
	add_child(nav_region, false, Node.INTERNAL_MODE_BACK)
	var src := VistaBaker.nav_source(self)
	_nav_mesh = src[0]
	_nav_geo = src[1]
	var map_rid := get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(map_rid, _nav_mesh.cell_size)
	NavigationServer3D.map_set_cell_height(map_rid, _nav_mesh.cell_height)
	_nav_task = WorkerThreadPool.add_task(_fill_nav_source)
	set_process(true)
	_watch_nav()


func _fill_nav_source() -> void:
	VistaBaker.fill_nav_source(self, _nav_mesh, _nav_geo)


func _watch_nav() -> void:
	while _nav_task >= 0 and not WorkerThreadPool.is_task_completed(_nav_task):
		await get_tree().process_frame
	if _nav_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_nav_task)
		_nav_task = -1
	NavigationServer3D.bake_from_source_geometry_data_async(_nav_mesh, _nav_geo, _on_nav_baked)


func _on_nav_baked() -> void:
	if not is_instance_valid(nav_region):
		return
	nav_region.navigation_mesh = _nav_mesh
	_nav_geo = null
	navigation_ready.emit(nav_region)

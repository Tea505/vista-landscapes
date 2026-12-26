class_name VistaAmbience
extends Node3D
## Plays the sounds you attached to the parts of your landscape (the Vista Sounds panel).
## Vista ships no sounds of its own: a part with no sound attached is silent.
##
## `source` (the landscape, world streamer or baked root) provides, in its own space:
##   ambience_sample(local_pos) -> {forest, meadow: 0..1, river, shore: Vector3 or INF,
##                                  zone: the name of your zone there or ""}
##   sound_points()             -> [[id, local position], …] for waterfalls, places and props
##   water_surface_at(x, z)     -> the water's height there (or -INF)

## Every part a sound can be attached to: [id, name, what it is and when it plays, group].
## Your own places, zones and props are added to these in the dock ("place:<name>",
## "zone:<name>", "prop:<scene>").
const SLOTS := [
	["everywhere", "Everywhere", "A bed of sound that always plays: the land's own air, or music.", "Air and weather"],
	["wind", "Wind", "Louder as the weather's wind picks up and as you climb.", "Air and weather"],
	["rain", "Rain", "While it rains, as loud as the rain is heavy.", "Air and weather"],
	["thunder", "Thunder", "Once, a moment after each flash of lightning.", "Air and weather"],
	["day", "Daytime", "A bed that plays by day and fades out at dusk.", "Air and weather"],
	["night", "Night", "A bed that plays after dark: crickets, owls, stillness.", "Air and weather"],
	["forest", "Among trees", "As loud as the forest round you is thick: leaves, creaking wood.", "Plants and animals"],
	["meadow", "Open grass", "In meadows and clearings: grass in the wind, insects.", "Plants and animals"],
	["birds", "Birds", "Single calls from the trees round you by day. An AudioStreamRandomizer gives variety.", "Plants and animals"],
	["river", "Rivers", "From the nearest stretch of river, louder as you come close.", "Water"],
	["waterfall", "Waterfalls", "From the nearest waterfall.", "Water"],
	["shore", "Shores", "From the nearest sea or lake shore: surf, lapping water.", "Water"],
	["underwater", "Under water", "While your head is under; everything else is muffled.", "Water"],
	["step_grass", "Grass", "A footstep on grass.", "Underfoot"],
	["step_forest", "Forest floor", "A footstep on leaf litter.", "Underfoot"],
	["step_rock", "Rock", "A footstep on bare rock.", "Underfoot"],
	["step_dirt", "Earth", "A footstep on bare earth and paths.", "Underfoot"],
	["step_sand", "Sand", "A footstep on sand.", "Underfoot"],
	["step_gravel", "Gravel", "A footstep on gravel and shingle.", "Underfoot"],
	["step_snow", "Snow", "A footstep on snow.", "Underfoot"],
	["step_dry", "Dry soil", "A footstep on dry, cracked ground.", "Underfoot"],
	["step_road", "Roads", "A footstep on a road.", "Underfoot"],
	["step_bridge", "Bridges", "A footstep on a bridge's planks.", "Underfoot"],
	["step_water", "Wading", "A step through shallow water.", "Underfoot"],
	["swim", "Swimming", "A stroke while swimming.", "Underfoot"],
	["land", "Landing", "Coming down from a jump or a fall.", "Underfoot"],
	["rock_gathered", "Rock picked up", "Where a rock is gathered.", "What you do"],
	["dig", "Digging", "Where the ground is dug or raised.", "What you do"],
]

## How far (metres) a sound that comes from a place carries.
const REACH := {"river": 45.0, "waterfall": 90.0, "shore": 75.0, "place": 50.0, "prop": 28.0}

## A faded-out sound rests at this loudness (and stops playing).
const REST_DB := -60.0

var source: Node3D
var atmosphere: Node
var volume := 0.8
## id -> AudioStream, and id -> loudness (1 = as recorded).
var sounds := {}
var levels := {}

var _beds := {}          # id -> AudioStreamPlayer (loops heard everywhere)
var _spots := {}         # id -> AudioStreamPlayer3D (loops that come from a place)
var _shots: Array[AudioStreamPlayer3D] = []
var _thunder: AudioStreamPlayer
var _timer := 0.0
var _points_timer := 0.0
var _bird_timer := 2.0
var _sample := {}
var _points: Array = []
var _under := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	for i in 4:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 10.0
		p.max_distance = 90.0
		add_child(p)
		_shots.append(p)
	if atmosphere and atmosphere.has_signal("lightning"):
		atmosphere.lightning.connect(_on_lightning)
	if source:
		if source.has_signal("rock_gathered"):
			source.connect("rock_gathered", func(pos): play_at("rock_gathered", pos))


func has_sound(id: String) -> bool:
	return sounds.get(id) is AudioStream


func level(id: String) -> float:
	return float(levels.get(id, 1.0)) * volume


## Plays a sound once at a place in the world (nothing happens if none is attached).
func play_at(id: String, world_pos: Vector3, pitch_spread := 0.08) -> void:
	if not has_sound(id):
		return
	for p in _shots:
		if not p.playing:
			p.stream = sounds[id]
			p.global_position = world_pos
			p.pitch_scale = _rng.randf_range(1.0 - pitch_spread, 1.0 + pitch_spread)
			p.volume_db = linear_to_db(maxf(level(id), 0.0001))
			p.play()
			return


func _bed(id: String) -> AudioStreamPlayer:
	if _beds.has(id):
		return _beds[id]
	var p := AudioStreamPlayer.new()
	p.stream = sounds[id]
	p.volume_db = REST_DB
	# a sound that does not loop by itself is started again when it ends
	p.finished.connect(p.play)
	add_child(p)
	_beds[id] = p
	return p


func _spot(id: String) -> AudioStreamPlayer3D:
	if _spots.has(id):
		return _spots[id]
	var p := AudioStreamPlayer3D.new()
	p.stream = sounds[id]
	p.unit_size = 10.0
	p.max_distance = float(REACH.get(id.get_slice(":", 0), 45.0))
	p.volume_db = REST_DB
	p.finished.connect(p.play)
	add_child(p)
	_spots[id] = p
	return p


## Fades a player toward a loudness (0..1 before the sound's own level), starting it
## when it is first heard and resting it when it has faded out.
func _fade(p: Node, id: String, lin: float, delta: float) -> void:
	var target := maxf(linear_to_db(maxf(lin * level(id), 0.0001)), REST_DB)
	var now: float = move_toward(p.get("volume_db"), target, delta * 45.0)
	p.set("volume_db", now)
	if now > REST_DB + 0.5 and not p.get("playing"):
		p.call("play")
	elif now <= REST_DB + 0.5 and target <= REST_DB and p.get("playing"):
		p.call("stop")


func _process(delta: float) -> void:
	if source == null or not is_instance_valid(source) or sounds.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var lp := source.global_transform.affine_inverse() * cam.global_position
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.3
		_sample = source.ambience_sample(lp)
		_under = source.has_method("water_surface_at") and float(source.call("water_surface_at", lp.x, lp.z)) > lp.y
	_points_timer -= delta
	if _points_timer <= 0.0:
		_points_timer = 2.0
		_points = source.call("sound_points") if source.has_method("sound_points") else []
	if _sample.is_empty():
		return
	var wind := 0.8
	var rain := 0.0
	var night := 0.0
	if atmosphere:
		wind = atmosphere._cur.wind
		rain = atmosphere.rain_amount()
		night = atmosphere.night_amount()
	var ground: float = source.height_at(lp.x, lp.z) if source.has_method("height_at") else lp.y
	var high := clampf((lp.y - ground) / 60.0, 0.0, 1.0)
	var forest: float = _sample.get("forest", 0.0)
	var meadow: float = _sample.get("meadow", 0.0)
	var zone: String = str(_sample.get("zone", ""))
	# with your head under water, the world above is muffled
	var air := 0.2 if _under else 1.0
	var want := {
		"everywhere": 1.0,
		"wind": (0.25 + wind * 0.45 + high * 0.3) * (1.0 - forest * 0.35) * air,
		"rain": rain * air,
		"day": (1.0 - night) * (1.0 - rain * 0.6) * air,
		"night": night * (1.0 - rain * 0.6) * air,
		"forest": forest * air,
		"meadow": meadow * air,
		"underwater": 1.0 if _under else 0.0,
	}
	for id in want:
		if has_sound(id):
			_fade(_bed(id), id, want[id], delta)
	# your own zones: each one's sound while you stand in it
	for id in sounds:
		if str(id).begins_with("zone:") and has_sound(id):
			_fade(_bed(id), id, (1.0 if str(id).substr(5) == zone and zone != "" else 0.0) * air, delta)
	# sounds that come from somewhere: the nearest river, shore, waterfall, place or prop
	var nearest := {}
	for key in ["river", "shore"]:
		var v: Vector3 = _sample.get(key, Vector3.INF)
		if v != Vector3.INF:
			nearest[key] = v
	for pt in _points:
		var id: String = pt[0]
		if not has_sound(id):
			continue
		var pos: Vector3 = pt[1]
		if not nearest.has(id) or pos.distance_squared_to(lp) < (nearest[id] as Vector3).distance_squared_to(lp):
			nearest[id] = pos
	for id in nearest:
		if has_sound(id):
			var sp := _spot(id)
			sp.global_position = source.global_transform * (nearest[id] as Vector3)
			_fade(sp, id, air, delta)
	for id in _spots:
		if not nearest.has(id):
			_fade(_spots[id], id, 0.0, delta)
	# birds call by day where there are trees or meadows
	if has_sound("birds"):
		_bird_timer -= delta
		if _bird_timer <= 0.0:
			_bird_timer = _rng.randf_range(1.5, 6.0)
			var life := (forest * 0.8 + meadow * 0.4) * (1.0 - night) * (1.0 - rain)
			if _rng.randf() < life and not _under:
				var ang := _rng.randf() * TAU
				var dist := _rng.randf_range(8.0, 35.0)
				play_at("birds", cam.global_position + Vector3(cos(ang) * dist, _rng.randf_range(2.0, 10.0), sin(ang) * dist), 0.15)


func _on_lightning() -> void:
	if not has_sound("thunder"):
		return
	await get_tree().create_timer(_rng.randf_range(0.8, 3.5)).timeout
	if _thunder == null:
		_thunder = AudioStreamPlayer.new()
		add_child(_thunder)
	_thunder.stream = sounds["thunder"]
	_thunder.pitch_scale = _rng.randf_range(0.85, 1.12)
	_thunder.volume_db = linear_to_db(maxf(level("thunder"), 0.0001))
	_thunder.play()

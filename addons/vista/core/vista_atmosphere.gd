@tool
class_name VistaAtmosphere
extends Node3D
## Sky, sun, fog, mist, rain, snow and lightning. Everything here is live: changing the
## weather or the time of day never rebuilds the landscape.

signal look_changed(wetness: float, snow: float, autumn: float, winter: float, wind: float)
## Cloud cover (0 to 1) and how far the clouds have drifted, for shadows on the ground.
signal clouds_changed(cover: float, offset: Vector2)
## A lightning flash (for thunder).
signal lightning

const WEATHER_NAMES := ["Clear", "Hazy", "Overcast", "Rain", "Storm", "Snowfall", "Fair",
	"Mist", "Drizzle", "Heavy storm", "Blizzard", "Heavy snow", "Dust storm", "Toxic fog"]
## Weathers in which snow falls, rain falls, lightning strikes, and those whose air has a
## colour of its own (it multiplies the fog's).
const SNOWING := [5, 10, 11]
const RAINING := [3, 4, 8, 9]
const LIGHTNING := {4: Vector2(4.0, 13.0), 9: Vector2(2.0, 7.0), 13: Vector2(5.0, 12.0)}
const AIR_TINT := {12: Color(1.3, 0.98, 0.62), 13: Color(1.25, 0.8, 0.62)}
const SEASON_NAMES := ["Summer", "Autumn", "Winter", "Spring"]
# cloud cover, cloud darkness, sun strength, fog multiplier, wetness, wind, rain amount, snow fall
const WEATHER := [
	[0.18, 0.0, 1.0, 1.0, 0.0, 0.8, 0.0, 0.0],
	[0.3, 0.05, 0.85, 2.4, 0.0, 0.7, 0.0, 0.0],
	[0.86, 0.4, 0.38, 1.7, 0.05, 1.1, 0.0, 0.0],
	[0.95, 0.62, 0.22, 2.6, 0.85, 1.4, 0.6, 0.0],
	[1.0, 0.88, 0.13, 3.2, 1.0, 2.3, 1.0, 0.0],
	[0.95, 0.3, 0.3, 3.4, 0.0, 0.8, 0.0, 1.0],
	[0.5, 0.0, 0.92, 1.0, 0.0, 0.95, 0.0, 0.0],     # fair: heaped clouds drifting across a blue sky
	[0.6, 0.2, 0.6, 5.0, 0.1, 0.3, 0.0, 0.0],       # mist: still, thick air under thin cloud
	[0.9, 0.35, 0.34, 4.4, 0.6, 0.6, 0.3, 0.0],     # drizzle: fine rain and mist together
	[1.0, 0.97, 0.12, 3.6, 1.0, 2.6, 1.0, 0.0],     # heavy storm: the darkest sky, lightning twice as often
	[1.0, 0.7, 0.2, 5.0, 0.0, 2.6, 0.0, 1.0],       # blizzard: snow driven by a gale, little to be seen
	[1.0, 0.6, 0.24, 4.2, 0.0, 0.5, 0.0, 1.0],      # heavy snow: thick snowfall in calm air
	[0.75, 0.45, 0.42, 5.5, 0.0, 2.6, 0.0, 0.0],    # dust storm: brown air and a hard wind
	[1.0, 0.48, 0.4, 5.0, 0.0, 0.3, 0.0, 0.0],      # toxic fog: still, stained air, dry lightning
]

var env: Environment
var world_env: WorldEnvironment
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial
var rain: GPUParticles3D
var snowfall: GPUParticles3D
var mist_volume: FogVolume
var mist_mat: FogMaterial

var settings := {}
var map_size := 512.0
var mist_height := 30.0
var forward_plus := true

var _cur := {"wet": 0.0, "snow": 0.0, "autumn": 0.0, "winter": 0.0, "wind": 0.8, "puddle": 0.0, "spring": 0.0, "ice": 0.0}
var _target := {"wet": 0.0, "snow": 0.0, "autumn": 0.0, "winter": 0.0, "wind": 0.8, "puddle": 0.0, "spring": 0.0, "ice": 0.0}
## How fast the weather shows on the ground in the running game, a second: [rising,
## falling]. The ground is wet half a minute into rain and dry a minute and a half after
## it; puddles take a few minutes of rain to fill and longer to dry; snow lies after a
## couple of minutes of snowfall and takes about four to melt. (In the editor it all
## happens fifteen times as fast, so a change of weather can be seen at once.)
const GROUND_RATES := {"wet": [0.035, 0.012], "puddle": [0.006, 0.003], "snow": [0.007, 0.004], "ice": [0.004, 0.006]}
var _flash_timer := 6.0
var _flash := 0.0
var _base_sun_energy := 1.0
var _cloud_t := 0.0
## The sky's own seconds (stars twinkling, an aurora rippling). Every change to the sky's
## material has the engine make the sky's light on the land again, so this moves only
## while stars or an aurora are in the sky, and the clouds drift in the same frame as the
## clock's own step.
var _sky_time := 0.0
var _sky_moves := false
var _ticked := false
var _cloud_off := Vector2.ZERO
var _cloud_cover := 0.2
var camera_provider: Callable


func _ready() -> void:
	forward_plus = RenderingServer.get_current_rendering_method() == "forward_plus"
	if env == null:
		_build()


func _build() -> void:
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://addons/vista/shaders/sky.gdshader")
	sky_mat.set_shader_parameter("noise_tex", VistaTextures.noise())
	var sky := Sky.new()
	sky.sky_material = sky_mat
	# The sky's light for reflections and shade is worked out again whenever the sky
	# changes, and in the game it changes every frame (the sun moves, the clouds drift).
	# Incremental does the same high-quality work spread over nine frames, a seventh of a
	# second: the sky moves far too slowly for that to show.
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.glow_bloom = 0.04
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_aerial_perspective = 0.55
	env.fog_sky_affect = 0.35
	env.fog_sun_scatter = 0.15
	world_env = WorldEnvironment.new()
	world_env.name = "Environment"
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 220.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.2
	add_child(sun)

	rain = _make_particles(true)
	add_child(rain)
	snowfall = _make_particles(false)
	add_child(snowfall)

	mist_mat = FogMaterial.new()
	mist_mat.density = 0.0
	mist_mat.height_falloff = 0.08
	# fade out towards the sides of the box so its edges never show from above
	mist_mat.edge_fade = 1.0
	mist_mat.albedo = Color(0.9, 0.92, 0.95)
	mist_volume = FogVolume.new()
	mist_volume.name = "Mist"
	mist_volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	mist_volume.material = mist_mat
	add_child(mist_volume)


func _make_particles(is_rain: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Rain" if is_rain else "Snowfall"
	p.amount = 7000 if is_rain else 5000
	p.lifetime = 1.1 if is_rain else 9.0
	p.preprocess = 1.0 if is_rain else 6.0
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-50, -60, -50), Vector3(100, 90, 100))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30, 2, 30) if is_rain else Vector3(38, 3, 38)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 4.0 if is_rain else 25.0
	pm.initial_velocity_min = 18.0 if is_rain else 0.6
	pm.initial_velocity_max = 24.0 if is_rain else 1.4
	pm.gravity = Vector3(0, -9.8, 0) if is_rain else Vector3(0.3, -0.5, 0.15)
	if not is_rain:
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = 1.5
		pm.turbulence_noise_scale = 6.0
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.018, 0.55) if is_rain else Vector2(0.06, 0.06)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.72, 0.76, 0.82, 0.32) if is_rain else Color(1, 1, 1, 0.85)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y if is_rain else BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	q.material = m
	p.draw_pass_1 = q
	return p


func _exit_tree() -> void:
	lighter = false
	_set_ultra(false)


## The sun's shadow map at half its size and (on Ultra) the volumetric fog in 64 cells
## instead of 96: what VistaLandscape.hold_frame_rate does first, before it makes the
## picture smaller. Measured on an RTX 3080 Ti on Ultra at 2560x1440: 1.3 ms and 0.4 ms
## of the card's 8.8 ms.
var lighter := false


func set_lighter(on: bool) -> void:
	if on == lighter:
		return
	lighter = on
	_apply_lighter()


func _apply_lighter() -> void:
	var size := 4096 if _ultra_on else int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 4096))
	var bits := true if _ultra_on else bool(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/16_bits", true))
	RenderingServer.directional_shadow_atlas_set_size(size / 2 if lighter and size >= 4096 else size, bits)
	if _ultra_on:
		var cells := 64 if lighter else 96
		RenderingServer.environment_set_volumetric_fog_volume_size(cells, cells)


var _ultra_on := false
## Screen reflections are only worked out where there is something to reflect in: the
## landscape turns this off away from water in dry weather (see VistaLandscape._track_ssr).
var ssr_wanted := true
var _ssr_base := false


func want_ssr(on: bool) -> void:
	ssr_wanted = on
	if env:
		env.ssr_enabled = _ssr_base and on
## The sky's light on High, against Ultra's (see like_ultra in apply).
const SHADE_LIKE_ULTRA := 0.45
var _viewport_before := {}


## The renderer's own quality switches, which belong to the whole project rather than to
## one environment: raised for Ultra, and put back to the project's settings after it.
func _set_ultra(on: bool) -> void:
	if on == _ultra_on:
		return
	_ultra_on = on
	var ps := func(path: String, fallback: Variant) -> Variant:
		return ProjectSettings.get_setting(path, fallback)
	var rs := RenderingServer
	if on:
		# (Soft Low, 8 samples where Medium takes 12 and High 16: the sun's size already
		# softens Ultra's shadows, and with it their looks could not be told apart in
		# side-by-side pictures, while every lit pixel on screen takes fewer samples of
		# the shadow map. Medium cost 0.4 ms more on an RTX 3080 Ti at 1440p.)
		rs.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
		# (the bounced light worked out at half the screen's size and brought up with care
		# for edges: it is soft light, and could not be told apart either)
		rs.gi_set_use_half_resolution(true)
		# (4096, as on High: the sun's shadows on Ultra are softened by its size anyway, and
		# a shadow map four times the area was the frame's biggest single cost: every
		# split is drawn again each frame, the whole ground and every tree in it)
		rs.directional_shadow_atlas_set_size(4096, true)
		# (at half the screen's size, like the indirect light: shade this soft is the same
		# from a half-size buffer, for a quarter of the work)
		rs.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH, true, 0.5, 2, 50.0, 300.0)
		# (Medium: 0.7 ms at 1440p on High for light this soft)
		rs.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_MEDIUM, true, 0.5, 4, 50.0, 300.0)
		rs.environment_set_volumetric_fog_volume_size(96, 96)
		rs.environment_set_volumetric_fog_filter_active(true)
		# (8 rays a probe, 16 before: the light is the same once settled, and
		# settles over more frames)
		rs.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_8)
		# (the bounced light follows the sun over 16 frames instead of 4: the sun moves a
		# few hundredths of a degree in that time)
		rs.environment_set_sdfgi_frames_to_update_light(RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_16_FRAMES)
		rs.environment_glow_set_use_bicubic_upscale(true)
		if env and env.sky:
			env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	else:
		rs.directional_soft_shadow_filter_set_quality(int(ps.call("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality", 2)))
		rs.gi_set_use_half_resolution(bool(ps.call("rendering/global_illumination/gi/use_half_resolution", false)))
		rs.directional_shadow_atlas_set_size(int(ps.call("rendering/lights_and_shadows/directional_shadow/size", 4096)),
			bool(ps.call("rendering/lights_and_shadows/directional_shadow/16_bits", true)))
		rs.environment_set_ssao_quality(int(ps.call("rendering/environment/ssao/quality", 2)), bool(ps.call("rendering/environment/ssao/half_size", true)),
			float(ps.call("rendering/environment/ssao/adaptive_target", 0.5)), int(ps.call("rendering/environment/ssao/blur_passes", 2)),
			float(ps.call("rendering/environment/ssao/fadeout_from", 50.0)), float(ps.call("rendering/environment/ssao/fadeout_to", 300.0)))
		rs.environment_set_ssil_quality(int(ps.call("rendering/environment/ssil/quality", 2)), bool(ps.call("rendering/environment/ssil/half_size", true)),
			float(ps.call("rendering/environment/ssil/adaptive_target", 0.5)), int(ps.call("rendering/environment/ssil/blur_passes", 4)),
			float(ps.call("rendering/environment/ssil/fadeout_from", 50.0)), float(ps.call("rendering/environment/ssil/fadeout_to", 300.0)))
		rs.environment_set_volumetric_fog_volume_size(int(ps.call("rendering/environment/volumetric_fog/volume_size", 64)),
			int(ps.call("rendering/environment/volumetric_fog/volume_depth", 64)))
		rs.environment_set_volumetric_fog_filter_active(int(ps.call("rendering/environment/volumetric_fog/use_filter", 1)) != 0)
		rs.environment_set_sdfgi_ray_count(int(ps.call("rendering/global_illumination/sdfgi/probe_ray_count", 1)))
		rs.environment_set_sdfgi_frames_to_update_light(int(ps.call("rendering/global_illumination/sdfgi/frames_to_update_lights", 2)))
		rs.environment_glow_set_use_bicubic_upscale(int(ps.call("rendering/environment/glow/upscale_mode", 1)) > 0)
		if env and env.sky:
			env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	if lighter:
		_apply_lighter()
	# in the running game: smooth edges and sharp ground at a slant, unless the project
	# already chose its own
	if Engine.is_editor_hint() or not is_inside_tree():
		return
	var vp := get_viewport()
	if on:
		_viewport_before = {"msaa": vp.msaa_3d, "aa": vp.screen_space_aa, "aniso": vp.anisotropic_filtering_level}
		# SMAA, a pass over the finished picture: at first this was 4× MSAA, which draws
		# every edge four times over and, at 1440p in a forest, cost about as much as all
		# the trees' shadows
		if vp.msaa_3d == Viewport.MSAA_DISABLED and not vp.use_taa and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED:
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
		# (8×: the ground at a grazing angle looks the same as with 16×, which reads up to
		# twice as many texels for every ground layer of every pixel)
		# (8x at first: on the ground's rough textures, under grass, 4x is not told from it,
		# and at eye level nearly every ground pixel is at a slant and paid for all 8)
		vp.anisotropic_filtering_level = Viewport.ANISOTROPY_4X
	elif not _viewport_before.is_empty():
		vp.msaa_3d = _viewport_before.msaa
		vp.screen_space_aa = _viewport_before.aa
		vp.anisotropic_filtering_level = _viewport_before.aniso
		_viewport_before = {}


var motes: GPUParticles3D
var _motes_mat: StandardMaterial3D


## Glowing motes drifting round the camera (spores, embers, wisps).
func _set_motes(amount: float, color: Color, quality: int) -> void:
	if amount <= 0.01:
		if motes:
			motes.emitting = false
			motes.visible = false
		return
	if motes == null:
		motes = GPUParticles3D.new()
		motes.name = "Motes"
		motes.lifetime = 14.0
		motes.preprocess = 10.0
		motes.local_coords = false
		motes.visibility_aabb = AABB(Vector3(-45, -20, -45), Vector3(90, 50, 90))
		motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(34, 7, 34)
		pm.direction = Vector3(0.3, 1, 0.1)
		pm.spread = 80.0
		pm.initial_velocity_min = 0.05
		pm.initial_velocity_max = 0.35
		pm.gravity = Vector3(0.06, 0.03, 0.02)
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = 0.6
		pm.turbulence_noise_scale = 5.0
		pm.scale_min = 0.5
		pm.scale_max = 1.6
		var fade := Curve.new()
		fade.add_point(Vector2(0, 0))
		fade.add_point(Vector2(0.15, 1))
		fade.add_point(Vector2(0.8, 1))
		fade.add_point(Vector2(1, 0))
		var ct := CurveTexture.new()
		ct.curve = fade
		pm.scale_curve = ct
		motes.process_material = pm
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.07)
		_motes_mat = StandardMaterial3D.new()
		_motes_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_motes_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_motes_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_motes_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_motes_mat.billboard_keep_scale = true
		_motes_mat.disable_fog = true
		# a soft round dot
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 32
		gt.height = 32
		_motes_mat.albedo_texture = gt
		q.material = _motes_mat
		motes.draw_pass_1 = q
		add_child(motes)
	motes.visible = true
	motes.emitting = true
	motes.amount = maxi(int([500, 900, 1400, 2200][clampi(quality, 0, 3)] * clampf(amount, 0.05, 1.0)), 16)
	var e := 0.5 + 2.2 * _night_f
	_motes_mat.albedo_color = Color(color.r * e, color.g * e, color.b * e, 0.9)


func configure(map_size_m: float, mist_h: float) -> void:
	map_size = map_size_m
	mist_height = mist_h
	if mist_volume:
		mist_volume.size = Vector3(map_size * 2.2, 70.0, map_size * 2.2)
		mist_volume.position = Vector3(0, mist_height - 10.0, 0)


## s: dictionary with time_of_day, season, weather, mist, fog_distance, quality and, for the
## running game, day_length (minutes per day, 0 = still), weather_changes and weather_minutes.
func apply(s: Dictionary, instant: bool) -> void:
	settings = s.duplicate()
	if env == null:
		_build()
	var wi := clampi(int(s.get("weather", 0)), 0, WEATHER.size() - 1)
	_wt = WEATHER[wi].duplicate()
	if instant or _wv.is_empty():
		_wv = _wt.duplicate()
	_set_targets(instant)
	_flash_timer = randf_range(3.0, 9.0)
	if _wtimer <= 0.0:
		_wtimer = _next_weather_time()
	_apply_look()
	_refresh()


var _grade_key := 0
var _vignette: ColorRect


## The picture's look from the recipe: exposure, contrast, saturation, a colour grade (a
## curve for each of red, green and blue handed to the tone-mapping step), how the haze
## catches the sun, and darkened corners. With everything left as it comes, nothing of the
## picture changes.
func _apply_look() -> void:
	var s := settings
	var sh: Color = s.get("grade_shadows", Color(0.5, 0.5, 0.5))
	var hi: Color = s.get("grade_highlights", Color(0.5, 0.5, 0.5))
	var contrast: float = s.get("contrast", 1.0)
	var saturation: float = s.get("saturation", 1.0)
	var grey := Color(0.5, 0.5, 0.5)
	var graded := not (sh.is_equal_approx(grey) and hi.is_equal_approx(grey))
	env.tonemap_exposure = float(s.get("exposure", 1.0))
	env.fog_sun_scatter = float(s.get("fog_sun_scatter", 0.15))
	env.adjustment_enabled = graded or not is_equal_approx(contrast, 1.0) or not is_equal_approx(saturation, 1.0)
	env.adjustment_contrast = contrast
	env.adjustment_saturation = saturation
	var key := hash([sh, hi]) if graded else 0
	if key != _grade_key:
		_grade_key = key
		env.adjustment_color_correction = grade_curve(sh, hi) if graded else null
	var vig: float = s.get("vignette", 0.0)
	if vig > 0.001 and _vignette == null and not Engine.is_editor_hint() and DisplayServer.get_name() != "headless":
		var layer := CanvasLayer.new()
		layer.name = "Vignette"
		layer.layer = -1
		add_child(layer)
		_vignette = ColorRect.new()
		_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
		_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var vm := ShaderMaterial.new()
		vm.shader = load("res://addons/vista/shaders/vignette.gdshader")
		_vignette.material = vm
		layer.add_child(_vignette)
	if _vignette:
		(_vignette.material as ShaderMaterial).set_shader_parameter("strength", vig)
		_vignette.visible = vig > 0.001


## The colour grade as the 1D picture the environment's colour correction takes: black
## stays black and white stays white; the dark tones are pushed most a third of the way up
## and the bright ones two thirds of the way up, each towards its colour (mid grey: not at all).
static func grade_curve(shadows: Color, highlights: Color) -> GradientTexture1D:
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	var sh := Vector3(shadows.r - 0.5, shadows.g - 0.5, shadows.b - 0.5) * 0.8
	var hi := Vector3(highlights.r - 0.5, highlights.g - 0.5, highlights.b - 0.5) * 0.8
	for i in 17:
		var x := i / 16.0
		var ws := x * (1.0 - x) * (1.0 - x) * 6.75
		var wh := x * x * (1.0 - x) * 6.75
		offsets.append(x)
		colors.append(Color(clampf(x + sh.x * ws + hi.x * wh, 0.0, 1.0), clampf(x + sh.y * ws + hi.y * wh, 0.0, 1.0),
			clampf(x + sh.z * ws + hi.z * wh, 0.0, 1.0)))
	g.offsets = offsets
	g.colors = colors
	var tex := GradientTexture1D.new()
	tex.gradient = g
	tex.width = 256
	return tex


var _wt := []
var _wv := []
var _night_f := 0.0
var _moon_days := 0.0       # nights gone by since the game began (the moon moves on)
var _refresh_t := 0.0
var _wtimer := 0.0

signal weather_changed(index: int)
signal time_changed(hours: float)


func _set_targets(instant: bool) -> void:
	var season := int(settings.get("season", 0))
	_target.wet = _wt[4]
	_target.wind = _wt[5]
	_target.autumn = 1.0 if season == 1 else 0.0
	_target.winter = 1.0 if season == 2 else 0.0
	_target.spring = 1.0 if season == 3 else 0.0
	# still water freezes over in winter (about four minutes in the game), from its edges in
	_target.ice = 1.0 if season == 2 else 0.0
	var snowing := int(settings.get("weather", 0)) in SNOWING
	_target.snow = (1.0 if snowing else 0.85) if season == 2 else (0.6 if snowing else 0.0)
	_target.puddle = clampf(float(_wt[6]) * 1.3, 0.0, 1.0)
	if instant:
		_cur = _target.duplicate()
		_emit_look()


var _vol_base := 0.0
var _vol_alt := 1.0


## Sets the clock and the weather at once (used when loading a saved game).
func set_clock(time_of_day: float, weather: int, instant: bool = true) -> void:
	settings.time_of_day = fposmod(time_of_day, 24.0)
	var wi := clampi(weather, 0, WEATHER.size() - 1)
	if wi != int(settings.get("weather", -1)):
		settings.weather = wi
		_wt = WEATHER[wi].duplicate()
		_set_targets(instant)
		if instant:
			_wv = _wt.duplicate()
	_refresh()


## What the water shader needs to know about the light (see water.gdshader): the light
## on the land it mirrors, the haze between, and how strongly the sun draws bright lines
## on the bed. to_sun: the way to the sun in the landscape's own space. `mark` changes
## when any of it does.
func water_light(to_sun: Vector3, quality: int) -> Dictionary:
	var sun_c := sun.light_color * sun.light_energy * maxf(to_sun.y, 0.0)
	var light := Color(sun_c.r * 0.8 + 0.3, sun_c.g * 0.8 + 0.34, sun_c.b * 0.8 + 0.4)
	var caust := clampf(to_sun.y * 3.0, 0.0, 1.0) * clampf(sun.light_energy, 0.0, 1.0) * (1.0 - clampf(_cloud_cover, 0.0, 1.0) * 0.85)
	caust *= 1.0 - _night_f
	light = light.lerp(Color(light.r * 0.3, light.g * 0.3, light.b * 0.36), _night_f)
	var haze: Color = env.fog_light_color if env else Color(0.6, 0.68, 0.76)
	var haze_d: float = env.fog_density if env and env.fog_enabled else 0.0
	return {"reflect_light": light, "haze_color": haze, "haze_density": haze_d, "caustics": caust if quality >= 1 else 0.0,
		"land_reflect": 1.0 if quality >= 1 else 0.0,
		"mark": Vector3(light.r + light.g * 7.0 + light.b * 31.0 + haze.r * 3.0 + haze.b * 5.0, caust + haze_d * 500.0, quality)}


func night_amount() -> float:
	return _night_f


func rain_amount() -> float:
	return float(_wv[6]) if _wv.size() > 6 else 0.0


func _next_weather_time() -> float:
	return maxf(float(settings.get("weather_minutes", 6.0)), 0.5) * 60.0 * randf_range(0.6, 1.4)


func _refresh() -> void:
	var s := settings
	var w: Array = _wv
	var wi := int(s.get("weather", 0))
	var quality := int(s.get("quality", 2))
	# sun position from the time of day
	var t := float(s.get("time_of_day", 14.0))
	var day := clampf((t - 5.3) / 14.4, -0.2, 1.2)
	var elev_s := sin(day * PI)
	var night := elev_s < 0.02
	_night_f = clampf((0.06 - elev_s) / 0.16, 0.0, 1.0)
	var elev := deg_to_rad(62.0) * elev_s
	var az := deg_to_rad(lerpf(-100.0, 100.0, day))
	if night:
		elev = deg_to_rad(35.0)
		az = deg_to_rad(40.0)
	var to_sun := Vector3(sin(az) * cos(elev), sin(elev), cos(az) * cos(elev) * 0.6 + 0.4 * cos(elev)).normalized()
	sun.global_basis = Basis.looking_at(-to_sun, Vector3.UP if absf(to_sun.y) < 0.99 else Vector3.FORWARD)
	var low := 1.0 - smoothstep(0.0, 0.45, elev_s)
	var sun_col := Color(1.0, 0.97, 0.92).lerp(Color(1.0, 0.58, 0.32), low)
	_base_sun_energy = (0.5 + 0.7 * smoothstep(0.0, 0.35, elev_s)) * float(w[2]) * 1.6
	# the moon: where it is in its month decides how much of it shows and how bright the night is
	var phase := fposmod(float(s.get("moon_phase", 0.58)) + _moon_days / 29.5, 1.0)
	var moon_full := 0.5 - 0.5 * cos(phase * TAU)
	if night:
		sun_col = Color(0.55, 0.65, 0.9)
		_base_sun_energy = lerpf(0.14, 0.5, moon_full)
	var sun_tint: Color = s.get("sun_tint", Color.WHITE)
	sun_col = Color(sun_col.r * sun_tint.r, sun_col.g * sun_tint.g, sun_col.b * sun_tint.b)
	sun.light_color = sun_col
	sun.light_energy = _base_sun_energy

	var zen := Color(0.2, 0.4, 0.78).lerp(Color(0.26, 0.32, 0.55), low)
	var hor := Color(0.68, 0.78, 0.9).lerp(Color(0.96, 0.68, 0.45), low)
	var grey := float(w[1]) * 0.8 + float(w[0]) * 0.25
	zen = zen.lerp(Color(0.48, 0.5, 0.54), clampf(grey, 0.0, 1.0))
	hor = hor.lerp(Color(0.62, 0.63, 0.65), clampf(grey, 0.0, 1.0))
	if wi == 1:
		hor = hor.lerp(Color(0.82, 0.8, 0.72), 0.5)
	var bright := 1.0 - float(w[1]) * 0.45
	if night:
		zen = Color(0.02, 0.03, 0.07)
		hor = Color(0.06, 0.08, 0.13)
		bright = 1.0
	# the biome's own sky: tints over the day's colours, weaker under cloud, a trace at night
	var st: Color = s.get("sky_tint", Color.WHITE)
	var ht: Color = s.get("horizon_tint", Color.WHITE)
	var keep := clampf(1.0 - grey * 0.6, 0.0, 1.0) * (0.45 if night else 1.0)
	zen = zen.lerp(Color(zen.r * st.r, zen.g * st.g, zen.b * st.b) * (1.0 if not night else 2.2), keep)
	hor = hor.lerp(Color(hor.r * ht.r, hor.g * ht.g, hor.b * ht.b) * (1.0 if not night else 1.8), keep)
	sky_mat.set_shader_parameter("zenith", zen)
	sky_mat.set_shader_parameter("horizon", hor)
	sky_mat.set_shader_parameter("sky_body", int(s.get("sky_body", 0)))
	sky_mat.set_shader_parameter("body_color", s.get("sky_body_color", Color(0.85, 0.8, 0.95)))
	sky_mat.set_shader_parameter("aurora", float(s.get("aurora", 0.0)))
	sky_mat.set_shader_parameter("aurora_color", s.get("aurora_color", Color(0.3, 1.0, 0.6)))
	# What lies under the horizon lights everything from below: undersides of branches, the
	# shaded side of a cliff. That light is sunlight and skylight thrown back by the ground,
	# so it takes the ground's colour and strength: green and dim over grass, warm and
	# strong over sand, bright over snow.
	var ground_c := hor.darkened(0.55)
	if s.has("ground_albedo"):
		var ga: Color = s.ground_albedo
		ga = ga.lerp(Color(0.8, 0.82, 0.86), clampf(float(_target.snow), 0.0, 1.0) * 0.8)
		var sun_part := maxf(sin(elev), 0.0) * _base_sun_energy * 0.75
		var sl := sun_col.srgb_to_linear()
		var skyl := (zen.srgb_to_linear() + hor.srgb_to_linear()) * 0.5 * bright
		ground_c = Color(ga.r * (sl.r * sun_part + skyl.r), ga.g * (sl.g * sun_part + skyl.g), ga.b * (sl.b * sun_part + skyl.b)).linear_to_srgb()
	sky_mat.set_shader_parameter("ground", ground_c)
	var airless := bool(s.get("airless", false))
	sky_mat.set_shader_parameter("stars", 1.0 if airless else 0.0)
	_sky_moves = airless or _night_f > 0.01
	sky_mat.set_shader_parameter("cloud_cover", 0.0 if airless else w[0])
	sky_mat.set_shader_parameter("cloud_dark", w[1])
	sky_mat.set_shader_parameter("brightness", bright)
	sky_mat.set_shader_parameter("sun_disk", 0.0 if night else 1.0)
	sky_mat.set_shader_parameter("night", _night_f)
	sky_mat.set_shader_parameter("moon_phase", phase)
	sky_mat.set_shader_parameter("cirrus", 0.0 if airless else float(s.get("high_cloud", 0.5)) * (1.0 - float(w[0]) * 0.6))
	sky_mat.set_shader_parameter("cloud_detail", 1.0 if quality >= 1 else 0.0)
	sky_mat.set_shader_parameter("moon_dir", to_sun if night else Vector3(-to_sun.x, absf(to_sun.y) * 0.5 + 0.2, -to_sun.z))
	_cloud_cover = 0.0 if airless else float(w[0])
	clouds_changed.emit(_cloud_cover, _cloud_off)

	var fog_d := maxf(float(s.get("fog_distance", 900.0)), 50.0)
	if not _under:
		# (in clear weather a quarter thinner: at 100 m the haze was already a
		# tenth of the picture, a bright veil over the shade of woods seen across a meadow)
		env.fog_density = 1.0 / fog_d * float(w[3]) * (0.72 if float(w[3]) <= 1.01 else 1.0)
		var ft: Color = s.get("fog_tint", Color.WHITE)
		var fc := hor.lerp(Color(0.75, 0.78, 0.82), 0.3)
		var air: Color = AIR_TINT.get(int(s.get("weather", 0)), Color.WHITE)
		env.fog_light_color = Color(fc.r * ft.r * air.r, fc.g * ft.g * air.g, fc.b * ft.b * air.b)
	env.fog_light_energy = 0.85 if not night else 0.15
	var mist := float(s.get("mist", 0.0))
	env.fog_height = mist_height + 6.0
	if not _under:
		env.fog_height_density = mist * 0.035
	# moonlit nights stay readable: a cool ambient light mixed with the dark sky
	env.ambient_light_color = Color(0.36, 0.42, 0.6)
	env.ambient_light_sky_contribution = 1.0 - _night_f * 0.7
	env.ambient_light_energy = lerpf(1.0, 1.15, _night_f)
	if bool(s.get("airless", false)):
		# no sky to light the shadows: a little light bounced off the ground instead
		env.ambient_light_sky_contribution = 0.0
		env.ambient_light_color = Color(0.5, 0.5, 0.52)
		env.ambient_light_energy = 0.16
	var ultra := quality >= 3 and forward_plus
	# Ultra with fast lighting: everything of Ultra's but the two costliest lights
	var fast := ultra and bool(s.get("fast_light", false))
	env.ssao_enabled = quality >= 1 and forward_plus
	env.ssao_intensity = 1.4
	_ssr_base = quality >= 2 and forward_plus and not fast
	env.ssr_enabled = _ssr_base and ssr_wanted
	env.ssr_max_steps = 96 if ultra else 48
	# Ultra: light bounced off the land and the trees (and the sky's light shut out of
	# hollows and woods), in the distance by SDFGI and close up from the screen
	env.sdfgi_enabled = ultra and not fast
	if ultra and not fast:
		env.sdfgi_cascades = 5
		env.sdfgi_min_cell_size = 0.5
		env.sdfgi_use_occlusion = true
		env.sdfgi_read_sky_light = true
		env.sdfgi_bounce_feedback = 0.45
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
		# (0.8: under trees the light bounced off sunlit ground and leaves was
		# filling the shade)
		env.sdfgi_energy = 0.8
	env.ssil_enabled = ultra
	env.ssil_intensity = 0.9
	# High, and Ultra with fast lighting: Ultra's look without its bounced light. What
	# SDFGI does that the eye notices first is shut the sky's light out of woods and
	# hollows, so shade is properly dark; without it the sky lights every shadow alike and
	# they look washed out. Here the sky's light is turned down instead, and the shade in
	# corners and under leaves (SSAO) turned up, to land where Ultra's shadows do.
	var like_ultra := forward_plus and not env.sdfgi_enabled and (quality == 2 or fast)
	if like_ultra and not bool(s.get("airless", false)):
		env.ambient_light_energy *= SHADE_LIKE_ULTRA
		env.ssao_intensity = 2.2
		env.ssao_power = 1.8
	else:
		env.ssao_power = 1.5
	_set_ultra(ultra)
	# on Ultra the air always holds a little haze, so the sun throws shafts through trees
	# (High has Ultra's haze and sun shafts too)
	var vol := forward_plus and (ultra or quality == 2 or (quality >= 1 and (mist > 0.01 or (wi in [1, 3, 4, 5] or wi >= 7))))
	if not _under:
		env.volumetric_fog_enabled = vol
	_vol_base = 0.0025 * float(w[3]) * (0.5 + mist)
	if (ultra or quality == 2) and not (mist > 0.01 or (wi in [1, 3, 4, 5] or wi >= 7)):
		# clear weather on Ultra: only enough haze to carry the sun's shafts
		_vol_base *= 0.14
	env.volumetric_fog_density = _vol_base * _vol_alt
	# (0.5, 0.65 before: towards a low sun the haze lit up as a white veil)
	env.volumetric_fog_anisotropy = 0.5
	env.volumetric_fog_length = [96.0, 96.0, 160.0, 300.0][clampi(quality, 0, 3)]
	# (0.2, 0.6 before: bounced light poured into the haze laid a bright veil over
	# the shade of a wood)
	env.volumetric_fog_gi_inject = 0.2 if ultra and not fast else 0.0
	var vt: Color = s.get("fog_tint", Color.WHITE)
	env.volumetric_fog_albedo = Color(0.92 * vt.r, 0.93 * vt.g, 0.95 * vt.b)
	# glowing things bloom more in an invented biome's dusk
	env.glow_intensity = 0.25 + 0.2 * clampf(float(s.get("glow", 1.0)) - 1.0, 0.0, 2.0) * _night_f
	_set_motes(float(s.get("motes", 0.0)), s.get("glow_color", Color(0.3, 1.0, 0.85)), quality)
	env.volumetric_fog_sky_affect = 0.0
	if mist_mat:
		mist_mat.density = mist * 0.05
		mist_volume.visible = vol and mist > 0.01

	# (past this the ground's own hill shadows take over: see far_shadow in the terrain)
	# (Ultra: 300 m at first. The same atlas over less ground: the shadows close by are a
	# little sharper, and a third less is drawn into them.)
	sun.directional_shadow_max_distance = [90.0, 160.0, 150.0, 115.0][clampi(quality, 0, 3)] * clampf(float(s.get("shadow_scale", 1.0)), 0.4, 1.0)
	# Low: the sun's shadows in two steps instead of four. They reach 90 m there, which two
	# cover well, and everything that throws a shadow is drawn half as often.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if quality <= 0 or fast else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	# (two steps over 150 m: the near one kept short, so shadows by the player stay sharp)
	sun.directional_shadow_split_1 = 0.18 if fast else 0.1
	# the sun is a disc, not a point: on Ultra shadows soften with distance from what casts them
	sun.light_angular_distance = 0.5 if ultra or quality == 2 else 0.0
	# Where one split of the shadow map hands over to the next, both are read and mixed,
	# which costs every lit pixel in that band twice. With the soft edges above the
	# hand-over does not show, so those qualities go without (0.6 ms on an RTX 3080 Ti at
	# 1440p on Ultra).
	sun.directional_shadow_blend_splits = sun.light_angular_distance <= 0.0
	# (the debug overlay can hold them off, to measure what they cost)
	sun.shadow_enabled = (not night or quality >= 2) and not sun.has_meta("vista_shadows_held_off")
	rain.amount = [2500, 5000, 8000, 12000][clampi(quality, 0, 3)]
	rain.amount_ratio = clampf(float(w[6]), 0.01, 1.0)
	rain.emitting = float(w[6]) > 0.02
	snowfall.amount = [2000, 3500, 6000, 9000][clampi(quality, 0, 3)]
	snowfall.amount_ratio = clampf(float(w[7]), 0.01, 1.0)
	snowfall.emitting = float(w[7]) > 0.02
	# effects the debug overlay is holding off while it measures what they cost (this runs
	# every few frames in the game and would otherwise switch them straight back on)
	for prop in env.get_meta("vista_held_off", []):
		env.set(prop, false)


## In the running game: the clock moves and the weather changes by itself (if switched on).
func _run_clock(delta: float) -> void:
	var dirty := false
	var day_len := float(settings.get("day_length", 0.0))
	if day_len > 0.0:
		var was := float(settings.get("time_of_day", 12.0))
		settings.time_of_day = fposmod(was + delta * 24.0 / (day_len * 60.0), 24.0)
		if was < 12.0 and float(settings.time_of_day) >= 12.0:
			_moon_days += 1.0      # (at noon, when nobody is looking at the moon)
		dirty = true
	if bool(settings.get("weather_changes", false)):
		_wtimer -= delta
		if _wtimer <= 0.0:
			_wtimer = _next_weather_time()
			var wi := int(settings.get("weather", 0))
			var winter := int(settings.get("season", 0)) == 2
			var options: Array = [[1, 6, 6], [0, 6], [6, 0, 5 if winter else 3], [2, 4], [3], [2], [0, 0, 2],
				[1, 2], [3, 2], [4, 3], [5, 11], [5, 2], [1, 2], [7, 2]][clampi(wi, 0, WEATHER.size() - 1)]
			var next: int = options[randi() % options.size()]
			settings.weather = next
			_wt = WEATHER[next].duplicate()
			_set_targets(false)
			weather_changed.emit(next)
	# blend the weather over about half a minute
	if _wv.size() == _wt.size():
		for i in _wv.size():
			var step := delta / 30.0 * (1.0 if i != 3 else 3.0)
			if not is_equal_approx(_wv[i], _wt[i]):
				_wv[i] = move_toward(_wv[i], _wt[i], step)
				dirty = true
	_refresh_t -= delta
	_ticked = false
	if dirty and _refresh_t <= 0.0:
		_refresh_t = 0.25
		_ticked = true
		_refresh()
		if day_len > 0.0:
			time_changed.emit(settings.time_of_day)


func _emit_look() -> void:
	look_changed.emit(_cur.wet, _cur.snow, _cur.autumn, _cur.winter, _cur.wind)


## Under a roof of rock (inside a tunnel): no rain or snow falls round the camera there.
var sheltered := false
func set_sheltered(on: bool) -> void:
	if on == sheltered:
		return
	sheltered = on
	if rain:
		rain.visible = not on
	if snowfall:
		snowfall.visible = not on


func _process(delta: float) -> void:
	if env == null:
		return
	if not Engine.is_editor_hint():
		_run_clock(delta)
	# volumetric fog is for valleys and sun shafts near the ground; high up it only draws streaks
	var cam_a: Camera3D = camera_provider.call() if camera_provider.is_valid() else null
	if cam_a:
		var alt := 1.0 - smoothstep(110.0, 320.0, cam_a.global_position.y - mist_height)
		if absf(alt - _vol_alt) > 0.02:
			_vol_alt = alt
			if not _under:
				env.volumetric_fog_density = _vol_base * _vol_alt
	var changed := false
	for k in _cur:
		var rate := 0.12
		if GROUND_RATES.has(k):
			rate = float(GROUND_RATES[k][0 if _target[k] > _cur[k] else 1]) * (15.0 if Engine.is_editor_hint() else 1.0)
		var v: float = move_toward(_cur[k], _target[k], rate * delta)
		if not is_equal_approx(v, _cur[k]):
			_cur[k] = v
			changed = true
	if changed:
		_emit_look()

	var cam: Camera3D = camera_provider.call() if camera_provider.is_valid() else null
	if cam:
		var cp := cam.global_position
		if rain.emitting:
			rain.global_position = cp + Vector3(0, 14, 0)
		if snowfall.emitting:
			snowfall.global_position = cp + Vector3(0, 10, 0)
		if motes and motes.emitting:
			motes.global_position = cp + Vector3(0, 2.5, 0)

	# slowly drifting clouds (only when the game runs, to keep the editor quiet)
	if not Engine.is_editor_hint():
		if _sky_moves:
			_sky_time += delta
			sky_mat.set_shader_parameter("sky_time", _sky_time)
		_cloud_t += delta
		# (with the clock running the clouds wait for its step, a quarter of a second at
		# most, so the sky changes in one frame and not in two)
		if _cloud_t > 0.5 and (_ticked or _cloud_t > 0.8 or float(settings.get("day_length", 0.0)) <= 0.0):
			_cloud_off += Vector2(0.0012, 0.0006) * _cloud_t * _cur.wind
			sky_mat.set_shader_parameter("cloud_offset", _cloud_off)
			clouds_changed.emit(_cloud_cover, _cloud_off)
			_cloud_t = 0.0

	if LIGHTNING.has(int(settings.get("weather", 0))):
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			_flash = 1.0
			lightning.emit()
			var gap: Vector2 = LIGHTNING[int(settings.get("weather", 0))]
			_flash_timer = randf_range(gap.x, gap.y)
		if _flash > 0.0:
			_flash = maxf(_flash - delta * 3.5, 0.0)
			var f := _flash * (0.6 + 0.4 * sin(_flash * 40.0))
			sky_mat.set_shader_parameter("flash", f * 0.6)
			sun.light_energy = _base_sun_energy + f * 2.5
		elif sun.light_energy != _base_sun_energy:
			sun.light_energy = _base_sun_energy
			sky_mat.set_shader_parameter("flash", 0.0)


var _under := false
var _saved := {}
## Murky fog while the camera is below a water surface.
func set_underwater(on: bool, water_color: Color) -> void:
	if env == null or on == _under:
		return
	_under = on
	if on:
		_saved = {"density": env.fog_density, "color": env.fog_light_color, "height": env.fog_height_density,
			"vol": env.volumetric_fog_enabled, "aerial": env.fog_aerial_perspective, "sky": env.fog_sky_affect}
		env.fog_density = 0.09
		env.fog_light_color = water_color.lightened(0.15)
		env.fog_height_density = 0.0
		env.fog_aerial_perspective = 0.0
		env.fog_sky_affect = 1.0
		env.volumetric_fog_enabled = false
	elif not _saved.is_empty():
		env.fog_density = _saved.density
		env.fog_light_color = _saved.color
		env.fog_height_density = _saved.height
		env.volumetric_fog_enabled = _saved.vol
		env.fog_aerial_perspective = _saved.aerial
		env.fog_sky_affect = _saved.sky
		# What was put by on the way down may be out of date (the weather or the hour changed
		# meanwhile, or the camera began under water before the sky was first set up, which
		# left thick murk in the air for good): the air is worked out afresh.
		if not settings.is_empty():
			_refresh()

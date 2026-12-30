@tool
class_name VistaRecipe
extends Resource
## Everything needed to rebuild a landscape exactly. A scene stores only this.

enum Zone { MEADOW, WOODLAND, SCRUB, BARE_ROCK, SAND, WETLAND, ALPINE, DESERT }
const ZONE_NAMES := ["Meadow", "Woodland", "Scrub", "Bare rock", "Sand", "Wetland", "Alpine", "Desert"]

# ---------------------------------------------------------------- World
@export var preset: String = "temperate_forest"
@export var seed: int = 1234
## Map width and depth in metres (512, 1024, 2048 or 4096).
@export var map_size: float = 512.0
## 0 = Standard (513 height samples per side), 1 = High (1025 per side).
@export var detail: int = 0
## Where this map sits in a shared world, in metres. Neighbouring maps share one noise field.
@export var world_offset: Vector2 = Vector2.ZERO
## Sides joined to a neighbouring map: 1 north (-z), 2 south (+z), 4 east (+x), 8 west (-x).
@export var seam_sides: int = 0
## How far the map's own ground cover, trees and plants carry on past its edge before
## thinning out into open country, so the edge is not a line: 0 stops them at the edge,
## 1 is as designed, 2 twice as far. The map itself (what you edit, walk on and bake
## collision for) stays the same square. Needs the landscape's "show surroundings".
@export_range(0.0, 2.0, 0.05) var edge_blend: float = 1.0
## How thickly the open country past the map's edge is wooded, out to a few hundred metres:
## woods in broad patches like the map's own trees, and its boulders. 0: none (bare land).
@export_range(0.0, 2.0, 0.05) var edge_cover: float = 1.0
## Hills on the horizon, far past the edge: 1 gives hills in keeping with the map's own
## relief (mountains around an alpine map, low downs around a plain), 0 none. A sea around
## the map stays a sea.
@export_range(0.0, 2.0, 0.05) var horizon_hills: float = 1.0
## A natural barrier just past the map's edge walls: a thick belt of the map's own bushes,
## trees and boulders, so the player meets a thicket where the wall stops them. 0: none.
@export_range(0.0, 2.0, 0.05) var edge_thicket: float = 1.0

# ---------------------------------------------------------------- Land (rebuilds the base heights)
@export var base_height: float = 40.0
@export var relief: float = 60.0
@export var feature_size: float = 260.0
@export var roughness: float = 0.5
@export var ridges: float = 0.2
@export var warp: float = 0.4
@export var valley_depth: float = 0.0
@export var valley_width: float = 160.0
@export var basin_depth: float = 0.0
@export var coast_amount: float = 0.0
@export var mesa_steps: int = 0
@export var mesa_height: float = 0.0
@export var erosion: float = 0.6
## 0 = Fast, 1 = Balanced, 2 = Fine.
@export var erosion_quality: int = 1
@export var fine_detail: float = 1.0
## Islands: 0 none, otherwise how strongly land falls into the sea away from the island centres.
@export var island_amount: float = 0.0
@export var island_count: int = 1
## A volcano near the middle: cone height and crater depth in metres.
@export var volcano_height: float = 0.0
@export var crater_depth: float = 0.0
## A steep-walled canyon along the main river line: depth and width in metres.
@export var canyon_depth: float = 0.0
@export var canyon_width: float = 120.0
## Landforms from stories: a field of craters (0 none to 1) of about this size in metres,
## and stone spires (0 none to 1) up to this tall.
@export var crater_amount: float = 0.0
@export var crater_size: float = 60.0
@export var spire_amount: float = 0.0
@export var spire_height: float = 45.0
## Rocks and islets that hang in the air (0 none to 1).
@export var floating_rocks: float = 0.0
## Imported height map (compressed float32 metres), blended with the generated land.
@export var import_data: PackedByteArray = PackedByteArray()
@export var import_res: int = 0
## 0 keeps the generated land, 1 uses only the imported height map.
@export var import_strength: float = 1.0
@export var import_erode: bool = true
## Run erosion on the graphics card when one is available (much faster).
@export var gpu_erosion: bool = true

# ---------------------------------------------------------------- Water
## Height of lakes and sea in metres. Below -999 means no standing water.
@export var water_level: float = -1000.0
## When above 0, the water level is chosen so this share of the map is under water.
@export var water_fill: float = 0.0
@export var auto_river: bool = true
@export var river_dry: bool = false
@export var river_width: float = 9.0
@export var river_depth: float = 2.2
@export var river_meander: float = 0.5
@export var water_color: Color = Color(0.09, 0.2, 0.18)
@export var water_clarity: float = 3.5
@export var rivers: Array[PackedVector2Array] = []
## Ponds and lakes at their own heights: x, z and the water level (from the Pond tool).
@export var ponds: Array[Vector3] = []
## Waterfalls and white water where rivers drop steeply.
@export var waterfalls: bool = true
## Waves breaking along lake and sea shores (0 to 1).
@export var shore_waves: float = 0.5

# ---------------------------------------------------------------- Zones
@export var tree_line: float = 1000.0
## Slopes steeper than this (degrees) show bare rock.
@export var rock_slope: float = 28.0
@export var snow_line: float = 1000.0
@export var forest_cover: float = 0.55
@export var moisture: float = 0.5
@export var zone_paint: PackedByteArray = PackedByteArray()
@export var zone_paint_res: int = 0

# ---------------------------------------------------------------- Painted surface (live)
## Colour and wetness painted on the ground (compressed RGBA: colour, wetness), and holes
## cut through it for cave mouths and tunnels (compressed bytes), at the zone map's size.
@export var surface_paint: PackedByteArray = PackedByteArray()
@export var surface_res: int = 0
@export var holes: PackedByteArray = PackedByteArray()
@export var holes_res: int = 0

# ---------------------------------------------------------------- Edges
## Looks: 0, 1, 2 (see VistaEdgeLooks). Widths in metres.
@export var shore_look: int = 0
@export var shore_width: float = 3.0
@export var base_look: int = 0
@export var litter_radius: float = 3.0
@export var cliff_look: int = 0
@export var cliff_spread: float = 8.0
@export var forest_edge_look: int = 0
@export var forest_edge_width: float = 14.0
@export var path_look: int = 0
@export var path_width: float = 2.4
@export var paths: Array[PackedVector2Array] = []
## Roads: 0 Asphalt, 1 Cobblestone, 2 Dirt track. Bridges: 0 Timber, 1 Stone.
@export var roads: Array[PackedVector2Array] = []
@export var road_look: int = 0
@export var road_width: float = 6.0
@export var bridge_look: int = 0
## Walls, fences, hedges and power lines: each {"type": int, "points": PackedVector2Array}.
## Types: 0 stone wall, 1 timber fence, 2 hedge, 3 power line.
@export var features: Array = []
## Named places (points of interest): each {"name": String, "pos": Vector2 (x, z), "icon": int}.
## Icons: 0 pin, 1 start, 2 camp, 3 cave, 4 tower, 5 treasure, 6 town, 7 danger.
## A place with the Start icon is where the player begins; give it "look": Vector2 (x, z)
## for the point of the map the player faces there.
@export var places: Array = []

# ---------------------------------------------------------------- Details
@export var tree_density: float = 1.0
@export var shrub_density: float = 1.0
@export var rock_density: float = 1.0
## Landmarks of bare rock: arches, leaning slabs with shelter under them, and tors of
## stacked stones, a few to a map; and caves that go into a hillside (one from 0.75 up
## where a hillside suits, up to three on a large map: see VistaTunnels). 0: none.
@export_range(0.0, 2.5, 0.01) var rock_formations: float = 1.0
@export var grass_density: float = 1.0
@export var grass_height: float = 0.5
## Ferns, flowers, mushrooms, berries and stones among the grass (0 none, 1 natural).
@export var plant_density: float = 1.0
@export var conifer_share: float = 0.5
## Share of trees that are palms (tropical landscapes).
@export var palm_share: float = 0.0
## Which built-in trees grow (names from VistaTrees, such as "oak", "birch", "maple",
## "spruce", "kapok"). Empty: the preset's own mix.
@export var tree_kinds: PackedStringArray = PackedStringArray()
## Rock faces set into steep slopes and cliffs.
@export var cliff_density: float = 1.0
## Flat billboards for far-away trees (fuller distant forests, cheaper to draw).
@export var tree_billboards: bool = true
## Your own zones: ground, grass and plant rules you define (VistaZone resources).
@export var custom_zones: Array[VistaZone] = []
@export var ground_textures: Array[Texture2D] = []
@export var ground_normals: Array[Texture2D] = []
@export var tree_meshes: Array[Resource] = []
@export var shrub_mesh: Resource
@export var rock_mesh: Resource

# ---------------------------------------------------------------- Props
## Each entry: {"scene": String path or "builtin:name", "xform": Transform3D}
@export var props: Array = []

@export_group("Play area")
## A level laid over the map: the part of it that is played, as a mask of cells (one byte
## a cell, 255 inside, compressed; `play_area_res` cells a side, the first row along the
## north edge). Empty: the whole map is played. See VistaPlayArea, and the landscape's
## set_play_area() to make one from a picture.
@export var play_area: PackedByteArray = PackedByteArray()
@export var play_area_res: int = 0
## Grass, small plants, bushes, rocks and deadwood carry on this far past the play area's
## edge, so that the line the player is stopped at is not where the ground goes bare.
@export_range(0.0, 400.0, 1.0, "suffix:m") var play_area_margin: float = 60.0
## Trees carry on this far past the play area's edge (they are what is seen from inside).
@export_range(0.0, 4000.0, 10.0, "suffix:m") var play_area_trees: float = 600.0
## Walls along the play area's edge keep the player inside it (with the landscape's
## collision in the game). Off: the area only limits what grows.
@export var play_area_walls: bool = true
@export_group("")

# ---------------------------------------------------------------- Sculpting (compressed float32 deltas)
@export var sculpt_data: PackedByteArray = PackedByteArray()
@export var sculpt_res: int = 0

# ---------------------------------------------------------------- Review (live, never rebuilds)
@export var time_of_day: float = 14.5
## 0 Summer, 1 Autumn, 2 Winter
@export var season: int = 0
## 0 Clear, 1 Hazy, 2 Overcast, 3 Rain, 4 Storm, 5 Snowfall, 6 Fair (scattered cloud), 7 Mist,
## 8 Drizzle, 9 Heavy storm, 10 Blizzard, 11 Heavy snow, 12 Dust storm, 13 Toxic fog
@export var weather: int = 0
@export var mist: float = 0.0
@export var fog_distance: float = 900.0
## Cloud shadows drifting over the land (0 to 1).
@export var cloud_shadows: float = 0.6
## Colour multipliers for the ground and the grass (white = unchanged).
@export var ground_tint: Color = Color.WHITE
@export var grass_tint: Color = Color.WHITE
# ---------------------------------------------------------------- Biome (live): colours and
# lights that make a land no map on Earth shows. Everything at its default = Earth.
## A name of your own for this biome (the loading screen and the minimap use it).
@export var biome_name: String = ""
## Turns the colour of everything green: grass, leaves, small plants (-0.5 to 0.5 of the
## colour wheel; 0.33 is blue-violet, -0.3 is red).
@export var foliage_hue: float = 0.0
@export var foliage_saturation: float = 1.0
@export var foliage_tint: Color = Color.WHITE
@export var bark_tint: Color = Color.WHITE
@export var rock_tint: Color = Color.WHITE
## How strong the ground's own colours are (0 grey, 1 as painted).
@export var ground_saturation: float = 1.0
## A colour for each kind of ground: grass floor, forest floor, rock, earth, sand, gravel,
## snow, dry soil. Empty: as painted.
@export var ground_colors: PackedColorArray = PackedColorArray()
## The sky overhead and at the horizon, sunlight and fog (white = Earth's own).
@export var sky_tint: Color = Color.WHITE
@export var horizon_tint: Color = Color.WHITE
@export var sun_tint: Color = Color.WHITE
@export var fog_tint: Color = Color.WHITE
## How strongly glowing plants, trees and crystals glow (they glow most after dark).
@export var glow: float = 1.0
## Grass whose tips glow after dark (0 none), and the colour of that glow and of the motes.
@export var grass_glow: float = 0.0
@export var glow_color: Color = Color(0.3, 1.0, 0.85)
## Glowing motes (spores, embers, will-o'-the-wisps) drifting in the air (0 none to 1).
@export var motes: float = 0.0
## Something in the sky: 0 nothing, 1 a great moon, 2 a ringed planet, 3 two moons.
@export var sky_body: int = 0
@export var sky_body_color: Color = Color(0.85, 0.8, 0.95)
## Curtains of light in the night sky (0 none to 1).
@export var aurora: float = 0.0
@export var aurora_color: Color = Color(0.3, 1.0, 0.6)
## No air: no clouds, no weather, no blue of day; stars show round the clock.
@export var airless: bool = false
## The moon's phase on the first night: 0 new, 0.25 first quarter, 0.5 full, 0.75 last
## quarter. With the day running (day_length) it moves on a little every night; dark
## nights round the new moon, bright ones round the full.
@export_range(0.0, 1.0, 0.01) var moon_phase: float = 0.58
## Thin high cloud combed across the sky, above the weather's own clouds (0 none to 1).
@export_range(0.0, 1.0, 0.01) var high_cloud: float = 0.5

@export_group("Look")
## The picture's colour grade: a push of the dark tones and of the bright tones towards a
## colour (mid grey = none), done in the tone-mapping step, so it costs nothing.
@export var grade_shadows: Color = Color(0.5, 0.5, 0.5)
@export var grade_highlights: Color = Color(0.5, 0.5, 0.5)
## How bright the picture is exposed (1 = as the light is).
@export_range(0.25, 4.0, 0.01) var exposure: float = 1.0
@export_range(0.5, 1.5, 0.01) var contrast: float = 1.0
@export_range(0.0, 2.0, 0.01) var saturation: float = 1.0
## How strongly the haze lights up towards the sun (0 none to 1).
@export_range(0.0, 1.0, 0.01) var fog_sun_scatter: float = 0.15
## Darkened corners, in the game only (0 none to 0.6).
@export_range(0.0, 0.6, 0.01) var vignette: float = 0.0
@export_group("")

## In the game, minutes for one full day (0 = the clock stands still).
@export var day_length: float = 0.0
## In the game, the weather changes by itself every few minutes.
@export var weather_changes: bool = false
@export var weather_minutes: float = 6.0
## The sounds you attached to the parts of the landscape (the Vista Sounds panel): part id
## -> AudioStream, and part id -> loudness (1 = as recorded). Vista has no sounds of its
## own. Ids are listed in VistaAmbience.SLOTS, plus "place:<name>", "zone:<name>" and
## "prop:<scene>" for what you added yourself.
@export var sounds: Dictionary = {}
@export var sound_levels: Dictionary = {}
## Deadwood: stumps, dead standing trees, fallen branches and driftwood (0 none to 2 a lot).
@export var deadwood: float = 1.0
## Layered rock: 0 none, 0.5 beds showing on cliff faces, 1 strongly banded (desert mesas).
@export var rock_beds: float = 0.5
## Wind ripples in sand: 0 none to 1 strong.
@export var sand_ripples: float = 0.6
## Overall sound volume (0 = silent) and amount of birds, butterflies and fish (0 = none).
@export var sound_volume: float = 0.8
@export var wildlife: float = 1.0
## 0 Low, 1 Medium, 2 High, 3 Auto (picked for this computer), 4 Ultra (everything the
## renderer has: bounced light, light shafts, soft sun shadows, depth in the ground, the
## furthest draw distances; for strong graphics cards)
@export var quality: int = 3
const QUALITY_AUTO := 3
const QUALITY_ULTRA := 4
## Ultra's draw distances, grass, trees and soft shadows, with the lighting that costs
## most left out: no SDFGI and no screen reflections, and the sun's shadows in two steps.
const QUALITY_ULTRA_FAST := 5

const STAGE_BASE := ["preset", "seed", "map_size", "detail", "base_height", "relief", "feature_size",
	"roughness", "ridges", "warp", "valley_depth", "valley_width", "basin_depth", "coast_amount",
	"mesa_steps", "mesa_height", "erosion", "erosion_quality", "fine_detail", "world_offset", "seam_sides",
	"island_amount", "island_count", "volcano_height", "crater_depth", "canyon_depth", "canyon_width",
	"import_data", "import_res", "import_strength", "import_erode", "gpu_erosion",
	"crater_amount", "crater_size", "spire_amount", "spire_height"]
const STAGE_LIVE := ["time_of_day", "season", "weather", "mist", "fog_distance", "water_color",
	"water_clarity", "grass_height", "quality", "road_look", "bridge_look", "shore_waves", "cloud_shadows",
	"ground_tint", "grass_tint", "day_length", "weather_changes", "weather_minutes", "sound_volume", "sounds", "sound_levels", "wildlife",
	"tree_billboards", "places", "biome_name", "foliage_hue", "foliage_saturation", "foliage_tint", "bark_tint",
	"rock_tint", "ground_saturation", "ground_colors", "sky_tint", "horizon_tint", "sun_tint", "fog_tint", "glow", "grass_glow",
	"glow_color", "motes", "sky_body", "sky_body_color", "aurora", "aurora_color", "airless", "rock_beds", "sand_ripples",
	"moon_phase", "high_cloud", "grade_shadows", "grade_highlights", "exposure", "contrast", "saturation", "fog_sun_scatter",
	"vignette"]

## Settings that only move the details standing on the ground. A rebuild after one of these
## keeps the land, the water and the zones as they are (see VistaLandscape.reuse_ground).
const STAGE_DETAILS := ["edge_blend", "edge_cover", "horizon_hills", "edge_thicket", "tree_density", "conifer_share", "palm_share", "tree_kinds", "shrub_density", "rock_density", "rock_formations",
	"cliff_density", "holes", "holes_res", "floating_rocks", "surface_paint", "surface_res", "base_look", "litter_radius",
	"grass_density", "plant_density", "ground_textures", "ground_normals", "tree_meshes", "shrub_mesh", "rock_mesh", "props",
	"sculpt_data", "sculpt_res", "waterfalls", "deadwood", "play_area", "play_area_res", "play_area_margin", "play_area_trees",
	"play_area_walls"]

## The biome's look, as one list (copied between landscapes, mixed and saved together).
const BIOME_LOOK := ["foliage_hue", "foliage_saturation", "foliage_tint", "bark_tint", "rock_tint", "ground_saturation", "ground_colors",
	"sky_tint", "horizon_tint", "sun_tint", "fog_tint", "glow", "grass_glow", "glow_color", "motes", "sky_body",
	"sky_body_color", "aurora", "aurora_color", "airless", "ground_tint", "grass_tint", "water_color", "water_clarity"]


## The biome's sky and light, for the atmosphere.
func sky_look() -> Dictionary:
	return {"sky_tint": sky_tint, "horizon_tint": horizon_tint, "sun_tint": sun_tint, "fog_tint": fog_tint,
		"glow": glow, "glow_color": glow_color, "motes": motes, "sky_body": sky_body,
		"sky_body_color": sky_body_color, "aurora": aurora, "aurora_color": aurora_color, "airless": airless,
		"moon_phase": moon_phase, "high_cloud": high_cloud, "grade_shadows": grade_shadows, "grade_highlights": grade_highlights,
		"exposure": exposure, "contrast": contrast, "saturation": saturation, "fog_sun_scatter": fog_sun_scatter, "vignette": vignette}


static func stage_of(prop: String) -> int:
	if prop in STAGE_BASE:
		return 0
	if prop in STAGE_LIVE:
		return 2
	return 1


func height_res() -> int:
	return res_for(map_size, detail)


## Heights a side for a map of this size and detail (a 128 m map: 0.5 m between heights,
## as a 256 m map has; finer only on high detail).
static func res_for(size: float, detail_level: int) -> int:
	if size <= 128.0:
		return 513 if detail_level == 1 else 257
	return 1025 if detail_level == 1 or size > 2048.0 else 513


## On maps smaller than 512 m the land shrinks with the map, so a small map is a miniature
## of the landscape rather than a corner of it: its widths and heights (in metres) by the
## same share, so its slopes are as steep as on a 512 m map (a 128 m alpine valley is a
## quarter as wide and as tall), and the tree and snow lines with the heights above the
## land's base. Rivers, paths, trees and grass keep their own sizes. From 512 m up nothing
## changes.
const SMALL_WIDE := ["feature_size", "valley_width", "canyon_width"]
const SMALL_TALL := ["relief", "valley_depth", "basin_depth", "mesa_height", "volcano_height", "crater_depth", "canyon_depth"]
const SMALL_LINES := ["tree_line", "snow_line"]


static func scale_small(d: Dictionary) -> void:
	var size: float = float(d.get("map_size", 512.0))
	if size >= 512.0:
		return
	var hs := maxf(size / 512.0, 0.25)
	for k in SMALL_WIDE:
		if d.has(k):
			d[k] = float(d[k]) * hs
	for k in SMALL_TALL:
		if d.has(k):
			d[k] = float(d[k]) * hs
	var base: float = float(d.get("base_height", 0.0))
	for k in SMALL_LINES:
		# (a line at 1000 m or more means "none": left as it is)
		if d.has(k) and float(d[k]) < 1000.0:
			d[k] = base + (float(d[k]) - base) * hs


## Size of the blocks the map is drawn in (bigger maps use bigger blocks).
static func chunk_size_for(size: float) -> float:
	return maxf(128.0, size / 16.0)


func spacing() -> float:
	return map_size / float(height_res() - 1)


## A plain dictionary copy that worker threads can read safely.
func snapshot() -> Dictionary:
	var d := {}
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_STORAGE and p.name != "script" and p.name != "resource_path":
			var v = get(p.name)
			if v is Array or v is Dictionary:
				v = v.duplicate(true)
			elif v is PackedByteArray:
				v = v.duplicate()
			d[p.name] = v
	var zl := []
	for z in custom_zones:
		zl.append(z.to_data() if z else {})
	d["custom_zones"] = zl
	scale_small(d)
	return d

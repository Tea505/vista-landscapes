@tool
class_name VistaBiomes
extends RefCounted
## Ways to make a biome that no map on Earth shows:
##   invent()      a whole new biome from a number: one rule set for its plant colour, its
##                 sky, its ground, what grows, what glows and what hangs in its sky
##   mix()         a blend of two landscapes (ready-made or your own)
##   from_image()  the colours of a picture (a painting, a film still, concept art)
## Each returns plain recipe values; nothing here touches a scene.

## Earth's own sky at noon (what a white sky tint leaves unchanged).
const EARTH_ZENITH := Color(0.2, 0.4, 0.78)
const EARTH_HORIZON := Color(0.68, 0.78, 0.9)
## The green the painted leaves and grass average to (hue as a share of the wheel).
const LEAF_HUE := 0.27

const LANDS := ["temperate_forest", "lake_basin", "coast", "desert_mesa", "island_chain", "canyon", "tundra", "swamp",
	"alpine_valley", "tropical"]
const LAND_NOUNS := {
	"temperate_forest": ["Wold", "Weald", "Hollows", "Reach"], "lake_basin": ["Mere", "Basin", "Tarn", "Deeps"],
	"coast": ["Shore", "Strand", "Coast", "Bight"], "desert_mesa": ["Mesas", "Barrens", "Tablelands", "Waste"],
	"island_chain": ["Isles", "Shoals", "Skerries", "Atolls"], "canyon": ["Gorge", "Rift", "Chasm", "Scar"],
	"tundra": ["Steppe", "Flats", "Barrens", "Fells"], "swamp": ["Fen", "Mire", "Marsh", "Bog"],
	"alpine_valley": ["Vale", "Heights", "Spires", "Pass"], "tropical": ["Atoll", "Jungle", "Cays", "Lagoon"],
}
const NAME_A := ["Vel", "Ash", "Myr", "Quel", "Thorn", "Ember", "Glim", "Lum", "Nyx", "Sable", "Opal", "Zeph", "Ith", "Mor",
	"Ael", "Cinder", "Wyr", "Sol", "Vesper", "Iri", "Umbr", "Hal", "Oss", "Tyr", "Fen", "Kael", "Azur", "Ver"]
const NAME_B := ["oth", "ara", "wyn", "is", "eth", "une", "ora", "ith", "ael", "enn", "or", "ia", "ane", "ys", "ume", "ar"]
const ADJECTIVES := ["Glass", "Silent", "Weeping", "Gilded", "Hollow", "Pale", "Singing", "Drowned", "Burning", "Sleeping",
	"Violet", "Amber", "Shivering", "Lantern", "Starlit", "Iron", "Moth", "Salt", "Thousand-Eyed", "Upside-Down"]


## A colour as a multiplier of Earth's own (what the sky and fog settings hold).
static func as_tint(wanted: Color, earth: Color) -> Color:
	return Color(clampf(wanted.r / earth.r, 0.0, 4.0), clampf(wanted.g / earth.g, 0.0, 4.0), clampf(wanted.b / earth.b, 0.0, 4.0))


static func from_tint(tint: Color, earth: Color) -> Color:
	return Color(tint.r * earth.r, tint.g * earth.g, tint.b * earth.b)


## How far to turn green to reach `hue` (both 0..1 of the colour wheel): -0.5..0.5.
static func turn_to(hue: float) -> float:
	return fposmod(hue - LEAF_HUE + 0.5, 1.0) - 0.5


static func make_name(rng: RandomNumberGenerator, land: String) -> String:
	var nouns: Array = LAND_NOUNS.get(land, ["Lands"])
	var noun: String = nouns[rng.randi() % nouns.size()]
	if rng.randf() < 0.4:
		return "The %s %s" % [ADJECTIVES[rng.randi() % ADJECTIVES.size()], noun]
	return "%s%s %s" % [NAME_A[rng.randi() % NAME_A.size()], NAME_B[rng.randi() % NAME_B.size()], noun]


## A new biome from a number. The same number always gives the same biome.
## The rules: every plant shares one pigment (so grass, leaves and moss agree); the sky
## is that pigment's complement, a neighbour of it, or a third of the wheel away; the
## soil sits near the sky's opposite; what glows takes the colour furthest from the
## leaves, so it shows.
static func invent(number: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(number) ^ 0x51ed
	var land: String = LANDS[rng.randi() % LANDS.size()]
	var v: Dictionary = VistaPresets.VALUES[land].duplicate(true)
	for k in VistaPresets.DEFAULTS:
		if not v.has(k):
			v[k] = VistaPresets.DEFAULTS[k]
	v["preset"] = land
	v["biome_name"] = make_name(rng, land)

	# the plants' pigment: anywhere on the wheel but too near Earth's green
	var leaf := fposmod(LEAF_HUE + rng.randf_range(0.12, 0.88), 1.0)
	v["foliage_hue"] = turn_to(leaf)
	v["foliage_saturation"] = rng.randf_range(0.7, 1.25)
	v["foliage_tint"] = Color.from_hsv(leaf, rng.randf_range(0.0, 0.18), 1.0)
	v["grass_tint"] = Color.WHITE
	v["bark_tint"] = Color.from_hsv(rng.randf(), rng.randf_range(0.0, 0.25), rng.randf_range(0.75, 1.05))

	# the sky, by one of three harmonies with the leaves
	var harmony := rng.randi() % 3
	var sky_h := fposmod(leaf + [0.5, rng.randf_range(-0.1, 0.1), 0.33 * (1.0 if rng.randf() < 0.5 else -1.0)][harmony], 1.0)
	var sky := Color.from_hsv(sky_h, rng.randf_range(0.45, 0.8), rng.randf_range(0.6, 0.9))
	var hor := Color.from_hsv(fposmod(sky_h + rng.randf_range(-0.08, 0.08), 1.0), rng.randf_range(0.15, 0.4), rng.randf_range(0.8, 0.98))
	v["sky_tint"] = as_tint(sky, EARTH_ZENITH)
	v["horizon_tint"] = as_tint(hor, EARTH_HORIZON)
	v["fog_tint"] = Color.WHITE.lerp(as_tint(hor, EARTH_HORIZON), 0.6)
	v["sun_tint"] = Color.from_hsv(fposmod(sky_h + 0.5, 1.0), rng.randf_range(0.0, 0.22), 1.0)

	# the ground: near the sky's opposite, muted
	var soil_h := fposmod(sky_h + 0.5 + rng.randf_range(-0.12, 0.12), 1.0)
	var soil_s := rng.randf_range(0.12, 0.42)
	var gc := PackedColorArray()
	for i in 8:
		var hh := fposmod(soil_h + rng.randf_range(-0.04, 0.04), 1.0)
		if i == 0:
			gc.append(Color.WHITE)        # the grass floor follows the leaves
		elif i == 6:
			gc.append(Color.from_hsv(sky_h, 0.06, 1.0))      # snow takes a breath of the sky
		else:
			gc.append(Color.from_hsv(hh, soil_s * rng.randf_range(0.7, 1.2), rng.randf_range(0.78, 1.05)))
	v["ground_colors"] = gc
	v["ground_tint"] = Color.WHITE
	v["rock_tint"] = Color.from_hsv(soil_h, soil_s * 0.6, rng.randf_range(0.8, 1.05))
	v["water_color"] = Color.from_hsv(fposmod(sky_h + rng.randf_range(-0.15, 0.15), 1.0), rng.randf_range(0.55, 0.9), rng.randf_range(0.2, 0.36))
	v["water_clarity"] = rng.randf_range(1.5, 9.0)

	# what grows: one or two invented trees, with the land's own for company
	var fic: Array = VistaTrees.FICTIONAL.duplicate()
	fic.erase("charred tree")
	var kinds := PackedStringArray()
	var n_fic := 1 + (1 if rng.randf() < 0.6 else 0)
	for i in n_fic:
		var pick: String = fic[rng.randi() % fic.size()]
		fic.erase(pick)
		kinds.append(pick)
	if rng.randf() < 0.75:
		var mix: Array = VistaTrees.MIX.get(land, VistaTrees.MIX.blank)
		var own: Array = mix[1] if rng.randf() < 0.7 else mix[0]
		kinds.append(str(own[rng.randi() % own.size()][0]))
		if rng.randf() < 0.4:
			kinds.append(str(mix[0][rng.randi() % mix[0].size()][0]))
	v["tree_kinds"] = kinds
	v["forest_cover"] = clampf(float(v.get("forest_cover", 0.4)) * rng.randf_range(0.7, 1.4), 0.1, 0.8)

	# what glows
	var glow_h := fposmod(leaf + 0.5 + rng.randf_range(-0.15, 0.15), 1.0)
	v["glow_color"] = Color.from_hsv(glow_h, rng.randf_range(0.5, 0.8), 1.0)
	v["glow"] = rng.randf_range(1.0, 1.8)
	v["grass_glow"] = rng.randf_range(0.3, 0.8) if rng.randf() < 0.4 else 0.0
	v["motes"] = rng.randf_range(0.2, 0.9) if rng.randf() < 0.6 else 0.0

	# what hangs in the sky
	var body_roll := rng.randf()
	v["sky_body"] = 0 if body_roll < 0.3 else (1 if body_roll < 0.55 else (2 if body_roll < 0.8 else 3))
	v["sky_body_color"] = Color.from_hsv(rng.randf(), rng.randf_range(0.1, 0.4), rng.randf_range(0.8, 1.0))
	v["aurora"] = rng.randf_range(0.5, 1.0) if rng.randf() < 0.35 else 0.0
	v["aurora_color"] = Color.from_hsv(fposmod(glow_h + rng.randf_range(-0.1, 0.1), 1.0), 0.7, 1.0)
	v["airless"] = false

	# the land itself: sometimes with shapes from stories
	v["spire_amount"] = rng.randf_range(0.15, 0.6) if rng.randf() < 0.35 else 0.0
	v["spire_height"] = rng.randf_range(30.0, 80.0)
	v["crater_amount"] = rng.randf_range(0.2, 0.7) if rng.randf() < 0.2 else 0.0
	v["crater_size"] = rng.randf_range(25.0, 70.0)
	v["floating_rocks"] = rng.randf_range(0.4, 1.0) if rng.randf() < 0.3 else 0.0
	v["time_of_day"] = [10.0, 13.0, 16.5, 18.6, 19.3, 21.5][rng.randi() % 6]
	v["weather"] = 1 if rng.randf() < 0.3 else 0
	v["mist"] = rng.randf_range(0.0, 0.6)
	v["season"] = 0
	return v


## A blend of two sets of recipe values: numbers and colours part-way between (t = 0 is
## all a, 1 all b), choices from the nearer one, trees and ground from both.
static func mix(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	t = clampf(t, 0.0, 1.0)
	var near: Dictionary = a if t < 0.5 else b
	var out := {}
	var keys := {}
	for k in a:
		keys[k] = true
	for k in b:
		keys[k] = true
	for k in keys:
		var va = a.get(k, VistaPresets.DEFAULTS.get(k))
		var vb = b.get(k, VistaPresets.DEFAULTS.get(k))
		if va == null or vb == null:
			out[k] = va if vb == null else vb
		elif va is float and (vb is float or vb is int):
			out[k] = lerpf(va, float(vb), t)
		elif va is Color and vb is Color:
			out[k] = (va as Color).lerp(vb, t)
		else:
			out[k] = near.get(k, va)
	# water: either a sea, or none (a level part-way would flood or strand the land)
	# (a sea wins from 0.3 of the mix up: a shore is what makes a coast)
	var wet: Dictionary = near
	if float(a.get("water_level", -1000.0)) > -999.0 and 1.0 - t >= 0.3 and float(b.get("water_level", -1000.0)) <= -999.0:
		wet = a
	elif float(b.get("water_level", -1000.0)) > -999.0 and t >= 0.3 and float(a.get("water_level", -1000.0)) <= -999.0:
		wet = b
	out["water_level"] = wet.get("water_level", -1000.0)
	out["water_fill"] = wet.get("water_fill", 0.0)
	if wet != near:
		for k in ["coast_amount", "island_amount", "island_count", "base_height"]:
			out[k] = wet.get(k, out.get(k))
	out["time_of_day"] = near.get("time_of_day", 14.0)
	var ga := PackedColorArray(a.get("ground_colors", PackedColorArray()))
	var gb := PackedColorArray(b.get("ground_colors", PackedColorArray()))
	if ga.size() > 0 or gb.size() > 0:
		var g := PackedColorArray()
		for i in 8:
			var ca: Color = ga[i] if i < ga.size() else Color.WHITE
			var cb: Color = gb[i] if i < gb.size() else Color.WHITE
			g.append(ca.lerp(cb, t))
		out["ground_colors"] = g
	var kinds := PackedStringArray()
	var ta := _trees_of(a)
	var tb := _trees_of(b)
	for i in int(ceil(ta.size() * (1.0 - t))):
		if not ta[i] in kinds:
			kinds.append(ta[i])
	for i in int(ceil(tb.size() * t)):
		if not tb[i] in kinds:
			kinds.append(tb[i])
	out["tree_kinds"] = kinds
	out["preset"] = near.get("preset", "blank")
	return out


static func _trees_of(v: Dictionary) -> PackedStringArray:
	var kinds := PackedStringArray(v.get("tree_kinds", PackedStringArray()))
	if kinds.is_empty():
		var m: Array = VistaTrees.MIX.get(str(v.get("preset", "blank")), VistaTrees.MIX.blank)
		for part in [m[1], m[0]]:
			for e in part:
				if kinds.size() < 5 and not str(e[0]) in kinds:
					kinds.append(str(e[0]))
	return kinds


## The values of a ready-made landscape, defaults filled in.
static func values_of(preset: String) -> Dictionary:
	var v: Dictionary = VistaPresets.DEFAULTS.duplicate(true)
	v.merge(VistaPresets.VALUES.get(preset, {}), true)
	v["preset"] = preset
	if VistaPresets.GROUND.has(preset):
		v["ground_colors"] = PackedColorArray(VistaPresets.GROUND[preset])
	if VistaPresets.TREES.has(preset):
		v["tree_kinds"] = PackedStringArray(VistaPresets.TREES[preset])
	return v


## The values of a recipe (one of your saved landscapes).
static func values_of_recipe(r: VistaRecipe) -> Dictionary:
	var v := {}
	for k in VistaPresets.VALUES.temperate_forest:
		v[k] = r.get(k)
	for k in VistaPresets.DEFAULTS:
		v[k] = r.get(k)
	v["ground_colors"] = r.ground_colors
	v["tree_kinds"] = r.tree_kinds
	v["preset"] = r.preset
	return v


## A biome's colours read from a picture: the sky from its top, the ground from its
## foot, the plants from its most colourful part, the light from its brightest.
## Returns only look settings (nothing that reshapes the land).
static func from_image(src: Image) -> Dictionary:
	var img := src.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGB8)
	img.resize(64, 64, Image.INTERPOLATE_BILINEAR)
	var top: Array[Color] = []
	var band: Array[Color] = []
	var low: Array[Color] = []
	var lower: Array[Color] = []
	var all: Array[Color] = []
	for y in 64:
		for x in 64:
			var c := img.get_pixel(x, y)
			all.append(c)
			if y < 18:
				top.append(c)
			elif y < 28:
				band.append(c)
			if y >= 38:
				low.append(c)
			if y >= 30:
				lower.append(c)
	var sky := _mean(_best(top, func(c: Color): return c.v, 0.5))
	var hor := _mean(_best(band, func(c: Color): return c.v, 0.6))
	var ground := _mean(_best(low, func(c: Color): return -c.s, 0.5))
	var leafy := _best(lower, func(c: Color): return c.s * (0.4 + c.v), 0.18)
	var leaf := _mean(leafy)
	var light := _mean(_best(all, func(c: Color): return c.v, 0.03))
	var glowing := _mean(_best(all, func(c: Color): return c.s * c.v * c.v, 0.04))
	var out := {}
	out["sky_tint"] = as_tint(sky, EARTH_ZENITH)
	out["horizon_tint"] = as_tint(hor, EARTH_HORIZON)
	out["fog_tint"] = Color.WHITE.lerp(as_tint(hor, EARTH_HORIZON), 0.6)
	var lm := maxf(maxf(light.r, light.g), maxf(light.b, 0.001))
	out["sun_tint"] = Color.WHITE.lerp(Color(light.r / lm, light.g / lm, light.b / lm), 0.7)
	if leaf.s > 0.12:
		out["foliage_hue"] = turn_to(leaf.h)
		out["foliage_saturation"] = clampf(leaf.s / 0.55, 0.3, 1.4)
		var lv := clampf(leaf.v / 0.45, 0.6, 1.35)
		out["foliage_tint"] = Color(lv, lv, lv)
	else:
		out["foliage_hue"] = 0.0
		out["foliage_saturation"] = clampf(leaf.s / 0.55, 0.0, 1.0)
		out["foliage_tint"] = Color.WHITE
	out["grass_tint"] = Color.WHITE
	# the ground: its colour against the brown-grey the painted ground averages to
	var gm := Color(clampf(ground.r / 0.36, 0.3, 1.6), clampf(ground.g / 0.31, 0.3, 1.6), clampf(ground.b / 0.25, 0.3, 1.6))
	var gc := PackedColorArray()
	for i in 8:
		gc.append(Color.WHITE if i == 0 or i == 6 else gm)
	out["ground_colors"] = gc
	out["ground_tint"] = Color.WHITE
	out["rock_tint"] = Color.WHITE.lerp(gm, 0.5)
	out["water_color"] = Color.from_hsv(sky.h, clampf(sky.s * 1.3 + 0.2, 0.3, 0.9), clampf(sky.v * 0.35, 0.12, 0.36))
	out["glow_color"] = Color.from_hsv(glowing.h, clampf(glowing.s, 0.45, 0.9), 1.0)
	return out


static func _best(list: Array[Color], score: Callable, share: float) -> Array[Color]:
	var scored := []
	for c in list:
		scored.append([float(score.call(c)), c])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	var out: Array[Color] = []
	for i in maxi(int(scored.size() * share), 1):
		out.append(scored[i][1])
	return out


static func _mean(list: Array[Color]) -> Color:
	var r := 0.0
	var g := 0.0
	var b := 0.0
	for c in list:
		r += c.r
		g += c.g
		b += c.b
	var n := maxf(list.size(), 1.0)
	return Color(r / n, g / n, b / n)

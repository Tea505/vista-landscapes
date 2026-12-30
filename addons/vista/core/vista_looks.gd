@tool
class_name VistaLooks
extends RefCounted
## Ready-made looks for a level: the hour, the weather and the picture's look (exposure,
## contrast, saturation, colour grade, sunlight, haze, vignette) as one set, to put on any
## landscape and change from there. A look changes nothing of the land or of what grows.
## On the Vista panel: Review, *The picture's look*. From code: VistaLooks.apply(recipe, id).

const ORDER := ["dawn_rain", "desert_dust", "autumn_dusk", "tropical_storm", "snow_night", "blizzard_morning",
	"ash_night", "crystal_drizzle", "sick_haze", "glow_night", "violet_afternoon"]

const NAMES := {
	"dawn_rain": "Dawn rain", "desert_dust": "Desert dust, late afternoon", "autumn_dusk": "Autumn dusk",
	"tropical_storm": "Tropical storm", "snow_night": "Snow at night", "blizzard_morning": "Blizzard morning",
	"ash_night": "Ash and dust at night", "crystal_drizzle": "Cold drizzle", "sick_haze": "Stained haze",
	"glow_night": "Clear night for glowing things", "violet_afternoon": "Violet afternoon",
}

## What each look is for, shown as the tooltip.
const NOTES := {
	"dawn_rain": "06:15 in rain, warm highlights, strong colour: a green valley waking up.",
	"desert_dust": "16:30 in a dust storm, high contrast, the haze lit hard by a low sun: savanna and red desert.",
	"autumn_dusk": "18:15, fair weather, golden highlights and strong colour: a wood in autumn.",
	"tropical_storm": "14:00 in a heavy storm, warm highlights against teal shade, strong colour: jungle and coast.",
	"snow_night": "23:15 in heavy snow, blue shade, exposure raised so the night can be read: a forest in winter.",
	"blizzard_morning": "09:00 in a blizzard, blue shade and a pale sun: tundra and ice.",
	"ash_night": "22:30 in dust, warm highlights over cold shade, heavy vignette: a burnt land.",
	"crystal_drizzle": "14:30 in drizzle and mist, violet shade and cold highlights: a strange, wet place.",
	"sick_haze": "16:30 in toxic fog, green shade and yellow highlights, heavy vignette: blighted ground.",
	"glow_night": "21:45, clear, violet shade and teal highlights: woods whose plants glow.",
	"violet_afternoon": "15:30, fair weather, violet shade, high contrast and a little less colour: unearthly rock.",
}

## The values of each look: recipe properties.
const VALUES := {
	"dawn_rain": {"time_of_day": 6.25, "weather": 3, "grade_shadows": Color(0.47, 0.51, 0.53), "grade_highlights": Color(0.56, 0.52, 0.45),
		"exposure": 1.0, "contrast": 1.1, "saturation": 1.2, "sun_tint": Color(1.0, 0.95, 0.86), "fog_sun_scatter": 0.45, "vignette": 0.15},
	"desert_dust": {"time_of_day": 16.5, "weather": 12, "grade_shadows": Color(0.51, 0.485, 0.525), "grade_highlights": Color(0.56, 0.515, 0.45),
		"exposure": 1.0, "contrast": 1.14, "saturation": 1.0, "sun_tint": Color(1.0, 0.93, 0.84), "fog_sun_scatter": 0.6, "vignette": 0.3},
	"autumn_dusk": {"time_of_day": 18.25, "weather": 6, "grade_shadows": Color(0.46, 0.49, 0.54), "grade_highlights": Color(0.58, 0.53, 0.43),
		"exposure": 1.0, "contrast": 1.1, "saturation": 1.22, "sun_tint": Color(1.0, 0.92, 0.8), "fog_sun_scatter": 0.5, "vignette": 0.2},
	"tropical_storm": {"time_of_day": 14.0, "weather": 9, "grade_shadows": Color(0.45, 0.52, 0.55), "grade_highlights": Color(0.57, 0.53, 0.46),
		"exposure": 1.0, "contrast": 1.08, "saturation": 1.22, "sun_tint": Color(1.0, 0.96, 0.88), "fog_sun_scatter": 0.5, "vignette": 0.12},
	"snow_night": {"time_of_day": 23.25, "weather": 11, "grade_shadows": Color(0.44, 0.48, 0.58), "grade_highlights": Color(0.49, 0.52, 0.56),
		"exposure": 1.7, "contrast": 1.02, "saturation": 0.9, "sun_tint": Color(0.85, 0.92, 1.0), "fog_sun_scatter": 0.3, "vignette": 0.25},
	"blizzard_morning": {"time_of_day": 9.0, "weather": 10, "grade_shadows": Color(0.44, 0.5, 0.6), "grade_highlights": Color(0.53, 0.52, 0.49),
		"exposure": 1.0, "contrast": 1.06, "saturation": 1.02, "sun_tint": Color(1.0, 0.97, 0.92), "fog_sun_scatter": 0.5, "vignette": 0.2},
	"ash_night": {"time_of_day": 22.5, "weather": 12, "grade_shadows": Color(0.46, 0.49, 0.56), "grade_highlights": Color(0.6, 0.5, 0.42),
		"exposure": 1.0, "contrast": 1.14, "saturation": 1.02, "sun_tint": Color(1.0, 0.86, 0.76), "fog_sun_scatter": 0.45, "vignette": 0.3},
	"crystal_drizzle": {"time_of_day": 14.5, "weather": 8, "grade_shadows": Color(0.47, 0.46, 0.57), "grade_highlights": Color(0.48, 0.53, 0.56),
		"exposure": 1.0, "contrast": 1.12, "saturation": 1.18, "sun_tint": Color(0.92, 0.95, 1.0), "fog_sun_scatter": 0.4, "vignette": 0.25},
	"sick_haze": {"time_of_day": 16.5, "weather": 13, "grade_shadows": Color(0.47, 0.53, 0.44), "grade_highlights": Color(0.56, 0.55, 0.42),
		"exposure": 1.0, "contrast": 1.14, "saturation": 1.0, "sun_tint": Color(1.0, 0.95, 0.78), "fog_sun_scatter": 0.55, "vignette": 0.35},
	"glow_night": {"time_of_day": 21.75, "weather": 0, "grade_shadows": Color(0.46, 0.45, 0.58), "grade_highlights": Color(0.46, 0.54, 0.54),
		"exposure": 1.0, "contrast": 1.06, "saturation": 1.08, "sun_tint": Color(0.9, 0.94, 1.0), "fog_sun_scatter": 0.3, "vignette": 0.35},
	"violet_afternoon": {"time_of_day": 15.5, "weather": 6, "grade_shadows": Color(0.5, 0.47, 0.55), "grade_highlights": Color(0.55, 0.52, 0.47),
		"exposure": 1.0, "contrast": 1.15, "saturation": 0.96, "sun_tint": Color(0.95, 0.9, 1.0), "fog_sun_scatter": 0.4, "vignette": 0.3},
}

## A look with nothing changed: the picture as the light makes it (the hour and the weather stay).
const PLAIN := {"grade_shadows": Color(0.5, 0.5, 0.5), "grade_highlights": Color(0.5, 0.5, 0.5), "exposure": 1.0, "contrast": 1.0,
	"saturation": 1.0, "sun_tint": Color.WHITE, "fog_sun_scatter": 0.15, "vignette": 0.0}


## The values of a look for a level: with `locked` the clock and the weather stand still,
## as a level's do (day_length 0, weather_changes off).
static func values(id: String, locked := true) -> Dictionary:
	if not VALUES.has(id):
		return {}
	var v: Dictionary = (VALUES[id] as Dictionary).duplicate()
	if locked:
		v["day_length"] = 0.0
		v["weather_changes"] = false
	return v


## Puts a look on a recipe (call the landscape's apply_live(true) after, or use its set_param).
static func apply(recipe: VistaRecipe, id: String, locked := true) -> void:
	var v := values(id, locked)
	for k in v:
		recipe.set(k, v[k])

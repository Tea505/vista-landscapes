@tool
class_name VistaPlants
extends RefCounted
## Small procedural meshes for the ground cover.
##
## Grass clumps (grass shader): UV = (across the blade, height along it);
## vertex COLOR.r = the blade's brightness / 1.25, COLOR.g = 1 if dead,
## COLOR.b = random 0..1 for its hue.
## Other plants (plant shader): vertex COLOR is the sRGB colour, UV.x = 1
## marks parts tinted per instance (petals, caps), UV.y is the height used
## for wind sway.

## The small plants drawn round the camera with the grass (grass.gdshader layers):
## mesh: [sway, reach (share of the plant range), tint a, tint b, blend tints, flowering].
const LAYERS := {
	"fern": [0.6, 0.8, Color(1, 1, 1), Color(1, 1, 1), false, false],
	"big_leaf": [0.5, 0.85, Color(1, 1, 1), Color(1, 1, 1), false, false],
	"mushroom": [0.0, 0.45, Color(0.85, 0.15, 0.08), Color(0.62, 0.42, 0.26), false, false],
	"berry": [0.3, 0.8, Color(0.75, 0.08, 0.1), Color(0.22, 0.25, 0.6), false, false],
	"forb": [0.3, 0.45, Color(1, 1, 1), Color(1, 1, 1), false, false],
	"umbel": [0.9, 0.6, Color(0.95, 0.95, 0.9), Color(0.98, 0.92, 0.75), false, true],
	"bell": [0.9, 0.5, Color(0.40, 0.36, 0.80), Color(0.55, 0.40, 0.85), false, true],
	"red_flower": [0.8, 0.6, Color(0.92, 0.12, 0.10), Color(0.98, 0.45, 0.10), false, true],
	"seed": [1.0, 0.6, Color(1, 1, 1), Color(1, 1, 1), false, false],
	"cushion": [0.1, 0.6, Color(0.95, 0.55, 0.75), Color(0.75, 0.55, 0.95), false, true],
	"tuft": [0.8, 0.8, Color(1, 1, 1), Color(1, 1, 1), false, false],
	"agave": [0.05, 0.9, Color(1, 1, 1), Color(1, 1, 1), false, false],
	"stones": [0.0, 0.9, Color(0.36, 0.35, 0.33), Color(0.54, 0.51, 0.47), true, false],
	"lily": [0.0, 0.8, Color(1, 1, 1), Color(1, 1, 1), false, false],
	# what lies about on the ground (nothing here sways, and none of it is greenery)
	"twigs": [0.0, 0.5, Color(1, 1, 1), Color(0.9, 0.88, 0.85), false, false],
	"leaf_litter": [0.0, 0.55, Color(0.62, 0.34, 0.13), Color(0.68, 0.53, 0.2), false, false],
	"cones": [0.0, 0.4, Color(0.36, 0.24, 0.15), Color(0.45, 0.33, 0.2), false, false],
	"shells": [0.0, 0.4, Color(0.93, 0.89, 0.82), Color(0.82, 0.66, 0.55), false, false],
	"wrack": [0.0, 0.55, Color(0.2, 0.21, 0.08), Color(0.28, 0.16, 0.08), false, false],
	"moss": [0.0, 0.6, Color(1, 1, 1), Color(1, 1, 1), false, false],
	"dandelion": [0.5, 0.5, Color(0.98, 0.82, 0.1), Color(0.93, 0.93, 0.88), false, true],
	"deadbrush": [0.25, 0.9, Color(0.55, 0.47, 0.36), Color(0.44, 0.38, 0.31), false, false],
	# invented plants: their marked parts glow in these tints
	"glowcap": [0.05, 0.6, Color(0.35, 1.0, 0.9), Color(0.95, 0.5, 1.0), false, false],
	"coilfern": [0.5, 0.7, Color(0.5, 1.0, 0.8), Color(0.7, 0.9, 1.0), false, false],
	"crystal": [0.0, 0.9, Color(0.75, 0.6, 1.0), Color(0.55, 0.9, 1.0), false, false],
	"bulbpod": [0.4, 0.7, Color(1.0, 0.75, 0.35), Color(0.5, 1.0, 0.85), false, false],
}

## The layers that are litter rather than plants: left out on the Low graphics level.
const LITTER := ["twigs", "leaf_litter", "cones", "shells", "wrack", "moss"]

## Layers that exist only as scans (VistaPlantScans.DEBRIS), with no built mesh to fall
## back on: left out where their files are missing. None at present.
const SCAN_ONLY: Array[String] = []

## Plants per 100 m² by ground, per preset: mesh: [open grass, forest floor, rock,
## dry ground (sand, gravel, dry soil), wet shore, shallow water].
const COVER := {
	"temperate_forest": {"twigs": [0, 26, 0, 0, 0, 0], "leaf_litter": [2, 38, 0, 0, 0, 0], "cones": [0, 7, 0, 0, 0, 0], "moss": [0, 8, 9, 0, 3, 0], "dandelion": [12, 0, 0, 0, 0, 0], "fern": [0, 22, 0, 0, 4, 0], "mushroom": [0, 5, 0, 0, 0, 0], "berry": [0, 6, 0, 0, 0, 0], "forb": [30, 8, 0, 0, 0, 0],
		"umbel": [10, 0, 0, 0, 0, 0], "bell": [6, 0, 0, 0, 0, 0], "seed": [12, 0, 0, 0, 6, 0], "stones": [2, 1, 8, 6, 0, 0]},
	"alpine_valley": {"twigs": [0, 20, 0, 0, 0, 0], "leaf_litter": [0, 16, 0, 0, 0, 0], "cones": [0, 14, 0, 0, 0, 0], "moss": [0, 6, 8, 0, 2, 0], "dandelion": [6, 0, 0, 0, 0, 0], "cushion": [10, 0, 22, 0, 0, 0], "bell": [4, 0, 4, 0, 0, 0], "stones": [3, 1, 18, 6, 0, 0], "fern": [0, 12, 0, 0, 0, 0],
		"berry": [0, 12, 0, 0, 0, 0], "forb": [10, 4, 0, 0, 0, 0], "umbel": [4, 0, 0, 0, 0, 0], "seed": [4, 0, 0, 0, 4, 0]},
	"lake_basin": {"twigs": [0, 24, 0, 0, 2, 0], "leaf_litter": [2, 34, 0, 0, 0, 0], "cones": [0, 6, 0, 0, 0, 0], "moss": [0, 8, 8, 0, 4, 0], "dandelion": [10, 0, 0, 0, 0, 0], "shells": [0, 0, 0, 1, 6, 0], "fern": [0, 18, 0, 0, 4, 0], "mushroom": [0, 4, 0, 0, 0, 0], "berry": [0, 8, 0, 0, 0, 0], "forb": [25, 6, 0, 0, 0, 0],
		"umbel": [8, 0, 0, 0, 0, 0], "bell": [6, 0, 0, 0, 0, 0], "seed": [10, 0, 0, 0, 8, 0], "stones": [2, 1, 6, 4, 0, 0], "lily": [0, 0, 0, 0, 0, 30]},
	"coast": {"twigs": [0, 18, 0, 0, 0, 0], "leaf_litter": [0, 22, 0, 0, 0, 0], "shells": [0, 0, 0, 5, 14, 0], "wrack": [0, 0, 0, 1, 12, 0], "dandelion": [8, 0, 0, 0, 0, 0], "tuft": [0, 0, 0, 14, 0, 0], "forb": [25, 6, 0, 0, 0, 0], "umbel": [8, 0, 0, 0, 0, 0], "seed": [10, 0, 0, 0, 6, 0],
		"stones": [2, 1, 6, 4, 0, 0], "fern": [0, 10, 0, 0, 0, 0], "berry": [0, 4, 0, 0, 0, 0]},
	"desert_mesa": {"deadbrush": [1, 0, 1, 5, 0, 0], "agave": [0, 0, 2, 4, 0, 0], "tuft": [4, 0, 2, 14, 0, 0], "stones": [2, 0, 14, 14, 0, 0]},
	"island_chain": {"twigs": [0, 16, 0, 0, 0, 0], "leaf_litter": [0, 20, 0, 0, 0, 0], "shells": [0, 0, 0, 6, 16, 0], "wrack": [0, 0, 0, 1, 12, 0], "tuft": [0, 0, 0, 14, 0, 0], "forb": [25, 6, 0, 0, 0, 0], "umbel": [6, 0, 0, 0, 0, 0], "red_flower": [3, 0, 0, 0, 0, 0],
		"seed": [8, 0, 0, 0, 6, 0], "stones": [2, 1, 6, 4, 0, 0], "fern": [0, 12, 0, 0, 0, 0]},
	"canyon": {"deadbrush": [1, 0, 1, 5, 0, 0], "agave": [0, 0, 2, 4, 0, 0], "tuft": [4, 0, 2, 14, 0, 0], "stones": [2, 0, 14, 14, 0, 0]},
	"volcanic": {"deadbrush": [1, 0, 1, 3, 0, 0], "twigs": [0, 10, 0, 0, 0, 0], "tuft": [10, 0, 4, 6, 0, 0], "stones": [4, 2, 20, 20, 0, 0], "cushion": [4, 0, 6, 0, 0, 0], "forb": [5, 3, 0, 0, 0, 0], "fern": [0, 8, 0, 0, 0, 0]},
	"tundra": {"moss": [10, 4, 10, 0, 4, 0], "deadbrush": [2, 0, 0, 2, 0, 0], "cushion": [28, 0, 10, 0, 0, 0], "berry": [2, 4, 0, 0, 0, 0], "tuft": [10, 0, 4, 6, 0, 0], "stones": [6, 2, 22, 10, 0, 0], "seed": [0, 0, 0, 0, 6, 0]},
	"tropical": {"twigs": [0, 20, 0, 0, 0, 0], "leaf_litter": [2, 40, 0, 0, 0, 0], "moss": [0, 10, 8, 0, 4, 0], "shells": [0, 0, 0, 3, 10, 0], "fern": [4, 22, 0, 0, 6, 0], "big_leaf": [4, 16, 0, 0, 4, 0], "red_flower": [4, 8, 0, 0, 0, 0], "forb": [20, 8, 0, 0, 0, 0], "stones": [2, 1, 4, 2, 0, 0]},
	"swamp": {"twigs": [0, 22, 0, 0, 6, 0], "leaf_litter": [2, 30, 0, 0, 6, 0], "moss": [4, 12, 6, 0, 8, 0], "lily": [0, 0, 0, 0, 0, 30], "fern": [3, 6, 0, 0, 6, 0], "seed": [10, 0, 0, 0, 10, 0], "forb": [10, 4, 0, 0, 0, 0],
		"mushroom": [0, 4, 0, 0, 0, 0], "umbel": [4, 0, 0, 0, 4, 0]},
	"blank": {"dandelion": [8, 0, 0, 0, 0, 0], "forb": [20, 0, 0, 0, 0, 0], "umbel": [6, 0, 0, 0, 0, 0], "bell": [4, 0, 0, 0, 0, 0], "seed": [8, 0, 0, 0, 0, 0], "stones": [2, 0, 6, 4, 0, 0]},
	# lands that never were
	"glimmer_jungle": {"twigs": [0, 18, 0, 0, 0, 0], "leaf_litter": [2, 34, 0, 0, 0, 0], "moss": [0, 10, 8, 0, 4, 0], "fern": [4, 22, 0, 0, 6, 0], "big_leaf": [4, 16, 0, 0, 4, 0],
		"glowcap": [3, 12, 0, 0, 4, 0], "coilfern": [5, 10, 0, 0, 0, 0], "bulbpod": [4, 5, 0, 0, 3, 0], "stones": [1, 1, 6, 4, 0, 0]},
	"rust_mesas": {"deadbrush": [3, 0, 0, 3, 0, 0], "tuft": [4, 0, 0, 8, 0, 0], "stones": [3, 0, 12, 12, 0, 0]},
	"emberwood": {"twigs": [0, 22, 0, 0, 0, 0], "leaf_litter": [6, 44, 0, 0, 0, 0], "moss": [0, 6, 6, 0, 2, 0], "fern": [0, 12, 0, 0, 3, 0], "mushroom": [2, 8, 0, 0, 0, 0],
		"bulbpod": [3, 4, 0, 0, 0, 0], "seed": [8, 0, 0, 0, 0, 0], "stones": [2, 1, 6, 4, 0, 0]},
	"frostspire": {"crystal": [4, 4, 10, 6, 0, 0], "stones": [2, 0, 10, 10, 0, 0]},
	"glowwood": {"twigs": [0, 20, 0, 0, 0, 0], "moss": [0, 8, 8, 0, 4, 0], "fern": [0, 20, 0, 0, 4, 0], "glowcap": [4, 14, 0, 0, 4, 0], "coilfern": [6, 10, 0, 0, 0, 0], "bulbpod": [5, 3, 0, 0, 3, 0],
		"bell": [6, 0, 0, 0, 0, 0], "stones": [2, 1, 6, 4, 0, 0]},
	"fungal_hollow": {"twigs": [0, 14, 0, 0, 0, 0], "moss": [4, 10, 6, 0, 6, 0], "glowcap": [14, 24, 2, 0, 8, 0], "mushroom": [6, 10, 0, 0, 0, 0], "coilfern": [8, 8, 0, 0, 0, 0], "bulbpod": [3, 4, 0, 0, 6, 0],
		"stones": [1, 1, 6, 4, 0, 0], "lily": [0, 0, 0, 0, 0, 14]},
	"crystal_wastes": {"crystal": [5, 5, 10, 8, 0, 0], "stones": [2, 0, 12, 12, 0, 0], "tuft": [3, 0, 0, 6, 0, 0]},
	"alien_shore": {"shells": [0, 0, 0, 4, 12, 0], "twigs": [0, 12, 0, 0, 0, 0], "coilfern": [14, 12, 0, 0, 2, 0], "bulbpod": [6, 6, 0, 0, 4, 0], "big_leaf": [0, 8, 0, 0, 0, 0], "red_flower": [5, 0, 0, 0, 0, 0],
		"tuft": [0, 0, 0, 12, 0, 0], "stones": [2, 1, 6, 4, 0, 0]},
	"sky_isles": {"twigs": [0, 16, 0, 0, 0, 0], "leaf_litter": [0, 22, 0, 0, 0, 0], "moss": [0, 6, 8, 0, 2, 0], "dandelion": [8, 0, 0, 0, 0, 0], "fern": [0, 16, 0, 0, 4, 0], "forb": [25, 6, 0, 0, 0, 0], "bell": [10, 0, 2, 0, 0, 0], "umbel": [8, 0, 0, 0, 0, 0],
		"cushion": [6, 0, 12, 0, 0, 0], "bulbpod": [2, 0, 0, 0, 0, 0], "stones": [2, 1, 10, 4, 0, 0]},
	"ashen_wastes": {"deadbrush": [3, 2, 0, 3, 0, 0], "twigs": [3, 10, 0, 2, 0, 0], "stones": [6, 4, 14, 12, 0, 0]},
	"blightlands": {"twigs": [2, 16, 0, 0, 2, 0], "deadbrush": [3, 2, 0, 2, 0, 0], "bulbpod": [8, 10, 0, 0, 8, 0], "mushroom": [4, 8, 0, 0, 2, 0], "glowcap": [0, 5, 0, 0, 4, 0], "seed": [6, 0, 0, 0, 6, 0],
		"stones": [1, 1, 5, 3, 0, 0]},
	"dead_moon": {"stones": [10, 10, 16, 14, 0, 0]},
}

## Grass tip colour (sRGB) per preset.
const GRASS_TIP := {
	"emberwood": Color(0.52, 0.42, 0.15), "frostspire": Color(0.5, 0.56, 0.5),
	"glimmer_jungle": Color(0.2, 0.42, 0.2), "rust_mesas": Color(0.6, 0.46, 0.26),
	"temperate_forest": Color(0.30, 0.42, 0.11), "alpine_valley": Color(0.34, 0.37, 0.17), "lake_basin": Color(0.30, 0.42, 0.11),
	"coast": Color(0.32, 0.43, 0.12), "desert_mesa": Color(0.56, 0.49, 0.30), "island_chain": Color(0.32, 0.43, 0.12),
	"canyon": Color(0.56, 0.49, 0.30), "volcanic": Color(0.34, 0.37, 0.17), "tundra": Color(0.5, 0.46, 0.34),
	"tropical": Color(0.25, 0.42, 0.13), "swamp": Color(0.27, 0.41, 0.12), "blank": Color(0.30, 0.42, 0.11),
}


## The plant layers for a preset: [{mesh, w0, w1, wk, max (per m²), sway, reach, tint_a, tint_b}].
static func layers_for(preset: String) -> Array:
	var out := []
	var cover: Dictionary = COVER.get(preset, COVER.blank)
	for mesh in cover:
		var c: Array = cover[mesh]
		var L: Array = LAYERS[mesh]
		var k := 0.01   # per 100 m² -> per m²
		var w0 := Vector4(c[0], c[1], c[2], c[3] * 0.5) * k
		var w1 := Vector4(c[3], c[3], 0.0, c[3]) * k
		var wk := Vector4(0.0, c[4] * k, c[5] * k, 0.0)
		var mx := maxf(maxf(c[0], c[1]), maxf(maxf(c[2], c[3]), maxf(c[4], c[5]))) * k
		if mx <= 0.0:
			continue
		var ta: Color = L[2]
		var tb: Color = L[3]
		out.append({"mesh": mesh, "w0": w0, "w1": w1, "wk": wk, "max": mx, "sway": float(L[0]), "reach": float(L[1]),
			"tint_a": Vector4(ta.r, ta.g, ta.b, 1.0 if L[4] else 0.0), "tint_b": Vector4(tb.r, tb.g, tb.b, 1.0 if L[5] else 0.0)})
	return out


static func build(kind: String) -> ArrayMesh:
	match kind:
		"grass":
			# (22 blades of three segments, wider: 110 triangles; 34 of four, 238,
			# until 2.31. The clump covers as much and bends as smoothly at any distance
			# it is drawn at.)
			return _grass_clump(22, 3, 0.34, Vector2(0.12, 0.8), Vector2(0.0115, 0.028), 99, true)
		"grass_lo":
			return _grass_clump(16, 2, 0.5, Vector2(0.18, 0.7), Vector2(0.014, 0.03), 98)
		"grass_tall":
			return _grass_clump(18, 3, 0.4, Vector2(0.45, 1.3), Vector2(0.0105, 0.022), 97, true)
		# The middle distance: the first two thirds of the same blades (same
		# seed, so they stand where the near clump's do), each a third wider
		# and two segments instead of four. Past twenty-five metres the
		# difference cannot be seen, and it is about a quarter of the triangles.
		"grass_mid":
			return _grass_clump(13, 2, 0.34, Vector2(0.12, 0.8), Vector2(0.017, 0.04), 99)
		"grass_far":
			# (for the outer rings: one triangle a blade; the shader spreads the clump two or four times wider)
			return _grass_clump(14, 1, 0.5, Vector2(0.2, 0.75), Vector2(0.03, 0.058), 96)
	var p := VistaPlants.new()
	p._st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# "<plant>_lo": the same plant (same seed, so the same shape) in far fewer triangles,
	# for the outer part of its ring round the camera (see FAR_MESH).
	if kind.ends_with("_lo"):
		kind = kind.trim_suffix("_lo")
		p._lo = true
	p._rng.seed = kind.hash()
	match kind:
		"reeds": p._reeds()
		"fern": p._fern()
		"mushroom": p._mushrooms()
		"berry": p._berry_bush()
		"cushion": p._cushion()
		"agave": p._agave()
		"shrub": p._shrub()
		"tuft": p._tuft()
		"big_leaf": p._big_leaf()
		"red_flower": p._red_flower()
		"lily": p._lily()
		"stones": p._stones()
		"umbel": p._umbel()
		"bell": p._bell()
		"seed": p._seed_head()
		"forb": p._forb()
		"glowcap": p._glowcap()
		"coilfern": p._coilfern()
		"crystal": p._crystal()
		"bulbpod": p._bulbpod()
		"twigs": p._twigs()
		"leaf_litter": p._leaf_litter()
		"cones": p._cones()
		"shells": p._shells()
		"wrack": p._wrack()
		"moss": p._moss()
		"dandelion": p._dandelion()
		"deadbrush": p._deadbrush()
	# (corners that are the same point with the same normal and colour are stored once:
	# the flat leaves and petals share most of theirs, which is fewer vertices to work out)
	p._st.index()
	return p._st.commit()


## Plants whose far version is built by a rule of their own (every plant has one: see
## _dome, _tube_pts and _leaf_shape, and has_far()). These are the ones with
## the most triangles; a ring holds a mesh at every point where the plant could stand, so
## a heavy mesh is paid for hundreds of times over whether the plant grows there or not.
const FAR_MESH := ["fern", "berry", "stones", "umbel", "dandelion"]


## Whether the far version of this plant ("<plant>_lo") saves enough to be worth a ring of
## its own (a second draw call): a quarter of the triangles or more.
static func has_far(kind: String) -> bool:
	var a: ArrayMesh = VistaMeshes.get_mesh("plant_" + kind)
	var b: ArrayMesh = VistaMeshes.get_mesh("plant_" + kind + "_lo")
	if a == null or b == null or a.get_surface_count() == 0 or b.get_surface_count() == 0:
		return false
	return b.surface_get_array_index_len(0) <= a.surface_get_array_index_len(0) * 0.75

var _lo := false
var _st := SurfaceTool.new()
var _rng := RandomNumberGenerator.new()
var _h := 1.0      # plant height for the sway coordinate
var _centre := Vector3.ZERO


# --------------------------------------------------------------------------
# Grass
# --------------------------------------------------------------------------

## A clump of curved, tapering blades with rounded normals. Some fold over,
## ~8% are dead.
static func _grass_clump(blades: int, segments: int, radius: float, h_range: Vector2,
		w_range: Vector2, seed_value: int, extras := false) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# `extras` (the clump seen close up): after its blades, four short dead ones lying low
	# at its foot (the thatch every tuft stands in) and two thin straw stalks that carry a
	# seed head above the leaves. They come last, so the blades are the same with or without.
	var extra_n := 5 if extras else 0
	for b in blades + extra_n:
		var base2 := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * radius
		var base := Vector3(base2.x, 0.0, base2.y)
		var side := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		var fwd := side.cross(Vector3.UP).normalized()
		var height := lerpf(h_range.x, h_range.y, pow(rng.randf(), 0.8))
		var width := rng.randf_range(w_range.x, w_range.y)
		var lean := rng.randf_range(0.05, 0.35)
		if rng.randf() < 0.12:
			lean = rng.randf_range(0.5, 0.9)
		var twist := rng.randf_range(-0.6, 0.6)
		var shade := rng.randf_range(0.72, 1.1)
		var dead := 1.0 if rng.randf() < 0.04 else 0.0
		var hue := rng.randf()
		var segs := segments
		var stalk := false
		if b >= blades:
			if b - blades < 4:
				height = rng.randf_range(0.07, 0.2)
				lean = rng.randf_range(0.9, 1.3)
				width *= 1.25
				dead = 1.0
				shade = rng.randf_range(0.55, 0.8)
				segs = 2
			else:
				# (one to a tuft, and not much above the leaves: two tall ones each made a
				# meadow look like a field of wheat)
				height = h_range.y * rng.randf_range(0.8, 1.05)
				lean = rng.randf_range(0.04, 0.2)
				width = 0.0028
				dead = 1.0
				shade = rng.randf_range(0.85, 1.05)
				stalk = true
		var left: Array[Vector3] = []
		var right: Array[Vector3] = []
		var nl: Array[Vector3] = []
		var nr: Array[Vector3] = []
		var ts: Array[float] = []
		var top := Vector3.ZERO
		var top_dir := Vector3.UP
		var top_side := side
		for s in segs + 1:
			var t := float(s) / segs
			var ang := lean * t * 1.6
			var p := base + fwd * height * lean * t * t * 0.9 + Vector3.UP * height * t * (1.0 - lean * t * 0.35)
			var sd := side.rotated(Vector3.UP, twist * t)
			var tangent := (Vector3.UP * cos(ang) + fwd * sin(ang)).normalized()
			var face := sd.cross(tangent).normalized()
			var w := width * (1.0 - pow(t, 1.4) * 0.92)
			left.append(p - sd * w)
			right.append(p + sd * w)
			nl.append((face - sd * 0.55).normalized())
			nr.append((face + sd * 0.55).normalized())
			ts.append(t)
			top = p
			top_dir = tangent
			top_side = sd
		var uv2 := Vector3(shade, dead, hue)
		for s in segs:
			var tip := (left[s + 1] + right[s + 1]) * 0.5
			var tip_n := ((nl[s + 1] + nr[s + 1]) * 0.5).normalized()
			_gv(st, left[s], nl[s], Vector2(0.0, ts[s]), uv2)
			_gv(st, right[s], nr[s], Vector2(1.0, ts[s]), uv2)
			if s == segs - 1:
				_gv(st, tip, tip_n, Vector2(0.5, 1.0), uv2)
			else:
				_gv(st, left[s + 1], nl[s + 1], Vector2(0.0, ts[s + 1]), uv2)
				_gv(st, right[s], nr[s], Vector2(1.0, ts[s]), uv2)
				_gv(st, right[s + 1], nr[s + 1], Vector2(1.0, ts[s + 1]), uv2)
				_gv(st, left[s + 1], nl[s + 1], Vector2(0.0, ts[s + 1]), uv2)
		if stalk:
			# the seed head: a spindle of two crossed slivers
			var ear := rng.randf_range(0.05, 0.085)
			var mid := top + top_dir * ear * 0.4
			var end := top + top_dir * ear
			for cross: Vector3 in [top_side, top_side.cross(top_dir).normalized()]:
				var en := cross.cross(top_dir).normalized()
				for half: float in [-1.0, 1.0]:
					_gv(st, top, en, Vector2(0.5, 0.92), uv2)
					_gv(st, mid + cross * 0.007 * half, en, Vector2(0.5 + 0.5 * half, 0.96), uv2)
					_gv(st, end, en, Vector2(0.5, 1.0), uv2)
	st.index()
	return st.commit()


static func _gv(st: SurfaceTool, p: Vector3, n: Vector3, uv: Vector2, data: Vector3) -> void:
	st.set_normal(n)
	st.set_uv(uv)
	# Per-blade data in the vertex colour: r = brightness / 1.25, g = dead,
	# b = a random hue offset.
	st.set_color(Color(clampf(data.x / 1.25, 0.0, 1.0), data.y, data.z, 1.0))
	st.add_vertex(p)


# --------------------------------------------------------------------------
# Helpers for the other plants
# --------------------------------------------------------------------------

## Triangle with colour; `part` 1 = tinted per instance.
func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color, part := 0.0, solid := false) -> void:
	var n := (b - a).cross(c - a).normalized()
	if solid:
		# Real outward normal for solid objects (stones).
		if n.dot((a + b + c) / 3.0 - _centre) < 0.0:
			n = -n
	else:
		# Foliage: lit mostly from above, whichever side faces the sun.
		if n.y < 0.0:
			n = -n
		n = (n + Vector3.UP * 0.4).normalized()
	for v in [a, b, c]:
		_st.set_color(col)
		_st.set_normal(n)
		_st.set_uv(Vector2(part, clampf(v.y / maxf(_h, 0.01), 0.0, 1.0)))
		_st.add_vertex(v)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, part := 0.0) -> void:
	_tri(a, b, c, col, part)
	_tri(a, c, d, col, part)


## Thin vertical stem from `a` to `b` (two crossed ribbons).
func _stem(a: Vector3, b: Vector3, w: float, col: Color) -> void:
	for ang in [0.0, PI * 0.5]:
		var sd := Vector3(cos(ang), 0, sin(ang)) * w
		_quad(a - sd, a + sd, b + sd * 0.6, b - sd * 0.6, col)


## A tapering blade from `base` along `dir` bending by `bend`.
func _blade(base: Vector3, dir: Vector3, length: float, width: float, bend: Vector3, col: Color, segs := 3) -> void:
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var prev := base
	var prev_w := width
	for s in segs:
		var t := float(s + 1) / segs
		var p := base + dir * length * t + bend * t * t
		var w := width * (1.0 - t * 0.9)
		var shade := 0.8 + 0.25 * t
		var c := Color(col.r * shade, col.g * shade, col.b * shade)
		_quad(prev - side * prev_w, prev + side * prev_w, p + side * w, p - side * w, c)
		prev = p
		prev_w = w


## A flat leaf shape (centre fan) lying along `dir` with a little cup.
func _leaf_shape(base: Vector3, dir: Vector3, up: Vector3, length: float, width: float, col: Color, segs := 6, part := 0.0) -> void:
	if _lo:
		segs = maxi(2, (segs + 1) / 2)
	var side := dir.cross(up).normalized()
	var centre_prev := base
	var lp := base
	var rp := base
	for s in segs:
		var t := float(s + 1) / segs
		var w := width * sin(PI * clampf(t * 0.95 + 0.03, 0.0, 1.0)) * (1.15 - t * 0.3)
		var c := base + dir * length * t + up * (-0.12 * length * t * t)
		var l := c - side * w + up * w * 0.15
		var r := c + side * w + up * w * 0.15
		var shade := 0.85 + 0.2 * t
		var col2 := Color(col.r * shade, col.g * shade, col.b * shade)
		_quad(centre_prev, lp, l, c, col2, part)
		_quad(centre_prev, c, r, rp, col2, part)
		centre_prev = c
		lp = l
		rp = r


func _blob(c: Vector3, r: float, col: Color, part := 0.0) -> void:
	# Small octahedron (berries, florets).
	var pts := [c + Vector3(r, 0, 0), c + Vector3(0, 0, r), c + Vector3(-r, 0, 0), c + Vector3(0, 0, -r)]
	var top := c + Vector3(0, r, 0)
	var bot := c - Vector3(0, r, 0)
	for i in 4:
		_tri(pts[i], pts[(i + 1) % 4], top, col, part)
		_tri(pts[i], bot, pts[(i + 1) % 4], col, part)


# --------------------------------------------------------------------------
# Plants
# --------------------------------------------------------------------------

func _reeds() -> void:
	_h = 1.7
	for i in 12:
		var base := Vector3(_rng.randf_range(-0.18, 0.18), 0, _rng.randf_range(-0.18, 0.18))
		var dir := Vector3(_rng.randf_range(-0.15, 0.15), 1, _rng.randf_range(-0.15, 0.15)).normalized()
		var g := _rng.randf()
		_blade(base, dir, _rng.randf_range(0.9, 1.6), 0.018, Vector3(_rng.randf_range(-0.2, 0.2), 0, _rng.randf_range(-0.2, 0.2)),
			Color(0.24 + g * 0.08, 0.32 + g * 0.06, 0.12), 3)
	for i in 3:
		var base := Vector3(_rng.randf_range(-0.12, 0.12), 0, _rng.randf_range(-0.12, 0.12))
		var top := base + Vector3(_rng.randf_range(-0.06, 0.06), _rng.randf_range(1.2, 1.7), _rng.randf_range(-0.06, 0.06))
		_stem(base, top, 0.008, Color(0.35, 0.42, 0.18))
		# Cattail head.
		var hb := top - Vector3(0, 0.22, 0)
		for k in 6:
			var a0 := TAU * k / 6.0
			var a1 := TAU * (k + 1) / 6.0
			var r := 0.022
			_quad(hb + Vector3(cos(a0), 0, sin(a0)) * r, hb + Vector3(cos(a1), 0, sin(a1)) * r,
				top + Vector3(cos(a1), 0, sin(a1)) * r, top + Vector3(cos(a0), 0, sin(a0)) * r, Color(0.36, 0.22, 0.12))


func _fern() -> void:
	# A shuttlecock of arching fronds. Each frond is a thin rachis with a comb of narrow
	# leaflets (pinnae) down both sides: longest a third of the way up, shortening to the
	# tip, each swept forward and drooping a little, and tilted on its own so no two catch
	# the light alike. (It used to be one broad triangle per joint, a saw-tooth outline.)
	_h = 0.75
	var fronds := 6 if _lo else 7
	var joints := 5 if _lo else 14
	for f in fronds:
		var phi := TAU * f / fronds + _rng.randf_range(-0.25, 0.25)
		var out := Vector3(cos(phi), 0, sin(phi))
		var length := _rng.randf_range(0.55, 0.9)
		var spine: Array[Vector3] = []
		var d := (out * 0.45 + Vector3.UP).normalized()
		var p := Vector3.ZERO
		for s in joints:
			spine.append(p)
			d = (d + (out * 0.18 + Vector3.DOWN * 0.12) * (8.0 / joints)).normalized()
			p += d * length / joints
		spine.append(p)
		var g := _rng.randf()
		var wide := length * _rng.randf_range(0.2, 0.26)
		for s in range(1, spine.size()):
			var t := float(s) / (spine.size() - 1)
			var a := spine[s - 1]
			var b := spine[s]
			var dir := (b - a).normalized()
			var side := dir.cross(Vector3.UP).normalized()
			var up := side.cross(dir).normalized()
			# (no leaflets on the bare foot of the stalk)
			var w := wide * sin(PI * clampf(pow(t, 0.75) * 1.04 - 0.04, 0.0, 1.0)) if t > 0.14 else 0.0
			var half := (0.034 if _lo else 0.02) * (1.0 - t * 0.4)
			if w > 0.012:
				for sgn: float in [-1.0, 1.0]:
					var tilt := _rng.randf_range(-0.5, 0.5)
					var shade := 0.85 + 0.3 * _rng.randf() + t * 0.18
					var col := Color((0.13 + g * 0.07) * shade, (0.31 + g * 0.09) * shade, 0.07 * shade)
					var len := w * _rng.randf_range(0.86, 1.1)
					var tip: Vector3 = b + side * sgn * len * 0.82 + dir * len * 0.5 - up * len * (0.22 + 0.2 * _rng.randf())
					_tri(b - dir * half + up * half * tilt, b + dir * half - up * half * tilt, tip, col)
			if not _lo and s % 2 == 0:
				# the rachis: one thin ribbon, browner toward the foot
				var a0 := spine[s - 2]
				var rw := 0.0045 * (1.0 - t * 0.6)
				_quad(a0 - side * rw, a0 + side * rw, b + side * rw * 0.7, b - side * rw * 0.7,
					Color(0.24, 0.27, 0.1).lerp(Color(0.2, 0.32, 0.1), t))
		if not _lo and f < 2:
			# a young frond still rolled up at the heart of the plant
			var base := Vector3(out.x * 0.03, 0.0, out.z * 0.03)
			var top := base + Vector3(out.x * 0.02, 0.16 + 0.08 * _rng.randf(), out.z * 0.02)
			_stem(base, top, 0.004, Color(0.3, 0.36, 0.14))
			_tri(top + out * 0.03, top - out * 0.01 + Vector3.UP * 0.035, top - out * 0.012 - Vector3.UP * 0.012, Color(0.26, 0.4, 0.12))


func _mushrooms() -> void:
	_h = 0.18
	for m in 3:
		var c := Vector3(_rng.randf_range(-0.12, 0.12), 0, _rng.randf_range(-0.12, 0.12))
		var h := _rng.randf_range(0.06, 0.14)
		var r := _rng.randf_range(0.03, 0.06)
		_stem(c, c + Vector3(0, h, 0), r * 0.25, Color(0.88, 0.85, 0.78))
		var top := c + Vector3(0, h + r * 0.55, 0)
		for k in 8:
			var a0 := TAU * k / 8.0
			var a1 := TAU * (k + 1) / 8.0
			var e0 := c + Vector3(cos(a0) * r, h - r * 0.1, sin(a0) * r)
			var e1 := c + Vector3(cos(a1) * r, h - r * 0.1, sin(a1) * r)
			_tri(e0, e1, top, Color(1, 1, 1), 1.0)
			_tri(e0, c + Vector3(0, h - r * 0.05, 0), e1, Color(0.85, 0.78, 0.68))


func _berry_bush() -> void:
	_h = 0.55
	for b in 6:
		var phi := TAU * b / 6.0 + _rng.randf_range(-0.3, 0.3)
		var end := Vector3(cos(phi) * 0.3, _rng.randf_range(0.3, 0.55), sin(phi) * 0.3)
		_stem(Vector3.ZERO, end, 0.008, Color(0.32, 0.22, 0.14))
		# (eleven leaves a stem, of two joints each: sixteen of three were more triangles
		# than a close-up bush has, for a plant a hand high)
		for l in 11:
			var t := _rng.randf_range(0.2, 1.05)
			var p := end * t + Vector3(_rng.randfn(), _rng.randfn() * 0.5, _rng.randfn()) * 0.04
			var dir := Vector3(_rng.randfn(), 0.35, _rng.randfn()).normalized()
			var g := _rng.randf() * 0.06
			if _lo and l % 3 != 0:
				continue
			var big := 1.7 if _lo else 1.12
			_leaf_shape(p, dir, Vector3.UP, 0.13 * big, 0.055 * big, Color(0.16 + g, 0.30 + g, 0.10), 2)
		for k in 4:
			var at := end * _rng.randf_range(0.5, 1.0) + Vector3(_rng.randf_range(-0.04, 0.04), -0.02, 0)
			if _lo and k > 0:
				continue
			_blob(at, 0.02 if _lo else 0.012, Color(1, 1, 1), 1.0)


func _cushion() -> void:
	_h = 0.12
	var rings := 3
	var seg := 10
	var r := 0.22
	for i in rings:
		var t0 := float(i) / rings
		var t1 := float(i + 1) / rings
		for k in seg:
			var a0 := TAU * k / seg
			var a1 := TAU * (k + 1) / seg
			var p := func(t: float, a: float) -> Vector3:
				return Vector3(cos(a) * r * cos(t * PI * 0.5), sin(t * PI * 0.5) * 0.1, sin(a) * r * cos(t * PI * 0.5))
			_quad(p.call(t0, a0), p.call(t0, a1), p.call(t1, a1), p.call(t1, a0), Color(0.24, 0.34, 0.12))
	for f in 22:
		var a := _rng.randf() * TAU
		var d := sqrt(_rng.randf()) * r * 0.9
		var c := Vector3(cos(a) * d, 0.1 * sqrt(1.0 - pow(d / r, 2.0)) + 0.012, sin(a) * d)
		_blob(c, 0.012, Color(1, 1, 1), 1.0)


func _agave() -> void:
	_h = 0.8
	var leaves := 16
	for i in leaves:
		var phi := i * 2.39996
		var rise := lerpf(0.25, 1.2, float(i) / leaves)
		var dir := (Vector3(cos(phi), 0, sin(phi)) + Vector3.UP * rise).normalized()
		var length := _rng.randf_range(0.5, 0.8) * (1.1 - float(i) / leaves * 0.4)
		var side := dir.cross(Vector3.UP).normalized()
		var up := side.cross(dir).normalized()
		var base := Vector3.ZERO
		var mid := base + dir * length * 0.45 + Vector3.DOWN * 0.03
		var tip := base + dir * length
		var col := Color(0.38, 0.45, 0.42)
		var w := 0.06
		_quad(base - side * w * 0.7, base + side * w * 0.7, mid + side * w, mid - side * w, col)
		_tri(mid - side * w, mid + side * w, tip, Color(0.42, 0.48, 0.44))
		# A ridge so the leaf has thickness.
		_tri(base, mid + up * 0.015, tip, Color(0.32, 0.40, 0.36))


func _shrub() -> void:
	_h = 0.7
	for b in 9:
		var phi := _rng.randf() * TAU
		var end := Vector3(cos(phi) * _rng.randf_range(0.15, 0.4), _rng.randf_range(0.35, 0.7), sin(phi) * _rng.randf_range(0.15, 0.4))
		_stem(Vector3.ZERO, end, 0.006, Color(0.33, 0.27, 0.20))
		for l in 9:
			var p := end * _rng.randf_range(0.35, 1.05) + Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * 0.04
			var dir := Vector3(_rng.randfn(), _rng.randfn() * 0.5, _rng.randfn()).normalized()
			var g := _rng.randf()
			_leaf_shape(p, dir, Vector3.UP, 0.05, 0.018, Color(0.42 + g * 0.08, 0.46 + g * 0.06, 0.36), 2)


func _tuft() -> void:
	_h = 0.55
	for i in 20:
		var phi := _rng.randf() * TAU
		var dir := (Vector3(cos(phi), 0, sin(phi)) * _rng.randf_range(0.2, 0.7) + Vector3.UP).normalized()
		var g := _rng.randf()
		_blade(Vector3(cos(phi), 0, sin(phi)) * 0.03, dir, _rng.randf_range(0.3, 0.55), 0.008, Vector3.ZERO,
			Color(0.62 + g * 0.1, 0.55 + g * 0.08, 0.30), 2)


func _big_leaf() -> void:
	_h = 1.1
	var leaves := 6
	for i in leaves:
		var phi := TAU * i / leaves + _rng.randf_range(-0.2, 0.2)
		var out := Vector3(cos(phi), 0, sin(phi))
		var top := out * _rng.randf_range(0.15, 0.3) + Vector3.UP * _rng.randf_range(0.5, 0.9)
		_stem(Vector3.ZERO, top, 0.012, Color(0.20, 0.36, 0.10))
		var dir := (out + Vector3.UP * _rng.randf_range(-0.35, 0.15)).normalized()
		var up := dir.cross(out.cross(Vector3.UP)).normalized().rotated(dir, _rng.randf_range(-0.5, 0.5))
		if up.y < 0.0:
			up = -up
		var g := _rng.randf()
		_leaf_shape(top, dir, up, _rng.randf_range(0.5, 0.8), _rng.randf_range(0.12, 0.18),
			Color(0.12 + g * 0.06, 0.30 + g * 0.08, 0.09), 6)


func _red_flower() -> void:
	_h = 0.7
	for l in 10:
		var phi := _rng.randf() * TAU
		var p := Vector3(cos(phi) * 0.1, _rng.randf_range(0.1, 0.5), sin(phi) * 0.1)
		_leaf_shape(p, Vector3(cos(phi), 0.2, sin(phi)).normalized(), Vector3.UP, 0.14, 0.06, Color(0.08, 0.26, 0.06), 3)
	for f in 3:
		var phi := _rng.randf() * TAU
		var c := Vector3(cos(phi) * 0.12, _rng.randf_range(0.45, 0.68), sin(phi) * 0.12)
		_stem(Vector3(c.x * 0.3, 0, c.z * 0.3), c, 0.005, Color(0.2, 0.32, 0.1))
		for k in 5:
			var a := TAU * k / 5.0 + phi
			var dir := Vector3(cos(a), 0.45, sin(a)).normalized()
			_leaf_shape(c, dir, Vector3.UP, 0.07, 0.035, Color(1, 1, 1), 2, 1.0)
		_blob(c + Vector3(0, 0.02, 0), 0.01, Color(0.95, 0.85, 0.3))


func _lily() -> void:
	_h = 0.05
	for p in 3:
		var c := Vector3(_rng.randf_range(-0.4, 0.4), 0.0, _rng.randf_range(-0.4, 0.4))
		var r := _rng.randf_range(0.14, 0.24)
		var notch := _rng.randf() * TAU
		var seg := 12
		for k in seg:
			var a0 := notch + 0.35 + (TAU - 0.5) * k / seg
			var a1 := notch + 0.35 + (TAU - 0.5) * (k + 1) / seg
			var g := _rng.randf() * 0.05
			_tri(c, c + Vector3(cos(a0), 0, sin(a0)) * r, c + Vector3(cos(a1), 0, sin(a1)) * r,
				Color(0.18 + g, 0.36 + g, 0.12))
	if _rng.randf() < 0.9:
		var c := Vector3(0.1, 0.02, -0.05)
		for k in 8:
			var a := TAU * k / 8.0
			_leaf_shape(c, Vector3(cos(a), 0.55, sin(a)).normalized(), Vector3.UP, 0.07, 0.03, Color(1, 1, 1), 2, 1.0)
		_blob(c + Vector3(0, 0.03, 0), 0.015, Color(0.95, 0.85, 0.25))


## A little group of rocks: one main stone and a few pebbles. Each starts as
## an icosphere, gets cut by a few random planes (the flat fractured faces
## real rocks have), squashed so it lies flat, roughened with noise and sunk
## partly into the ground. Vertex COLOR.r = height above the ground (for
## the dirt line in the stone shader), COLOR.g = per-rock random.
func _stones() -> void:
	_h = 1.0
	var noise := FastNoiseLite.new()
	noise.seed = 3
	noise.frequency = 2.2
	noise.fractal_octaves = 3
	var count := 1 + _rng.randi_range(2, 4)
	for s in count:
		var main := s == 0
		var r := _rng.randf_range(0.22, 0.42) if main else _rng.randf_range(0.04, 0.11)
		var c := Vector3.ZERO if main else Vector3(_rng.randf_range(-0.5, 0.5), 0, _rng.randf_range(-0.5, 0.5))
		var ico := _icosphere((1 if main else 0) if _lo else (2 if main else 1))
		var verts: PackedVector3Array = ico[0]
		var tris: PackedInt32Array = ico[1]
		var planes := []
		for k in (4 if main else 2):
			var n := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.3, 1), _rng.randf_range(-1, 1)).normalized()
			planes.append([n, _rng.randf_range(0.55, 0.85)])
		var squash := Vector3(_rng.randf_range(0.8, 1.25), _rng.randf_range(0.45, 0.7), _rng.randf_range(0.8, 1.25))
		var rot := _rng.randf() * TAU
		var sink := _rng.randf_range(0.18, 0.35)
		var rnd := _rng.randf()
		for vi in verts.size():
			var v := verts[vi]
			v *= 1.0 + noise.get_noise_3dv(v * 1.3 + Vector3(s * 11, 0, 0)) * 0.22
			for pl in planes:
				var n: Vector3 = pl[0]
				var over := v.dot(n) - float(pl[1])
				if over > 0.0:
					v -= n * over
			v = (v * squash).rotated(Vector3.UP, rot)
			v.y -= sink * squash.y
			verts[vi] = c + v * r
		# Smooth normals (averaged over the faces around each vertex).
		var normals := PackedVector3Array()
		normals.resize(verts.size())
		for t in range(0, tris.size(), 3):
			var a := verts[tris[t]]
			var b := verts[tris[t + 1]]
			var cc := verts[tris[t + 2]]
			var fn := (b - a).cross(cc - a)
			for k in 3:
				normals[tris[t + k]] += fn
		for t in range(0, tris.size(), 3):
			# Skip triangles entirely below ground.
			if verts[tris[t]].y < -0.02 and verts[tris[t + 1]].y < -0.02 and verts[tris[t + 2]].y < -0.02:
				continue
			for k in [0, 2, 1]:
				var vi := tris[t + k]
				var nn := normals[vi].normalized()
				if nn.dot(verts[vi] - c) < 0.0:
					nn = -nn
				_st.set_normal(nn)
				_st.set_color(Color(clampf(verts[vi].y / 0.25, 0.0, 1.0), rnd, 0.0))
				_st.set_uv(Vector2(1.0, 0.0))
				_st.add_vertex(verts[vi])


## Unit icosphere: [vertices, triangle indices].
static func _icosphere(subdiv: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var verts: Array[Vector3] = []   # an Array so the lambda below can grow it
	for v in [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
			Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
			Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]:
		verts.append(v.normalized())
	var tris := PackedInt32Array([0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4,
		11, 10, 2, 10, 7, 6, 7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11,
		6, 2, 10, 8, 6, 7, 9, 8, 1])
	for s in subdiv:
		var mids := {}
		var out := PackedInt32Array()
		var mid := func(a: int, b: int) -> int:
			var key := mini(a, b) * 100000 + maxi(a, b)
			if mids.has(key):
				return mids[key]
			verts.append(((verts[a] + verts[b]) * 0.5).normalized())
			mids[key] = verts.size() - 1
			return verts.size() - 1
		for i in range(0, tris.size(), 3):
			var a := tris[i]
			var b := tris[i + 1]
			var c := tris[i + 2]
			var ab: int = mid.call(a, b)
			var bc: int = mid.call(b, c)
			var ca: int = mid.call(c, a)
			out.append_array(PackedInt32Array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca]))
		tris = out
	return [PackedVector3Array(verts), tris]


func _umbel() -> void:
	_h = 0.62
	var top := Vector3(0, _h, 0)
	_stem(Vector3.ZERO, top, 0.0035, Color(0.18, 0.30, 0.09))
	for i in 2:
		var a := _rng.randf() * TAU
		_leaf_shape(Vector3(0, 0.15 + i * 0.12, 0), Vector3(cos(a), 0.25, sin(a)).normalized(), Vector3.UP, 0.15, 0.025,
			Color(0.18, 0.30, 0.09), 3)
	for i in 30:
		var r := sqrt(_rng.randf()) * 0.055
		var a := _rng.randf() * TAU
		if _lo and i % 3 != 0:
			continue
		_blob(top + Vector3(cos(a) * r, 0.02 - r * r * 4.0, sin(a) * r), 0.014 if _lo else 0.008, Color(1, 1, 1), 1.0)


func _seed_head() -> void:
	_h = 0.85
	var top := Vector3(0.04, _h, 0)
	_stem(Vector3.ZERO, top, 0.0025, Color(0.42, 0.40, 0.22))
	var tip := top + Vector3(0.05, 0.11, 0)
	for a in [0.0, PI / 3.0, PI * 2.0 / 3.0]:
		var sd := Vector3(0, 0, 1).rotated(Vector3.UP, a) * 0.011
		var mid := top.lerp(tip, 0.45)
		_tri(top, mid + sd, tip, Color(0.62, 0.52, 0.32))
		_tri(top, tip, mid - sd, Color(0.58, 0.48, 0.30))


func _bell() -> void:
	_h = 0.42
	var top := Vector3(0, _h, 0)
	_stem(Vector3.ZERO, top, 0.003, Color(0.18, 0.30, 0.09))
	for b in 3:
		var a := TAU * b / 3.0
		var dir := Vector3(cos(a), 0, sin(a))
		var hang := top + dir * 0.035 - Vector3(0, 0.03 + b * 0.05, 0)
		var stalk := top - Vector3(0, b * 0.05, 0)
		_tri(stalk, hang, stalk + Vector3(0, -0.01, 0), Color(0.18, 0.30, 0.09))
		for i in 5:
			var p0 := TAU * i / 5.0
			var p1 := TAU * (i + 1) / 5.0
			var r := 0.016
			var rim0 := hang + Vector3(cos(p0) * r, -0.028, sin(p0) * r)
			var rim1 := hang + Vector3(cos(p1) * r, -0.028, sin(p1) * r)
			var flare := hang + Vector3(cos((p0 + p1) * 0.5) * r * 1.5, -0.034, sin((p0 + p1) * 0.5) * r * 1.5)
			_tri(hang, rim0, rim1, Color(1, 1, 1), 1.0)
			_tri(rim0, flare, rim1, Color(1, 1, 1), 1.0)


func _forb() -> void:
	_h = 0.18
	for i in 9:
		var a := TAU * i / 9.0 + _rng.randf_range(-0.2, 0.2)
		var dir := Vector3(cos(a), _rng.randf_range(0.25, 0.7), sin(a)).normalized()
		var g := _rng.randf()
		_leaf_shape(Vector3(0, 0.005, 0), dir, Vector3.UP, _rng.randf_range(0.07, 0.15), 0.04,
			Color(0.14 + g * 0.06, 0.26 + g * 0.08, 0.07), 3)


# --------------------------------------------------------------------------
# Shared shapes
# --------------------------------------------------------------------------

## A rounded cap or bulb: a lat-long dome from `c` upward (`h` tall,
## `r` wide); `squash` < 1 flattens, `full` closes it into a sphere.
func _dome(c: Vector3, r: float, h: float, col: Color, part: float, full := false, rings := 4, sides := 8) -> void:
	if _lo:
		# (the far version of any plant: rounder things in fewer facets)
		rings = maxi(1, rings - 1)
		sides = maxi(4, int(sides * 0.6))
	_centre = c + Vector3.UP * h * (0.5 if full else 0.0)
	var start := -rings if full else 0
	for i in range(start, rings):
		var a0 := float(i) / rings * PI * 0.5
		var a1 := float(i + 1) / rings * PI * 0.5
		for k in sides:
			var b0 := TAU * k / sides
			var b1 := TAU * (k + 1) / sides
			var p00 := c + Vector3(cos(b0) * cos(a0) * r, sin(a0) * h + (h if full else 0.0), sin(b0) * cos(a0) * r)
			var p01 := c + Vector3(cos(b1) * cos(a0) * r, sin(a0) * h + (h if full else 0.0), sin(b1) * cos(a0) * r)
			var p10 := c + Vector3(cos(b0) * cos(a1) * r, sin(a1) * h + (h if full else 0.0), sin(b0) * cos(a1) * r)
			var p11 := c + Vector3(cos(b1) * cos(a1) * r, sin(a1) * h + (h if full else 0.0), sin(b1) * cos(a1) * r)
			_tri(p00, p10, p01, col, part, true)
			_tri(p01, p10, p11, col, part, true)


## A tapering tube along `pts` (stems, tendrils).
func _tube_pts(pts: Array, r0: float, r1: float, col: Color, part := 0.0, sides := 5) -> void:
	if _lo:
		# (the far version: three sides, and every other joint of a long stem)
		sides = 3
		if pts.size() == 3 and r0 <= 0.02:
			pts = [pts[0], pts[2]]      # (a thin twig or stalk: its one bend is not seen from there)
		if pts.size() > 4:
			var thin := []
			for i in range(0, pts.size() - 1, 2):
				thin.append(pts[i])
			thin.append(pts[-1])
			pts = thin
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var d := (b - a).normalized()
		var s1 := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
		var s2 := d.cross(s1)
		var ra := lerpf(r0, r1, float(i) / (pts.size() - 1))
		var rb := lerpf(r0, r1, float(i + 1) / (pts.size() - 1))
		_centre = (a + b) * 0.5
		for k in sides:
			var t0 := TAU * k / sides
			var t1 := TAU * (k + 1) / sides
			var o0 := s1 * cos(t0) + s2 * sin(t0)
			var o1 := s1 * cos(t1) + s2 * sin(t1)
			_tri(a + o0 * ra, b + o0 * rb, a + o1 * ra, col, part, true)
			_tri(a + o1 * ra, b + o0 * rb, b + o1 * rb, col, part, true)


# --------------------------------------------------------------------------
# Plants that grow nowhere on Earth. Parts marked 2 glow (3: glow faintly), in the
# layer's tint.
# --------------------------------------------------------------------------

## Glowcaps: a cluster of slender mushrooms with conical caps whose gills
## and rims glow at night.
func _glowcap() -> void:
	_h = 0.5
	for i in _rng.randi_range(4, 7):
		var base := Vector3(_rng.randfn() * 0.12, 0, _rng.randfn() * 0.12)
		var hh := _rng.randf_range(0.14, 0.42)
		var top := base + Vector3(_rng.randf_range(-0.03, 0.03), hh, _rng.randf_range(-0.03, 0.03))
		_tube_pts([base, base.lerp(top, 0.5) + Vector3(0.01, 0, 0), top], 0.012, 0.007, Color(0.75, 0.78, 0.82), 0.0, 4)
		var cr := hh * _rng.randf_range(0.18, 0.28)
		# Glowing gills under the cap, then the cap.
		_dome(top - Vector3.UP * cr * 0.15, cr * 0.95, -cr * 0.25, Color(1, 1, 1), 2.0, false, 2, 8)
		_dome(top - Vector3.UP * cr * 0.15, cr, cr * 1.1, Color(0.62, 0.58, 0.72), 1.0, false, 3, 8)


## Coilferns: stiff stems that unroll into tight spirals at the top.
func _coilfern() -> void:
	_h = 0.8
	for i in _rng.randi_range(5, 8):
		var a := _rng.randf() * TAU
		var out := Vector3(cos(a), 0, sin(a))
		var hh := _rng.randf_range(0.35, 0.75)
		var pts := []
		var base := out * _rng.randf_range(0.0, 0.08)
		for k in 7:
			var t := k / 6.0
			pts.append(base + out * t * hh * 0.25 + Vector3.UP * t * hh)
		# The coil: a shrinking spiral turning outward then back.
		var c := pts[-1] as Vector3
		var rr := hh * 0.14
		for k in 14:
			var t := float(k + 1) / 14.0
			var ang := t * TAU * 1.6
			var r := rr * (1.0 - t * 0.8)
			pts.append(c + out * (r * sin(ang)) + Vector3.UP * (r * (1.0 - cos(ang))))
		_tube_pts(pts, 0.012, 0.004, Color(0.20, 0.42, 0.30), 0.0, 4)
		# Small leaflets along the lower stem.
		for k in 4:
			var p := (pts[1 + k] as Vector3)
			var side := out.cross(Vector3.UP).normalized() * (1.0 if k % 2 == 0 else -1.0)
			_leaf_shape(p, (side + Vector3.UP * 0.4).normalized(), Vector3.UP, hh * 0.18, hh * 0.04, Color(0.18, 0.36, 0.30), 3)
		# Glowing tip.
		_blob(pts[-1], 0.012, Color(1, 1, 1), 2.0)


## Crystalbloom: a cluster of translucent faceted shards growing from the
## ground, faintly lit from within.
func _crystal() -> void:
	_h = 0.6
	# (part 3: the plant shader dims crystals' glow, `crystal_glow`; at night
	# they lit the creepy forest like lamps)
	for i in _rng.randi_range(5, 9):
		var dir := (Vector3(_rng.randfn() * 0.35, 1.0, _rng.randfn() * 0.35)).normalized()
		var base := Vector3(_rng.randfn() * 0.08, -0.02, _rng.randfn() * 0.08)
		var L := _rng.randf_range(0.12, 0.5)
		var w := L * _rng.randf_range(0.12, 0.2)
		var side := dir.cross(Vector3.RIGHT).normalized()
		var side2 := dir.cross(side).normalized()
		var tip := base + dir * L
		var shoulder := base + dir * L * 0.8
		_centre = base + dir * L * 0.4
		var ring := []
		for k in 6:
			var a := TAU * k / 6.0
			ring.append(side * cos(a) * w + side2 * sin(a) * w)
		for k in 6:
			var o0: Vector3 = ring[k]
			var o1: Vector3 = ring[(k + 1) % 6]
			_tri(base + o0, shoulder + o0, base + o1, Color(0.8, 0.8, 0.8), 3.0, true)
			_tri(base + o1, shoulder + o0, shoulder + o1, Color(0.8, 0.8, 0.8), 3.0, true)
			_tri(shoulder + o0, tip, shoulder + o1, Color(0.8, 0.8, 0.8), 3.0, true)


## Bulbpods: soft stalks bowing under swollen translucent pods that glow.
func _bulbpod() -> void:
	_h = 0.9
	for i in _rng.randi_range(3, 5):
		var a := _rng.randf() * TAU
		var out := Vector3(cos(a), 0, sin(a))
		var hh := _rng.randf_range(0.35, 0.8)
		var top := out * hh * 0.35 + Vector3.UP * hh
		var mid := out * hh * 0.08 + Vector3.UP * hh * 0.6
		_tube_pts([Vector3.ZERO, mid, top], 0.018, 0.01, Color(0.30, 0.34, 0.22), 0.0, 5)
		var pr := hh * _rng.randf_range(0.1, 0.16)
		_dome(top - Vector3.UP * pr * 2.0, pr, pr, Color(1, 1, 1), 2.0, true, 3, 8)
	# A rosette of broad leaves at the base.
	for k in 5:
		var a := TAU * k / 5.0 + _rng.randf() * 0.4
		_leaf_shape(Vector3(0, 0.02, 0), Vector3(cos(a), 0.25, sin(a)).normalized(), Vector3.UP, 0.32, 0.08,
			Color(0.26, 0.30, 0.20), 5)


# --------------------------------------------------------------------------
# What lies about on the ground. None of it is greenery, so its parts are marked 1 (kept
# out of the biome's turning of greens) and coloured by the layer's two tints.
# --------------------------------------------------------------------------

## Fallen sticks and flakes of bark on the forest floor.
func _twigs() -> void:
	_h = 1.0
	for st in 5:
		var a := Vector3(_rng.randf_range(-0.55, 0.55), 0.014, _rng.randf_range(-0.55, 0.55))
		var ang := _rng.randf() * TAU
		var length := _rng.randf_range(0.22, 0.7)
		var dir := Vector3(cos(ang), 0, sin(ang))
		var side := Vector3(-dir.z, 0, dir.x)
		var col := Color(0.3, 0.22, 0.15).lerp(Color(0.46, 0.4, 0.33), _rng.randf())
		var mid := a + dir * length * 0.5 + side * _rng.randf_range(-0.04, 0.04) + Vector3(0, 0.012, 0)
		var tip := a + dir * length
		var r0 := _rng.randf_range(0.007, 0.014)
		_tube_pts([a, mid, tip], r0, r0 * 0.45, col, 1.0, 4)
		if st % 2 == 0:
			_tube_pts([mid, mid + (dir * 0.6 + side * (1.0 if st % 4 == 0 else -1.0)).normalized() * length * 0.35], r0 * 0.6, r0 * 0.25, col, 1.0, 3)
	# flakes of bark
	for f in 3:
		var c := Vector3(_rng.randf_range(-0.5, 0.5), 0.008, _rng.randf_range(-0.5, 0.5))
		var ang := _rng.randf() * TAU
		var d := Vector3(cos(ang), 0, sin(ang)) * _rng.randf_range(0.03, 0.06)
		var sd := Vector3(-d.z, 0, d.x) * 0.5
		_quad(c - d - sd, c - d + sd, c + d + sd + Vector3(0, 0.012, 0), c + d - sd, Color(0.28, 0.21, 0.16), 1.0)


## Last year's leaves: curled, dry, in every brown between rust and straw.
func _leaf_litter() -> void:
	_h = 1.0
	for l in 11:
		var c := Vector3(_rng.randf_range(-0.6, 0.6), 0.01 + _rng.randf() * 0.012, _rng.randf_range(-0.6, 0.6))
		var ang := _rng.randf() * TAU
		var length := _rng.randf_range(0.05, 0.1)
		var w := length * _rng.randf_range(0.5, 0.75)
		var d := Vector3(cos(ang), 0, sin(ang))
		var sd := Vector3(-d.z, 0, d.x)
		var curl := Vector3(0, _rng.randf_range(0.0, 0.025), 0)
		var col := Color(1.0, 0.92, 0.75).lerp(Color(0.55, 0.42, 0.34), _rng.randf())
		var a := c - d * length * 0.5
		var b := c + d * length * 0.5 + curl
		var lft := c - sd * w * 0.5 + curl * 0.6
		var rgt := c + sd * w * 0.5 + curl * 0.3
		_tri(a, lft, c + Vector3(0, -0.004, 0), col, 1.0)
		_tri(lft, b, c + Vector3(0, -0.004, 0), col, 1.0)
		_tri(b, rgt, c + Vector3(0, -0.004, 0), col * Color(0.9, 0.9, 0.9), 1.0)
		_tri(rgt, a, c + Vector3(0, -0.004, 0), col * Color(0.9, 0.9, 0.9), 1.0)


## Cones dropped under conifers.
func _cones() -> void:
	_h = 1.0
	for k in 3:
		var c := Vector3(_rng.randf_range(-0.4, 0.4), 0.022, _rng.randf_range(-0.4, 0.4))
		var ang := _rng.randf() * TAU
		var d := Vector3(cos(ang), 0, sin(ang))
		var length := _rng.randf_range(0.05, 0.085)
		var col := Color(1.0, 0.95, 0.9).lerp(Color(0.7, 0.62, 0.55), _rng.randf())
		# an egg shape lying on its side, with the scales as ridges
		var pts := []
		for q in 5:
			var t := float(q) / 4.0
			pts.append(c + d * (t - 0.5) * length)
		for q in 4:
			var r0 := 0.021 * sin(PI * (0.12 + 0.88 * float(q) / 4.0)) + 0.004
			var r1 := 0.021 * sin(PI * (0.12 + 0.88 * float(q + 1) / 4.0)) + 0.004
			_tube_pts([pts[q], pts[q + 1]], r0 * (1.15 if q % 2 == 0 else 1.0), r1, col, 1.0, 6)


## Shells and tide-worn pebbles on a beach.
func _shells() -> void:
	_h = 1.0
	for k in 5:
		var c := Vector3(_rng.randf_range(-0.5, 0.5), 0.0, _rng.randf_range(-0.5, 0.5))
		var r := _rng.randf_range(0.012, 0.03)
		var col := Color(1, 1, 1).lerp(Color(0.8, 0.78, 0.74), _rng.randf())
		_dome(c, r, r * _rng.randf_range(0.35, 0.6), col, 1.0, false, 2, 6)


## Seaweed thrown up along the strand line, drying dark.
func _wrack() -> void:
	_h = 1.0
	for k in 6:
		var a := Vector3(_rng.randf_range(-0.45, 0.45), 0.012, _rng.randf_range(-0.45, 0.45))
		var ang := _rng.randf() * TAU
		var col := Color(1, 1, 1).lerp(Color(0.6, 0.6, 0.6), _rng.randf())
		var w := _rng.randf_range(0.012, 0.03)
		var prev := a
		var pd := Vector3(cos(ang), 0, sin(ang))
		for sg in 4:
			ang += _rng.randf_range(-0.9, 0.9)
			var d := Vector3(cos(ang), 0, sin(ang))
			var nxt := prev + d * _rng.randf_range(0.07, 0.14) + Vector3(0, _rng.randf_range(-0.004, 0.012), 0)
			var s0 := Vector3(-pd.z, 0, pd.x) * w
			var s1 := Vector3(-d.z, 0, d.x) * w * 0.8
			_quad(prev - s0, prev + s0, nxt + s1, nxt - s1, col, 1.0)
			prev = nxt
			pd = d
			w *= 0.8


## Moss in low cushions, on stone and in the shade of a wood.
func _moss() -> void:
	_h = 1.0
	for k in 4:
		var c := Vector3(_rng.randf_range(-0.3, 0.3), -0.01, _rng.randf_range(-0.3, 0.3))
		var r := _rng.randf_range(0.08, 0.2)
		var col := Color(0.2, 0.34, 0.1).lerp(Color(0.36, 0.46, 0.14), _rng.randf())
		_dome(c, r, r * _rng.randf_range(0.22, 0.4), col, 0.0, false, 2, 7)


## Dandelions: a flat rosette of toothed leaves, yellow heads, and here and there a clock of seeds.
func _dandelion() -> void:
	_h = 0.24
	for l in 7:
		var ang := TAU * l / 7.0 + _rng.randf_range(-0.3, 0.3)
		var d := Vector3(cos(ang), 0.12, sin(ang)).normalized()
		_leaf_shape(Vector3(0, 0.01, 0), d, Vector3.UP, _rng.randf_range(0.08, 0.14), 0.022, Color(0.22, 0.42, 0.12), 2 if _lo else 4)
	for f in 2:
		var top := Vector3(_rng.randf_range(-0.04, 0.04), _rng.randf_range(0.1, 0.22), _rng.randf_range(-0.04, 0.04))
		_stem(Vector3.ZERO, top, 0.004, Color(0.45, 0.55, 0.25))
		_dome(top, 0.02, 0.011, Color(1, 1, 1), 1.0, f == 1, 1 if _lo else 2, 5 if _lo else 7)


## Dry brush: a bare, twiggy bush bleached by sun and wind.
func _deadbrush() -> void:
	_h = 0.6
	for st in 7:
		var ang := TAU * st / 7.0 + _rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(ang), 0, sin(ang))
		var col := Color(1, 1, 1).lerp(Color(0.75, 0.72, 0.68), _rng.randf())
		var h := _rng.randf_range(0.3, 0.6)
		var p0 := out * 0.03
		var p1 := out * _rng.randf_range(0.12, 0.2) + Vector3(0, h * 0.5, 0)
		var p2 := out * _rng.randf_range(0.2, 0.34) + Vector3(0, h, 0)
		_tube_pts([p0, p1, p2], 0.009, 0.003, col, 1.0, 3)
		var side := Vector3(-out.z, 0, out.x)
		for tw in 2:
			var sgn := 1.0 if tw == 0 else -1.0
			_tube_pts([p1, p1 + (out * 0.5 + side * sgn + Vector3(0, 0.9, 0)).normalized() * h * 0.45], 0.005, 0.002, col, 1.0, 3)

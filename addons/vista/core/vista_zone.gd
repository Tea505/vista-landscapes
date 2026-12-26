@tool
class_name VistaZone
extends Resource
## A zone you define yourself: what the ground is made of, how much grass and how many trees,
## and any plant layers you add. Paint it with the Zones tab.

@export var name: String = "My zone":
	set(v): name = v; emit_changed()
## Colour on the overview map and while painting.
@export var color: Color = Color(0.9, 0.4, 0.8):
	set(v): color = v; emit_changed()
@export_group("Ground")
@export_range(0.0, 1.0, 0.01) var grass: float = 0.6:
	set(v): grass = v; emit_changed()
@export_range(0.0, 1.0, 0.01) var forest_floor: float = 0.0:
	set(v): forest_floor = v; emit_changed()
@export_range(0.0, 1.0, 0.01) var rock: float = 0.0:
	set(v): rock = v; emit_changed()
@export_range(0.0, 1.0, 0.01) var dirt: float = 0.2:
	set(v): dirt = v; emit_changed()
@export_range(0.0, 1.0, 0.01) var sand: float = 0.0:
	set(v): sand = v; emit_changed()
@export_range(0.0, 1.0, 0.01) var gravel: float = 0.0:
	set(v): gravel = v; emit_changed()
@export_range(0.0, 1.0, 0.01) var snow: float = 0.0:
	set(v): snow = v; emit_changed()
@export_range(0.0, 1.0, 0.01) var dry_soil: float = 0.0:
	set(v): dry_soil = v; emit_changed()
@export_group("Growth")
## Grass coverage (0 to 1).
@export_range(0.0, 1.0, 0.01) var grass_cover: float = 0.8:
	set(v): grass_cover = v; emit_changed()
## Built-in trees (0 none, 1 a forest).
@export_range(0.0, 2.0, 0.01) var trees: float = 0.0:
	set(v): trees = v; emit_changed()
@export_range(0.0, 1.0, 0.01) var conifer_share: float = 0.5:
	set(v): conifer_share = v; emit_changed()
## Which built-in trees grow here (names from VistaTrees, such as "oak" or "bald cypress").
## Empty: the landscape's own choice.
@export var tree_kinds: PackedStringArray = PackedStringArray():
	set(v): tree_kinds = v; emit_changed()
@export_range(0.0, 2.0, 0.01) var shrubs: float = 0.2:
	set(v): shrubs = v; emit_changed()
@export_range(0.0, 2.0, 0.01) var rocks: float = 0.1:
	set(v): rocks = v; emit_changed()
@export var plant_layers: Array[VistaPlantLayer] = []:
	set(v):
		plant_layers = v
		for l in plant_layers:
			if l and not l.changed.is_connected(emit_changed):
				l.changed.connect(emit_changed)
		emit_changed()


func to_data() -> Dictionary:
	var layers := []
	for l in plant_layers:
		layers.append(l.to_data() if l else {})
	return {"weights": [grass, forest_floor, rock, dirt, sand, gravel, snow, dry_soil], "grass_cover": grass_cover,
		"trees": trees, "conifer_share": conifer_share, "tree_kinds": tree_kinds, "shrubs": shrubs, "rocks": rocks, "layers": layers,
		"color": color}

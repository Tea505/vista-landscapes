@tool
class_name VistaPlantLayer
extends Resource
## One kind of plant (or rock, or anything) scattered inside a custom zone.

## A Mesh, or a .tscn/.glb scene (its first mesh is used, with its own materials).
@export var mesh: Resource:
	set(v): mesh = v; emit_changed()
## How many per 100 square metres.
@export_range(0.0, 400.0, 0.1) var density: float = 4.0:
	set(v): density = v; emit_changed()
@export_range(0.05, 10.0, 0.01) var min_scale: float = 0.8:
	set(v): min_scale = v; emit_changed()
@export_range(0.05, 10.0, 0.01) var max_scale: float = 1.2:
	set(v): max_scale = v; emit_changed()
## Steeper ground than this (degrees) gets none.
@export_range(0.0, 90.0, 1.0) var max_slope: float = 35.0:
	set(v): max_slope = v; emit_changed()
## 0 grows straight up, 1 leans with the slope.
@export_range(0.0, 1.0, 0.01) var align_to_slope: float = 0.0:
	set(v): align_to_slope = v; emit_changed()
## 0 spreads evenly, 1 grows in clumps.
@export_range(0.0, 1.0, 0.01) var clumping: float = 0.3:
	set(v): clumping = v; emit_changed()
## How far into the ground to set each one, in metres.
@export_range(0.0, 3.0, 0.01) var sink: float = 0.05:
	set(v): sink = v; emit_changed()
@export_range(10.0, 3000.0, 1.0) var draw_distance: float = 250.0:
	set(v): draw_distance = v; emit_changed()
@export var cast_shadows: bool = true:
	set(v): cast_shadows = v; emit_changed()


func to_data() -> Dictionary:
	return {"density": density, "min_scale": min_scale, "max_scale": max_scale, "max_slope": max_slope,
		"align": align_to_slope, "clumping": clumping, "sink": sink}

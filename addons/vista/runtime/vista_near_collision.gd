class_name VistaNearCollision
extends StaticBody3D
## Tree trunks, rocks and other things that stand in the way, with collision only near the
## player (and any other node you ask for with VistaLandscape.collide_near).
##
## On a big map there are hundreds of thousands of them, and a collision shape for each
## takes long to make and much memory to hold, though only the few beside a body ever
## matter. This keeps a note of every one and makes the shapes for the ground within
## `reach` metres of each watched spot, a square of ground at a time, and frees them when
## the spot has moved on. A shape made here carries the same "harvest" and "origin" notes
## as those made for the whole map, so gathering works the same.

## The ground is handled in squares this wide, in metres.
const CELL := 32.0

## Shapes exist within this many metres of each watched spot.
var reach := 60.0
## Returns the watched spots (Array of Vector3, in this body's own space).
var spots_fn: Callable
## Returns true for a thing that has been gathered: (origin: Vector3) -> bool.
var gone_fn: Callable

var _notes := {}
var _made := {}
var _wait := 0.0


## Notes one thing: its shape, where it stands, its scale, what it is when gathered ("" if
## it cannot be) and the spot it is known by.
func note(shape: Shape3D, at: Vector3, scl: Vector3, kind: String, origin: Vector3) -> void:
	var key := Vector2i(int(floor(at.x / CELL)), int(floor(at.z / CELL)))
	if not _notes.has(key):
		_notes[key] = []
	(_notes[key] as Array).append([shape, at, scl, kind, origin])


## How many things are noted, and how many have a shape just now.
func counts() -> Vector2i:
	var all := 0
	for k in _notes:
		all += (_notes[k] as Array).size()
	var live := 0
	for k in _made:
		live += (_made[k] as Array).size()
	return Vector2i(all, live)


func _ready() -> void:
	refresh()


func _physics_process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = 0.2
		refresh()


## Makes the shapes near the watched spots and frees those left behind. Runs by itself
## five times a second; call it after moving a watched node a long way at once.
func refresh() -> void:
	if not spots_fn.is_valid():
		return
	var want := {}
	var span := int(ceil(reach / CELL))
	for sp in spots_fn.call():
		var p: Vector3 = sp
		var c := Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))
		for dj in range(-span, span + 1):
			for di in range(-span, span + 1):
				var key := c + Vector2i(di, dj)
				if not _notes.has(key):
					continue
				# (the nearest point of the square to the spot)
				var nx := clampf(p.x, key.x * CELL, (key.x + 1) * CELL)
				var nz := clampf(p.z, key.y * CELL, (key.y + 1) * CELL)
				if Vector2(nx - p.x, nz - p.z).length() <= reach:
					want[key] = true
	for key in want:
		if _made.has(key):
			continue
		var nodes := []
		for e in _notes[key]:
			if gone_fn.is_valid() and gone_fn.call(e[4]):
				continue
			var cs := CollisionShape3D.new()
			cs.shape = e[0]
			cs.position = e[1]
			cs.scale = e[2]
			if e[3] != "":
				cs.set_meta("harvest", e[3])
				cs.set_meta("origin", e[4])
			add_child(cs)
			nodes.append(cs)
		_made[key] = nodes
	for key in _made.keys():
		if not want.has(key):
			for cs in _made[key]:
				if is_instance_valid(cs):
					(cs as Node).queue_free()
			_made.erase(key)

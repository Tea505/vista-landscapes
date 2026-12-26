class_name VistaPlayer
extends RefCounted
## Puts YOUR character into a landscape. Vista has no character of its own: how a player
## moves, looks and sounds is your game's business. Make a scene whose root is a Node3D (a
## CharacterBody3D with a Camera3D, say), write its script, and give the scene to the
## landscape as its Player Scene.
##
## What Vista does with it when the game starts, if the running scene has no camera yet:
##   1. makes one instance and adds it under the landscape,
##   2. stands it on the start point (the place named "Start", else a clear spot; or
##      where the editor's Walk it button asked),
##   3. calls vista_spawned(landscape) on it, if your script has that method,
##   4. follows it: grass parts round it, it leaves trails, the minimap and sounds
##      centre on it.
##
## What your script can ask the landscape (a VistaLandscape, a baked landscape or a world
## streamer all answer these):
##   height_at(x, z), water_surface_at(x, z), surface_at(local_pos) -> "grass", "rock", …
##   sound_for("step_grass") / sound_level(id)     the sounds attached on the Sounds panel
##   harvest_kind(ray_hit) / harvest_hit(ray_hit)             picking up rocks
##   dig(world_pos, radius, depth)                 changing the ground
##   spawn_point()                                 where to stand a character
## VistaHud is there if you want the crosshair, the prompt line and the compass.
##
## Without a Player Scene nothing is spawned: put your character in the scene yourself and
## call landscape.track_player(it). The demo project's res://player/ is a worked example.


## Makes the character and stands it at `at` (in the host's space), facing `yaw`.
## Returns it, or null when there is no scene to make.
static func spawn(host: Node3D, scene: PackedScene, at: Vector3, yaw: float = 0.0) -> Node3D:
	if scene == null:
		return null
	var made := scene.instantiate()
	if not (made is Node3D):
		push_warning("Vista: the Player Scene's root must be a Node3D (a CharacterBody3D, for instance).")
		made.free()
		return null
	var p := made as Node3D
	p.name = "Player"
	host.add_child(p)
	p.position = at
	p.rotation.y = yaw
	if p.has_method("vista_spawned"):
		p.call("vista_spawned", host)
	return p


## With no character and no camera the game would show nothing at all: this puts a still
## camera over the start point and says what is missing.
static func lookout(host: Node3D, at: Vector3) -> Camera3D:
	push_warning("Vista: this scene has no camera and the landscape has no Player Scene. Showing a still view. Give the landscape a Player Scene (your own character), or add your character to the scene.")
	var cam := Camera3D.new()
	cam.name = "Lookout"
	cam.far = 6000.0
	host.add_child(cam)
	cam.position = at + Vector3(0.0, 28.0, 46.0)
	cam.look_at(host.global_transform * (at + Vector3(0.0, 2.0, 0.0)))
	cam.current = true
	return cam

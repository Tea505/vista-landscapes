class_name VistaLoading
extends Node
## Shows YOUR loading screen while a landscape (or an endless world) builds when the game
## starts. Vista has no loading screen of its own: set the landscape's or the world
## streamer's `loading_screen_scene` to a scene you made, and this node puts it on top of
## the game and keeps it informed.
##
## What your scene gets (all optional, it works with any root node):
##   source    a property on your root: set to the VistaLandscape or VistaWorldStreamer
##             being built (its `progress` 0..1 and `status` text, `build_finished` signal)
##   title     a property on your root: the landscape's name, such as "Temperate forest"
##   vista_progress(fraction: float, status: String)
##             a method on your root: called every frame while the world builds
##   vista_finished()
##             a method on your root: called when the world is ready. Fade out if you like,
##             then free your screen (queue_free). Without this method Vista frees it.
##
## A root that is a Control is put in a CanvasLayer (layer 100) so it covers the game; a
## root that is a CanvasLayer is used as it is. The demo project's res://loading/ has a
## complete example.

var source: Node
var scene: PackedScene
var title := ""
var _screen: Node
var _hooked := false
var _finishing := false


func set_title(t: String) -> void:
	title = t
	if _screen and "title" in _screen:
		_screen.set("title", t)


func _ready() -> void:
	if scene == null or source == null:
		queue_free()
		return
	_screen = scene.instantiate()
	if "source" in _screen:
		_screen.set("source", source)
	if "title" in _screen:
		_screen.set("title", title)
	if _screen is Control:
		var layer := CanvasLayer.new()
		layer.layer = 100
		add_child(layer)
		layer.add_child(_screen)
		(_screen as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:
		add_child(_screen)
	_screen.tree_exited.connect(func(): if is_instance_valid(self): queue_free())


func _process(_delta: float) -> void:
	if not is_instance_valid(_screen):
		queue_free()
		return
	if source == null or not is_instance_valid(source):
		_screen.queue_free()
		return
	if not _hooked and source.has_signal("build_finished"):
		_hooked = true
		source.build_finished.connect(_done, CONNECT_ONE_SHOT)
	if not _finishing and _screen.has_method("vista_progress"):
		_screen.call("vista_progress", clampf(float(source.get("progress")), 0.0, 1.0), str(source.get("status")))


func _done() -> void:
	# a couple of frames later, so the first picture of the world is ready under the screen
	await get_tree().process_frame
	await get_tree().process_frame
	# the whole map's grass and plants are worked out before play begins (if the landscape
	# is set to: see VistaLandscape.build_all_first)
	while is_instance_valid(source) and source.has_method("still_preparing") and source.call("still_preparing"):
		if is_instance_valid(_screen) and _screen.has_method("vista_progress"):
			_screen.call("vista_progress", float(source.call("preparing_progress")), "Growing the grass")
		await get_tree().process_frame
	_finishing = true
	if is_instance_valid(_screen) and _screen.has_method("vista_finished"):
		_screen.call("vista_finished")
	else:
		queue_free()

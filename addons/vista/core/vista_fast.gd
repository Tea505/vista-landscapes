@tool
class_name VistaFast
extends RefCounted
## The native maths library (addons/vista/native), when it is loaded.
##
## Building a landscape's heaviest grid maths (the erosion, the distance fields and the blurs
## of the zones, the grass patches), and since version 4 of the library heights and normals
## for many points at once and the ray against the ground, runs in C++ when the VistaNative library could be loaded
## for this platform (Windows, Linux and macOS, 64-bit), and in GDScript otherwise. Both give the
## same numbers to the last bit, so a map is the same either way; the library only makes it
## quicker.

const EXTENSION := "res://addons/vista/native/vista_native.gdextension"

static var _native: Object = null
static var _tried_load := false
static var _next_look := 0
## Why the library is not in use, for the debug overlay ("" when it is).
static var status := "not looked for yet"
## False to run the GDScript versions even when the library is there (for comparing).
static var enabled := true
## The loaded library's version (0 until it is in use).
static var version := 0


## Whether the library also works out the grass and plants past the map's edge.
static func does_edge() -> bool:
	return native() != null and version >= 3


## The library, when it is version 4 or later: patches of grass and plants a batch at a
## call, which plants take which mesh, heights and normals for many points at once, and
## the ray against the ground. Null otherwise (the GDScript versions run).
static func native4() -> Object:
	var nat := native()
	return nat if nat != null and version >= 4 else null


## The library, when it is version 5 or later: what stands on the land (VistaScatter).
static func native5() -> Object:
	var nat := native()
	return nat if nat != null and version >= 5 else null


## The library, when it is version 6 or later: the land's first shape and fine detail, and
## the ground maps' row passes (VistaHeightfield.generate_base, VistaMasks.compute).
static func native6() -> Object:
	var nat := native()
	return nat if nat != null and version >= 6 else null


## The library, when it is version 7 or later: the editor's brushes, the overview map and
## the thinning of the trees' leaves.
static func native7() -> Object:
	var nat := native()
	return nat if nat != null and version >= 7 else null


## The library, when it is version 8 or later: a tree crown's data, and the collision
## shapes of trunks, boulders and deadwood put straight into the physics server.
static func native8() -> Object:
	var nat := native()
	return nat if nat != null and version >= 8 else null


## The library, when it is version 9 or later: what stands outside a play area or on a
## cleared pad taken out, and the map of where nothing small grows (VistaPlayArea).
static func native9() -> Object:
	var nat := native()
	return nat if nat != null and version >= 9 else null


## A VistaPatchTracker of the library (version 6 or later), which keeps track of the
## patches of grass and plants in reach of a camera, or null (VistaGrassField then
## searches for them itself).
static func new_patch_tracker() -> Object:
	if native() == null or version < 6 or not ClassDB.class_exists("VistaPatchTracker"):
		return null
	return ClassDB.instantiate("VistaPatchTracker")


## The VistaNative object, or null where the library is not loaded (or `enabled` is off).
static func native() -> Object:
	if not enabled:
		return null
	if _native:
		return _native
	# (looked for again now and then: the editor can load the library after the first look)
	var now := Time.get_ticks_msec()
	if now < _next_look:
		return null
	_next_look = now + 2000
	if not ClassDB.class_exists("VistaNative") and not _tried_load and OS.get_thread_caller_id() == OS.get_main_thread_id():
		# The project's list of extensions (.godot/extension_list.cfg) may not have it yet,
		# for example when the addon was copied into a project that was open: load it here.
		_tried_load = true
		if not FileAccess.file_exists(EXTENSION):
			status = "the extension file is missing"
		elif not GDExtensionManager.is_extension_loaded(EXTENSION):
			var st := GDExtensionManager.load_extension(EXTENSION)
			if st != GDExtensionManager.LOAD_STATUS_OK and st != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
				status = "the library did not load (status %d; Godot's Output says why)" % st
	if not ClassDB.class_exists("VistaNative"):
		if status == "not looked for yet":
			status = "the library is not loaded"
		return null
	var o: Object = ClassDB.instantiate("VistaNative")
	# (a library of another version, with other kernels: not used. Version 2 is version 3
	# without the land past the map's edge, version 3 is version 4 without the batches, the
	# many points at once and the ray, version 4 is version 5 without what stands on the
	# land, version 5 is version 6 without the tracker of patches in reach, and version 6
	# is version 7 without the brushes, the overview map and the thinned leaves, and
	# version 7 is version 8 without the crown data, the collision shapes and the list of
	# a whole map's patches, and version 8 is version 9 without the play area's thinning:
	# GDScript does what the loaded version lacks.)
	var v := int(o.call("version")) if o != null and o.has_method("version") else 0
	if v < 2 or v > 9:
		status = "the library is another version"
		return null
	version = v
	_native = o
	status = ""
	return _native

extends Node
## The main scene of the export check: builds a landscape in an exported game and says
## what it found. Used by .github/workflows/export.yml; not part of the addon.

func _ready() -> void:
	_run()


func _run() -> void:
	var ok := true
	var nat := VistaFast.native()
	print("EXP library in use ", nat != null, ", version ", VistaFast.version, ", status '", VistaFast.status, "', exported ", OS.has_feature("template"))
	ok = ok and nat != null and VistaFast.version >= 8
	var land = load("res://addons/vista/core/vista_landscape.gd").new()
	var r := VistaRecipe.new()
	VistaPresets.apply(r, "alpine_valley")
	r.seed = 4242
	land.recipe = r
	land.spawn_player_in_game = false
	add_child(land)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600000:
		await get_tree().process_frame
		if land.built_once and not land.is_busy():
			break
	for i in 30:
		await get_tree().process_frame
	var placed := [0]
	_count(land.scatter, placed)
	print("EXP built in ", Time.get_ticks_msec() - t0, " ms, heights ", hash(land.heights.to_byte_array()), ", placed ", placed[0])
	ok = ok and land.built_once and placed[0] > 1000
	var arrs: Array = VistaTextures.arrays_for(r.ground_textures, r.ground_normals)
	var fa := (arrs[0] as Texture2DArray).get_format()
	var fn := (arrs[1] as Texture2DArray).get_format()
	print("EXP ground textures: colour format ", fa, ", normal format ", fn, " (uncompressed would be ", Image.FORMAT_RGBA8, ")")
	ok = ok and fa != Image.FORMAT_RGBA8 and fn != Image.FORMAT_RGBA8
	print("EXP ok" if ok else "EXP FAILED")
	get_tree().quit(0 if ok else 1)


func _count(v: Variant, acc: Array) -> void:
	if v is PackedFloat32Array:
		acc[0] += (v as PackedFloat32Array).size() / 16
	elif v is Dictionary:
		for k in v:
			_count(v[k], acc)
	elif v is Array:
		for x in v:
			_count(x, acc)

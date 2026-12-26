@tool
extends AcceptDialog
## Browse and download free CC0 ground textures and models from Poly Haven (polyhaven.com)
## straight into the project, and put them on the landscape.
## Poly Haven assets are CC0: free for any use, no credit required. This browser is not made
## or endorsed by Poly Haven; it uses their public API.

const API := "https://api.polyhaven.com"
const SITE := "https://polyhaven.com"
const HEADERS := ["User-Agent: VistaLandscapes-Godot/1.2"]
const SAVE_DIR := "res://vista_assets/polyhaven"
const MAX_SHOWN := 240
const TEX_TARGETS := ["Grass", "Forest floor", "Rock", "Dirt", "Sand", "Gravel", "Snow", "Dry soil"]
const MODEL_TARGETS := ["Conifer trees", "Broadleaf trees", "Shrubs", "Rocks", "A prop to place (selects it in FileSystem)"]

## Words looked for in Poly Haven's list of textures for each kind of ground, most wanted
## first (see _download_set). The list is read live, so whatever is there today is used.
const SET_WANTS := [
	["aerial_grass", "leafy_grass", "grass_path", "grass"],
	["forest_leaves", "forest_ground", "forrest_ground", "forest_floor", "leaves"],
	["rock_face", "cliff_side", "rock_boulder", "aerial_rocks", "rock"],
	["brown_mud", "dirt", "mud", "soil"],
	["coast_sand", "aerial_beach", "sand"],
	["gravel", "pebbles", "river_small_rocks"],
	["snow"],
	["mud_cracked_dry", "cracked", "dry_ground", "dry"]]

## (layer, albedo, normal) for ground textures; (slot, scene, path) for models.
signal texture_ready(layer: int, albedo: Texture2D, normal: Texture2D)
signal model_ready(slot: int, scene: Resource, path: String)

var _kind := "textures"
var _assets := {}
var _shown: Array[String] = []
var _list: ItemList
var _search: LineEdit
var _cat: OptionButton
var _kind_opt: OptionButton
var _res: OptionButton
var _target: OptionButton
var _status: Label
var _get_btn: Button
var _info: Label
var _thumbs := {}
var _thumb_wait: Array[String] = []
var _thumb_busy := 0
var _busy := false
var _cache := {}
var _placeholder: ImageTexture
var _set_btn: Button


func _init() -> void:
	title = "Poly Haven: free CC0 textures and models"
	ok_button_text = "Close"
	size = Vector2i(760, 620)
	min_size = Vector2i(560, 420)
	var img := Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.2, 0.22))
	_placeholder = ImageTexture.create_from_image(img)
	var box := VBoxContainer.new()
	add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	_kind_opt = OptionButton.new()
	_kind_opt.add_item("Textures")
	_kind_opt.add_item("Models")
	_kind_opt.item_selected.connect(func(i): _load_list("textures" if i == 0 else "models"))
	top.add_child(_kind_opt)
	_search = LineEdit.new()
	_search.placeholder_text = "Search (for example: forest, rock, sand, moss)"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t): _filter())
	top.add_child(_search)
	_cat = OptionButton.new()
	_cat.item_selected.connect(func(_i): _filter())
	_cat.custom_minimum_size.x = 150
	top.add_child(_cat)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.max_columns = 0
	_list.same_column_width = true
	_list.fixed_icon_size = Vector2i(104, 104)
	_list.fixed_column_width = 112
	_list.max_text_lines = 2
	_list.item_selected.connect(_on_pick)
	_list.item_activated.connect(func(_i): _download())
	box.add_child(_list)
	_info = Label.new()
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	box.add_child(_info)
	var row := HBoxContainer.new()
	box.add_child(row)
	var l := Label.new()
	l.text = "Use for"
	row.add_child(l)
	_target = OptionButton.new()
	_target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_target)
	_res = OptionButton.new()
	for r in ["1k", "2k", "4k"]:
		_res.add_item(r)
	_res.tooltip_text = "Texture resolution to download. 1k or 2k is plenty for ground that repeats."
	row.add_child(_res)
	_get_btn = Button.new()
	_get_btn.text = "Download and use"
	_get_btn.disabled = true
	_get_btn.pressed.connect(_download)
	row.add_child(_get_btn)
	_set_btn = Button.new()
	_set_btn.text = "Get a photo set for all eight grounds"
	_set_btn.tooltip_text = "Picks a photo-scanned texture from Poly Haven for each kind of ground (grass, forest floor, rock, dirt, sand, gravel, snow, dry soil), downloads them at the resolution chosen and puts them on the landscape. About 60 MB at 2k. Each one can still be changed by hand afterwards."
	_set_btn.pressed.connect(_download_set)
	box.add_child(_set_btn)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	var credit := HBoxContainer.new()
	box.add_child(credit)
	var pl := Label.new()
	pl.text = "Powered by Poly Haven"
	pl.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	credit.add_child(pl)
	var lb := LinkButton.new()
	lb.text = "polyhaven.com"
	lb.uri = SITE
	credit.add_child(lb)
	var note := Label.new()
	note.text = "  ·  CC0: free for any use. Consider supporting them."
	note.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55))
	note.add_theme_font_size_override("font_size", 12)
	credit.add_child(note)


func open(kind: String, target: int = 0) -> void:
	_kind_opt.select(0 if kind == "textures" else 1)
	popup_centered()
	_load_list(kind)
	if target >= 0 and target < _target.item_count:
		_target.select(target)


# ------------------------------------------------------------------ list
func _load_list(kind: String) -> void:
	_kind = kind
	_target.clear()
	for t in (TEX_TARGETS if kind == "textures" else MODEL_TARGETS):
		_target.add_item(t)
	_res.visible = true
	if _cache.has(kind):
		_assets = _cache[kind]
		_fill_categories()
		_filter()
		return
	_list.clear()
	_status.text = "Fetching the Poly Haven list…"
	var data = await _get_json(API + "/assets?type=" + kind)
	if not (data is Dictionary):
		_status.text = "Could not reach Poly Haven (%s). Check your internet connection." % str(data)
		return
	_cache[kind] = data
	if _kind != kind:
		return
	_assets = data
	_status.text = "%d %s. Double-click one, or pick it and press Download." % [data.size(), kind]
	_fill_categories()
	_filter()


func _fill_categories() -> void:
	var counts := {}
	for id in _assets:
		for c in _assets[id].get("categories", []):
			counts[c] = counts.get(c, 0) + 1
	var cats := counts.keys()
	cats.sort_custom(func(a, b): return counts[a] > counts[b])
	_cat.clear()
	_cat.add_item("All categories")
	_cat.set_item_metadata(0, "")
	for c in cats:
		_cat.add_item("%s (%d)" % [str(c).capitalize(), counts[c]])
		_cat.set_item_metadata(_cat.item_count - 1, c)
	# start ground textures on the most useful category
	if _kind == "textures":
		for i in _cat.item_count:
			if str(_cat.get_item_metadata(i)) in ["terrain", "natural"]:
				_cat.select(i)
				break


func _filter() -> void:
	_list.clear()
	_shown.clear()
	_thumb_wait.clear()
	var q := _search.text.strip_edges().to_lower()
	var cat: String = str(_cat.get_item_metadata(_cat.selected)) if _cat.selected >= 0 else ""
	var ids := _assets.keys()
	ids.sort_custom(func(a, b): return int(_assets[a].get("download_count", 0)) > int(_assets[b].get("download_count", 0)))
	for id in ids:
		var a: Dictionary = _assets[id]
		if cat != "" and not cat in a.get("categories", []):
			continue
		if q != "":
			var hay := (str(id) + " " + str(a.get("name", "")) + " " + " ".join(PackedStringArray(a.get("tags", [])))).to_lower()
			var ok := true
			for word in q.split(" ", false):
				if not word in hay:
					ok = false
					break
			if not ok:
				continue
		_shown.append(id)
		var idx := _list.add_item(str(a.get("name", id)), _thumbs.get(id, _placeholder))
		_list.set_item_metadata(idx, id)
		_list.set_item_tooltip(idx, "%s\n%s" % [a.get("name", id), ", ".join(PackedStringArray(a.get("categories", [])))])
		if not _thumbs.has(id):
			_thumb_wait.append(id)
		if _shown.size() >= MAX_SHOWN:
			break
	if _shown.size() >= MAX_SHOWN:
		_info.text = "Showing the first %d. Type to narrow the list." % MAX_SHOWN
	else:
		_info.text = "%d shown." % _shown.size()
	_get_btn.disabled = true
	_pump_thumbs()


func _pump_thumbs() -> void:
	while _thumb_busy < 6 and not _thumb_wait.is_empty():
		var id: String = _thumb_wait.pop_front()
		var url := str(_assets.get(id, {}).get("thumbnail_url", ""))
		if url == "":
			continue
		_thumb_busy += 1
		_fetch_thumb(id, url)


func _fetch_thumb(id: String, url: String) -> void:
	var body = await _get_bytes(url)
	_thumb_busy -= 1
	if body is PackedByteArray and body.size() > 0:
		var img := _decode_image(body)
		if img:
			img.resize(104, 104, Image.INTERPOLATE_BILINEAR)
			var tex := ImageTexture.create_from_image(img)
			_thumbs[id] = tex
			for i in _list.item_count:
				if _list.get_item_metadata(i) == id:
					_list.set_item_icon(i, tex)
					break
	if is_inside_tree():
		_pump_thumbs()


static func _decode_image(b: PackedByteArray) -> Image:
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if b.size() > 4 and b[0] == 0x89 and b[1] == 0x50:
		err = img.load_png_from_buffer(b)
	elif b.size() > 3 and b[0] == 0xFF and b[1] == 0xD8:
		err = img.load_jpg_from_buffer(b)
	elif b.size() > 12 and b[8] == 0x57 and b[9] == 0x45:
		err = img.load_webp_from_buffer(b)
	return img if err == OK else null


func _on_pick(i: int) -> void:
	var id: String = _list.get_item_metadata(i)
	var a: Dictionary = _assets.get(id, {})
	var authors := ", ".join(PackedStringArray((a.get("authors", {}) as Dictionary).keys())) if a.get("authors") is Dictionary else ""
	_info.text = "%s%s — %s" % [a.get("name", id), (" by " + authors) if authors != "" else "", ", ".join(PackedStringArray(a.get("tags", [])))]
	_get_btn.disabled = _busy


# ------------------------------------------------------------------ download
func _download() -> void:
	var sel := _list.get_selected_items()
	if sel.is_empty() or _busy:
		return
	var id: String = _list.get_item_metadata(sel[0])
	_busy = true
	_get_btn.disabled = true
	var res := _res.get_item_text(_res.selected)
	var target := _target.selected
	_status.text = "Looking up the files of %s…" % id
	var files = await _get_json(API + "/files/" + id)
	if not (files is Dictionary):
		_fail("Could not get the file list (%s)." % str(files))
		return
	var dir := SAVE_DIR.path_join(id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if _kind == "textures":
		await _download_texture(id, files, res, dir, target)
	else:
		await _download_model(id, files, res, dir, target)
	_busy = false
	_get_btn.disabled = _list.get_selected_items().is_empty()


## The texture in Poly Haven's list that best fits a kind of ground: the first wanted word
## found in an asset's id, among terrain textures before any others.
func _best_for(layer: int) -> String:
	var ids: Array = _assets.keys()
	ids.sort()
	for terrain_only in [true, false]:
		for want in SET_WANTS[layer]:
			for id in ids:
				var cats: Array = (_assets[id] as Dictionary).get("categories", [])
				if String(id).contains(want) and (not terrain_only or "terrain" in cats or "aerial" in cats):
					return id
	return ""


## One click: a photo-scanned texture for every kind of ground.
func _download_set() -> void:
	if _busy or _kind != "textures" or _assets.is_empty():
		_status.text = "The list of textures has not loaded yet." if _assets.is_empty() else _status.text
		return
	_busy = true
	_set_btn.disabled = true
	_get_btn.disabled = true
	var res := _res.get_item_text(_res.selected)
	var done := [0]
	var count := func(_l, _a, _n): done[0] += 1
	texture_ready.connect(count)
	var names := PackedStringArray()
	for layer in TEX_TARGETS.size():
		var id := _best_for(layer)
		if id == "":
			continue
		_status.text = "%s: looking up %s…" % [TEX_TARGETS[layer], id]
		var files = await _get_json(API + "/files/" + id)
		if not (files is Dictionary):
			continue
		var dir := SAVE_DIR.path_join(id)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
		var before: int = done[0]
		await _download_texture(id, files, res, dir, layer)
		if done[0] > before:
			names.append("%s: %s" % [TEX_TARGETS[layer], (_assets[id] as Dictionary).get("name", id)])
		_busy = true
	texture_ready.disconnect(count)
	_busy = false
	_set_btn.disabled = false
	_get_btn.disabled = _list.get_selected_items().is_empty()
	_status.text = ("Photo set in place (%d of %d). %s" % [names.size(), TEX_TARGETS.size(), ", ".join(names)]) if names.size() > 0 \
		else "None of the textures could be downloaded. Check your internet connection."


func _pick_file(files: Dictionary, keys: Array, res: String, formats: Array) -> Dictionary:
	for k in keys:
		if not files.has(k):
			continue
		var per: Dictionary = files[k]
		var order := [res, "2k", "1k", "4k", "8k"]
		for r in order:
			if per.has(r):
				for f in formats:
					if per[r].has(f):
						return per[r][f]
	return {}


func _download_texture(id: String, files: Dictionary, res: String, dir: String, layer: int) -> void:
	var diff := _pick_file(files, ["Diffuse", "diff", "Color", "col"], res, ["jpg", "png"])
	var nor := _pick_file(files, ["nor_gl", "Normal", "nor"], res, ["jpg", "png"])
	var disp := _pick_file(files, ["Displacement", "disp", "height"], res, ["png", "jpg"])
	if diff.is_empty():
		_fail("This texture has no colour map to use.")
		return
	var got := {}
	for pair in [["diff", diff], ["nor", nor], ["disp", disp]]:
		var f: Dictionary = pair[1]
		if f.is_empty():
			continue
		var url: String = f.url
		var path := dir.path_join(url.get_file().get_slice("?", 0))
		_status.text = "Downloading %s (%s)…" % [path.get_file(), String.humanize_size(int(f.get("size", 0)))]
		if not await _get_file(url, path):
			_fail("Download failed: " + url.get_file())
			return
		got[pair[0]] = path
	# put the height (displacement) into the colour map's alpha so ground layers blend by height
	var albedo_path: String = got.diff
	if got.has("disp"):
		_status.text = "Combining colour and height…"
		await get_tree().process_frame
		var a := Image.load_from_file(ProjectSettings.globalize_path(got.diff))
		var h := Image.load_from_file(ProjectSettings.globalize_path(got.disp))
		if a and h:
			a.convert(Image.FORMAT_RGBA8)
			h.convert(Image.FORMAT_L8)
			if h.get_size() != a.get_size():
				h.resize(a.get_width(), a.get_height(), Image.INTERPOLATE_BILINEAR)
			var ad := a.get_data()
			var hd := h.get_data()
			for k in hd.size():
				ad[k * 4 + 3] = hd[k]
			a = Image.create_from_data(a.get_width(), a.get_height(), false, Image.FORMAT_RGBA8, ad)
			albedo_path = dir.path_join("%s_albedo_height_%s.png" % [id, res])
			a.save_png(ProjectSettings.globalize_path(albedo_path))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(got.disp))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(got.diff))
	var paths := [albedo_path]
	if got.has("nor"):
		paths.append(got.nor)
	if not await _import(paths):
		_fail("Godot did not import the files in time. They are in " + dir)
		return
	var alb: Texture2D = load(albedo_path)
	var nrm: Texture2D = load(got.nor) if got.has("nor") else null
	_status.text = "Done: %s is now the %s ground. Files are in %s." % [_assets.get(id, {}).get("name", id), TEX_TARGETS[layer].to_lower(), dir]
	texture_ready.emit(layer, alb, nrm)


func _download_model(id: String, files: Dictionary, res: String, dir: String, slot: int) -> void:
	var g := _pick_file(files, ["gltf"], res, ["gltf"])
	if g.is_empty():
		_fail("This model has no glTF download.")
		return
	var main_path := dir.path_join(str(g.url).get_file().get_slice("?", 0))
	var jobs := [[g.url, main_path, int(g.get("size", 0))]]
	var inc: Dictionary = g.get("include", {})
	for rel in inc:
		var safe := str(rel).simplify_path()
		if safe.begins_with("..") or safe.begins_with("/"):
			continue
		jobs.append([inc[rel].url, dir.path_join(safe), int(inc[rel].get("size", 0))])
	var n := 0
	for j in jobs:
		n += 1
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(str(j[1]).get_base_dir()))
		_status.text = "Downloading %d of %d: %s (%s)…" % [n, jobs.size(), str(j[1]).get_file(), String.humanize_size(j[2])]
		if not await _get_file(j[0], j[1]):
			_fail("Download failed: " + str(j[1]).get_file())
			return
	if not await _import([main_path]):
		_fail("Godot did not import the model in time. It is in " + dir)
		return
	var scene: Resource = load(main_path)
	_status.text = "Done: %s is in %s." % [_assets.get(id, {}).get("name", id), dir]
	model_ready.emit(slot, scene, main_path)


func _import(paths: Array) -> bool:
	var efs := EditorInterface.get_resource_filesystem()
	efs.scan()
	_status.text = "Importing into the project…"
	for i in 1800:
		await get_tree().process_frame
		if efs.is_scanning():
			continue
		var all := true
		for p in paths:
			if not ResourceLoader.exists(p):
				all = false
		if all:
			return true
		if i % 120 == 119:
			efs.scan()
	return false


func _fail(text: String) -> void:
	_status.text = text
	_busy = false
	_get_btn.disabled = _list.get_selected_items().is_empty()


# ------------------------------------------------------------------ http helpers
func _request(url: String, file: String = "") -> Array:
	var req := HTTPRequest.new()
	req.use_threads = true
	req.timeout = 120.0
	if file != "":
		req.download_file = ProjectSettings.globalize_path(file)
	add_child(req)
	var err := req.request(url, PackedStringArray(HEADERS))
	if err != OK:
		req.queue_free()
		return [err, 0, PackedByteArray()]
	var r: Array = await req.request_completed
	req.queue_free()
	return [r[0], r[1], r[3]]


func _get_json(url: String) -> Variant:
	var r := await _request(url)
	if r[0] != HTTPRequest.RESULT_SUCCESS or r[1] != 200:
		return "error %s / HTTP %s" % [r[0], r[1]]
	return JSON.parse_string((r[2] as PackedByteArray).get_string_from_utf8())


func _get_bytes(url: String) -> Variant:
	var r := await _request(url)
	if r[0] != HTTPRequest.RESULT_SUCCESS or r[1] != 200:
		return null
	return r[2]


func _get_file(url: String, path: String) -> bool:
	var r := await _request(url, path)
	return r[0] == HTTPRequest.RESULT_SUCCESS and r[1] == 200

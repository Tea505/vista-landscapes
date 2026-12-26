@tool
class_name VistaTextures
extends RefCounted
## Builds the ground texture arrays from your textures, or the bundled ones.

const DIR := "res://addons/vista/textures/"
const LAYERS := ["grass", "forest_floor", "rock", "dirt", "sand", "gravel", "snow", "dry_soil"]
const LAYER_NAMES := ["Grass", "Forest floor", "Rock", "Dirt", "Sand", "Gravel", "Snow", "Dry soil"]
const SCALES := [3.0, 3.2, 9.0, 3.5, 4.5, 2.6, 7.0, 5.0]
## The average colour of each bundled ground texture (sRGB), for the light the ground
## throws back up into shadows and under trees.
const MEAN_COLORS := [Color8(60, 73, 32), Color8(76, 60, 41), Color8(122, 117, 107), Color8(87, 66, 47),
	Color8(203, 185, 146), Color8(120, 112, 102), Color8(232, 238, 246), Color8(179, 129, 87)]
const ROUGH := [0.92, 0.88, 0.78, 0.9, 0.86, 0.82, 0.55, 0.9]

static var _noise: Texture2D
static var _water_a: Texture2D
static var _water_b: Texture2D


static func _image_from(tex: Texture2D, size: int, keep_alpha_from_luma: bool) -> Image:
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		if img.decompress() != OK:
			return null
	if img.has_mipmaps():
		img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	if img.get_width() != size or img.get_height() != size:
		img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return img


static var _shared := {}       # key -> [albedo array, normal array, turn it was last used]
static var _turn := 0


## Where a bundled ground picture is: kind 0 its colours (height in the alpha), 1 its
## normal map. They ship as lossless WebP (a third smaller than PNG, pixel for pixel the
## same; the normal maps without their blue channel, which the ground shader never reads);
## a PNG of the same name is used if the WebP is not there.
static func layer_path(i: int, kind: int) -> String:
	var stem: String = DIR + LAYERS[i] + ("_albedo" if kind == 0 else "_normal")
	return stem + ".webp" if ResourceLoader.exists(stem + ".webp") else stem + ".png"


# A bundled ground picture: loaded here on the main thread (have: null), taken from the
# loading threads on a worker.
static func _bundled(i: int, kind: int, have: Variant) -> Texture2D:
	if have is Dictionary:
		# (the path was worked out on the main thread: it is the one key of this layer and kind)
		var stem: String = DIR + LAYERS[i] + ("_albedo" if kind == 0 else "_normal")
		for ext in [".webp", ".png"]:
			if (have as Dictionary).has(stem + ext):
				return VistaJobs.take(stem + ext, have) as Texture2D
		return null
	return _load_png(layer_path(i, kind))


static func _load_png(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path)
	return null


static func _key_of(user_albedo: Array, user_normal: Array) -> String:
	return str(user_albedo) + "|" + str(user_normal)


## Starts loading the bundled ground textures on the engine's loading threads, so they are
## ready by the time a build needs them and the editor does not freeze meanwhile.
static func warm_up(user_albedo: Array, user_normal: Array) -> void:
	var key := _key_of(user_albedo, user_normal)
	if _shared.has(key) or _ahead_task >= 0 or _ahead_key == key:
		return
	# The pictures are made ready on a worker thread (see _make_ahead), from files the
	# engine's loading threads are asked for here (see VistaJobs.request).
	var paths := []
	for i in LAYERS.size():
		for kind in 2:
			var users: Array = user_albedo if kind == 0 else user_normal
			if not (i < users.size() and users[i] is Texture2D):
				paths.append(layer_path(i, kind))
	_ahead_key = key
	_ahead_layers = []
	_ahead_task = WorkerThreadPool.add_task(_make_ahead.bind(user_albedo.duplicate(), user_normal.duplicate(), VistaJobs.request(paths)),
			false, "Vista ground textures")


# The ground's pictures got ready ahead of time. Making the two texture arrays means
# resizing sixteen pictures, making their smaller copies and compressing them, a third
# of a second on a slow computer, which used to be spent on the main thread while a
# landscape was put in place. warm_up starts it on a worker thread when the building
# starts; arrays_for then only hands the pictures to the graphics card.
static var _ahead_task := -1
static var _ahead_key := ""
static var _ahead_layers := []
static var _ahead_mutex := Mutex.new()


static func _make_ahead(user_albedo: Array, user_normal: Array, have: Dictionary) -> void:
	var made := _layer_images(user_albedo, user_normal, 1024, true, have)
	_ahead_mutex.lock()
	_ahead_layers = made
	_ahead_mutex.unlock()


static func arrays_for(user_albedo: Array, user_normal: Array) -> Array:
	var key := _key_of(user_albedo, user_normal)
	_turn += 1
	if _shared.has(key):
		_shared[key][2] = _turn
		return [_shared[key][0], _shared[key][1], _shared[key][3]]
	var made: Array
	if _ahead_key == key:
		if _ahead_task >= 0:
			VistaJobs.finish(_ahead_task)
			_ahead_task = -1
		_ahead_mutex.lock()
		var layers := _ahead_layers
		_ahead_layers = []
		_ahead_mutex.unlock()
		_ahead_key = ""
		made = _arrays_of(layers) if layers.size() == 3 else build_arrays(user_albedo, user_normal)
	else:
		made = build_arrays(user_albedo, user_normal)
	_shared[key] = [made[0], made[1], _turn, made[2]]
	# keep the few sets in use; let go of the one unused for longest
	while _shared.size() > 4:
		var oldest := ""
		for k in _shared:
			if oldest == "" or int(_shared[k][2]) < int(_shared[oldest][2]):
				oldest = k
		_shared.erase(oldest)
	return made


static func build_arrays(user_albedo: Array, user_normal: Array, size: int = 1024, compress: bool = true) -> Array:
	return _arrays_of(_layer_images(user_albedo, user_normal, size, compress))


## [albedo array, normal array, means] of what _layer_images made.
static func _arrays_of(layers: Array) -> Array:
	var albs: Array[Image] = layers[0]
	var nrms: Array[Image] = layers[1]
	var ta := Texture2DArray.new()
	ta.create_from_images(albs)
	var tn := Texture2DArray.new()
	tn.create_from_images(nrms)
	return [ta, tn, layers[2]]


## The pictures of the two arrays, ready to be handed to the graphics card, and each
## layer's mean height: [albedos, normals, means]. Any thread.
## `have`: VistaJobs.request's answer for the bundled pictures, when on a worker thread.
static func _layer_images(user_albedo: Array, user_normal: Array, size: int = 1024, compress: bool = true, have: Variant = null) -> Array:
	var albs: Array[Image] = []
	var nrms: Array[Image] = []
	for i in LAYERS.size():
		var a: Image = null
		var n: Image = null
		if i < user_albedo.size() and user_albedo[i] is Texture2D:
			a = _image_from(user_albedo[i], size, true)
		if i < user_normal.size() and user_normal[i] is Texture2D:
			n = _image_from(user_normal[i], size, false)
		if a == null:
			a = _as_imported(_bundled(i, 0, have), size, compress)
		if n == null:
			n = _as_imported(_bundled(i, 1, have), size, compress)
		if a == null:
			a = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
			a.fill(Color(0.4, 0.4, 0.35, 0.5))
		if n == null:
			n = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
			n.fill(Color(0.5, 0.5, 1.0, 1.0))
		if not a.has_mipmaps():
			a.generate_mipmaps()
		if not n.has_mipmaps():
			n.generate_mipmaps()
		albs.append(a)
		nrms.append(n)
	# the mean of each layer's height picture (the alpha of its albedo), from its smallest mipmap
	var means := PackedFloat32Array()
	for img in albs:
		var plain := img
		if img.is_compressed():
			plain = img.duplicate()
			plain.decompress()
			plain.convert(Image.FORMAT_RGBA8)
		var last := plain.get_mipmap_count()
		var tiny := Image.create_from_data(1, 1, false, Image.FORMAT_RGBA8, plain.get_data().slice(plain.get_mipmap_offset(last), plain.get_mipmap_offset(last) + 4))
		means.append(tiny.get_pixel(0, 0).a)
	if compress:
		_one_format(albs, Image.USED_CHANNELS_RGBA)
		_one_format(nrms, Image.USED_CHANNELS_RG)
	return [albs, nrms, means]


# A bundled picture as it was imported, when that is what an array wants: compressed for
# the graphics card, with its smaller copies, at this size (the bundled ground pictures
# are imported so). Nothing is worked out then. Otherwise as _image_from gives it.
static func _as_imported(tex: Texture2D, size: int, compressed_ok: bool) -> Image:
	if tex == null:
		return null
	if compressed_ok:
		var img := tex.get_image()
		if img != null and img.is_compressed() and img.has_mipmaps() and img.get_width() == size and img.get_height() == size:
			return img
	return _image_from(tex, size, false)


# The layers of one array must all be of one format. The bundled pictures come compressed
# from their import; a picture of your own is compressed here to match (colour and
# height: four channels; a normal map: two), which only the editor's build of the engine
# can do. In an exported game, or if the formats still differ, every layer of the array
# is left uncompressed instead.
# (Until version 0 the colours and the normal maps were compressed here at every load
# and then compared with each other. They never matched, one having a fourth channel and
# the other not, so both arrays were always unpacked again and held uncompressed.)
static func _one_format(imgs: Array[Image], channels: int) -> void:
	var given := -1
	for img in imgs:
		if img.is_compressed():
			given = img.get_format()
			break
	# (a bundled picture's colours come as BC7, which is slow to make: a picture of your
	# own beside them is not compressed to match, and the array stays uncompressed)
	if not OS.has_feature("template") and given in [-1, Image.FORMAT_DXT1, Image.FORMAT_DXT5, Image.FORMAT_RGTC_RG]:
		for img in imgs:
			if not img.is_compressed():
				img.compress_from_channels(Image.COMPRESS_S3TC, channels)
	var f0 := imgs[0].get_format()
	var same := imgs[0].is_compressed()
	for img in imgs:
		same = same and img.get_format() == f0
	if same:
		return
	for img in imgs:
		if img.is_compressed():
			img.decompress()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		img.generate_mipmaps()


static func noise() -> Texture2D:
	if _noise == null:
		_noise = _load_png(DIR + "noise_rgba.png")
	return _noise


static func water_normals() -> Array:
	if _water_a == null:
		_water_a = _load_png(DIR + "water_normal_a.png")
		_water_b = _load_png(DIR + "water_normal_b.png")
	return [_water_a, _water_b]


static var _dot: Texture2D
## A soft round dot (for mist, spray and dust particles).
static func soft_dot() -> Texture2D:
	if _dot == null:
		var img := Image.create_empty(64, 64, true, Image.FORMAT_RGBA8)
		for j in 64:
			for i in 64:
				var d := Vector2(i - 31.5, j - 31.5).length() / 32.0
				var a := clampf(1.0 - d, 0.0, 1.0)
				img.set_pixel(i, j, Color(1, 1, 1, a * a * (3.0 - 2.0 * a)))
		img.generate_mipmaps()
		_dot = ImageTexture.create_from_image(img)
	return _dot


static var _blade: Texture2D


## Streaks and veins of real grass blades (art/plants/blade_detail.png, from Poly Haven):
## five strips side by side. Null if the picture is not there; the grass is then plain.
static func blade_detail() -> Texture2D:
	if _blade:
		return _blade
	var path := "res://addons/vista/art/plants/blade_detail.png"
	var img: Image = null
	if ResourceLoader.exists(path):
		var tex := ResourceLoader.load(path) as Texture2D
		if tex:
			img = tex.get_image()
			if img and img.is_compressed():
				img.decompress()
	if (img == null or img.is_empty()) and FileAccess.file_exists(path):
		img = Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	img.convert(Image.FORMAT_L8)
	img.generate_mipmaps()
	_blade = ImageTexture.create_from_image(img)
	return _blade

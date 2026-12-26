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


static var _warming := {}      # path -> true while a background load is under way
static var _shared := {}       # key -> [albedo array, normal array, turn it was last used]
static var _turn := 0


## Where a bundled ground picture is: kind 0 its colours (height in the alpha), 1 its
## normal map. They ship as lossless WebP (a third smaller than PNG, pixel for pixel the
## same; the normal maps without their blue channel, which the ground shader never reads);
## a PNG of the same name is used if the WebP is not there.
static func layer_path(i: int, kind: int) -> String:
	var stem: String = DIR + LAYERS[i] + ("_albedo" if kind == 0 else "_normal")
	return stem + ".webp" if ResourceLoader.exists(stem + ".webp") else stem + ".png"


static func _load_png(path: String) -> Texture2D:
	if _warming.has(path):
		# asked for ahead of time: take what the loading threads made (waits if not done yet)
		_warming.erase(path)
		var res = ResourceLoader.load_threaded_get(path)
		if res is Texture2D:
			return res
	if ResourceLoader.exists(path):
		return load(path)
	return null


static func _key_of(user_albedo: Array, user_normal: Array) -> String:
	return str(user_albedo) + "|" + str(user_normal)


## Starts loading the bundled ground textures on the engine's loading threads, so they are
## ready by the time a build needs them and the editor does not freeze meanwhile.
static func warm_up(user_albedo: Array, user_normal: Array) -> void:
	if _shared.has(_key_of(user_albedo, user_normal)):
		return
	for i in LAYERS.size():
		for kind in 2:
			var users: Array = user_albedo if kind == 0 else user_normal
			if i < users.size() and users[i] is Texture2D:
				continue
			var path := layer_path(i, kind)
			if _warming.has(path) or ResourceLoader.has_cached(path) or not ResourceLoader.exists(path):
				continue
			if ResourceLoader.load_threaded_request(path, "", true) == OK:
				_warming[path] = true


## The ground texture arrays for a set of textures: [albedo, normal, each layer's mean height]. Every landscape using
## the same set shares one pair (the tiles of a streamed world, for instance), so they are
## made once and held on the graphics card once.
static func arrays_for(user_albedo: Array, user_normal: Array) -> Array:
	var key := _key_of(user_albedo, user_normal)
	_turn += 1
	if _shared.has(key):
		_shared[key][2] = _turn
		return [_shared[key][0], _shared[key][1], _shared[key][3]]
	var made := build_arrays(user_albedo, user_normal)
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
			a = _image_from(_load_png(layer_path(i, 0)), size, false)
		if n == null:
			n = _image_from(_load_png(layer_path(i, 1)), size, false)
		if a == null:
			a = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
			a.fill(Color(0.4, 0.4, 0.35, 0.5))
		if n == null:
			n = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
			n.fill(Color(0.5, 0.5, 1.0, 1.0))
		a.generate_mipmaps()
		n.generate_mipmaps()
		albs.append(a)
		nrms.append(n)
	# the mean of each layer's height picture (the alpha of its albedo), from its smallest mipmap
	var means := PackedFloat32Array()
	for img in albs:
		var last := img.get_mipmap_count()
		var tiny := Image.create_from_data(1, 1, false, Image.FORMAT_RGBA8, img.get_data().slice(img.get_mipmap_offset(last), img.get_mipmap_offset(last) + 4))
		means.append(tiny.get_pixel(0, 0).a)
	if compress:
		for img in albs:
			img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_GENERIC)
		for img in nrms:
			img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_GENERIC)
		# if compression is not available everything stays uncompressed; formats must match
		var f0 := albs[0].get_format()
		for img in albs + nrms:
			if img.get_format() != f0:
				for im2 in albs + nrms:
					if im2.is_compressed():
						im2.decompress()
						im2.generate_mipmaps()
				break
	var ta := Texture2DArray.new()
	ta.create_from_images(albs)
	var tn := Texture2DArray.new()
	tn.create_from_images(nrms)
	return [ta, tn, means]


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

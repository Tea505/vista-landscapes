@tool
class_name VistaTreeTextures
extends RefCounted
## Paints bark (albedo + normal map) and foliage textures. Everything here
## works on Images only, so it can run on worker threads; the caller turns
## the results into textures on the main thread.
##
## Bark is sampled on a cylinder so it wraps seamlessly around the trunk and
## is cross-faded vertically so it tiles along it.

const BARK_W := 128
const BARK_H := 256
const LEAF := 512
const K := LEAF / 256.0   # pixels to the unit the foliage painters work in
const SOLID := 256        # caps and crystals: no cut-out edges, so no need for more

const PALETTES := {
	"oak": [Color(0.15, 0.28, 0.06), Color(0.22, 0.36, 0.09), Color(0.27, 0.40, 0.11), Color(0.18, 0.31, 0.08)],
	"oak_autumn": [Color(0.55, 0.30, 0.07), Color(0.64, 0.46, 0.12), Color(0.46, 0.27, 0.09),
		Color(0.52, 0.20, 0.06), Color(0.42, 0.40, 0.12)],
	"maple_summer": [Color(0.19, 0.33, 0.07), Color(0.25, 0.39, 0.09), Color(0.29, 0.43, 0.11), Color(0.21, 0.36, 0.08)],
	"maple": [Color(0.76, 0.15, 0.05), Color(0.84, 0.33, 0.06), Color(0.88, 0.56, 0.08),
		Color(0.68, 0.09, 0.06), Color(0.90, 0.70, 0.13)],
	"birch": [Color(0.28, 0.42, 0.10), Color(0.36, 0.50, 0.14), Color(0.32, 0.46, 0.12)],
	"birch_autumn": [Color(0.86, 0.71, 0.16), Color(0.80, 0.60, 0.10), Color(0.76, 0.73, 0.22), Color(0.70, 0.52, 0.09)],
	"jungle": [Color(0.07, 0.23, 0.05), Color(0.12, 0.31, 0.06), Color(0.17, 0.37, 0.08), Color(0.10, 0.27, 0.07)],
	"acacia": [Color(0.23, 0.28, 0.10), Color(0.30, 0.33, 0.13), Color(0.27, 0.31, 0.12)],
	"willow": [Color(0.28, 0.40, 0.13), Color(0.36, 0.47, 0.18), Color(0.32, 0.44, 0.15)],
	"palm": [Color(0.20, 0.37, 0.10), Color(0.28, 0.44, 0.13), Color(0.34, 0.48, 0.15)],
	"fever": [Color(0.30, 0.40, 0.13), Color(0.36, 0.45, 0.16), Color(0.33, 0.42, 0.14)],
	"mangrove": [Color(0.16, 0.32, 0.09), Color(0.21, 0.38, 0.11), Color(0.25, 0.42, 0.13), Color(0.18, 0.35, 0.10)],
	"banana": [Color(0.24, 0.44, 0.10), Color(0.30, 0.50, 0.12), Color(0.20, 0.40, 0.09)],
}


static func _finish(img: Image) -> Image:
	img.fix_alpha_edges()
	img.generate_mipmaps()
	return img


# --------------------------------------------------------------------------
# Bark
# --------------------------------------------------------------------------

## Returns [albedo Image, normal-map Image].
## Your own textures win: res://vista_trees/bark_<kind>.png (+ optional
## bark_<kind>_normal.png) and leaves_<kind>.png (RGBA, twig along +x from
## the left edge, like the generated ones).
static func _read(path: String) -> Image:
	var tex := ResourceLoader.load(path) as Texture2D
	return tex.get_image() if tex else null


# Pictures are read on the main thread. A painting thread asks for one here and waits;
# the landscape being made hands them over each frame (serve()). Loading a resource from
# inside a pool task leaves a second, queued task behind in the engine, and reading a
# texture's picture there waits for the main thread anyway: a game closed during its
# first load could hang or crash on the way out.
static var _ask_lock := Mutex.new()
static var _asks: Array = []   # [path, Semaphore, the Image once read]

static func _ask(path: String) -> Image:
	var a := [path, Semaphore.new(), null]
	_ask_lock.lock()
	_asks.append(a)
	_ask_lock.unlock()
	var sem: Semaphore = a[1]
	var since := Time.get_ticks_msec()
	while not sem.try_wait():
		OS.delay_usec(300)
		if Time.get_ticks_msec() - since > 3000:
			# nobody is handing pictures over (the scene is paused, say): read it here
			_ask_lock.lock()
			var mine := _asks.has(a)
			_asks.erase(a)
			_ask_lock.unlock()
			if mine:
				return _read(path)
			since = Time.get_ticks_msec()
	return a[2]


## Hands over the pictures the painting threads asked for (main thread; called each frame
## while a landscape is being made). give_up answers them with nothing: the painter then
## paints its own bark and leaves, for a landscape that is being given up anyway.
static func serve(give_up := false) -> void:
	_ask_lock.lock()
	var todo := _asks
	if not todo.is_empty():
		_asks = []
	_ask_lock.unlock()
	for a in todo:
		if not give_up:
			a[2] = _read(a[0])
		(a[1] as Semaphore).post()


static func _override(name: String) -> Image:
	var img: Image = null
	# yours first, then the photo leaves that come with Vista (art/leaves, from Poly Haven)
	for path in ["res://vista_trees/%s.png" % name, "res://addons/vista/art/leaves/%s.png" % name, "res://addons/vista/art/bark/%s.png" % name]:
		if ResourceLoader.exists(path):
			img = _read(path) if Thread.is_main_thread() else _ask(path)
			if img and img.is_compressed():
				img.decompress()
		if (img == null or img.is_empty()) and FileAccess.file_exists(path):
			img = Image.load_from_file(path)
		if img and not img.is_empty():
			break
	if img == null or img.is_empty():
		return null
	img.convert(Image.FORMAT_RGBA8)
	if name.begins_with("bark_"):
		# (bark keeps its own shape, twice as tall as wide, at up to 256 by 512)
		if img.get_width() > 256 or img.get_height() > 512:
			img.resize(256, 512, Image.INTERPOLATE_LANCZOS)
	else:
		if img.get_width() != LEAF or img.get_height() != LEAF:
			img.resize(LEAF, LEAF, Image.INTERPOLATE_LANCZOS)
		img.fix_alpha_edges()
	img.generate_mipmaps()
	return img


## Whether a picture of this name comes from a file (yours or Vista's photo leaves).
static func has_photo(name: String) -> bool:
	for path in ["res://vista_trees/%s.png" % name, "res://addons/vista/art/leaves/%s.png" % name, "res://addons/vista/art/bark/%s.png" % name]:
		if ResourceLoader.exists(path) or FileAccess.file_exists(path):
			return true
	return false


static func bark(kind: String, seed_value: int) -> Array:
	var own := _override("bark_" + kind)
	if own != null:
		var nrm := _override("bark_%s_normal" % kind)
		if nrm == null:
			nrm = own.duplicate()
			nrm.clear_mipmaps()
			nrm.bump_map_to_normal_map(4.0)
			nrm.generate_mipmaps()
		return [own, nrm]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var n1 := FastNoiseLite.new()
	n1.seed = seed_value
	var n2 := FastNoiseLite.new()
	n2.seed = seed_value + 1
	n2.frequency = 0.3
	match kind:
		"oak", "willow", "acacia", "dead", "charred":
			n1.frequency = 0.9 if not kind in ["dead", "charred"] else 0.6
			n1.fractal_octaves = 4
		"pine":
			n1.noise_type = FastNoiseLite.TYPE_CELLULAR
			n1.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
			n1.frequency = 0.5
		"spruce", "larch":
			n1.noise_type = FastNoiseLite.TYPE_CELLULAR
			n1.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
			n1.frequency = 1.4
		"scots":
			n1.noise_type = FastNoiseLite.TYPE_CELLULAR
			n1.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
			n1.frequency = 0.7
		"cypress", "banana":
			n1.frequency = 1.2
			n1.fractal_octaves = 3
		_:
			n1.frequency = 0.6
			n1.fractal_octaves = 3

	# Conifer bark (seen up close in the forests) is painted at twice the
	# resolution, with flaking plates, deep fissures and lichen.
	var fine := kind in FINE_BARK
	var bw := BARK_W * 2
	var bh := BARK_H * 2
	var k := float(BARK_H) / bh
	var n3 := FastNoiseLite.new()
	n3.seed = seed_value + 2
	n3.frequency = 0.9
	n3.fractal_octaves = 2
	var nl := FastNoiseLite.new()
	nl.seed = seed_value + 3
	nl.frequency = 0.5
	nl.fractal_octaves = 3
	var height := Image.create(bw, bh, false, Image.FORMAT_RGBA8)
	var albedo := Image.create(bw, bh, false, Image.FORMAT_RGBA8)
	var radius := 2.0
	for y in bh:
		var t := float(y) / bh
		var yy := y * k
		for x in bw:
			var a := TAU * x / bw
			var xi := int(x * k)
			var h := lerpf(_bark_h(kind, n1, n2, a, radius, yy, xi), _bark_h(kind, n1, n2, a, radius, yy - BARK_H, xi), t)
			var tone := n2.get_noise_3d(cos(a) * radius * 0.5, yy * 0.02, sin(a) * radius * 0.5) * 0.5 + 0.5
			if not fine:
				# fine grain along the trunk, and pores across it
				var cx := cos(a) * radius
				var cz := sin(a) * radius
				var g0 := n3.get_noise_3d(cx * 9.0, yy * 0.35, cz * 9.0) + n3.get_noise_3d(cx * 22.0, yy * 2.2, cz * 22.0) * 0.5
				var g1 := n3.get_noise_3d(cx * 9.0, (yy - BARK_H) * 0.35, cz * 9.0) + n3.get_noise_3d(cx * 22.0, (yy - BARK_H) * 2.2, cz * 22.0) * 0.5
				var grain: float = lerpf(g0, g1, t) * float(GRAIN.get(kind, 0.07))
				var hg := clampf(h + grain, 0.0, 1.0)
				height.set_pixel(x, y, Color(hg, hg, hg))
				var bc := _bark_color(kind, hg, tone)
				albedo.set_pixel(x, y, Color(bc.r, bc.g, bc.b, bc.a))
				continue
			var d0 := _fine_bark(kind, n3, nl, a, radius, yy, h)
			var d1 := _fine_bark(kind, n3, nl, a, radius, yy - BARK_H, h)
			var hf := lerpf(d0.x, d1.x, t)
			var lichen := lerpf(d0.y, d1.y, t)
			var c := _bark_color(kind, hf, tone)
			# grey-green crusts and pale scale lichen, dark damp streaks
			c = c.lerp(Color(0.44, 0.5, 0.42).lerp(Color(0.62, 0.66, 0.58), lerpf(d0.z, d1.z, t)), lichen * 0.75)
			height.set_pixel(x, y, Color(hf + lichen * 0.06, hf + lichen * 0.06, hf + lichen * 0.06))
			albedo.set_pixel(x, y, c)

	if kind == "birch":
		# Dark horizontal lenticels.
		for i in 190:
			var x := rng.randi() % bw
			var y := rng.randi() % bh
			var w := rng.randi_range(8, 46)
			var th := rng.randf_range(1.2, 3.4)
			for dx in w:
				# a lens: thickest in the middle, ragged
				var half := th * sin(PI * (dx + 0.5) / w) + rng.randf_range(-0.4, 0.4)
				for dy in range(-int(half), int(half) + 1):
					var px := (x + dx) % bw
					var py := (y + dy + bh) % bh
					var old := albedo.get_pixel(px, py)
					albedo.set_pixel(px, py, old.lerp(Color(0.12, 0.11, 0.1), 0.92))
					height.set_pixel(px, py, Color(0.2, 0.2, 0.2))
		# big black scars where branches were, each with its dark moustache
		for i in 5:
			var cx := rng.randi() % bw
			var cy := rng.randi() % bh
			var rw := rng.randf_range(9.0, 18.0)
			for dy in range(-22, 23):
				for dx in range(-int(rw) - 14, int(rw) + 15):
					var e := Vector2(dx / rw, (dy + absf(dx) * 0.55) / 7.0).length()
					if e < 1.0:
						var px := (cx + dx + bw) % bw
						var py := (cy + dy + bh) % bh
						var sk := smoothstep(1.0, 0.55, e)
						albedo.set_pixel(px, py, albedo.get_pixel(px, py).lerp(Color(0.09, 0.085, 0.08), sk * 0.95))
						height.set_pixel(px, py, height.get_pixel(px, py).lerp(Color(0.12, 0.12, 0.12), sk))
	elif kind == "cactus":
		# Areoles (spine clusters) in columns along the ribs.
		for col in 12:
			var x := int((col + 0.5) * bw / 12.0)
			for y in range(rng.randi() % 24, bh, 24):
				for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(2, 0), Vector2i(0, 2)]:
					albedo.set_pixel((x + d.x + bw) % bw, (y + d.y + bh) % bh, Color(0.78, 0.74, 0.58))

	elif kind == "flesh":
		# Pustules: round swellings that glow (alpha 0).
		for i in 70:
			var c := Vector2(rng.randi() % bw, rng.randi() % bh)
			var r := rng.randf_range(4.0, 9.0)
			for dy in range(-10, 11):
				for dx in range(-10, 11):
					var d := Vector2(dx, dy).length() / r
					if d < 1.0:
						var px := (int(c.x) + dx + bw) % bw
						var py := (int(c.y) + dy + bh) % bh
						albedo.set_pixel(px, py, Color(0.75, 0.82, 0.3).lerp(Color(1, 1, 0.75), (1.0 - d) * 0.5) * Color(1, 1, 1, 0) + Color(0, 0, 0, d * 0.4))
						height.set_pixel(px, py, Color(1.0 - d * 0.4, 1.0 - d * 0.4, 1.0 - d * 0.4))

	height.bump_map_to_normal_map(9.0 if fine else 8.0)
	albedo.generate_mipmaps()
	height.generate_mipmaps()
	return [albedo, height]


## How strongly the fine grain shows on the plainer barks (smooth ones hardly at all).
const GRAIN := {"birch": 0.03, "fever": 0.03, "cactus": 0.02, "stalk": 0.03, "alien": 0.04, "quartz": 0.05, "flesh": 0.04,
	"baobab": 0.05, "mangrove": 0.06, "jungle": 0.08, "oak": 0.11, "willow": 0.11, "acacia": 0.1, "maple": 0.09, "dead": 0.08}

## Barks with flaking plates, deep fissures and lichen on top.
const FINE_BARK := ["spruce", "scots", "larch", "pine"]


## Fine conifer detail on top of the base height `h`:
## returns (height, lichen cover 0..1, lichen tone 0..1).
static func _fine_bark(kind: String, n3: FastNoiseLite, nl: FastNoiseLite, a: float, r: float, y: float, h: float) -> Vector3:
	var cx := cos(a) * r
	var cz := sin(a) * r
	var plate := smoothstep(0.15, 0.4, h)
	# flaking: thin layers peeling off the plates, stepped like scales
	var f := n3.get_noise_3d(cx * 3.5, y * (0.22 if kind in ["scots", "pine"] else 0.4), cz * 3.5)
	var layers := roundf(f * 3.0) / 3.0
	var hf := h + plate * (f * 0.1 + layers * 0.09)
	# fine grain across the plates
	hf += plate * n3.get_noise_3d(cx * 14.0, y * 1.6, cz * 14.0) * 0.05
	# deep, dark fissures between the plates
	hf *= lerpf(0.25, 1.0, smoothstep(0.06, 0.3, h))
	# lichen in patches, more on the plates than in the cracks
	var patch := nl.get_noise_3d(cx * 0.8, y * 0.03, cz * 0.8)
	var speck := n3.get_noise_3d(cx * 4.5, y * 0.45, cz * 4.5)
	var lichen := smoothstep(0.22, 0.5, patch) * smoothstep(-0.3, 0.3, speck) * plate
	var ltone := clampf(speck * 0.8 + 0.5, 0.0, 1.0)
	return Vector3(clampf(hf, 0.0, 1.0), lichen, ltone)


static func _bark_h(kind: String, n1: FastNoiseLite, n2: FastNoiseLite, a: float, r: float, y: float, x: int) -> float:
	var cx := cos(a) * r
	var cz := sin(a) * r
	match kind:
		"oak", "willow", "acacia":
			var v := absf(n1.get_noise_3d(cx, y * (0.06 if kind != "willow" else 0.035), cz))
			var cross := n2.get_noise_3d(cx * 2.0, y * 0.15, cz * 2.0) * 0.25
			return clampf(pow(v * 2.2, 0.6) + cross, 0.0, 1.0)
		"dead":
			var v := absf(n1.get_noise_3d(cx, y * 0.025, cz))
			return clampf(0.75 - smoothstep(0.0, 0.08, 0.08 - v) * 0.6 + n2.get_noise_3d(cx, y * 0.2, cz) * 0.1, 0.0, 1.0)
		"pine", "spruce", "scots", "larch":
			# (cellular distance2-sub noise runs about -1 at a cell edge to
			# -0.5 inside: edges are the fissures between plates)
			var c := n1.get_noise_3d(cx, y * (0.045 if kind in ["pine", "scots"] else 0.12), cz)
			return clampf((c + 0.97) * 2.9, 0.0, 1.0)
		"charred":
			# Burnt: deep cracks between charred blocks (the cracks smoulder).
			var v := absf(n1.get_noise_3d(cx, y * 0.03, cz))
			var blocks := absf(n2.get_noise_3d(cx * 2.5, y * 0.12, cz * 2.5))
			return clampf(0.8 - smoothstep(0.0, 0.07, 0.07 - v) * 0.7 - smoothstep(0.0, 0.05, 0.05 - blocks) * 0.4, 0.0, 1.0)
		"flesh":
			# Swollen, sinewy: long twisted cords with knots.
			var cord := 0.5 + 0.5 * sin(a * 5.0 + y * 0.05 + n1.get_noise_3d(cx, y * 0.02, cz) * 3.0)
			return clampf(0.4 + cord * 0.35 + n2.get_noise_3d(cx * 3.0, y * 0.15, cz * 3.0) * 0.2, 0.0, 1.0)
		"stalk":
			# Mushroom stem: fine vertical fibres and soft rings.
			var fib := n1.get_noise_3d(cx * 3.0, y * 0.006, cz * 3.0)
			return clampf(0.7 + fib * 0.35 + sin(y * 0.12) * 0.04, 0.0, 1.0)
		"alien":
			# Smooth pale bark with dark bands winding round the trunk.
			var band := 0.5 + 0.5 * sin(a * 2.0 + y * 0.09 + n1.get_noise_3d(cx, y * 0.02, cz) * 2.0)
			return clampf(0.5 + smoothstep(0.55, 0.85, band) * 0.22 + n2.get_noise_3d(cx * 2.0, y * 0.1, cz * 2.0) * 0.12, 0.0, 1.0)
		"cypress", "banana":
			# Long vertical fibres / sheath streaks.
			var f := n1.get_noise_3d(cx * 2.2, y * 0.008, cz * 2.2)
			return clampf(0.55 + f * 0.9 + n2.get_noise_3d(cx, y * 0.1, cz) * 0.1, 0.0, 1.0)
		"fever", "mangrove":
			# Smooth, with a little mottling.
			return clampf(0.72 + n1.get_noise_3d(cx * 0.8, y * 0.03, cz * 0.8) * 0.18, 0.0, 1.0)
		"palm":
			var ring := fmod(y + 1000.0, 24.0) / 24.0
			var band := smoothstep(0.0, 0.25, ring) * (1.0 - smoothstep(0.7, 1.0, ring))
			return clampf(0.35 + band * 0.5 + n1.get_noise_3d(cx, y * 0.2, cz) * 0.15, 0.0, 1.0)
		"cactus":
			var rib := 0.5 + 0.5 * cos(float(x) / BARK_W * TAU * 12.0)
			return clampf(0.3 + rib * 0.6 + n1.get_noise_3d(cx, y * 0.05, cz) * 0.08, 0.0, 1.0)
		"jungle":
			return clampf(n1.get_noise_3d(cx, y * 0.03, cz) * 0.25 + 0.7, 0.0, 1.0)
		"quartz":
			# Rough crystal rock: blocky facets.
			return clampf(0.55 + n1.get_noise_3d(cx * 1.5, y * 0.05, cz * 1.5) * 0.45, 0.0, 1.0)
		"baobab":
			# Smooth, with soft vertical folds and the odd horizontal wrinkle.
			var fold := n1.get_noise_3d(cx * 1.6, y * 0.012, cz * 1.6)
			var wrinkle := n2.get_noise_3d(cx * 3.0, y * 0.25, cz * 3.0)
			return clampf(0.62 + fold * 0.35 + wrinkle * 0.08, 0.0, 1.0)
		_:
			return clampf(n1.get_noise_3d(cx, y * 0.04, cz) * 0.3 + 0.75, 0.0, 1.0)


static func _bark_color(kind: String, h: float, tone: float) -> Color:
	match kind:
		"quartz":
			return Color(0.3, 0.28, 0.36).lerp(Color(0.72, 0.7, 0.8), h).lerp(Color(0.6, 0.66, 0.78), tone * 0.3)
		"oak":
			var c := Color(0.11, 0.09, 0.07).lerp(Color(0.40, 0.36, 0.31), h)
			return c.lerp(Color(0.26, 0.31, 0.15), smoothstep(0.6, 0.85, tone) * 0.5)
		"maple":
			var c := Color(0.20, 0.18, 0.16).lerp(Color(0.47, 0.44, 0.40), h)
			return c.lerp(Color(0.30, 0.34, 0.20), smoothstep(0.65, 0.9, tone) * 0.4)
		"willow":
			return Color(0.13, 0.11, 0.09).lerp(Color(0.42, 0.38, 0.32), h)
		"acacia":
			return Color(0.10, 0.07, 0.05).lerp(Color(0.36, 0.27, 0.19), h)
		"dead":
			var c := Color(0.20, 0.18, 0.16).lerp(Color(0.62, 0.58, 0.52), h)
			return c.lerp(Color(0.45, 0.42, 0.38), tone * 0.3)
		"pine":
			var plate := Color(0.38, 0.26, 0.18).lerp(Color(0.50, 0.35, 0.24), tone)
			return Color(0.10, 0.08, 0.07).lerp(plate, smoothstep(0.15, 0.55, h))
		"spruce":
			var plate := Color(0.30, 0.24, 0.19).lerp(Color(0.40, 0.33, 0.26), tone)
			return Color(0.14, 0.11, 0.09).lerp(plate, smoothstep(0.2, 0.6, h))
		"palm":
			return Color(0.22, 0.19, 0.15).lerp(Color(0.52, 0.47, 0.38), h).lerp(Color(0.35, 0.30, 0.22), tone * 0.3)
		"cactus":
			return Color(0.10, 0.20, 0.08).lerp(Color(0.24, 0.40, 0.16), h).lerp(Color(0.30, 0.38, 0.20), tone * 0.25)
		"baobab":
			var c := Color(0.22, 0.19, 0.17).lerp(Color(0.45, 0.40, 0.35), h)
			return c.lerp(Color(0.55, 0.45, 0.40), smoothstep(0.5, 0.9, tone) * 0.4)
		"scots":
			var plate := Color(0.46, 0.32, 0.23).lerp(Color(0.62, 0.42, 0.28), tone)
			plate = plate.lerp(Color(0.42, 0.40, 0.37), smoothstep(0.55, 0.9, h) * 0.35)
			return Color(0.10, 0.08, 0.07).lerp(plate, smoothstep(0.15, 0.5, h))
		"larch":
			var plate := Color(0.36, 0.27, 0.22).lerp(Color(0.46, 0.34, 0.27), tone)
			return Color(0.14, 0.10, 0.08).lerp(plate, smoothstep(0.2, 0.6, h))
		"cypress":
			return Color(0.24, 0.15, 0.10).lerp(Color(0.50, 0.36, 0.26), h).lerp(Color(0.42, 0.40, 0.36), tone * 0.35)
		"banana":
			return Color(0.20, 0.26, 0.10).lerp(Color(0.42, 0.46, 0.20), h).lerp(Color(0.40, 0.30, 0.18), smoothstep(0.55, 0.9, tone) * 0.6)
		"charred":
			if h < 0.22:
				# embers in the deepest cracks (alpha 0: they glow)
				return Color(1.0, 0.36, 0.06, 0.0).lerp(Color(0.1, 0.03, 0.02, 1.0), smoothstep(0.08, 0.22, h))
			return Color(0.025, 0.022, 0.02).lerp(Color(0.13, 0.12, 0.11), h).lerp(Color(0.3, 0.29, 0.27), smoothstep(0.75, 0.95, tone) * 0.4)
		"flesh":
			var c := Color(0.16, 0.05, 0.06).lerp(Color(0.46, 0.2, 0.18), h)
			return c.lerp(Color(0.38, 0.36, 0.3), smoothstep(0.6, 0.9, tone) * 0.35)
		"stalk":
			return Color(0.55, 0.6, 0.62).lerp(Color(0.86, 0.88, 0.9), h).lerp(Color(0.5, 0.7, 0.75), tone * 0.25)
		"alien":
			return Color(0.22, 0.2, 0.24).lerp(Color(0.56, 0.54, 0.56), h).lerp(Color(0.32, 0.42, 0.4), smoothstep(0.6, 0.9, tone) * 0.35)
		"fever":
			# Powdery yellow-green bark.
			return Color(0.50, 0.55, 0.26).lerp(Color(0.70, 0.72, 0.38), h).lerp(Color(0.55, 0.50, 0.30), tone * 0.3)
		"mangrove":
			return Color(0.26, 0.24, 0.21).lerp(Color(0.46, 0.43, 0.38), h).lerp(Color(0.30, 0.32, 0.26), tone * 0.4)
		"jungle":
			var c := Color(0.30, 0.29, 0.26).lerp(Color(0.50, 0.48, 0.43), h)
			return c.lerp(Color(0.40, 0.48, 0.30), smoothstep(0.55, 0.85, tone) * 0.5)
		_:
			var w := 0.78 + h * 0.12 + tone * 0.06
			return Color(w, w * 0.985, w * 0.94)


# --------------------------------------------------------------------------
# Foliage
# --------------------------------------------------------------------------

static func leaves(kind: String, seed_value: int) -> Image:
	var own := _override("leaves_" + kind)
	if own != null:
		return own
	match kind:
		"spruce":
			return spruce_spray(seed_value, false)
		"fir":
			return spruce_spray(seed_value, true)
		"pine_tuft":
			return pine_tuft(seed_value, Color(1, 1, 1))
		"scots_tuft":
			return pine_tuft(seed_value, Color(0.95, 1.05, 0.85))
		"larch":
			return larch(seed_value)
		"larch_summer":
			return larch(seed_value, true)
		"acacia":
			return acacia(seed_value, "acacia")
		"fever":
			return acacia(seed_value, "fever")
		"banana":
			return banana(seed_value)
		"cypress":
			return cypress(seed_value)
		"willow":
			return willow(seed_value)
		"palm":
			return palm_frond(seed_value)
		"lantern":
			return lantern(seed_value)
		"spiral":
			return spiral_frond(seed_value)
		"mushroom_cap":
			return mushroom_cap(seed_value)
		"crystal":
			return crystal(seed_value)
		"blight":
			return blight_strand(seed_value)
		_:
			return broadleaf(kind, seed_value)


# The foliage painters work in units: 256 across the picture, whatever its size in
# pixels (LEAF). K pixels to the unit. Everything is laid down anti-aliased.
static func _blank(base: Color) -> Image:
	var img := Image.create(LEAF, LEAF, false, Image.FORMAT_RGBA8)
	img.fill(Color(base.r, base.g, base.b, 0.0))
	return img


## One pixel of paint laid over what is there, `cov` of the pixel covered.
static func _px(img: Image, x: int, y: int, r: float, g: float, b: float, cov: float) -> void:
	if cov < 0.004 or x < 0 or y < 0 or x >= LEAF or y >= LEAF:
		return
	var o := img.get_pixel(x, y)
	if o.a < 0.004:
		img.set_pixel(x, y, Color(r, g, b, cov))
		return
	var k := cov / (cov + o.a * (1.0 - cov))
	img.set_pixel(x, y, Color(o.r + (r - o.r) * k, o.g + (g - o.g) * k, o.b + (b - o.b) * k, o.a + cov * (1.0 - o.a)))


## A fine line (a needle, a leaf stalk) from a to b, shading from c0 to c1.
static func _hair(img: Image, a: Vector2, b: Vector2, c0: Color, c1: Color, gain := 1.0) -> void:
	var pa := a * K
	var pb := b * K
	var n := int(pa.distance_to(pb) / 0.75) + 1
	for i in n + 1:
		var t := float(i) / n
		var p := pa.lerp(pb, t)
		var x := int(floor(p.x - 0.5))
		var y := int(floor(p.y - 0.5))
		var fx := p.x - 0.5 - x
		var fy := p.y - 0.5 - y
		var r := c0.r + (c1.r - c0.r) * t
		var g := c0.g + (c1.g - c0.g) * t
		var bl := c0.b + (c1.b - c0.b) * t
		_px(img, x, y, r, g, bl, minf((1.0 - fx) * (1.0 - fy) * gain, 1.0))
		_px(img, x + 1, y, r, g, bl, minf(fx * (1.0 - fy) * gain, 1.0))
		_px(img, x, y + 1, r, g, bl, minf((1.0 - fx) * fy * gain, 1.0))
		_px(img, x + 1, y + 1, r, g, bl, minf(fx * fy * gain, 1.0))


static func _line(img: Image, a: Vector2, b: Vector2, c: Color, thick: bool) -> void:
	if thick:
		_stroke(img, a, b, 1.5, 1.2, c)
	else:
		_hair(img, a, b, c, c, 1.4)


## A round-ended stroke from a to b, w0 units wide at a and w1 at b.
static func _stroke(img: Image, a: Vector2, b: Vector2, w0: float, w1: float, c: Color) -> void:
	var pa := a * K
	var pb := b * K
	var parts := int(pa.distance_to(pb) / 20.0) + 1
	for s in parts:
		var t0 := float(s) / parts
		var t1 := float(s + 1) / parts
		var q0 := pa.lerp(pb, t0)
		var q1 := pa.lerp(pb, t1)
		var r0 := lerpf(w0, w1, t0) * K * 0.5
		var r1 := lerpf(w0, w1, t1) * K * 0.5
		var rm := maxf(r0, r1) + 1.0
		var x0 := maxi(int(floor(minf(q0.x, q1.x) - rm)), 0)
		var x1 := mini(int(ceil(maxf(q0.x, q1.x) + rm)), LEAF - 1)
		var y0 := maxi(int(floor(minf(q0.y, q1.y) - rm)), 0)
		var y1 := mini(int(ceil(maxf(q0.y, q1.y) + rm)), LEAF - 1)
		var d := q1 - q0
		var dd := maxf(d.length_squared(), 0.0001)
		for y in range(y0, y1 + 1):
			var py := y + 0.5 - q0.y
			for x in range(x0, x1 + 1):
				var px := x + 0.5 - q0.x
				var t := clampf((px * d.x + py * d.y) / dd, 0.0, 1.0)
				var ex := px - d.x * t
				var ey := py - d.y * t
				var cov := r0 + (r1 - r0) * t - sqrt(ex * ex + ey * ey) + 0.5
				if cov > 0.0:
					_px(img, x, y, c.r, c.g, c.b, minf(cov, 1.0))


## A round blob, `inner` at the middle shading to `outer` at the rim.
static func _disc(img: Image, c: Vector2, r: float, inner: Color, outer: Color) -> void:
	var pc := c * K
	var rp := r * K
	for y in range(int(pc.y - rp) - 1, int(pc.y + rp) + 2):
		for x in range(int(pc.x - rp) - 1, int(pc.x + rp) + 2):
			var d := Vector2(x + 0.5 - pc.x, y + 0.5 - pc.y).length()
			var cov := rp - d + 0.5
			if cov > 0.0:
				var col := inner.lerp(outer, clampf(d / rp, 0.0, 1.0))
				_px(img, x, y, col.r, col.g, col.b, minf(cov, 1.0))


const OVATE := 0   # widest below the middle, a pointed tip (and the old plain leaf)
const OAK := 1     # round lobes
const BIRCH := 2   # a toothed triangle
const MAPLE := 3   # five pointed lobes
const LANCE := 4   # long and narrow, tapering to a drip tip

## One leaf, anti-aliased, with a midrib, side veins and the two halves of the blade
## catching the light differently. c: its middle, ang: the way it points, L and W: half
## its length and width, all in units.
static func _leaf(img: Image, c: Vector2, ang: float, L: float, W: float, base: Color, serrate: float, lobes: int, shape := OVATE) -> void:
	if lobes > 0:
		shape = MAPLE
	var ca := cos(ang)
	var sa := sin(ang)
	var pc := c * K
	var lp := L * K
	var wp := W * K
	var ext := lp if shape == MAPLE else wp * 1.3
	var hx := absf(ca) * lp + absf(sa) * ext + 1.5
	var hy := absf(sa) * lp + absf(ca) * ext + 1.5
	var x0 := maxi(int(pc.x - hx), 0)
	var x1 := mini(int(pc.x + hx) + 1, LEAF - 1)
	var y0 := maxi(int(pc.y - hy), 0)
	var y1 := mini(int(pc.y + hy) + 1, LEAF - 1)
	# the half of the blade turned to the top of the picture is the brighter
	var light := -ca
	var rib_r := minf(base.r * 1.45 + 0.04, 1.0)
	var rib_g := minf(base.g * 1.3 + 0.04, 1.0)
	var rib_b := minf(base.b * 1.1 + 0.02, 1.0)
	var rib_w := 0.6 * K if wp > 5.0 else 0.45 * K
	var veins := 6.5 if shape != LANCE else 11.0
	var rm := 1.45 * lp
	var ph := c.x * 0.37
	for yy in range(y0, y1 + 1):
		var dy := yy + 0.5 - pc.y
		for xx in range(x0, x1 + 1):
			var dx := xx + 0.5 - pc.x
			var lx := dx * ca + dy * sa
			var ly := -dx * sa + dy * ca
			var al := absf(ly)
			var cov := 0.0
			var shade := 1.0
			var m := 0.0
			if shape == MAPLE:
				var ox := lx + 0.45 * lp
				var r := sqrt(ox * ox + ly * ly)
				if r > rm + 1.0:
					continue
				var ath := absf(atan2(ly, ox))
				var d0 := ath
				var d1 := absf(ath - 0.92)
				var d2 := absf(ath - 1.8)
				var lim := maxf(maxf(1.0 - pow(d0 / 0.42, 1.3), 0.88 * (1.0 - pow(d1 / 0.4, 1.3))),
					maxf(0.52 * (1.0 - pow(d2 / 0.42, 1.3)), 0.34))
				var saw := ath * 6.5 + ph
				saw -= floorf(saw)
				lim *= rm * (1.0 - 0.07 * absf(saw - 0.5) * 2.0)
				cov = lim - r + 0.5
				if cov <= 0.0:
					continue
				shade = 0.84 + 0.13 * clampf(ly / (0.8 * lp), -1.0, 1.0) * light + 0.1 * r / rm
				m = maxf(0.0, 1.0 - minf(minf(d0, d1), d2) * r / rib_w) * minf(r / (3.0 * K), 1.0)
			else:
				var u := (lx + lp) / (2.0 * lp)
				if u <= 0.0 or u >= 1.0:
					continue
				var wl := 0.0
				if shape == OAK:
					wl = wp * pow(sin(PI * pow(u, 1.2)), 0.6) * (0.76 + 0.24 * cos(u * 17.0 + ph + signf(ly) * 0.7))
				elif shape == BIRCH:
					var saw := u * 11.0
					saw -= floorf(saw)
					wl = wp * minf(u * 4.0, 1.0) * pow(1.0 - u, 0.65) * 1.25 * (1.0 - 0.13 * absf(saw - 0.5) * 2.0)
				elif shape == LANCE:
					wl = wp * sin(PI * pow(u, 0.62))
				else:
					wl = wp * pow(sin(PI * pow(u, 0.7)), 0.85)
					if serrate > 0.0:
						wl *= 1.0 - serrate * (0.5 + 0.5 * sin(u * 40.0))
				cov = wl - al + 0.5
				if cov <= 0.0:
					continue
				var v := ly / maxf(wl, 0.75)
				var av := minf(absf(v), 1.0)
				var fv := u * veins - av * 0.8
				fv -= floorf(fv)
				shade = 0.86 + 0.14 * v * light + (u - 0.5) * 0.1 + maxf(0.0, 1.0 - absf(fv - 0.12) * 9.0) * 0.07 * (1.0 - av * 0.6) \
					- maxf(av - 0.72, 0.0) * 0.4
				m = maxf(0.0, 1.0 - al / rib_w) * (1.0 - u * 0.6)
			var r2 := base.r * shade
			var g2 := base.g * shade
			var b2 := base.b * shade
			if m > 0.0:
				m *= 0.6
				r2 += (rib_r - r2) * m
				g2 += (rib_g - g2) * m
				b2 += (rib_b - b2) * m
			_px(img, xx, yy, r2, g2, b2, minf(cov, 1.0))


## A forked twig covered in leaves; the palette decides the season. Leaves sit along the
## twigs in turn, left and right, on short stalks, over a darker layer of the leaves
## behind them.
static func broadleaf(kind: String, seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pal: Array = PALETTES.get(kind, PALETTES["oak"])
	var img := _blank(pal[0])
	var shape := OVATE
	var size := Vector2(9.0, 12.0)
	var wide := Vector2(0.42, 0.52)
	var gap := 0.85
	if kind.begins_with("birch"):
		shape = BIRCH
		size = Vector2(6.5, 9.0)
		wide = Vector2(0.58, 0.7)
		gap = 0.8
	elif kind.begins_with("maple"):
		shape = MAPLE
		size = Vector2(9.5, 13.0)
		gap = 1.15
	elif kind == "jungle":
		shape = LANCE
		size = Vector2(16.0, 23.0)
		wide = Vector2(0.28, 0.36)
		gap = 0.6
	elif kind.begins_with("oak"):
		shape = OAK
		size = Vector2(9.5, 13.5)
		wide = Vector2(0.48, 0.58)
	var room := size.y * 2.0 + 3.0     # a leaf's length: twigs stop this far short of the edge
	var end := Vector2(256.0 - room, 128 + rng.randf_range(-8, 8))
	var twigs := [[Vector2(1, 128), end, 1.9]]
	for k in 9:
		var x := 16.0 + k * 25.0 + rng.randf_range(-5.0, 5.0)
		var sgn := -1.0 if k % 2 == 0 else 1.0
		var a := Vector2(x, 128.0 + (end.y - 128.0) * x / 250.0)
		var reach := rng.randf_range(62.0, 108.0) * (0.35 + 0.65 * sin(PI * pow(clampf(x / 236.0, 0.0, 1.0), 0.75)))
		var b := a + Vector2.from_angle(sgn * rng.randf_range(0.75, 1.15)) * reach
		b = Vector2(minf(b.x, 256.0 - room), clampf(b.y, room, 256.0 - room))
		twigs.append([a, b, 1.15])
		for j in 2:
			var p := a.lerp(b, rng.randf_range(0.3, 0.75))
			var d := (b - a).angle() + (1.0 if j == 0 else -1.0) * rng.randf_range(0.5, 0.9)
			var e := p + Vector2.from_angle(d) * reach * rng.randf_range(0.3, 0.45)
			twigs.append([p, Vector2(minf(e.x, 256.0 - room), clampf(e.y, room, 256.0 - room)), 0.8])
	# the leaves behind: in shade, and a little bluer
	for i in 70 if shape != LANCE else 30:
		var t: Array = twigs[rng.randi() % twigs.size()]
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		var L := rng.randf_range(size.x, size.y)
		var ang := (b - a).angle() + rng.randf_range(-1.5, 1.5)
		var c := a.lerp(b, rng.randf_range(0.1, 1.0)) + Vector2.from_angle(ang) * rng.randf_range(L * 0.6, L * 1.7)
		var base: Color = pal[rng.randi() % pal.size()]
		var j := rng.randf_range(0.5, 0.66)
		_leaf(img, c, ang, L, L * rng.randf_range(wide.x, wide.y), Color(base.r * j, base.g * j * 1.03, base.b * j * 1.2), 0.0, 0, shape)
	var wood := Color(0.27, 0.2, 0.13)
	for t in twigs:
		_stroke(img, t[0], t[1], t[2], float(t[2]) * 0.5, wood)
	for t in twigs:
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		var dir := (b - a).normalized()
		var length := a.distance_to(b)
		var s := rng.randf_range(3.0, 8.0)
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var L := rng.randf_range(size.x, size.y)
		while s < length:
			L = rng.randf_range(size.x, size.y)
			var p := a + dir * s
			var ang := dir.angle() + side * rng.randf_range(0.5, 1.15)
			var foot := p + Vector2.from_angle(ang) * rng.randf_range(1.5, 3.5)
			_hair(img, p, foot, wood, Color(0.36, 0.34, 0.16), 1.2)
			var base: Color = pal[rng.randi() % pal.size()]
			var j := rng.randf_range(0.86, 1.12)
			_leaf(img, foot + Vector2.from_angle(ang) * L * 0.95, ang, L, L * rng.randf_range(wide.x, wide.y),
				Color(base.r * j, base.g * j, base.b * j), 0.0, 0, shape)
			side = -side
			s += L * gap * rng.randf_range(0.75, 1.25)
		# and one at the tip
		var tip := dir.angle() + rng.randf_range(-0.3, 0.3)
		var tb: Color = pal[rng.randi() % pal.size()]
		_leaf(img, b + Vector2.from_angle(tip) * L, tip, L, L * rng.randf_range(wide.x, wide.y), Color(tb.r * 1.06, tb.g * 1.06, tb.b), 0.0, 0, shape)
	return _finish(img)


## Spruce spray: a main twig with side twigs and their twiglets, all thickly clothed in
## short needles: dark where they are old and crowded, brighter at the growing tips.
static func spruce_spray(seed_value: int, blue: bool) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := _blank(Color(0.08, 0.17, 0.08))
	# [from, to, body width, how young 0..1]
	var twigs := [[Vector2(1, 128), Vector2(250, 126), 5.5, 0.0]]
	for k in range(1, 13):
		var x := k * 19.0
		var spread := 106.0 * sin(PI * pow(x / 256.0, 0.55)) * (1.0 - x / 256.0 * 0.45)
		for sgn: float in [-1.0, 1.0]:
			var a := Vector2(x + rng.randf_range(-4.0, 4.0), 128.0 - x * 0.008)
			var b := a + Vector2(spread * rng.randf_range(0.5, 0.72), sgn * spread * rng.randf_range(0.72, 1.0))
			twigs.append([a, b, 4.2, 0.35])
			var length := a.distance_to(b)
			var s := rng.randf_range(9.0, 15.0)
			var flip := sgn
			while s < length - 5.0:
				var p := a.lerp(b, s / length)
				var d := (b - a).angle() + flip * rng.randf_range(0.5, 0.85)
				twigs.append([p, p + Vector2.from_angle(d) * rng.randf_range(8.0, 17.0) * (1.0 - s / length * 0.4), 3.0, 0.8])
				flip = -flip
				s += rng.randf_range(8.0, 13.0)
	# the dark body of crowded needles
	var deep := Color(0.035, 0.085, 0.05)
	if blue:
		deep = Color(0.035, 0.085, 0.085)
	for t in twigs:
		_stroke(img, t[0], t[1], t[2], float(t[2]) * 0.55, deep)
	_stroke(img, Vector2(1, 128), Vector2(120, 127), 1.6, 0.8, Color(0.24, 0.17, 0.1))
	for t in twigs:
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		var dir := (b - a).normalized()
		var length := a.distance_to(b)
		var young: float = t[3]
		var i := 0.0
		while i < length:
			var p := a + dir * i
			var tip := i / length
			var taper := 1.0 - tip * 0.45
			for sgn: float in [-1.0, 1.0]:
				var nd := dir.rotated(sgn * rng.randf_range(0.55, 1.05))
				var g := rng.randf()
				var fresh := clampf(young * 0.6 + tip * 0.5, 0.0, 1.0)
				var c0 := Color(0.045 + g * 0.03, 0.11 + g * 0.05, 0.06 + g * 0.03)
				var c1 := Color(0.07 + g * 0.05 + fresh * 0.07, 0.17 + g * 0.08 + fresh * 0.12, 0.08 + g * 0.04 + fresh * 0.02)
				if blue:
					c0 = Color(c0.r * 0.85, c0.g * 0.95, c0.b * 1.6 + 0.02)
					c1 = Color(c1.r * 0.85, c1.g * 0.98, c1.b * 1.7 + 0.03)
				_hair(img, p, p + nd * rng.randf_range(3.6, 6.2) * taper, c0, c1, 1.5)
			i += 0.9
	return _finish(img)


## Pine tuft: shoots forking out from the twig, with a round burst of long needles at
## every tip and more along the shoots.
static func pine_tuft(seed_value: int, tint: Color) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := _blank(Color(0.12, 0.22, 0.12))
	var origin := Vector2(4, 128)
	var shoots := []
	var bursts := []      # [where, the way the shoot runs, size]
	for k in 5:
		var ang := lerpf(-0.78, 0.78, float(k) / 4.0) + rng.randf_range(-0.1, 0.1)
		var length := rng.randf_range(125.0, 205.0)
		var end := origin + Vector2.from_angle(ang) * length
		end.y = clampf(end.y, 22.0, 234.0)
		shoots.append([origin, end, 1.9])
		bursts.append([end, ang, 1.15])
		var s := length * rng.randf_range(0.3, 0.4)
		var flip := 1.0 if rng.randf() < 0.5 else -1.0
		while s < length - 16.0:
			var p := origin.lerp(end, s / length)
			var a2 := ang + flip * rng.randf_range(0.45, 0.9)
			var e2 := p + Vector2.from_angle(a2) * rng.randf_range(22.0, 48.0)
			e2 = Vector2(minf(e2.x, 236.0), clampf(e2.y, 20.0, 236.0))
			shoots.append([p, e2, 1.2])
			bursts.append([e2, a2, 1.0])
			bursts.append([p.lerp(e2, 0.5), a2, 0.8])
			flip = -flip
			s += rng.randf_range(20.0, 34.0)
	var wood := Color(0.3, 0.2, 0.13)
	for sh in shoots:
		_stroke(img, sh[0], sh[1], sh[2], float(sh[2]) * 0.55, wood)
	# the crowded heart of every burst, then its needles
	for b in bursts:
		_disc(img, b[0], 5.5 * float(b[2]), Color(0.05, 0.11, 0.07) * tint, Color(0.06, 0.13, 0.08) * tint)
	for b in bursts:
		var p: Vector2 = b[0]
		var size: float = b[2]
		for n in int(34 * size):
			var nd := Vector2.from_angle(float(b[1]) + rng.randfn() * 1.25)
			var g := rng.randf()
			var c0 := Color(0.06 + g * 0.03, 0.13 + g * 0.05, 0.08 + g * 0.03) * tint
			var c1 := Color(0.11 + g * 0.08, 0.23 + g * 0.12, 0.12 + g * 0.05) * tint
			_hair(img, p + nd * 1.5, p + nd * rng.randf_range(9.0, 15.5) * size, c0, c1, 1.6)
	return _finish(img)


## Acacia: forking twigs with fine paired leaflets.
static func acacia(seed_value: int, palette: String) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pal: Array = PALETTES[palette]
	var img := _blank(pal[0])
	var twigs := [[Vector2(4, 128), Vector2(250, 126)]]
	for k in 9:
		var x := 18.0 + k * 25.0
		var sgn := -1.0 if k % 2 == 0 else 1.0
		twigs.append([Vector2(x, 127), Vector2(x + rng.randf_range(30, 55), 127 + sgn * rng.randf_range(50, 100))])
	for t in twigs:
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		_line(img, a, b, Color(0.25, 0.18, 0.12, 1.0), false)
		var dir := (b - a).normalized()
		var length := a.distance_to(b)
		var i := 3.0
		while i < length:
			var p := a + dir * i
			for sgn: float in [-1.0, 1.0]:
				var c := p + dir.rotated(sgn * 1.25) * 3.0
				var base: Color = pal[rng.randi() % pal.size()]
				_leaf(img, c, dir.angle() + sgn * 1.25, rng.randf_range(3.5, 5.0), 1.35, base, 0.0, 0)
			i += rng.randf_range(2.5, 3.5)
	return _finish(img)


## Willow: hanging strands (along the texture's x axis) of narrow leaves.
static func willow(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pal: Array = PALETTES["willow"]
	var img := _blank(pal[0])
	for strand in 4:
		var y := 128.0 + (strand - 1.5) * 34.0
		var a := Vector2(0, y)
		var b := Vector2(255, y + rng.randf_range(-12, 12))
		_line(img, a, b, Color(0.40, 0.36, 0.20, 1.0), false)
		var x := 2.0
		var sgn := 1.0
		while x < 252.0:
			var p := a.lerp(b, x / 255.0)
			sgn = -sgn
			var ang := sgn * rng.randf_range(0.2, 0.55)
			var L := rng.randf_range(8.0, 13.0)
			var base: Color = pal[rng.randi() % pal.size()]
			var j := rng.randf_range(0.85, 1.12)
			_leaf(img, p + Vector2.from_angle(ang) * L, ang, L, 2.0, Color(base.r * j, base.g * j, base.b * j), 0.0, 0, LANCE)
			x += rng.randf_range(2.2, 4.0)
	return _finish(img)


## Palm frond: a rachis along x with long leaflets sweeping toward the tip.
static func palm_frond(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pal: Array = PALETTES["palm"]
	var img := _blank(pal[0])
	var x := 6.0
	while x < 250.0:
		var u := x / 256.0
		var env := pow(sin(PI * clampf(u * 1.05, 0.0, 1.0)), 0.6)
		for sgn: float in [-1.0, 1.0]:
			var ang: float = sgn * rng.randf_range(0.85, 1.05)
			var L := env * rng.randf_range(100.0, 122.0)
			if L < 3.0:
				continue
			var base: Color = pal[rng.randi() % pal.size()]
			var j := rng.randf_range(0.82, 1.08)
			var p := Vector2(x, 128)
			var e := p + Vector2.from_angle(ang) * L
			_stroke(img, p, e, 3.0, 0.5, Color(base.r * j, base.g * j, base.b * j))
			_hair(img, p, p.lerp(e, 0.8), Color(base.r * 1.25, base.g * 1.2, base.b * 1.05), Color(base.r * 1.4, base.g * 1.3, base.b * 1.1), 0.7)
		x += rng.randf_range(3.6, 5.2)
	_stroke(img, Vector2(0, 128), Vector2(255, 128), 2.4, 1.0, Color(0.52, 0.50, 0.22))
	return _finish(img)


## Larch: short shoots carrying rosettes of soft needles, autumn gold.
static func larch(seed_value: int, summer := false) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := _blank(Color(0.3, 0.42, 0.14) if summer else Color(0.6, 0.45, 0.12))
	var twigs := [[Vector2(2, 128), Vector2(252, 120)]]
	for k in range(1, 10):
		var x := k * 24.0
		for sgn: float in [-1.0, 1.0]:
			var a := Vector2(x + rng.randf_range(-4.0, 4.0), 127)
			var b := a + Vector2(rng.randf_range(30, 60), sgn * rng.randf_range(40, 88) * (1.0 - x / 520.0))
			twigs.append([a, b])
			var p := a.lerp(b, rng.randf_range(0.35, 0.65))
			twigs.append([p, p + Vector2.from_angle((b - a).angle() - sgn * rng.randf_range(0.5, 0.8)) * rng.randf_range(14.0, 26.0)])
	for t in twigs:
		_stroke(img, t[0], t[1], 1.1, 0.6, Color(0.30, 0.22, 0.15))
	for t in twigs:
		var a: Vector2 = t[0]
		var b: Vector2 = t[1]
		var length := a.distance_to(b)
		var i := 3.0
		while i < length:
			var p := a.lerp(b, i / length)
			var g := rng.randf()
			var c := Color(0.62 + g * 0.12, 0.46 + g * 0.12, 0.14 + g * 0.05, 1.0)
			if summer:
				c = Color(0.26 + g * 0.08, 0.42 + g * 0.1, 0.13 + g * 0.04, 1.0)   # soft spring-green needles
			elif rng.randf() < 0.25:
				c = Color(0.48 + g * 0.1, 0.52 + g * 0.1, 0.18, 1.0)   # a few still green
			var dark := Color(c.r * 0.6, c.g * 0.62, c.b * 0.6)
			for n in 14:
				var ang := TAU * n / 14.0 + rng.randf_range(-0.2, 0.2)
				_hair(img, p, p + Vector2.from_angle(ang) * rng.randf_range(4.0, 7.5), dark, c, 1.3)
			i += rng.randf_range(4.5, 7.0)
	return _finish(img)


## Banana leaf: one huge paddle blade along x (base at x = 0), midrib along
## the middle, fine parallel veins and the wind tears banana leaves get.
static func banana(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pal: Array = PALETTES["banana"]
	var img := _blank(pal[0])
	var tears := []
	for i in 9:
		tears.append([rng.randf_range(0.15, 0.95), -1.0 if rng.randf() < 0.5 else 1.0])
	var mid := LEAF * 0.5
	for x in LEAF:
		var u := x / float(LEAF - 1)
		var half := 118.0 * K * pow(sin(PI * clampf(u * 0.97 + 0.03, 0.0, 1.0)), 0.45)
		for y in LEAF:
			var v := (y + 0.5 - mid) / maxf(half, 0.001)
			var av := absf(v)
			if av > 1.0:
				continue
			# Veins run out from the midrib toward the tip.
			var vein := 0.5 + 0.5 * sin((u * 330.0 - av * 90.0))
			var torn := false
			for t in tears:
				if signf(v) == t[1] and absf(u - t[0] - av * 0.12) < 0.005 and av > 0.25:
					torn = true
			if torn:
				continue
			var pf := u * 7.0 + seed_value
			var base: Color = (pal[int(pf) % pal.size()] as Color).lerp(pal[(int(pf) + 1) % pal.size()], smoothstep(0.0, 1.0, pf - floorf(pf)))
			var shade := 0.85 + vein * 0.08 + (1.0 - av) * 0.12 - signf(v) * 0.05
			var c := Color(base.r * shade, base.g * shade, base.b * shade, clampf((1.0 - av) * half + 0.5, 0.0, 1.0))
			# Dry, yellow-brown edges.
			c = c.lerp(Color(0.52, 0.45, 0.20, c.a), smoothstep(0.88, 1.0, av) * 0.7)
			img.set_pixel(x, y, c)
	_stroke(img, Vector2(0, 128), Vector2(255, 128), 2.2, 0.8, Color(0.62, 0.66, 0.36))
	return _finish(img)


## Bald cypress: the top half holds a flat, feathery needle spray, the
## bottom half grey-green strands of Spanish moss (both on one texture so
## the tree needs a single leaf material).
static func cypress(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := _blank(Color(0.2, 0.3, 0.12))
	# Feathery spray in y 0..127.
	_line(img, Vector2(2, 64), Vector2(252, 62), Color(0.32, 0.24, 0.16, 1.0), false)
	for k in range(1, 30):
		var x := k * 8.5
		for sgn: float in [-1.0, 1.0]:
			var s0 := Vector2(x, 64)
			var e := s0 + Vector2(rng.randf_range(16, 26), sgn * rng.randf_range(38, 56) * (1.0 - x / 400.0))
			var dir := (e - s0).normalized()
			var length := s0.distance_to(e)
			var i := 0.0
			while i < length:
				var p := s0 + dir * i
				var g := rng.randf()
				var c := Color(0.22 + g * 0.08, 0.36 + g * 0.1, 0.12 + g * 0.05, 1.0)
				for side: float in [-1.0, 1.0]:
					var q: Vector2 = p + dir.rotated(side * 1.2) * rng.randf_range(3.0, 5.0)
					if q.y >= 0.0 and q.y < 126.0:
						_hair(img, p, q, Color(c.r * 0.7, c.g * 0.7, c.b * 0.7), c, 1.4)
				i += 0.8
	# Spanish moss in y 128..255: wavy hanging strands along x.
	for strand in 30:
		var y0 := rng.randf_range(136.0, 248.0)
		var ph := rng.randf() * TAU
		var g := rng.randf()
		var c := Color(0.38 + g * 0.08, 0.42 + g * 0.08, 0.34 + g * 0.06, 1.0)
		var x0 := rng.randf_range(0.0, 40.0)
		var x1 := rng.randf_range(160.0, 255.0)
		var drift := rng.randf_range(-0.02, 0.02)
		var x := x0
		var prev := Vector2(x0, y0 + sin(x0 * 0.12 + ph) * 3.0)
		while x < x1:
			x += 2.0
			var q := Vector2(x, clampf(y0 + sin(x * 0.12 + ph) * 3.0 + (x - x0) * drift, 130.0, 254.0))
			_stroke(img, prev, q, 1.5, 1.5, c)
			prev = q
	return _finish(img)



# ---------------------------------------------------------------- foliage that grows nowhere on Earth
## Lantern tree: a hanging strand (along x) of dark teal leaves with
## glowing pods. Pods are painted much brighter than leaves: the foliage
## shader makes the bright parts glow.
static func lantern(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := _blank(Color(0.1, 0.25, 0.25))
	var pods := [Color(0.95, 0.78, 0.5), Color(0.68, 0.92, 0.82), Color(0.84, 0.74, 0.92)]
	var pod_col: Color = pods[seed_value % pods.size()]
	for strand in 3:
		var y := 128.0 + (strand - 1) * 44.0
		var a := Vector2(0, y)
		var b := Vector2(255, y + rng.randf_range(-10, 10))
		_line(img, a, b, Color(0.22, 0.2, 0.25, 1.0), false)
		var x := 3.0
		while x < 250.0:
			var p := a.lerp(b, x / 255.0)
			var sgn := -1.0 if rng.randf() < 0.5 else 1.0
			var ang := sgn * rng.randf_range(0.3, 0.7)
			var base := Color(0.08, 0.24, 0.22).lerp(Color(0.14, 0.32, 0.26), rng.randf())
			_leaf(img, p + Vector2.from_angle(ang) * 6.0, ang, rng.randf_range(8.0, 12.0), 3.2, base, 0.0, 0)
			if rng.randf() < 0.045:
				# A glowing pod hanging off the strand.
				var c := p + Vector2(rng.randf_range(-2, 2), sgn * rng.randf_range(5, 9))
				_disc(img, c, rng.randf_range(3.0, 4.5), pod_col.lerp(Color(1, 1, 0.95), 0.5), pod_col)
			x += rng.randf_range(2.2, 3.6)
	return _finish(img)


## Spiral tree frond: a curling rachis with violet, feathery leaflets.
static func spiral_frond(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := _blank(Color(0.3, 0.15, 0.35))
	var x := 6.0
	while x < 250.0:
		var u := x / 256.0
		var env := pow(sin(PI * clampf(u * 1.05, 0.0, 1.0)), 0.7)
		for sgn: float in [-1.0, 1.0]:
			var ang: float = sgn * rng.randf_range(0.6, 0.85)
			var L := env * rng.randf_range(70.0, 100.0)
			if L < 4.0:
				continue
			var p := Vector2(x, 128)
			var e := p + Vector2.from_angle(ang) * L
			var base := Color(0.26, 0.18, 0.28).lerp(Color(0.38, 0.26, 0.36), rng.randf())
			var prev := p
			for i in range(1, 9):
				var t := i / 8.0
				var q := p.lerp(e, t) + Vector2(0, sgn * sin(t * PI) * 6.0)
				var shade := 0.8 + 0.3 * t
				var c := Color(base.r * shade, base.g * shade, base.b * shade)
				if i == 8:
					c = Color(0.62, 0.86, 0.8)   # glowing tips
				_stroke(img, prev, q, 2.4 - t * 0.8, 2.4 - t * 0.9, c)
				prev = q
		x += rng.randf_range(3.5, 5.0)
	_stroke(img, Vector2(0, 128), Vector2(255, 128), 2.0, 1.2, Color(0.3, 0.22, 0.3))
	return _finish(img)


## A giant mushroom's cap (TreeBuilder._cap): x from the crown (0) over the
## rim (0.75) to the gills (1), y round the cap. Spots, rim and gill edges are
## bright, so they glow at night. Three colourings, by seed.
static func mushroom_cap(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var schemes := [
		[Color(0.05, 0.28, 0.34), Color(0.1, 0.48, 0.55), Color(0.55, 1.0, 0.95)],    # teal, aqua spots
		[Color(0.22, 0.07, 0.34), Color(0.42, 0.16, 0.55), Color(1.0, 0.6, 0.95)],    # violet, pink spots
		[Color(0.05, 0.1, 0.32), Color(0.12, 0.25, 0.6), Color(0.6, 0.85, 1.0)],      # deep blue, ice spots
	]
	var sc: Array = schemes[seed_value % schemes.size()]
	var img := Image.create(SOLID, SOLID, false, Image.FORMAT_RGBA8)
	for y in SOLID:
		for x in SOLID:
			var u := float(x) / SOLID
			var c: Color
			if u < 0.72:
				c = (sc[0] as Color).lerp(sc[1], smoothstep(0.0, 0.7, u))
			elif u < 0.8:
				c = (sc[2] as Color).lerp(Color(1, 1, 1), 0.2)     # the glowing rim
			else:
				var g := 0.5 + 0.5 * sin(float(y) / SOLID * TAU * 48.0)
				c = Color(0.04, 0.05, 0.07).lerp((sc[2] as Color) * 0.95, smoothstep(0.8, 0.98, g))
			img.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0))
	# spots on the dome (stretched round, as the cap wraps)
	for i in 34:
		var cx := rng.randf_range(10.0, 170.0)
		var cy := rng.randf_range(0.0, SOLID)
		var r := rng.randf_range(4.0, 10.0) * (0.6 + cx / 170.0 * 0.6)
		for dy in range(-12, 13):
			for dx in range(-12, 13):
				var d := Vector2(dx, dy * 0.6).length() / r
				if d < 1.0:
					var px := int(cx) + dx
					var py := (int(cy) + dy + SOLID) % SOLID
					if px >= 0 and px < SOLID:
						img.set_pixel(px, py, (sc[2] as Color).lerp(Color(1, 1, 1), (1.0 - d) * 0.35))
	img.generate_mipmaps()
	return img


## Crystal spires: x along the crystal (base 0 to the point 1), y round it.
## Deep and clouded at the base, clear and bright toward the tip.
static func crystal(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var tints := [[Color(0.32, 0.22, 0.5), Color(0.9, 0.8, 1.0)], [Color(0.12, 0.35, 0.5), Color(0.75, 0.97, 1.0)],
		[Color(0.45, 0.2, 0.36), Color(1.0, 0.82, 0.92)]]
	var t: Array = tints[seed_value % tints.size()]
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.frequency = 0.03
	var img := Image.create(SOLID, SOLID, false, Image.FORMAT_RGBA8)
	for y in SOLID:
		for x in SOLID:
			var u := float(x) / SOLID
			var cloud := n.get_noise_2d(x * 0.4, y) * 0.5 + 0.5
			var c := (t[0] as Color).lerp(t[1], smoothstep(0.15, 0.95, u + (cloud - 0.5) * 0.3))
			# inner fractures
			var f := absf(n.get_noise_2d(x * 1.5 + 300.0, y * 0.7))
			c = c.lerp(Color(1, 1, 1), (1.0 - smoothstep(0.0, 0.03, f)) * 0.4)
			# the facet edges catch the light
			var edge := absf(fmod(float(y) / SOLID * 6.0, 1.0) - 0.5) * 2.0
			c = c.lerp(Color(1, 1, 1), smoothstep(0.9, 1.0, edge) * 0.35)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0))
	img.generate_mipmaps()
	return img


## The blighted trees' hanging growth: fleshy tendrils (like willow strands)
## beaded with pustules that glow a sickly yellow-green.
static func blight_strand(seed_value: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var img := _blank(Color(0.25, 0.08, 0.1))
	for strand in 4:
		var y := 128.0 + (strand - 1.5) * 34.0
		var a := Vector2(0, y)
		var b := Vector2(255, y + rng.randf_range(-14, 14))
		var x := 0.0
		var prev := a
		var beads := []
		while x < 252.0:
			x += 3.0
			var p := a.lerp(b, x / 255.0) + Vector2(0, sin(x * 0.08 + strand) * 4.0)
			var w := lerpf(10.0, 3.0, x / 255.0)
			_stroke(img, prev, p, w, w, Color(0.2, 0.05, 0.07))
			_stroke(img, prev, p, w * 0.5, w * 0.5, Color(0.31, 0.085, 0.105))
			prev = p
			if rng.randf() < 0.1:
				beads.append([p, rng.randf_range(2.5, 4.5)])
		for bd in beads:
			_disc(img, bd[0], bd[1], Color(1, 1, 0.7).lerp(Color(0.72, 0.8, 0.3), 0.5), Color(0.72, 0.8, 0.3))
	return _finish(img)


## An autumn copy of a summer leaf texture: every leaf keeps its light and shade but
## takes on `tone` (with some leaves redder and some yellower). Only rows y_from..y_to
## (in units, 256 down the picture) change (the bald cypress keeps its grey moss).
static func recolor(src: Image, tone: Color, seed_value: int, y_from := 0, y_to := 256) -> Image:
	var img := src.duplicate() as Image
	img.clear_mipmaps()
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.035
	var k := img.get_height() / 256.0
	for y in range(int(y_from * k), mini(int(y_to * k), img.get_height())):
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < 0.02:
				continue
			var lum := c.r * 0.3 + c.g * 0.55 + c.b * 0.15
			var n := noise.get_noise_2d(x / k, y / k)
			var t := Color(tone.r * (1.0 + n * 0.35), tone.g * (1.0 + n * 0.25 - absf(n) * 0.2), tone.b, 1.0)
			var kk := lum / 0.34
			img.set_pixel(x, y, Color(t.r * kk, t.g * kk, t.b * kk, c.a))
	return _finish(img)

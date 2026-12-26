@tool
class_name VistaTunnels
extends RefCounted
## Caves that go into a hillside: a passage some twenty metres long that bends out of
## sight of its mouth and opens into a chamber at the end.
##
## Unlike the rock shelters (the "cave" formation, which stands on the ground), a tunnel
## is under it: the ground is cut away where the passage meets the surface (see holes, and
## VistaLandscape.holes_all), and the passage is a mesh of its own, built to fit that one
## spot, with a collision shape of the same triangles. Round the mouth an apron of
## collision lies just under the turf, so that the rim of the cut is solid to walk on.
##
## How many: the Rock formations slider (none at 0, up to three on a large map). Where:
## the steepest suitable hillside with enough ground above the passage along its whole
## length, away from water, rivers, paths and roads. The same seed gives the same caves.

## Half the passage's width, its height, and the height of the widest point of its walls.
const HALF := 1.9
const HIGH := 3.0
const WAIST := 1.15
## The passage falls this much per metre as it goes in.
const FALL := 0.035
## How much ground must lie above the roof.
const COVER := 1.2
const RING := 16
const STEP := 1.0


## The tunnels of a land: [{x, z, y, dir, len, bend, seed, cover_at}]. (x, z) is the middle
## of the mouth, y its floor, dir the way in (a unit Vector2).
static func find(r: Dictionary, h: PackedFloat32Array, n: int, masks: Dictionary) -> Array:
	var size: float = r.map_size
	var want := clampi(roundi(float(r.get("rock_formations", 1.0)) * size / 512.0), 0, 3)
	if float(r.get("rock_formations", 1.0)) >= 0.75 and size >= 250.0:
		want = maxi(want, 1)
	var out := []
	if want <= 0 or h.size() != n * n:
		return out
	var m: int = masks.m
	var slope: PackedFloat32Array = masks.slope
	var under: PackedByteArray = masks.under
	var rd: PackedFloat32Array = masks.river_dist
	var pd: PackedFloat32Array = masks.path_dist
	var roads: Array = r.get("roads", [])
	var wl: float = r.water_level
	var rng := RandomNumberGenerator.new()
	rng.seed = int(r.seed) * 97 + 13
	var edge := minf(46.0, size * 0.16)
	var found := []
	for tries in 900:
		var x := rng.randf_range(-size * 0.5 + edge, size * 0.5 - edge)
		var z := rng.randf_range(-size * 0.5 + edge, size * 0.5 - edge)
		var length := rng.randf_range(17.0, 24.0)
		var bend := rng.randf_range(0.45, 0.8) * (1.0 if rng.randf() < 0.5 else -1.0)
		var sd := rng.randi()
		var mi := clampi(roundi((x + size * 0.5) / size * (m - 1)), 0, m - 1)
		var mj := clampi(roundi((z + size * 0.5) / size * (m - 1)), 0, m - 1)
		var k := mj * m + mi
		if slope[k] < 21.0 or slope[k] > 43.0 or under[k] == 1 or rd[k] < 24.0 or pd[k] < 8.0:
			continue
		var y := VistaHeightfield.sample(h, n, size, x, z)
		if wl > -999.0 and y < wl + 2.5:
			continue
		var by_road := false
		for road in roads:
			var pts: PackedVector2Array = PackedVector2Array(road)
			for q in pts.size() - 1:
				var c := Geometry2D.get_closest_point_to_segment(Vector2(x, z), pts[q], pts[q + 1])
				if c.distance_to(Vector2(x, z)) < 34.0:
					by_road = true
					break
			if by_road:
				break
		if by_road:
			continue
		var gx := VistaHeightfield.sample(h, n, size, x + 2.0, z) - VistaHeightfield.sample(h, n, size, x - 2.0, z)
		var gz := VistaHeightfield.sample(h, n, size, x, z + 2.0) - VistaHeightfield.sample(h, n, size, x, z - 2.0)
		var up := Vector2(gx, gz)
		if up.length() < 0.5:
			continue
		var t := {"x": x, "z": z, "y": y - 0.25, "dir": up.normalized(), "len": length, "bend": bend, "seed": sd}
		var score := _fits(t, h, n, size, wl)
		if score <= 0.0:
			continue
		found.append([score, t])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for f in found:
		var t: Dictionary = f[1]
		var clear := true
		for o in out:
			if Vector2(o.x, o.z).distance_to(Vector2(t.x, t.z)) < maxf(90.0, size * 0.22):
				clear = false
				break
		if clear:
			out.append(t)
			if out.size() >= want:
				break
	return out


## The middle line of a tunnel: [{p: floor point, hd: heading, s: how wide (1 = the
## passage), t: metres in}], a point every STEP from just outside the mouth to the end.
static func line(t: Dictionary) -> Array:
	var out := []
	var dir: Vector2 = t.dir
	var length: float = t.len
	var pos := Vector2(t.x, t.z) - dir * 1.0
	var steps := int(ceil((length + 1.0) / STEP))
	for i in steps + 1:
		var tt := -1.0 + i * STEP
		var hd := dir.rotated(float(t.bend) * smoothstep(5.0, length, tt))
		if i > 0:
			pos += hd * STEP
		var s := 1.0 + 0.8 * smoothstep(length - 9.0, length - 4.5, tt)
		# (the chamber closes in a dome over its last two and a half metres)
		var e := clampf((tt - (length - 2.5)) / 2.5, 0.0, 1.0)
		s *= maxf(sqrt(1.0 - e * e), 0.1)
		out.append({"p": Vector3(pos.x, float(t.y) - maxf(tt, 0.0) * FALL, pos.y), "hd": hd, "s": s, "t": tt})
	return out


## The roof above the floor at `u` metres to the side, for a passage `s` wide (or -1 past
## its walls).
static func _roof(u: float, s: float) -> float:
	var q := absf(u) / (HALF * s)
	if q >= 1.0:
		return -1.0
	return (WAIST + (HIGH - WAIST) * sqrt(1.0 - q * q)) * s


## Where a point is in a tunnel: [metres in, metres to the side, height above the floor,
## how wide the passage is there], measured against the nearest point of its line.
static func _place(ln: Array, x: float, z: float, y: float) -> Array:
	var best := 1e18
	var at := 0
	for i in ln.size():
		var p: Vector3 = ln[i].p
		var d := (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)
		if d < best:
			best = d
			at = i
	var o: Dictionary = ln[at]
	var hd: Vector2 = o.hd
	var rel := Vector2(x - (o.p as Vector3).x, z - (o.p as Vector3).z)
	var along := rel.dot(hd)
	return [float(o.t) + along, rel.dot(Vector2(-hd.y, hd.x)), y - ((o.p as Vector3).y - along * FALL), float(o.s)]


## Whether a tunnel can go here, and how good a spot it is (0 = it cannot).
static func _fits(t: Dictionary, h: PackedFloat32Array, n: int, size: float, wl: float) -> float:
	var ln := line(t)
	var hf := size * 0.5 - 12.0
	var covered_at := -1.0
	var least := 1e9
	var before := float(t.y) + 0.25
	for o in ln:
		var p: Vector3 = o.p
		var hd: Vector2 = o.hd
		var side := Vector2(-hd.y, hd.x)
		var tt: float = o.t
		var s: float = o.s
		if absf(p.x) > hf or absf(p.z) > hf:
			return 0.0
		if wl > -999.0 and p.y < wl + 1.0:
			return 0.0
		var low := 1e9
		for q in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var w: float = float(q) * (HALF * s + 1.5)
			low = minf(low, VistaHeightfield.sample(h, n, size, p.x + side.x * w, p.z + side.y * w))
		var over := low - (p.y + HIGH * s)
		if tt < 0.5:
			# the way in: the ground in front of the mouth is no higher than its floor
			if VistaHeightfield.sample(h, n, size, p.x, p.z) > p.y + 0.9:
				return 0.0
			continue
		if covered_at < 0.0:
			# (not up a rock face: the cut in the ground is only as fine as its squares)
			var here := VistaHeightfield.sample(h, n, size, p.x, p.z)
			if here - before > 2.0:
				return 0.0
			before = here
			if over >= COVER:
				covered_at = tt
			elif tt > 9.0:
				return 0.0
		else:
			if over < COVER:
				return 0.0
			least = minf(least, over)
	if covered_at < 3.0 or least > 40.0:
		return 0.0
	t["cover_at"] = covered_at
	# a mouth five or six metres deep (a hillside, not a rock face or a gentle bank) and
	# plenty of rock above
	return 10.0 - absf(covered_at - 5.5) + minf(least, 6.0) * 0.5


## The cut in the ground for these tunnels: 255 in the squares of an m x m map (as
## hole_paint) where the surface lies inside a passage, 0 elsewhere. Empty if there is none.
static func holes(tunnels: Array, h: PackedFloat32Array, n: int, size: float, m: int) -> PackedByteArray:
	var out := PackedByteArray()
	if tunnels.is_empty():
		return out
	out.resize(m * m)
	var cell := size / float(m - 1)
	for t in tunnels:
		var ln := line(t)
		var reach: float = float(t.get("cover_at", 8.0)) + 3.0
		var lo := Vector2(1e9, 1e9)
		var hi := Vector2(-1e9, -1e9)
		for o in ln:
			if float(o.t) > reach:
				break
			var p: Vector3 = o.p
			lo = lo.min(Vector2(p.x, p.z))
			hi = hi.max(Vector2(p.x, p.z))
		var i0 := clampi(floori((lo.x - 4.0 + size * 0.5) / cell), 0, m - 1)
		var i1 := clampi(ceili((hi.x + 4.0 + size * 0.5) / cell), 0, m - 1)
		var j0 := clampi(floori((lo.y - 4.0 + size * 0.5) / cell), 0, m - 1)
		var j1 := clampi(ceili((hi.y + 4.0 + size * 0.5) / cell), 0, m - 1)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var x := -size * 0.5 + i * cell
				var z := -size * 0.5 + j * cell
				if _open(ln, x, z, VistaHeightfield.sample(h, n, size, x, z), 0.8):
					out[j * m + i] = 255
	return out


## Where nothing is to stand: the cut itself, and the way up to the mouth and the ground
## beside it kept clear of trees, bushes, rocks and logs (an m x m map like holes).
static func keep_clear(tunnels: Array, cut: PackedByteArray, size: float, m: int) -> PackedByteArray:
	var out := cut.duplicate()
	if tunnels.is_empty() or out.size() != m * m:
		return out
	var cell := size / float(m - 1)
	for t in tunnels:
		var d: Vector2 = t.dir
		var side := Vector2(-d.y, d.x)
		var upto: float = float(t.get("cover_at", 8.0)) + 1.5
		var a := -7.0
		while a <= upto:
			var w := -4.0
			while w <= 4.0:
				# (narrower further out in front: a path's width, not a clearing)
				if absf(w) <= (2.6 if a < -2.0 else 4.0):
					var x: float = float(t.x) + d.x * a + side.x * w
					var z: float = float(t.z) + d.y * a + side.y * w
					var i := clampi(roundi((x + size * 0.5) / cell), 0, m - 1)
					var j := clampi(roundi((z + size * 0.5) / cell), 0, m - 1)
					out[j * m + i] = 255
				w += cell * 0.7
			a += cell * 0.7
	return out


## Whether the ground at a spot (y = its height) is inside the passage, so that it is cut
## away. `shrink` narrows the passage for the test.
static func _open(ln: Array, x: float, z: float, y: float, shrink: float) -> bool:
	var w := _place(ln, x, z, y)
	if w[0] < -0.4 or w[0] > float(ln[-1].t):
		return false
	var roof := _roof(float(w[1]) / shrink, float(w[3]))
	return roof > 0.0 and w[2] > -0.3 and w[2] < roof + 0.15


## The mesh and the collision triangles of a tunnel:
## {arrays, faces (PackedVector3Array, three points a triangle), rocks ([Transform3D]:
## where the stones round its mouth go, for a stone one unit wide), box (AABB)}.
static func build(t: Dictionary, h: PackedFloat32Array, n: int, size: float) -> Dictionary:
	var ln := line(t)
	var noise := FastNoiseLite.new()
	noise.seed = int(t.seed) & 0xffff
	noise.frequency = 0.42
	noise.fractal_octaves = 2
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var out_of := PackedByteArray()
	for o in ln:
		var p: Vector3 = o.p
		var hd: Vector2 = o.hd
		var side := Vector3(-hd.y, 0.0, hd.x)
		var s: float = o.s
		var tt: float = o.t
		for k in RING:
			var phi := -PI * 0.5 + TAU * float(k) / RING
			var u := HALF * s * cos(phi)
			var v := WAIST * s + (HIGH - WAIST) * s * sin(phi) if sin(phi) > 0.0 else maxf(WAIST * s + WAIST * s * 1.3 * sin(phi), 0.0)
			var q := p + side * u + Vector3(0, v, 0)
			# rough rock: the walls and roof more than the floor
			var rough := 0.38 if v > 0.25 else 0.07
			var push := noise.get_noise_3d(q.x, q.y * 1.3, q.z) * rough * minf(s, 1.3)
			var away := (side * u + Vector3(0, v - WAIST * s, 0)).normalized()
			q += away * push
			var g := VistaHeightfield.sample(h, n, size, q.x, q.z)
			var outside := q.y > g + 0.1
			if outside:
				# (the walls and roof lie on the turf where they come out of the hill; the
				# floor goes under it: on it, it was a step a hand high across the way in,
				# and a character could not walk over it)
				q.y = g + 0.1 if v > 0.12 * s else g - 0.12
			verts.append(q)
			out_of.append(1 if outside else 0)
			# red: how far in (the sky's light fades with it); green: shade, darker low on
			# the walls
			# blue: damp (the floor from a few metres in, where rain never dries: darker and
			# smoother in patches; see the TUNNEL part of rock.gdshader)
			cols.append(Color(smoothstep(0.5, 9.0, tt), 0.78 + 0.22 * clampf(v / (1.2 * s), 0.0, 1.0),
				smoothstep(2.0, 6.0, tt) * (1.0 - smoothstep(0.1, 0.5, v / s)), 1.0))
	# the end: a point that closes the dome
	var last: Dictionary = ln[-1]
	var tip := (last.p as Vector3) + Vector3(last.hd.x, 0.0, last.hd.y) * 0.4 + Vector3(0, WAIST * float(last.s), 0)
	verts.append(tip)
	out_of.append(0)
	cols.append(Color(1.0, 0.8, 0.0, 1.0))
	var idx := PackedInt32Array()
	var rings := ln.size()
	for r in rings - 1:
		for k in RING:
			var a := r * RING + k
			var b := r * RING + (k + 1) % RING
			var c := (r + 1) * RING + k
			var d := (r + 1) * RING + (k + 1) % RING
			var mid: Vector3 = (ln[r].p as Vector3) + Vector3(0, WAIST * float(ln[r].s), 0)
			for tri in [[a, b, c], [b, d, c]]:
				if out_of[tri[0]] == 1 and out_of[tri[1]] == 1 and out_of[tri[2]] == 1:
					continue
				_inward(idx, verts, tri[0], tri[1], tri[2], mid)
	var tip_i := verts.size() - 1
	for k in RING:
		var a := (rings - 1) * RING + k
		var b := (rings - 1) * RING + (k + 1) % RING
		_inward(idx, verts, a, b, tip_i, (last.p as Vector3) + Vector3(0, WAIST * float(last.s), 0))
	# The apron: the ground round the mouth again, a hand's breadth under the turf, with
	# the opening left out. It is part of the mesh and of the collision: the cut takes the
	# ground's own collision a square further than the picture of it, and the picture of
	# the cut is only as fine as the ground's squares, so this is what is stood on at the
	# rim, and what shows (rock, not daylight) wherever the cut is wider than the passage.
	var reach: float = float(t.get("cover_at", 8.0)) + 4.0
	var grid := 0.8
	# (it starts three metres in front of the passage: the cut in the ground reaches up
	# to a square further out than the passage does, and nothing else is under it there)
	var rows := []
	for back in [3.0, 2.0]:
		var d0: Vector2 = t.dir
		rows.append({"p": Vector3(float(t.x) - d0.x * (1.0 + float(back)), float(t.y), float(t.z) - d0.y * (1.0 + float(back))), "hd": d0, "s": 1.0, "t": -1.0 - float(back)})
	rows.append_array(ln)
	for o in rows:
		if float(o.t) > reach:
			break
		var p: Vector3 = o.p
		var hd: Vector2 = o.hd
		var side := Vector2(-hd.y, hd.x)
		var half := HALF * float(o.s) + 3.2
		var cnt := int(ceil(half * 2.0 / grid))
		for c in cnt:
			var corners := []
			var mx := 0.0
			var mz := 0.0
			for q in [[0, 0], [1, 0], [1, 1], [0, 1]]:
				var w: float = -half + (c + int(q[0])) * grid
				var fx: float = p.x + side.x * w + hd.x * STEP * int(q[1])
				var fz: float = p.z + side.y * w + hd.y * STEP * int(q[1])
				mx += fx * 0.25
				mz += fz * 0.25
				corners.append(Vector3(fx, VistaHeightfield.sample(h, n, size, fx, fz) - 0.07, fz))
			# (left out where its middle is over the opening, as the cut in the ground is)
			if _open(ln, mx, mz, VistaHeightfield.sample(h, n, size, mx, mz), 0.8):
				continue
			var base := verts.size()
			for cn in corners:
				verts.append(cn)
				cols.append(Color(0.0, 1.0, 0.0, 1.0))
			for tri in [[0, 1, 2], [0, 2, 3]]:
				var e1: Vector3 = corners[tri[2]] - corners[tri[0]]
				var e2: Vector3 = corners[tri[1]] - corners[tri[0]]
				# (its front upward)
				if e1.cross(e2).y >= 0.0:
					idx.append_array([base + int(tri[0]), base + int(tri[1]), base + int(tri[2])])
				else:
					idx.append_array([base + int(tri[0]), base + int(tri[2]), base + int(tri[1])])
	# What is walked on and against ends here; what follows is only seen.
	var solid_end := idx.size()
	_dress(t, ln, verts, cols, idx, out_of)
	# normals: into the passage
	var nrm := PackedVector3Array()
	nrm.resize(verts.size())
	for i in range(0, idx.size(), 3):
		var fn := (verts[idx[i + 2]] - verts[idx[i]]).cross(verts[idx[i + 1]] - verts[idx[i]])
		for q in 3:
			nrm[idx[i + q]] += fn
	for i in nrm.size():
		nrm[i] = nrm[i].normalized() if nrm[i].length_squared() > 1e-12 else Vector3.UP
	var uvs := PackedVector2Array()
	uvs.resize(verts.size())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var faces := PackedVector3Array()
	for i in solid_end:
		faces.append(verts[idx[i]])
	# stones round the mouth: along both sides of the cut and over its brow
	var rocks := []
	var rng := RandomNumberGenerator.new()
	rng.seed = int(t.seed) + 5
	var brow: float = float(t.get("cover_at", 8.0))
	var spots := []
	var tt := 0.4
	while tt < brow + 0.6:
		for sgn in [-1.0, 1.0]:
			spots.append([tt + rng.randf_range(-0.3, 0.3), float(sgn) * (HALF + rng.randf_range(0.35, 0.8))])
		tt += rng.randf_range(1.3, 1.9)
	for q in [-1.5, -0.5, 0.6, 1.6]:
		spots.append([brow + rng.randf_range(0.9, 1.5), float(q) + rng.randf_range(-0.2, 0.2)])
	for sp in spots:
		var o: Dictionary = ln[clampi(roundi(float(sp[0]) + 1.0), 0, ln.size() - 1)]
		var hd: Vector2 = o.hd
		var side := Vector2(-hd.y, hd.x)
		var along: float = float(sp[0]) - float(o.t)
		var x: float = (o.p as Vector3).x + hd.x * along + side.x * float(sp[1])
		var z: float = (o.p as Vector3).z + hd.y * along + side.y * float(sp[1])
		var g := VistaHeightfield.sample(h, n, size, x, z)
		var sc := rng.randf_range(0.9, 1.7)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3))
		rocks.append(Transform3D(basis.scaled(Vector3(sc, sc * rng.randf_range(0.7, 1.0), sc)), Vector3(x, g - 0.18 * sc, z)))
	var box := AABB(verts[0], Vector3.ZERO)
	for v in verts:
		box = box.expand(v)
	return {"arrays": arrays, "faces": faces, "rocks": rocks, "box": box.grow(0.5)}


## The inside of the cave dressed (since 2.49): rock hanging from the roof and standing
## under it, and fallen stones along the foot of the walls, more of all three in the
## chamber. Part of the tunnel's own mesh (its rock, its light), not of its collision:
## the hanging rock stops above head height and the rest lies where the walls curve in.
static func _dress(t: Dictionary, ln: Array, verts: PackedVector3Array, cols: PackedColorArray, idx: PackedInt32Array, out_of: PackedByteArray) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(t.seed) * 31 + 7
	var length: float = t.len
	var rings := ln.size()
	# a spot on the tunnel's wall: between ring r and the next, between corner k and the
	# next, or nothing where the wall is not there (out in the open at the mouth)
	var spot := func(r: int, k: int, fr: float, fk: float) -> Variant:
		var a := r * RING + k
		var b := r * RING + (k + 1) % RING
		var c := (r + 1) * RING + k
		var d := (r + 1) * RING + (k + 1) % RING
		if out_of[a] == 1 or out_of[b] == 1 or out_of[c] == 1 or out_of[d] == 1:
			return null
		return verts[a].lerp(verts[b], fk).lerp(verts[c].lerp(verts[d], fk), fr)
	# hanging rock and standing rock
	var spikes := int(length * 0.9)
	for i in spikes:
		# (two in three in the chamber, the rest along the passage past the daylight)
		var tt := rng.randf_range(length - 9.0, length - 1.5) if rng.randf() < 0.66 else rng.randf_range(4.0, length - 9.0)
		var r := clampi(int(tt + 1.0), 0, rings - 2)
		var o: Dictionary = ln[r]
		var s: float = o.s
		var hangs := rng.randf() < 0.6
		var k := rng.randi_range(6, 9) if hangs else (2 if rng.randf() < 0.5 else 13)
		var base = spot.call(r, k, rng.randf(), rng.randf_range(0.15, 0.85))
		if base == null:
			continue
		var at: Vector3 = base
		var floor_y: float = (o.p as Vector3).y
		var long := rng.randf_range(0.35, 1.25) * minf(s, 1.5)
		if hangs:
			long = minf(long, at.y - floor_y - 2.1)
		else:
			long *= 0.7
		if long < 0.22:
			continue
		var wide := maxf(long * rng.randf_range(0.17, 0.28), 0.07)
		var lean := Vector3(rng.randf_range(-0.12, 0.12), -1.0 if hangs else 1.0, rng.randf_range(-0.12, 0.12)).normalized()
		var deep := smoothstep(0.5, 9.0, float(o.t))
		_spike(verts, cols, idx, at - lean * 0.14, lean, long + 0.14, wide, rng, Color(deep, 0.92 if hangs else 0.8, 0.75 if hangs else 0.4, 1.0))
	# fallen stones along the foot of both walls, and a few more round the chamber
	var stones := int(length * 2.2)
	for i in stones:
		var tt := rng.randf_range(length - 8.5, length - 0.8) if rng.randf() < 0.45 else rng.randf_range(1.5, length - 8.5)
		var r := clampi(int(tt + 1.0), 0, rings - 2)
		var o: Dictionary = ln[r]
		var left := rng.randf() < 0.5
		var base = spot.call(r, 13 if left else 2, rng.randf(), rng.randf_range(0.0, 0.75) if not left else rng.randf_range(0.25, 1.0))
		if base == null:
			continue
		var size := rng.randf_range(0.1, 0.3) * minf(float(o.s), 1.6) * (1.6 if rng.randf() < 0.12 else 1.0)
		var deep := smoothstep(0.5, 9.0, float(o.t))
		_lump(verts, cols, idx, (base as Vector3) + Vector3(0, size * 0.25, 0), size, rng, Color(deep, 0.74, 0.25, 1.0))


## A tapering spike of rock from `at` along `dir`: six sides, a waist part-way, a point.
static func _spike(verts: PackedVector3Array, cols: PackedColorArray, idx: PackedInt32Array, at: Vector3, dir: Vector3, long: float, wide: float,
		rng: RandomNumberGenerator, col: Color) -> void:
	var side := dir.cross(Vector3(1, 0, 0)).normalized()
	var other := dir.cross(side)
	var base := verts.size()
	var turn := rng.randf() * TAU
	for ring in 2:
		var along := 0.0 if ring == 0 else long * rng.randf_range(0.4, 0.55)
		var rad := wide if ring == 0 else wide * rng.randf_range(0.42, 0.58)
		for k in 6:
			var a := turn + TAU * float(k) / 6.0
			var rr := rad * rng.randf_range(0.85, 1.15)
			verts.append(at + dir * along + (side * cos(a) + other * sin(a)) * rr)
			cols.append(col)
	verts.append(at + dir * long + (side * rng.randf_range(-0.3, 0.3) + other * rng.randf_range(-0.3, 0.3)) * wide)
	cols.append(Color(col.r, col.g, col.b, 1.0))
	var axis := at + dir * long * 0.4
	for k in 6:
		var a := base + k
		var b := base + (k + 1) % 6
		var c := base + 6 + k
		var d := base + 6 + (k + 1) % 6
		_outward(idx, verts, a, b, c, axis)
		_outward(idx, verts, b, d, c, axis)
		_outward(idx, verts, c, d, base + 12, axis)


## A fallen stone: a twenty-sided lump, each corner pushed in or out a little, lying flat.
static func _lump(verts: PackedVector3Array, cols: PackedColorArray, idx: PackedInt32Array, at: Vector3, size: float, rng: RandomNumberGenerator, col: Color) -> void:
	var g := (1.0 + sqrt(5.0)) * 0.5
	var pts := [Vector3(-1, g, 0), Vector3(1, g, 0), Vector3(-1, -g, 0), Vector3(1, -g, 0), Vector3(0, -1, g), Vector3(0, 1, g),
		Vector3(0, -1, -g), Vector3(0, 1, -g), Vector3(g, 0, -1), Vector3(g, 0, 1), Vector3(-g, 0, -1), Vector3(-g, 0, 1)]
	var tris := [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
	var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.4, 0.4))
	var squash := Vector3(rng.randf_range(0.8, 1.3), rng.randf_range(0.45, 0.75), rng.randf_range(0.8, 1.3))
	var base := verts.size()
	for p: Vector3 in pts:
		var q: Vector3 = p.normalized() * rng.randf_range(0.72, 1.12) * size
		verts.append(at + basis * (q * squash))
		cols.append(col)
	for i in range(0, tris.size(), 3):
		_outward(idx, verts, base + int(tris[i]), base + int(tris[i + 1]), base + int(tris[i + 2]), at)


## Adds a triangle wound so that its front is away from `centre` (the outside of a thing
## that stands in the passage).
static func _outward(idx: PackedInt32Array, verts: PackedVector3Array, a: int, b: int, c: int, centre: Vector3) -> void:
	var front := (verts[c] - verts[a]).cross(verts[b] - verts[a])
	var mid := (verts[a] + verts[b] + verts[c]) / 3.0
	if front.dot(mid - centre) >= 0.0:
		idx.append_array([a, b, c])
	else:
		idx.append_array([a, c, b])


## Adds a triangle wound so that its front is toward `mid` (the inside of the passage).
static func _inward(idx: PackedInt32Array, verts: PackedVector3Array, a: int, b: int, c: int, mid: Vector3) -> void:
	# (the engine's front is the side from which the corners run clockwise: the side the
	# cross product of the second and first edges points to)
	var front := (verts[c] - verts[a]).cross(verts[b] - verts[a])
	var centre := (verts[a] + verts[b] + verts[c]) / 3.0
	if front.dot(mid - centre) >= 0.0:
		idx.append_array([a, b, c])
	else:
		idx.append_array([a, c, b])


## The ground's collision points that lie over the tunnels, as {index into an n x n
## map: the height to put the point at}: every point within the passage's width and
## `margin` metres more of a tunnel's line, set three metres under its floor. The
## ground's own collision is sunk there (a height map cannot have a gap in it that every
## physics engine accepts), and the caller lays the ground over it again as triangles
## where it is not cut away.
static func under(tunnels: Array, n: int, size: float, margin: float) -> Dictionary:
	var out := {}
	var sp := size / float(n - 1)
	for t in tunnels:
		var deep: float = float(t.y) - float(t.len) * FALL - 3.0
		for o in line(t):
			var p: Vector3 = o.p
			var r: float = HALF * float(o.s) + margin
			var i0 := clampi(floori((p.x - r + size * 0.5) / sp), 0, n - 1)
			var i1 := clampi(ceili((p.x + r + size * 0.5) / sp), 0, n - 1)
			var j0 := clampi(floori((p.z - r + size * 0.5) / sp), 0, n - 1)
			var j1 := clampi(ceili((p.z + r + size * 0.5) / sp), 0, n - 1)
			for j in range(j0, j1 + 1):
				for i in range(i0, i1 + 1):
					var dx := -size * 0.5 + i * sp - p.x
					var dz := -size * 0.5 + j * sp - p.z
					if dx * dx + dz * dz <= r * r:
						var k := j * n + i
						out[k] = minf(float(out.get(k, deep)), deep)
	return out


## Whether a spot is within `r` metres of a tunnel's line (seen from above).
static func near(tunnels: Array, x: float, z: float, r: float) -> bool:
	for t in tunnels:
		for o in line(t):
			var p: Vector3 = o.p
			if absf(p.x - x) <= r and absf(p.z - z) <= r:
				return true
	return false

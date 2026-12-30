extends SceneTree
## Compares every kernel of the native library with the GDScript it stands in for, on
## whole landscapes: the patches of grass and plants, heights and normals for many points,
## rays, brushes, the overview map, tree leaves and crowns, the tracker of patches in
## reach, and for nine kinds of landscape the land's shape, its rivers, its ground maps
## and everything placed on it and past its edge. Needs nothing but the addon:
##
##   godot --headless --path <project> --import
##   godot --headless --path <project> -s addons/vista/native/compare.gd
##
## Prints a line for each comparison with how many results differ and the times of both,
## and ends with `native differing in all: 0` and exit code 0 when all is the same
## (exit code 1 otherwise, or when the library is not in use). Takes a few minutes: the
## GDScript side is the slow one. check.gd in this folder is the quick version.

func _initialize():
	_run()
func _run():
	var land := VistaLandscape.new()
	land.spawn_walker_in_game = false
	land.minimap_in_game = false
	land.loading_screen = false
	land.sounds_in_game = false
	land.recipe = VistaRecipe.new()
	VistaPresets.apply(land.recipe, "temperate_forest")
	land.build_all_first = false
	land.recipe.quality = 2
	root.add_child(land)
	await land.build_finished
	for f in 3:
		await process_frame
	var nat := VistaFast.native4()
	print("native version ", VistaFast.version, ", in use ", nat != null)
	if nat == null:
		print("native: version 4 of the library is not loaded here (", VistaFast.status, "), so there is nothing to compare")
		quit(1)
		return
	var S: Dictionary = land._grass_source()
	var gf = land._grass_field
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var hf: float = float(S.size) * 0.5
	var nz: PackedByteArray = VistaEdge._noise[0] if VistaEdge._noise_w > 0 else PackedByteArray()

	# patches: a batch, one at a time, and GDScript
	var bad := 0
	var patches := 0
	var clumps := 0
	var t_batch := 0
	var t_one := 0
	var t_gd := 0
	var some_buf := PackedFloat32Array()
	for li in gf.layers.size():
		var L: Dictionary = gf.layers[li]
		var cs: float = L.size
		var origins := PackedFloat64Array()
		for k in 12:
			origins.append(rng.randi_range(floori(-hf / cs), floori(hf / cs) - 1) * cs)
			origins.append(rng.randi_range(floori(-hf / cs), floori(hf / cs) - 1) * cs)
		var a := Time.get_ticks_usec()
		var outs: Array = nat.grass_patches(L, S, origins, cs, nz, VistaEdge._noise_w, VistaEdge._noise_h)
		t_batch += Time.get_ticks_usec() - a
		for k in 12:
			a = Time.get_ticks_usec()
			var one: Dictionary = nat.grass_patch(L, S, origins[k * 2], origins[k * 2 + 1], cs, nz, VistaEdge._noise_w, VistaEdge._noise_h)
			t_one += Time.get_ticks_usec() - a
			VistaFast.enabled = false
			a = Time.get_ticks_usec()
			var gd: Dictionary = VistaGrassField.patch(L, S, origins[k * 2], origins[k * 2 + 1], cs)
			t_gd += Time.get_ticks_usec() - a
			VistaFast.enabled = true
			patches += 1
			clumps += (gd.buf as PackedFloat32Array).size() / 16
			var o: Dictionary = outs[k]
			if o.buf != gd.buf or o.ylo != gd.ylo or o.yhi != gd.yhi or one.buf != gd.buf or one.ylo != gd.ylo or one.yhi != gd.yhi:
				bad += 1
			if (gd.buf as PackedFloat32Array).size() > some_buf.size():
				some_buf = gd.buf
	print("native patches %d clumps %d differing %d | batch %.1f ms, one at a time %.1f ms, gdscript %.1f ms" % [patches, clumps, bad, t_batch / 1000.0, t_one / 1000.0, t_gd / 1000.0])

	# which plants take which mesh
	var bad_share := 0
	var t_n := 0
	var t_g := 0
	for count in [2, 3, 4, 5]:
		var kept := 0
		for which in count:
			var a := Time.get_ticks_usec()
			var n1: PackedFloat32Array = nat.share(some_buf, which, count)
			t_n += Time.get_ticks_usec() - a
			VistaFast.enabled = false
			a = Time.get_ticks_usec()
			var g1 := VistaGrassField._share(some_buf, which, count)
			t_g += Time.get_ticks_usec() - a
			VistaFast.enabled = true
			if n1 != g1:
				bad_share += 1
			kept += g1.size()
		if kept != some_buf.size():
			bad_share += 1
	print("native share of %d clumps differing %d | native %.2f ms, gdscript %.2f ms" % [some_buf.size() / 16, bad_share, t_n / 1000.0, t_g / 1000.0])

	# heights and normals for many points
	var pts := PackedVector2Array()
	for k in 20000:
		pts.append(Vector2(rng.randf_range(-hf - 20.0, hf + 20.0), rng.randf_range(-hf - 20.0, hf + 20.0)))
	var a2 := Time.get_ticks_usec()
	var hs := land.heights_at(pts)
	var ns := land.normals_at(pts)
	var t_many := Time.get_ticks_usec() - a2
	a2 = Time.get_ticks_usec()
	var bad_h := 0
	for k in pts.size():
		if hs[k] != float(PackedFloat32Array([land.height_at(pts[k].x, pts[k].y)])[0]) or ns[k] != land.normal_at(pts[k].x, pts[k].y):
			bad_h += 1
	var t_each := Time.get_ticks_usec() - a2
	VistaFast.enabled = false
	var hs2 := land.heights_at(pts)
	var ns2 := land.normals_at(pts)
	VistaFast.enabled = true
	if hs != hs2 or ns != ns2:
		bad_h += 1
	print("native heights and normals at %d points differing %d | at once %.1f ms, one by one %.1f ms" % [pts.size(), bad_h, t_many / 1000.0, t_each / 1000.0])

	# rays against the ground
	var bad_r := 0
	var hits := 0
	var t_rn := 0
	var t_rg := 0
	for k in 1500:
		var from := Vector3(rng.randf_range(-hf, hf), 0.0, rng.randf_range(-hf, hf))
		from.y = land.height_at(from.x, from.z) + rng.randf_range(0.5, 80.0)
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.15), rng.randf_range(-1, 1)).normalized()
		var a := Time.get_ticks_usec()
		var rn: Variant = VistaHeightfield.raycast(land.heights, land.n, land.size, from, dir, 800.0)
		t_rn += Time.get_ticks_usec() - a
		VistaFast.enabled = false
		a = Time.get_ticks_usec()
		var rg: Variant = VistaHeightfield.raycast(land.heights, land.n, land.size, from, dir, 800.0)
		t_rg += Time.get_ticks_usec() - a
		VistaFast.enabled = true
		if rn != rg:
			bad_r += 1
		if rg != null:
			hits += 1
	print("native rays 1500 (hit the ground: %d) differing %d | native %.1f ms, gdscript %.1f ms" % [hits, bad_r, t_rn / 1000.0, t_rg / 1000.0])
	var bad_all := bad + bad_share + bad_h + bad_r
	# a tree crown's data and the list of a whole map's patches (version 8)
	if VistaFast.native8() != null:
		var bad_c := 0
		var crowns := 0
		var t_cn2 := 0
		var t_cg2 := 0
		for sp in VistaTrees._data.keys():
			for md in (VistaTrees._data[sp].meshes as Array):
				if md.get("leaf") == null:
					continue
				var la: Array = (md.leaf as Array).duplicate()
				var lb: Array = (md.leaf as Array).duplicate()
				var c0 := Time.get_ticks_usec()
				VistaTreeBuilder._crown_data(la)
				t_cn2 += Time.get_ticks_usec() - c0
				VistaFast.enabled = false
				c0 = Time.get_ticks_usec()
				VistaTreeBuilder._crown_data(lb)
				t_cg2 += Time.get_ticks_usec() - c0
				VistaFast.enabled = true
				crowns += 1
				if var_to_bytes(la) != var_to_bytes(lb):
					bad_c += 1
		bad_all += bad_c
		print("native crown data: %d leaf meshes differing %d | native %.1f ms, gdscript %.1f ms" % [crowns, bad_c, t_cn2 / 1000.0, t_cg2 / 1000.0])
		# every patch of the map: the library's list against the field's own loops
		var bad_l := 0
		var listed := 0
		for all_core in [false, true]:
			var spec := PackedFloat64Array()
			for L in gf.layers:
				var far_l := 0.0
				for P in L.parts:
					far_l = maxf(far_l, float((P.band as Vector2).y))
				spec.append(float(L.size))
				spec.append(float(L.step))
				spec.append(far_l)
			var hf_l: float = S.size * 0.5 + float(S.get("reach", 0.0)) + 4.0
			var mhf_l: float = float(S.size) * 0.5
			var lists: Array = VistaFast.new_patch_tracker().call("list_all", spec, hf_l, mhf_l, VistaGrassField.MARGIN, all_core)
			var own := PackedInt32Array()
			var later := PackedInt32Array()
			for li in gf.layers.size():
				var L2: Dictionary = gf.layers[li]
				var cs: float = L2.size
				var far2 := 0.0
				for P in L2.parts:
					far2 = maxf(far2, float((P.band as Vector2).y))
				var lhf := minf(hf_l, float(S.size) * 0.5 + far2 + VistaGrassField.MARGIN + float(L2.step) + cs)
				for cz in range(floori(-lhf / cs), floori(lhf / cs) + 1):
					for cx in range(floori(-lhf / cs), floori(lhf / cs) + 1):
						var sp2: float = L2.step
						var core: bool = all_core or (cx * cs - sp2 >= -mhf_l and cz * cs - sp2 >= -mhf_l and cx * cs + cs + sp2 * 2.0 <= mhf_l and cz * cs + cs + sp2 * 2.0 <= mhf_l)
						var into := own if core else later
						into.append(li)
						into.append(cx)
						into.append(cz)
			listed = (own.size() + later.size()) / 3
			if lists.size() != 2 or lists[0] != own or lists[1] != later:
				bad_l += 1
		bad_all += bad_l
		print("native list of a whole map's patches: %d patches differing %d" % [listed, bad_l])
	# the editor's brushes (version 7): every mode but the erosion one, every falloff, both
	# tips, a few dabs each on a copy of the land, laid over one another
	if VistaFast.native7() != null:
		var bad_b := 0
		var dabs := 0
		var t_bn := 0
		var t_bg := 0
		for mode in [VistaHeightfield.BRUSH_RAISE, VistaHeightfield.BRUSH_LOWER, VistaHeightfield.BRUSH_SMOOTH, VistaHeightfield.BRUSH_FLATTEN,
				VistaHeightfield.BRUSH_ROUGHEN, VistaHeightfield.BRUSH_TERRACE, VistaHeightfield.BRUSH_NOISE, VistaHeightfield.BRUSH_MOUNTAIN,
				VistaHeightfield.BRUSH_RIDGE, VistaHeightfield.BRUSH_VALLEY]:
			for fall in 4:
				for square in [false, true]:
					var dn_: PackedFloat32Array = land.sculpt.duplicate()
					var hn_: PackedFloat32Array = land.heights.duplicate()
					var dg_: PackedFloat32Array = land.sculpt.duplicate()
					var hg_: PackedFloat32Array = land.heights.duplicate()
					if dn_.size() != hn_.size():
						dn_.resize(hn_.size())
						dg_.resize(hg_.size())
					var same_rect := true
					for dab in 6:
						# (some at the map's rim, where the brush is cut off)
						var b_pos := Vector2(rng.randf_range(-hf, hf), rng.randf_range(-hf, hf)) * (1.02 if dab == 5 else 0.6)
						var rad := rng.randf_range(2.0, 34.0)
						var strength := rng.randf_range(0.2, 3.0)
						var b_to := rng.randf_range(-5.0, 40.0)
						var b_st := rng.randf_range(0.1, 4.0)
						var b_at0 := Time.get_ticks_usec()
						var r1 := VistaHeightfield.brush(dn_, hn_, land.n, land.size, mode, b_pos, rad, strength, b_to, b_st, 0.016, fall, square)
						t_bn += Time.get_ticks_usec() - b_at0
						VistaFast.enabled = false
						b_at0 = Time.get_ticks_usec()
						var r2 := VistaHeightfield.brush(dg_, hg_, land.n, land.size, mode, b_pos, rad, strength, b_to, b_st, 0.016, fall, square)
						t_bg += Time.get_ticks_usec() - b_at0
						VistaFast.enabled = true
						same_rect = same_rect and r1 == r2
						dabs += 1
					if not same_rect or dn_.to_byte_array() != dg_.to_byte_array() or hn_.to_byte_array() != hg_.to_byte_array():
						bad_b += 1
		bad_all += bad_b
		print("native brushes: %d dabs (10 modes, 4 falloffs, round and square) differing %d | native %.1f ms, gdscript %.1f ms" % [dabs, bad_b, t_bn / 1000.0, t_bg / 1000.0])
		# the heights in the collision shape's units (version 7)
		var sp_c: float = land.size / float(land.n - 1)
		var div_n: PackedFloat32Array = VistaFast.native7().call("divided", land.heights, sp_c)
		var div_g: PackedFloat32Array = land.heights.duplicate()
		for k in div_g.size():
			div_g[k] /= sp_c
		var bad_d := 0 if div_n.to_byte_array() == div_g.to_byte_array() else 1
		bad_all += bad_d
		print("native heights for the collision shape: %d differing %d" % [div_g.size(), bad_d])
		# the thinned leaves of the trees in use here (version 7)
		var bad_t := 0
		var thinned := 0
		var t_tn := 0
		var t_tg := 0
		for sp in VistaTrees._data.keys():
			var meshes: Array = VistaTrees._data[sp].meshes
			for mi2 in meshes.size():
				var md: Dictionary = meshes[mi2]
				if md.get("leaf") == null:
					continue
				for keep in [0.55, 0.6, 0.32]:
					var a4 := Time.get_ticks_usec()
					var tn: Array = VistaTrees.thin_cards(md.leaf, keep)
					t_tn += Time.get_ticks_usec() - a4
					VistaFast.enabled = false
					a4 = Time.get_ticks_usec()
					var tg: Array = VistaTrees.thin_cards(md.leaf, keep)
					t_tg += Time.get_ticks_usec() - a4
					VistaFast.enabled = true
					thinned += 1
					if var_to_bytes(tn) != var_to_bytes(tg):
						bad_t += 1
		bad_all += bad_t
		print("native thinned leaves: %d meshes differing %d | native %.1f ms, gdscript %.1f ms" % [thinned, bad_t, t_tn / 1000.0, t_tg / 1000.0])

	# which patches are in reach (version 6): a field that asks the library's tracker and
	# one that searches itself, walked along the same way
	if VistaFast.new_patch_tracker() == null:
		print("native: version 6 of the library is not loaded here, so the tracker is not compared")
	else:
		for whole in [false, true]:
			var fa := VistaGrassField.new()
			var fb := VistaGrassField.new()
			fb.use_tracker = false
			var pa := Node3D.new()
			var pb := Node3D.new()
			root.add_child(pa)
			root.add_child(pb)
			fa.setup(pa, gf.material, gf.layers, S)
			fb.setup(pb, gf.material, gf.layers, S)
			if whole:
				fa.prebuild(1, 4000.0)
				fb.prebuild(1, 4000.0)
			var bad_t := 0
			var steps := 0
			var most := 0
			var c := Vector2(-60.0, 20.0)
			for k in 70:
				# a walk, a run, two leaps across the map and one past its edge
				if k == 30:
					c = Vector2(150.0, -120.0)
				elif k == 45:
					c = Vector2(-hf - 30.0, 40.0)
				elif k == 55:
					c = Vector2(10.0, 10.0)
				else:
					c += Vector2(cos(k * 0.21), sin(k * 0.17)) * (1.1 if k < 20 else 6.5)
				if k == 62:
					fa.clear()
					fb.clear()
					if whole:
						fa.prebuild(1, 4000.0)
						fb.prebuild(1, 4000.0)
				fa.update(c, true)
				fb.update(c, true)
				steps += 1
				var sa := _field_state(fa)
				var sb := _field_state(fb)
				most = maxi(most, (sb[0] as Dictionary).size())
				if sa != sb:
					bad_t += 1
					if bad_t == 1:
						print("native tracker: first difference at step ", k, " (", (sa[0] as Dictionary).size(), " | ", (sb[0] as Dictionary).size(), " patches wanted)")
			bad_all += bad_t
			print("native tracker, %s: %d steps, up to %d patches in reach, steps differing %d" % ["the whole map kept" if whole else "patches made as they come", steps, most, bad_t])
			fa.stop()
			fb.stop()
			fa.clear()
			fb.clear()
			pa.queue_free()
			pb.queue_free()
	land.queue_free()

	# what stands on the land (version 5): the whole of VistaScatter.compute, both ways
	if VistaFast.native5() == null:
		print("native: version 5 of the library is not loaded here, so placing is not compared")
	else:
		var names: PackedStringArray = (OS.get_environment("VPRESETS") if OS.get_environment("VPRESETS") != "" else "temperate_forest,alpine_valley,coast,desert_mesa,island_chain,frostspire,volcanic,canyon,lake_basin").split(",")
		for preset in names:
			var l2 := VistaLandscape.new()
			l2.spawn_walker_in_game = false
			l2.minimap_in_game = false
			l2.loading_screen = false
			l2.sounds_in_game = false
			l2.recipe = VistaRecipe.new()
			VistaPresets.apply(l2.recipe, preset)
			l2.build_all_first = false
			l2.recipe.quality = 1
			VistaScatter.keep_inputs = true
			VistaMasks.keep_inputs = true
			root.add_child(l2)
			await l2.build_finished
			VistaScatter.keep_inputs = false
			VistaMasks.keep_inputs = false
			var inp: Array = VistaScatter.last_inputs
			if VistaFast.native6() != null:
				# the land's shape and fine detail (version 6), and the erosion between them
				var b3 := Time.get_ticks_usec()
				var ln: PackedFloat32Array = VistaHeightfield.generate_base(inp[0])
				var t_ln := Time.get_ticks_usec() - b3
				VistaFast.enabled = false
				b3 = Time.get_ticks_usec()
				var lg: PackedFloat32Array = VistaHeightfield.generate_base(inp[0])
				var t_lg := Time.get_ticks_usec() - b3
				VistaFast.enabled = true
				var land_same := ln.to_byte_array() == lg.to_byte_array()
				if not land_same:
					bad_all += 1
				print("native land %-20s heights %7d differing %d | native %.0f ms, gdscript %.0f ms" % [preset, lg.size(), 0 if land_same else 1, t_ln / 1000.0, t_lg / 1000.0])
				# the rivers cut into that land (version 6)
				var rr: Dictionary = inp[0]
				var lines := []
				if bool(rr.auto_river):
					lines.append(VistaHeightfield.guide_curve(rr))
				for l in rr.rivers:
					lines.append(l)
				var hn := lg.duplicate()
				var hg := lg.duplicate()
				var dn := PackedFloat32Array()
				dn.resize(hn.size())
				dn.fill(1e9)
				var dg := dn.duplicate()
				var nn3: int = inp[2]
				b3 = Time.get_ticks_usec()
				var sfn: Array = VistaHeightfield.carve_rivers(hn, nn3, float(rr.map_size), lines, float(rr.river_width), float(rr.river_depth), float(rr.water_level), bool(rr.river_dry), dn, int(rr.get("seam_sides", 0)))
				var t_cn := Time.get_ticks_usec() - b3
				VistaFast.enabled = false
				b3 = Time.get_ticks_usec()
				var sfg: Array = VistaHeightfield.carve_rivers(hg, nn3, float(rr.map_size), lines, float(rr.river_width), float(rr.river_depth), float(rr.water_level), bool(rr.river_dry), dg, int(rr.get("seam_sides", 0)))
				var t_cg := Time.get_ticks_usec() - b3
				VistaFast.enabled = true
				var cells_cut := 0
				var hb := lg.to_byte_array()
				var hgb := hg.to_byte_array()
				for q in range(0, hg.size(), 1):
					if hb.decode_u32(q * 4) != hgb.decode_u32(q * 4):
						cells_cut += 1
				var river_same := hn.to_byte_array() == hgb and dn.to_byte_array() == dg.to_byte_array() and var_to_bytes(sfn) == var_to_bytes(sfg)
				if not river_same:
					bad_all += 1
				print("native rivers %-18s lines %d, cells changed %6d differing %d | native %.0f ms, gdscript %.0f ms" % [preset, lines.size(), cells_cut, 0 if river_same else 1, t_cn / 1000.0, t_cg / 1000.0])
				# the ground's maps (version 6)
				var mi: Array = VistaMasks.last_inputs
				b3 = Time.get_ticks_usec()
				var mn_: Dictionary = VistaMasks.compute(mi[0], mi[1], mi[2], mi[3], mi[4])
				var t_mn := Time.get_ticks_usec() - b3
				VistaFast.enabled = false
				b3 = Time.get_ticks_usec()
				var mg_: Dictionary = VistaMasks.compute(mi[0], mi[1], mi[2], mi[3], mi[4])
				var t_mg := Time.get_ticks_usec() - b3
				VistaFast.enabled = true
				var bad_maps := []
				if mn_.keys() != mg_.keys():
					bad_maps.append("keys")
				for mk in mg_.keys():
					if not mn_.has(mk):
						continue
					var va = mn_[mk]
					var vb = mg_[mk]
					var eq := false
					if va is PackedFloat32Array and vb is PackedFloat32Array:
						eq = (va as PackedFloat32Array).to_byte_array() == (vb as PackedFloat32Array).to_byte_array()
					else:
						eq = var_to_bytes(va) == var_to_bytes(vb)
					if not eq:
						bad_maps.append(str(mk))
				if not bad_maps.is_empty():
					bad_all += 1
				print("native ground maps %-13s maps %3d differing %d %s| native %.0f ms, gdscript %.0f ms" % [preset, mg_.size(), bad_maps.size(), str(bad_maps) + " " if not bad_maps.is_empty() else "",
					t_mn / 1000.0, t_mg / 1000.0])
				# the overview map (version 7)
				if VistaFast.native7() != null:
					var half_r := float(l2.recipe.river_width) * 0.5 if not bool(l2.recipe.river_dry) else -1.0
					var wl_o: float = float(mi[0].water_level)
					b3 = Time.get_ticks_usec()
					var on: PackedByteArray = VistaMasks.overview(mg_, l2.size, wl_o, 256, half_r, float(l2.recipe.road_width) * 0.5)
					var t_on := Time.get_ticks_usec() - b3
					VistaFast.enabled = false
					b3 = Time.get_ticks_usec()
					var og: PackedByteArray = VistaMasks.overview(mg_, l2.size, wl_o, 256, half_r, float(l2.recipe.road_width) * 0.5)
					var t_og := Time.get_ticks_usec() - b3
					VistaFast.enabled = true
					if on != og:
						bad_all += 1
					print("native overview %-16s differing %d | native %.1f ms, gdscript %.1f ms" % [preset, 0 if on == og else 1, t_on / 1000.0, t_og / 1000.0])
			var a3 := Time.get_ticks_usec()
			var sn: Dictionary = VistaScatter.compute(inp[0], inp[1], inp[2], inp[3])
			var t_sn := Time.get_ticks_usec() - a3
			VistaFast.enabled = false
			a3 = Time.get_ticks_usec()
			var sg: Dictionary = VistaScatter.compute(inp[0], inp[1], inp[2], inp[3])
			var t_sg := Time.get_ticks_usec() - a3
			VistaFast.enabled = true
			var fa := []
			var fb := []
			var count := [0]
			_print_of(sn, fa, [0])
			_print_of(sg, fb, count)
			var same := fa == fb
			if not same:
				bad_all += 1
				for q in mini(fa.size(), fb.size()):
					if fa[q] != fb[q]:
						print("native placing ", preset, ": first difference at ", q, ": ", fa[q], " | ", fb[q])
						break
			print("native placing %-18s things %6d differing %d | native %.1f ms, gdscript %.1f ms" % [preset, count[0], 0 if same else 1, t_sn / 1000.0, t_sg / 1000.0])
			# what stands past the edge (VistaEdge.outskirts, with the far country and the thicket)
			var ed: VistaEdge = l2._grass_source().get("edge")
			if ed != null and ed.reach > 0.0:
				var chk := VistaRecipe.chunk_size_for(float(inp[0].map_size))
				a3 = Time.get_ticks_usec()
				var on: Dictionary = ed.outskirts(sg, inp[1], float(inp[0].water_level), chk)
				var t_on := Time.get_ticks_usec() - a3
				VistaFast.enabled = false
				a3 = Time.get_ticks_usec()
				var og: Dictionary = ed.outskirts(sg, inp[1], float(inp[0].water_level), chk)
				var t_og := Time.get_ticks_usec() - a3
				VistaFast.enabled = true
				var oa := []
				var ob := []
				var oc := [0]
				_print_of(on, oa, [0])
				_print_of(og, ob, oc)
				if oa != ob:
					bad_all += 1
					for q in mini(oa.size(), ob.size()):
						if oa[q] != ob[q]:
							print("native past the edge ", preset, ": first difference at ", q, ": ", oa[q], " | ", ob[q], " kinds ", on.keys(), " | ", og.keys())
							break
				print("native past the edge %-12s things %6d differing %d | native %.1f ms, gdscript %.1f ms (far cover %.1f, thicket %.1f, rivers %d)" % [preset, oc[0], 0 if oa == ob else 1,
					t_on / 1000.0, t_og / 1000.0, ed.far_cover, ed.thicket, ed.rivers.size()])
			if preset == names[0]:
				# the same land with two zones of its own painted in (trees, shrubs, rocks and
				# plant layers of theirs), palms allowed, and a patch of ground cut away
				var r2: Dictionary = (inp[0] as Dictionary).duplicate(true)
				var mk2: Dictionary = (inp[3] as Dictionary).duplicate(true)
				var m2: int = mk2.m
				var zn: PackedByteArray = mk2.zone
				var cut := PackedByteArray()
				cut.resize(m2 * m2)
				for j in m2:
					for i in m2:
						if i < m2 / 3:
							zn[j * m2 + i] = 8
						elif i > m2 * 2 / 3 and j < m2 / 2:
							zn[j * m2 + i] = 9
						if absi(i - m2 / 2) < m2 / 12 and absi(j - m2 / 2) < m2 / 12:
							cut[j * m2 + i] = 255
				mk2.zone = zn
				r2["_tunnel_holes"] = cut
				r2["palm_share"] = 0.3
				r2["custom_zones"] = [
					{"trees": 0.8, "conifer_share": 0.2, "tree_kinds": PackedStringArray(["oak", "birch", "palm", "larch"]), "shrubs": 0.6, "rocks": 0.7,
						"layers": [{"density": 9.0, "clumping": 0.6, "max_slope": 30.0, "min_scale": 0.7, "max_scale": 1.5, "align": 0.6, "sink": 0.1}, {},
							{"density": 2.5, "clumping": 0.1, "min_scale": 1.2, "max_scale": 1.0}]},
					{"trees": 0.3, "conifer_share": 0.9, "tree_kinds": PackedStringArray(), "shrubs": 0.2, "rocks": 1.0, "layers": [{"density": 4.0}]},
				]
				var z1: Dictionary = VistaScatter.compute(r2, inp[1], inp[2], mk2)
				VistaFast.enabled = false
				var z2: Dictionary = VistaScatter.compute(r2, inp[1], inp[2], mk2)
				VistaFast.enabled = true
				var za := []
				var zb := []
				var zc := [0]
				_print_of(z1, za, [0])
				_print_of(z2, zb, zc)
				var of_zones := 0
				for kk in z2.keys():
					if str(kk).begins_with("z"):
						for key in (z2[kk] as Dictionary):
							of_zones += (z2[kk][key] as PackedFloat32Array).size() / 16
				if za != zb:
					bad_all += 1
				print("native placing %-18s things %6d differing %d (own zones, palms and cut ground; %d of the zones' own layers)" % ["with own zones", zc[0], 0 if za == zb else 1, of_zones])
			l2.queue_free()
			await process_frame
	# what stands outside a play area or on a cleared pad, and the map of bare ground (version 9)
	if VistaFast.native9() != null:
		var an := 96
		var amask := PackedByteArray()
		amask.resize(an * an)
		var arng := RandomNumberGenerator.new()
		arng.seed = 77
		var blobs := []
		for q in 7:
			blobs.append(Vector3(arng.randf_range(15.0, 80.0), arng.randf_range(15.0, 80.0), arng.randf_range(6.0, 20.0)))
		for j in an:
			for i in an:
				for bl in blobs:
					if Vector2(i - bl.x, j - bl.y).length() < bl.z:
						amask[j * an + i] = 255
		var pa := VistaPlayArea.from_mask(amask, an, 1536.0)
		var apads := [[Vector3(-120.3, 4.0, 77.7), 12.3, 8.1, true, true, false], [Vector3(300.0, 9.0, -410.5), 30.0, 0.0, false, true, true],
			[Vector3(10.0, 0.0, 10.0), 5.0, 2.0, true, false, false]]
		var bad_a := 0
		var things := 0
		var t_an := 0
		var t_ag := 0
		for round in 4:
			var sa := {}
			for kind in ["conifer", "shrub", "rock"]:
				var per := {}
				for cz in 6:
					for cx in 6:
						var buf := PackedFloat32Array()
						var cnt := arng.randi_range(0, 400)
						buf.resize(cnt * 16)
						for q in cnt:
							for f in 16:
								buf[q * 16 + f] = arng.randf()
							buf[q * 16 + 3] = (cx + arng.randf()) * 256.0 - 768.0
							buf[q * 16 + 11] = (cz + arng.randf()) * 256.0 - 768.0
						things += cnt
						per[Vector2i(cx, cz)] = buf
				sa[kind] = per
			sa["trees_pos"] = []
			var sb: Dictionary = sa.duplicate(true)
			var use_pads: Array = apads if round % 2 == 0 else []
			var use_area: VistaPlayArea = pa if round < 3 else null
			var a0 := Time.get_ticks_usec()
			VistaPlayArea.thin(sa, use_area, 40.0 + round * 7.5, 200.0 + round * 31.0, use_pads, 1536.0)
			t_an += Time.get_ticks_usec() - a0
			VistaFast.enabled = false
			a0 = Time.get_ticks_usec()
			VistaPlayArea.thin(sb, use_area, 40.0 + round * 7.5, 200.0 + round * 31.0, use_pads, 1536.0)
			t_ag += Time.get_ticks_usec() - a0
			VistaFast.enabled = true
			var pa1 := []
			var pb1 := []
			_print_of(sa, pa1, [0])
			_print_of(sb, pb1, [0])
			if pa1 != pb1:
				bad_a += 1
		for spec in [[513, 60.0], [1025, 0.0], [257, 133.3]]:
			var a1 := Time.get_ticks_usec()
			var bn := pa.beyond(int(spec[0]), float(spec[1]))
			t_an += Time.get_ticks_usec() - a1
			VistaFast.enabled = false
			a1 = Time.get_ticks_usec()
			var bg := pa.beyond(int(spec[0]), float(spec[1]))
			t_ag += Time.get_ticks_usec() - a1
			VistaFast.enabled = true
			if bn != bg:
				bad_a += 1
		bad_all += bad_a
		print("native play area: %d things thinned in 4 rounds, 3 maps of bare ground, differing %d | native %.1f ms, gdscript %.1f ms" % [things, bad_a, t_an / 1000.0, t_ag / 1000.0])
	print("native differing in all: ", bad_all)
	quit(0 if bad_all == 0 else 1)


# What a field has on show: {patch: its wanted parts}, the patches it counts as shown or
# keeps, and for every part in the scene whether it is visible and throws a shadow.
func _field_state(f: VistaGrassField) -> Array:
	var want := {}
	var parts := {}
	for key in f._chunks:
		var ch: Dictionary = f._chunks[key]
		var w: Array = ch.get("want", [])
		if not w.is_empty():
			want[key] = w.duplicate()
		for pi in ch.parts:
			var mmi: MultiMeshInstance3D = ch.parts[pi]
			parts["%s/%d" % [key, pi]] = [mmi.visible, mmi.cast_shadow, mmi.multimesh.instance_count]
	var listed: Array = f._shown.keys() if f.keep_all else f._chunks.keys()
	listed.sort()
	var wk := want.keys()
	wk.sort()
	var ordered := {}
	for k in wk:
		ordered[k] = want[k]
	var pk := parts.keys()
	pk.sort()
	var pordered := {}
	for k in pk:
		pordered[k] = parts[k]
	return [ordered, listed, pordered]


# Everything in a placing result, in its own order: kinds, chunk keys, and each buffer's bytes.
func _print_of(v, into: Array, count: Array) -> void:
	if v is PackedFloat32Array:
		count[0] += (v as PackedFloat32Array).size() / 16
		into.append(hash((v as PackedFloat32Array).to_byte_array()))
		into.append((v as PackedFloat32Array).size())
	elif v is Dictionary:
		for k in (v as Dictionary).keys():
			into.append(str(k))
			_print_of(v[k], into, count)
	elif v is Array:
		for x in v:
			_print_of(x, into, count)
	else:
		into.append(var_to_bytes(v))

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Heights and masks, all in landscape space (map centred on the origin).
uniform sampler2D heightmap : filter_linear_mipmap, repeat_disable;
// (VistaGroundInfo, since 2.15) per height-map cell: the drop across it along x and z, and
// hollow_s, hollow_l: read once here instead of from seven height-map reads
uniform sampler2D ground_info : filter_linear, repeat_disable;
uniform float info_on = 0.0;
uniform sampler2D splat0 : filter_linear, repeat_disable;
uniform sampler2D splat1 : filter_linear, repeat_disable;
uniform sampler2D edges : filter_linear, repeat_disable;
uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// the same pictures read plainly (trilinear): for the large, soft second read that breaks
// up their repeats, where anisotropic filtering's extra taps buy nothing (since 2.28)
uniform sampler2DArray albedo_layers_soft : source_color, filter_linear_mipmap, repeat_enable;
// (trilinear since 2.20: at the grazing angles where anisotropic filtering differs, the
// ground's small bumps are lost in the light anyway, and it was a third of the reads)
uniform sampler2DArray normal_layers : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
// worn ground (r) and dug soil (g) from the player; painted zones shown while painting
uniform sampler2D trample : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D zone_overlay : hint_default_transparent, filter_nearest, repeat_disable;
uniform float overlay_on = 0.0;
uniform float cloud_shadow = 0.6;
uniform float cloud_cover = 0.2;
uniform vec2 cloud_offset = vec2(0.0);
uniform vec3 ground_tint : source_color = vec3(1.0);
// the biome's colours: one per kind of ground (when layer_tint_on), the turn of all
// greenery (the grass floor follows the grass), and bare rock
uniform vec3 layer_tint[8];
uniform float layer_tint_on = 0.0;
uniform mat3 foliage_grade = mat3(1.0);
uniform vec3 rock_tint = vec3(1.0);
uniform float ground_saturation = 1.0;
// painted on the ground: a colour and wetness, and holes cut through it (cave mouths)
uniform sampler2D surface_map : source_color, hint_default_white, filter_linear, repeat_disable;
uniform float surface_on = 0.0;
uniform sampler2D hole_map : hint_default_black, filter_linear, repeat_disable;
uniform float holes_on = 0.0;
// editor views of the ground: 0 as it is, 1 contour lines, 2 slopes in colour
uniform int view_mode = 0;
uniform float contour_step = 5.0;

uniform mat4 land_inv = mat4(1.0);
uniform float map_size = 512.0;
uniform float hm_res = 513.0;
uniform float skirt_depth = 4.0;
uniform float layer_scale[8];
uniform float layer_rough[8];
uniform float layer_normal_strength = 1.0;
uniform bool anti_tiling = true;
// how much is worked out for every pixel of ground: 0 plain (textures, blending, wetness),
// 1 rich (the lie of the land colours it, rock beds, grit, sand ripples), 2 rich with depth
uniform int ground_detail = 1;
// the mean of each layer's height picture (its alpha), so "low" means low for that layer
uniform float layer_mean[8];
// layered rock: 0 none, 0.5 beds showing on cliff faces, 1 strongly banded
uniform float strata = 0.5;
uniform float rock_moss = 0.3;
uniform vec3 moss_color = vec3(0.2, 0.27, 0.09);
uniform float sand_ripples = 0.6;
// depth of the ground's surface in metres for parallax (stones stand proud of the soil)
uniform float parallax_depth = 0.0;
// the sun (or moon), for the shade the land throws on itself past the shadow maps' reach
uniform vec3 sun_dir_land = vec3(0.3, 0.8, 0.5);
uniform float far_shadow = 0.0;
// how much of the sky's light the woods shut out over forest floor (in place of SDFGI)
uniform float woods_shade = 0.0;
uniform float far_shadow_from = 240.0;

#include "res://addons/vista/shaders/far_shade.gdshaderinc"

// live look controls
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// how full the puddles are (they fill in long rain and dry slowly after); below 0: as wet as the ground
uniform float puddles = -1.0;
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float water_level = -1000.0;
uniform vec3 drift_color : source_color = vec3(0.32, 0.27, 0.2);
uniform vec4 brush = vec4(0.0, 0.0, 0.0, 0.0); // x, z, radius, on
uniform vec3 brush_color : source_color = vec3(1.0, 0.75, 0.2);

varying vec3 lpos;
varying vec3 vnrm;

vec2 hm_uv(vec2 xz) {
	vec2 uv = (xz + map_size * 0.5) / map_size;
	return uv * (hm_res - 1.0) / hm_res + 0.5 / hm_res;
}

// average ground mix of the whole map, used past its edge
uniform vec4 outer_mix0 = vec4(0.7, 0.2, 0.05, 0.05);
uniform vec4 outer_mix1 = vec4(0.0);
// how much the far country's woods (VistaEdge.woods, the same sum) show as forest floor
uniform float outer_woods = 0.0;
// how far out those woods go, in metres (VistaEdge.far_reach)
uniform float outer_far = 300.0;

#include "res://addons/vista/shaders/land_edge.gdshaderinc"

float height_at(vec2 xz) {
	return vista_land_height(xz);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX.x, 0.0, VERTEX.z, 1.0)).xyz;
	lpos = (land_inv * vec4(wp, 1.0)).xyz;
	float h = height_at(lpos.xz);
	float skirt = VERTEX.y < -0.5 ? skirt_depth : 0.0;
	VERTEX.y = h - skirt;
	lpos.y = VERTEX.y;
	float e = map_size / (hm_res - 1.0);
	// (past the edge the slope is measured over a wider step the further out it is: the
	// mesh is coarser than the height map there, and a slope taken over one height sample
	// at each vertex would shade the land in dots)
	e = max(e, min(vista_edge_out(lpos.xz) * 0.2, 8.0));
	if (info_on > 0.5 && max(abs(lpos.x), abs(lpos.z)) <= map_size * 0.5 - e) {
		vec2 g = textureLod(ground_info, vista_hm_uv(lpos.xz), 0.0).rg;
		NORMAL = normalize(vec3(g.x, 2.0 * e, g.y));
	} else {
		float hl = height_at(lpos.xz - vec2(e, 0.0));
		float hr = height_at(lpos.xz + vec2(e, 0.0));
		float hd = height_at(lpos.xz - vec2(0.0, e));
		float hu = height_at(lpos.xz + vec2(0.0, e));
		NORMAL = normalize(vec3(hl - hr, 2.0 * e, hd - hu));
	}
	vnrm = NORMAL;
}

// tile_mix: how much of the second, rotated sample breaks up the repeats (the same for
// every layer at a spot, so it is read once, in fragment())
vec4 sample_layer(int layer, vec2 xz, vec2 gx, vec2 gy, float far_mix, float tile_mix, vec3 tri_w, vec3 tri_p, vec3 dpx, vec3 dpy, out vec2 nrm_xy) {
	float sc = layer_scale[layer];
	vec2 uv = xz / sc;
	vec2 dx = gx / sc;
	vec2 dy = gy / sc;
	vec4 a;
	vec2 nn;
	if (layer == 2 && tri_w.y < 0.85) {
		// cliffs: project from the sides as well so steep faces are not stretched
		vec3 bw = pow(abs(tri_w), vec3(4.0));
		bw /= (bw.x + bw.y + bw.z);
		vec2 u1 = vec2(tri_p.z, -tri_p.y) / sc;
		vec2 u3 = vec2(tri_p.x, -tri_p.y) / sc;
		// far off, let the picture soften early, so its repeats never show on a mountainside
		float soft = (1.0 + far_mix * 5.0) / sc;
		a = textureGrad(albedo_layers, vec3(u1, 2.0), vec2(dpx.z, -dpx.y) * soft, vec2(dpy.z, -dpy.y) * soft) * bw.x
			+ textureGrad(albedo_layers, vec3(uv, 2.0), dx * (1.0 + far_mix * 5.0), dy * (1.0 + far_mix * 5.0)) * bw.y
			+ textureGrad(albedo_layers, vec3(u3, 2.0), vec2(dpx.x, -dpx.y) * soft, vec2(dpy.x, -dpy.y) * soft) * bw.z;
		nn = (textureGrad(normal_layers, vec3(uv, 2.0), dx, dy).rg * 2.0 - 1.0) * bw.y;
		nrm_xy = nn;
		return a;
	}
	a = textureGrad(albedo_layers, vec3(uv, float(layer)), dx, dy);
	nn = textureGrad(normal_layers, vec3(uv, float(layer)), dx, dy).rg * 2.0 - 1.0;
	if (anti_tiling) {
		// a second, rotated and larger sample breaks up visible repetition
		mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
		vec2 uv2 = rot * uv * 0.31 + vec2(0.37, 0.11);
		vec4 b = textureGrad(albedo_layers_soft, vec3(uv2, float(layer)), rot * dx * 0.31, rot * dy * 0.31);
		a = mix(a, b, tile_mix);
	}
	nrm_xy = nn;
	return a;
}

void fragment() {
	vec2 xz = lpos.xz;
	// past the edge of the map: how far, and how much of the map's own cover is left there
	float out_d = vista_edge_out(xz);
	float outside = out_d > 0.0 ? 1.0 : 0.0;
	float kept = out_d > 0.0 ? vista_edge_keep(xz, out_d) : 1.0;
	// (out there the ground cover is read from the mirror image of the spot)
	vec2 uv = hm_uv(out_d > 0.0 ? vista_edge_mirror(xz) : xz);
	float e = map_size / (hm_res - 1.0);
	// the slope of the ground, from the height map for every pixel. Past the edge the land
	// is smooth by its making, and the slope comes from the mesh after the first few metres.
	vec3 n = normalize(vnrm);
	bool info = info_on > 0.5 && max(abs(xz.x), abs(xz.y)) <= map_size * 0.5 - e;
	vec4 gi = info ? textureLod(ground_info, uv, 0.0) : vec4(0.0);
	if (info) {
		n = normalize(vec3(gi.r, 2.0 * e, gi.g));
	} else if (out_d < 12.0) {
		float hl = height_at(xz - vec2(e, 0.0));
		float hr = height_at(xz + vec2(e, 0.0));
		float hd = height_at(xz - vec2(0.0, e));
		float hu = height_at(xz + vec2(0.0, e));
		n = normalize(mix(normalize(vec3(hl - hr, 2.0 * e, hd - hu)), n, smoothstep(6.0, 12.0, out_d)));
	}
	float slope_y = n.y;

	// the lie of the land around this spot, from blurred copies of the height map (its
	// mipmaps): hollow_s is + in creases and gullies a few metres wide and - on small
	// crests; hollow_l is + in broad hollows and valley floors and - on ridges
	float hollow_s = 0.0;
	float hollow_l = 0.0;
	if (ground_detail > 0 && info) {
		hollow_s = gi.b;
		hollow_l = gi.a;
	} else if (ground_detail > 0 && outside < 0.5) {
		vec2 uvm = uv * hm_res / (hm_res - 1.0);
		float h0 = textureLod(heightmap, uv, 0.0).r;
		float lod_s = max(log2(4.0 / e), 1.0);
		float lod_l = max(log2(20.0 / e), 2.0);
		hollow_s = clamp((textureLod(heightmap, uvm, lod_s).r - h0) / 1.5, -1.0, 1.0);
		hollow_l = clamp((textureLod(heightmap, uvm, lod_l).r - h0) / 7.0, -1.0, 1.0);
	}

	if (holes_on > 0.5 && outside < 0.5 && texture(hole_map, (xz + map_size * 0.5) / map_size).r > 0.5) {
		discard;
	}
	vec4 s0;
	vec4 s1;
	if (outside > 0.5) {
		// past the edge: the map's overall ground mix, broken up by large-scale noise
		// (copying the map's own patterns would repeat roads, river beds and stamped shapes)
		float nb = textureGrad(noise_tex, xz / 260.0, dFdx(xz) / 260.0, dFdy(xz) / 260.0).r;
		float nb2 = textureGrad(noise_tex, xz / 97.0 + 0.37, dFdx(xz) / 97.0, dFdy(xz) / 97.0).r;
		s0 = outer_mix0 * vec4(0.7 + nb * 0.6, 1.4 - nb * 0.8, 0.6 + nb2 * 0.8, 0.5 + nb2);
		s1 = outer_mix1 * vec4(0.6 + nb2 * 0.8, 0.8, 1.0, 0.7 + nb * 0.6);
		// forest floor only under the far country's woods (VistaEdge.woods): bare of trees
		// it would read as ploughed fields
		float wd = outer_woods * smoothstep(0.56, 0.44, textureLod(noise_tex, xz / 260.0, 2.0).r) * smoothstep(20.0, 70.0, out_d) * (1.0 - smoothstep(0.7, 1.0, out_d / outer_far));
		float fl = mix(0.25, 1.0, wd);
		s0.r += s0.g * (1.0 - fl);
		s0.g *= fl;
		float lit = s0.r * 0.45 * wd;
		s0.g += lit;
		s0.r -= lit;
		if (kept > 0.0) {
			// near the edge the map's own cover carries on, then thins out into that
			vec4 m0 = textureLod(splat0, uv, 0.0);
			vec4 m1 = textureLod(splat1, uv, 0.0);
			// (river beds and beaches are not followed out: the water is not there)
			float dry = 1.0 - smoothstep(0.0, 16.0, out_d);
			m1.rg *= dry;
			s0 = mix(s0, m0, kept);
			s1 = mix(s1, m1, kept);
		}
	} else {
		s0 = texture(splat0, uv);
		s1 = texture(splat1, uv);
	}
	vec4 ed = texture(edges, uv);
	if (outside > 0.5) {
		// wet banks and paths stop near the edge; the leaf litter goes on as far as the trees
		ed *= vec4(1.0 - smoothstep(0.0, 16.0, out_d), 1.0 - smoothstep(0.0, 16.0, out_d), kept, kept);
	}
	float w[8];
	w[0] = s0.r; w[1] = s0.g; w[2] = s0.b; w[3] = s0.a;
	w[4] = s1.r; w[5] = s1.g; w[6] = s1.b; w[7] = s1.a;
	if (outside > 0.5 && river_out_n > 0) {
		// a river that carries on past the edge: its gravel bed and wet banks
		vec4 rv = vista_river_out(xz);
		int rk = int(rv.w + 0.5);
		float line = rv.z + 0.22 * river_out_b[rk].w;
		float bedf = 1.0 - smoothstep(rv.z * 0.6, rv.z + 2.0, rv.x);
		w[5] += bedf * 1.3;
		w[3] += bedf * 1.3;
		ed.r = max(ed.r, 1.0 - smoothstep(line, line + 3.0, rv.x));
		ed.b *= 1.0 - bedf;
	}
	// leaf litter around trees
	w[1] += ed.b * 0.9;
	vec2 tr = outside > 0.5 ? vec2(0.0) : texture(trample, (xz + map_size * 0.5) / map_size).rg;
	w[3] += tr.g * 6.0 + tr.r * 0.6;
	// sharpen rock on steep faces using the full-detail normal
	w[2] += smoothstep(0.78, 0.62, slope_y) * 1.5;
	// (the steep slopes past the edge are bare rock: any other ground, laid on from above,
	// would be drawn out into stripes down them)
	w[2] += smoothstep(0.82, 0.58, slope_y) * 6.0 * smoothstep(0.0, 10.0, out_d);
	if (ground_detail > 0) {
		float brk = (texture(noise_tex, xz / 9.0).g - 0.5) * 2.5;
		float steepish = smoothstep(0.985, 0.88, slope_y);
		float land_w = w[0] + w[3] + w[7];
		// gullies gather gravel and bare soil; stone shows through on sharp crests
		float gully = smoothstep(0.2, 0.75, hollow_s + brk * 0.18);
		w[5] += gully * steepish * 0.9 * land_w;
		w[3] += gully * (1.0 - steepish) * 0.3 * w[0];
		float crest = smoothstep(0.3, 0.85, -hollow_s + brk * 0.18);
		w[2] += crest * steepish * 0.7 * land_w;
		// steep turf breaks into steps of bare soil
		w[3] += w[0] * smoothstep(0.93, 0.82, slope_y) * smoothstep(0.1, 0.6, brk) * 0.8;
	}
	// seasonal snow settles on flatter ground
	// (read only when there is snow to settle: most of the year these two reads bought nothing)
	float snow = 0.0;
	if (snow_cover > 0.0) {
		float macro = texture(noise_tex, xz / 61.0).r;
		// (snow settles in patches first and closes over as it builds up)
		float settle = smoothstep(0.0, 0.3, snow_cover * 1.35 - texture(noise_tex, xz / 11.0).g * 0.5);
		snow = min(snow_cover * 1.25, 1.0) * settle * smoothstep(0.6, 0.85, slope_y + (macro - 0.5) * 0.25) * (1.0 - tr.g);
	}
	w[6] += snow * 4.0;

	float dist = length(VERTEX);
	float far_mix = smoothstep(60.0, 400.0, dist);
	// (the big bare slopes past the edge are drawn with their texture softened, as far-off
	// ground is: on a smooth face its repeats would show as a pattern of dots)
	far_mix = max(far_mix, smoothstep(8.0, 50.0, out_d) * smoothstep(0.88, 0.62, slope_y) * 0.9);
	vec3 alb = vec3(0.0);
	vec2 nxy = vec2(0.0);
	float rough = 0.0;
	float hw[8];
	float maxw = 0.0;
	vec4 smp[8];
	vec2 nrm[8];
	vec2 gx = dFdx(xz);
	vec2 gy = dFdy(xz);
	vec3 dpx = dFdx(lpos);
	vec3 dpy = dFdy(lpos);
	// depth: the low parts of the ground's surface slide away from the eye, the stones
	// and clods standing proud of them (close to the camera, on ground that is not a cliff)
	vec2 txz = xz;
	if (ground_detail > 1 && parallax_depth > 0.0 && dist < 12.0 && slope_y > 0.72) {
		int dom = 0;
		for (int i = 1; i < 8; i++) {
			if (w[i] > w[dom]) {
				dom = i;
			}
		}
		vec3 eye = normalize((land_inv * (INV_VIEW_MATRIX * vec4(VIEW, 0.0))).xyz);
		vec2 slide = eye.xz / max(eye.y, 0.3) * parallax_depth * (1.0 - smoothstep(7.0, 12.0, dist)) * smoothstep(0.72, 0.86, slope_y);
		float dsc = layer_scale[dom];
		// (the heights are only steps of a slide: one plain read each, a step blurrier
		// than the picture, not the picture's filtered ones; four steps, five until 2.20)
		vec2 hsz = vec2(textureSize(albedo_layers, 0).xy);
		float hlod = log2(max(max(length(gx), length(gy)) / dsc * max(hsz.x, hsz.y), 1e-6)) + 1.0;
		for (int k = 0; k < 3; k++) {
			float hh = textureLod(albedo_layers, vec3(txz / dsc, float(dom)), hlod).a;
			txz = xz - slide * clamp(layer_mean[dom] + 0.25 - hh, 0.0, 1.0) * 2.0;
		}
	}
	// a layer shows only if its height-weighted share comes within 0.28 of the highest;
	// that share lies between 0.4 and 1.6 times its plain weight, so a layer whose best
	// case is still short of the strongest layer's worst case need not be read at all
	float w_top = 0.0;
	for (int i = 0; i < 8; i++) {
		w_top = max(w_top, w[i]);
	}
	float w_need = max((0.4 * w_top - 0.28) / 1.6, 0.004);
	float tile_mix = 0.0;
	if (anti_tiling) {
		float m = clamp(textureGrad(noise_tex, txz / 37.0, gx / 37.0, gy / 37.0).b * 1.4 - 0.2, 0.0, 1.0);
		tile_mix = max(m * 0.6, far_mix) * 0.65;
	}
	for (int i = 0; i < 8; i++) {
		hw[i] = 0.0;
		smp[i] = vec4(0.0);
		nrm[i] = vec2(0.0);
		if (w[i] > w_need) {
			vec2 nt;
			smp[i] = sample_layer(i, txz, gx, gy, far_mix, tile_mix, n, lpos, dpx, dpy, nt);
			nrm[i] = nt;
			hw[i] = w[i] * (0.4 + smp[i].a * 1.2);
			maxw = max(maxw, hw[i]);
		}
	}
	float total = 0.0;
	for (int i = 0; i < 8; i++) {
		if (hw[i] > 0.0) {
			float b = max(hw[i] - maxw + 0.28, 0.0);
			hw[i] = b;
			total += b;
		}
	}
	float pit = 0.0;     // how far below its layer's usual height this spot of the surface lies
	for (int i = 0; i < 8; i++) {
		if (hw[i] > 0.0) {
			float f = hw[i] / max(total, 0.0001);
			vec3 lc = smp[i].rgb;
			if (i == 0) {
				lc = max(foliage_grade * lc, vec3(0.0));
			} else if (i == 2) {
				lc *= rock_tint;
			}
			alb += lc * mix(vec3(1.0), layer_tint[i], layer_tint_on) * f;
			nxy += nrm[i] * f;
			rough += layer_rough[i] * f;
			pit += clamp((layer_mean[i] - smp[i].a) * 4.0, 0.0, 1.0) * f;
		}
	}
	float ao = 1.0;
	float rock_ledge = 0.0;
	float rock_flute = 0.0;
	if (ground_detail > 0) {
		float inv_total = 1.0 / max(total, 0.0001);
		float near = 1.0 - smoothstep(6.0, 24.0, dist);
		// the gaps between stones and clods lie in shade
		float shade = pit * (1.0 - far_mix);
		alb *= 1.0 - shade * 0.3;
		ao *= 1.0 - shade * 0.4;

		// living ground: lusher and darker in hollows, drier and paler on crests and in patches
		float green_f = (hw[0] + hw[1] * 0.4) * inv_total;
		if (green_f > 0.01) {
			float patch = (texture(noise_tex, xz / 31.0).a - 0.5) * 2.5;
			float dry = clamp(0.5 - hollow_l * 1.1 - hollow_s * 0.5 + patch * 0.42, 0.0, 1.0);
			vec3 lush = alb * vec3(0.78, 0.93, 0.72);
			vec3 parched = alb * vec3(1.17, 1.07, 0.80) + vec3(0.012, 0.008, 0.0);
			alb = mix(alb, mix(lush, parched, dry), green_f * 0.8);
		}

		// rock: beds lying one on another, rain stains down the faces, moss and lichen
		float rock_f = hw[2] * inv_total;
		if (rock_f > 0.01) {
			float face = smoothstep(0.93, 0.62, slope_y);
			float warp = texture(noise_tex, xz / 53.0).r;
			float bed = lpos.y * 0.21 + warp * 3.2 + dot(xz, vec2(0.012, 0.007));
			float wide = (texture(noise_tex, vec2(bed * 0.137, 0.37)).g - 0.5) * 2.5;
			float thin = (texture(noise_tex, vec2(bed * 1.13, 0.71)).b - 0.5) * 2.5;
			// (the smooth slopes past the edge would show the beds as contour stripes)
			float beds = strata * face * rock_f * mix(0.25, 1.0, kept);
			alb *= 1.0 + (wide * 0.55 + thin * 0.3) * beds;
			// beds of different stone: some paler and warmer, some darker and cooler
			alb = mix(alb, alb * vec3(1.2, 1.0, 0.8), clamp(wide, 0.0, 1.0) * beds * 0.7);
			alb = mix(alb, alb * vec3(0.84, 0.86, 0.9), clamp(-wide, 0.0, 1.0) * beds * 0.6);
			// harder beds stand out as ledges, and water has cut flutes down the face
			float above = (texture(noise_tex, vec2((bed + 0.08) * 1.13, 0.71)).b - 0.5) * 2.5;
			rock_ledge = (above - thin) * 2.6 * beds * (1.0 - far_mix * 0.5);
			vec2 fw = n.xz * n.xz;
			fw /= max(fw.x + fw.y, 0.0001);
			float stain = texture(noise_tex, vec2(xz.y / 2.6, lpos.y / 41.0)).a * fw.x + texture(noise_tex, vec2(xz.x / 2.6, lpos.y / 41.0)).a * fw.y;
			float stain2 = texture(noise_tex, vec2(xz.y / 2.6 + 0.07, lpos.y / 41.0)).a * fw.x + texture(noise_tex, vec2(xz.x / 2.6 + 0.07, lpos.y / 41.0)).a * fw.y;
			rock_flute = (stain2 - stain) * 5.0 * smoothstep(0.86, 0.55, slope_y) * rock_f * (0.4 + strata) * (1.0 - far_mix * 0.7);
			float streak = smoothstep(0.55, 0.72, stain) * smoothstep(0.82, 0.5, slope_y) * rock_f;
			// (the smooth slopes past the edge would show these as long stripes)
			rock_flute *= mix(0.1, 1.0, kept);
			streak *= mix(0.1, 1.0, kept);
			alb *= 1.0 - streak * 0.28;
			rough -= streak * 0.12;
			float mz = (texture(noise_tex, xz / 6.3).r - 0.5) * 2.5;
			float moss_f = rock_moss * smoothstep(0.1, 0.55, mz + hollow_s * 0.6 + n.z * 0.25) * smoothstep(0.6, 0.86, slope_y) * rock_f;
			alb = mix(alb, max(foliage_grade * moss_color, vec3(0.0)) * (0.75 + mz * 0.2), clamp(moss_f, 0.0, 0.85));
			float lichen = smoothstep(0.66, 0.72, texture(noise_tex, xz / 1.7 + 0.21).g) * rock_f * near * rock_moss * 2.0;
			alb = mix(alb, vec3(0.62, 0.63, 0.5), clamp(lichen, 0.0, 0.5));
		}

		// wind ripples in sand
		float sand_f = hw[4] * inv_total;
		if (sand_f > 0.05 && sand_ripples > 0.0) {
			float wv = texture(noise_tex, xz / 13.0).r;
			float ph = dot(xz, vec2(0.92, 0.39)) * 21.0 + wv * 26.0;
			float level_f = smoothstep(0.9, 0.985, slope_y) * (1.0 - smoothstep(12.0, 50.0, dist)) * sand_ripples * sand_f;
			nxy += vec2(0.92, 0.39) * cos(ph) * 0.4 * level_f;
			alb *= 1.0 + sin(ph) * 0.05 * level_f;
		}

		// grit close to the eye, so the ground never smears into soft texels
		if (near > 0.0) {
			vec4 g1 = texture(noise_tex, xz / 0.83);
			vec4 g2 = texture(noise_tex, xz / 0.19 + 0.3);
			float grit = (g1.r - 0.5) * 1.5 + (g2.g - 0.5) * 1.0;
			alb *= 1.0 + grit * 0.13 * near;
			rough = clamp(rough + grit * 0.1 * near, 0.05, 1.0);
			nxy += ((g1.gb - 0.5) + (g2.rb - 0.5) * 0.7) * 0.5 * near;
		}

		// shade gathered in creases; less of the open sky's light reaches hollows
		float crease = clamp(hollow_s, 0.0, 1.0);
		alb *= 1.0 - crease * 0.2 + clamp(-hollow_s, 0.0, 1.0) * 0.07;
		ao *= 1.0 - clamp(max(hollow_l, 0.0) * 0.5 + crease * 0.3, 0.0, 0.6);
		// far away the textures average out: broad drifts of tone carry the eye instead
		alb *= mix(1.0, 0.9 + texture(noise_tex, xz / 470.0).r * 0.2, far_mix);
	}

	// autumn: grass turns straw, forest floor more orange
	float grass_f = hw[0] / max(total, 0.0001);
	alb = mix(alb, alb * vec3(1.25, 1.0, 0.55) + vec3(0.05, 0.02, 0.0), autumn * grass_f * 0.8);

	// macro variation so large areas are not flat in colour
	alb *= mix(0.86, 1.12, texture(noise_tex, xz / 140.0).g);

	// shores, river banks and rain
	float wet = max(ed.r, wetness * smoothstep(0.5, 0.95, slope_y) * 0.85);
	if (surface_on > 0.5 && outside < 0.5) {
		vec4 sp = texture(surface_map, (xz + map_size * 0.5) / map_size);
		alb *= sp.rgb;
		wet = max(wet, sp.a * 0.95);
	}
	// puddles: small where they begin, spreading as they fill
	float filled = puddles < 0.0 ? wetness : puddles;
	float puddle = 0.0;
	if (filled > 0.0) {
		puddle = min(filled * 2.0, 1.0) * smoothstep(mix(0.82, 0.56, filled), mix(0.9, 0.74, filled), texture(noise_tex, xz / 23.0).a) * smoothstep(0.96, 0.995, slope_y);
	}
	// drift line on lake shores
	if (water_level > -999.0) {
		float above = lpos.y - water_level;
		float drift = smoothstep(0.18, 0.32, above) * (1.0 - smoothstep(0.45, 0.65, above));
		drift *= smoothstep(0.35, 0.6, texture(noise_tex, xz / 5.0).r);
		alb = mix(alb, drift_color, drift * 0.75);
		if (above < 0.0) {
			alb *= mix(vec3(1.0), vec3(0.55, 0.7, 0.65), clamp(-above / 2.0, 0.0, 1.0));
		}
		wet = max(wet, 1.0 - smoothstep(0.0, 0.25, above));
	}
	// water lies in the low parts of the surface first
	wet = clamp(wet * (0.8 + pit * 0.8 * float(ground_detail > 0)), 0.0, 1.0);
	alb *= mix(1.0, 0.55, wet);
	rough = mix(rough, 0.18, wet);
	rough = mix(rough, 0.03, puddle);
	nxy *= (1.0 - puddle);

	vec3 nn = n + vec3(nxy.x, 0.0, -nxy.y) * layer_normal_strength * (1.0 - far_mix * 0.6);
	// cliff faces: ledges tip the surface up and down, flutes turn it from side to side
	nn.y += rock_ledge;
	nn += normalize(vec3(-n.z, 0.0, n.x) + vec3(0.0001, 0.0, 0.0)) * rock_flute;
	nn = normalize(nn);

	alb *= mix(0.92, 1.0, kept);

	// drifting cloud shadows
	if (cloud_shadow > 0.0) {
		vec2 cuv = xz / 900.0 + cloud_offset * 25.0;
		float cn = texture(noise_tex, cuv).r * 0.65 + texture(noise_tex, cuv * 2.6 + 0.3).g * 0.35;
		float lo_c = 1.0 - cloud_cover;
		float cs = smoothstep(lo_c - 0.08, lo_c + 0.22, cn) * (1.0 - smoothstep(0.85, 1.0, cloud_cover));
		alb *= 1.0 - cs * cloud_shadow * 0.42;
	}
	alb = mix(vec3(dot(alb, vec3(0.3, 0.55, 0.15))), alb, ground_saturation) * ground_tint;

	if (view_mode == 1) {
		// contour lines: one every contour_step metres, every fifth heavier
		float hc = lpos.y / contour_step;
		float w1 = fwidth(hc);
		float line = 1.0 - smoothstep(0.0, w1 * 1.3, abs(fract(hc + 0.5) - 0.5));
		float hc5 = hc / 5.0;
		float line5 = 1.0 - smoothstep(0.0, fwidth(hc5) * 2.2, abs(fract(hc5 + 0.5) - 0.5));
		alb = mix(alb, vec3(0.02, 0.02, 0.03), clamp(line * 0.6 + line5 * 0.9, 0.0, 1.0) * (1.0 - smoothstep(600.0, 1500.0, dist)));
	} else if (view_mode == 2) {
		// slopes: green is walkable, yellow steep, orange a scramble, red a cliff
		float deg = degrees(acos(clamp(slope_y, 0.0, 1.0)));
		vec3 sc = mix(vec3(0.1, 0.55, 0.12), vec3(0.9, 0.8, 0.1), smoothstep(12.0, 28.0, deg));
		sc = mix(sc, vec3(0.95, 0.4, 0.05), smoothstep(28.0, 42.0, deg));
		sc = mix(sc, vec3(0.8, 0.05, 0.05), smoothstep(42.0, 58.0, deg));
		alb = mix(alb, sc, 0.7);
	}
	if (overlay_on > 0.5) {
		vec4 zo = texture(zone_overlay, uv);
		alb = mix(alb, zo.rgb, zo.a * 0.55);
	}

	if (brush.w > 0.5) {
		vec2 bd = xz - brush.xy;
		// w: 1 round tip, 2 square tip
		float d = brush.w > 1.5 ? max(abs(bd.x), abs(bd.y)) : length(bd);
		float ring = smoothstep(brush.z - 0.9, brush.z - 0.2, d) * (1.0 - smoothstep(brush.z, brush.z + 0.5, d));
		float dot_c = 1.0 - smoothstep(0.3, 0.6, length(bd));
		EMISSION = brush_color * (ring + dot_c) * 0.8;
	}

	float in_shade = 0.0;
	if (far_shadow > 0.0 && outside < 0.5) {
		in_shade = vista_far_shade(heightmap, lpos, sun_dir_land, map_size, hm_res, far_shadow_from, dist) * far_shadow;
		if (in_shade > 0.0) {
			// take away the share of this spot's light that came straight from the sun
			float facing = max(dot(nn, normalize(sun_dir_land)), 0.0) * 1.6;
			alb *= 1.0 - in_shade * facing / (facing + 0.4);
		}
	}
	if (outside > 0.5) {
		// the far country in broad lighter and darker stretches, not one even colour
		float fv = textureLod(noise_tex, xz / 830.0 + 0.11, 2.0).b;
		float fv2 = textureLod(noise_tex, xz / 310.0 + 0.67, 3.0).a;
		alb *= mix(1.0, mix(0.8, 1.16, fv) * mix(0.93, 1.07, fv2), smoothstep(30.0, 140.0, out_d));
	}
	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	SPECULAR = mix(0.32, 0.5, wet) * (1.0 - in_shade * 0.8);
	if (woods_shade > 0.0) {
		ao *= 1.0 - woods_shade * clamp(w[1] * 1.3, 0.0, 1.0);
	}
	AO = ao;
	AO_LIGHT_AFFECT = mix(0.2, 0.45, woods_shade * clamp(w[1] * 1.3, 0.0, 1.0));
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nn, 0.0))).xyz);
}

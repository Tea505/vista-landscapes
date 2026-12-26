shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Rocks, boulders and pebbles. Uses the ground's rock layer, triplanar, and blends
// into the ground where the stone meets it.

uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_layers : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D heightmap : filter_linear, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform mat4 land_inv = mat4(1.0);
uniform mat4 land_mat = mat4(1.0);
uniform float map_size = 512.0;
uniform float hm_res = 513.0;
uniform float rock_layer = 2.0;
uniform float ground_layer = 3.0;
uniform float tex_scale = 3.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform float moss : hint_range(0.0, 1.0) = 0.35;
uniform vec3 moss_color = vec3(0.2, 0.27, 0.09);
uniform float saturation = 1.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float contact_height = 0.35;
// layered rock, matching the ground's cliffs (see terrain.gdshader)
uniform float strata = 0.5;
#ifdef TUNNEL
// The inside of a cave that goes into a hillside (VistaTunnels): the land's rock, with no
// moss, snow or turf on it, and the sky's light fading with the way in (the red of its
// vertex colours).
varying float deep;
// (and the blue: how damp, see below)
varying float damp;
#endif
#if defined(SCAN_PHOTO) || defined(SCAN_DETAIL)
// Scans (VistaScanProps). SCAN_PHOTO: a scanned log, stump or branch, drawn in its own
// photograph, with this shader's moss, snow, rain and its blend into the ground it
// stands on. SCAN_DETAIL: a scanned rock face, in the land's own rock (as every other
// stone here), with the photograph read as light and dark over it. Both take the scan's
// normal map.
uniform sampler2D scan_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D scan_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
// the photograph's brightness on average (linear)
uniform float scan_mean = 0.2;
uniform float scan_relief = 1.0;
uniform vec3 scan_tint = vec3(1.0);
varying vec2 suv;
#endif

varying vec3 lpos;
varying vec3 lnrm;
varying float ao;
varying float rnd;
varying float in_shade;
varying float base_y;
uniform vec3 sun_dir_land = vec3(0.3, 0.8, 0.5);
uniform float far_shadow = 0.0;
uniform float far_shadow_from = 240.0;

#include "res://addons/vista/shaders/far_shade.gdshaderinc"

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lpos = (land_inv * vec4(wp, 1.0)).xyz;
	lnrm = normalize((land_inv * (MODEL_MATRIX * vec4(NORMAL, 0.0))).xyz);
	ao = COLOR.g;
	rnd = INSTANCE_CUSTOM.r;
#ifdef TUNNEL
	deep = COLOR.r;
	damp = COLOR.b;
	rnd = 0.5;
#endif
#if defined(SCAN_PHOTO) || defined(SCAN_DETAIL)
	suv = UV;
#endif
	in_shade = 0.0;
	vec3 lo = (land_inv * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	// (a stone past the map's edge: the height map does not reach it)
	base_y = max(abs(lo.x), abs(lo.z)) > map_size * 0.5 ? lo.y : -100000.0;
	if (far_shadow > 0.0 && base_y < -99999.0) {
		in_shade = vista_far_shade(heightmap, lo + vec3(0.0, 0.5, 0.0), sun_dir_land, map_size, hm_res, far_shadow_from, length(wp - CAMERA_POSITION_WORLD)) * far_shadow;
	}
}

vec4 tri(float layer, vec3 p, vec3 n, out vec2 nxy) {
	vec3 bw = pow(abs(n), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	vec4 a = texture(albedo_layers, vec3(p.zy / tex_scale, layer)) * bw.x
		+ texture(albedo_layers, vec3(p.xz / tex_scale, layer)) * bw.y
		+ texture(albedo_layers, vec3(p.xy / tex_scale, layer)) * bw.z;
	vec2 nx = texture(normal_layers, vec3(p.zy / tex_scale, layer)).rg * 2.0 - 1.0;
	vec2 ny = texture(normal_layers, vec3(p.xz / tex_scale, layer)).rg * 2.0 - 1.0;
	vec2 nz = texture(normal_layers, vec3(p.xy / tex_scale, layer)).rg * 2.0 - 1.0;
	nxy = nx * bw.x + ny * bw.y + nz * bw.z;
	return a;
}

void fragment() {
	vec3 n = normalize(lnrm);
	vec2 nxy;
#ifdef SCAN_PHOTO
	vec3 ph = texture(scan_albedo, suv).rgb;
	vec3 col = ph * scan_tint * mix(0.82, 1.08, rnd);
	nxy = vec2(0.0);
#else
	vec4 a = tri(rock_layer, lpos, n, nxy);
	vec3 col = a.rgb * tint * mix(0.85, 1.1, rnd);
#ifdef SCAN_DETAIL
	vec3 ph = texture(scan_albedo, suv).rgb;
	float pl = dot(ph, vec3(0.3, 0.55, 0.15));
	// (and a fifth of the photograph's own colour: rust stains, pale veins)
	col *= clamp(pl / scan_mean, 0.35, 1.6) * mix(vec3(1.0), ph / max(pl, 0.004), 0.2);
#endif
#endif
	vec2 uv = (lpos.xz + map_size * 0.5) / map_size * (hm_res - 1.0) / hm_res + 0.5 / hm_res;
	float ground = base_y > -99999.0 ? base_y + 0.12 : texture(heightmap, uv).r;
	float contact = 1.0 - smoothstep(0.0, contact_height, lpos.y - ground);
#ifdef TUNNEL
	// (it is all under the ground: none of it takes the turf's colour)
	contact = 0.0;
#endif
	vec2 gn;
	vec4 g = tri(ground_layer, lpos, vec3(0.0, 1.0, 0.0), gn);
	// beds of rock, in step with the cliffs of the ground around
	float face = smoothstep(0.93, 0.62, n.y);
	float warp = texture(noise_tex, lpos.xz / 53.0).r;
	float bed = lpos.y * 0.21 + warp * 3.2 + dot(lpos.xz, vec2(0.012, 0.007));
	float wide = (texture(noise_tex, vec2(bed * 0.137, 0.37)).g - 0.5) * 2.5;
	float thin = (texture(noise_tex, vec2(bed * 1.13, 0.71)).b - 0.5) * 2.5;
#ifndef SCAN_PHOTO
	col *= 1.0 + (wide * 0.55 + thin * 0.3) * strata * face;
	col = mix(col, col * vec3(1.2, 1.0, 0.8), clamp(wide, 0.0, 1.0) * strata * face * 0.7);
	col = mix(col, col * vec3(0.84, 0.86, 0.9), clamp(-wide, 0.0, 1.0) * strata * face * 0.6);
#endif
	float mz = texture(noise_tex, lpos.xz * 0.37).r;
	float moss_f = moss * smoothstep(0.55, 0.9, n.y + mz * 0.4) * step(0.4, rnd);
#ifdef TUNNEL
	moss_f *= 1.0 - smoothstep(0.0, 0.2, deep);
#endif
	col = mix(vec3(dot(col, vec3(0.3, 0.55, 0.15))), col, saturation);
	col = mix(col, moss_color * (0.7 + mz * 0.5), moss_f);
	col = mix(col, mix(vec3(dot(g.rgb, vec3(0.3, 0.55, 0.15))), g.rgb, saturation) * 0.8, contact * 0.85);
	float snow_f = snow * smoothstep(0.35, 0.75, n.y + (mz - 0.5) * 0.3);
#ifdef TUNNEL
	snow_f *= 1.0 - smoothstep(0.0, 0.2, deep);
#endif
	col = mix(col, vec3(0.9, 0.93, 0.97), snow_f);
	col *= mix(1.0, 0.6, wetness * (1.0 - snow_f));
	ALBEDO = col * mix(0.45, 1.0, ao) * (1.0 - in_shade * 0.62);
	ROUGHNESS = mix(0.85, 0.3, wetness);
	SPECULAR = 0.35;
#ifdef TUNNEL
	// The sky does not light the inside: its light goes with the way in, and what sun
	// finds its way past the shadows goes with it.
	// (not to nothing: the chamber at the end can still be made out)
	AO = 1.0 - deep * 0.9;
	AO_LIGHT_AFFECT = deep * 0.85;
	ALBEDO *= mix(1.0, 0.72, deep);
	SPECULAR = 0.35 * (1.0 - deep * 0.8);
	// Damp rock (since 2.49): the floor stands wet in patches from a few metres in, the
	// hanging rock drips, and water runs down the walls in streaks. Darker and smoother,
	// so the light from the mouth lies along the floor when you look out.
	float pool = smoothstep(0.42, 0.62, texture(noise_tex, lpos.xz * 0.09).g);
	float streak = smoothstep(0.6, 0.78, texture(noise_tex, vec2(lpos.x * 0.31 + lpos.z * 0.27, 0.41)).r)
		* (1.0 - smoothstep(0.35, 0.75, abs(n.y))) * smoothstep(0.15, 0.6, deep);
	float wet_in = clamp(max(damp * (0.3 + 0.7 * pool), streak * 0.7), 0.0, 1.0);
	ALBEDO *= mix(1.0, 0.58, wet_in);
	ROUGHNESS = mix(ROUGHNESS, 0.16, wet_in);
#endif
	vec3 pn = normalize(n + vec3(nxy.x, 0.0, -nxy.y) * 0.6);
#if defined(SCAN_PHOTO) || defined(SCAN_DETAIL)
	// the scan's normal map, along the surface as it lies on screen (no tangents needed,
	// and none are stored)
	float near_s = scan_relief * (1.0 - smoothstep(60.0, 140.0, length(VERTEX)) * 0.6);
	vec2 tn = texture(scan_normal, suv).rg * 2.0 - 1.0;
	vec3 px = dFdx(lpos);
	vec3 py = dFdy(lpos);
	vec2 ux = dFdx(suv);
	vec2 uy = dFdy(suv);
	float det = ux.x * uy.y - uy.x * ux.y;
	vec3 tu = (px * uy.y - py * ux.y) * sign(det);
	vec3 tv = (py * ux.x - px * uy.x) * sign(det);
	tu -= pn * dot(pn, tu);
	tv -= pn * dot(pn, tv);
	float lu = length(tu);
	float lv = length(tv);
	if (lu > 1e-9 && lv > 1e-9) {
		pn = normalize(pn + (tu / lu * tn.x - tv / lv * tn.y) * near_s * (1.0 - snow_f * 0.7));
	}
#endif
	NORMAL = normalize((VIEW_MATRIX * (land_mat * vec4(pn, 0.0))).xyz);
}

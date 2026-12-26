shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Trees, shrubs, reeds and logs built by Vista.
// COLOR: r foliage, g ambient occlusion, b sway, a leaf card.
// INSTANCE_CUSTOM: r random, g deciduous, b random, a scale.

uniform vec3 leaf_a : source_color = vec3(0.11, 0.19, 0.05);
uniform vec3 leaf_b : source_color = vec3(0.21, 0.29, 0.08);
uniform vec3 needle_a : source_color = vec3(0.07, 0.16, 0.08);
uniform vec3 needle_b : source_color = vec3(0.14, 0.24, 0.1);
uniform vec3 autumn_a : source_color = vec3(0.78, 0.36, 0.05);
uniform vec3 autumn_b : source_color = vec3(0.62, 0.12, 0.04);
uniform vec3 autumn_c : source_color = vec3(0.85, 0.62, 0.1);
uniform vec3 bark : source_color = vec3(0.24, 0.19, 0.15);
uniform vec3 reed_color : source_color = vec3(0.24, 0.3, 0.1);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float winter : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float wind = 1.0;
uniform bool is_conifer = false;
uniform mat3 foliage_grade = mat3(1.0);   // the biome's colouring of greenery

varying vec4 vcol;
varying vec4 icust;
varying vec3 wnrm;
varying vec3 opos;

#include "res://addons/vista/shaders/wind.gdshaderinc"

void vertex() {
	vcol = COLOR;
	icust = INSTANCE_CUSTOM;
	opos = VERTEX;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float ph = icust.r * 6.2831;
	float sway = COLOR.b * wind * mix(0.6, 1.7, vista_gust(MODEL_MATRIX[3].xz, TIME));
	float big = sin(TIME * 0.9 + ph + wp.x * 0.05) * 0.5 + sin(TIME * 1.7 + ph * 2.0) * 0.25;
	VERTEX.x += big * sway * 0.08 * VERTEX.y * 0.15;
	VERTEX.z += big * sway * 0.05 * VERTEX.y * 0.15;
	if (COLOR.a > 0.5) {
		float flutter = sin(TIME * 6.0 + wp.x * 3.0 + wp.z * 2.0 + ph) * 0.03 * wind;
		VERTEX += NORMAL * flutter;
	}
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float leaf_mask(vec2 uv, float seed) {
	// a little spray of leaves on each card
	float m = 0.0;
	for (int i = 0; i < 5; i++) {
		float fi = float(i);
		vec2 c = vec2(fract(sin(fi * 12.7 + seed) * 437.5), fract(sin(fi * 7.3 + seed * 1.7) * 921.3)) * 0.6 + 0.2;
		vec2 d = uv - c;
		float a = fi * 1.3 + seed;
		d = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * d;
		d.x *= 1.9;
		m = max(m, 1.0 - smoothstep(0.17, 0.2, length(d)));
	}
	return m;
}

float needle_mask(vec2 uv, float seed) {
	// a fan of needles springing from the bottom of the card
	vec2 d = uv - vec2(0.5, 1.02);
	float ang = atan(d.x, -d.y);
	float r = length(d);
	float k = 11.0;
	float a = ang * k / 1.6 + seed;
	float line = 1.0 - smoothstep(0.08, 0.2, abs(fract(a) - 0.5) * (1.0 + r * 2.0));
	float len = 0.62 + fract(sin(floor(a) * 13.1 + seed) * 431.7) * 0.38;
	return line * step(r, len) * step(abs(ang), 1.25);
}

float frond_mask(vec2 uv) {
	// a palm frond: a midrib with leaflets slanting out to both sides
	float x = abs(uv.x - 0.5) * 2.0;
	float rib = 1.0 - smoothstep(0.03, 0.06, x);
	float a = fract(uv.y * 30.0 - x * 1.8);
	float leaflet = 1.0 - smoothstep(0.32, 0.5, abs(a - 0.5));
	float edge = 1.0 - smoothstep(0.85, 1.0, x + (1.0 - leaflet) * 0.15);
	return max(rib, leaflet * edge);
}

void fragment() {
	float rnd = icust.r;
	int variant = int(icust.b + 0.5);
	bool deciduous = icust.g > 0.5;
	bool foliage = vcol.r > 0.25;
	bool reed = vcol.r > 0.25 && vcol.r < 0.75;
	vec3 n = normalize(wnrm) * (FRONT_FACING ? 1.0 : -1.0);
	float ao = vcol.g;
	vec3 col;
	float rough = 0.85;
	if (foliage && !reed) {
		float nz = texture(noise_tex, opos.xz * 0.21 + opos.y * 0.13 + rnd).r;
		vec3 base = is_conifer ? mix(needle_a, needle_b, nz * 0.8 + rnd * 0.3) : mix(leaf_a, leaf_b, nz * 0.8 + rnd * 0.4);
		if (!is_conifer && variant == 1) {
			base = mix(base, vec3(0.3, 0.38, 0.1), 0.45); // birch: lighter, yellower green
		} else if (!is_conifer && variant == 2) {
			base *= vec3(0.9, 1.0, 0.95);
		} else if (is_conifer && variant == 1) {
			base = mix(base, vec3(0.16, 0.24, 0.1), 0.4); // pine: greyer green
		} else if (!is_conifer && variant == 3) {
			base = mix(base, vec3(0.3, 0.42, 0.1), 0.5) * (0.85 + vcol.g * 0.3); // palm
		}
		if (deciduous && autumn > 0.0) {
			// oaks turn russet, birches gold, maples red
			vec3 ac = variant == 1 ? autumn_c : (variant == 2 ? autumn_b : mix(autumn_a, vec3(0.45, 0.25, 0.08), rnd));
			ac = mix(ac, leaf_b, nz * 0.3);
			base = mix(base, ac, clamp(autumn * (0.6 + nz * 0.6), 0.0, 1.0));
		}
		col = base;
		if (vcol.a > 0.5) {
			float sd = floor(rnd * 50.0) + floor(opos.x * 3.0) + floor(opos.z * 5.0);
			float m = is_conifer ? needle_mask(UV, sd) : (variant == 3 ? frond_mask(UV) : leaf_mask(UV, sd));
			ALPHA = m;
			ALPHA_SCISSOR_THRESHOLD = 0.5;
		}
		if (deciduous && winter > 0.0) {
			// bare branches: leaves fall away
			float keep = step(winter, nz * 0.4);
			ALPHA = vcol.a > 0.5 ? ALPHA * keep : keep;
			ALPHA_SCISSOR_THRESHOLD = 0.5;
		}
		BACKLIGHT = col * 0.55;
		rough = 0.7;
		if (vcol.a < 0.5) {
			// the solid core of a canopy sits in shade
			col *= 0.55;
		}
	} else if (reed) {
		// which blade of the clump (its red, 0.3 to 0.7): each its own green, a few dead
		float blade = clamp((vcol.r - 0.3) / 0.4, 0.0, 1.0);
		float pick = fract(blade * 3.7 + rnd);
		col = mix(reed_color, reed_color * vec3(1.2, 1.0, 0.6), vcol.g);
		col *= mix(vec3(0.8, 0.94, 0.8), vec3(1.22, 1.12, 0.82), pick);
		vec3 straw = vec3(0.5, 0.42, 0.24);
		float dead = step(0.84, fract(blade * 7.3 + rnd * 3.1));
		// (dry at the tips, more of them as the year goes on)
		col = mix(col, straw, max(dead * 0.85, smoothstep(0.7, 1.0, vcol.g) * (0.25 + 0.5 * pick)));
		// streaks along the blade, and the shade in its fold
		float streak = texture(noise_tex, vec2(UV.x * 0.8 + blade * 5.0, UV.y * 0.05 + rnd)).r;
		col *= (0.74 + 0.5 * streak) * (0.78 + 0.3 * smoothstep(0.0, 0.4, abs(UV.x - 0.5)));
		col = mix(col, vec3(0.55, 0.45, 0.25) * (0.75 + 0.5 * streak), autumn * 0.8 + winter * 0.6);
		if (vcol.r > 0.71) {
			// a bulrush head: dark brown felt
			col = vec3(0.15, 0.085, 0.045) * (0.75 + 0.5 * streak);
		}
		BACKLIGHT = col * 0.4;
		rough = 0.95;
	} else {
		float st = texture(noise_tex, vec2(UV.x * 0.5, UV.y * 0.08)).r;
		float lc = texture(noise_tex, opos.xz * 0.7 + opos.y * 0.31).g;
		col = bark * (0.65 + st * 0.6);
		if (!is_conifer && variant == 1) {
			// birch: white bark with dark marks
			float mark = smoothstep(0.62, 0.7, texture(noise_tex, vec2(UV.x * 0.8, UV.y * 0.9)).g);
			float mark2 = smoothstep(0.55, 0.62, texture(noise_tex, vec2(UV.x * 2.3, UV.y * 0.35)).r);
			col = mix(vec3(0.52, 0.51, 0.47) * (0.8 + st * 0.25), vec3(0.08, 0.07, 0.06), max(mark, mark2 * 0.7));
			col = mix(col, bark, 1.0 - smoothstep(0.0, 0.9, opos.y));
		} else if (!is_conifer && variant == 3) {
			// palm: grey-brown trunk with rings
			float ring = smoothstep(0.75, 0.95, fract(opos.y * 2.6 + st * 0.2));
			col = vec3(0.42, 0.36, 0.28) * (0.75 + st * 0.35) * (1.0 - ring * 0.35);
		} else if (is_conifer && variant == 1) {
			// pine: orange bark higher up
			col = mix(col, vec3(0.55, 0.3, 0.16) * (0.7 + st * 0.5), smoothstep(4.0, 8.0, opos.y));
		}
		// dead wood left to the weather: the bark gone, the wood bleached silver-grey
		float worn = clamp(vcol.r * 5.0, 0.0, 1.0);
		if (worn > 0.0) {
			float grain = texture(noise_tex, vec2(UV.x * 1.7, UV.y * 0.05)).g;
			vec3 silver = vec3(0.46, 0.43, 0.38) * (0.62 + st * 0.35 + grain * 0.4);
			col = mix(bark * (0.65 + st * 0.6), silver, worn);
		}
		col = mix(col, vec3(0.2, 0.26, 0.1), smoothstep(0.6, 0.8, lc) * 0.45 * (1.0 - smoothstep(0.0, 2.0, opos.y)) * (1.0 - worn * 0.7));
		rough = 0.95;
	}
	float snow_f = snow * smoothstep(0.25, 0.7, n.y) * (foliage ? 1.0 : 0.8);
	col = mix(col, vec3(0.9, 0.93, 0.97), snow_f);
	col *= mix(1.0, 0.6, wetness * (1.0 - snow_f));
	ALBEDO = max(foliage_grade * col, vec3(0.0)) * mix(0.35, 1.0, ao);
	ROUGHNESS = mix(rough, 0.35, wetness);
	SPECULAR = 0.3;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}

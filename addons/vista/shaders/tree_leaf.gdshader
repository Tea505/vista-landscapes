shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Leaves and needles of Vista's trees: alpha-cut branch cards (VistaTreeBuilder) with a
// painted twig texture (VistaTreeTextures). Normals are baked round the crown for soft
// canopy shading; light passing through the leaves comes from BACKLIGHT.
// UV.x along a card doubles as "how far out on the twig" (inner cards are shadier).
// INSTANCE_CUSTOM: r = random per tree, g = the ground's slope under it (packed, see
// VistaScatter), b = variant, a = scale.

// (trilinear, not anisotropic: a leaf card is never seen at a grazing angle for long, and
// one that is dissolves; anisotropic reads cost up to sixteen times as much, in the depth
// pass and the colour pass, for every layer of leaves)
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D autumn_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform bool has_autumn = false;
uniform bool deciduous = false;
uniform float drop_v = 1.0;            // leaves above this texture row fall in winter
uniform float alpha_cut = 0.45;
uniform float sway = 1.0;
uniform float flutter = 0.03;
// bushes (since 2.32): a waxy sheen on the leaves, and fresher, lighter growth at the
// outside of the bush with deeper green within
uniform float gloss = 0.0;
uniform float fresh = 0.0;
uniform float shade_boost = 0.0;       // the inside and underside of the crown darker (in place of SDFGI's shut-out sky)
uniform float relief = 1.0;            // how deep the leaves' own shape reads close up (veins, curl, one leaf over another)
uniform vec3 translucency : source_color = vec3(0.45, 0.55, 0.2);
uniform float snow_hold = 1.0;         // how much snow the boughs carry
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float winter : hint_range(0.0, 1.0) = 0.0;
uniform float spring : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float wind = 0.8;
uniform mat3 grade = mat3(1.0);         // the biome's colouring of all foliage
uniform float emissive = 0.0;           // invented trees: the bright parts of the picture glow
uniform float glow_boost = 1.0;
uniform float night = 0.0;              // 0 day .. 1 night (glow shows most after dark)
uniform bool solid = false;             // mushroom caps and crystals: no leaf tricks
uniform float fade_start = 100000.0;   // dissolves into its billboard between these distances
uniform float fade_end = 100001.0;

varying vec3 tint;
varying float inner;
varying float patch;
varying float rnd;
varying vec3 v_n;
varying vec3 v_face;      // the way the card itself faces (zero: not known)
varying float crown;      // 0 in the heart of the crown .. 1 at its outside
#ifdef TRUNKS
// The shadow stand-ins: trunk, boughs and leaves in one surface, drawn into the shadows
// only. The trunk's corners are marked in the green of their colour: they are solid, and
// are not dropped in winter.
varying float trunk;
#endif

vec3 unpack_face(vec2 e) {
	e = e * 2.0 - 1.0;
	vec3 v = vec3(e.x, 1.0 - abs(e.x) - abs(e.y), e.y);
	float t = max(-v.y, 0.0);
	v.x += v.x >= 0.0 ? -t : t;
	v.z += v.z >= 0.0 ? -t : t;
	return normalize(v);
}

// No two trees of a kind are the same green: each is a little darker or lighter than its
// neighbours, a little yellower or bluer, and about one in ten is past its best.
vec3 instance_tint(float r) {
	float shade = (r - 0.5) * 0.3;
	float warm = (fract(r * 7.13) - 0.5) * 0.18;
	float tired = step(0.9, fract(r * 3.37)) * 0.12;
	return vec3(1.0 + shade + warm + tired, 1.0 + shade + tired * 0.4, 1.0 + shade * 0.5 - warm - tired * 0.5);
}

// The base of the trunk and the roots are bent onto the slope under the tree (fading
// out a few metres up), so nothing floats or sinks on hillsides.
vec2 slope_of(float g) {
	if (g < 1.5) {
		return vec2(0.0);
	}
	float v = floor(g - 2.0 + 0.5);
	float qx = floor(v / 32.0);
	float qz = v - qx * 32.0;
	return (vec2(qx, qz) - 15.5) / 15.5;
}

vec3 conform_to_slope(vec3 v, mat4 model, vec2 grad) {
	vec3 wv = (model * vec4(v, 1.0)).xyz;
	vec3 org = model[3].xyz;
	float k = 1.0 - smoothstep(0.4, 3.5, wv.y - org.y);
	float dy = dot(grad, wv.xz - org.xz) * k;
	return v + vec3(0.0, dy / max(length(model[1].xyz), 0.001), 0.0);
}

// Turns a colour round the grey axis by `a` radians (each mushroom or crystal its own hue).
vec3 turn_hue(vec3 c, float a) {
	vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

#include "res://addons/vista/shaders/wind.gdshaderinc"

void vertex() {
	rnd = INSTANCE_CUSTOM.r;
	tint = instance_tint(rnd);
	VERTEX = conform_to_slope(VERTEX, MODEL_MATRIX, slope_of(INSTANCE_CUSTOM.g));
	inner = UV.x;
	v_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	crown = COLOR.r;
	float sway_k = sway;
#ifdef TRUNKS
	trunk = COLOR.g;
	sway_k = mix(sway, 1.0, trunk);
#endif
	v_face = (UV2.x + UV2.y > 0.003) ? normalize((MODEL_MATRIX * vec4(unpack_face(UV2), 0.0)).xyz) : vec3(0.0);
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 wv = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	patch = fract(sin(dot(floor(wv * 0.8), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	float phase = origin.x * 0.13 + origin.z * 0.11;
	float h = max(VERTEX.y, 0.0);
	float s = sin(TIME * 1.2 + phase) * 0.6 + sin(TIME * 2.7 + phase * 1.7) * 0.25;
	// (a gust passing over the tree: it sways and flutters harder, then settles)
	float storm = (0.4 + wind * 0.75) * mix(0.55, 1.8, vista_gust(origin.xz, TIME));
	VERTEX.x += s * sway_k * storm * h * h * 0.0006;
	VERTEX.z += cos(TIME * (0.6 + wind * 0.5) + phase) * sway_k * storm * h * h * 0.0004;
	// loaded boughs hang lower toward their tips and hardly flutter
	float load = snow * snow_hold;
	VERTEX += NORMAL * sin(TIME * 4.0 + VERTEX.y * 3.0 + phase) * flutter * storm * UV.x * (1.0 - 0.8 * load);
	VERTEX.y -= load * 0.22 * UV.x * UV.x;
}

void fragment() {
	// Dissolve into the billboard far out (never in the sun's shadow pass, which is orthographic).
	bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
	float fade = 1.0 - smoothstep(fade_start, fade_end, length(VERTEX));
	if (!shadow_pass && fade < 0.999 && fade < fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))))) {
		discard;
	}
	// A card seen edge-on is a smear of its picture: those dissolve (the others around it
	// fill the gap), except in shadow passes.
	if (!shadow_pass && !solid && dot(v_face, v_face) > 0.5) {
		float edge_on = abs(dot(normalize(VIEW), normalize((VIEW_MATRIX * vec4(v_face, 0.0)).xyz)));
		if (edge_on < 0.2 && edge_on < 0.2 * fract(52.9829189 * fract(dot(FRAGCOORD.xy + 17.0, vec2(0.06711056, 0.00583715))))) {
			discard;
		}
	}
	vec4 t = texture(albedo_tex, UV);
	// Autumn comes to each tree in its own time, and patch by patch.
	if (has_autumn && autumn > 0.0) {
		float turn = clamp(autumn * 1.7 - rnd * 0.55 - patch * 0.25, 0.0, 1.0);
		vec4 a = texture(autumn_tex, UV);
		t = mix(t, a, turn);
	}
	// Winter: deciduous trees drop their leaves (late autumn, the first ones).
	bool wood = false;
#ifdef TRUNKS
	wood = trunk > 0.5;
#endif
	if (deciduous && UV.y < drop_v && !wood) {
		float bare = winter + autumn * 0.15;
		if (bare > 0.0 && patch * 0.85 + rnd * 0.15 < bare * 1.08) {
			discard;
		}
	}
	vec2 px = UV * vec2(textureSize(albedo_tex, 0));
	vec2 fw = fwidth(px);
	float lod = max(0.0, log2(max(max(fw.x, fw.y) * 0.7071, 1e-6)));
	// Lit mostly as part of the round crown, and partly as the card it is: clumps of leaves
	// catch the sun one by one.
	vec3 lit_n = v_n;
	if (!solid && dot(v_face, v_face) > 0.5) {
		lit_n = normalize(mix(v_n, v_face, 0.24));
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(lit_n, 0.0)).xyz);
	float leaf_shade = 1.0;
	float hgt = dot(t.rgb, vec3(0.3, 0.55, 0.15)) * 1.6 + t.a * 0.5;
	vec3 sx = dFdx(VERTEX);
	vec3 sy = dFdy(VERTEX);
	vec2 dh = vec2(dFdx(hgt), dFdy(hgt));
	if (!solid && relief > 0.0 && !shadow_pass) {
		// Close up, each leaf has a shape of its own: the picture's light and dark is read
		// as height (veins and midribs stand up, the gaps between leaves lie deep), and the
		// light is turned by its slope. Worked out from this pixel's neighbours on screen,
		// so it costs no further texture reads.
		float near_k = relief * (1.0 - smoothstep(12.0, 26.0, length(VERTEX)));
		if (near_k > 0.01) {
			vec3 gn = normalize(cross(sx, sy));
			vec3 r1 = cross(sy, gn);
			vec3 r2 = cross(gn, sx);
			float det = dot(sx, r1);
			vec3 grad = sign(det) * (dh.x * r1 + dh.y * r2);
			// (per metre of leaf: the same depth whatever the distance)
			vec3 turn = grad / max(abs(det), 1e-7) * 0.012;
			turn = turn / max(1.0, length(turn) / 1.2);
			NORMAL = normalize(NORMAL - turn * near_k);
			// the deep parts of a spray, between and under its leaves, get less light
			leaf_shade = mix(1.0, 0.72 + 0.5 * smoothstep(0.1, 0.55, hgt - 0.5), near_k * 0.6);
		}
	}
	if (solid) {
		// three colourings among the mushrooms and crystals of one stand
		t.rgb = max(turn_hue(t.rgb, (floor(rnd * 2.999) - 1.0) * 0.95), vec3(0.0));
	}
	vec3 col = max(grade * t.rgb, vec3(0.0)) * (solid ? vec3(1.0) : tint * (0.86 + 0.26 * patch));
	// Snow resting on the upper sides of the foliage.
	float snowy = snow * smoothstep(0.35, 0.8, v_n.y + (patch - 0.5) * 0.4);
	col = mix(col, vec3(0.9, 0.92, 0.95), snowy * 0.85 * min(snow_hold * 1.5, 1.0));
	if (!solid) {
		col = mix(col, col * vec3(1.08, 1.04, 0.86), smoothstep(0.7, 1.0, patch) * 0.6);
	}
	if (has_autumn && spring > 0.0 && !solid) {
		// Spring: the leaves are a fresher green, and two trees in three are in blossom,
		// white or pink, in clusters over the crown.
		col = mix(col, col * vec3(0.94, 1.1, 0.8), spring * 0.6);
		float bloom = spring * smoothstep(0.5, 0.72, patch) * step(fract(rnd * 7.31), 0.66);
		col = mix(col, mix(vec3(0.98, 0.95, 0.92), vec3(1.0, 0.7, 0.8), step(0.5, fract(rnd * 3.17))), bloom * 0.85);
	}
	// A full load: snow packs into the gaps between the needles (the blurred alpha is
	// the shape of the bough), so the sprays read as white pillows.
	float load = snow * snow_hold;
	float body = 0.0;
	if (load > 0.01) {
		body = smoothstep(0.16, 0.42, textureLod(albedo_tex, UV, 4.0).a);
		float lumps = 0.5 + 0.5 * sin(UV.x * 37.0 + patch * 6.0) * sin(UV.y * 29.0 - patch * 4.0);
		float keep = smoothstep(0.78, 1.0, lumps) * 0.5;
		float cover = load * body * (1.0 - keep) * smoothstep(-0.3, 0.4, v_n.y + 0.2);
		vec3 snow_col = vec3(0.93, 0.955, 1.0) * (0.9 + 0.1 * lumps);
		col = mix(col, snow_col, cover * 0.94);
	}
	if (fresh > 0.0 && !solid) {
		float tip = smoothstep(0.5, 1.0, crown) * (0.45 + 0.55 * patch);
		col = mix(col, col * vec3(1.22, 1.3, 0.72), fresh * tip * 0.85);
		col *= mix(1.0, 0.9, fresh * (1.0 - smoothstep(0.0, 0.6, crown)));
		// leaf by leaf, a little lighter or darker (from the picture's own light and dark)
		float lum = dot(t.rgb, vec3(0.3, 0.55, 0.15));
		col *= 1.0 + fresh * 0.35 * (lum - 0.22);
	}
	col *= mix(1.0, 0.7, wetness);
	col *= leaf_shade;
	// Deep in the crown little light arrives from anywhere.
	float open_air = solid ? 1.0 : smoothstep(0.1, 0.95, crown);
	col *= mix(0.56, 1.0, open_air);
	ALBEDO = col;
	ALPHA = max(t.a * (1.0 + lod * 0.22), body * load * 0.9);
#ifdef TRUNKS
	if (wood) {
		ALPHA = 1.0;
	}
#endif
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	// (a sheen in the sun only: the leaf's own light parts are the smoother)
	ROUGHNESS = mix(mix(0.8, 0.55, gloss * smoothstep(0.15, 0.5, dot(t.rgb, vec3(0.3, 0.55, 0.15)))), 0.45, wetness);
	SPECULAR = 0.3;
	BACKLIGHT = mix(translucency * t.rgb * 1.8, vec3(0.25, 0.28, 0.32), load * body);
	if (solid) {
		ROUGHNESS = 0.62;
		SPECULAR = 0.4;
		BACKLIGHT = vec3(0.0);
	}
	if (emissive > 0.0) {
		vec3 g = max(grade * t.rgb, vec3(0.0));
		float lum = dot(t.rgb, vec3(0.3, 0.5, 0.2));
		EMISSION = g * smoothstep(0.62, 0.85, lum) * emissive * glow_boost * (0.12 + 2.2 * night) * (1.0 - snowy);
	}
	AO = mix(0.72, 1.0, inner) * mix(0.55, 1.0, open_air);
	AO *= mix(1.0, mix(0.35, 0.85, open_air), shade_boost);
	// (and the leaves deep in the crown stand in the shade of the rest of it)
	ALBEDO *= mix(1.0, mix(0.55, 1.0, open_air), shade_boost);
	AO_LIGHT_AFFECT = 0.2;
}

shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Bark of Vista's trees: painted albedo + normal map (VistaTreeTextures), a per-tree
// tint, and the trunk base bent onto the slope under the tree (as in tree_leaf).
// INSTANCE_CUSTOM: r = random per tree, g = packed ground slope, b = variant, a = scale.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_depth = 1.3;
uniform float roughness = 0.95;
uniform float snow_hold = 1.0;
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float winter : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float wind = 0.8;
uniform mat3 grade = mat3(1.0);         // the biome's colouring of all bark
uniform float glow = 0.0;               // see-through pixels of the bark picture glow (embers, pustules)
uniform float glow_boost = 1.0;
uniform float night = 0.0;
uniform float fade_start = 100000.0;   // dissolves into its billboard between these distances
uniform float fade_end = 100001.0;

varying vec3 tint;
varying vec3 w_n;
varying vec3 w_p;
varying float base_h;

vec3 instance_tint(float r) {
	float shade = (r - 0.5) * 0.16;
	float warm = (fract(r * 7.13) - 0.5) * 0.1;
	return vec3(1.0 + shade + warm, 1.0 + shade, 1.0 + shade * 0.5 - warm);
}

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

#include "res://addons/vista/shaders/wind.gdshaderinc"

void vertex() {
	tint = instance_tint(INSTANCE_CUSTOM.r);
	VERTEX = conform_to_slope(VERTEX, MODEL_MATRIX, slope_of(INSTANCE_CUSTOM.g));
	w_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	w_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	base_h = VERTEX.y;
	// trunks lean a little with the crown in the wind
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = origin.x * 0.13 + origin.z * 0.11;
	float h = max(VERTEX.y, 0.0);
	float s = sin(TIME * 1.2 + phase) * 0.6 + sin(TIME * 2.7 + phase * 1.7) * 0.25;
	float storm = (0.4 + wind * 0.75) * mix(0.55, 1.8, vista_gust(origin.xz, TIME));
	VERTEX.x += s * storm * h * h * 0.0006;
	VERTEX.z += cos(TIME * (0.6 + wind * 0.5) + phase) * storm * h * h * 0.0004;
}

void fragment() {
	// Dissolve into the billboard far out (never in the sun's shadow pass, which is orthographic).
	bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
	float fade = 1.0 - smoothstep(fade_start, fade_end, length(VERTEX));
	if (!shadow_pass && fade < 0.999 && fade < fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))))) {
		discard;
	}
	vec4 bt = texture(albedo_tex, UV);
	vec3 col = max(grade * bt.rgb, vec3(0.0)) * tint;
	// damp moss creeping up the foot of the trunk
	float moss_n = fract(sin(dot(floor(w_p * 1.7), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	col = mix(col, col * vec3(0.7, 0.95, 0.55), (1.0 - smoothstep(0.0, 1.6, base_h)) * 0.35 * moss_n);
	// Snow along the top of every limb, and plastered on the windward side of the trunk.
	float load = snow * snow_hold;
	float snow_k = 0.0;
	if (snow > 0.01) {
		float n = fract(sin(dot(floor(w_p * 3.0), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		float top = smoothstep(0.05, 0.55, w_n.y + (n - 0.5) * 0.3);
		float lee = smoothstep(0.35, 0.9, dot(w_n, normalize(vec3(0.8, 0.0, 0.6))) + (n - 0.5) * 0.5) * 0.7 * load;
		snow_k = snow * clamp(max(top, lee), 0.0, 1.0);
		col = mix(col, vec3(0.93, 0.955, 1.0), snow_k * 0.95);
	}
	col *= mix(1.0, 0.62, wetness * (1.0 - snow_k));
	ALBEDO = col;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_depth * (1.0 - snow_k * 0.8);
	ROUGHNESS = mix(roughness, 0.4, wetness * (1.0 - snow_k));
	SPECULAR = 0.35;
	if (glow > 0.0) {
		EMISSION = bt.rgb * (1.0 - bt.a) * glow * glow_boost * (0.3 + 2.0 * night) * (1.0 - snow_k);
	}
}

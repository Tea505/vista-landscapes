shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Bridges. UV is in metres on each face. style: 0 timber, 1 stone.

uniform int style = 0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;

varying vec3 wnrm;
varying float ao;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec3 bump(vec3 n, vec3 pos, float hgt, float strength) {
	vec3 dpdx = dFdx(pos);
	vec3 dpdy = dFdy(pos);
	float dhx = dFdx(hgt) * strength;
	float dhy = dFdy(hgt) * strength;
	vec3 r1 = cross(dpdy, n);
	vec3 r2 = cross(n, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
	return normalize(abs(det) * n - grad);
}

void vertex() {
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	ao = COLOR.g;
}

void fragment() {
	vec2 uv = UV;
	vec3 col;
	float hgt;
	float rough;
	if (style == 0) {
		float plank = floor(uv.y / 0.28);
		float f = fract(uv.y / 0.28);
		float gap = smoothstep(0.0, 0.06, f) * (1.0 - smoothstep(0.94, 1.0, f));
		float rnd = hash(vec2(plank, floor(uv.x / 2.4 + hash(vec2(plank, 3.0)))));
		float grain = texture(noise_tex, vec2(uv.x * 0.08, uv.y * 1.7 + rnd)).r;
		col = mix(vec3(0.27, 0.21, 0.15), vec3(0.42, 0.35, 0.27), rnd * 0.6 + grain * 0.5);
		col = mix(col, vec3(0.43, 0.42, 0.38), smoothstep(0.55, 0.85, texture(noise_tex, uv * 0.2).g) * 0.5);
		col *= mix(0.3, 1.0, gap);
		hgt = gap * 0.7 + grain * 0.3;
		rough = 0.88;
	} else {
		float row = floor(uv.y / 0.42);
		vec2 g = vec2(uv.x / 0.85 + mod(row, 2.0) * 0.5, uv.y / 0.42);
		vec2 cell = floor(g);
		vec2 f = fract(g);
		float m = smoothstep(0.0, 0.05, f.x) * (1.0 - smoothstep(0.95, 1.0, f.x)) * smoothstep(0.0, 0.08, f.y) * (1.0 - smoothstep(0.92, 1.0, f.y));
		float rnd = hash(cell);
		float n3 = texture(noise_tex, uv * 1.3).b;
		col = mix(vec3(0.42, 0.4, 0.36), vec3(0.6, 0.57, 0.5), rnd) * (0.8 + n3 * 0.4);
		col = mix(vec3(0.25, 0.24, 0.22), col, m);
		float moss = smoothstep(0.6, 0.8, texture(noise_tex, uv * 0.15).r) * smoothstep(0.2, -0.4, wnrm.y + 0.0);
		col = mix(col, vec3(0.2, 0.25, 0.1), moss * 0.6);
		hgt = m * (0.6 + n3 * 0.4);
		rough = 0.9;
	}
	float sn = snow * smoothstep(0.5, 0.85, wnrm.y);
	col = mix(col, vec3(0.88, 0.9, 0.95), sn);
	col *= mix(1.0, 0.6, wetness * (1.0 - sn));
	ALBEDO = pow(col * mix(0.5, 1.0, ao), vec3(2.2));
	ROUGHNESS = mix(rough, 0.3, wetness);
	SPECULAR = 0.3;
	NORMAL = bump(NORMAL, VERTEX, hgt, 0.02);
}

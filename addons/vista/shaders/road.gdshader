shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Road surfaces. UV.x is metres across the road (0 = centre), UV.y metres along it.
// look: 0 asphalt, 1 cobblestone, 2 dirt track.

uniform int look = 0;
uniform float half_width = 3.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// bump from a height value using screen-space derivatives (no tangents needed)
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

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float hw = half_width;
	float edge = abs(u) / hw;
	float n1 = texture(noise_tex, vec2(u, v) * 0.11).r;
	float n2 = texture(noise_tex, vec2(u, v) * 0.6).g;
	float n3 = texture(noise_tex, vec2(u, v) * 3.1).b;
	vec3 col;
	float rough;
	float hgt = 0.0;
	float alpha = 1.0;
	float low = 0.0; // where water collects
	if (look == 0) {
		col = vec3(0.25, 0.25, 0.26) * (0.8 + n3 * 0.4) * (0.9 + n1 * 0.2);
		float track = 1.0 - smoothstep(0.0, 0.45, abs(abs(u) - hw * 0.45));
		col *= 1.0 - track * 0.14;
		float line_e = 1.0 - smoothstep(0.06, 0.09, abs(abs(u) - (hw - 0.3)));
		float dash = (1.0 - step(0.33, fract(v / 9.0))) * (1.0 - smoothstep(0.06, 0.09, abs(u)));
		float paint = max(line_e, dash) * smoothstep(0.15, 0.45, n2 + 0.2);
		col = mix(col, vec3(0.8, 0.8, 0.76), paint);
		col = mix(col, col * 0.72, smoothstep(0.66, 0.7, n1));
		rough = mix(0.86, 0.6, paint);
		hgt = n3 * 0.5;
		low = track * 0.6 + smoothstep(0.6, 0.75, n1);
	} else if (look == 1) {
		vec2 g = vec2(u, v) / vec2(0.2, 0.16);
		float row = floor(g.y);
		g.x += mod(row, 2.0) * 0.5;
		vec2 cell = floor(g);
		vec2 f = fract(g) - 0.5;
		float rnd = hash(cell);
		vec2 d = abs(f) - vec2(0.4, 0.38) * (0.9 + 0.1 * hash(cell + 7.0));
		float stone = 1.0 - smoothstep(-0.1, 0.06, max(d.x, d.y) + (n3 - 0.5) * 0.08);
		col = mix(vec3(0.24, 0.22, 0.2), vec3(0.38, 0.35, 0.31), rnd) * (0.8 + n3 * 0.35) * (0.85 + n1 * 0.3);
		col = mix(vec3(0.17, 0.15, 0.13), col, stone);
		// kerb stones along both edges
		float kerb = smoothstep(hw - 0.45, hw - 0.35, abs(u));
		col = mix(col, vec3(0.5, 0.49, 0.46) * (0.85 + n3 * 0.3), kerb);
		hgt = (stone * (1.0 - dot(f, f) * 2.2)) * (1.0 - kerb) + kerb * 0.6;
		rough = mix(0.95, 0.72, stone);
		low = (1.0 - stone) * 0.8;
	} else {
		col = mix(vec3(0.32, 0.24, 0.16), vec3(0.43, 0.34, 0.23), n1) * (0.84 + n3 * 0.32);
		float rut = 1.0 - smoothstep(0.0, 0.5, abs(abs(u) - hw * 0.42));
		col *= 1.0 - rut * 0.22;
		float crown = (1.0 - smoothstep(0.25, 0.65, abs(u))) * smoothstep(0.3, 0.6, n2);
		float verge = smoothstep(0.62, 0.9, edge + (n2 - 0.5) * 0.3);
		col = mix(col, vec3(0.19, 0.26, 0.09) * (0.8 + n3 * 0.4), max(crown * 0.9, verge * 0.8));
		alpha = 1.0 - smoothstep(0.85, 0.98, edge + (n2 - 0.5) * 0.35);
		rough = 0.95;
		hgt = n3 * 0.6 - rut * 0.6;
		low = rut;
	}
	// rain darkens the surface and fills the low spots
	float puddle = wetness * smoothstep(0.55, 0.85, low * 0.7 + n2 * 0.5);
	col *= mix(1.0, 0.55, wetness);
	rough = mix(rough, 0.15, wetness * 0.8);
	rough = mix(rough, 0.03, puddle);
	hgt *= (1.0 - puddle);
	// snow settles at the edges first; tyre tracks stay darker
	float sn = snow * clamp(0.35 + edge * 0.9 + (n1 - 0.5) * 0.5, 0.0, 1.0);
	col = mix(col, vec3(0.86, 0.89, 0.94), sn);
	rough = mix(rough, 0.6, sn);
	ALBEDO = pow(col, vec3(2.2));
	ROUGHNESS = rough;
	SPECULAR = 0.4;
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	NORMAL = bump(NORMAL, VERTEX, hgt, look == 1 ? 0.05 : 0.015);
}

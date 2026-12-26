shader_type spatial;
// Slowly churning lava: dark crust drifting over glowing melt.
render_mode cull_back;

uniform float glow = 6.0;

float n2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = fract(sin(dot(i, vec2(12.9898, 78.233))) * 43758.5453);
	float b = fract(sin(dot(i + vec2(1.0, 0.0), vec2(12.9898, 78.233))) * 43758.5453);
	float c = fract(sin(dot(i + vec2(0.0, 1.0), vec2(12.9898, 78.233))) * 43758.5453);
	float d = fract(sin(dot(i + vec2(1.0, 1.0), vec2(12.9898, 78.233))) * 43758.5453);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += n2(p) * a;
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz * 0.12;
	float t = TIME * 0.05;
	float q = fbm(p + vec2(t, -t * 0.7));
	float crust = smoothstep(0.42, 0.62, fbm(p * 1.7 + q * 2.0 - vec2(t * 0.6, t)));
	vec3 hot = mix(vec3(1.0, 0.25, 0.02), vec3(1.0, 0.75, 0.2), q);
	vec3 cool = vec3(0.06, 0.04, 0.035);
	float pulse = 0.85 + 0.15 * sin(TIME * 0.7 + q * 6.0);
	ALBEDO = mix(hot * 0.3, cool, crust);
	EMISSION = hot * (1.0 - crust) * glow * pulse;
	ROUGHNESS = mix(0.4, 0.95, crust);
}

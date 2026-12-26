shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// Birds, butterflies and fish. COLOR.b is how far along a wing or tail a vertex is.
// INSTANCE_CUSTOM: r = flap phase, g = colour choice.

uniform int kind = 0; // 0 bird, 1 butterfly, 2 fish
uniform float flap_speed = 6.0;

varying float hue;
varying float along;

void vertex() {
	float ph = INSTANCE_CUSTOM.r * 6.2831;
	hue = INSTANCE_CUSTOM.g;
	along = COLOR.b;
	if (kind == 0) {
		float f = sin(TIME * flap_speed + ph);
		VERTEX.y += f * COLOR.b * 0.22 * abs(VERTEX.x) / 0.55 * 2.0;
	} else if (kind == 1) {
		float f = sin(TIME * flap_speed * 3.0 + ph);
		float ang = f * 1.1 * COLOR.b;
		VERTEX.y += abs(VERTEX.x) * sin(ang) * 2.0;
		VERTEX.x *= cos(ang);
	} else {
		VERTEX.x += sin(TIME * flap_speed + ph + VERTEX.z * 12.0) * 0.03 * smoothstep(0.1, -0.25, VERTEX.z);
	}
}

void fragment() {
	vec3 col;
	if (kind == 0) {
		col = mix(vec3(0.85, 0.85, 0.82), vec3(0.18, 0.18, 0.2), step(0.85, along) * step(0.5, hue));
		col = mix(col, vec3(0.25, 0.22, 0.2), step(hue, 0.3));
	} else if (kind == 1) {
		vec3 a = hue < 0.33 ? vec3(0.95, 0.75, 0.15) : (hue < 0.66 ? vec3(0.95, 0.95, 0.9) : vec3(0.35, 0.45, 0.95));
		float spot = smoothstep(0.12, 0.08, length(vec2(abs(UV.x - 0.5) - 0.3, UV.y - 0.35)));
		col = mix(a, vec3(0.08), spot * 0.8 + smoothstep(0.42, 0.5, abs(UV.x - 0.5)) * 0.6);
	} else {
		col = vec3(0.28, 0.3, 0.28) * (0.8 + hue * 0.4);
	}
	ALBEDO = col;
	ROUGHNESS = kind == 2 ? 0.35 : 0.8;
	BACKLIGHT = kind == 1 ? col * 0.5 : vec3(0.0);
}

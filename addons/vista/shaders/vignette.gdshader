shader_type canvas_item;
// Darkened corners over the game's picture (the recipe's `vignette`).
uniform float strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 d = UV - vec2(0.5);
	float r = dot(d, d) * 2.0;
	COLOR = vec4(0.0, 0.0, 0.0, clamp(smoothstep(0.25, 1.05, r) * strength * 1.6, 0.0, 1.0));
}

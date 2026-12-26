shader_type spatial;
// Power-line cables: thin wires that stay a steady line at a distance instead of breaking into dashes.
render_mode cull_disabled;

uniform vec4 color : source_color = vec4(0.08, 0.08, 0.08, 1.0);
// grow the wire so it never gets thinner than about this many pixels' worth of angle
uniform float min_angle = 0.0009;
uniform float radius = 0.018;

void vertex() {
	vec3 vp = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = length(vp);
	float want = d * min_angle;
	VERTEX += NORMAL * max(0.0, want - radius);
}

void fragment() {
	ALBEDO = color.rgb;
	ROUGHNESS = 0.55;
	METALLIC = 0.3;
}

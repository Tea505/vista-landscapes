shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Far-away trees: a card that turns to face the camera and shows the picture of the tree
// taken from the nearest of several angles around it.

// (trilinear: a billboard always faces the camera, so anisotropic reads would buy nothing)
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float frames = 8.0;
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float spring : hint_range(0.0, 1.0) = 0.0;
uniform float winter : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform bool deciduous = true;
uniform vec3 autumn_tint = vec3(2.1, 1.1, 0.35);
// Within near_cut the trees themselves are drawn (VistaTreeLod): the card is folded away,
// and it dissolves in over near_band metres as the tree dissolves out.
uniform mat3 foliage_grade = mat3(1.0);   // the biome's colouring of greenery
uniform float near_cut = 0.0;
uniform float near_band = 18.0;

varying float frame;
varying vec3 wn;
varying float fade_in;
varying float in_shade;
// where the tree stands on the land, for the shade of far ridges (see far_shade)
uniform sampler2D heightmap : filter_linear_mipmap, repeat_disable;
uniform mat4 land_inv = mat4(1.0);
uniform float map_size = 512.0;
uniform float hm_res = 513.0;
uniform vec3 sun_dir_land = vec3(0.3, 0.8, 0.5);
uniform float far_shadow = 0.0;
uniform float far_shadow_from = 240.0;

#include "res://addons/vista/shaders/far_shade.gdshaderinc"

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - origin;
	to_cam.y = 0.0;
	vec3 f = normalize(to_cam + vec3(0.0001, 0.0, 0.0));
	vec3 r = normalize(cross(vec3(0.0, 1.0, 0.0), f));
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	mat3 b = mat3(MODEL_MATRIX[0].xyz / sx, MODEL_MATRIX[1].xyz / sy, MODEL_MATRIX[2].xyz / length(MODEL_MATRIX[2].xyz));
	vec3 lf = transpose(b) * f;
	float a = atan(lf.x, lf.z);
	frame = mod(round(a / (6.2831853 / frames)) + frames, frames);
	vec3 world = origin + r * VERTEX.x * sx + vec3(0.0, 1.0, 0.0) * VERTEX.y * sy;
	float cam_d = length(CAMERA_POSITION_WORLD.xz - origin.xz);
	fade_in = smoothstep(near_cut - near_band, near_cut, cam_d);
	in_shade = 0.0;
	if (far_shadow > 0.0) {
		vec3 lo = (land_inv * vec4(origin, 1.0)).xyz;
		// (not for trees past the map's edge: the height map does not reach them)
		if (max(abs(lo.x), abs(lo.z)) < map_size * 0.5) {
			in_shade = vista_far_shade(heightmap, lo + vec3(0.0, sy * 0.4, 0.0), sun_dir_land, map_size, hm_res, far_shadow_from, cam_d) * far_shadow;
		}
	}
	if (near_cut > 0.0 && cam_d < near_cut - near_band) {
		world = origin;
	}
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	wn = normalize(mix(f, vec3(0.0, 1.0, 0.0), 0.45));
	NORMAL = normalize(transpose(b) * wn);
	UV.x = (UV.x + frame) / frames;
}

void fragment() {
	if (near_cut > 0.0 && fade_in < 0.999 && fade_in < fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))))) {
		discard;
	}
	vec4 t = texture(atlas, UV);
	vec3 col = t.rgb;
	float green = smoothstep(0.0, 0.08, col.g - max(col.r, col.b) * 0.92);
	col = mix(col, max(foliage_grade * col, vec3(0.0)), green);
	if (deciduous) {
		float lum = dot(col, vec3(0.3, 0.55, 0.15));
		col = mix(col, vec3(lum) * autumn_tint, autumn * green * 0.85);
	}
	if (deciduous && spring > 0.0) {
		// (spring, from far off: fresher, and paler with blossom)
		col = mix(col, col * vec3(0.94, 1.1, 0.8), spring * 0.6 * green);
		col = mix(col, vec3(1.0, 0.9, 0.92), spring * green * 0.2);
	}
	float a = t.a;
	if (deciduous && winter > 0.0) {
		a *= mix(1.0, 1.0 - green, winter);
	}
	col = mix(col, vec3(0.88, 0.9, 0.95), snow * smoothstep(0.35, 0.7, 1.0 - fract(UV.y)) * 0.6);
	col *= mix(1.0, 0.65, wetness);
	ALBEDO = col * (1.0 - in_shade * 0.6);
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	BACKLIGHT = col * 0.3;
}

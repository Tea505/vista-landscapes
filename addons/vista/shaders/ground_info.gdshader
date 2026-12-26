shader_type canvas_item;
render_mode blend_disabled, unshaded;
// What the ground shader used to work out from the height map for every pixel, worked out
// once per height-map cell instead (VistaGroundInfo), whenever the land changes:
//   r, g: the drop across the cell along x and z (the height one cell before minus one
//         cell after), from which the ground's normal comes. Read back with linear
//         filtering this is exactly what the shader got from four height reads, because a
//         difference of linear reads is the linear read of the differences.
//   b, a: hollow_s and hollow_l, the lie of the land a few metres and twenty metres
//         round (see terrain.gdshader).

uniform sampler2D heightmap : filter_linear_mipmap, repeat_disable;
uniform float hm_res = 513.0;
uniform float map_size = 512.0;

void fragment() {
	ivec2 c = ivec2(FRAGCOORD.xy);
	int last = int(hm_res) - 1;
	float hl = texelFetch(heightmap, ivec2(max(c.x - 1, 0), c.y), 0).r;
	float hr = texelFetch(heightmap, ivec2(min(c.x + 1, last), c.y), 0).r;
	float hd = texelFetch(heightmap, ivec2(c.x, max(c.y - 1, 0)), 0).r;
	float hu = texelFetch(heightmap, ivec2(c.x, min(c.y + 1, last)), 0).r;
	float h0 = texelFetch(heightmap, c, 0).r;
	float e = map_size / (hm_res - 1.0);
	vec2 uv = (vec2(c) + 0.5) / hm_res;
	vec2 uvm = uv * hm_res / (hm_res - 1.0);
	float lod_s = max(log2(4.0 / e), 1.0);
	float lod_l = max(log2(20.0 / e), 2.0);
	float hs = clamp((textureLod(heightmap, uvm, lod_s).r - h0) / 1.5, -1.0, 1.0);
	float hlg = clamp((textureLod(heightmap, uvm, lod_l).r - h0) / 7.0, -1.0, 1.0);
	COLOR = vec4(hl - hr, hd - hu, hs, hlg);
}

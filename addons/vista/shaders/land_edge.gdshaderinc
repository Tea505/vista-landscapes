// The land past the map's edge. The map is a square, and nothing in it changes; this is
// what is drawn beyond it, made so that no line shows where the map stops:
//  - the ground carries on at the slope it had at the edge (a hillside rising to the edge
//    keeps rising for a while), on top of the mirror image of the land inside, which is
//    blurred more the further out it is, and from there it turns into open rolling country;
//  - the ground cover out there (grass, forest floor, rock...) is the mirror image of the
//    map's own, thinning out with a ragged limit into the map's average ground.
// VistaEdge (core/vista_edge.gd) works out the same things for the trees, bushes and rocks
// that stand out there: change one and change the other.
//
// Include after declaring: heightmap (with mipmaps), noise_tex, map_size, hm_res,
// water_level (far below the land where there is no lake or sea).

uniform float mean_height = 40.0;
uniform float outer_rise = 0.015;
uniform float outer_relief = 30.0;
// hills on the horizon: their height in metres (0: none). They rise from 450 m past the
// edge, beyond everything that is placed out there (VistaEdge.height leaves them out).
uniform float outer_hills = 0.0;
// how rough the map's ground is (metres it strays from a 16 m blur of itself)
uniform float outer_rough = 0.5;
// how far past the edge the map's own cover carries on, in metres (0: it stops at the edge)
uniform float edge_reach = 0.0;

// Rivers that leave the map carry on past the edge (up to four): where each one leaves and
// the way it runs (x, z, direction x, z), and its water (height there, slope outward, half
// the width of its bed, depth). Each winds on for a while and ends in a pool: over the
// last stretch it widens and its water lies level, and the pool's far end is round.
uniform int river_out_n = 0;
uniform vec4 river_out_a[4];
uniform vec4 river_out_b[4];
uniform float river_out_len = 120.0;

// The river past the edge nearest to a spot: x = metres from its middle line, y = the
// height of its water there, z = half the width of its bed there, w = which river.
// x is very large where there is none.
vec4 vista_river_out(vec2 xz) {
	vec4 best = vec4(1.0e6, 0.0, 1.0, 0.0);
	float t_end = river_out_len * 0.85;
	float t_flat = river_out_len * 0.62;
	for (int k = 0; k < river_out_n; k++) {
		vec2 rel = xz - river_out_a[k].xy;
		vec2 dir = river_out_a[k].zw;
		vec2 across = vec2(-dir.y, dir.x);
		float t = dot(rel, dir);
		float tc = clamp(t, 0.0, t_end);
		float bend = 7.0 * sin(tc / 30.0) * smoothstep(0.0, 30.0, tc);
		float d = (t >= 0.0 && t <= t_end) ? abs(dot(rel, across) - bend) : length(rel - dir * tc - across * bend);
		if (d < best.x) {
			best = vec4(d, river_out_b[k].x + river_out_b[k].y * min(tc, t_flat),
				river_out_b[k].z * (1.0 + 2.2 * smoothstep(t_flat, t_end, tc)), float(k));
		}
	}
	return best;
}

// The ground with a river's channel cut into it (and hollows under the river filled).
float vista_river_cut(float h, vec4 rv, float o) {
	float half_w = rv.z;
	float depth = river_out_b[int(rv.w + 0.5)].w;
	// a broad, gentle valley about the river first, so it does not run through a hill in
	// a cutting (it opens out over the first stretch past the edge)
	float vale = rv.y + 0.8 + max(rv.x - half_w - 0.22 * depth, 0.0) * 0.14;
	h = mix(h, min(h, vale), (1.0 - smoothstep(45.0, 120.0, rv.x)) * smoothstep(0.0, 50.0, o));
	float reach = half_w * 3.4 + 8.0;
	if (rv.x >= reach) {
		return h;
	}
	float bed = rv.y - depth * 0.82;
	float u = rv.x / half_w;
	float target = rv.x < half_w ? bed + depth * 0.75 * u * u : bed + depth * 0.75 + (rv.x - half_w) * 0.32;
	h -= max(h - target, 0.0) * (1.0 - smoothstep(reach * 0.7, reach, rv.x));
	float line = half_w + 0.22 * depth;
	h += max(min(target, rv.y + 0.4) - h, 0.0) * (1.0 - smoothstep(line + 2.0, line + 8.0, rv.x));
	return h;
}

vec2 vista_hm_uv(vec2 xz) {
	vec2 uv = (xz + map_size * 0.5) / map_size;
	return uv * (hm_res - 1.0) / hm_res + 0.5 / hm_res;
}

// How far a spot lies past the edge, in metres (0 anywhere on the map).
float vista_edge_out(vec2 xz) {
	return length(max(abs(xz) - vec2(map_size * 0.5), vec2(0.0)));
}

// The spot on the map whose ground cover a spot past the edge takes: its mirror image.
vec2 vista_edge_mirror(vec2 xz) {
	vec2 half_m = vec2(map_size * 0.5);
	vec2 pc = clamp(xz, -half_m, half_m);
	return clamp(2.0 * pc - xz, -half_m, half_m);
}

// How much of the map's cover is left `o` metres past the edge: all of it at the edge,
// none beyond the reach. The limit wanders in and out, so it is not a bigger square.
float vista_edge_keep(vec2 xz, float o) {
	if (edge_reach <= 0.0) {
		return 0.0;
	}
	float wob = sin(xz.x * 0.031 + 1.3) * sin(xz.y * 0.027 + 0.4) * 0.6 + sin((xz.x + xz.y) * 0.011 + 2.1) * 0.4;
	return 1.0 - smoothstep(0.25, 1.0, o / edge_reach + wob * 0.28);
}

// A blurred copy of the height map (its mipmap `level`), read smoothly: a cubic B-spline
// over its samples, as four taps. Read plainly, the big samples of a blurred copy show
// as facets on the land.
float vista_hm_smooth(vec2 uv, float level) {
	vec2 res = vec2(textureSize(heightmap, int(level)));
	vec2 st = uv * res - 0.5;
	vec2 i = floor(st);
	vec2 f = st - i;
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;
	vec2 w0 = (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0;
	vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
	vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
	vec2 w3 = f3 / 6.0;
	vec2 g0 = w0 + w1;
	vec2 g1 = w2 + w3;
	vec2 p0 = (i - 0.5 + w1 / g0) / res;
	vec2 p1 = (i + 1.5 + w3 / g1) / res;
	return g0.y * (g0.x * textureLod(heightmap, vec2(p0.x, p0.y), level).r + g1.x * textureLod(heightmap, vec2(p1.x, p0.y), level).r)
		+ g1.y * (g0.x * textureLod(heightmap, vec2(p0.x, p1.y), level).r + g1.x * textureLod(heightmap, vec2(p1.x, p1.y), level).r);
}

float vista_land_height(vec2 xz) {
	vec2 half_m = vec2(map_size * 0.5);
	float o = length(max(abs(xz) - half_m, vec2(0.0)));
	if (o <= 0.0) {
		return textureLod(heightmap, vista_hm_uv(xz), 0.0).r;
	}
	float e = map_size / (hm_res - 1.0);
	vec2 pc = clamp(xz, -half_m, half_m);
	vec2 dir = (xz - pc) / o;
	vec2 pm = clamp(pc - dir * o, -half_m, half_m);
	// the lie of the land without its detail: a copy of the height map blurred to 32 m
	float lod_l = floor(log2(32.0 / e) + 0.5);
	float back = e * exp2(lod_l) * 0.5;
	// small shapes: the mirror image, blurred to about half the distance from the edge
	float lod = min(0.5 * log2(1.0 + o * o / (4.0 * e * e)), lod_l);
	vec2 uvm = vista_hm_uv(pm);
	float detail = textureLod(heightmap, uvm, lod).r;
	float smooth_w = smoothstep(1.0, 2.5, lod);
	if (smooth_w > 0.0) {
		float l0 = floor(lod);
		float even = mix(vista_hm_smooth(uvm, l0), vista_hm_smooth(uvm, min(l0 + 1.0, lod_l)), lod - l0);
		detail = mix(detail, even, smooth_w);
	}
	// broad shape: as much as the land drops over this distance inside, it rises outside
	float s0 = vista_hm_smooth(vista_hm_uv(pc - dir * back), lod_l);
	float s1 = vista_hm_smooth(vista_hm_uv(clamp(pm - dir * back, -half_m, half_m)), lod_l);
	// (less and less of it further out, or a mountainside would climb for ever)
	float near_h = detail + 2.0 * (s0 - s1) * exp(-o / 90.0);
	// (the noise is read from blurred copies of its picture, a few metres to the sample:
	// its finest grain would put a jitter on every vertex of the land out there)
	float n = textureLod(noise_tex, xz / 900.0, 3.0).r * 0.7 + textureLod(noise_tex, xz / 260.0, 4.0).g * 0.3;
	float far_h = mean_height + (n - 0.45) * outer_relief * 2.0;
	// the blur takes the land's roughness away with distance: put as much back
	float bump = (textureLod(noise_tex, xz / 150.0, 5.0).b - 0.5) * 3.0
		+ (textureLod(noise_tex, xz / 47.0, 6.0).a - 0.5) * 1.3 * (1.0 - smoothstep(120.0, 220.0, o));
	// (rough land gets ridges of its own out there: creased, not rolling)
	bump += (0.5 - abs(2.0 * textureLod(noise_tex, xz / 110.0 + 0.31, 5.0).r - 1.0)) * 4.0 * smoothstep(1.0, 4.0, outer_rough);
	float h = mix(near_h, far_h, smoothstep(0.0, 350.0, o)) + o * outer_rise + bump * outer_rough * smoothstep(8.0, 70.0, o);
	if (outer_hills > 0.0 && o > 450.0) {
		float hn = textureLod(noise_tex, xz / 1700.0 + 0.17, 3.0).g * 0.8
			+ (0.5 - abs(2.0 * textureLod(noise_tex, xz / 640.0 + 0.53, 4.0).r - 1.0)) * 0.5;
		h += outer_hills * smoothstep(450.0, 1150.0, o) * max(0.06 + hn * 1.25, 0.0);
	}
	if (river_out_n > 0) {
		h = vista_river_cut(h, vista_river_out(xz), o);
	}
	// where the map's edge lies under water, the sea goes on: nothing out there stands
	// higher than the sea bed at the edge (or the mirror image of the coast would close it
	// in). The edge is read a little to one side or the other, more so further out, so the
	// coast that leaves the map wanders instead of running straight out.
	float stray = (sin(xz.x * 0.013 + 0.7) * sin(xz.y * 0.017 + 1.9) + 0.5 * sin((xz.x - xz.y) * 0.031)) * o * 0.6;
	vec2 at = clamp(pc - dir * back + vec2(-dir.y, dir.x) * stray, -half_m, half_m);
	float bed = vista_hm_smooth(vista_hm_uv(at), lod_l);
	return mix(h, min(h, bed), smoothstep(0.0, 2.0, water_level - bed));
}

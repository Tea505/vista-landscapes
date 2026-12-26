shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// GPU grass and small plants: fixed lattices of clumps that follow the camera. Where
// each one grows, how tall and what colour comes from the landscape textures, so it
// updates live while you sculpt and paint.
//
// Grass (layer 0), the VistaPlants clumps: UV = (across the blade, height along it);
// COLOR.r = the blade's brightness / 1.25, COLOR.g = dead, COLOR.b = random hue.
// Naturalistic blades: rounded normals, a dark self-shadowed base, the landscape's tip
// colour varied by patch, sun-bleached and dry tips, a few dead blades, translucency,
// and two-scale wind (rolling gusts plus per-blade flutter).
//
// Small plants (layer > 0): ferns, flowers, mushrooms, berries, stones... VistaPlants
// meshes with COLOR = sRGB colour, UV.x = 1 on parts tinted per plant (petals, caps,
// stones), UV.y = height on the plant (for wind). Each layer is its own lattice; the
// instance uniforms say how thick it grows on each kind of ground.

uniform sampler2D heightmap : filter_linear_mipmap, repeat_disable;
uniform sampler2D edges : filter_linear, repeat_disable;
uniform sampler2D splat0 : filter_linear, repeat_disable;
uniform sampler2D splat1 : filter_linear, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
// Streaks, veins and blemishes of real blades (five strips side by side), read close up.
uniform sampler2D blade_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float leaf_relief = 1.0;
// trampled grass (r) and dug ground (g), covering the whole map
uniform sampler2D trample : hint_default_black, filter_linear, repeat_disable;
uniform mat4 land_inv = mat4(1.0);
uniform mat4 land_mat = mat4(1.0);
uniform float map_size = 512.0;
uniform float hm_res = 513.0;
uniform float spacing = 0.6;
uniform float radius = 45.0;
uniform float density = 1.0;
uniform float plant_density = 1.0;
uniform float grass_height = 0.6;
uniform float water_level = -100000.0;
uniform vec3 base_color : source_color = vec3(0.1, 0.16, 0.04);
uniform vec3 tip_color : source_color = vec3(0.30, 0.42, 0.11);
uniform vec3 dry_color : source_color = vec3(0.60, 0.53, 0.33);
uniform vec3 dead_color : source_color = vec3(0.47, 0.41, 0.27);
uniform vec3 autumn_color : source_color = vec3(0.47, 0.43, 0.17);
uniform float autumn : hint_range(0.0, 1.0) = 0.0;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float wind = 1.0;
uniform float flowers = 1.0;
uniform float spring : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_shadow = 0.6;
uniform float cloud_cover = 0.2;
uniform vec2 cloud_offset = vec2(0.0);
uniform vec3 grass_tint : source_color = vec3(1.0);
// the biome's colouring of all greenery (a colour matrix; identity = as painted)
uniform sampler2D hole_map : hint_default_black, filter_linear, repeat_disable;
uniform float holes_on = 0.0;
uniform mat3 foliage_grade = mat3(1.0);
// grass tips that glow after dark (invented biomes), and how dark it is
uniform float grass_glow = 0.0;
uniform vec3 glow_color : source_color = vec3(0.3, 1.0, 0.85);
uniform float glow_boost = 1.0;
uniform float night = 0.0;
// Since 2.15 (VistaGrassField): each clump is worked out once on the CPU, and comes with
// its spot and ground height (the instance's origin), the slope of the ground under it
// (INSTANCE_CUSTOM.xy) and, for grass, (lush, dry) and (patch, patch2) packed two to a
// number (z, w); for plants, z = 1 for one floating on water. Clumps that grow nothing
// are not there at all. The rings round the camera are still decided here, clump by
// clump: a patch draws only its clumps whose lattice point lies in `ring_band` (the
// distance, along x or z, from `ring_center`). Off: the lattice that follows the camera
// (baked scenes).
uniform bool baked = false;
uniform vec2 ring_center = vec2(0.0);

// 0: grass. Above: a small-plant layer (see VistaPlants.LAYERS).
instance uniform float layer = 0.0;
// the plant layer's own lattice, and how far (share of `radius`) it is drawn.
// For grass (layer 0), layer_reach is the ring's step instead: 1 for the rings near the
// camera, 2 and 4 for the outer rings, whose lattice is that many times coarser and whose
// clumps are that many times wider (far grass is fewer, broader tufts).
instance uniform float layer_spacing = 2.0;
instance uniform float layer_reach = 1.0;
// plants per m² on each kind of ground: splat0 (grass, forest floor, rock, dirt),
// splat1 (sand, gravel, snow, dry soil), and (forest, wet shore, open water, unused)
instance uniform vec4 layer_w0 = vec4(0.0);
instance uniform vec4 layer_w1 = vec4(0.0);
instance uniform vec4 layer_wk = vec4(0.0);
instance uniform float layer_sway = 0.5;
// two tints for the tinted parts; a: 1 = blend between them (stones), 0 = pick one
instance uniform vec4 layer_tint_a = vec4(1.0, 1.0, 1.0, 0.0);
// a: 1 = a flowering plant (gone in autumn and winter)
instance uniform vec4 layer_tint_b = vec4(1.0, 1.0, 1.0, 0.0);
// (baked) the ring this patch's MultiMesh draws: lattice points further than x and up
// to y from ring_center, along x or z
instance uniform vec2 ring_band = vec2(-1.0, 1.0e9);

varying float v_plant;
varying float v_t;
varying float v_across;
varying float v_shade;
varying float v_dead;
varying float v_dry;
varying float v_hue;
varying float v_far;
varying float v_soft;
varying float v_gust;
varying vec3 v_tint;
varying vec3 v_up;
varying vec3 v_col;
varying float v_thin;
varying float v_petal;
varying float v_glow;
varying vec2 gpos;
// (which of a kind's variants this part draws: x of y. 0 of 1: every plant)
instance uniform vec2 layer_variant = vec2(0.0, 1.0);
#ifdef PLANT_PHOTO
// Scanned plants: leaf cards cut out of photographs (see VistaPlantScans). UV2 is the
// place on the photograph, COLOR.a which photograph.
// With PHOTO_SOLID as well: scanned stones, sticks and bark, which are whole
// shapes and not cut-outs.
uniform sampler2DArray plant_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// the normal maps that came with the photographs (red and green): the veins of a leaf,
// the grain of bark and stone, seen close by
uniform sampler2DArray plant_nrm : filter_linear_mipmap, repeat_disable;
uniform float photo_relief = 1.0;
// (carried in v_tint, which only grass uses otherwise: the shader is at its limit of varyings)
#endif

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec2 hm_uv(vec2 xz) {
	return (xz + map_size * 0.5) / map_size * (hm_res - 1.0) / hm_res + 0.5 / hm_res;
}

#include "res://addons/vista/shaders/land_edge.gdshaderinc"

#include "res://addons/vista/shaders/wind.gdshaderinc"

const float SWAY_PACE = 0.95;
const float SWAY_REACH = 0.57;   // (0.95 until 2.37: the sway is four tenths smaller)

void vertex() {
	bool plant = layer > 0.5;
	v_plant = plant ? 1.0 : 0.0;
	v_shade = 1.0; v_dead = 0.0; v_dry = 0.0; v_hue = 0.5; v_tint = vec3(0.0);
	v_col = vec3(0.0); v_thin = 1.0; v_petal = 0.0;
	vec3 inst_w = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 inst = (land_inv * vec4(inst_w, 1.0)).xyz;
	float ring = plant ? 1.0 : layer_reach;
	float sp = plant ? layer_spacing : spacing * ring;
	vec2 cell = floor(inst.xz / sp + 0.5);
	// (baked) a clump of this patch outside the ring it draws: nothing more to work out
	bool skip = false;
	if (baked) {
		vec2 lp = cell * sp - ring_center;
		float rm = max(abs(lp.x), abs(lp.y));
		skip = rm <= ring_band.x || rm > ring_band.y;
	}
	if (skip) {
		VERTEX = vec3(0.0);
		NORMAL = vec3(0.0, 1.0, 0.0);
		gpos = inst.xz;
		v_far = 0.0; v_soft = 0.0; v_t = 0.0; v_across = 0.0; v_gust = 0.0; v_glow = 0.0;
		v_up = vec3(0.0, 1.0, 0.0);
	} else {
	// (not indented further: everything from here to the end of vertex() is this branch)
	vec2 salt = vec2(layer * 13.7, layer * 5.3) + (ring > 1.5 ? vec2(ring * 7.1, ring * 2.9) : vec2(0.0));
	float h1 = hash(cell + salt);
	float h2 = hash(cell + 17.3 + salt);
	float h3 = hash(cell + 41.7 + salt);
	float h4 = hash(cell + 3.1 + salt);
	vec2 pos = baked ? inst.xz : cell * sp + (vec2(h1, h2) - 0.5) * sp * 0.95;
	float out_d = vista_edge_out(pos);
	bool inside = out_d <= 0.0;
	vec3 cam = (land_inv * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	float d = length(pos - cam.xz);
	float reach = plant ? radius * layer_reach : radius;
	float fade = 1.0 - smoothstep(reach * (plant ? 0.75 : 0.55), reach, d);
	float ground_c;
	vec2 tr;
	float lush = 0.0;
	float dry_w = 0.0;
	float scale;
	bool on_water = false;
	vec2 slope = vec2(0.0);
	vec2 patches = vec2(0.5);
	if (baked) {
		// worked out once, on the CPU (VistaGrassField.patch)
		ground_c = inst.y;
		slope = INSTANCE_CUSTOM.xy;
		tr = inside ? textureLod(trample, (pos + map_size * 0.5) / map_size, 0.0).rg : vec2(0.0);
		float in_ring = 1.0;
		if (plant) {
			on_water = INSTANCE_CUSTOM.z > 0.5;
			float keep = mix(1.0, flowers, layer_tint_b.a);
			if (layer_sway > 0.05) {
				keep *= step(snow, 0.45);
			}
			scale = (0.75 + h4 * 0.55) * keep * fade * (1.0 - smoothstep(0.2, 0.6, tr.g)) * in_ring;
		} else {
			lush = floor(INSTANCE_CUSTOM.z / 256.0) / 255.0;
			dry_w = mod(INSTANCE_CUSTOM.z, 256.0) / 255.0;
			patches = vec2(floor(INSTANCE_CUSTOM.w / 256.0), mod(INSTANCE_CUSTOM.w, 256.0)) / 255.0;
			scale = grass_height / 0.6 * (0.7 + h4 * 0.6) * mix(0.75, 1.15, lush) * step(snow, 0.45) * fade;
			scale *= (1.0 - smoothstep(0.2, 0.6, tr.g)) * in_ring;
		}
	} else {
		// past the map's edge the cover is the mirror image of the map's, thinning out
		float kept = inside ? 1.0 : vista_edge_keep(pos, out_d);
		vec2 spot = inside ? pos : vista_edge_mirror(pos);
		vec2 uv = hm_uv(spot);
		vec4 ed = textureLod(edges, uv, 0.0);
		vec4 s0 = textureLod(splat0, uv, 0.0);
		vec4 s1 = textureLod(splat1, uv, 0.0);
		// (the ground at the clump's middle: only plants, and anything past the map's edge,
		// need it, so grass inside the map does not read it)
		ground_c = (plant || !inside) ? vista_land_height(pos) : 0.0;
		tr = inside ? textureLod(trample, (pos + map_size * 0.5) / map_size, 0.0).rg : vec2(0.0);
		if (!inside) {
			// (the wet banks and paths of the map are not followed out, nor does anything
			// grow where the land out there dips under the water)
			ed.rg *= 1.0 - smoothstep(0.0, 16.0, out_d);
			kept *= step(water_level + 0.15, ground_c);
			if (river_out_n > 0) {
				// (nor in a river that carries on past the edge)
				vec4 rv = vista_river_out(pos);
				int rk = int(rv.w + 0.5);
				float line = rv.z + 0.22 * river_out_b[rk].w;
				kept *= smoothstep(line + 0.3, line + 2.5, rv.x);
			}
		}
		lush = s0.r;
		dry_w = s1.a;
		if (plant) {
			float dens = dot(s0, layer_w0) + dot(s1, layer_w1) + layer_wk.x * clamp(ed.b / 0.35, 0.0, 1.0) + layer_wk.y * ed.r;
			dens *= (1.0 - ed.g) * step(water_level + 0.12, ground_c);
			// nothing roots on a river bed or a pond floor (wetness is full only under water)
			dens *= 1.0 - smoothstep(0.84, 0.96, ed.r);
			if (layer_wk.z > 0.0) {
				// floating leaves: in still shallow water
				float depth = water_level - ground_c;
				if (depth > 0.25 && depth < 1.6) {
					dens += layer_wk.z * smoothstep(0.25, 0.5, depth);
					on_water = true;
				}
			}
			// nothing but stones on steep slopes
			float e = map_size / (hm_res - 1.0);
			vec2 grad = vec2(textureLod(heightmap, hm_uv(spot + vec2(e, 0.0)), 0.0).r - textureLod(heightmap, hm_uv(spot - vec2(e, 0.0)), 0.0).r,
				textureLod(heightmap, hm_uv(spot + vec2(0.0, e)), 0.0).r - textureLod(heightmap, hm_uv(spot - vec2(0.0, e)), 0.0).r) / (2.0 * e);
			dens *= 1.0 - smoothstep(layer_sway > 0.05 ? 0.55 : 1.0, layer_sway > 0.05 ? 0.85 : 1.6, length(grad));
			float keep = h3 < dens * sp * sp * plant_density * kept ? 1.0 : 0.0;
			keep *= mix(1.0, flowers, layer_tint_b.a);
			if (layer_sway > 0.05) {
				keep *= step(snow, 0.45);
			}
			scale = (0.75 + h4 * 0.55) * keep * fade * (1.0 - smoothstep(0.2, 0.6, tr.g));
			if (layer_variant.y > 1.5) {
				// one of several meshes stands at each spot
				scale *= step(abs(floor(fract(h4 * 37.7 + 0.31) * layer_variant.y) - layer_variant.x), 0.5);
			}
		} else {
			float cover = ed.a * density;
			float keep = h3 < cover * kept ? 1.0 : 0.0;
			keep *= step(snow, 0.45);
			scale = grass_height / 0.6 * (0.7 + h4 * 0.6) * mix(0.75, 1.15, lush) * keep * fade;
			scale *= 1.0 - smoothstep(0.2, 0.6, tr.g);
		}
		if (holes_on > 0.5 && inside && textureLod(hole_map, (pos + map_size * 0.5) / map_size, 0.0).r > 0.2) {
			scale = 0.0;
		}
	}
	if (scale < 0.002) {
		// Nothing grows at this point of the ring (most points, for most plants): every
		// corner of the mesh goes to one spot, so no triangle is drawn, and the rest of
		// the work (the ground under each corner, wind, colour) is skipped.
		VERTEX = vec3(0.0);
		NORMAL = vec3(0.0, 1.0, 0.0);
		gpos = pos;
		v_far = 0.0; v_soft = 0.0; v_t = 0.0; v_across = 0.0; v_gust = 0.0; v_glow = 0.0;
		v_up = vec3(0.0, 1.0, 0.0);
	} else {
	// (not indented further: everything from here to the end of vertex() is this branch)
	float flat_f = plant ? 0.0 : tr.r;

	float ang = hash(cell + 9.2 + salt) * 6.2831;
	mat2 rot = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang)));
	vec3 v = VERTEX;
	v.xz = rot * v.xz;
	float t = UV.y;
	v.y *= scale * (1.0 - flat_f * 0.65);
	v.xz *= plant ? scale : mix(0.7, 1.0, clamp(scale, 0.0, 1.0)) * ring;
	vec3 p = vec3(pos.x + v.x, 0.0, pos.y + v.z);
	float ground = on_water ? water_level + 0.02 : (baked ? ground_c + dot(slope, p.xz - pos) : vista_land_height(p.xz));
	p.y = ground + v.y;

	// trampled grass leans over
	vec2 lean_dir = vec2(cos(ang * 1.7), sin(ang * 1.7));
	p.xz += lean_dir * t * flat_f * scale * 0.6;
	// wind: rolling gusts and a quick flutter
	// (SWAY_PACE and SWAY_REACH: a twentieth slower and a twentieth smaller than it first
	// was; the grass was busier than the air it stands in)
	vec2 wdir = normalize(vec2(1.0, 0.35));
	float wt = TIME * SWAY_PACE;
	float gust = textureLod(noise_tex, p.xz * 0.012 - wdir * wt * 0.05, 0.0).r;
	float gust2 = textureLod(noise_tex, p.xz * 0.05 - wdir * wt * 0.115, 0.0).g;
	v_gust = gust;
	float ph = wt * (plant ? 2.4 : 4.2) + p.x * 2.3 + p.z * 1.7 + h1 * 6.2831;
	vec2 off;
	if (plant) {
		off = (wdir * (gust * 1.6 - 0.6) * 0.22 * (0.4 + wind) + vec2(sin(ph), cos(ph * 1.2)) * 0.03 * (0.4 + wind * 1.5)) * layer_sway;
	} else {
		float sway = (gust * 1.6 + gust2 * 0.5 - 0.9) * 0.32 * (0.3 + wind * 0.9) + max(wind - 1.0, 0.0) * 0.12;
		// the gusts that cross the whole land (the trees bend to the same ones)
		sway += (vista_gust((land_mat * vec4(p, 1.0)).xz, TIME) - 0.35) * 0.3 * wind;
		off = wdir * sway + vec2(sin(ph), cos(ph * 1.3)) * 0.035;
		off *= min(scale, 1.3);
	}
	off *= SWAY_REACH;
	float k = t * t;
	p.xz += off * k;
	p.y -= length(off) * k * 0.45;
	p.y -= snow * 0.18 * (1.0 - t * 0.5) * (1.0 - v_plant);
	VERTEX = p - inst;
	gpos = p.xz;

	float cam_d = length(p.xz - cam.xz);
	v_far = smoothstep(12.0, 55.0, cam_d);
	v_soft = smoothstep(18.0, 45.0, cam_d) * 0.75 + smoothstep(45.0, 70.0, cam_d) * 0.25;
	v_t = t;
	v_across = UV.x;
	vec3 n = NORMAL;
	if (dot(n, n) < 1e-6) {
		n = vec3(0.0, 1.0, 0.0);
	}
	n = normalize(n);
	n.xz = rot * n.xz;
	if (plant) {
		// coloured geometry: the part's own colour, tinted parts per plant
		vec3 c = COLOR.rgb;
		float petal = 0.0;
		if (layer_tint_a.a > 0.5) {
			// stones: the mesh carries (height shade, a random per stone), the layer its two greys
			float th = fract(hash(cell + 61.0 + salt) * 0.5 + COLOR.g);
			c = mix(layer_tint_a.rgb, layer_tint_b.rgb, th) * (0.6 + 0.45 * COLOR.r);
			petal = 1.0;
		} else if (UV.x > 0.5) {
			float th = hash(cell + 61.0 + salt);
			vec3 tint = th < 0.5 ? layer_tint_a.rgb : layer_tint_b.rgb;
			c *= tint;
			petal = 1.0;
		}
		// mesh parts marked 2 glow, 3 glow faintly (crystals)
		v_glow = UV.x > 2.5 ? 0.35 : (UV.x > 1.5 ? 1.0 : 0.0);
		if (UV.x < 0.5) {
			c = max(foliage_grade * c, vec3(0.0));
		}
		v_col = pow(max(c, vec3(0.0)), vec3(1.6));
		v_col = mix(vec3(dot(v_col, vec3(0.3, 0.55, 0.15))), v_col, UV.x > 0.5 ? 1.0 : 0.88) * (UV.x > 0.5 ? 1.0 : 0.85);
		v_thin = step(0.05, layer_sway);
		petal *= v_thin;
		v_col *= mix(1.0, 0.55, petal);
		// autumn browns the leaves a little
		v_col = mix(v_col, v_col * vec3(1.25, 0.9, 0.55), autumn * 0.5 * (1.0 - petal) * v_thin);
#ifdef PLANT_PHOTO
		// (the photograph carries the colour: only a plant-to-plant difference in tone,
		// and autumn's turn, are laid over it)
		float ph = hash(cell + 77.0 + layer);
#ifdef PHOTO_SOLID
		if (layer_tint_a.a > 0.5) {
			// a stone takes the layer's greys; the photograph (brought to a middle grey,
			// 0.18, on average) gives it its light and dark and a little of its own colour
			v_col = pow(mix(layer_tint_a.rgb, layer_tint_b.rgb, fract(ph * 5.3)), vec3(1.6)) * (0.7 / 0.18);
		} else {
			v_col = vec3(0.7 + 0.3 * ph);
		}
#else
		v_col = vec3(0.78 + 0.26 * ph) * mix(vec3(1.0), vec3(1.0, 1.04, 0.9), fract(ph * 7.7));
		v_col = mix(v_col, v_col * vec3(1.3, 0.95, 0.6), autumn * 0.6);
#endif
		v_glow = 0.0;
		v_petal = 0.0;
		v_tint = vec3(UV2, floor(COLOR.a * 8.0));
#endif
		v_petal = petal;
		v_up = n;
		if (v_thin > 0.5) {
			v_up = normalize(n * sign(n.y + 0.001) + vec3(0.0, 0.7, 0.0));
		}
	} else {
		v_glow = 0.0;
		v_shade = clamp(COLOR.r * 1.25, 0.6, 1.2);
		v_dead = step(0.5, COLOR.g);
		v_hue = COLOR.b;
		v_dry = clamp(hash(cell + 23.9) * 0.45 - 0.1 + dry_w * 1.3 + autumn * 0.45, 0.0, 1.0);
		vec3 tip = mix(tip_color, autumn_color, autumn * 0.7);
		float patch = baked ? patches.x : textureLod(noise_tex, pos * 0.012, 0.0).r;
		float patch2 = baked ? patches.y : textureLod(noise_tex, pos * 0.05 + 3.1, 0.0).g;
		tip *= 0.78 + 0.45 * patch;
		tip = mix(tip, tip * vec3(0.8, 1.0, 1.15), smoothstep(0.55, 0.85, patch2) * 0.5);
		v_tint = tip * mix(1.08, 0.92, lush);
		// thin blades are lit mostly like the ground they cover
		v_up = normalize(mix(n, vec3(0.0, 1.0, 0.0), mix(0.55, 0.85, v_far)));
		if (v_up.y < 0.2) {
			v_up = normalize(v_up + vec3(0.0, 0.4, 0.0));
		}
	}
	NORMAL = v_up;
	}
	}
}

void fragment() {
	vec3 col;
#ifdef PLANT_PHOTO
	vec4 ptex = texture(plant_tex, v_tint);
#ifndef PHOTO_SOLID
	if (ptex.a < 0.4) {
		discard;
	}
#endif
#endif
	if (v_plant > 0.5) {
#ifdef PLANT_PHOTO
		col = mix(ptex.rgb * v_col, vec3(0.9, 0.92, 0.95), snow * smoothstep(0.4, 0.9, v_up.y) * 0.8);
#else
		col = mix(v_col, vec3(0.9, 0.92, 0.95), snow * smoothstep(0.4, 0.9, v_up.y) * 0.8);
#endif
		ROUGHNESS = mix(0.9, 0.65, v_thin);
		AO = mix(mix(0.85, 0.4, v_thin), 1.0, clamp(v_t * 1.5, 0.0, 1.0));
	} else {
		col = v_tint;
		// every blade a slightly different green: some yellower, some bluer, lighter or darker
		float hv = v_hue - 0.5;
		col *= vec3(1.0 + hv * 0.22, 1.0 + hv * 0.05, 1.0 - hv * 0.35) * (0.9 + 0.2 * fract(v_hue * 7.31));
		col = mix(vec3(dot(col, vec3(0.3, 0.55, 0.15))), col, 0.82);
		// tips paler and a touch yellow where the sun bleaches them, dry tips gold and brown
		col = mix(col, col * vec3(1.12, 1.1, 0.85), smoothstep(0.55, 1.0, v_t) * 0.6);
		col = mix(col, dry_color, v_dry * smoothstep(0.45, 1.0, v_t) * 0.85);
		// darker toward the roots; from a distance the field reads as its tips
		col = mix(col * mix(0.75, 1.0, v_far), col, smoothstep(0.0, 0.45, v_t));
		col = mix(col, dead_color * (0.75 + 0.4 * v_shade), v_dead);
		col = mix(col, vec3(0.9, 0.92, 0.95), snow * smoothstep(0.3, 0.9, v_t) * 0.6);
		col *= v_shade;
		float rib = 1.0 - abs(v_across * 2.0 - 1.0);
		col *= 0.82 + 0.28 * rib;
		col *= 0.95 + v_gust * 0.12;
		col = max(foliage_grade * col, vec3(0.0)) * grass_tint;
		ROUGHNESS = mix(mix(0.55, 0.8, v_dead), 0.4, wetness);
		AO = mix(mix(0.85, 1.0, v_far), 1.0, smoothstep(0.0, 0.7, v_t));
	}
	col *= mix(1.0, 0.65, wetness);
	if (cloud_shadow > 0.0) {
		vec2 cuv = gpos / 900.0 + cloud_offset * 25.0;
		float cn = texture(noise_tex, cuv).r * 0.65 + texture(noise_tex, cuv * 2.6 + 0.3).g * 0.35;
		float lo_c = 1.0 - cloud_cover;
		col *= 1.0 - smoothstep(lo_c - 0.08, lo_c + 0.22, cn) * (1.0 - smoothstep(0.85, 1.0, cloud_cover)) * cloud_shadow * 0.42;
	}
	// (spring grass is a fresher green)
	col = mix(col, col * vec3(0.9, 1.1, 0.78), spring * 0.5);
	ALBEDO = max(col, vec3(0.0));
	if (v_plant > 0.5) {
		EMISSION = v_col * v_glow * glow_boost * (0.25 + 1.6 * night) * (1.0 - snow * 0.8);
	} else if (grass_glow > 0.0) {
		float tipg = smoothstep(0.6, 1.0, v_t) * (1.0 - v_dead) * step(0.55, fract(v_hue * 13.7));
		EMISSION = glow_color * tipg * grass_glow * glow_boost * (0.05 + 1.1 * night) * (1.0 - snow);
	}
	// both faces of a blade or leaf use the same up-leaning normal, in world space,
	// so none ever ends up facing away from the light
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(v_up), 0.0)).xyz);
	// Close up a blade is not a flat strip: it is folded along its midrib, so its two
	// halves catch the light differently, and it carries the streaks of a real blade; a
	// leaf is creased at its midrib with veins running out to its edge. The fold, veins
	// and streaks are read as height and turn the light by their slope (worked out from
	// this pixel's neighbours on screen).
#ifdef PLANT_PHOTO
	// A scan brings its own relief: its normal map turns the light, along the surface as
	// it lies on screen (the meshes carry no tangents, and a leaf card is lit alike on
	// both faces).
	float near_p = photo_relief * (1.0 - smoothstep(10.0, 24.0, length(VERTEX)));
	if (near_p > 0.01) {
		vec2 tn = texture(plant_nrm, v_tint).rg * 2.0 - 1.0;
		vec3 px = dFdx(VERTEX);
		vec3 py = dFdy(VERTEX);
		vec2 ux = dFdx(v_tint.xy);
		vec2 uy = dFdy(v_tint.xy);
		float det = ux.x * uy.y - uy.x * ux.y;
		vec3 tu = (px * uy.y - py * ux.y) * sign(det);
		vec3 tv = (py * ux.x - px * uy.x) * sign(det);
		tu -= NORMAL * dot(NORMAL, tu);
		tv -= NORMAL * dot(NORMAL, tv);
		float lu = length(tu);
		float lv = length(tv);
		if (lu > 1e-9 && lv > 1e-9) {
			// (the picture's up is the texture's down: green turns the light against v)
			NORMAL = normalize(NORMAL + (tu / lu * tn.x - tv / lv * tn.y) * near_p);
		}
	}
#else
	float fold_a = v_across * 2.0 - 1.0;
	float streak = 0.5;
	float near_k = leaf_relief * (1.0 - smoothstep(5.0, 16.0, length(VERTEX)));
	if (v_plant < 0.5 && near_k > 0.01) {
		streak = texture(blade_tex, vec2((floor(v_hue * 4.999) + 0.15 + 0.7 * v_across) / 5.0, v_t * 0.9 + v_hue * 3.0)).r;
		ALBEDO *= mix(1.0, 0.72 + 0.56 * streak, near_k);
	}
	float hgt = v_plant > 0.5
		? -abs(fold_a) * 0.4 + 0.1 * sin(v_t * 34.0 - abs(fold_a) * 7.0) * (1.0 - v_petal)
		: -abs(fold_a) * 0.55 + streak * 0.3;
	vec3 sx = dFdx(VERTEX);
	vec3 sy = dFdy(VERTEX);
	vec2 dh = vec2(dFdx(hgt), dFdy(hgt));
	if (near_k > 0.01) {
		vec3 gn = normalize(cross(sx, sy));
		vec3 r1 = cross(sy, gn);
		vec3 r2 = cross(gn, sx);
		float det = dot(sx, r1);
		vec3 turn = sign(det) * (dh.x * r1 + dh.y * r2) / max(abs(det), 1e-8) * 0.01;
		turn = turn / max(1.0, length(turn) / 1.1);
		NORMAL = normalize(NORMAL - turn * near_k);
		// (the crease itself lies a little in shade)
		ALBEDO *= mix(1.0, 0.86 + 0.2 * smoothstep(0.0, 0.5, abs(fold_a)), near_k * (v_plant > 0.5 ? 1.0 : 0.6));
	}
#endif
	SPECULAR = 0.0;
	AO_LIGHT_AFFECT = v_plant > 0.5 ? 0.4 : 0.0;
}

// Wrapped diffuse (blades and leaves are thin and lit from all sides), sunlight
// shining through them when you look toward the sun, softer shadows far out, and only
// a faint sheen (sub-pixel blades would sparkle).
void light() {
	float shadow = LIGHT_IS_DIRECTIONAL ? mix(ATTENUATION, 1.0, v_soft * (1.0 - v_plant)) : ATTENUATION;
	float thin = v_plant > 0.5 ? v_thin : 1.0;
	float ndl = dot(NORMAL, LIGHT);
	float wrap = mix(clamp(ndl, 0.0, 1.0), clamp((ndl + 0.5) / 1.5, 0.0, 1.0), thin);
	DIFFUSE_LIGHT += LIGHT_COLOR * shadow * wrap / PI;
	float through = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 3.0);
	float up = v_plant > 0.5 ? 0.4 * (1.0 - v_petal * 0.8) : 0.55 * smoothstep(0.1, 0.8, v_t);
	DIFFUSE_LIGHT += LIGHT_COLOR * shadow * through * up * thin / PI;
	if (LIGHT_IS_DIRECTIONAL) {
		// sky light scattered down through the field reaches shaded blades too
		DIFFUSE_LIGHT += LIGHT_COLOR * (1.0 - shadow) * 0.12 * thin / PI;
	}
	float sheen = pow(clamp(dot(reflect(-LIGHT, NORMAL), VIEW), 0.0, 1.0), 18.0);
	SPECULAR_LIGHT += LIGHT_COLOR * shadow * sheen * mix(0.08 * (1.0 - v_far) * smoothstep(0.3, 0.9, v_t), 0.12 * (1.0 - thin), v_plant) / PI;
}

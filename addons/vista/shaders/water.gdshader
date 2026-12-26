shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 water_color : source_color = vec3(0.08, 0.18, 0.17);
uniform vec3 deep_color : source_color = vec3(0.02, 0.06, 0.07);
uniform float clarity = 3.5;
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform bool is_river = false;
uniform float flow_speed = 0.8;
uniform float wave_strength = 0.6;
uniform float rain = 0.0;
uniform float foam_amount = 1.0;
uniform float ice = 0.0;
// waves breaking along lake and sea shores
uniform float shore_waves = 0.5;
// for a river: the level of the lake or sea it may run into (far below where there is none)
uniform float lake_level = -100000.0;
// ...and the level of whatever still water lies at each spot of the map (lake, sea or a
// pond at its own height; far below where there is none), so a river hands over to ponds too
uniform sampler2D still_tex : filter_nearest, repeat_disable;
uniform float still_on = 0.0;
// added to the clock (to look at the water as it is after the game has run a while)
uniform float time_shift = 0.0;
// The land mirrored in the water: a ray is walked from the surface over the height map,
// and where a hill stands in its way the water shows the hill, not the sky.
uniform sampler2D heightmap : filter_linear_mipmap, repeat_disable;
uniform sampler2D land_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_disable;
uniform mat4 land_inv = mat4(1.0);
uniform float map_size = 1024.0;
uniform float hm_res = 513.0;
uniform float land_reflect = 0.0;          // 0: off (the sky only)
uniform vec3 reflect_light = vec3(0.5);    // the light on the land (times its colour, without land_tex)
uniform float canopy = 0.0;                // metres of treetops over the mirrored land
// where the woods stand (how thick, 0..1) and how tall they are: the mirror shows their
// outline against the sky, standing over the open ground
uniform sampler2D forest_tex : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform float canopy_tall = 0.0;
uniform vec3 haze_color = vec3(0.6, 0.68, 0.76);
uniform float haze_density = 0.0005;
// Sunlight gathered by the ripples into bright moving lines on the bed.
uniform vec3 sun_dir_land = vec3(0.3, 0.8, 0.3);
uniform float caustics = 0.0;

varying vec3 wpos;
varying float steep;
varying vec2 river_edge;   // rivers: x metres from the middle to the waterline, y 0 at an end of the river .. 1

// How much of the mirrored sky a hill hides (0 none .. 1 all); where: the spot on it.
float land_in_mirror(vec3 lp, vec3 dir, float jitter, out vec2 where, out float how_far) {
	where = lp.xz;
	how_far = 0.0;
	float flat_len = length(dir.xz);
	if (dir.y > 0.75 || flat_len < 0.001) {
		return 0.0;
	}
	vec2 d2 = dir.xz / flat_len;
	float rise = dir.y / flat_len;
	float e = map_size / (hm_res - 1.0);
	float half_m = map_size * 0.5;
	// (each pixel starts its walk a little differently, or the steps would show as bands)
	float t = max(e * 1.5, 3.0) * mix(0.88, 1.14, jitter);
	float hidden = 0.0;
	for (int k = 0; k < 16; k++) {
		vec2 p = lp.xz + d2 * t;
		if (abs(p.x) < half_m && abs(p.y) < half_m) {
			float lod = clamp(log2(max(t * 0.22 / e, 1.0)), 0.0, 6.0);
			vec2 uv = (p + half_m) / map_size;
			uv = lod < 0.5 ? uv * (hm_res - 1.0) / hm_res + 0.5 / hm_res : uv + 0.5 / (hm_res - 1.0);
			float ground = textureLod(heightmap, uv, lod).r;
			float wood = smoothstep(0.12, 0.5, textureLod(forest_tex, (p + half_m) / map_size, max(lod - 1.0, 0.0)).r);
			ground += max(canopy, canopy_tall * wood) * smoothstep(lp.y + 1.0, lp.y + 4.0, ground);
			float h = clamp((ground - (lp.y + rise * t)) / (t * 0.11 + 0.5), 0.0, 1.0);
			if (h > hidden) {
				hidden = h;
				where = p;
				how_far = t;
			}
		}
		t *= 1.5;
	}
	return hidden;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// rivers carry how steeply the water falls in the red vertex colour
	steep = is_river ? COLOR.r : 0.0;
	river_edge = is_river ? UV2 : vec2(1000.0, 1.0);
}

void fragment() {
	vec2 uva;
	vec2 uvb;
	float t = TIME + time_shift;
	if (!FRONT_FACING) {
		// seen from below the surface
		ALBEDO = water_color * 0.6;
		ROUGHNESS = 0.2;
		ALPHA = 0.75;
		NORMAL = -NORMAL;
	} else {
	// Rivers: the ripples slide downstream, faster where the water falls. Sliding a
	// picture at a speed that differs from place to place shears it more and more as
	// time passes (bands stretched to streaks beside bands squeezed mirror-flat), so
	// each layer is drawn twice, each copy sliding only a short way before it starts
	// again, fading out as it does while the other copy is at its clearest.
	float fs = flow_speed * (1.0 + steep * 2.5);
	float fw0 = 1.0;
	float fw1 = 0.0;
	float slide0 = 0.0;
	float slide1 = 0.0;
	vec2 rip;
	if (is_river) {
		// (the two copies swap at a different moment from place to place, so the river never pulses as one)
		float ph = t / 2.6 + texture(noise_tex, wpos.xz / 31.0).b * 2.0;
		float p0 = fract(ph);
		float p1 = fract(ph + 0.5);
		fw1 = abs(p0 * 2.0 - 1.0);
		fw0 = 1.0 - fw1;
		slide0 = fs * 2.6 * (p0 - 0.5);
		slide1 = fs * 2.6 * (p1 - 0.5);
		// UV.x across the river (metres), UV.y along it (metres)
		vec2 a0 = texture(normal_a, vec2(UV.x, UV.y - slide0 * 2.1) / 6.0).rg;
		vec2 a1 = texture(normal_a, vec2(UV.x + 2.7, UV.y - slide1 * 2.1 + 3.3) / 6.0).rg;
		vec2 b0 = texture(normal_b, vec2(UV.x + 0.8, UV.y - slide0 * 1.5) / 2.7).rg;
		vec2 b1 = texture(normal_b, vec2(UV.x + 2.1, UV.y - slide1 * 1.5 + 1.7) / 2.7).rg;
		// (a blend of two pictures is flatter than either: give the height back)
		float keep = inversesqrt(fw0 * fw0 + fw1 * fw1);
		rip = ((a0 + b0) * fw0 + (a1 + b1) * fw1 - 1.0) * 2.0 * keep * wave_strength * (1.0 + steep * 0.8);
	} else {
		// Three sizes of ripple, the two finer ones turned so their grain never lines up
		// with the broad one. Gusts ruffle the water in drifting patches and leave it
		// glassy between; far off the ripples blur into a sheen (see ROUGHNESS).
		float dist = length(VERTEX);
		uva = wpos.xz / 31.0 + vec2(t * 0.009, t * 0.005);
		uvb = vec2(wpos.x * 0.8 - wpos.z * 0.6, wpos.x * 0.6 + wpos.z * 0.8) / 9.0 + vec2(-t * 0.02, t * 0.016);
		vec2 uvc = vec2(wpos.x * 0.6 + wpos.z * 0.8, -wpos.x * 0.8 + wpos.z * 0.6) / 2.7 + vec2(t * 0.035, -t * 0.028);
		vec2 na = texture(normal_a, uva).rg * 2.0 - 1.0;
		vec2 nb = texture(normal_b, uvb).rg * 2.0 - 1.0;
		vec2 nc = texture(normal_a, uvc).rg * 2.0 - 1.0;
		float gust = texture(noise_tex, wpos.xz / 260.0 + vec2(t * 0.004, t * 0.0025)).r;
		gust = mix(0.3, 1.15, smoothstep(0.32, 0.68, gust));
		float fine = 1.0 - smoothstep(25.0, 110.0, dist);
		rip = (na * 0.55 + nb * 0.8 + nc * 0.7 * fine) * wave_strength * gust * mix(1.0, 0.45, smoothstep(120.0, 900.0, dist));
	}
	if (rain > 0.0) {
		vec2 cell = floor(wpos.xz * 1.6);
		vec2 f = fract(wpos.xz * 1.6) - 0.5;
		float ph = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
		float tt = fract(t * 1.3 + ph);
		float ring = sin((length(f) - tt * 0.5) * 40.0) * (1.0 - tt) * smoothstep(0.5, 0.2, length(f));
		rip += normalize(f + 0.0001) * ring * rain * 0.6;
	}
	vec3 n = normalize(vec3(rip.x, 1.0, rip.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// How much water lies under this pixel (for the waterline: taken straight down the
	// line of sight, or the ripples would comb the foam and the soft edge into streaks)...
	float surf_z = -VERTEX.z;
	float d0 = texture(depth_tex, SCREEN_UV).r;
	vec4 vp0 = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d0, 1.0);
	float thick0 = max(-vp0.z / vp0.w - surf_z, 0.0);
	// ...and behind the bent line of sight, for what shows through the water. The bend
	// dies away toward the waterline, where there is no depth of water to bend it.
	vec2 suv = SCREEN_UV + rip * 0.02 * clamp(thick0 * 1.5, 0.0, 1.0);
	float d_raw = texture(depth_tex, suv).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(suv * 2.0 - 1.0, d_raw, 1.0);
	float thick = -vp.z / vp.w - surf_z;
	if (thick < 0.0) {
		suv = SCREEN_UV;
		thick = thick0;
	}
	// How steeply the bottom rises toward the shore: how fast the water's depth changes
	// from pixel to pixel against how far apart those pixels are on the surface. Over a
	// flat, shallow bottom (a swamp, a flooded meadow) the water is shallow everywhere,
	// and depth alone would put shore foam over all of it.
	vec3 bed = (INV_VIEW_MATRIX * vec4(vp0.xyz / vp0.w, 1.0)).xyz;
	float vdepth = max(wpos.y - bed.y, 0.0);
	float bed_slope = max(abs(dFdx(vdepth)) / max(length(dFdx(wpos.xz)), 0.001), abs(dFdy(vdepth)) / max(length(dFdy(wpos.xz)), 0.001));
	float banked = smoothstep(0.02, 0.08, bed_slope);
	float trans = exp(-thick / max(clarity, 0.1));
	// (water takes the red out of the light first, then the green: shallows turn
	// turquoise before they turn the colour of the deep)
	vec3 trans3 = exp(-thick * vec3(1.7, 0.8, 0.66) / max(clarity, 0.1));
	vec3 behind = textureLod(screen_tex, suv, 0.0).rgb;
	// Wet ground is darker than dry, and what lies under water is wet: without this a
	// shallow, clear river over pale gravel looks like a pale gravel road with a shine on it.
	behind *= mix(1.0, is_river ? 0.5 : 0.8, smoothstep(0.0, 0.25, vdepth));
	if (is_river) {
		// (a river is never as clear as a still lake: it carries what it washes from its banks)
		trans = exp(-thick * 1.8 / max(clarity, 0.1)) * 0.85;
		trans3 = exp(-thick * vec3(1.7, 0.8, 0.66) * 1.8 / max(clarity, 0.1)) * 0.85;
	}
	if (caustics > 0.0 && !is_river) {
		// where the light that lands here came in through the surface
		vec3 sd = normalize(sun_dir_land);
		vec2 cp = bed.xz + sd.xz / max(sd.y, 0.35) * vdepth;
		float c1 = texture(noise_tex, cp / 2.1 + vec2(t * 0.031, t * 0.019)).r;
		float c2 = texture(noise_tex, cp / 1.5 + vec2(-t * 0.026, t * 0.029) + 0.37).g;
		float c3 = texture(noise_tex, cp / 0.8 + vec2(t * 0.04, -t * 0.017) + 0.71).b;
		float web = (1.0 - smoothstep(0.0, 0.06, abs(c1 - c2))) + (1.0 - smoothstep(0.0, 0.045, abs(c2 - c3))) * 0.6;
		// (fine lines far off would only shimmer: they fade with distance)
		float reach = smoothstep(0.03, 0.35, vdepth) * exp(-vdepth * 0.4) * (1.0 - smoothstep(18.0, 50.0, length(VERTEX)));
		behind *= 1.0 + (web - 0.24) * 0.7 * reach * caustics;
	}
	vec3 body = mix(deep_color, water_color, trans);

	float foam = 0.0;
	if (foam_amount > 0.0) {
		// a thin, broken line of foam where the water meets the bank or shore: patches
		// of it, not an outline (two sizes of noise decide where it gathers)
		float fn = texture(noise_tex, wpos.xz / 3.0 + vec2(t * 0.03, 0.0)).r;
		float fn2 = texture(noise_tex, wpos.xz / 0.9 + vec2(0.0, t * 0.05)).g;
		float edge = (1.0 - smoothstep(0.0, is_river ? 0.14 : 0.5, thick0)) * smoothstep(0.0, is_river ? 0.02 : 0.05, thick0);
		// (still water with no waves, such as a swamp, keeps only a faint trace of it)
		// A calm river has no line of foam along its banks, only where it quickens; and a
		// shore's line is broken, and gone with distance, where it would only be an outline
		// drawn round the water.
		float rim = is_river ? steep * 0.9 : clamp(shore_waves * 1.1 - 0.1, 0.0, 1.0);
		float gather = is_river ? fn * 0.95 + fn2 * 0.55 : fn * 1.15 + fn2 * 0.5 - 0.25;
		foam = smoothstep(is_river ? 0.5 : 0.62, is_river ? 0.85 : 0.98, edge * gather) * foam_amount * rim * banked * (1.0 - smoothstep(35.0, 140.0, length(VERTEX)));
		if (!is_river) {
			// (never a white line drawn round the water: soft patches here and there, thin
			// even where they gather)
			foam *= 0.6;
		}
		if (is_river) {
			// a few flecks drifting on calm water
			float fleck = texture(noise_tex, vec2(UV.x / 4.0, (UV.y - slide0 * 1.8) / 8.0)).g * fw0
				+ texture(noise_tex, vec2(UV.x / 4.0 + 0.41, (UV.y - slide1 * 1.8) / 8.0 + 0.27)).g * fw1;
			foam += smoothstep(0.78, 0.92, fleck) * 0.12;
			if (steep > 0.1) {
				// rapids: streaks of white water racing down where the river falls...
				float streak = texture(noise_tex, vec2(UV.x / 1.6, (UV.y - slide0 * 3.2) / 4.5)).r * fw0
					+ texture(noise_tex, vec2(UV.x / 1.6 + 0.53, (UV.y - slide1 * 3.2) / 4.5 + 0.31)).r * fw1;
				float streak2 = texture(noise_tex, vec2(UV.x / 0.9 + 0.37, (UV.y - slide0 * 4.4) / 2.2)).g * fw0
					+ texture(noise_tex, vec2(UV.x / 0.9 + 0.71, (UV.y - slide1 * 4.4) / 2.2 + 0.63)).g * fw1;
				// (blending two pictures pulls them toward grey: stretch the result back out)
				float keep2 = inversesqrt(fw0 * fw0 + fw1 * fw1);
				streak = 0.5 + (streak - 0.5) * keep2;
				streak2 = 0.5 + (streak2 - 0.5) * keep2;
				// (only where it really falls: a river that merely runs downhill stays water-
				// coloured, with a few streaks. From far off the streaks blur together, and
				// a river white from end to end reads as a pale road.)
				float rapids = smoothstep(0.16, 0.7, steep);
				float far_off = smoothstep(35.0, 160.0, length(VERTEX));
				foam += rapids * smoothstep(0.52, 0.8, streak * 0.65 + streak2 * 0.45) * mix(0.85, 0.35, far_off);
				// ...and a waterfall all white, a little broken up
				foam += smoothstep(0.55, 0.9, steep) * (0.55 + streak * 0.45);
			}
		} else if (shore_waves > 0.0) {
			// lines of foam rolling in towards the shore
			float nn = texture(noise_tex, wpos.xz / 40.0).r;
			float wave = sin(thick * 2.4 - t * 1.25 + nn * 9.0);
			float crest = smoothstep(0.82, 1.0, wave) * (1.0 - smoothstep(0.15, 2.8, thick)) * smoothstep(0.02, 0.2, thick);
			foam += crest * shore_waves * (0.6 + 0.6 * texture(noise_tex, wpos.xz / 4.0 + vec2(t * 0.05, 0.0)).g) * mix(0.35, 1.0, banked);
		}
		foam = clamp(foam, 0.0, 1.0);
	}
	vec3 col = body * (1.0 - trans);
	// foam is lace, not paint: thick at the crest, thinning to bubbles
	float lace = texture(noise_tex, wpos.xz / 0.55 + vec2(t * 0.02, -t * 0.015)).a;
	foam *= mix(0.55 + 0.6 * smoothstep(0.3, 0.6, lace), 1.0, smoothstep(0.6, 1.0, foam));
	foam = clamp(foam, 0.0, 1.0);
	ALBEDO = mix(col, vec3(0.84), foam);
	EMISSION = behind * trans3 * (1.0 - foam) * mix(vec3(1.0), water_color * 3.0, 0.25);
	float far_sheen = is_river ? 0.0 : smoothstep(40.0, 700.0, length(VERTEX)) * 0.14;
	// Ice: it forms in the shallows and along the banks first and closes over the deep
	// water last; rapids and falls stay open. (ice: 0 open water, 1 the depth of winter)
	float iced = 0.0;
	if (ice > 0.0) {
		vec3 il = (land_inv * vec4(wpos, 1.0)).xyz;
		vec2 iuv = (il.xz + map_size * 0.5) / map_size * (hm_res - 1.0) / hm_res + 0.5 / hm_res;
		float patchy = texture(noise_tex, il.xz / 31.0).g * 0.6 + texture(noise_tex, il.xz / 7.0).r * 0.4;
		float deep = is_river ? (1.0 - clamp(abs(UV.x) / max(river_edge.x, 0.5), 0.0, 1.0)) * 1.2
			: smoothstep(0.0, 3.0, il.y - textureLod(heightmap, iuv, 0.0).r);
		iced = clamp((ice * 2.2 - deep - patchy * 0.4) * 2.5, 0.0, 1.0);
		if (is_river) {
			iced *= 1.0 - smoothstep(0.05, 0.25, steep);
		}
	}
	ROUGHNESS = mix((is_river ? 0.09 : 0.035) + far_sheen, 0.6, clamp(foam, 0.0, 1.0));
	SPECULAR = 0.5;
	if (land_reflect > 0.0) {
		// the mirror image wobbles with the ripples, but only a little: it is far away
		vec3 vw = normalize(wpos - CAMERA_POSITION_WORLD);
		vec3 rdir = reflect(vw, normalize(vec3(rip.x * 0.22, 1.0, rip.y * 0.22)));
		rdir.y = abs(rdir.y) + 0.004;
		vec3 lp = (land_inv * vec4(wpos, 1.0)).xyz;
		vec2 where;
		float how_far;
		float jitter = texture(noise_tex, wpos.xz / 2.3).g;
		float hidden = land_in_mirror(lp, normalize(mat3(land_inv) * rdir), jitter, where, how_far);
		if (hidden > 0.0) {
			vec3 land = textureLod(land_tex, (where + map_size * 0.5) / map_size, clamp(log2(how_far / 60.0), 0.0, 4.0)).rgb * reflect_light;
			// hills further off stand paler in the haze, in the mirror as in the air
			land = mix(haze_color, land, exp(-how_far * haze_density));
			RADIANCE = vec4(land, hidden * land_reflect * (1.0 - foam));
		}
	}
	if (iced > 0.0) {
		// clear dark ice with paler, frosted stretches, and drifts of snow lying on it
		vec3 il2 = (land_inv * vec4(wpos, 1.0)).xyz;
		float frost = texture(noise_tex, il2.xz / 17.0).b;
		float drift = smoothstep(0.52, 0.7, texture(noise_tex, il2.xz / 43.0).a * 0.7 + texture(noise_tex, il2.xz / 9.0).g * 0.3) * smoothstep(0.6, 1.0, ice);
		vec3 ice_col = mix(vec3(0.42, 0.55, 0.62), vec3(0.78, 0.86, 0.92), smoothstep(0.3, 0.75, frost));
		ice_col = mix(ice_col, vec3(0.93, 0.95, 0.97), drift);
		ALBEDO = mix(ALBEDO, ice_col, iced);
		EMISSION *= 1.0 - iced * (0.82 + 0.18 * drift);
		ROUGHNESS = mix(ROUGHNESS, mix(0.16, 0.75, max(drift, smoothstep(0.4, 0.8, frost) * 0.6)), iced);
	}
	// A soft edge where the surface meets the shore: the water thins out over the last
	// hand's depth instead of ending in a line.
	float soft = smoothstep(0.0, is_river ? 0.3 : 0.45, thick0);
	if (is_river) {
		// The river's own edge: a smooth line along the river, a little past the waterline,
		// so its outline does not follow the facets of the ground mesh under it; and its
		// ends, where it rises, leaves the map or runs into still water.
		float across = abs(UV.x);
		soft *= (1.0 - smoothstep(river_edge.x - 0.5, river_edge.x + 0.7, across)) * river_edge.y;
		foam *= river_edge.y;
		float still_level = lake_level;
		if (still_on > 0.5) {
			vec3 sl = (land_inv * vec4(wpos, 1.0)).xyz;
			if (abs(sl.x) < map_size * 0.5 && abs(sl.z) < map_size * 0.5) {
				still_level = max(still_level, texture(still_tex, (sl.xz + map_size * 0.5) / map_size).r);
			}
		}
		if (still_level > -99999.0) {
			// Running into a lake or the sea, the river hands over to it: where the still
			// water already lies over the river's bed, and the river has come down to its
			// level, the river thins away and the lake under it shows instead. The handover
			// follows the lie of the bed, over many metres, so there is no line where one
			// water ends and the other begins, and no strip of river lying on the lake.
			vec3 rl = (land_inv * vec4(wpos, 1.0)).xyz;
			vec2 huv = (rl.xz + map_size * 0.5) / map_size * (hm_res - 1.0) / hm_res + 0.5 / hm_res;
			float bed_y = textureLod(heightmap, huv, 0.0).r;
			float hand = smoothstep(0.0, 0.6, still_level - bed_y) * (1.0 - smoothstep(0.25, 0.9, rl.y - still_level));
			soft *= 1.0 - hand;
			foam *= 1.0 - hand;
		}
	}
	ALPHA = max(soft, foam * 0.9 * step(0.001, soft));
	// (ice is a lid: it does not thin out like water at its edge)
	ALPHA = max(ALPHA, iced * smoothstep(0.0, 0.06, thick0)
		* (is_river ? river_edge.y * (1.0 - smoothstep(river_edge.x - 0.5, river_edge.x + 0.7, abs(UV.x))) : 1.0));
	if (is_river && ALPHA < 0.01) {
		// Where the river's strip shows no water (past its waterline, and at its ends) it
		// must leave no trace either: water is drawn into the depth buffer, and the strip
		// would hide a lake lying under it, leaving the river's bed dry and the lake cut
		// off square where the strip ends.
		discard;
	}
	}
}

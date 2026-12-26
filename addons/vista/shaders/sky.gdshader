shader_type sky;
// The sky: air that pales toward the horizon and warms round a low sun, heaped clouds lit
// by the sun and shading themselves, thin high cloud above them, stars, and a moon that
// goes through its phases.

uniform vec3 zenith : source_color = vec3(0.22, 0.42, 0.75);
uniform vec3 horizon : source_color = vec3(0.68, 0.78, 0.88);
uniform vec3 ground : source_color = vec3(0.3, 0.3, 0.28);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.25;
uniform float cloud_dark : hint_range(0.0, 1.0) = 0.0;
uniform vec2 cloud_offset = vec2(0.0);
uniform float sun_disk = 1.0;
uniform float brightness = 1.0;
uniform float flash = 0.0;
uniform float night = 0.0;
uniform vec3 moon_dir = vec3(0.4, 0.6, 0.5);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
// Something in the sky that Earth's does not have: 0 nothing, 1 a great moon,
// 2 a ringed planet, 3 two moons.
uniform int sky_body = 0;
uniform vec3 body_color : source_color = vec3(0.85, 0.8, 0.95);
uniform vec3 body_dir = vec3(-0.5, 0.3, -0.8);
uniform float stars = 0.0;                // stars by day too (an airless world)
uniform float aurora = 0.0;
uniform vec3 aurora_color : source_color = vec3(0.3, 1.0, 0.6);
uniform float moon_phase = 0.5;           // 0 new moon, 0.25 first quarter, 0.5 full, 0.75 last quarter
uniform float cloud_detail = 1.0;         // 0: flat clouds (Low), 1: clouds with depth and their own shade
uniform float cirrus = 0.5;               // thin high cloud
// Seconds, for the stars' twinkle and the aurora's ripple. It moves only while one of them
// shows: a sky that reads the engine's own clock has its light on the land (the radiance
// map) made again without pause, day and night, and keeps the editor drawing.
uniform float sky_time = 0.0;

// One blurred copy of the noise (`res` texels across, mip `lod`), read with a smooth curve
// through the texels round the spot instead of straight lines between them. The big
// heaps of cloud come from a copy only 64 texels across, blown up over the whole sky:
// with straight-line blending a threshold laid over it shows facets (blocky clouds).
vec4 cubic_weights(float v) {
	vec4 n = vec4(1.0, 2.0, 3.0, 4.0) - v;
	vec4 c = n * n * n;
	float x = c.x;
	float y = c.y - 4.0 * c.x;
	float z = c.z - 4.0 * c.y + 6.0 * c.x;
	return vec4(x, y, z, 6.0 - x - y - z) / 6.0;
}

float noise_smooth(vec2 uv, float res, float lod) {
	vec2 tc = uv * res - 0.5;
	vec2 f = fract(tc);
	tc -= f;
	vec4 xc = cubic_weights(f.x);
	vec4 yc = cubic_weights(f.y);
	vec4 c = tc.xxyy + vec2(-0.5, 1.5).xyxy;
	vec4 sums = vec4(xc.xz + xc.yw, yc.xz + yc.yw);
	vec4 at = (c + vec4(xc.yw, yc.yw) / sums) / res;
	float a = textureLod(noise_tex, at.xz, lod).r;
	float b = textureLod(noise_tex, at.yz, lod).r;
	float cc = textureLod(noise_tex, at.xw, lod).r;
	float d = textureLod(noise_tex, at.yw, lod).r;
	float sx = sums.x / (sums.x + sums.y);
	float sy = sums.z / (sums.z + sums.w);
	return mix(mix(d, cc, sx), mix(b, a, sx), sy);
}

float cloud_base(vec2 uv, float px) {
	float lod = max(3.0, log2(px * 0.3) + 0.7);
	vec2 u = uv * 0.3;
	return lod < 3.01 ? noise_smooth(u, 64.0, 3.0) : textureLod(noise_tex, u, lod).r;
}

float cloud_mid(vec2 uv, float px, float least) {
	return textureLod(noise_tex, uv * 0.9 + 0.3, max(least, log2(px * 0.9) + 0.7)).g;
}

// The cloud layer at a spot: x = how much cloud (0 none .. 1 dense), y = the raw heap of
// it (for mottling a sky that is all cloud). Big soft heaps from a blurred copy of the
// noise, broken up by two finer ones. px: how many texels of the noise one pixel of the
// screen covers there (toward the horizon the layer is seen edge-on and a pixel covers
// many: blurrier copies are read, or the clouds would break into blocks).
vec2 cloud_at(vec2 uv, float lo, float px) {
	float fine = textureLod(noise_tex, uv * 3.1, max(0.0, log2(px * 3.1) + 0.7)).b;
	float n = (cloud_base(uv, px) - 0.5) * 4.6 + (cloud_mid(uv, px, 1.0) - 0.5) * 1.4 + (fine - 0.5) * 0.55 + 0.5;
	return vec2(smoothstep(lo - 0.03, lo + 0.2, n), n);
}

// The same, without the fine detail (for working out the clouds' own shade).
float cloud_soft(vec2 uv, float lo, float px) {
	float n = (cloud_base(uv, px) - 0.5) * 4.6 + (cloud_mid(uv, px, 2.0) - 0.5) * 1.4 + 0.5;
	return smoothstep(lo - 0.03, lo + 0.2, n);
}

// A lit sphere in the sky: returns (shade, coverage). Its night side lets the sky through.
vec2 sphere_body(vec3 dir, vec3 c, float ang_r, vec3 sun_dir, out vec3 nrm) {
	c = normalize(c);
	float d = dot(dir, c);
	vec3 off = dir - c * d;
	float r = length(off) / ang_r;
	nrm = vec3(0.0, 1.0, 0.0);
	if (d <= 0.0 || r >= 1.0) {
		return vec2(0.0);
	}
	float z = sqrt(1.0 - r * r);
	nrm = normalize(off / ang_r - c * z);
	float lit = clamp(dot(nrm, sun_dir) * 1.2 + 0.25, 0.0, 1.0);
	return vec2(lit, 1.0 - smoothstep(0.97, 1.0, r));
}

void sky() {
	vec3 dir = EYEDIR;
	float y = dir.y;
	vec3 col;
	if (y >= 0.0) {
		col = mix(horizon, zenith, pow(y, 0.45));
	} else {
		col = mix(horizon, ground, smoothstep(0.0, 0.25, -y));
	}
	vec3 sun_dir = LIGHT0_DIRECTION;
	vec3 sun_col = LIGHT0_COLOR * LIGHT0_ENERGY;
	float sd = max(dot(dir, sun_dir), 0.0);
	// Air: thickest along the horizon, where it pales, and round a low sun, where it glows
	// in the sun's own colour.
	float low_sun = 1.0 - smoothstep(0.0, 0.5, sun_dir.y);
	float air = exp(-max(y, 0.0) * 5.5);
	if (y >= 0.0 && night < 0.5 && stars < 0.5) {
		col = mix(col, horizon * 1.06, air * 0.35);
		col += sun_col * vec3(1.0, 0.72, 0.5) * air * (0.1 + 0.5 * pow(sd, 3.0)) * low_sun * (1.0 - night * 2.0) * (1.0 - cloud_dark * 0.7);
	}
	float glow = pow(sd, 6.0) * 0.18 + pow(sd, 48.0) * 0.4 + pow(sd, 700.0) * 1.2;
	float disk = smoothstep(0.99955, 0.9998, sd);

	float cloud = 0.0;
	vec3 cloud_col = vec3(1.0);
	float veil = 0.0;
	if (y > 0.0) {
		vec2 plane = dir.xz / (y + 0.12);
		vec2 uv = plane * 0.18 + cloud_offset;
		// (a sky closing over closes fast: no blue holes left in an overcast)
		float lo = 1.0 - cloud_cover - smoothstep(0.6, 0.95, cloud_cover) * 0.4;
		vec2 fw = fwidth(uv) * 512.0;
		float px = max(max(fw.x, fw.y), 0.001);
		vec2 heap = cloud_at(uv, lo, px);
		// (no cover at all, as on an airless world, means no cloud at all)
		float dens = heap.x * smoothstep(0.0, 0.06, cloud_cover);
		float shade = 0.0;
		if (cloud_detail > 0.5) {
			// Depth: looking low across the sky you see the sides of the clouds as well as
			// their bases, so a second look is taken a little further along the line of sight.
			vec2 deeper = uv + plane * 0.014;
			dens = max(dens, cloud_at(deeper, lo, px).x * 0.9 * smoothstep(0.0, 0.06, cloud_cover));
			// Their own shade: how much cloud lies between this spot and the sun.
			vec2 to_light = sun_dir.xz / (max(sun_dir.y, 0.0) + 0.25) * 0.05;
			shade = cloud_soft(uv + to_light, lo, px) * 0.6 + cloud_soft(uv + to_light * 2.6, lo, px) * 0.4;
		}
		cloud = dens * smoothstep(0.0, 0.12, y);
		float thick = smoothstep(0.25, 1.0, dens);
		// lit tops and sides, grey-blue shade, darker under heavy weather
		vec3 lit_c = (0.42 + 0.62 * clamp(sun_col, vec3(0.0), vec3(1.6))) * mix(vec3(1.0), horizon, 0.18);
		vec3 shade_c = mix(zenith, horizon, 0.5) * 0.52 + vec3(0.07);
		float light = exp(-shade * 2.6) * (1.0 - thick * 0.4);
		// a low sun lights the clouds from the side and below, in its own colour
		light = max(light, low_sun * 0.5 * (1.0 - thick * 0.45));
		lit_c = mix(lit_c, sun_col * vec3(1.3, 0.85, 0.6) + vec3(0.12, 0.1, 0.12), low_sun * 0.7);
		// a sky that is all cloud is never one flat grey: lighter where it is thin
		float mottle = 0.8 + 0.34 * smoothstep(1.7, 0.3, heap.y) + (textureLod(noise_tex, uv * 0.45 + 0.6, 1.5).a - 0.5) * 0.9;
		cloud_col = mix(shade_c, lit_c, cloud_detail > 0.5 ? light : 1.0 - thick * 0.35);
		cloud_col = mix(cloud_col, vec3(0.3, 0.32, 0.36) * (0.5 + 0.5 * clamp(sun_col, vec3(0.0), vec3(1.2))), clamp(cloud_dark * 0.85, 0.0, 1.0));
		cloud_col *= mix(1.0, mottle, smoothstep(0.5, 0.9, cloud_cover));
		// the thin edges let the sun through: a bright rim on clouds near it
		cloud_col += sun_col * (pow(sd, 10.0) * 0.55 + pow(sd, 90.0) * 1.1) * (1.0 - thick) * (1.0 - cloud_dark);
		// far clouds stand in the same air as far hills
		cloud_col = mix(cloud_col, horizon, exp(-y * 7.0) * 0.75);
		if (cirrus > 0.0 && stars < 0.5) {
			// High cloud: long combed wisps, far above the heaped clouds and slower.
			vec2 hu = plane * 0.07 + cloud_offset * 0.35;
			float warp = texture(noise_tex, hu * 0.9 + 0.5).g;
			float wisp = texture(noise_tex, vec2(hu.x * 0.55 + warp * 0.35, hu.y * 2.6)).a * 0.6
				+ texture(noise_tex, vec2(hu.x * 1.3 - warp * 0.2, hu.y * 6.5 + 0.4)).b * 0.4;
			wisp = (wisp - 0.5) * 3.2 + 0.5;
			float patchy = smoothstep(0.35, 0.8, (textureLod(noise_tex, hu * 0.22 + 0.21, 2.0).r - 0.5) * 3.5 + 0.5);
			veil = smoothstep(0.42, 0.95, wisp) * patchy * cirrus * smoothstep(0.02, 0.22, y) * 0.7 * (1.0 - cloud_dark);
		}
	}
	// (no air, no glare round the sun: only a tight corona)
	col += sun_col * mix(glow, pow(sd, 400.0) * 0.5, stars) * (1.0 - cloud_cover * 0.7);
	vec3 veil_c = (0.5 + 0.6 * clamp(sun_col, vec3(0.0), vec3(1.5))) * mix(vec3(1.0), horizon, 0.3) + sun_col * pow(sd, 6.0) * 0.5;
	col = mix(col, veil_c, veil * (1.0 - night * 0.8));
	col = mix(col, cloud_col, cloud);
	col += sun_col * disk * 30.0 * sun_disk * (1.0 - cloud) * (1.0 - veil * 0.5);
	float starlight = max(night, stars);
	if (starlight > 0.0) {
		// stars, twinkling a little, hidden by cloud
		if (y > 0.0) {
			vec3 d = dir * 260.0;
			vec3 cp = floor(d);
			float hs = fract(sin(dot(cp, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
			float star = step(0.9962, hs) * (1.0 - smoothstep(0.08, 0.35, length(fract(d) - 0.5)));
			float tw = 0.7 + 0.3 * sin(sky_time * (2.0 + hs * 5.0) + hs * 40.0);
			float band = 0.25 * smoothstep(0.6, 0.0, abs(dot(dir, normalize(vec3(0.3, 0.2, 1.0)))));
			col += (vec3(star * tw) * (0.6 + hs) + vec3(0.05, 0.06, 0.09) * band) * starlight * (1.0 - cloud) * smoothstep(0.0, 0.2, y);
		}
	}
	if (night > 0.0) {
		// The moon: a sphere lit from wherever its phase puts the sun, with its seas, and
		// the dark part just showing by the light the Earth throws back at it.
		vec3 mc = normalize(moon_dir);
		float md = dot(dir, mc);
		vec3 m_right = normalize(cross(vec3(0.0, 1.0, 0.0), mc));
		float pa = moon_phase * 6.2831853;
		vec3 m_sun = normalize(m_right * sin(pa) + mc * cos(pa) + vec3(0.0, 0.12, 0.0));
		float full = 0.5 - 0.5 * cos(pa);
		vec3 mn;
		vec2 mb = sphere_body(dir, mc, 0.037, m_sun, mn);
		if (mb.y > 0.0) {
			float seas = texture(noise_tex, vec2(mn.x * 0.21 + mn.z * 0.13, mn.y * 0.24) + 0.37).r;
			float spots = texture(noise_tex, vec2(mn.x, mn.y) * 0.9 + 0.11).g;
			vec3 face = vec3(0.92, 0.92, 0.88) * (1.0 - smoothstep(0.48, 0.66, seas) * 0.42) * (0.9 + 0.2 * spots);
			float day_side = smoothstep(0.02, 0.2, dot(mn, m_sun));
			vec3 moon = face * (day_side * 3.2 + 0.035);
			col = mix(col, moon, mb.y * night * (1.0 - cloud * 0.9) * (1.0 - veil * 0.4));
		}
		float mglow = pow(max(md, 0.0), 48.0) * 0.12 + pow(max(md, 0.0), 6.0) * 0.03;
		col += mglow * vec3(0.5, 0.6, 0.85) * night * (1.0 - cloud * 0.85) * (0.15 + 0.85 * full);
	}
	if (sky_body > 0 && y > -0.05) {
		// seen through the air: bright at night, a pale ghost by day, behind the clouds
		float seen = mix(0.38, 1.0, max(night, stars)) * (1.0 - cloud * 0.9);
		vec3 bn;
		float R = sky_body == 3 ? 0.085 : (sky_body == 2 ? 0.13 : 0.2);
		vec2 b = sphere_body(dir, body_dir, R, sun_dir, bn);
		if (b.y > 0.0) {
			// bands and blotches drawn on the sphere
			float lat = bn.y * 6.0 + texture(noise_tex, bn.xz * 0.35 + 0.2).r * 2.5;
			float mark = texture(noise_tex, vec2(bn.x * 0.4 + bn.z * 0.3, bn.y * 0.6)).g;
			vec3 surf = body_color * (sky_body == 2 ? 0.75 + 0.3 * sin(lat) : 0.7 + 0.5 * mark);
			surf = mix(surf, surf * vec3(0.55, 0.5, 0.6), smoothstep(0.55, 0.8, mark) * (sky_body == 2 ? 0.2 : 0.7));
			vec3 lit = surf * (0.04 + b.x * 1.6);
			col = mix(col, mix(col, lit, smoothstep(0.0, 0.25, b.x + 0.1) * 0.9 + 0.1), b.y * seen);
		}
		if (sky_body == 2) {
			// the rings: a tilted disc round the planet, shadowed where it passes behind
			vec3 c = normalize(body_dir);
			vec3 axis = normalize(vec3(0.35, 1.0, 0.2));
			float dn = dot(dir, axis);
			if (abs(dn) > 0.0001) {
				float tt = dot(c, axis) / dn;
				vec3 hit = dir * tt - c;
				float rr = length(hit) / R;
				float ring = smoothstep(1.35, 1.45, rr) * (1.0 - smoothstep(2.25, 2.35, rr));
				ring *= 0.55 + 0.45 * sin(rr * 46.0) * sin(rr * 17.0 + 1.0);
				bool behind = tt > 1.0 && b.y > 0.0;
				if (tt > 0.0 && !behind) {
					col = mix(col, body_color * 1.15, clamp(ring, 0.0, 1.0) * 0.7 * seen);
				}
			}
		} else if (sky_body == 3) {
			vec3 bn2;
			vec3 c2 = normalize(body_dir + vec3(0.55, -0.08, 0.2));
			vec2 b2 = sphere_body(dir, c2, 0.045, sun_dir, bn2);
			if (b2.y > 0.0) {
				vec3 lit2 = body_color.brg * (0.04 + b2.x * 1.5);
				col = mix(col, mix(col, lit2, smoothstep(0.0, 0.25, b2.x + 0.1) * 0.9 + 0.1), b2.y * seen);
			}
		}
	}
	if (aurora > 0.0 && night > 0.0 && y > 0.02) {
		// curtains hanging over the far sky, rippling slowly
		vec2 au = dir.xz / (y + 0.25);
		float fold = texture(noise_tex, vec2(au.x * 0.11 + sky_time * 0.004, au.y * 0.03)).r;
		float line = texture(noise_tex, vec2(au.x * 0.5 + fold * 0.8, sky_time * 0.006)).g;
		float curtain = smoothstep(0.52, 0.8, fold) * (0.5 + 0.5 * line);
		float rays = 0.6 + 0.4 * sin(au.x * 40.0 + fold * 30.0 + sky_time * 0.6);
		float band = smoothstep(0.04, 0.3, y) * (1.0 - smoothstep(0.45, 0.95, y));
		vec3 ac = mix(aurora_color, aurora_color.brg, smoothstep(0.3, 0.8, y));
		col += ac * curtain * rays * band * aurora * night * 1.4 * (1.0 - cloud);
	}
	col = col * brightness + vec3(flash);
	COLOR = col;
}

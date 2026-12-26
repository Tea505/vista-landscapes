// Beyond the reach of the sun's shadow maps the land shades itself. A ray is walked from a
// spot toward the sun over the height map; where a ridge stands in its way, the spot is in
// shade. The steps grow as they go, and read ever more blurred copies of the height map,
// so thirteen of them cover a few hundred metres without stepping over a ridge.
// lp: the spot in landscape space; to_sun: the direction to the sun in landscape space;
// from: the distance at which the sun's own shadows end; dist: how far the spot is from
// the camera. Returns 0 (in the sun) to 1 (in shade).
float vista_far_shade(sampler2D hm, vec3 lp, vec3 to_sun, float land_size, float samples, float from, float dist) {
	float reach = smoothstep(from * 0.75, from, dist);
	float flat_len = length(to_sun.xz);
	if (reach <= 0.0 || to_sun.y < 0.02 || flat_len < 0.001) {
		return 0.0;
	}
	vec2 dir = to_sun.xz / flat_len;
	float rise = to_sun.y / flat_len;
	float e = land_size / (samples - 1.0);
	float half_m = land_size * 0.5;
	float t = e * 2.5;
	float lit = 1.0;
	for (int k = 0; k < 13; k++) {
		vec2 p = lp.xz + dir * t;
		if (abs(p.x) > half_m || abs(p.y) > half_m) {
			break;
		}
		float lod = clamp(log2(max(t * 0.3 / e, 1.0)), 0.0, 6.0);
		vec2 uv = (p + half_m) / land_size;
		// (the blurred copies cover one sample fewer than the map itself)
		uv = lod < 0.5 ? uv * (samples - 1.0) / samples + 0.5 / samples : uv + 0.5 / (samples - 1.0);
		float ground = textureLod(hm, uv, lod).r;
		float ray = lp.y + rise * t + 0.4;
		// the edge of a shadow is wider the further it has travelled
		lit = min(lit, clamp((ray - ground) / (t * 0.07), 0.0, 1.0));
		t *= 1.5;
	}
	return (1.0 - lit) * reach;
}

// Gusts: bands of stronger wind that cross the land, the same for everything that sways.
// Grass, bushes and trees all read this, so a gust is seen coming across a meadow, into
// the wood behind it and on through the crowns. xz: a spot in world space; t: TIME.
// Returns 0 (a lull) to 1 (the height of a gust).
float vista_gust(vec2 xz, float t) {
	float a = sin(dot(xz, vec2(0.047, 0.016)) - t * 0.42);
	float b = sin(dot(xz, vec2(0.019, 0.031)) - t * 0.23 + 1.7);
	float c = sin(dot(xz, vec2(0.11, -0.03)) - t * 0.9 + 0.6);
	return smoothstep(-0.2, 1.3, a + b * 0.7 + c * 0.25);
}

#[compute]
#version 450
// Droplet hydraulic erosion, one droplet per invocation. Heights are fixed point
// (normalised height * 2^20).
//
// The same seed has to give the same land every time, so droplets running side by side
// must not see each other's digging part-way through (which of them got there first
// would differ from run to run). A batch of droplets therefore only READS the heights and
// adds what it takes and leaves to a second buffer of changes (whole-number adds give
// the same sum in any order); a second pass (mode 1) then folds the changes into a fresh
// copy of the heights for the next batch. Batches are small against the map, so the
// droplets of one batch rarely meet; where they do (they all run down the same valleys),
// none of them saw the others dig, so together they may not cut a cell more than half-way
// down to its lowest neighbour, nor heap it above its highest.

layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;

layout(set = 0, binding = 0, std430) restrict readonly buffer Heights {
	int h[];
} hb;

layout(set = 0, binding = 1, std430) restrict buffer Changes {
	int d[];
} db;

layout(set = 0, binding = 2, std430) restrict writeonly buffer Next {
	int h[];
} nb;

layout(push_constant, std430) uniform Params {
	int size;
	int droplets;
	int offset;
	uint seed;
	float inertia;
	float cap_factor;
	float min_cap;
	float erode_speed;
	float deposit_speed;
	float evaporate;
	float gravity;
	int max_life;
	float scale;
	int mode;
	float pad1;
	float pad2;
} p;

uint pcg(uint v) {
	uint state = v * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return (word >> 22u) ^ word;
}

float rnd(inout uint s) {
	s = pcg(s);
	return float(s) / 4294967295.0;
}

float H(int k) {
	return float(hb.h[k]) / p.scale;
}

void main() {
	int id = int(gl_GlobalInvocationID.x);
	int e = p.size;
	if (p.mode == 1) {
		if (id < e * e) {
			int was = hb.h[id];
			int now = was + db.d[id];
			int x = id % e;
			int y = id / e;
			if (x > 0 && y > 0 && x < e - 1 && y < e - 1) {
				int lowest = min(min(hb.h[id - 1], hb.h[id + 1]), min(hb.h[id - e], hb.h[id + e]));
				int highest = max(max(hb.h[id - 1], hb.h[id + 1]), max(hb.h[id - e], hb.h[id + e]));
				int slack = int(p.scale * 0.00004);
				if (now < was) {
					now = max(now, was - max(was - lowest, 0) / 2 - slack);
				} else {
					now = min(now, max(was, highest) + slack);
				}
			}
			nb.h[id] = now;
			db.d[id] = 0;
		}
		return;
	}
	if (id >= p.droplets) {
		return;
	}
	uint s = pcg(uint(id + p.offset) ^ p.seed);
	float lim = float(e - 2);
	float px = 1.0 + rnd(s) * (lim - 1.0);
	float py = 1.0 + rnd(s) * (lim - 1.0);
	float dx = 0.0;
	float dy = 0.0;
	float speed = 1.0;
	float water = 1.0;
	float sed = 0.0;
	const int bo_x[9] = int[](-1, 0, 1, -1, 0, 1, -1, 0, 1);
	const int bo_y[9] = int[](-1, -1, -1, 0, 0, 0, 1, 1, 1);
	const float bw[9] = float[](0.05, 0.1, 0.05, 0.1, 0.4, 0.1, 0.05, 0.1, 0.05);
	for (int life = 0; life < p.max_life; life++) {
		int ix = int(px);
		int iy = int(py);
		float fx = px - float(ix);
		float fy = py - float(iy);
		int k = iy * e + ix;
		float h00 = H(k);
		float h10 = H(k + 1);
		float h01 = H(k + e);
		float h11 = H(k + e + 1);
		float gx = (h10 - h00) * (1.0 - fy) + (h11 - h01) * fy;
		float gy = (h01 - h00) * (1.0 - fx) + (h11 - h10) * fx;
		float hcur = h00 * (1.0 - fx) * (1.0 - fy) + h10 * fx * (1.0 - fy) + h01 * (1.0 - fx) * fy + h11 * fx * fy;
		dx = dx * p.inertia - gx * (1.0 - p.inertia);
		dy = dy * p.inertia - gy * (1.0 - p.inertia);
		float l = sqrt(dx * dx + dy * dy);
		if (l < 1e-6) {
			float a = rnd(s) * 6.2831853;
			dx = cos(a);
			dy = sin(a);
		} else {
			dx /= l;
			dy /= l;
		}
		px += dx;
		py += dy;
		if (px < 1.0 || py < 1.0 || px >= lim || py >= lim) {
			break;
		}
		int nix = int(px);
		int niy = int(py);
		float nfx = px - float(nix);
		float nfy = py - float(niy);
		int nk = niy * e + nix;
		float hnew = H(nk) * (1.0 - nfx) * (1.0 - nfy) + H(nk + 1) * nfx * (1.0 - nfy) + H(nk + e) * (1.0 - nfx) * nfy + H(nk + e + 1) * nfx * nfy;
		float dh = hnew - hcur;
		float cap = max(-dh * speed * water * p.cap_factor, p.min_cap);
		if (sed > cap || dh > 0.0) {
			float amt = dh > 0.0 ? min(dh, sed) : (sed - cap) * p.deposit_speed;
			sed -= amt;
			atomicAdd(db.d[k], int(amt * (1.0 - fx) * (1.0 - fy) * p.scale));
			atomicAdd(db.d[k + 1], int(amt * fx * (1.0 - fy) * p.scale));
			atomicAdd(db.d[k + e], int(amt * (1.0 - fx) * fy * p.scale));
			atomicAdd(db.d[k + e + 1], int(amt * fx * fy * p.scale));
		} else {
			float amt = min((cap - sed) * p.erode_speed, -dh);
			for (int b = 0; b < 9; b++) {
				int kk = (iy + bo_y[b]) * e + ix + bo_x[b];
				float take = min(amt * bw[b], max(H(kk), 0.0));
				atomicAdd(db.d[kk], -int(take * p.scale));
				sed += take;
			}
		}
		speed = sqrt(max(speed * speed - dh * p.gravity, 0.0));
		water *= (1.0 - p.evaporate);
	}
}

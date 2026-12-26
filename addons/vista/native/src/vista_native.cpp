// Vista Landscapes: the heavy grid maths, in C++ (see vista_native.h).
//
// A note on the arithmetic: GDScript keeps a PackedFloat32Array's values as 32-bit floats but
// works every expression in 64-bit doubles, rounding to 32 bits only when it stores. Every
// value read from a grid here is therefore read into a double first (`double v = a[k]`),
// sums are taken in the same order as in the GDScript, and the results are stored back as
// floats. Built with -ffp-contract=off, so no multiply-add is fused where GDScript does not.

#include "vista_native.h"

#include <godot_cpp/classes/fast_noise_lite.hpp>
#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector4.hpp>

#include <cmath>
#include <cstdint>
#include <vector>
#include <cstring>

using namespace godot;

// GDScript's minf, maxf, clampi and clampf, exactly (Godot's MIN, MAX and CLAMP).
static inline double g_minf(double a, double b) { return a < b ? a : b; }
static inline double g_maxf(double a, double b) { return a > b ? a : b; }
static inline double g_clampf(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }
static inline int g_clampi(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }

void VistaNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("erode", "h", "e", "seed", "strength", "quality"), &VistaNative::erode);
	ClassDB::bind_method(D_METHOD("distance_field", "seed_mask", "m", "cell", "carry_src", "carry_out"), &VistaNative::distance_field);
	ClassDB::bind_method(D_METHOD("blur", "src", "m", "radius"), &VistaNative::blur);
	ClassDB::bind_method(D_METHOD("blur_part", "src", "m", "radius", "j0", "j1", "c0", "c1"), &VistaNative::blur_part);
	ClassDB::bind_method(D_METHOD("grass_patch", "layer", "src", "x0", "z0", "s", "noise", "noise_w", "noise_h"), &VistaNative::grass_patch);
	ClassDB::bind_method(D_METHOD("grass_patches", "layer", "src", "origins", "s", "noise", "noise_w", "noise_h"), &VistaNative::grass_patches);
	ClassDB::bind_method(D_METHOD("share", "buf", "which", "count"), &VistaNative::share);
	ClassDB::bind_method(D_METHOD("heights_at", "h", "n", "size", "points"), &VistaNative::heights_at);
	ClassDB::bind_method(D_METHOD("normals_at", "h", "n", "size", "points"), &VistaNative::normals_at);
	ClassDB::bind_method(D_METHOD("raycast", "h", "n", "size", "from", "dir", "max_dist"), &VistaNative::raycast);
	ClassDB::bind_method(D_METHOD("weigh", "p", "j0", "j1", "i0", "i1"), &VistaNative::weigh);
	ClassDB::bind_method(D_METHOD("version"), &VistaNative::version);
}

// ------------------------------------------------------------------ erosion
// VistaHeightfield._erode, line for line.
PackedFloat32Array VistaNative::erode(const PackedFloat32Array &p_h, int e, int64_t seed, double strength, int quality) const {
	PackedFloat32Array out = p_h;
	const int64_t count = out.size();
	if (count < int64_t(e) * int64_t(e) || e < 4) {
		return out;
	}
	float *h = out.ptrw();
	double lo = INFINITY;
	double hi = -INFINITY;
	for (int64_t k = 0; k < count; k++) {
		const double v = h[k];
		lo = g_minf(lo, v);
		hi = g_maxf(hi, v);
	}
	const double scale = g_maxf(hi - lo, 1.0);
	for (int64_t k = 0; k < count; k++) {
		const double v = h[k];
		h[k] = float((v - lo) / scale);
	}

	static const double share[3] = { 0.35, 0.7, 1.0 };
	const int64_t droplets = int64_t(double(int64_t(e) * int64_t(e)) * share[g_clampi(quality, 0, 2)] * g_clampf(strength, 0.0, 1.5));
	const double inertia = 0.05;
	const double cap_factor = 4.0;
	const double min_cap = 0.01;
	const double erode_speed = 0.3;
	const double deposit_speed = 0.3;
	const double evaporate = 0.015;
	const double gravity = 4.0;
	const int max_life = 32;
	Ref<RandomNumberGenerator> rng;
	rng.instantiate();
	// (GDScript's int arithmetic wraps on 64 bits)
	rng->set_seed(uint64_t(seed) * 31u + 7u);
	const int bo[9] = { -e - 1, -e, -e + 1, -1, 0, 1, e - 1, e, e + 1 };
	const double bw[9] = { 0.05, 0.1, 0.05, 0.1, 0.4, 0.1, 0.05, 0.1, 0.05 };
	const double lim = double(e - 2);

	for (int64_t d = 0; d < droplets; d++) {
		double px = rng->randf_range(1.0, lim);
		double py = rng->randf_range(1.0, lim);
		double dx = 0.0;
		double dy = 0.0;
		double speed = 1.0;
		double water = 1.0;
		double sed = 0.0;
		for (int life = 0; life < max_life; life++) {
			const int ix = int(px);
			const int iy = int(py);
			const double fx = px - ix;
			const double fy = py - iy;
			const int k = iy * e + ix;
			const double h00 = h[k];
			const double h10 = h[k + 1];
			const double h01 = h[k + e];
			const double h11 = h[k + e + 1];
			const double gx = (h10 - h00) * (1.0 - fy) + (h11 - h01) * fy;
			const double gy = (h01 - h00) * (1.0 - fx) + (h11 - h10) * fx;
			const double hcur = h00 * (1.0 - fx) * (1.0 - fy) + h10 * fx * (1.0 - fy) + h01 * (1.0 - fx) * fy + h11 * fx * fy;
			dx = dx * inertia - gx * (1.0 - inertia);
			dy = dy * inertia - gy * (1.0 - inertia);
			const double l = std::sqrt(dx * dx + dy * dy);
			if (l < 1e-6) {
				// (the engine's own cos and sin, as GDScript calls them)
				const double a = double(rng->randf()) * 6.283185307179586476925286766559;
				dx = UtilityFunctions::cos(a);
				dy = UtilityFunctions::sin(a);
			} else {
				dx /= l;
				dy /= l;
			}
			px += dx;
			py += dy;
			if (px < 1.0 || py < 1.0 || px >= lim || py >= lim) {
				break;
			}
			const int nix = int(px);
			const int niy = int(py);
			const double nfx = px - nix;
			const double nfy = py - niy;
			const int nk = niy * e + nix;
			const double n00 = h[nk];
			const double n10 = h[nk + 1];
			const double n01 = h[nk + e];
			const double n11 = h[nk + e + 1];
			const double hnew = n00 * (1.0 - nfx) * (1.0 - nfy) + n10 * nfx * (1.0 - nfy) + n01 * (1.0 - nfx) * nfy + n11 * nfx * nfy;
			const double dh = hnew - hcur;
			const double cap = g_maxf(-dh * speed * water * cap_factor, min_cap);
			if (sed > cap || dh > 0.0) {
				const double amt = dh > 0.0 ? g_minf(dh, sed) : (sed - cap) * deposit_speed;
				sed -= amt;
				h[k] = float(double(h[k]) + amt * (1.0 - fx) * (1.0 - fy));
				h[k + 1] = float(double(h[k + 1]) + amt * fx * (1.0 - fy));
				h[k + e] = float(double(h[k + e]) + amt * (1.0 - fx) * fy);
				h[k + e + 1] = float(double(h[k + e + 1]) + amt * fx * fy);
			} else {
				const double amt = g_minf((cap - sed) * erode_speed, -dh);
				for (int b = 0; b < 9; b++) {
					const int kk = k + bo[b];
					const double take = g_minf(amt * bw[b], double(h[kk]));
					h[kk] = float(double(h[kk]) - take);
					sed += take;
				}
			}
			speed = std::sqrt(g_maxf(speed * speed - dh * gravity, 0.0));
			water *= (1.0 - evaporate);
		}
	}

	// one light smoothing pass to remove droplet speckle
	// (a real copy: a duplicated Packed array shares its buffer until written, and the
	// writes below go through a raw pointer, which would change both)
	std::vector<float> src_v(h, h + count);
	const float *src = src_v.data();
	for (int j = 1; j < e - 1; j++) {
		for (int i = 1; i < e - 1; i++) {
			const int k = j * e + i;
			const double c = src[k];
			const double l = src[k - 1];
			const double r = src[k + 1];
			const double u = src[k - e];
			const double w = src[k + e];
			h[k] = float(c * 0.6 + (l + r + u + w) * 0.1);
		}
	}
	for (int64_t k = 0; k < count; k++) {
		const double v = h[k];
		h[k] = float(v * scale + lo);
	}
	return out;
}

// ------------------------------------------------------------------ distance field
// VistaMasks.distance_field, line for line (two chamfer passes; `carry` takes along, for each
// cell, the value at the seed cell it is nearest to).
Array VistaNative::distance_field(const PackedByteArray &p_seed_mask, int m, double cell, const PackedFloat32Array &p_carry_src, const PackedFloat32Array &p_carry_out) const {
	Array res;
	PackedFloat32Array d_arr;
	d_arr.resize(int64_t(m) * m);
	PackedFloat32Array co_arr = p_carry_out;
	const bool carry = !p_carry_src.is_empty() && p_carry_src.size() >= int64_t(m) * m && co_arr.size() >= int64_t(m) * m;
	if (p_seed_mask.size() < int64_t(m) * m) {
		res.append(d_arr);
		res.append(co_arr);
		return res;
	}
	float *d = d_arr.ptrw();
	float *co = carry ? co_arr.ptrw() : nullptr;
	const float *cs = carry ? p_carry_src.ptr() : nullptr;
	const uint8_t *seed = p_seed_mask.ptr();
	const int64_t mm = int64_t(m) * m;
	for (int64_t k = 0; k < mm; k++) {
		if (seed[k] > 0) {
			d[k] = 0.0f;
			if (carry) {
				co[k] = cs[k];
			}
		} else {
			d[k] = float(1e9);
		}
	}
	const double a = cell;
	const double b = cell * 1.41421;
	for (int j = 0; j < m; j++) {
		for (int i = 0; i < m; i++) {
			const int k = j * m + i;
			double v = d[k];
			if (i > 0 && double(d[k - 1]) + a < v) {
				v = double(d[k - 1]) + a;
				if (carry) co[k] = co[k - 1];
			}
			if (j > 0) {
				if (double(d[k - m]) + a < v) {
					v = double(d[k - m]) + a;
					if (carry) co[k] = co[k - m];
				}
				if (i > 0 && double(d[k - m - 1]) + b < v) {
					v = double(d[k - m - 1]) + b;
					if (carry) co[k] = co[k - m - 1];
				}
				if (i < m - 1 && double(d[k - m + 1]) + b < v) {
					v = double(d[k - m + 1]) + b;
					if (carry) co[k] = co[k - m + 1];
				}
			}
			d[k] = float(v);
		}
	}
	for (int j = m - 1; j >= 0; j--) {
		for (int i = m - 1; i >= 0; i--) {
			const int k = j * m + i;
			double v = d[k];
			if (i < m - 1 && double(d[k + 1]) + a < v) {
				v = double(d[k + 1]) + a;
				if (carry) co[k] = co[k + 1];
			}
			if (j < m - 1) {
				if (double(d[k + m]) + a < v) {
					v = double(d[k + m]) + a;
					if (carry) co[k] = co[k + m];
				}
				if (i < m - 1 && double(d[k + m + 1]) + b < v) {
					v = double(d[k + m + 1]) + b;
					if (carry) co[k] = co[k + m + 1];
				}
				if (i > 0 && double(d[k + m - 1]) + b < v) {
					v = double(d[k + m - 1]) + b;
					if (carry) co[k] = co[k + m - 1];
				}
			}
			d[k] = float(v);
		}
	}
	res.append(d_arr);
	res.append(co_arr);
	return res;
}

// ------------------------------------------------------------------ blur
// VistaMasks.blur, line for line.
PackedFloat32Array VistaNative::blur(const PackedFloat32Array &p_src, int m, int radius) const {
	if (radius <= 0) {
		return p_src.duplicate();
	}
	const int64_t mm = int64_t(m) * m;
	PackedFloat32Array out_arr;
	out_arr.resize(mm);
	if (p_src.size() < mm) {
		return out_arr;
	}
	PackedFloat32Array tmp_arr;
	tmp_arr.resize(mm);
	const float *src = p_src.ptr();
	float *tmp = tmp_arr.ptrw();
	float *out = out_arr.ptrw();
	const double inv = 1.0 / double(radius * 2 + 1);
	for (int j = 0; j < m; j++) {
		const int row = j * m;
		double acc = 0.0;
		for (int o = -radius; o < radius + 1; o++) {
			acc += double(src[row + g_clampi(o, 0, m - 1)]);
		}
		for (int i = 0; i < m; i++) {
			tmp[row + i] = float(acc * inv);
			acc += double(src[row + g_clampi(i + radius + 1, 0, m - 1)]) - double(src[row + g_clampi(i - radius, 0, m - 1)]);
		}
	}
	for (int i = 0; i < m; i++) {
		double acc = 0.0;
		for (int o = -radius; o < radius + 1; o++) {
			acc += double(tmp[g_clampi(o, 0, m - 1) * m + i]);
		}
		for (int j = 0; j < m; j++) {
			out[j * m + i] = float(acc * inv);
			acc += double(tmp[g_clampi(j + radius + 1, 0, m - 1) * m + i]) - double(tmp[g_clampi(j - radius, 0, m - 1) * m + i]);
		}
	}
	return out_arr;
}

// VistaMasks.blur_part, line for line.
PackedFloat32Array VistaNative::blur_part(const PackedFloat32Array &p_src, int m, int radius, int j0, int j1, int c0, int c1) const {
	const int wc = c1 - c0;
	const int t0 = j0 - radius > 0 ? j0 - radius : 0;
	const int t1 = j1 + radius + 1 < m ? j1 + radius + 1 : m;
	PackedFloat32Array out_arr;
	if (wc <= 0 || j1 <= j0 || p_src.size() < int64_t(m) * m) {
		out_arr.resize(wc > 0 && j1 > j0 ? int64_t(j1 - j0) * wc : 0);
		return out_arr;
	}
	PackedFloat32Array tmp_arr;
	tmp_arr.resize(int64_t(t1 - t0) * wc);
	out_arr.resize(int64_t(j1 - j0) * wc);
	const float *src = p_src.ptr();
	float *tmp = tmp_arr.ptrw();
	float *out = out_arr.ptrw();
	const double inv = 1.0 / double(radius * 2 + 1);
	for (int j = t0; j < t1; j++) {
		const int row = j * m;
		const int trow = (j - t0) * wc;
		double acc = 0.0;
		for (int o = c0 - radius; o < c0 + radius + 1; o++) {
			acc += double(src[row + g_clampi(o, 0, m - 1)]);
		}
		for (int i = c0; i < c1; i++) {
			tmp[trow + i - c0] = float(acc * inv);
			acc += double(src[row + g_clampi(i + radius + 1, 0, m - 1)]) - double(src[row + g_clampi(i - radius, 0, m - 1)]);
		}
	}
	for (int i = 0; i < wc; i++) {
		double acc = 0.0;
		for (int o = j0 - radius; o < j0 + radius + 1; o++) {
			acc += double(tmp[(g_clampi(o, 0, m - 1) - t0) * wc + i]);
		}
		for (int j = j0; j < j1; j++) {
			out[(j - j0) * wc + i] = float(acc * inv);
			acc += double(tmp[(g_clampi(j + radius + 1, 0, m - 1) - t0) * wc + i]) - double(tmp[(g_clampi(j - radius, 0, m - 1) - t0) * wc + i]);
		}
	}
	return out_arr;
}

// ------------------------------------------------------------------ grass patches
// Godot's lerpf.
static inline double g_lerp(double a, double b, double t) { return a + (b - a) * t; }

// VistaGrassField._hash (with the engine's own sin, as GDScript calls it).
static inline double gp_hash(double x, double y) {
	const double v = UtilityFunctions::sin(x * 127.1 + y * 311.7) * 43758.5453;
	return v - std::floor(v);
}

// VistaGrassField._smooth.
static inline double gp_smooth(double a, double b, double x) {
	const double t = g_clampf((x - a) / (b - a), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

// VistaGrassField._rgba: a Color holds 32-bit floats.
static inline void gp_rgba(const uint8_t *px, int m, double u, double v, float out[4]) {
	const double fx = g_clampf(u * m - 0.5, 0.0, m - 1.0);
	const double fz = g_clampf(v * m - 0.5, 0.0, m - 1.0);
	const int i = int(fx) < m - 2 ? int(fx) : m - 2;
	const int j = int(fz) < m - 2 ? int(fz) : m - 2;
	const double tx = fx - i;
	const double tz = fz - j;
	const int k00 = (j * m + i) * 4;
	const int k01 = k00 + 4;
	const int k10 = k00 + m * 4;
	const int k11 = k10 + 4;
	const double w00 = (1.0 - tx) * (1.0 - tz);
	const double w01 = tx * (1.0 - tz);
	const double w10 = (1.0 - tx) * tz;
	const double w11 = tx * tz;
	for (int c = 0; c < 4; c++) {
		out[c] = float((double(px[k00 + c]) * w00 + double(px[k01 + c]) * w01 + double(px[k10 + c]) * w10 + double(px[k11 + c]) * w11) / 255.0);
	}
}

// VistaGrassField._r8.
static inline double gp_r8(const uint8_t *px, int m, double u, double v) {
	const double fx = g_clampf(u * m - 0.5, 0.0, m - 1.0);
	const double fz = g_clampf(v * m - 0.5, 0.0, m - 1.0);
	const int i = int(fx) < m - 2 ? int(fx) : m - 2;
	const int j = int(fz) < m - 2 ? int(fz) : m - 2;
	const double tx = fx - i;
	const double tz = fz - j;
	const int k = j * m + i;
	return g_lerp(g_lerp(px[k], px[k + 1], tx), g_lerp(px[k + m], px[k + m + 1], tx), tz) / 255.0;
}

static inline int g_posmod(int a, int b) {
	int v = a % b;
	if ((v < 0 && b > 0) || (v > 0 && b < 0)) {
		v += b;
	}
	return v;
}

// VistaGrassField._noise.
static inline double gp_noise(const uint8_t *px, int w, int hh, double u, double v, int ch) {
	if (w <= 0) {
		return 0.5;
	}
	const double fx = u * w - 0.5;
	const double fz = v * hh - 0.5;
	const int i = int(std::floor(fx));
	const int j = int(std::floor(fz));
	const double tx = fx - i;
	const double tz = fz - j;
	const int i0 = g_posmod(i, w);
	const int i1 = g_posmod(i + 1, w);
	const int j0 = g_posmod(j, hh) * w;
	const int j1 = g_posmod(j + 1, hh) * w;
	return g_lerp(g_lerp(px[(j0 + i0) * 4 + ch], px[(j0 + i1) * 4 + ch], tx),
				   g_lerp(px[(j1 + i0) * 4 + ch], px[(j1 + i1) * 4 + ch], tx), tz) /
			255.0;
}

// VistaGrassField._pack2.
static inline double gp_pack2(double a, double b) {
	return std::floor(g_clampf(a, 0.0, 1.0) * 255.0 + 0.5) * 256.0 + std::floor(g_clampf(b, 0.0, 1.0) * 255.0 + 0.5);
}

// VistaHeightfield.sample.
static inline double hf_sample(const float *h, int n, double size, double x, double z) {
	const double sp = size / double(n - 1);
	const double fx = g_clampf((x + size * 0.5) / sp, 0.0, n - 1.001);
	const double fz = g_clampf((z + size * 0.5) / sp, 0.0, n - 1.001);
	const int i = int(fx);
	const int j = int(fz);
	const double tx = fx - i;
	const double tz = fz - j;
	const int k = j * n + i;
	const double a = g_lerp(h[k], h[k + 1], tx);
	const double b = g_lerp(h[k + n], h[k + n + 1], tx);
	return g_lerp(a, b, tz);
}

// ------------------------------------------------------------------ the land past the edge
// VistaEdge's keep(), height() and river_at() (vista_edge.gd), line for line: the ground
// that carries on beyond the map, which the patches of grass and plants out there stand on.

// Godot's smoothstep.
static inline double g_smoothstep(double from, double to, double x) {
	bool same = from == to;
	if (!same) {
		double tol = 0.00001 * std::abs(from);
		if (tol < 0.00001) {
			tol = 0.00001;
		}
		same = std::abs(from - to) < tol;
	}
	if (same) {
		if (from <= to) {
			return x <= from ? 0.0 : 1.0;
		}
		return x <= to ? 1.0 : 0.0;
	}
	const double t = g_clampf((x - from) / (to - from), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

struct EdgeRiver {
	double x, z, dx, dz, y, slope, half, depth;
};

struct EdgeData {
	bool on = false;
	double size = 512.0;
	int n = 513;
	double mean = 40.0, relief = 30.0, rise = 0.015, rough = 0.5, reach = 0.0, water = -100000.0, back = 16.0, river_len = 120.0;
	int lod_soft = 5;
	std::vector<PackedFloat32Array> level_keep;
	std::vector<const float *> levels;
	std::vector<int> dims;
	std::vector<PackedByteArray> noise_keep;
	std::vector<const uint8_t *> noise;
	int noise_w = 0, noise_h = 0;
	std::vector<EdgeRiver> rivers;
};

// VistaEdge.native_data(), read once a patch.
static void edge_read(const Dictionary &D, EdgeData &E) {
	if (D.is_empty()) {
		return;
	}
	E.size = D["size"];
	E.n = D["n"];
	E.mean = D["mean"];
	E.relief = D["relief"];
	E.rise = D["rise"];
	E.rough = D["rough"];
	E.reach = D["reach"];
	E.water = D["water"];
	E.lod_soft = D["lod_soft"];
	E.back = D["back"];
	E.river_len = D["river_len"];
	const Array levels = D["levels"];
	const PackedInt32Array dims = D["dims"];
	if (levels.size() == 0 || levels.size() != dims.size()) {
		return;
	}
	for (int64_t i = 0; i < levels.size(); i++) {
		PackedFloat32Array lv = levels[i];
		const int w = dims[i];
		if (lv.size() < int64_t(w) * w) {
			return;
		}
		E.level_keep.push_back(lv);
		E.dims.push_back(w);
	}
	for (size_t i = 0; i < E.level_keep.size(); i++) {
		E.levels.push_back(E.level_keep[i].ptr());
	}
	E.noise_w = D["noise_w"];
	E.noise_h = D["noise_h"];
	const Array noise = D["noise"];
	for (int64_t i = 0; i < noise.size(); i++) {
		PackedByteArray nz = noise[i];
		const int w = g_maxf(E.noise_w >> int(i), 1);
		const int hh = g_maxf(E.noise_h >> int(i), 1);
		if (nz.size() < int64_t(w) * hh * 4) {
			E.noise_w = 0;
			break;
		}
		E.noise_keep.push_back(nz);
	}
	for (size_t i = 0; i < E.noise_keep.size(); i++) {
		E.noise.push_back(E.noise_keep[i].ptr());
	}
	if (E.noise.empty()) {
		E.noise_w = 0;
	}
	const Array rivers = D["rivers"];
	for (int64_t i = 0; i < rivers.size(); i++) {
		const PackedFloat64Array r = rivers[i];
		if (r.size() >= 8) {
			E.rivers.push_back({ r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7] });
		}
	}
	if (E.lod_soft < 0 || E.lod_soft >= int(E.dims.size())) {
		return;
	}
	E.on = true;
}

// VistaEdge.keep.
static inline double edge_keep(const EdgeData &E, double x, double z, double o) {
	if (E.reach <= 0.0) {
		return 0.0;
	}
	const double wob = UtilityFunctions::sin(x * 0.031 + 1.3) * UtilityFunctions::sin(z * 0.027 + 0.4) * 0.6 + UtilityFunctions::sin((x + z) * 0.011 + 2.1) * 0.4;
	return 1.0 - g_smoothstep(0.25, 1.0, o / E.reach + wob * 0.28);
}

// VistaEdge._level.
static inline double edge_level(const EdgeData &E, int l, double x, double z) {
	const int w = E.dims[l];
	const float *lv = E.levels[l];
	double u = ((x + E.size * 0.5) / E.size * double(E.n - 1) / double(E.n) + 0.5 / double(E.n)) * w - 0.5;
	double v = ((z + E.size * 0.5) / E.size * double(E.n - 1) / double(E.n) + 0.5 / double(E.n)) * w - 0.5;
	u = g_clampf(u, 0.0, w - 1.0);
	v = g_clampf(v, 0.0, w - 1.0);
	if (w < 2) {
		return lv[0];
	}
	const int i = int(u) < w - 2 ? int(u) : w - 2;
	const int j = int(v) < w - 2 ? int(v) : w - 2;
	const double tx = u - i;
	const double tz = v - j;
	const int k = j * w + i;
	return g_lerp(g_lerp(lv[k], lv[k + 1], tx), g_lerp(lv[k + w], lv[k + w + 1], tx), tz);
}

// VistaEdge._level_smooth.
static inline double edge_level_smooth(const EdgeData &E, int l, double x, double z) {
	const int w = E.dims[l];
	const float *lv = E.levels[l];
	const double u = ((x + E.size * 0.5) / E.size * double(E.n - 1) / double(E.n) + 0.5 / double(E.n)) * w - 0.5;
	const double v = ((z + E.size * 0.5) / E.size * double(E.n - 1) / double(E.n) + 0.5 / double(E.n)) * w - 0.5;
	const int i = int(std::floor(u));
	const int j = int(std::floor(v));
	const double f = u - i;
	const double g = v - j;
	const double f2 = f * f;
	const double f3 = f2 * f;
	const double g2 = g * g;
	const double g3 = g2 * g;
	const double wx[4] = { (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0, (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0, (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0, f3 / 6.0 };
	const double wz[4] = { (1.0 - 3.0 * g + 3.0 * g2 - g3) / 6.0, (4.0 - 6.0 * g2 + 3.0 * g3) / 6.0, (1.0 + 3.0 * g + 3.0 * g2 - 3.0 * g3) / 6.0, g3 / 6.0 };
	double acc = 0.0;
	for (int b = 0; b < 4; b++) {
		const int row = g_clampi(j - 1 + b, 0, w - 1) * w;
		double line = 0.0;
		for (int a = 0; a < 4; a++) {
			line += double(lv[row + g_clampi(i - 1 + a, 0, w - 1)]) * wx[a];
		}
		acc += line * wz[b];
	}
	return acc;
}

// VistaEdge._noise_at.
static inline double edge_noise(const EdgeData &E, double u, double v, int channel, int level) {
	if (E.noise_w <= 0) {
		return 0.5;
	}
	const int l = level < int(E.noise.size()) - 1 ? level : int(E.noise.size()) - 1;
	const int w = (E.noise_w >> l) > 1 ? (E.noise_w >> l) : 1;
	const int hh = (E.noise_h >> l) > 1 ? (E.noise_h >> l) : 1;
	const uint8_t *px = E.noise[l];
	const double fx = u * w - 0.5;
	const double fz = v * hh - 0.5;
	const int i = int(std::floor(fx));
	const int j = int(std::floor(fz));
	const double tx = fx - i;
	const double tz = fz - j;
	const int i0 = g_posmod(i, w);
	const int i1 = g_posmod(i + 1, w);
	const int j0 = g_posmod(j, hh) * w;
	const int j1 = g_posmod(j + 1, hh) * w;
	const double a = g_lerp(px[(j0 + i0) * 4 + channel], px[(j0 + i1) * 4 + channel], tx);
	const double b = g_lerp(px[(j1 + i0) * 4 + channel], px[(j1 + i1) * 4 + channel], tx);
	return g_lerp(a, b, tz) / 255.0;
}

// VistaEdge.river_at: out = [metres from the middle line, water height, half width, which].
static inline void edge_river_at(const EdgeData &E, double x, double z, double out[4]) {
	out[0] = 1.0e6;
	out[1] = 0.0;
	out[2] = 1.0;
	out[3] = 0.0;
	const double t_end = E.river_len * 0.85;
	const double t_flat = E.river_len * 0.62;
	for (size_t k = 0; k < E.rivers.size(); k++) {
		const EdgeRiver &o = E.rivers[k];
		const double rx = x - o.x;
		const double rz = z - o.z;
		const double t = rx * o.dx + rz * o.dz;
		const double tc = g_clampf(t, 0.0, t_end);
		const double wind = 7.0 * UtilityFunctions::sin(tc / 30.0) * g_smoothstep(0.0, 30.0, tc);
		double d;
		if (t >= 0.0 && t <= t_end) {
			d = std::abs(-rx * o.dz + rz * o.dx - wind);
		} else {
			// (Vector2.length: 32-bit components, as the GDScript's Vector2 holds them)
			const float vx = float(rx - o.dx * tc + o.dz * wind);
			const float vz = float(rz - o.dz * tc - o.dx * wind);
			d = double(std::sqrt(vx * vx + vz * vz));
		}
		if (d < out[0]) {
			out[0] = d;
			out[1] = o.y + o.slope * g_minf(tc, t_flat);
			out[2] = o.half * (1.0 + 2.2 * g_smoothstep(t_flat, t_end, tc));
			out[3] = double(k);
		}
	}
}

// VistaEdge._river_cut.
static inline double edge_river_cut(const EdgeData &E, double h, const double rv[4], double o) {
	const double d = rv[0];
	const double half_w = rv[2];
	const double depth = E.rivers[size_t(rv[3])].depth;
	const double vale = rv[1] + 0.8 + g_maxf(d - half_w - 0.22 * depth, 0.0) * 0.14;
	h = g_lerp(h, g_minf(h, vale), (1.0 - g_smoothstep(45.0, 120.0, d)) * g_smoothstep(0.0, 50.0, o));
	const double span = half_w * 3.4 + 8.0;
	if (d >= span) {
		return h;
	}
	const double bed = rv[1] - depth * 0.82;
	const double u = d / half_w;
	const double target = d < half_w ? bed + depth * 0.75 * u * u : bed + depth * 0.75 + (d - half_w) * 0.32;
	h -= g_maxf(h - target, 0.0) * (1.0 - g_smoothstep(span * 0.7, span, d));
	const double line = half_w + 0.22 * depth;
	h += g_maxf(g_minf(target, rv[1] + 0.4) - h, 0.0) * (1.0 - g_smoothstep(line + 2.0, line + 8.0, d));
	return h;
}

// VistaEdge.height.
static double edge_height(const EdgeData &E, double x, double z) {
	const double hf = E.size * 0.5;
	const double ox = g_maxf(std::abs(x) - hf, 0.0);
	const double oz = g_maxf(std::abs(z) - hf, 0.0);
	const double o = std::sqrt(ox * ox + oz * oz);
	if (o <= 0.0) {
		return edge_level(E, 0, x, z);
	}
	const double e = E.size / double(E.n - 1);
	const double pcx = g_clampf(x, -hf, hf);
	const double pcz = g_clampf(z, -hf, hf);
	const double dx = (x - pcx) / o;
	const double dz = (z - pcz) / o;
	const double pmx = g_clampf(pcx - dx * o, -hf, hf);
	const double pmz = g_clampf(pcz - dz * o, -hf, hf);
	const double lod = g_minf(0.5 * UtilityFunctions::log(1.0 + o * o / (4.0 * e * e)) / UtilityFunctions::log(2.0), double(E.lod_soft));
	const int last = int(E.dims.size()) - 1;
	const int l0 = int(lod) < last ? int(lod) : last;
	const int l1 = l0 + 1 < last ? l0 + 1 : last;
	double detail = g_lerp(edge_level(E, l0, pmx, pmz), edge_level(E, l1, pmx, pmz), lod - l0);
	const double smooth_w = g_smoothstep(1.0, 2.5, lod);
	if (smooth_w > 0.0) {
		const double even = g_lerp(edge_level_smooth(E, l0, pmx, pmz), edge_level_smooth(E, l0 + 1 < E.lod_soft ? l0 + 1 : E.lod_soft, pmx, pmz), lod - l0);
		detail = g_lerp(detail, even, smooth_w);
	}
	const double s0 = edge_level_smooth(E, E.lod_soft, pcx - dx * E.back, pcz - dz * E.back);
	const double s1 = edge_level_smooth(E, E.lod_soft, g_clampf(pmx - dx * E.back, -hf, hf), g_clampf(pmz - dz * E.back, -hf, hf));
	const double near_h = detail + 2.0 * (s0 - s1) * UtilityFunctions::exp(-o / 90.0);
	const double nz = edge_noise(E, x / 900.0, z / 900.0, 0, 3) * 0.7 + edge_noise(E, x / 260.0, z / 260.0, 1, 4) * 0.3;
	const double far_h = E.mean + (nz - 0.45) * E.relief * 2.0;
	double bump = (edge_noise(E, x / 150.0, z / 150.0, 2, 5) - 0.5) * 3.0 + (edge_noise(E, x / 47.0, z / 47.0, 3, 6) - 0.5) * 1.3 * (1.0 - g_smoothstep(120.0, 220.0, o));
	bump += (0.5 - std::abs(2.0 * edge_noise(E, x / 110.0 + 0.31, z / 110.0 + 0.31, 0, 5) - 1.0)) * 4.0 * g_smoothstep(1.0, 4.0, E.rough);
	double hh = g_lerp(near_h, far_h, g_smoothstep(0.0, 350.0, o)) + o * E.rise + bump * E.rough * g_smoothstep(8.0, 70.0, o);
	if (!E.rivers.empty()) {
		double rv[4];
		edge_river_at(E, x, z, rv);
		hh = edge_river_cut(E, hh, rv, o);
	}
	if (E.water < -99999.0) {
		return hh;
	}
	const double stray = (UtilityFunctions::sin(x * 0.013 + 0.7) * UtilityFunctions::sin(z * 0.017 + 1.9) + 0.5 * UtilityFunctions::sin((x - z) * 0.031)) * o * 0.6;
	const double bed = edge_level_smooth(E, E.lod_soft, g_clampf(pcx - dx * E.back - dz * stray, -hf, hf), g_clampf(pcz - dz * E.back + dx * stray, -hf, hf));
	return g_lerp(hh, g_minf(hh, bed), g_smoothstep(0.0, 2.0, E.water - bed));
}

// VistaGrassField.patch, line for line. The clumps past the map's edge stand on the land
// VistaEdge draws there (S["edge_data"]); without it they are left out, as before version 3.
// What a patch reads, taken out of the layer's and the map's dictionaries once: a batch of
// patches (grass_patches) shares it, where one patch at a time read it over for each.
struct PatchCtx {
	bool ok = false;
	double sp = 1.0, salt_x = 0.0, salt_y = 0.0;
	bool plant = false;
	PackedFloat32Array h_arr;
	PackedByteArray s0_arr, s1_arr, ed_arr, holes_arr, noise_arr;
	int n = 0, m = 0, hole_m = 0, noise_w = 0, noise_h = 0;
	double size = 0.0, water = 0.0, density = 0.0, pdens = 0.0;
	Vector4 w0, w1, wk;
	double most = 0.0, steep_a = 1.0, steep_b = 1.6;
	bool have_holes = false;
	EdgeData E;
};

static void patch_ctx_read(const Dictionary &L, const Dictionary &S, const PackedByteArray &p_noise, int noise_w, int noise_h, PatchCtx &C) {
	C.sp = L["step"];
	const Vector2 salt = L["salt"];
	C.salt_x = salt.x;
	C.salt_y = salt.y;
	C.plant = int(L["kind"]) == 1;
	C.h_arr = S["h"];
	C.n = S["n"];
	C.size = S["size"];
	C.m = S["m"];
	C.s0_arr = S["s0"];
	C.s1_arr = S["s1"];
	C.ed_arr = S["ed"];
	C.holes_arr = S.get("holes", PackedByteArray());
	C.hole_m = S.get("hole_m", 0);
	C.water = S["water"];
	C.density = S["density"];
	C.pdens = S["plant_density"];
	C.noise_arr = p_noise;
	C.noise_w = noise_w;
	C.noise_h = noise_h;
	const Dictionary P = L.get("plant", Dictionary());
	C.w0 = P.get("w0", Vector4());
	C.w1 = P.get("w1", Vector4());
	C.wk = P.get("wk", Vector4());
	const double sway = P.get("sway", 0.0);
	C.most = C.density;
	if (C.plant) {
		C.most = (g_maxf(g_maxf(C.w0.x, C.w0.y), g_maxf(C.w0.z, C.w0.w)) + g_maxf(g_maxf(C.w1.x, C.w1.y), g_maxf(C.w1.z, C.w1.w)) + double(C.wk.x) + double(C.wk.y) + double(C.wk.z)) * C.sp * C.sp * C.pdens;
	}
	C.steep_a = sway > 0.05 ? 0.55 : 1.0;
	C.steep_b = sway > 0.05 ? 0.85 : 1.6;
	C.have_holes = C.hole_m > 1 && C.holes_arr.size() == int64_t(C.hole_m) * C.hole_m;
	edge_read(S.get("edge_data", Dictionary()), C.E);
	const int64_t mm = int64_t(C.m) * C.m * 4;
	C.ok = C.n > 1 && C.h_arr.size() >= int64_t(C.n) * C.n && C.ed_arr.size() >= mm && C.s0_arr.size() >= mm && C.s1_arr.size() >= mm;
}

// One patch's clumps, 16 floats each, added to buf; ylo and yhi take in their ground.
static void patch_core(const PatchCtx &C, double x0, double z0, double s, std::vector<float> &buf, double &ylo, double &yhi) {
	const double sp = C.sp;
	const double salt_x = C.salt_x;
	const double salt_y = C.salt_y;
	const bool plant = C.plant;
	const int n = C.n;
	const double size = C.size;
	const int m = C.m;
	const int hole_m = C.hole_m;
	const double water = C.water;
	const double density = C.density;
	const double pdens = C.pdens;
	const float *h = C.h_arr.ptr();
	const uint8_t *s0px = C.s0_arr.ptr();
	const uint8_t *s1px = C.s1_arr.ptr();
	const uint8_t *edpx = C.ed_arr.ptr();
	const uint8_t *holes = C.holes_arr.ptr();
	const uint8_t *noise = C.noise_arr.ptr();
	const int noise_w = C.noise_w;
	const int noise_h = C.noise_h;
	const double hf = size * 0.5;
	const double e = size / double(n - 1);
	const double uvk = double(n - 1) / double(n) / size;
	const double uvb = 0.5 / double(n);
	const Vector4 w0 = C.w0;
	const Vector4 w1 = C.w1;
	const Vector4 wk = C.wk;
	const double most = C.most;
	const double steep_a = C.steep_a;
	const double steep_b = C.steep_b;
	const int i0 = int(std::ceil(x0 / sp));
	const int i1 = int(std::ceil((x0 + s) / sp));
	const int j0 = int(std::ceil(z0 / sp));
	const int j1 = int(std::ceil((z0 + s) / sp));
	const bool have_holes = C.have_holes;
	const EdgeData &E = C.E;
	for (int cj = j0; cj < j1; cj++) {
		for (int ci = i0; ci < i1; ci++) {
			const double cx = double(ci);
			const double cz = double(cj);
			const double h3 = gp_hash(cx + 41.7 + salt_x, cz + 41.7 + salt_y);
			if (h3 >= most) {
				continue;
			}
			const double h1 = gp_hash(cx + salt_x, cz + salt_y);
			const double h2 = gp_hash(cx + 17.3 + salt_x, cz + 17.3 + salt_y);
			const double px = cx * sp + (h1 - 0.5) * sp * 0.95;
			const double pz = cz * sp + (h2 - 0.5) * sp * 0.95;
			const double ox = g_maxf(std::abs(px) - hf, 0.0);
			const double oz = g_maxf(std::abs(pz) - hf, 0.0);
			const double out_d = std::sqrt(ox * ox + oz * oz);
			const bool inside = out_d <= 0.0;
			double kept = 1.0;
			double spx = px;
			double spz = pz;
			if (!inside) {
				if (!E.on || E.reach <= 0.0) {
					continue;
				}
				kept = edge_keep(E, px, pz, out_d);
				if (kept <= 0.0) {
					continue;
				}
				const double pcx = g_clampf(px, -hf, hf);
				const double pcz = g_clampf(pz, -hf, hf);
				spx = g_clampf(2.0 * pcx - px, -hf, hf);
				spz = g_clampf(2.0 * pcz - pz, -hf, hf);
			}
			const double u = (spx + hf) * uvk + uvb;
			const double v = (spz + hf) * uvk + uvb;
			float ed[4];
			gp_rgba(edpx, m, u, v, ed);
			double ground;
			if (inside) {
				ground = hf_sample(h, n, size, px, pz);
			} else {
				ground = edge_height(E, px, pz);
				const double fade = 1.0 - gp_smooth(0.0, 16.0, out_d);
				ed[0] = float(double(ed[0]) * fade);
				ed[1] = float(double(ed[1]) * fade);
				kept *= ground >= water + 0.15 ? 1.0 : 0.0;
				if (!E.rivers.empty()) {
					double rv[4];
					edge_river_at(E, px, pz, rv);
					const double line = rv[2] + 0.22 * E.rivers[size_t(rv[3])].depth;
					kept *= gp_smooth(line + 0.3, line + 2.5, rv[0]);
				}
				if (kept <= 0.0) {
					continue;
				}
			}
			float s0[4] = { 0, 0, 0, 0 };
			float s1[4] = { 0, 0, 0, 0 };
			double on_water = 0.0;
			if (plant) {
				gp_rgba(s0px, m, u, v, s0);
				gp_rgba(s1px, m, u, v, s1);
				double dens = double(s0[0]) * w0.x + double(s0[1]) * w0.y + double(s0[2]) * w0.z + double(s0[3]) * w0.w + double(s1[0]) * w1.x + double(s1[1]) * w1.y + double(s1[2]) * w1.z + double(s1[3]) * w1.w + double(wk.x) * g_clampf(double(ed[2]) / 0.35, 0.0, 1.0) + double(wk.y) * double(ed[0]);
				dens *= (1.0 - double(ed[1])) * (ground >= water + 0.12 ? 1.0 : 0.0);
				dens *= 1.0 - gp_smooth(0.84, 0.96, ed[0]);
				if (wk.z > 0.0) {
					const double depth = water - ground;
					if (depth > 0.25 && depth < 1.6) {
						dens += double(wk.z) * gp_smooth(0.25, 0.5, depth);
						on_water = 1.0;
					}
				}
				const double gx = (hf_sample(h, n, size, spx + e, spz) - hf_sample(h, n, size, spx - e, spz)) / (2.0 * e);
				const double gz = (hf_sample(h, n, size, spx, spz + e) - hf_sample(h, n, size, spx, spz - e)) / (2.0 * e);
				dens *= 1.0 - gp_smooth(steep_a, steep_b, std::sqrt(gx * gx + gz * gz));
				if (!(h3 < dens * sp * sp * pdens * kept)) {
					continue;
				}
			} else {
				if (!(h3 < double(ed[3]) * density * kept)) {
					continue;
				}
				gp_rgba(s0px, m, u, v, s0);
				gp_rgba(s1px, m, u, v, s1);
			}
			if (inside && have_holes) {
				if (gp_r8(holes, hole_m, (px + hf) / size, (pz + hf) / size) > 0.2) {
					continue;
				}
			}
			double sx;
			double sz;
			if (inside) {
				sx = (hf_sample(h, n, size, px + e, pz) - hf_sample(h, n, size, px - e, pz)) / (2.0 * e);
				sz = (hf_sample(h, n, size, px, pz + e) - hf_sample(h, n, size, px, pz - e)) / (2.0 * e);
			} else {
				sx = (edge_height(E, px + e, pz) - edge_height(E, px - e, pz)) / (2.0 * e);
				sz = (edge_height(E, px, pz + e) - edge_height(E, px, pz - e)) / (2.0 * e);
			}
			double c3;
			double c4;
			if (plant) {
				c3 = on_water;
				c4 = 0.0;
			} else {
				c3 = gp_pack2(s0[0], s1[3]);
				c4 = gp_pack2(gp_noise(noise, noise_w, noise_h, px * 0.012, pz * 0.012, 0), gp_noise(noise, noise_w, noise_h, px * 0.05 + 3.1, pz * 0.05 + 3.1, 1));
			}
			const float row[16] = { 1.0f, 0.0f, 0.0f, float(px), 0.0f, 1.0f, 0.0f, float(ground), 0.0f, 0.0f, 1.0f, float(pz), float(sx), float(sz), float(c3), float(c4) };
			buf.insert(buf.end(), row, row + 16);
			ylo = g_minf(ylo, ground);
			yhi = g_maxf(yhi, ground);
		}
	}
}

static Dictionary patch_result(std::vector<float> &buf, double ylo, double yhi) {
	PackedFloat32Array out;
	out.resize(int64_t(buf.size()));
	if (!buf.empty()) {
		memcpy(out.ptrw(), buf.data(), buf.size() * sizeof(float));
	} else {
		ylo = 0.0;
		yhi = 0.0;
	}
	Dictionary res;
	res["buf"] = out;
	res["ylo"] = ylo;
	res["yhi"] = yhi;
	return res;
}

Dictionary VistaNative::grass_patch(const Dictionary &L, const Dictionary &S, double x0, double z0, double s, const PackedByteArray &p_noise, int noise_w, int noise_h) const {
	PatchCtx C;
	patch_ctx_read(L, S, p_noise, noise_w, noise_h, C);
	std::vector<float> buf;
	double ylo = INFINITY;
	double yhi = -INFINITY;
	if (C.ok) {
		patch_core(C, x0, z0, s, buf, ylo, yhi);
	}
	return patch_result(buf, ylo, yhi);
}

// Many patches of one layer in one call: origins holds x0, z0 of each, s is their side.
// The same clumps as grass_patch gives for each, in the same order.
Array VistaNative::grass_patches(const Dictionary &L, const Dictionary &S, const PackedFloat64Array &p_origins, double s, const PackedByteArray &p_noise, int noise_w, int noise_h) const {
	PatchCtx C;
	patch_ctx_read(L, S, p_noise, noise_w, noise_h, C);
	Array res;
	const int64_t count = p_origins.size() / 2;
	res.resize(count);
	const double *o = p_origins.ptr();
	std::vector<float> buf;
	for (int64_t k = 0; k < count; k++) {
		buf.clear();
		double ylo = INFINITY;
		double yhi = -INFINITY;
		if (C.ok) {
			patch_core(C, o[k * 2], o[k * 2 + 1], s, buf, ylo, yhi);
		}
		res[k] = patch_result(buf, ylo, yhi);
	}
	return res;
}

// VistaGrassField._share: of a patch's clumps (16 floats each), those that take mesh
// `which` of `count`. A clump's mesh is fixed by where it stands.
PackedFloat32Array VistaNative::share(const PackedFloat32Array &p_buf, int which, int count) const {
	const int64_t total = p_buf.size();
	const float *b = p_buf.ptr();
	std::vector<float> keep;
	keep.reserve(size_t(total / (count > 0 ? count : 1)) + 16);
	for (int64_t k = 0; k + 15 < total; k += 16) {
		const double v = std::sin(double(b[k + 3]) * 12.9898 + double(b[k + 11]) * 78.233) * 43758.5453;
		int pick = int((v - std::floor(v)) * double(count));
		if (pick > count - 1) {
			pick = count - 1;
		}
		if (pick == which) {
			keep.insert(keep.end(), b + k, b + k + 16);
		}
	}
	PackedFloat32Array out;
	out.resize(int64_t(keep.size()));
	if (!keep.empty()) {
		memcpy(out.ptrw(), keep.data(), keep.size() * sizeof(float));
	}
	return out;
}

// ------------------------------------------------------------------ asking the land
// VistaLandscape.height_at for many points at once: points are local x, z.
PackedFloat32Array VistaNative::heights_at(const PackedFloat32Array &p_h, int n, double size, const PackedVector2Array &p_points) const {
	PackedFloat32Array out;
	const int64_t count = p_points.size();
	out.resize(count);
	if (n < 2 || p_h.size() < int64_t(n) * n) {
		out.fill(0.0f);
		return out;
	}
	const float *h = p_h.ptr();
	const Vector2 *pt = p_points.ptr();
	float *w = out.ptrw();
	for (int64_t k = 0; k < count; k++) {
		w[k] = float(hf_sample(h, n, size, pt[k].x, pt[k].y));
	}
	return out;
}

// VistaLandscape.normal_at for many points at once.
PackedVector3Array VistaNative::normals_at(const PackedFloat32Array &p_h, int n, double size, const PackedVector2Array &p_points) const {
	PackedVector3Array out;
	const int64_t count = p_points.size();
	out.resize(count);
	Vector3 *w = out.ptrw();
	if (n < 2 || p_h.size() < int64_t(n) * n) {
		for (int64_t k = 0; k < count; k++) {
			w[k] = Vector3(0, 1, 0);
		}
		return out;
	}
	const float *h = p_h.ptr();
	const Vector2 *pt = p_points.ptr();
	const double e = size / double(n - 1);
	for (int64_t k = 0; k < count; k++) {
		const double x = pt[k].x;
		const double z = pt[k].y;
		w[k] = Vector3(real_t(hf_sample(h, n, size, x - e, z) - hf_sample(h, n, size, x + e, z)), real_t(2.0 * e),
				real_t(hf_sample(h, n, size, x, z - e) - hf_sample(h, n, size, x, z + e))).normalized();
	}
	return out;
}

// VistaHeightfield.raycast, line for line: where a ray first meets the ground, or nil.
Variant VistaNative::raycast(const PackedFloat32Array &p_h, int n, double size, const Vector3 &from, const Vector3 &dir, double max_dist) const {
	if (n < 2 || p_h.size() < int64_t(n) * n) {
		return Variant();
	}
	const float *h = p_h.ptr();
	const double half = size * 0.5;
	const double step = g_maxf(size / double(n - 1), 0.5);
	double t = 0.0;
	bool prev_above = true;
	double prev_t = 0.0;
	while (t < max_dist) {
		const Vector3 p = from + dir * real_t(t);
		if (std::abs(double(p.x)) <= half && std::abs(double(p.z)) <= half) {
			const double gh = hf_sample(h, n, size, p.x, p.z);
			const bool above = double(p.y) > gh;
			if (!above && prev_above && t > 0.0) {
				double a = prev_t;
				double b = t;
				for (int it = 0; it < 12; it++) {
					const double mid = (a + b) * 0.5;
					const Vector3 pm = from + dir * real_t(mid);
					if (double(pm.y) > hf_sample(h, n, size, pm.x, pm.z)) {
						a = mid;
					} else {
						b = mid;
					}
				}
				return from + dir * real_t((a + b) * 0.5);
			}
			prev_above = above;
		}
		prev_t = t;
		t += step * (1.0 + t / 400.0);
	}
	return Variant();
}

// ------------------------------------------------------------------ ground weights
// VistaMasks.compute's `weighing`, line for line. The eight weights are kept as 32-bit
// floats, as the GDScript keeps them in a PackedFloat32Array: every store rounds.
#define W_ADD(q, v) wts[q] = float(double(wts[q]) + (v))
#define W_MUL(q, v) wts[q] = float(double(wts[q]) * (v))

Array VistaNative::weigh(const Dictionary &P, int j0, int j1, int i0, int i1) const {
	const PackedByteArray zone_a = P["zone"];
	const PackedByteArray under_a = P["under"];
	const PackedFloat32Array slope_a = P["slope"];
	const PackedFloat32Array hm_a = P["hm"];
	const PackedFloat32Array dens_a = P["dens"];
	const PackedFloat32Array foot_a = P["foot"];
	const PackedFloat32Array top_a = P["top"];
	const PackedFloat32Array wet_a = P["wet"];
	const PackedFloat32Array surf_a = P["surf"];
	const PackedFloat32Array shore_a = P["shore"];
	const PackedFloat32Array rd_a = P["rd"];
	const PackedFloat32Array pd_a = P["pd"];
	const PackedFloat32Array rdd_a = P["rdd"];
	const Ref<FastNoiseLite> pn = P["pn"];
	const Array zones = P["zones"];
	const int m = P["m"];
	const double size = P["size"];
	const double cell = P["cell"];
	const double ox = P["ox"];
	const double oz = P["oz"];
	const double rock_slope = P["rock_slope"];
	const double river_half = P["river_half"];
	const bool river_dry = P["river_dry"];
	const double shore_w = P["shore_w"];
	const double path_half = P["path_half"];
	const double road_half = P["road_half"];
	const double snow_line = P["snow_line"];
	const int cliff_look = P["cliff_look"];
	const int shore_look = P["shore_look"];
	const int path_look = P["path_look"];
	const uint8_t *zone = zone_a.ptr();
	const uint8_t *under = under_a.ptr();
	const float *slope = slope_a.ptr();
	const float *hm = hm_a.ptr();
	const float *dens = dens_a.ptr();
	const float *foot = foot_a.ptr();
	const float *top = top_a.ptr();
	const float *wet = wet_a.ptr();
	const float *surf = surf_a.ptr();
	const float *shore = shore_a.ptr();
	const float *rd = rd_a.ptr();
	const float *pd = pd_a.ptr();
	const float *rdd = rdd_a.ptr();
	const int wide = i1 - i0;
	const int64_t c = int64_t(j1 - j0) * wide;
	PackedByteArray splat0_a;
	PackedByteArray splat1_a;
	PackedByteArray edges_a;
	PackedFloat32Array grass_a;
	splat0_a.resize(c * 4);
	splat1_a.resize(c * 4);
	edges_a.resize(c * 4);
	grass_a.resize(c);
	uint8_t *splat0 = splat0_a.ptrw();
	uint8_t *splat1 = splat1_a.ptrw();
	uint8_t *edges = edges_a.ptrw();
	float *grass_out = grass_a.ptrw();
	const int zcount = zones.size();
	float wts[8];
	for (int j = j0; j < j1; j++) {
		const double z = -size * 0.5 + j * cell;
		for (int i = i0; i < i1; i++) {
			const double x = -size * 0.5 + i * cell;
			const int k = j * m + i;
			const int64_t kk = int64_t(j - j0) * wide + i - i0;
			const int zid = zone[k];
			const double s = slope[k];
			const double hv = hm[k];
			for (int q = 0; q < 8; q++) {
				wts[q] = 0.0f;
			}
			const double de = dens[k];
			const double breakup = pn->get_noise_2d(x + ox, z + oz);
			switch (zid) {
				case 0: wts[0] = 1.0f; break;
				case 1: wts[0] = float(0.4); break;
				case 2: wts[0] = float(0.4); wts[7] = 0.5f; wts[3] = 0.25f; break;
				case 3: wts[2] = 1.0f; wts[5] = float(0.3); break;
				case 4: wts[4] = 1.0f; break;
				case 5: wts[0] = float(0.7); wts[3] = float(0.35); break;
				case 6: wts[0] = float(0.6); wts[5] = float(0.3); wts[2] = float(0.2); break;
				case 7: wts[7] = 1.0f; wts[4] = float(0.35 + breakup * 0.3); break;
				default:
					if (zid >= 8 && zid - 8 < zcount) {
						const Dictionary zd = zones[zid - 8];
						Array def;
						def.resize(8);
						def.fill(0);
						def[0] = 1;
						const Array zw = zd.get("weights", def);
						for (int q = 0; q < 8; q++) {
							wts[q] = float(double(zw[q]) * (1.0 + breakup * 0.25));
						}
					}
			}
			W_ADD(1, de * 1.4);
			W_MUL(0, (1.0 - de * 0.85));
			const double rk = UtilityFunctions::smoothstep(rock_slope, rock_slope + 14.0, s + breakup * 6.0);
			W_ADD(2, rk * 2.5);
			const double ft = foot[k];
			if (ft > 0.0) {
				if (cliff_look == 0) {
					W_ADD(5, ft * 1.6);
				} else if (cliff_look == 1) {
					W_ADD(5, ft * 0.8);
					W_ADD(2, ft * 0.5);
				} else if (cliff_look == 2) {
					W_ADD(5, ft * 0.4);
					W_ADD(3, ft * 0.3);
				}
			}
			W_ADD(2, double(top[k]) * 0.35);
			const double w = wet[k];
			if (under[k] == 1) {
				const double depth_f = g_clampf((double(surf[k]) - hv) / 3.0, 0.0, 1.0);
				for (int q = 0; q < 8; q++) {
					wts[q] = 0.0f;
				}
				wts[5] = float(0.5 + depth_f * 0.3);
				wts[4] = float(0.6 - depth_f * 0.3);
				wts[3] = float(0.3);
			} else if (shore[k] > 0.0f) {
				const double sh = shore[k];
				if (shore_look == 0) {
					W_ADD(4, sh * 2.0);
				} else if (shore_look == 1) {
					W_ADD(5, sh * 1.6);
					W_ADD(4, sh * 0.3);
				} else if (shore_look == 2) {
					W_ADD(3, sh * 0.8);
					W_ADD(0, sh * 0.4);
				}
			}
			const double rdk = rd[k];
			if (rdk < river_half + 2.0) {
				const double bedf = 1.0 - UtilityFunctions::smoothstep(river_half * 0.6, river_half + 2.0, rdk);
				if (river_dry) {
					W_ADD(4, bedf * 2.5);
					W_ADD(5, bedf * 1.0);
				} else {
					W_ADD(5, bedf * 1.3);
					W_ADD(3, bedf * 1.3);
				}
			} else if (!river_dry && rdk < river_half + shore_w * 1.5) {
				W_ADD(3, (1.0 - UtilityFunctions::smoothstep(river_half, river_half + shore_w * 1.5, rdk)) * 0.6);
			}
			if (!river_dry && rdk >= river_half + 2.0 && rdk < river_half + 26.0) {
				const double bank = (1.0 - UtilityFunctions::smoothstep(river_half + 12.0, river_half + 26.0, rdk)) * 0.8;
				const double stone = (double(wts[2]) + double(wts[5]) + double(wts[4])) * bank;
				W_MUL(2, 1.0 - bank);
				W_MUL(5, 1.0 - bank);
				W_MUL(4, 1.0 - bank);
				W_ADD(3, stone * 0.5);
				W_ADD(1, stone * 0.25);
				W_ADD(0, stone * 0.25);
			}
			const double tread = 1.0 - UtilityFunctions::smoothstep(path_half * 0.55, path_half + 0.3 + breakup * 0.4, double(pd[k]));
			if (tread > 0.0) {
				if (path_look == 0) {
					W_ADD(3, tread * 3.0);
				} else if (path_look == 1) {
					W_ADD(5, tread * 3.0);
				} else if (path_look == 2) {
					W_ADD(2, tread * 2.0);
					W_ADD(5, tread * 1.0);
				}
			}
			const double shoulder = 1.0 - UtilityFunctions::smoothstep(road_half + 0.4, road_half + 2.6 + breakup * 0.6, double(rdd[k]));
			if (shoulder > 0.0) {
				W_ADD(5, shoulder * 1.4);
				W_ADD(3, shoulder * 0.5);
			}
			const double snow = UtilityFunctions::smoothstep(snow_line - 8.0, snow_line + 20.0, hv + breakup * 10.0) * (1.0 - UtilityFunctions::smoothstep(38.0, 55.0, s));
			W_ADD(6, snow * 3.0);
			double sum = 0.0;
			for (int q = 0; q < 8; q++) {
				wts[q] = float(g_maxf(wts[q], 0.0));
				sum += double(wts[q]);
			}
			if (sum < 0.001) {
				wts[0] = 1.0f;
				sum = 1.0;
			}
			const int64_t kk4 = kk * 4;
			for (int q = 0; q < 4; q++) {
				splat0[kk4 + q] = uint8_t(int(g_clampf(double(wts[q]) / sum, 0.0, 1.0) * 255.0));
				splat1[kk4 + q] = uint8_t(int(g_clampf(double(wts[q + 4]) / sum, 0.0, 1.0) * 255.0));
			}
			double g = (double(wts[0]) / sum) * 1.15 + (double(wts[7]) / sum) * 0.25;
			if (zid >= 8 && zid - 8 < zcount) {
				const Dictionary zd = zones[zid - 8];
				g = double(zd.get("grass_cover", 0.8));
			}
			g *= (1.0 - tread) * (1.0 - rk) * (1.0 - snow) * (1.0 - shoulder);
			if (under[k] == 1) {
				g = 0.0;
			}
			if (!river_dry && rdk < river_half + 0.5) {
				g = 0.0;
			}
			g *= g_clampf(1.0 - de * 0.7, 0.0, 1.0);
			grass_out[kk] = float(g_clampf(g, 0.0, 1.0));
			edges[kk4] = uint8_t(int(g_clampf(w, 0.0, 1.0) * 255.0));
			edges[kk4 + 1] = uint8_t(int(g_clampf(tread, 0.0, 1.0) * 255.0));
			edges[kk4 + 2] = uint8_t(int(g_clampf(de * 0.35, 0.0, 1.0) * 255.0));
			edges[kk4 + 3] = uint8_t(int(g_clampf(g, 0.0, 1.0) * 255.0));
		}
	}
	Array res;
	res.append(splat0_a);
	res.append(splat1_a);
	res.append(edges_a);
	res.append(grass_a);
	return res;
}

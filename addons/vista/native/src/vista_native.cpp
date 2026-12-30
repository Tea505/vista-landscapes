// Vista Landscapes: the heavy grid maths, in C++ (see vista_native.h).
//
// A note on the arithmetic: GDScript keeps a PackedFloat32Array's values as 32-bit floats but
// works every expression in 64-bit doubles, rounding to 32 bits only when it stores. Every
// value read from a grid here is therefore read into a double first (`double v = a[k]`),
// sums are taken in the same order as in the GDScript, and the results are stored back as
// floats. Built with -ffp-contract=off, so no multiply-add is fused where GDScript does not.

#include "vista_native.h"

#include <cstring>

#include <godot_cpp/classes/fast_noise_lite.hpp>
#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector4.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/godot.hpp>

#include <cmath>
#include <limits>
#include <cstdint>
#include <vector>
#include <unordered_map>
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
	ClassDB::bind_method(D_METHOD("scatter", "recipe", "h", "n", "masks", "chunk", "holes", "holes_m", "pick", "variant_of", "shapes"), &VistaNative::scatter);
	ClassDB::bind_method(D_METHOD("outskirts", "edge", "opts", "placed", "h", "water_level", "chunk"), &VistaNative::outskirts);
	ClassDB::bind_method(D_METHOD("mask_basics", "p", "j0", "j1"), &VistaNative::mask_basics);
	ClassDB::bind_method(D_METHOD("mask_scores", "p", "j0", "j1", "i0", "i1"), &VistaNative::mask_scores);
	ClassDB::bind_method(D_METHOD("mask_zones", "p", "j0", "j1", "i0", "i1"), &VistaNative::mask_zones);
	ClassDB::bind_method(D_METHOD("land_rows", "p", "j0", "j1"), &VistaNative::land_rows);
	ClassDB::bind_method(D_METHOD("fine_rows", "p", "j0", "j1"), &VistaNative::fine_rows);
	ClassDB::bind_method(D_METHOD("add_to", "a", "b"), &VistaNative::add_to);
	ClassDB::bind_method(D_METHOD("river_cut", "p"), &VistaNative::river_cut);
	ClassDB::bind_method(D_METHOD("river_soften", "h", "n", "near_d", "near_e"), &VistaNative::river_soften);
	ClassDB::bind_method(D_METHOD("river_banks", "h", "n", "near_d", "near_y", "near_w", "near_e", "water_level"), &VistaNative::river_banks);
	ClassDB::bind_method(D_METHOD("weigh", "p", "j0", "j1", "i0", "i1"), &VistaNative::weigh);
	ClassDB::bind_method(D_METHOD("brush", "delta", "h", "n", "size", "mode", "center", "radius", "rate", "flatten_to", "terrace_step", "fall", "square", "noise", "ridge"), &VistaNative::brush);
	ClassDB::bind_method(D_METHOD("overview", "mk", "colors", "size", "wl", "res", "river_half", "road_half"), &VistaNative::overview);
	ClassDB::bind_method(D_METHOD("thin_cards", "v", "ix", "uvs", "keep"), &VistaNative::thin_cards);
	ClassDB::bind_method(D_METHOD("divided", "a", "by"), &VistaNative::divided);
	ClassDB::bind_method(D_METHOD("crown_data", "verts", "normals", "idx"), &VistaNative::crown_data);
	ClassDB::bind_method(D_METHOD("collision_trunks", "body", "arr", "shapes", "other"), &VistaNative::collision_trunks);
	ClassDB::bind_method(D_METHOD("collision_fixed", "body", "arr", "kind", "stone", "stone_radius", "post"), &VistaNative::collision_fixed);
	ClassDB::bind_method(D_METHOD("area_thin", "arr", "dist", "res", "size", "limit", "pads"), &VistaNative::area_thin);
	ClassDB::bind_method(D_METHOD("area_beyond", "dist", "res", "size", "m", "margin"), &VistaNative::area_beyond);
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
		const double v = UtilityFunctions::sin(double(b[k + 3]) * 12.9898 + double(b[k + 11]) * 78.233) * 43758.5453;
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

// ------------------------------------------------------------------ what stands on the land
// VistaScatter.compute, line for line: trees, shrubs, rocks, reeds, logs, rock faces,
// deadwood, boulders, rock formations and the plant layers of custom zones.
//
// The random numbers are the engine's own RandomNumberGenerator, drawn in the same order
// as the GDScript draws them. A rotation about an axis, a quaternion between two
// directions and a basis from a quaternion are made by the engine's own constructors (the
// ones GDScript calls), so their sines and cosines are the engine's on every platform.
// Which species a tree is stays in GDScript (VistaTrees.pick and variant_of, called back
// for each tree that is placed): it reads tables kept there.
namespace {

struct EngineMath {
	GDExtensionPtrConstructor basis_axis_angle = nullptr;
	GDExtensionPtrConstructor basis_from_quat = nullptr;
	GDExtensionPtrConstructor quat_arc = nullptr;
	void ready() {
		if (basis_axis_angle == nullptr) {
			basis_axis_angle = ::godot::gdextension_interface::variant_get_ptr_constructor(GDEXTENSION_VARIANT_TYPE_BASIS, 3);
			basis_from_quat = ::godot::gdextension_interface::variant_get_ptr_constructor(GDEXTENSION_VARIANT_TYPE_BASIS, 2);
			quat_arc = ::godot::gdextension_interface::variant_get_ptr_constructor(GDEXTENSION_VARIANT_TYPE_QUATERNION, 4);
		}
	}
};
EngineMath g_em;

// Basis(axis, angle)
inline Basis e_rot(const Vector3 &axis, double angle) {
	Basis b;
	const GDExtensionConstTypePtr args[2] = { &axis, &angle };
	g_em.basis_axis_angle(&b, args);
	return b;
}

// Basis(Quaternion(from, to))
inline Basis e_arc(const Vector3 &from, const Vector3 &to) {
	Quaternion q;
	const GDExtensionConstTypePtr qa[2] = { &from, &to };
	g_em.quat_arc(&q, qa);
	Basis b;
	const GDExtensionConstTypePtr ba[1] = { &q };
	g_em.basis_from_quat(&b, ba);
	return b;
}

inline Vector3 v3(double x, double y, double z) {
	return Vector3(real_t(x), real_t(y), real_t(z));
}

// Godot's roundi: int(round(x)), halves away from zero.
inline int g_roundi(double x) {
	return int(std::round(x));
}

struct ScKind {
	String name;
	std::vector<Vector2i> keys;
	std::unordered_map<int64_t, size_t> at;
	std::vector<std::vector<float>> bufs;
};

struct ScOut {
	std::vector<ScKind> kinds;
	const uint8_t *holes = nullptr;
	int holes_m = 0;
	double chunk = 128.0;
	double size = 0.0;

	int kind(const String &name) {
		for (size_t i = 0; i < kinds.size(); i++) {
			if (kinds[i].name == name) {
				return int(i);
			}
		}
		ScKind k;
		k.name = name;
		kinds.push_back(k);
		return int(kinds.size()) - 1;
	}

	// VistaScatter._push
	void push(int kind_i, const Transform3D &xf, const Color &custom) {
		const Vector3 o = xf.origin;
		if (holes != nullptr) {
			const int hm = holes_m;
			const int hi = g_clampi(g_roundi((double(o.x) + size * 0.5) / size * double(hm - 1)), 0, hm - 1);
			const int hj = g_clampi(g_roundi((double(o.z) + size * 0.5) / size * double(hm - 1)), 0, hm - 1);
			for (int dj = -1; dj < 2; dj++) {
				for (int di = -1; di < 2; di++) {
					if (holes[g_clampi(hj + dj, 0, hm - 1) * hm + g_clampi(hi + di, 0, hm - 1)] != 0) {
						return;
					}
				}
			}
		}
		const Vector2i key(int((double(o.x) + size * 0.5) / chunk), int((double(o.z) + size * 0.5) / chunk));
		ScKind &K = kinds[size_t(kind_i)];
		const int64_t id = (int64_t(key.x) << 32) ^ int64_t(uint32_t(key.y));
		size_t slot;
		auto found = K.at.find(id);
		if (found == K.at.end()) {
			slot = K.keys.size();
			K.at[id] = slot;
			K.keys.push_back(key);
			K.bufs.emplace_back();
		} else {
			slot = found->second;
		}
		const Basis &b = xf.basis;
		const float row[16] = { b.rows[0][0], b.rows[0][1], b.rows[0][2], o.x, b.rows[1][0], b.rows[1][1], b.rows[1][2], o.y,
			b.rows[2][0], b.rows[2][1], b.rows[2][2], o.z, custom.r, custom.g, custom.b, custom.a };
		K.bufs[slot].insert(K.bufs[slot].end(), row, row + 16);
	}
};

// VistaScatter._normal
inline Vector3 sc_normal(const float *h, int n, double size, double x, double z) {
	const double e = size / double(n - 1);
	const double hl = hf_sample(h, n, size, x - e, z);
	const double hr = hf_sample(h, n, size, x + e, z);
	const double hd = hf_sample(h, n, size, x, z - e);
	const double hu = hf_sample(h, n, size, x, z + e);
	return v3(hl - hr, 2.0 * e, hd - hu).normalized();
}

// VistaScatter.pack_slope
inline double sc_pack_slope(const Vector3 &nrm) {
	const double ny = g_maxf(nrm.y, 0.2);
	const double gx = g_clampf(-double(nrm.x) / ny, -1.0, 1.0);
	const double gz = g_clampf(-double(nrm.z) / ny, -1.0, 1.0);
	return 2.0 + double(g_clampi(g_roundi(gx * 15.5 + 15.5), 0, 31) * 32 + g_clampi(g_roundi(gz * 15.5 + 15.5), 0, 31));
}

const double SC_TAU = 6.2831853071795864769252867666;

} // namespace

Dictionary VistaNative::scatter(const Dictionary &r, const PackedFloat32Array &p_h, int n, const Dictionary &masks, double chunk,
		const PackedByteArray &p_holes, int holes_m, const Callable &pick, const Callable &variant_of, int shapes) const {
	g_em.ready();
	const double size = r["map_size"];
	const int m = masks["m"];
	const double cell = masks["cell"];
	const PackedByteArray zone_a = masks["zone"];
	const PackedFloat32Array dens_a = masks["density"];
	const PackedFloat32Array slope_a = masks["slope"];
	const PackedFloat32Array wet_a = masks["wet"];
	const PackedFloat32Array foot_a = masks["foot"];
	const PackedByteArray under_a = masks["under"];
	const PackedFloat32Array rd_a = masks["river_dist"];
	const PackedFloat32Array pd_a = masks["path_dist"];
	const uint8_t *zone = zone_a.ptr();
	const float *dens = dens_a.ptr();
	const float *slope = slope_a.ptr();
	const float *wet = wet_a.ptr();
	const float *foot = foot_a.ptr();
	const uint8_t *under = under_a.ptr();
	const float *rd = rd_a.ptr();
	const float *pd = pd_a.ptr();
	const float *h = p_h.ptr();
	const double wl = r["water_level"];
	const bool has_water = wl > -999.0;
	const double river_half = double(r["river_width"]) * 0.5;
	const double path_half = double(r["path_width"]) * 0.5;
	const double conifer_share = r["conifer_share"];
	const double tree_line = r["tree_line"];
	const String preset = r["preset"];
	const int64_t seed = r["seed"];
	const bool river_dry = bool(r["river_dry"]);

	ScOut O;
	O.size = size;
	O.chunk = chunk;
	static const char *KINDS[] = { "conifer", "broadleaf", "shrub", "rock", "talus", "reed", "log", "cliff",
		"stump", "snag", "branch", "driftwood", "boulder", "arch", "shelter", "tor", "cave" };
	for (const char *kd : KINDS) {
		O.kind(String(kd));
	}
	const int K_SHRUB = 2, K_ROCK = 3, K_TALUS = 4, K_REED = 5, K_LOG = 6, K_CLIFF = 7, K_STUMP = 8, K_SNAG = 9, K_BRANCH = 10,
			K_DRIFT = 11, K_BOULDER = 12;
	if (holes_m > 1 && p_holes.size() == int64_t(holes_m) * holes_m) {
		O.holes = p_holes.ptr();
		O.holes_m = holes_m;
	}
	const Array zones = r.get("custom_zones", Array());
	const int zone_count = int(zones.size());
	const double palm_share = r.get("palm_share", 0.0);
	const PackedStringArray tree_kinds = r.get("tree_kinds", PackedStringArray());
	const PackedFloat32Array fdist_a = masks.get("feature_dist", PackedFloat32Array());
	const float *fdist = fdist_a.ptr();
	const bool has_fd = fdist_a.size() == int64_t(m) * m;
	Array trees_pos;
	Ref<RandomNumberGenerator> rng;
	rng.instantiate();
	const Vector3 UP(0, 1, 0);
	const String PALM("palm");

	const int64_t mm = int64_t(m) * m;
	if (n < 2 || p_h.size() < int64_t(n) * n || zone_a.size() < mm || dens_a.size() < mm || slope_a.size() < mm || wet_a.size() < mm ||
			foot_a.size() < mm || under_a.size() < mm || rd_a.size() < mm || pd_a.size() < mm) {
		return Dictionary();
	}

	auto cellof = [&](double x, double z) -> int {
		const int i = g_clampi(int(std::round((x + size * 0.5) / cell)), 0, m - 1);
		const int j = g_clampi(int(std::round((z + size * 0.5) / cell)), 0, m - 1);
		return j * m + i;
	};
	auto zone_get = [&](int zid, const char *what, double fallback) -> double {
		const Dictionary zd = zones[zid - 8];
		return double(zd.get(String(what), fallback));
	};

	// ---------------- trees
	rng->set_seed(uint64_t(seed * 13 + 1));
	const double td = r["tree_density"];
	if (td > 0.0) {
		const double sp = 4.6;
		const int cnt = int(size / sp);
		const String DWARF_PINE("dwarf pine");
		const String LARCH("larch");
		const bool desert_mesa = preset == String("desert_mesa");
		const bool frostspire = preset == String("frostspire");
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const int k = cellof(x, z);
				const int zid = zone[k];
				const double de = dens[k];
				double p = UtilityFunctions::pow(de, 1.3) * 0.62;
				if (zid == 0) {
					p += 0.004;
				} else if (zid == 2) {
					p += desert_mesa ? 0.02 : 0.03;
				} else if (zid == 5) {
					p += 0.02;
				} else if (zid == 6) {
					p = p * 0.15 + 0.006;
				} else if (zid == 4) {
					p += 0.05 * palm_share;
				} else if (zid >= 8 && zid - 8 < zone_count) {
					p = zone_get(zid, "trees", 0.0) * 0.45;
				}
				if (frostspire) {
					p = g_maxf(p, 0.035);
				}
				p *= td * (1.0 - g_smoothstep(28.0, 38.0, slope[k]));
				if (under[k] == 1 || wet[k] > 0.6 || rd[k] < river_half + 2.5 || pd[k] < path_half + 1.2) {
					p = 0.0;
				}
				if (has_fd && fdist[k] < 1.8) {
					p = 0.0;
				}
				if (roll >= p) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				double share = conifer_share;
				if (y > tree_line - 40.0) {
					share = g_lerp(share, 1.0, 0.7);
				}
				if (zid >= 8 && zid - 8 < zone_count) {
					share = zone_get(zid, "conifer_share", share);
				}
				bool conifer = rng->randf() < share;
				PackedStringArray chosen = tree_kinds;
				if (zid >= 8 && zid - 8 < zone_count) {
					const Dictionary zd = zones[zid - 8];
					const Variant zk = zd.get(String("tree_kinds"), PackedStringArray());
					if (zk.get_type() == Variant::PACKED_STRING_ARRAY) {
						const PackedStringArray zka = zk;
						if (!zka.is_empty()) {
							chosen = zka;
						}
					}
				}
				bool palm = false;
				const double palm_here = palm_share * (has_water ? (1.0 - g_smoothstep(wl + 8.0, wl + 30.0, y)) : 0.5);
				if (palm_share > 0.0 && (zid == 4 || rng->randf() < palm_here) && (chosen.is_empty() || chosen.has(PALM))) {
					palm = true;
					conifer = false;
				}
				const bool near_water = (has_water && y < wl + 2.2) || rd[k] < river_half + 6.0;
				String species;
				if (palm) {
					species = PALM;
				} else {
					species = pick.call(rng, conifer, preset, zid, y, tree_line, near_water, chosen);
				}
				double sc = g_lerp(0.58, 1.42, UtilityFunctions::pow(rng->randf(), 0.85)) * g_lerp(0.55, 1.0, g_smoothstep(0.15, 0.65, de));
				if (zid == 6 && !(species == DWARF_PINE || species == LARCH)) {
					sc *= 0.6;
				}
				// (GDScript works out a call's arguments before the value it is called on: the
				// height's random number is drawn before the turn's)
				const double tall = sc * rng->randf_range(0.8, 1.3);
				const double turn = rng->randf() * SC_TAU;
				const Basis b = e_rot(UP, turn).scaled(v3(sc, tall, sc));
				const double tx = rng->randf_range(-1, 1);
				const double tz = rng->randf_range(-1, 1);
				const double lean = 0.008 + UtilityFunctions::pow(rng->randf(), 4.0) * 0.15;
				const Basis tilt = e_rot(v3(tx, 0, tz).normalized(), lean);
				const Transform3D xf(tilt * b, v3(x, y - 0.12, z));
				const Array kv = variant_of.call(species, int64_t(rng->randi() % uint32_t(shapes)));
				const double tint = rng->randf();
				const Color custom(float(tint), float(sc_pack_slope(sc_normal(h, n, size, x, z))), float(double(kv[1])), float(sc));
				O.push(O.kind(String(kv[0])), xf, custom);
				trees_pos.push_back(v3(x, y, z));
			}
		}
	}

	// ---------------- shrubs
	rng->set_seed(uint64_t(seed * 17 + 3));
	const double sd = r["shrub_density"];
	const int edge_look = r["forest_edge_look"];
	if (sd > 0.0) {
		const double sp = 3.2;
		const int cnt = int(size / sp);
		static const double FRINGE[3] = { 0.55, 0.12, 0.25 };
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const int k = cellof(x, z);
				const int zid = zone[k];
				const double de = dens[k];
				double p = 0.0;
				const double fringe = g_smoothstep(0.05, 0.3, de) * (1.0 - g_smoothstep(0.35, 0.65, de));
				p += fringe * FRINGE[g_clampi(edge_look, 0, 2)];
				p += de * 0.05;
				if (zid == 2) {
					p += 0.3;
				} else if (zid == 5) {
					p += 0.08;
				} else if (zid == 7) {
					p += 0.02;
				} else if (zid == 6) {
					p += 0.04;
				} else if (zid == 0) {
					p += 0.01;
				} else if (zid == 4) {
					p += 0.01;
				} else if (zid >= 8 && zid - 8 < zone_count) {
					p += zone_get(zid, "shrubs", 0.0) * 0.3;
				}
				if (has_fd && fdist[k] < 1.2) {
					p = 0.0;
				}
				p *= sd * (1.0 - g_smoothstep(30.0, 40.0, slope[k]));
				if (under[k] == 1 || rd[k] < river_half + 1.0 || pd[k] < path_half + 0.4) {
					p = 0.0;
				}
				if (roll >= p) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				double sc = rng->randf_range(0.6, 1.3);
				if (zid == 7 || zid == 6) {
					sc *= 0.7;
				}
				// (as with the trees: the height's random number first, then the turn's)
				const double tall = sc * rng->randf_range(0.8, 1.2);
				const double turn = rng->randf() * SC_TAU;
				const Transform3D xf(e_rot(UP, turn).scaled(v3(sc, tall, sc)), v3(x, y - 0.05, z));
				const double c0 = rng->randf();
				const double c2 = rng->randf();
				O.push(K_SHRUB, xf, Color(float(c0), 1.0f, float(c2), float(sc)));
			}
		}
	}

	// ---------------- rocks and boulders
	rng->set_seed(uint64_t(seed * 19 + 5));
	const double rdn = r["rock_density"];
	const int cliff_look = r["cliff_look"];
	const int shore_look = r["shore_look"];
	if (rdn > 0.0) {
		double sp = 5.5;
		int cnt = int(size / sp);
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const int k = cellof(x, z);
				const int zid = zone[k];
				double p = 0.0;
				switch (zid) {
					case 3: p = 0.1; break;
					case 6: p = 0.06; break;
					case 7: p = 0.02; break;
					case 0: p = 0.006; break;
					case 1: p = 0.012; break;
					case 2: p = 0.02; break;
					case 4: p = 0.004; break;
					default: break;
				}
				if (zid >= 8 && zid - 8 < zone_count) {
					p = zone_get(zid, "rocks", 0.0) * 0.1;
				}
				if (has_fd && fdist[k] < 1.5) {
					p = 0.0;
				}
				if (foot[k] > 0.0 && cliff_look == 1) {
					p += double(foot[k]) * 0.35;
				}
				p *= rdn;
				if (rd[k] < river_half || pd[k] < path_half + 0.5 || slope[k] > 48.0) {
					p = 0.0;
				}
				if (roll >= p) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				double big = 1.0;
				if (foot[k] > 0.0 && cliff_look == 1) {
					big = 1.8;
				}
				double sc = rng->randf_range(0.5, 1.6) * big;
				if (rng->randf() < 0.08) {
					sc *= 2.2;
				}
				const Vector3 nrm = sc_normal(h, n, size, x, z);
				const Vector3 up = UP.lerp(nrm, real_t(0.7)).normalized();
				Basis b = e_rot(UP, rng->randf() * SC_TAU);
				const Basis align = e_arc(UP, up);
				const double s0 = sc * rng->randf_range(0.8, 1.3);
				const double s1 = sc * rng->randf_range(0.55, 0.95);
				const double s2 = sc * rng->randf_range(0.8, 1.3);
				b = (align * b).scaled(v3(s0, s1, s2));
				const Transform3D xf(b, v3(x, y - sc * 0.22, z));
				const double c0 = rng->randf();
				const double c2 = rng->randf();
				O.push(K_ROCK, xf, Color(float(c0), 0.0f, float(c2), float(sc)));
			}
		}

		// talus and pebbles: small stones at cliff feet and pebbly shores
		rng->set_seed(uint64_t(seed * 23 + 7));
		sp = 2.0;
		cnt = int(size / sp);
		static const double TALUS[3] = { 0.55, 0.15, 0.06 };
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const int k = cellof(x, z);
				if (foot[k] <= 0.0 && wet[k] <= 0.0 && zone[k] != 3 && rd[k] > river_half + 1.5) {
					continue;
				}
				double p = 0.0;
				if (foot[k] > 0.0) {
					p += double(foot[k]) * TALUS[g_clampi(cliff_look, 0, 2)];
				}
				if (has_water && shore_look == 1 && under[k] == 0 && wet[k] > 0.05) {
					p += double(wet[k]) * 0.3;
				}
				if (zone[k] == 3) {
					p += 0.04;
				}
				if (!river_dry && rd[k] < river_half + 1.5 && rd[k] > river_half * 0.5) {
					p += 0.15;
				}
				p *= rdn;
				if (pd[k] < path_half || roll >= p) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				const double sc = rng->randf_range(0.12, 0.45);
				const Vector3 nrm = sc_normal(h, n, size, x, z);
				Basis b = e_arc(UP, nrm) * e_rot(UP, rng->randf() * SC_TAU);
				const double s1 = sc * rng->randf_range(0.5, 0.9);
				const double s2 = sc * rng->randf_range(0.8, 1.2);
				b = b.scaled(v3(sc, s1, s2));
				const Transform3D xf(b, v3(x, y - sc * 0.2, z));
				const double c0 = rng->randf();
				const double c2 = rng->randf();
				O.push(K_TALUS, xf, Color(float(c0), 0.0f, float(c2), float(sc)));
			}
		}
	}

	// ---------------- reeds
	rng->set_seed(uint64_t(seed * 29 + 11));
	const bool reedy = shore_look == 2;
	const PackedFloat32Array hm_a = masks["heights"];
	const float *hm = hm_a.ptr();
	if (sd > 0.0) {
		const double sp = 1.5;
		const int cnt = int(size / sp);
		const PackedFloat32Array surf_a = masks["surf"];
		const float *surf = surf_a.ptr();
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const int k = cellof(x, z);
				if (int64_t(k) >= mm) {
					continue;
				}
				if (wet[k] <= 0.0 && zone[k] != 5 && rd[k] > river_half + 2.0) {
					continue;
				}
				double p = 0.0;
				if (under[k] == 1) {
					const double depth = double(surf[k]) - double(hm[k]);
					if (rd[k] < river_half * 0.75 && !river_dry) {
						p = 0.0;
					} else if (reedy && depth < 0.7) {
						p += 0.55;
					} else if (depth < 0.3) {
						p += 0.05;
					}
				} else if (wet[k] > 0.5 && rd[k] > river_half + 0.5) {
					p += reedy ? 0.35 : 0.04;
				}
				if (zone[k] == 5) {
					p += 0.12;
				}
				if (!river_dry && rd[k] > river_half - 0.5 && rd[k] < river_half + 2.0) {
					p += reedy ? 0.25 : 0.08;
				}
				p *= sd;
				if (roll >= p) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				const double sc = rng->randf_range(0.7, 1.3);
				const Transform3D xf(e_rot(UP, rng->randf() * SC_TAU).scaled(v3(sc, sc, sc)), v3(x, y - 0.05, z));
				const double c0 = rng->randf();
				const double c2 = rng->randf();
				O.push(K_REED, xf, Color(float(c0), 0.0f, float(c2), float(sc)));
			}
		}
	}

	// ---------------- fallen logs in the forest
	rng->set_seed(uint64_t(seed * 31 + 13));
	if (td > 0.0) {
		const double sp = 15.0;
		const int cnt = int(size / sp);
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const int k = cellof(x, z);
				if (dens[k] < 0.55 || slope[k] > 25.0 || roll > 0.22 * td || rd[k] < river_half + 3.5 || under[k] == 1) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				const Vector3 nrm = sc_normal(h, n, size, x, z);
				Basis b = e_arc(UP, nrm) * e_rot(UP, rng->randf() * SC_TAU);
				const double sc = rng->randf_range(0.7, 1.3);
				b = b.scaled(v3(sc, sc, sc));
				const Transform3D xf(b, v3(x, y + 0.1 * sc, z));
				const double c0 = rng->randf();
				const double c2 = rng->randf();
				O.push(K_LOG, xf, Color(float(c0), 0.0f, float(c2), float(sc)));
			}
		}
	}

	// ---------------- rock faces on cliffs
	rng->set_seed(uint64_t(seed * 37 + 17));
	const double cd = r.get("cliff_density", 1.0);
	if (cd > 0.0) {
		const double sp = 6.5;
		const int cnt = int(size / sp);
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const int k = cellof(x, z);
				const double p = g_smoothstep(40.0, 58.0, slope[k]) * 0.5 * cd;
				if (under[k] == 1 || rd[k] < river_half + 6.0 || pd[k] < path_half + 1.0 || roll >= p) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				const Vector3 nrm = sc_normal(h, n, size, x, z);
				const Vector3 up = (UP - nrm * nrm.y).normalized();
				if (up.length() < 0.1) {
					continue;
				}
				const Vector3 xa = up.cross(nrm).normalized();
				const double sc = rng->randf_range(3.5, 8.0);
				Basis b = Basis(xa, up, nrm) * e_rot(Vector3(0, 0, 1), rng->randf_range(-0.25, 0.25));
				const double s0 = sc * rng->randf_range(0.8, 1.3);
				const double s1 = sc * rng->randf_range(0.7, 1.1);
				b = b * Basis::from_scale(v3(s0, s1, sc * 0.5));
				const Vector3 org = v3(x, y, z) - nrm * real_t(sc) * real_t(0.06);
				const double c0 = rng->randf();
				const double c2 = rng->randf();
				O.push(K_CLIFF, Transform3D(b, org), Color(float(c0), 0.0f, float(c2), float(sc)));
			}
		}
	}

	// ---------------- deadwood
	const double dw = double(r.get("deadwood", 1.0));
	const PackedFloat32Array water_d_a = masks.get("water_dist", PackedFloat32Array());
	const bool any_water = water_d_a.size() == mm;
	if (dw > 0.0 && td > 0.0) {
		// old stumps and dead trees left standing
		rng->set_seed(uint64_t(seed * 43 + 19));
		double sp = 12.0;
		int cnt = int(size / sp);
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const double pick_roll = rng->randf();
				const double turn = rng->randf() * SC_TAU;
				const double sc = rng->randf_range(0.7, 1.25);
				const int k = cellof(x, z);
				const bool wetland = zone[k] == 5;
				if ((dens[k] < 0.4 && !wetland) || slope[k] > 28.0 || under[k] == 1 || rd[k] < river_half + 2.5 || pd[k] < path_half + 1.5) {
					continue;
				}
				if (has_fd && fdist[k] < 2.0) {
					continue;
				}
				if (roll > (wetland ? 0.2 : 0.13) * dw * g_minf(td, 1.5)) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				if (pick_roll < (wetland ? 0.6 : 0.3)) {
					const Basis lean = e_rot(v3(UtilityFunctions::cos(turn), 0, UtilityFunctions::sin(turn)), rng->randf_range(-0.09, 0.09));
					const double tall = sc * rng->randf_range(0.7, 1.3);
					const Transform3D xf((lean * e_rot(UP, turn)).scaled(v3(sc, tall, sc)), v3(x, y, z));
					const double c0 = rng->randf();
					O.push(K_SNAG, xf, Color(float(c0), 0.0f, 0.0f, float(sc)));
				} else {
					const double tall = sc * rng->randf_range(0.5, 1.0);
					const Transform3D xf(e_rot(UP, turn).scaled(v3(sc, tall, sc)), v3(x, y, z));
					const double c0 = rng->randf();
					O.push(K_STUMP, xf, Color(float(c0), 0.0f, 0.0f, float(sc)));
				}
			}
		}
		// fallen branches under the trees
		rng->set_seed(uint64_t(seed * 47 + 23));
		sp = 5.0;
		cnt = int(size / sp);
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const double turn = rng->randf() * SC_TAU;
				const double sc = rng->randf_range(0.6, 1.5);
				const int k = cellof(x, z);
				if (dens[k] < 0.3 || slope[k] > 30.0 || under[k] == 1 || rd[k] < river_half + 1.0 || pd[k] < path_half + 0.3) {
					continue;
				}
				if (roll > 0.3 * double(dens[k]) * dw * g_minf(td, 1.5)) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				const Vector3 nrm = sc_normal(h, n, size, x, z);
				const Basis b = (e_arc(UP, nrm) * e_rot(UP, turn)).scaled(v3(sc, sc, sc));
				const double c0 = rng->randf();
				O.push(K_BRANCH, Transform3D(b, v3(x, y, z)), Color(float(c0), 0.0f, 0.0f, float(sc)));
			}
		}
	}
	if (dw > 0.0 && any_water && !bool(r.get("airless", false))) {
		// driftwood along the strand line
		rng->set_seed(uint64_t(seed * 53 + 29));
		const float *water_d = water_d_a.ptr();
		const double shore_w = g_maxf(double(r["shore_width"]), 0.5);
		const double sp = 3.5;
		const int cnt = int(size / sp);
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const double turn = rng->randf() * SC_TAU;
				const double sc = rng->randf_range(0.5, 1.4);
				const int k = cellof(x, z);
				if (under[k] == 1 || water_d[k] > g_maxf(shore_w * 1.6 + 1.5, cell * 1.5) || water_d[k] < 0.8 || slope[k] > 26.0 || pd[k] < path_half + 0.5) {
					continue;
				}
				if (roll > (0.1 + g_minf(td, 1.0) * 0.14) * dw) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				const Vector3 nrm = sc_normal(h, n, size, x, z);
				const Basis b = (e_arc(UP, nrm) * e_rot(UP, turn)).scaled(v3(sc, sc, sc));
				const double c0 = rng->randf();
				O.push(K_DRIFT, Transform3D(b, v3(x, y - 0.04 * sc, z)), Color(float(c0), 0.0f, 0.0f, float(sc)));
			}
		}
	}

	// ---------------- great boulders standing alone, each with a few stones fallen from it
	if (rdn > 0.0) {
		rng->set_seed(uint64_t(seed * 59 + 31));
		const double sp = 30.0;
		const int cnt = int(size / sp);
		for (int gj = 0; gj < cnt; gj++) {
			for (int gi = 0; gi < cnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
				const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
				const double roll = rng->randf();
				const double sc = rng->randf_range(1.6, 3.4);
				const double turn = rng->randf() * SC_TAU;
				const double q0 = rng->randf_range(0.8, 1.25);
				const double q1 = rng->randf_range(0.6, 1.0);
				const double q2 = rng->randf_range(0.8, 1.25);
				const Vector3 squash = v3(q0, q1, q2);
				const int mates = int(rng->randi_range(0, 3));
				double mate_rolls[9];
				for (int q = 0; q < 9; q++) {
					mate_rolls[q] = rng->randf();
				}
				const int k = cellof(x, z);
				const int zid = zone[k];
				double p = 0.0;
				switch (zid) {
					case 0: p = 0.07; break;
					case 6: p = 0.3; break;
					case 2: p = 0.14; break;
					case 7: p = 0.1; break;
					case 1: p = 0.06; break;
					case 3: p = 0.2; break;
					default: break;
				}
				if (zid >= 8 && zid - 8 < zone_count) {
					p = zone_get(zid, "rocks", 0.0) * 0.25;
				}
				if (foot[k] > 0.0) {
					p += double(foot[k]) * 0.3;
				}
				if (under[k] == 1 || slope[k] > 30.0 || rd[k] < river_half + 4.0 || pd[k] < path_half + 4.0 || (has_fd && fdist[k] < 5.0)) {
					p = 0.0;
				}
				if (roll >= p * g_minf(rdn, 2.0)) {
					continue;
				}
				const double y = hf_sample(h, n, size, x, z);
				const Basis b = e_rot(UP, turn).scaled(squash * real_t(sc));
				{
					const double c0 = rng->randf();
					const double c2 = rng->randf();
					O.push(K_BOULDER, Transform3D(b, v3(x, y - sc * 0.25, z)), Color(float(c0), 0.0f, float(c2), float(sc)));
				}
				for (int mi = 0; mi < mates; mi++) {
					const double a2 = mate_rolls[mi * 3] * SC_TAU;
					const double d2 = sc * (1.1 + mate_rolls[mi * 3 + 1] * 1.6);
					const double s2 = sc * (0.18 + mate_rolls[mi * 3 + 2] * 0.25);
					const double mx = x + UtilityFunctions::cos(a2) * d2;
					const double mz = z + UtilityFunctions::sin(a2) * d2;
					const int mk = cellof(mx, mz);
					if (under[mk] == 1 || pd[mk] < path_half + 0.5 || rd[mk] < river_half + 1.0) {
						continue;
					}
					const double my = hf_sample(h, n, size, mx, mz);
					O.push(K_BOULDER, Transform3D(e_rot(UP, a2 * 3.0).scaled(v3(s2, s2 * 0.75, s2)), v3(mx, my - s2 * 0.25, mz)),
							Color(float(mate_rolls[mi * 3 + 1]), 0.0f, float(mate_rolls[mi * 3]), float(s2)));
				}
			}
		}
	}

	// ---------------- rock formations: an arch, a leaning slab, a tor
	const double fdn = double(r.get("rock_formations", 1.0));
	if (fdn > 0.0) {
		rng->set_seed(uint64_t(seed * 83 + 7));
		const double fsp = g_clampf(size / 5.0, 48.0, 110.0);
		const int fcnt = int(size / fsp) > 1 ? int(size / fsp) : 1;
		static const char *FKINDS[4] = { "tor", "shelter", "arch", "cave" };
		for (int gj = 0; gj < fcnt; gj++) {
			for (int gi = 0; gi < fcnt; gi++) {
				const double x = -size * 0.5 + (double(gi) + rng->randf_range(0.15, 0.85)) * fsp;
				const double z = -size * 0.5 + (double(gj) + rng->randf_range(0.15, 0.85)) * fsp;
				const double roll = rng->randf();
				const int which = int(rng->randi_range(0, 3));
				const double sc = rng->randf_range(0.75, 1.25);
				const double turn = rng->randf() * SC_TAU;
				const double tint = rng->randf();
				if (std::abs(x) > size * 0.5 - 12.0 || std::abs(z) > size * 0.5 - 12.0) {
					continue;
				}
				const int k = cellof(x, z);
				const int zid = zone[k];
				double p = 0.0;
				switch (zid) {
					case 0: p = 0.16; break;
					case 6: p = 0.5; break;
					case 2: p = 0.4; break;
					case 7: p = 0.45; break;
					case 1: p = 0.1; break;
					case 3: p = 0.4; break;
					default: break;
				}
				if (zid >= 8 && zid - 8 < zone_count) {
					p = zone_get(zid, "rocks", 0.0) * 0.4;
				}
				if (under[k] == 1 || slope[k] > 22.0 || rd[k] < river_half + 12.0 || pd[k] < path_half + 9.0 || (has_fd && fdist[k] < 12.0)) {
					p = 0.0;
				}
				if (roll >= p * g_minf(fdn, 2.5)) {
					continue;
				}
				double y = hf_sample(h, n, size, x, z);
				for (int a = 0; a < 6; a++) {
					const double ang = double(a) / 6.0 * SC_TAU;
					y = g_minf(y, hf_sample(h, n, size, x + UtilityFunctions::cos(ang) * 4.5 * sc, z + UtilityFunctions::sin(ang) * 4.5 * sc));
				}
				O.push(O.kind(String(FKINDS[which])), Transform3D(e_rot(UP, turn).scaled(v3(sc, sc, sc)), v3(x, y - 0.5 * sc, z)),
						Color(float(tint), 0.0f, float(turn), float(sc)));
			}
		}
	}

	// ---------------- plant layers of your own zones
	for (int zi = 0; zi < zone_count; zi++) {
		const Dictionary zd = zones[zi];
		const Array layers = zd.get(String("layers"), Array());
		for (int li = 0; li < int(layers.size()); li++) {
			const Dictionary ld = layers[li];
			if (ld.is_empty() || double(ld.get(String("density"), 0.0)) <= 0.0) {
				continue;
			}
			const int kind = O.kind(String("z") + String::num_int64(zi) + String("_") + String::num_int64(li));
			// (a kind made again starts empty, as `out[kind] = {}` does)
			O.kinds[size_t(kind)].keys.clear();
			O.kinds[size_t(kind)].at.clear();
			O.kinds[size_t(kind)].bufs.clear();
			rng->set_seed(uint64_t(seed * 41 + int64_t(zi) * 101 + int64_t(li) * 7));
			const double sp = std::sqrt(100.0 / double(ld[String("density")]));
			const int cnt = int(size / sp);
			const double clump = ld.get(String("clumping"), 0.3);
			Ref<FastNoiseLite> cn;
			cn.instantiate();
			cn->set_seed(int(seed + int64_t(zi) * 13 + li));
			cn->set_frequency(1.0 / 14.0);
			const double max_slope = double(ld.get(String("max_slope"), 35.0));
			const double min_scale = double(ld.get(String("min_scale"), 0.8));
			const double max_scale = g_maxf(min_scale, double(ld.get(String("max_scale"), 1.2)));
			const double align = double(ld.get(String("align"), 0.0));
			const double sink = double(ld.get(String("sink"), 0.05));
			for (int gj = 0; gj < cnt; gj++) {
				for (int gi = 0; gi < cnt; gi++) {
					const double x = -size * 0.5 + (double(gi) + rng->randf()) * sp;
					const double z = -size * 0.5 + (double(gj) + rng->randf()) * sp;
					const double roll = rng->randf();
					const int k = cellof(x, z);
					if (zone[k] != 8 + zi || under[k] == 1 || slope[k] > max_slope) {
						continue;
					}
					if (pd[k] < path_half + 0.5 || (has_fd && fdist[k] < 1.0)) {
						continue;
					}
					const double keep = 1.0 - clump * (1.0 - g_smoothstep(-0.2, 0.4, cn->get_noise_2d(x, z)));
					if (roll >= keep) {
						continue;
					}
					const double y = hf_sample(h, n, size, x, z);
					const double sc = rng->randf_range(min_scale, max_scale);
					const Vector3 nrm = sc_normal(h, n, size, x, z);
					const Vector3 up = UP.lerp(nrm, real_t(align)).normalized();
					Basis b = e_arc(UP, up) * e_rot(UP, rng->randf() * SC_TAU);
					b = b.scaled(v3(sc, sc, sc));
					const double c0 = rng->randf();
					const double c2 = rng->randf();
					O.push(kind, Transform3D(b, v3(x, y - sink, z)), Color(float(c0), 0.0f, float(c2), float(sc)));
				}
			}
		}
	}

	Dictionary out;
	for (const ScKind &K : O.kinds) {
		Dictionary per;
		for (size_t q = 0; q < K.keys.size(); q++) {
			PackedFloat32Array arr;
			arr.resize(int64_t(K.bufs[q].size()));
			if (!K.bufs[q].empty()) {
				memcpy(arr.ptrw(), K.bufs[q].data(), K.bufs[q].size() * sizeof(float));
			}
			per[K.keys[q]] = arr;
		}
		out[K.name] = per;
	}
	out["trees_pos"] = trees_pos;
	return out;
}

// ------------------------------------------------------------------ what stands past the edge
// VistaEdge.outskirts with its _far_fill and _thicket, line for line: the mirrored trees,
// bushes and rocks just past the map's edge, the far country's own woods and boulders, and
// the belt of thicket behind the edge walls.
namespace {

struct OskOut {
	std::vector<ScKind> kinds;      // every kind worked on, by first use
	std::vector<int> order;         // the kinds that are in `out`, in the order they went in

	int kind(const String &name) {
		for (size_t i = 0; i < kinds.size(); i++) {
			if (kinds[i].name == name) {
				return int(i);
			}
		}
		ScKind k;
		k.name = name;
		kinds.push_back(k);
		return int(kinds.size()) - 1;
	}
	// `out[kind] = res` when res is not empty
	void keep(int ki) {
		if (kinds[size_t(ki)].keys.empty()) {
			return;
		}
		for (int o : order) {
			if (o == ki) {
				return;
			}
		}
		order.push_back(ki);
	}
	void add(int ki, const Vector2i &key, const float row[16]) {
		ScKind &K = kinds[size_t(ki)];
		const int64_t id = (int64_t(key.x) << 32) ^ int64_t(uint32_t(key.y));
		size_t slot;
		auto found = K.at.find(id);
		if (found == K.at.end()) {
			slot = K.keys.size();
			K.at[id] = slot;
			K.keys.push_back(key);
			K.bufs.emplace_back();
		} else {
			slot = found->second;
		}
		K.bufs[slot].insert(K.bufs[slot].end(), row, row + 16);
	}
};

// VistaEdge._rnd
inline double osk_rnd(double x, double z, double salt) {
	const double v = UtilityFunctions::sin(x * 12.9898 + z * 78.233 + salt * 37.719) * 43758.5453;
	return v - std::floor(v);
}

inline double osk_out_dist(double hf, double x, double z) {
	const double ox = g_maxf(std::abs(x) - hf, 0.0);
	const double oz = g_maxf(std::abs(z) - hf, 0.0);
	return std::sqrt(ox * ox + oz * oz);
}

inline bool osk_open_side(double hf, int seams, double x, double z) {
	if ((z < -hf && (seams & 1)) || (z > hf && (seams & 2)) || (x > hf && (seams & 4)) || (x < -hf && (seams & 8))) {
		return false;
	}
	return true;
}

// True where a river that carries on past the edge runs, or its banks.
inline bool osk_in_river(const EdgeData &E, double px, double pz) {
	if (E.rivers.empty()) {
		return false;
	}
	double rv[4];
	edge_river_at(E, px, pz, rv);
	return rv[0] < rv[2] + 0.22 * E.rivers[size_t(rv[3])].depth + 2.5;
}

// VistaEdge._models: up to 160 of a kind's things on the map, and how many the map has.
int64_t osk_models(const Dictionary &sct, const String &kind, std::vector<float> &models) {
	models.clear();
	const Variant v = sct.get(kind, Variant());
	if (v.get_type() != Variant::DICTIONARY) {
		return 0;
	}
	const Dictionary per = v;
	const Array keys = per.keys();
	int64_t count = 0;
	for (int64_t q = 0; q < keys.size(); q++) {
		const PackedFloat32Array arr = per[keys[q]];
		count += arr.size() / 16;
	}
	const int64_t every = count / 160 > 1 ? count / 160 : 1;
	int64_t seen = 0;
	for (int64_t q = 0; q < keys.size(); q++) {
		const PackedFloat32Array arr = per[keys[q]];
		const float *a = arr.ptr();
		for (int64_t i = 0; i + 15 < arr.size(); i += 16) {
			if (seen % every == 0) {
				models.insert(models.end(), a + i, a + i + 16);
			}
			seen += 1;
		}
	}
	return count;
}

} // namespace

Dictionary VistaNative::outskirts(const Dictionary &p_edge, const Dictionary &opts, const Dictionary &sct, const PackedFloat32Array &p_h, double water_level, double chunk) const {
	Dictionary out;
	EdgeData E;
	edge_read(p_edge, E);
	const double reach = E.reach;
	if (!E.on || reach <= 0.0) {
		return out;
	}
	const double size = E.size;
	const int n = E.n;
	if (n < 2 || p_h.size() < int64_t(n) * n) {
		return out;
	}
	const float *h = p_h.ptr();
	const int seams = opts.get("seams", 0);
	const double far_cover = opts.get("far_cover", 1.0);
	const double thicket = opts.get("thicket", 1.0);
	const double tree_line = opts.get("tree_line", INFINITY);
	const int frame = opts.get("frame", 1);
	const int ring_quads = opts.get("ring_quads", 48);
	const double hf = size * 0.5;
	const double lim = reach * 1.3;
	const bool has_water = water_level > -999.0;
	OskOut O;
	static const char *LEFT_OUT[] = { "reed", "driftwood", "cliff", "talus" };
	static const char *TALL[] = { "conifer", "broadleaf", "snag", "boulder" };

	// the mirror images of what stands near the edge
	const Array kinds = sct.keys();
	for (int64_t kq = 0; kq < kinds.size(); kq++) {
		const Variant kv = kinds[kq];
		const Variant val = sct[kv];
		const String kind = String(kv);
		if (val.get_type() != Variant::DICTIONARY || kind.begins_with("_")) {
			continue;
		}
		bool left = false;
		for (const char *lo : LEFT_OUT) {
			left = left || kind == String(lo);
		}
		if (left) {
			continue;
		}
		const Dictionary per = val;
		bool tall = false;
		for (const char *t : TALL) {
			tall = tall || kind == String(t);
		}
		// (a kind's mirror images start from nothing, whatever the stages before made)
		ScKind fresh;
		fresh.name = kind;
		const Array keys = per.keys();
		OskOut one;
		one.kinds.push_back(fresh);
		for (int64_t q = 0; q < keys.size(); q++) {
			const Vector2i key = keys[q];
			const double cx0 = -hf + double(key.x) * chunk;
			const double cz0 = -hf + double(key.y) * chunk;
			if (g_minf(g_minf(cx0 + hf, hf - (cx0 + chunk)), g_minf(cz0 + hf, hf - (cz0 + chunk))) > lim) {
				continue;
			}
			const PackedFloat32Array arr_a = per[keys[q]];
			const float *arr = arr_a.ptr();
			for (int64_t i = 0; i + 15 < arr_a.size(); i += 16) {
				const double x = arr[i + 3];
				const double z = arr[i + 11];
				double mx = INFINITY;
				if (x + hf < lim) {
					mx = -size - x;
				} else if (hf - x < lim) {
					mx = size - x;
				}
				double mz = INFINITY;
				if (z + hf < lim) {
					mz = -size - z;
				} else if (hf - z < lim) {
					mz = size - z;
				}
				if (mx == INFINITY && mz == INFINITY) {
					continue;
				}
				const double lift = double(arr[i + 7]) - hf_sample(h, n, size, x, z);
				for (int c = 0; c < 3; c++) {
					double px = c != 1 ? mx : x;
					double pz = c != 0 ? mz : z;
					if (px == INFINITY || pz == INFINITY) {
						continue;
					}
					px += (osk_rnd(x, z, 1.0 + c) - 0.5) * 3.0;
					pz += (osk_rnd(x, z, 4.0 + c) - 0.5) * 3.0;
					const double o = osk_out_dist(hf, px, pz);
					if (o <= 0.3 || !osk_open_side(hf, seams, px, pz)) {
						continue;
					}
					double k = edge_keep(E, px, pz, o);
					if (!tall) {
						k *= 1.0 - g_smoothstep(0.15, 0.55, o / reach);
					}
					if (osk_rnd(x, z, 7.0 + c) >= k) {
						continue;
					}
					if (osk_in_river(E, px, pz)) {
						continue;
					}
					const double y = edge_height(E, px, pz);
					if (has_water && y < water_level + 0.25) {
						continue;
					}
					const double ang = osk_rnd(x, z, 10.0 + c) * SC_TAU;
					const double ca = UtilityFunctions::cos(ang);
					const double sa = UtilityFunctions::sin(ang);
					const Vector2i kk(int(std::floor((px + hf) / chunk)), int(std::floor((pz + hf) / chunk)));
					const float row[16] = {
						float(ca * arr[i] + sa * arr[i + 8]), float(ca * arr[i + 1] + sa * arr[i + 9]), float(ca * arr[i + 2] + sa * arr[i + 10]), float(px),
						arr[i + 4], arr[i + 5], arr[i + 6], float(y + lift),
						float(-sa * arr[i] + ca * arr[i + 8]), float(-sa * arr[i + 1] + ca * arr[i + 9]), float(-sa * arr[i + 2] + ca * arr[i + 10]), float(pz),
						float(osk_rnd(x, z, 13.0 + c)), arr[i + 13], arr[i + 14], arr[i + 15] };
					one.add(0, kk, row);
				}
			}
		}
		if (!one.kinds[0].keys.empty()) {
			// `out[kind] = res`: a new entry, or the old one's place with the new things
			const int ki = O.kind(kind);
			O.kinds[size_t(ki)] = one.kinds[0];
			O.keep(ki);
		}
	}

	// VistaEdge._far_fill: the far country's own trees and boulders
	if (far_cover > 0.0) {
		const double far = g_clampf(size * 0.6, 260.0, 420.0);
		std::unordered_map<int64_t, double> heights;
		const double area = UtilityFunctions::pow(size + 2.0 * far, 2.0) - size * size;
		double asked = 0.0;
		struct Plan {
			String kind;
			std::vector<float> models;
			double dens;
			bool wooded;
		};
		std::vector<Plan> plans;
		static const char *FAR_KINDS[] = { "conifer", "broadleaf", "snag", "boulder", "shrub" };
		for (const char *fk : FAR_KINDS) {
			Plan pl;
			pl.kind = String(fk);
			const int64_t count = osk_models(sct, pl.kind, pl.models);
			if (sct.get(pl.kind, Variant()).get_type() != Variant::DICTIONARY) {
				continue;
			}
			if (count < 4) {
				continue;
			}
			pl.wooded = pl.kind != String("boulder") && pl.kind != String("shrub");
			pl.dens = double(count) / (size * size) * (pl.wooded ? 1.7 : 0.5) * far_cover;
			asked += pl.dens * area * (pl.wooded ? 0.4 : (pl.kind == String("shrub") ? 0.25 : 0.8));
			plans.push_back(pl);
		}
		const double budget = 7000.0 * g_clampf(far_cover, 0.25, 2.0) * g_clampf(area / 1.0e6, 0.4, 3.0);
		const double trim = g_minf(1.0, budget / g_maxf(asked, 1.0));
		const double inner = hf + double(frame) * chunk;
		const double ring = size + 2.0 * double(frame) * chunk;
		const double rstp = ring / double(ring_quads);
		auto corner = [&](int qi, int qj) -> double {
			const int64_t id = (int64_t(qi) << 32) ^ int64_t(uint32_t(qj));
			auto f = heights.find(id);
			if (f != heights.end()) {
				return f->second;
			}
			const double v = edge_height(E, double(qi) * rstp - ring * 0.5, double(qj) * rstp - ring * 0.5);
			heights[id] = v;
			return v;
		};
		// VistaEdge.drawn_height
		auto drawn_height = [&](double x, double z) -> double {
			if (std::abs(x) <= inner && std::abs(z) <= inner) {
				return edge_height(E, x, z);
			}
			const double gx = (x + ring * 0.5) / rstp;
			const double gz = (z + ring * 0.5) / rstp;
			const int i = int(std::floor(gx));
			const int j = int(std::floor(gz));
			const double fx = gx - i;
			const double fz = gz - j;
			const double c0 = corner(i, j);
			const double c1 = corner(i + 1, j);
			const double c2 = corner(i, j + 1);
			const double c3 = corner(i + 1, j + 1);
			if (fx + fz <= 1.0) {
				return c0 + (c1 - c0) * fx + (c2 - c0) * fz;
			}
			return c3 + (c2 - c3) * (1.0 - fx) + (c1 - c3) * (1.0 - fz);
		};
		double salt = 0.0;
		for (const Plan &plan : plans) {
			const bool shrub = plan.kind == String("shrub");
			const float *models = plan.models.data();
			const double stp = g_maxf(1.0 / std::sqrt(g_maxf(plan.dens * trim, 1e-6)), 2.5);
			const int ki = O.kind(plan.kind);
			const int count = int(plan.models.size() / 16);
			salt += 31.0;
			const double flim = hf + far;
			const int j0 = int(std::ceil(-flim / stp));
			const int j1 = int(std::floor(flim / stp));
			for (int cj = j0; cj <= j1; cj++) {
				const bool inside_rows = std::abs(double(cj) * stp) < hf - stp;
				for (int ci = j0; ci <= j1; ci++) {
					if (inside_rows && std::abs(double(ci) * stp) < hf - stp) {
						continue;
					}
					const double px = (double(ci) + osk_rnd(ci, cj, salt + 1.0) - 0.5) * stp;
					const double pz = (double(cj) + osk_rnd(ci, cj, salt + 2.0) - 0.5) * stp;
					const double o = osk_out_dist(hf, px, pz);
					if (o <= reach * 0.2 || o >= far || !osk_open_side(hf, seams, px, pz)) {
						continue;
					}
					if (shrub && o > 150.0) {
						continue;
					}
					const double wob = UtilityFunctions::sin(px * 0.019 + 0.7) * UtilityFunctions::sin(pz * 0.023 + 2.2);
					double p = g_smoothstep(reach * 0.2, reach * 0.9, o) * (1.0 - g_smoothstep(0.7, 1.0, o / far + wob * 0.12));
					if (plan.wooded) {
						p *= g_smoothstep(0.56, 0.44, edge_noise(E, px / 260.0, pz / 260.0, 0, 2));
					}
					if (osk_rnd(ci, cj, salt + 3.0) >= p) {
						continue;
					}
					if (osk_in_river(E, px, pz)) {
						continue;
					}
					const double y = drawn_height(px, pz);
					if (has_water && y < water_level + 0.25) {
						continue;
					}
					if (plan.wooded && y > tree_line) {
						continue;
					}
					int mi = int(osk_rnd(ci, cj, salt + 4.0) * double(count));
					if (mi > count - 1) {
						mi = count - 1;
					}
					const int m = mi * 16;
					const double ang = osk_rnd(ci, cj, salt + 5.0) * SC_TAU;
					const double ca = UtilityFunctions::cos(ang);
					const double sa = UtilityFunctions::sin(ang);
					const Vector2i kk(int(std::floor((px + hf) / chunk)), int(std::floor((pz + hf) / chunk)));
					const float row[16] = {
						float(ca * models[m] + sa * models[m + 8]), float(ca * models[m + 1] + sa * models[m + 9]), float(ca * models[m + 2] + sa * models[m + 10]), float(px),
						models[m + 4], models[m + 5], models[m + 6], float(y - 0.25),
						float(-sa * models[m] + ca * models[m + 8]), float(-sa * models[m + 1] + ca * models[m + 9]), float(-sa * models[m + 2] + ca * models[m + 10]), float(pz),
						float(osk_rnd(ci, cj, salt + 6.0)), models[m + 13], models[m + 14], models[m + 15] };
					O.add(ki, kk, row);
				}
			}
			O.keep(ki);
		}
	}

	// VistaEdge._thicket: a belt of the map's own bushes, trees and boulders behind the walls
	if (thicket > 0.0) {
		struct TPlan {
			const char *kind;
			double step, share;
			int need;
			double grow;
		};
		static const TPlan TPLANS[5] = { { "shrub", 2.2, 0.62, 8, 1.35 }, { "broadleaf", 4.5, 0.5, 30, 1.0 }, { "conifer", 4.5, 0.5, 30, 1.0 },
			{ "boulder", 7.0, 0.3, 3, 1.0 }, { "rock", 5.0, 0.3, 3, 1.3 } };
		double asked = 0.0;
		for (const TPlan &plan : TPLANS) {
			asked += size * 4.0 * 8.0 / (plan.step * plan.step) * plan.share;
		}
		const double widen = std::sqrt(g_maxf(asked / (4000.0 * g_clampf(thicket, 0.25, 2.0)), 1.0)) / std::sqrt(g_clampf(thicket, 0.25, 2.0));
		double salt = 500.0;
		std::vector<float> models_v;
		for (const TPlan &plan : TPLANS) {
			const String kind(plan.kind);
			const int64_t have = osk_models(sct, kind, models_v);
			salt += 17.0;
			if (have < plan.need) {
				continue;
			}
			const float *models = models_v.data();
			const int count = int(models_v.size() / 16);
			const double stp = plan.step * g_maxf(widen, 0.6);
			const double grow = plan.grow;
			const bool tree = kind == String("broadleaf") || kind == String("conifer");
			const int ki = O.kind(kind);
			const double tlim = hf + 9.0;
			const int a0 = int(std::ceil(-tlim / stp));
			const int a1 = int(std::floor(tlim / stp));
			for (int cj = a0; cj <= a1; cj++) {
				const bool inside_rows = std::abs(double(cj) * stp) < hf - stp;
				for (int ci = a0; ci <= a1; ci++) {
					if (inside_rows && std::abs(double(ci) * stp) < hf - stp) {
						continue;
					}
					const double px = (double(ci) + osk_rnd(ci, cj, salt + 1.0) - 0.5) * stp;
					const double pz = (double(cj) + osk_rnd(ci, cj, salt + 2.0) - 0.5) * stp;
					const double o = osk_out_dist(hf, px, pz);
					if (o < (tree ? 2.5 : 0.8) || o > 9.0 || !osk_open_side(hf, seams, px, pz)) {
						continue;
					}
					if (osk_rnd(ci, cj, salt + 3.0) >= plan.share) {
						continue;
					}
					if (osk_in_river(E, px, pz)) {
						continue;
					}
					const double y = edge_height(E, px, pz);
					if (has_water && y < water_level + 0.25) {
						continue;
					}
					if (tree && y > tree_line) {
						continue;
					}
					int mi = int(osk_rnd(ci, cj, salt + 4.0) * double(count));
					if (mi > count - 1) {
						mi = count - 1;
					}
					const int m = mi * 16;
					const double ang = osk_rnd(ci, cj, salt + 5.0) * SC_TAU;
					const double ca = UtilityFunctions::cos(ang) * grow;
					const double sa = UtilityFunctions::sin(ang) * grow;
					const Vector2i kk(int(std::floor((px + hf) / chunk)), int(std::floor((pz + hf) / chunk)));
					const float row[16] = {
						float(ca * models[m] + sa * models[m + 8]), float(ca * models[m + 1] + sa * models[m + 9]), float(ca * models[m + 2] + sa * models[m + 10]), float(px),
						float(double(models[m + 4]) * grow), float(double(models[m + 5]) * grow), float(double(models[m + 6]) * grow), float(y - 0.1),
						float(-sa * models[m] + ca * models[m + 8]), float(-sa * models[m + 1] + ca * models[m + 9]), float(-sa * models[m + 2] + ca * models[m + 10]), float(pz),
						float(osk_rnd(ci, cj, salt + 6.0)), models[m + 13], models[m + 14], models[m + 15] };
					O.add(ki, kk, row);
				}
			}
			O.keep(ki);
		}
	}

	for (int ki : O.order) {
		const ScKind &K = O.kinds[size_t(ki)];
		Dictionary per;
		for (size_t q = 0; q < K.keys.size(); q++) {
			PackedFloat32Array arr;
			arr.resize(int64_t(K.bufs[q].size()));
			if (!K.bufs[q].empty()) {
				memcpy(arr.ptrw(), K.bufs[q].data(), K.bufs[q].size() * sizeof(float));
			}
			per[K.keys[q]] = arr;
		}
		out[K.name] = per;
	}
	return out;
}

// ------------------------------------------------------------------ the ground's maps
// The row passes of VistaMasks.compute that come before the weights: what each cell of the
// maps is (height, slope, distances, under water), how wooded it wants to be, and which
// zone it falls in. Each is the GDScript's own loop, line for line, for rows j0..j1 (and
// columns i0..i1), and is safe to call from several threads at once.

// `basics`: [hm, slope, rd, pd, rdd, fdm, under, steep, surf] for rows j0..j1.
Array VistaNative::mask_basics(const Dictionary &P, int j0, int j1) const {
	const PackedFloat32Array h_a = P["h"];
	const PackedFloat32Array river_a = P["river_dist"];
	const PackedFloat32Array path_a = P["path_dist"];
	const PackedFloat32Array road_a = P["road_src"];
	const PackedFloat32Array feat_a = P["feat_src"];
	const PackedFloat32Array pond_a = P["pond_src"];
	const int n = P["n"];
	const int m = P["m"];
	const int step = P["step"];
	const double spn = P["spn"];
	const double wl = P["wl"];
	const bool has_water = P["has_water"];
	const double road_half = P["road_half"];
	const double path_half0 = P["path_half0"];
	const int64_t nn = int64_t(n) * n;
	const bool has_road = road_a.size() == nn;
	const bool has_feat = feat_a.size() == nn;
	const bool has_ponds = pond_a.size() == nn;
	const int c = (j1 - j0) * m;
	PackedFloat32Array hm_o, slope_o, rd_o, pd_o, rdd_o, fdm_o, surf_o;
	PackedByteArray under_o, steep_o;
	hm_o.resize(c);
	slope_o.resize(c);
	rd_o.resize(c);
	pd_o.resize(c);
	rdd_o.resize(c);
	fdm_o.resize(c);
	surf_o.resize(c);
	under_o.resize(c);
	steep_o.resize(c);
	Array res;
	if (c <= 0 || h_a.size() < nn || river_a.size() < nn || path_a.size() < nn) {
		return res;
	}
	const float *h = h_a.ptr();
	const float *river_dist = river_a.ptr();
	const float *path_dist = path_a.ptr();
	const float *road_src = road_a.ptr();
	const float *feat_src = feat_a.ptr();
	const float *pond_src = pond_a.ptr();
	float *hm = hm_o.ptrw();
	float *slope = slope_o.ptrw();
	float *rd = rd_o.ptrw();
	float *pd = pd_o.ptrw();
	float *rdd = rdd_o.ptrw();
	float *fdm = fdm_o.ptrw();
	float *surf = surf_o.ptrw();
	uint8_t *under = under_o.ptrw();
	uint8_t *steep = steep_o.ptrw();
	for (int j = j0; j < j1; j++) {
		for (int i = 0; i < m; i++) {
			const int gi = i * step;
			const int gj = j * step;
			const int gk = gj * n + gi;
			const int kk = (j - j0) * m + i;
			const double hv = h[gk];
			hm[kk] = h[gk];
			const int ia = gi - 1 > 0 ? gi - 1 : 0;
			const int ib = gi + 1 < n - 1 ? gi + 1 : n - 1;
			const int ja = gj - 1 > 0 ? gj - 1 : 0;
			const int jb = gj + 1 < n - 1 ? gj + 1 : n - 1;
			const double gx = (double(h[gj * n + ib]) - double(h[gj * n + ia])) / (double(ib - ia) * spn);
			const double gz = (double(h[jb * n + gi]) - double(h[ja * n + gi])) / (double(jb - ja) * spn);
			const double sl = UtilityFunctions::atan(std::sqrt(gx * gx + gz * gz)) * (180.0 / 3.14159265358979323846);
			slope[kk] = float(sl);
			rd[kk] = river_dist[gk];
			pd[kk] = path_dist[gk];
			rdd[kk] = has_road ? road_src[gk] : float(1e9);
			fdm[kk] = has_feat ? feat_src[gk] : float(1e9);
			pd[kk] = float(g_minf(double(pd[kk]), double(rdd[kk]) - road_half + path_half0));
			under[kk] = 0;
			surf[kk] = float(-1e9);
			if (has_water && hv < wl) {
				under[kk] = 1;
				surf[kk] = float(wl);
			}
			if (has_ponds && double(pond_src[gk]) > hv) {
				under[kk] = 1;
				surf[kk] = float(g_maxf(double(surf[kk]), double(pond_src[gk])));
			}
			steep[kk] = sl > 40.0 ? 1 : 0;
		}
	}
	res.push_back(hm_o);
	res.push_back(slope_o);
	res.push_back(rd_o);
	res.push_back(pd_o);
	res.push_back(rdd_o);
	res.push_back(fdm_o);
	res.push_back(under_o);
	res.push_back(steep_o);
	res.push_back(surf_o);
	return res;
}

// `scoring`: [fscore, land_scores] for rows j0..j1 and columns i0..i1.
Array VistaNative::mask_scores(const Dictionary &P, int j0, int j1, int i0, int i1) const {
	const PackedFloat32Array slope_a = P["slope"];
	const PackedFloat32Array rd_a = P["rd"];
	const PackedByteArray under_a = P["under"];
	const Ref<FastNoiseLite> mn = P["mn"];
	const int m = P["m"];
	const double size = P["size"];
	const double cell = P["cell"];
	const double ox = P["ox"];
	const double oz = P["oz"];
	const float *slope = slope_a.ptr();
	const float *rd = rd_a.ptr();
	const uint8_t *under = under_a.ptr();
	const int w = i1 - i0;
	PackedFloat32Array fscore_o;
	fscore_o.resize(int64_t(j1 - j0) * w);
	float *fscore = fscore_o.ptrw();
	std::vector<float> land;
	for (int j = j0; j < j1; j++) {
		const double z = -size * 0.5 + double(j) * cell;
		for (int i = i0; i < i1; i++) {
			const double x = -size * 0.5 + double(i) * cell;
			const int k = j * m + i;
			const int kk = (j - j0) * w + i - i0;
			const bool by_river = rd[k] < 60.0;
			fscore[kk] = float(mn->get_noise_2d((x + ox) * 1.7 + 500.0, (z + oz) * 1.7) * 0.6 + mn->get_noise_2d((x + ox), (z + oz)) * 0.4 -
					g_smoothstep(20.0, 34.0, slope[k]) * 0.3 + (by_river ? 0.2 : 0.0) * 0.5);
			if (under[k] == 0 && j % 4 == 0 && i % 4 == 0) {
				land.push_back(float(double(fscore[kk]) - (by_river ? 0.1 : 0.0)));
			}
		}
	}
	PackedFloat32Array land_o;
	land_o.resize(int64_t(land.size()));
	if (!land.empty()) {
		memcpy(land_o.ptrw(), land.data(), land.size() * sizeof(float));
	}
	Array res;
	res.push_back(fscore_o);
	res.push_back(land_o);
	return res;
}

// `zoning`: [zone, wood, wet, foot, top, shore] for rows j0..j1 and columns i0..i1.
Array VistaNative::mask_zones(const Dictionary &P, int j0, int j1, int i0, int i1) const {
	const PackedFloat32Array hm_a = P["hm"];
	const PackedFloat32Array slope_a = P["slope"];
	const PackedFloat32Array rd_a = P["rd"];
	const PackedFloat32Array water_a = P["water_d"];
	const PackedByteArray under_a = P["under"];
	const PackedByteArray steep_a = P["steep"];
	const PackedFloat32Array cliff_d_a = P["cliff_d"];
	const PackedFloat32Array cliff_src_a = P["cliff_src"];
	const PackedFloat32Array fscore_a = P["fscore"];
	const PackedByteArray paint_a = P["paint"];
	const Ref<FastNoiseLite> mn = P["mn"];
	const Ref<FastNoiseLite> pn = P["pn"];
	const int m = P["m"];
	const double size = P["size"];
	const double cell = P["cell"];
	const double ox = P["ox"];
	const double oz = P["oz"];
	const double moist_bias = P["moist_bias"];
	const double river_half = P["river_half"];
	const bool any_water = P["any_water"];
	const double shore_w = P["shore_w"];
	const bool river_dry = P["river_dry"];
	const double cliff_spread = P["cliff_spread"];
	const bool desert = P["desert"];
	const bool coastal = P["coastal"];
	const bool has_water = P["has_water"];
	const double wl = P["wl"];
	const double tree_line = P["tree_line"];
	const double snow_line = P["snow_line"];
	const double rock_slope = P["rock_slope"];
	const double f_thresh = P["f_thresh"];
	const float *hm = hm_a.ptr();
	const float *slope = slope_a.ptr();
	const float *rd = rd_a.ptr();
	const float *water_d = water_a.ptr();
	const uint8_t *under = under_a.ptr();
	const uint8_t *steep = steep_a.ptr();
	const float *cliff_d = cliff_d_a.ptr();
	const float *cliff_src = cliff_src_a.ptr();
	const float *fscore = fscore_a.ptr();
	const uint8_t *paint = paint_a.ptr();
	const bool painted = paint_a.size() == int64_t(m) * m;
	const int w = i1 - i0;
	const int64_t c = int64_t(j1 - j0) * w;
	PackedByteArray zone_o;
	PackedFloat32Array wood_o, wet_o, foot_o, top_o, shore_o;
	zone_o.resize(c);
	wood_o.resize(c);
	wet_o.resize(c);
	foot_o.resize(c);
	top_o.resize(c);
	shore_o.resize(c);
	foot_o.fill(0.0f);
	top_o.fill(0.0f);
	shore_o.fill(0.0f);
	uint8_t *zone = zone_o.ptrw();
	float *wood = wood_o.ptrw();
	float *wet = wet_o.ptrw();
	float *foot = foot_o.ptrw();
	float *top = top_o.ptrw();
	float *shore = shore_o.ptrw();
	for (int j = j0; j < j1; j++) {
		const double z = -size * 0.5 + double(j) * cell;
		for (int i = i0; i < i1; i++) {
			const double x = -size * 0.5 + double(i) * cell;
			const int k = j * m + i;
			const int kk = (j - j0) * w + i - i0;
			const double hv = hm[k];
			const double sl = slope[k];
			double moist = g_clampf(mn->get_noise_2d((x + ox), (z + oz)) * 0.55 + 0.5 + (moist_bias - 0.5) * 0.8, 0.0, 1.0);
			const double near_river = 1.0 - g_smoothstep(river_half, river_half + 40.0, rd[k]);
			moist = g_clampf(moist + near_river * 0.25, 0.0, 1.0);
			const double wd = any_water ? double(water_d[k]) : 1e9;
			const double lake_near = 1.0 - g_smoothstep(0.0, 30.0, wd);
			moist = g_clampf(moist + lake_near * 0.25, 0.0, 1.0);

			// shore and river bank wetness
			double wv = 0.0;
			if (any_water && under[k] == 0) {
				wv = 1.0 - g_smoothstep(0.0, shore_w, wd);
				shore[kk] = float(1.0 - g_smoothstep(0.0, shore_w * 2.5, wd));
			}
			if (!river_dry) {
				wv = g_maxf(wv, 1.0 - g_smoothstep(river_half, river_half + shore_w, rd[k]));
			}
			if (under[k] == 1) {
				wv = 1.0;
			}
			wet[kk] = float(wv);

			// cliffs
			if (steep[k] == 0 && cliff_d[k] < cliff_spread) {
				const double f = 1.0 - double(cliff_d[k]) / cliff_spread;
				if (hv < double(cliff_src[k]) - 1.5) {
					foot[kk] = float(f * (0.6 + pn->get_noise_2d((x + ox), (z + oz)) * 0.4));
				} else {
					top[kk] = float(f);
				}
			} else if (steep[k] == 1) {
				top[kk] = 0.0f;
			}

			// automatic zone
			int zid = 0;
			if (desert) {
				zid = 7;
				if (moist > 0.55 || near_river > 0.4) {
					zid = 2;
				}
			}
			if (!desert && fscore[k] > f_thresh && sl < 34.0) {
				zid = 1;
			}
			if (!desert && moist > 0.78 && sl < 6.0 && (near_river > 0.3 || lake_near > 0.3)) {
				zid = 5;
			}
			if (hv > tree_line + pn->get_noise_2d((x + ox) * 0.3, (z + oz) * 0.3) * 12.0) {
				zid = 6;
			}
			if (coastal && has_water && wd < 26.0 + mn->get_noise_2d((x + ox) * 3.0, (z + oz) * 3.0) * 14.0 && hv < wl + 4.0) {
				zid = 4;
			}
			if (sl > rock_slope + 8.0 || hv > snow_line + 30.0) {
				zid = 3;
			}
			if (painted && paint[k] > 0) {
				zid = paint[k] - 1;
			}
			zone[kk] = uint8_t(zid);
			wood[kk] = zid == 1 ? 1.0f : 0.0f;
		}
	}
	Array res;
	res.push_back(zone_o);
	res.push_back(wood_o);
	res.push_back(wet_o);
	res.push_back(foot_o);
	res.push_back(top_o);
	res.push_back(shore_o);
	return res;
}

// ------------------------------------------------------------------ the land's first shape
// The two row passes of VistaHeightfield.generate_base: the landform before erosion
// (`shape_rows`) and the fine detail laid over the eroded land (`fine_rows`).
namespace {

// Godot's fposmod
inline double g_fposmod(double x, double y) {
	double value = std::fmod(x, y);
	if (((value < 0) && (y > 0)) || ((value > 0) && (y < 0))) {
		value += y;
	}
	value += 0.0;
	return value;
}

// VistaHeightfield._curve_dist
inline double lf_curve_dist(const Vector2 *curve, int64_t count, double x, double z) {
	const double z0 = curve[0].y;
	const int64_t k = int64_t((z - z0) / 4.0);
	double best = 1e9;
	const Vector2 p = Vector2(real_t(x), real_t(z));
	if (k >= count) {
		return p.distance_to(curve[count - 1]);
	}
	for (int o = -6; o < 7; o++) {
		const int64_t q = k + o;
		if (q < 0 || q >= count) {
			continue;
		}
		const double d = p.distance_to(curve[q]);
		if (d < best) {
			best = d;
		}
	}
	return best;
}

// VistaHeightfield.valley_shape
inline double lf_valley(double d, double vdepth, double vwidth, bool alpine, double relief) {
	const double t = g_clampf(d / (vwidth * 0.5), 0.0, 1.0);
	const double u = 1.0 - t * t;
	double out = -(vdepth * u * u * (3.0 - 2.0 * u) * 0.5 + vdepth * u * 0.5);
	if (alpine) {
		out += relief * 0.55 * g_smoothstep(vwidth * 0.4, vwidth * 1.7, d);
	}
	return out;
}

} // namespace

Array VistaNative::land_rows(const Dictionary &P, int j0, int j1) const {
	const Ref<FastNoiseLite> hills = P["hills"];
	const Ref<FastNoiseLite> ridge = P["ridge"];
	const Ref<FastNoiseLite> plateau = P["plateau"];
	const Ref<FastNoiseLite> coastn = P["coastn"];
	const PackedVector2Array curve_a = P["curve"];
	const Vector2 *curve = curve_a.ptr();
	const int64_t curve_n = curve_a.size();
	const int e = P["e"];
	const double size = P["size"];
	const double sp = P["sp"];
	const double ox = P["ox"];
	const double oz = P["oz"];
	const double base_h = P["base_h"];
	const double relief = P["relief"];
	const double ridges = P["ridges"];
	const double vdepth = P["vdepth"];
	const double vwidth = P["vwidth"];
	const double bdepth = P["bdepth"];
	const double coast = P["coast"];
	const int steps = P["steps"];
	const double mesa_h = P["mesa_h"];
	const bool alpine = P["alpine"];
	const double island = P["island"];
	const double volcano = P["volcano"];
	const double crater = P["crater"];
	const double canyon = P["canyon"];
	const double canyon_w = P["canyon_w"];
	const Vector2 vcenter = P["vcenter"];
	const double vrad = P["vrad"];
	const double crad = P["crad"];
	const Array islands = P["islands"];
	std::vector<Vector2> isl_c;
	std::vector<double> isl_r;
	for (int64_t q = 0; q < islands.size(); q++) {
		const Array one = islands[q];
		isl_c.push_back(Vector2(one[0]));
		isl_r.push_back(double(one[1]));
	}
	PackedFloat32Array o_a;
	o_a.resize(int64_t(j1 - j0) * e);
	float *o = o_a.ptrw();
	Array res;
	if (curve_n < 1 && (vdepth > 0.0 || alpine || canyon > 0.0)) {
		return res;
	}
	for (int j = j0; j < j1; j++) {
		const double z = -size * 0.5 + double(j) * sp;
		for (int i = 0; i < e; i++) {
			const double x = -size * 0.5 + double(i) * sp;
			const double v = (hills->get_noise_2d(x + ox, z + oz) * 0.5 + 0.5);
			double hh = base_h + v * relief * (1.0 - ridges * 0.6);
			if (ridges > 0.0) {
				const double rv = ridge->get_noise_2d(x + ox, z + oz) * 0.5 + 0.5;
				hh += g_smoothstep(0.0, 1.0, rv) * rv * relief * ridges;
			}
			if (vdepth > 0.0 || alpine) {
				hh += lf_valley(lf_curve_dist(curve, curve_n, x, z), vdepth, vwidth, alpine, relief);
			}
			if (bdepth > 0.0) {
				const double rr = double(Vector2(real_t(x), real_t(z)).length()) / (size * 0.4);
				hh -= bdepth * (1.0 - g_smoothstep(0.0, 1.0, rr));
				hh += bdepth * 0.3 * g_smoothstep(0.85, 1.3, rr);
			}
			if (steps > 0) {
				const double p = plateau->get_noise_2d(x + ox, z + oz) * 0.5 + 0.5;
				for (int s = 0; s < steps; s++) {
					const double th = 0.42 + double(s) * 0.11;
					hh += mesa_h / double(steps) * g_smoothstep(th - 0.012, th + 0.012, p);
				}
			}
			if (coast > 0.0) {
				// VistaHeightfield.coast_shape
				const double wx = x + ox;
				const double wz = z + oz;
				const double ct = wz / (size * 0.5) + coastn->get_noise_2d(wx, wz) * 0.45;
				const double landf = 1.0 - g_smoothstep(-0.15, 0.55, ct);
				hh = g_lerp(hh, hh * landf - 14.0 * g_smoothstep(0.1, 0.9, ct), coast);
			}
			if (volcano > 0.0) {
				const double vd = Vector2(real_t(x), real_t(z)).distance_to(vcenter);
				const double ang = UtilityFunctions::atan2(z - double(vcenter.y), x - double(vcenter.x));
				const double gully = coastn->get_noise_2d(ang * 120.0, vd * 0.6) * 0.18;
				const double outer = volcano * UtilityFunctions::pow(1.0 - g_smoothstep(crad * 0.65, vrad, vd), 1.35) * (1.0 + gully);
				const double inner = crater * UtilityFunctions::pow(1.0 - g_smoothstep(crad * 0.2, crad, vd), 0.9);
				hh += outer - inner;
			}
			if (canyon > 0.0) {
				// VistaHeightfield.canyon_cut
				const double cd = lf_curve_dist(curve, curve_n, x, z);
				const double ct2 = cd / (canyon_w * 0.5) + coastn->get_noise_2d((x + ox) * 2.0, (z + oz) * 2.0) * 0.12;
				const double depth_f = 1.0 - g_smoothstep(0.35, 1.1, ct2);
				const double steps_c = 5.0;
				const double stepped = (std::floor(depth_f * steps_c) + g_smoothstep(0.7, 1.0, g_fposmod(depth_f * steps_c, 1.0))) / steps_c;
				hh -= canyon * stepped;
			}
			if (island > 0.0) {
				// VistaHeightfield.island_shape
				const double wx = x + ox;
				const double wz = z + oz;
				double mm = 0.0;
				const double nz = coastn->get_noise_2d(wx, wz) * 0.3;
				const Vector2 wp = Vector2(real_t(wx), real_t(wz));
				for (size_t q = 0; q < isl_c.size(); q++) {
					const double rr = double(wp.distance_to(isl_c[q])) / isl_r[q] + nz;
					mm = g_maxf(mm, 1.0 - g_smoothstep(0.25, 1.0, rr));
				}
				hh = g_lerp(hh, hh * mm - 22.0 * (1.0 - mm), island);
			}
			o[(j - j0) * e + i] = float(hh);
		}
	}
	res.push_back(o_a);
	return res;
}

Array VistaNative::fine_rows(const Dictionary &P, int j0, int j1) const {
	const PackedFloat32Array out_a = P["out"];
	const Ref<FastNoiseLite> fn = P["fn"];
	const int n = P["n"];
	const double size = P["size"];
	const double spn = P["spn"];
	const double ox = P["ox"];
	const double oz = P["oz"];
	const double fine = P["fine"];
	const float *out = out_a.ptr();
	PackedFloat32Array o_a;
	o_a.resize(int64_t(j1 - j0) * n);
	o_a.fill(0.0f);
	float *o = o_a.ptrw();
	Array res;
	if (out_a.size() < int64_t(n) * n) {
		return res;
	}
	const int ja = j0 > 1 ? j0 : 1;
	const int jb = j1 < n - 1 ? j1 : n - 1;
	for (int j = ja; j < jb; j++) {
		const double z = -size * 0.5 + double(j) * spn;
		for (int i = 1; i < n - 1; i++) {
			const int k = j * n + i;
			const double gx = (double(out[k + 1]) - double(out[k - 1])) / (2.0 * spn);
			const double gz = (double(out[k + n]) - double(out[k - n])) / (2.0 * spn);
			const double steep = g_clampf(std::sqrt(gx * gx + gz * gz), 0.0, 1.5);
			o[k - j0 * n] = float(fn->get_noise_2d(-size * 0.5 + double(i) * spn + ox, z + oz) * fine * (0.35 + steep * 0.6));
		}
	}
	res.push_back(o_a);
	return res;
}

// a[k] += b[k] for every k, as GDScript does it (a 64-bit sum stored back as 32-bit).
PackedFloat32Array VistaNative::add_to(const PackedFloat32Array &p_a, const PackedFloat32Array &p_b) const {
	PackedFloat32Array out = p_a;
	const int64_t count = p_a.size() < p_b.size() ? p_a.size() : p_b.size();
	float *w = out.ptrw();
	const float *b = p_b.ptr();
	for (int64_t k = 0; k < count; k++) {
		w[k] = float(double(w[k]) + double(b[k]));
	}
	return out;
}

// ------------------------------------------------------------------ rivers
// The three passes of VistaHeightfield.carve_rivers that go over the height grid: the cut
// along one river's line, the softening of the cut's sides, and the raising of the banks.
// GDScript changes its arrays where they stand, which a library cannot do, so each pass
// gives back the cells it changed and their new values, and the script writes them in.

// One river's cut: for each stretch of the line, the cells within reach.
Dictionary VistaNative::river_cut(const Dictionary &P) const {
	const PackedFloat32Array h_a = P["h"];
	const PackedVector2Array pts_a = P["pts"];
	const PackedFloat32Array bed_a = P["bed"];
	const PackedFloat32Array wys_a = P["wys"];
	const PackedFloat32Array rd_a = P["river_dist"];
	PackedFloat32Array near_d_a = P["near_d"];
	PackedFloat32Array near_y_a = P["near_y"];
	PackedFloat32Array near_w_a = P["near_w"];
	PackedFloat32Array near_e_a = P["near_e"];
	const int n = P["n"];
	const double size = P["size"];
	const double reach = P["reach"];
	const double half = P["half"];
	const double depth = P["depth"];
	const double bank_slope = P["bank_slope"];
	const double waterline = P["waterline"];
	const double edge = P["edge"];
	const bool dry = P["dry"];
	Dictionary res;
	const int64_t nn = int64_t(n) * n;
	const int64_t count = pts_a.size();
	if (n < 2 || h_a.size() < nn || rd_a.size() < nn || bed_a.size() < count || wys_a.size() < count ||
			(!dry && (near_d_a.size() < nn || near_y_a.size() < nn || near_w_a.size() < nn || near_e_a.size() < nn))) {
		return res;
	}
	const double sp = size / double(n - 1);
	const float *h = h_a.ptr();
	const Vector2 *pts = pts_a.ptr();
	const float *bed = bed_a.ptr();
	const float *wys = wys_a.ptr();
	std::vector<float> rd(rd_a.ptr(), rd_a.ptr() + nn);
	std::vector<uint8_t> rd_set(size_t(nn), 0);
	std::vector<int32_t> rd_cells;
	float *near_d = dry ? nullptr : near_d_a.ptrw();
	float *near_y = dry ? nullptr : near_y_a.ptrw();
	float *near_w = dry ? nullptr : near_w_a.ptrw();
	float *near_e = dry ? nullptr : near_e_a.ptrw();
	std::unordered_map<int32_t, double> cut;
	std::vector<int32_t> cut_cells;
	for (int64_t s = 1; s < count; s++) {
		const Vector2 a = pts[s - 1];
		const Vector2 b = pts[s];
		const int i0 = g_clampi(int((g_minf(a.x, b.x) - reach + size * 0.5) / sp), 0, n - 1);
		const int i1 = g_clampi(int((g_maxf(a.x, b.x) + reach + size * 0.5) / sp) + 1, 0, n - 1);
		const int j0 = g_clampi(int((g_minf(a.y, b.y) - reach + size * 0.5) / sp), 0, n - 1);
		const int j1 = g_clampi(int((g_maxf(a.y, b.y) + reach + size * 0.5) / sp) + 1, 0, n - 1);
		const Vector2 ab = b - a;
		const double len2 = g_maxf(ab.length_squared(), 1e-6);
		for (int j = j0; j <= j1; j++) {
			const double z = -size * 0.5 + double(j) * sp;
			for (int i = i0; i <= i1; i++) {
				const double x = -size * 0.5 + double(i) * sp;
				const Vector2 p = Vector2(real_t(x), real_t(z));
				const double t = g_clampf(double((p - a).dot(ab)) / len2, 0.0, 1.0);
				const double dist = p.distance_to(a + ab * real_t(t));
				if (dist > reach) {
					continue;
				}
				const int32_t k = j * n + i;
				if (dist < rd[size_t(k)]) {
					rd[size_t(k)] = float(dist);
					if (!rd_set[size_t(k)]) {
						rd_set[size_t(k)] = 1;
						rd_cells.push_back(k);
					}
				}
				if (!dry && dist < near_d[k]) {
					near_d[k] = float(dist);
					near_y[k] = float(g_lerp(wys[s - 1], wys[s], t));
					near_w[k] = float(waterline);
					near_e[k] = float(edge);
				}
				const double bh = g_lerp(bed[s - 1], bed[s], t);
				double target;
				if (dist < half) {
					const double u = dist / half;
					target = bh + depth * 0.75 * u * u;
				} else {
					target = bh + depth * 0.75 + (dist - half) * bank_slope;
				}
				if (target < h[k]) {
					const double f = 1.0 - g_smoothstep(reach * 0.7, reach, dist);
					const double amount = (double(h[k]) - target) * f;
					auto found = cut.find(k);
					if (found == cut.end()) {
						// (`amount > float(cut.get(k, 0.0))`: a cell is entered only by a cut above nothing)
						if (amount > 0.0) {
							cut[k] = amount;
							cut_cells.push_back(k);
						}
					} else if (amount > found->second) {
						found->second = amount;
					}
				}
			}
		}
	}
	PackedInt32Array h_idx;
	PackedFloat32Array h_val;
	h_idx.resize(int64_t(cut_cells.size()));
	h_val.resize(int64_t(cut_cells.size()));
	for (size_t q = 0; q < cut_cells.size(); q++) {
		const int32_t k = cut_cells[q];
		h_idx.set(int64_t(q), k);
		h_val.set(int64_t(q), float(double(h[k]) - cut[k]));
	}
	PackedInt32Array rd_idx;
	PackedFloat32Array rd_val;
	rd_idx.resize(int64_t(rd_cells.size()));
	rd_val.resize(int64_t(rd_cells.size()));
	for (size_t q = 0; q < rd_cells.size(); q++) {
		rd_idx.set(int64_t(q), rd_cells[q]);
		rd_val.set(int64_t(q), rd[size_t(rd_cells[q])]);
	}
	res["h_idx"] = h_idx;
	res["h_val"] = h_val;
	res["rd_idx"] = rd_idx;
	res["rd_val"] = rd_val;
	res["near_d"] = near_d_a;
	res["near_y"] = near_y_a;
	res["near_w"] = near_w_a;
	res["near_e"] = near_e_a;
	return res;
}

// VistaHeightfield._soften_river_sides: [cells, their heights after the four passes].
Array VistaNative::river_soften(const PackedFloat32Array &p_h, int n, const PackedFloat32Array &p_near_d, const PackedFloat32Array &p_near_e) const {
	Array res;
	const int64_t nn = int64_t(n) * n;
	if (n < 3 || p_h.size() < nn || p_near_d.size() < nn || p_near_e.size() < nn) {
		return res;
	}
	std::vector<float> h(p_h.ptr(), p_h.ptr() + nn);
	const float *near_d = p_near_d.ptr();
	const float *near_e = p_near_e.ptr();
	std::vector<int32_t> cells;
	std::vector<float> weight;
	for (int j = 1; j < n - 1; j++) {
		const int row = j * n;
		for (int i = 1; i < n - 1; i++) {
			const int k = row + i;
			const double d = near_d[k];
			if (d > 1e8 || d < near_e[k]) {
				continue;
			}
			cells.push_back(k);
			weight.push_back(float(g_smoothstep(near_e[k], double(near_e[k]) + 2.5, d)));
		}
	}
	PackedInt32Array idx;
	PackedFloat32Array val;
	if (cells.empty()) {
		res.push_back(idx);
		res.push_back(val);
		return res;
	}
	std::vector<float> out(cells.size());
	for (int pass_i = 0; pass_i < 4; pass_i++) {
		for (size_t c = 0; c < cells.size(); c++) {
			const int k = cells[c];
			const double av = (double(h[k]) * 2.0 + double(h[k - 1]) + double(h[k + 1]) + double(h[k - n]) + double(h[k + n]) +
					(double(h[k - n - 1]) + double(h[k - n + 1]) + double(h[k + n - 1]) + double(h[k + n + 1])) * 0.5) / 8.0;
			out[c] = float(g_lerp(h[k], av, weight[c]));
		}
		for (size_t c = 0; c < cells.size(); c++) {
			h[cells[c]] = out[c];
		}
	}
	idx.resize(int64_t(cells.size()));
	val.resize(int64_t(cells.size()));
	memcpy(idx.ptrw(), cells.data(), cells.size() * sizeof(int32_t));
	memcpy(val.ptrw(), out.data(), out.size() * sizeof(float));
	res.push_back(idx);
	res.push_back(val);
	return res;
}

// VistaHeightfield._river_banks: [cells, their heights].
Array VistaNative::river_banks(const PackedFloat32Array &p_h, int n, const PackedFloat32Array &p_near_d, const PackedFloat32Array &p_near_y,
		const PackedFloat32Array &p_near_w, const PackedFloat32Array &p_near_e, double water_level) const {
	Array res;
	const int64_t nn = int64_t(n) * n;
	if (p_h.size() < nn || p_near_d.size() < nn || p_near_y.size() < nn || p_near_w.size() < nn || p_near_e.size() < nn) {
		return res;
	}
	const float *h = p_h.ptr();
	const float *near_d = p_near_d.ptr();
	const float *near_y = p_near_y.ptr();
	const float *near_w = p_near_w.ptr();
	const float *near_e = p_near_e.ptr();
	std::vector<int32_t> cells;
	std::vector<float> vals;
	for (int64_t k = 0; k < nn; k++) {
		const double d = near_d[k];
		if (d > 1e8 || d < near_w[k] || d > double(near_e[k]) + 2.5) {
			continue;
		}
		const double wy = near_y[k];
		if (water_level > -999.0 && wy < water_level + 0.3) {
			continue;
		}
		const double need = wy + 0.12 + (d - double(near_w[k])) * 0.3;
		if (h[k] < need) {
			double f = 1.0 - g_smoothstep(double(near_e[k]) + 0.5, double(near_e[k]) + 2.5, d);
			if (water_level > -999.0) {
				f *= g_smoothstep(water_level + 0.3, water_level + 2.2, wy);
				f *= g_smoothstep(water_level - 1.2, water_level + 0.2, h[k]);
			}
			cells.push_back(int32_t(k));
			vals.push_back(float(g_lerp(h[k], need, f)));
		}
	}
	PackedInt32Array idx;
	PackedFloat32Array val;
	idx.resize(int64_t(cells.size()));
	val.resize(int64_t(cells.size()));
	if (!cells.empty()) {
		memcpy(idx.ptrw(), cells.data(), cells.size() * sizeof(int32_t));
		memcpy(val.ptrw(), vals.data(), vals.size() * sizeof(float));
	}
	res.push_back(idx);
	res.push_back(val);
	return res;
}


// ------------------------------------------------------------------ editor brushes
// VistaHeightfield.falloff.
static inline double brush_falloff(double d, int kind) {
	if (d >= 1.0) {
		return 0.0;
	}
	switch (kind) {
		case 1:
			return 1.0 - g_smoothstep(0.0, 1.0, d);
		case 2:
			return 1.0 - g_smoothstep(0.82, 1.0, d);
		case 3:
			return 1.0 - g_smoothstep(0.55, 1.0, d);
	}
	const double f = 1.0 - d * d;
	return f * f;
}

// The length of a Vector2 made of two doubles, as GDScript has it (32-bit).
static inline double brush_len(double dx, double dy) {
	return double(Vector2(real_t(dx), real_t(dy)).length());
}

Array VistaNative::brush(const PackedFloat32Array &p_delta, const PackedFloat32Array &p_h, int p_n, double p_size, int p_mode,
		const Vector2 &p_center, double p_radius, double p_rate, double p_flatten_to, double p_terrace_step,
		int p_fall, bool p_square, const Ref<FastNoiseLite> &p_noise, const Ref<FastNoiseLite> &p_ridge) const {
	Array out;
	const int n = p_n;
	if (n < 3 || p_h.size() != int64_t(n) * n || p_delta.size() != int64_t(n) * n) {
		return out;
	}
	const double size = p_size;
	const double sp = size / double(n - 1);
	const double ci = (double(p_center.x) + size * 0.5) / sp;
	const double cj = (double(p_center.y) + size * 0.5) / sp;
	const double rc = p_radius / sp;
	const int i0 = g_clampi(int(ci - rc) - 1, 1, n - 2);
	const int i1 = g_clampi(int(ci + rc) + 1, 1, n - 2);
	const int j0 = g_clampi(int(cj - rc) - 1, 1, n - 2);
	const int j1 = g_clampi(int(cj + rc) + 1, 1, n - 2);
	const double rate = p_rate;
	const double rcm = g_maxf(rc, 0.001);
	const float *dl = p_delta.ptr();
	const float *hsrc = p_h.ptr();
	// The heights under the brush and one cell around it, kept here as they change (the
	// smoothing modes read the neighbours already brushed, as the GDScript does in place).
	const int bw = i1 - i0 + 3;
	const int bh = j1 - j0 + 3;
	std::vector<float> hb(size_t(bw) * bh);
	for (int j = 0; j < bh; j++) {
		std::memcpy(&hb[size_t(j) * bw], hsrc + size_t(j0 - 1 + j) * n + (i0 - 1), sizeof(float) * bw);
	}
	std::vector<int32_t> idx;
	std::vector<float> dv;
	std::vector<float> hv;
	idx.reserve(size_t(bw) * bh);
	dv.reserve(size_t(bw) * bh);
	hv.reserve(size_t(bw) * bh);
	FastNoiseLite *noise = p_noise.ptr();
	FastNoiseLite *ridge = p_ridge.ptr();
	for (int j = j0; j <= j1; j++) {
		for (int i = i0; i <= i1; i++) {
			const double ddx = double(i) - ci;
			const double ddy = double(j) - cj;
			double d;
			if (p_square) {
				d = g_maxf(std::abs(ddx), std::abs(ddy)) / rcm;
			} else {
				d = brush_len(ddx, ddy) / rcm;
			}
			if (d >= 1.0) {
				continue;
			}
			const double f = brush_falloff(d, p_fall);
			const int k = j * n + i;
			const size_t b = size_t(j - j0 + 1) * bw + (i - i0 + 1);
			const double cur = hb[b];
			double change = 0.0;
			switch (p_mode) {
				case 8: { // mountain
					const double wx = -size * 0.5 + double(i) * sp;
					const double wz = -size * 0.5 + double(j) * sp;
					const double rd = brush_len(ddx, ddy) / rcm;
					const double peak = UtilityFunctions::pow(g_maxf(1.0 - rd, 0.0), 1.5);
					const double scale = g_maxf(p_radius * 0.45, 4.0);
					const double rg = (ridge ? double(ridge->get_noise_2d(wx / scale, wz / scale)) : 0.0) * 0.5 + 0.5;
					change = rate * 9.0 * peak * (0.45 + 0.75 * rg) * (p_fall != 0 ? f : 1.0);
				} break;
				case 9: { // ridge
					const double wx = -size * 0.5 + double(i) * sp;
					const double wz = -size * 0.5 + double(j) * sp;
					const double rd = brush_len(ddx, ddy) / rcm;
					const double crest = UtilityFunctions::pow(g_maxf(1.0 - rd, 0.0), 2.2);
					const double scale = g_maxf(p_radius * 0.3, 3.0);
					const double rg = (ridge ? double(ridge->get_noise_2d(wx / scale, wz / scale)) : 0.0) * 0.5 + 0.5;
					change = rate * 7.0 * crest * (0.75 + 0.5 * rg);
				} break;
				case 10: { // valley
					const double rd = brush_len(ddx, ddy) / rcm;
					const double bowl = 1.0 - g_smoothstep(0.0, 1.0, rd);
					const double avg = (double(hb[b - 1]) + double(hb[b + 1]) + double(hb[b - bw]) + double(hb[b + bw])) * 0.25;
					change = -rate * 6.0 * bowl + (avg - cur) * g_clampf(rate * 1.5 * f, 0.0, 0.5);
				} break;
				case 0:
					change = rate * 6.0 * f;
					break;
				case 1:
					change = -rate * 6.0 * f;
					break;
				case 2: { // smooth
					const double avg = (double(hb[b - 1]) + double(hb[b + 1]) + double(hb[b - bw]) + double(hb[b + bw])) * 0.25;
					change = (avg - cur) * g_clampf(rate * 4.0 * f, 0.0, 1.0);
				} break;
				case 3:
					change = (p_flatten_to - cur) * g_clampf(rate * 2.5 * f, 0.0, 1.0);
					break;
				case 4: { // roughen
					const double hsh = UtilityFunctions::sin(double(i) * 12.9898 + double(j) * 78.233) * 43758.5453;
					change = (hsh - std::floor(hsh) - 0.5) * rate * 3.0 * f;
				} break;
				case 7: { // noise
					const double wx = -size * 0.5 + double(i) * sp;
					const double wz = -size * 0.5 + double(j) * sp;
					change = (noise ? double(noise->get_noise_2d(wx, wz)) : 0.0) * rate * 5.0 * f;
				} break;
				case 5: { // terrace
					const double st = g_maxf(p_terrace_step, 0.25);
					const double tgt = std::round(cur / st) * st;
					change = (tgt - cur) * g_clampf(rate * 2.5 * f, 0.0, 1.0);
				} break;
				default:
					break;
			}
			const float nd = float(double(dl[k]) + change);
			const float nh = float(cur + change);
			hb[b] = nh;
			idx.push_back(k);
			dv.push_back(nd);
			hv.push_back(nh);
		}
	}
	PackedInt32Array o_idx;
	PackedFloat32Array o_d;
	PackedFloat32Array o_h;
	o_idx.resize(int64_t(idx.size()));
	o_d.resize(int64_t(idx.size()));
	o_h.resize(int64_t(idx.size()));
	if (!idx.empty()) {
		std::memcpy(o_idx.ptrw(), idx.data(), sizeof(int32_t) * idx.size());
		std::memcpy(o_d.ptrw(), dv.data(), sizeof(float) * idx.size());
		std::memcpy(o_h.ptrw(), hv.data(), sizeof(float) * idx.size());
	}
	out.push_back(o_idx);
	out.push_back(o_d);
	out.push_back(o_h);
	return out;
}

// ------------------------------------------------------------------ the overview map
PackedByteArray VistaNative::overview(const Dictionary &p_mk, const PackedColorArray &p_colors, double p_size, double p_wl, int p_res,
		double p_river_half, double p_road_half) const {
	PackedByteArray out;
	const int m = int(p_mk["m"]);
	const int res = p_res;
	const PackedFloat32Array hm_a = p_mk["heights"];
	const PackedByteArray s0_a = p_mk["splat0"];
	const PackedByteArray s1_a = p_mk["splat1"];
	const PackedFloat32Array dens_a = p_mk["density"];
	const PackedFloat32Array rd_a = p_mk["river_dist"];
	const PackedFloat32Array pd_a = p_mk["path_dist"];
	const PackedFloat32Array road_a = p_mk.get("road_dist", PackedFloat32Array());
	const double cell = double(p_mk["cell"]);
	const int64_t mm = int64_t(m) * m;
	if (m < 3 || res < 2 || p_colors.size() < 8 || hm_a.size() != mm || s0_a.size() != mm * 4 || s1_a.size() != mm * 4 ||
			dens_a.size() != mm || rd_a.size() != mm || pd_a.size() != mm) {
		return out;
	}
	const float *hm = hm_a.ptr();
	const uint8_t *s0 = s0_a.ptr();
	const uint8_t *s1 = s1_a.ptr();
	const float *dens = dens_a.ptr();
	const float *rd = rd_a.ptr();
	const float *pd = pd_a.ptr();
	const bool has_road = road_a.size() == mm;
	const float *road = has_road ? road_a.ptr() : nullptr;
	const Color *cols = p_colors.ptr();
	out.resize(int64_t(res) * res * 3);
	uint8_t *o = out.ptrw();
	const double f = double(m - 1) / double(res - 1);
	const double px_m = p_size / double(res);
	const double wl = p_wl;
	for (int j = 0; j < res; j++) {
		const int mj = g_clampi(int(double(j) * f), 1, m - 2);
		for (int i = 0; i < res; i++) {
			const int mi = g_clampi(int(double(i) * f), 1, m - 2);
			const int k = mj * m + mi;
			Color c(0, 0, 0);
			for (int q = 0; q < 4; q++) {
				c += cols[q] * float(double(s0[k * 4 + q]) / 255.0);
				c += cols[q + 4] * float(double(s1[k * 4 + q]) / 255.0);
			}
			c = c.lerp(Color(0.12, 0.24, 0.1), float(double(dens[k]) * 0.55));
			const double dx = (double(hm[k + 1]) - double(hm[k - 1])) / (2.0 * cell);
			const double dz = (double(hm[k + m]) - double(hm[k - m])) / (2.0 * cell);
			const double shade = g_clampf(0.85 - (dx + dz) * 0.9, 0.35, 1.3);
			c = c * float(shade);
			if (wl > -999.0 && double(hm[k]) < wl) {
				c = c.lerp(Color(0.13, 0.32, 0.45), float(g_clampf(0.55 + (wl - double(hm[k])) * 0.08, 0.0, 0.9)));
			}
			if (p_river_half > 0.0 && double(rd[k]) < g_maxf(p_river_half, px_m * 0.7)) {
				c = Color(0.18, 0.4, 0.55);
			}
			if (has_road && double(road[k]) < g_maxf(p_road_half, px_m * 0.7)) {
				c = Color(0.28, 0.28, 0.3);
			} else if (double(pd[k]) < g_maxf(1.2, px_m * 0.5)) {
				c = c.lerp(Color(0.75, 0.62, 0.42), 0.8f);
			}
			const size_t at = (size_t(j) * res + i) * 3;
			o[at] = uint8_t(int(g_clampf(double(c.r), 0.0, 1.0) * 255.0));
			o[at + 1] = uint8_t(int(g_clampf(double(c.g), 0.0, 1.0) * 255.0));
			o[at + 2] = uint8_t(int(g_clampf(double(c.b), 0.0, 1.0) * 255.0));
		}
	}
	return out;
}

// ------------------------------------------------------------------ thinned leaves
Array VistaNative::thin_cards(const PackedVector3Array &p_v, const PackedInt32Array &p_ix, const PackedVector2Array &p_uvs, double p_keep) const {
	PackedVector3Array v_a = p_v;
	const int64_t nv = v_a.size();
	const int64_t ni = p_ix.size();
	const int32_t *ix = p_ix.ptr();
	Vector3 *v = v_a.ptrw();
	const bool has_uv = p_uvs.size() == nv;
	const Vector2 *uvs = has_uv ? p_uvs.ptr() : nullptr;
	std::vector<int32_t> nix;
	nix.reserve(size_t(ni));
	const double keep = p_keep;
	const real_t grow = real_t(1.0 / std::sqrt(keep));
	int64_t q = 0;
	bool bad = false;
	while (q + 6 <= ni) {
		const int64_t b = (int64_t(ix[q]) / 4) * 4;
		bool card = true;
		for (int j = 0; j < 6; j++) {
			if (ix[q + j] < b || ix[q + j] > b + 3) {
				card = false;
				break;
			}
		}
		if (!card) {
			nix.push_back(ix[q]);
			nix.push_back(ix[q + 1]);
			nix.push_back(ix[q + 2]);
			q += 3;
			continue;
		}
		if (b < 0 || b + 3 >= nv) {
			bad = true;
			break;
		}
		const int64_t h = ((b / 4) * int64_t(2654435761LL)) % 1000;
		if (q + 12 <= ni && b + 7 < nv && double(v[b + 3].distance_squared_to(v[b + 4])) < 1e-8 &&
				double(v[b + 2].distance_squared_to(v[b + 5])) < 1e-8) {
			bool pair = true;
			for (int j = 6; j < 12; j++) {
				if (ix[q + j] < b + 4 || ix[q + j] > b + 7) {
					pair = false;
					break;
				}
			}
			if (pair) {
				if (double(h) < keep * 1000.0) {
					const Vector3 foot2 = v[b + 3];
					for (int j = 0; j < 8; j++) {
						v[b + j] = foot2 + (v[b + j] - foot2) * grow;
					}
					if (has_uv) {
						const int32_t o0 = int32_t(b);
						const int32_t o1 = int32_t(b + 1);
						const int32_t o2 = int32_t(b + 6);
						const int32_t o3 = int32_t(b + 7);
						nix.push_back(o0);
						nix.push_back(o1);
						nix.push_back(o2);
						nix.push_back(o0);
						nix.push_back(o2);
						nix.push_back(o3);
					} else {
						for (int j = 0; j < 12; j++) {
							nix.push_back(ix[q + j]);
						}
					}
				}
				q += 12;
				continue;
			}
		}
		if (double(h) < keep * 1000.0) {
			Vector3 c = (v[b] + v[b + 1] + v[b + 2] + v[b + 3]) * real_t(0.25);
			if (has_uv) {
				Vector3 foot;
				int feet = 0;
				const double least = g_minf(g_minf(double(uvs[b].x), double(uvs[b + 1].x)), g_minf(double(uvs[b + 2].x), double(uvs[b + 3].x)));
				for (int j = 0; j < 4; j++) {
					if (double(uvs[b + j].x) < least + 0.002) {
						foot += v[b + j];
						feet += 1;
					}
				}
				if (feet == 2) {
					c = foot * real_t(0.5);
				}
			}
			for (int j = 0; j < 4; j++) {
				v[b + j] = c + (v[b + j] - c) * grow;
			}
			for (int j = 0; j < 6; j++) {
				nix.push_back(ix[q + j]);
			}
		}
		q += 6;
	}
	Array out;
	if (bad) {
		return out;
	}
	while (q < ni) {
		nix.push_back(ix[q]);
		q += 1;
	}
	PackedInt32Array o_ix;
	o_ix.resize(int64_t(nix.size()));
	if (!nix.empty()) {
		std::memcpy(o_ix.ptrw(), nix.data(), sizeof(int32_t) * nix.size());
	}
	out.push_back(v_a);
	out.push_back(o_ix);
	return out;
}


// ------------------------------------------------------------------ a grid divided
PackedFloat32Array VistaNative::divided(const PackedFloat32Array &p_a, double p_by) const {
	PackedFloat32Array out;
	const int64_t count = p_a.size();
	out.resize(count);
	const float *a = p_a.ptr();
	float *o = out.ptrw();
	for (int64_t k = 0; k < count; k++) {
		o[k] = float(double(a[k]) / p_by);
	}
	return out;
}


// ------------------------------------------------------------------ the play area
// VistaPlayArea.depth: the distance to the area's edge at a point, between the four cell
// middles round it. The same sums in the same order as the script's, in doubles.
static inline double area_depth(const float *dist, int res, double size, double cell, double x, double z) {
	const double fx = (x + size * 0.5) / cell - 0.5;
	const double fz = (z + size * 0.5) / cell - 0.5;
	int i = int(Math::floor(fx));
	int j = int(Math::floor(fz));
	i = i < 0 ? 0 : (i > res - 2 ? res - 2 : i);
	j = j < 0 ? 0 : (j > res - 2 ? res - 2 : j);
	double tx = fx - double(i);
	double tz = fz - double(j);
	tx = tx < 0.0 ? 0.0 : (tx > 1.0 ? 1.0 : tx);
	tz = tz < 0.0 ? 0.0 : (tz > 1.0 ? 1.0 : tz);
	const int k = j * res + i;
	const double a = double(dist[k]);
	const double b = double(dist[k + 1]);
	const double c = double(dist[k + res]);
	const double d = double(dist[k + res + 1]);
	const double top = a + (b - a) * tx;
	const double bottom = c + (d - c) * tx;
	return top + (bottom - top) * tz;
}

PackedFloat32Array VistaNative::area_thin(const PackedFloat32Array &p_arr, const PackedFloat32Array &p_dist, int p_res, double p_size, double p_limit, const PackedFloat64Array &p_pads) const {
	const int64_t count = p_arr.size() / 16;
	const bool has_area = p_res >= 2 && p_dist.size() == int64_t(p_res) * p_res;
	const double cell = has_area ? p_size / double(p_res) : 1.0;
	const float *arr = p_arr.ptr();
	const float *dist = p_dist.ptr();
	const double *pads = p_pads.ptr();
	const int64_t pad_count = p_pads.size() / 3;
	PackedFloat32Array out;
	out.resize(count * 16);
	float *o = out.ptrw();
	int64_t w = 0;
	for (int64_t q = 0; q < count; q++) {
		const double x = double(arr[q * 16 + 3]);
		const double z = double(arr[q * 16 + 11]);
		if (has_area && area_depth(dist, p_res, p_size, cell, x, z) < -p_limit) {
			continue;
		}
		bool on_pad = false;
		for (int64_t p = 0; p < pad_count; p++) {
			const double dx = x - pads[p * 3];
			const double dz = z - pads[p * 3 + 1];
			const double lim = pads[p * 3 + 2];
			if (dx * dx + dz * dz < lim * lim) {
				on_pad = true;
				break;
			}
		}
		if (on_pad) {
			continue;
		}
		for (int f = 0; f < 16; f++) {
			o[w + f] = arr[q * 16 + f];
		}
		w += 16;
	}
	out.resize(w);
	return out;
}

PackedByteArray VistaNative::area_beyond(const PackedFloat32Array &p_dist, int p_res, double p_size, int p_m, double p_margin) const {
	PackedByteArray out;
	if (p_m < 2 || p_res < 2 || p_dist.size() != int64_t(p_res) * p_res) {
		return out;
	}
	out.resize(int64_t(p_m) * p_m);
	uint8_t *o = out.ptrw();
	memset(o, 0, size_t(p_m) * size_t(p_m));
	const float *dist = p_dist.ptr();
	const double cell = p_size / double(p_res);
	const double step = p_size / double(p_m - 1);
	// (a block of points at a time, as the script does: see VistaPlayArea.beyond)
	const int block = 16;
	const double reach = step * double(block) * 0.7072 + cell;
	for (int bj = 0; bj < p_m; bj += block) {
		const int j1 = bj + block < p_m ? bj + block : p_m;
		for (int bi = 0; bi < p_m; bi += block) {
			const int i1 = bi + block < p_m ? bi + block : p_m;
			const double d = area_depth(dist, p_res, p_size, cell,
					(double(bi) + double(i1 - bi - 1) * 0.5) * step - p_size * 0.5,
					(double(bj) + double(j1 - bj - 1) * 0.5) * step - p_size * 0.5);
			if (d > -p_margin + reach) {
				continue;
			}
			if (d < -p_margin - reach) {
				for (int j = bj; j < j1; j++) {
					for (int i = bi; i < i1; i++) {
						o[int64_t(j) * p_m + i] = 255;
					}
				}
				continue;
			}
			for (int j = bj; j < j1; j++) {
				const double z = double(j) * step - p_size * 0.5;
				for (int i = bi; i < i1; i++) {
					if (area_depth(dist, p_res, p_size, cell, double(i) * step - p_size * 0.5, z) < -p_margin) {
						o[int64_t(j) * p_m + i] = 255;
					}
				}
			}
		}
	}
	return out;
}


// ------------------------------------------------------------------ a tree's crown
Array VistaNative::crown_data(const PackedVector3Array &p_verts, const PackedVector3Array &p_normals, const PackedInt32Array &p_idx) const {
	Array out;
	const int64_t n = p_verts.size();
	if (n == 0 || p_normals.size() != n) {
		return out;
	}
	const Vector3 *verts = p_verts.ptr();
	const Vector3 *normals = p_normals.ptr();
	double lo = std::numeric_limits<double>::infinity();
	double hi = -std::numeric_limits<double>::infinity();
	Vector3 mid;
	for (int64_t i = 0; i < n; i++) {
		lo = g_minf(lo, double(verts[i].y));
		hi = g_maxf(hi, double(verts[i].y));
		mid += verts[i];
	}
	mid /= real_t(n);
	const int bands = 10;
	const double span = g_maxf(hi - lo, 0.01);
	float widest[10];
	float soft[10];
	for (int b = 0; b < bands; b++) {
		widest[b] = 0.0f;
	}
	for (int64_t i = 0; i < n; i++) {
		const Vector3 &v = verts[i];
		const int b = g_clampi(int((double(v.y) - lo) / span * double(bands)), 0, bands - 1);
		widest[b] = float(g_maxf(double(widest[b]), double(Vector2(v.x - mid.x, v.z - mid.z).length())));
	}
	for (int b = 0; b < bands; b++) {
		const int b0 = b - 1 > 0 ? b - 1 : 0;
		const int b1 = b + 1 < bands - 1 ? b + 1 : bands - 1;
		soft[b] = float(g_maxf(double(widest[b]), g_maxf(double(widest[b0]), double(widest[b1])) * 0.8));
	}
	PackedColorArray colors;
	colors.resize(n);
	Color *col = colors.ptrw();
	for (int64_t i = 0; i < n; i++) {
		const Vector3 &v = verts[i];
		const double hn = (double(v.y) - lo) / span;
		const double f = g_clampf(hn * double(bands) - 0.5, 0.0, double(bands) - 1.0);
		const int b0 = int(f);
		const int b1 = b0 + 1 < bands - 1 ? b0 + 1 : bands - 1;
		const double w = g_lerp(double(soft[b0]), double(soft[b1]), f - double(b0));
		const double d = g_clampf(double(Vector2(v.x - mid.x, v.z - mid.z).length()) / g_maxf(w, 0.05), 0.0, 1.0);
		col[i] = Color(float(g_maxf(d, g_smoothstep(0.72, 1.0, hn))), 0.0f, 0.0f, 1.0f);
	}
	PackedVector2Array faces;
	faces.resize(n);
	Vector2 *fc = faces.ptrw();
	for (int64_t i = 0; i < n; i++) {
		fc[i] = Vector2();
	}
	const int64_t ni = p_idx.size();
	const int32_t *idx = p_idx.ptr();
	for (int64_t t = 0; t + 2 < ni; t += 3) {
		const int32_t a = idx[t];
		const int32_t b = idx[t + 1];
		const int32_t c = idx[t + 2];
		if (a < 0 || b < 0 || c < 0 || a >= n || b >= n || c >= n) {
			return Array();
		}
		Vector3 fn = (verts[b] - verts[a]).cross(verts[c] - verts[a]);
		if (double(fn.length_squared()) < 1e-12) {
			continue;
		}
		fn = fn.normalized();
		if (double(fn.dot(normals[a] + normals[b] + normals[c])) < 0.0) {
			fn = -fn;
		}
		// octahedral packing
		fn /= real_t(std::abs(double(fn.x)) + std::abs(double(fn.y)) + std::abs(double(fn.z)));
		Vector2 e(fn.x, fn.z);
		if (double(fn.y) < 0.0) {
			e = Vector2(real_t((1.0 - std::abs(double(fn.z))) * (double(fn.x) >= 0.0 ? 1.0 : -1.0)),
					real_t((1.0 - std::abs(double(fn.x))) * (double(fn.z) >= 0.0 ? 1.0 : -1.0)));
		}
		e = (e * real_t(0.5) + Vector2(0.5, 0.5)).clamp(Vector2(real_t(0.004), real_t(0.004)), Vector2(1, 1));
		fc[a] = e;
		fc[b] = e;
		fc[c] = e;
	}
	out.push_back(colors);
	out.push_back(faces);
	return out;
}

// ------------------------------------------------------------------ collision shapes
int VistaNative::collision_trunks(const RID &p_body, const PackedFloat32Array &p_arr, const TypedArray<RID> &p_shapes, const RID &p_other) const {
	PhysicsServer3D *ps = PhysicsServer3D::get_singleton();
	if (ps == nullptr || !p_body.is_valid()) {
		return 0;
	}
	const float *arr = p_arr.ptr();
	const int64_t count = p_arr.size() / 16;
	const int known = int(p_shapes.size());
	std::vector<RID> shapes(known);
	for (int k = 0; k < known; k++) {
		shapes[k] = p_shapes[k];
	}
	int added = 0;
	for (int64_t q = 0; q < count; q++) {
		const float *a = arr + q * 16;
		const double sc = a[15];
		const int vi = int(double(a[14]) + 0.5);
		RID shape = (vi >= 0 && vi < known && shapes[vi].is_valid()) ? shapes[vi] : p_other;
		if (!shape.is_valid()) {
			continue;
		}
		const double s = g_clampf(sc, 0.5, 3.0);
		Transform3D xf;
		xf.basis = Basis().scaled(Vector3(real_t(s), 1.0f, real_t(s)));
		xf.origin = Vector3(a[3], real_t(double(a[7]) + 3.0 * s), a[11]);
		ps->body_add_shape(p_body, shape, xf);
		added++;
	}
	return added;
}

int VistaNative::collision_fixed(const RID &p_body, const PackedFloat32Array &p_arr, int p_kind, const RID &p_stone, double p_stone_radius, const RID &p_post) const {
	PhysicsServer3D *ps = PhysicsServer3D::get_singleton();
	if (ps == nullptr || !p_body.is_valid()) {
		return 0;
	}
	const float *arr = p_arr.ptr();
	const int64_t count = p_arr.size() / 16;
	int added = 0;
	for (int64_t q = 0; q < count; q++) {
		const float *a = arr + q * 16;
		const double sc = a[15];
		const Vector3 at(a[3], a[7], a[11]);
		Transform3D xf;
		if (p_kind == 0) {
			if (sc < 0.6) {
				continue;
			}
			const double f = sc / 0.75 * 0.82;
			xf.basis = Basis().scaled(Vector3(real_t(f), real_t(f), real_t(f)));
			xf.origin = at + Vector3(0, real_t(sc * 0.3 - 0.2 * f * p_stone_radius), 0);
			ps->body_add_shape(p_body, p_stone, xf);
		} else {
			const bool snag = p_kind == 2;
			const double tall = snag ? 5.0 : 0.8;
			const double wide = sc * (snag ? 0.9 : 1.3);
			xf.basis = Basis().scaled(Vector3(real_t(wide), real_t(tall * sc), real_t(wide)));
			xf.origin = at + Vector3(0, real_t(tall * 0.5 * sc), 0);
			ps->body_add_shape(p_body, p_post, xf);
		}
		added++;
	}
	return added;
}

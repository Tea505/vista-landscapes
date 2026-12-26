// See vista_patch_tracker.h. The search is VistaGrassField._want_gather, line for line.
#include "vista_patch_tracker.h"

#include <godot_cpp/core/class_db.hpp>

#include <cmath>

using namespace godot;

namespace {

inline uint64_t pack_key(int layer, int x, int z) {
	return (uint64_t(uint32_t(layer) & 0xFFFFu) << 48) | (uint64_t(uint32_t(x) & 0xFFFFFFu) << 24) | uint64_t(uint32_t(z) & 0xFFFFFFu);
}

inline int unpack24(uint64_t v) {
	const int32_t s = int32_t(uint32_t(v & 0xFFFFFFu) << 8);
	return s >> 8;
}

inline double maxd(double a, double b) { return a > b ? a : b; }

} // namespace

void VistaPatchTracker::_bind_methods() {
	ClassDB::bind_method(D_METHOD("reset"), &VistaPatchTracker::reset);
	ClassDB::bind_method(D_METHOD("step", "parts", "center", "reach", "margin"), &VistaPatchTracker::step);
}

void VistaPatchTracker::reset() {
	last.clear();
	last_order.clear();
}

Dictionary VistaPatchTracker::step(const PackedFloat64Array &p_parts, const Vector2 &p_center, double hf, double margin) {
	std::unordered_map<uint64_t, uint32_t> now;
	std::unordered_map<uint64_t, bool> always;
	std::vector<uint64_t> order;
	now.reserve(last.size() + 64);
	order.reserve(last_order.size() + 64);
	const double *d = p_parts.ptr();
	const int64_t count = p_parts.size() / 7;
	const double cx_cam = p_center.x;
	const double cz_cam = p_center.y;
	for (int64_t q = 0; q < count; q++) {
		const int li = int(d[q * 7]);
		const int pi = int(d[q * 7 + 1]);
		const double cs = d[q * 7 + 2];
		const double sp = d[q * 7 + 3];
		const double lo = d[q * 7 + 4] - margin - sp;
		const double hi = d[q * 7 + 5] + margin + sp;
		const bool every = d[q * 7 + 6] > 0.5;
		if (pi < 0 || pi > 31 || !(cs > 0.0)) {
			continue;
		}
		const int x0 = int(std::floor((cx_cam - hi) / cs));
		const int x1 = int(std::floor((cx_cam + hi) / cs));
		const int z0 = int(std::floor((cz_cam - hi) / cs));
		const int z1 = int(std::floor((cz_cam + hi) / cs));
		for (int cz = z0; cz <= z1; cz++) {
			for (int cx = x0; cx <= x1; cx++) {
				const double ax = double(cx) * cs;
				const double az = double(cz) * cs;
				if (ax > hf || ax + cs < -hf || az > hf || az + cs < -hf) {
					continue;
				}
				const double dmin = maxd(maxd(maxd(ax - cx_cam, cx_cam - ax - cs), 0.0), maxd(maxd(az - cz_cam, cz_cam - az - cs), 0.0));
				const double dmax = maxd(maxd(std::abs(ax - cx_cam), std::abs(ax + cs - cx_cam)), maxd(std::abs(az - cz_cam), std::abs(az + cs - cz_cam)));
				if (dmin > hi || dmax <= lo) {
					continue;
				}
				const uint64_t key = pack_key(li, cx, cz);
				auto f = now.find(key);
				if (f == now.end()) {
					now[key] = uint32_t(1) << pi;
					order.push_back(key);
					if (every) {
						always[key] = true;
					}
				} else {
					f->second |= uint32_t(1) << pi;
				}
			}
		}
	}
	PackedInt32Array changed;
	PackedInt32Array left;
	for (const uint64_t key : order) {
		const uint32_t mask = now[key];
		auto was = last.find(key);
		if (was == last.end() || was->second != mask || always.find(key) != always.end()) {
			changed.push_back(int32_t(key >> 48));
			changed.push_back(unpack24(key >> 24));
			changed.push_back(unpack24(key));
			changed.push_back(int32_t(mask));
		}
	}
	for (const uint64_t key : last_order) {
		if (now.find(key) == now.end()) {
			left.push_back(int32_t(key >> 48));
			left.push_back(unpack24(key >> 24));
			left.push_back(unpack24(key));
		}
	}
	last.swap(now);
	last_order.swap(order);
	Dictionary res;
	res["changed"] = changed;
	res["left"] = left;
	res["count"] = int64_t(last_order.size());
	return res;
}

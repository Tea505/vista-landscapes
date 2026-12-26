// Vista Landscapes: the heavy grid maths of building a landscape, in C++.
//
// Each function here is a copy of a GDScript one (named beside it) that gives the very same
// numbers: the grids are read as 32-bit floats and worked in 64-bit doubles in the same order
// as GDScript does, and stored back as 32-bit, so a map comes out the same, bit for bit,
// with or without this library. Where it cannot be loaded (a platform it was not built for),
// the GDScript versions run instead.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace godot {

class VistaNative : public RefCounted {
	GDCLASS(VistaNative, RefCounted)

protected:
	static void _bind_methods();

public:
	// VistaHeightfield._erode: droplet erosion of an e x e grid; returns the eroded grid.
	PackedFloat32Array erode(const PackedFloat32Array &p_h, int p_e, int64_t p_seed, double p_strength, int p_quality) const;
	// VistaMasks.distance_field: [distances, carry_out] (carry_out empty without carry_src).
	Array distance_field(const PackedByteArray &p_seed_mask, int p_m, double p_cell, const PackedFloat32Array &p_carry_src, const PackedFloat32Array &p_carry_out) const;
	// VistaMasks.blur: separable box blur, radius in cells.
	PackedFloat32Array blur(const PackedFloat32Array &p_src, int p_m, int p_radius) const;
	// VistaMasks.blur_part: the same blur for rows j0..j1 and columns c0..c1 only.
	PackedFloat32Array blur_part(const PackedFloat32Array &p_src, int p_m, int p_radius, int p_j0, int p_j1, int p_c0, int p_c1) const;
	// VistaGrassField.patch. Since version 3 the patches past the map's edge too, when
	// p_src holds "edge_data" (VistaEdge.native_data). noise: VistaEdge's noise picture.
	Dictionary grass_patch(const Dictionary &p_layer, const Dictionary &p_src, double p_x0, double p_z0, double p_s, const PackedByteArray &p_noise, int p_noise_w, int p_noise_h) const;
	// The same for many patches of one layer in one call (since version 4): the layer and
	// the map are read once. origins: x0, z0 of each patch; returns one grass_patch result each.
	Array grass_patches(const Dictionary &p_layer, const Dictionary &p_src, const PackedFloat64Array &p_origins, double p_s, const PackedByteArray &p_noise, int p_noise_w, int p_noise_h) const;
	// VistaGrassField._share: the clumps of a patch that take mesh `which` of `count`.
	PackedFloat32Array share(const PackedFloat32Array &p_buf, int p_which, int p_count) const;
	// VistaLandscape.height_at and normal_at for many local points at once (version 4).
	PackedFloat32Array heights_at(const PackedFloat32Array &p_h, int p_n, double p_size, const PackedVector2Array &p_points) const;
	PackedVector3Array normals_at(const PackedFloat32Array &p_h, int p_n, double p_size, const PackedVector2Array &p_points) const;
	// VistaHeightfield.raycast: where a ray first meets the ground (a Vector3), or nil.
	Variant raycast(const PackedFloat32Array &p_h, int p_n, double p_size, const Vector3 &p_from, const Vector3 &p_dir, double p_max_dist) const;
	// VistaMasks.compute's last and heaviest loop (the ground layers' weights, the edge
	// masks and the grass cover) for rows j0..j1 and columns i0..i1; P holds what it reads.
	// Returns [splat0, splat1, edges, grass]. Safe to call from several threads at once.
	Array weigh(const Dictionary &p_p, int p_j0, int p_j1, int p_i0, int p_i1) const;
	// Which version of these kernels this is (the GDScript side checks it).
	int version() const { return 4; }
};

} // namespace godot

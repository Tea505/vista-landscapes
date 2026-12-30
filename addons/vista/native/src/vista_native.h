// Vista Landscapes: the heavy grid maths of building a landscape, in C++.
//
// Each function here is a copy of a GDScript one (named beside it) that gives the very same
// numbers: the grids are read as 32-bit floats and worked in 64-bit doubles in the same order
// as GDScript does, and stored back as 32-bit, so a map comes out the same, bit for bit,
// with or without this library. Where it cannot be loaded (a platform it was not built for),
// the GDScript versions run instead.
#pragma once

#include <godot_cpp/variant/rid.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/classes/fast_noise_lite.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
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
	// VistaScatter.compute (version 5): what stands on the land. holes: the cut-away ground
	// (holes_m a side, or empty); pick and variant_of: VistaTrees' (a tree's species stays
	// in GDScript); shapes: VistaTrees.SHAPES.
	Dictionary scatter(const Dictionary &p_recipe, const PackedFloat32Array &p_h, int p_n, const Dictionary &p_masks, double p_chunk,
			const PackedByteArray &p_holes, int p_holes_m, const Callable &p_pick, const Callable &p_variant_of, int p_shapes) const;
	// VistaEdge.outskirts (version 5): what stands past the map's edge. edge:
	// VistaEdge.native_data; opts: seams, far_cover, thicket, tree_line, frame, ring_quads;
	// placed: what scatter gave.
	Dictionary outskirts(const Dictionary &p_edge, const Dictionary &p_opts, const Dictionary &p_placed, const PackedFloat32Array &p_h, double p_water_level, double p_chunk) const;
	// The row passes of VistaMasks.compute before the weights (version 6): the basics of
	// each cell, how wooded it wants to be, and its zone. Safe from several threads.
	Array mask_basics(const Dictionary &p_p, int p_j0, int p_j1) const;
	Array mask_scores(const Dictionary &p_p, int p_j0, int p_j1, int p_i0, int p_i1) const;
	Array mask_zones(const Dictionary &p_p, int p_j0, int p_j1, int p_i0, int p_i1) const;
	// The row passes of VistaHeightfield.generate_base (version 6): the landform before
	// erosion and the fine detail after it; add_to adds one grid to another.
	Array land_rows(const Dictionary &p_p, int p_j0, int p_j1) const;
	Array fine_rows(const Dictionary &p_p, int p_j0, int p_j1) const;
	PackedFloat32Array add_to(const PackedFloat32Array &p_a, const PackedFloat32Array &p_b) const;
	// The passes of VistaHeightfield.carve_rivers over the height grid (version 6). Each
	// gives back the cells it changed and their new values.
	Dictionary river_cut(const Dictionary &p_p) const;
	Array river_soften(const PackedFloat32Array &p_h, int p_n, const PackedFloat32Array &p_near_d, const PackedFloat32Array &p_near_e) const;
	Array river_banks(const PackedFloat32Array &p_h, int p_n, const PackedFloat32Array &p_near_d, const PackedFloat32Array &p_near_y,
			const PackedFloat32Array &p_near_w, const PackedFloat32Array &p_near_e, double p_water_level) const;
	// VistaMasks.compute's last and heaviest loop (the ground layers' weights, the edge
	// masks and the grass cover) for rows j0..j1 and columns i0..i1; P holds what it reads.
	// Returns [splat0, splat1, edges, grass]. Safe to call from several threads at once.
	Array weigh(const Dictionary &p_p, int p_j0, int p_j1, int p_i0, int p_i1) const;
	// One dab of an editor brush (version 7): VistaHeightfield.brush for every mode but
	// the erosion one. The grids are not changed here; the cells under the brush come
	// back as [their indices, their new sculpt values, their new heights].
	Array brush(const PackedFloat32Array &p_delta, const PackedFloat32Array &p_h, int p_n, double p_size, int p_mode,
			const Vector2 &p_center, double p_radius, double p_rate, double p_flatten_to, double p_terrace_step,
			int p_fall, bool p_square, const Ref<FastNoiseLite> &p_noise, const Ref<FastNoiseLite> &p_ridge) const;
	// VistaMasks.overview (version 7): the small top-down map, as RGB bytes.
	PackedByteArray overview(const Dictionary &p_mk, const PackedColorArray &p_colors, double p_size, double p_wl, int p_res,
			double p_river_half, double p_road_half) const;
	// VistaTrees.thin_cards (version 7): a leaf mesh with only `keep` of its cards, each
	// grown to keep the cover. uvs may be empty. Returns [vertices, indices].
	Array thin_cards(const PackedVector3Array &p_v, const PackedInt32Array &p_ix, const PackedVector2Array &p_uvs, double p_keep) const;

	// Every value of a grid divided by one number (version 7): the heights in the units
	// of the collision shape.
	PackedFloat32Array divided(const PackedFloat32Array &p_a, double p_by) const;

	// VistaTreeBuilder._crown_data (version 8): for a leaf mesh, how far out in its crown
	// each vertex is (the colour's red) and its face's direction packed into two numbers.
	// Returns [colours, faces].
	Array crown_data(const PackedVector3Array &p_verts, const PackedVector3Array &p_normals, const PackedInt32Array &p_idx) const;
	// The trunks of VistaLandscape.build_collision (version 8): a shape for every tree of
	// `arr` (sixteen numbers a tree, as VistaScatter gives them) added to a body of the
	// physics server, with no node made for it. shapes: the shape for each variant of
	// tree; other: the shape for a variant not listed. Returns how many were added.
	int collision_trunks(const RID &p_body, const PackedFloat32Array &p_arr, const TypedArray<RID> &p_shapes, const RID &p_other) const;
	// The boulders (kind 0), stumps (1) and snags (2) of build_collision (version 8),
	// likewise. stone: the ball for boulders with its radius; post: the cylinder for the
	// others. Returns how many were added.
	int collision_fixed(const RID &p_body, const PackedFloat32Array &p_arr, int p_kind, const RID &p_stone, double p_stone_radius, const RID &p_post) const;

	// Which version of these kernels this is (the GDScript side checks it).
	// VistaPlayArea.thin for one block of scattered things (version 9): the block (16
	// floats a thing) without those further than `limit` metres outside the play area
	// (dist: its distances, res x res cells over a map `size` metres wide; empty: no area)
	// and without those on a pad kept clear (pads: x, z and reach of each).
	PackedFloat32Array area_thin(const PackedFloat32Array &p_arr, const PackedFloat32Array &p_dist, int p_res, double p_size, double p_limit, const PackedFloat64Array &p_pads) const;
	// VistaPlayArea.beyond (version 9): for m x m points across the map, 255 where the
	// point lies further than `margin` metres outside the play area.
	PackedByteArray area_beyond(const PackedFloat32Array &p_dist, int p_res, double p_size, int p_m, double p_margin) const;

	int version() const { return 9; }
};

} // namespace godot

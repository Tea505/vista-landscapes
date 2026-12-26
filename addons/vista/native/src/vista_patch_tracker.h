// Vista Landscapes: which patches of grass and plants are in reach of the camera.
//
// VistaGrassField keeps the ground cover in square patches, a lattice of them for every
// layer, and shows each layer's parts in rings round the camera. Whenever the camera has
// moved, the field needs to know which patches have come into reach, which have changed
// ring and which have left. In GDScript that meant going through every patch in reach
// (a few thousand) at every step, a slice of it a frame. This class keeps the last
// answer and gives back only what changed, which at walking speed is a few dozen.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {

class VistaPatchTracker : public RefCounted {
	GDCLASS(VistaPatchTracker, RefCounted)

	// a patch (layer, x, z) -> which of its layer's parts are wanted, a bit each
	std::unordered_map<uint64_t, uint32_t> last;
	std::vector<uint64_t> last_order;

protected:
	static void _bind_methods();

public:
	// Forgets the last answer: the next step reports every patch in reach as new.
	void reset();
	// One step. parts: seven numbers for each part of each layer, layers and parts in
	// order: layer index, part index (under 32), the layer's patch size, its lattice step,
	// the part's band (from, to: distances from the camera), and 1 where the layer's
	// patches are to be reported at every step (grass that throws a shadow near the
	// camera). center: the camera's local x, z; reach: half the map plus its cover beyond;
	// margin: how far past its band a part is kept.
	// Returns {"changed": [layer, x, z, parts as bits] for each patch that is new, has
	// other parts than last time or is reported always, in the order VistaGrassField's
	// own search finds them; "left": [layer, x, z] for each that was in reach and is not;
	// "count": how many are in reach}.
	Dictionary step(const PackedFloat64Array &p_parts, const Vector2 &p_center, double p_reach, double p_margin);
	// Every patch of a whole map, for making them all up front (VistaGrassField.prebuild).
	// layers: three numbers for each layer: its patch size, its lattice step and how far
	// from the camera its outermost band ends. reach: half the map plus its cover beyond;
	// half: half the map; all_core: every patch counts as the map's own (the library
	// works out the ones past the edge too).
	// Returns [the map's own patches, the ones that reach past its edge], each as
	// layer, x, z for every patch, layer by layer, row by row.
	Array list_all(const PackedFloat64Array &p_layers, double p_reach, double p_half, double p_margin, bool p_all_core) const;
};

} // namespace godot

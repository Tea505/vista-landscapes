# VistaNative: the heavy maths in C++

A GDExtension with C++ copies of Vista's heaviest grid maths:

| GDScript | C++ (`VistaNative`) | About |
|---|---|---|
| `VistaHeightfield._erode` | `erode` | 20x quicker |
| `VistaMasks.distance_field` | `distance_field` | 45x |
| `VistaMasks.blur`, `blur_part` | `blur`, `blur_part` | 45x |
| `VistaGrassField.patch` (inside the map, and since version 3 past its edge too, with `VistaEdge`'s `keep`, `height` and `river_at`) | `grass_patch` | 12-20x inside the map, about 30x past the edge |
| `VistaMasks.compute`'s `weighing` | `weigh` | the ground weights, edge masks and grass cover |
| `VistaGrassField._work` (a run of patches of one layer) | `grass_patches` | the layer and the map are read once for the run: a fifth quicker than one patch a call |
| `VistaGrassField._share` | `share` | which plants of a patch take which scanned mesh: 5x |
| `VistaLandscape.heights_at`, `normals_at` | `heights_at`, `normals_at` | many points in one call: about 40x asking one by one |
| `VistaHeightfield.raycast` (`VistaLandscape.raycast`) | `raycast` | a ray against the ground: about 15x |

Each gives the same numbers as the GDScript to the last bit (values are read as 32-bit
floats and worked in 64-bit doubles in the same order; built without fused multiply-adds;
the engine's own random numbers, sin and cos), so a map is the same with or without it.
`VistaFast.native()` hands it out where it loaded; elsewhere the GDScript runs.
`tests/edge.gd` in the demo project compares the two on the patches past the edge.
`tests/native.gd` compares what version 4 added.
The library says which version of the kernels it holds (`version()`, 4 now); the scripts
also accept a version 2 or 3 library, and then do in GDScript what that version lacks.

Built for Windows and Linux (x86_64) against Godot 4.7.0, so it loads in any Godot 4.7 (a library built for a later patch release refuses to load in an earlier one). For another platform (macOS, ARM):

```
git clone https://github.com/godotengine/godot-cpp      # next to this folder's copy
(or use your own Godot's: godot --headless --dump-extension-api, and custom_api_file=)
scons platform=<macos|linux|windows> target=template_debug api_version=4.7 build_profile=build_profile.json
scons ... target=template_release
```

with this folder's `SConstruct` pointed at your godot-cpp (`SConscript("../godot-cpp/SConstruct")`),
then add the library to `vista_native.gdextension`.

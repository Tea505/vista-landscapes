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
| `VistaScatter.compute` | `scatter` | what stands on the land (trees, shrubs, rocks, reeds, deadwood, boulders, rock formations, the plant layers of your own zones): 7 to 10x. A tree's species is still picked in GDScript (`VistaTrees.pick`, called back for each tree placed) |
| `VistaHeightfield.generate_base`'s `shape_rows` and `fine_rows` | `land_rows`, `fine_rows`, `add_to` | the land before erosion (hills, ridges, valleys, basins, mesas, coasts, volcanoes, canyons, islands) and the fine detail after it: that stage about 2.5x on two cores |
| `VistaHeightfield.carve_rivers` (the cut along the line, `_soften_river_sides`, `_river_banks`) | `river_cut`, `river_soften`, `river_banks` | about 13x. GDScript changes its grids where they stand, which a library cannot, so each gives back the cells it changed and the script writes them in |
| `VistaMasks.compute`'s `basics`, `scoring` and `zoning` | `mask_basics`, `mask_scores`, `mask_zones` | every cell's height, slope and distances, how wooded it wants to be, and its zone: the ground maps about 3x in all |
| `VistaGrassField._want_gather` | `VistaPatchTracker` (a class of its own, in `vista_patch_tracker.cpp`) | which patches of grass and plants are in reach of the camera. It keeps the last answer and reports only what came, changed ring or left, a few dozen patches a step where the script went through a few thousand |
| `VistaHeightfield.brush` (every mode but the erosion one, which already ran `erode`) | `brush` | a dab of an editor brush: about 11x with the writing back. The cells under the brush come back and the script writes them in |
| `VistaMasks.overview` | `overview` | the dock's small map: about 25x |
| `VistaTrees.thin_cards` | `thin_cards` | a tree's leaves thinned for the middle distance: about 20x |
| the heights of `VistaLandscape.build_collision` | `divided` | the height grid in the collision shape's units |
| `VistaTreeBuilder._crown_data` | `crown_data` | how far out in its crown each leaf vertex is, and its face's direction: about 15x. The rest of the tree builder (the growing of trunks, branches and leaves) stays in GDScript: it runs once per kind of tree and is read from a cache after that |
| `VistaPlayArea.thin`, `VistaPlayArea.beyond` | `area_thin`, `area_beyond` | what stands outside a play area or on a cleared pad taken out of a block of scattered things, and the map of where nothing small grows: about 30x (87,000 things and three maps: 258 ms in GDScript, 8 ms). Version 9. |
| the trunks, boulders, stumps and snags of `VistaLandscape.build_collision` | `collision_trunks`, `collision_fixed` | their shapes are added straight to a body of the physics server, with no node for each (5,000 fewer nodes on a wooded 512 m map). Not when a scene is baked, which needs the nodes, nor when only the shapes near the player are kept |
| the list of `VistaGrassField.prebuild` | `VistaPatchTracker.list_all` | every patch of a whole map as numbers. A patch gets its record when a worker takes it, not all 64,000 at once |
| `VistaEdge.outskirts` | `outskirts` | what stands past the map's edge, with the far country's woods and the thicket behind the edge walls: about 25x |

Each gives the same numbers as the GDScript to the last bit (values are read as 32-bit
floats and worked in 64-bit doubles in the same order; built without fused multiply-adds;
the engine's own random numbers, sin and cos), so a map is the same with or without it.
`VistaFast.native()` hands it out where it loaded; elsewhere the GDScript runs.
`tests/edge.gd` in the demo project compares the two on the patches past the edge.
The library says which version of the kernels it holds (`version()`, 8 now); the scripts
also accept a version 2 to 7 library, and then do in GDScript what that version lacks.
`compare.gd` in this folder compares every kernel since version 4 with the GDScript on
whole landscapes (nine kinds), and ends with `native differing in all: 0` and exit code
0 when all is the same. It takes a few minutes:

```
godot --headless --path <a project with the addon> -s addons/vista/native/compare.gd
```

`check.gd` in this folder checks a library where it was built, with nothing but the
addon: that it loads in that Godot, and that erosion, distance fields, blurs, rays and
brushes give the GDScript's numbers on a small made-up map.

```
godot --headless --path <a project with the addon> --import
godot --headless --path <that project> -s addons/vista/native/check.gd     # exit code 0: all the same
```

`.github/workflows/native.yml` does both on GitHub whenever this folder changes: it
builds the debug and release libraries for Linux, Windows (cross-compiled with MinGW, as
the ones kept here) and macOS (universal), keeps them with the run for download, and runs
`check.gd` and `compare.gd` with Godot 4.7 on a Linux, a Windows and a macOS machine.

The six libraries in `bin/` (Windows, Linux, and macOS for Intel and Apple Silicon in one
file) are the very files a run of that workflow built and checked. `release.yml` does the
same and attaches the addon as a zip to a GitHub release.

Placing draws its random numbers from the engine's own RandomNumberGenerator in the order
the GDScript draws them (GDScript works out a call's arguments before the value the call
is made on, so in `Basis(UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(a, b), s))`
the height's number is drawn first). Rotations about an axis and between two directions
are made by the engine's own constructors, fetched through the GDExtension interface, so
their sines and cosines are the engine's on every platform.

Built for Windows and Linux (x86_64) and macOS (Intel and Apple Silicon) against Godot 4.7.0, so it loads in any Godot 4.7 (a library built for a later patch release refuses to load in an earlier one). For another platform (ARM Linux or Windows, say), or to build it yourself:

```
git clone https://github.com/godotengine/godot-cpp      # next to this folder's copy
(or use your own Godot's: godot --headless --dump-extension-api, and custom_api_file=)
scons platform=<macos|linux|windows> target=template_debug api_version=4.7 build_profile=build_profile.json
scons ... target=template_release
```

with this folder's `SConstruct` pointed at your godot-cpp (`SConscript("../godot-cpp/SConstruct")`),
then add the library to `vista_native.gdextension`.

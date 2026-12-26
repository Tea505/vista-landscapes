# Changes

The version number goes up only for a major change. Smaller changes are listed under the
version they were made in, with the day of the build (shown in the dock's footer and in
the benchmark's report).

## Version 0

The first public version: everything described in [README.md](README.md).

Numbers such as "(2.49)" or "since 2.51" in the guide and in comments in the code are
builds from before version 0. They say in what order things were made, nothing more.

### Since version 0

- **2026-12-26** Version shown as 0 with the day of the build beside it.
- **2026-12-26** The sky's light on the land is no longer made again every frame. The sky
  read the engine's clock for the stars' twinkle and the aurora, and a sky that does has
  its radiance map remade without pause, by day too. It now has seconds of its own that
  move only while stars or an aurora show, and the clouds drift in the same frame as the
  clock's step. With only a sky, a sun and a floor, the software renderer drew a frame in
  277 ms instead of 489 while nothing in the sky changed. Not yet measured on a graphics
  card, where the saving is likely small.
- **2026-12-26** `-- --vista-benchmark --vista-quality=4` runs the benchmark on Ultra
  whatever the scene was saved with.
- **2026-12-26** More in C++ (version 4 of the native library; the scripts still accept
  versions 2 and 3). Patches of grass and plants go to the library a run at a call, which
  reads the layer and the map once for the run: making every patch of a 512 m map up
  front took 5.8 s instead of 6.7 s on two slow cores. Which plants of a patch take which
  scanned mesh is worked out in C++ (5 times quicker). New: `heights_at(points)` and
  `normals_at(points)` on a landscape (20,000 points in 2 to 4 ms; 60 to 70 ms one by
  one), and `raycast` runs in C++ (about 15 times quicker). `tests/native.gd` checks each
  against the GDScript to the last bit. The Windows library is built but not yet run on
  Windows.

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

# Changes

The version number goes up only for a major change. Smaller changes are listed under the
version they were made in, with the day of the build (shown in the dock's footer and in
the benchmark's report).

## Version 0

The first public version: everything described in [README.md](README.md).

Builds from before version 0 carried numbers of their own (2.x). They are no longer
quoted in the guide or in the code; where an entry below names one, it is such a build.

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
- **2026-12-26** What stands on the land and past its edge is placed in C++ (version 5 of
  the native library): trees, shrubs, rocks, reeds, deadwood, boulders, rock formations
  and the plant layers of your own zones, and beyond the edge the mirrored cover, the far
  country's woods and the thicket. The same things in the same places to the last bit
  (`tests/native.gd`, six landscapes; `tests/same.gd` prints the numbers it did before).
  That stage of building a 512 m map took about 600 ms and takes about 60; the whole
  build 4.1 s instead of 5.2 s on two slow cores. Which plants take which mesh now uses
  the engine's own sine, as the other kernels do. The Windows library is built but not
  yet run on Windows.
- **2026-12-26** Version 6 of the native library: the land, its rivers and its ground maps
  are made in C++, and a new C++ class keeps track of the patches of grass in reach.
  - The land before erosion and the fine detail after it, the cut of each river with the
    softening of its sides and the raising of its banks, and the ground maps' first three
    passes (each cell's height, slope and distances; how wooded it wants to be; its
    zone). The same land, rivers and maps to the last bit on nine landscapes
    (`tests/native.gd`). On two slow cores a 512 m map builds in about 3.0 s (4.1 s
    before, 5.2 s before version 5): the land takes 0.15 s where it took 0.34, the rivers
    0.02 s where they took 0.25 to 0.5, the ground maps 0.25 s where they took 0.7.
  - `VistaPatchTracker` remembers which patches were in reach at the last step and
    reports only those that came, changed ring or left (about 50 a step at a walk, of
    about 850 in reach). Following the camera takes 0.55 ms a frame where it took 0.8,
    and its slowest frames 2 ms where they took 3. A field that asks the tracker and one
    that searches itself show the same patches at every step of a walk with leaps
    (`tests/native.gd`).
  The Windows library is built but not yet run on Windows.
- **2026-12-26** Version 7 of the native library: a dab of every editor brush but the
  erosion one (about 11 times quicker with the writing back), the overview map (about 25
  times), the thinning of the trees' leaves for the middle distance (about 20 times) and
  the heights for the collision shape. The same numbers to the last bit
  (`tests/native.gd`: 480 dabs in every mode, falloff and tip, nine overview maps, 162
  leaf meshes). Not moved: the tree builder and its painted bark and leaves stay in
  GDScript (about 3,100 lines for a cost paid once per kind of tree, then read from the
  cache), and no exact speed-up of the patch kernel could be measured.
- **2026-12-26** Less waiting on the main thread while a landscape is put in place. The
  scanned plants' photographs and the ground's pictures are made ready on a worker thread
  from the moment building starts (resized, their smaller copies made, compressed), from
  files the engine's loading threads are asked for; the main thread only hands them to
  the graphics card. The wood's lighter versions and the thinned leaves of the trees in
  use are worked out on the building thread as well. On two slow cores the longest stall
  of a loading screen is 0.45 to 0.6 s where it was 0.9 to 1.3 s. The whole build takes
  as long as before there (about 3.4 s), both cores being busy already; not yet measured
  on a computer with more. As they were: the list of patches made up front (0.2 s) and
  the collision shapes of trunks and rocks.
- **2026-12-26** `addons/vista/native/check.gd` checks a built library with nothing but
  the addon: that it loads, and that erosion, distance fields, blurs, rays and brushes
  match the GDScript. `.github/workflows/native.yml` builds the library for Linux,
  Windows and macOS on GitHub when the native folder or the core scripts change, and
  runs that check on a machine of each.
- **2026-12-26** First runs of that workflow: the check passes with Godot 4.7-stable on
  Linux, on Windows and on macOS (Apple Silicon). So a Windows library built the way the
  one kept here is built loads on Windows and gives the GDScript's numbers, which had not
  been tried before; the file kept here was built on another machine from the same
  source and is not the very file that ran. The macOS library can be taken from a run's
  downloads (see `native/README.md`).
- **2026-12-26** MIT licence (`LICENSE`). The guide and the comments in the code no longer
  quote the numbers of builds from before version 0.
- **2026-12-26** Version 8 of the native library.
  - The list of every patch of a map, made up front, comes from C++ as numbers, and a
    patch gets its record when a worker thread takes it. All 64,000 records of a 512 m
    map used to be made in one go: with this the longest stall of a loading screen on
    two slow cores is 0.3 to 0.4 s where it was 0.45 to 0.6 s. The same patches with the
    same clumps as before (72,720 patches, 2,273,310 clumps on the demo map).
  - The collision shapes of trunks, boulders, stumps and snags are added straight to a
    body of the physics server. They were a node each (about 5,000 on a wooded 512 m
    map); a ray hits them in the same places to the last digit (1,121 rays). Building
    the collision takes 80 ms where it took 113. A baked scene keeps its nodes.
  - A tree crown's data (about 15 times quicker). The rest of the tree builder stays in
    GDScript: it runs once for each kind of tree and is read from a cache after that.
- **2026-12-26** The full comparison of the library with the GDScript is part of the
  addon (`addons/vista/native/compare.gd`, the demo's `tests/native.gd` before) and
  runs on GitHub on Linux, Windows and macOS with the quick check.
- **2026-12-26** The ground's pictures are held compressed on the graphics card. The
  colours and the normal maps of the eight grounds were compressed at every load and then
  compared with each other; one has four channels and the other two, so they never
  matched, both were unpacked again, and the two arrays were held uncompressed: about
  90 MB where 22 are needed, and the compressing was for nothing. An exported game has no
  compressor at all, and printed sixteen errors at every load. The bundled pictures are
  now imported compressed (BC7 for colour with height, BC5 for the normal maps, with
  their smaller copies) and used as they come. In a render the ground's brightness is
  within 0.5 of 255 of what it was (plain BC3 made it 3% darker, hence BC7). A picture of
  your own beside the bundled ones leaves that array uncompressed, as before; sixteen of
  your own are compressed in the editor. On two slow cores the demo map builds in about
  2.3 s where it took 3.3 s.
- **2026-12-26** Checked in an exported game (Linux): the library loads, the land and
  everything on it come out the same to the last number as in the editor, and nothing is
  reported as an error. That is how the uncompressed ground was found. Windows and macOS
  exports have not been tried.
- **2026-12-26** Three more invented biomes: Salt mirror, Storm reach and Verdant spires.
- **2026-12-26** The native library for macOS (Intel and Apple Silicon in one file) is in
  the addon, and all six libraries (Windows, Linux, macOS; debug and release) are now the
  very files a run on GitHub built and then checked on a machine of each system, with
  the quick check and the full comparison. `release.yml` makes a release from such a run:
  the addon as a zip with the three systems' libraries.
- **2026-12-26** Ultra's sun shadows made lighter, measured on an RTX 3080 Ti at
  2560x1440 and the full render scale: the lap went from 120.8 to 133.6 fps on average
  (the middle frame from 8.22 to 7.45 ms, the slowest 1% from 86.8 to 96.1 fps), and the
  sun's shadows from 2.3 to 1.3 ms a frame. Two changes: the soft edges take 8 samples
  of the shadow map where they took 12, and the splits of the shadow map are no longer
  read twice and mixed where one hands over to the next (the soft edges hide the
  hand-over). The shadow map keeps its size and its reach. With the demo holding 144 fps
  as it is saved (render scale 85%, the lighter shadow map) the same lap ran at 154 fps.
- **2026-12-26** The benchmark measures in a fixed light: the scene's own hour and
  weather, the clock stopped. The demo's day lasts 24 minutes, so a lap used to be walked
  in whatever light the game had reached. `--vista-hold=0` on the command line runs it
  with no frame rate held (the full render scale and shadow map); `--vista-hold=144`
  holds that rate. The standing tests also count spikes (frames 3 ms or more over the
  middle one) and include a run with nothing of the landscape drawn, to tell slow frames
  that come from the landscape from those that come from outside the game. The report
  prices four more ways of making the sun's shadows lighter, a nearer hand-over from the
  trees' full mesh to their lighter ones, and a plainer ground (no parallax, High's
  detail, no anti-tiling). It names what the sun's shadows are made with and how long
  the landscape took to build, and every report is also kept under its date in
  `user://vista_reports`. `--vista-shots` saves three pictures of the game from places
  on the lap in `user://vista_shots`.
- **2026-12-26** `.github/workflows/export.yml` exports a small game that uses the addon
  for Linux and for Windows, runs it, and checks that the library kept in the repository
  loads in the exported game, that a landscape is built and that the ground's textures
  stay compressed.
- **2026-12-28** Tried and taken back: a tree's full mesh within 12 m of the camera on
  Ultra where it is 18 m. The benchmark's price row gave 0.5 ms of a frame for it on an
  RTX 3080 Ti at 2560x1440; the lap came out the same (7.73 ms against 7.75, 128.5 fps
  against 128.2). The price rows are single short measurements and swing by about
  0.3 ms from run to run, which the report now says. Two laps of the same build in one
  session agree to 0.3%; laps two days apart differed by 4% (133.6 and 128.2 fps).
- **2026-12-28** `--vista-shots` saved only its first picture, and that one from the
  player's camera: the lap's camera had been let go first. It now saves all three from
  the lap. The pictures in the repository's README are such pictures, taken on Ultra on
  an RTX 3080 Ti.
- **2026-12-29** A level on the map: the **play area**. A mask over the map (a picture,
  white inside; `recipe.play_area`, `landscape.set_play_area(image)`, or *Load play area
  picture…* on the Create tab) says which part is played. Walls run along its edge with
  the collision, cut on a slant where the mask's cells step. Grass, small plants, bushes,
  rocks and deadwood are made to `play_area_margin` (60 m) past the edge and trees to
  `play_area_trees` (600 m); patches of grass wholly outside are never listed for the
  up-front work. `VistaPlayArea` gives a game `depth`, `near`, `inward` and `deepest`.
  The rest of the map is still drawn, so the level needs no backdrop. A map without a
  mask is as it was: `tests/same.gd` prints the numbers it did. `tests/area.gd` checks a
  disc of 110 m on a 512 m map: 8,978 things placed on the whole map, 2,792 with the
  area, none past its margins; 14,450 patches listed up front against 72,720.
- **2026-12-29** **VistaGroundPad**: a node to put where a building stands. It levels the
  ground to its height, clears what grows and can surface the ground as a footpath is,
  each of the three on its own switch, with a blend back to the land round it. The
  landscape reads the pads of its scene when it builds and builds again when one moves.
- **2026-12-29** **The picture's look** in the recipe: exposure, contrast, saturation, a
  colour grade of the dark and the bright tones (a curve in the tone-mapping step),
  how strongly the haze is lit by the sun, and a vignette in the game. Left as they
  come, the picture is what it was. The Start place takes `"look"`, the point of the map
  the player faces.
- **2026-12-29** A level can be made by hand on the panel. **Paint play area** and
  **Erase** brush the area onto the ground (what is outside shows red; Whole map, Dry
  land, Invert, Grow, Shrink, Save picture; each one undo step). **Add ground pad** puts
  a VistaGroundPad where you click, with its radius, blend and three switches set on the
  panel. **Face this way** sets where the player looks at the start. **Ready-made looks**
  (`VistaLooks`): eleven sets of hour, weather and grade for a level, and Plain.
- **2026-12-29** Seven more weathers, fourteen in all: mist, drizzle, heavy storm,
  blizzard, heavy snow, dust storm and toxic fog. The last two colour the air; heavy
  storm and toxic fog have lightning. Scenes saved with the first seven are unchanged.
- **2026-12-30** `landscape.find_sites(count, apart, seed)`: dry, level spots of the play
  area, apart from each other, the same for the same seed; and **Scatter in the play
  area** on the Props tab, which puts the chosen prop on them (one undo step).
- **2026-12-30** With a play area the minimap shows the level's own square, its edge in
  gold, where it showed the whole map.
- **2026-12-30** Quicker with a play area on a large map: what stands outside is dropped
  a block of the map at a time, and the map of bare ground is filled a block at a time
  (0.6 s to 0.06 to 0.18 s on a 4096 m map; the same things are left standing,
  `tests/area.gd`).
- **2026-12-30** The panel reworked for someone who has never built a level. A strip of
  tools down the left of the 3D view (Land, Paint, Water, Lines, Things, Level) and a bar
  along its bottom with the tool's name, what to do, and its size and strength: the
  layout terrain tools usually have. The dock opens beside the Inspector at full height
  on **Easy**, six numbered steps from an empty scene to a level you can walk (Simple and
  All controls are now Easy and Everything). New on it: **Make a level for me** (the dry
  land as the level, the start in the middle, the clock stopped: one undo step), **Start
  here** (one click), and **Check my level**, which lists in plain words what is missing
  (`landscape.level_check()`). A tool's buttons on the toolbar and on the dock light up
  together.
- **2026-12-30** The 3D view turns to the land: once when a new landscape has built,
  and on **Show me my land** (Easy, step 1) or **Find land** (top of the toolbar). It
  looks at the Start place when there is one, else at the middle of the level or of the
  map. The editor has no call for moving its camera, so a hidden stand-in box is put
  there, selected, and the view's own "focus selection" run on it.
- **2026-12-30** Native library version 9 (Linux and Windows built here; the macOS
  library in the repository is version 8 until the release workflow runs again, and
  uses the GDScript for these two): `area_thin` and `area_beyond`, the per-thing test of
  a play area and its map of bare ground. 87,043 things thinned and three maps made:
  258 ms in GDScript, 8 ms in C++, the same to the last byte (`compare.gd`,
  `native differing in all: 0`). On the 4096 m levels that is 0.4 to 0.7 s of each build.
- **2026-12-30** On a map with a play area the benchmark's lap goes round the Start
  place, inside the level where it can, where it went round the map's middle.
- **2026-12-30** The guess of what making all the grass up front would take now reads how
  much of the map's ground is grass, where it took every map for a meadow. A wooded or
  dry map that was made as you walk for fear of memory is now made up front (on a
  4096 m level in an autumn wood: 391,869 patches listed, none before). The guess is
  never higher than it was.

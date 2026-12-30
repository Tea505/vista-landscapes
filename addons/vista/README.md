# Vista Landscapes for Godot 4.7

A personal landscape plugin. You pick a landscape, press **Create landscape** and get a whole map with terrain, ground, water, trees, rocks, grass, sky and weather. Then you shape it from there. Everything is plain GDScript and shaders. It needs no Node.js and no other plugins. The only thing that uses the internet is the optional Poly Haven browser.

## Install

1. Copy the `addons/vista` folder into your project, so the project has `addons/vista/plugin.cfg`.
2. Open the project. Turn on **Vista Landscapes** under **Project → Project Settings → Plugins**.
3. A **Landscape** dock appears on the right.

You need Godot 4.7 or 4.6 with the **Forward+** renderer. The Mobile renderer works without volumetric mist and screen-space reflections. Compatibility is not supported.

## Quick start

1. Open a 3D scene, or make one with Scene → New Scene → 3D Scene.
2. In the Landscape dock, click one of the photographs under **Start from** and press **Create landscape**.
3. Hold the right mouse button and use WASD to fly around. Building takes a few seconds and runs in the background.
4. The dock opens on its **Simple** page: one page with the few controls most landscapes need (size, hills, water, trees, grass, time of day, season, weather, graphics). Every control has a tooltip.
5. Press **Walk it** to try the map with your character. Vista has no character of its own: give the landscape a **Player scene** (see *Your character*), or put your character in the scene. The demo project comes with an example in `res://player/`.
6. When you want more (sculpting, rivers, roads, zones, props, biomes, sounds), press **All controls** at the top of the dock.

Every change is one undo step (Ctrl+Z), including each sculpt stroke and each moved point.

The dock is laid out in cards: the **Start from** gallery of photographs (each one a render of that landscape made with Vista; it folds away while you edit a landscape; **Change** opens it again), the **Overview** (the map from above with north, a scale bar and the editor camera's view in jade, beside the map's size, height range, sea level, rivers and seed; **Hide** folds it), and the tabs, each grouped into titled cards with an icon. Landscapes you save under **My landscapes** get a photograph too: whatever the editor's 3D view shows when you save. Main actions are in jade, buttons that take things away in red, tool hints in gold, and on/off settings are switches. The look follows the editor's own colours, light or dark.

If the 3D view only shows sky after you create a landscape, the editor camera is underground. Select the Landscape node and press **F** to frame it.

## The landscapes

| Landscape | What you get |
|---|---|
| Temperate forest | Rolling wooded hills, a winding river and open meadows |
| Alpine valley | A glacial valley between ridged peaks, conifers below the tree line, snow above |
| Lake basin | A lake in a bowl of hills, reedy shallows and mixed forest |
| Coast | Hills running down to the sea, beaches and pines |
| Desert mesa | Flat-topped mesas, cliffs, scree and a dry wash |
| Island chain | A string of wooded islands in a clear sea, with sandy coves between them |
| Canyon | A river at the bottom of a deep, banded canyon cut through a dry plateau |
| Volcanic | A volcano with a smoking crater, dark ash slopes and sparse pines at its feet |
| Tundra | Low, cold country dotted with small lakes, stunted spruce and dry grass |
| Tropical island | A palm-fringed island with jungle on the hills, white sand and turquoise water |
| Swamp | Flat, waterlogged ground: pools, reeds, wetland trees and drifting mist |
| Blank canvas | Almost flat ground, ready for you to paint everything |

The gallery has three sections: **Earth** (the twelve above), **Never were** (below) and **Yours** (what you saved).

### Lands that never were

| Land | What you get |
|---|---|
| Glowwood | A night forest lit from within: lantern and spiral trees, glowing grass, an aurora overhead |
| Fungal hollow | Giant mushrooms over misty hollows, glowcaps underfoot and spores adrift in teal dusk |
| Crystal wastes | A violet plain under two moons, pierced by stone spires and clusters of great crystals |
| Alien shore | A warm sea under a ringed planet, with crimson meadows and trees no botanist has named |
| Sky isles | Green highlands under a great moon, with stone stacks and islets hanging in the air |
| Ashen wastes | A burnt land round a live volcano: smouldering trunks, drifting embers, a red sky |
| Blightlands | A sickened marsh of fleshy, weeping trees, yellow fog and pods that glow |
| Dead moon | Airless grey regolith pocked with craters, a black sky full of stars and a planet in it |
| Emberwood | An autumn that never ends: crimson and gold woods at dusk, embers drifting up under an amber sky |
| Frostspire | A frozen waste of ice-blue stone spires and crystals standing in the snow, a pale planet and a green aurora over it |
| Glimmer jungle | A jungle after dark, lit by its own plants: glowing undergrowth, drifting sparks and a river under a great moon |
| Rust mesas | Red table mountains under a ringed planet, a dry river bed between them and a few thorn trees holding on |
| Aurora taiga | Snowbound conifer woods on a winter night, lantern trees burning amber among them and green curtains of light overhead |
| Crater groves | Green wooded country pocked with old craters, a pond in the bottom of each, under two moons |
| Bone desert | A bleached desert of pale mesas and dead trees at noon, stone spires and a ringed world in a white sky |
| Salt mirror | A white salt flat round a shallow rose-coloured lake, dead trees and crystals standing in the glare under a pale ringed world |
| Storm reach | Dark slate moors under a storm: rain, low cloud and wind-bent pines among black tors |
| Verdant spires | Stone towers clothed in jungle rising out of the morning mist above a warm sea |

Each is made only of settings you can change yourself in the **Vista Biome** panel, so they are starting points, not fixed sets. See *Biomes that do not exist* below.

Maps can be 512 m, 1 km, 2 km or 4 km across. **Height detail: High** doubles the resolution of the ground but takes longer to build. 4 km maps always use the high resolution and are practical with **Erode on the graphics card** (on by default).

## Easy: six steps to a level

The **Landscape** dock sits beside the Inspector and opens on **Easy**: one page of six numbered steps, each a card with the few things it needs.

1. **Shape the land.** Pick a place in the pictures and press the green button. *Another one* reshapes it, *Surprise me* picks a different kind of place. Size, Hills and Water are three sliders; Raise, Lower, Smooth and Flatten are brushes you drag on the ground.
2. **Grow things.** Trees, Grass, Rocks: three sliders.
3. **Make it a level.** *Make a level for me* takes all the dry land as the level, puts the start in the middle of it and stops the clock: one press, one undo step. Or paint the level yourself (*Paint level*, *Erase level*; outside shows red), click a *Flat spot for a building*, and *Put things down*.
4. **Where the player starts.** *Start here* and *Face this way*: one click each.
5. **Light and weather.** A ready-made **Look**, or the time of day, the season and the weather.
6. **Play it.** *Check my level* says in plain words what is still missing (no start, the start under water or outside the level, no character). *Walk it* runs it.

**Everything** shows all the tabs described below, and the Biome, Sounds and Game panels.

## The tools in the 3D view

With a landscape selected, a strip of tools runs down the left of the 3D view, in groups: **Land** (Raise, Lower, Smooth, Flatten), **Paint** (Zones, Colour), **Water** (Lake, River), **Lines** (Path, Wall), **Things** (put down, remove), **Level** (paint, erase, flat spot, Start, Face). Press one and drag or click on the ground; press it again, press **Done** or Esc to put it down. A bar along the bottom of the view names the tool in hand, says in a line what to do, and holds its settings: the brush's **Size** and **Strength**, the zone to paint, the thing to put down. Ctrl + mouse wheel changes the size. The same tools are on the dock's pages; whichever button you press, they light up together.

`landscape.level_check()` gives a game the same list the Check button shows.

## The tabs

- **World**: map size, detail, seed (**New variation** keeps the kind of place and gives you a new layout; **Surprise me** picks a random kind of place too), base height, whether the ground continues past the map edge, and how far the map's trees and ground cover carry on out there (**Edge blend**, see "The edge of the map"). It also holds **Neighbouring maps**, **Endless world** and **My landscapes** (all described below).
- **Land**: hill height and spacing, roughness, ridges, valleys, basin, coast, mesa tiers, erosion and **Landforms** (islands, a volcano with a crater, a canyon). **Import a height map** brings in a real place or a map from another tool. The sculpt brushes, stamps and slopes are described under **Shaping the land** below.
- **Water**: lake and sea level, the automatic river, dry river beds, river width and depth, **Draw a river**, waterfalls, **Add a pond** and shore waves.
- **Zones**: woodland share, moisture, tree line, snow line and **Rock from** (how steep a slope must be to show bare rock). **Follow the ground** makes zone painting land only on slopes and heights in the ranges you set (for example woodland only on gentle slopes below 300 m). **Paint zone** lets you choose Meadow, Woodland, Scrub, Bare rock, Sand, Wetland, Alpine, Desert or one of **your own zones**. While the tool is active, painted areas show as a coloured tint on the ground.
- **Edges**: the places where things meet (shores, tree bases, cliff feet, forest edges, paths, roads and bridges), plus **walls, fences, hedges and power lines**, and **Edit lines**.
- **Details**: density of trees, shrubs, rocks, cliff rocks, grass and small plants, the palm share, **Tree kinds**, far-tree billboards, your own ground textures and models, and the **Poly Haven** browser.
- **Props**: click to place a boulder, stump, cairn, fallen log, or whatever .tscn, .glb or mesh is selected in the FileSystem dock. **Named places** marks spots for your game (see below).

### Where everything is

The switch at the top of the dock chooses how much you see, and the editor remembers it:

- **Simple**: the gallery, the overview map and one page of controls. Nothing is added to the bottom of the editor.
- **All controls**: the seven tabs and the three bottom panels described here.

In **All controls**, Vista is spread over the editor so that no one place is crowded:

- **The Landscape dock** (beside the Inspector) holds what you do with your hands in the 3D view: the seven tabs above. Only the tab you are on shows its name; the others are icons (hover for the name), so all seven fit at once.
- **Three panels at the bottom of the editor**, beside Output, hold what you set once and tune now and then. They are wide, so each lays its cards side by side (scroll sideways for more), and you can drag them taller or expand them like any bottom panel. The dock's **Below:** buttons open them.
  - **Vista Biome**: what the land is made of. **Invent a biome**, **Mix two**, **From a picture**, then the colours of plants and each kind of ground, the sky, sunlight and fog, what hangs in the sky, glow, and unearthly landforms. See *Biomes that do not exist*.
  - **Vista Sounds**: a slot for your own sound on every part of the landscape. See *Sounds*.
  - **Vista Game**: time of day, season, weather, mist, fog distance, cloud shadows and detail level (all live); what runs in the game (day length, changing weather, wildlife, picking up rocks, the minimap, navigation, place markers, your loading screen, the debug overlay); and trying the landscape and shipping it.

With no Landscape node selected the panels say so and the dock shows the gallery.


## Shaping the land

Everything here is on the **Land** tab, and every stroke, stamp or slope is one undo step.

**Sculpt brushes:** pick one and drag on the ground.

| Brush | What it does |
|---|---|
| Raise / Lower | Builds the ground up or digs it down |
| Smooth | Softens bumps and edges |
| Flatten | Levels to the height where the stroke started |
| Roughen | Small random bumps |
| Terrace | Cuts steps (Terrace step sets their height) |
| Erode | Water erosion under the brush: gullies and sediment fans |
| Noise | Rolling lumps and hollows |
| **Mountain** | Grows a peak where you hold it, with ridges and gullies down its sides |
| **Ridge** | A sharp crest: drag it to draw a ridge or a whole mountain range |
| **Valley** | A valley with a soft floor and smooth sides: drag along its course |

- Hold **Shift** while dragging to do the opposite: Raise digs, Lower builds, Mountain and Ridge carve valleys, Valley raises a ridge.
- **Brush size** (Ctrl + mouse wheel in the 3D view) and **Strength** work for every brush.
- **Edge** sets how the brush fades: **Soft** and **Smooth** blend in, **Hard edge** works almost to the rim, **Flat top** makes even plateaus and pits.
- **Tip** is Round or **Square** (for building plots, fields and terraces). Zone painting and lake painting use the same tip.

**Stamps:** press a whole landform in with one click. Choose Hill, Mountain, Mesa, Crater, Volcano, Island (rises out of the sea to the height you set), Basin (a bowl ready for a lake) or Plateau (lifts the ground to one level). Brush size sets the width and **Height** sets how tall or deep it is.

**Slopes and ramps:** press **Make a slope**, click where it starts and then where it ends. The ground between becomes an even slope of the **Width** you set, with sides that blend in. It's handy for paths up cliffs and ramps onto plateaus.

### Painting the surface, holes and working views

- **Paint the surface** (Zones tab): **Colour** tints the ground with any colour, **Wetness** makes it dark and shiny, **Clean** takes both off. They show at once and nothing regrows. Subtle greys, browns and greens add depth to large areas; strong colours make scorch marks, spills and magic circles.
- **Holes for caves** (Zones tab): **Cut a hole** removes the ground and its collision, so a cave mouth, mine or tunnel you model can open into the land; **Fill a hole** closes it. Grass, plants, trees and rocks keep clear of holes. A hole shows what is under the land, so put your cave mesh behind it.
- **Show the ground** (Land tab): **Contour lines** (every few metres, every fifth heavier) or **Slopes in colour** (green walkable, yellow steep, orange a scramble, red a cliff). These are working views for the editor: they are never saved and never appear in the game or in a bake.

From code: `paint_surface(local_pos, radius, mode, color, strength)` with `VistaLandscape.PAINT_COLOR`, `PAINT_WET`, `PAINT_CLEAN`, `PAINT_HOLE` or `PAINT_FILL`, and `is_hole(x, z)`.

## Water

- **Paint a lake.** Press **Paint a lake** and drag over the ground in the shape you want. When you let go, the bed is dug with shores that slope down over **Shore width** to **Lake depth**, and it fills with water to just under the lowest point of its rim, so it never spills. It works on hillsides too, which makes lakes at different heights easy.
- **Ponds and lakes at any height.** Press **Add a pond** and click in a hollow. The water fills it up to the point where it would spill over (the **Fill** slider lowers that). If there is no hollow, dig one with the Lower brush first. Shift + click removes the nearest pond. Ponds have their own shores, reeds and wet edges.
- **Rivers.** A river is clear water in a channel of its own: you see the bed through the shallows, the sky in the surface and patches of foam gathering along the banks. Its ripples run with the current, quicker through the steps and slower in the pools, and stay even however long the game has been running; nothing roots on its bed. Where its bank would be lower than the water (a river running along a slope), the bank is built up, so the water never hangs over the land. Where it runs down a steep slope it falls in steps: calm pools with short falls of white water between them, instead of one tilted sheet. At a lake or the sea the river dips under its surface and joins it without a step. On big maps a river is never narrower than a few height samples, so it cannot vanish between them, and reeds keep to its shallows.
- **Waterfalls.** Where a river drops steeply it turns to white water, with spray and mist below falls of more than a metre and a half.
- **Shore waves.** Waves run up lake and sea shores and break into foam. At 0 the water is still (as in the Swamp): only a faint trace of foam where it meets a bank, and none over flat, shallow ground.
- **Underwater.** Below the surface the view turns murky and the colour of the water.
- **Soft edges.** Water thins out over its last hand's depth instead of ending in a line. A river's edge is drawn as a smooth line along the river, a little past its waterline, so its outline does not follow the facets of the ground under it. Where a river runs into a lake or the sea it hands over to it: as the still water deepens over the river's bed and the river comes down to its level, the river thins away and the lake under it shows instead, over many metres and following the bed, so there is no line or strip where the two meet. Shore foam on lakes and the sea is a few soft patches, never a line drawn round the water (**Shore waves** sets how much; none at 0.1 and under). The same handover happens where a river runs through a pond made with the lake tool. A river's banks are no longer built up where it comes down to the lake, so no blocks of rock stand in the water either side of its mouth. Where it meets the edge of the map it carries on past it (see "The edge of the map").
- **No outlines.** A calm river has no line of foam along its banks, only white water where it quickens and falls. A shore's foam is broken into patches and fades with distance, where it would only be an outline drawn round the water.
- **Wet beds.** What lies under water is darker, as wet ground is, and a river is less clear than still water, so a shallow river over gravel reads as water and not as a pale track.
- **River sides.** Where a river is cut through higher ground, the sides of the cut are evened out into slopes instead of standing as stepped walls.
- **The land in the water.** Lakes and the sea mirror the land round them, in its own colours: grey cliffs, green woods, snow. For each spot of water a ray is walked from the surface over the height map, and where a hill (with its treetops) stands in the way, the water shows the hill and not the sky, paler the further off it is. Woods stand in it at the height of their trees, so a wooded shore shows a taller, darker edge than a meadow. The mirror image wobbles with the ripples. It works on every graphics level but Low, without screen-space reflections (which do not work on water anyway).
- **Colour with depth.** Water takes the red out of light first, so sandy shallows turn turquoise before they turn the colour of the deep. **Water clarity** sets how soon.
- **Sunlight on the bed.** In sunshine the ripples gather the light into bright moving lines on the bed of the shallows, slanting with the sun, fainter with depth and gone under cloud and at night.
- **Wind on the water.** Ripples come in three sizes, and gusts drift across the surface: ruffled patches with glassy water between them. Far off the ripples blur into a sheen, so a lake no longer shows a repeating pattern. Foam is lacy and broken, not painted.

## Drawing and editing lines

Paths, rivers, roads, walls, fences, hedges and power lines are all drawn the same way: click points, then double-click or press Enter to finish (Esc cancels).

- **Stone walls** are dry-stone walls, **timber fences** have posts and rails, **hedges** are clipped green hedges, and **power lines** have wooden poles with sagging cables. All of them follow the ground, keep trees and bushes off, and have collision in the game.
- **Edit lines** (on the Edges tab) shows everything you drew. Drag a point to move it, Shift + click on a line to add a point, and right-click a point to delete it. A line left with one point is removed.

## Named places

On the **Props** tab, type a name, pick a kind (Pin, Start, Camp, Cave, Tower, Treasure, Town, Danger) and press **Add a place**, then click on the ground. Shift + click removes the nearest place.

- A place of the **Start** kind is where the player begins.
- Places show as coloured poles with their names in the editor, and on the minimap and the compass in the game. Tick **Show place markers in the game** to keep the poles in the game too.
- The landscape sends `place_reached(name)` when the player comes within **Place Radius** (10 m) and `place_left(name)` when they walk away.
- `get_place("Old camp")` gives a place's position; `get_places()` lists them all.

## Your own zones

On the **Zones** tab, **Add** makes a new zone and shows it in the Inspector. A zone has:

- a name and an overlay colour
- a mix of the 8 ground layers, and how much grass covers it
- tree, shrub and rock amounts and the conifer share
- **plant layers**: your own models (a Mesh or a .glb/.tscn), each with its own density, size range, steepest slope, clumping, sinking, draw distance and shadows

Paint it like any other zone. The landscape regrows whenever you change the zone in the Inspector.

## Importing a height map

On the **Land** tab, set the heights of black and white, then press **Import height map…** and pick a square 16-bit PNG, EXR, or RAW/R16 file. **Use of import** mixes it with the generated land (1 uses only the file), and **Erode the imported map** runs erosion over it. The map is stored compressed in the scene, so you do not need to keep the file.

## Poly Haven browser

**Browse Poly Haven textures…** and **Browse Poly Haven models…** on the Details tab open a browser for Poly Haven's free CC0 assets. Search, pick a category, choose what to use it for and press **Download and use**.

- **Textures** are downloaded at 1k, 2k or 4k: the colour map with the height (displacement) put into its alpha so the ground layers blend by height, and the OpenGL normal map. They go straight onto the ground layer you chose.
- **Models** are downloaded as glTF with their textures, and set as your conifers, broadleaf trees, shrubs or rocks, or selected in the FileSystem so you can place them as props.

**Get a photo set for all eight grounds** does it in one click: it picks a photo-scanned texture from Poly Haven's list for each kind of ground, downloads them at the resolution chosen and puts them on the landscape (about 60 MB at 2k). This is the quickest way to ground that is photographed rather than made: the textures bundled with Vista are built by a script (see *The ground* below), because the addon has to work offline.

Files go to `res://vista_assets/polyhaven/<asset>/`. Poly Haven assets are CC0: free for any use, with no credit needed. The browser is not made or endorsed by Poly Haven; it uses their public API and shows "Powered by Poly Haven" as their terms ask.

## The ground

The ground is drawn from eight layers (grass, forest floor, rock, dirt, sand, gravel, snow, dry soil), blended by the height of their surfaces so stones stand through soil and sand lies in the gaps.

- **The bundled textures** are laid down the way the ground is: thousands of stones, leaves, blades and clods placed one over another into a height field, with the colour, the shade in the gaps and the normal map all taken from that one surface. `textures/make_textures.py` is the script that makes them (Python with NumPy, SciPy and Pillow), if you want to change them. Your own textures, or Poly Haven's, replace any layer on the Details tab.
- **The lie of the land colours it.** The shader reads blurred copies of the height map to know where it is in a crease or on a crest: gullies gather gravel and bare soil, grass is lusher in hollows and drier on crests, steep turf breaks into steps of soil, and hollows are shaded from the sky.
- **Rock** shows its beds on cliff faces (**Rock beds** on the Edges tab: 0 plain stone, 1 banded like a desert mesa), with ledges, flutes cut by water, rain stains, moss on its gentler parts and lichen close up. Boulders and cliff pieces carry the same beds.
- **Sand** is rippled by the wind (**Sand ripples** on the Edges tab).
- **Close to the eye** the surface gets grit, the gaps between stones lie in shade, and rain collects in the low parts first. On **Ultra** the surface also has depth (parallax): stones stand proud of the soil as you move.

## Light

- **Light from the ground.** Everything is lit from below as well as from above: by sunlight and skylight thrown back up by the ground. Vista works out the average colour of each landscape's ground and gives the under-light that colour and strength, so undersides of branches and the shaded sides of cliffs are dim and green over grass, warm and strong over desert sand, and bright over snow. It follows the time of day, the weather and the season.
- **Shade from far ridges.** The sun's shadow maps reach 90 to 400 m, depending on the graphics level. Past that, the land shades itself: for each spot, a ray is walked toward the sun over the height map, and where a ridge stands in the way the spot is in shade. Mountains throw long shadows across valleys at sunrise and sunset, the far rocks and tree billboards standing in them are shaded too, and it works by moonlight. Off on the Low graphics level.
- **Ultra** adds light bounced between surfaces and shafts through the trees (see *Performance notes*).

## The sky

- **Clouds with depth.** The weather's clouds are heaped clouds with lit tops and sides and grey-blue shade: each spot of cloud is shaded by how much cloud lies between it and the sun, the thin edges near the sun glow, and looking low across the sky you see the clouds' sides as well as their bases. A low sun lights them from below in its own colour. Far clouds fade into the same haze as far hills, and an overcast sky is mottled, never one flat grey. On Low the clouds are flat.
- **Fair weather.** A seventh weather, **Fair**: heaped clouds drifting across a blue sky. Changing weather passes through it.
- **High cloud.** Thin wisps combed across the sky far above the weather (**High cloud** on the Biome tab; 0 for none).
- **Air.** The sky pales toward the horizon, and a low sun warms the air round it.
- **The moon** is a sphere with its seas, lit according to its phase, and the dark part shows faintly. **Moon** on the Biome tab sets the phase on the first night (0 new, 0.25 first quarter, 0.5 full, 0.75 last quarter). With the day running it moves on every night, a month in 29.5 days. Nights round the full moon are about three times as bright as nights round the new moon.

## What lies about

Besides trees, shrubs, rocks and the small plants, a landscape is scattered with:

- **Deadwood** (the slider on the Details tab): old stumps and dead trees left standing in the woods and wetlands, fallen branches under the trees, and bleached driftwood along shores. From Medium graphics up the fallen logs, stumps and branches are scanned ones (`art/props`).
- **Great boulders** standing alone in meadows, scrub and alpine ground, each with a few stones fallen from it (they follow the Rocks slider, and you cannot walk through them).
- **Ground litter** among the small plants, by preset: twigs and bark, last year's leaves, cones, moss cushions, dandelions, shells and seaweed on beaches, dry brush in deserts. Stones, twigs and bark are scans (`art/debris`) from Medium up.
- **In the air** (in the game, with Wildlife above 0): leaves coming down in a wood (many in autumn, none in winter) and seed-fluff adrift over meadows on dry days.

## Trees, grass and small plants

**No two trees alike.** Each kind of tree comes in three shapes of its own. On top of that every tree has its own age (saplings, trees in their prime, a few old giants), its own build (tall and slender, or broad and low), its own green (darker or lighter than its neighbours, yellower or bluer, and about one in ten past its best), and its own time for turning in autumn. Most stand straight; a few lean.

**Leaves you can count.** Leaf sprays are painted at four times the detail of earlier versions, with smooth edges: every leaf has its midrib and veins, its two halves catch the light differently, and each kind has its own shape (lobed oak, toothed birch, five-pointed maple, long drip-tipped jungle leaves) set on its twig the way that tree sets them, over a darker layer of the leaves behind. Spruce and fir sprays are thickly clothed in short needles, dark where they crowd and bright at the growing tips; pines carry round bursts of long needles at every twig tip. Bark is painted at twice the size it was, with grain, and birches have their black scars.

**Crowns with an inside.** Every leaf card knows how deep in the crown it sits, and the heart of a crown is dark, as little light reaches it. Cards are also lit a little by the way each one faces, so clumps of leaves catch the sun one by one instead of the crown shading like a smooth ball, and a card seen edge-on dissolves instead of showing as a streak. Broadleaf crowns have about a third more sprays; pines carry rounded puffs of needles that have body from every side; spruce boughs bend with their branches and their side twigs hang below them.

The trees are real branching trees with painted bark and leaves: curved, tapering trunks, branches that split off and bend, roots that spread over the ground and leaf or needle sprays at the twig ends. 

**Branches that grow like branches.** A limb bends slowly along its length instead of kinking, thins to a twig as its own branches leave it, and swells into a collar where it joins its parent. Where a side branch leaves, the limb turns a little the other way. The trunks of oaks, maples, willows and jungle trees open into three or four big limbs instead of ending in a stump; birches, larches and the conifers keep one leader to the top. Maple branches leave in opposite pairs, dead and blighted trees carry snapped limbs, and up close every branch end has fine twigs, which is what you see in a winter wood. The lighter middle-distance tree is the same tree with its finest branches left out, so nothing jumps when a tree changes over.

There are 21 kinds:

- **Conifers:** spruce, fir, scots pine, umbrella pine (tall orange trunk with needle tufts), larch (gold in autumn, bare in winter) and dwarf pine
- **Broadleaf trees:** oak, birch (white bark), maple (red in autumn), willow, bald cypress (with hanging moss), palm, jungle tree, kapok (buttress roots and lianas), banana, mangrove (stilt roots), acacia, fever tree, baobab, saguaro and dead tree
- **Bushes:** the shrubs are leafy many-stemmed bushes (dry, grey-green ones in the desert, canyon and volcanic landscapes)

Each kind grows in three shapes. Each landscape mixes its trees its own way, and the ground decides too: willows and bald cypresses grow in wet ground, mangroves at tropical shores, palms on low warm ground near the sea, stunted pines and larches near the tree line. To choose yourself, tick the trees you want under **Tree kinds** on the Details tab (none ticked: the preset's mix). Your own zones have a **Tree kinds** list too.

The seasons show on every tree: in autumn oaks turn russet, birches and willows gold, maples red, larches gold and bald cypresses rust, each tree in its own time. In winter the broadleaf trees and larches stand bare (the cypresses keep their moss) and snow settles on the conifers' boughs. Trunks and roots bend to the slope under them, so nothing floats on hillsides.

Every tree picks its mesh by its own distance from you: the full tree close up, a lighter one in the middle distance, and a billboard picture beyond that, with a soft dissolve between them.

The trees are painted and built the first time a kind is used, then kept in `user://vista_tree_cache/`, so later loads are quick. To use your own pictures, put them in `res://vista_trees/`: `bark_<kind>.png` (and `bark_<kind>_normal.png`) or `leaves_<kind>.png` (a twig running from the left edge, on a transparent background), where `<kind>` is a bark or leaf name from `VistaTrees.SPECIES` (for example `bark_birch.png`, `leaves_oak.png`). Delete the cache folder after changing them.

**Grass** is made of real blades: rounded, tapering and curved, a dark base and pale, sun-bleached tips, some dry tips turning gold and brown and a few dead blades, and wind in rolling gusts with a flutter of its own. Each landscape has its own grass colour, and in autumn it goes golden. The blades are full close to you and lighter further out, and grass is drawn to 30, 50, 70 or 95 m from you on Low, Medium, High and Ultra.

**Small plants** grow among the grass by landscape and ground: ferns, mushrooms and berry bushes on the forest floor, wild flowers (white umbels, blue bells, red flowers) and seed heads in meadows, cushion plants and stones up high, agaves and dune grass in dry country, big tropical leaves in the jungle and lily pads in shallow lakes and swamps. **Small plants** on the Details tab sets how many (0 turns them off). Flowers are gone in autumn and winter.

- **Cliff rocks:** steep slopes and cliffs get rock faces set into them, turned to the slope.
- **Billboards:** far-away trees become flat pictures made from the real trees when the map builds, so forests reach to the horizon for little cost.
- **Sky:** clouds cast drifting shadows on the land. At night there are stars and a moon.

## Sounds

Vista ships no sounds. The **Vista Sounds** panel (at the bottom of the editor) lists every part of the landscape with a slot beside it: drop a sound file on the slot (or click it to load one) and Vista plays it where and when it belongs. An empty slot is silent. The number beside each slot is how loud that sound plays, and **Overall volume** scales them all. Sounds that are not set to loop are simply started again when they end.

| Group | Parts | How they play |
|---|---|---|
| Air and weather | Everywhere, Wind, Rain, Thunder, Daytime, Night | Beds that fade with the weather, the height you stand at and the time of day; thunder once after each flash |
| Plants and animals | Among trees, Open grass, Birds | As loud as the forest or meadow round you; bird calls one at a time from the trees by day |
| Water | Rivers, Waterfalls, Sea and lake shores, Under water | From the nearest river, fall or shore, louder as you come close; under water everything else is muffled |
| Underfoot | A step on each kind of ground, Wading, Swimming, Landing | For your character to play (the example player does) |
| What you do | A rock is picked up, Digging | Once, where it happens |
| What you added | Each named place, each zone of your own, each prop model | A place's or prop's sound comes from where it stands; a zone's plays while you are in it |

The last group grows as you work: add a named place, a zone or a prop and its slot appears. A slot takes any `AudioStream`; give it an `AudioStreamRandomizer` holding several takes and no two footsteps or bird calls sound alike. The sounds stay with the landscape when you replace its land, go into a bake, and work in endless worlds. **Remove every sound** empties all slots (your files are not touched).

From code:

```gdscript
$Landscape.recipe.sounds["river"] = preload("res://audio/stream.ogg")   # part ids: VistaAmbience.SLOTS
$Landscape.recipe.sounds["place:Camp"] = preload("res://audio/fire.ogg")
$Landscape.recipe.sound_levels["river"] = 0.6
$Landscape.sound_for("step_grass")                                      # the AudioStream attached, or null
$Landscape.ambience.play_at("dig", position)                            # play an attached sound once somewhere
```

## Biomes that do not exist

A biome is what a land is made of: the colour of its plants and soil, its sky and light, what glows, what hangs overhead. In the **Vista Biome** panel (at the bottom of the editor) everything at its default is Earth; move anything and you leave it. Colours and lights change live. There are four ways to make one.

1. **Start from a land that never was.** Pick one in the gallery's **Never were** section and change it.
2. **Invent a biome.** One press makes a whole new land from a number: a pigment shared by all its plants (so grass, leaves and moss agree), a sky in harmony with it (its complement, a neighbour, or a third of the colour wheel away), soil near the sky's opposite, one or two invented trees with the land's own for company, a glow colour chosen to stand out from the leaves, and sometimes a moon or planet, an aurora, spires, craters or floating rocks. It gets a name ("Veloth Fen", "The Glass Strand"). The same number always gives the same biome, so you can note it or share it; **Make it** rebuilds a number you type.
3. **Mix two.** Part-way between any two landscapes, ready-made or your own: shapes, colours, skies and trees of both. Coast and Glowwood at 0.5 is a glowing shore.
4. **From a picture.** Choose concept art, a painting or a film still. Vista takes the sky from the top of the picture, the ground from its foot, the plants from its most colourful part and the light from its brightest, and recolours the landscape to match. The land keeps its shape.

Then shape it by hand:

- **Plants and ground.** **Leaf hue** turns everything green round the colour wheel at once (0.17 teal, 0.33 blue, 0.5 magenta, -0.17 gold, -0.3 red); **Leaf strength** runs from grey to vivid. Tints for leaves, grass, bark and rock, **Ground strength** (0 is grey ground: ash, moon dust), and **a colour for each kind of ground** (grass floor, forest floor, rock, earth, sand, gravel, snow, dry soil).
- **Sky and light.** The sky overhead and at the horizon (as their real noon colours; they still redden at dusk, grey under cloud and darken at night), sunlight, fog and haze. **In the sky**: a great moon, a ringed planet or two moons, pale by day and bright after dark. **Aurora** hangs curtains of light in the night sky. **No air** gives a black sky full of stars round the clock and no clouds.
- **Glow.** Glowing trees, plants and crystals glow most after dark; **Glow strength** scales them all. **Glowing grass** lights the tips of the grass, and **Motes in air** sets specks adrift round you (spores, embers, will-o'-the-wisps) in the **Glow colour**.
- **Unearthly land.** **Stone spires** (needles and flat-topped stacks), **Craters** (large with small over them) and **Floating rocks** (islets hanging in the air, mossy on top; they are scenery, nothing stands on them).
- **Trees and plants that grow nowhere on Earth.** On the Details tab, **Tree kinds** lists six more (in gold): giant mushroom, crystal spire, lantern tree, spiral tree, blighted tree and charred tree. They keep their own colours and glow after dark. The invented lands also grow glowcaps, coilferns, bulbpods and small crystals among the grass.
- **A name.** Give the biome a name and the loading screen shows it.
- **Back to Earth** puts every biome setting back.

Save a biome you like under **My landscapes** on the World tab; it appears in the gallery's **Yours** section with a photo, and you can mix it with others.

From code:

```gdscript
var values := VistaBiomes.invent(4242)                  # a Dictionary of recipe values
var half := VistaBiomes.mix(VistaBiomes.values_of("coast"), VistaBiomes.values_of("glowwood"), 0.5)
var look := VistaBiomes.from_image(Image.load_from_file("res://concept.png"))
for k in look:
    $Landscape.set_param(k, look[k])                    # colours and lights change live
$Landscape.set_param("foliage_hue", 0.33)               # blue leaves
$Landscape.set_param("sky_body", 2)                     # a ringed planet
```

## Roads and bridges

On the **Edges** tab, press **Draw a road** and click points along the route.

- **Grading:** the road is smoothed and kept to a gentle slope. It is cut into hills, with banks either side, and built up over hollows.
- **Bridges:** where the road crosses a river or deep water, it gets a bridge automatically. Shallow water gets a causeway instead.
- **Surfaces:** Asphalt, Cobblestone or Dirt track. **Bridge styles:** Timber or Stone.

## In the game

A Landscape node builds itself when the scene starts. It adds ground, trunk, rock, wall and bridge collision, and your **Player scene** if the scene has no camera. Each of these can be turned off in the Inspector.

- **The player:** yours. See *Your character* below. (The demo's example player: WASD to move, Shift to run, Space to jump, mouse to look, Esc frees the mouse, the mouse buttons dig and raise ground, **E** picks up the rock you look at.) **M** switches the minimap between small, large and hidden whatever the character.
- **Walk it** starts you on the ground in the middle of the 3D view, facing the way the view looks (untick **Start where the view looks** to start at the Start place instead).
- **Swimming:** walk into water deeper than your chest and you swim. Space rises, C (or Ctrl) dives, and looking down while moving forward swims down. Shallow water slows you. Underwater the view turns murky. Space next to a bank climbs out.
- **Footsteps:** your character plays them. `sound_for("step_" + surface_at(pos))` gives the sound you attached to each kind of ground (grass, forest floor, rock, earth, sand, gravel, snow, dry soil, roads, bridges), to wading, swimming and landing. See *Sounds* below.
- **HUD:** a dot in the middle, a hint when E would do something ("E  Pick up the rock"), and a compass along the top with N/E/S/W and your named places (with the distance when you face one).
- **Trails:** grass bends where you walk, worn routes go towards bare earth, and soft ground takes footprints.
- **Picking up rocks:** a rock you take is gone, with its collision. The `rock_gathered(position)` signal lets your game hand out stone. Trees cannot be chopped down: they are obstacles and nothing more.
- **Day and night:** set **Day length** to the minutes one full day should take.
- **Changing weather:** clear skies cloud over, rain and storms come and go, and everything blends smoothly.
- **Sound:** Vista has no sounds of its own. You attach yours to the parts of the landscape in the **Vista Sounds** panel and Vista plays them where and when they belong. See *Sounds* below.
- **Wildlife:** birds wheel overhead by day, butterflies flutter over summer meadows, fireflies blink over meadows and woods on summer nights, and fish swim in deep enough water.
- **Volcanoes:** a lava pool glows in the crater and lights the smoke above it, best seen at dusk.
- **Navigation for NPCs:** tick **Navigation for NPCs** and a navigation mesh builds in the background when the game starts (trees, big rocks, walls and fences are obstacles; deep water is left out). `navigation_ready` tells you when NavigationAgent3D can use it.
- **Saving the game:** `save_state("user://world.save")` and `load_state(...)` keep gathered rocks, dug holes, the time, the weather and where the spawned player stood. `get_state()` / `set_state()` give the same as a Dictionary for your own save files.
- **Signals:** `rock_gathered`, `weather_changed(index)`, `night_fell`, `day_broke`, `place_reached`, `place_left` and `navigation_ready`.
- **Your own loading screen:** set **Loading screen** (in the dock's *In the game* list, or on the landscape or world streamer in the Inspector) to any scene of yours and Vista shows it while the world builds at start-up. With none set, nothing is shown. See *Making a loading screen* below.
- **Random worlds:** tick **A new random world each time** and every start gets a fresh seed. In the Inspector, **Random Presets** can list several landscapes to pick from.

From your own code:

```gdscript
$Landscape.dig(world_position, 1.2, 0.6)        # radius 1.2 m, 0.6 m deep (negative raises); only with Allow Digging ticked (off to begin with)
$Landscape.track_player($Player)                # your character leaves trails and shows on the minimap
$Landscape.harvest_hit(ray_result)              # pick up the rock a ray hit
$Landscape.harvest_kind(ray_result)             # "rock" or ""
$Landscape.surface_at($Landscape.to_local(pos)) # "grass", "rock", "sand", "snow", "water", …
$Landscape.height_at(x, z)                      # ground height at a local x, z; also normal_at() and slope_at() (degrees)
$Landscape.heights_at(points)                   # the same for a PackedVector2Array of local x, z in one call (C++ where the library is loaded); normals_at(points) likewise
$Landscape.raycast(from, direction)             # where a ray in world space first meets the ground, or null (bullets, line of sight, placing things)
$Landscape.generate_random("island_chain")      # a brand new world (empty string keeps the type)
$Landscape.save_state("user://world.save")      # and load_state() when the game starts again
$Landscape.rock_gathered.connect(func(pos): stone += 1)
$Landscape.place_reached.connect(func(place): print("Found ", place))
```

### Your character

Vista does not come with a player. How a character moves, looks and sounds belongs to your game, so you make it: a scene of ordinary nodes with your own script.

1. Make a scene whose root is a Node3D. The usual shape is a **CharacterBody3D** with a **CollisionShape3D** (a capsule) and a **Camera3D** as children.
2. Write its script: read the input, move the body, turn the camera.
3. Give the scene to the landscape: **Player scene** in the Vista Game panel (or `player_scene` in the Inspector; world streamers and baked landscapes have the same slot).

When the game starts and the running scene has no camera, Vista makes one instance, stands it on the start point (the place named **Start**, else a clear spot, or where **Walk it** asked), calls `vista_spawned(landscape)` on it if your script has that method, and follows it: it leaves trails, and the minimap and sounds centre on it. With no Player scene and no camera, the game shows a still view over the start point and a warning says what is missing.

What your script can ask the landscape:

| Call | For |
|---|---|
| `height_at(x, z)`, `water_surface_at(x, z)` | standing, wading, swimming |
| `surface_at(local_pos)` | what is underfoot: `"grass"`, `"rock"`, `"sand"`, … |
| `sound_for("step_grass")`, `sound_level(id)` | the sounds attached on the Sounds panel |
| `harvest_kind(hit)`, `harvest_hit(hit)` | picking up a rock from a ray hit |
| `dig(world_pos, radius, depth)` | changing the ground |
| `spawn_point()` | a safe place to stand |

The demo project's `res://player/` (`player.tscn` and `player.gd`) is a worked example: walking, running, jumping, swimming, footsteps, picking up rocks and digging in about 250 lines. It is not part of the addon. Copy it and change it, or write your own.

### Making a loading screen

A loading screen is an ordinary scene you make: a `CanvasLayer` or a `Control` at its root (a `Control` is put on a layer above everything for you). Vista adds it when the build starts and talks to it through these, all optional:

```gdscript
var source: Node        # set before it is added: the landscape or world being built
var title: String       # set before it is added: its name, such as "Alpine valley"

func vista_progress(fraction: float, status: String) -> void:
    pass                # every frame: 0..1 and what is being made ("Growing the forests")

func vista_finished() -> void:
    queue_free()        # the world is ready: fade out however you like, then free yourself
```

Without `vista_finished()`, the screen is freed as soon as the world is ready. The demo project has a full example in `res://loading/`: a ray-marched flight over mountains and lakes at golden hour, with the place's name, a status line, tips and a thin progress line. It is not part of the addon, so copy it, change it, or start from nothing.

A character you placed in the scene yourself: call `track_player($Player)` and add the HUD if you want it:

```gdscript
var hud := VistaHud.new()
hud.player = $Player
hud.camera = $Player/Camera3D
hud.source = $Landscape
add_child(hud)
```

## The edge of the map

The map is a square, and stays one: what you shape, paint, walk on and bake is the same square as before. With **Show surrounding land** on (World tab, on by default), land is drawn past it out to the horizon, and it is made so that no line shows where the map stops.

- **The ground carries on.** Past the edge the land keeps the slope it had at the edge, on top of the mirror image of the land just inside. It is blurred more the further out it lies, and within about 350 m it has turned into open rolling country. The mesh out there is as fine as the map's middle distance for the first stretch.
- **The ground cover carries on.** Grass, forest floor, rock and leaf litter past the edge are the mirror image of the map's own, and thin out into the map's average ground. The limit wanders in and out, so it is not a bigger square.
- **Trees, bushes, rocks, deadwood, grass and small plants carry on.** They stand where the mirrored ground cover has them, each moved a little and turned its own way, and thin out with the ground cover. Plants of your own zones are carried out too.
- **How far.** About 13% of the map's width, between 60 and 170 m. **Edge blend** (World tab, All controls; `recipe.edge_blend`) scales it: 0 stops everything at the edge as before, 1 is the usual, 2 is twice as far.
- **For looking at only.** Nothing past the edge has collision, can be gathered, or is written to `instances.csv`. Baked scenes include it. `VistaLandscape.outskirts` holds what stands there and `VistaEdge` works out the ground under it.
- **Rivers carry on.** A river that meets the edge runs on past it, in a channel and a gentle valley cut for it in the land out there, winding a little, and ends in a pool some way out (about a fifth of the map's width, 90 to 200 m). Its bed is gravel, its banks are wet, and nothing grows in it. Up to four rivers are carried on this way. (With **Show surrounding land** off, a river's channel runs to the edge of the map and stops.)
- **Rough land stays rough.** Past a mountain or mesa map the land gets ridges of its own, so it does not turn into smooth slopes.
- **Left at the edge:** paths and roads, reeds and driftwood, cliff rocks and scree, walls, props and named places. A sea round the map goes on as a sea.
- **Where maps join** (neighbouring maps), nothing is placed over the join. The tiles of an endless world have no surroundings.

## A level on the map (play area)

A level is often only a part of the land round it: a strip of forest, a bay, a valley. Lay it over the map as a **play area** and the map stays the square it is, while the level is any shape inside it.

- **Paint it.** On the **Create** tab, under *Play area*, pick **Paint play area** and drag on the ground; **Erase** (or Shift) takes away. While the brush is in hand, everything outside the area is tinted red. **Whole map** starts from everything (erase what is not played), **Dry land** takes all land out of the water, **Invert**, **Grow** and **Shrink** change the whole edge at once. Every stroke and button is one undo step, and the land regrows when you let go. A cell of the mask is 16 m (8 m on maps of 1024 m and less).
- **Or load it.** **Load play area picture…** takes a picture of the map (north at the top, white or opaque inside; any size); **Save picture…** writes the area out, to touch up in a paint program. From code: `landscape.set_play_area(image)`, `clear_play_area()`. The edge shows as a yellow line in the editor.
- **The player stays inside.** Walls run along the area's edge, from below the lowest ground to well above the highest, made with the landscape's collision (and kept in a baked scene). They follow the mask on a slant, not as a staircase of cells. Untick **Walls along its edge** to have the area only limit what grows.
- **Only the level is grown.** Grass, small plants, bushes, rocks and deadwood stop **Plants past its edge** metres outside the area (60 m: the line the player is stopped at is not where the ground goes bare), trees **Trees past its edge** metres outside (600 m: they are what is seen from inside). Patches of grass that lie wholly outside are never worked out. On a 4096 m map with a level of 2.5 km² on it, that is a fifth of the grass and a quarter of the trees of the whole map.
- **The land beyond stays.** The rest of the map is drawn as it is, at the detail its distance asks for, with Vista's own land past the map's edge behind it. It needs no painted backdrop.
- **The minimap shows the level.** With a play area, the corner map is the level's own square with its edge drawn in gold, not the whole map.
- **Spots for the level's things.** `landscape.find_sites(count, apart, seed)` gives that many points of the play area on dry, level ground, well inside the edge and at least `apart` metres from each other (and from any points you pass to avoid): for cover, supplies, where enemies stand. The same seed gives the same spots. On the **Props** tab, **Scatter in the play area** puts the chosen prop on such spots in one go.
- **For your game's code:** `landscape.play_area` (a `VistaPlayArea`, or null) has `depth(x, z)` (metres from the edge, positive inside), `near(x, z, margin)`, `inward(x, z)` (which way is further in) and `deepest(around, radius)`; `landscape.play_area_depth(x, z)` works without an area too (the distance to the map's edge).

### Ground pads

Where a building or a set piece of your own stands on the land, pick **Add ground pad** on the Create tab and click the spot (Shift + click removes the nearest), or add a **VistaGroundPad** node yourself (anywhere in the scene: under the landscape, or inside the building's own scene). Within its **radius** the ground is levelled to the node's height, nothing grows, and with **Pave** it is surfaced as the landscape's footpaths are; over **blend** metres it goes back to the land as it was. Each of the three can be switched off (a pad that only clears, for a stack of crates on a slope), and **Enabled** off leaves the pad out for a building that is not in the level for now. The landscape reads its pads when it builds and builds again when one is moved or changed. The ring in the editor shows the levelled part and the blend.

### The picture's look

On the **Review** tab, under *The picture's look* (the recipe's Look group): **exposure**, **contrast**, **saturation**, a colour **grade** (a colour the dark tones are pushed towards and one for the bright tones; mid grey leaves them alone), how strongly the **haze is lit by the sun**, and **dark corners** (a vignette, in the game only). The grade is a curve handed to the tone-mapping step, so it costs nothing. Left as they come, nothing of the picture changes. A level at night wants the exposure raised; a storm wants the contrast up and the highlights warm.

**Ready-made looks.** The first row of *The picture's look* puts a whole look on in one go: the hour, the weather, the grade and the rest, with the clock and the changing weather stopped as a level's are. There are eleven: dawn rain, desert dust, autumn dusk, tropical storm, snow at night, blizzard morning, ash and dust at night, cold drizzle, stained haze, a clear night for glowing things, and a violet afternoon; **Plain** takes the grade off again. From code: `VistaLooks.apply(recipe, "snow_night")`.

**Weather.** Fourteen kinds: clear, hazy, overcast, rain, storm, snowfall, fair, and mist, drizzle, heavy storm (lightning twice as often), blizzard, heavy snow, dust storm (brown air) and toxic fog (stained air, dry lightning).

**Where the level starts.** The player begins at the Start place. **Face this way** (Create tab) and a click on the ground sets which way they look; in the recipe that is `{"name": "Start", "pos": Vector2(x, z), "icon": 1, "look": Vector2(x, z)}`.

### A level by hand, start to finish

1. **Create** tab: pick the landscape and its size (a level of a few square kilometres wants 2048 or 4096 m), shape the land.
2. **Paint play area** over the part that is played.
3. **Add ground pad** where each building goes, then put the buildings there (Props tab, or your own nodes).
4. Props tab, *Named places*: add a **Start**; Create tab: **Face this way**.
5. **Review** tab: pick a ready-made look, or set the hour, the weather and the look yourself; set **Day length** to 0 for a level whose hour never changes.
6. On the landscape node: **Hold Frame Rate** (120, say) and **Hold Min Scale** (0.7) keep the frame rate by lowering the render scale where the view is heavy.

## Weather on the ground, and wind

- **Rain takes time to show, and to go.** In the running game the ground is wet about half a minute into rain and dry about a minute and a half after it. Puddles are slower: they begin small after a while, spread as the rain goes on (a few minutes to fill), and take longer still to dry.
- **Snow builds up.** In a snowfall the snow settles in patches first and closes over the ground in a couple of minutes; when it stops, outside winter, it melts in about four. In winter the snow lies all the time and a snowfall deepens it.
- **In the editor** all of this happens fifteen times as fast, so changing the weather shows its result almost at once.
- **Gusts cross the land.** Bands of stronger wind travel over the map, and the grass, the bushes and the trees all bend to the same ones: a gust can be seen coming across a meadow and on through the wood behind it. Storms make them stronger.
- **A river that reaches a lake or the sea from a height falls into it**, with white water down the last drop and mist where it lands. This happens by itself where the ground brings the river in at least 0.8 m above the still water.

## Spring, and frozen water

- **Spring** is a fourth season (after Summer, Autumn and Winter in the Season list). The broadleaved trees are a fresher green and two in three are in blossom, white or pink, in clusters over the crown; the grass is fresher too and there are more flowers. Conifers do not change.
- **In winter still water freezes.** Ice forms in the shallows and along the banks first and closes over the deep water last, in about four minutes of the running game (at once when the game starts in winter; fifteen times as fast in the editor). The ice is dark and clear in places, frosted in others, with drifts of snow lying on it. Calm rivers freeze from their banks in; rapids and falls stay open. When winter ends it thaws.
- **A game that starts in winter has ice you can walk on**: the lake or sea gets a flat collision slab at its level. (Ponds made with the lake tool freeze to look at but have no slab, and the slab is not added or removed if the season changes while the game runs.)

## Auto detail checks itself

With **Graphics** on Auto, the level is guessed from the graphics adapter's name. The running game now checks that guess: a couple of seconds after the land is built it times 150 frames, and if they came at under 27 a second it drops one level, at most twice, and says so in the output. It never raises the level, and does nothing when you have picked a level yourself.

## Neighbouring maps

On the **World** tab, **Add North / South / East / West** puts a second map beside the selected one. The two maps share one world, so the land runs across the join without a step. The new map also uses the first map's sky and weather.

## Endless world (streaming)

**Make an endless world** on the World tab swaps the map for a **World Streamer** (VistaWorldStreamer) that uses the same recipe. In the editor it shows the middle tile. In the game it builds tiles of the same land around the player, one at a time in the background, and drops tiles that fall behind. The joins are seamless.

- **View Tiles** sets how many tiles around the player stay built (1 is a 3 × 3 block).
- **World Radius** limits the world (0 is endless). **Player** names your character if it is already in the scene; leave it empty and set **Player Scene** to have it spawned.
- Sculpting, painted zones, drawn lines and named places belong to the middle tile only. Undo brings the single map back.
- Hills, ridges, valleys, canyons, the main river and the coastline continue across the whole world. Each tile has its own islands (they never meet the join as a wall of land), and about one tile in four has a volcano.
- Rocks you pick up and holes you dig are remembered when a tile is dropped and built again, and `save_state()` / `load_state()` on the World Streamer save the whole world.
- Tiles ahead of the way you are walking are built first.

## My landscapes

On the **World** tab, type a name and press **Save**. This saves everything about the landscape to `res://vista_presets/`. It then appears with a ★ in the list at the top of the dock.

## Bake for game

**Bake for game** saves an ordinary scene to `res://vista_baked/<scene>_<node>/landscape.scn`. It contains:

- the ground, water, plants, rocks, walls, fences and props, ready with nothing to rebuild at start-up
- ground collision plus trunk, rock, wall and bridge collision
- a navigation mesh, unless you untick it
- a root script that brings back the sky, weather, day and night, grass, sound, wildlife, picking up rocks, the minimap, named places, footsteps and swimming, and saving (`save_state` / `load_state`). Change the look from code with `set_weather(4)`, `set_season(1)` and `set_time_of_day(19.5)`.

Instance that scene in your game and remove the editable Landscape node. The exported game does not need the plugin turned on, but it does need the `addons/vista` folder.

## Export for other engines

**Export for other engines** writes a height map (`heightmap.exr` and 16-bit `heightmap_16bit.r16`), the ground masks, an edges mask, a zone map and `instances.csv` (every tree, shrub, rock, reed, log and prop) to `res://vista_export/…`.

## GPU erosion

Erosion runs on the graphics card when one is available (a compute shader). It is many times faster than the CPU and makes 2 km and 4 km maps practical. The result looks the same but differs slightly in detail from the CPU version. Untick **Erode on the graphics card** on the Land tab for the CPU version, which is also used automatically when there is no suitable graphics card.

**The same seed gives the same land.** Up to version 2.3 the droplets dug into one shared map as they ran, so which of two neighbours got to a spot first differed from run to run, and so did the land, slightly. Now each small batch of droplets only reads the map and writes what it takes and leaves to a separate list of changes, which is folded in before the next batch. The result is the same on every run on one computer: land, water, and every tree and rock on it. Two different graphics cards may still round a sum differently now and then, and the card's land is not the CPU's, so for land that must match exactly on every computer (a seed shared between players) untick **Erode on the graphics card**.

## Debug overlay and menu (F3)

In the game, **F3** shows the debug overlay (like Terrain Explorer's): frames per second, the frame's CPU and GPU time, the worst frame of the last five seconds, draw calls, triangles, objects, video memory, where you stand, the time and weather, and what Vista is drawing near you: close-up trees, middle-distance trees, billboards, rocks and cliffs, bushes and reeds, the grass rings and the small plants, each with how many and how many triangles, plus terrain pieces and streaming tiles.

- **F3 again** opens the debug menu (the mouse is freed): untick any part of the world to switch it off and see what changes, switch the quality between Low, Medium, High, Auto, Ultra and Ultra with fast lighting, run the **Benchmark** (also **F4**), and look at the **Overdraw**, **Unshaded**, **Lighting only** or **Shadow splits** views. F3 a third time closes it.
- **Shift+F3** measures every part for you: each one (trees close up, middle distance and billboards, tree shadows, grass, small plants, rocks, bushes, terrain, water, roads and props, wildlife, sun shadows, volumetric fog, fog, SSAO, SSIL, SSR, SDFGI, glow and the sky) is switched off for a moment and the frame with and without it is compared. The list is sorted by cost and marks each part **WORTH OPTIMIZING**, **some** or **cheap**, with a tip for the costliest. Stand still while it runs (about half a minute). V-Sync is switched off while it measures.
- **Ctrl+F3** saves a report to `user://vista_debug_report.txt` (and next to `project.godot` when you run from the editor): the graphics card and settings, the overlay, the last measurement, and a count of everything in the scene (lights and shadows, MultiMesh groups by triangles, particles, collision shapes, scripts running every frame, environment effects).

Untick **Debug overlay and menu (F3)** under **In the game** in the Vista Game panel to leave it out of your game. You can also add a `VistaDebug` node yourself. On the command line, `-- --vista-debug` shows the overlay from the start and `-- --vista-cost` runs the measurement after four seconds and prints it.

## Performance notes

- **Graphics** (on the Simple page and in the Vista Game panel) sets draw distances, grass radius, shadows, volumetric mist and reflections. **Auto** (the default) picks Low, Medium or High for the computer and, in the game, adjusts once after measuring the frame rate.
- **Ultra** is for strong graphics cards, and Auto never picks it. It adds light bounced off the land and trees (SDFGI and screen-space indirect light), light shafts through trees in any weather, sun shadows that soften with distance, shadows to 300 m, grass that shades the ground, depth in the ground's surface, and draw distances about half as far again as High. In the running game it also turns on SMAA edge smoothing (unless the project already uses MSAA, TAA or FXAA) and 8× anisotropic filtering. It raises some renderer settings that belong to the whole project (soft shadow quality, SSAO, SSIL and volumetric fog quality) and puts them back to the project's own values when you leave Ultra. Ultra needs the Forward+ renderer; on Mobile or Compatibility it draws as High with longer distances.
- **What is not on screen is not drawn.** Grass and small plants are kept in patches of ground 5 to 64 m square, and trees in blocks of ground 128 m square, so what lies behind and beside the view is skipped. Likewise each of the sun's shadow cascades draws only the trees it covers. The ground's mesh is at full detail only where its triangles are more than a few pixels wide (its shading is per pixel from the height map either way), and the ground shader does not read the textures of a layer that cannot show at that spot. On the **Low** graphics level the ground litter (twigs, leaves, cones, shells, seaweed, moss) is left out.
- **Hills can hide what is behind them (off by default).** With **Occlusion In Game** on in the Inspector, each landscape lays a coarse sheet just under its ground in the running game and turns on the engine's occlusion culling, so trees, rocks and ground behind a ridge are not drawn. The sheet is always at least 2.5 m under the real surface and is left open over holes cut for caves; baked scenes carry their own. Measured on the Alpine valley it saved under 1% of the triangles (from a valley floor, a hillside and a summit), which is why it is off unless you ask: try it on land with deep, narrow valleys.
- **Bushes and small plants have a far version.** A bush picks its mesh by its own distance, as a tree does: the full bush within about 50 m on High (28 to 80 m by level), and a lighter one of about a third of the triangles beyond, which keeps its main stems and most of its leaves. Small plants are drawn in full in the inner part of their ring round the camera and, from 16 m or so, as the same plant in a quarter to two thirds of the triangles: stems with three sides, rounder things in fewer facets, leaves in fewer joints. Far trees leave out what cannot be seen at their distance: the outer run of their roots, and the bough tubes of evergreens under their needles. On the 512 m forest on High, all this takes what is in range of the camera from about 14.6 to about 8.3 million triangles. A point of a plant's ring where nothing grows (most of them, for most plants) now costs a fraction of what it did: the mesh there is folded away before the ground, wind and colour are worked out for it.
- **Grass in four rings.** Full clumps stand in the nearest ring, lighter clumps of the same blades in the second, and beyond that two rings on a lattice two and four times coarser, with broad one-triangle blades spread two and four times wider. A ring four times coarser costs a sixteenth for the same ground, so grass reaches 30 to 95 m for about what the nearest ring alone cost before. (Before version 0 only the nearest ring was ever drawn, to 6, 11, 14 or 20 m: the outer rings were built empty by mistake.)
- **Grass worked out once, not every frame.** At first the grass was a lattice that travelled with the camera, and the shader worked out every clump again for every corner of every blade, in every pass (depth, colour and shadow): where it stands, the ground's height there, whether anything grows there and what colour it is, from about ten texture reads, and most points of a plant layer's lattice grow nothing but were worked out all the same. Now the grass and small plants are kept in patches of ground (5 m for the nearest grass, up to 64 m for sparse plants) that are worked out once on worker threads when they come into reach, the way Terrain Explorer does it: only the clumps that grow are stored, with their spot, the ground's height and slope and their colours. The shader is left the wind, trampling and the rings round the camera, which it still decides clump by clump, so the rings move with you as before. Patches are made again when the land under them changes (sculpting, digging, holes, a rebuild). Baked scenes keep the lattice, which needs none of the landscape's code. On the software renderer grass and plants cost about a quarter less in a meadow; on a graphics card, where the reads per blade corner matter most, the saving should be larger.
- **Patches sized to their rings.** At first every small plant had 32 or 64 m patches, so the nearest, heaviest plant meshes were worked through about four times over by the shader before it turned most of them away. Now the full plants have patches about a third as wide as their ring (8 to 32 m), and the lighter far meshes keep the larger ones. In the test forest, the plant triangles sent to the graphics card fell from 2.8 million to 1.7 million.
- **Fewer texture reads where they buy nothing.** Leaf cards and tree billboards read their pictures trilinearly instead of with 16× anisotropic filtering: a billboard always faces the camera, and a leaf card seen edge-on dissolves, so the extra reads (up to sixteen per read, in the depth pass and the colour pass, for every layer of leaves) showed nothing. On Ultra the ground uses 8× anisotropic filtering instead of 16×, which looks the same.
- **Swap distances follow the render scale.** The distances where close-up trees give way to the middle-distance mesh, full bushes to light ones, and the ground's finer meshes to coarser ones were set so the change is a few pixels at 1080 lines. When the 3D picture is drawn at fewer lines (a lower render scale with FSR, or a small window), those swaps now come in closer by the same amount, down to 0.6 of the distance, so a tree changes mesh when it is the same number of pixels tall as before. At 1440p with a 59% render scale, close-up trees on Ultra end at 79 m instead of 100 m. Draw distances, grass, shadows and lighting are not touched; at full resolution nothing changes.
- **Automatic detail levels on bark.** Each tree's trunk, boughs and twigs now carry lighter versions with about half the triangles each, which Godot draws instead when the difference is under a pixel (judged from the distance and the resolution, in the picture and in the shadow passes). Leaves are left as they are, since simplifying separate leaf cards leaves holes. Working them out adds about 50 ms when a map is built.
- **Steadier part costs in the Shift+F3 table.** Each part is now measured on, off and on again, with the median frame of each run, so a hitch or slow drift no longer shows as a part costing 2 ms or less than nothing.
- **Hold a frame rate.** Set the landscape's Hold Frame Rate (in the inspector, with the other game options) to, say, 120, and in the game the 3D picture is drawn at a lower resolution wherever the view is too heavy for that rate, scaled up to the screen with FSR 2, and back at full resolution where it is light. It checks twice a second, goes down at once when needed and up one step at a time when the next step still fits, down to Hold Min Scale (0.59). Lights, shadows, global light and the screen effects stay exactly as they are set; only the number of pixels they are worked out for changes. In the F3 menu, Render scale has "Auto: hold 60/90/120/144 fps" for trying it. The demo holds 120.
- **Billboards follow the render scale too.** Like the close-up swap earlier, the distance where trees dissolve into their billboards comes in with the render scale (to 0.79 of it at 1440p and 59%), so a tree turns into its billboard when it is as many pixels tall as before.
- **Fewer tree and shadow triangles on Ultra.** Ultra drew far more trees in full than it needed: about 9 million triangles a frame in a forest at 1440p, plus 4.6 million in the sun's shadows. Close-up trees now end at 70 m (was 100), trees turn into billboards at 200 m (was 380; there a tree is under 30 pixels tall at 1440p and most of its triangles were smaller than a pixel), close-up trees past 30 m are drawn with a new in-between mesh (trunk and boughs at half their triangles, 55% of the leaf cards each grown so the crown covers as much) and throw their shadow with the middle-distance mesh (was 48 m; bushes past 20 m, was 40); the nearest trees, inside 30 m, throw theirs with the in-between mesh rather than the full one, which had put more triangles into the shadows than every other tree together, middle-distance trees past 150 m throw no shadow of their own, full bushes end at 50 m (was 64) and light ones at 250 m (was 330), and the sun's shadows reach 220 m (was 300; the ground's own hill shadows carry on past that). The shadow atlas, its four steps, the soft shadows and all the light and effects are as before; with the same atlas over less ground, shadows close by are slightly sharper.
- **Cheaper ground pixels.** With the triangles halved, the ground and the close-up trees cost the most per pixel. The ground's relief (parallax, within 16 m on Ultra) now reads its heights with one plain read a step blurrier than the picture, four steps instead of five filtered ones, and the ground's normal maps are read trilinear rather than with anisotropic filtering (the colour keeps it). Small plants on Ultra reach 58 m (was 68; High is 56).
- **Lighter shadows from grass, bushes and ground.** In a meadow by the forest, two thirds of the triangles drawn into the sun's shadows were not trees. The grass within 7 m on Ultra now throws its shadow from the next ring's clump (66 triangles, against the near clump's 238; the near clumps themselves no longer cast), the full-detail grass ring on Ultra reaches 11 m (was 13) and the next one 23 m (was 27), bushes past 90 m throw no shadow of their own, and the ground gives way to its coarser meshes at the same distances as on High (160, 430 and 1050 m; was 200, 530 and 1300), in the picture and in the shadows.
- **The heavy maths in C++.** A GDExtension (addons/vista/native, built for Windows and Linux, 64-bit, Godot 4.7) now does the erosion of the land (20x quicker: 1.4 s became 62 ms at the usual erosion quality, 3.2 s became 0.15 s on big maps), the zones' distance fields and blurs (45x) and the grass and small plants' patches as you walk (12 to 20x; those past the map's edge stay in GDScript). Every one gives the same numbers as the GDScript to the last bit, so maps, scatter and grass are the same as before; where the library cannot load (another platform), the GDScript runs as it did. The F3 overlay says which is in use ("maths in C++"). Building a 512 m forest on Ultra went from 4.7 s to 3.8 s here; the rest is the zones' rules (next to move) and putting things in the scene. The frame rate in play does not change: the frame is spent on the graphics card. Source and build notes in addons/vista/native.
- **The native library loads itself, and says why when it cannot.** When the project's list of extensions does not have it yet (an addon copied into a project, a .godot folder from before), the landscape loads it when it enters the scene; the F3 overlay's "maths in" now gives the reason when GDScript is used.
- **Smaller ground pieces, and a closer finest mesh on Ultra.** On maps up to 1 km the ground is cut into pieces half the size (64 m on a 512 m map), so its finest mesh (1 m) can end at 100 m on Ultra (was 160) and the next steps at 300 and 700 m (was 430 and 1050) without the piece underfoot ever being coarser; the ground's shading comes from the ground info picture, not the mesh, so past 100 m the 2 m mesh only shapes the skyline. Fewer ground triangles in the picture, the depth pass and the shadows.
- **Lighter middle-distance trees on Ultra.** From 70 m, 25 to 100 pixels tall at 1440p, Ultra's trees use their middle-distance mesh thinned like the in-between one (60% of the leaf cards, each grown to cover as much; the trunk's lighter version where it has one): 52 to 86% of the triangles, in the picture and in the shadows of the trees from 30 m.
- **Smaller maps: 128 m and 256 m.** Map size (World tab, and the new-map sizes) now starts at 128 m, for a glade, a hill, an arena or a level. A small map is a miniature of the preset's landscape, not a corner of it: its land shrinks with the map, widths and heights by the same share so the slopes stay as steep as at 512 m (a 128 m alpine valley is a quarter as wide and as tall), and its tree and snow lines move with the heights. Rivers, paths, trees, grass and rocks keep their own sizes. A 128 m map has 0.5 m between heights (257 a side), as a 256 m map does. Every preset builds at both sizes; maps of 512 m and more are exactly as before.
- **The native library loads in Godot 4.7.0.** It was built for 4.7.2, and Godot refuses a library built for a later patch release ("Cannot load a GDExtension built for Godot 4.7.2 using an older version of Godot (4.7.0)"). It is now built against 4.7.0, which loads in every 4.7.
- **Walls at the map's edges.** An invisible wall along each edge of the map, as high as the sky, so the player cannot walk, swim or fly off it (Map boundary, on by default, in the game options; sides joined to a neighbouring map stay open). Made with the ground's collision, and kept in a baked scene.
- **The country past the edge is no longer bare.** Past where the map's own cover used to thin out to nothing (60 to 170 m), the open country now has its own woods: broad patches of the map's trees with open ground between, forest floor under them, the map's boulders, and bushes for the first 150 m, out to 0.6 of the map's width (260 to 420 m) and thinning to nothing there. They are copies of the map's own trees, as thick as the map is wooded (a desert stays nearly bare, an airless moon gets only boulders), stand on the ground as it is drawn out there, keep out of water and rivers and below the tree line, and are for looking at only (no collision; the walls keep the player in). "Trees past the edge" (World tab, 0 to 2; 0 is as before) sets how thick. The coarse ground past the frame is meshed at 16 m where it was coarser on maps of 1 km and more. At most about 7,000 more trees on a 512 m map, nearly all drawn as billboards.
- **Hills on the horizon.** From 450 m past the edge the land now rises into hills in keeping with the map's own relief (mountains around an alpine map, low downs around a plain; "Hills on the horizon", 0 to 2, Advanced). A wider ring of ground, three times the size of the old one, carries them; a sea around the map stays a sea. The far ground is also tinted in broad lighter and darker stretches instead of one even colour.
- **A thicket at the edge.** Just past the edge walls stands a thick belt of the map's own bushes (a third bigger), trees and boulders, 1 to 9 m out, so the player meets a thicket where the wall stops them and not open ground ("Thicket at the edge", 0 to 2, Advanced; about 4,000 things at most, sparser on big maps).
- **Small-map presets and three more invented biomes.** Forest glade and Arena (128 m), Hidden pond and Hilltop (256 m); Moonlit marsh, Amber steppe and Violet highlands. Each is an existing preset's landscape with changes ("like" in VistaPresets.VALUES): it takes that preset's plants and rules and its own name as the biome's name.
- **An Advanced switch in the dock.** About forty settings most landscapes never need (erosion quality, edge and horizon controls, widths of paths and shores, day length and so on) are hidden until "Advanced" is switched on, in the row above the tabs. The choice is remembered.
- **A shorter dock.** The paragraphs that explain each group of controls show only with the new **Help** switch on (beside Advanced; off to begin with, remembered): every control still says what it does when the mouse rests on it. Advanced now also holds nine more settings (valley width, mesa steps, island count, crater depth, canyon width, river depth, conifer share, grass height, fog distance) and nine whole cards: Neighbouring maps, Endless world, Import a height map, Holes for caves, Your own zones, Ground textures, Models, Mix two and From a picture. Searching for a setting still finds what is in them.
- **The ground's weights in C++.** The heaviest loop of the zones step (the ground layers' weights, the edge masks and the grass cover) joins the native library, byte for byte the same on six presets. The library is version 2; an older library is not used.
- **Fewer texture taps on the ground.** Each ground layer is read twice for its colour: once as it is, and once large and soft to break up its repeats. The second read no longer uses anisotropic filtering (up to 8 taps for a read that is blurred on purpose); the first keeps it. About 40% fewer taps for a ground pixel at a slant.
- **More off the ground's pixels.** Ultra filters textures at 4x anisotropy (was 8x): at eye level nearly every ground pixel is at a slant and paid for all eight taps of each layer, and on rough ground under grass the two are not told apart. The snow and puddle noise reads are skipped when there is no snow and nothing is wet. Bushes past 60 m throw no shadow of their own on Ultra (was 90 m).
- **The overlay's own advice, applied to Ultra.** Shadows: the sun's shadows reach 170 m (was 220; the same atlas and four steps over less ground, so they are a little sharper close by), and middle-distance trees past 120 m throw none of their own (was 150). Grass: drawn to 80 m (was 95), a clump every 0.48 m (was 0.44, about a sixth fewer), and its rings end at 10, 20 and 44 m (were 11, 23 and 52). Terrain: the ground's relief (parallax) works within 12 m in three steps (was 16 m, four). Ultra's grass and ground now sit just above High's; its light and effects are as they were.
- **Lighter meshes all round.** Grass: the near clump is 22 blades of three segments (110 triangles, was 238), the middle one 13 blades (39, was 66) and the far one 14 (was 28), each blade wider so a clump covers as much. Small plants: the full mesh only within a fifth of a plant's reach (was 0.45), and they are drawn to 26, 36, 46 and 46 m on Low to Ultra (was 30, 42, 56 and 58). Bushes: thinned like the trees' in-between mesh (619 triangles, was 1,281; 256 further out, was 354). Trees: every quality now has the in-between and thinned middle-distance meshes Ultra had; the in-between mesh starts at 20 to 24 m (was 26 to 38) and the middle-distance one at 55 to 60 m on Medium to Ultra; the nearest trees throw their shadow with the middle-distance mesh, a tenth of the triangles of the in-between one. Rocks, cliffs, stumps and snags carry lighter versions of themselves (half the triangles a step, down to 10) that Godot swaps in with distance, and meshes with such versions change at 2 pixels of difference in the game (was 1).
- **Bushes that read as leaves on twigs.** The built-in bush has a third level of twigs and sprays of small leaves (0.24 to 0.4 m, where it had 0.45 to 0.7 m cards), comes in three shapes (each bush takes one), and its leaves are fresher and lighter at the outside of the bush and deeper green within, lighter and darker leaf by leaf, with a slight sheen in the sun. It is drawn in three weights: the full bush (2,870 triangles) within 12 m, thinned to 35% of its sprays, each grown to cover as much, to 24 to 36 m, and the far mesh thinned (278) beyond. The trees are painted afresh the first time a map is opened after updating (the cache's version changed).
- **The overlay's advice again, on Ultra.** The sun's shadows reach 150 m (was 170); the ground's finest mesh ends at 80 m and the next at 240 and 600 m (were 100, 300 and 700); close-up trees give way to the middle-distance mesh at 50 m (was 60) and to the in-between mesh at 18 m (was 22).
- **Ultra, fast lighting.** A sixth choice under Graphics, next to Ultra: the same draw distances, grass, trees, soft sun shadows, light shafts and close-up bounced light (SSIL), without the bounced light from far off (SDFGI) and the screen reflections, and with the sun's shadows in two steps instead of four. Ultra itself is unchanged.
- **Benchmark (F4).** A fixed walk, one lap around the map's middle at eye height with the frame rate uncapped and the render scale held still. It adds a line to `user://vista_benchmark.csv`: average frame rate, the slowest 1% and 0.1% of frames, the worst frame, hitches, triangles and draw calls. Also a button in the F3 menu, and `VistaBenchmark.run(landscape)` from code.
- **A steadier automatic render scale.** After each change of size it waits 1.2 s before measuring again, and 4 s before going back up, since every change makes the renderer build its buffers again.
- **Small models in your own plant layers.** They are drawn no further than they can be made out (350 times their size, at least 25 m), and ones under 35 cm throw no shadow.
- **Rock formations.** Landmarks of bare rock, a few to a map: an arch to walk under (9 m wide), a leaning slab with shelter beneath it, and a tor of stacked blocks. They stand on open ground under 22° of slope, clear of water, paths and your own features, more often on alpine, scrub, desert and rocky ground, and each has the collision of its own shape. **Rock formations** in the Details tab sets how many (0: none). Existing maps gain them; everything else stands where it stood.
- **Three more invented lands.** Coral shallows, Obsidian fields and Lantern canyon: new mixes of the invented trees, colours, skies and landforms (no new tree shapes).
- **Apply the tips.** After a measurement (Shift+F3), a button in the F3 menu does what it suggests for the costliest parts: sun shadows 20% shorter (to half at most), Ultra with fast lighting in place of Ultra when SDFGI or the reflections are the cost, grass or small plants at 85%. Trees, rocks and the land are never changed by it.
- **Find a setting.** A search box over the dock's tabs: type part of a name or of what a setting does, and only the matching settings are shown, advanced ones included.
- **Photo leaves.** Twenty kinds of tree and bush leaf are now photographs of real leaves and needle sprays (`art/leaves`, cut from Poly Haven's plant atlases, CC0), in place of the painted ones: oak, birch, maple, willow, the jungle trees, mangrove, acacia, fever tree, spruce, fir, larch, bald cypress, the pines, palm and banana, with their autumn colours. The invented trees keep their painted leaves. Delete a picture to get the painted leaf back, or put your own in `res://vista_trees/`.
- **Leaves with shape.** Close up, a spray of leaves is no longer one flat card: it is folded along its twig, the two halves rising to either side and the tip drooping, and each half is lit from its own side. Within about 30 m every leaf also has relief of its own: the picture's veins, midribs and the gaps between leaves are read as height and turn the light (`relief` on the leaf material, 0 to switch off). Grass blades within 16 m are folded along the midrib and carry the streaks of real blades.
- **Every spray on its branch.** Leaf sprays used to be scattered loosely around a branch, up to 25 cm from it, which on bushes (sprays of 24 to 40 cm) left leaves hanging in the air. Each spray now has its foot on the wood and stands off at an angle like a side twig, on bushes and on every broadleaf tree; the jungle trees', kapok's, baobab's and mangrove's leaf masses spring from their branch ends. When a mesh is thinned for distance, the sprays that stay grow from their foot, so they stay attached. A bush's stems no longer dive into the ground.
- **Ferns with leaflets.** A fern frond was one broad triangle per joint, a saw-tooth outline. It is now a thin rachis with a comb of narrow leaflets down both sides, each swept forward, drooping and tilted on its own, with a rolled-up young frond or two at the heart: 276 triangles close up (it was 336), 84 further off.
- **From a measurement on Ultra.** The sun's shadows reach 130 m (150 m), the hills' own shadows taking over beyond, and the leaves' relief is worked out within 26 m (34 m).
- **The whole map made before play.** In the game, the grass and small plants of the whole map are worked out up front on one worker thread and kept, nearest first, so walking only shows and hides patches and nothing is worked out while you play. `VistaLoading` keeps its screen up until that is done ("Growing the grass"); in your own loading code wait for `still_preparing()` to turn false (`preparing_progress()` is 0 to 1). It costs loading time and memory (a 512 m forest on Ultra: about 68,000 patches and 100 MB). On the landscape: **build_all_first** (off: made as you go, as before), **build_threads** (1; more shortens the load) and **build_all_budget_mb** (600: larger maps are made as you go).
- **High looks like Ultra.** High's shadows were washed out because, without Ultra's bounced light, the sky lit every shadow alike. On High (and on Ultra, fast lighting) the sky's light is now turned down to 45%, the shade in corners and under leaves turned up, and forest floor and the insides of tree crowns darkened as Ultra's shut-out sky light darkens them; High has Ultra's soft-edged sun shadows and its haze and sun shafts, and its shadows reach 150 m (240 m).
- **Grass.** A tuft seen close up now stands in thatch (four short dead blades lying at its foot) and carries two thin straw stalks with seed heads above its leaves. The sway of grass and small plants is four tenths smaller.
- The demo's automatic render scale now holds 144 fps.
- **The up-front work, sixty times quicker.** Making the whole map's grass and plants before play took two minutes on a slow core at first; the map itself now takes about two seconds. Two things were wrong: only 24 patches went to the worker thread per frame, though each takes microseconds in C++ (600 go at a time now); and the patches that reach past the map's edge, which are worked out in GDScript with the land beyond and are a hundred times slower, were waited for. Those now follow in the background after the loading screen has gone (about a quarter of the patches; near ones first), and past the edge each layer is only made as far out as it can ever be seen from inside the map.
- **Steps without a stutter.** Working out which patches of grass and plants are in reach (a couple of thousand, every 75 cm walked) was done in one go: 1.5 to 2.7 ms on a slow core. It is now spread over a few frames (three layers a frame, then 500 patches a frame), and patches coming into reach are put on show within a millisecond a frame. Nine walking frames in ten now spend under 0.6 ms on it.
- **Lighter middle-distance trees.** The leaf sprays folded for the close-up mesh are laid flat again in the mesh used from 18 m: a sixth fewer triangles there (an oak 4,078 to 3,418, a bush 1,413 to 1,191). The far copy of a fern is 60 triangles (84).
- **Photographed ground.** The eight ground layers (grass, forest floor, rock, dirt, sand, gravel, snow, dry soil) now carry the detail and normal maps of real ground photographs (ambientCG, CC0) in place of the generated ones. Each photo is laid over the old texture's average colour, so biomes keep their colours, and its height (worked out from the photo's normal map, with the old texture's average and spread) still drives how layers meet and the parallax. `textures/make_textures.py` makes the generated set again if you want it back. The textures folder is 15 MB (25 MB).
- **One seed stalk to a tuft.** Two tall ones each made a meadow look like a field of wheat.
- **Credits and checks.** `THIRD_PARTY.md` lists the CC0 material and where it is from. The demo project has a `tests/` folder: the headless checks used on every version, with what a good result looks like.
- **Scanned small plants.** Ferns, broad-leaved plants, forbs (a leafy shrub sprig, nettle, celandine), dandelions and grass tufts are now scanned plants from Poly Haven (CC0): leaf cards cut out of photographs, two or three different ones to a kind, in place of the ones built from coloured triangles. They stand on the same spots, at life size (ferns, broad leaves and tufts a little over), so a forb is now a 20 to 40 cm plant where the built one was a small rosette, and the tall seed stalks of meadows are dandelions. They are drawn by a variant of the grass shader with the cut-out switched on, in a material of their own, so the grass keeps the plain shader. The engine switches each to lighter versions of itself with distance. Reeds, mushrooms, berries, flowers on stems, lilies, cushions, agaves and the invented plants are built as before, and so is everything on Low and in a baked map. `scanned_plants` on the landscape switches them off; deleting `art/plants/scans` does too.
- **From a measurement at 1440p, Ultra, full resolution: 114 fps, 7.9 ms on the graphics card.** Screen reflections (0.4 ms) are now only worked out within 100 m of a river, pond or sea, or while the ground is wet, and switch off four seconds after leaving; they came on in half a second when a river was neared in a test. The close-up bounced light (SSIL, 0.7 ms) runs at Medium quality instead of High, and SDFGI (0.7 ms) casts 8 rays a probe instead of 16. The sun's shadows (1.3 ms) reach 115 m (130 m) and middle-distance trees throw theirs to 105 m (120 m). The ring of full grass tufts is 8 m (10 m).
- **Photographed bark.** Sixteen kinds of bark carry real bark photographs (ambientCG, CC0; `art/bark`). Thirteen take the photograph's structure and its normal map, in the colour of the bark Vista painted before: oak, willow and acacia deeply furrowed; spruce, larch and the pines scaly; maple, mangrove and dead wood ridged; cypress fibrous; baobab and the jungle trees smooth and streaked. Birch, palm and fever tree keep their painted bark (the birch's black marks, the palm's rings) with the photograph's fine light and dark over it. The invented trees are as before. Delete a picture for the painted bark, or put your own in `res://vista_trees/`.
- **Scanned rocks and modelled formations.** Rocks and great boulders have the shapes of scanned boulders (Poly Haven, CC0), and the arch and the leaning slab are the modelled formations from Astra, with a fourth kind beside them: a cave, a dome of rock 15 m across with a way in. All are drawn with the rock material as before, so they take each biome's stone, moss, snow and wet. The tor is still built. Which formation stands where has changed on existing maps (there are four kinds to choose from now); nothing else has moved. Delete a file in `art/rocks` and the built shape comes back.
- **Darker woods on Ultra.** Seen across a meadow, a wood on Ultra had a bright veil over its shade. Four things laid it there and each is turned down: the bounced light poured into the haze (a third of what it was), the clear-weather haze itself (under half, and it scatters less towards a low sun), the distance haze in clear weather (a quarter thinner, its light and its glow round the sun lower), and SDFGI's bounced light (0.8). Ultra also takes a share of what High uses to keep shade dark: forest floor and the insides of tree crowns are darkened. Sun shafts are fainter in clear weather as a result; mist and rain are as before.
- **Scanned logs, stumps and branches.** A fallen log was a nine-sided cylinder, a stump a cone with roots, a fallen branch 54 triangles. From Medium graphics up they are scans (Poly Haven, CC0; `art/props`): two logs (a slim dark one and a broken trunk with its stubs), two stumps on their mossy mounds, two dry branches, each in its own photograph with its normal map. They stand where the built ones stood and each keeps its shape from visit to visit. They are drawn by a variant of the rock shader, so moss, snow and rain lie on them as on the stones, and the foot of a stump's mound takes the colour of the ground it rises from. Dead trees left standing and driftwood are still built.
- **Scanned cliff faces.** The rock pieces set on steep slopes were built lumps. They are now three scanned rock faces (Poly Haven, CC0; `art/rocks/cliff_*`): two slabs of layered rock and a stack of rounded boulders, laid flat against the slope with a rim behind their outline so no edge floats. They are drawn in the land's own rock, as every stone is, with the scan's photograph laid over it as light and dark (and a fifth of its colour) and the scan's normal map for the cracks. `scanned_props` on the landscape switches these and the logs back to the built ones. What they cost: in the alpine valley, which has 1,600 of these pieces, a frame on Ultra drew 0.11 to 0.25 million more triangles than with the built ones (1.72 million against 1.47 at the widest view measured) and 7 to 12% more draw calls; each piece switches to lighter versions of itself with distance, as the built ones did.
- **Scanned stones, sticks and bark.** The stones layer is five scanned stones in place of clusters of pebbles, and the twigs layer is two scanned sticks and two pieces of bark (`art/debris`). A stone takes the layer's greys, with the photograph for its light and dark; the ones within 14 m throw a shadow on High and Ultra.
- **Normal maps on the scans.** The scanned plants, stones, sticks and bark carry the normal maps that came with their photographs, used within about 24 m: the veins of a fern or a dandelion leaf and the grain of bark and stone turn the light. The meshes have no tangents; the shader works out the lie of the surface on screen, and was checked against the engine's own normal mapping on the same mesh and light (the two pictures differ by under a quarter of a percent).
- **Dandelions, celandine and the bushes of the woods.** The meadow's yellow flowers were dots on stalks: they are the scanned dandelion in bloom and lesser celandine. The berry bushes under the trees were flat diamond leaves: they are a scanned leafy sprig and a nettle, half as large again as life, and carry no berries (take the `berry` line out of `VistaPlantScans.KINDS` to have the built bush and its berries back). Mushrooms, the flowers on stems (umbels, bells, the red flower), cushion plants, agaves and water lilies are still built.
- **Reeds.** A reed was a flat dark strip. Each blade is now folded along its midrib, has a green of its own, streaks along its length and a dry tip, and about one in six is dead straw; the taller ones arch over, and the bulrush heads are dark brown with a spike above. Still built, not scanned.
- **The land past the edge, in C++.** The grass and plants past the map's edge were the last part of the up-front work still done in GDScript, in the background after loading: about 80 seconds on a slow core. The native library (now version 3) works them out with the same sums as `VistaEdge` (`keep`, `height`, `river_at`), about thirty times quicker. On the test machine the whole of a 512 m map, edge and all (54,120 patches), is ready 5.2 seconds after the land is built, and a loading screen that waits for `still_preparing()` sees all of it done. `tests/edge.gd` compares the two ways: 468 patches in each of two landscapes (one with rivers, one with a sea) came out the same to the last bit. The Windows library is built from the same source and has not been run here.
- `VistaPlantScans` and `VistaScanProps` are tool scripts, like the rest of the core (the first was not).
- **Caves that go into a hillside.** Until now a cave was a rock shelter standing on the ground. A tunnel is under it: a passage 17 to 24 m long, 3.8 m wide and 3 m high, that bends out of sight of its mouth and opens into a chamber at the end. The ground is cut away where the passage meets the surface, and the passage is a mesh made for that one spot, with a collision shape of the same triangles and a ring of stones round its mouth. Where: the hillside that suits best (21 to 43° of slope, at least 1.2 m of ground above the roof along the whole length, clear of water, rivers, paths and roads), with the way up to the mouth kept clear of trees and bushes. How many: the Rock formations slider (none at 0, one from 0.75 up where a hillside suits, up to three on a large map); a flat land has none. Inside, the sky's light fades with the way in (the chamber is nearly dark: bring a light), there is no moss, snow or turf on the rock, and rain and snow stop falling round the camera. `tunnel_mouths()` gives where they are, `go_to_tunnel()` puts the player in front of one, and the debug menu (F3 twice) has a "Go to the cave" button. They are in a baked scene too.
  - The cut in the ground is only as fine as the ground's squares (1 m). An apron of rock lies a hand's breadth under the turf round the mouth, as part of the mesh and of the collision: it is what is stood on at the rim, and what shows wherever the cut is wider than the passage.
  - The sheet that lets hills hide what is behind them is left out over a tunnel's whole length (and in a baked scene only there, no longer everywhere once a land has a hole).
  - A land that gets a cave loses the few trees and rocks that stood at its mouth: `tests/same.gd` prints a new `scatter=` number for it.
- **Less work for the processor each frame.** Measured without a window, on the test machine's slow core (a desktop is about three times as fast):
  - Following the camera is done in slices of time. Each step (which patches are in reach, which leave, which come, putting them on show) stops when its share of the frame is used and carries on in the next. Walking at 6 m/s the slowest frame of 1,500 went from 3.4-6.7 ms to 1.5-1.9 ms; at 20 m/s from 6.3 to about 3 ms. The same work is done in all; the grass keeps within a metre of the camera at a walk.
  - The scans' materials followed the grass and rock materials by comparing every setting each frame: 0.25 ms. They now compare only the settings seen to change, every other frame, with a full pass twice a second: 0.04 ms.
  - Scanned stones no longer throw their own shadows (they had one within 14 m before): it kept every patch of stones in reach being gone through again at each step, and added triangles to the shadow passes.
- **Closing the game during the first load.** The first time a kind of tree is used it is painted on a worker thread, from the bark and leaf photographs, and kept on disk. A game closed while that was going on never ended: the worker was waiting for the main thread to hand it a picture, and the main thread was waiting for the worker (so, when the photographs came). The pictures are now read on the main thread and handed to the painter each frame; a landscape that leaves the scene while still being made gives up at its next step; and waiting for a worker (`VistaJobs.finish`) keeps answering it meanwhile. Closing at any moment of a first load now ends at once, and the trees not finished are painted the next time.
- **Stones in the land's colour.** The stones layer takes the hue of the land's rock, at its own brightness: a red land has red stones, not grey ones.
- **A third fewer draw calls on Ultra.** On Ultra every tree on the map is drawn as a mesh, and the trees were three quarters of a frame's draw calls. Counted by the renderer in the temperate forest (one view from the benchmark's lap, Ultra): 2,319 draw calls before, 1,522 now; the sun's shadows 640 before, 287 now. The picture's triangles went from 2.24 to 2.42 million (the far blocks are coarser, so a few more trees just outside the view are sent to the card); what is drawn looks the same. Three things:
  - Middle-distance trees further off are kept in larger blocks (128 m within 224 m of the camera, 256 m out to 544 m, 512 m beyond). A block is drawn or left out whole, and a far block of 512 m looks no wider than a near one of 128 m. The blocks of middle trees went from 1,428 to 820.
  - The middle trees that throw a shadow were a set of blocks of their own, drawn for the picture and for the shadows both. They are now with the other middle trees for the picture, and throw their shadow with the shadow stand-ins the nearer trees already had: one set of stand-ins instead of three kinds of block.
  - A shadow stand-in is one surface, trunk and leaves together (`VistaTrees.species_shadow`, drawn with the leaf shader's `TRUNKS` variant): one draw call in each shadow split instead of two. The same triangles, so the same shadow.
- **No more slow frame every few metres.** Each time the camera had moved 5 m the trees are sorted again into close, middle and stand-in blocks. The sort was on a worker thread, but putting it in place was not: all three kinds (conifers, broadleaves, shrubs) went through every block in one frame, 7 to 8 ms on the test machine's core (2 to 3 ms on a desktop), about once a second at a walk. That frame is what a benchmark's "slowest 1%" was made of. The worker now compares each sort with the last and hands over only the blocks that differ, and they are put in place a kind of tree at a time, 0.3 ms a frame (all at once after a jump of more than 40 m, so nothing near the camera waits). All scripts together, walking the benchmark's lap at 7 m/s: the slowest 1% of frames went from 4.2 ms of script time to 1.7 ms, the slowest 0.1% from 8.8 to about 3 ms, the middle frame from 0.93 to 0.78 ms.
- **Wildlife costs a third of what it did.** A butterfly, firefly or fish with nowhere to be looked for a place every frame, and each look read the land's maps and searched for the nearest river and shore: in a wood all 24 butterflies did, every frame. Now two of a kind look in a frame, one that finds nothing waits half a second or more, and the look is the cheap part alone (`cover_sample` on the landscape: how wooded and how grassy a spot is). The birds' ground height is read once for the flock, and above 100 frames a second they are moved every other frame. 0.39 ms a frame before on the test core, 0.14 ms now.
- **Shaders: nothing to warm up.** Counted with the engine's own counters on Ultra: after the landscape is ready, a whole lap, a change of weather, nightfall and the cave compile no pipeline at draw time (the engine makes them when a mesh is made, behind the loading screen). A warm-up step would do nothing, so there is none.
- **The benchmark says why.** F4 used to give one line: the frame rate, the slowest frames, a count of hitches. That says how fast, not what to change. It now walks its lap, then stands at the lap's start and measures what each part of the frame costs (what Shift+F3 does), and saves the whole as `vista_benchmark_report.txt` (in the game's user folder, and next to `project.godot` when run from the editor). About a minute in all. In the report:
  - what limits the middle frame: the graphics card, the processor's render thread, or the main thread;
  - the share of frames at or above 144, 120, 90 and 60 a second;
  - the lap in eighths, to see where it is heavy;
  - the 30 slowest frames, each with the card's and the render thread's time, the draw calls, and how many grass patches were made and tree blocks changed in it, and which of those was out of the ordinary;
  - every part's cost, and what a few lighter settings would save without any of them being kept: the render scale at 100%, 77% and 59% with FSR 1 and at 77% with FSR 2, the volumetric fog in 64 cells instead of 96, the global light with 4 cascades or 4 rays a probe, the sun's shadow map at half its size, no edge smoothing.
  - From the command line: `-- --vista-benchmark` runs it once the world is ready, and `--vista-quit` closes the game when the report is saved. `--vista-hold=0` runs it with no frame rate held, at the full render scale and shadow map; `--vista-hold=144` holds that rate. The lap is always walked in the scene's own hour and weather with the clock stopped, so two runs can be compared. `--vista-shots` saves three pictures from places on the lap in `user://vista_shots`, and every report is also kept under its date in `user://vista_reports`. `--vista-quality=4` runs it on Ultra whatever the scene was saved with (0 Low, 1 Medium, 2 High, 4 Ultra).
- **Holding a frame rate: what went wrong, and what it does now.** `hold_frame_rate` lowers the render scale until the graphics card keeps the rate. A benchmark sent in (an RTX 3080 Ti, Ultra, 2560x1440) showed the scale at its floor of 59%, a third of the pixels, with the middle frame at 7.1 ms where full size had been 8.4 ms: 144 a second was not held, the picture was soft, and the draw calls were higher than at full size. Two causes, two changes:
  - **The smaller picture was brought up with FSR 2, which makes the engine draw everything that can move a second time each frame.** In a Vista world that is nearly everything (grass, plants and trees are all instanced): counted here, the picture's draw calls went from 284 at full size to 571 at 77% with FSR 2, and stayed at 290 at 77% with FSR 1. That second pass took back most of what the smaller picture saved. `hold_upscaler` now chooses, and FSR 1 is the default: it works on the finished picture, and leaves the edges smoothed the way they are at full size. The debug menu's fixed render scales use FSR 1 too. (`hold_min_scale` is 0.67 by default now, FSR's "quality"; 0.59 was chosen for FSR 2.)
  - **Lowering the scale only shortens the part of a frame that is worked out per pixel**; shadows, the global light, fog and the geometry take what they take. After its first step down it now splits what it measured into a fixed part and a per-pixel part. Within reach, it goes straight to the scale that fits (one change of size, not three). Out of reach even at `hold_min_scale`, it settles at the sharpest scale that gives up no more than `hold_give_up` (8%) of what the lowest scale would give, and stays there until the card's time moves away from what it worked out. At the lowest scale with nothing to compare, it steps up once after two seconds to find out.
- **What the first full benchmark report showed.** An RTX 3080 Ti, Ultra, 2560x1440, full size, the temperate forest: 109 frames a second on the lap, 65 in the slowest 1%.
  - The graphics card is the limit: 8.4 ms of the middle frame's 9.0 ms is the card's; the render thread takes 1.7 ms. (So the draw calls cut earlier were not what held it back.)
  - Standing at the lap's start, of the card's 8.8 ms: the sun's shadows 2.3 ms, the close trees 1.8, the terrain 1.2, the small plants 1.2, the middle trees 1.0, the indirect light 0.9, the global light 0.6, the volumetric fog 0.5; everything else 0.3 or less.
  - What lighter settings are worth there: the picture at 77% with FSR 1 saves 1.9 ms and at 59% 3.5 ms; at 77% with FSR 2 only 0.7 ms, with 828 draw calls more (what the earlier report said of it); the sun's shadow map at half its size 1.3 ms; the fog in 64 cells 0.4 ms; no edge smoothing 0.3 ms; fewer cascades or rays for the global light nothing.
  - 26 of the 30 slowest frames were slow on the card alone (14 to 16 ms against 8.4), with no grass patch made and no tree block changed in them. That is the global light (SDFGI) taking in new ground: every 2 m walked the engine draws what stands on the newly covered ground into its volumes, in one frame. Walked here in the software renderer, a step a frame: every fourth frame (2 m) takes a fifth to a half longer, and none does with the global light off. With the trees left out of it those frames lose about a third of their extra, with everything but the ground left out four fifths; with the grass and small plants left out, nothing that could be measured.
- **Holding a frame rate, put right.** In that report the picture had stayed at full size although holding 144 was on and the card was over its time. The cause was that build's own addition: it worked out from two picture sizes whether the rate was within reach, and two measurements a second apart differ more by what is in view than by the size. It could decide that size made no difference and settle at full size, and on the card it was written for it did. That working-out is gone (`hold_give_up` with it). What it does now:
  - **First the shadow map and the fog** (`hold_lighter`, on): the sun's shadow map at half its size and, on Ultra, the volumetric fog in 64 cells instead of 96, both given back when there is room. Shadow edges a little softer and fog a little coarser are harder to see than a smaller picture, and by the measurements above they are 1.7 ms of the 2.2 ms that card is over by.
  - **Then the picture**, with FSR 1, down at once by as much as the pixels would account for; up a step only after eight seconds with room to spare three times running, since every change of size is a hitch of its own.
  - Worked through with the report's numbers (the lap's heavier and lighter views, with noise): the picture at 89% of full size on average instead of 69% without the first step, the card under its time throughout, three or four changes of size a lap.
  - The overlay's first lines say when the lighter shadow map and fog are in use. Switching the holding off gives both back.
- **The benchmark walks the global light.** After the lap and the parts, on Ultra, it walks the lap's first 28 m five more times and counts the slow frames each way: as it is, with the grass and small plants left out of the global light, with the trees left out, with its cells twice the size (it then takes in new ground half as often), and with it off. Nothing is kept. It is what tells, on the card in use, which of these is worth its change to the light. About half a minute more.
- **Birds, butterflies, fish and fireflies are no part of the global light.** They move, and their boxes span the whole map, so they were drawn into every piece of its volumes.
- **One scanned plant to a spot.** A kind of scanned plant has two to five different scans (three ferns, four handfuls of sticks, five stones), and each spot was meant to take one of them. It did only for the first second or so of a game: after that every scan of the kind stood at every spot, three ferns in one another, each worked out and drawn. Each spot now holds one (which one is fixed by where it stands), and there are twice the spots for a kind of three or more scans, half as many again for a kind of two, so the ground is as covered as before, by separate plants.
- **Ferns in a lighter mesh from 20 m, and far trees from 150 m.** The engine picks a lighter version of a mesh for a whole patch of plants by the patch's size on screen, so at 1440p every fern in reach was drawn in full (450 to 600 triangles). The large-leaved kinds are now drawn in full only close by (a fern to 20 m, where it is under thirty pixels tall at 1440p) and in a lighter mesh of the same plant from there on. Middle-distance trees in blocks past 150 m (60 pixels tall or less at 1440p) take a mesh with a third of the leaf cards, each grown to cover as much: pictures of the far woods before and after are the same to within a third of a percent in brightness, band by band.
- **What that comes to.** Counting every instance in the camera's view at the benchmark's start on Ultra: 5.6 million triangles before, 3.6 million after; the scanned plants alone 2.5 million before, 1.1 million after. This is counted, not timed: there is no graphics card where it was built. The benchmark's report now has this count (**TRIANGLES IN VIEW**), because the engine's own count, the "triangles" of the overlay, takes a MultiMesh as one mesh however many instances it holds. The up-front work on the plants is about a quarter longer and keeps about 85 MB more (the spots are twice as many).
- **What the sun's shadows cost is reading them, not drawing them.** In an earlier report the trees' shadows were 0.2 ms of the shadows' 2.3 ms, and half the shadow map saved 1.3 ms: the cost is in every lit pixel reading the map 24 times for Ultra's soft shadows. The benchmark's list of other settings now measures soft shadows from 8 samples instead of 12 (side by side in pictures the two could not be told apart). Nothing is kept: if it saves enough on your card it can join the lighter settings that holding a frame rate uses first.
- **The inside of the cave.** Rock hangs from the roof and stands under it, fallen stones lie along the foot of the walls, more of all three in the chamber; the floor is damp in patches from a few metres in and water runs down the walls in streaks, darker and smoother, so the light from the mouth lies along the floor when you look out. They are part of the tunnel's own mesh (its rock, its light) and not of its collision: the hanging rock stops above head height and the rest lies where the walls curve in. A second way out is not made yet.
- **The cave could not be walked into without a jump, and Godot Physics warned about it.** The first ring of the passage's floor lay a hand above the turf, a step a character's capsule would not climb: it now lies under it, and the collision under the turf starts three metres in front of the passage. And the ground's collision over a tunnel is no longer a gap in the height map: Godot Physics printed "Vector3 cannot be normalized" for every contact near one (hundreds a frame beside the cave). The height map is sunk under the tunnel along its whole length and the ground laid over it again as triangles, leaving out those that touch the cut. A hole you paint yourself is still a gap in the height map: with Godot Physics the warnings come back beside it (it works; Jolt Physics has nothing to warn about). `tests/cave.gd` walks a character into the cave on two landscapes.
- **Jolt Physics: boulders.** A boulder's collision was a ball squashed by its scale, which Jolt does not take (91 errors on the temperate forest). It is the same size every way now, set lower so its top is where it was.
- **The debug overlay was the slow frame a second.** With the overlay open, what is drawn near the camera was counted in one go once a second, and with three thousand MultiMeshes in the scene that took the main thread about 6 ms each time. In a benchmark on an RTX 3080 Ti, 22 of the 30 slowest frames fell on the second, and the walks with the global light changed or off had as many slow frames as with it on: the global light taking in new ground, blamed for them at first, was not the cause. The count is now done a little each frame (0.15 ms at most) and not at all while a benchmark walks, so the benchmark's slowest 1% is the game's and not the overlay's. With the overlay closed those frames were never there.
- **The benchmark looks for the slow frames, and walks a lap with the frame rate held.** With the overlay out of the way, an RTX 3080 Ti at full size made 132 fps on the lap (109 before), and what is left is two or three frames a second where the card takes 11 to 13 ms instead of 7: standing still as well as walking, with the global light on or off. After the lap and the parts, F4 now stands at the lap's start for four seconds with each thing that works by the clock switched off in turn (the clock itself, particles, the minimap and compass, each kind of shadow and light, each kind of plant) and says which, if any, stops them. And when a frame rate is being held, it walks the lap a second time with the render scale free to move, and says where the scale went and how many frames made the rate; the first lap says plainly that holding is paused for it. The walks with the global light changed are no longer part of it.
- **The land cannot be dug while the game is played, unless you say so.** `allow_digging` is off to begin with (it was on): the demo's player no longer digs and raises the ground with the mouse buttons. A game that wants digging ticks **Allow Digging** on its landscape (or on the baked scene's root).
- **The ground's slope and hollows worked out once per height-map cell.** The ground shader read the height map seven times for every pixel (four for the slope, three for the lie of the land round the spot) and five times for every corner of its mesh, in every pass. Now a small pass on the graphics card (`VistaGroundInfo`) works these out once per height-map cell whenever the land changes, and the shader reads one texel instead. The slope read back this way is exactly the same, because a difference of filtered reads is the filtered read of the differences.
- **Sorting the trees.** Each time you have moved 5 m, a worker thread decides again which trees are close-up, middle-distance or billboards. It now takes whole cells of ground at once where every tree in the cell falls the same way, and skips the cells that hold none of a kind: about 3 ms instead of 9 to 16 ms on the test machine, off the main thread either way.
- **Low: two shadow steps.** On Low the sun's shadows are drawn in two steps instead of four, so everything that throws a shadow is drawn half as often. They reach 90 m there, which two steps cover well.
- **Small things throw shadows only close by.** A shrub is seen from 260 m, but its shadow matters for about 70 m; a rock for 130 m, a fallen branch for 30 m. Past that reach the thing is drawn without a shadow. Those are the reaches on High; they are shorter on Low and Medium and twice as long on Ultra.
- **Ultra** is tuned for frame rate: it used 4× MSAA, an 8192 shadow map and shadows to 400 m, and drew close-up trees to 120 m. It now uses SMAA, a 4096 shadow map (its shadows are softened by the sun's size anyway), shadows to 300 m (past that the ground's own hill shadows take over, as on the other levels), close-up trees to 100 m, shrubs to 330 m (the full bush to 64 m), small plants to 68 m, ambient occlusion worked out at half size and the ground's finest mesh to 200 m. On the software renderer an Ultra forest frame costs 59% less; the F3 overlay's **Shift+F3** shows what each part costs on your card, and the F3 menu's **Render scale** shows what drawing at a lower resolution with FSR 2 would gain.
- **Ultra in 2.14: the same picture, less work.** These changes came out of comparing pictures side by side, and none could be told apart:
  - *The sky's light* (what it reflects and how it lights the shade) was worked out again in full every frame, because the sun moves and the clouds drift. It is now spread over nine frames (Godot's incremental mode, same quality).
  - *Bounced light (SDFGI)* follows the sun over 16 frames instead of 4, and is worked out at half the screen's size. It is soft light that changes slowly.
  - *Shadow filtering* takes fewer samples (Soft Medium instead of Soft High). The sun's size already softens Ultra's shadows.
  - *Grass shadows* come from the grass within 7 m instead of 13 m. Further out a blade's shadow is under a pixel wide.
  - *Tree meshes are stored compressed*: positions and texture coordinates in 16 bits, within half a millimetre on a 30 m tree. A tree is read from video memory once for the picture and once for each shadow split it touches, and this halves that reading. Baked scenes are 5% smaller.
  - *Grass* inside the map no longer reads the ground's height at each clump's middle, which only plants needed, and the ground reads its anti-tiling noise once per pixel instead of once per layer.
  - Altogether a forest view on Ultra draws 9% fewer triangles into the shadow map than before. (One build also drew the middle-distance trees' shadows with a lighter mesh; that needed a second set of tree blocks, which made the trees' re-sorting heavier and the worst frames longer, and 2.14.1 takes it out.)
- **Tree shadows.** A close-up tree more than 38 m away (about 28 m on Low and Medium, 30 m on Ultra) throws its shadow with the lighter middle-distance mesh, which has about a sixth of the triangles. Its crown is thinner, so the shadow is a little thinner too; nearer than that, shadows come from the full mesh. (At first Ultra used the full mesh for every close-up tree out to 120 m, which put more triangles in the shadow maps than in the picture.)
- **No hitch when a tile arrives.** In the running game a freshly built landscape is put in place over six frames instead of one (**Spread Placing** in the Inspector), so a tile joining an endless world costs several short steps.
- **Edits work out only what they touch.** When an edit reshapes part of the ground (a path, a sculpting stroke, a stamp), the ground cover is worked out again only for the rows and columns of the map that differ from the build before, and the rest is taken over. The outcome is the same as a build from scratch. A new river works out about a fifth of a 512 m map; changing the woodland share still works out the whole of it. A build also starts sooner after the last change (0.15 s instead of 0.35 s).
- **Collision near the player.** With **Obstacle Reach** above 0 in the Inspector, tree trunks, rocks and deadwood have collision only within that many metres of the player (and of any node given to `collide_near()`), made and freed as they move. On the 512 m forest that is about 250 shapes in the scene instead of about 4,000. The default (-1) keeps collision everywhere on maps under 2 km and uses 60 m on bigger ones. The ground always has collision everywhere, and baked scenes keep every shape.
- **Edits change only what they touch.** When a standing landscape is rebuilt after an edit, each part is made again only if what it is made from differs from before. Rocks, shrubs and other scattered things are compared chunk by chunk, forests block by block, and water, roads, walls, props and grass are left alone unless the edit reached them. So drawing a path, sculpting or painting changes that part of the land and the rest stays on screen as it was, without the whole landscape blinking out and back. The old land stays visible while the new one is worked out.
- **Past the edge.** The trees and plants that carry on past the map's edge add to what is drawn: about a third more trees on a 512 m or 1 km map with Edge blend at 1, fewer on bigger maps. Lower **Edge blend** (World tab) to draw fewer; at 0 there are none.
- **Building.** The loops over the map run on every processor core. A rebuild that only moves details (trees, shrubs, rocks, deadwood, grass, plants, textures, models) keeps the shaped ground and takes a fraction of a second; the dock shows how long each build took. The ground textures are loaded in the background and shared by every landscape and every tile of an endless world. `VistaLandscape.build_times` has the time of each stage.
- A 512 m map builds in a few seconds on a desktop CPU. 4 km maps take longer; GPU erosion helps most there.
- Every tree picks its own level of detail (close-up mesh, lighter mesh, billboard), and the ground uses chunked level of detail. Press F3 in the game to see what costs the most (see above).
- An endless world builds one tile at a time, so walking fast can outrun it on slow computers. Lower **View Tiles** or the map size if that happens.

## Limits

- The plants regrow after a zone-painting stroke, not during it (the tint shows what you painted right away).
- Moving the Landscape node is supported. Rotating or scaling it is not.
- Gathered rocks and dug holes come back when the game restarts unless you save them with `save_state()`.
- Your own models keep their own materials, so seasons and snow only change the built-in trees.
- The Poly Haven browser needs an internet connection; everything else works offline.
- A river that leaves the map ends in a pool a little way past the edge; it does not run on to the horizon.
- The land past the edge cannot be walked on: the collision is the map's square.
- The water mirrors the land's shape and colours and the outline of its woods, not single trees or rocks, and each map of an endless world mirrors only its own land.
- Trees made with an earlier version are painted again the first time they are used (a few seconds), because their pictures changed.

## Files

```
addons/vista/
  plugin.cfg, plugin.gd       editor plugin (viewport tools, undo)
  editor/                     the Landscape dock and the Poly Haven browser
  editor/art/                 the dock's photographs (renders made with Vista; not imported, never exported)
  core/                       recipe, zones, presets, biome makers, height generation, CPU and GPU erosion, masks, row sharing between cores,
                              scatter, trees (builder, painted textures, kinds), grass and small plants,
                              meshes, billboards, textures, atmosphere, landscape node, baker
  shaders/                    terrain, water, tree bark and leaves, foliage, rock, grass and plants, sky,
                              road, structure, billboard, wildlife, lava, cable, erosion (compute)
  runtime/                    the player host (spawns YOUR character), HUD and compass, trails, picking up rocks, the sound player,
                              wildlife, minimap, loading-screen host, tree level of detail, debug overlay,
                              world streamer, baked-scene root script
  textures/                   built-in ground, water and noise textures
```

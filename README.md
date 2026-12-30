# Vista Landscapes

A landscape addon for Godot 4.7 (Forward+): terrain, biomes, trees, plants, rocks, water, sky and weather, made and edited from a dock in the editor and drawn in the game with quality settings from Low to Ultra.

Current version: 0. The number goes up only for a major change; what changed in between is in [`addons/vista/CHANGELOG.md`](addons/vista/CHANGELOG.md).

![The demo's forest on Ultra](docs/forest.jpg)

![The demo's forest on Ultra, another place](docs/forest_2.jpg)

The demo's forest on Ultra at 2560x1440 (RTX 3080 Ti), as the game draws it.

| Verdant spires | Salt mirror |
|---|---|
| ![Verdant spires](docs/verdant_spires.jpg) | ![Salt mirror](docs/salt_mirror.jpg) |

Two of the invented biomes, rendered at High quality without a graphics card.

![The editor: tools down the left of the 3D view, the Easy page on the right](docs/editor.jpg)

In the editor: tools down the left of the 3D view, their settings along its bottom, and a dock that opens on **Easy**, six steps from an empty scene to a level you can walk. A level is a **play area** painted over the map (the player is kept inside it, and only it is grown), with **ground pads** under buildings, a start, and a look for the light and weather.

## Install

1. Copy the `addons/vista` folder into your project's `addons` folder.
2. In Godot, open **Project > Project Settings > Plugins** and enable **Vista Landscapes**.
3. Add a `VistaLandscape` node to a scene and pick a preset in the Vista dock.

The addon includes a C++ library for its heavy maths, built for Windows, Linux (x86_64) and macOS (Intel and Apple Silicon). Where it cannot load, the same work is done in GDScript and gives the same landscape.

A zip of the addon is attached to each [release](https://github.com/Tea505/vista-landscapes/releases).

## Guide

The full guide is in [`addons/vista/README.md`](addons/vista/README.md).

## Licence

MIT: see [`LICENSE`](LICENSE). A copy travels with the addon as `addons/vista/LICENSE.md`.

## Material from other people

The photographs and scanned models in the addon are CC0, from Poly Haven and ambientCG. They are listed in [`addons/vista/THIRD_PARTY.md`](addons/vista/THIRD_PARTY.md). That material stays CC0. The C++ library is built with godot-cpp (MIT).

# Material from other people

Everything here is CC0 (public domain dedication: free for any use, no credit required).
The credit is given anyway.

| What | Where in the addon | From |
|---|---|---|
| Leaf and needle pictures | `art/leaves/` | Poly Haven plant atlases (https://polyhaven.com) |
| Grass blade streaks | `art/plants/blade_detail.png` | Poly Haven |
| Scanned plants (models and photographs): fern_02, calathea_orbifolia_01, shrub_03, nettle_plant, celandine_01, dandelion_01, grass_medium_01 | `art/plants/scans/` | Poly Haven |
| Bark photographs (structure and normal maps) | `art/bark/` | ambientCG: Bark001, Bark004, Bark006, Bark007, Bark012 and others |
| Scanned boulders | `art/rocks/boulder_*.glb` | Poly Haven |
| Scanned cliff faces (models, photographs and normal maps): rock_face_01, rock_face_02, and a Namaqualand cliff whose files are named drone_rock_01 | `art/rocks/cliff_*.glb`, `art/rocks/*_albedo.jpg`, `*_normal.jpg` | Poly Haven |
| Scanned logs, stumps and branches (models, photographs and normal maps): dead_tree_trunk, dead_tree_trunk_02, tree_stump_01, tree_stump_02, dry_branches_medium_01 | `art/props/` | Poly Haven |
| Scanned stones, sticks and bark (models, photographs and normal maps): rock_07, namaqualand_rocks_02, rock_moss_set_02, rock_09, dry_branches_medium_01, bark_debris_01 | `art/debris/` | Poly Haven |
| Normal maps of the scanned plants | `art/plants/scans/*_normal.webp` | Poly Haven |
| Ground photographs (detail and normal maps of the eight ground layers) | `textures/` | ambientCG (https://ambientcg.com): Grass004, ScatteredLeaves009, Rock058, Ground072, Ground054, Gravel043, Snow010A, Ground102 |

The pictures were cut, recoloured and resized for Vista; they are not the original files.
The scanned models are the simplified copies made for the Astra project (a few hundred to
a few thousand triangles each), sized, seated and shaded again for Vista; which Poly
Haven asset each came from is as that project recorded it.
The C++ library in `native/` is built with godot-cpp (https://github.com/godotengine/godot-cpp),
which is under the MIT licence: Copyright (c) 2017-present Godot Engine contributors. The
Windows library also holds the GCC and MinGW-w64 runtime libraries it was linked with
(the GCC Runtime Library Exception and the MinGW-w64 runtime licence allow that).

Everything else in the addon is under the MIT licence in `LICENSE.md`. The CC0 material
listed here stays CC0.

The rock formations in `art/rocks` (arch_a, overhang_a, cave_a) were modelled for the Astra project and are the project owner's own work.

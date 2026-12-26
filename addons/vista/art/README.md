# Photo textures

`leaves/` and `plants/` hold leaf and grass pictures cut from Poly Haven's plant
atlases (https://polyhaven.com, CC0: free for any use, no credit required). Each leaf
picture is laid out as the tree builder expects: a twig along +x from the middle of
the left edge. Delete a picture and Vista paints that kind of leaf itself, as before;
put your own in `res://vista_trees/leaves_<kind>.png` to replace one.

# Scans

Photographed and scanned things from Poly Haven (CC0), simplified for the Astra project
and made ready for Vista. Each folder can be deleted: Vista then builds those things
itself, as it did before. `THIRD_PARTY.md` (one folder up) lists where each came from.

| Folder | What | Drawn by |
|---|---|---|
| `plants/scans/` | ferns, broad leaves, forbs, dandelions, grass tufts: leaf cards with a photograph and its normal map | `VistaPlantScans`, grass.gdshader with `PLANT_PHOTO` |
| `debris/` | five stones, two sticks, two pieces of bark, with photographs and normal maps at 512 px | `VistaPlantScans` (its `DEBRIS` table), grass.gdshader with `PLANT_PHOTO` and `PHOTO_SOLID` |
| `props/` | two fallen logs, two stumps, two branches, with photographs and normal maps | `VistaScanProps`, rock.gdshader with `SCAN_PHOTO` |
| `rocks/` | boulders, an arch, an overhang and a cave (shapes only, drawn in the land's rock), and three cliff faces `cliff_a`, `cliff_b`, `cliff_c` with photographs and normal maps | `VistaMeshes`; the cliffs by `VistaScanProps`, rock.gdshader with `SCAN_DETAIL` |

How the files were made ready, so that a piece of your own can be put in the same way:

- **Logs** lie along x, centred, with their underside about 15 cm below the origin (the
  scatter places a log a tenth of its size above the ground). **Stumps** stand at the
  origin with a rim 50 cm deep round the foot of their mound, so no edge shows on a
  slope; they are a third taller than life, because the scatter makes each stump from
  half to all of its height. **Branches** lie along z.
- **Cliff faces** are laid flat in the frame the scatter places them in: x across the
  slope, y up it, z out of it, 1.4 units wide like the built piece, their lowest parts
  just behind the origin and a rim behind their outline. The scatter scales a piece by
  about (1.05, 0.9, 0.5) times its size, so their depth is stored doubled and their
  normals are bent to come out true after that squeeze.
- **Stones** are stored with most of their colour drained and brought to a middle grey
  on average: each takes the greys of the stones layer, and the photograph gives it its
  light and dark.
- Vertex colour: green is the shade in hollows and near the ground (1 = none).
- The photographs under `props/` and `rocks/` are imported as VRAM-compressed textures
  with mipmaps (their `.import` files say so); the others are read as pictures and put
  into texture arrays when a landscape is built.

# Rebuilt: a new world around the road

The third look of a track beside the classic one and Reimagined: a completely new world, designed for this project and made
in Blender. Only the course is the game's (nodes, widths, invisible walls); scenery, buildings, colours and light are ours,
and no texture or model of the game is drawn. State: **blockout** of CL1 (composition, masses, colours; no textures).

- Switch: `--rebuilt`, or panel tab "Reimagined", group "Rebuilt track". Default off. It excludes Reimagined.
- Only the standard variant; T and R, and tracks without a rebuilt world, keep the classic look.
- The original model stays loaded, unseen, for everything that reads it (surfaces, particles, skid marks). Physics, AI,
  collision and sound do not know about the new world.

## Build and start

```
blender --background --python tools/rebuilt/build_world.py -- --track=CL1
godot --path . -- --track=CL1 --rebuilt
```

Blender 5.3 (nothing else to install), about 45 s. The output goes to `gamedata/tracks/CL1/rebuilt/`, which git ignores: its
shape follows the game's course data. The same inputs give the same files. `--zones=promenade,cliffs` writes only these zones,
`--noblend` skips the `.blend`.

| file | contents |
|---|---|
| `<zone>.glb`, `<zone>.json` | one zone: road, land, sea and one-off buildings in pieces of about 290 m; the instanced things (`shape: [[x, y, z, yaw, width, height, r, g, b], ...]` per piece) |
| `far.glb` | the land and sea more than 450 m from the road, in tiles of 2 km |
| `props.glb` | the shape library; `<shape>__far` = the simpler version from 330 m on |
| `world.json` | zones, sea level, replacements of the hittable signs |
| `CL1.blend` | everything, to look at: a collection per zone, one for its instances, one for the library |

`tools/rebuilt/preview.py` renders quick views from the `.blend` (its header has the command line).

Check after a build: `godot --headless --path . -s res://verify/rebuilt_world.gd -- --track=CL1`.

## How it is made

`tools/rebuilt/`: `course.py` (the road JSON, extended straight on beyond both ends), `landform.py` (one height function of
the whole land, terrain points, ground colours), `meshlib.py` and `shapes.py` (every shape, from primitives), `lettering.py`,
`scenery.py` (what stands where), `output.py` (Blender, GLB), `build_world.py` (the run). `src/rebuilt/rebuilt_world.gd` loads
the result; its shaders are in `src/rebuilt/shaders/`.

- **Road corridor:** from wall to wall (+ 0.35 m) exactly on the game's segment planes. Where two planes meet at different
  heights (up to 131 mm at the walls), the mesh crosses midway within the 0.9 m on each side of the node. Lines, kerbs, gravel
  and paving are drawn by the shader, flat.
- **Land:** one triangulation for the whole world, dense at the road, coarse far away, with the corridor's edge as a fixed
  outline: no seams and no cracks. Meshes are loaded without Godot's mesh compression, which would open them again.
- **Sea:** the terrain's own triangles laid flat at sea level, with the depth and the distance from the shore as colours.
- **Vertex colours** are linear; alpha = gloss (buildings), bare rock (land), kind of shoulder (road).

## Replacing a zone

Zones are separate files with fixed borders (`zones` in the table). A zone finished by hand: give it `"hand": true` in the table;
the generator then never writes its `.glb` / `.json` again, while the neighbours can still be rebuilt. Object names decide
the material by the material's name: `rb_corridor`, `rb_terrain`, `rb_water`, `rb_solid`. Keep the `corridor` meshes, and keep the land's
border vertices at the zone's ends. A hand-made file lies in the ignored folder like the rest: keep its source elsewhere.

## The design table `data/rebuilt/CL1.json`

Nodes are about 6 m apart. `a` = metres beyond the corridor's edge, `lat` = metres right of the node line. Tables
`[[node, value ...], ...]` are eased between their points. Keys that start with `_` are comments.

| key | meaning |
|---|---|
| `zones` | name and node range |
| `sea_level`, `coast`, `coast_jitter`, `coast_before`, `coast_after`, `shore`, `cliff_tan` | height of the sea, distance of the shoreline from the road, its raggedness, the coast beyond the ends, beach (1) or cliff (0), steepness of the cliffs |
| `left_rise_a`, `left_rise` | the land inland: height above the road at these distances, by node |
| `right_rise`, `right_rise_low` | land on the sea side that stands higher than the road |
| `profile_l`, `profile_r` | level shoulder beside the corridor and the steepest cut / fill beyond it |
| `hills`, `mountains`, `islands`, `bridges` | extra landforms; bridges also cut the ravine |
| `palette`, `ground`, `shoulder` | sRGB colours; ground and rock colours by zone; what lies between asphalt and wall |
| `edges`, `rows` | rails, fences, walls; palms, lamps, benches, poles in rows |
| `hotels`, `streets`, `town`, `villas`, `landmarks`, `stacks` | buildings and landmarks |
| `scatter`, `far_woods` | plants: area, number per hectare, clumping, smallest gap, `clear` = stretches kept open for a view |
| `look`, `far_plane` | sun, sky, light, colour grade, film curve, water |

## Design of CL1

The course is a horseshoe around a bay, so the end of the track is in view from its start.

| nodes | zone | idea |
|---|---|---|
| 0-180 | headland | downhill along umbrella pines; lighthouse on its spur, the bay, the town and its tower ahead, the final cliffs across the water |
| 180-240 | bay | level at the beach, first villas and palms, the white arch "PALMERA BAY" |
| 240-560 | promenade | hotel row with changing heights and setbacks, eight side streets into a town that climbs the hill; palms, cycle path, balustrade, beach clubs, pier with a big wheel (393), tower (484), marina (514-546) |
| 560-960 | coast road | golden hills, small coves, a hillock that hides the bay before node 660, chapel on its cape (803); a palm avenue on the long straight (856-956) that aims at the dome rock |
| 960-1140 | dunes | pale sand, sand fences, turquoise lagoon behind a spit, wind turbines on the ridge |
| 1140-1620 | cliffs | red layered rock on the left, white parapet blocks, sea stacks; rock arch (1276), half gallery (1484-1514); the road ahead shows again and again across the coves |
| 1620-1740 | climb | arch bridge over a ravine (1649-1667), then up into the first trees; checkpoint gate (1741) |
| 1740-1920 | hilltop | tall pines on both sides, three clearings with a view of the bay, observatory on the last hill, a tunnel mouth closes the road |

The game ends a race at node 1739 (FINISH_BEFORE_END), so the gate at 1741 is the checkpoint and the finish; the
hilltop is the run-out.

## Known gaps

- Blockout: flat colours, simple shapes, no wind, no people, no traffic things, windows only as dark panes.
- The far versions of the plants appear at once at 330 m, a whole piece at a time.
- Off the road, particles and skid marks still follow the original terrain, not the new one (inside the walls both are the
  road's planes).
- The street lamps do not burn (CL1 is a day scene); there is no evening variant.

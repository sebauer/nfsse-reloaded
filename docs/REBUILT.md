# Rebuilt: a new world around the road

The third look of a track beside the classic one and Reimagined: a completely new world, designed for this project and made
in Blender. Only the course is the game's (nodes, widths, invisible walls); scenery, buildings, colours and light are ours,
and no texture or model of the game is drawn. State of CL1: set in
**California** along the whole track; the town and promenade (nodes 240-560) are near final quality, the other zones have their
character, plants and landmarks, but not their last polish. No people, no parked cars yet.

- Switch: `--rebuilt`, or panel tab "Reimagined", group "Rebuilt track". Default off. It excludes Reimagined.
- Only the standard variant; T and R, and tracks without a rebuilt world, keep the classic look.
- The original model stays loaded, unseen, for everything that reads it (surfaces, particles, skid marks). Physics, AI,
  collision and sound do not know about the new world.

## Build and start

```
blender --background --python tools/rebuilt/build_world.py -- --track=CL1
godot --path . -- --track=CL1 --rebuilt
```

Blender 5.3 (nothing else to install), about 80 s. The output goes to `gamedata/tracks/CL1/rebuilt/`, which git ignores: its
shape follows the game's course data. The same inputs give the same files. `--zones=promenade,cliffs` writes only these zones,
`--noblend` skips the `.blend`.

| file | contents |
|---|---|
| `<zone>.glb`, `<zone>.json` | one zone: road, land, sea and one-off buildings in pieces of about 290 m; the instanced things (`shape: [[x, y, z, yaw, width, height, r, g, b], ...]` per piece) |
| `far.glb` | the land and sea more than 450 m from the road, in tiles of 2 km |
| `props.glb` | the shape library; `<shape>__far` = the simpler version for the distance (`LOD`, `LOD_NEAR` in rebuilt_world.gd) |
| `world.json` | zones, sea level, replacements of the hittable signs, zebra crossings and mouths of the side streets (m along the course) |
| `CL1.blend` | everything, to look at: a collection per zone, one for its instances, one for the library |

`tools/rebuilt/preview.py` renders quick views from the `.blend` (its header has the command line).

Check after a build: `godot --headless --path . -s res://verify/rebuilt_world.gd -- --track=CL1`.

## How it is made

`tools/rebuilt/`: `course.py` (the road JSON, extended straight on beyond both ends), `landform.py` (one height function of
the whole land, terrain points, ground colours), `meshlib.py` and `shapes.py` (every shape, from primitives), `lettering.py` (names and
signs as meshes from three free fonts),
`flora.py` (palms, hedges, flowers), `trees.py` (oaks, chaparral, redwoods, cypresses ... and their far pictures), `kit.py` (building
kit, hotels), `california.py` (shops, motel, diner, flats, bungalows, beach houses), `roadside.py` (US signs, signals, poles, billboards,
hydrants), `fittings.py` (benches, beds, lifeguard towers, umbrellas ...), `scenery.py` (what stands where), `output.py` (Blender, GLB), `build_world.py` (the run). `src/rebuilt/rebuilt_world.gd` loads
the result; its shaders are in `src/rebuilt/shaders/`.

- **Road corridor:** from wall to wall (+ 0.35 m) exactly on the game's segment planes. Where two planes meet at different
  heights (up to 131 mm at the walls), the mesh crosses midway within the 0.9 m on each side of the node. Lines, kerbs, gravel
  and paving are drawn by the shader, flat.
- **Land:** one triangulation for the whole world, dense at the road, coarse far away, with the corridor's edge as a fixed
  outline: no seams and no cracks. Meshes are loaded without Godot's mesh compression, which would open them again.
- **Sea:** the terrain's own triangles laid flat at sea level, with the depth and the distance from the shore as colours.
- **Vertex colours** are linear; alpha = occlusion (textured materials), gloss (`rb_solid`), bare rock (land), kind of shoulder (road).

## Materials

A mesh part carries a material name; `data/rebuilt/surfaces.json` says what it is (texture set, metres per picture, relief, dirt,
joints ...), `surface.gdshader` draws them all. uv = metres on the surface, the vertex colour is the paint: the set's own mean colour
(`assets/rebuilt/sets.json`) is divided out, so the table's palette decides the colour and the photo only the detail. Weathering
(blotches, streaks down the walls) comes from the shader. Normal maps need no tangents.

| shader | for |
|---|---|
| `surface` | stucco, concrete, stone, kerb, slabs, paving, granite, asphalt, path, lawn, mulch, roof, shingle, siding, brick, wood, fabric, metal, paint, rock, bark, palm_bark, leafy |
| `flora` | leaf cards from two atlases (`rb_flora`, `rb_twigs`); colour = a factor (stored at half its value), crown normals, wind, coverage kept in the distance |
| `glass` | windows with a room worked out behind the pane, curtains; alpha 1 = lobby or shop, 0.5 = coated glass that mostly mirrors |
| `pane` | clear glass of railings and shelters |
| `corridor` | the road from wall to wall: asphalt with wear, repairs, sealed cracks, drains, lids, worn lines, gutter, flush kerb, paving, zebra crossings, the mouths of side streets |
| `terrain` | grass, scrub from afar, sand (dry, trodden, wet), rock |
| `water`, `sky` | waves, foam lines, depth colours; a photographed sky turned and stretched so that its sun stands where the light comes from |
| `far` | the far pictures of the trees |
| `solid` | plain vertex colours: glass of the landmarks, turbines, sails |

The textures in `assets/rebuilt/` are made once and committed; to make them again, put the downloads named in ASSETS.md into a folder
each: `python -I tools/rebuilt/pack_textures.py <downloads>`, `python -I tools/rebuilt/bake_flora.py <downloads>` (2 min),
`python -I tools/rebuilt/pack_trees.py <gravel_rally_tree_pack.glb>`, then `python tools/rebuilt/bake_far.py` (also after a change to the
shape of a tree: it draws the far pictures).

### Things and distance

Trees, shrubs and houses change into a simpler version of themselves (`LOD`), small things end (`REACH`). Nothing jumps: every single
plant or house dissolves pixel by pixel by its own distance, the simpler version showing in exactly the pixels the finer one leaves
out (`shaders/fade.gdshaderinc`, the principle of Reimagined's props). `rebuilt_world.gd` compiles the shaders of the library's shapes with
`FADED` and gives every shape materials of its own with its distances. The nodes' visibility ranges only save work: `_range()` makes
them wide enough never to cut into a dissolve. (Before, the two versions were switched by those ranges alone. Godot measures them from
the middle of a node's box; the boxes of the two versions differ, so there were spots where neither was drawn: a group of
trees or shrubs was gone for a frame, and the bright ground or sky behind it flashed up.)

The simple version of a tree is one upright card that turns towards the eye (`far.gdshader`) and shows the picture of the tree from that
side, one of eight (`bake_far.py`). In the sun's shadow map the same card faces the sun and throws the tree's shadow at all
distances (`CARD_SHADOW`), so the shadow does not change with the version. Small things and shrubs are left out of the car's
reflection (`NOT_MIRRORED`).

`verify/film.gd` films a drive that is the same every time, `verify/flashes.py` finds what appears, vanishes or flashes in it; with
`--truth` it compares with the same drive filmed with `--filmfull` (everything in its full version). Both headers have the command lines.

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
| `edges`, `rows`, `poles`, `bent` | rails and fences; palms, lamps, gum trees in rows; utility poles with wires; Monterey cypresses leaning inland |
| `flat` | level pieces of land beside the road |
| `front`, `streets`, `street_names`, `crossings`, `town`, `villas`, `beach_houses`, `landmarks`, `stacks` | buildings and landmarks; `front` = one list per block between two side streets, `type` = `shops`, `motel`, `diner`, `dingbat`, `apartments`, `spanish` (california.py) or `curve`, `slab`, `steps`, `deco`, `tower` (kit.py); at most 8 streets and 8 zebra crossings |
| `billboards`, `guides` | hoardings and green guide signs (invented names only) |
| `scatter`, `far_woods` | plants: area, number per hectare, clumping, smallest gap, `clear` = stretches kept open for a view |
| `look`, `far_plane` | sun, sky (`hdri` in assets/reimagined/sky, `sun_u` = where its sun is across the picture; exposure, saturation, contrast, haze, deepen), light, colour grade, film curve, water |

## Design of CL1

A drive up a coast road like California's Highway 1, from south to north. Every name on a sign, a shop or a billboard is invented, and
so is the route mark (a number over a wave). The course is a horseshoe around a bay, so the end of the track is in view from its start.

| nodes | zone | model | what makes the place recognisable, and what stands here |
|---|---|---|---|
| 0-180 | headland | Malibu | Straw-coloured hills with dark, low, wide live oaks in the folds and scrub in grey-green, olive and rust; a plain white lighthouse over an ochre bluff; a few flat modern villas; ranch fences and wooden poles with sagging wires |
| 180-560 | bay, promenade | Santa Monica, Venice | A dead flat street grid between beach and brown hills. Washingtonia palms, very tall, very thin, small dark heads, in long rows; one- and two-storey shops with parapets, painted side walls, stucco flats on posts with a star and a name, motels round their parking lot, a diner, a few hotels and one or two Spanish Colonial buildings; signals on mast arms, red kerbs, hydrants, meters. A very wide beach with a concrete path on the sand, pale blue lifeguard towers, and the wooden pier with its wheel (393) |
| 560-960 | coast road | Pacific Coast Highway | Beach houses on piles, shut towards the road (garage, door, high windows), open towards the surf; scrubby hills on the other side; poles and wires, W-beam rail, ice plant; a surfers' parking lot on the cape (796-810), a fish shack, an avenue of blue gums (862-956) |
| 960-1140 | dunes | Pismo Beach | Pale dunes with slat fences, beach grass and mats of ice plant; the lagoon; the hill with the wind turbines |
| 1140-1620 | cliffs | Big Sur | Grey-brown rock straight beside the road, steep slopes of sage and chaparral down to rocks and surf, cypresses bent inland by the wind, sea stacks; rock arch (1276), rock shed (1484-1514) |
| 1620-1740 | climb | Bixby Creek Bridge | A pale open-spandrel arch of concrete with tall slender columns over a ravine (1649-1667), a rail with openings; pines and the first redwoods; checkpoint gate (1741) |
| 1740-1920 | hilltop | Avenue of the Giants | Coast redwoods close to the road: huge fluted red-brown trunks, bare for the first fifteen metres, ferns below; three clearings with a view of the bay, observatory on the last hill |

The game ends a race at node 1739 (FINISH_BEFORE_END), so the gate at 1741 is the checkpoint and the finish; the
hilltop is the run-out.

## Known gaps

- No people, no parked cars.
- At the sides of a 32:9 picture things are drawn much larger than in its middle; the far pictures of the redwoods look soft there.
- The houses of the grid behind the front row are twelve types in different colours.
- Off the road, particles and skid marks still follow the original terrain, not the new one (inside the walls both are the
  road's planes).
- The street lamps do not burn (CL1 is a day scene); there is no evening variant.

# Reimagined: a new world around the road

> **Naming: before 2026-12-28 "Reimagined" meant another look**, the one that follows the original and is called Remastered today
> ([REMASTERED.md](REMASTERED.md)); this one was called "Rebuilt". Older notes, commits, branches and screenshots use the old names.
> `--rebuilt` is still accepted as an alias of `--reimagined`.

The third look of a track beside the classic one and Remastered: a completely new world, designed for this project and made
in Blender. Only the course is the game's (nodes, widths, invisible walls); scenery, buildings, colours and light are ours,
and no texture or model of the game is drawn. State of CL1: set in
**California** along the whole track; the town and promenade (nodes 240-560) are near final quality, the other zones have their
character, plants and landmarks, but not their last polish. Two test spots are built for realism at close range ("Close range" below): the hill at the
start (nodes -16 ... 84) and the row of shops at 344-350 with its neighbours and the promenade. No people, no parked cars yet.

- Switch: `--reimagined`, or panel tab "Track look", group "Reimagined track". Default off. It excludes Remastered.
- Only the standard variant; T and R, and tracks without a reimagined world, keep the classic look.
- The original model stays loaded, unseen, for everything that reads it (surfaces, particles, skid marks). Physics, AI,
  collision and sound do not know about the new world.

## Build and start

```
blender --background --python tools/reimagined/build_world.py -- --track=CL1
godot --path . -- --track=CL1 --reimagined
```

Blender 5.3 (nothing else to install), about 2 min. The output goes to `gamedata/tracks/CL1/reimagined/`, which git ignores: its
shape follows the game's course data. The same inputs give the same files. `--zones=promenade,cliffs` writes only these zones,
`--noblend` skips the `.blend`.

| file | contents |
|---|---|
| `<zone>.glb`, `<zone>.json` | one zone: road, land, sea and one-off buildings in pieces of about 290 m; the instanced things (`shape: [[x, y, z, yaw, width, height, r, g, b], ...]` per piece) |
| `far.glb` | the land and sea more than 450 m from the road, in tiles of 2 km |
| `props.glb` | the shape library; `<shape>__mid`, `__far` = the simpler versions for the distance, `__sun` = what throws a far tree's shadow (`FINE`, `LOD`, `LOD_NEAR` in reimagined_world.gd) |
| `world.json` | zones, sea level, replacements of the hittable signs, zebra crossings and mouths of the side streets (m along the course) |
| `CL1.blend` | everything, to look at: a collection per zone, one for its instances, one for the library |

`tools/reimagined/preview.py` renders quick views from the `.blend` (its header has the command line).

Check after a build: `godot --headless --path . -s res://verify/reimagined_world.gd -- --track=CL1`.

## How it is made

`tools/reimagined/`: `course.py` (the road JSON, extended straight on beyond both ends), `landform.py` (one height function of
the whole land, terrain points, ground colours), `meshlib.py` and `shapes.py` (every shape, from primitives), `lettering.py` (names and
signs as meshes from three free fonts),
`sprigs.py` (oaks, chaparral, fan palms, figs, hedges, beds, dry grass, lawn), `flora.py` (date palm, small bushes), `trees.py` (redwoods, cypresses ... and the far pictures), `things.py` (scanned stones and technical things), `storefront.py` (shops at close range), `banner.py` (the cloth banner), `kit.py` (building
kit, hotels), `california.py` (shops, motel, diner, flats, bungalows, beach houses), `roadside.py` (US signs, signals, poles, billboards,
hydrants), `fittings.py` (benches, beds, lifeguard towers, umbrellas ...), `scenery.py` (what stands where), `output.py` (Blender, GLB), `build_world.py` (the run). `src/reimagined/reimagined_world.gd` loads
the result; its shaders are in `src/reimagined/shaders/`.

- **Road corridor:** from wall to wall (+ 0.35 m) exactly on the game's segment planes. Where two planes meet at different
  heights (up to 131 mm at the walls), the mesh crosses midway within the 0.9 m on each side of the node. Lines, kerbs, gravel
  and paving are drawn by the shader, flat.
- **Land:** one triangulation for the whole world, dense at the road, coarse far away, with the corridor's edge as a fixed
  outline: no seams and no cracks. Meshes are loaded without Godot's mesh compression, which would open them again.
- **Sea:** the terrain's own triangles laid flat at sea level, with the depth and the distance from the shore as colours.
- **Vertex colours** are linear; alpha = occlusion (textured materials, plants), gloss (`rb_solid`), bare rock (land), kind of shoulder (road), how far inside a room (`rb_print`).
- **Land, uv:** how much is sand, how wet; uv2: how closed the dry grass is, how deep in the shade of shrubs (`build_world.under`).

## Materials

A mesh part carries a material name; `data/reimagined/surfaces.json` says what it is (texture set, metres per picture, relief, dirt,
joints ...), `surface.gdshader` draws them all. uv = metres on the surface, the vertex colour is the paint: the set's own mean colour
(`assets/reimagined/sets.json`) is divided out, so the table's palette decides the colour and the photo only the detail. Weathering
(blotches, streaks down the walls, the stains of a photographed concrete, brown where the mesh's occlusion says a wall is shut in) comes from the shader; `dirt` in the table is its strength. Normal maps need no tangents.

| shader | for |
|---|---|
| `surface` | stucco, concrete, stone, kerb, slabs, paving, granite, asphalt, path, lawn, mulch, roof, shingle, siding, brick, tile, wood, fabric, metal, paint, rock, bark, redbark, palm_bark, leafy |
| `sprig` | cards with pieces of photoscanned plants (`rb_sprig`): sharp near, from about 25 m on its half-covered points become a fine dither that FSR 2 evens out, so gaps stay gaps; a card seen from its edge thins out |
| `thing` | scanned stones and technical things, each with its own pictures (`rb_thing_<set>`) |
| `cloth` | the banner; COLOR.a = how freely a point moves in the wind (level only, so nothing ever hangs lower than the mesh) |
| `print`, `shopglass` | murals, posters and the goods in real rooms; the glass before them |
| `flora` | leaf cards from two atlases (`rb_flora`, `rb_twigs`); colour = a factor (stored at half its value), crown normals, wind, coverage kept in the distance |
| `glass` | windows with a room worked out behind the pane, curtains; alpha 1 = lobby or shop, 0.5 = coated glass that mostly mirrors. What windows mirror is made up (`street.gdshaderinc`: pavement, a dark band of palms and sea wall, sky): no reflection probe stands in the streets |
| `pane` | clear glass of railings and shelters |
| `corridor` | the road from wall to wall: asphalt with wear, repairs, sealed cracks, drains, lids, worn lines, gutter, flush kerb, paving, zebra crossings, the mouths of side streets |
| `terrain` | dry grass from above over stony soil, litter and shade below shrubs, scrub from afar, sand (dry, trodden, wet), rock |
| `water`, `sky` | waves, foam lines, depth colours; a photographed sky turned and stretched so that its sun stands where the light comes from |
| `far`, `sunshade` | the far pictures of the trees, lit by what the pictures know of the crown; the cards that throw their shadows |
| `solid` | plain vertex colours: glass of the landmarks, turbines, sails |

The textures in `assets/reimagined/` are made once and committed; to make them again, put the downloads named in ASSETS.md into a folder
each: `python -I tools/reimagined/pack_textures.py <downloads>`, `python -I tools/reimagined/bake_flora.py <downloads>` (2 min),
`python -I tools/reimagined/pack_trees.py <gravel_rally_tree_pack.glb>`,
`blender --background --python tools/reimagined/bake_sprigs.py -- <downloads> <folder for raw pictures>` (2 min) and `python -I tools/reimagined/pack_sprigs.py <that folder>`,
`blender --background --python tools/reimagined/pack_things.py -- <downloads>`, `python tools/reimagined/make_prints.py`, then `python tools/reimagined/bake_far.py` (also after a
change to the shape of a tree: it draws the far pictures), a build, and `python tools/reimagined/fit_far.py` (2 min; its header has the command line).

### Things and distance

Trees, shrubs and houses change into a simpler version of themselves (`LOD`), small things end (`REACH`). Nothing jumps: every single
plant or house dissolves pixel by pixel by its own distance, the simpler version showing in exactly the pixels the finer one leaves
out (`shaders/fade.gdshaderinc`, the principle of Remastered's props). `reimagined_world.gd` compiles the shaders of the library's shapes with
`FADED` and gives every shape materials of its own with its distances. The nodes' visibility ranges only save work: `_range()` makes
them wide enough never to cut into a dissolve. (Before, the two versions were switched by those ranges alone. Godot measures them from
the middle of a node's box; the boxes of the two versions differ, so there were spots where neither was drawn: a group of
trees or shrubs was gone for a frame, and the bright ground or sky behind it flashed up.)

**Plants have three versions.** Full; `__mid`: the same cards, each flat (2 instead of 8 triangles), from `FINE` on, for the plants made of sprigs; `__far`: from `LOD` on one upright card
that turns towards the eye (`far.gdshader`) with the picture of the tree from that side, one of eight (`bake_far.py`). The middle version differs by at most 3 % in brightness;
it carries the plant so far out that the change to the picture happens at a few dozen pixels.

**The far picture is lit like the tree.** A flat picture under a shadow map cannot be: its own shadow card crossed it and turned half the crown, or all of it, black. Now:

- Beside the colour the picture holds each point's normal, its depth towards the eye and how shut in it is (`far_geo.webp`). The shader walks from every point towards the sun through a crown that
  is as thick behind the card as the depth says in front of it (`light_through`): one side light, the other dark, dark hollows, the same with any sun.
- From the shadow map it only takes what *other* things throw on it: it asks a little towards the sun, just out of the crown and past its own shadow card (`LIGHT_VERTEX`). What stands within about a crown's
  radius is missed: in the redwood grove a far trunk that a close neighbour should darken can be lit, or lit down to a straight edge.
- The numbers that make it match (`far_fit.json`: sky light, sunlight, light from behind, density, cover, red, blue per tree) are found by trying: `tools/reimagined/fit_far.py` runs the check below again and again.
- Half-covered points become a fine dither instead of closing: gaps between the leaves stay gaps.

**Shadows on the ground** up to `LOD` come from the middle version (a quarter of the full one's triangles, with the same outline), beyond it from a card square to the sun with the picture of the tree as
the sun sees it (`sunshade.gdshader`, `far_sun.webp`, drawn for a sun `trees.SUN_ELEV` high), up to `SHADE`. The two dissolve into each other by the plant's distance as the plants do (`shade` in fade.gdshaderinc; the shadow
map has no eye of its own, so reimagined_world.gd hands it over as the global `rb_eye`). Small things and shrubs are left out of the car's reflection (`NOT_MIRRORED`).

`verify/reimagined_parity.gd` draws every plant in its versions at its change distance, with the sun from four sides, and compares brightness, colour, cover, contrast and the shadow on the ground. Run it after any change to
a plant, its shaders or the light, then `fit_far.py` if it fails. Far version against the full one, all 25 plants (mean over the directions): brightness within 3 % (`palm_fan_0` 4.6 %), colour within 3.5 %, cover within 3 %,
shadow on the ground within 20 % (the oaks 3 %); from a single side of the sun up to 8 % in brightness and colour (the check allows 8 % there for brightness, 5 % for the means). The far fan palms are flatter
(contrast 0.31 to 0.43 instead of 0.45 to 0.53); contrast and shadow are printed, not judged.

`verify/film.gd` films a drive that is the same every time, `verify/flashes.py` finds what appears, vanishes or flashes in it; with
`--truth` it compares with the same drive filmed with `--filmfull` (everything in its full version). Both headers have the command lines.

## Close range: what makes it look real

The first version looked like a cartoon although its colours were not too strong. What was wrong, in the order of its weight, and what replaced it:

1. **Leaves too large.** A leaf card used to show about ten leaves a hand wide. A sprig now is a picture of a real piece of a photoscanned shrub with hundreds of leaves of
   2 to 5 cm (`bake_sprigs.py`, Blender: colour x occlusion between the leaves, normals). `sprigs.Crown` collects the cards of a plant and shades them as a whole:
   `shut_in` marches from every corner through the density of the others and stores how much of the sky they hide. Hence dark insides, light rims.
2. **Too even a light.** The sun : sky ratio on level ground was 1.8 : 1, now about 4 : 1 (`look.light`: ambient 0.46, sun 2.95), as on a clear day; SDFGI does the rest (below).
3. **Bare, smooth ground.** `fine` in the table divides the ground into metres and gives it hummocks, cattle terraces and rills (`Land.relief`). `Land.cover` says where dry grass is
   closed: the shader mixes grass seen from above with stony soil by it, tufts and stones grow by it (`scatter`: `cover`, `bare`), and `build_world.under` darkens the ground under every shrub.
4. **Clean edges and surfaces.** `storefront.wall` divides a wall into small fields whose corners carry the dirt (foot, below copings, corners of openings). Shops have real rooms with goods,
   letters with returns on a raceway, an awning that sags between its ribs, folded sheet on the parapet, downpipes, cables, air conditioners.
   Paint is muted: hardly any albedo above 0.2 in one channel alone.

For another stretch: a `fine` entry for its nodes, `scatter` rows as at the start (straw every 0.4 m up to 16 m from the wall, `meadow` beyond, shrubs, stones), `"fine": true` on a house of
`front` (`shops` of one storey: storefront.shops; any other type: `storefront.fittings` on top of it). The sprigs, the light, the dirt and the shoulder apply to the whole track already.

**The banner at the finish** is what street racers would hang up themselves: a cloth of sewn lengths, painted with a wide brush, on a rope through eyelets that is tied to what stands
there, two redwoods of the forest's edge. `Scenery.finish_banner` plants these two and three neighbours (`landmarks.finish_banner`) before the scatter, which leaves them room; `banner.girth` takes the outline of the
trunk at the rope's height from the tree's own mesh. The cloth with its ropes replaces the game's banner (prop 814) at its place and can be knocked down like it (road.knocked); the game's two
palms beside it (815, 816) are plain delineators here. The lowest cloth is at least 5.9 m over the road (`banner.CLEAR`, asserted). There is no banner at the start, as in the original.

**Before placing anything:** why would it stand here in the real world, and who would have hung or built it?

**SDFGI** (docs/LIGHTING.md 1.11.10): `solid_nodes()` lets land, road, houses and redwoods into its voxels, not the far land, the sea and the small things. Trunks and crowns are so dark that hardly
anything came back from them; as the tracks' terrain does, all of them give a weak light back there (`gi_rest`), crowns six times as much, because light comes through them. Without it the
redwood grove is black. The sky shader has `gi_tint` and `gi_low` like the others.

**The road's sheen** is the one of every road (docs/LIGHTING.md 1.11.8): broad and rough, from the sky, the sun and the lamps, no mirror images. Only the asphalt has it, not kerb, paving, gravel or sand;
its grain is the texture's own roughness map. The panel's "Road surface" knobs work on it, the headlights too. The sun and the shadows on the road are as before.

**Cost** (5120 x 1440, FSR 2, 150 km/h, `--perf=base`, GPU ms of the main viewport, 2026-12-27; what is left without a part, so the parts overlap):

| | start hill (from 12) | town (from 335) |
|---|---|---|
| everything | 9.2 (100 FPS) | 7.6 (116 FPS) |
| oaks and chaparral | 1.4 | 0.0 |
| dry grass and lawn | 0.4 | 0.1 |
| palms, beds, hedges, street trees, stones | 0.1 | 0.4 |
| sun shadows | 2.4 | 1.8 |
| SDFGI | 0.7 | 1.0 |
| SSAO | 0.2 | 0.2 |

The three versions of the plants (2026-12-28) against the state before, measured in pairs (one pair per place, so differences below about 0.3 ms mean nothing):

| from node | GPU ms before / after | FPS | sun shadows | triangles |
|---|---|---|---|---|
| 12, start hill | 9.5 / 9.8 | 94 / 94 | 2.5 / 2.6 | 10.2 / 8.5 million |
| 335, town | 7.8 / 7.9 | 108 / 108 | 1.9 / 1.6 | 5.1 / 5.8 million |
| 1745, redwood grove | 10.4 / 11.3 | 90 / 80 | 3.9 / 4.4 | 1.3 / 2.9 million |

The grove pays for full redwoods up to 170 m instead of 80 (`LOD`); they have no middle version yet.

With main merged (new car model, haze, shadows) and the road's sheen, against 47326c7, one pair per place: start hill 10.0 / 10.2 GPU ms (90 / 90 FPS), town 8.0 / 8.3 (108 / 106), grove 11.3 / 11.6 (80 / 80).

## Replacing a zone

Zones are separate files with fixed borders (`zones` in the table). A zone finished by hand: give it `"hand": true` in the table;
the generator then never writes its `.glb` / `.json` again, while the neighbours can still be rebuilt. Object names decide
the material by the material's name: `rb_corridor`, `rb_terrain`, `rb_water`, `rb_solid`. Keep the `corridor` meshes, and keep the land's
border vertices at the zone's ends. A hand-made file lies in the ignored folder like the rest: keep its source elsewhere.

## The design table `data/reimagined/CL1.json`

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
| `fine` | stretches with a finely divided, uneven ground: nodes, `a` = up to how far from the wall, `step` = m between two points at the wall |
| `front`, `streets`, `street_names`, `crossings`, `town`, `villas`, `beach_houses`, `landmarks`, `stacks` | buildings and landmarks; `front` = one list per block between two side streets, `fine` = built for close range, `type` = `shops`, `motel`, `diner`, `dingbat`, `apartments`, `spanish` (california.py) or `curve`, `slab`, `steps`, `deco`, `tower` (kit.py); at most 8 streets and 8 zebra crossings |
| `billboards`, `guides` | hoardings and green guide signs (invented names only) |
| `scatter`, `far_woods` | plants: area, number per hectare, clumping, smallest gap, `clear` = stretches kept open for a view, `cover` / `bare` = where the dry grass is closed / open, `seed` = the number its places are drawn from (a new row in between needs one, or the rows after it move) |
| `look`, `far_plane` | sun, sky (`hdri` in assets/remastered/sky, `sun_u` = where its sun is across the picture; exposure, saturation, contrast, haze, deepen), light, colour grade, film curve, water |

## Design of CL1

A drive up a coast road like California's Highway 1, from south to north. Every name on a sign, a shop or a billboard is invented, and
so is the route mark (a number over a wave). The course is a horseshoe around a bay, so the end of the track is in view from its start.

| nodes | zone | model | what makes the place recognisable, and what stands here |
|---|---|---|---|
| 0-180 | headland | Malibu | Straw-coloured hills with dark, low, wide live oaks in the folds and scrub in grey-green, olive and rust; a few flat modern villas; ranch fences and wooden poles with sagging wires |
| 180-560 | bay, promenade | Santa Monica, Venice | A dead flat street grid between beach and brown hills. Washingtonia palms, very tall, very thin, small dark heads, in long rows; one- and two-storey shops with parapets, painted side walls, stucco flats on posts with a star and a name, motels round their parking lot, a diner, a few hotels and one or two Spanish Colonial buildings; signals on mast arms, red kerbs, hydrants, meters. A very wide beach with a concrete path on the sand, pale blue lifeguard towers, and the wooden pier with its wheel (393) |
| 560-960 | coast road | Pacific Coast Highway | Beach houses on piles, shut towards the road (garage, door, high windows), open towards the surf; scrubby hills on the other side; poles and wires, W-beam rail, ice plant; a surfers' parking lot on the cape (796-810), a fish shack, an avenue of blue gums (862-956) |
| 960-1140 | dunes | Pismo Beach | Pale dunes with slat fences, beach grass and mats of ice plant; the lagoon; the hill with the wind turbines |
| 1140-1620 | cliffs | Big Sur | Grey-brown rock straight beside the road, steep slopes of sage and chaparral down to rocks and surf, cypresses bent inland by the wind, sea stacks; rock arch (1276), rock shed (1484-1514) |
| 1620-1740 | climb | Bixby Creek Bridge | A pale open-spandrel arch of concrete with tall slender columns over a ravine (1649-1667), a rail with openings; pines and the first redwoods; the CHECKPOINT banner between two trees (1741) |
| 1740-1920 | hilltop | Avenue of the Giants | Coast redwoods close to the road: huge fluted red-brown trunks, bare for the first fifteen metres, ferns below; three clearings with a view of the bay, observatory on the last hill |

The game ends a race at node 1739 (FINISH_BEFORE_END), so the banner at 1741 is the checkpoint and the finish; the
hilltop is the run-out.

## Known gaps

- No people, no parked cars.
- At the sides of a 32:9 picture things are drawn much larger than in its middle; the far pictures of the redwoods look soft there.
- Sycamores, pepper trees, blue gums, pines and cypresses still have the large leaves of the first version, the date palm its painted fronds.
- Close range exists at the two spots only; the other shops, motels and houses have the dirt but neither rooms nor fittings.
- Nothing grows between the wall and the asphalt (the corridor stays free): the shoulder is a flat picture.
- The houses of the grid behind the front row are twelve types in different colours.
- Off the road, particles and skid marks still follow the original terrain, not the new one (inside the walls both are the
  road's planes).
- The street lamps do not burn (CL1 is a day scene); there is no evening variant.

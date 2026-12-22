# Reimagined: TODO

The open points of the Reimagined tracks (optional rebuilt track world, `--reimagined`). Method and
rules: [docs/REIMAGINED.md](docs/REIMAGINED.md) (the playbook). General Reloaded items stay in TODO.md.

## General

- [x] Rename "modern" → "reimagined" everywhere: `--reimagined` (`--modern` kept as a deprecated alias), panel entry,
  `reimagined_*.gd`, `data/reimagined/` tables, `assets/reimagined/`, verify scripts, docs/GRAPHICS.md section, README
  bullet (decided 2026-12-18, done 2026-12-21).
- [ ] Car paint: the owner re-tunes coat, sky in coat, coat limit and flakes in game after the merge with main (his
  earlier main tuning was discarded because it compensated the double reflections).
- [ ] Dark cars mirror sunlit scenery from the probe (olive-gold deck of the Diablo at CL1 seg 1300): needs a limit
  that knows what the probe shows, or less coat overall.
- [ ] Quality presets for weaker GPUs (grass density, plant detail distance, landscape, impostors) and a measured
  2560×1440 ≥ 100 FPS check on a mid-range card.
- [ ] Load time: cache built rails/props (CL1 ~2.5–3.6 s with the look vs 1.0 s without).
- [ ] Variants T/M/R: own skies/light (evening, rally) instead of the day HDRI.
- [ ] Horizon silhouette from the game's horizon picture: the colour heuristic misreads AL1's blue mountains (too low)
  and CL2/CL3's yellow evening skies (taken for land); verify and fix per track before relying on it.
- [ ] Cockpit view and rear-view mirror with the look on: not checked yet.
- [ ] Exit noise: "RIDs of type Texture were leaked"; headless `--quit-after` hangs at exit with the look on.

## CL1 (Coastal 1)

### Departures from classic (to be decided by the owner; record decisions here with date)
- [ ] Hills and lawns gold instead of the original's green (postcard grade, `unify`, golden grass tint).
- [ ] Shoulders: dark dry dirt with stones and tyre tracks instead of the original's grey cobbled shoulder.
- [ ] Invented distant landscape with hills and two towns (the original horizon is sea all round).
- [ ] Forest instead of painted tree walls (decided implicitly 2026-12-17 by the owner's request).
- [ ] Dry yellowed/reddish plants (~10 %).
- [ ] Sky: cumulus HDRI graded towards the classic ultramarine (closer to classic than before; keep).
- [ ] Delineator posts along the road (new; not in the original).

### Open points

- [ ] Hotel facades and billboards: low-res game sprites on boxes, the weakest element now; clean 3D blocks with
      facades/window materials, billboards with the original artwork upscaled on a real board.
- [ ] Palm shape: our generated palm next to scanned trees; try e-on's PlantCatalog palms (Sketchfab, CC BY 4.0:
      Canary Island date palm, California/Mexican fan palm), reduced and with octahedral impostors.
- [ ] Delineator posts react to cars (owner, 2026-12-18): today they are visual only and cars drive through them.
      Wanted: real physics, not just a knock-over animation: a hit post becomes a rigid body (flies, tumbles,
      bounces, slides, comes to rest), impulse from the car's speed and contact point; flexible plastic posts may
      bend back on a light touch. Constraints: the car's own physics must stay unaffected (EXE-faithful; no or only
      a tiny, deliberate effect on the car), cheap (MultiMesh until hit, only hit posts become bodies, a cap on active
      bodies, they settle/sleep and can reset with the lap or after a time), opponents and traffic can hit them too,
      a sound on impact. Check run_all.sh stays identical.
- [ ] 3D grass blades do not follow the grass the shoulder shader grows into the shoulder.
- [ ] Promenade lawns turned gold by `unify` (green in the original): decide; exclude per material if green.
- [ ] Beach sand strip `8/B000` climbs to 37 m near the start (segments 0–14): check.
- [ ] Rock: seams between the stochastic offset areas show slightly up close; judge in game.
- [ ] Dry plant share: the dry reddish umbrella tree at seg 70 may be too strong (`vary.w`, `plant_colour`).
- [ ] In-game checks by the owner: speed sensation with the delineator posts, flicker of the crowns (pch near crown
      blend), fence dither, knock-over of 3D lamps/signs/plants, model↔impostor dissolve while driving.
- [ ] Invented landscape and towns (the original horizon is sea only): keep or tone down (owner's call).

## Next tracks

Each new track gets its own section here, filled by the Phase 0 survey of the playbook (textures, props, walls,
water, horizon, variants, reference look).

### AL1 (Alpine 1) — candidate
- [ ] Phase 0 survey; reference look; first art-direction review on classic.

### CY1 (City 1) — candidate
- [ ] Phase 0 survey; reference look; first art-direction review on classic.

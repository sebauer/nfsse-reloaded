# Contributing

Contributions are welcome. By submitting a contribution (pull request, patch, issue attachment) you agree that:

- it is licensed under the project's licences: code under the PolyForm Noncommercial License 1.0.0
  ([LICENSE](LICENSE)), own non-code assets (art, models, sounds) under CC BY-NC-SA 4.0
  ([LICENSE-assets](LICENSE-assets));
- The author may relicense your contribution, also under other terms (for example a different licence for
  the whole project);
- you have the right to submit it (your own work, or compatible with the above).

Rules:

- No EA game data in pull requests: no PBS, TRI, FAM, CFM, BNK, FSH or other game files, and nothing exported
  from them (car JSON, track JSON, glb, PNG or WAV made from game data). `gamedata/cars/` and `gamedata/tracks/` stay ignored.
- Before opening a pull request, run the standard regression and make sure it ends with `ALL PASS`:

      sh verify/run_all.sh

  If your change is meant to move the reference values, say so in the pull request and update the expected
  values in the scripts and in `verify/README.md`.
- Changes to the reverse-engineering docs or the Python tools belong in
  [nfsse-toolkit](https://github.com/sebauer/nfsse-toolkit) (the `toolkit/` submodule).

## Project layout

| folder | contents |
|---|---|
| `src/` | the game: `main.tscn`, `main.gd`, `paths.gd` (where the data lies) and the scripts by topic (`car/`, `ai/`, `traffic/`, `race/`, `track/`, `remastered/`, `reimagined/`, `audio/`, `fx/`, `ui/`, `debug/`) |
| `data/` | our own tables: `lights/`, `materials/`, `remastered/`, `reimagined/` |
| `assets/` | fonts, effect shaders and textures, the cockpit side art (`cockpit_sides/`, own drawings: never add game pixels), the models and textures of Remastered and Reimagined |
| `gamedata/` | everything exported from your game disc: `cars/`, `tracks/`, `analysis/`, `build_manifest.json` (ignored by git); `cars/reloaded/`: the optional new car models (not from the disc) |
| `tools/`, `verify/`, `docs/` | editors and bake scripts, checks, documentation |
| `toolkit/` | submodule nfsse-toolkit: exporters and file format docs |

### Existing clones

A clone from before this layout: move the exports into `gamedata/` and import again. Delete the track textures
Godot extracted and its import cache first (both are made again; importing the moved textures can lose their mipmaps).
In a POSIX shell (Windows: Git Bash):

```
mkdir gamedata && mv cars tracks build_manifest.json gamedata/
for f in $(grep -l generator_parameters gamedata/tracks/*/*.png.import); do rm "$f" "${f%.import}"; done
rm -r .godot
godot --headless --path . --import
```

A clone from before 2026-12-28, when the looks were renamed (Reimagined -> Remastered, then Rebuilt -> Reimagined): pull, then

```
mv gamedata/tracks/CL1/rebuilt gamedata/tracks/CL1/reimagined      # only if you have built that world
godot --headless --path . --import
```

**A branch from before that day** merges the two renames one after the other, never both at once: `data/reimagined/CL1.json` and `docs/REIMAGINED.md` exist
before and after with different content, and a single merge puts the branch's changes for one look into the other's file.

```
git merge 62bde10        # Reimagined -> Remastered; Git reports the branch's new files that belong into remastered/
git merge main           # Rebuilt -> Reimagined, and the rest
```

Then look for names the branch has added itself (`git grep -i reimagined`), and do the two steps above.

Assets keep their `.import` files: one that you move by hand needs its new path in `source_file`, `path` and `dest_files` (the number in the name is the
md5 of the `res://` path) and keeps its `uid` and `[params]`. The folder `reimagined_cache` in Godot's user data is no longer used and can be deleted.

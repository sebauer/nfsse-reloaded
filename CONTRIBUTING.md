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
| `src/` | the game: `main.tscn`, `main.gd`, `paths.gd` (where the data lies) and the scripts by topic (`car/`, `ai/`, `race/`, `track/`, `reimagined/`, `audio/`, `fx/`, `ui/`, `debug/`) |
| `data/` | our own tables: `lights/`, `materials/`, `reimagined/` |
| `assets/` | fonts, effect shaders and textures, the models and textures of Reimagined |
| `native/` | native extensions: `engine_sim/` (the live engine sound); hidden from Godot by `.gdignore`, builds in `bin/` (ignored by git) |
| `gamedata/` | everything exported from your game disc: `cars/`, `tracks/`, `analysis/`, `build_manifest.json` (ignored by git); `cars/reloaded/`: the optional new car models (not from the disc) |
| `tools/`, `verify/`, `docs/` | editors and bake scripts, checks, documentation |
| `toolkit/` | submodule nfsse-toolkit: exporters and file format docs |

### Building the live engine sound

Optional; without it the game plays the original engine samples. Windows x86_64 only so far. The compiler comes from a
Python package, nothing is installed system-wide:

```
python -m venv .venv
.venv/Scripts/python -m pip install ziglang
GODOT=<Godot 4.7 binary> .venv/Scripts/python native/engine_sim/build.py
```

Close the game before building again (it locks the DLL). Design and knobs: [docs/SOUND.md](docs/SOUND.md) "Live engine".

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

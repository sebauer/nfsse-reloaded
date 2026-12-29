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
| `src/` | the game: `main.tscn`, `main.gd`, `paths.gd` (where the data lies) and the scripts by topic (`car/`, `ai/`, `traffic/`, `race/`, `track/`, `remastered/`, `reimagined/`, `audio/`, `fx/`, `ui/`, `debug/`, `input/`) |
| `data/` | our own tables: `lights/`, `materials/`, `remastered/`, `reimagined/` |
| `assets/` | fonts, effect shaders and textures, the cockpit side art (`cockpit_sides/`, own drawings: never add game pixels), the models and textures of Remastered and Reimagined |
| `gamedata/` | everything exported from your game disc: `cars/`, `tracks/`, `analysis/`, `build_manifest.json` (ignored by git); `cars/reloaded/`: the optional new car models (not from the disc) |
| `tools/`, `verify/`, `docs/` | editors and bake scripts, checks, documentation |
| `toolkit/` | submodule nfsse-toolkit: exporters and file format docs |

### Keys and gamepad

Every key, pad button and pad axis the game reacts to is an action in `project.godot`'s `[input]` section (edit it in
Godot's Project Settings > Input Map, or by hand in the format Godot writes); no script registers actions or compares
key codes itself (the inspection camera's fly keys in `src/debug/inspect_cam.gd` are the one exception). Driving
input (held keys, the stick, the triggers, the shift keys) goes through `src/input/player_input.gd` (`PlayerInput`),
which main.gd asks once per frame and once per car tick (the shift keys reach the car as one event per tick: the game's
rule from the key level is `src/input/shift_keys.gd`, `ShiftKeys`; a check that feeds key levels uses it too). The
stick and the triggers have their own actions (`steer_left_pad`, `steer_right_pad`, `throttle_pad`, `brake_pad`), read
raw (`Input.get_action_raw_strength`), so the deadzone of those actions does not change the values. Pad events are bound to every device in `project.godot`
(the definition of each button / axis); `PlayerInput.bind_pad` rebinds them at runtime to the one gamepad, the first
connected one, so any other pad does nothing. One-off presses (reset,
view, pause, panels, HUD keys ...) are handled in `_unhandled_input` of the node they belong to, by action. The key
list of the debug overlay (`F3`) is built from the InputMap (`main.gd` `KEY_HELP`): a new action that the player
should know about gets a row there. A check script that presses a one-off key sends an event
(`Input.parse_input_event` with an `InputEventAction`); `Input.action_press` only works for held inputs.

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

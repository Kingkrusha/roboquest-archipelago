# roboquest-archipelago

Adds [Roboquest](https://store.steampowered.com/app/692890/Roboquest/) to the
[Archipelago](https://archipelago.gg) multiworld randomizer.

The project has two parts:

- **`apworld/`**: the Archipelago world, which tells the generator what Roboquest's items, checks and logic are.
- **`mod/`**: the in-game mod. A UE4SS mod (C++ with APCpp for the server connection, Lua for the game
  hooks) that connects Roboquest to the Archipelago server, sends checks, hands out received items and
  keeps randomizer progress in a separate save. Technical details: [`mod/README.md`](mod/README.md).

Design notes live in [`docs/`](docs/world_plan.md).

## Goal

Beat the final boss while holding the required number of Power Crystals (all 6 by default; the
"Required Power Crystals" option lowers it), or, with the Classes goal, with a number of different
classes, or both. "Required Difficulty" sets the lowest difficulty a win counts on. Grappling Hook,
Jetpack, Power Crystals, stage keys and quest items are progression; basecamp upgrades, classes and
gadgets are useful; filler is Wrenches, Power Cells, random items, data logs and (if turned on) cards.

## How to play

### What you need

- Roboquest on Windows (Steam or GOG).
- [Archipelago](https://github.com/ArchipelagoMW/Archipelago/releases) 0.6.7 or newer.
- `roboquest.apworld` (the world) and `RoboquestAP-<version>.zip` (the mod, which includes UE4SS). Until
  there are releases, the zip comes from the artifacts of the "UE4SS mod DLL and package (Windows)" CI run.

### 1. Install the apworld

1. Build `roboquest.apworld` (or take it from a release):

   ```sh
   cd apworld
   zip -r roboquest.apworld roboquest -x '*/__pycache__/*'
   ```

   On Windows, zip the `roboquest` folder and rename the `.zip` to `.apworld`.
2. Double-click `roboquest.apworld` and the Archipelago Launcher installs it, or copy it into the
   `custom_worlds` folder of your Archipelago install yourself.

### 2. Make your YAML and generate

1. In the Archipelago Launcher, click **Generate Template Options**. It writes `Roboquest.yaml` into the
   `Players/Templates` folder.
2. Copy it into `Players`, set `name` (your slot name) and change any options. The main ones:
   - `goal`: crystals, classes or both; `required_power_crystals`, `required_classes`, `required_difficulty`.
   - `starting_class`: random, or a class (never Superbot).
   - `skip_tutorial` (on by default).
   - `data_logs` (on), `weapon_cards` and `enemy_cards` (off): each makes those items and checks.
   - `death_link`.
3. Generate (Launcher: **Generate**), then host the seed on [archipelago.gg](https://archipelago.gg/uploads)
   or with **Host** in the Launcher.

### 3. Install the mod

1. Find the game's `Win64` folder. On Steam: right-click Roboquest, **Manage**, **Browse local files**, then
   open `RoboQuest\Binaries\Win64` (usually
   `C:\Program Files (x86)\Steam\steamapps\common\RoboQuest\RoboQuest\Binaries\Win64`).
2. Unzip `RoboquestAP-<version>.zip` into that folder, so `dwmapi.dll` and the `ue4ss` folder sit next to
   `RoboQuest-Win64-Shipping.exe`. UE4SS and the mod come from the same build; don't mix versions.
3. Recommended while the save swap is new: turn off Steam Cloud for Roboquest (right-click Roboquest,
   **Properties**, **General**, uncheck **Keep game saves in the Steam Cloud**) and keep a copy of
   `%LOCALAPPDATA%\RoboQuest\Saved\SaveGames`.

### 4. Play

1. Start the room (or make sure it is running), then start Roboquest.
2. On the title screen the connection screen opens. Type the room's address (for example
   `archipelago.gg:38281`), your slot name and the password if the room has one, then press **Connect** or
   Enter. The mod remembers them and connects by itself next time.
3. Press **F7** at any time to open the connection screen again (to change the slot or see whether you are
   connected). Messages from the multiworld show in the corner of the screen.
4. Play as normal: checks are sent when you find them, received items arrive at once (run items such as
   Wrenches and Power Cells received at the basecamp wait for the next run).

The UE4SS console (`~`) has `ap_status`, `ap_say <text>` and more; see [`mod/README.md`](mod/README.md#console-commands).

### Your save

The mod never plays on your normal save. When the game starts, it puts your save aside and loads the
randomizer's own save instead (a fresh one the first time); when the game closes, a small helper
(`RoboquestAP-SaveGuard.exe`) puts your normal save back. Settings and key bindings stay shared.

- **A new seed starts a fresh save.** The first time you connect to a different seed, the mod says
  "this is a new seed": close the game and start it again, and that seed gets its own fresh save. The old
  seed's save is kept (in `ue4ss\Mods\RoboquestAP\profiles`).
- **Reset Progress** in the game's settings resets only the randomizer save. The mod then sets it up again
  right away: the tutorial skipped, your starting class selected, and everything you received given back.
  Checks you already sent stay sent.
- Randomizer saves live in `ue4ss\Mods\RoboquestAP\profiles\<profile>\`, next to `ap_state.json`
  (what the mod has received and sent for that seed).

### Uninstalling

Close the game normally first (so your normal save is back in place), then delete `dwmapi.dll` and the
`ue4ss` folder from `Win64`. If `ue4ss\Mods\RoboquestAP\profiles\_save_swap\swap_active.txt` exists, start
the game once with the mod to put your save back before deleting; a copy of the save from before the mod's
first start is in `profiles\_save_swap\save_before_archipelago`.

### Troubleshooting

- **The YAML won't generate / the world shows version 0.0.0**: update Archipelago to 0.6.7 or newer and
  reinstall the latest `roboquest.apworld`.
- **The connection screen says "this save profile belongs to another seed"**: your mod build is older than
  the automatic profiles. Set a new `"profile"` name in `ue4ss\Mods\RoboquestAP\config.json` and restart.
- **Nothing happens on the title screen**: check that `dwmapi.dll` is next to the game's exe, and read
  `ue4ss\UE4SS.log` and `ue4ss\Mods\RoboquestAP\RoboquestAP.log`.

## Running the tests

World tests: copy `apworld/roboquest` into `worlds/` of an Archipelago source checkout, then from that
checkout:

```sh
python -m pytest worlds/roboquest
```

Mod tests and building the mod: see [`mod/README.md`](mod/README.md#building).

## License

MIT (`LICENSE`). The mod zip bundles UE4SS and links APCpp (LGPL-2.1) and its libraries; see
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). Their license texts ship in the zip's
`ue4ss\Mods\RoboquestAP\licenses` folder.

## Game data

Extracted game files (data tables, asset lists, pak keys) are the game's own content and are not
committed here.

# roboquest-archipelago

Adds [Roboquest](https://store.steampowered.com/app/692890/Roboquest/) to the
[Archipelago](https://archipelago.gg) multiworld randomizer.

The project has two parts:

- **`apworld/`**: the Archipelago world, which tells the generator what Roboquest's items, checks and logic are.
  Usable now for generating seeds.
- **`mod/`**: the in-game mod. A UE4SS mod (C++ with APCpp for the server connection, Lua for the game
  hooks) that connects Roboquest to the Archipelago server, sends checks, hands out received items and
  keeps randomizer progress in a separate save. First version, not yet playtested; see
  [`mod/README.md`](mod/README.md).

Design notes live in [`docs/`](docs/world_plan.md).

## Goal

Beat the final boss while holding the required number of Power Crystals (all 6 by default; the
"Required Power Crystals" option lowers it), or, with the Classes goal, with a number of different
classes. "Required Difficulty" sets the lowest difficulty a win counts on. Grappling Hook, Jetpack, Power Crystals and stage keys
are progression; basecamp upgrades, classes and gadgets are useful; filler is Wrenches, Power Cells, random items and data logs (data logs and cards alone can be chosen instead).

## Installing the apworld

Requires Archipelago 0.6.9 or newer.

1. Build `roboquest.apworld` (or take it from a release once there is one):

   ```sh
   cd apworld
   zip -r roboquest.apworld roboquest -x '*/__pycache__/*'
   ```

   On Windows, zip the `roboquest` folder and rename the `.zip` to `.apworld`.
2. Put `roboquest.apworld` into the `custom_worlds` folder of your Archipelago install
   (or double-click it and the Archipelago Launcher installs it for you).
3. Open the Archipelago Launcher, use **Generate Template Options** to get a `Roboquest.yaml`, edit it,
   and generate as usual.

## Running the world tests

Copy `apworld/roboquest` into `worlds/` of an Archipelago source checkout, then from that checkout:

```sh
python -m pytest worlds/roboquest
```

## Game data

Extracted game files (data tables, asset lists, pak keys) are the game's own content and are not
committed here.

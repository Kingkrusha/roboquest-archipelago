# Roboquest Setup Guide

## Required software

- Roboquest on Windows (Steam or GOG)
- [Archipelago](https://github.com/ArchipelagoMW/Archipelago/releases) 0.6.7 or newer
- The Roboquest Archipelago mod (`RoboquestAP-<version>.zip`, which includes UE4SS), from the
  [project repository](https://github.com/Kingkrusha/roboquest-archipelago)

## Installing the mod

1. Open the game's `RoboQuest\Binaries\Win64` folder (Steam: right-click Roboquest, Manage, Browse local files).
2. Unzip the mod into it, so `dwmapi.dll` and the `ue4ss` folder sit next to `RoboQuest-Win64-Shipping.exe`.
3. Recommended: turn off Steam Cloud for Roboquest and keep a copy of `%LOCALAPPDATA%\RoboQuest\Saved\SaveGames`.

The mod plays on its own save and puts your normal save back when the game closes. Each seed gets its own
fresh save: the first time you connect to a new seed, restart the game when the mod asks. Reset Progress in
the game's settings only resets the randomizer save, and the mod sets it up again (tutorial skipped,
starting class, received items given back).

## Creating a YAML

In the Archipelago Launcher, click Generate Template Options, copy `Roboquest.yaml` from
`Players/Templates` into `Players`, set your slot `name` and change the options you want.

## Connecting to a room

Start Roboquest with the mod installed. On the title screen the connection screen opens: type the room's
address (for example `archipelago.gg:38281`), your slot name from your YAML and the room's password if it has
one, then press Connect or Enter. The mod remembers them and connects by itself next time. Press F7 to open
the connection screen again, for example to change the slot or see whether you are connected.

# Roboquest Archipelago world: skeleton plan (v2)

Status: skeleton built at `/mnt/project-files/roboquest_apworld/` (2026-10-09); tests pass against Archipelago 0.6.9 source.

## Sources

- **Archipelago conventions**: upstream source (`ArchipelagoMW/Archipelago` main, commit `9b64e83`), mainly
  `worlds/apquest` (teaching template, `rule_builder`) and `worlds/ror2` (roguelite layout). The local
  Archipelago folder only holds shortcuts to the installed launcher.
- **Game data**: the Paks index (`RoboQuest-WindowsNoEditor.utoc`, unencrypted, 24,106 asset paths) and the
  game exe's strings (achievement IDs, unlock enums). Names below come from those, not from memory.
- **Still missing**: `RoboQuest-WindowsNoEditor.ucas` (about 3.4 GB) didn't sync, and that file holds the
  data table *contents*. Anything marked **(DT)** below needs it: exact counts and row names.

## Goal

Beat the final boss on the Moon (Act 4) while holding the required number of **Power Crystals**:
the `required_power_crystals` option (1 to 6, default 6). All six crystals are always in the pool.
Generation logic: the final-boss location requires that many crystals and access to Act 4;
completion is the `Victory` event placed there.

## Items

### Important (progression)

| Item | Count | Notes |
|---|---|---|
| Power Crystal | 6 | the goal items; `DT_Crystals`, `AddCrystalFound` |
| Grappling Hook | 1 | gadget `Grapple` |
| Jetpack | 1 | gadget `JetPack` |
| Stage unlocks | 1 per locked stage | only stages that already have an unlock condition in the vanilla game (below) |

Locked-stage unlocks, taken from the game's keys, doors and secret doors:
Mine Key, Road Key, Fields Key, Electrical Key, Secret Water Key, Art Gallery Ticket, Stadium Ticket, Cinema Ticket,
Electrical Code, Quarry Code, Oasis Time door, Waterfall door, Corrupted City door, Bot Cave, Nasa door.
Which stage each one opens is confirmed from `DT_Levels` **(DT)**.
Stages with no vanilla unlock condition stay open and are never gated by an item.

### Helpful (useful)

- **Class unlocks**: Commando, Recon, Engineer, Sentinel, Magus, Superbot (Guardian is the starting class).
- **Other gadgets** (10): Fanny Pack (unused in the game), Bunny Crouch, Collier, Fire Boots, Glass Canon, Hero Landing,
  Battery Burger, Free Affix Reroll, Ride Speed Firerate, Story Detector.
- **Basecamp upgrades**: 46 meta reward blueprints, roughly 55 upgrades in total (`BP_MetaReward_*` assets, grouped as Affix, Artefact,
  Chest, Healbot, Merchant, etc.); costs and order come from `DT_MetaRewards` **(DT)**. The world uses only the 47 upgrades
  on the basecamp board (`DT_MetaRewardBoard`); the other `DT_MetaRewards` rows, the Gadget Bundles among them, are off it.
- **Basecamp NPC unlocks**: the Collector (`CollectorBasecamp` / Dead Cell Collector quest) and Burger Bill.
  (Bazaar Bob is unlocked by a Basecamp upgrade, so it comes with that item.)

### Filler

Each filler type has its own toggle (defaults in brackets):
- Wrenches (on), `wrench_filler_minimum` to `wrench_filler_maximum` (3 to 6)
- Power Cells (on), `power_cell_filler_minimum` to `power_cell_filler_maximum` (3 to 6)
- Random Items (on): a random item rolled within `pickup_min_rarity` to `pickup_max_rarity`
- Data Logs (on)
- Weapon Cards and Enemy Cards (`card_filler`, off): each unlocks a missing card that is not a boss's
  (boss cards drop in the boss fights and send the boss checks)

With every type off the filler is Wrenches.

## Locations (checks)

Each group can be toggled; defaults shown.

| Group | Option | Default | Checks |
|---|---|---|---|
| Vanilla item spots | always on | on | wherever a randomized item normally comes from: the 6 crystal spots, gadget pickups, key pickups, class unlock spots, NPC quest rewards, Basecamp upgrade purchases |
| Boss first kills | `boss_checks` | on | one per boss, from the boss tiles: Oasis, Quarry, Corrupted Quarry, Ruins (Act 1), Electrical, Corrupted Electrical, Fields, Water (Act 2), City ×2 (Act 3), Moon ×2 (Act 4) |
| Stage first entry | `stage_entry_checks` | on | one per stage: Canyon, Oasis, Quarry, Ruins, Fields, Water, Electrical, City, Bugged City, Museum, Stadium, Cinema, Moon, plus corrupted and secret variants |
| Class achievements | `class_achievements` | on | unlock each class, and finish the game with each of the 7 classes |
| Stat achievements | `stat_achievements` | on | max move speed (`MOVESPEED_MAX`), max level in a run (`MAX_LEVEL_REACHED`), Iron Maiden (max armor; internal ID still unknown) |
| Other achievements | `misc_achievements` | off | Act 1/2/3 completed, finish with S rank, max difficulty, Untouched Boss, Headbonk, 15 items equipped, legendary equipped, Alfred rebooted, corrupted level found, 100% Basecamp, etc. |
| Counter achievements | `grind_achievements` | off | the tiered ones (bosses killed, enemies destroyed, power cells gathered, damage dealt, logs found) |
| Data logs | `data_log_checks` | on | each story capsule found **(DT)** |
| Compendium cards | `card_checks` | off | first time each weapon or enemy card is found **(DT)** |
| Endless mode | `endless_mode` | off | when on: Endless becomes an unlock item, and its stages, bosses and the 5 endless achievements (unlock, death, mutator, upgrade, perks) become checks |

Achievements that can't be earned before the goal (for example finishing the game with every class) are
excluded when the goal would complete them first, or are set as `LocationProgressType.EXCLUDED` so they
never hold progression.

## Regions

`Basecamp` (origin) → Act 1 (Canyon, then Oasis / Quarry / Ruins) → Act 2 (Fields / Water / Electrical)
→ Act 3 (City and its districts) → Act 4 (Moon). Branches follow the vanilla path map (`End_CanyonToOasis`,
`End_WaterToElec`, etc.). Locked stages get an entrance rule on their unlock item; Grappling Hook and Jetpack
gate the spots that need them (secret doors and high ledges, confirmed in testing). Endless mode is its own
region off Basecamp, only created when the option is on.

## Options

`goal` (power_crystals, classes or both), `required_power_crystals` (1 to 6, default 6), `required_classes`, `required_difficulty` (default standard), the filler toggles and ranges, `pickup_min_rarity`, `pickup_max_rarity`,
`boss_checks`, `stage_entry_checks`, `class_achievements`, `stat_achievements`, `misc_achievements`,
`grind_achievements`, `data_log_checks`, `card_checks`, `endless_mode`, `starting_class`, `death_link`.

## Folder layout (follows APQuest)

```
roboquest/
  __init__.py  archipelago.json  world.py  items.py  locations.py  regions.py  rules.py
  options.py  data.py  web_world.py  docs/en_Roboquest.md  docs/setup_en.md  test/
```

## Data table pass (2026-10-09)

The world now uses the row names extracted from the game's data tables (`/research/datatables`):
the 9 keys (Road, Quarry, Ruins, Fields, Electrical, Secret Water, Museum, Stadium, Cinema) each gate the stage
they're named after; the 6 Power Crystals sit in the 6 corrupted stages; all 54 data logs are named checks in
their own stage; Basecamp upgrades follow DT_MetaRewards with multi-level upgrades as progressive items
(Bazaar Bob, Chef Paul, Smithing Joe, Heisenbot, Gamble Garry and Perfumer included); the 12 gadgets match
DT_Artefacts; Road, Canyon Corrupted and Nasa were added as stages; the in-level quests (Buddy Bot,
Burger Bill, Lil Bot) are checks. Check counts: 105 minimum, 200 with defaults, 389 with everything on.

## Still to confirm (needs DT_Levels row values, not just row names)

1. Internal achievement ID for Iron Maiden (not in the exe strings or the tables).
2. The exact links between stages (NextLevel, SidePaths, CorruptedLevelPaths) and whether corrupted stages
   have an unlock condition (treated as open).
3. Which level each key, class unlock, Grappling Hook and Fire Boots is found in (placed provisionally).
4. Which story boss each boss stage draws (checks are per boss stage for now).
5. Which areas need the Grappling Hook or Jetpack (they gate nothing yet).

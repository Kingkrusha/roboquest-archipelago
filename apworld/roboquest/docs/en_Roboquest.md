# Roboquest

## Where is the options page?

The [player options page for this game](../player-options) contains all the options you need to configure and export
a config file.

## What does randomization do to this game?

Permanent unlocks are shuffled into the multiworld: the six Power Crystals, gadgets (including the Grappling Hook and
Jetpack), the keys and doors that open locked stages (in Act 3 the Art Gallery, Stadium and Cinema Tickets),
class unlocks, Basecamp upgrades, the Collector and Burger Bill, the special weapons Buddy Bot, the Shovel and
Captain Mc Slice, and the quest items Swim Trunks (Johnny), Randy's Nose (Randy) and the Brush (Leonardo). An NPC's
quest needs its quest item. Stages that are open in the base game stay open. The Power Crystals arrive in a different
color order in each seed.

## Early and late game logic

This is plain Archipelago logic, so it works in a multiworld with other games:
- Late Game Logic (on by default): the late game puzzles (the Chromatic Cell that unlocks the Elementalist, Superbot's
  spot and quest, Burger Bill and the Collector) need Smithing Joe, Bazaar Bob, Chef Paul, the Grappling Hook, the
  Jetpack and Late Game Gadgets of the 12 gadgets (8 by default). Nothing needed earlier can be placed behind them.
- Early Basecamp Unlocks (on by default): Smithing Joe, Bazaar Bob and Chef Paul are early items, placed among the
  first things you can reach, because many other Basecamp upgrades only work once they are unlocked.

## What is the goal?

Defeat the final boss on the Moon. The Goal option picks what else is needed:
- Power Crystals (default): hold the required number of Power Crystals (all six by default; the Required Power
  Crystals option can lower it). Crystals are progression, classes useful.
- Classes: win with the required number of different classes (Required Classes, 3 by default, the starting class
  counts). Classes are progression, crystals useful.
- Both: win with the required number of different classes, the last win holding the required Power Crystals.
  Both are progression.

Required Difficulty sets the lowest difficulty a win counts on (Standard by default; Guardian IV is the highest).

## What are the filler items?

Each type has its own toggle: Wrenches, Power Cells (both 3 to 6 by default, set with the Minimum and Maximum
options) and Random Items (within the pickup rarity range) are on by default. If every type is off, the filler
is Wrenches.

With Data Logs on (the default), all 51 data logs are randomized: every log is an item and every log pickup is a
check. A received log shows the game's data log popup, and the log joins your compendium when you pick up its
pickup (the game never places the pickup of a log you already have). Papy Pawn counts the logs you have picked up
(5 for his first reward, 35 for the Metal Detector). With it off, the data logs stay as in the game and are not
checks.

Weapon Cards and Enemy Cards (each off by default) work the same way for compendium cards: each card of that kind
is a check and a filler item, each named card at most once and never a boss's card. A received card shows the
game's card notification but only joins your compendium once you find or earn it yourself, since the game only
drops cards you don't have; received items never send checks.

## What are the checks?

- Every spot that normally gives one of the items above (crystals, gadgets, keys, class unlocks except your starting class's, NPC quests,
  finding the special weapons and quest items, Basecamp purchases). A quest item that arrives before its pickup
  was found sends the pickup's check, since the game no longer spawns a pickup for an item you have.
- Optionally: first entry to each stage, first kill of each boss, achievements (class, stat, other, counter),
  data logs, compendium cards, and Endless Mode achievements. Boss checks are one per boss ("Defeat Diggy Mole",
  "Defeat Dr. Turret", ...), not per stage: the Oasis, Quarry and the Ruins draw their boss from the same pool.
  A boss check is sent when the boss's enemy card drops (the first time it is beaten); with boss checks on, a
  boss's card is not a card check of its own.

Every card and Data Log is its own check, named the way the game names it: "Hornet Bow Card", "Scout Pawn Card",
"Data Log: The Punisher". A log or card you pick up or earn unlocks as in the game and sends its check. Only a
received log or card shows its notification; one you pick up or earn shows none.
Enemy Card Drop Rate makes enemies drop their card more often (5000 or more: nearly every kill) and Weapon Card
Progression makes weapon cards fill up in fewer kills. Weapon cards of weapons that only drop from Act 2 on are Act
2 checks, and an enemy's card is in logic once a stage it appears in can be reached.

Traps (off by default): Trap Percentage turns that share of the filler into traps. A Stun, Blind or Hack Trap puts
that status on you for Trap Duration seconds; a Corrupted Item Trap puts a corrupted item you don't have into your
inventory. Each trap's weight sets how often it is picked (0 leaves it out). A trap fires as soon as it arrives in
a level, boss fights and open popups included; one that arrives while you are at the basecamp is ignored.

## What does another world's item look like in Roboquest?

To be decided with the mod.

# Roboquest

## Where is the options page?

The [player options page for this game](../player-options) contains all the options you need to configure and export
a config file.

## What does randomization do to this game?

Permanent unlocks are shuffled into the multiworld: the six Power Crystals, gadgets (including the Grappling Hook and
Jetpack), the keys and doors that open locked stages (in Act 3 the Art Gallery, Stadium and Cinema Tickets),
class unlocks, Basecamp upgrades, the Collector and Burger Bill, the special weapons Buddy Bot, the Shovel and
Captain Mc Slice, and the quest items Swim Trunks (Johnny), Randy's Nose (Randy) and the Brush (Leonardo). An NPC's
quest needs its quest item. Stages that are open in the base game stay open.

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
options), Random Items (within the pickup rarity range) and Data Logs are on by default. If every type is off,
the filler is Wrenches.

## What are the checks?

- Every spot that normally gives one of the items above (crystals, gadgets, keys, class unlocks, NPC quests,
  finding the special weapons and quest items, Basecamp purchases). A quest item that arrives before its pickup
  was found sends the pickup's check, since the game no longer spawns a pickup for an item you have.
- Optionally: first entry to each stage, first kill of each boss, achievements (class, stat, other, counter),
  data logs, compendium cards, and Endless Mode achievements. A boss check is sent when the boss's enemy card
  drops (the first time it is beaten) or when it dies.

With Card Filler on (off by default), Weapon Cards and Enemy Cards are filler items too: each unlocks a card
you are missing (never a boss's card). Card Multiplier makes cards come faster in the game. Only cards found in
the game count for the card checks; with both Card Filler and Card Checks on there are 40 checks of each kind and
fewer card items, so enough cards are left to find.

Traps (off by default): Trap Percentage turns that share of the filler into traps. A Stun, Blind or Hack Trap puts
that status on you for Trap Duration seconds; a Corrupted Item Trap puts a corrupted item you don't have into your
inventory. Each trap's weight sets how often it is picked (0 leaves it out). Traps fire only in a level, a few
seconds after it starts and about 10 seconds apart, boss fights included; one that arrives at the basecamp waits
for the next run.

## What does another world's item look like in Roboquest?

To be decided with the mod.

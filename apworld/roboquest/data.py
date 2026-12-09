"""
Static game data for the Roboquest world.

Every name here comes from the game's own files (the IoStore asset index and the
game executable's reflected enums / achievement IDs), not from memory.

Row names come from the data tables extracted on 2026-10-09 (see /research/datatables). Entries
marked "UNCONFIRMED" depend on row *values* (links between levels, where things spawn), which
weren't exported yet.

IDs: once a version of this world is released, never renumber an existing entry.
Add new entries at the end of their group instead.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import NamedTuple

try:
    from .compendium import DATA_LOG_TITLES, ENEMIES, WEAPONS
except ImportError:  # loaded on its own (mod/tools/gen_lua_data.py)
    from compendium import DATA_LOG_TITLES, ENEMIES, WEAPONS

GAME_NAME = "Roboquest"
BASE_ID = 0x5251_0000  # "RQ"

# Region names that are not stages.
BASECAMP = "Basecamp"
ACT_2_START = "Act 2 Start"
ACT_3_START = "Act 3 Start"
ENDLESS = "Endless Mode"

FINAL_BOSS_EVENT = "Defeat the Final Boss"
VICTORY = "Victory"
POWER_CRYSTAL = "Power Crystal"
POWER_CRYSTAL_COUNT = 6  # all six are always in the pool; the goal may need fewer
GRAPPLING_HOOK = "Grappling Hook"
JETPACK = "Jetpack"
ENDLESS_MODE = "Endless Mode"
STARTING_CLASS = "Guardian"


# ---------------------------------------------------------------------------
# Stages (DT_Levels rows, cross-checked with the /Game/GeneratedBlueprints tile folders)
# ---------------------------------------------------------------------------

class Stage(NamedTuple):
    name: str
    act: int
    # Item needed to enter. None = no vanilla unlock condition, so never gated.
    unlock: str | None
    # Stages this one leads to directly (within the act). Act transitions are separate.
    leads_to: tuple[str, ...] = ()
    # True if finishing this stage ends the act (it has a boss or end tile).
    ends_act: bool = False


# The stage graph is DT_Levels EndTile.NextLevel, SidePaths and CorruptedLevelPaths (logic_verify level_graph,
# 2026-12-03). Act transitions are in leads_to like any other link; ends_act also opens the next act's hub,
# which holds checks that only need the act reached. Hidden Gulch (Canyon_Corrupt) is linked from no level
# (Endless only), so it isn't a stage.
STAGES: tuple[Stage, ...] = (
    # Act 1. The Ruins are DT_Levels row Road_1 (shown as "Ruins"), behind the Canyon door the Ruins Key
    # opens. There is no separate Road stage.
    Stage("Canyon", 1, None, ("Oasis", "Quarry", "Ruins")),
    Stage("Oasis", 1, None, ("Fields", "Oasis Corrupted"), ends_act=True),  # the Rift: a timed door
    Stage("Quarry", 1, "Quarry Key", ("Water", "Quarry Corrupted"), ends_act=True),
    Stage("Ruins", 1, "Ruins Key", ("Fields", "Ruins Corrupted"), ends_act=True),
    Stage("Oasis Corrupted", 1, None, ("Fields",), ends_act=True),
    Stage("Quarry Corrupted", 1, None, ("Water",), ends_act=True),
    Stage("Ruins Corrupted", 1, None, ("Fields",), ends_act=True),
    # Act 2. Aqua Station has two variants: _0 after the Quarry or the Pit, _1 after Doom Gardens.
    Stage("Fields", 2, None, ("Electrical", "Fields Corrupted")),
    Stage("Water", 2, None, ("Electrical", "Electrical Corrupted", "Water Corrupted")),
    # Energy Center needs no key; the Tech Lab Key opens the Tech Lab, a room inside it.
    Stage("Electrical", 2, None, ("City",), ends_act=True),
    # The Tech Room Key (row FieldsKey) opens Doom Gardens, the Tech Room and the Protective Mother log
    # (Dominic). The level data shows no key on the Doom Gardens door, so this may be stricter than the game.
    Stage("Fields Corrupted", 2, "Tech Room Key", ("Water",)),
    # The Aqua Station door to Waste Station takes WaterCorruptedKey, the "Fusion Core Key", and is only in
    # the _0 variant (STAGE_REQUIRES). A Fields Special tile also leads there, under unknown conditions.
    Stage("Water Corrupted", 2, "Fusion Core Key", ("City",), ends_act=True),
    Stage("Electrical Corrupted", 2, None, ("City",), ends_act=True),
    # Act 3. Museum, Stadium and Cinema are areas behind ticket doors in Haven City's walls, not levels of their
    # own (Dominic, 2026-12-03), so they have no entry check (CITY_AREAS). Haven City
    # has no boss; it ends in District XIII, and Harmony Square is its secret side path.
    Stage("City", 3, None, ("Museum", "Stadium", "Cinema", "Bugged City", "Nasa")),
    Stage("Museum", 3, "Art Gallery Ticket"),
    Stage("Stadium", 3, "Stadium Ticket"),
    Stage("Cinema", 3, "Cinema Ticket"),
    Stage("Bugged City", 3, None, ("Moon",), ends_act=True),
    Stage("Nasa", 3, None, ("Moon",), ends_act=True),
    # Act 4.
    Stage("Moon", 4, None),
)
# Left out: Purification_Air (a DT_Levels row with no tiles in the game, likely cut content).

# Items a stage needs on every way in, besides its unlock: Waste Station's door is only in the Aqua Station
# reached through the Quarry or the Pit.
STAGE_REQUIRES: dict[str, tuple[str, ...]] = {"Water Corrupted": ("Quarry Key",)}

# The names the game shows, used in location names (internal stage names stay the region names).
STAGE_DISPLAY_NAMES = {
    "Canyon": "Canyons",
    "Oasis": "Oasis",
    "Quarry": "Quarry",
    "Ruins": "Ruins",
    "Oasis Corrupted": "The Rift",
    "Quarry Corrupted": "The Pit",
    "Ruins Corrupted": "Scrapyard",
    "Fields": "Fields",
    "Water": "Aqua Station",
    "Electrical": "Energy Center",
    "Fields Corrupted": "Doom Gardens",
    "Water Corrupted": "Waste Station",
    "Electrical Corrupted": "Fusion Core",
    "City": "Haven City",
    "Museum": "Art Gallery",
    "Stadium": "Stadium",
    "Cinema": "Cinema",
    "Bugged City": "District XIII",
    "Nasa": "Harmony Square",
    "Moon": "The Moon",
}
CITY_AREAS = ("Museum", "Stadium", "Cinema")
# The stages that are levels, each with an entry check.
ENTRY_STAGES = tuple(stage.name for stage in STAGES if stage.name not in CITY_AREAS)
# Stage entry location IDs, in their old order. None: retired (Road, which is the Ruins; Hidden Gulch; the
# three Haven City areas).
STAGE_ID_SLOTS = (
    "Canyon", None, "Oasis", "Quarry", "Ruins", None, "Oasis Corrupted", "Quarry Corrupted",
    "Ruins Corrupted", "Fields", "Water", "Electrical", "Fields Corrupted", "Water Corrupted",
    "Electrical Corrupted", "City", None, None, None, "Bugged City", "Nasa", "Moon",
)

STAGES_BY_NAME = {stage.name: stage for stage in STAGES}
assert set(STAGE_DISPLAY_NAMES) == set(STAGES_BY_NAME)
assert set(ENTRY_STAGES) == {s for s in STAGE_ID_SLOTS if s}
FIRST_STAGE = "Canyon"

# Before 2026-12-06 (seeds with these location IDs only): boss checks, one per stage with a boss tile (the boss is drawn from the act's pool, except El'Moustiko in
# the Pit and Duke Nuker in Fusion Core). Iris (two phases on the Moon) is the goal. The old "City Boss" ID
# is District XIII's; Harmony Square's boss is new.
BOSSES: tuple[tuple[str, str], ...] = (
    ("the Oasis Boss", "Oasis"),
    ("the Quarry Boss", "Quarry"),
    ("the Pit Boss", "Quarry Corrupted"),
    ("the Ruins Boss", "Ruins"),
    ("the Energy Center Boss", "Electrical"),
    ("the Fusion Core Boss", "Electrical Corrupted"),
    ("the District XIII Boss", "Bugged City"),
    ("the Harmony Square Boss", "Nasa"),
)

# DT_Crystals: Blue, Violet, Red, Yellow, Green, Cyan, one per corrupted stage.
POWER_CRYSTAL_STAGES = (
    "Oasis Corrupted",
    "Quarry Corrupted",
    "Ruins Corrupted",
    "Fields Corrupted",
    "Electrical Corrupted",
    "Water Corrupted",
)


# ---------------------------------------------------------------------------
# Items
# ---------------------------------------------------------------------------

# Keys and tickets, named as the game shows them (DST_Secrets), in ID order. None is a retired ID: the old
# "Ruins Key" (SecretRuinsKey), which no pickup or door in the game uses; the real Ruins Key (row RuinsKey)
# keeps the old "Road Key" ID. Fields Key = Tech Room Key, Electrical Key = Tech Lab Key, Secret Water Key
# = Fusion Core Key.
KEY_ID_SLOTS = (
    "Ruins Key", "Quarry Key", None, "Tech Room Key", "Tech Lab Key", "Fusion Core Key",
    "Art Gallery Ticket", "Stadium Ticket", "Cinema Ticket",
)
KEY_ITEMS = tuple(key for key in KEY_ID_SLOTS if key)
TECH_LAB_KEY = "Tech Lab Key"  # opens the Tech Lab room in Energy Center, which holds the Fusion Core Key
assert {stage.unlock for stage in STAGES if stage.unlock} | {TECH_LAB_KEY} == set(KEY_ITEMS)

# DT_PlayerClasses, by their names in the game. The game's files call the Ranger "Sentinel" and the
# Elementalist "Magus" (row names and achievement IDs); the mod maps them.
CLASSES = ("Guardian", "Commando", "Recon", "Engineer", "Ranger", "Elementalist", "Superbot")
CLASS_GAME_NAMES = {"Ranger": "Sentinel", "Elementalist": "Magus"}


def class_game_name(name: str) -> str:
    return CLASS_GAME_NAMES.get(name, name)


UNLOCKABLE_CLASSES = tuple(c for c in CLASSES if c != STARTING_CLASS)

# DT_Difficulty rows, easiest first, in the order of the required_difficulty option (shown in the game as
# Discovery, Easy, Standard, Hard, Guardian I to V; there is no Heros+1 row).
DIFFICULTY_ROWS = ("Discover", "Easy", "Medium", "Heros", "Heros+2", "Heros+3", "Heros+4", "Heros+5")  # Heros+6 is not reachable in the game

# DT_Artefacts. Grappling Hook and Jetpack are progression, the rest are useful.
GADGETS = (
    GRAPPLING_HOOK,
    JETPACK,
    "Fanny Pack",  # row BackPack: unused in the game (after the "UNUSED" divider), an extra weapon slot
    "Pogo Stick",  # row BunnyCrouch
    "Business Briefcase",  # row Collier
    "Explorer Slippers",  # row FireBoots
    "Sunglasses",  # row GlassCanon
    "Hero Cape",  # row HeroLanding
    "Battery Burger",  # row Powercellhealth, from Johnny's quest
    "Cooking Gloves",  # row RerollAffixFree
    "Roller",  # row RideSpeedFirerate
    "Metal Detector",  # row StoryDetector
)
# DT_Levels lists these two as found inside levels; the rest are only items (the Gadget Bundle
# upgrades that once gave them are off the basecamp board).
LEVEL_GADGETS = (GRAPPLING_HOOK, "Explorer Slippers")

# DT_MetaRewards rows (plus the board-only AddMaxHealth, BazaarBob and ChefPaul), as
# (name, number of levels). An upgrade with several levels is a progressive item.
BASECAMP_UPGRADES: tuple[tuple[str, int], ...] = (
    ("Add Max Health", 1),
    ("Affix Elite Luck", 2),
    ("Bazaar Bob", 1),
    ("Better Base Weapon", 1),
    ("Better Special Weapon", 1),
    ("Chef Paul", 1),
    ("Double Upgrade Weapon", 3),
    ("Elite More Ticket", 1),
    ("Healbot", 3),
    ("Item Merchant Add Loot", 2),
    ("Item Merchant Add Luck", 1),
    ("Item Merchant Reduce Price", 1),
    ("Max Better Affix", 2),
    ("Max Fantastic Weapon", 1),
    ("Max Weapon Upgrade Luck", 2),
    ("Max Chest Legendary Item", 1),
    ("Max Chest Rare Item", 1),
    ("Max Chest Ticket", 1),
    ("Max Chest Ticket Luck", 1),
    ("Max Chest Weapon", 2),
    ("Max Health", 2),
    ("Merchant Add Amount", 2),
    ("Casino Merchant", 1),
    ("Heisenbot", 1),
    ("Gamble Garry", 1),
    ("Perfumer", 1),
    ("Perk Choice", 2),
    ("Perk Reroll", 3),
    ("Price Reduction", 1),
    ("Second Wind", 2),
    ("Skill Cooldown", 1),
    ("Smithing Joe", 1),
    ("Speed", 1),
    ("Starting Ticket", 2),
    ("Starting Upgrade", 1),
    ("Ticket Converter", 1),
    ("Ticket Level Up", 2),
    ("Triple Jump", 1),
    ("Upgrade Special Chest", 1),
    ("Weapon Merchant Add Affix", 2),
    ("Weapon Merchant Add Loot", 2),
    ("Starting Weapon", 3),
    ("Weapon Upgrade Merchant Reroll", 1),
)
# Upgrades kept only so the IDs stay the same: the game's DT_MetaRewards has no such row (test 6), so
# they are neither items nor checks.
MISSING_UPGRADES = ("Price Reduction",)
# The tiers the basecamp board (DT_MetaRewardBoard, 47 entries) really sells, where that is fewer than
# DT_MetaRewards has rows. 0 means the upgrade isn't on the board at all, so it is neither an item nor a
# check (Dominic, 2026-11-29: only the regular upgrades for now). Starting Weapon's one tier is the
# WeaponStart3 row. The IDs of the dropped tiers stay reserved.
BOARD_LEVELS: dict[str, int] = {
    "Double Upgrade Weapon": 1,
    "Healbot": 2,
    "Item Merchant Add Loot": 1,
    "Item Merchant Reduce Price": 0,
    "Casino Merchant": 0,
    "Perk Reroll": 2,
    "Second Wind": 1,
    "Speed": 0,
    "Ticket Converter": 0,
    "Ticket Level Up": 0,
    "Weapon Merchant Add Affix": 1,
    "Weapon Merchant Add Loot": 1,
    "Starting Weapon": 1,
    **{u: 0 for u in MISSING_UPGRADES},
}
AVAILABLE_UPGRADES = tuple(
    (u, BOARD_LEVELS.get(u, levels)) for u, levels in BASECAMP_UPGRADES if BOARD_LEVELS.get(u, levels) > 0
)
# The 5 Gadget Bundle upgrades aren't on the board either; their purchase IDs stay reserved.
GADGET_BUNDLE_COUNT = 5

BASECAMP_NPCS = ("Collector", "Burger Bill")

# Early and late game logic (Dominic, 2026-10-12), expressed as access rules and the standard early items
# setting, controlled by options. The three Basecamp unlocks other upgrades depend on are meant for early
# checks; the late game puzzles (the Chromatic Cell, Superbot, Burger Bill and the Collector) need them,
# the Grappling Hook, the Jetpack and most gadgets, so nothing early can sit behind them.
EARLY_UNLOCK_ITEMS = ("Basecamp: Smithing Joe", "Basecamp: Bazaar Bob", "Basecamp: Chef Paul")
LATE_LOCATIONS = (
    "Quest: Burger Bill",
    "Quest: Dead Cell Collector",
)
# Superbot (Dominic, 2026-12-03): the Grappling Hook or the Jetpack for the Bowtie, the Hero Cape and all six
# Power Crystals; then the Heroic Core from Alfred (Water) goes to the Moon and Superbot waits at the Basecamp.
# No other class spot needs anything.
SUPERBOT_LOCATIONS = ("Class Unlock Spot: Superbot", "Quest: Superbot")
SUPERBOT_NEEDS = ("Hero Cape",)
SUPERBOT_NEEDS_ONE_OF = (GRAPPLING_HOOK, JETPACK)

# Filler kinds that stand for one of many named items (Dominic, 2026-12-02: every card is its own item):
# each card kind becomes a "<name> Card" not in the pool yet. Dominic (test 35): cards can be items again
# (test 34's double notification was the mod's weapon progress, not the items).
CARD_FILLER = ("Weapon Card", "Enemy Card")
COMPENDIUM_FILLER = ("Data Log",) + CARD_FILLER
PICKUP_FILLER = ("Random Item", "Power Cells", "Wrench")
# Traps (Dominic, 2026-11-30): they replace a share of the filler (trap_percentage).
TRAPS = ("Stun Trap", "Blind Trap", "Hack Trap", "Corrupted Item Trap")

# Special weapons with their own unlock in the game (DT_Weapons BuddyBot, Shovel, LaserSword). Each is a
# useful item, and its normal unlock is a quest check below.
SPECIAL_WEAPONS = ("Buddy Bot", "Shovel", "Captain Mc Slice")

# Quests whose reward spots become checks: /Game/Blueprint/Interactive/Quest plus the in-level
# quests from DT_Levels (Buddy Bot, Burger Bill, Lil Bot, Shovel, Sword). The Collector is the Dead Cell
# Collector quest. New quests go at the end so the location IDs stay the same.
NPC_QUESTS = (
    "Alfred",
    "Dead Cell Collector",
    "Johnny",
    "Leonardo",
    "Papy Pawn (5 Data Logs)",  # the Roller
    "Randy",
    "Slim",
    "Smithing Ted",
    "Snapshot Sam",
    "Superbot",
    "Buddy Bot",
    "Burger Bill",
    "Lil Bot",
    "Shovel",
    "Captain Mc Slice",
    "Papy Pawn (35 Data Logs)",  # the Metal Detector
)
# Papy Pawn counts the data logs in the player's collection.
PAPY_PAWN_LOGS = {"Papy Pawn (5 Data Logs)": 5, "Papy Pawn (35 Data Logs)": 35}
# Where a quest is found, from DT_Levels (Shovel in the Mines, the Sword in Nasa) and the LOOT_BUDDYBOT
# achievement (Canyon). UNCONFIRMED for the rest: they stay in the Basecamp region until the level data
# says where they are.
QUEST_REGIONS = {
    "Buddy Bot": "Canyon",
    "Shovel": "Quarry",  # behind the Quarry unlock (Dominic)
    "Captain Mc Slice": "City",  # Harmony Square, which needs nothing (Dominic)
    "Johnny": "Oasis",
    # Dominic and the wiki (2026-12-03).
    "Smithing Ted": "Oasis",  # behind the Buddy Bot door
    "Papy Pawn (5 Data Logs)": "Canyon",
    "Papy Pawn (35 Data Logs)": "Canyon",
    "Slim": "Ruins",
    "Lil Bot": "Quarry",
    "Snapshot Sam": "Fields",
    "Alfred": "Water",  # melt his ice with burn damage, for the Hero Cape
    "Leonardo": "Museum",  # the Art Gallery
    "Randy": "Cinema",
    "Burger Bill": "Bugged City",  # District XIII
    "Dead Cell Collector": "Moon",  # the Lunar Cache
    "Superbot": "Moon",
}
# Items a quest needs besides its region and its quest item.
QUEST_REQUIRES: dict[str, tuple[str, ...]] = {
    "Smithing Ted": ("Buddy Bot",),
}

# Quest items (DT_Collectables QuestItems rows; names from the game). Each NPC's quest Blueprint asks
# HavePermanentReward for its item and handing it in doesn't take it away, so the item is what the quest
# needs. Picking one up is a check. Item -> (the quest it is for, region its pickup is in). The Brush
# looks sold by an item merchant (only BP_Merchant_Item names its pickup): UNCONFIRMED where, so it is
# placed in the City, where Leonardo is.
QUEST_ITEMS: dict[str, tuple[str, str]] = {
    "Swim Trunks": ("Johnny", "Oasis"),
    "Randy's Nose": ("Randy", "Electrical Corrupted"),
    "Brush": ("Leonardo", BASECAMP),  # sold by Bazaar Bob for 8 power cells
}
# Items a quest item's pickup is behind (Dominic, test 22: the Swim Trunks in Oasis are behind Buddy Bot).
QUEST_ITEM_REQUIRES: dict[str, tuple[str, ...]] = {
    "Swim Trunks": ("Buddy Bot",),
    "Brush": ("Basecamp: Bazaar Bob",),
}

# DT_StoryCapsule: all 54 data logs, named <speaker>_<place>_<n>.
DATA_LOG_ROWS = (
    "Alfred_HarmonySquare_01", "Alfred_Water_01", "Alliance_Oasis_01", "Alliance_Quarry_01", "Alliance_Ruins_01",
    "BuddyBot_Canyon_01", "Captain_HarmonySquare_01", "Citizen_Canyon_01", "Citizen_City_01", "Citizen_City_02",
    "Citizen_City_03", "Citizen_Fields_01", "Dany_CityCorrupted_01", "Dany_CityCorrupted_02", "Dany_Electrical_01",
    "Dany_Electrical_02", "Dany_Oasis_01", "Dany_Quarry_01", "Dany_Ruins_01", "IRIS_City_01", "IRIS_City_02",
    "IRIS_CityCorrupted_01", "IRIS_Electrical_01", "IRIS_Electrical_02", "IRIS_Fields_01", "IRIS_Fields_02",
    "IRIS_Fields_03", "IRIS_Quarry_01", "IRIS_Ruins_01", "Johnny_Oasis_01", "Johnny_Oasis_02", "PapyPawn_Canyon_01",
    "PapyPawn_Canyon_02", "Randy_Canyon_01", "Randy_City_01", "Randy_Electrical_01", "Randy_Fields_01",
    "Randy_Oasis_01", "Randy_Quarry_01", "Randy_Ruins_01", "Randy_Water_01", "Reporter_Canyon_01",
    "Reporter_Canyon_02", "Reporter_Water_01", "Scientist_Oasis_01", "Scientist_Quarry_01", "Scientist_Water_01",
    "Scientist_Water_02", "Slim_Ruins_01", "Slim_Ruins_02", "Superbot_Canyon_01", "Superbot_City_01",
    "Superbot_City_02", "Superbot_HarmonySquare_01",
)
# UNCONFIRMED: a log tagged with a stage may also appear in that stage's corrupted variant;
# the plain stage is used. Harmony Square is assumed to be in the City.
_DATA_LOG_PLACE_TO_REGION = {
    "Canyon": "Canyon",
    "Oasis": "Oasis",
    "Quarry": "Quarry",
    "Ruins": "Ruins",
    "Fields": "Fields",
    "Water": "Water",
    "Electrical": "Electrical",
    "City": "City",
    "CityCorrupted": "Bugged City",
    "HarmonySquare": "City",
}


def data_log_location_name(row: str) -> str:
    # The title the compendium shows (Dominic, 2026-12-02). The item has the same name.
    return f"Data Log: {DATA_LOG_TITLES[row]}"


def data_log_item_name(row: str) -> str:
    return data_log_location_name(row)


# The three Harmony Square logs aren't in the game as far as anyone knows (Dominic, 2026-12-03): neither
# items nor checks; their IDs stay reserved.
UNUSED_DATA_LOG_ROWS = ("Alfred_HarmonySquare_01", "Captain_HarmonySquare_01", "Superbot_HarmonySquare_01")
DATA_LOG_CHECK_ROWS = tuple(row for row in DATA_LOG_ROWS if row not in UNUSED_DATA_LOG_ROWS)
# Logs behind something (Dominic, 2026-12-03).
DATA_LOG_REQUIRES: dict[str, tuple[str, ...]] = {
    "Citizen_Canyon_01": ("Shovel",),  # Kicked Out
    "Alliance_Oasis_01": ("Shovel",),  # We Got This
    "Johnny_Oasis_01": ("Buddy Bot",),  # Spring Break
    "IRIS_Fields_03": ("Tech Room Key",),  # Protective Mother
    "IRIS_Fields_02": ("Shovel",),  # The Weirdos (Dominic, test 29)
}
# The Explorer Slippers (Fire Boots) are dug up with the Shovel.
GADGET_FIND_REQUIRES: dict[str, tuple[str, ...]] = {"Explorer Slippers": ("Shovel",)}


def data_log_region(row: str) -> str:
    return _DATA_LOG_PLACE_TO_REGION[row.split("_")[1]]


# ---------------------------------------------------------------------------
# Achievements (IDs from the game executable)
# ---------------------------------------------------------------------------

class Achievement(NamedTuple):
    name: str
    game_id: str  # what the mod listens for
    region: str
    requires: tuple[str, ...] = ()  # items, all required
    after_goal: bool = False  # also needs everything the goal needs
    excluded: bool = False  # never holds progression (very hard or grindy)


CLASS_ACHIEVEMENTS = (
    # Class names in `requires` are turned into class items by rules.py (unless it's the starting class).
    *(Achievement(f"Achievement: Finish as {c}", f"{class_game_name(c).upper()}_FINISH_GAME", "Moon", (c,),
                  after_goal=True)
      for c in CLASSES),
    Achievement("Achievement: Engineer Summons", "ENGINEER_SUMMON", "Canyon", ("Engineer",)),
    Achievement("Achievement: Guardian Ammo", "GUARDIAN_AMMO", "Canyon", ("Guardian",)),
)

STAT_ACHIEVEMENTS = (
    Achievement("Achievement: Max Move Speed", "MOVESPEED_MAX", "Canyon"),
    Achievement("Achievement: Max Level", "MAX_LEVEL_REACHED", ACT_2_START),
    # UNCONFIRMED: internal ID of the Steam achievement "Iron Maiden" (max armor).
    Achievement("Achievement: Iron Maiden", "IRON_MAIDEN", "Canyon"),
)

MISC_ACHIEVEMENTS = (
    Achievement("Achievement: Act 1 Completed", "ACT1_COMPLETED", ACT_2_START),
    Achievement("Achievement: Act 2 Completed", "ACT2_COMPLETED", ACT_3_START),
    Achievement("Achievement: Act 3 Completed", "ACT3_COMPLETED", "Moon"),
    Achievement("Achievement: Headbonk", "HEADBONK_STRAIGHT", "Canyon"),
    Achievement("Achievement: Die in the Canyon", "CANYON_DEATH", "Canyon"),
    Achievement("Achievement: Untouched Boss", "UNTOUCHED_BOSS", ACT_2_START),
    Achievement("Achievement: 15 Items Equipped", "ITEMS_EQUIPPED", ACT_2_START),
    Achievement("Achievement: Legendary Equipped", "LEGENDARY_EQUIP", "Canyon"),
    Achievement("Achievement: Find the Shovel", "LOOT_SHOVEL", "Canyon"),
    Achievement("Achievement: Find the Sword", "LOOT_SWORD", "Canyon"),
    Achievement("Achievement: Find Buddybot", "LOOT_BUDDYBOT", "Canyon"),
    Achievement("Achievement: Spend Power Cells", "POWERCELLS_SPENT", BASECAMP),
    Achievement("Achievement: Slim's Power Cells", "SLIM_POWERCELL", BASECAMP),
    Achievement("Achievement: Reboot Alfred", "ALFRED_REBOOT", BASECAMP),
    Achievement("Achievement: Discover a Corrupted Level", "LEVEL_CORRUPTED_DISCOVERED", "Canyon"),
    # Needs every Basecamp upgrade at every level; rules.py fills that in.
    Achievement("Achievement: Full Basecamp", "BASECAMP_FULL", BASECAMP, excluded=True),
    Achievement("Achievement: Finish the Game", "FINISH_GAME", "Moon", after_goal=True),
    Achievement("Achievement: Finish with S Rank", "FINISH_GAME_RANK_S", "Moon", after_goal=True, excluded=True),
    Achievement("Achievement: Finish on Max Difficulty", "FINISH_GAME_DIFF_MAX", "Moon",
                after_goal=True, excluded=True),
    Achievement("Achievement: Finish on Max Difficulty with S Rank", "FINISH_GAME_DIFF_MAX_RANK_S", "Moon",
                after_goal=True, excluded=True),
    Achievement("Achievement: Finish with Buddybot", "FINISH_GAME_BUDDYBOT", "Moon", ("Buddy Bot",),
                after_goal=True),
)
# Left out on purpose: BROBOT_JOIN, BROBOT_REBOOTED and FINISH_GAME_MULTI need co-op.

# Tiered stat achievements (ERankStatAchievement Bronze / Silver / Gold).
GRIND_STATS = (
    ("Gadgets Unlocked", "GADGET_UNLOCK"),
    ("Data Logs Unlocked", "LOG_UNLOCK"),
    ("Boss Takedowns", "BOSS_TAKEDOWN"),
    ("Crystals Unlocked", "CRYSTAL_UNLOCK"),
    ("Power Cells Gathered", "POWERCELL_GATHER"),
    ("Wrenches Gathered", "WRENCH_GATHER"),
    ("Damage Dealt", "DAMAGE_DEALT"),
    ("Enemies Destroyed", "ENEMY_DESTROY"),
)
GRIND_ACHIEVEMENTS = tuple(
    Achievement(f"Achievement: {label} ({tier})", f"{game_id}:{tier.upper()}", "Canyon", excluded=True)
    for label, game_id in GRIND_STATS
    for tier in ("Bronze", "Silver", "Gold")
)

ENDLESS_ACHIEVEMENTS = (
    Achievement("Achievement: Endless Death", "ENDLESS_DEATH", ENDLESS),
    Achievement("Achievement: Endless Mutator", "ENDLESS_MUTATOR", ENDLESS),
    Achievement("Achievement: Endless Upgrade", "ENDLESS_UPGRADE", ENDLESS),
    Achievement("Achievement: Endless Perks", "ENDLESS_PERKS", ENDLESS),
)
# ENDLESS_UNLOCK is not a check: it would fire when the Endless Mode item arrives.

# Compendium cards (Dominic, 2026-12-02): every card is its own item and its own check, both named
# "<name> Card". A received card is only announced and joins the compendium once found (Dominic, test 29:
# received items never send checks, and the game only drops cards the player doesn't have).
def weapon_card_name(row: str) -> str:
    return f"{WEAPONS[row][0]} Card"


def enemy_card_name(row: str) -> str:
    return f"{ENEMIES[row][0]} Card"


# Buddy Bot's weapon card can't be earned: picking him up swaps him for another weapon (Dominic's rule).
WEAPON_CARD_CHECK_ROWS = tuple(row for row in WEAPONS if row != "BuddyBot")
# Weapons the game never drops, and the item each one needs (every class but Superbot starts with HandGun).
SPECIAL_WEAPON_CARD_NEEDS = {"Shovel": "Shovel", "LaserSword": "Captain Mc Slice"}
# A boss's card drops the first time it is beaten, which is the boss check; boss cards are never items.
ENEMY_CARD_ITEM_ROWS = tuple(row for row, (_, boss, _) in ENEMIES.items() if not boss)
# DT_Levels rows in the enemy lists -> stages of the world. Road_1 is the level the mod reports for the
# Road (test 5), though the enemy lists never name the Ruins: UNCONFIRMED which of the two it is, so an
# enemy listed there needs both.
ENEMY_STAGE_ROWS = {
    "Canyon": ("Canyon",),
    "Canyon_Corrupt": (),  # Hidden Gulch: Endless only
    "Oasis": ("Oasis",),
    "Road_1": ("Ruins",),
    "Mines": ("Quarry",),
    "Quarry_Corrupt": ("Quarry Corrupted",),
    "Ruins_Corrupt": ("Ruins Corrupted",),
    "Fields": ("Fields",),
    "Fields_Corrupt": ("Fields Corrupted",),
    "Purification_Water_0": ("Water",),
    "Purification_Water_1": ("Water",),
    "Purification_Water_Corrupted": ("Water Corrupted",),
    "Energy_Electrical": ("Electrical",),
    "Electrical_Corrupt": ("Electrical Corrupted",),
    "City": ("City",),
    "BuggedCity": ("Bugged City",),
    "Nasa": ("Nasa",),
    "Moon": ("Moon",),
}
FINAL_BOSS_CARD = "Iris2"  # drops when the goal is beaten

# Boss checks, one per boss (Dominic, test 37: Oasis, Quarry and the Ruins all draw from one pool, so a check per
# stage said little). DT_Acts boss pools and DT_Levels boss tiles (read 2026-12-06): the Act 1 pool for the
# Oasis, Quarry and Ruins boss tiles, Act 2's for the Energy Center, Act 3's for District XIII and Harmony Square,
# and the Pit and Fusion Core have their own. A boss's enemy card drops the first time it is beaten, so the
# card is the check. IRIS (the Moon) is the goal. Billy Boom is in the Act 1 pool (UNCONFIRMED when he shows up).
BOSS_CHECKS: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("Mole", ("Oasis", "Quarry", "Ruins")),
    ("Tower", ("Oasis", "Quarry", "Ruins")),
    ("BoomBoss", ("Oasis", "Quarry", "Ruins")),
    ("Moskito", ("Quarry Corrupted",)),
    ("Caterpillar", ("Electrical",)),
    ("DiscoBall", ("Electrical",)),
    ("Duke", ("Electrical Corrupted",)),
    ("Beetle", ("Bugged City", "Nasa")),
    ("Printer", ("Bugged City", "Nasa")),
)
BOSS_CHECK_ROWS = tuple(row for row, _ in BOSS_CHECKS)


# ---------------------------------------------------------------------------
# ID tables
# ---------------------------------------------------------------------------

@dataclass
class _IdAllocator:
    base: int
    table: dict[str, int] = field(default_factory=dict)

    def block(self, offset: int, names: tuple[str, ...] | list[str]) -> None:
        for index, name in enumerate(names):
            if name is None:  # a retired ID
                continue
            assert name not in self.table, f"duplicate name {name}"
            self.table[name] = self.base + offset + index


_items = _IdAllocator(BASE_ID)
_items.block(0, [POWER_CRYSTAL])
_items.block(100, list(GADGETS))
_items.block(200, list(KEY_ID_SLOTS))
_items.block(300, [f"Class: {c}" for c in CLASSES])
_items.block(400, [f"Basecamp: {u}" for u, _ in BASECAMP_UPGRADES])
_items.block(500, [f"Basecamp: {n}" for n in BASECAMP_NPCS])
_items.block(600, [ENDLESS_MODE])
_items.block(700, list(SPECIAL_WEAPONS))
_items.block(800, list(QUEST_ITEMS))
# 900-902 were the unnamed Data Log, Weapon Card and Enemy Card (before 2026-12-03).
_items.block(903, list(PICKUP_FILLER))
_items.block(1000, list(TRAPS))
_items.block(1100, [weapon_card_name(row) for row in WEAPONS])
_items.block(1200, [enemy_card_name(row) for row in ENEMIES])  # boss cards reserved, never items
_items.block(1300, [data_log_item_name(row) for row in DATA_LOG_ROWS])
ITEM_NAME_TO_ID = _items.table


def stage_entry_name(stage: str) -> str:
    return f"Enter {STAGE_DISPLAY_NAMES[stage]}"


def boss_location_name(boss: str) -> str:
    return f"Defeat {boss}"


def boss_card_location_name(row: str) -> str:
    return f"Defeat {ENEMIES[row][0]}"


def crystal_location_name(stage: str) -> str:
    return f"{STAGE_DISPLAY_NAMES[stage]} Power Crystal"


def basecamp_purchase_names(upgrade: str, levels: int) -> list[str]:
    if levels == 1:
        return [f"Basecamp Purchase: {upgrade}"]
    return [f"Basecamp Purchase: {upgrade} {level}" for level in range(1, levels + 1)]


def _purchase_id_slots(upgrade: str, levels: int) -> list[str]:
    # One name per DT_MetaRewards level, in ID order. The tiers on the board take their real names
    # (an upgrade with one tier on the board drops the number), the rest keep their old ones.
    names = basecamp_purchase_names(upgrade, levels)
    board = BOARD_LEVELS.get(upgrade, levels)
    if board:
        names[:board] = basecamp_purchase_names(upgrade, board)
    return names


# Every purchase name that has an ID, including the retired ones.
BASECAMP_PURCHASE_LOCATIONS = [
    name for upgrade, levels in BASECAMP_UPGRADES for name in _purchase_id_slots(upgrade, levels)
] + [f"Basecamp Purchase: Gadget Bundle {i}" for i in range(1, GADGET_BUNDLE_COUNT + 1)]
# The purchases a seed has: the tiers on the board.
AVAILABLE_PURCHASE_LOCATIONS = [
    name for upgrade, levels in AVAILABLE_UPGRADES for name in basecamp_purchase_names(upgrade, levels)
]


_locations = _IdAllocator(BASE_ID)
_locations.block(0, [s and stage_entry_name(s) for s in STAGE_ID_SLOTS])
_locations.block(100, [boss_location_name(b) for b, _ in BOSSES])  # retired 2026-12-06 (per-stage checks)
_locations.block(120, [boss_card_location_name(row) for row, _ in BOSS_CHECKS])
_locations.block(200, [crystal_location_name(s) for s in POWER_CRYSTAL_STAGES])
_locations.block(300, [f"Find Gadget: {g}" for g in LEVEL_GADGETS])
_locations.block(400, [key and f"Find {key}" for key in KEY_ID_SLOTS])
_locations.block(500, [f"Class Unlock Spot: {c}" for c in UNLOCKABLE_CLASSES])
_locations.block(600, [f"Quest: {q}" for q in NPC_QUESTS])
_locations.block(700, BASECAMP_PURCHASE_LOCATIONS)
_locations.block(1000, [a.name for a in CLASS_ACHIEVEMENTS])
_locations.block(1100, [a.name for a in STAT_ACHIEVEMENTS])
_locations.block(1200, [a.name for a in MISC_ACHIEVEMENTS])
_locations.block(1300, [a.name for a in GRIND_ACHIEVEMENTS])
_locations.block(1400, [a.name for a in ENDLESS_ACHIEVEMENTS])
_locations.block(2000, [data_log_location_name(row) for row in DATA_LOG_ROWS])
# 2100-2299 were the counted card checks ("Weapon Card 1" ...) before 2026-12-03.
_locations.block(2300, [f"Find {item}" for item in QUEST_ITEMS])
_locations.block(2400, [weapon_card_name(row) for row in WEAPONS])  # BuddyBot's slot unused
_locations.block(2500, [enemy_card_name(row) for row in ENEMIES])
LOCATION_NAME_TO_ID = _locations.table

# Where each key is picked up (logic_verify, 2026-12-03: DT_LootBundles, level tiles, test logs).
KEY_SPOT_REGIONS = {
    "Ruins Key": "Oasis",  # DT_LootBundles SasOasis, test logs
    "Quarry Key": "Fields",  # Fields SAS (SasField), test logs
    "Tech Room Key": "Ruins",  # Road_1 secret side tile (RoadCasse), test logs
    "Tech Lab Key": "Water",  # Aqua Station start (StartWater); Dominic: only when entered from Doom Gardens
    "Fusion Core Key": "Electrical",  # inside the Tech Lab (test logs: picked up in Energy_Electrical)
    "Art Gallery Ticket": "Electrical",  # Energy Center start tile (StartElectrical)
    "Stadium Ticket": "Water Corrupted",  # Waste Station start tile (StartWaterCorrupted)
    "Cinema Ticket": "Quarry Corrupted",  # the Pit, after its boss (BossQuarryCorrupted)
}
# Items a key's pickup needs besides its region.
KEY_FIND_REQUIRES: dict[str, tuple[str, ...]] = {
    "Tech Lab Key": ("Tech Room Key",),  # Aqua Station entered from Doom Gardens
    "Fusion Core Key": (TECH_LAB_KEY,),
}

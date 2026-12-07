from __future__ import annotations

from typing import TYPE_CHECKING

from BaseClasses import Location, LocationProgressType

from . import data
from .items import RoboquestItem

if TYPE_CHECKING:
    from .world import RoboquestWorld

LOCATION_NAME_TO_ID = data.LOCATION_NAME_TO_ID

LOCATION_NAME_GROUPS = {
    "Stage Entries": {data.stage_entry_name(s) for s in data.ENTRY_STAGES},
    "Bosses": {data.boss_card_location_name(row) for row in data.BOSS_CHECK_ROWS},
    "Power Crystals": {data.crystal_location_name(s) for s in data.POWER_CRYSTAL_STAGES},
    "Gadgets": {f"Find Gadget: {g}" for g in data.LEVEL_GADGETS},
    "Quest Items": {f"Find {item}" for item in data.QUEST_ITEMS},
    "Basecamp": set(data.AVAILABLE_PURCHASE_LOCATIONS),
    "Data Logs": {data.data_log_location_name(row) for row in data.DATA_LOG_CHECK_ROWS},
    "Weapon Cards": {data.weapon_card_name(row) for row in data.WEAPON_CARD_CHECK_ROWS},
    "Enemy Cards": {data.enemy_card_name(row) for row in data.ENEMIES},
    "Achievements": {
        a.name
        for group in (
            data.CLASS_ACHIEVEMENTS,
            data.STAT_ACHIEVEMENTS,
            data.MISC_ACHIEVEMENTS,
            data.GRIND_ACHIEVEMENTS,
            data.ENDLESS_ACHIEVEMENTS,
        )
        for a in group
    },
}


class RoboquestLocation(Location):
    game = data.GAME_NAME


def _add(world: RoboquestWorld, region_name: str, names: list[str]) -> list[RoboquestLocation]:
    region = world.get_region(region_name)
    created = [RoboquestLocation(world.player, name, LOCATION_NAME_TO_ID[name], region) for name in names]
    region.locations += created
    return created


def enabled_achievements(world: RoboquestWorld) -> list[data.Achievement]:
    options = world.options
    achievements: list[data.Achievement] = []
    if options.class_achievements:
        achievements += data.CLASS_ACHIEVEMENTS
    if options.stat_achievements:
        achievements += data.STAT_ACHIEVEMENTS
    if options.misc_achievements:
        achievements += data.MISC_ACHIEVEMENTS
    if options.grind_achievements:
        achievements += data.GRIND_ACHIEVEMENTS
    if options.endless_mode:
        achievements += data.ENDLESS_ACHIEVEMENTS
    return achievements


def create_all_locations(world: RoboquestWorld) -> None:
    create_vanilla_item_spots(world)
    create_optional_locations(world)
    create_events(world)


def create_vanilla_item_spots(world: RoboquestWorld) -> None:
    """Wherever a randomized item normally comes from. Always on."""
    for stage in data.POWER_CRYSTAL_STAGES:
        _add(world, stage, [data.crystal_location_name(stage)])

    # UNCONFIRMED region: level gadgets, class unlocks and quests are placed in sphere-1 regions until
    # the level data says where they really are.
    _add(world, "Nasa", [f"Find Gadget: {data.GRAPPLING_HOOK}"])  # Harmony Square's Superbot cave (SuperBotCave)
    _add(world, "Canyon", ["Find Gadget: Explorer Slippers"])
    for key, region in data.KEY_SPOT_REGIONS.items():
        _add(world, region, [f"Find {key}"])
    class_regions = {"Ranger": "Oasis", "Superbot": "Moon"}  # Ranger: the Hidden Sanctuary next to Johnny
    start = data.CLASSES[world.options.starting_class.value]
    for c in data.UNLOCKABLE_CLASSES:
        if c != start:  # Dominic (2026-12-07): the starting class's spot is no check, it is owned from the start
            _add(world, class_regions.get(c, "Canyon"), [f"Class Unlock Spot: {c}"])
    for item, (_, region) in data.QUEST_ITEMS.items():
        _add(world, region, [f"Find {item}"])
    for quest in data.NPC_QUESTS:
        _add(world, data.QUEST_REGIONS.get(quest, data.BASECAMP), [f"Quest: {quest}"])
    _add(world, data.BASECAMP, data.AVAILABLE_PURCHASE_LOCATIONS)


def create_optional_locations(world: RoboquestWorld) -> None:
    options = world.options

    if options.stage_entry_checks:
        for stage in data.ENTRY_STAGES:
            _add(world, stage, [data.stage_entry_name(stage)])

    if options.boss_checks:
        # A boss that one stage has is in that stage; one drawn from a pool is wherever it may come up (rules.py).
        for row, stages in data.BOSS_CHECKS:
            _add(world, stages[0] if len(stages) == 1 else data.BASECAMP, [data.boss_card_location_name(row)])

    for achievement in enabled_achievements(world):
        (location,) = _add(world, achievement.region, [achievement.name])
        if achievement.excluded:
            location.progress_type = LocationProgressType.EXCLUDED

    if data_logs_randomized(world):
        for row in data.DATA_LOG_CHECK_ROWS:
            _add(world, data.data_log_region(row), [data.data_log_location_name(row)])

    if options.weapon_cards:
        # A weapon's card is earned by kills with it, so it is where the weapon drops: LootLevel 2 weapons
        # only from Act 2 on.
        for row in data.WEAPON_CARD_CHECK_ROWS:
            region = data.ACT_2_START if data.WEAPONS[row][1] >= 2 else "Canyon"
            _add(world, region, [data.weapon_card_name(row)])
    if options.enemy_cards:
        # An enemy's card needs one of the stages it appears in (rules.py).
        _add(world, data.BASECAMP, [data.enemy_card_name(row) for row in enemy_card_check_rows(world)])


def enemy_card_check_rows(world: RoboquestWorld) -> tuple[str, ...]:
    # With boss checks on, a boss's card is its boss check (the card drops when it is first beaten).
    if world.options.boss_checks:
        return tuple(row for row in data.ENEMIES if row not in data.BOSS_CHECK_ROWS)
    return tuple(data.ENEMIES)


def data_logs_randomized(world: RoboquestWorld) -> bool:
    # Dominic (2026-12-07): one option makes the logs both items and checks; off, they stay as in the game.
    return bool(world.options.data_logs)


def create_events(world: RoboquestWorld) -> None:
    # The goal: beating the Moon boss. Its rule (all Power Crystals) is set in rules.py.
    world.get_region("Moon").add_event(
        data.FINAL_BOSS_EVENT, data.VICTORY, location_type=RoboquestLocation, item_type=RoboquestItem
    )

from __future__ import annotations

from typing import TYPE_CHECKING

from BaseClasses import Location, LocationProgressType

from . import data
from .items import RoboquestItem

if TYPE_CHECKING:
    from .world import RoboquestWorld

LOCATION_NAME_TO_ID = data.LOCATION_NAME_TO_ID

LOCATION_NAME_GROUPS = {
    "Stage Entries": {data.stage_entry_name(s.name) for s in data.STAGES},
    "Bosses": {data.boss_location_name(b) for b, _ in data.BOSSES},
    "Power Crystals": {data.crystal_location_name(s) for s in data.POWER_CRYSTAL_STAGES},
    "Gadgets": {f"Find Gadget: {g}" for g in data.LEVEL_GADGETS},
    "Quest Items": {f"Find {item}" for item in data.QUEST_ITEMS},
    "Basecamp": set(data.AVAILABLE_PURCHASE_LOCATIONS),
    "Data Logs": {data.data_log_location_name(row) for row in data.DATA_LOG_ROWS},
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
    _add(world, "Canyon", [f"Find Gadget: {g}" for g in data.LEVEL_GADGETS])
    for key, region in data.KEY_SPOT_REGIONS.items():
        _add(world, region, [f"Find {key}"])
    _add(world, "Canyon", [f"Class Unlock Spot: {c}" for c in data.UNLOCKABLE_CLASSES])
    for item, (_, region) in data.QUEST_ITEMS.items():
        _add(world, region, [f"Find {item}"])
    for quest in data.NPC_QUESTS:
        _add(world, data.QUEST_REGIONS.get(quest, data.BASECAMP), [f"Quest: {quest}"])
    _add(world, data.BASECAMP, data.AVAILABLE_PURCHASE_LOCATIONS)


def create_optional_locations(world: RoboquestWorld) -> None:
    options = world.options

    if options.stage_entry_checks:
        for stage in data.STAGES:
            _add(world, stage.name, [data.stage_entry_name(stage.name)])

    if options.boss_checks:
        for boss, stage in data.BOSSES:
            _add(world, stage, [data.boss_location_name(boss)])

    for achievement in enabled_achievements(world):
        (location,) = _add(world, achievement.region, [achievement.name])
        if achievement.excluded:
            location.progress_type = LocationProgressType.EXCLUDED

    if options.data_log_checks:
        for row in data.DATA_LOG_ROWS:
            _add(world, data.data_log_region(row), [data.data_log_location_name(row)])

    if options.card_checks:
        card_locations = _add(world, "Canyon", [f"Weapon Card {i + 1}" for i in range(data.WEAPON_CARD_COUNT)])
        card_locations += _add(world, "Canyon", [f"Enemy Card {i + 1}" for i in range(data.ENEMY_CARD_COUNT)])
        # A received card counts for the card checks, so a card item on a card check would send the next
        # check by itself, which can hold another card (test 20: one card found unlocked seven).
        player = world.player
        for location in card_locations:
            location.item_rule = lambda item, player=player: not (item.player == player and item.name in data.CARD_FILLER)


def create_events(world: RoboquestWorld) -> None:
    # The goal: beating the Moon boss. Its rule (all Power Crystals) is set in rules.py.
    world.get_region("Moon").add_event(
        data.FINAL_BOSS_EVENT, data.VICTORY, location_type=RoboquestLocation, item_type=RoboquestItem
    )

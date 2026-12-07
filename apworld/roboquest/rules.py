from __future__ import annotations

from typing import TYPE_CHECKING

from rule_builder.rules import (
    And, CanReachRegion, Has, HasAll, HasAllCounts, HasAny, HasFromListUnique, Or, Rule, True_,
)

from . import data
from .items import class_item_name, classes_goal, crystals_goal, starting_class_name
from .locations import data_logs_randomized, enabled_achievements, enemy_card_check_rows
from .regions import all_connections, entrance_name

if TYPE_CHECKING:
    from .world import RoboquestWorld

def set_all_rules(world: RoboquestWorld) -> None:
    set_all_entrance_rules(world)
    set_all_location_rules(world)
    set_completion_condition(world)


def set_all_entrance_rules(world: RoboquestWorld) -> None:
    # A stage with a vanilla unlock condition needs its unlock item; every other stage is open.
    for from_name, to_name in all_connections(world):
        stage = data.STAGES_BY_NAME.get(to_name)
        if stage is None:
            continue
        needs = ((stage.unlock,) if stage.unlock else ()) + data.STAGE_REQUIRES.get(to_name, ())
        if needs:
            world.set_rule(world.get_entrance(entrance_name(from_name, to_name)), HasAll(*needs))

    if world.options.endless_mode:
        world.set_rule(world.get_entrance(entrance_name(data.BASECAMP, data.ENDLESS)), Has(data.ENDLESS_MODE))

    # Grappling Hook and Jetpack are progression but don't gate anything yet: which secret areas
    # need them has to come from playtesting.


def requirement_rule(world: RoboquestWorld, requires: tuple[str, ...]) -> Rule:
    """Turns a data.py requirement list into a rule. Class names become class items."""
    starting_class = starting_class_name(world)
    item_names = [
        class_item_name(name) if name in data.CLASSES else name
        for name in requires
        if name != starting_class
    ]
    return HasAll(*item_names) if item_names else True_()


def goal_rule(world: RoboquestWorld) -> Rule:
    rule: Rule = True_()
    if classes_goal(world):
        # The starting class is one of them; the others have to be received.
        starting_class = starting_class_name(world)
        others = [class_item_name(c) for c in data.CLASSES if c != starting_class]
        if world.options.required_classes.value > 1:
            rule = rule & HasFromListUnique(*others, count=world.options.required_classes.value - 1)
    if crystals_goal(world):
        rule = rule & Has(data.POWER_CRYSTAL, count=world.options.required_power_crystals.value)
    return rule


def late_game_rule(world: RoboquestWorld) -> Rule:
    return (
        HasAll(*data.EARLY_UNLOCK_ITEMS, data.GRAPPLING_HOOK, data.JETPACK)
        & HasFromListUnique(*data.GADGETS, count=world.options.late_game_gadgets.value)
    )


def enemy_card_rule(stage_rows: tuple[str, ...]) -> Rule:
    # Any one stage the enemy appears in (a DT_Levels row that may be one of two stages needs both).
    options = []
    for stage_row in stage_rows:
        stages = data.ENEMY_STAGE_ROWS[stage_row]
        reach = [CanReachRegion(stage) for stage in stages]
        options.append(reach[0] if len(reach) == 1 else And(*reach))
    return options[0] if len(options) == 1 else Or(*options)


def set_all_location_rules(world: RoboquestWorld) -> None:
    can_beat_game = goal_rule(world)
    for achievement in enabled_achievements(world):
        rule = requirement_rule(world, achievement.requires)
        if achievement.game_id == "BASECAMP_FULL":
            rule = HasAllCounts({f"Basecamp: {u}": levels for u, levels in data.AVAILABLE_UPGRADES})
        # after_goal: beating the final boss, which needs only the Moon (its region); the Power Crystals only
        # make the fight easier (Dominic, 2026-12-03).
        world.set_rule(world.get_location(achievement.name), rule)

    world.set_rule(world.get_location(data.FINAL_BOSS_EVENT), can_beat_game)

    # An NPC takes its quest item (the quest Blueprint asks for it).
    for item, (quest, _) in data.QUEST_ITEMS.items():
        world.set_rule(world.get_location(f"Quest: {quest}"), Has(item))
        if item in data.QUEST_ITEM_REQUIRES:
            world.set_rule(world.get_location(f"Find {item}"), HasAll(*data.QUEST_ITEM_REQUIRES[item]))

    if world.options.weapon_cards:
        for row, item in data.SPECIAL_WEAPON_CARD_NEEDS.items():
            world.set_rule(world.get_location(data.weapon_card_name(row)), Has(item))
    if world.options.enemy_cards:
        for row in enemy_card_check_rows(world):
            rule = enemy_card_rule(data.ENEMIES[row][2])
            world.set_rule(world.get_location(data.enemy_card_name(row)), rule)

    if world.options.boss_checks:
        for row, stages in data.BOSS_CHECKS:
            if len(stages) > 1:
                rule = Or(*(CanReachRegion(stage) for stage in stages))
                world.set_rule(world.get_location(data.boss_card_location_name(row)), rule)

    for quest, needs in data.QUEST_REQUIRES.items():
        world.set_rule(world.get_location(f"Quest: {quest}"), HasAll(*needs))
    for key, needs in data.KEY_FIND_REQUIRES.items():
        world.set_rule(world.get_location(f"Find {key}"), HasAll(*needs))
    for gadget, needs in data.GADGET_FIND_REQUIRES.items():
        world.set_rule(world.get_location(f"Find Gadget: {gadget}"), HasAll(*needs))
    superbot = (
        HasAll(*data.SUPERBOT_NEEDS)
        & HasAny(*data.SUPERBOT_NEEDS_ONE_OF)
        & Has(data.POWER_CRYSTAL, count=data.POWER_CRYSTAL_COUNT)
    )
    for name in data.SUPERBOT_LOCATIONS:
        world.set_rule(world.get_location(name), superbot)

    if data_logs_randomized(world):
        for row, needs in data.DATA_LOG_REQUIRES.items():
            world.set_rule(world.get_location(data.data_log_location_name(row)), HasAll(*needs))
    for quest, count in data.PAPY_PAWN_LOGS.items():
        # Papy Pawn counts the logs picked up (they are never items): every stage that holds logs. Only 5 of
        # the 51 need an item, so that is always at least 35 (strict, but always enough).
        regions = sorted({data.data_log_region(row) for row in data.DATA_LOG_CHECK_ROWS})
        rule = True_() if count <= 5 else And(*(CanReachRegion(region) for region in regions))
        world.set_rule(world.get_location(f"Quest: {quest}"), rule)

    if world.options.late_game_logic:
        for name in data.LATE_LOCATIONS:
            world.set_rule(world.get_location(name), late_game_rule(world))


def set_completion_condition(world: RoboquestWorld) -> None:
    world.set_completion_rule(Has(data.VICTORY))

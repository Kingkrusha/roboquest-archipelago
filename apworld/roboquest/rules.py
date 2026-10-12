from __future__ import annotations

from typing import TYPE_CHECKING

from rule_builder.rules import Has, HasAll, HasAllCounts, HasFromListUnique, Rule, True_

from worlds.generic.Rules import add_item_rule

from . import data, items
from .items import class_item_name, classes_goal, starting_class_name
from .locations import enabled_achievements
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
        if stage is not None and stage.unlock is not None:
            world.set_rule(world.get_entrance(entrance_name(from_name, to_name)), Has(stage.unlock))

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
    if classes_goal(world):
        # The starting class is one of them; the others have to be received.
        starting_class = starting_class_name(world)
        others = [class_item_name(c) for c in data.CLASSES if c != starting_class]
        return HasFromListUnique(*others, count=world.options.required_classes.value - 1)
    return Has(data.POWER_CRYSTAL, count=world.options.required_power_crystals.value)


def late_game_rule() -> Rule:
    return (
        HasAll(*data.EARLY_UNLOCK_ITEMS, data.GRAPPLING_HOOK, data.JETPACK)
        & HasFromListUnique(*data.GADGETS, count=data.LATE_GADGET_COUNT)
    )


def set_item_placement_rules(world: RoboquestWorld) -> None:
    """Early unlocks only at early checks; the Superbot class only at late game puzzles."""
    player = world.player
    early = set(data.EARLY_LOCATIONS)
    late = set(data.LATE_LOCATIONS)
    superbot = items.class_item_name("Superbot")
    for location in world.multiworld.get_locations(player):
        forbidden: set[str] = set()
        if location.name not in early:
            forbidden |= set(data.EARLY_UNLOCK_ITEMS)
        if location.name not in late or location.name in (
            "Class Unlock Spot: Superbot",
            "Quest: Superbot",
        ):
            forbidden.add(superbot)
        if forbidden and location.address is not None:
            add_item_rule(
                location,
                lambda item, forbidden=forbidden: item.player != player or item.name not in forbidden,
            )


def set_all_location_rules(world: RoboquestWorld) -> None:
    can_beat_game = goal_rule(world)
    for achievement in enabled_achievements(world):
        rule = requirement_rule(world, achievement.requires)
        if achievement.game_id == "BASECAMP_FULL":
            rule = HasAllCounts({f"Basecamp: {u}": levels for u, levels in data.AVAILABLE_UPGRADES})
        if achievement.after_goal:
            rule = rule & can_beat_game
        world.set_rule(world.get_location(achievement.name), rule)

    world.set_rule(world.get_location(data.FINAL_BOSS_EVENT), can_beat_game)

    for name in data.LATE_LOCATIONS:
        world.set_rule(world.get_location(name), late_game_rule())
    set_item_placement_rules(world)


def set_completion_condition(world: RoboquestWorld) -> None:
    world.set_completion_rule(Has(data.VICTORY))

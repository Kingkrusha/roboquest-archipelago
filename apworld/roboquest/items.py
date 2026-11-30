from __future__ import annotations

from typing import TYPE_CHECKING

from BaseClasses import Item, ItemClassification

from . import data

if TYPE_CHECKING:
    from .world import RoboquestWorld

ITEM_NAME_TO_ID = data.ITEM_NAME_TO_ID

PROGRESSION_ITEMS = {
    data.GRAPPLING_HOOK, data.JETPACK, data.ENDLESS_MODE, *data.STAGE_UNLOCK_ITEMS, *data.QUEST_ITEMS,
}
FILLER_ITEMS = set(data.COMPENDIUM_FILLER) | set(data.PICKUP_FILLER)

ITEM_NAME_GROUPS = {
    "Power Crystals": {data.POWER_CRYSTAL},
    "Gadgets": set(data.GADGETS),
    "Stage Unlocks": set(data.STAGE_UNLOCK_ITEMS),
    "Classes": {f"Class: {c}" for c in data.CLASSES},
    "Basecamp Upgrades": {f"Basecamp: {u}" for u, _ in data.AVAILABLE_UPGRADES},
    "Basecamp NPCs": {f"Basecamp: {n}" for n in data.BASECAMP_NPCS},
    "Special Weapons": set(data.SPECIAL_WEAPONS),
    "Quest Items": set(data.QUEST_ITEMS),
    "Traps": set(data.TRAPS),
}


class RoboquestItem(Item):
    game = data.GAME_NAME


def class_item_name(class_name: str) -> str:
    return f"Class: {class_name}"


def starting_class_name(world: RoboquestWorld) -> str:
    return data.CLASSES[world.options.starting_class.value]


def classes_goal(world: RoboquestWorld) -> bool:
    return world.options.goal in (world.options.goal.option_classes, world.options.goal.option_both)


def crystals_goal(world: RoboquestWorld) -> bool:
    return world.options.goal in (world.options.goal.option_power_crystals, world.options.goal.option_both)


def get_classification(world: RoboquestWorld, name: str) -> ItemClassification:
    if name == data.POWER_CRYSTAL:
        if not crystals_goal(world):
            return ItemClassification.useful
        if world.options.required_power_crystals < data.POWER_CRYSTAL_COUNT:
            # Not every crystal is needed, so don't let progression balancing push them early.
            return ItemClassification.progression_skip_balancing
        return ItemClassification.progression
    if name.startswith("Class: ") and classes_goal(world):
        return ItemClassification.progression
    if name in PROGRESSION_ITEMS:
        return ItemClassification.progression
    if world.options.late_game_logic and (name in data.EARLY_UNLOCK_ITEMS or name in data.GADGETS):
        # The late game puzzles need them (rules.py late_game_rule).
        return ItemClassification.progression | ItemClassification.useful
    if name in data.TRAPS:
        return ItemClassification.trap
    if name in FILLER_ITEMS:
        return ItemClassification.filler
    if name.startswith("Class: ") and world.options.class_achievements:
        # Finishing the game with each class is a check, so the classes gate checks.
        return ItemClassification.progression | ItemClassification.useful
    if name in {needed for needs in data.QUEST_ITEM_REQUIRES.values() for needed in needs}:
        # A quest item's pickup is behind it (Buddy Bot: the Swim Trunks).
        return ItemClassification.progression | ItemClassification.useful
    if name == "Buddy Bot" and world.options.misc_achievements:
        # "Finish with Buddybot" needs it.
        return ItemClassification.progression | ItemClassification.useful
    if name in ITEM_NAME_GROUPS["Basecamp Upgrades"] and world.options.misc_achievements:
        # "Full Basecamp" needs every upgrade.
        return ItemClassification.progression | ItemClassification.useful
    return ItemClassification.useful


def create_item_with_correct_classification(world: RoboquestWorld, name: str) -> RoboquestItem:
    return RoboquestItem(name, get_classification(world, name), ITEM_NAME_TO_ID[name], world.player)


def filler_pool(world: RoboquestWorld) -> tuple[str, ...]:
    options = world.options
    pool: tuple[str, ...] = ()
    if options.wrench_filler:
        pool += ("Wrench",)
    if options.power_cell_filler:
        pool += ("Power Cells",)
    if options.random_item_filler:
        pool += ("Random Item",)
    if options.data_log_filler:
        pool += ("Data Log",)
    if options.card_filler:
        pool += data.CARD_FILLER
    return pool or ("Wrench",)  # every filler type off: Wrenches


def card_item_caps(world: RoboquestWorld) -> dict[str, int]:
    # A received card can't be found any more, so the card items leave enough cards to find for every
    # card check (and never more than the game has to give).
    weapon_checks = enemy_checks = 0
    if world.options.card_checks:
        from .locations import card_check_counts

        weapon_checks, enemy_checks = card_check_counts(world)
    return {
        "Weapon Card": max(0, data.WEAPON_CARD_TOTAL - weapon_checks),
        "Enemy Card": max(0, data.ENEMY_CARD_TOTAL - data.BOSS_CARD_COUNT - enemy_checks),
    }


def cap_card_items(world: RoboquestWorld, names: list[str]) -> list[str]:
    caps = card_item_caps(world)
    others = [name for name in filler_pool(world) if name not in data.CARD_FILLER] or ["Wrench"]
    counts = {name: 0 for name in caps}
    result = []
    for name in names:
        if name in caps:
            counts[name] += 1
            if counts[name] > caps[name]:
                name = world.random.choice(others)
        result.append(name)
    return result


def trap_weights(world: RoboquestWorld) -> dict[str, int]:
    options = world.options
    return {
        "Stun Trap": options.stun_trap_weight.value,
        "Blind Trap": options.blind_trap_weight.value,
        "Hack Trap": options.hack_trap_weight.value,
        "Corrupted Item Trap": options.corrupted_item_trap_weight.value,
    }


def trap_names(world: RoboquestWorld, filler_count: int) -> list[str]:
    # trap_percentage of the filler slots become traps, each picked by its weight.
    weights = {name: weight for name, weight in trap_weights(world).items() if weight > 0}
    count = filler_count * world.options.trap_percentage.value // 100
    if not weights or count <= 0:
        return []
    return world.random.choices(list(weights), weights=list(weights.values()), k=count)


def get_random_filler_item_name(world: RoboquestWorld) -> str:
    return world.random.choice(filler_pool(world))


def create_all_items(world: RoboquestWorld) -> None:
    starting_class = starting_class_name(world)
    if starting_class != data.STARTING_CLASS:
        # Guardian is the vanilla starter; any other starting class is handed out up front.
        world.push_precollected(world.create_item(class_item_name(starting_class)))

    names: list[str] = [data.POWER_CRYSTAL] * data.POWER_CRYSTAL_COUNT
    names += data.GADGETS
    names += data.STAGE_UNLOCK_ITEMS
    names += [class_item_name(c) for c in data.UNLOCKABLE_CLASSES if c != starting_class]
    if starting_class != data.STARTING_CLASS:
        # Guardian is no longer free, so it joins the pool instead.
        names.append(class_item_name(data.STARTING_CLASS))
    for upgrade, levels in data.AVAILABLE_UPGRADES:
        names += [f"Basecamp: {upgrade}"] * levels
    names += [f"Basecamp: {n}" for n in data.BASECAMP_NPCS]
    names += data.SPECIAL_WEAPONS
    names += list(data.QUEST_ITEMS)
    if world.options.endless_mode:
        names.append(data.ENDLESS_MODE)

    itempool = [world.create_item(name) for name in names]

    unfilled = len(world.multiworld.get_unfilled_locations(world.player))
    assert len(itempool) <= unfilled, f"Roboquest: {len(itempool)} items but only {unfilled} locations"
    filler_count = unfilled - len(itempool)
    traps = trap_names(world, filler_count)
    itempool += [world.create_item(name) for name in traps]
    filler = cap_card_items(world, [world.get_filler_item_name() for _ in range(filler_count - len(traps))])
    itempool += [world.create_item(name) for name in filler]

    world.multiworld.itempool += itempool

from collections.abc import Mapping
from typing import Any

from worlds.AutoWorld import World

from . import data, items, locations, regions, rules, web_world
from . import options as roboquest_options


class RoboquestWorld(World):
    """
    Roboquest is a fast-paced roguelite FPS. Fight through procedurally generated stages across
    four acts with up to seven robot classes, collect the six Power Crystals, and take on the
    final boss on the Moon.
    """

    game = data.GAME_NAME
    web = web_world.RoboquestWebWorld()

    options_dataclass = roboquest_options.RoboquestOptions
    options: roboquest_options.RoboquestOptions

    location_name_to_id = locations.LOCATION_NAME_TO_ID
    item_name_to_id = items.ITEM_NAME_TO_ID
    item_name_groups = items.ITEM_NAME_GROUPS
    location_name_groups = locations.LOCATION_NAME_GROUPS

    origin_region_name = data.BASECAMP

    def generate_early(self) -> None:
        if self.options.early_basecamp_unlocks:
            # Archipelago's standard early items: placed in the first spheres, in any world.
            early = self.multiworld.early_items[self.player]
            for name in data.EARLY_UNLOCK_ITEMS:
                early[name] = early.get(name, 0) + 1

    def create_regions(self) -> None:
        regions.create_and_connect_regions(self)
        locations.create_all_locations(self)

    def set_rules(self) -> None:
        rules.set_all_rules(self)

    def create_items(self) -> None:
        items.create_all_items(self)

    def create_item(self, name: str) -> items.RoboquestItem:
        return items.create_item_with_correct_classification(self, name)

    def get_filler_item_name(self) -> str:
        return items.get_random_filler_item_name(self)

    def fill_slot_data(self) -> Mapping[str, Any]:
        slot_data = self.options.as_dict(
            "goal",
            "required_power_crystals",
            "required_classes",
            "required_difficulty",
            "wrench_filler_minimum",
            "wrench_filler_maximum",
            "power_cell_filler_minimum",
            "power_cell_filler_maximum",
            "pickup_min_rarity",
            "pickup_max_rarity",
            "boss_checks",
            "stage_entry_checks",
            "class_achievements",
            "stat_achievements",
            "misc_achievements",
            "grind_achievements",
            "data_log_checks",
            "card_checks",
            "endless_mode",
            "starting_class",
            "skip_tutorial",
            "wrench_multiplier",
            "s_rank_wrenches",
            "a_rank_wrenches",
            "boss_wrench_bonus",
            "enemy_card_drop_rate",
            "weapon_card_progression",
            "trap_duration",
            "death_link",
        )
        # Lets the mod map achievement checks to the game's own achievement IDs.
        slot_data["achievement_ids"] = {
            achievement.name: achievement.game_id for achievement in locations.enabled_achievements(self)
        }
        # Where each class item is, for the text on the locked classes in the basecamp.
        slot_data["class_locations"] = self.class_locations()
        slot_data["data_log_checks"] = int(locations.data_logs_randomized(self))
        # Dominic (test 34): logs and cards are checks only. Seeds without these keys had them as items when
        # their checks were on.
        slot_data["data_log_items"] = 0
        slot_data["card_items"] = 0
        return slot_data

    def class_locations(self) -> dict[str, dict[str, Any]]:
        class_items = {items.class_item_name(c): c for c in data.CLASSES}
        result: dict[str, dict[str, Any]] = {}
        for item in self.multiworld.precollected_items[self.player]:
            if item.name in class_items:
                result[class_items[item.name]] = {"start": True}
        for location in self.multiworld.get_filled_locations():
            item = location.item
            if item.player == self.player and item.name in class_items and location.address is not None:
                result[class_items[item.name]] = {
                    "location": location.name,
                    "player": self.multiworld.get_player_name(location.player),
                }
        return result

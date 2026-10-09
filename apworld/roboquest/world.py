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
            "required_power_crystals",
            "filler_type",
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
            "boss_wrench_bonus",
            "death_link",
        )
        # Lets the mod map achievement checks to the game's own achievement IDs.
        slot_data["achievement_ids"] = {
            achievement.name: achievement.game_id for achievement in locations.enabled_achievements(self)
        }
        return slot_data

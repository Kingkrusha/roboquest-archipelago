from .. import data
from .bases import RoboquestTestBase


class TestEverythingOn(RoboquestTestBase):
    options = {
        "misc_achievements": True,
        "grind_achievements": True,
        "card_checks": True,
        "endless_mode": True,
        "data_log_filler": False,
    }

    def test_endless_mode_item_exists(self) -> None:
        self.assertEqual(len(self.get_items_by_name(data.ENDLESS_MODE)), 1)

    def test_endless_achievements_need_endless_mode(self) -> None:
        self.assertAccessDependency([a.name for a in data.ENDLESS_ACHIEVEMENTS], [[data.ENDLESS_MODE]])

    def test_filler_is_pickups(self) -> None:
        filler = {item.name for item in self.multiworld.itempool if item.name in data.COMPENDIUM_FILLER}
        self.assertEqual(filler, set())


class TestDefaultFiller(RoboquestTestBase):
    def test_data_logs_are_filler_and_checks(self) -> None:
        pool = {item.name for item in self.multiworld.itempool}
        self.assertIn("Data Log", pool)
        self.assertTrue({"Wrench", "Power Cells", "Random Item"} <= pool)
        self.assertNotIn("Weapon Card", pool)
        self.assertEqual(self.world.fill_slot_data()["data_log_checks"], 1)
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertIn(data.data_log_location_name(data.DATA_LOG_ROWS[0]), names)


class TestEverythingOff(RoboquestTestBase):
    options = {
        "boss_checks": False,
        "stage_entry_checks": False,
        "class_achievements": False,
        "stat_achievements": False,
        "data_log_checks": False,
    }

    def test_only_vanilla_spots(self) -> None:
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertNotIn(data.stage_entry_name("Canyon"), names)
        self.assertNotIn(data.boss_location_name("the Oasis Boss"), names)
        self.assertNotIn(data.data_log_location_name(data.DATA_LOG_ROWS[0]), names)
        self.assertIn(data.crystal_location_name("Oasis Corrupted"), names)

    def test_no_endless_mode(self) -> None:
        self.assertEqual(len(self.get_items_by_name(data.ENDLESS_MODE)), 0)


class TestRandomStartingClass(RoboquestTestBase):
    options = {"starting_class": "random", "skip_tutorial": False, "wrench_multiplier": 300}

    def test_starting_class_is_handed_out(self) -> None:
        start = data.CLASSES[self.world.options.starting_class.value]
        precollected = {item.name for item in self.multiworld.precollected_items[self.player]}
        pool = {item.name for item in self.multiworld.itempool}
        if start != data.STARTING_CLASS:
            self.assertIn(f"Class: {start}", precollected)
            self.assertIn(f"Class: {data.STARTING_CLASS}", pool)
        self.assertNotIn(f"Class: {start}", pool)

    def test_quality_of_life_in_slot_data(self) -> None:
        slot_data = self.world.fill_slot_data()
        self.assertEqual(slot_data["skip_tutorial"], 0)
        self.assertEqual(slot_data["wrench_multiplier"], 300)
        self.assertEqual(slot_data["boss_wrench_bonus"], 0)


class TestStartingClassElementalist(RoboquestTestBase):
    options = {"starting_class": "elementalist"}

    def test_elementalist(self) -> None:
        self.assertEqual(data.CLASSES[self.world.options.starting_class.value], "Elementalist")


class TestCardFiller(RoboquestTestBase):
    options = {"card_filler": True, "card_checks": True}

    def test_cards_are_filler(self) -> None:
        pool = {item.name for item in self.multiworld.itempool}
        self.assertTrue(set(data.CARD_FILLER) <= pool)
        self.assertIn("Data Log", pool)
        self.assertEqual(self.world.fill_slot_data()["card_filler"], 1)

    def test_enough_cards_left_to_find(self) -> None:
        # Received cards don't count for the card checks and can't be found any more (Dominic, 2026-11-30).
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertIn("Weapon Card 40", names)
        self.assertNotIn("Weapon Card 41", names)
        self.assertIn("Enemy Card 40", names)
        self.assertNotIn("Enemy Card 41", names)
        pool = [item.name for item in self.multiworld.itempool if item.player == self.player]
        self.assertLessEqual(pool.count("Weapon Card") + 40, data.WEAPON_CARD_TOTAL)
        self.assertLessEqual(pool.count("Enemy Card") + 40, data.ENEMY_CARD_TOTAL - data.BOSS_CARD_COUNT)
        slot_data = self.world.fill_slot_data()
        self.assertEqual((slot_data["weapon_card_checks"], slot_data["enemy_card_checks"]), (40, 40))

    def test_a_card_item_may_sit_on_a_card_check(self) -> None:
        card = self.world.create_item("Enemy Card")
        location = self.multiworld.get_location("Enemy Card 3", self.player)
        self.assertTrue(location.can_fill(self.multiworld.state, card, check_access=False))


class TestCardFillerOnlyCards(RoboquestTestBase):
    # Only cards as filler: the card items are capped, the rest becomes other filler (Wrenches).
    options = {"card_filler": True, "card_checks": True, "wrench_filler": False, "power_cell_filler": False,
               "random_item_filler": False, "data_log_filler": False}

    def test_capped(self) -> None:
        pool = [item.name for item in self.multiworld.itempool if item.player == self.player]
        self.assertLessEqual(pool.count("Weapon Card"), data.WEAPON_CARD_TOTAL - 40)
        self.assertLessEqual(pool.count("Enemy Card"), data.ENEMY_CARD_TOTAL - data.BOSS_CARD_COUNT - 40)


class TestFillerToggles(RoboquestTestBase):
    options = {"wrench_filler": False, "random_item_filler": False, "data_log_filler": False,
               "power_cell_filler_minimum": 4, "power_cell_filler_maximum": 9}

    def test_only_power_cells(self) -> None:
        from ..items import filler_pool
        self.assertEqual(filler_pool(self.world), ("Power Cells",))
        slot_data = self.world.fill_slot_data()
        self.assertEqual(slot_data["power_cell_filler_minimum"], 4)
        self.assertEqual(slot_data["power_cell_filler_maximum"], 9)
        self.assertEqual(slot_data["wrench_filler_minimum"], 3)
        self.assertEqual(slot_data["wrench_filler_maximum"], 6)


class TestNoFiller(RoboquestTestBase):
    options = {"wrench_filler": False, "power_cell_filler": False, "random_item_filler": False,
               "data_log_filler": False}

    def test_wrenches_when_every_filler_is_off(self) -> None:
        from ..items import filler_pool
        self.assertEqual(filler_pool(self.world), ("Wrench",))

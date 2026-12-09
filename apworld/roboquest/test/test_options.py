from .. import data
from .bases import RoboquestTestBase


class TestEverythingOn(RoboquestTestBase):
    options = {
        "misc_achievements": True,
        "grind_achievements": True,
        "endless_mode": True,
        "data_logs": False,
    }

    def test_endless_mode_item_exists(self) -> None:
        self.assertEqual(len(self.get_items_by_name(data.ENDLESS_MODE)), 1)

    def test_endless_achievements_need_endless_mode(self) -> None:
        self.assertAccessDependency([a.name for a in data.ENDLESS_ACHIEVEMENTS], [[data.ENDLESS_MODE]])

    def test_filler_is_pickups(self) -> None:
        from ..items import DATA_LOG_ITEMS, ENEMY_CARD_ITEMS, WEAPON_CARD_ITEMS
        named = set(DATA_LOG_ITEMS) | set(WEAPON_CARD_ITEMS) | set(ENEMY_CARD_ITEMS) | set(data.COMPENDIUM_FILLER)
        filler = {item.name for item in self.multiworld.itempool if item.name in named}
        self.assertEqual(filler, set())


class TestDefaultFiller(RoboquestTestBase):
    def test_data_logs_are_items_and_checks(self) -> None:
        from ..items import DATA_LOG_ITEMS, ENEMY_CARD_ITEMS, WEAPON_CARD_ITEMS
        pool = [item.name for item in self.multiworld.itempool if item.player == self.player]
        logs = [name for name in pool if name in DATA_LOG_ITEMS]
        self.assertEqual(sorted(logs), sorted(DATA_LOG_ITEMS), "every Data Log placed once")
        self.assertEqual(len(DATA_LOG_ITEMS), len(data.DATA_LOG_CHECK_ROWS))
        self.assertFalse(set(pool) & (set(WEAPON_CARD_ITEMS) | set(ENEMY_CARD_ITEMS)), "cards are off by default")
        self.assertTrue({"Wrench", "Power Cells", "Random Item"} <= set(pool))
        self.assertFalse(self.world.create_item(DATA_LOG_ITEMS[0]).advancement, "Papy Pawn counts pickups")
        slot_data = self.world.fill_slot_data()
        self.assertEqual(slot_data["data_log_checks"], 1)
        self.assertEqual(slot_data["weapon_cards"], 0)
        self.assertEqual(slot_data["enemy_cards"], 0)
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        for row in data.DATA_LOG_CHECK_ROWS:
            self.assertIn(data.data_log_location_name(row), names)
        for row in data.UNUSED_DATA_LOG_ROWS:
            self.assertNotIn(data.data_log_location_name(row), names)

    def test_papy_pawn_needs_the_log_stages(self) -> None:
        regions = {data.data_log_region(row) for row in data.DATA_LOG_CHECK_ROWS}
        self.assertGreater(len(regions), 1)
        self.assertGreaterEqual(len(data.DATA_LOG_CHECK_ROWS) - len(data.DATA_LOG_REQUIRES), 35)


class TestPowerCrystalOrder(RoboquestTestBase):
    def test_order_is_a_shuffle_of_the_six_stages(self) -> None:
        order = self.world.fill_slot_data()["power_crystal_order"]
        self.assertEqual(sorted(order), sorted(data.POWER_CRYSTAL_STAGES))
        self.assertEqual(order, self.world.fill_slot_data()["power_crystal_order"], "the same every time it is asked")


class TestNoDataLogs(RoboquestTestBase):
    options = {"data_logs": False}

    def test_logs_stay_vanilla(self) -> None:
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertNotIn(data.data_log_location_name(data.DATA_LOG_CHECK_ROWS[0]), names)
        self.assertEqual(self.world.fill_slot_data()["data_log_checks"], 0)


class TestEverythingOff(RoboquestTestBase):
    options = {
        "boss_checks": False,
        "stage_entry_checks": False,
        "class_achievements": False,
        "stat_achievements": False,
        "data_logs": False,
    }

    def test_only_vanilla_spots(self) -> None:
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertNotIn(data.stage_entry_name("Canyon"), names)
        self.assertNotIn(data.boss_location_name("the Oasis Boss"), names)
        self.assertNotIn(data.data_log_location_name(data.DATA_LOG_CHECK_ROWS[0]), names)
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

    def test_no_check_at_the_starting_class_spot(self) -> None:
        # Dominic (2026-12-07): the starting class is owned from the start, so its spot is no check.
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertNotIn("Class Unlock Spot: Elementalist", names)
        self.assertIn("Class Unlock Spot: Ranger", names)
        self.assertEqual(self.world.fill_slot_data()["starting_class_spot"], 0)


class TestCards(RoboquestTestBase):
    options = {"weapon_cards": True, "enemy_cards": True}

    def test_cards_are_named_filler(self) -> None:
        from ..items import DATA_LOG_ITEMS, ENEMY_CARD_ITEMS, WEAPON_CARD_ITEMS
        pool = [item.name for item in self.multiworld.itempool if item.player == self.player]
        cards = [name for name in pool if name in WEAPON_CARD_ITEMS or name in ENEMY_CARD_ITEMS]
        self.assertTrue(set(cards) & set(WEAPON_CARD_ITEMS), "weapon cards are items again (test 35)")
        self.assertTrue(set(cards) & set(ENEMY_CARD_ITEMS))
        self.assertEqual(len(cards), len(set(cards)), "each card at most once")
        self.assertTrue(set(pool) & set(DATA_LOG_ITEMS))
        self.assertFalse(set(pool) & set(data.COMPENDIUM_FILLER), "no unnamed kinds")
        self.assertFalse(set(pool) & {data.enemy_card_name(r) for r, e in data.ENEMIES.items() if e[1]},
                         "never a boss's card")
        slot_data = self.world.fill_slot_data()
        self.assertEqual(slot_data["weapon_cards"], 1)
        self.assertEqual(slot_data["enemy_cards"], 1)

    def test_every_card_is_a_check(self) -> None:
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertIn("Hornet Bow Card", names)
        self.assertIn("Scout Pawn Card", names)
        self.assertNotIn("Diggy Mole Card", names, "a boss's card is its boss check")
        self.assertIn("Defeat Diggy Mole", names)
        self.assertIn("IRIS Card", names)
        self.assertNotIn("Buddybot Card", names)
        self.assertEqual(len([n for n in names if n.endswith(" Card")]), 83 + 95 - len(data.BOSS_CHECKS))

    def test_card_logic(self) -> None:
        # Act 2 weapons, special weapons, and enemies only in locked stages.
        self.assertEqual(self.multiworld.get_location("Valkyrie Rifle Card", self.player).parent_region.name,
                         data.ACT_2_START)
        self.assertAccessDependency(["The Shovel Card"], [["Shovel"]], only_check_listed=True)
        self.assertAccessDependency(["Captain Mc Slice Card"], [["Captain Mc Slice"]], only_check_listed=True)
        # Electro Pawn: Canyon Corrupted, Electrical, Fields, Quarry, Ruins Corrupted.
        self.assertAccessDependency(["Goliath Diggler Card"], [["Quarry Key"]], only_check_listed=True)

    def test_a_card_item_may_sit_on_a_card_check(self) -> None:
        card = self.world.create_item("Scout Pawn Card")
        location = self.multiworld.get_location("Hornet Bow Card", self.player)
        self.assertTrue(location.can_fill(self.multiworld.state, card, check_access=False))


class TestBossChecks(RoboquestTestBase):
    def test_one_check_per_boss(self) -> None:
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        bosses = {data.boss_card_location_name(row) for row in data.BOSS_CHECK_ROWS}
        self.assertEqual(bosses, {"Defeat Diggy Mole", "Defeat Dr. Turret", "Defeat Billy Boom", "Defeat El'Moustiko",
                                  "Defeat Sir Catercoaster", "Defeat The Judgeball", "Defeat Duke Nuker",
                                  "Defeat Beetle Royale", "Defeat Uncle Jim"})
        self.assertTrue(bosses <= names)
        self.assertNotIn(data.boss_location_name("the Oasis Boss"), names, "no per-stage checks")
        self.assertEqual(self.world.fill_slot_data()["boss_by_card"], 1)

    def test_boss_logic(self) -> None:
        self.collect_all_but(["Quarry Key", "Fusion Core Key"])
        self.assertTrue(self.can_reach_location("Defeat Diggy Mole"))
        self.assertFalse(self.can_reach_location("Defeat El'Moustiko"), "the Pit needs the Quarry Key")
        self.assertTrue(self.can_reach_location("Defeat Beetle Royale"))


class TestCardsOnlyFiller(RoboquestTestBase):
    # Only cards as filler: once every card is in the pool the rest becomes Wrenches.
    options = {"weapon_cards": True, "enemy_cards": True, "wrench_filler": False, "power_cell_filler": False,
               "random_item_filler": False, "data_logs": False}

    def test_each_card_once(self) -> None:
        from ..items import ENEMY_CARD_ITEMS, WEAPON_CARD_ITEMS
        pool = [item.name for item in self.multiworld.itempool if item.player == self.player]
        cards = [name for name in pool if name in WEAPON_CARD_ITEMS or name in ENEMY_CARD_ITEMS]
        self.assertEqual(len(cards), len(set(cards)))
        self.assertLessEqual(len(cards), len(WEAPON_CARD_ITEMS) + len(ENEMY_CARD_ITEMS))


class TestFillerToggles(RoboquestTestBase):
    options = {"wrench_filler": False, "random_item_filler": False,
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
    options = {"wrench_filler": False, "power_cell_filler": False, "random_item_filler": False}

    def test_wrenches_when_every_filler_is_off(self) -> None:
        from ..items import filler_pool
        self.assertEqual(filler_pool(self.world), ("Wrench",))


class TestWeaponCardsOnly(RoboquestTestBase):
    options = {"weapon_cards": True}

    def test_only_weapon_cards(self) -> None:
        from ..items import ENEMY_CARD_ITEMS, WEAPON_CARD_ITEMS
        pool = {item.name for item in self.multiworld.itempool if item.player == self.player}
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertTrue(pool & set(WEAPON_CARD_ITEMS))
        self.assertFalse(pool & set(ENEMY_CARD_ITEMS))
        self.assertIn("Hornet Bow Card", names)
        self.assertNotIn("Scout Pawn Card", names)
        slot_data = self.world.fill_slot_data()
        self.assertEqual((slot_data["weapon_cards"], slot_data["enemy_cards"]), (1, 0))


class TestEnemyCardsOnly(RoboquestTestBase):
    options = {"enemy_cards": True}

    def test_only_enemy_cards(self) -> None:
        from ..items import ENEMY_CARD_ITEMS, WEAPON_CARD_ITEMS
        pool = {item.name for item in self.multiworld.itempool if item.player == self.player}
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertTrue(pool & set(ENEMY_CARD_ITEMS))
        self.assertFalse(pool & set(WEAPON_CARD_ITEMS))
        self.assertIn("Scout Pawn Card", names)
        self.assertNotIn("Hornet Bow Card", names)

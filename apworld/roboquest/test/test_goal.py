from .. import data
from ..items import FILLER_ITEMS
from .bases import RoboquestTestBase


class TestDefaults(RoboquestTestBase):
    def test_goal_needs_all_power_crystals(self) -> None:
        self.collect_all_but([data.POWER_CRYSTAL, data.VICTORY])
        self.collect(self.get_items_by_name(data.POWER_CRYSTAL)[: data.POWER_CRYSTAL_COUNT - 1])
        self.assertBeatable(False)
        self.collect_by_name(data.POWER_CRYSTAL)
        self.assertBeatable(True)

    def test_six_power_crystals(self) -> None:
        self.assertEqual(len(self.get_items_by_name(data.POWER_CRYSTAL)), data.POWER_CRYSTAL_COUNT)

    def test_locked_stages_need_their_unlock(self) -> None:
        for stage in data.STAGES:
            if stage.unlock is not None and stage.name in data.ENTRY_STAGES:
                self.assertAccessDependency([data.stage_entry_name(stage.name)], [[stage.unlock]], only_check_listed=True)
        self.assertAccessDependency(["Quest: Randy"], [["Cinema Ticket"]], only_check_listed=True)

    def test_open_stages_need_no_unlock(self) -> None:
        for region in ("Oasis", "Oasis Corrupted", "Fields", "Electrical", "City", "Bugged City", "Nasa", "Moon"):
            self.assertTrue(self.can_reach_region(region), region)
        self.assertFalse(self.can_reach_region("Quarry"))

    def test_aqua_station_comes_after_the_quarry_or_doom_gardens(self) -> None:
        self.assertFalse(self.can_reach_region("Water"))
        self.assertAccessDependency(
            [data.stage_entry_name("Water")], [["Quarry Key"], ["Tech Room Key"]], only_check_listed=True
        )
        self.assertAccessDependency(["Find Tech Lab Key"], [["Tech Room Key"]], only_check_listed=True)
        self.assertAccessDependency(["Find Fusion Core Key"], [["Tech Lab Key"]], only_check_listed=True)

    def test_location_names_are_on_screen_names(self) -> None:
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertTrue({"Enter Aqua Station", "The Pit Power Crystal", "Defeat the District XIII Boss",
                         "Find Ruins Key", "Find Gadget: Explorer Slippers"} <= names)
        self.assertFalse({"Enter Road", "Enter Hidden Gulch", "Find Road Key", "Enter Art Gallery", "Enter Stadium",
                          "Enter Cinema"} & names)

    def test_special_weapons(self) -> None:
        for weapon in data.SPECIAL_WEAPONS:
            self.assertEqual(len(self.get_items_by_name(weapon)), 1)
        self.assertEqual(self.multiworld.get_location("Quest: Shovel", self.player).parent_region.name, "Quarry")
        self.assertEqual(self.multiworld.get_location("Quest: Captain Mc Slice", self.player).parent_region.name, "City")

    def test_quest_items(self) -> None:
        for item, (quest, region) in data.QUEST_ITEMS.items():
            self.assertEqual(len(self.get_items_by_name(item)), 1)
            self.assertTrue(self.get_items_by_name(item)[0].advancement)
            self.assertEqual(self.multiworld.get_location(f"Find {item}", self.player).parent_region.name, region)
            self.assertAccessDependency([f"Quest: {quest}"], [[item]], only_check_listed=True)
        self.assertAccessDependency(["Find Swim Trunks"], [["Buddy Bot"]], only_check_listed=True)
        self.assertTrue(self.get_items_by_name("Buddy Bot")[0].advancement)

    def test_act_3_keys_are_tickets(self) -> None:
        for ticket in ("Art Gallery Ticket", "Stadium Ticket", "Cinema Ticket"):
            self.assertEqual(len(self.get_items_by_name(ticket)), 1)
        self.assertEqual(data.ITEM_NAME_TO_ID["Art Gallery Ticket"], data.BASE_ID + 200 + 6)

    def test_upgrades_the_game_lacks(self) -> None:
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        self.assertNotIn("Basecamp Purchase: Price Reduction", names)
        self.assertEqual(len(self.get_items_by_name("Basecamp: Price Reduction")), 0)

    def test_only_the_board_upgrades(self) -> None:
        # The basecamp board sells 47 upgrades; the other DT_MetaRewards rows are neither items nor checks.
        names = {location.name for location in self.multiworld.get_locations(self.player)}
        purchases = {name for name in names if name.startswith("Basecamp Purchase: ")}
        self.assertEqual(len(purchases), 47)
        upgrades = [i for i in self.multiworld.itempool if i.player == self.player and i.name.startswith("Basecamp: ")]
        upgrades = [i for i in upgrades if i.name.removeprefix("Basecamp: ") not in data.BASECAMP_NPCS]
        self.assertEqual(len(upgrades), 47)
        for gone in ("Basecamp Purchase: Gadget Bundle 1", "Basecamp Purchase: Healbot 3",
                     "Basecamp Purchase: Ticket Level Up 1", "Basecamp Purchase: Speed",
                     "Basecamp Purchase: Starting Weapon 1"):
            self.assertNotIn(gone, names)
        for item in ("Basecamp: Speed", "Basecamp: Ticket Level Up", "Basecamp: Casino Merchant",
                     "Basecamp: Ticket Converter", "Basecamp: Item Merchant Reduce Price"):
            self.assertEqual(len(self.get_items_by_name(item)), 0, item)
        self.assertEqual(len(self.get_items_by_name("Basecamp: Starting Weapon")), 1)
        # The one-tier upgrades took the IDs their first tier had.
        self.assertIn("Basecamp Purchase: Starting Weapon", names)


class TestLateGameLogic(RoboquestTestBase):
    def test_late_puzzles_need_the_early_unlocks_and_gadgets(self) -> None:
        for needed in (*data.EARLY_UNLOCK_ITEMS, data.GRAPPLING_HOOK, data.JETPACK):
            self.collect_all_but([needed])
            for location in data.LATE_LOCATIONS:
                self.assertFalse(self.can_reach_location(location), f"{location} without {needed}")
            self.collect_by_name(needed)
            for location in data.LATE_LOCATIONS:
                self.assertTrue(self.can_reach_location(location), f"{location} with {needed}")
            self.multiworld.state = self.multiworld.get_all_state(False)
            self.multiworld.state.prog_items[self.player].clear()

    def test_late_puzzles_need_the_set_number_of_gadgets(self) -> None:
        self.collect_all_but(list(data.GADGETS))
        self.collect_by_name([data.GRAPPLING_HOOK, data.JETPACK, *data.EARLY_UNLOCK_ITEMS])
        others = [g for g in data.GADGETS if g not in (data.GRAPPLING_HOOK, data.JETPACK)]
        count = self.world.options.late_game_gadgets.value - 2  # the two core gadgets count too
        self.collect_by_name(others[: count - 1])
        self.assertFalse(self.can_reach_location("Quest: Burger Bill"))
        self.collect_by_name(others[count - 1 : count])
        self.assertTrue(self.can_reach_location("Quest: Burger Bill"))

    def test_early_unlocks_are_early_items(self) -> None:
        early = self.multiworld.early_items[self.player]
        for name in data.EARLY_UNLOCK_ITEMS:
            self.assertEqual(early.get(name), 1, name)

    def test_early_unlocks_are_progression(self) -> None:
        for name in data.EARLY_UNLOCK_ITEMS:
            (item,) = self.get_items_by_name(name)
            self.assertTrue(item.advancement, name)


class TestLateGameLogicOff(RoboquestTestBase):
    options = {"late_game_logic": False, "early_basecamp_unlocks": False}

    def test_nothing_gated_and_nothing_early(self) -> None:
        self.assertEqual(self.multiworld.early_items[self.player], {})
        self.collect_all_but([data.VICTORY])
        self.multiworld.state.prog_items[self.player].clear()
        self.assertTrue(self.can_reach_location("Quest: Burger Bill"))
        (item,) = self.get_items_by_name("Basecamp: Chef Paul")
        self.assertFalse(item.advancement)


class TestRequiredDifficulty(RoboquestTestBase):
    options = {"required_difficulty": "guardian_2"}

    def test_in_slot_data(self) -> None:
        self.assertEqual(data.DIFFICULTY_ROWS[self.world.fill_slot_data()["required_difficulty"]], "Heros+3")


class TestStartingClass(RoboquestTestBase):
    options = {"starting_class": "magus"}  # the old name still works

    def test_starting_class_precollected_and_guardian_in_pool(self) -> None:
        self.assertIn("Class: Elementalist", [item.name for item in self.multiworld.precollected_items[self.player]])
        self.assertEqual(len(self.get_items_by_name("Class: Elementalist")), 0)
        self.assertEqual(len(self.get_items_by_name("Class: Guardian")), 1)


class TestFewerCrystals(RoboquestTestBase):
    options = {"required_power_crystals": 3}

    def test_goal_needs_only_three_crystals(self) -> None:
        self.collect_all_but([data.POWER_CRYSTAL, data.VICTORY])
        crystals = self.get_items_by_name(data.POWER_CRYSTAL)
        self.assertEqual(len(crystals), data.POWER_CRYSTAL_COUNT)
        self.collect(crystals[:2])
        self.assertBeatable(False)
        self.collect(crystals[2:3])
        self.assertBeatable(True)


class TestCrystalSpots(RoboquestTestBase):
    def test_waste_station_crystal_needs_its_keys(self) -> None:
        self.assertAccessDependency(
            [data.crystal_location_name("Water Corrupted")], [["Fusion Core Key", "Quarry Key"]], only_check_listed=True
        )

    def test_progressive_basecamp_upgrades(self) -> None:
        self.assertEqual(len(self.get_items_by_name("Basecamp: Healbot")), 2)


class TestClassesGoal(RoboquestTestBase):
    options = {"goal": "classes", "required_classes": 3, "starting_class": "recon"}

    def test_classes_are_progression_crystals_useful(self) -> None:
        # The crystals stay in logic for Superbot's spot and quest, but don't get balanced early.
        crystal = self.get_items_by_name(data.POWER_CRYSTAL)[0]
        self.assertTrue(crystal.skip_in_prog_balancing)
        self.assertTrue(crystal.useful)
        self.assertTrue(self.get_items_by_name("Class: Commando")[0].advancement)

    def test_needs_two_more_classes(self) -> None:
        classes = [f"Class: {c}" for c in data.CLASSES]
        self.collect_all_but([*classes, data.POWER_CRYSTAL, data.VICTORY])
        self.assertBeatable(False)
        self.collect_by_name(["Class: Commando"])
        self.assertBeatable(False)
        self.collect_by_name(["Class: Guardian"])
        self.assertBeatable(True)

    def test_class_locations_in_slot_data(self) -> None:
        from Fill import distribute_items_restrictive
        distribute_items_restrictive(self.multiworld)
        slot_data = self.world.fill_slot_data()
        self.assertEqual(slot_data["goal"], 1)
        self.assertEqual(slot_data["required_classes"], 3)
        found = slot_data["class_locations"]
        self.assertEqual(found["Recon"], {"start": True})
        for class_name in data.CLASSES:
            if class_name != "Recon":
                self.assertIn("location", found[class_name])


class TestOneClassGoal(RoboquestTestBase):
    options = {"goal": "classes", "required_classes": 1}

    def test_starting_class_is_enough(self) -> None:
        self.collect_all_but([*(f"Class: {c}" for c in data.CLASSES), data.POWER_CRYSTAL, data.VICTORY])
        self.assertBeatable(True)


class TestBothGoal(RoboquestTestBase):
    options = {"goal": "both", "required_classes": 2, "required_power_crystals": 3, "starting_class": "recon"}

    def test_crystals_and_classes_are_progression(self) -> None:
        self.assertTrue(self.get_items_by_name(data.POWER_CRYSTAL)[0].advancement)
        self.assertTrue(self.get_items_by_name("Class: Commando")[0].advancement)
        self.assertEqual(self.world.fill_slot_data()["goal"], 2)

    def test_needs_crystals_and_another_class(self) -> None:
        classes = [f"Class: {c}" for c in data.CLASSES]
        self.collect_all_but([*classes, data.POWER_CRYSTAL, data.VICTORY])
        crystals = self.get_items_by_name(data.POWER_CRYSTAL)
        self.collect(crystals[:3])
        self.assertBeatable(False)
        self.collect_by_name(["Class: Commando"])
        self.assertBeatable(True)


class TestDifficultyDefault(RoboquestTestBase):
    def test_standard_and_no_guardian_5(self) -> None:
        from ..options import RequiredDifficulty
        self.assertEqual(RequiredDifficulty.default, RequiredDifficulty.option_standard)
        self.assertNotIn("guardian_5", RequiredDifficulty.options)
        self.assertEqual(self.world.fill_slot_data()["required_difficulty"], 2)


class TestNoTrapsByDefault(RoboquestTestBase):
    def test_no_traps(self) -> None:
        for trap in data.TRAPS:
            self.assertEqual(len(self.get_items_by_name(trap)), 0, trap)


class TestAllFillerTraps(RoboquestTestBase):
    options = {"trap_percentage": 100, "blind_trap_weight": 0}

    def test_filler_becomes_traps(self) -> None:
        pool = [item for item in self.multiworld.itempool if item.player == self.player]
        traps = [item for item in pool if item.name in data.TRAPS]
        self.assertTrue(traps)
        self.assertTrue(all(item.trap for item in traps))
        self.assertFalse([item for item in pool if item.name in FILLER_ITEMS])
        self.assertEqual(len(self.get_items_by_name("Blind Trap")), 0)
        # Nothing but filler was replaced.
        self.assertEqual(len(self.get_items_by_name(data.POWER_CRYSTAL)), data.POWER_CRYSTAL_COUNT)


class TestHalfFillerTraps(RoboquestTestBase):
    options = {"trap_percentage": 50}

    def test_half_of_the_filler(self) -> None:
        pool = [item for item in self.multiworld.itempool if item.player == self.player]
        traps = len([item for item in pool if item.name in data.TRAPS])
        filler = len([item for item in pool if item.name in FILLER_ITEMS])
        self.assertEqual(traps, (traps + filler) // 2)


class TestTrapsWithoutWeights(RoboquestTestBase):
    options = {
        "trap_percentage": 100,
        "stun_trap_weight": 0,
        "blind_trap_weight": 0,
        "hack_trap_weight": 0,
        "corrupted_item_trap_weight": 0,
    }

    def test_no_traps(self) -> None:
        for trap in data.TRAPS:
            self.assertEqual(len(self.get_items_by_name(trap)), 0, trap)

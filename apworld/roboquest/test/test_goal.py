from .. import data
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
            if stage.unlock is not None:
                self.assertAccessDependency([data.stage_entry_name(stage.name)], [[stage.unlock]], only_check_listed=True)

    def test_open_stages_need_no_unlock(self) -> None:
        self.assertTrue(self.can_reach_region("Oasis"))
        self.assertTrue(self.can_reach_region("Water"))
        self.assertFalse(self.can_reach_region("Quarry"))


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
    def test_water_crystal_needs_secret_water_key(self) -> None:
        self.assertAccessDependency(
            [data.crystal_location_name("Water Corrupted")], [["Secret Water Key"]], only_check_listed=True
        )

    def test_progressive_basecamp_upgrades(self) -> None:
        self.assertEqual(len(self.get_items_by_name("Basecamp: Healbot")), 3)

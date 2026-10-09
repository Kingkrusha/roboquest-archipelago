from dataclasses import dataclass

from Options import Choice, DeathLink, DefaultOnToggle, OptionGroup, PerGameCommonOptions, Range, Toggle


class RequiredPowerCrystals(Range):
    """
    How many Power Crystals you need to beat the final boss for the goal.
    All six are always shuffled into the multiworld.
    """

    display_name = "Required Power Crystals"
    range_start = 1
    range_end = 6
    default = 6


class FillerType(Choice):
    """
    What the filler items are.
    Compendium: Data Logs, Weapon Cards and Enemy Cards.
    Pickups: one-time pickups instead: a random item (within the rarity range below), Power Cells or Wrenches.
    """

    display_name = "Filler Type"
    option_compendium = 0
    option_pickups = 1
    default = option_compendium


class PickupMinRarity(Choice):
    """Lowest rarity a "Random Item" pickup can roll. Only used when Filler Type is Pickups."""

    display_name = "Pickup Minimum Rarity"
    option_common = 0
    option_rare = 1
    option_legendary = 2
    default = option_common


class PickupMaxRarity(Choice):
    """Highest rarity a "Random Item" pickup can roll. Only used when Filler Type is Pickups."""

    display_name = "Pickup Maximum Rarity"
    option_common = 0
    option_rare = 1
    option_legendary = 2
    default = option_legendary


class BossChecks(DefaultOnToggle):
    """Defeating each boss for the first time is a check."""

    display_name = "Boss Checks"


class StageEntryChecks(DefaultOnToggle):
    """Entering each stage for the first time is a check."""

    display_name = "Stage Entry Checks"


class ClassAchievements(DefaultOnToggle):
    """
    Class achievements are checks: finishing the game with each class, plus the class-specific ones.
    Class unlocks become progression while this is on.
    """

    display_name = "Class Achievements"


class StatAchievements(DefaultOnToggle):
    """The max move speed, Iron Maiden (max armor) and max level achievements are checks."""

    display_name = "Stat Achievements"


class MiscAchievements(Toggle):
    """
    The remaining single-player achievements are checks (act completions, S rank, max difficulty,
    full Basecamp, and so on). The hardest ones never hold progression items.
    """

    display_name = "Other Achievements"


class GrindAchievements(Toggle):
    """
    The tiered counter achievements (Bronze, Silver, Gold for bosses, enemies, damage, power cells...)
    are checks. They never hold progression items.
    """

    display_name = "Counter Achievements"


class DataLogChecks(DefaultOnToggle):
    """Finding data logs is a check (counted, in any order)."""

    display_name = "Data Log Checks"


class CardChecks(Toggle):
    """Finding weapon and enemy compendium cards is a check (counted, in any order)."""

    display_name = "Card Checks"


class EndlessMode(Toggle):
    """
    Includes Endless Mode: its unlock becomes an item and the endless achievements become checks.
    """

    display_name = "Endless Mode"


class StartingClass(Choice):
    """
    The class you start with. The other classes are items.
    Sentinel is the Ranger and Magus the Elementalist (their names in the game; either name works).
    Set this to "random" for a random starting class.
    """

    display_name = "Starting Class"
    option_guardian = 0
    option_commando = 1
    option_recon = 2
    option_engineer = 3
    option_sentinel = 4
    option_magus = 5
    option_superbot = 6
    alias_ranger = 4
    alias_elementalist = 5
    default = option_guardian


class SkipTutorial(DefaultOnToggle):
    """A new save starts past the tutorial level and the tutorial tips."""

    display_name = "Skip Tutorial"


class WrenchMultiplier(Range):
    """Multiplies the Wrenches you collect, in percent: 200 doubles them, 100 leaves them as they are."""

    display_name = "Wrench Multiplier"
    range_start = 100
    range_end = 1000
    default = 200


class BossWrenchBonus(Range):
    """Wrenches given for each stage boss you beat, on top of what the game gives."""

    display_name = "Boss Wrench Bonus"
    range_start = 0
    range_end = 500
    default = 0


@dataclass
class RoboquestOptions(PerGameCommonOptions):
    required_power_crystals: RequiredPowerCrystals
    filler_type: FillerType
    pickup_min_rarity: PickupMinRarity
    pickup_max_rarity: PickupMaxRarity
    boss_checks: BossChecks
    stage_entry_checks: StageEntryChecks
    class_achievements: ClassAchievements
    stat_achievements: StatAchievements
    misc_achievements: MiscAchievements
    grind_achievements: GrindAchievements
    data_log_checks: DataLogChecks
    card_checks: CardChecks
    endless_mode: EndlessMode
    starting_class: StartingClass
    skip_tutorial: SkipTutorial
    wrench_multiplier: WrenchMultiplier
    boss_wrench_bonus: BossWrenchBonus
    death_link: DeathLink


option_groups = [
    OptionGroup("Goal", [RequiredPowerCrystals]),
    OptionGroup(
        "Checks",
        [
            BossChecks,
            StageEntryChecks,
            ClassAchievements,
            StatAchievements,
            MiscAchievements,
            GrindAchievements,
            DataLogChecks,
            CardChecks,
            EndlessMode,
        ],
    ),
    OptionGroup("Items", [FillerType, PickupMinRarity, PickupMaxRarity, StartingClass]),
    OptionGroup("Quality of Life", [SkipTutorial, WrenchMultiplier, BossWrenchBonus]),
]

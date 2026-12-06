from dataclasses import dataclass

from Options import Choice, DeathLink, DefaultOnToggle, OptionGroup, PerGameCommonOptions, Range, Toggle


class Goal(Choice):
    """
    What finishes the game.
    Power Crystals: beat the final boss holding the required number of Power Crystals.
    Classes: beat the final boss once with each of the required number of different classes.
    Both: beat the final boss with the required number of different classes, the last win holding the
    required number of Power Crystals (wins without the crystals still count for their class).
    The goal's items are progression; the other goal's items are useful.
    """

    display_name = "Goal"
    option_power_crystals = 0
    option_classes = 1
    option_both = 2
    default = option_power_crystals


class RequiredPowerCrystals(Range):
    """
    For the Power Crystals and Both goals: how many Power Crystals you need to beat the final boss.
    All six are always shuffled into the multiworld.
    """

    display_name = "Required Power Crystals"
    range_start = 1
    range_end = 6
    default = 6


class RequiredClasses(Range):
    """
    For the Classes and Both goals: with how many different classes you need to beat the final boss.
    Your starting class counts.
    """

    display_name = "Required Classes"
    range_start = 1
    range_end = 7
    default = 3


class RequiredDifficulty(Choice):
    """
    The lowest difficulty a final boss win counts on for the goal. Wins on easier difficulties don't count.
    The Guardian difficulties unlock in the game as usual, by winning on the one before.
    """

    display_name = "Required Difficulty"
    option_discovery = 0
    option_easy = 1
    option_standard = 2
    option_hard = 3
    option_guardian_1 = 4
    option_guardian_2 = 5
    option_guardian_3 = 6
    option_guardian_4 = 7
    default = option_standard


class WrenchFiller(DefaultOnToggle):
    """Wrenches are filler items (an amount between Wrench Filler Minimum and Maximum)."""

    display_name = "Wrench Filler"


class PowerCellFiller(DefaultOnToggle):
    """Power Cells are filler items (an amount between Power Cell Filler Minimum and Maximum)."""

    display_name = "Power Cell Filler"


class RandomItemFiller(DefaultOnToggle):
    """
    Random Items are filler items: an item you don't have yet, straight into your inventory, within the
    rarity range below (lower rarities are more common).
    """

    display_name = "Random Item Filler"


class DataLogFiller(DefaultOnToggle):
    """
    With Data Log Checks also on, all 51 data logs are randomized: each is an item named after its log
    ("Data Log: The Punisher") and each log pickup is a check. Receiving a log shows the game's data log popup;
    the log joins your compendium when you pick up its pickup (the game never places the pickup of a log you
    already have, so its check would be out of reach). Papy Pawn counts the logs you have picked up.
    With this off, the data logs stay vanilla and Data Log Checks has no effect.
    """

    display_name = "Data Log Filler"


class WrenchFillerMinimum(Range):
    """The fewest Wrenches a Wrench filler item gives."""

    display_name = "Wrench Filler Minimum"
    range_start = 1
    range_end = 100
    default = 3


class WrenchFillerMaximum(Range):
    """The most Wrenches a Wrench filler item gives (raised to the minimum if lower)."""

    display_name = "Wrench Filler Maximum"
    range_start = 1
    range_end = 100
    default = 6


class PowerCellFillerMinimum(Range):
    """The fewest Power Cells a Power Cell filler item gives."""

    display_name = "Power Cell Filler Minimum"
    range_start = 1
    range_end = 30
    default = 3


class PowerCellFillerMaximum(Range):
    """The most Power Cells a Power Cell filler item gives (raised to the minimum if lower)."""

    display_name = "Power Cell Filler Maximum"
    range_start = 1
    range_end = 30
    default = 6


class PickupMinRarity(Choice):
    """Lowest rarity a Random Item can roll. Only used with Random Item Filler on."""

    display_name = "Pickup Minimum Rarity"
    option_common = 0
    option_rare = 1
    option_epic = 2
    option_legendary = 3
    default = option_common


class PickupMaxRarity(Choice):
    """Highest rarity a Random Item can roll. Only used with Random Item Filler on."""

    display_name = "Pickup Maximum Rarity"
    option_common = 0
    option_rare = 1
    option_epic = 2
    option_legendary = 3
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


class DataLogChecks(Toggle):
    """
    Picking up each of the 51 data logs is a check, named by the log's title ("Data Log: The Punisher").
    These checks only exist when Data Log Filler is also on; with Data Log Filler off, the logs stay vanilla.
    """

    display_name = "Data Log Checks"
    default = 1


class CardChecks(Toggle):
    """
    Every compendium card is a check, named after its weapon or enemy ("Hornet Bow Card", "Scout Pawn Card"):
    83 weapon cards (Buddy Bot's can't be earned) and 95 enemy cards. A weapon's card is earned by kills with
    it, so weapons that only drop from Act 2 on are Act 2 checks; an enemy's card needs a stage it appears in.
    Cards are never items: a card you earn goes into your compendium as in the game and sends its check.
    """

    display_name = "Card Checks"


class EndlessMode(Toggle):
    """
    Includes Endless Mode: its unlock becomes an item and the endless achievements become checks.
    """

    display_name = "Endless Mode"


class StartingClass(Choice):
    """
    The class you start with. The other classes are items.
    Set this to "random" for a random starting class.
    """

    display_name = "Starting Class"
    option_guardian = 0
    option_commando = 1
    option_recon = 2
    option_engineer = 3
    option_ranger = 4
    option_elementalist = 5
    # Superbot can't be the starting class: much of the class relies on gadgets that come later.
    # The names in the game's files, accepted for older settings.
    alias_sentinel = 4
    alias_magus = 5
    default = option_guardian


class SkipTutorial(DefaultOnToggle):
    """A new save starts past the tutorial level and the tutorial tips."""

    display_name = "Skip Tutorial"


class WrenchMultiplier(Range):
    """Multiplies the Wrenches you collect, in percent: 200 doubles them, 100 leaves them as they are."""

    display_name = "Wrench Multiplier"
    range_start = 100
    range_end = 1000
    default = 100


class SRankWrenches(Range):
    """Bonus Wrenches for finishing a stage with an S rank. Doubled on stages with a boss."""

    display_name = "S Rank Wrenches"
    range_start = 0
    range_end = 100
    default = 10


class ARankWrenches(Range):
    """Bonus Wrenches for finishing a stage with an A rank. Doubled on stages with a boss."""

    display_name = "A Rank Wrenches"
    range_start = 0
    range_end = 100
    default = 5


class BossWrenchBonus(Range):
    """Wrenches given for each stage boss you beat, on top of what the game gives."""

    display_name = "Boss Wrench Bonus"
    range_start = 0
    range_end = 500
    default = 0


class EnemyCardDropRate(Range):
    """
    How often enemies drop their compendium card, in percent of the game's chance: 100 leaves the game as it is,
    300 is three times as often. Each enemy's chance stops at 100% (a card on every kill); the game's chances
    are a few percent, so 5000 or more makes nearly every enemy drop its card on the first kill. Enemies only
    drop cards you don't have yet.
    """

    display_name = "Enemy Card Drop Rate"
    range_start = 100
    range_end = 10000
    default = 300


class WeaponCardProgression(Range):
    """
    How fast weapon cards fill up from kills with the weapon, in percent: 300 needs a third of the kills, 100
    leaves the game as it is.
    """

    display_name = "Weapon Card Progression"
    range_start = 100
    range_end = 2000
    default = 300


class CardFiller(Toggle):
    """
    Compendium cards are filler items, each a named card ("Hornet Bow Card", "Scout Pawn Card") that is in the
    pool at most once, never a boss's card (those drop in the boss fights).

    On: receiving a card shows the game's card notification, but the card only goes into your compendium once
    you find or earn it yourself. The game only drops cards you don't have yet, so a card added on arrival could
    never drop again and its check (with Card Checks on) would be out of reach. Received cards never send checks.
    Off: cards are not items at all; with Card Checks on they are only checks, and the filler is the other types.

    Cards come faster in the game as set by Enemy Card Drop Rate and Weapon Card Progression.
    """

    display_name = "Card Filler"


class EarlyBasecampUnlocks(DefaultOnToggle):
    """
    Smithing Joe, Bazaar Bob and Chef Paul are placed among the first things you can reach (Archipelago's
    early items setting), because many other Basecamp upgrades only work once they are unlocked.
    """

    display_name = "Early Basecamp Unlocks"


class LateGameLogic(DefaultOnToggle):
    """
    The late game puzzles (the Chromatic Cell that unlocks the Elementalist, Superbot, Burger Bill and the
    Collector) need Smithing Joe, Bazaar Bob, Chef Paul, the Grappling Hook, the Jetpack and the number of
    gadgets set by Late Game Gadgets, so nothing early is placed behind them.
    """

    display_name = "Late Game Logic"


class LateGameGadgets(Range):
    """
    How many of the 12 gadgets (the Grappling Hook and Jetpack included) the late game puzzles need.
    """

    display_name = "Late Game Gadgets"
    range_start = 0
    range_end = 12
    default = 8


class TrapPercentage(Range):
    """
    Share of the filler items, in percent, that become traps instead. 0 makes no traps. Progression and
    useful items are never replaced.
    """

    display_name = "Trap Percentage"
    range_start = 0
    range_end = 100
    default = 0


class StunTrapWeight(Range):
    """How often a trap is a Stun Trap: you are stunned. 0 leaves it out."""

    display_name = "Stun Trap Weight"
    range_start = 0
    range_end = 10
    default = 1


class BlindTrapWeight(Range):
    """How often a trap is a Blind Trap: you are blinded. 0 leaves it out."""

    display_name = "Blind Trap Weight"
    range_start = 0
    range_end = 10
    default = 1


class HackTrapWeight(Range):
    """How often a trap is a Hack Trap: you are hacked. 0 leaves it out."""

    display_name = "Hack Trap Weight"
    range_start = 0
    range_end = 10
    default = 1


class CorruptedItemTrapWeight(Range):
    """
    How often a trap is a Corrupted Item Trap: a corrupted item you don't have goes into your inventory for
    the rest of the run. 0 leaves it out.
    """

    display_name = "Corrupted Item Trap Weight"
    range_start = 0
    range_end = 10
    default = 1


class TrapDuration(Range):
    """How long a Stun, Blind or Hack Trap lasts, in seconds."""

    display_name = "Trap Duration"
    range_start = 1
    range_end = 30
    default = 5


@dataclass
class RoboquestOptions(PerGameCommonOptions):
    goal: Goal
    required_power_crystals: RequiredPowerCrystals
    required_classes: RequiredClasses
    required_difficulty: RequiredDifficulty
    wrench_filler: WrenchFiller
    power_cell_filler: PowerCellFiller
    random_item_filler: RandomItemFiller
    data_log_filler: DataLogFiller
    card_filler: CardFiller
    wrench_filler_minimum: WrenchFillerMinimum
    wrench_filler_maximum: WrenchFillerMaximum
    power_cell_filler_minimum: PowerCellFillerMinimum
    power_cell_filler_maximum: PowerCellFillerMaximum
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
    s_rank_wrenches: SRankWrenches
    a_rank_wrenches: ARankWrenches
    boss_wrench_bonus: BossWrenchBonus
    enemy_card_drop_rate: EnemyCardDropRate
    weapon_card_progression: WeaponCardProgression
    trap_percentage: TrapPercentage
    stun_trap_weight: StunTrapWeight
    blind_trap_weight: BlindTrapWeight
    hack_trap_weight: HackTrapWeight
    corrupted_item_trap_weight: CorruptedItemTrapWeight
    trap_duration: TrapDuration
    early_basecamp_unlocks: EarlyBasecampUnlocks
    late_game_logic: LateGameLogic
    late_game_gadgets: LateGameGadgets
    death_link: DeathLink


option_groups = [
    OptionGroup("Goal", [Goal, RequiredPowerCrystals, RequiredClasses, RequiredDifficulty]),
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
    OptionGroup(
        "Items",
        [
            WrenchFiller,
            PowerCellFiller,
            RandomItemFiller,
            DataLogFiller,
            CardFiller,
            WrenchFillerMinimum,
            WrenchFillerMaximum,
            PowerCellFillerMinimum,
            PowerCellFillerMaximum,
            PickupMinRarity,
            PickupMaxRarity,
            StartingClass,
        ],
    ),
    OptionGroup(
        "Traps",
        [TrapPercentage, StunTrapWeight, BlindTrapWeight, HackTrapWeight, CorruptedItemTrapWeight, TrapDuration],
    ),
    OptionGroup("Logic", [EarlyBasecampUnlocks, LateGameLogic, LateGameGadgets]),
    OptionGroup("Quality of Life", [SkipTutorial, WrenchMultiplier, SRankWrenches, ARankWrenches, BossWrenchBonus, EnemyCardDropRate, WeaponCardProgression]),
]

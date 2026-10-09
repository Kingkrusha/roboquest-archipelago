from BaseClasses import Tutorial
from worlds.AutoWorld import WebWorld

from .options import option_groups


class RoboquestWebWorld(WebWorld):
    game = "Roboquest"
    theme = "partyTime"

    setup_en = Tutorial(
        "Multiworld Setup Guide",
        "A guide to setting up Roboquest for MultiWorld.",
        "English",
        "setup_en.md",
        "setup/en",
        ["Kingkrusha"],
    )

    tutorials = [setup_en]
    option_groups = option_groups

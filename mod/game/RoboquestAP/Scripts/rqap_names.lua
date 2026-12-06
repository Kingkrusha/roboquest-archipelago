-- How the game names things, mapped to the apworld's names (rqap_ids.lua).
--
-- Game-side names come from the game executable's reflection data and its data tables
-- (EPermanentReward, DT_Levels, DT_Artefacts, DT_PlayerClasses, DT_MetaRewards). Entries marked
-- UNCONFIRMED are educated guesses that need checking in the game; the mod logs every unlock it sees
-- so they can be corrected from a play session's log.

local N = {}

-- EPermanentReward values, as the game's reflection lists them.
N.PERMANENT_REWARD = {
    KeyBot = 0, RoadDoor = 1, WaterfallDoor = 2, HiddenSanctuary = 3, MineCodeDoor = 4, MineDoor = 5,
    FieldsSasDoor = 6, RoadKey = 7, MineKey = 8, FieldsKey = 9, JonnhyPanties = 10, Shovel = 11, Junkyard = 12,
    SecretRuinsKey = 13, SecretRuinsDoor = 14, ElectricalKey = 15, ElectricalDoor = 16, ElectricalCode = 17,
    CinemaKey = 18, MuseumKey = 19, StadiumKey = 20, CinemaDoor = 21, MuseumDoor = 22, StadiumDoor = 23,
    PapyPawn = 24, Slim = 25, LilBot = 26, SnapshotSam = 27, FieldCorruptedDoor = 28, Alfred = 29,
    WaterCorruptedDoor = 30, SuperbotCave = 31, Leonardo = 32, RandyNose = 33, Randy = 34, JohnnyWaterfall = 35,
    LeonardoBrush = 36, WaterCorruptedKey = 37, AlfredInteract = 38,
    -- Zones: only logged. UNCONFIRMED whether entering an area records its zone (Cinema, Art Gallery and
    -- Stadium could become entry checks again if it does).
    CinemaZone = 39, MuseumZone = 40, StadiumZone = 41, WaterallZone = 42, MineCodeZone = 43,
    ElectricalCodeZone = 44, MineZone = 45, RoadZone = 46, FieldCorruptedDoorZone = 47, WaterCorruptedZone = 48,
    SuperBotCaveZone = 49, OasisTimeZone = 50, WaterSecretZone = 51, MoonSasZone = 52, MineSecretPathZone = 53,
    ElectricalSasZone = 54, FieldSasZone = 55, MoonPit = 56,
    Map = 57, Magus = 58, Sentinel = 59, Fireboots = 60, Grapple = 61, ShootingRange = 62, AlfredCore = 63,
    AlfredRebooted = 64, SuperbotCore = 65, Superbot = 66, Sword = 67, SuperbotAlive = 68, DeadCellCollector = 69,
    InfiniteRun = 70,
}
N.PERMANENT_REWARD_NAME = {}
for name, value in pairs(N.PERMANENT_REWARD) do
    N.PERMANENT_REWARD_NAME[value] = name
end
-- 71-73 are the Snakes; not used by the mod.
N.PERMANENT_REWARD_MAX = 73

local R = N.PERMANENT_REWARD

-- Keys: the item that opens a stage <-> the reward the game records when the key is picked up.
-- Names as the game shows them (logic_verify, 2026-12-03): the Ruins Key is DT_Collectables row RuinsKey
-- (reward RoadKey); SecretRuinsKey/SecretRuinsDoor are used by nothing in the game.
N.KEY_REWARD = {
    ["Ruins Key"] = R.RoadKey,
    ["Quarry Key"] = R.MineKey,
    ["Tech Room Key"] = R.FieldsKey,
    ["Tech Lab Key"] = R.ElectricalKey,
    ["Fusion Core Key"] = R.WaterCorruptedKey,
    ["Art Gallery Ticket"] = R.MuseumKey,
    ["Stadium Ticket"] = R.StadiumKey,
    ["Cinema Ticket"] = R.CinemaKey,
}

-- Key item -> the door reward the mod grants for it. Test 5: once the key reward itself is in the
-- save, the game stops spawning the key's pickup, so its check could not be reached. The mod gives
-- the door instead and keeps the key reward out of the save. UNCONFIRMED: that each door reward opens
-- the way its key would (Tech Room Key -> FieldsSasDoor is a guess).
N.KEY_DOOR = {
    ["Ruins Key"] = R.RoadDoor,
    ["Quarry Key"] = R.MineDoor,
    ["Tech Room Key"] = R.FieldsSasDoor,
    ["Tech Lab Key"] = R.ElectricalDoor,
    ["Fusion Core Key"] = R.WaterCorruptedDoor,
    ["Art Gallery Ticket"] = R.MuseumDoor,
    ["Stadium Ticket"] = R.StadiumDoor,
    ["Cinema Ticket"] = R.CinemaDoor,
}

-- DT_Collectables rows of keys picked up in a level. Picking one up is a check; the key itself comes
-- from Archipelago, so its splash is always hidden. (Which key reward each row gives isn't settled: the
-- Ruins Key pickup reportedly records RoadKey, so the rows aren't mapped to key items. RoadKey is listed
-- in case an older summary of the table was right.)
N.KEY_COLLECTABLE = {
    RoadKey = true, QuarryKey = true, RuinsKey = true, FieldsKey = true, ElectricalKey = true,
    SecretWaterKey = true, MuseumKey = true, StadiumKey = true, CinemaKey = true,
}

-- Key item -> its DT_Collectables row.
N.KEY_ROW = {
    ["Ruins Key"] = "RuinsKey",
    ["Quarry Key"] = "QuarryKey",
    ["Tech Room Key"] = "FieldsKey",
    ["Tech Lab Key"] = "ElectricalKey",
    ["Fusion Core Key"] = "SecretWaterKey",
    ["Art Gallery Ticket"] = "MuseumKey",
    ["Stadium Ticket"] = "StadiumKey",
    ["Cinema Ticket"] = "CinemaKey",
}

-- Key pickup actor class (/Game/Blueprint/Interactive/Reward/Collectable) -> the key item it gives.
N.KEY_PICKUP = {
    BP_Interactive_RoadKey_C = "Ruins Key",
    BP_Interactive_MineKey_C = "Quarry Key",
    BP_Interactive_FieldsKey_C = "Tech Room Key",
    BP_Interactive_ElectricalKey_C = "Tech Lab Key",
    BP_Interactive_SecretWaterKey_C = "Fusion Core Key",
    BP_Interactive_MuseumKey_C = "Art Gallery Ticket",
    BP_Interactive_StadiumKey_C = "Stadium Ticket",
    BP_Interactive_CinemaKey_C = "Cinema Ticket",
}

-- Rewards that are other AP items (granted by the mod, so the game's own unlock is held back).
N.ITEM_REWARD = {
    ["Grappling Hook"] = R.Grapple,
    ["Explorer Slippers"] = R.Fireboots,
    ["Collector"] = R.DeadCellCollector,
    -- Burger Bill's quest Blueprint (BP_BurgerBill) holds EPermanentReward::ShootingRange (read from its
    -- package, 2026-11-27); the basecamp shooting range is his.
    ["Burger Bill"] = R.ShootingRange,
    ["Endless Mode"] = R.InfiniteRun,
    -- UNCONFIRMED: that Buddy Bot is the KeyBot reward (Shovel and Sword are named after their weapons).
    ["Buddy Bot"] = R.KeyBot,
    ["Shovel"] = R.Shovel,
    ["Captain Mc Slice"] = R.Sword,
    -- Quest items (DT_Collectables QuestItems rows): the NPC's quest asks for this reward.
    ["Swim Trunks"] = R.JonnhyPanties,
    ["Randy's Nose"] = R.RandyNose,
    ["Brush"] = R.LeonardoBrush,
}

-- Quest item -> its DT_Collectables row (the row of the pickup's collectable splash).
N.QUEST_ITEM_ROW = {
    ["Swim Trunks"] = "JonnhyPanties",
    ["Randy's Nose"] = "RandyNose",
    ["Brush"] = "LeonardoBrush",
}

-- Quest item pickup actor class (AInteractiveKey, /Game/Blueprint/Interactive/Reward/Collectable).
N.QUEST_ITEM_PICKUP = {
    BP_Interactive_JonnyPanties_C = "Swim Trunks",
    BP_Interactive_RandyNose_C = "Randy's Nose",
    BP_Interactive_LeonardoBrush_C = "Brush",
}

-- The reward that marks a quest as done -> quest name in the apworld.
-- UNCONFIRMED: which step of each quest is its last one. Smithing Ted has no
-- EPermanentReward value; he is detected elsewhere or not yet.
N.QUEST_REWARD = {
    [R.AlfredRebooted] = "Alfred",
    [R.DeadCellCollector] = "Dead Cell Collector",
    [R.ShootingRange] = "Burger Bill",
    [R.JohnnyWaterfall] = "Johnny",
    [R.Leonardo] = "Leonardo", -- not LeonardoBrush, which is his quest item (read from his quest Blueprint)
    [R.PapyPawn] = "Papy Pawn (5 Data Logs)", -- UNCONFIRMED: which of his two rewards this marks
    [R.Randy] = "Randy",
    [R.Slim] = "Slim",
    [R.SnapshotSam] = "Snapshot Sam",
    [R.SuperbotAlive] = "Superbot",
    [R.LilBot] = "Lil Bot",
    [R.KeyBot] = "Buddy Bot",
    [R.Shovel] = "Shovel",
    [R.Sword] = "Captain Mc Slice",
}

-- Papy Pawn's two rewards are gadgets (the wiki, Dominic 2026-12-03): the Roller for 5 data logs and the
-- Metal Detector for 35. A gadget the game hands out that Archipelago hasn't sent is his reward.
-- UNCONFIRMED: whether he still marks the reward done when the gadget was already received.
N.ARTEFACT_QUEST = {
    RideSpeedFirerate = "Papy Pawn (5 Data Logs)",
    StoryDetector = "Papy Pawn (35 Data Logs)",
}

-- DT_Artefacts row -> gadget item.
N.ARTEFACT = {
    BackPack = "Fanny Pack", -- unused in the game: an extra weapon slot
    BunnyCrouch = "Pogo Stick",
    Collier = "Business Briefcase",
    FireBoots = "Explorer Slippers",
    GlassCanon = "Sunglasses",
    Grapple = "Grappling Hook",
    HeroLanding = "Hero Cape",
    Jetpack = "Jetpack",
    Powercellhealth = "Battery Burger",
    RerollAffixFree = "Cooking Gloves",
    RideSpeedFirerate = "Roller",
    StoryDetector = "Metal Detector",
}

-- DT_PlayerClasses row -> class name (the game's files call the Ranger Sentinel and the Elementalist Magus).
N.CLASS = {
    Guardian = "Guardian",
    Commando = "Commando",
    Recon = "Recon",
    Engineer = "Engineer",
    Sentinel = "Ranger",
    Magus = "Elementalist",
    SuperBot = "Superbot",
}

-- DT_Difficulty row -> the name the game shows.
N.DIFFICULTY = {
    Discover = "Discovery", Easy = "Easy", Medium = "Standard", Heros = "Hard", ["Heros+2"] = "Guardian I",
    ["Heros+3"] = "Guardian II", ["Heros+4"] = "Guardian III", ["Heros+5"] = "Guardian IV", ["Heros+6"] = "Guardian V",
}

-- starting_class option value (0-6) -> class name.
N.STARTING_CLASS = { [0] = "Guardian", "Commando", "Recon", "Engineer", "Ranger", "Elementalist", "Superbot" }

-- DT_Levels row -> stage. The Art Gallery, Stadium and Cinema are areas inside Haven City, not levels.
N.LEVEL = {
    Canyon = "Canyon",
    Road_1 = "Ruins", -- shown as "Ruins" in the game; there is no separate Road level
    Oasis = "Oasis",
    Mines = "Quarry",
    -- Canyon_Corrupt (Hidden Gulch) is linked from no level in story runs (Endless only): not a stage.
    Oasis_Corrupt = "Oasis Corrupted",
    Quarry_Corrupt = "Quarry Corrupted",
    Ruins_Corrupt = "Ruins Corrupted",
    Fields = "Fields",
    Purification_Water = "Water",
    Purification_Water_0 = "Water", -- after the Quarry or the Pit
    Purification_Water_1 = "Water", -- after Doom Gardens
    Energy_Electrical = "Electrical",
    Fields_Corrupt = "Fields Corrupted",
    Purification_Water_Corrupted = "Water Corrupted",
    Electrical_Corrupt = "Electrical Corrupted",
    City = "City",
    BuggedCity = "Bugged City",
    Nasa = "Nasa",
    Moon = "Moon",
}

-- DT_MetaRewards row -> {upgrade, tier}: only the 47 rows on the basecamp board (DT_MetaRewardBoard), the
-- tier counted along the board, so WeaponStart3 is Starting Weapon's only tier (Dominic, 2026-11-29: only
-- the regular upgrades for now). The other 21 rows are left to the game; nothing sells them.
N.META_REWARD = {
    AddMaxHealth = { "Add Max Health", 1 },
    AffixEliteLuck1 = { "Affix Elite Luck", 1 },
    AffixEliteLuck2 = { "Affix Elite Luck", 2 },
    BazaarBob = { "Bazaar Bob", 1 },
    BetterBaseWeapon = { "Better Base Weapon", 1 },
    BetterSpecialWeapon = { "Better Special Weapon", 1 },
    ChefPaul = { "Chef Paul", 1 },
    DoubleUpgradeWeapon1 = { "Double Upgrade Weapon", 1 },
    EliteMoreTicket = { "Elite More Ticket", 1 },
    Healbot1 = { "Healbot", 1 },
    Healbot2 = { "Healbot", 2 },
    ItemMerchant_AddLoot1 = { "Item Merchant Add Loot", 1 },
    ItemMerchant_AddLuck = { "Item Merchant Add Luck", 1 },
    Max_BetterAffixFlat1 = { "Max Better Affix", 1 },
    Max_BetterAffixFlat2 = { "Max Better Affix", 2 },
    Max_FantasticWeapon1 = { "Max Fantastic Weapon", 1 },
    Max_WeaponUpgradeLuck1 = { "Max Weapon Upgrade Luck", 1 },
    Max_WeaponUpgradeLuck2 = { "Max Weapon Upgrade Luck", 2 },
    MaxChestLegendaryItem = { "Max Chest Legendary Item", 1 },
    MaxChestRareItem = { "Max Chest Rare Item", 1 },
    MaxChestTicket1 = { "Max Chest Ticket", 1 },
    MaxChestTicketLuck1 = { "Max Chest Ticket Luck", 1 },
    MaxChestWeapon1 = { "Max Chest Weapon", 1 },
    MaxChestWeapon2 = { "Max Chest Weapon", 2 },
    MaxHealth1 = { "Max Health", 1 },
    MaxHealth2 = { "Max Health", 2 },
    Merchant_AddAmount1 = { "Merchant Add Amount", 1 },
    Merchant_AddAmount2 = { "Merchant Add Amount", 2 },
    Merchant_AddHeisenbot = { "Heisenbot", 1 },
    Merchant_GambleGarry = { "Gamble Garry", 1 },
    Perfumer = { "Perfumer", 1 },
    PerkChoice1 = { "Perk Choice", 1 },
    PerkChoice2 = { "Perk Choice", 2 },
    PerkReroll1 = { "Perk Reroll", 1 },
    PerkReroll2 = { "Perk Reroll", 2 },
    SecondWind1 = { "Second Wind", 1 },
    SkillCoodown = { "Skill Cooldown", 1 },
    SmithingJoe = { "Smithing Joe", 1 },
    StartingTicket1 = { "Starting Ticket", 1 },
    StartingTicket2 = { "Starting Ticket", 2 },
    StartingUpgrade = { "Starting Upgrade", 1 },
    TripleJump = { "Triple Jump", 1 },
    UpgradeSpecialChest = { "Upgrade Special Chest", 1 },
    WeaponMerchant_AddAffix1 = { "Weapon Merchant Add Affix", 1 },
    WeaponMerchant_AddLoot1 = { "Weapon Merchant Add Loot", 1 },
    WeaponStart3 = { "Starting Weapon", 1 },
    WeaponUpgradeMerchant_AddReroll = { "Weapon Upgrade Merchant Reroll", 1 },
}
-- DT_MetaRewards rows not on the board. A save may still hold them (an older game version sold some), so a
-- randomizer run never applies them.
N.OFF_BOARD_META_REWARD = {
    DoubleUpgradeWeapon2 = true, DoubleUpgradeWeapon3 = true, Healbot3 = true, ItemMerchant_AddLoot2 = true,
    ItemMerchant_ReducePrice = true, Merchant_AddCasino = true, PerkReroll3 = true, SecondWind2 = true,
    Speed1 = true, TicketConverter = true, TicketLevelUp1 = true, TicketLevelUp2 = true,
    WeaponMerchant_AddAffix2 = true, WeaponMerchant_AddLoot2 = true, WeaponStart1 = true, WeaponStart2 = true,
}
-- Off the board too (their gadgets are items).
N.GADGET_BUNDLE = { GadgetBundle1 = 1, GadgetBundle2 = 2, GadgetBundle3 = 3, GadgetBundle4 = 4, GadgetBundle5 = 5 }

-- upgrade name -> {row for level 1, row for level 2, ...}
N.META_REWARD_ROWS = {}
for row, entry in pairs(N.META_REWARD) do
    local rows = N.META_REWARD_ROWS[entry[1]] or {}
    rows[entry[2]] = row
    N.META_REWARD_ROWS[entry[1]] = rows
end

-- Trap item -> what it does. EStatus: Stun 7, Confused 14 (the game's "hack"), Blind 16.
N.TRAP = {
    ["Stun Trap"] = { status = 7 },
    ["Blind Trap"] = { status = 16 },
    ["Hack Trap"] = { status = 14 },
    ["Corrupted Item Trap"] = { corrupted = true },
}

-- ECompendiumCategoryWithLevel
N.COMPENDIUM = { Weapons = 0, Enemies = 1, Levels = 2 }

-- DT_Enemy rows of the bosses that have a compendium card (bIsBoss and bInCompendium in DT_Enemy). The
-- boss variants of Endless Mode have no card of their own. The game drops a boss's card when it is beaten for the first time. Iris2 is the Moon's boss.
N.BOSS_CARD = {
    Mole = true, Tower = true, BoomBoss = true, Moskito = true, Duke = true,
    Caterpillar = true, DiscoBall = true, Beetle = true, Printer = true, Iris2 = true,
}

-- Rewards whose item has another name in the apworld.
N.REWARD_ITEM_NAME = {
    ["Collector"] = "Basecamp: Collector",
    ["Burger Bill"] = "Basecamp: Burger Bill",
}

-- Class unlock spot rewards: picking up a class's unlock spot in a level records this reward. Test 19:
-- with Ranger as the starting class, the game recorded Sentinel by itself once the run began and the
-- Ranger spot (the lost javelin) was gone, so the reward also stands for the spot's check.
N.CLASS_SPOT_REWARD = {
    [R.Sentinel] = "Ranger",
    [R.Magus] = "Elementalist",
}

-- Item pickups that go once their check is done (test 19: Buddy Bot kept spawning after his check).
-- Test 35: he still came back, freed and swapped again: he is an enemy first (BP_EnemyBuddyBot_C), which
-- goes too. UNCONFIRMED that putting the enemy away is harmless.
N.ITEM_PICKUP = {
    BP_Interactive_Weapon_BuddyBot_C = "Buddy Bot",
    BP_EnemyBuddyBot_C = "Buddy Bot",
}

-- Class unlock spot pickups (asset list: Interactive/Reward/Class) that go once their spot's check is done.
-- Test 35: the lost javelin was picked up again after its check and the class taken back again.
N.CLASS_SPOT_PICKUP = {
    BP_Interactive_UnlockClass_Sentinel_C = "Ranger",
    BP_Interactive_UnlockClass_Magus_C = "Elementalist",
}

-- Special weapons that are swapped for a random weapon when picked up before Archipelago sent them, so
-- the weapon itself still has to come from Archipelago (Dominic, test 19). Item -> text in the weapon's
-- class name (BP_BuddyBot_C).
N.SWAP_WEAPON = {
    ["Buddy Bot"] = "BuddyBot",
}

-- DT_Weapons rows never handed out by a swap: the special weapons.
N.SWAP_EXCLUDED_WEAPONS = {
    BuddyBot = true, Shovel = true, SuperBotCanon = true, GoldenHandgun = true,
}

return N

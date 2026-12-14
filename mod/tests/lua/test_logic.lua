local fakes = require("fakes")
local ids = require("rqap_ids")
local names = require("rqap_names")
local Logic = require("rqap_logic")

local R = names.PERMANENT_REWARD

local function setup(slot_data, prepare)
    local rqap = fakes.rqap()
    local game = fakes.game()
    if prepare then
        prepare(game) -- what the save holds before the mod first sees it
    end
    local logic = Logic.new(rqap, game, ids, names)
    -- The game's unlock hooks fire during the mod's own grants, like in the game.
    game.on_unlock = function(kind, value)
        if kind == "reward" then logic:on_permanent_reward(value)
        elseif kind == "artefact" then logic:on_artefact(value)
        elseif kind == "class" then logic:on_class(value)
        elseif kind == "crystal" then logic:on_crystal(value)
        end
    end
    -- On connect the server always sends the received items, even when there are none.
    rqap.queue({ connected = true, items = {}, slot_data = slot_data or { required_power_crystals = 6, death_link = 1, data_log_checks = 1 } })
    logic:tick(0)
    -- A stage has started, so items for a run are applied (the basecamp holds them back).
    if game.running then
        logic.stage_upgrades = {}
    end
    return logic, rqap, game
end

local function receive(logic, rqap, item_names, now)
    local list = {}
    for i, name in ipairs(item_names) do
        list[i] = assert(ids.ITEMS[name], name)
    end
    rqap.queue({ items = list })
    logic:tick(now or 0)
end

local function sent_names(rqap)
    local by_id = {}
    for name, id in pairs(ids.LOCATIONS) do
        by_id[id] = name
    end
    local result = {}
    for _, id in ipairs(rqap.sent) do
        result[by_id[id]] = true
    end
    return result
end

test("connects with every slot_data key", function()
    local rqap = fakes.rqap()
    local logic = Logic.new(rqap, fakes.game(), ids, names)
    logic:start()
    check_eq(#rqap.connected_with, #ids.SLOT_DATA_KEYS, "keys")
end)

test("received items are granted once", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Ruins Key", "Jetpack", "Grappling Hook", "Class: Elementalist", "Power Crystal", "Basecamp: Collector" })
    check(game.rewards[R.RoadDoor], "road key opens its door")
    check(not game.rewards[R.RoadKey], "the key reward itself stays out of the save")
    check(game.artefacts.Jetpack, "jetpack")
    check(game.artefacts.Grapple and game.rewards[R.Grapple], "grapple gadget and reward")
    check(game.classes.Magus, "magus")
    check(game.classes.Guardian, "starting class")
    check(game.crystals.Oasis_Corrupt, "first crystal")
    check(game.rewards[R.DeadCellCollector], "collector")
    check_eq(#rqap.sent, 0, "the mod's own grants are not checks")

    local calls = #game.calls
    receive(logic, rqap, { "Ruins Key", "Jetpack", "Grappling Hook", "Class: Elementalist", "Power Crystal", "Basecamp: Collector" })
    check_eq(#game.calls, calls, "nothing granted twice")
end)

test("starting class from slot_data", function()
    local _, _, game = setup({ starting_class = 5 })
    check(game.classes.Magus, "magus is the starting class")
end)

test("finding a key is a check and the key waits for Archipelago", function()
    local logic, rqap, game = setup()
    game.unlock_permanent_reward(R.RoadDoor) -- something unrelated the game already had
    game.unlock_permanent_reward(R.MineKey)
    logic:tick(0)
    check(sent_names(rqap)["Find Quarry Key"], "check sent")
    check(not game.rewards[R.MineKey], "key taken back")
    check(game.rewards[R.RoadDoor], "other rewards kept")

    receive(logic, rqap, { "Quarry Key" })
    check(game.rewards[R.MineDoor], "door opened once the key is received")
end)

test("a quest item pickup is a check and the item waits for Archipelago", function()
    local logic, rqap, game = setup()
    check(not logic:key_pickup_unwanted("BP_Interactive_JonnyPanties_C"), "pickup wanted before its check")
    check_eq(logic:on_splash("collectable", "JonnhyPanties"), "hide", "pickup splash hidden: not received")
    game.unlock_permanent_reward(R.JonnhyPanties)
    logic:tick(0)
    check(sent_names(rqap)["Find Swim Trunks"], "check sent")
    check(not sent_names(rqap)["Quest: Johnny"], "not his quest")
    check(not game.rewards[R.JonnhyPanties], "trunks taken back")
    check(logic:key_pickup_unwanted("BP_Interactive_JonnyPanties_C"), "the pickup goes once checked")

    receive(logic, rqap, { "Swim Trunks" })
    check(game.rewards[R.JonnhyPanties], "trunks given once received, so Johnny takes them")
    check_eq(logic:on_splash("collectable", "JonnhyPanties"), nil, "splash shown once received")
    game.unlock_permanent_reward(R.JohnnyWaterfall)
    logic:tick(1)
    check(sent_names(rqap)["Quest: Johnny"], "his quest is a check")
end)

test("a quest item received before its pickup was found sends the pickup's check", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Randy's Nose" })
    check(game.rewards[R.RandyNose], "nose given")
    check(sent_names(rqap)["Find Randy's Nose"], "the pickup won't spawn any more, so its check is sent")
end)

test("Leonardo's quest is his own reward, not the Brush", function()
    local logic, rqap, game = setup()
    game.unlock_permanent_reward(R.LeonardoBrush)
    logic:tick(0)
    check(sent_names(rqap)["Find Brush"], "the brush is its own check")
    check(not sent_names(rqap)["Quest: Leonardo"], "not his quest")
    game.unlock_permanent_reward(R.Leonardo)
    logic:tick(1)
    check(sent_names(rqap)["Quest: Leonardo"], "his quest")
end)

test("special weapons: finding one is a check, the weapon comes from Archipelago", function()
    local logic, rqap, game = setup()
    game.unlock_permanent_reward(R.Shovel)
    logic:tick(0)
    check(sent_names(rqap)["Quest: Shovel"], "check sent")
    -- Test 6: the game re-grants a quest weapon every few seconds, so it's only taken back after the run.
    check(game.rewards[R.Shovel], "shovel kept during the run")
    game.unlock_permanent_reward(R.Shovel)
    logic:tick(1)
    for _, line in ipairs(rqap.logs) do
        check(not line:find("Took back Shovel", 1, true), "no take-back loop in the run")
    end
    game.running = false
    logic:tick(2)
    logic:tick(3)
    check(not game.rewards[R.Shovel], "shovel taken back at the basecamp")
    receive(logic, rqap, { "Captain Mc Slice" })
    check(game.rewards[R.Sword], "sword granted once received")
end)

test("Buddy Bot picked up before he was received is swapped for another weapon, and his pickup goes", function()
    local logic, rqap, game = setup()
    check(not logic:item_pickup_unwanted("BP_Interactive_Weapon_BuddyBot_C"), "pickup wanted before the check")
    game.unlock_permanent_reward(R.KeyBot)
    logic:tick(0)
    check(sent_names(rqap)["Quest: Buddy Bot"], "check sent")
    logic:tick(0.5)
    check_eq(#game.swaps, 0, "not in his hands yet")
    game.held_weapon = "BuddyBot"
    logic:tick(1.5)
    check_eq(#game.swaps, 1, "swapped once he is held")
    check_eq(game.held_weapon, "AssaultRifle", "another weapon")
    check_eq(game.rescans, 1, "the level's pickups are looked at again")
    logic:tick(3)
    check_eq(#game.swaps, 1, "only once")
    check(logic:item_pickup_unwanted("BP_Interactive_Weapon_BuddyBot_C"), "pickup goes after the check")
    check(logic:item_pickup_unwanted("BP_EnemyBuddyBot_C"), "and his enemy form (test 35)")
end)

test("a class spot pickup goes once its check is done (test 35: the lost javelin came back)", function()
    local logic = setup()
    local watched = table.concat(logic:watched_pickup_classes(), ",")
    check(watched:find("BP_Interactive_UnlockClass_Sentinel_C", 1, true), "the javelin is looked for")
    check(watched:find("BP_EnemyBuddyBot_C", 1, true), "Buddy Bot's enemy form is looked for")
    check(not logic:item_pickup_unwanted("BP_Interactive_UnlockClass_Sentinel_C"), "wanted before its check")
    logic:check("Class Unlock Spot: Ranger")
    check(logic:item_pickup_unwanted("BP_Interactive_UnlockClass_Sentinel_C"), "goes after its check")
    check(not logic:item_pickup_unwanted("BP_Interactive_UnlockClass_Magus_C"), "the Elementalist spot stays")
end)

test("Buddy Bot's reward left in the save by a closed game is taken back at the basecamp (test 37)", function()
    -- The game was closed during the run that picked him up, so the next session finds his reward in the save
    -- as if it had always been there.
    local logic, rqap, game = setup(nil, function(g) g.running = false; g.rewards[R.KeyBot] = true end)
    logic.settle_ticks = 4
    logic:tick(1)
    check(game.rewards[R.KeyBot], "not before the basecamp has settled")
    logic:tick(2)
    logic:tick(3)
    logic:tick(4)
    check(not game.rewards[R.KeyBot], "taken back")
    -- Received: kept.
    local kept, kept_rqap, kept_game = setup(nil, function(g) g.running = false end)
    receive(kept, kept_rqap, { "Buddy Bot" }, 1)
    kept.settle_ticks = 0
    kept:tick(2)
    kept:tick(3)
    check(kept_game.rewards[R.KeyBot], "kept once received")
end)

test("Buddy Bot is kept once he was received", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Buddy Bot" })
    game.held_weapon = "BuddyBot"
    logic:tick(5)
    check_eq(#game.swaps, 0, "no swap")
end)

test("a class spot the game marks done is a check", function()
    local logic, rqap, game = setup()
    game.unlock_permanent_reward(R.Sentinel)
    logic:tick(0)
    check(sent_names(rqap)["Class Unlock Spot: Ranger"], "Ranger spot")
end)

test("the starting class's spot is checked at the start", function()
    local _, rqap = setup({ starting_class = 1, required_power_crystals = 6 })
    check(sent_names(rqap)["Class Unlock Spot: Commando"], "Commando spot")
end)

test("a log an older build unlocked from an item keeps its pickup wanted back until its check is done", function()
    local logic = setup()
    logic.awarded_logs.Superbot_Canyon_01 = true
    check(logic:story_pickup_wanted_back("Superbot_Canyon_01"), "awarded, not found: bring the pickup back")
    check(not logic:story_pickup_wanted_back("Slim_Ruins_01"), "not awarded: the game shows it anyway")
    logic:check("Data Log: The Punisher")
    check(not logic:story_pickup_wanted_back("Superbot_Canyon_01"), "found: no longer")
end)

test("a received card whose notification can't show is still done with, not retried", function()
    local logic, rqap, game = setup({ card_filler = 1 })
    game.cards_unknown = true
    receive(logic, rqap, { "Scout Pawn Card" })
    check(not game.cards.GunPawn, "not put in the compendium")
    check_eq(#logic.pending_filler, 0, "nothing pending")
end)

test("a grant the save lost (a crash before it was written) is made again, once", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Captain Mc Slice" })
    check(game.rewards[R.Sword], "granted")
    game.rewards[R.Sword] = nil -- the game crashed before the save had it
    logic.dirty = true
    logic:tick(10)
    check(game.rewards[R.Sword], "granted again once the save is scanned")
    game.rewards[R.Sword] = nil
    logic.dirty = true
    logic:tick(20)
    check(not game.rewards[R.Sword], "not a third time in the same session")
end)

test("a special weapon received while it is in use in the run gets no splash of the mod's own", function()
    local logic, rqap, game = setup()
    game.unlock_permanent_reward(R.Shovel) -- found in the level, kept until the basecamp
    logic:tick(0)
    receive(logic, rqap, { "Shovel" })
    for _, splash in ipairs(game.splashes) do
        check(splash ~= "reward:" .. tostring(R.Shovel), "no forced splash for a weapon already in use")
    end
    check(game.rewards[R.Shovel], "still unlocked")
end)

test("a key picked up after it was received is still a check, and its door stays open", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Ruins Key" })
    game.unlock_permanent_reward(R.RoadKey) -- the pickup is still in the level
    logic:tick(0)
    check(sent_names(rqap)["Find Ruins Key"], "check sent")
    check(not game.rewards[R.RoadKey], "key reward taken back")
    check(game.rewards[R.RoadDoor], "door still open")
end)

test("a received key opens its door and its pickup stays, once the door lists are emptied", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Ruins Key" })
    check_eq(game.key_lists, 8, "the eight key rows with a pickup were changed")
    check(game.rewards[names.KEY_DOOR["Ruins Key"]], "door open")
    check(not sent_names(rqap)["Find Ruins Key"], "the pickup is still there to find")
end)

test("a key pickup whose check is done is unwanted; its row keeps its door list", function()
    local logic, rqap, game = setup()
    check(not logic:key_pickup_unwanted("BP_Interactive_RoadKey_C"), "not found yet")
    game.unlock_permanent_reward(R.RoadKey) -- picking up the key
    logic:tick(0)
    check(sent_names(rqap)["Find Ruins Key"], "check sent")
    check(logic:key_pickup_unwanted("BP_Interactive_RoadKey_C"), "found, so the next run's pickup goes")
    check(not logic:key_pickup_unwanted("BP_Interactive_FieldsKey_C"), "other keys unaffected")
    check(not logic:key_pickup_unwanted("BP_SomethingElse_C"), "not a key")
    -- After the basecamp is reached again the found key's row isn't touched.
    logic.key_pickups_state = nil
    logic:tick(1)
    check_eq(game.key_lists, 7, "seven rows")
end)

test("if the key door lists can't be emptied, a received key sends its check itself", function()
    local logic, rqap, game = setup(nil, function(g) g.key_lists_fail = true end)
    receive(logic, rqap, { "Ruins Key" })
    for t = 1, 400 do logic:tick(t) end
    check(sent_names(rqap)["Find Ruins Key"], "the pickup won't spawn, so its check is sent")
end)

test("gadgets found in levels are checks and wait for Archipelago", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Jetpack" })
    game.unlock_artefact("Grapple")
    logic:tick(0)
    check(sent_names(rqap)["Find Gadget: Grappling Hook"], "check sent")
    check(not game.artefacts.Grapple, "grapple taken back")
    check(game.artefacts.Jetpack, "jetpack kept")
end)

test("Papy Pawn's gadgets send his two quest checks and wait for Archipelago", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Metal Detector" })
    logic:tick(0)
    game.unlock_artefact("RideSpeedFirerate")
    logic:tick(1)
    local sent = sent_names(rqap)
    check(sent["Quest: Papy Pawn (5 Data Logs)"], "the Roller sends the 5 log quest")
    check(not sent["Quest: Papy Pawn (35 Data Logs)"], "the received Metal Detector sends nothing")
    check(not game.artefacts.RideSpeedFirerate, "the Roller taken back")
end)

test("stage entry, boss, crystal, data log and quest checks", function()
    local logic, rqap, game = setup()
    logic:on_level("Mines")
    logic:on_boss_killed("Mines")
    game.add_crystal("Quarry_Corrupt")
    logic:on_story("Slim_Ruins_01")
    game.unlock_permanent_reward(R.SnapshotSam)
    logic:on_level("SomethingElse")
    logic:tick(0)
    local sent = sent_names(rqap)
    check(sent["Enter Quarry"], "stage entry")
    check(sent["Defeat the Quarry Boss"], "boss")
    check(sent["The Pit Power Crystal"], "crystal")
    check(sent["Data Log: Genius Investment"], "data log")
    check(sent["Quest: Snapshot Sam"], "quest")
    check_eq(#rqap.sent, 5, "nothing else")
end)

test("unlocks the save already had are not checks, even when the game replays them", function()
    local logic, rqap, game = setup(nil, function(game)
        game.rewards[R.MineKey] = true
        game.crystals.Quarry_Corrupt = true
        game.achievements.FINISH_GAME = true
    end)
    -- The game replays saved unlocks on every load.
    logic:on_permanent_reward(R.MineKey)
    logic:on_crystal("Quarry_Corrupt")
    logic:on_achievement("FINISH_GAME")
    logic:tick(0)
    check_eq(#rqap.sent, 0, "no checks from replays")
    check(game.rewards[R.MineKey], "nothing taken back from the starting save")

    -- A granted key replayed on the next load is not a check either.
    receive(logic, rqap, { "Ruins Key" })
    logic:on_permanent_reward(R.RoadKey)
    logic:tick(0)
    check_eq(#rqap.sent, 0, "granted key replay")
end)

test("the state file is only written when a stored value changed (test 21: every save scan wrote it)", function()
    local logic, rqap, game = setup()
    local writes, snapshots = {}, 0
    local real_set, real_snapshot = rqap.set, game.snapshot
    rqap.set = function(key, value)
        writes[key] = (writes[key] or 0) + 1
        real_set(key, value)
    end
    game.snapshot = function()
        snapshots = snapshots + 1
        return real_snapshot()
    end
    for t = 1, Logic.SCAN_EVERY_TICKS * 3 do
        logic:tick(t)
    end
    check_eq(writes.seen, nil, "an unchanged save is not written again")
    check_eq(snapshots, 3, "one save read per scan, shared with the grant check")
    game.rewards[R.FieldsKey] = true
    for t = 1, Logic.SCAN_EVERY_TICKS do
        logic:tick(100 + t)
    end
    check((writes.seen or 0) >= 1, "a changed save is written")
    check(type(logic:tick_parts_text()) == "string", "tick parts")
end)

test("unlocks are found by scanning even without a hook", function()
    local logic, rqap, game = setup()
    game.rewards[R.FieldsKey] = true -- changed without any hook firing
    for _ = 1, Logic.SCAN_EVERY_TICKS do
        logic:tick(0)
    end
    check(sent_names(rqap)["Find Tech Room Key"], "found by the periodic scan")
    check(not game.rewards[R.FieldsKey], "taken back from the save")
    local calls = table.concat(game.calls, ",")
    check(calls:find("remove_player_reward:" .. R.FieldsKey, 1, true), "and from the player in the level")
end)

test("buying the tiers of an upgrade sends its checks in tier order", function()
    local logic, rqap = setup()
    logic:on_meta_reward("WeaponStart3", true)
    check(sent_names(rqap)["Basecamp Purchase: Starting Weapon"], "WeaponStart3 is the one board tier")
    logic:on_meta_reward("StartingTicket1", true)
    logic:on_meta_reward("StartingTicket2", true)
    check(sent_names(rqap)["Basecamp Purchase: Starting Ticket 2"], "then tier 2")
end)

test("a received upgrade applies its board row: Starting Weapon is WeaponStart3", function()
    local logic, rqap, game = setup()
    logic.stage_upgrades = nil -- no stage has started yet
    receive(logic, rqap, { "Basecamp: Starting Weapon", "Basecamp: Double Upgrade Weapon" })
    logic:on_stage_start(true)
    table.sort(game.meta)
    check_eq(table.concat(game.meta, ","), "DoubleUpgradeWeapon1,WeaponStart3", "board rows")
    check(not logic:allow_meta_reward("WeaponStart1"), "an off-board row isn't an upgrade the mod hands out")
end)

test("basecamp purchases are checks; received upgrades apply on every stage", function()
    local logic, rqap, game = setup()
    logic.stage_upgrades = nil -- no stage has started yet
    logic:on_meta_reward("Healbot2", true)
    logic:on_meta_reward("GadgetBundle3", true)
    logic:on_meta_reward("Healbot1", false) -- applied at run start, not bought
    local sent = sent_names(rqap)
    check(sent["Basecamp Purchase: Healbot 1"], "a tier bought first sends the lowest tier (progressive)")
    check(not sent["Basecamp Purchase: Healbot 2"], "not its own tier yet")
    check(not sent["Basecamp Purchase: Gadget Bundle 3"], "bundles are off the board: no check")
    check_eq(#rqap.sent, 1, "only purchases")

    receive(logic, rqap, { "Basecamp: Healbot", "Basecamp: Healbot", "Basecamp: Chef Paul" })
    logic:on_stage_start(true)
    table.sort(game.meta)
    check_eq(table.concat(game.meta, ","), "ChefPaul,Healbot1,Healbot2", "upgrades")
    check_eq(#rqap.sent, 1, "the mod's own upgrades are not purchases")
    -- One that arrives during the stage is applied at once; the rest are not applied twice.
    receive(logic, rqap, { "Basecamp: Healbot", "Basecamp: Healbot", "Basecamp: Chef Paul", "Basecamp: Perk Choice" })
    check_eq(#game.meta, 4, "the new one only")
    check_eq(game.meta[4], "PerkChoice1", "new")
    -- Healbot has two tiers on the board: a third copy applies nothing (Healbot3 isn't sold there).
    receive(logic, rqap, { "Basecamp: Healbot", "Basecamp: Healbot", "Basecamp: Chef Paul", "Basecamp: Perk Choice",
        "Basecamp: Healbot" })
    check_eq(#game.meta, 4, "no Healbot3")
    -- The next stage's character gets them all again.
    game.meta = {}
    logic:on_stage_start(false)
    check_eq(#game.meta, 4, "every stage")
    -- Outside a run nothing is applied.
    game.running = false
    logic:tick(0)
    game.meta = {}
    receive(logic, rqap, { "Basecamp: Healbot", "Basecamp: Healbot", "Basecamp: Chef Paul", "Basecamp: Healbot", "Basecamp: Bazaar Bob" })
    check_eq(#game.meta, 0, "waits for the next stage")
end)

test("achievements map through slot_data", function()
    local logic, rqap, game = setup({ achievement_ids = { ["Achievement: Max Level"] = "MAX_LEVEL_REACHED" } })
    game.achievements.MAX_LEVEL_REACHED = true
    game.achievements.FINISH_GAME = true
    logic:on_achievement("MAX_LEVEL_REACHED")
    logic:tick(0)
    check(sent_names(rqap)["Achievement: Max Level"], "sent")
    check_eq(#rqap.sent, 1, "only enabled achievements")
end)

test("every card is its own check", function()
    local logic, rqap = setup({ card_checks = 1 })
    logic:on_card("LongBow", names.COMPENDIUM.Weapons)
    logic:on_card("LongBow", names.COMPENDIUM.Weapons)
    logic:on_card("GunPawn", names.COMPENDIUM.Enemies)
    logic:on_card("BuddyBot", names.COMPENDIUM.Weapons)
    local sent = sent_names(rqap)
    check(sent["Hornet Bow Card"], "weapon card")
    check(sent["Scout Pawn Card"], "enemy card")
    check_eq(#rqap.sent, 2, "once each; Buddy Bot's card has no check")
end)

test("goal needs the required crystals", function()
    local logic, rqap = setup({ required_power_crystals = 2 })
    receive(logic, rqap, { "Power Crystal" })
    logic:on_end_game(true)
    check_eq(rqap.goals, 0, "one crystal is not enough")
    receive(logic, rqap, { "Power Crystal", "Power Crystal" })
    logic:on_end_game(false)
    check_eq(rqap.goals, 0, "a loss is not the goal")
    logic:on_end_game(true)
    check_eq(rqap.goals, 1, "goal")
end)

test("classes goal needs wins with different classes", function()
    local logic, rqap, game = setup({ goal = 1, required_classes = 2, starting_class = 2 })
    game.selected_class = "Recon"
    logic:on_end_game(true)
    check_eq(rqap.goals, 0, "one class is not enough")
    logic:on_end_game(true)
    check_eq(rqap.goals, 0, "the same class twice is not enough")
    receive(logic, rqap, { "Class: Commando", "Power Crystal" })
    game.selected_class = "Commando"
    logic:on_end_game(true)
    check_eq(rqap.goals, 1, "goal")
end)

test("both goals: enough classes won and the last win holding the crystals", function()
    local logic, rqap, game = setup({ goal = 2, required_classes = 2, required_power_crystals = 1, starting_class = 2 })
    game.selected_class = "Recon"
    logic:on_end_game(true)
    check_eq(rqap.goals, 0, "one class, no crystal")
    receive(logic, rqap, { "Class: Commando" })
    game.selected_class = "Commando"
    logic:on_end_game(true)
    check_eq(rqap.goals, 0, "two classes but no crystal")
    receive(logic, rqap, { "Class: Commando", "Power Crystal" })
    logic:on_end_game(true)
    check_eq(rqap.goals, 1, "goal")
end)

test("filler amounts come from the slot data range", function()
    local logic, rqap, game = setup({ wrench_filler_minimum = 4, wrench_filler_maximum = 9,
        power_cell_filler_minimum = 5, power_cell_filler_maximum = 2 })
    local rolls = {}
    logic.random = function(a, b) rolls[#rolls + 1] = { a, b }; return b or a end
    logic:on_stage_start(false)
    receive(logic, rqap, { "Wrench", "Power Cells" })
    check_eq(rolls[1][1], 4, "wrench minimum")
    check_eq(rolls[1][2], 9, "wrench maximum")
    check_eq(rolls[2][1], 5, "power cell minimum")
    check_eq(rolls[2][2], 5, "a maximum below the minimum is raised")
end)

test("locked classes say where they are", function()
    local _, _, game = setup({ starting_class = 2, class_locations = {
        Recon = { start = true },
        Commando = { location = "Data Log: Canyon 1", player = "Tester" },
        Magus = { location = "Somewhere", player = "Friend" },
        Ranger = { location = "Over There", player = "Friend" },
    } })
    check_eq(game.class_texts.Recon, "Your starting class", "start")
    check_eq(game.class_texts.Commando, "Unlocked by Tester's Data Log: Canyon 1", "own world")
    check_eq(game.class_texts.Sentinel, "Unlocked by Friend's Over There", "other world")
    check_eq(game.class_texts.Magus, nil, "slot_data uses apworld class names")
end)

test("cards need fewer kills when the seed asks for it", function()
    local _, _, game = setup({ enemy_card_drop_rate = 300 })
    check_eq(game.card_percent, 300, "multiplier applied")
    local _, _, older = setup({ card_multiplier = 400 })
    check_eq(older.card_percent, 400, "an older seed's one card option still works")
    local _, _, plain = setup({ enemy_card_drop_rate = 100 })
    check_eq(plain.card_percent, nil, "100% leaves the game alone")
end)

test("random item rarity favours lower rarities within the seed's range", function()
    local logic = setup({ pickup_min_rarity = 1, pickup_max_rarity = 2 })
    logic.random = function() return 1 end
    check_eq(logic:roll_rarity(), 1, "lowest roll gives the minimum rarity")
    logic.random = function(n) return n end
    check_eq(logic:roll_rarity(), 2, "highest roll gives the maximum rarity")
end)

test("rank bonus: S and A ranks pay wrenches, doubled with a boss", function()
    local logic, _, game = setup({ s_rank_wrenches = 10, a_rank_wrenches = 5 })
    game.running = true
    game.ranks = { Canyon = 0, Oasis = 1, Fields = 2 }
    logic:on_level_end("Canyon", false, 100)
    logic:tick(100.5)
    check_eq(game.wrenches, 0, "waits for the rank")
    logic:tick(102)
    check_eq(game.wrenches, 10, "S rank")
    logic:on_boss_killed("Oasis")
    logic:on_level_end("Oasis", false, 200)
    logic:tick(202)
    check_eq(game.wrenches, 20, "A rank on a boss stage, doubled")
    logic:on_level_end("Fields", false, 300)
    logic:tick(302)
    check_eq(game.wrenches, 20, "B rank pays nothing")
end)

test("rank bonus: a stage's rank is looked up when the next stage starts", function()
    local logic, _, game = setup({ s_rank_wrenches = 10, a_rank_wrenches = 5 })
    game.running = true
    game.ranks = { Canyon = 0 }
    logic:on_level("Canyon")
    logic:on_stage_start(true)
    logic:tick(10)
    logic:on_level("Oasis")
    logic:on_stage_start(false)
    logic:tick(12)
    check_eq(game.wrenches, 10, "S rank for the Canyon")
    logic:on_level_end("Canyon", false, 13) -- the end hook firing as well
    logic:tick(16)
    check_eq(game.wrenches, 10, "paid once")
    -- Back at the basecamp after dying in the Oasis: the game's last rank (the Canyon's) doesn't count.
    game.last_rank = 0
    game.running = false
    logic:tick(20)
    logic:tick(40)
    check_eq(game.wrenches, 10, "no rank for a stage the recap doesn't have")
end)

test("a Random Item tries lower rarities, then becomes Wrenches", function()
    local logic, rqap, game = setup({ filler_type = 2 })
    logic.random = function(a, b) return b or a end
    game.no_items = { [3] = true }
    receive(logic, rqap, { "Random Item" })
    check_eq(game.item_rarities[1], 3, "rolled legendary")
    check_eq(game.item_rarities[2], 2, "then epic")
    check_eq(game.wrenches, 0, "no wrenches while an item drops")
    game.no_items = { [0] = true, [1] = true, [2] = true, [3] = true }
    receive(logic, rqap, { "Random Item", "Random Item" })
    for t = 1, Logic.ITEM_GIVE_UP_TRIES do
        logic:tick(t * Logic.PENDING_RETRY_SECONDS)
    end
    check(game.wrenches >= Logic.FILLER_MAX, "wrenches instead")
end)

test("a filler item that keeps failing is dropped so the ones behind it still arrive", function()
    local logic, rqap, game = setup()
    game.running = true
    logic:on_stage_start(true)
    game.grant_power_cells = function() error("TArray index out of range") end
    receive(logic, rqap, { "Power Cells", "Wrench" })
    logic:tick(1)
    check(game.wrenches > 0, "the wrench behind it isn't held up (test 24)")
    check_eq(#logic.pending_filler, 1, "the failing one is retried")
    for t = 1, Logic.PENDING_GIVE_UP_TRIES do
        logic:tick(1 + t * Logic.PENDING_RETRY_SECONDS)
    end
    check_eq(#logic.pending_filler, 0, "dropped in the end")
end)

test("basecamp upgrades only take effect once received", function()
    local logic, rqap = setup()
    check(not logic:allow_meta_reward("BazaarBob"), "bought but not received")
    check(not logic:allow_meta_reward("GadgetBundle1"), "gadget bundles never")
    check(logic:allow_meta_reward("Level1-0"), "rows the mod doesn't know")
    receive(logic, rqap, { "Basecamp: Bazaar Bob" })
    check(logic:allow_meta_reward("BazaarBob"), "received")
end)

test("goal needs the required difficulty", function()
    local logic, rqap, game = setup({ required_power_crystals = 1, required_difficulty = 3 })
    receive(logic, rqap, { "Power Crystal" })
    game.difficulty = "Medium"
    logic:on_end_game(true)
    check_eq(rqap.goals, 0, "Standard is below Hard")
    game.difficulty = "Heros+2"
    logic:on_end_game(true)
    check_eq(rqap.goals, 1, "Guardian I is above Hard")
end)

test("one-shot items apply once, in a run", function()
    local logic, rqap, game = setup()
    game.running = false
    local rolls = {}
    logic.random = function(a, b)
        rolls[#rolls + 1] = { a, b }
        return b or a -- the top of the range
    end
    receive(logic, rqap, { "Wrench", "Ruins Key", "Power Cells", "Wrench" })
    check_eq(game.wrenches, 0, "waits for a run")
    game.running = true
    logic:tick(0)
    check_eq(game.wrenches, 0, "waits for the stage to start")
    logic:on_stage_start(false)
    logic:tick(0)
    check_eq(game.wrenches, 2 * Logic.FILLER_MAX, "wrenches")
    check_eq(game.power_cells, Logic.FILLER_MAX, "power cells")
    check_eq(rolls[1][1], Logic.FILLER_MIN, "amounts start at the minimum")
    -- The server resends the whole list on reconnect.
    receive(logic, rqap, { "Wrench", "Ruins Key", "Power Cells", "Wrench", "Random Item" })
    check_eq(game.wrenches, 2 * Logic.FILLER_MAX, "not applied twice")
    check_eq(game.item_rarities[1], 3, "the top roll is the highest rarity")
end)

test("a received Data Log shows its popup without the log; its pickup unlocks it and is the check (test 34)", function()
    local logic, rqap, game = setup({ data_log_checks = 1 })
    game.running = true
    logic:on_stage_start(false)
    receive(logic, rqap, { "Data Log: The Punisher" })
    local row = "Superbot_Canyon_01"
    check(game.story_noticed[row], "the popup is shown")
    check(not game.stories[row], "the log is not unlocked, so the game still places its pickup (The Oracle)")
    check_eq(#rqap.sent, 0, "receiving a log is not a check")
    check(logic.received_logs[row], "remembered")
    check(not logic:story_pickup_wanted_back(row), "nothing to bring back")
    check_eq(logic:on_story(row), "quiet", "the pickup's unlock goes ahead, without its popup (test 37)")
    game.stories[row] = true
    logic:tick(1)
    check(sent_names(rqap)["Data Log: The Punisher"], "the pickup is the check")
    check_eq(logic:on_splash("story", row), "hide", "the game's own popup is hidden (test 37)")
    check_eq(logic:on_splash("story", "None"), "hide", "the row None is still hidden")
    -- A log already unlocked shows no popup.
    game.stories.Slim_Ruins_01 = true
    receive(logic, rqap, { "Data Log: The Punisher", "Data Log: Genius Investment" }, 10)
    check(game.story_noticed.Slim_Ruins_01, "the popup shows for a log already unlocked too (test 35)")
    check_eq(#rqap.sent, 1, "still nothing sent for receiving")
end)

test("a data log pickup unlocks its log as in the game and sends its check (test 34)", function()
    local logic, rqap, game = setup({ data_log_checks = 1 })
    logic.settle_ticks = 0
    game.running = true
    logic:on_stage_start(false)
    game.stories["Slim_Ruins_01"] = true
    check_eq(logic:on_story("Slim_Ruins_01"), "quiet", "the game's unlock goes ahead, without its popup")
    logic:tick(0)
    check(sent_names(rqap)["Data Log: Genius Investment"], "the pickup is a check")
    check_eq(logic:on_splash("story", "Slim_Ruins_01"), "hide", "its popup is hidden: the log is an item (test 37)")
    local vanilla = setup({ data_log_checks = 0 })
    check_eq(vanilla:on_story("Slim_Ruins_01"), nil, "logs not randomized: the game's popup stays")
    check_eq(vanilla:on_splash("story", "Slim_Ruins_01"), nil, "and shows")
    check(not logic:story_pickup_wanted_back("Slim_Ruins_01"), "nothing brought back")
    game.running = false
    logic:tick(1)
    check(game.stories["Slim_Ruins_01"], "kept at the basecamp")
end)

test("data logs are only reset once the basecamp has settled", function()
    local logic, _, game = setup({ data_log_checks = 1 })
    game.running = true
    logic:on_stage_start(false)
    game.stories["Slim_Ruins_01"] = true
    logic:on_story("Slim_Ruins_01")
    logic:story_block_failed("Slim_Ruins_01")
    game.running = false -- back at the basecamp (test 11 crashed when the reset came in its first frame)
    for _ = 1, Logic.BASECAMP_SETTLE_TICKS - 1 do
        logic:tick(1)
    end
    check(game.stories["Slim_Ruins_01"], "not reset while the basecamp loads")
    logic:tick(1)
    check(not game.stories["Slim_Ruins_01"], "reset once it has settled")
    -- A new run and a return starts the wait again.
    game.stories["Slim_Ruins_01"] = true
    game.running = true
    logic:on_stage_start(false)
    logic:on_story("Slim_Ruins_01")
    logic:story_block_failed("Slim_Ruins_01")
    logic:tick(2)
    game.running = false
    logic:tick(3)
    check(game.stories["Slim_Ruins_01"], "the wait starts again after a run")
end)

test("a data log pickup goes once its check is done, unless an older build unlocked the log", function()
    local logic, rqap, game = setup({ data_log_checks = 1 })
    game.running = true
    logic:on_stage_start(false)
    check(not logic:story_pickup_unwanted("Slim_Ruins_01"), "kept before it is picked up")
    game.stories["Slim_Ruins_01"] = true
    logic:on_story("Slim_Ruins_01")
    logic:tick(0)
    check(logic:story_pickup_unwanted("Slim_Ruins_01"), "gone after the pickup")
    check(not logic:story_pickup_unwanted("Not_A_Log"), "unknown rows are left alone")
    -- A log an older build unlocked from an item keeps its pickup until the pickup is found.
    logic.awarded_logs.Superbot_Canyon_01 = true
    check(not logic:story_pickup_unwanted("Superbot_Canyon_01"), "the pickup of an awarded log stays")
    -- With the checks off nothing is removed.
    local logic2 = setup({ data_log_checks = 0 })
    check(not logic2:story_pickup_unwanted("Slim_Ruins_01"), "kept when data log checks are off")
end)

test("the Collector is granted without a splash of the mod's own", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Basecamp: Collector" })
    check(game.rewards[R.DeadCellCollector], "collector granted")
    for _, splash in ipairs(game.splashes) do
        check(not splash:find("reward"), "no reward splash: " .. splash)
    end
end)

test("Burger Bill: freeing him is his quest check, receiving him unlocks the shooting range", function()
    local logic, rqap, game = setup()
    game.unlock_permanent_reward(R.ShootingRange) -- freed from his cage in a stage
    logic:tick(0)
    check(sent_names(rqap)["Quest: Burger Bill"], "quest check")
    logic:tick(1)
    check(not game.rewards[R.ShootingRange], "taken back until he is received")
    receive(logic, rqap, { "Basecamp: Burger Bill" }, 2)
    check(game.rewards[R.ShootingRange], "granted once received")
end)

test("deathlink both ways without echo", function()
    local logic, rqap, game = setup()
    rqap.queue({ deaths = { { source = "Friend", cause = "fell" } } })
    logic:tick(100)
    check_eq(game.killed, 1, "killed by deathlink")
    logic:on_local_death(101)
    check_eq(#rqap.deaths, 0, "not sent back")
    logic:on_local_death(200)
    check_eq(#rqap.deaths, 1, "own death sent")
end)

test("a DeathLink death that waits for the death animation is still not sent back (test 38)", function()
    local logic, rqap, game = setup()
    rqap.queue({ deaths = { { source = "Friend", cause = "" } } })
    logic:tick(100)
    check_eq(game.killed, 1, "killed")
    logic:on_local_death(100 + Logic.DEATHLINK_ECHO_SECONDS - 1)
    check_eq(#rqap.deaths, 0, "a late death from the DeathLink isn't echoed")
end)

test("no deathlink when off", function()
    local logic, rqap, game = setup({ death_link = 0 })
    rqap.queue({ deaths = { { source = "Friend", cause = "" } } })
    logic:tick(0)
    logic:on_local_death(5)
    check_eq(game.killed, 0, "not killed")
    check_eq(#rqap.deaths, 0, "not sent")
end)

test("a class the game unlocks on its own is a check and is taken back", function()
    local logic, rqap, game = setup({ starting_class = 0 })
    receive(logic, rqap, { "Class: Engineer" })
    game.unlock_class("Sentinel")
    logic:tick(0)
    check(sent_names(rqap)["Class Unlock Spot: Ranger"], "check sent")
    check(not game.classes.Sentinel, "Sentinel taken back")
    check(game.classes.Engineer, "received class kept")
    check(game.classes.Guardian, "starting class kept")
    -- Removing it is not a new unlock, and finding it again is not a second check.
    game.unlock_class("Sentinel")
    logic:tick(0)
    check_eq(#rqap.sent, 1, "one check")
end)

test("the seed's power crystal order decides which crystal comes first (Dominic, test 36)", function()
    local order = { "Water Corrupted", "Ruins Corrupted", "Oasis Corrupted", "Fields Corrupted",
        "Electrical Corrupted", "Quarry Corrupted" }
    local logic, rqap, game = setup({ required_power_crystals = 6, power_crystal_order = order })
    receive(logic, rqap, { "Power Crystal" })
    check(game.crystals[logic.level_row_by_stage["Water Corrupted"]], "the first in the seed's order")
    check(not game.crystals[logic.level_row_by_stage[ids.POWER_CRYSTAL_STAGES[1]]], "not the blue one")
    receive(logic, rqap, { "Power Crystal", "Power Crystal" })
    check(game.crystals[logic.level_row_by_stage["Ruins Corrupted"]], "then the second")
    check_eq(logic:on_splash("crystal", logic.level_row_by_stage["Oasis Corrupted"]), "hide", "the third isn't held yet")
    -- An order that doesn't name the six stages once each is ignored.
    local bad = setup({ power_crystal_order = { "Water Corrupted", "Water Corrupted", "Oasis Corrupted",
        "Fields Corrupted", "Electrical Corrupted", "Quarry Corrupted" } })
    check_eq(bad:crystal_stages(), ids.POWER_CRYSTAL_STAGES, "duplicates: the fixed order")
    check_eq(setup():crystal_stages(), ids.POWER_CRYSTAL_STAGES, "older seeds: the fixed order")
end)

test("a received card or log waits a moment after the game's own notification (test 36)", function()
    local logic, rqap, game = setup({ card_checks = 1, card_filler = 1, data_log_checks = 1 })
    logic:on_stage_start(false)
    logic:on_weapon_card("Foil") -- earned by kills: the game shows its notification
    receive(logic, rqap, { "Scout Pawn Card" }, 1)
    check(not (game.noticed or {}).GunPawn, "not on top of the earned card's notification")
    logic:tick(3)
    check(not (game.noticed or {}).GunPawn, "still waiting")
    logic:tick(7)
    check((game.noticed or {}).GunPawn, "shown once the gap is over")
    -- A log pickup shows no popup while logs are items (test 37), so the log its check gave doesn't wait.
    check_eq(logic:on_story("Slim_Ruins_01"), "quiet", "the pickup's popup is hidden")
    receive(logic, rqap, { "Scout Pawn Card", "Data Log: The Punisher" }, 8)
    check(game.story_noticed.Superbot_Canyon_01, "the received log's popup at once")
    -- At the basecamp nothing waits (the game shows nothing of its own there).
    game.running = false
    logic.card_heard_at = 20
    check(not logic:notice_waits(logic.card_heard_at, "x"), "no wait outside a run")
end)

test("crystals the game adds on its own are taken back unless received", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Power Crystal" })
    local first = logic.level_row_by_stage[ids.POWER_CRYSTAL_STAGES[1]]
    local second = logic.level_row_by_stage[ids.POWER_CRYSTAL_STAGES[2]]
    check(game.crystals[first], "received crystal granted")
    game.add_crystal(second)
    game.add_crystal(first) -- already held: nothing new
    logic:tick(0)
    check(sent_names(rqap)[ids.CRYSTAL_BY_STAGE[ids.POWER_CRYSTAL_STAGES[2]]], "check sent")
    check(not game.crystals[second], "found crystal taken back")
    check(game.crystals[first], "received crystal kept")
    check_eq(logic:crystal_count(), 1, "one crystal")
end)

test("a filler item that can't be given yet holds nothing up and is logged once", function()
    local logic, rqap, game = setup()
    local can_give = false
    game.grant_wrench = function(n)
        if not can_give then return false end
        game.wrenches = game.wrenches + n
        return true
    end
    receive(logic, rqap, { "Wrench", "Power Cells" })
    logic:tick(0)
    check(game.power_cells >= Logic.FILLER_MIN, "the power cells don't wait behind the wrench (test 24)")
    local waits = 0
    for _, line in ipairs(rqap.logs) do
        if line:find("Could not give Wrench", 1, true) then waits = waits + 1 end
    end
    check_eq(waits, 1, "logged once")
    can_give = true
    logic:tick(Logic.PENDING_RETRY_SECONDS)
    check(game.wrenches >= Logic.FILLER_MIN, "wrench given on the retry")
end)

test("a new save skips the tutorial unless the seed says otherwise", function()
    local _, _, game = setup({ skip_tutorial = 1 })
    check(game.tutorial, "tutorial skipped")
    local _, _, kept = setup({ skip_tutorial = 0 })
    check(not kept.tutorial, "tutorial kept")
end)

test("a random starting class replaces the default one", function()
    local logic, rqap, game = setup({ starting_class = 2 }, function(game)
        game.classes.Guardian = true -- every new save starts with the Guardian
    end)
    receive(logic, rqap, { "Class: Recon" }) -- the seed hands out the starting class
    logic:tick(0)
    check(game.classes.Recon, "Recon unlocked")
    check(not game.classes.Guardian, "Guardian taken back")
    check_eq(game.selected_class, "Recon", "Recon selected")
    -- Guardian is an item in this seed; receiving it unlocks it again.
    receive(logic, rqap, { "Class: Recon", "Class: Guardian" })
    check(game.classes.Guardian, "Guardian received")
end)

test("received items show the game's unlock splash once", function()
    local logic, rqap, game = setup()
    -- The game shows the class splash by itself when the class is unlocked; gadgets it doesn't.
    local unlock_class = game.unlock_class
    game.unlock_class = function(row)
        logic:on_splash("class", row)
        return unlock_class(row)
    end
    receive(logic, rqap, { "Class: Engineer", "Jetpack" })
    local shown = table.concat(game.splashes, ",")
    check(not shown:find("class:Engineer", 1, true), "the game's own splash is not repeated")
    check(shown:find("artefact:Jetpack", 1, true), "the mod shows the gadget's splash")
end)

test("received gadgets are equipped and go through the player", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Jetpack", "Ruins Key", "Power Crystal" })
    check(game.equipped.Jetpack, "jetpack equipped")
    local announced = table.concat(game.announced, ",")
    check(announced:find("artefact:Jetpack", 1, true), "gadget announced")
    check(announced:find("reward:" .. R.RoadDoor, 1, true), "key's door announced")
    check(announced:find("crystal:", 1, true), "crystal announced")
end)

test("taking back a gadget keeps the received ones equipped", function()
    local logic, rqap, game = setup()
    receive(logic, rqap, { "Jetpack" })
    game.announced = {}
    game.unlock_artefact("Grapple") -- the game unlocks one on its own
    logic:tick(0)
    check(not game.artefacts.Grapple, "grapple taken back")
    check(game.artefacts.Jetpack and game.equipped.Jetpack, "jetpack kept and equipped")
    check_eq(#game.announced, 0, "nothing announced again")
end)

test("splashes for things the mod takes back are hidden", function()
    local logic, rqap = setup()
    receive(logic, rqap, { "Class: Engineer" })
    check_eq(logic:on_splash("class", "Sentinel"), "hide", "class not received")
    -- Test 36: Ranger's lost javelin showed the class splash with Ranger owned. Classes only come from Archipelago,
    -- and the mod shows their splash itself while granting.
    check_eq(logic:on_splash("class", "Engineer"), "hide", "class received: its spot's pickup is only a check")
    check_eq(logic:on_splash("class", "Guardian"), "hide", "starting class")
    check_eq(logic:on_splash("reward", names.PERMANENT_REWARD.RoadKey), "hide", "key not received")
    check_eq(logic:on_splash("artefact", "Grapple"), "hide", "gadget not received")
    check_eq(logic:on_splash("crystal", "Oasis_Corrupt"), "hide", "crystal not received")
    check_eq(logic:on_splash("reward", names.PERMANENT_REWARD.SnapshotSam), nil, "not an Archipelago item")
    check_eq(logic:on_splash("collectable", "RuinsKey"), "hide", "key picked up, not received")
    check_eq(logic:on_splash("collectable", "AlfredCore"), nil, "quest item")
end)

test("basecamp upgrade descriptions name what each purchase holds", function()
    local rqap = fakes.rqap()
    local game = fakes.game()
    game.upgrade_table_loaded = false
    local logic = Logic.new(rqap, game, ids, names)
    rqap.queue({ connected = true, items = {}, slot_data = { required_power_crystals = 6 } })
    logic:tick(0)
    check_eq(#rqap.scouts, 1, "scouted on connect")
    local healbot = ids.LOCATIONS[ids.BASECAMP_PURCHASE["Healbot"][1]]
    local perfumer = ids.LOCATIONS[ids.BASECAMP_PURCHASE["Perfumer"][1]]
    local chef = ids.LOCATIONS[ids.BASECAMP_PURCHASE["Chef Paul"][1]]
    local listed = {}
    for _, id in ipairs(rqap.scouts[1]) do
        listed[id] = true
    end
    check(listed[healbot] and listed[perfumer] and listed[chef], "every basecamp purchase is scouted")
    -- Only locations the world has (the game lacks Price Reduction): scouting any other fails the request.
    local purchases = 0
    for _, list in pairs(ids.BASECAMP_PURCHASE) do
        purchases = purchases + #list
    end
    check_eq(#rqap.scouts[1], purchases, "count")
    check(not listed[ids.LOCATIONS["Basecamp Purchase: Price Reduction"]], "no Price Reduction")
    check_eq(purchases, 47, "the board's 47 upgrades")
    check(not listed[ids.LOCATIONS["Basecamp Purchase: Gadget Bundle 2"]], "no gadget bundles (off the board)")
    check(not listed[ids.LOCATIONS["Basecamp Purchase: Healbot 3"]], "no tiers the board lacks")
    rqap.queue({ scouted = {
        { location = healbot, item = 1, player = 2, flags = 1, own = false, item_name = "Hookshot", player_name = "Alice" },
        { location = perfumer, item = ids.ITEMS["Basecamp: Max Health"], player = 1, flags = 2, own = true,
          item_name = "Unknown Item", player_name = "Dominic" },
        { location = chef, item = ids.ITEMS["Jetpack"], player = 1, flags = 1, own = true, item_name = "Jetpack", player_name = "Dominic" },
    } })
    logic:tick(0)
    check(next(game.descriptions) == nil, "waits for the table")
    game.upgrade_table_loaded = true
    for _ = 1, Logic.DESCRIPTION_RETRY_TICKS + 1 do
        logic:tick(0)
    end
    check_eq(game.descriptions.Healbot1 and game.descriptions.Healbot1.text, "Alice's Hookshot", "another game's item")
    check_eq(game.descriptions.Perfumer.text, "Dominic's Basecamp: Max Health", "own upgrade")
    check_eq(game.descriptions.Perfumer.from_row, "MaxHealth1", "own upgrade keeps its description")
    check_eq(game.descriptions.ChefPaul.text, "Dominic's Jetpack", "own item")
    check_eq(game.descriptions.ChefPaul.from_row, nil, "no upgrade description")

    -- Offline next time: the descriptions come from the profile.
    local game2 = fakes.game()
    local logic2 = Logic.new(rqap, game2, ids, names)
    logic2:tick(0)
    check_eq(game2.descriptions.Healbot1.text, "Alice's Hookshot", "kept in the profile")
end)

test("wrenches: multiplier on what the game gives in a run, bonus for bosses", function()
    local logic, _, game = setup({ wrench_multiplier = 250, boss_wrench_bonus = 40 }, function(game)
        game.wrenches = 100
    end)
    logic:tick(0)
    game.wrenches = 110         -- picked up 10
    logic:tick(0)
    check_eq(game.wrenches, 125, "10 picked up becomes 25")
    logic:tick(0)
    check_eq(game.wrenches, 125, "the extra is not multiplied again")
    game.wrenches = 95          -- spent
    logic:tick(0)
    check_eq(game.wrenches, 95, "spending is not touched")
    logic:on_boss_killed("Mines")
    check_eq(game.wrenches, 135, "boss bonus")
    logic:tick(0)
    check_eq(game.wrenches, 135, "the bonus is not multiplied")
    game.running = false
    game.wrenches = 500         -- e.g. the save loading at the basecamp
    logic:tick(0)
    game.running = true
    logic:tick(0)
    check_eq(game.wrenches, 500, "nothing outside a run")

    local plain_logic, _, plain = setup({})
    plain.wrenches = 10
    plain_logic:tick(0)
    check_eq(plain.wrenches, 10, "no multiplier without the option")
end)

test("a data log pickup that paid nothing within the wait takes nothing back", function()
    local logic, _, game = setup({ data_log_checks = 1 })
    game.running = true
    logic:on_stage_start(false)
    game.wrenches = 20
    logic:tick(10)
    logic:on_story("Slim_Ruins_01")
    logic:tick(16)
    game.wrenches = 30
    logic:tick(16.25)
    check_eq(game.wrenches, 30, "too late to be the pickup's")
end)

test("a found card's notification is hidden only while cards are also items", function()
    local logic = setup({ card_checks = 1, card_filler = 1 })
    check_eq(logic:on_card("LongBow", names.COMPENDIUM.Weapons), "hide", "found card with card items (older seeds)")
    local checks_only = setup({ card_checks = 1, card_items = 0 })
    check_eq(checks_only:on_card("GunPawn", names.COMPENDIUM.Enemies), "show", "checks only (test 34)")
    local plain = setup()
    check_eq(plain:on_card("LongBow", names.COMPENDIUM.Weapons), "show", "card checks off")
    logic.granting = true
    check_eq(logic:on_card("Foil", names.COMPENDIUM.Weapons), "show", "a card the mod gives")
end)

test("weapon and enemy cards each have their own option, items and checks together (Dominic, 2026-12-07)", function()
    local logic, rqap = setup({ weapon_cards = 1, enemy_cards = 0 })
    check(logic:hides_found_cards("weapon"), "weapon cards are items and checks")
    check(not logic:hides_found_cards("enemy"), "enemy cards are neither")
    check_eq(logic:on_card("LongBow", names.COMPENDIUM.Weapons), "hide", "an earned weapon card shows nothing")
    check_eq(logic:on_card("GunPawn", names.COMPENDIUM.Enemies), "show", "an enemy card is as in the game")
    local sent = sent_names(rqap)
    check(sent["Hornet Bow Card"], "the weapon card's check")
    check(not sent["Scout Pawn Card"], "no enemy card check")
    local older = setup({ card_checks = 1, card_filler = 1, weapon_cards = nil })
    check(older:hides_found_cards("enemy") and older:hides_found_cards("weapon"), "older seeds: Card Checks and Card Filler")
end)

test("the starting class's spot is no check in new seeds; older seeds still send it at the start (2026-12-07)", function()
    local _, rqap = setup({ starting_class = 5, starting_class_spot = 0 })
    check(not sent_names(rqap)["Class Unlock Spot: Elementalist"], "nothing sent for the starting class")
    local _, old = setup({ starting_class = 5 })
    check(sent_names(old)["Class Unlock Spot: Elementalist"], "an older seed has the location")
end)

test("card checks are not sent while they are off", function()
    local logic, rqap, game = setup({ card_filler = 1 })
    logic:on_card("LongBow", names.COMPENDIUM.Weapons)
    receive(logic, rqap, { "Scout Pawn Card" }, 10)
    check(game.noticed.GunPawn, "the received card is announced")
    check_eq(#rqap.sent, 0, "not sent")
end)

test("a received card is announced but only joins the compendium when found (Dominic, test 29)", function()
    local logic, rqap, game = setup({ card_checks = 1, card_filler = 1 })
    receive(logic, rqap, { "Scout Pawn Card", "Hornet Bow Card" })
    check(not game.cards.GunPawn and not game.cards.LongBow, "neither card unlocked")
    check(game.noticed.GunPawn and game.noticed.LongBow, "both announced")
    check_eq(game.noticed.LongBow, names.COMPENDIUM.Weapons, "the weapon card as a weapon card")
    check_eq(#rqap.sent, 0, "no checks from received items")
    game.earned[0].LongBow = true -- earned by kills later
    logic:scan()
    check(sent_names(rqap)["Hornet Bow Card"], "earning it yourself is its check")
end)

test("a received card the player already has gives nothing and sends nothing", function()
    local logic, rqap, game = setup({ card_checks = 1, card_filler = 1 })
    game.cards.GunPawn = true
    game.granted_cards[1].GunPawn = nil
    receive(logic, rqap, { "Scout Pawn Card" })
    check(not game.granted_cards[1].GunPawn, "not given again")
    check_eq(#rqap.sent, 0, "no check")
end)

test("a weapon card earned by kills is a check, found by the save scan (test 26)", function()
    local logic, rqap, game = setup({ card_checks = 1 }, function(g)
        g.earned[0].Foil = true -- the save starts with it
    end)
    logic:scan()
    check(not sent_names(rqap)["Rapier Card"], "the save's starting cards are the baseline")
    game.earned[0].LongBow = true
    logic:scan()
    check(sent_names(rqap)["Hornet Bow Card"], "the earned card is a check")
    check_eq(#rqap.sent, 1, "only one")
    logic:scan()
    check_eq(#rqap.sent, 1, "not again")
end)

test("a weapon card seen by the weapon widget is sent once, and the scan doesn't count it again", function()
    local logic, rqap, game = setup({ card_checks = 1 })
    logic:scan()
    logic:on_weapon_card("LongBow")
    check(sent_names(rqap)["Hornet Bow Card"], "sent at once")
    game.earned[0].LongBow = true
    logic:scan()
    check_eq(#rqap.sent, 1, "not sent twice")
end)

test("many new weapon cards at once are a new baseline, not checks", function()
    local logic, rqap, game = setup({ card_checks = 1 })
    logic:scan()
    for i = 1, Logic.MAX_NEW_WEAPON_CARDS + 1 do
        game.earned[0]["W" .. i] = true
    end
    logic:scan()
    check_eq(#rqap.sent, 0, "no checks")
    game.earned[0].LongBow = true
    logic:scan()
    check(sent_names(rqap)["Hornet Bow Card"], "a card after that counts")
end)

test("a boss's card is the boss check of the stage it drops in (seeds before test 38)", function()
    local logic, rqap, game = setup()
    game.level = "Mines"
    logic:on_card("Mole", names.COMPENDIUM.Enemies)
    check(sent_names(rqap)["Defeat the Quarry Boss"], "boss check")
end)

test("boss checks are one per boss, sent when its card turns up (Dominic, test 37)", function()
    local logic, rqap, game = setup({ boss_by_card = 1 })
    logic:scan() -- the profile's baseline
    game.level = "Oasis"
    logic:on_boss_killed("Oasis")
    logic:tick(1)
    check(not sent_names(rqap)["Defeat the Oasis Boss"], "no check for the stage")
    game.cards.Tower = true -- the card the boss drops, found by the save scan
    logic:scan()
    check(sent_names(rqap)["Defeat Dr. Turret"], "the boss's own check")
    check_eq(#rqap.sent, 1, "only that one")
    logic:on_card("Mole", names.COMPENDIUM.Enemies) -- picked up: the card hook sends it at once
    check(sent_names(rqap)["Defeat Diggy Mole"], "Diggy Mole")
    -- A boss card the save already had is the baseline, not a check.
    local other, other_rqap = setup({ boss_by_card = 1 }, function(g) g.cards.Beetle = true end)
    other:scan()
    other:scan()
    check(not sent_names(other_rqap)["Defeat Beetle Royale"], "not a check")
end)

test("a splash with no widget on screen is shown later in a run", function()
    local logic, rqap, game = setup()
    game.running = false
    game.no_splash_widget = true
    receive(logic, rqap, { "Jetpack" })
    check(not table.concat(game.splashes, ","):find("artefact:Jetpack", 1, true), "not shown at the basecamp")
    game.no_splash_widget = false
    logic:tick(1)
    check(not table.concat(game.splashes, ","):find("artefact:Jetpack", 1, true), "still waiting for a run")
    game.running = true
    logic:tick(10)
    check(table.concat(game.splashes, ","):find("artefact:Jetpack", 1, true), "shown in the run")
end)

test("a splash that can't show at the basecamp keeps its tries for the run (test 35: the Ruins Key)", function()
    local logic, rqap, game = setup()
    logic.settle_ticks = 0
    game.running = false
    game.at_basecamp = function() return true end
    game.no_splash_widget = true
    receive(logic, rqap, { "Jetpack" })
    for t = 1, 60, 5 do
        logic:tick(t)
    end
    check_eq(#logic.pending_splashes, 1, "still waiting after many basecamp tries")
    game.at_basecamp = function() return false end
    game.running = true
    game.no_splash_widget = false
    logic:tick(70)
    check(table.concat(game.splashes, ","):find("artefact:Jetpack", 1, true), "shown in the run")
end)

test("Data Logs and cards are given at the basecamp when their splash can show there (test 22)", function()
    local logic, rqap, game = setup({ card_filler = 1 })
    game.running = false
    logic.settle_ticks = 0
    local ready = false
    game.splash_ready = function() return ready, "not on screen" end
    receive(logic, rqap, { "Data Log: The Punisher", "Power Cells", "Scout Pawn Card" }, 1)
    logic:tick(2)
    check(not game.story_noticed.Superbot_Canyon_01, "waits while the splash can't show")
    ready = true
    logic:tick(3)
    check(game.story_noticed.Superbot_Canyon_01, "the log's popup is shown at the basecamp")
    check(game.noticed and game.noticed.GunPawn, "the card too: the Power Cells (they need a run) no longer hold it up")
    check_eq(logic.camp_waiting[1], "Power Cells", "the Power Cells wait for the next stage")
end)

test("filler that must wait for a stage doesn't hold up a Data Log behind it (test 29)", function()
    local logic, rqap, game = setup({ card_filler = 1 })
    game.running = false
    logic.settle_ticks = 0
    game.splash_ready = function(kind) return kind == "story", "the card displayer doesn't listen" end
    receive(logic, rqap, { "Hornet Bow Card", "Data Log: The Punisher" }, 1)
    logic:tick(2)
    check(game.story_noticed.Superbot_Canyon_01, "the log's popup is shown at the basecamp")
    check(not (game.noticed and game.noticed.LongBow), "the card waits")
    game.running = true
    logic:on_stage_start(true)
    logic:tick(3)
    check(game.noticed and game.noticed.LongBow, "the card is announced when the stage starts")
    check_eq(#logic.camp_waiting, 0, "nothing left waiting")
end)

test("a trap received before the first run (at the connect, no player yet) is ignored (test 29)", function()
    local logic, rqap, game = setup()
    game.running = false
    game.no_player = true
    logic.run_seen = nil
    receive(logic, rqap, { "Stun Trap" }, 1)
    game.no_player = false
    for t = 2, 20 do logic:tick(t) end
    game.running = true
    logic:on_stage_start(true)
    for t = 21, 40 do logic:tick(t) end
    check_eq(#game.statuses, 0, "the start inventory's trap never fires")
    receive(logic, rqap, { "Stun Trap", "Stun Trap" }, 41)
    check_eq(#game.statuses, 1, "one received in the stage fires")
end)

test("a trap received at the basecamp is ignored; one received in a stage fires at once (test 27)", function()
    local logic, rqap, game = setup({ required_power_crystals = 6, trap_duration = 7 })
    game.running = false
    logic.stage_upgrades = nil
    receive(logic, rqap, { "Stun Trap" }, 50)
    for t = 51, 80 do
        logic:tick(t)
    end
    check_eq(#game.statuses, 0, "not at the basecamp")
    game.running = true
    logic.now = 100
    logic:on_stage_start(true)
    logic:tick(101)
    check_eq(#game.statuses, 0, "ignored, not kept for the run")
    receive(logic, rqap, { "Stun Trap", "Stun Trap" }, 102)
    check_eq(#game.statuses, 1, "the one received in the stage fires at once")
    check_eq(game.statuses[1].status, 7, "stun")
    check_eq(game.statuses[1].duration, 7, "trap_duration from the slot data")
    logic:tick(200)
    check_eq(#game.statuses, 1, "only once")
end)

test("traps that arrive together fire one after the other right away", function()
    local logic, rqap, game = setup()
    logic.stage_started_at = 0
    receive(logic, rqap, { "Blind Trap", "Hack Trap", "Wrench" }, 20)
    check_eq(#game.statuses, 1, "the first fires")
    check_eq(game.statuses[1].status, 16, "blind")
    check_eq(game.statuses[1].duration, Logic.TRAP_DURATION, "default duration")
    logic:tick(21)
    check_eq(#game.statuses, 2, "the next on the next tick")
    check_eq(game.statuses[2].status, 14, "hack is Confused")
    check(game.wrenches > 0, "filler behind them follows")
end)

test("a Corrupted Item Trap gives a corrupted item; with none to give it becomes a Stun Trap", function()
    local logic, rqap, game = setup()
    logic.stage_started_at = 0
    receive(logic, rqap, { "Corrupted Item Trap" }, 20)
    check_eq(#game.corrupted, 1, "corrupted item")
    check_eq(#game.statuses, 0, "no status")
    game.no_corrupted = true
    receive(logic, rqap, { "Corrupted Item Trap", "Corrupted Item Trap" }, 40)
    for t = 41, 41 + Logic.ITEM_GIVE_UP_TRIES do
        logic:tick(t)
    end
    check_eq(#game.statuses, 1, "a Stun Trap instead")
    check_eq(game.statuses[1].status, 7, "stun")
end)

test("a trap that can't fire yet holds nothing else up and survives a restart", function()
    local logic, rqap, game = setup()
    logic.stage_upgrades = nil -- in a run, but the next stage hasn't started yet
    receive(logic, rqap, { "Stun Trap", "Wrench" }, 101)
    check_eq(#game.statuses, 0, "the trap waits for the stage")
    -- The game restarts before the trap fires.
    local logic2 = Logic.new(rqap, game, ids, names)
    rqap.queue({ connected = true, items = { ids.ITEMS["Stun Trap"], ids.ITEMS["Wrench"] },
        slot_data = { required_power_crystals = 6 } })
    logic2:tick(200)
    logic2.now = 200
    logic2:on_stage_start(true)
    logic2:tick(201)
    check_eq(#game.statuses, 1, "fired once after the restart")
    check(game.wrenches > 0, "the Wrench too")
    logic2:tick(300)
    check_eq(#game.statuses, 1, "and only once")
end)

test("a trap fires while the game is paused (a data log's popup, Dominic test 27)", function()
    local logic, rqap, game = setup()
    logic.stage_started_at = 0
    game.is_paused = function() return true end
    receive(logic, rqap, { "Blind Trap" }, 20)
    check_eq(#game.statuses, 1, "at once")
end)

test("a received weapon card's notification reaching the weapon widget is not an earned card (test 32)", function()
    local logic, rqap, game = setup({ card_checks = 1, card_filler = 1 })
    local plain = game.show_card_notice
    function game.show_card_notice(row, category)
        -- In the game the weapon widget is one of the listeners called, and the mod watches it.
        if category == names.COMPENDIUM.Weapons then
            logic:on_weapon_card(row)
        end
        return plain(row, category)
    end
    receive(logic, rqap, { "Hornet Bow Card" })
    check(game.noticed.LongBow, "announced")
    check_eq(#rqap.sent, 0, "no check from the received card")
    logic:on_weapon_card("LongBow") -- earned by kills later
    check(sent_names(rqap)["Hornet Bow Card"], "earning it is its check")
end)

test("enemy card chances are written again at each stage; weapon cards use the same percent (test 32)", function()
    local logic, _, game = setup({ enemy_card_drop_rate = 10000, weapon_card_progression = 2000 })
    check_eq(game.card_percent, 10000, "applied")
    check_eq(logic:weapon_card_percent(), 2000, "weapon card progress percent, its own option")
    game.card_percent = nil
    logic:on_stage_start(true)
    logic:tick(1)
    check_eq(game.card_percent, 10000, "written again for the stage")
end)

test("the starting class shows no unlock splash, a received class does (test 32)", function()
    local logic, rqap, game = setup({ starting_class = 2, class_locations = { Recon = { start = true } } })
    game.running = true
    logic.stage_upgrades = {}
    local start_row = logic:starting_class_row()
    check(start_row ~= nil, "starting class row known")
    receive(logic, rqap, { "Class: Recon", "Class: Commando" }, 1)
    local start_shown, other_shown = false, false
    for _, s in ipairs(game.splashes) do
        if s == "class:" .. start_row then start_shown = true end
        if s == "class:" .. logic.class_row_by_name.Commando then other_shown = true end
    end
    check(not start_shown, "no splash for the starting class")
    check(other_shown, "a received class still announced")
    logic.granting = true
    check_eq(logic:on_splash("class", start_row), "hide", "the game's own splash for it is hidden while granting")
    logic.granting = false
end)

test("enemy card chances are written again when the game has put its own back (test 34)", function()
    local logic, _, game = setup({ enemy_card_drop_rate = 10000 })
    check_eq(game.card_percent, 10000, "applied")
    game.card_percent = nil
    local intact = true
    function game.card_rates_intact() return intact end
    logic:tick(5)
    check_eq(game.card_percent, nil, "left alone while intact")
    intact = false
    logic:tick(10)
    check_eq(game.card_percent, 10000, "written again once reset")
end)

test("enemy card chances are written as soon as a new map brings its own table (tests 34-35)", function()
    local key = "a"
    local logic, _, game = setup({ enemy_card_drop_rate = 10000 })
    function game.card_table_key() return key end
    logic:tick(1)
    game.card_percent = nil
    logic:tick(1.25)
    check_eq(game.card_percent, nil, "same table: nothing to do")
    key = "b"
    logic:tick(1.5)
    check_eq(game.card_percent, 10000, "the new copy is written on the next tick")
end)

-- Progress reset from the game's settings (Dominic, 2026-12-09) -----------------------------------------

local function reset_game(game)
    game.rewards, game.artefacts, game.crystals = {}, {}, {}
    game.classes = { Guardian = true } -- a new save starts with the Guardian
    game.selected_class = "Guardian"
    game.tutorial = false
    game.running = false -- reset from the settings menu, outside a run
end

local RESET_ITEMS = { "Class: Recon", "Ruins Key", "Jetpack", "Grappling Hook", "Class: Elementalist", "Power Crystal", "Wrench" }

test("a progress reset sets the fresh save up again: tutorial skipped, starting class, items given quietly", function()
    local logic, rqap, game = setup({ skip_tutorial = 1, starting_class = 2 }, function(game)
        game.classes.Guardian = true
    end)
    receive(logic, rqap, RESET_ITEMS)
    logic:tick(0)
    check_eq(game.selected_class, "Recon", "Recon selected at the start")
    local wrenches, applied = game.wrenches, rqap.get("items_applied")
    local sent = #rqap.sent
    game.splashes, game.announced, game.messages = {}, {}, {}

    reset_game(game)
    for _ = 1, Logic.RESET_TICKS + 1 do
        logic:tick(0)
    end
    check(game.tutorial, "tutorial skipped again")
    check(game.classes.Recon and game.classes.Magus, "classes given again")
    check(not game.classes.Guardian, "the Guardian taken back again")
    check_eq(game.selected_class, "Recon", "the starting class selected again")
    check(game.artefacts.Jetpack and game.artefacts.Grapple, "gadgets given again")
    check(game.rewards[R.RoadDoor], "key door open again")
    check(game.crystals.Oasis_Corrupt, "crystal given again")
    check_eq(#game.splashes + #game.announced, 0, "nothing announced again: " .. table.concat(game.splashes, ",") .. " / " .. table.concat(game.announced, ","))
    check_eq(game.wrenches, wrenches, "Wrenches not given twice")
    check_eq(rqap.get("items_applied"), applied, "one-time items stay applied")
    check_eq(#rqap.sent, sent, "no checks from the reset")
    for _, message in ipairs(game.messages) do
        check(not message:find("reset", 1, true), "no reset line on screen: " .. message)
    end

    -- Once set up again, nothing more happens.
    local calls = #game.calls
    for _ = 1, 10 do
        logic:tick(0)
    end
    check_eq(#game.calls, calls, "set up once")
end)

test("a reset the tutorial can't show (it was kept) is seen from the save losing its unlocks", function()
    local logic, rqap, game = setup({ skip_tutorial = 0, starting_class = 2 }, function(game)
        game.classes.Guardian = true
    end)
    receive(logic, rqap, RESET_ITEMS)
    for _ = 1, Logic.SCAN_EVERY_TICKS + 1 do
        logic:tick(0)
    end
    local sent = #rqap.sent
    reset_game(game)
    logic.dirty = true -- the game made new save files
    logic:tick(0)
    logic:tick(0)
    check(not game.tutorial, "the tutorial stays when the seed keeps it")
    check(game.classes.Recon and game.artefacts.Jetpack, "items given again")
    check_eq(game.selected_class, "Recon", "the starting class selected again")
    check_eq(#rqap.sent, sent, "the lost unlocks are not checks")
end)

test("the tutorial read as not done for a moment is not a reset", function()
    local logic, rqap, game = setup({ skip_tutorial = 1 })
    receive(logic, rqap, { "Jetpack" })
    local calls = #game.calls
    game.tutorial = false
    logic:tick(0)
    game.tutorial = true
    for _ = 1, 10 do
        logic:tick(0)
    end
    check_eq(#game.calls, calls, "nothing set up again")
end)

test("looks_reset needs most unlocks gone", function()
    local function snap(n)
        local rewards = {}
        for i = 1, n do rewards[tostring(i)] = true end
        return { rewards = rewards }
    end
    check(Logic.looks_reset(snap(20), snap(1)), "20 to 1")
    check(not Logic.looks_reset(snap(20), snap(6)), "20 to 6")
    check(not Logic.looks_reset(snap(3), snap(0)), "too few to tell")
    check(not Logic.looks_reset(snap(20), snap(19)), "one taken back")
end)

test("of the mod's own grants only Wrench and Power Cell amounts show on screen, and the connection (Dominic, 0.3.0)", function()
    local logic, rqap, game = setup({ trap_percentage = 20 })
    logic:on_stage_start(true)
    receive(logic, rqap, { "Wrench", "Power Cells", "Random Item", "Stun Trap", "Jetpack" })
    for _ = 1, 3 do
        logic:tick(0)
    end
    local shown = table.concat(game.messages, "\n")
    check(shown:find("Wrenches", 1, true), "wrench amount shown: " .. shown)
    check(shown:find("Power Cells", 1, true), "power cell amount shown")
    check(not shown:find("random item", 1, true), "no random item line")
    check(not shown:find("Trap", 1, true), "no trap line")
    check(shown:find("connected", 1, true), "the connection is shown")
end)

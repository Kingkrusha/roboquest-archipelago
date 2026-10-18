-- The game side: UE4SS hooks that report unlocks to the logic, and the calls that grant items.
--
-- Function and class names come from the game's reflection data (/Script/RoboQuest). Hooks on
-- Blueprint events use the Blueprint class path. Every game call is wrapped in pcall so a wrong
-- guess shows up in the log instead of breaking the mod.

local Game = {}

local MODULE = "/Script/RoboQuest."
local BP_GAME_INSTANCE = "/Game/Blueprint/GameSystem/GameInstance/BP_AGameInstance.BP_AGameInstance_C"
local BP_GAME_STATE = "/Game/Blueprint/GameSystem/GameState/BP_GameState_Generator.BP_GameState_Generator_C"
local BP_INGAME_CONTROLLER = "/Game/Blueprint/Player/BP_IngamePlayerController.BP_IngamePlayerController_C"

-- Into RoboquestAP.log (and the UE4SS console) when the native part is loaded.
local log = function(text)
    if RQAP and RQAP.log then
        RQAP.log(tostring(text))
    else
        print("[RoboquestAP] " .. tostring(text) .. "\n")
    end
end

local Overlay = require("rqap_overlay")
local clock = os.clock

local ok_helpers, UEHelpers = pcall(require, "UEHelpers")
if not ok_helpers then
    UEHelpers = nil
end

local function valid(object)
    return object ~= nil and object.IsValid ~= nil and object:IsValid()
end

local function to_text(value)
    local kind = type(value)
    if (kind == "userdata" or kind == "table") and value.ToString then
        return value:ToString()
    end
    return tostring(value)
end

-- UEHelpers (shipped with UE4SS) first, then a fallback.
local function from_helpers(name)
    if UEHelpers and UEHelpers[name] then
        local ok, result = pcall(UEHelpers[name])
        if ok and valid(result) then
            return result
        end
    end
    return nil
end

local function world()
    local result = from_helpers("GetWorld")
    if result then
        return result
    end
    local result = FindFirstOf("World")
    return valid(result) and result or nil
end

local function game_instance()
    local helper = from_helpers("GetGameInstance")
    if helper then
        return helper
    end
    local w = world()
    if w then
        local ok, gi = pcall(function() return w.OwningGameInstance end)
        if ok and valid(gi) then
            return gi
        end
    end
    local gi = FindFirstOf("BP_AGameInstance_C")
    return valid(gi) and gi or nil
end

local function game_state()
    local helper = from_helpers("GetGameStateBase")
    if helper then
        return helper
    end
    local w = world()
    if not w then
        return nil
    end
    local ok, gs = pcall(function() return w.GameState end)
    return (ok and valid(gs)) and gs or nil
end

local function local_player()
    local gs = game_state()
    if not gs then
        return nil
    end
    local ok, player = pcall(function() return gs:GetLocalPlayerRef() end)
    return (ok and valid(player)) and player or nil
end

local function player_controller()
    local pc = from_helpers("GetPlayerController")
    if pc then
        return pc
    end
    pc = FindFirstOf("BP_IngamePlayerController_C")
    if valid(pc) then
        return pc
    end
    pc = FindFirstOf("BP_APlayerController_C")
    return valid(pc) and pc or nil
end

local function game_mode()
    local helper = from_helpers("GetGameModeBase")
    if helper then
        return helper
    end
    local w = world()
    if w then
        local ok, gm = pcall(function() return w.AuthorityGameMode end)
        if ok and valid(gm) then
            return gm
        end
    end
    return nil
end

-- Calls object:fn(...) and reports failures. Returns ok, result.
local function call(what, object, fn, ...)
    if not valid(object) then
        log(what .. ": object not available")
        return false
    end
    local args = { ... }
    local ok, result = pcall(function() return object[fn](object, table.unpack(args)) end)
    if not ok then
        log(what .. " failed: " .. tostring(result))
    end
    return ok, result
end

-- The adapter rqap_logic.lua uses -------------------------------------------------------------------

Game.adapter = {}
local A = Game.adapter

function A.ready()
    return game_instance() ~= nil
end

-- In a run (not the basecamp or the menu): the player exists and the game state is the run's
-- (AGameState.bGameStateGenerator) or reports a level (the basecamp reports "None").
function A.in_run()
    local gs = game_state()
    if not gs or not local_player() then
        return false
    end
    local ok, generator = pcall(function() return gs.bGameStateGenerator end)
    if ok and generator == true then
        return true
    end
    local level = A.current_level()
    return level ~= nil and level ~= "" and level ~= "None"
end

-- The basecamp: the player exists and no run is going.
function A.at_basecamp()
    return local_player() ~= nil and not A.in_run()
end

-- On screen only; the logic logs its messages itself.
function A.message(text)
    Overlay.show(text, clock())
end

-- The profile save object (BP_SaveGame_Profile_C) that holds the player's unlocks.
local function save_profile()
    local gi = game_instance()
    if not gi then
        return nil
    end
    local ok, profile = pcall(function() return gi.SaveGameProfile end)
    return (ok and valid(profile)) and profile or nil
end

local function unwrap(value)
    local kind = type(value)
    if (kind == "userdata" or kind == "table") and value.get then
        return value:get()
    end
    return value
end

-- Reads one save collection into a set of strings. Returns nil if it can't be read.
local function read_set(profile, property, is_map)
    local ok, container = pcall(function() return profile[property] end)
    if not ok or container == nil then
        return nil
    end
    local result = {}
    local ok_each, err = pcall(function()
        container:ForEach(function(a, b)
            if is_map then
                if unwrap(b) == true then
                    result[to_text(unwrap(a))] = true
                end
            elseif type(a) == "number" then -- TArray: index, element
                result[to_text(unwrap(b))] = true
            else -- TSet: element
                result[to_text(unwrap(a))] = true
            end
        end)
    end)
    if not ok_each then
        log("Reading " .. property .. " failed: " .. tostring(err))
        return nil
    end
    return result
end

-- What the save holds, as sets of strings (permanent rewards by number). nil while unavailable.
function A.snapshot()
    local profile = save_profile()
    if not profile then
        return nil
    end
    local fields = {
        { "rewards", "PermanentRewards" },
        { "artefacts", "UnlockedArtefacts" },
        { "classes", "UnlockedPlayerClasses" },
        { "crystals", "CrystalsFound", true },
        { "achievements", "Achievements" },
    }
    local snapshot = {}
    for _, field in ipairs(fields) do
        local values = read_set(profile, field[2], field[3])
        if values == nil then
            return nil
        end
        snapshot[field[1]] = values
    end
    return snapshot
end

-- With announce, a received item goes through the player when there is one (in a level or the
-- basecamp), the way the game's own pickups do, so the game shows its unlock splash. The game
-- instance call after it is what saves it; it does nothing when the player call already did.
local function through_player(announce, what, fn, ...)
    local player = announce and local_player() or nil
    if player then
        call(what, player, fn, ...)
    end
end

function A.unlock_permanent_reward(value, announce)
    through_player(announce, "Player UnlockPermanentReward", "UnlockPermanentReward", value)
    return (call("UnlockPermanentReward", game_instance(), "UnlockPermanentReward", value))
end

function A.has_permanent_reward(value)
    local ok, result = call("HasPermanentReward", game_instance(), "HasPermanentReward", value)
    if not ok then
        return nil -- can't be asked now
    end
    return result == true
end

function A.clear_permanent_rewards()
    return (call("ClearPermanentRewards", game_instance(), "ClearPermanentRewards"))
end

-- bInstantEquip: a gadget picked up in a level is equipped right away.
function A.unlock_artefact(row, announce)
    through_player(announce, "UnlockNewArtefact", "UnlockNewArtefact", FName(row), true, false)
    return (call("UnlockArtefact", game_instance(), "UnlockArtefact", FName(row)))
end

function A.reset_artefacts()
    return (call("ResetUnlockedArtefacts", game_instance(), "ResetUnlockedArtefacts"))
end

-- Gadgets the player has equipped (the basecamp selection, kept in the save).
function A.is_equipped(row)
    local ok, result = call("IsCurrentArtefact", game_instance(), "IsCurrentArtefact", FName(row))
    return ok and result == true
end

-- Takes a gadget off the player in the level in progress (test 5: Fire Boots picked up in a level
-- stayed equipped after they were taken back).
function A.unequip_artefact(row)
    local removed = false
    local player = local_player()
    if player then
        for index = 5, 0, -1 do
            local ok, equipped = pcall(function() return player:IsCurrentArtefact(FName(row), index) end)
            if ok and equipped == true and call("RemoveArtefact", player, "RemoveArtefact", index) then
                removed = true
            end
        end
    end
    call("RemoveCurrentArtefact", game_instance(), "RemoveCurrentArtefact", FName(row))
    return removed
end

function A.equip_artefact(row)
    if A.is_equipped(row) then
        return true
    end
    call("AddCurrentArtefact", game_instance(), "AddCurrentArtefact", FName(row))
    return A.is_equipped(row)
end

function A.unlock_class(row)
    return (call("UnlockPlayerClass", game_instance(), "UnlockPlayerClass", FName(row)))
end

function A.add_crystal(level_row, announce)
    through_player(announce, "Player AddCrystalFound", "AddCrystalFound", FName(level_row))
    return (call("AddCrystalFound", game_instance(), "AddCrystalFound", FName(level_row)))
end

-- Removes one element from a save collection (TSet or TMap) and the player's runtime copy if it
-- has one. True if it is gone from the save afterwards.
local function remove_from(property, key)
    local profile = save_profile()
    if not profile then
        return false
    end
    local ok, err = pcall(function() profile[property]:Remove(FName(key)) end)
    if not ok then
        log("Removing " .. key .. " from " .. property .. " failed: " .. tostring(err))
        return false
    end
    local player = local_player()
    if player then
        pcall(function() player[property]:Remove(FName(key)) end)
    end
    local ok_check, still = pcall(function() return profile[property]:Contains(FName(key)) end)
    return not (ok_check and still == true)
end

-- The player's own copy of the permanent rewards (what a level checks while it runs); the save's
-- copy is changed through the game instance.
function A.remove_player_reward(value)
    local player = local_player()
    if not player then
        return false
    end
    local ok, err = pcall(function() player.PermanentRewards:Remove(value) end)
    if not ok then
        log("Removing reward " .. tostring(value) .. " from the player failed: " .. tostring(err))
    end
    return ok
end

function A.remove_class(row)
    return remove_from("UnlockedPlayerClasses", row)
end

function A.remove_crystal(level_row)
    return remove_from("CrystalsFound", level_row)
end

function A.create_meta_reward(row)
    return (call("CreateMetaReward", local_player(), "CreateMetaReward", FName(row), false))
end

function A.wrench_amount()
    local ok, amount = pcall(function() return game_instance():GetWrenchAmount() end)
    if ok and type(amount) == "number" then
        return amount
    end
    ok, amount = pcall(function() return local_player():GetWrenchAmount() end)
    return (ok and type(amount) == "number") and amount or nil
end

local function wrench_amounts()
    local ok_gi, gi_amount = pcall(function() return game_instance():GetWrenchAmount() end)
    local ok_player, player_amount = pcall(function() return local_player():GetWrenchAmount() end)
    return ok_gi and gi_amount or nil, ok_player and player_amount or nil
end

-- UNCONFIRMED which of the two adds wrenches; the amounts before and after are logged to find out.
function A.grant_wrench(amount)
    local gi_before, player_before = wrench_amounts()
    local player = local_player()
    if player then
        call("OnGrantWrench", player, "OnGrantWrench", amount, true)
    end
    local gi_after, player_after = wrench_amounts()
    local function grew(before, after)
        return before ~= nil and after ~= nil and after > before
    end
    if not grew(gi_before, gi_after) and not grew(player_before, player_after) then
        call("UpdateWrenchAmount", game_instance(), "UpdateWrenchAmount", amount, "Archipelago")
        gi_after, player_after = wrench_amounts()
    end
    log(("Wrenches: game %s -> %s, player %s -> %s"):format(tostring(gi_before), tostring(gi_after),
        tostring(player_before), tostring(player_after)))
    if gi_before == nil and player_before == nil then
        return true -- can't tell; don't hold up the items after it
    end
    return grew(gi_before, gi_after) or grew(player_before, player_after)
end

-- Takes wrenches away again (the game spends them the same way). True if a count went down.
function A.take_wrenches(amount)
    local gi_before, player_before = wrench_amounts()
    call("UpdateWrenchAmount", game_instance(), "UpdateWrenchAmount", -amount, "Archipelago")
    local gi_after, player_after = wrench_amounts()
    log(("Wrenches taken back: game %s -> %s, player %s -> %s"):format(tostring(gi_before), tostring(gi_after),
        tostring(player_before), tostring(player_after)))
    local function fell(before, after)
        return before ~= nil and after ~= nil and after < before
    end
    return fell(gi_before, gi_after) or fell(player_before, player_after)
end

-- Power cells are "tickets" in the game's code (Character_Player.CurrentTicket, found in the object
-- dump after test 10). OnGrantPowerCell(Amount: float) only plays the pickup feedback, so test 9's
-- power cells showed a message and left the count alone. AddTicket(amount, bStarting) adds them; the
-- count is a per-run value, so they have to be given during a run.
local function current_tickets(player)
    local ok, value = pcall(function() return player.CurrentTicket end)
    if ok and type(value) == "userdata" then
        local got, inner = pcall(function() return value:get() end)
        value = got and inner or nil
    end
    return (ok and type(value) == "number") and value or nil
end

function A.grant_power_cells(amount)
    local player = local_player()
    if not player then
        return false
    end
    local before = current_tickets(player)
    local ok = call("AddTicket", player, "AddTicket", amount, false)
    local after = current_tickets(player)
    log(("Power cells (%d): CurrentTicket %s -> %s"):format(amount, tostring(before), tostring(after)))
    if before ~= nil and after ~= nil then
        if after > before then
            return true
        end
        -- The call did nothing: write the count, then show the pickup feedback.
        local written, err = pcall(function() player.CurrentTicket = before + amount end)
        log(written and ("Wrote CurrentTicket directly: " .. before .. " -> " .. (before + amount))
            or ("Writing CurrentTicket failed: " .. tostring(err)))
        call("OnGrantPowerCell", player, "OnGrantPowerCell", amount)
        return written
    end
    return ok
end

-- Corrupted items (EItemRarity Corrupted, 4) have downsides and are never given. GetItemRow fills an
-- Item struct (Rarity at its end); if that can't be read, a row name with "Corrupt" in it counts.
local rarity_unreadable_logged = false
local function item_is_corrupted(gs, row)
    if row:lower():find("corrupt") then
        return true
    end
    local out = {}
    local ok = pcall(function() return gs:GetItemRow(FName(row), out, true) end)
    local rarity = ok and out.Rarity
    if type(rarity) == "number" then
        return rarity == 4
    end
    if not rarity_unreadable_logged then
        rarity_unreadable_logged = true
        log("The rarity of item " .. row .. " could not be read (" .. tostring(ok and rarity) .. ")")
    end
    return false
end

-- Gives the player a random item (DT_Items: perks and upgrades) of the given EItemRarity (0 Common,
-- 1 Rare, 2 Epic, 3 Legendary) straight into the inventory, like picking it up: test 7's dropped items
-- did not always land at the player. Rerolls items the player has and corrupted ones. Returns the row.
local no_item_logged = {}
function A.give_random_item(rarity)
    local player = local_player()
    local gs = game_state()
    if not player or not gs then
        return false
    end
    local row
    for _ = 1, 8 do
        -- (SeedID LocalLoot (5), Rarity, ExcludedItemRows, bFromChest): test 6 passed the rarity first and
        -- got a garbage row back.
        local ok, rolled = call("GetRandomItemRowFromRarity", gs, "GetRandomItemRowFromRarity", 5, rarity, {}, true)
        rolled = ok and to_text(rolled) or nil
        if rolled == nil or rolled == "None" or not rolled:match("^[%w_%-%+%.]+$") then
            if not no_item_logged[rarity] then
                no_item_logged[rarity] = true
                log("No item row for rarity " .. tostring(rarity) .. ": " .. (rolled and ("%q"):format(rolled) or "nil"))
            end
            break
        end
        if not item_is_corrupted(gs, rolled) then
            local owned_ok, owned = pcall(function() return player:GetItemRefByRowName(FName(rolled)) end)
            if not (owned_ok and valid(owned)) then
                row = rolled
                break
            end
            row = row or rolled -- one the player has, if nothing better turns up
        end
    end
    if not row then
        return false
    end
    -- (ItemRowName, RandomSeed, bFromPerkSelector, bFromRunSave)
    local ok = call("OnPickItem", player, "OnPickItem", FName(row), math.random(1, 1000000), false, false)
    if ok then
        log("Gave item " .. row .. " (rarity " .. tostring(rarity) .. ")")
    end
    return ok and row
end

function A.grant_missing_card(category)
    local gs = game_state()
    local fn = category == 0 and "GetMissingWeaponCards" or "GetMissingEnemyCards"
    local ok, missing = call(fn, gs, fn)
    if not ok or missing == nil then
        return false
    end
    local first
    pcall(function()
        missing:ForEach(function(_, element)
            if not first then
                first = to_text(element:get())
            end
        end)
    end)
    if not first then
        return false
    end
    local ok = call("OnLootCompendiumCard", game_instance(), "OnLootCompendiumCard", FName(first), category)
    if ok then
        A.show_card_splash(first, category)
    end
    return ok
end

function A.is_story_unlocked(row)
    local ok, result = call("IsStoryUnlocked", game_instance(), "IsStoryUnlocked", FName(row))
    return ok and result == true
end

function A.unlock_story(row)
    return (call("UnlockStory", player_controller(), "UnlockStory", FName(row)))
end

-- For testing: the data log rows to hand out first, one per line in test_log_rows.txt next to the Scripts
-- folder (so a pickup that is easy to find can be tested). Nothing when the file is missing.
function A.preferred_log_rows()
    local rows = {}
    pcall(function()
        local source = debug.getinfo(1, "S").source:gsub("^@", "")
        local dir = source:match("^(.*)[/\\][^/\\]*$")
        local file = io.open(dir .. "/../test_log_rows.txt", "r")
        if file then
            for line in file:lines() do
                local row = line:match("^%s*(%S+)%s*$")
                if row then
                    rows[#rows + 1] = row
                end
            end
            file:close()
        end
    end)
    return rows
end

-- Takes data logs back out of the save. The profile has no property for them (they live in the
-- compendium data, which the profile keeps as a string), and the game has no call to lock a single log,
-- only ResetStoryUnlocked for all of them. So all are cleared and the ones to keep unlocked again. Test 10
-- crashed 18 s after such a reset in a stage (the story capsule widget of the pickup was still around),
-- so the logic does this at the basecamp only.
function A.reset_stories(keep)
    if not call("ResetStoryUnlocked", game_instance(), "ResetStoryUnlocked") then
        return false
    end
    for _, row in ipairs(keep) do
        A.unlock_story(row)
    end
    log("Reset the data logs and unlocked " .. #keep .. " again")
    return true
end

-- Tutorial ------------------------------------------------------------------------------------------

-- True or false; nil while the game instance can't be asked.
function A.tutorial_done()
    local gi = game_instance()
    if not gi then
        return nil
    end
    local ok, done = pcall(function() return gi:IsTutorialValidated() end)
    if ok and type(done) == "boolean" then
        return done
    end
    return nil
end

-- Marks the tutorial level and every tutorial tip as done, as if the player had seen them.
function A.skip_tutorial()
    local gi = game_instance()
    local ok = call("SetTutorialCompleted", gi, "SetTutorialCompleted")
    for _, tip in ipairs({ "Class", "Crystal", "Difficulty", "Gadget", "InfiniteRun", "Sunglasses", "WeaponSorting", "Wrench" }) do
        local fn = "SetTutorial" .. tip .. "Validate"
        call(fn, gi, fn)
    end
    return ok and A.tutorial_done() ~= false
end

-- Classes -------------------------------------------------------------------------------------------

function A.current_class()
    local ok, row = call("GetPlayerClass", game_instance(), "GetPlayerClass")
    return ok and to_text(row) or nil
end

-- The run recap's ranks by level as { level = rank }, or nil and why not. The call may hand back the map
-- itself, its parameter wrapper (test 7: "ForEach" was nil on it), or a plain table.
local function run_recap_ranks()
    local gi = game_instance()
    local ok, map = pcall(function() return gi:GetRunRecapRankByLevels() end)
    if not ok then
        return nil, tostring(map)
    end
    local ranks = {}
    local function add(key, value)
        local k = to_text(type(key) == "userdata" and key.get and key:get() or key)
        local v = type(value) == "userdata" and value.get and value:get() or value
        if type(v) == "number" then
            ranks[k] = v
        end
    end
    local readers = {
        function(m) m:ForEach(add) end,
        function(m) m:get():ForEach(add) end,
        function(m) for key, value in pairs(m) do add(key, value) end end,
    }
    for _, read in ipairs(readers) do
        local ok_read = pcall(read, map)
        if ok_read and next(ranks) then
            return ranks
        end
    end
    return ranks, ("unreadable " .. type(map))
end

local rank_lookup_logged = {}

-- ERank (0 S, 1 A, 2 B, ...) of a finished stage: the run recap's rank for the level, else (unless
-- recap_only, and only when the recap can't be read) the game state's last rank. nil when neither answers.
-- Test 7: "last rank" was one stage off for some stages, so the recap is preferred and every lookup is logged.
function A.stage_rank(level, recap_only)
    local ranks, why = run_recap_ranks()
    local listed = {}
    for name, rank in pairs(ranks or {}) do
        listed[#listed + 1] = name .. "=" .. tostring(rank)
    end
    table.sort(listed)
    local gs = game_state()
    local ok, last = pcall(function() return gs:GetLastRank({}, {}, {}) end)
    local line = ("Rank lookup for %s: recap {%s}%s, last rank %s"):format(tostring(level), table.concat(listed, ", "),
        why and (" (" .. why .. ")") or "", ok and tostring(last) or "?")
    -- A stage that never finishes (a death) is retried for a while; the same answer is logged once.
    if rank_lookup_logged[level] ~= line then
        rank_lookup_logged[level] = line
        log(line)
    end
    if ranks and type(ranks[level]) == "number" then
        return ranks[level], "run recap"
    end
    if recap_only or (ranks and next(ranks)) then
        return nil
    end
    if ok and type(last) == "number" then
        return last, "last rank"
    end
    return nil
end

-- DT_Difficulty row name of the difficulty being played.
function A.current_difficulty()
    local ok, row = call("GetCurrentDifficulty", game_instance(), "GetCurrentDifficulty")
    return ok and to_text(row) or nil
end

function A.select_class(row)
    return (call("SetPlayerClass", game_instance(), "SetPlayerClass", FName(row)))
end

-- Unlock splashes -----------------------------------------------------------------------------------

-- The in-game "unlocked" splash (UnlockTextWidget). The player hands it out; if that fails, the one
-- the HUD has on screen. nil (and why) when there is none, e.g. in the menu.
local function unlock_widget()
    local player = local_player()
    if player then
        local ok, widget = pcall(function() return player:OnBlueprintGetUnlockTextWidget() end)
        if ok and valid(widget) then
            return widget
        end
    end
    local ok, all = pcall(FindAllOf, "UnlockTextWidget")
    if ok and type(all) == "table" then
        local fallback
        for _, widget in ipairs(all) do
            if valid(widget) then
                local ok_shown, shown = pcall(function() return widget:IsInViewport() end)
                if ok_shown and shown then
                    return widget
                end
                fallback = fallback or widget
            end
        end
        if fallback then
            return fallback
        end
    end
    return nil, player and "the player has no splash widget" or "no player"
end

local SPLASH = {
    class = function(w, value) w:OnUnlockedClass(FName(value)) end,
    artefact = function(w, value) w:OnUnlockedArtefact(FName(value), false) end,
    reward = function(w, value) w:OnUnlockedPermanentReward(value) end,
    crystal = function(w, value) w:OnUnlockedCrystal(FName(value)) end,
}

local splash_states_logged = 0
local bound_widget -- defined with the delegate code below
local broadcast_splash -- defined with the delegate code below
local reset_splash_state, release_widget -- defined with the hiding code below
local splash_checks = {} -- { at =, widget =, kind =, value = }: the widget looked at again a second after the call

-- Shows the game's splash for something the mod just unlocked. False if there is no splash now.
function A.show_unlock(kind, value)
    -- Test 15: no splash of the mod's own was ever seen after the mod had hidden one; whatever the
    -- hiding left on the widgets is undone first.
    reset_splash_state()
    local target = bound_widget(kind)
    if target then
        release_widget(target)
    end
    -- A class or crystal splash is what the game does itself: its delegate is broadcast, so every listener
    -- (the text, the big class screen) is called the way a pickup does it.
    if (kind == "class" or kind == "crystal") and broadcast_splash(kind, value) then
        return true
    end
    local widget = bound_widget(kind)
    local source = widget and "listener" or "player"
    local why
    if not widget then
        widget, why = unlock_widget()
    end
    if not widget or not SPLASH[kind] then
        log("No unlock splash for " .. kind .. " " .. tostring(value) .. ": " .. tostring(why or "unknown kind"))
        return false
    end
    local ok, err = pcall(SPLASH[kind], widget, value)
    if not ok then
        log("Unlock splash for " .. kind .. " " .. tostring(value) .. " failed: " .. tostring(err))
    elseif splash_states_logged < 8 then
        -- Test 13: the call went through but nothing was seen on screen; what the widget looks like now.
        splash_states_logged = splash_states_logged + 1
        local function read(fn)
            local ok_read, result = pcall(fn)
            return ok_read and tostring(result) or ("(" .. tostring(result) .. ")")
        end
        log(("Splash widget %s (%s) after %s %s: visibility %s, visible %s, in viewport %s, opacity %s"):format(
            read(function() return widget:GetClass():GetFName():ToString() end), source, kind, tostring(value),
            read(function() return widget:GetVisibility() end), read(function() return widget:IsVisible() end),
            read(function() return widget:IsInViewport() end), read(function() return widget:GetRenderOpacity() end)))
        splash_checks[#splash_checks + 1] = { at = clock() + 1.0, widget = widget, kind = kind, value = value }
    end
    return ok
end

-- Hiding a splash. The game loads a splash's effects before it appears, so telling it to hide when
-- it is asked for is too early (test 3). Instead the widget is made invisible then and kept so while
-- the splash plays; if the game's display call (DisplayNotify) can be hooked, it is done there too.
local HIDE_SECONDS = 15 -- test 15: a hidden reward splash came back several seconds after 7 s
local PENDING_SECONDS = 20
local LAYOUT = { artefact = 0, class = 1, crystal = 2, collectable = 5 } -- EUnlockLayout; rewards vary
local hide = {
    pending = {},   -- { layout = n or nil, kind, value, at }
    kept = {},      -- other widgets hidden for a class splash: address -> { widget, visibility to give back }
    widget = nil,   -- the widget kept hidden
    visibility = nil,
    until_time = 0,
}

local function set_hidden(widget)
    pcall(function() widget:SetVisibility(2) end) -- ESlateVisibility::Hidden
    -- Test 5: the Ranger splash still showed while hidden, so it is also made fully transparent.
    pcall(function() widget:SetRenderOpacity(0.0) end)
end

-- The big "class unlocked" screen, if the controller has one (OnBlueprintGetUnlockClassWidget).
local function class_unlock_widget()
    local pc = player_controller()
    if not pc then
        return nil
    end
    local ok, widget = pcall(function() return pc:OnBlueprintGetUnlockClassWidget() end)
    return (ok and valid(widget)) and widget or nil
end

-- Gives back the widgets hidden for a class splash; done when a splash should be seen.
local function restore_kept()
    for _, kept in pairs(hide.kept) do
        local widget = kept.widget
        if valid(widget) then
            pcall(function() widget:SetRenderOpacity(1.0) end)
            pcall(function() widget:SetVisibility(kept.visibility) end)
        end
    end
    hide.kept = {}
end

-- Lua sees a new wrapper for each lookup of the same object, so widgets are told apart by address.
local function address(widget)
    local ok, result = pcall(function() return widget:GetAddress() end)
    return ok and result or widget
end

-- Hides a widget besides the splash for the rest of the splash, and keeps it hidden afterwards: test 6
-- showed an empty class unlock screen once the class splash was shown again (it waits for the player).
local function keep_hidden(widget)
    local key = address(widget)
    if hide.kept[key] == nil then
        local ok, visibility = pcall(function() return widget:GetVisibility() end)
        visibility = (ok and type(visibility) == "number" and visibility ~= 2 and visibility ~= 1) and visibility or 4
        hide.kept[key] = { widget = widget, visibility = visibility }
    end
    hide.extra = hide.extra or {}
    hide.extra[#hide.extra + 1] = widget
    set_hidden(widget)
end

local function widget_class_name(widget)
    local ok, name = pcall(function() return widget:GetClass():GetFName():ToString() end)
    return ok and name or "?"
end

-- While a class or data log splash is hidden: the other widgets that belong to it. Looked up by their class
-- names (test 10: walking every UserWidget in every tick made the game slow); at most every 0.3 s.
local UNLOCK_WIDGET_CLASSES = { "WGT_UnlockText_C", "WGT_ArtefactUnlock_C" }
local STORY_WIDGET_CLASSES = { "WGT_StoryCapsule_Entry_C" }
local last_widget_scan = 0

local function hide_widgets_of(classes)
    for _, class_name in ipairs(classes) do
        local ok, all = pcall(FindAllOf, class_name)
        if ok and type(all) == "table" then
            for _, widget in ipairs(all) do
                local key = valid(widget) and address(widget)
                if key and key ~= hide.widget_address and hide.kept[key] == nil then
                    local shown_ok, shown = pcall(function() return widget:IsVisible() end)
                    if shown_ok and shown then
                        keep_hidden(widget)
                        log("Also hid " .. class_name)
                    end
                end
            end
        end
    end
end

local function hide_unlock_widgets()
    local now = clock()
    if now - last_widget_scan < 0.3 then
        return
    end
    last_widget_scan = now
    hide_widgets_of(UNLOCK_WIDGET_CLASSES)
    if hide.scan_story then
        hide_widgets_of(STORY_WIDGET_CLASSES)
    end
end

-- Test 8: the Ranger spot still showed "class unlocked" text and sound with the picture blanked. Lists
-- the visible widgets so the next log shows which one that is.
local function log_visible_widgets(tag)
    local ok, all = pcall(FindAllOf, "UserWidget")
    if not ok or type(all) ~= "table" then
        return
    end
    local counts, order = {}, {}
    for _, widget in ipairs(all) do
        if valid(widget) then
            local shown_ok, shown = pcall(function() return widget:IsVisible() end)
            if shown_ok and shown then
                local name = widget_class_name(widget)
                if not counts[name] then
                    order[#order + 1] = name
                    counts[name] = 0
                end
                counts[name] = counts[name] + 1
            end
        end
    end
    local listed = {}
    for _, name in ipairs(order) do
        listed[#listed + 1] = name .. " x" .. counts[name]
    end
    log("Visible widgets (" .. tag .. "): " .. table.concat(listed, ", "))
end

-- hide_me: also tell the splash to go away (not when another splash is coming up on it).
local function end_hiding(hide_me)
    hide.extra = nil
    hide.scan = false
    if hide.widget and valid(hide.widget) then
        local widget = hide.widget
        if hide_me then
            pcall(function() widget:HideMe() end)
        end
        local visibility = hide.visibility or 4 -- SelfHitTestInvisible
        pcall(function() widget:SetVisibility(visibility) end)
        pcall(function() widget:SetRenderOpacity(1.0) end)
    end
    hide.widget, hide.visibility = nil, nil
end

reset_splash_state = function()
    if hide.widget then
        end_hiding(false)
    end
end

-- Gives one widget back what the hiding took from it (it may be among the widgets kept hidden).
release_widget = function(widget)
    local kept = hide.kept[address(widget)]
    if kept then
        hide.kept[address(widget)] = nil
        pcall(function() widget:SetVisibility(kept.visibility) end)
    end
    pcall(function() widget:SetRenderOpacity(1.0) end)
end

local story_widgets_logged = false
local function start_hiding(widget, entry, quiet)
    if hide.widget == nil then
        local ok, visibility = pcall(function() return widget:GetVisibility() end)
        hide.visibility = (ok and type(visibility) == "number" and visibility ~= 2) and visibility or nil
    end
    hide.widget = widget
    hide.widget_address = address(widget)
    -- Test 9: a data log's splash came several seconds late, and the gadget screen that follows the
    -- Ranger spot showed up a second after the class splash; the search for unlock widgets runs on its own
    -- clock now, not only while the splash widget itself is kept hidden.
    local story = entry.kind == "story"
    hide.until_time = clock() + (story and 20 or HIDE_SECONDS)
    set_hidden(widget)
    if entry.kind == "class" or story then
        if entry.kind == "class" then
            local extra = class_unlock_widget()
            if extra and extra ~= widget then
                keep_hidden(extra)
                if not quiet then
                    log("Also hid the class unlock screen (" .. widget_class_name(extra) .. ")")
                end
            end
        end
        hide.scan = true
        hide.scan_story = story -- test 10: a data log's late splash is WGT_StoryCapsule_Entry_C
        hide.scan_until = clock() + (story and 20 or 12)
        hide_unlock_widgets()
        if not quiet then
            if not story or not story_widgets_logged then -- the list is a hitch, so a data log gets it once
                story_widgets_logged = story or story_widgets_logged
                log_visible_widgets(entry.kind .. " splash hidden")
                hide.log_again = clock() + 1
                hide.log_again_tag = "1 s later"
            end
        end
    end
    pcall(function() widget:HideMe() end)
    if not quiet then
        log("Hid the splash for " .. entry.kind .. " " .. tostring(entry.value))
    end
end

-- A splash is about to be displayed. Takes the matching hide request, if any.
local function take_pending(layout, keep)
    local now = clock()
    for i = #hide.pending, 1, -1 do
        if now - hide.pending[i].at > PENDING_SECONDS then
            table.remove(hide.pending, i)
        end
    end
    for i, entry in ipairs(hide.pending) do
        if entry.layout == nil or entry.layout == layout then
            if keep then
                return entry
            end
            return table.remove(hide.pending, i)
        end
    end
    return nil
end

-- Keeps a hidden splash hidden while it plays. Call from the game thread.
local function update_hiding()
    if hide.scan_until then
        if clock() < hide.scan_until then
            hide_unlock_widgets()
        else
            hide.scan_until = nil
        end
    end
    if hide.log_again and clock() >= hide.log_again then
        hide.log_again = nil
        log_visible_widgets(hide.log_again_tag or "later")
    end
    if not hide.widget then
        return
    end
    if not valid(hide.widget) then
        hide.widget, hide.visibility = nil, nil
    elseif clock() >= hide.until_time then
        end_hiding(true)
    else
        set_hidden(hide.widget)
        for _, extra in ipairs(hide.extra or {}) do
            if valid(extra) then
                set_hidden(extra)
            end
        end
    end
end

-- Basecamp board ------------------------------------------------------------------------------------

-- The board shows a DT_MetaRewards row's Description (an FText; MetaReward struct from the game's
-- reflection data) for each upgrade level.
local META_REWARDS_TABLE = "/Game/Data/DT_MetaRewards.DT_MetaRewards"
local original_descriptions = {} -- row -> the game's own text, read before the first change
local description_error_logged = false
local table_rows_logged = false

-- spec: row -> { text = ..., from_row = row whose original description goes under the text }.
-- Returns how many rows were changed, or nil and why not.
function A.set_upgrade_descriptions(spec)
    local table_object = StaticFindObject(META_REWARDS_TABLE)
    if not valid(table_object) then
        return nil, "DT_MetaRewards is not loaded"
    end
    local function original(row)
        if original_descriptions[row] == nil then
            local ok, text = pcall(function() return to_text(table_object:FindRow(row).Description) end)
            original_descriptions[row] = ok and text or false
            if not ok then
                log("Reading the description of " .. row .. " failed: " .. tostring(text))
            end
        end
        return original_descriptions[row] or nil
    end
    for row, entry in pairs(spec) do
        original(row)
        if entry.from_row then
            original(entry.from_row)
        end
    end
    if not table_rows_logged then
        table_rows_logged = true
        -- Which rows the table really has (the mod's list came from name maps); logged once.
        local ok, names = pcall(function() return table_object:GetRowNames() end)
        if ok and type(names) == "table" then
            local present, extra, missing = {}, {}, {}
            for _, name in ipairs(names) do
                present[to_text(name)] = true
            end
            for name in pairs(present) do
                if not spec[name] then
                    extra[#extra + 1] = name
                end
            end
            for name in pairs(spec) do
                if not present[name] then
                    missing[#missing + 1] = name
                end
            end
            table.sort(extra)
            table.sort(missing)
            log(("DT_MetaRewards has %d rows; not a purchase the mod knows: %s; missing from the table: %s")
                :format(#names, table.concat(extra, ", "), table.concat(missing, ", ")))
        end
    end
    local changed, first_error = 0, nil
    for row, entry in pairs(spec) do
        local text = entry.text
        local extra = entry.from_row and original(entry.from_row)
        if extra and extra ~= "" then
            text = text .. "\n" .. extra
        end
        local ok, err = pcall(function()
            local data = table_object:FindRow(row)
            if data == nil then
                error("no such row")
            end
            data.Description = FText(text)
        end)
        if ok then
            changed = changed + 1
        else
            first_error = first_error or (row .. ": " .. tostring(err))
        end
    end
    if first_error and not description_error_logged then
        description_error_logged = true
        log("Changing basecamp upgrade descriptions failed for " .. first_error)
    end
    if changed == 0 then
        return nil, first_error or "nothing to change"
    end
    return changed
end

local PLAYER_CLASSES_TABLE = "/Game/Data/DT_PlayerClasses.DT_PlayerClasses"
local class_error_logged = false

-- A data table by its path. Test 5: DT_Enemy was never found by StaticFindObject, so the loaded data
-- tables are searched by name, and as a last resort the table is loaded.
local function find_table(path)
    local found = StaticFindObject(path)
    if valid(found) then
        return found
    end
    local name = path:match("%.([%w_]+)$")
    local ok, tables = pcall(FindAllOf, "DataTable")
    if ok and type(tables) == "table" then
        for _, candidate in ipairs(tables) do
            local named, full = pcall(function() return candidate:GetFullName() end)
            if named and type(full) == "string" and full:match("[/.:]" .. name .. "$") and valid(candidate) then
                return candidate
            end
        end
    end
    if type(LoadAsset) == "function" then
        local loaded_ok, loaded = pcall(LoadAsset, path)
        if loaded_ok and valid(loaded) then
            log("Loaded " .. name)
            return loaded
        end
    end
    return nil
end

-- The "Unlocked by ..." text on locked classes. spec: DT_PlayerClasses row -> text.
-- Returns how many rows were changed, or nil and why not.
local class_texts = {} -- the game's own unlock text -> the mod's, for patch_class_texts
local class_originals = {} -- row -> the game's own unlock text

function A.set_class_descriptions(spec)
    local table_object = find_table(PLAYER_CLASSES_TABLE)
    if not table_object then
        return nil, "DT_PlayerClasses is not loaded"
    end
    local changed, first_error = 0, nil
    for row, text in pairs(spec) do
        local ok, err = pcall(function()
            local data = table_object:FindRow(row)
            if data == nil then
                error("no such row")
            end
            -- The row struct (PlayerClass) holds everything in one PlayerClassRow member (test 5).
            if class_originals[row] == nil then
                class_originals[row] = to_text(data.PlayerClass.UnlockDescription)
            end
            if class_originals[row] ~= "" and class_originals[row] ~= text then
                class_texts[class_originals[row]] = text
            end
            data.PlayerClass.UnlockDescription = FText(text)
        end)
        if ok then
            changed = changed + 1
        else
            first_error = first_error or (row .. ": " .. tostring(err))
        end
    end
    if first_error and not class_error_logged then
        class_error_logged = true
        log("Changing class unlock texts failed for " .. first_error)
    end
    if changed == 0 then
        return nil, first_error or "nothing to change"
    end
    return changed
end

-- Test 6: the class area kept the game's text although the table was changed (the widgets had read
-- it before). So text already on screen that is a class's own unlock text is replaced as well.
local class_text_seen = {}
function A.patch_class_texts()
    if not next(class_texts) then
        return 0
    end
    local changed = 0
    for _, kind in ipairs({ "TextBlock", "RichTextBlock" }) do
        local ok, all = pcall(FindAllOf, kind)
        if ok and type(all) == "table" then
            for _, block in ipairs(all) do
                local ok_text, text = pcall(function() return block:GetText():ToString() end)
                local new = ok_text and class_texts[text]
                if ok_text and not new and type(text) == "string" then
                    -- A progress count is added to some texts ("... 750 enemies (0/750)").
                    for original, replacement in pairs(class_texts) do
                        if #original >= 8 and text:sub(1, #original) == original then
                            new = replacement
                            break
                        end
                    end
                end
                if new and pcall(function() block:SetText(FText(new)) end) then
                    changed = changed + 1
                elseif ok_text and type(text) == "string" and text:lower():find("unlock") and not class_text_seen[text] then
                    -- Logged once each, to find the class area's text if it is not the table's.
                    class_text_seen[text] = true
                    log(("On-screen %s with unlock text: %q"):format(kind, text:sub(1, 120)))
                end
            end
        end
    end
    if changed > 0 then
        log("Replaced " .. changed .. " class unlock texts on screen")
    end
    return changed
end

-- Compendium cards come faster: enemies drop their card more often (the chance is a percentage per
-- kill), and each kill with a weapon counts for more towards its card.
-- Like DT_PlayerClasses, each row struct wraps its data in one member (Enemy, Weapon).
local CARD_TABLES = {
    { path = "/Game/Data/DT_Enemy.DT_Enemy", member = "Enemy", field = "CompendiumCardLootChance", cap = 100 },
    { path = "/Game/Data/DT_Weapons.DT_Weapons", member = "Weapon", field = "CompendiumProgressionMultiplier" },
}
local card_originals = {} -- table path -> row -> the game's own value

-- Returns how many rows were changed and, if a table could not be changed, why.
function A.set_card_multiplier(percent)
    local changed, problem = 0, nil
    for _, spec in ipairs(CARD_TABLES) do
        local table_object = find_table(spec.path)
        local ok, err = pcall(function()
            if not table_object then
                error("not loaded")
            end
            local originals = card_originals[spec.path] or {}
            card_originals[spec.path] = originals
            for _, name in ipairs(table_object:GetRowNames()) do
                local row = to_text(name)
                local found = table_object:FindRow(row)
                local data = found and found[spec.member]
                if data ~= nil then
                    local original = originals[row]
                    if original == nil then
                        original = data[spec.field]
                        originals[row] = original
                    end
                    if type(original) == "number" and original > 0 then
                        local value = math.max(1, math.floor(original * percent / 100 + 0.5))
                        data[spec.field] = spec.cap and math.min(spec.cap, value) or value
                        changed = changed + 1
                    end
                end
            end
        end)
        if not ok then
            problem = problem or (spec.path:match("([%w_]+)$") .. ": " .. tostring(err))
        end
    end
    return changed, problem
end

-- Each DT_Collectables key row lists its door in OtherRewardsToCheck, and the game spawns no key pickup
-- while the player has that door (tests 5 and 6; the lists were found in the extracted tables). Emptying
-- the list makes the pickup spawn with its door open. Returns how many rows were changed, or nil and why.
local COLLECTABLES_TABLE = "/Game/Data/DT_Collectables.DT_Collectables"
local collectable_error_logged = false
function A.clear_key_door_checks(rows)
    local table_object = find_table(COLLECTABLES_TABLE)
    if not table_object then
        return nil, "DT_Collectables is not loaded"
    end
    local changed, first_error = 0, nil
    for row in pairs(rows) do
        local ok, err = pcall(function()
            local found = table_object:FindRow(row)
            if found == nil then
                return -- not every name in the mod's list is a row (test 7: no RoadKey; the Road key is RuinsKey)
            end
            local data = found
            local ok_field, checks = pcall(function() return data.OtherRewardsToCheck end)
            if not ok_field or checks == nil then
                data = found.Collectable -- rows may wrap their data in one member, as the others do
                checks = data.OtherRewardsToCheck
            end
            if checks:GetArrayNum() > 0 then
                checks:Empty()
                changed = changed + 1
            end
        end)
        if not ok then
            first_error = first_error or (row .. ": " .. tostring(err))
        end
    end
    if first_error and not collectable_error_logged then
        collectable_error_logged = true
        log("Emptying the key door lists failed for " .. first_error)
    end
    if first_error and changed == 0 then
        return nil, first_error
    end
    return changed
end

-- The card notification the game shows when a compendium entry goes up (CurrentWeaponWatcher, bound
-- to the game instance's DelegateOnUpgradeCompendiumEntry). UNCONFIRMED that this is the card splash.
function A.show_card_splash(row, category)
    local shown = false
    local ok, watchers = pcall(FindAllOf, "CurrentWeaponWatcher")
    if ok and watchers then
        for _, watcher in ipairs(watchers) do
            if valid(watcher) and call("Card splash", watcher, "OnUpgradeCompendiumEntry", FName(row), category) then
                shown = true
            end
        end
        if shown then
            log("Card splash for " .. tostring(row) .. " (" .. #watchers .. " watchers)")
        end
    end
    if not shown then
        log("No card splash for " .. tostring(row))
    end
    return shown
end

function A.kill_player()
    return (call("OnServerApplyDamage", local_player(), "OnServerApplyDamage", 1000000.0, 0.0, nil, 0, 0.0, 0.0))
end

function A.current_level()
    local ok, name = call("GetCurrentLevelName", game_state(), "GetCurrentLevelName")
    return ok and to_text(name) or nil
end

-- True or false from the level generator; nil when the generator can't be found.
function A.is_first_level_of_run()
    local sources = {
        function() return game_state().LevelGeneratorRef end,
        function() return player_controller():GetLevelGeneratorRef() end,
        function() return local_player():GetLevelGeneratorRef() end,
    }
    for _, source in ipairs(sources) do
        local ok, generator = pcall(source)
        if ok and valid(generator) then
            local ok_call, first = pcall(function() return generator:IsFirstLevelOfRun() end)
            if ok_call and type(first) == "boolean" then
                return first
            end
        end
    end
    return nil
end

-- Hooks ---------------------------------------------------------------------------------------------

local pending_hooks = {}
local registered = {}

local function param(p)
    local kind = type(p)
    if (kind == "userdata" or kind == "table") and p.get then
        return p:get()
    end
    return p
end

-- handler runs before a native function (after a Blueprint one); post_handler, if given, after it.
local function add_hook(path, handler, post_handler)
    pending_hooks[#pending_hooks + 1] = { path = path, handler = handler, post_handler = post_handler }
end

-- Registers the hooks whose functions are loaded now. Called again until all are in place, since
-- Blueprint classes load after the mod starts.
function Game.register_pending_hooks()
    if #pending_hooks == 0 then
        return true
    end
    local still_pending = {}
    for _, hook in ipairs(pending_hooks) do
        local function wrap(handler)
            return function(...)
                local ok_handler, handler_err = pcall(handler, ...)
                if not ok_handler then
                    log("Hook " .. hook.path .. " failed: " .. tostring(handler_err))
                end
            end
        end
        local ok, err
        if hook.post_handler then
            ok, err = pcall(RegisterHook, hook.path, wrap(hook.handler), wrap(hook.post_handler))
        else
            ok, err = pcall(RegisterHook, hook.path, wrap(hook.handler))
        end
        if ok then
            registered[#registered + 1] = hook.path
            log("Hooked " .. hook.path)
        else
            still_pending[#still_pending + 1] = hook
            hook.error = err
        end
    end
    pending_hooks = still_pending
    return #pending_hooks == 0
end

function Game.report_pending_hooks()
    for _, hook in ipairs(pending_hooks) do
        log("Could not hook " .. hook.path .. ": " .. tostring(hook.error))
    end
end

-- Key pickups in the level (AInteractiveKey), logged a few seconds after each stage starts: where
-- each key lies, so a stand-in can be placed where the game no longer spawns one (a key whose door is
-- already open has no pickup, tests 5 and 6).
local key_scan_at, key_scans_left = nil, 0
local blocked_stories, story_block_until = {}, 0 -- data logs whose unlock was stopped, and until when
local key_seen = {}
local logic_ref = nil

-- One key pickup actor in the level: logged with its stage and position, and taken out if its check is
-- already done (the game spawns it again each run because the mod takes the key reward back).
local function handle_key_actor(key, why)
    if not valid(key) then
        return false
    end
    local id = tostring(address(key))
    local class = widget_class_name(key)
    local removed = false
    if logic_ref and logic_ref:key_pickup_unwanted(class) then
        pcall(function() key:SetActorHiddenInGame(true) end)
        pcall(function() key:SetActorEnableCollision(false) end)
        removed = (pcall(function() key:K2_DestroyActor() end))
    end
    if not key_seen[id] then
        key_seen[id] = true
        local ok_loc, location = pcall(function() return key:K2_GetActorLocation() end)
        log(("Key pickup %s in %s at %s (%s)%s"):format(class, tostring(A.current_level()),
            ok_loc and ("%.0f, %.0f, %.0f"):format(location.X, location.Y, location.Z) or "?", why,
            removed and ", removed: its check is done" or ""))
    end
    return true
end

-- One data log pickup actor (AInteractiveStory): logged once per log, and taken out if its check is
-- done and the log was not sent from Archipelago (the mod takes picked-up logs back, so the game would
-- spawn the pickup every run).
local story_pickups_logged = {}
function Game.handle_story_pickup(actor, name, why)
    if not name or name == "" or name == "None" then
        return
    end
    local removed = false
    if valid(actor) and logic_ref and logic_ref:story_pickup_unwanted(name) then
        pcall(function() actor:SetActorHiddenInGame(true) end)
        pcall(function() actor:SetActorEnableCollision(false) end)
        removed = (pcall(function() actor:K2_DestroyActor() end))
    end
    local key = name .. (removed and "!" or "")
    if not story_pickups_logged[key] then
        story_pickups_logged[key] = true
        log(("Data log pickup %s in %s (%s)%s"):format(name, tostring(A.current_level()), why,
            removed and ", removed: its check is done" or ""))
    end
end

-- The scan of data log pickups in the level, for when neither setter hook fires: the row name is read
-- from the actor (property name not confirmed, so a few are tried and the one that works is logged).
local STORY_ROW_PROPERTIES = { "StoryRowName", "RowName", "StoryRow", "StoryName", "Story" }
-- FindAllOf("InteractiveStory") found nothing in test 11 (as with "Interactive"): the Blueprint class is looked up.
local STORY_PICKUP_CLASSES = { "BP_Interactive_Story_C", "InteractiveStory" }
local story_property_logged = false
local story_properties_listed = false

-- The property names of an actor's class and its parents, logged once (the row name property is not confirmed).
local function list_story_properties(actor)
    if story_properties_listed then
        return
    end
    story_properties_listed = true
    local names = {}
    pcall(function()
        local class = actor:GetClass()
        for _ = 1, 4 do
            if not class or not valid(class) then
                break
            end
            class:ForEachProperty(function(property)
                names[#names + 1] = tostring(property:GetFName():ToString())
            end)
            class = class:GetSuperStruct()
        end
    end)
    log("Data log pickup properties: " .. table.concat(names, ", "))
end

local function scan_story_pickups()
    local found = 0
    for _, class in ipairs(STORY_PICKUP_CLASSES) do
        local ok, actors = pcall(FindAllOf, class)
        if ok and type(actors) == "table" then
            for _, actor in ipairs(actors) do
                if valid(actor) then
                    found = found + 1
                    list_story_properties(actor)
                    local name
                    for _, property in ipairs(STORY_ROW_PROPERTIES) do
                        local ok_read, value = pcall(function() return actor[property] end)
                        if ok_read and value ~= nil then
                            local ok_text, text = pcall(to_text, value)
                            if ok_text and text and text ~= "" and text ~= "None" then
                                name = text
                                if not story_property_logged then
                                    story_property_logged = true
                                    log("Data log pickup row read from the property " .. property)
                                end
                                break
                            end
                        end
                    end
                    if name then
                        Game.handle_story_pickup(actor, name, "scan")
                    elseif not story_property_logged then
                        story_property_logged = true
                        log("Data log pickup found, but its row name could not be read")
                    end
                end
            end
            if found > 0 then
                break
            end
        end
    end
end

-- The scan: the native class and every interactive actor, logging the class names that show up (so
-- the Buddy Bot, Shovel and Sword pickups can be told apart next).
local function log_key_pickups()
    local found = 0
    local kinds = {}
    for _, class in ipairs({ "InteractiveKey", "Interactive" }) do
        local ok, actors = pcall(FindAllOf, class)
        if ok and type(actors) == "table" then
            for _, actor in ipairs(actors) do
                if valid(actor) then
                    local name = widget_class_name(actor)
                    if class == "Interactive" then
                        kinds[name] = (kinds[name] or 0) + 1
                    end
                    if (class == "InteractiveKey" or name:find("Key")) and handle_key_actor(actor, "scan") then
                        found = found + 1
                    end
                end
            end
        end
    end
    local listed = {}
    for name, count in pairs(kinds) do
        listed[#listed + 1] = name .. " x" .. count
    end
    table.sort(listed)
    if key_scans_left == 2 then
        log("Interactive actors in " .. tostring(A.current_level()) .. ": " .. table.concat(listed, ", "))
    end
    if found == 0 and key_scans_left == 0 then
        log("No key pickup found in " .. tostring(A.current_level()))
    end
end

local restore_stale_delegates -- defined with the delegate code below

-- The widget of the mod's own splash a second after the call (the state right after the call is
-- misleading: the splash widget is collapsed until its animation starts).
local function look_at_splashes()
    for index = #splash_checks, 1, -1 do
        local check = splash_checks[index]
        if clock() >= check.at then
            table.remove(splash_checks, index)
            local function read(fn)
                local ok, result = pcall(fn)
                return ok and tostring(result) or ("(" .. tostring(result) .. ")")
            end
            log(("Splash widget %s %s s after %s %s: visibility %s, visible %s, in viewport %s, opacity %s"):format(
                read(function() return check.widget:GetClass():GetFName():ToString() end), check.after or 1,
                check.kind, tostring(check.value), read(function() return check.widget:GetVisibility() end),
                read(function() return check.widget:IsVisible() end), read(function() return check.widget:IsInViewport() end),
                read(function() return check.widget:GetRenderOpacity() end)))
            log_visible_widgets("splash " .. check.kind)
        end
    end
end

-- Shows and expires on-screen messages. Call from the game thread.
function Game.update_overlay()
    Overlay.update(clock(), game_instance())
    update_hiding()
    restore_stale_delegates()
    look_at_splashes()
    if key_scan_at and clock() >= key_scan_at then
        key_scans_left = key_scans_left - 1
        key_scan_at = key_scans_left > 0 and clock() + 12 or nil
        pcall(log_key_pickups)
        pcall(scan_story_pickups)
    end
end

-- The signal behind an unlock splash: the game's unlock calls broadcast a multicast delegate that the
-- splash widgets listen to (APlayerController.DelegateOnUnlockStory, Character_Player.DelegateOnUnlockClass,
-- DelegateUnlockArtefact, DelegateOnUnlockCrystal, DelegateOnUnlockPermanentReward). Giving the game a
-- missing row (test 12) or hiding the widgets (tests 3-11) still left the text and sound; clearing the
-- delegate's listeners just before the game's own unlock call removes the splash for good (test 13), but
-- it also removed the splashes the mod wants (the Recon class received from Archipelago), so the listeners
-- are put back after the unlock call. Test 14: `delegate:GetBindings()` lists them (entries with Object and
-- FunctionName; the story delegate had 3, the reward delegate 2), and putting back the two widgets the mod
-- guessed lost the others and was followed by a crash in the game's own reward splash. The bindings are
-- now read before the clear and every one of them is added again with `delegate:Add(Object, FName)`.
local DELEGATES = {
    story = { owner = "controller", property = "DelegateOnUnlockStory", handler = "OnUnlockedStory" },
    class = { owner = "player", property = "DelegateOnUnlockClass", handler = "OnUnlockedClass" },
    artefact = { owner = "player", property = "DelegateUnlockArtefact", handler = "OnUnlockedArtefact" },
    reward = { owner = "player", property = "DelegateOnUnlockPermanentReward", handler = "OnUnlockedPermanentReward" },
    crystal = { owner = "player", property = "DelegateOnUnlockCrystal", handler = "OnUnlockedCrystal" },
}
local delegate_logged = {}
local suppressed = {}        -- label -> { owner =, property =, bindings = } for the unlock call in progress
local delegate_stuck = {}    -- label -> true once a delegate could not be restored

local function log_once(key, text)
    if not delegate_logged[key] then
        delegate_logged[key] = true
        log(text)
    end
end

-- Which of the usual method names the delegate userdata has (logged once per delegate).
local function probe_delegate(delegate, label)
    if delegate_logged[label .. ":probe"] then
        return
    end
    delegate_logged[label .. ":probe"] = true
    local found = {}
    for _, name in ipairs({ "Add", "AddUnique", "Remove", "Clear", "Broadcast", "GetBindings", "GetInvocationList",
        "GetAllObjects", "IsBound", "Num", "Copy", "Contains" }) do
        local ok, value = pcall(function() return delegate[name] end)
        if ok and value ~= nil then
            found[#found + 1] = name
        end
    end
    log(("Delegate %s methods: %s"):format(label, #found > 0 and table.concat(found, ", ") or "(none found)"))
end

-- The delegate's listeners as { object =, name = } (function name as text). nil, why when unreadable.
local function read_bindings(delegate)
    local ok, result = pcall(function() return delegate:GetBindings() end)
    if not ok then
        return nil, tostring(result)
    end
    if type(result) ~= "table" then
        return nil, "GetBindings returned " .. type(result)
    end
    local bindings = {}
    for _, entry in ipairs(result) do
        local ok_entry, object, name = pcall(function()
            local fn = entry.FunctionName
            return entry.Object, (type(fn) == "string") and fn or fn:ToString()
        end)
        if not ok_entry or object == nil or not name then
            return nil, "unreadable binding: " .. tostring(object)
        end
        bindings[#bindings + 1] = { object = object, name = name }
    end
    return bindings
end

local function describe(bindings)
    local parts = {}
    for _, binding in ipairs(bindings) do
        parts[#parts + 1] = widget_class_name(binding.object) .. ":" .. binding.name
    end
    return table.concat(parts, ", ")
end

local function suppress_delegate(owner, property, label)
    if delegate_stuck[label] or not valid(owner) then
        return false
    end
    if suppressed[label] then
        -- Cleared already by a call that has not been undone yet; its listeners are the ones to give back.
        suppressed[label].at = clock()
        suppressed[label].ready_at = nil
        return true
    end
    local entry = { owner = owner, property = property, at = clock() }
    local ok, err = pcall(function()
        local delegate = owner[property]
        if delegate == nil then
            error("no such property")
        end
        probe_delegate(delegate, label)
        local bindings, why = read_bindings(delegate)
        if not bindings then
            error("can't read the listeners (" .. tostring(why) .. "), so they could not be put back")
        end
        log_once(label .. ":bindings", ("Delegate %s bindings: %d (%s)"):format(label, #bindings, describe(bindings)))
        entry.bindings = bindings
        delegate:Clear()
    end)
    if ok then
        suppressed[label] = entry
        log_once(label .. ":ok", "Cleared the listeners of the " .. label .. " delegate")
    else
        log_once(label .. ":err", "Could not clear the " .. label .. " delegate: " .. tostring(err))
    end
    return ok
end

-- The widget behind a splash: the object the game's own delegate calls (test 14: the widget the player
-- hands out is not the one on screen, so the mod's own splash call went to a hidden widget).
bound_widget = function(kind)
    local delegate = DELEGATES[kind]
    if not delegate or suppressed[kind] then
        return nil
    end
    local owner = delegate.owner == "controller" and player_controller() or local_player()
    if not valid(owner) then
        return nil
    end
    local ok, bindings = pcall(function() return (read_bindings(owner[delegate.property])) end)
    if not ok or not bindings then
        return nil
    end
    log_once(kind .. ":bindings", ("Delegate %s bindings: %d (%s)"):format(kind, #bindings, describe(bindings)))
    for _, binding in ipairs(bindings) do
        if binding.name == delegate.handler and valid(binding.object) then
            return binding.object
        end
    end
    return nil
end

broadcast_splash = function(kind, value)
    local delegate = DELEGATES[kind]
    if not delegate or suppressed[kind] or delegate_stuck[kind] then
        return false
    end
    local owner = delegate.owner == "controller" and player_controller() or local_player()
    if not valid(owner) then
        return false
    end
    local ok, err = pcall(function() owner[delegate.property]:Broadcast(FName(value)) end)
    if ok then
        log(("Broadcast the %s splash for %s"):format(kind, tostring(value)))
        local widget = bound_widget(kind)
        if widget and #splash_checks < 12 then
            splash_checks[#splash_checks + 1] = { at = clock() + 0.3, after = 0.3, widget = widget, kind = kind, value = value }
            splash_checks[#splash_checks + 1] = { at = clock() + 2.5, after = 2.5, widget = widget, kind = kind, value = value }
        end
    else
        log_once("broadcast:" .. kind, ("Could not broadcast the %s splash (%s); calling the widget instead"):format(kind,
            tostring(err)))
    end
    return ok
end

-- Puts the listeners back once the game's unlock call is done.
local function restore_delegate(label)
    local entry = suppressed[label]
    if not entry then
        return
    end
    suppressed[label] = nil
    local restored, failure = 0, nil
    for _, binding in ipairs(entry.bindings or {}) do
        if valid(binding.object) then
            local ok, err = pcall(function()
                entry.owner[entry.property]:Add(binding.object, FName(binding.name))
            end)
            if ok then
                restored = restored + 1
            else
                failure = err
            end
        end
    end
    local wanted = #(entry.bindings or {})
    local ok_now, now_bound = pcall(function() return (read_bindings(entry.owner[entry.property])) end)
    if not ok_now then
        now_bound = nil
    end
    if restored == wanted and now_bound and #now_bound == wanted then
        log_once(label .. ":restored", ("Put the %s listeners back (%d of %d): %s"):format(label, restored, wanted,
            describe(now_bound)))
    else
        log(("Put back %d of %d %s listeners (%s bound now)%s"):format(restored, wanted, label,
            now_bound and tostring(#now_bound) or "?", failure and (" (" .. tostring(failure) .. ")") or ""))
        if restored == 0 then
            delegate_stuck[label] = true
        end
    end
end

-- The listeners go back half a second after the game's call, not inside its post-hook: whether the
-- splash is started inside the hooked function or a little later is not known, and clearing the
-- delegate only helps while the broadcast is still to come. A call that never reports back is undone
-- after 3 s.
local RESTORE_DELAY = 0.5
local function restore_delegate_later(label)
    local entry = suppressed[label]
    if entry then
        entry.ready_at = clock() + RESTORE_DELAY
    end
end

restore_stale_delegates = function()
    for label, entry in pairs(suppressed) do
        if clock() >= (entry.ready_at or entry.at + 3) then
            restore_delegate(label)
        end
    end
end

-- Stopping the unlock of a data log also removed the pickup's sound (test 13: "completely silent"), so the
-- pickup's own interaction sound is played. EXPERIMENTAL: which property holds it is not confirmed.
local function story_pickup_actor(row)
    local any
    for _, class in ipairs(STORY_PICKUP_CLASSES) do
        local ok, actors = pcall(FindAllOf, class)
        if ok and type(actors) == "table" then
            for _, actor in ipairs(actors) do
                if valid(actor) then
                    any = any or actor
                    for _, property in ipairs(STORY_ROW_PROPERTIES) do
                        local ok_row, value = pcall(function() return to_text(actor[property]) end)
                        if ok_row and value == row then
                            return actor, true
                        end
                    end
                end
            end
        end
    end
    -- Test 14: the actor of Reporter_Canyon_01 was not found by its row; the pickups share one sound, so
    -- any pickup of the class will do.
    return any, false
end

local function play_sound(sound)
    local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if not valid(statics) then
        error("no GameplayStatics")
    end
    statics:PlaySound2D(player_controller(), sound, 1.0, 1.0, 0.0, nil, nil, true)
end

-- A sound property of an object as a loaded sound: the value itself, its Get() when it is a soft reference,
-- and as a last resort a blocking load. Test 15: InteractSound was a userdata that was not a valid object
-- (an asset that is not loaded), InteractSoundLoaded was null.
local function resolve_sound(owner, property)
    local ok_get, value = pcall(function() return owner[property] end)
    if not ok_get or value == nil then
        return nil, "unreadable (" .. tostring(value) .. ")"
    end
    if type(value) ~= "userdata" and type(value) ~= "table" then
        return nil, "is " .. type(value)
    end
    if valid(value) then
        return value
    end
    for _, method in ipairs({ "Get", "get" }) do
        local ok_call, loaded = pcall(function() return value[method](value) end)
        if ok_call and valid(loaded) then
            return loaded
        end
    end
    local ok_load, loaded = pcall(function()
        local library = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        return library:LoadAsset_Blocking(value)
    end)
    if ok_load and valid(loaded) then
        return loaded
    end
    local ok_text, text = pcall(function() return value:ToString() end)
    return nil, "not loaded" .. (ok_text and (": " .. tostring(text)) or "") .. (ok_load and "" or (" (load failed: " .. tostring(loaded) .. ")"))
end

-- The sounds to try: the pickup's own, then the unlock splash's (the sound that came with the splash in
-- tests 11 and 12, which is what the pickup should still play).
local function sound_sources(row)
    local sources = {}
    local actor, exact = story_pickup_actor(row)
    if not actor then
        log_once("sound:actor", "Pickup sound: no data log pickup actor found for " .. row)
    else
        if not exact then
            log_once("sound:other", "Pickup sound: the pickup actor of " .. row .. " was not found, using another one")
        end
        sources[#sources + 1] = { actor, "InteractSoundLoaded" }
        sources[#sources + 1] = { actor, "InteractSound" }
    end
    local widget = (bound_widget("story")) or (unlock_widget())
    if widget then
        sources[#sources + 1] = { widget, "UnlockedSoundLoaded" }
        sources[#sources + 1] = { widget, "UnlockedSound" }
    end
    return sources
end

local function play_pickup_sound(row)
    for _, source in ipairs(sound_sources(row)) do
        local owner, property = source[1], source[2]
        local sound, why = resolve_sound(owner, property)
        if sound then
            local ok, err = pcall(play_sound, sound)
            log_once("sound:" .. property .. (ok and ":ok" or ":err"), ok
                and ("Played the pickup sound from " .. property)
                or ("Could not play the pickup sound from " .. property .. ": " .. tostring(err)))
            if ok then
                return true
            end
        else
            log_once("sound:" .. property .. ":why", "Pickup sound: " .. property .. " " .. tostring(why))
        end
    end
    return false
end

-- Connects the game's events to the logic. now() returns seconds.
function Game.install(logic, now)
    clock = now
    logic_ref = logic
    local last_level, last_level_time = nil, -100

    -- A splash the mod doesn't want gets its delegate cleared for the game's call; one the mod does want
    -- (it is granting) makes sure the widgets are listening.
    local function splash_gate(label, kind, value, owner, property)
        if logic.granting then
            restore_delegate(label)
        elseif logic:on_splash(kind, value) == "hide" then
            suppress_delegate(owner(), property, label)
        end
    end

    add_hook(BP_GAME_INSTANCE .. ":UnlockPermanentReward", function(_, reward)
        local value = param(reward)
        logic:on_permanent_reward(value)
        splash_gate("reward", "reward", value, local_player, "DelegateOnUnlockPermanentReward")
    end, function() restore_delegate_later("reward") end)
    add_hook(BP_GAME_INSTANCE .. ":UnlockArtefact", function(_, row)
        local name = to_text(param(row))
        logic:on_artefact(name)
        splash_gate("artefact", "artefact", name, local_player, "DelegateUnlockArtefact")
    end, function() restore_delegate_later("artefact") end)
    add_hook(BP_GAME_INSTANCE .. ":UnlockPlayerClass", function(_, class)
        local name = to_text(param(class))
        logic:on_class(name)
        splash_gate("class", "class", name, local_player, "DelegateOnUnlockClass")
    end, function() restore_delegate_later("class") end)
    add_hook(BP_GAME_INSTANCE .. ":AddCrystalFound", function(_, level)
        local name = to_text(param(level))
        logic:on_crystal(name)
        splash_gate("crystal", "crystal", name, local_player, "DelegateOnUnlockCrystal")
    end, function() restore_delegate_later("crystal") end)
    add_hook(MODULE .. "AGameInstance:UnlockAchievement", function(_, id)
        logic:on_achievement(to_text(param(id)))
    end)
    add_hook(MODULE .. "AGameInstance:OnLootCompendiumCard", function(_, card, category)
        logic:on_card(to_text(param(card)), param(category))
    end)
    -- Logged a few times so a play session shows whether the faster weapon cards took effect.
    local completion_logs = 0
    add_hook(MODULE .. "AGameInstance:IncreaseCompendiumWeaponCompletion", function(_, weapon, multiplier)
        if completion_logs < 5 then
            completion_logs = completion_logs + 1
            log(("Weapon card progress: %s +%s"):format(to_text(param(weapon)), tostring(param(multiplier))))
        end
    end)
    -- A data log pickup's unlock is stopped at the source (test 11: hiding the splashes after the fact
    -- did not work): the row is replaced by one that doesn't exist, so nothing is unlocked and nothing
    -- is broadcast to the splash widgets. If the game unlocks the log anyway (AddEntryToCompendium with
    -- the real row), the logic falls back to taking it back at the basecamp.
    add_hook(MODULE .. "APlayerController:UnlockStory", function(_, row)
        local name = to_text(param(row))
        if logic:on_story(name) == "block" then
            local ok, err = pcall(function() row:set(FName("None")) end)
            if ok then
                blocked_stories[name] = clock()
                story_block_until = clock() + 20
                suppress_delegate(player_controller(), "DelegateOnUnlockStory", "story")
                log("Stopped the unlock of data log " .. name .. " (row set to None)")
                play_pickup_sound(name)
            else
                log("Could not stop the unlock of data log " .. name .. ": " .. tostring(err))
                logic:story_block_failed(name)
            end
        end
    end, function() restore_delegate_later("story") end)
    add_hook(MODULE .. "AGameInstance:AddEntryToCompendium", function(_, name)
        local ok, text = pcall(function() return to_text(param(name)) end)
        if ok and text and not logic.granting and story_block_until > clock()
            and (blocked_stories[text] or text == "None") then
            log("Compendium entry added while a log unlock was stopped: " .. text)
            if blocked_stories[text] then
                blocked_stories[text] = nil
                logic:story_block_failed(text)
            end
        end
    end)
    -- The capsule popup of a stopped unlock gets the missing row too.
    add_hook(MODULE .. "StoryCapsuleEntryWidget:OnUnlockedStory", function(_, row)
        if story_block_until > clock() and not logic.granting then
            pcall(function() row:set(FName("None")) end)
            log("Blocked the story capsule popup")
        end
    end)
    add_hook(MODULE .. "StoryCapsuleEntryWidget:DisplayStory", function(_, row)
        if story_block_until > clock() and not logic.granting then
            pcall(function() row:set(FName("None")) end)
            log("Blocked the story capsule display")
        end
    end)
    -- Stage start. The first test showed Character_Player:OnMulticastLevelGenerationFinished never
    -- fires, so several candidates found in the object dump are hooked; the first to fire for a level
    -- wins and the rest are ignored for it. UNCONFIRMED which of them fire.
    local function level_started()
        local level = A.current_level()
        if not level or level == "None" or (level == last_level and now() - last_level_time < 30) then
            return
        end
        last_level, last_level_time = level, now()
        key_scan_at, key_scans_left = now() + 3, 4
        key_seen = {}
        logic:on_level(level)
        -- Every run starts in the Canyon; that stands in when the level generator can't be asked.
        local first = A.is_first_level_of_run()
        if first == nil then
            first = level == "Canyon"
        end
        logic:on_stage_start(first == true)
    end
    for _, path in ipairs({
        "/Game/Blueprint/HUD/Player/HUD_Ingame.HUD_Ingame_C:DelegateOnLevelGenerationFinished_Event_0",
        BP_GAME_STATE .. ":OnBlueprintLevelGenerationEnd",
        MODULE .. "AGameState:OnStartLevel",
        MODULE .. "Character_Player:OnMulticastLevelGenerationFinished",
    }) do
        add_hook(path, level_started)
    end
    -- Unlock splashes: hidden for things the game unlocks on its own that the mod takes back (the
    -- splash comes when the item arrives from Archipelago instead).
    -- blockable: the splash takes a row name, so it is pointed at a row that doesn't exist ("None")
    -- before the game reads it, and shows nothing. Test 4: only hiding the widget left the splash
    -- on screen with a blank picture.
    local function splash_hook(fn, kind, value_of, blockable)
        local entry -- from the call's start to its end
        add_hook(MODULE .. "UnlockTextWidget:" .. fn, function(_, ...)
            local value = value_of(...)
            entry = nil
            if logic:on_splash(kind, value) == "hide" then
                entry = { layout = LAYOUT[kind], kind = kind, value = value, at = clock() }
                hide.pending[#hide.pending + 1] = entry
                if blockable then
                    local row = select(blockable, ...)
                    local ok, err = pcall(function() row:set(FName("None")) end)
                    log((ok and "Blocked the splash for " or "Could not block the splash for ") .. kind .. " "
                        .. tostring(value) .. (ok and "" or (": " .. tostring(err))))
                end
            end
        end, function(context)
            local widget = param(context)
            if entry and valid(widget) then
                start_hiding(widget, entry)
            elseif not entry then
                reset_splash_state() -- a splash that should be seen
            end
            entry = nil
        end)
    end
    splash_hook("OnUnlockedClass", "class", function(row) return to_text(param(row)) end, 1)
    splash_hook("OnUnlockedArtefact", "artefact", function(row) return to_text(param(row)) end, 1)
    splash_hook("OnUnlockedPermanentReward", "reward", function(reward) return param(reward) end)
    splash_hook("OnUnlockedCrystal", "crystal", function(level) return to_text(param(level)) end, 1)
    -- A data log picked up in a level: its pickup is a check, so the log's splash is not for the pickup.
    splash_hook("OnUnlockedStory", "story", function(row) return to_text(param(row)) end, 1)
    -- A key picked up in a level (DT_Collectables row; the player comes first).
    splash_hook("OnPickCollectable", "collectable", function(_, row) return to_text(param(row)) end, 2)
    add_hook(MODULE .. "UnlockTextWidget:DisplayNotify", function(context, title, _, _, _, layout)
        local ok, text = pcall(function() return to_text(param(title)) end)
        log("Unlock splash: " .. (ok and text or "?") .. " (layout " .. tostring(param(layout)) .. ")")
        -- Hidden before it is shown: test 7's Ranger splash flashed before the hiding took hold.
        if take_pending(param(layout), true) then
            set_hidden(param(context))
        end
    end, function(context, _, _, _, _, layout)
        local widget = param(context)
        local entry = take_pending(param(layout))
        if entry then
            start_hiding(widget, entry, true)
        else
            if hide.widget then
                end_hiding(false) -- a splash that should be seen
            end
            restore_kept()
        end
    end)

    -- End of a stage: the rank is looked up a moment later, once the game has recorded it.
    add_hook(MODULE .. "APlayerController:OnClientEndLevel", function(_, data)
        local level = A.current_level()
        local ok, boss_time = pcall(function() return param(data).BossDuration end)
        logic:on_level_end(level, ok and type(boss_time) == "number" and boss_time > 0, now())
    end)
    -- A data log pickup being set up: logged once per log, and removed if its check is done (the mod
    -- takes the log back, so the game would spawn it every run).
    local handle_story_pickup = Game.handle_story_pickup
    add_hook(MODULE .. "AInteractiveStory:OnBlueprintSetStoryRowName", function() end, function(context, row)
        local ok, name = pcall(function() return to_text(param(row)) end)
        handle_story_pickup(param(context), ok and name or nil, "event")
    end)
    -- The native setter; the Blueprint event above has never been seen firing.
    add_hook(MODULE .. "AInteractiveStory:SetStoryRowName", function() end, function(context, row)
        local ok, name = pcall(function() return to_text(param(row)) end)
        handle_story_pickup(param(context), ok and name or nil, "setter")
    end)
    -- A key pickup being set up: logged, and removed if its check is done.
    add_hook(MODULE .. "AInteractiveKey:SetupKey", function() end, function(context)
        handle_key_actor(param(context), "SetupKey")
    end)
    add_hook(MODULE .. "ABossTile:OnBossDeath", function()
        logic:on_boss_killed(A.current_level())
    end)
    -- A bought upgrade is a check; its effect only comes with the Archipelago item, so the game's own
    -- application of an upgrade the player hasn't received is turned into a no-op (row None).
    local blocked_logged = {}
    add_hook(MODULE .. "Character_Player:CreateMetaReward", function(_, row, just_bought)
        local name = to_text(param(row))
        logic:on_meta_reward(name, param(just_bought) == true)
        if not logic:allow_meta_reward(name) then
            local ok, err = pcall(function() row:set(FName("None")) end)
            if not blocked_logged[name] or not ok then
                blocked_logged[name] = true
                log((ok and "Blocked the effect of basecamp upgrade " or "Could not block the effect of basecamp upgrade ")
                    .. name .. (ok and "" or (": " .. tostring(err))))
            end
        end
    end)
    -- End of a run. OnClientEndGame never fired in the first test; the Blueprint end-game events
    -- carry bVictory directly. Several can fire for one ending, so one report per 10 seconds.
    local last_end_time = -100
    local function game_ended(victory)
        if now() - last_end_time < 10 then
            return
        end
        last_end_time = now()
        logic:on_end_game(victory == true)
    end
    add_hook(BP_INGAME_CONTROLLER .. ":OnBlueprintEndGame", function(_, victory)
        game_ended(param(victory))
    end)
    add_hook(MODULE .. "AGameMode:OnEndGame", function(_, victory)
        game_ended(param(victory))
    end)
    add_hook(MODULE .. "APlayerController:OnClientEndGame", function(_, data)
        local ok, victory = pcall(function() return param(data).bVictory end)
        if ok then
            game_ended(victory)
        else
            log("OnClientEndGame: could not read bVictory: " .. tostring(victory))
        end
    end)
    add_hook(MODULE .. "Character_Player:OnPlayerDeath", function(_, dead)
        local player = local_player()
        local who = param(dead)
        if player and valid(who) and who:GetAddress() ~= player:GetAddress() then
            return -- a co-op partner
        end
        logic:on_local_death(now())
    end)
end

return Game

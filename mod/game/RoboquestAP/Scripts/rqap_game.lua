-- The game side: UE4SS hooks that report unlocks to the logic, and the calls that grant items.
--
-- Function and class names come from the game's reflection data (/Script/RoboQuest). Hooks on
-- Blueprint events use the Blueprint class path. Every game call is wrapped in pcall so a wrong
-- guess shows up in the log instead of breaking the mod.

local Game = {}

local MODULE = "/Script/RoboQuest."
local BP_GAME_INSTANCE = "/Game/Blueprint/GameSystem/GameInstance/BP_AGameInstance.BP_AGameInstance_C"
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
local FannyPack = require("rqap_fannypack")
local clock = os.clock

local ok_helpers, UEHelpers = pcall(require, "UEHelpers")
if not ok_helpers then
    UEHelpers = nil
end

local function valid(object)
    return object ~= nil and object.IsValid ~= nil and object:IsValid()
end

-- Whether a widget is on screen: it, or the widget it is part of, was added to the screen, and it isn't
-- hidden. Test 30: IsInViewport is only true for the top widget (the HUD), so the card notification inside
-- the HUD read as off screen and received cards showed nothing; a part of a widget has the widget tree,
-- then the widget, as its outers. (Defined here, before its first use: test 30's basecamp data log popup
-- called it before the old definition further down and failed.)
local function in_view(widget, any_own_visibility)
    local current = widget
    for depth = 1, 12 do
        if current == nil or not valid(current) then
            return false
        end
        if depth > 1 or not any_own_visibility then
            local ok_shown, shown = pcall(function() return current:IsVisible() end)
            if ok_shown and shown == false then
                return false
            end
        end
        local ok, top = pcall(function() return current:IsInViewport() end)
        if ok and top == true then
            return true
        end
        local ok_outer, outer = pcall(function() return current:GetOuter() end)
        if not ok_outer then
            return false
        end
        current = outer
    end
    return false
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
A.in_view = in_view

function A.ready()
    return game_instance() ~= nil
end

-- In a run (not the basecamp or the menu): the player exists and the game state is the run's
-- (AGameState.bGameStateGenerator) or reports a level (the basecamp reports "None").
-- Asked many times in each tick, so kept for the rest of the tick (Game.begin_tick, Game.end_tick).
local tick_cache = nil

function A.in_run()
    if tick_cache and tick_cache.in_run ~= nil then
        return tick_cache.in_run
    end
    local result = A.in_run_now()
    if tick_cache then
        tick_cache.in_run = result
    end
    return result
end

function A.in_run_now()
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
local camp_hosts = {} -- basecamp popups (see camp_host): key -> widget the mod created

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

-- The run's key display (WGT_CollectableDisplayer) adds an entry when a key's reward is unlocked and
-- doesn't notice it being taken back. Test 30: RemoveCollectable takes its row by reference, which UE4SS's Lua
-- won't pass. Research (its Blueprint): it only finds the entry in WidgetRefs, removes it from the screen and
-- from the map. So the entry (WGT_Collectable_Entry_C, CollectableRowName) is removed from the screen here; it
-- stays in WidgetRefs, so AddCollectable doesn't add it again this run.
local function entry_row(entry)
    local ok, row = pcall(function() return entry.CollectableRowName:ToString() end)
    return ok and row or nil
end
function A.refresh_collectables(rows)
    local wanted = {}
    for _, row in ipairs(rows) do
        wanted[row] = true
    end
    local ok, entries = pcall(FindAllOf, "WGT_Collectable_Entry_C")
    if not ok or type(entries) ~= "table" then
        log("Key display: no entries found for " .. table.concat(rows, ", "))
        return false
    end
    local results = {}
    for _, entry in ipairs(entries) do
        local row = valid(entry) and entry_row(entry)
        if row and wanted[row] then
            local removed, err = pcall(function() entry:RemoveFromParent() end)
            results[#results + 1] = row .. (removed and " removed" or (" not removed: " .. tostring(err)))
        end
    end
    log("Key display: " .. (#results > 0 and table.concat(results, ", ")
        or ("no entry for " .. table.concat(rows, ", ") .. " among " .. #entries)))
    return #results > 0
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
-- With corrupted (the Corrupted Item Trap), rolls rarity 4 and keeps what that gives.
local no_item_logged = {}
function A.give_random_item(rarity, corrupted)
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
        if corrupted or not item_is_corrupted(gs, rolled) then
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

-- Whether the game is paused (a data log's popup, the menu): traps wait for it (test 25).
function A.is_paused()
    local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local w = world()
    if not valid(statics) or not w then
        return false
    end
    local ok, paused = pcall(function() return statics:IsGamePaused(w) end)
    return ok and paused == true
end

function A.give_corrupted_item()
    return A.give_random_item(4, true)
end

-- Traps (Dominic, 2026-11-30). EStatus (enums.json): Stun 7, Confused 14 (the game's "hack": a Bazaar
-- item reads "chance to hack you" and uses BP_SkillConfuse, which applies 14), Blind 16. BP_APlayer
-- overrides IDamageable:OnApplyStatus, so the player has the UFunction; BP_ShockDamageStun applies 7.
-- UNCONFIRMED that the mod's call shows the effects (Blind: the flash effect).
local status_check
local function have_status(player, status)
    local ok, has = pcall(function() return player:HaveStatus(status) end)
    return ok and tostring(has) or "unreadable"
end

function A.apply_status(status, duration)
    local player = local_player()
    if not player then
        return false
    end
    -- (Status, Duration, Instigator)
    local ok = call("OnApplyStatus", player, "OnApplyStatus", status, duration, player)
    if not ok then
        return false
    end
    log(("Trap status %d for %.1f s; HaveStatus right after: %s"):format(status, duration, have_status(player, status)))
    status_check = { player = player, status = status, at = clock() + 1 }
    return true
end

local function check_trap_status()
    if status_check and clock() >= status_check.at then
        local check = status_check
        status_check = nil
        if valid(check.player) then
            log(("Trap status %d; HaveStatus 1 s later: %s"):format(check.status, have_status(check.player, check.status)))
        end
    end
end

-- Calls fn on every element of an array the game returned or holds: a returned TArray reaches Lua as
-- a plain table (test 19, no ForEach), a property as a TArray with ForEach. Elements are unwrapped.
local function each_element(array, fn)
    local function visit(element)
        if (type(element) == "userdata" or type(element) == "table") and element.get then
            element = element:get()
        end
        fn(element)
    end
    if type(array) == "table" and array.ForEach == nil then
        for _, element in ipairs(array) do
            visit(element)
        end
    else
        array:ForEach(function(_, element) visit(element) end)
    end
end

-- The row names in a name array, nil when it can't be read.
local function read_names(array, what)
    local rows = {}
    local ok_read, err = pcall(each_element, array, function(element)
        local row = to_text(element)
        if row and row ~= "" and row ~= "None" then
            rows[#rows + 1] = row
        end
    end)
    if not ok_read then
        log("Could not read the " .. what .. ": " .. tostring(err))
        return nil
    end
    return rows
end

-- The compendium cards the player doesn't have yet (row names), nil when the game can't be asked.
-- Test 25: GetMissingEnemyCards listed 5 cards on a new profile (about 95 missing), so it seems to hold
-- only the enemies of the current level. The full list is every compendium row (GetEnemyRowNamesForCompendium,
-- GetWeaponRowNamesForCompendium) whose card the player doesn't have (AGameInstance:IsCompendiumEntryUpgraded,
-- UNCONFIRMED that "upgraded" means the card is owned; the counts are logged once to check). Falls back to
-- the game's short list if that can't be read.
local missing_counts_logged = {}
function A.missing_cards(category)
    local gs = game_state()
    local gi = game_instance()
    local all_fn = category == 0 and "GetWeaponRowNamesForCompendium" or "GetEnemyRowNamesForCompendium"
    local ok_all, all = call(all_fn, gs, all_fn)
    local rows = ok_all and all ~= nil and read_names(all, "compendium rows") or nil
    local missing
    if rows and #rows > 0 and valid(gi) then
        missing = {}
        for _, row in ipairs(rows) do
            local ok, owned = pcall(function() return gi:IsCompendiumEntryUpgraded(FName(row), category) end)
            if not ok then
                missing = nil
                if not missing_counts_logged.error then
                    missing_counts_logged.error = true
                    log("IsCompendiumEntryUpgraded failed: " .. tostring(owned))
                end
                break
            end
            if owned ~= true then
                missing[#missing + 1] = row
            end
        end
    end
    local short_fn = category == 0 and "GetMissingWeaponCards" or "GetMissingEnemyCards"
    local short
    if not missing or not missing_counts_logged[category] then
        local ok, list = call(short_fn, gs, short_fn)
        short = ok and list ~= nil and read_names(list, "missing cards") or nil
    end
    if not missing_counts_logged[category] and rows then
        missing_counts_logged[category] = true
        log(("Cards of category %d: %d in the compendium, %s without a card, the game's %s lists %s"):format(
            category, #rows, missing and tostring(#missing) or "?", short_fn, short and tostring(#short) or "?"))
    end
    return missing or short
end

-- The compendium cards the player has (a set of row names), nil when the game can't be asked.
-- Test 26: weapon cards are earned by kills with the weapon (AGameInstance:IncreaseCompendiumWeaponCompletion
-- and UpgradeCompendiumEntry, called inside the game's own code, so no hook sees them) and never go
-- through OnLootCompendiumCard, which only enemy card pickups use. The logic reads this set in its save
-- scan to find the weapon cards the player earned. The row list is read once (it doesn't change).
local compendium_rows = {}
function A.owned_cards(category)
    local gi = game_instance()
    if not valid(gi) then
        return nil
    end
    local rows = compendium_rows[category]
    if not rows then
        local all_fn = category == 0 and "GetWeaponRowNamesForCompendium" or "GetEnemyRowNamesForCompendium"
        local ok_all, all = call(all_fn, game_state(), all_fn)
        rows = ok_all and all ~= nil and read_names(all, "compendium rows") or nil
        if not rows or #rows == 0 then
            return nil
        end
        compendium_rows[category] = rows
    end
    local owned = {}
    for _, row in ipairs(rows) do
        local ok, has = pcall(function() return gi:IsCompendiumEntryUpgraded(FName(row), category) end)
        if not ok then
            return nil
        end
        if has == true then
            owned[row] = true
        end
    end
    return owned
end

local function card_owned(row, category)
    local gi = game_instance()
    if not valid(gi) then
        return nil
    end
    local ok, has = pcall(function() return gi:IsCompendiumEntryUpgraded(FName(row), category) end)
    if not ok then
        return nil
    end
    return has == true
end

-- Whether the player has a compendium card (nil when the game can't be asked).
A.card_owned = card_owned

-- Unlocks one compendium card the way a card pickup does, with the card's notification.
-- OnLootCompendiumCard broadcasts the card notification itself, as for a pickup. Test 26: it may only
-- work for enemy cards (weapon cards are never picked up), so for a weapon card that is still missing
-- afterwards, UpgradeCompendiumEntry (what the game calls when a weapon's kills earn its card) is called.
function A.grant_card(row, category)
    local ok = call("OnLootCompendiumCard", game_instance(), "OnLootCompendiumCard", FName(row), category)
    local owned = card_owned(row, category)
    if category == 0 and owned == false then
        call("AddEntryToCompendium", game_instance(), "AddEntryToCompendium", FName(row), 0)
        local ok_up, upgraded = call("UpgradeCompendiumEntry", game_instance(), "UpgradeCompendiumEntry", FName(row), 0)
        owned = card_owned(row, category)
        log(("Weapon card %s was still missing after OnLootCompendiumCard; UpgradeCompendiumEntry %s (%s), owned now: %s")
            :format(row, ok_up and "called" or "failed", tostring(upgraded), tostring(owned)))
        ok = ok or ok_up
    end
    if ok then
        log("Unlocked the card " .. row .. " (owned: " .. tostring(owned) .. ")")
    end
    return ok
end

function A.is_story_unlocked(row)
    local ok, result = call("IsStoryUnlocked", game_instance(), "IsStoryUnlocked", FName(row))
    return ok and result == true
end

function A.unlock_story(row)
    local ok = call("UnlockStory", player_controller(), "UnlockStory", FName(row))
    local host = ok and camp_hosts.unlock
    if host and valid(host) and in_view(host) then
        -- At the basecamp the game's own unlock text widget is off screen; the mod's copy shows it.
        local shown, err = pcall(function() host:OnUnlockedStory(FName(row)) end)
        log("Basecamp popups: data log " .. row .. (shown and " shown" or (" not shown: " .. tostring(err))))
    end
    return ok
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
local show_class_screen -- defined with the delegate code below
local splash_handler_calls -- defined with the splash control below
local camp_host -- defined with the basecamp popups below
local play_unlock_sound -- defined with the pickup sounds below
local place_camp_unlock -- defined with the basecamp popups below
local hide_earned_card, release_earned_card -- defined after the delegate control below
local splash_checks = {} -- { at =, widget =, kind =, value = }: the widget looked at again a second after the call

-- Shows the game's splash for something the mod just unlocked. False if there is no splash now. The
-- splash is handed to the game the way its own unlocks do it, so a busy widget queues it.
function A.show_unlock(kind, value)
    local calls = splash_handler_calls(kind)
    local function reached()
        return splash_handler_calls(kind) > calls
    end
    -- A class earned in a run calls the player's class unlock event (read from the game's code); the mod
    -- does the same for a class it unlocks. Whatever that event shows, the text splash is checked below.
    if kind == "class" then
        show_class_screen(value)
        if reached() then
            log("The class unlock event showed the splash for " .. tostring(value))
            return true
        end
    end
    -- A class or crystal splash is what the game does itself: its delegate is broadcast, so every listener
    -- is called the way a pickup does it.
    if (kind == "class" or kind == "crystal") and broadcast_splash(kind, value) then
        if reached() then
            return true
        end
        log("The " .. kind .. " broadcast did not reach a splash widget; calling it directly")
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
    -- Test 19: at the basecamp the player's text widget is not on screen (a class from a basecamp purchase
    -- showed nothing). The logic tries again later, in a run.
    local ok_view, on_screen = pcall(function() return widget:IsInViewport() end)
    if ok_view and on_screen == false then
        -- Test 32 (Dominic): what arrived before the first run only showed once it started. At the
        -- basecamp the mod's own copy of the unlock text widget shows it (as for Data Logs).
        local host = A.at_basecamp() and camp_host("unlock")
        if host then
            local shown, err = pcall(SPLASH[kind], host, value)
            log("Basecamp popups: " .. kind .. " " .. tostring(value)
                .. (shown and " shown" or (" not shown: " .. tostring(err))))
            if shown then
                return true
            end
        end
        log("No unlock splash for " .. kind .. " " .. tostring(value) .. " now: its widget is not on screen")
        return false
    end
    local ok, err = pcall(SPLASH[kind], widget, value)
    if not ok then
        log("Unlock splash for " .. kind .. " " .. tostring(value) .. " failed: " .. tostring(err))
    elseif splash_states_logged < 8 then
        splash_states_logged = splash_states_logged + 1
        splash_checks[#splash_checks + 1] = { at = clock() + 1.0, widget = widget, kind = kind, value = value,
            source = source }
    end
    return ok
end
-- Splash control. Read from the game's code (test 18 review): every unlock splash goes through the text
-- widget's DisplayNotify, which the handlers (OnUnlockedClass, OnUnlockedPermanentReward, ...) call
-- natively. The widget shows one splash at a time: a busy widget queues the next one in QueuedText, and
-- HideMe, which the end of its Popup / PopupBig animation calls, ends the splash and starts the next
-- queued one. Hiding the widget (tests 3-17) froze its animation, so hidden splashes came back seconds
-- later, and a widget left collapsed in the middle of a splash stayed busy for the stage: every later
-- splash only queued, which is why received classes never showed. The mod no longer touches visibility
-- or opacity. An unwanted splash is stopped before the game broadcasts it (its delegate is cleared, see
-- below); one that reaches the widget anyway is ended through the widget's own animation (StopAnimation,
-- which ends in HideMe), and one that waits in the queue is ended as soon as it starts. Its sound has
-- already played by then; only the broadcast can be stopped before the sound.
local POPUPS = { "Popup", "PopupBig", "PopupMutator" }
local SHOWING = 4 -- ESlateVisibility::SelfHitTestInvisible while a splash plays (Collapsed, 1, when idle)
local STUCK_SECONDS = 15 -- a splash animation lasts a few seconds
local splash = {
    widget = nil,       -- the text widget last seen in a splash call
    queue = {},         -- in step with QueuedText: true for a queued splash the mod doesn't want
    started_at = nil,   -- when the splash on screen started, nil when none is
    hide_calls = 0,     -- HideMe calls seen
    handler_calls = {}, -- kind -> handler calls seen (tells whether a broadcast reached the widget)
    end_next = nil,     -- what the splash that HideMe just started from the queue is, when it is unwanted
    waiting_since = nil,
    next_watch = 0,
    sounds_after = {}, -- queued crystal splashes: { left = splashes ahead of it, since, what }
}

-- Lua sees a new wrapper for each lookup of the same object, so objects are told apart by address.
local function address(widget)
    local ok, result = pcall(function() return widget:GetAddress() end)
    return ok and result or widget
end

local function widget_class_name(widget)
    local ok, name = pcall(function() return widget:GetClass():GetFName():ToString() end)
    return ok and name or "?"
end

-- Swaps the weapon in the player's hands whose class name contains match for a random other weapon of
-- the same level. Returns the new weapon's row, nil while the weapon isn't the one in the player's hands
-- (asked again later), false when the swap failed.
--
-- Test 21: OnEquipWeaponFromSpecificPool (used up to test 21) also copies the held weapon's first affix
-- onto the new one (read from the game's code), so the Dual Machine Gun that replaced Buddy Bot got his
-- affix: it never reloaded by itself and its right click jammed it. The swap now does what a weapon
-- pickup does: a pickup from the game's weapon pool, equipped with EquipWeapon in place of the held one.
-- The pool's level is the weapon's level (its stars), not its quality (test 29 research): back to 1. The
-- quality comes from the affixes, see tame_quality.
A.SWAP_WEAPON_LEVEL = 1
local weapon_refresh -- { player =, weapon =, other =, step =, at = }: see refresh_swapped_weapon

-- Dominic (tests 27, 29 and 30): the weapon that replaces Buddy Bot came out Fantastic, which is too strong;
-- it should be Epic. Test 30 research (game data): a weapon's quality is CurrentAffixBundle.Color
-- (EWeaponColor, Epic 3, Legendary 4 = Fantastic), the bundle picked from DA_CommonWeaponData's
-- AffixBundleByLevel by the weapon's AffixAmount: 6-9 is always Epic, 10-11 Fantastic. The pool pickup comes
-- with a Fantastic amount, so the amount is set to 6 and the affixes rolled again with a new bundle.
-- UNCONFIRMED that RerollRandomAffixes(false) picks the bundle from AffixAmount; the quality is logged.
A.SWAP_AFFIX_AMOUNT = 6
local EPIC = 3
local function weapon_quality(weapon)
    local amount, color = "?", nil
    pcall(function() amount = tostring(weapon.AffixAmount) end)
    pcall(function() color = tonumber(weapon.CurrentAffixBundle.Color) end)
    return color, amount
end
local function tame_quality(weapon, pickup)
    local before, amount_before = weapon_quality(weapon)
    local after, amount_after, how = before, amount_before, "kept"
    if before ~= EPIC then
        pcall(function() weapon.AffixAmount = A.SWAP_AFFIX_AMOUNT end)
        pcall(function() pickup.AffixAmount = A.SWAP_AFFIX_AMOUNT end)
        local ok, err = pcall(function() weapon:RerollRandomAffixes(false) end)
        how = ok and "rerolled" or ("reroll failed: " .. tostring(err))
        after, amount_after = weapon_quality(weapon)
    end
    log(("Swap weapon quality: color %s (affix amount %s) -> %s, color %s (affix amount %s); Epic is %d"):format(
        tostring(before), amount_before, how, tostring(after), amount_after, EPIC))
end
function A.swap_weapon(match, excluded, random)
    local player = local_player()
    if not valid(player) then
        return nil
    end
    local function matches(weapon)
        return valid(weapon) and widget_class_name(weapon):find(match, 1, true) ~= nil
    end
    local ok_current, weapon = pcall(function() return player.currentWeapon end)
    if not ok_current or not matches(weapon) then
        return nil -- not picked up yet, or put away for the other weapon: replacing the current one would be wrong
    end
    -- Dominic (test 27): the swapped weapon came at Buddy Bot's own quality, Fantastic, too strong; it
    -- is Epic now. UNCONFIRMED that a weapon's Level follows EWeaponColor (Common 1, Rare 2, Epic 3,
    -- Legendary 4); the held level is logged to check.
    local held_level = "?"
    pcall(function() held_level = tostring(weapon.Level) end)
    local level = A.SWAP_WEAPON_LEVEL
    log(("Swapping %s (level %s) for a level %d weapon"):format(match, held_level, level))
    local gs = game_state()
    local ok_rows, names = call("GetWeaponRowNamesForCompendium", gs, "GetWeaponRowNamesForCompendium")
    local rows = {}
    for _, row in ipairs((ok_rows and names ~= nil and read_names(names, "weapon rows")) or {}) do
        if not excluded[row] and not row:find(match, 1, true) then
            rows[#rows + 1] = row
        end
    end
    if #rows == 0 then
        log("Swapping " .. match .. ": no weapon rows to choose from")
        return false
    end
    table.sort(rows)
    local row = rows[random(#rows)]
    local how, equipped = "pickup", false
    local ok_pickup, pickup = call("GetSpecificWeaponPickupFromPool", gs, "GetSpecificWeaponPickupFromPool",
        FName(row), level)
    local new_weapon
    if ok_pickup and valid(pickup) then
        pcall(function() new_weapon = pickup.SpawnedWeapon end)
    end
    if valid(new_weapon) then
        pcall(function() new_weapon:SetWeaponLevel(level) end)
        tame_quality(new_weapon, pickup)
        -- bSwitchOn, bEraseCurrentWeapon: in the held weapon's place, as OnEquipWeaponFromSpecificPool does.
        equipped = call("EquipWeapon", player, "EquipWeapon", new_weapon, pickup, true, true) == true
    else
        how = "pool equip (no pickup: " .. (ok_pickup and tostring(pickup) or "call failed") .. ")"
        equipped = call("OnEquipWeaponFromSpecificPool", player, "OnEquipWeaponFromSpecificPool", FName(row), level)
            == true
    end
    local still_held = false
    pcall(each_element, player.weaponsList, function(element)
        if element == weapon or (valid(element) and address(element) == address(weapon)) then
            still_held = true
        end
    end)
    local ok_now, now_held = pcall(function() return player.currentWeapon end)
    local holding = ok_now and valid(now_held) and widget_class_name(now_held) or "nothing"
    local thrown = false
    if equipped and valid(weapon) and still_held then
        thrown = call("OnThrowWeapon", player, "OnThrowWeapon", weapon, true, false) == true
    end
    log(("Swapped %s for %s (level %d) by %s: equipped %s, now holding %s, old one still held %s, thrown %s"):format(
        match, row, level, how, tostring(equipped), holding, tostring(still_held), tostring(thrown)))
    if not equipped then
        return false
    end
    -- Test 22: the new weapon only worked properly after the player switched to the other weapon and
    -- back, so the mod does that switch.
    local new_held = ok_now and valid(now_held) and now_held or new_weapon
    local other
    pcall(each_element, player.weaponsList, function(element)
        if not other and valid(element) and address(element) ~= address(new_held) then
            other = element
        end
    end)
    weapon_refresh = { player = player, weapon = new_held, other = other, step = other and 1 or 2,
        at = clock() + 0.3 }
    return row
end

-- The switch away and back after a swap, a step at a time (each switch has an animation).
local function refresh_swapped_weapon()
    local refresh = weapon_refresh
    if not refresh or clock() < refresh.at then
        return
    end
    if not valid(refresh.player) or not valid(refresh.weapon) then
        weapon_refresh = nil
        return
    end
    local target = refresh.step == 1 and refresh.other or refresh.weapon
    local ok = valid(target) and call("OnServerSwitch", refresh.player, "OnServerSwitch", target)
    log(("Swapped weapon refresh: switched to %s (%s)"):format(widget_class_name(target),
        ok and "ok" or "failed"))
    if refresh.step == 1 and ok then
        refresh.step, refresh.at = 2, clock() + 1.0
    else
        weapon_refresh = nil
    end
end

local function queue_length(widget)
    local ok, length = pcall(function() return widget.QueuedText:GetArrayNum() end)
    return (ok and type(length) == "number") and length or nil
end

local function visibility_of(widget)
    local ok, visibility = pcall(function() return widget:GetVisibility() end)
    return ok and visibility or nil
end

-- The popup animations playing on the widget; nil when that can't be asked.
local function playing_popups(widget)
    local playing, known = {}, false
    for _, name in ipairs(POPUPS) do
        local ok, is_playing, animation = pcall(function()
            local animation = widget[name]
            if animation == nil or not valid(animation) then
                return false, nil
            end
            return widget:IsAnimationPlaying(animation) == true, animation
        end)
        if ok then
            known = known or animation ~= nil
            if is_playing then
                playing[#playing + 1] = animation
            end
        end
    end
    return known and playing or nil
end

-- Whether a splash plays on the widget: its animation, or (when that can't be asked) its visibility.
local function is_showing(widget)
    local playing = playing_popups(widget)
    if playing then
        return #playing > 0
    end
    return visibility_of(widget) == SHOWING
end

-- Keeps the record of the queue as long as the game's: what the game took off is taken off the front,
-- what was queued without the mod seeing it is a splash the mod has nothing against.
local function sync_queue(length)
    if not length then
        return
    end
    while #splash.queue > length do
        table.remove(splash.queue, 1)
    end
    while #splash.queue < length do
        splash.queue[#splash.queue + 1] = false
    end
end

-- Ends the splash on the widget the way the game does: its animation is stopped, which calls HideMe
-- (the next queued splash starts, or the widget folds away). HideMe is called directly if stopping the
-- animation did not.
local function end_splash(widget, what)
    local calls = splash.hide_calls
    local stopped = 0
    for _, animation in ipairs(playing_popups(widget) or {}) do
        if splash.hide_calls ~= calls then
            break -- HideMe ran and may have started the next splash; that one stays
        end
        if pcall(function() widget:StopAnimation(animation) end) then
            stopped = stopped + 1
        end
    end
    local how = stopped > 0 and "animation stopped" or "no animation playing"
    if splash.hide_calls == calls then
        local ok, err = pcall(function() widget:HideMe() end)
        how = how .. (ok and ", HideMe called" or (", HideMe failed: " .. tostring(err)))
    end
    log(("Ended the splash for %s (%s; %s waiting)"):format(what, how, tostring(queue_length(widget))))
end

-- After a splash handler ran (call: what the widget looked like before it). Tells whether the splash
-- was shown, queued or skipped by the game, and ends an unwanted one.
local function after_splash_call(widget, call)
    splash.widget = widget
    local what = call.kind .. " " .. tostring(call.value)
    local queued = queue_length(widget)
    if call.queued and queued and queued > call.queued then
        sync_queue(call.queued)
        sync_queue(queued)
        splash.queue[#splash.queue] = call.unwanted
        log(("Splash for %s queued (%d waiting)%s"):format(what, queued,
            call.unwanted and ", it is ended as soon as it starts" or ""))
        if call.kind == "crystal" and not call.unwanted then
            -- It starts once the splashes ahead of it have left the queue (watch_splash).
            local started = math.max(0, (splash.sound_queue or call.queued) - call.queued)
            for _, sound in ipairs(splash.sounds_after) do
                sound.left = sound.left - started -- splashes that started since the last tick
            end
            splash.sounds_after[#splash.sounds_after + 1] = { left = queued, since = clock(), what = what }
            splash.sound_queue = queued
        end
        return
    end
    sync_queue(queued)
    local showing = is_showing(widget)
    if not showing or call.showing then
        -- Skipped by the game (e.g. a row it doesn't know, or a gadget replayed from the save), or the
        -- splash on screen is an earlier one. Logged the first times only.
        splash.skipped_logs = (splash.skipped_logs or 0) + 1
        if splash.skipped_logs <= 20 then
            log(("Splash for %s: nothing new shown (%s waiting, visibility %s)"):format(what, tostring(queued),
                tostring(visibility_of(widget))))
        end
        return
    end
    splash.started_at = clock()
    if call.unwanted then
        end_splash(widget, what)
    else
        log("Splash for " .. what .. " shown")
        if call.kind == "crystal" then
            play_unlock_sound(what)
        end
    end
end

-- HideMe ended a splash. A queued one started if the queue got shorter.
local function after_hide_me(widget, queued_before)
    splash.widget = widget
    splash.hide_calls = splash.hide_calls + 1
    local queued = queue_length(widget)
    if queued_before and queued and queued < queued_before then
        sync_queue(queued_before)
        local unwanted = table.remove(splash.queue, 1)
        sync_queue(queued)
        splash.started_at = clock()
        if unwanted then
            splash.end_next = "a splash that waited in the queue"
        end
    else
        sync_queue(queued)
        splash.started_at = nil
    end
end

-- Once a tick: ends a queued unwanted splash that just started (not inside HideMe, which the animation
-- calls), and frees a widget that is stuck: a splash that plays far too long, or splashes waiting with
-- nothing playing (nothing would ever call HideMe).
local function watch_splash()
    local widget = splash.widget
    if widget and not valid(widget) then
        splash.widget, widget = nil, nil
        splash.queue, splash.started_at, splash.end_next, splash.waiting_since = {}, nil, nil, nil
    end
    if not widget then
        return
    end
    if #splash.sounds_after > 0 then
        local queued = queue_length(widget) or 0
        local started = math.max(0, (splash.sound_queue or queued) - queued)
        splash.sound_queue = queued
        local kept = {}
        for _, sound in ipairs(splash.sounds_after) do
            sound.left = sound.left - started
            if sound.left <= 0 then
                play_unlock_sound(sound.what)
            elseif clock() - sound.since <= 60 then
                kept[#kept + 1] = sound
            end
        end
        splash.sounds_after = kept
    end
    if splash.end_next then
        local what = splash.end_next
        splash.end_next = nil
        end_splash(widget, what)
    end
    if clock() < splash.next_watch then
        return
    end
    splash.next_watch = clock() + 1
    local showing = is_showing(widget)
    local queued = queue_length(widget) or 0
    if showing then
        splash.waiting_since = nil
        splash.started_at = splash.started_at or clock()
        if clock() - splash.started_at > STUCK_SECONDS then
            splash.started_at = clock()
            end_splash(widget, "a splash that played for over " .. STUCK_SECONDS .. " s")
        end
    elseif queued > 0 then
        splash.waiting_since = splash.waiting_since or clock()
        if clock() - splash.waiting_since > 2 then
            splash.waiting_since = nil
            local ok, err = pcall(function() widget:HideMe() end)
            log(("Splash widget had %d waiting with nothing playing; %s"):format(queued,
                ok and "called HideMe" or ("HideMe failed: " .. tostring(err))))
        end
    else
        splash.waiting_since = nil
        splash.started_at = nil
    end
end

-- Test 8: the Ranger spot still showed "class unlocked" text and sound with the picture blanked. Lists
-- the visible widgets so the next log shows which one that is.
splash_handler_calls = function(kind)
    return splash.handler_calls[kind] or 0
end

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
-- Test 32: CompendiumProgressionMultiplier is 1 for every weapon and changing it did nothing, so weapon
-- cards are sped up in IncreaseCompendiumWeaponCompletion's call instead (see Game.install).
local CARD_TABLES = {
    { path = "/Game/Data/DT_Enemy.DT_Enemy", member = "Enemy", field = "CompendiumCardLootChance", cap = 100,
      state_property = "DT_Enemy" },
}

-- Every loaded copy of a table, the game state's own first (AGameState.DT_Enemy). Tests 34-35: three of four
-- first stages of a run dropped no enemy card although the table the mod found read back 100. The table is
-- likely loaded again with each map, and StaticFindObject may still hand out the old copy for a while.
local function table_copies(spec)
    local copies, seen = {}, {}
    local function add(candidate)
        if candidate and valid(candidate) then
            local key = tostring(address(candidate))
            if not seen[key] then
                seen[key] = true
                copies[#copies + 1] = candidate
            end
        end
    end
    if spec.state_property then
        local gs = game_state()
        local ok, own = pcall(function() return gs and gs[spec.state_property] end)
        if ok then
            add(own)
        end
    end
    add(find_table(spec.path))
    local name = spec.path:match("%.([%w_]+)$")
    local ok, tables = pcall(FindAllOf, "DataTable")
    if ok and type(tables) == "table" then
        for _, candidate in ipairs(tables) do
            local named, full = pcall(function() return candidate:GetFullName() end)
            if named and type(full) == "string" and full:match("[/.:]" .. name .. "$") then
                add(candidate)
            end
        end
    end
    return copies
end

-- Which copy of the enemy table the game state uses now (its address), nil when it can't be read. The logic
-- writes the chances again as soon as this changes (a new map), not a second or two later.
function A.card_table_key()
    local gs = game_state()
    local ok, own = pcall(function() return gs and gs.DT_Enemy end)
    if ok and own and valid(own) then
        return tostring(address(own))
    end
    return nil
end
local card_originals = {} -- table path -> row -> the game's own value
-- One changed row, read back by card_rates_intact. Test 35: it was declared below set_card_multiplier, so
-- the write went to a global and the check never ran ("Enemy card chances were back" never logged).
local card_sample -- { path =, member =, field =, row =, value = }

-- Returns how many rows were changed, if a table could not be changed why, and one row read back (test 32:
-- Dominic saw no change at 2000%; the log only counted the writes).
function A.set_card_multiplier(percent)
    local changed, problem, sample = 0, nil, nil
    for _, spec in ipairs(CARD_TABLES) do
      local copies = table_copies(spec)
      if #copies == 0 then
          problem = problem or (spec.path:match("([%w_]+)$") .. ": not loaded")
      end
      for copy_index, table_object in ipairs(copies) do
        local ok, err = pcall(function()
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
                        value = spec.cap and math.min(spec.cap, value) or value
                        data[spec.field] = value
                        if copy_index == 1 then
                            changed = changed + 1
                        end
                        if not card_sample or card_sample.path == spec.path and card_sample.row == row then
                            card_sample = { path = spec.path, member = spec.member, field = spec.field, row = row,
                                value = value }
                        end
                        if not sample and copy_index == 1 then
                            -- Read again from the table: if FindRow handed out a copy, the write is lost.
                            local again = table_object:FindRow(row)
                            local now = again and again[spec.member] and again[spec.member][spec.field]
                            if now ~= value and table_object.AddRow then
                                local added = pcall(function() table_object:AddRow(row, found) end)
                                again = table_object:FindRow(row)
                                now = again and again[spec.member] and again[spec.member][spec.field]
                                sample = ("%s %s: %s -> %s, reads back %s after AddRow (%s)"):format(row, spec.field,
                                    tostring(original), tostring(value), tostring(now), added and "ok" or "failed")
                            else
                                sample = ("%s %s: %s -> %s, reads back %s"):format(row, spec.field,
                                    tostring(original), tostring(value), tostring(now))
                            end
                        end
                    end
                end
            end
        end)
        if not ok then
            problem = problem or (spec.path:match("([%w_]+)$") .. ": " .. tostring(err))
        end
      end
      if #copies > 1 and sample then
          sample = sample .. (", %d copies of the table"):format(#copies)
      end
    end
    return changed, problem, sample
end

-- Whether the drop chances the mod wrote are still in the table (test 34: no enemy card dropped in the first
-- stage of a run, so the game may load the table again with a map). One changed row is read; nil when the
-- table or row can't be read now.
function A.card_rates_intact()
    if not card_sample then
        return nil
    end
    local spec = CARD_TABLES[1]
    local table_object = table_copies(spec)[1]
    if not table_object then
        return nil
    end
    local ok, now = pcall(function()
        local found = table_object:FindRow(card_sample.row)
        return found and found[card_sample.member] and found[card_sample.member][card_sample.field]
    end)
    if not ok or now == nil then
        return nil
    end
    return now == card_sample.value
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

-- DeathLink. Test 38 (the first multiworld): a received death did nothing. The mod called
-- ACharacter:OnServerApplyDamage, and read from the game's code that call only passes the damage on to
-- OnMulticastApplyDamage, which skips the locally controlled player: that player takes its own damage in
-- IDamageable::OnApplyDamage, an interface function a UE4SS call can't reach safely unless the player's
-- blueprint overrides it. When a hit empties the health, the game empties the Health stat (EStat 0) and
-- calls ACharacter:OnMulticastDeath, which triggers the death with the last hit's damage info (or, a moment
-- later, a default one naming the player). The mod does the same and looks again 2 s later; if the player
-- still lives, it tries the blueprint's OnApplyDamage when there is one.
local STAT_HEALTH = 0
local DEATH_CHECK_SECONDS = 2
local death_check = nil

-- The player's stat component (an AStatManager, which holds the health).
local function stat_manager(player)
    local class = StaticFindObject("/Script/RoboQuest.AStatManager")
    if valid(class) then
        local ok, component = pcall(function() return player:GetComponentByClass(class) end)
        if ok and valid(component) then
            return component
        end
    end
    local ok, all = pcall(FindAllOf, "AStatManager")
    local found = nil
    if ok and all then
        each_element(all, function(component)
            if not found and valid(component) then
                local ok_owner, owner = pcall(function() return component:GetOwner() end)
                if ok_owner and valid(owner) and owner:GetAddress() == player:GetAddress() then
                    found = component
                end
            end
        end)
    end
    return found
end

-- "health 0.0, dead true", and whether the player is dead.
local function death_state(player, stats)
    local health = "unreadable"
    if stats then
        local ok, value = pcall(function() return stats:GetStatCurrentValue(STAT_HEALTH) end)
        if ok and value ~= nil then
            health = tostring(value)
        end
    end
    local ok, dead = pcall(function() return player.bIsDead end)
    return ("health %s, dead %s"):format(health, ok and tostring(dead) or "unreadable"), ok and dead == true
end

-- The OnApplyDamage of the player's blueprint classes (the player's class and its blueprint parents), if one
-- overrides the interface's; nil when none does. Native classes are not asked: there the function is the
-- interface's own, which can't be called on the player.
local function blueprint_damage_function(player)
    local ok, class = pcall(function() return player:GetClass() end)
    for _ = 1, 6 do
        if not ok or not valid(class) then
            return nil
        end
        local ok_name, full = pcall(function() return class:GetFullName() end)
        local path = ok_name and type(full) == "string" and full:match("^%S+%s+(.+)$") or nil
        if not path or path:find("^/Script/") then
            return nil
        end
        local fn = StaticFindObject(path .. ":OnApplyDamage")
        if valid(fn) then
            return fn
        end
        ok, class = pcall(function() return class:GetSuperStruct() end)
    end
    return nil
end

function A.kill_player()
    local player = local_player()
    if not player then
        log("DeathLink: no player to destroy")
        return false
    end
    local stats = stat_manager(player)
    local before, dead = death_state(player, stats)
    if dead then
        log("DeathLink: the player is down already (" .. before .. ")")
        return true
    end
    if stats then
        call("MinimiseStat", stats, "MinimiseStat", STAT_HEALTH)
    else
        log("DeathLink: the player's stat component wasn't found; the health stays as it is")
    end
    local ok = call("OnMulticastDeath", player, "OnMulticastDeath")
    log(("DeathLink: OnMulticastDeath called; before %s, after %s"):format(before, (death_state(player, stats))))
    death_check = { player = player, stats = stats, at = clock() + DEATH_CHECK_SECONDS }
    return ok
end

local function check_death()
    if not death_check or clock() < death_check.at then
        return
    end
    local check = death_check
    death_check = nil
    if not valid(check.player) then
        return
    end
    local state, dead = death_state(check.player, check.stats)
    if dead then
        log("DeathLink: the player is down (" .. state .. ")")
        return
    end
    if check.fallback_tried then
        log("DeathLink: the player still lives after both ways (" .. state .. ")")
        return
    end
    if blueprint_damage_function(check.player) then
        local player = check.player
        local ok = call("OnApplyDamage", player, "OnApplyDamage", 1000000.0, 0.0, player, 0, 0.0, 0.0)
        log(("DeathLink: still alive (%s); the blueprint's OnApplyDamage was called (%s)"):format(state, tostring(ok)))
        death_check = { player = player, stats = check.stats, at = clock() + DEATH_CHECK_SECONDS, fallback_tried = true }
    else
        log("DeathLink: the player still lives (" .. state .. "); the player blueprint has no OnApplyDamage to try")
    end
end

function A.current_level()
    if tick_cache and tick_cache.level_known then
        return tick_cache.level
    end
    local ok, name = call("GetCurrentLevelName", game_state(), "GetCurrentLevelName")
    local level = ok and to_text(name) or nil
    if tick_cache then
        tick_cache.level_known, tick_cache.level = true, level
    end
    return level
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
local hook_time = {} -- hooked function -> { calls =, ms = } since the last Game.hook_report

-- "N calls, X ms; most: name (calls, ms), ..." for the hooks since the last report, then starts over.
function Game.hook_report()
    local list, calls, ms = {}, 0, 0
    for name, stat in pairs(hook_time) do
        list[#list + 1] = { name, stat.calls, stat.ms }
        calls, ms = calls + stat.calls, ms + stat.ms
    end
    hook_time = {}
    table.sort(list, function(a, b) return a[3] > b[3] end)
    local top = {}
    for i = 1, math.min(3, #list) do
        top[i] = ("%s (%d, %.1f ms)"):format(list[i][1], list[i][2], list[i][3])
    end
    return ("%d hook calls, %.1f ms%s"):format(calls, ms, #top > 0 and ("; most: " .. table.concat(top, ", ")) or "")
end

-- The rest of a tick may reuse what it asked the game (whether a run is going, the level).
function Game.begin_tick()
    tick_cache = {}
end

function Game.end_tick()
    tick_cache = nil
end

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
        local short = hook.path:match("[^.]+$") or hook.path
        local function wrap(handler)
            return function(...)
                local started = os.clock()
                local ok_handler, handler_err = pcall(handler, ...)
                if not ok_handler then
                    log("Hook " .. hook.path .. " failed: " .. tostring(handler_err))
                end
                local stat = hook_time[short]
                if not stat then
                    stat = { calls = 0, ms = 0 }
                    hook_time[short] = stat
                end
                stat.calls = stat.calls + 1
                stat.ms = stat.ms + (os.clock() - started) * 1000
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

-- Takes a pickup out of play without destroying it: hidden, no collision, and moved far above the
-- level. Destroying it crashed the game in test 19: the stage's tile keeps the actors it spawned at its
-- loot spots in a list and calls each one when the player enters a safe zone, and a destroyed pickup
-- left a dangling entry there. Called again on every scan, so it is safe to repeat.
local PUT_AWAY_HEIGHT = 100000
local put_away_done = {}
local map_markers_removed = {}
local map_marker_logged = {}
local function log_marker_once(key, text)
    if not map_marker_logged[key] then
        map_marker_logged[key] = true
        log(text)
    end
end
-- The pickup's map marker (a BP_AMapLocator): moved straight up, the pickup kept its spot on the map, so a
-- checked data log still showed with the Metal Detector (test 24). UnregisterFromController(true) takes it
-- off the map. Test 29: AInteractive:GetMapLocator returns nothing on data logs, whose marker is the Blueprint
-- component variable BP_AMapLocator; the pickup registers it while the detector is equipped and its log is
-- locked, so it is unregistered again on every scan.
local function map_locator(actor)
    local ok, locator = pcall(function() return actor:GetMapLocator() end)
    if ok and valid(locator) then
        return locator
    end
    ok, locator = pcall(function() return actor.BP_AMapLocator end)
    if ok and valid(locator) then
        return locator
    end
    return nil
end

local function remove_map_marker(actor, id)
    local locator = map_locator(actor)
    if not locator then
        log_marker_once("map_marker_none", "No map marker on " .. widget_class_name(actor))
        return
    end
    local done, err = pcall(function() locator:UnregisterFromController(true) end)
    pcall(function() locator:SetHiddenInGame(true, true) end)
    pcall(function() locator:SetVisibility(false, true) end)
    if not map_markers_removed[id] then
        map_markers_removed[id] = true
        log_marker_once("map_marker_" .. (done and "ok" or "failed"),
            "Map marker of " .. widget_class_name(actor) .. (done and " removed" or (" not removed: " .. tostring(err))))
    end
end

-- A pickup that hid itself because its log is unlocked, shown and made usable again (test 29). UNCONFIRMED
-- how the pickup hides itself (hidden, collision off or deactivated), so all three are undone; what it
-- looked like before is logged once per log.
local brought_back_logged = {}
function Game.bring_back(actor, name)
    local before = {}
    for _, prop in ipairs({ "bHidden", "bActorEnableCollision", "bIsActivated", "bActivated" }) do
        local ok, value = pcall(function() return actor[prop] end)
        if ok and value ~= nil then
            before[#before + 1] = prop .. "=" .. tostring(value)
        end
    end
    pcall(function() actor:SetActorHiddenInGame(false) end)
    pcall(function() actor:SetActorEnableCollision(true) end)
    local activated = pcall(function() actor:ActivateInteractive() end)
    if not brought_back_logged[name] then
        brought_back_logged[name] = true
        log(("Data log pickup %s kept in play although its log is unlocked (it came from Archipelago): before %s; activated %s")
            :format(name, table.concat(before, ", "), tostring(activated)))
    end
end

function Game.put_away(actor)
    if not valid(actor) then
        return false
    end
    local hidden = pcall(function() actor:SetActorHiddenInGame(true) end)
    pcall(function() actor:SetActorEnableCollision(false) end)
    local id = tostring(address(actor))
    remove_map_marker(actor, id)
    if not put_away_done[id] then
        local ok_loc, location = pcall(function() return actor:K2_GetActorLocation() end)
        if ok_loc and location then
            local moved = pcall(function()
                actor:K2_SetActorLocation({ X = location.X, Y = location.Y, Z = location.Z + PUT_AWAY_HEIGHT },
                    false, {}, true)
            end)
            if moved then
                put_away_done[id] = true
            end
        end
    end
    return hidden
end

-- Looks at the level's pickups again soon (after the mod changed what should be there).
function A.rescan_pickups()
    if not key_scan_at or key_scans_left < 1 then
        key_scans_left = 1
    end
    key_scan_at = clock() + 2
end

function Game.forget_put_away()
    put_away_done = {}
    map_markers_removed = {}
end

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
        removed = Game.put_away(key)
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
        removed = Game.put_away(actor)
    elseif valid(actor) and logic_ref and logic_ref.story_pickup_wanted_back
        and logic_ref:story_pickup_wanted_back(name) then
        Game.bring_back(actor, name)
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
                    elseif class == "Interactive" and logic_ref and logic_ref:item_pickup_unwanted(name) then
                        local id = tostring(address(actor))
                        if Game.put_away(actor) and not key_seen[id] then
                            key_seen[id] = true
                            log(("Item pickup %s in %s put away: its check is done"):format(name,
                                tostring(A.current_level())))
                        end
                    end
                end
            end
        end
    end
    -- Test 35: FindAllOf("Interactive") found nothing (exact classes only), so Buddy Bot and the class spots
    -- came back after their checks. Each class the logic watches is looked up by name.
    local watched = logic_ref and logic_ref.watched_pickup_classes and logic_ref:watched_pickup_classes() or {}
    for _, class in ipairs(watched) do
        local ok, actors = pcall(FindAllOf, class)
        if ok and type(actors) == "table" then
            for _, actor in ipairs(actors) do
                if valid(actor) then
                    kinds[class] = (kinds[class] or 0) + 1
                    if logic_ref:item_pickup_unwanted(class) then
                        local id = tostring(address(actor))
                        if Game.put_away(actor) and not key_seen[id] then
                            key_seen[id] = true
                            log(("Item pickup %s in %s put away: its check is done"):format(class,
                                tostring(A.current_level())))
                        end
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
        -- Which form Buddy Bot takes before he becomes a pickup (test 19: he still spawned after his check).
        local ok_bots, bots = pcall(FindAllOf, "BP_EnemyBuddyBot_C")
        if ok_bots and type(bots) == "table" and #bots > 0 then
            log(("Buddy Bot enemies in %s: %d"):format(tostring(A.current_level()), #bots))
        end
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
            log(("Splash widget %s (%s) %s s after %s %s: visibility %s, in viewport %s, playing %s, %s waiting"):format(
                read(function() return check.widget:GetClass():GetFName():ToString() end), check.source or "broadcast",
                check.after or 1, check.kind, tostring(check.value), read(function() return check.widget:GetVisibility() end),
                read(function() return check.widget:IsInViewport() end), read(function() return is_showing(check.widget) end),
                tostring(queue_length(check.widget))))
            log_visible_widgets("splash " .. check.kind)
        end
    end
end

-- Extra weapon card progress waiting for the game's own increase to be over (see the
-- OnIncreaseCompendiumWeaponCompletion hook): row -> amount.
local weapon_progress = { pending = {}, adding = false, calls = 0 }
function Game.add_weapon_progress()
    if not next(weapon_progress.pending) then
        return
    end
    local pending = weapon_progress.pending
    weapon_progress.pending = {}
    for row, extra in pairs(pending) do
        weapon_progress.calls = weapon_progress.calls + 1
        local ok, err = true, nil
        if card_owned(row, 0) == true then
            err = "skipped, the card is owned"
        else
            hide_earned_card()
            weapon_progress.adding = true
            ok, err = pcall(function() game_instance():IncreaseCompendiumWeaponCompletion(FName(row), extra) end)
            weapon_progress.adding = false
            release_earned_card()
        end
        if weapon_progress.calls <= 3 or not ok then
            log(("Weapon card progress for %s: %s"):format(row, ok and not err and ("added " .. extra .. " more")
                or tostring(err)))
        end
    end
end

-- Shows and expires on-screen messages. Call from the game thread.
function Game.update_overlay()
    Game.add_weapon_progress()
    Overlay.update(clock(), game_instance())
    watch_splash()
    refresh_swapped_weapon()
    FannyPack.update()
    check_trap_status()
    check_death()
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
            splash_checks[#splash_checks + 1] = { at = clock() + 2.5, after = 2.5, widget = widget, kind = kind, value = value }
        end
    else
        log_once("broadcast:" .. kind, ("Could not broadcast the %s splash (%s); calling the widget instead"):format(kind,
            tostring(err)))
    end
    return ok
end

-- The player's Blueprint event for a class unlock (Character_Player.OnBlueprintUnlockClass): the game calls it
-- when a class is earned in a run (read from its code). Tests 14-17 never showed a class splash, but the
-- widget was stuck from the mod's hiding then (see the splash control above).
show_class_screen = function(row)
    local player = local_player()
    if not player then
        return false
    end
    local ok, err = pcall(function() player:OnBlueprintUnlockClass(FName(row)) end)
    log(ok and ("Called the class unlock event for " .. tostring(row)) or ("The class unlock event for " .. tostring(row) ..
        " failed: " .. tostring(err)))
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

-- Dominic (test 37): an earned weapon card is a check while cards are items, so the game's notification is not
-- shown. The game completes a card natively, right after it tells the weapon widget of the increase (the
-- delegate a hook sees, test 35), so the card notification's listeners are cleared for that moment. The save
-- scan finds the earned card instead of the weapon widget's listener.
hide_earned_card = function()
    if logic_ref and logic_ref.hides_found_cards and logic_ref:hides_found_cards("weapon") then
        suppress_delegate(game_instance(), "DelegateOnUpgradeCompendiumEntry", "card")
        -- With the notification held back, its listener doesn't hear of the card either, so the save scan
        -- is what finds it. Test 38: earned card checks then waited for the periodic scan (up to 5 s);
        -- the next tick's scan sees the card the game completes right after this broadcast.
        if logic_ref.mark_dirty then
            logic_ref:mark_dirty()
        end
    end
end

release_earned_card = function()
    restore_delegate_later("card")
end

restore_stale_delegates = function()
    for label, entry in pairs(suppressed) do
        if clock() >= (entry.ready_at or entry.at + 3) then
            restore_delegate(label)
        end
    end
end

-- Stopping the unlock of a data log also removed the sound of its pickup (test 13: "completely silent"). The
-- pickup's own sound can't be played from Lua: its sound properties hold assets that are not loaded (test 15)
-- and reaching for the splash widget's sounds crashed the game (test 16). A game sound that is known by its
-- asset path stands in for it; the wrench pickup is what a log pays.
local PICKUP_SOUNDS = {
    "/Game/Audio/Sound/Interactive/Pickup/SC_Pickup_Card.SC_Pickup_Card",
    "/Game/Audio/Sound/Interactive/Pickup/SC_Pickup_Wrench.SC_Pickup_Wrench",
}

local function play_sound(sound)
    local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if not valid(statics) then
        error("no GameplayStatics")
    end
    statics:PlaySound2D(player_controller(), sound, 1.0, 1.0, 0.0, nil, nil, true)
end

local function pickup_sound(path)
    local ok, sound = pcall(StaticFindObject, path)
    if ok and valid(sound) then
        return sound
    end
    if LoadAsset then
        log_once("sound:load:" .. path, "Pickup sound: loading " .. path)
        pcall(LoadAsset, path)
        ok, sound = pcall(StaticFindObject, path)
        if ok and valid(sound) then
            return sound
        end
    end
    return nil
end

local function play_pickup_sound(row)
    for _, path in ipairs(PICKUP_SOUNDS) do
        local sound = pickup_sound(path)
        if sound then
            local ok, err = pcall(play_sound, sound)
            log_once("sound:" .. path .. (ok and ":ok" or ":err"), ok
                and ("Played the pickup sound " .. path)
                or ("Could not play the pickup sound " .. path .. ": " .. tostring(err)))
            if ok then
                return true
            end
        else
            log_once("sound:" .. path .. ":missing", "Pickup sound: " .. path .. " is not available")
        end
    end
    return false
end

-- Dominic (test 36): the power crystal splash came without a sound and should sound like a class unlock. The
-- unlock widget's sounds by layout (read from WGT_UnlockText's defaults): the class layout plays
-- SC_Feedback_BlueprintUnlock; the crystal layout's own sound (SC_Feedback_CrystalClaimed) was never heard.
A.CLASS_UNLOCK_SOUND = "/Game/Audio/Sound/Interface/Feedback/SC_Feedback_BlueprintUnlock.SC_Feedback_BlueprintUnlock"

play_unlock_sound = function(what)
    local sound = pickup_sound(A.CLASS_UNLOCK_SOUND)
    if not sound then
        log_once("sound:unlock:missing", "Unlock sound: " .. A.CLASS_UNLOCK_SOUND .. " is not available")
        return false
    end
    local ok, err = pcall(play_sound, sound)
    log(("Played the class unlock sound with the splash for %s%s"):format(tostring(what),
        ok and "" or (": failed, " .. tostring(err))))
    return ok
end

-- Connects the game's events to the logic. now() returns seconds.

local function card_bindings()
    local gi = game_instance()
    local ok, delegate = pcall(function() return gi.DelegateOnUpgradeCompendiumEntry end)
    if not ok or delegate == nil then
        return nil, "no card delegate"
    end
    return read_bindings(delegate)
end

-- The game's card notification without the card (Dominic, test 29): the listeners of the compendium's
-- upgrade delegate are called as the game would call them, with the card's row and category.
-- UNCONFIRMED that this shows the notification and changes nothing else; the result is logged.
function A.show_card_notice(row, category)
    -- Test 33: a card received in the same moment a card was found found the listeners cleared (the found
    -- card's notification is held back while it is a check), so it showed nothing. That broadcast is over
    -- by now, so the listeners go back first.
    restore_delegate("card")
    local bindings, why = card_bindings()
    if not bindings then
        return false, why
    end
    local called = 0
    for _, binding in ipairs(bindings) do
        -- Its own visibility doesn't count: the card displayer may be collapsed while no card shows.
        if valid(binding.object) and in_view(binding.object, true) then
            local ok = pcall(function() binding.object[binding.name](binding.object, FName(row), category) end)
            if ok then
                called = called + 1
            end
        end
    end
    if called == 0 then
        return false, ("no card notification on screen (%d listeners)"):format(#bindings)
    end
    return true
end

-- The game's data log popup without the log (Dominic, test 34: logs stay items, but the game never places
-- the pickup of an unlocked log, so The Oracle's check was out of reach in test 33). The listeners of the
-- controller's story delegate are called as the game would call them; at the basecamp, the mod's copy of
-- the unlock text. UNCONFIRMED that this shows the popup and unlocks nothing; the result is logged.
function A.show_story_notice(row)
    restore_delegate("story")
    if A.at_basecamp() then
        -- Test 35: the basecamp copies listen to the delegate by themselves, and each showed the popup
        -- (two "+3 wrenches"). Only the unlock text copy is called there.
        local host = camp_hosts.unlock or camp_host("unlock")
        if host and valid(host) and pcall(function() host:OnUnlockedStory(FName(row)) end) then
            return true
        end
        return false, "no basecamp unlock widget"
    end
    local called, listeners = 0, 0
    local ok, delegate = pcall(function() return player_controller().DelegateOnUnlockStory end)
    local bindings = ok and delegate ~= nil and read_bindings(delegate) or nil
    for _, binding in ipairs(bindings or {}) do
        listeners = listeners + 1
        if valid(binding.object) and in_view(binding.object, true) then
            if pcall(function() binding.object[binding.name](binding.object, FName(row)) end) then
                called = called + 1
            end
        end
    end
    local host = camp_hosts.unlock
    if called == 0 and host and valid(host) and in_view(host) then
        if pcall(function() host:OnUnlockedStory(FName(row)) end) then
            called = called + 1
        end
    end
    if called == 0 then
        return false, ("no data log popup on screen (%d listeners)"):format(listeners)
    end
    return true
end

-- Basecamp popups (Dominic, test 27: Data Logs and cards received at the basecamp waited for the next
-- run). The basecamp has no in-game screen, so the widgets that show them (the unlock text, the card
-- displayer and the data log displayer) are not there. The mod creates its own copies there and takes
-- them away when a run starts. UNCONFIRMED whether the copies listen to the game's events by themselves:
-- the card displayer only counts if it shows up among the card listeners, and the unlock text copy is
-- called directly for a Data Log. Whatever happens is logged.
local CAMP_WIDGETS = {
    unlock = "/Game/Blueprint/HUD/Player/WGT_UnlockText.WGT_UnlockText_C",
    card = "/Game/Blueprint/HUD/Card/WGT_CardDisplayer.WGT_CardDisplayer_C",
    story = "/Game/Blueprint/HUD/Player/Story/WGT_StoryDisplayer.WGT_StoryDisplayer_C",
}
local camp_host_failed = {} -- key -> true once creating it failed (not tried again)
local camp_host_born = {} -- key -> when the mod created it
-- Test 29: a widget the mod created at the basecamp stayed on screen for good, so each one is taken away
-- again after this long (made again if another popup needs it).
A.CAMP_POPUP_SECONDS = 15

local function find_class(path)
    local ok, class = pcall(StaticFindObject, path)
    if ok and valid(class) then
        return class
    end
    if type(LoadAsset) == "function" then
        pcall(LoadAsset, path:gsub("%.[^.]*$", ""))
        ok, class = pcall(StaticFindObject, path)
        if ok and valid(class) then
            return class
        end
    end
    return nil
end

-- Test 36 (Dominic): the basecamp copy of the unlock text was spread across the top of the screen. In the
-- game's HUD (HUD_Main, read from the paks) it sits in an overlay slot centered horizontally and filling the
-- height, so it is only as wide as its content, and the HUD moves it 396 down. On the screen the copy
-- stretched to the full width. It gets the same place: centered, full height, its own width (which changes
-- with what it shows, so it is set again every tick while the copy is up).
local CAMP_UNLOCK_OFFSET_Y = 396
local camp_unlock_width = {} -- widget address -> width last set

place_camp_unlock = function(widget, first)
    local ok_size, size = pcall(function() return widget:GetDesiredSize() end)
    local width = ok_size and size and tonumber(size.X) or 0
    local key = address(widget)
    if not first and camp_unlock_width[key] == width then
        return
    end
    camp_unlock_width[key] = width
    local ok, err = pcall(function()
        -- Each of these resets the anchors, so they go first.
        widget:SetPositionInViewport({ X = 0, Y = 0 }, false)
        widget:SetDesiredSizeInViewport({ X = width, Y = 0 })
        widget:SetAnchorsInViewport({ Minimum = { X = 0.5, Y = 0 }, Maximum = { X = 0.5, Y = 1 } })
        widget:SetAlignmentInViewport({ X = 0.5, Y = 0 })
        if first then
            widget:SetRenderTranslation({ X = 0, Y = CAMP_UNLOCK_OFFSET_Y })
        end
    end)
    if first or not ok then
        log(("Basecamp popups: unlock widget placed like the HUD's (centered, width %.0f)%s"):format(width,
            ok and "" or (": failed, " .. tostring(err))))
    end
end

camp_host = function(key)
    local widget = camp_hosts[key]
    if valid(widget) and in_view(widget) then
        return widget
    end
    if camp_host_failed[key] or not A.at_basecamp() then
        return nil
    end
    local class = find_class(CAMP_WIDGETS[key])
    local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if not class or not valid(library) then
        camp_host_failed[key] = true
        log("Basecamp popups: no " .. key .. " widget class (" .. CAMP_WIDGETS[key] .. ")")
        return nil
    end
    local ok, created = pcall(function() return library:Create(world(), class, player_controller()) end)
    if not ok or not valid(created) then
        camp_host_failed[key] = true
        log("Basecamp popups: could not create the " .. key .. " widget: " .. tostring(created))
        return nil
    end
    local ok_add, err = pcall(function() created:AddToViewport(60) end)
    if not ok_add then
        camp_host_failed[key] = true
        log("Basecamp popups: could not add the " .. key .. " widget to the screen: " .. tostring(err))
        return nil
    end
    camp_hosts[key] = created
    camp_host_born[key] = clock()
    if key == "unlock" then
        place_camp_unlock(created, true)
    end
    local bindings = card_bindings()
    log(("Basecamp popups: created the %s widget (%s); card listeners now: %s"):format(key,
        widget_class_name(created), bindings and describe(bindings) or "?"))
    return created
end

-- Takes away the basecamp copies that have been up for a while.
function A.expire_camp_popups()
    local now = clock()
    local unlock = camp_hosts.unlock
    if unlock and valid(unlock) then
        place_camp_unlock(unlock, false)
    end
    for key, widget in pairs(camp_hosts) do
        if now - (camp_host_born[key] or now) >= A.CAMP_POPUP_SECONDS then
            if valid(widget) then
                pcall(function() widget:RemoveFromParent() end)
            end
            camp_hosts[key] = nil
            camp_host_born[key] = nil
        end
    end
end

-- Takes the basecamp copies away (a run has started: the in-game screen has its own).
function A.remove_camp_popups()
    for key, widget in pairs(camp_hosts) do
        if valid(widget) then
            pcall(function() widget:RemoveFromParent() end)
        end
        camp_hosts[key] = nil
    end
end

function A.splash_ready(kind)
    if kind == "story" then
        local widget, why = unlock_widget()
        if widget and in_view(widget) then
            return true
        end
        if A.at_basecamp() then
            if camp_host("unlock") then
                return true -- unlock_story calls it directly
            end
        end
        return nil, widget and "the unlock text widget is not on screen" or why
    end
    local bindings, why = card_bindings()
    if not bindings then
        return nil, why
    end
    for _, binding in ipairs(bindings) do
        if valid(binding.object) and in_view(binding.object, true) then
            return true
        end
    end
    local text_widget = unlock_widget()
    if text_widget and in_view(text_widget) then
        return true -- the in-game screen is up (the card widgets are inside it)
    end
    -- Test 29: the card displayer the mod created at the basecamp didn't listen for cards, sat in the top
    -- right corner and never went away (Dominic), so none is created any more: cards wait for a run.
    return nil, ("no card notification on screen (%d listeners)"):format(#bindings)
end

function Game.install(logic, now)
    clock = now
    logic_ref = logic
    local last_level, last_level_time = nil, -100
    FannyPack.install({
        log = log, clock = clock, valid = valid, address = address, each_element = each_element, world = world,
        player = local_player, controller = player_controller, at_basecamp = A.at_basecamp,
        owns = function() return logic.owns ~= nil and logic:owns("Fanny Pack") end,
        menu_open = function() return Game.menu_open ~= nil and Game.menu_open() end,
    })

    -- A splash the mod doesn't want gets its delegate cleared for the game's call; one the mod does want
    -- (it is granting) makes sure the widgets are listening.
    local function splash_gate(label, kind, value, owner, property)
        if logic.granting then
            restore_delegate(label)
        elseif logic:on_splash(kind, value) == "hide" then
            suppress_delegate(owner(), property, label)
        end
    end

    -- A progress reset in the settings makes the game start its save over (Dominic, 2026-12-09).
    add_hook(BP_GAME_INSTANCE .. ":CreateSaveFiles", function() end, function()
        if logic.on_save_files_created then
            logic:on_save_files_created()
        end
    end)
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
    -- Earlier calls on the way to the same broadcasts (read from the game's code): the player's reward RPC
    -- and its gadget unlock (test 17: a gadget was announced before the game instance call). The gate is
    -- the same; a delegate already cleared stays cleared until the last of the calls is done.
    add_hook(MODULE .. "Character_Player:OnMulticastUnlockPermanentReward", function(_, reward)
        splash_gate("reward", "reward", param(reward), local_player, "DelegateOnUnlockPermanentReward")
    end, function() restore_delegate_later("reward") end)
    add_hook(MODULE .. "Character_Player:UnlockNewArtefact", function(_, row)
        splash_gate("artefact", "artefact", to_text(param(row)), local_player, "DelegateUnlockArtefact")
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
    -- No hook on IsPlayerClassUnlocked (a test 19-20 diagnostic): the game asks it all the time, and a
    -- hook is a Lua call in the game thread every time.
    add_hook(MODULE .. "AGameInstance:UnlockAchievement", function(_, id)
        logic:on_achievement(to_text(param(id)))
    end)
    -- The card notification listens to the game instance's DelegateOnUpgradeCompendiumEntry, which
    -- OnLootCompendiumCard broadcasts (read from the game's code). It is cleared for a found card that is
    -- an Archipelago check, and left alone for a card the mod gives.
    add_hook(MODULE .. "AGameInstance:OnLootCompendiumCard", function(_, card, category)
        local wanted = logic:on_card(to_text(param(card)), param(category))
        if logic.granting then
            restore_delegate("card")
        elseif wanted == "hide" then
            suppress_delegate(game_instance(), "DelegateOnUpgradeCompendiumEntry", "card")
        end
    end, function() restore_delegate_later("card") end)
    -- Test 32/33: weapon cards came no faster at 2000%. The table's multiplier is 1 for every weapon, and
    -- the game calls IncreaseCompendiumWeaponCompletion natively (a hook on it never fired in test 33). The
    -- weapon widget hears of each increase through a delegate (a ProcessEvent call a hook sees), so the
    -- mod adds the rest of the multiplier: at 2000% each kill counts 19 times more.
    -- Test 35: adding it inside the delegate call completed the card there, and the game's own call then
    -- completed it again: two card notifications. So the extra is added a moment later (Game.add_weapon_progress,
    -- next tick), once the game's call is over, and not at all for a card the player has by then.
    add_hook(MODULE .. "CurrentWeaponWatcher:OnIncreaseCompendiumWeaponCompletion", function(_, name)
        if weapon_progress.adding then
            return -- the mod's own extra increase coming back
        end
        hide_earned_card()
        local percent = logic.weapon_card_percent and logic:weapon_card_percent() or 100
        local extra = math.floor((percent - 100) / 100 + 0.5)
        local row = to_text(param(name))
        if extra < 1 or not row or row == "" or row == "None" then
            return
        end
        weapon_progress.pending[row] = (weapon_progress.pending[row] or 0) + extra
    end, function() restore_delegate_later("card") end)
    -- Test 26: weapon cards earned by kills never reach OnLootCompendiumCard. The current weapon widget
    -- listens to DelegateOnUpgradeCompendiumEntry, and a dynamic delegate calls its listeners through
    -- ProcessEvent, so this sees a card the moment it is earned (the save scan is the fallback).
    local upgrade_heard = {}
    add_hook(MODULE .. "CurrentWeaponWatcher:OnUpgradeCompendiumEntry", function(_, card, category)
        local name, cat = to_text(param(card)), param(category)
        -- Test 35: each earned weapon card showed its notification twice; a second broadcast is logged.
        local key = tostring(cat) .. ":" .. tostring(name)
        upgrade_heard[key] = (upgrade_heard[key] or 0) + 1
        if upgrade_heard[key] == 2 then
            log(("Card notification for %s heard a second time"):format(key))
        end
        if cat == 0 and logic.on_weapon_card then
            logic:on_weapon_card(name)
        end
    end)
    -- A data log pickup's unlock is stopped at the source (test 11: hiding the splashes after the fact
    -- did not work): the row is replaced by one that doesn't exist, so nothing is unlocked and nothing
    -- is broadcast to the splash widgets. If the game unlocks the log anyway (AddEntryToCompendium with
    -- the real row), the logic falls back to taking it back at the basecamp.
    add_hook(MODULE .. "APlayerController:UnlockStory", function(_, row)
        local name = to_text(param(row))
        if logic.granting then
            -- Test 20: the Data Log item a pickup's check sends back arrives a moment after the pickup's
            -- unlock was stopped, while the listeners were still cleared, so its splash never showed.
            restore_delegate("story")
        end
        local wanted = logic:on_story(name)
        if wanted == "quiet" then
            -- Dominic (test 37): a picked-up log is a check, so it unlocks without its popup (the received log
            -- shows one). Its listeners are cleared for this broadcast; the pickup's sound stands in.
            if suppress_delegate(player_controller(), "DelegateOnUnlockStory", "story") then
                story_block_until = math.max(story_block_until, clock() + 3)
                log("Data log " .. name .. " unlocks without its popup (its pickup is a check)")
                play_pickup_sound(name)
            end
        elseif wanted == "block" then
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
        Game.forget_put_away()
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
        -- Not BP_GameState_Generator_C:OnBlueprintLevelGenerationEnd: it never registered (tests 13-22,
        -- "no UFunction with the specified name"), and retrying it every tick cost about 25 ms (test 22).
        MODULE .. "AGameState:OnStartLevel",
        MODULE .. "Character_Player:OnMulticastLevelGenerationFinished",
    }) do
        add_hook(path, level_started)
    end
    -- Unlock splashes for things the game unlocks on its own that the mod takes back (the splash comes
    -- when the item arrives from Archipelago instead). The delegate gates above stop most of them before
    -- the broadcast; one that still reaches the text widget is ended through the widget (see the splash
    -- control). blockable: the handler skips a row it doesn't know, so the row is set to None before the
    -- game reads it and nothing is shown at all (crystals and keys only: the class handler shows a blank
    -- splash for None, the story handler ignores its row, and the row is shared with every other listener
    -- of the broadcast, test 17's broken gadget popup).
    local function splash_hook(fn, kind, value_of, blockable)
        local call -- from the call's start to its end
        add_hook(MODULE .. "UnlockTextWidget:" .. fn, function(context, ...)
            local widget = param(context)
            local value = value_of(...)
            splash.handler_calls[kind] = (splash.handler_calls[kind] or 0) + 1
            call = { kind = kind, value = value, unwanted = logic:on_splash(kind, value) == "hide" }
            if valid(widget) then
                call.queued = queue_length(widget)
                call.showing = is_showing(widget)
            end
            if call.unwanted and blockable then
                local row = select(blockable, ...)
                local ok, err = pcall(function() row:set(FName("None")) end)
                call.blocked = ok
                log((ok and "Blocked the splash for " or "Could not block the splash for ") .. kind .. " "
                    .. tostring(value) .. (ok and "" or (": " .. tostring(err))))
            end
        end, function(context)
            local widget = param(context)
            local this = call
            call = nil
            if this and valid(widget) then
                after_splash_call(widget, this)
            end
        end)
    end
    splash_hook("OnUnlockedClass", "class", function(row) return to_text(param(row)) end)
    splash_hook("OnUnlockedArtefact", "artefact", function(row) return to_text(param(row)) end)
    splash_hook("OnUnlockedPermanentReward", "reward", function(reward) return param(reward) end)
    splash_hook("OnUnlockedCrystal", "crystal", function(level) return to_text(param(level)) end, 1)
    -- A data log picked up in a level: its pickup is a check, so the log's splash is not for the pickup.
    splash_hook("OnUnlockedStory", "story", function(row) return to_text(param(row)) end)
    -- A key picked up in a level (DT_Collectables row; the player comes first).
    splash_hook("OnPickCollectable", "collectable", function(_, row) return to_text(param(row)) end, 2)
    -- Only fires for splashes Blueprints ask for (the handlers call it natively); logged.
    add_hook(MODULE .. "UnlockTextWidget:DisplayNotify", function(context, title, _, _, _, layout)
        local ok, text = pcall(function() return to_text(param(title)) end)
        log("Unlock splash: " .. (ok and text or "?") .. " (layout " .. tostring(param(layout)) .. ")")
    end, function(context)
        local widget = param(context)
        if valid(widget) then
            splash.widget = widget
            sync_queue(queue_length(widget))
        end
    end)
    -- The end of a splash (its animation's end, or the mod's call).
    local queued_before
    add_hook(MODULE .. "UnlockTextWidget:HideMe", function(context)
        local widget = param(context)
        queued_before = valid(widget) and queue_length(widget) or nil
    end, function(context)
        local widget = param(context)
        if valid(widget) then
            after_hide_me(widget, queued_before)
        end
        queued_before = nil
    end)

    -- Every status the player gets (research for the traps, test 24): the HUD listens to the player's
    -- DelegateOnDispatchStatus. Logged at most 300 times a session.
    local status_lines = 0
    add_hook(MODULE .. "HUDIngameWidget:OnDispatchStatus", function(_, status, is_start, duration)
        if status_lines < 300 then
            status_lines = status_lines + 1
            local d = param(duration)
            log(("Status %s %s (%s s)"):format(tostring(param(status)), param(is_start) and "start" or "end",
                type(d) == "number" and ("%.1f"):format(d) or tostring(d)))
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

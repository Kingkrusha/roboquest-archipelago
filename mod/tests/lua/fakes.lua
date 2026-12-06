-- Fakes for testing rqap_logic.lua outside the game.
local fakes = {}

-- Stands in for the native RQAP bridge. Tests push server updates with queue().
function fakes.rqap(config)
    local store, checked, sent = {}, {}, {}
    local queue = {}
    local rqap = {
        version = "test",
        logs = {},
        deaths = {},
        goals = 0,
        connected_with = nil,
        sent = sent,
        scouts = {}, -- each scout() call's list
    }
    local function copy(value)
        if type(value) ~= "table" then
            return value
        end
        local result = {}
        for k, v in pairs(value) do
            result[k] = copy(v)
        end
        return result
    end
    function rqap.config()
        return config or { server = "localhost:38281", slot = "Tester", auto_connect = true }
    end
    function rqap.connect(keys) rqap.connected_with = keys end
    function rqap.disconnect() end
    function rqap.status() return "connected" end
    function rqap.poll() return table.remove(queue, 1) end
    function rqap.queue(update) queue[#queue + 1] = update end
    function rqap.check(id)
        if not checked[id] then
            checked[id] = true
            sent[#sent + 1] = id
        end
    end
    function rqap.is_checked(id) return checked[id] == true end
    function rqap.goal() rqap.goals = rqap.goals + 1; store.__goal = true end
    function rqap.goal_done() return store.__goal == true end
    function rqap.death(cause) rqap.deaths[#rqap.deaths + 1] = cause end
    function rqap.say() end
    function rqap.scout(list) rqap.scouts[#rqap.scouts + 1] = copy(list) end
    -- Values go through a copy, like the real bridge's JSON round trip.
    function rqap.get(key) return copy(store[key]) end
    function rqap.set(key, value) store[key] = copy(value) end
    function rqap.log(text) rqap.logs[#rqap.logs + 1] = text end
    return rqap
end

-- A game that records what was done to it.
function fakes.game()
    local game = {
        rewards = {},
        artefacts = {},
        classes = {},
        crystals = {},
        achievements = {},
        stories = {},
        meta = {},
        calls = {},
        is_ready = true,
        running = true,
        wrenches = 0,
        power_cells = 0,
        killed = 0,
        messages = {},
        splashes = {},
        equipped = {},
        announced = {}, -- grants made with announce (through the player, which shows the splash)
        tutorial = false,
        descriptions = {},         -- DT_MetaRewards row -> description spec
        upgrade_table_loaded = true,
        selected_class = "Guardian",
        on_unlock = nil, -- set by tests to simulate the hook firing during a grant
    }
    local function record(name, value)
        game.calls[#game.calls + 1] = name .. ":" .. tostring(value)
        if game.on_unlock then
            game.on_unlock(name, value)
        end
    end
    function game.ready() return game.is_ready end
    -- Like the real adapter: the save's unlocks as sets of strings.
    function game.snapshot()
        if not game.is_ready then
            return nil
        end
        local function strings(set)
            local result = {}
            for k, v in pairs(set) do
                if v then result[tostring(k)] = true end
            end
            return result
        end
        return {
            rewards = strings(game.rewards),
            artefacts = strings(game.artefacts),
            classes = strings(game.classes),
            crystals = strings(game.crystals),
            achievements = strings(game.achievements),
        }
    end
    function game.in_run() return game.running end
    function game.at_basecamp() return not game.running and not game.no_player end
    function game.current_level() return game.level end
    function game.tutorial_done() return game.tutorial end
    function game.skip_tutorial() game.tutorial = true; record("skip_tutorial", ""); return true end
    function game.current_class() return game.selected_class end
    function game.current_difficulty() return game.difficulty or "Medium" end
    function game.select_class(row) game.selected_class = row; record("select_class", row); return true end
    function game.show_unlock(kind, value)
        if game.no_splash_widget then
            return false
        end
        game.splashes[#game.splashes + 1] = kind .. ":" .. tostring(value)
        return true
    end
    function game.remove_player_reward(v) record("remove_player_reward", v); return true end
    function game.remove_class(row) game.classes[row] = nil; record("remove_class", row); return true end
    function game.remove_crystal(level) game.crystals[level] = nil; record("remove_crystal", level); return true end
    function game.message(text) game.messages[#game.messages + 1] = text end
    local function announce(kind, value, flag)
        if flag then
            game.announced[#game.announced + 1] = kind .. ":" .. tostring(value)
        end
    end
    function game.unlock_permanent_reward(v, a) announce("reward", v, a); game.rewards[v] = true; record("reward", v); return true end
    function game.has_permanent_reward(v) return game.rewards[v] == true end
    function game.clear_permanent_rewards() game.rewards = {}; record("clear", ""); return true end
    function game.unlock_artefact(row, a) announce("artefact", row, a); game.artefacts[row] = true; record("artefact", row); return true end
    function game.is_equipped(row) return game.equipped[row] == true end
    function game.equip_artefact(row) game.equipped[row] = true; record("equip", row); return true end
    function game.reset_artefacts() game.artefacts = {}; record("reset_artefacts", ""); return true end
    function game.unlock_class(row) game.classes[row] = true; record("class", row); return true end
    function game.add_crystal(level, a) announce("crystal", level, a); game.crystals[level] = true; record("crystal", level); return true end
    function game.create_meta_reward(row) game.meta[#game.meta + 1] = row; return true end
    function game.grant_wrench(n) game.wrenches = game.wrenches + n; return true end
    function game.wrench_amount() return game.wrenches end
    function game.take_wrenches(n) game.wrenches = game.wrenches - n; return true end
    function game.grant_power_cells(n) game.power_cells = game.power_cells + n; return true end
    game.item_rarities = {}
    function game.give_random_item(rarity)
        game.item_rarities[#game.item_rarities + 1] = rarity
        if game.no_items and game.no_items[rarity] then
            return false
        end
        return "Item" .. rarity
    end
    game.statuses = {}
    function game.apply_status(status, duration)
        game.statuses[#game.statuses + 1] = { status = status, duration = duration }
        return true
    end
    game.corrupted = {}
    function game.give_corrupted_item()
        if game.no_corrupted then
            return false
        end
        game.corrupted[#game.corrupted + 1] = "Bazar_Corrupted" .. #game.corrupted
        return game.corrupted[#game.corrupted]
    end
    function game.clear_key_door_checks(rows)
        if game.key_lists_fail then
            return nil, "DT_Collectables is not loaded"
        end
        game.key_lists = 0
        for _ in pairs(rows) do game.key_lists = game.key_lists + 1 end
        return game.key_lists
    end
    function game.stage_rank(level, recap_only)
        if game.ranks and game.ranks[level] then
            return game.ranks[level], "fake"
        end
        if not recap_only and game.last_rank then
            return game.last_rank, "last"
        end
        return nil
    end
    function game.unequip_artefact(row) game.equipped[row] = nil; record("unequip", row); return true end
    game.missing = { [0] = { "Pistol", "Shotgun" }, [1] = { "Drone", "Mole" } } -- by category
    game.cards = {}
    function game.missing_cards(category)
        if game.cards_unknown then
            return nil
        end
        local rows = {}
        for _, row in ipairs(game.missing[category] or {}) do
            if not game.cards[row] then rows[#rows + 1] = row end
        end
        return rows
    end
    -- The compendium's owned cards by category: earned ones (game.earned) and the ones the mod gave.
    game.earned = { [0] = {}, [1] = {} }
    game.granted_cards = { [0] = {}, [1] = {} }
    function game.owned_cards(category)
        if game.cards_unknown then
            return nil
        end
        local owned = {}
        for row in pairs(game.earned[category] or {}) do owned[row] = true end
        for row in pairs(game.granted_cards[category] or {}) do owned[row] = true end
        return owned
    end
    function game.card_owned(row, category)
        if game.cards_unknown then
            return nil
        end
        return game.cards[row] == true
    end
    -- The card notification without the card (notify until found, test 29).
    game.card_notices = {}
    function game.show_card_notice(row, category)
        if game.cards_unknown then
            return false, "no listeners"
        end
        game.card_notices[#game.card_notices + 1] = row
        game.noticed = game.noticed or {}
        game.noticed[row] = category
        return true
    end
    function game.grant_card(row, category)
        if game.cards_unknown then
            return false
        end
        game.card_category = category
        game.cards[row] = true
        game.granted_cards[category][row] = true
        if game.on_card_granted then game.on_card_granted(row, category) end
        record("card", row)
        return true
    end
    -- held_weapon: the class-name text of the weapon in the player's hands (nil: none yet).
    game.swaps = {}
    function game.swap_weapon(match, excluded)
        if game.held_weapon ~= match then
            return nil
        end
        game.held_weapon = "AssaultRifle"
        game.swaps[#game.swaps + 1] = match
        return excluded.AssaultRifle and false or "AssaultRifle"
    end
    function game.rescan_pickups() game.rescans = (game.rescans or 0) + 1 end
    function game.is_story_unlocked(row) return game.stories[row] == true end
    function game.unlock_story(row) game.stories[row] = true; return true end
    -- The data log popup without the log (test 35 build).
    game.story_noticed = {}
    function game.show_story_notice(row) game.story_noticed[row] = true; return true end
    function game.reset_stories(keep)
        game.stories = {}
        for _, row in ipairs(keep) do game.stories[row] = true end
        game.story_keep = keep
        record("reset_stories", #keep)
        return true
    end
    function game.set_card_multiplier(percent)
        game.card_percent = percent
        return 10, nil
    end
    game.class_texts = {}
    function game.set_class_descriptions(spec)
        local count = 0
        for row, text in pairs(spec) do
            game.class_texts[row] = text
            count = count + 1
        end
        return count
    end
    function game.set_upgrade_descriptions(spec)
        if not game.upgrade_table_loaded then
            return nil, "not loaded"
        end
        local count = 0
        for row, description in pairs(spec) do
            game.descriptions[row] = description
            count = count + 1
        end
        return count
    end
    function game.kill_player() game.killed = game.killed + 1; return true end
    return game
end

return fakes

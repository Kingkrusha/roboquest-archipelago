-- The mod's rules: which game events are checks, how received items are granted, and the goal.
--
-- Pure Lua with no UE4SS calls, so it can be tested outside the game. It talks to:
--   rqap  - the native bridge (the RQAP global: connection, AP profile, saved values)
--   game  - an adapter over the game (rqap_game.lua in the game, a fake in tests/lua)
--   ids   - rqap_ids.lua (generated from the apworld)
--   names - rqap_names.lua (game names -> apworld names)
--
-- The game adapter's functions return true when they did what was asked. Everything the mod grants
-- runs with self.granting set, so the unlock hooks it triggers are not mistaken for checks.

local Logic = {}
Logic.__index = Logic

-- One-shot pickups: a random amount in this range (Dominic, 2026-10-10).
Logic.FILLER_MIN = 3
Logic.FILLER_MAX = 6 -- used when the slot data has no range (older seeds)
-- "Random Item" rarity weights by EItemRarity (Common, Rare, Epic, Legendary): lower is more common.
Logic.RARITY_WEIGHTS = { [0] = 8, 4, 2, 1 }
-- Seconds after a stage ends to look up its rank, and how long to keep trying.
Logic.RANK_DELAY = 1.5
Logic.RANK_GIVE_UP = 15
Logic.RANK_NAMES = { [0] = "S", "A", "B", "C", "D", "E" }
-- Ticks between save scans when no hook fired (main.lua ticks every 250 ms). The unlock hooks ask for a
-- scan at once, so this only catches unlocks no hook saw. Test 21 felt choppy: it was 2 s, with two
-- full save reads and a rewrite of the state file each time.
Logic.SCAN_EVERY_TICKS = 20
Logic.DEATHLINK_ECHO_SECONDS = 30
Logic.BASECAMP_SETTLE_TICKS = 48 -- 12 s at the basecamp before data logs are reset (test 11 crashed in its first frame)
local DATA_LOG_WRENCHES = 3     -- what a data log pays
local DATA_LOG_WRENCH_WAIT = 5  -- seconds after a stopped pickup unlock in which its wrenches are taken back

-- Ticks in a run a Random Item may fail to drop before it becomes Wrenches.
Logic.ITEM_GIVE_UP_TRIES = 40
Logic.FILLER_GIVE_UP_TRIES = 120
-- Traps fire in boss fights too (Dominic, 2026-11-30).
-- Filler that couldn't be given at once is retried in a stage every few seconds; after this many tries it
-- is dropped (a card becomes Wrenches: the game lists no missing Enemy Card until enemies are met).
Logic.PENDING_RETRY_SECONDS = 5
-- Test 36 (Dominic: "double notifications"): a card check's item was often a card whose notification came in the
-- same second as the earned card's, and a log pickup's check gave a log whose popup followed the pickup's. A
-- received card or log waits this long after the game's own card notification or log popup (retried on its own).
Logic.NOTICE_GAP_SECONDS = 6
Logic.PENDING_GIVE_UP_TRIES = 120
-- Dominic (test 27): traps fire at once, also while a data log popup is open, and a trap received at
-- the basecamp is ignored. A trap can't be applied while a stage is loading, so it waits for the stage.
Logic.TRAP_SETTLE_SECONDS = 0
Logic.TRAP_SPACING_SECONDS = 0
Logic.TRAP_DURATION = 5

local function invert(map)
    local result = {}
    for k, v in pairs(map) do
        result[v] = k
    end
    return result
end

local function sorted_keys(map)
    local keys = {}
    for k in pairs(map) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    return keys
end

-- A stable text for a stored value (sorted keys), to tell whether it changed.
local function serialize(value, out)
    local kind = type(value)
    if kind == "table" then
        local keys = {}
        for k in pairs(value) do
            keys[#keys + 1] = k
        end
        table.sort(keys, function(a, b)
            if type(a) == type(b) then
                return a < b
            end
            return type(a) < type(b)
        end)
        out[#out + 1] = "{"
        for _, k in ipairs(keys) do
            out[#out + 1] = type(k) .. ":" .. tostring(k) .. "="
            serialize(value[k], out)
            out[#out + 1] = ","
        end
        out[#out + 1] = "}"
    else
        out[#out + 1] = kind .. ":" .. tostring(value)
    end
    return out
end
Logic.serialize = function(value) return table.concat(serialize(value, {})) end

-- The profile store, but a value that is the same as the one last written is not written again: every
-- write rewrites the whole state file on disk, in the game thread (test 21: the save scan wrote it every
-- 2 s although nothing had changed).
local function write_once_store(rqap)
    local written = {}
    local store = setmetatable({}, { __index = rqap })
    function store.set(key, value)
        local text = Logic.serialize(value)
        if written[key] == text then
            return
        end
        written[key] = text
        rqap.set(key, value)
    end
    return store
end

function Logic.new(rqap, game, ids, names)
    local self = setmetatable({}, Logic)
    self.rqap = write_once_store(rqap)
    self.game = game
    self.ids = ids
    self.names = names

    self.item_names = invert(ids.ITEMS)
    self.level_row_by_stage = invert(names.LEVEL)
    self.artefact_row_by_gadget = invert(names.ARTEFACT)
    self.class_row_by_name = invert(names.CLASS)
    self.random = math.random
    self.key_by_reward = invert(names.KEY_REWARD)
    self.item_by_reward = invert(names.ITEM_REWARD)
    self.quest_item_by_row = invert(names.QUEST_ITEM_ROW)
    self.filler = {}
    for _, name in ipairs(ids.COMPENDIUM_FILLER) do
        self.filler[name] = true
    end
    for _, name in ipairs(ids.PICKUP_FILLER) do
        self.filler[name] = true
    end
    -- Named items (Dominic, 2026-12-02): every card and Data Log is its own item.
    self.named = {} -- item name -> { kind = "card" | "log", row =, category = }
    for row, name in pairs(ids.DATA_LOG_ITEM or {}) do
        self.named[name] = { kind = "log", row = row }
    end
    for row, name in pairs(ids.WEAPON_CARD or {}) do
        self.named[name] = { kind = "card", row = row, category = names.COMPENDIUM.Weapons }
    end
    for row, name in pairs(ids.ENEMY_CARD or {}) do
        self.named[name] = { kind = "card", row = row, category = names.COMPENDIUM.Enemies }
    end
    for name in pairs(self.named) do
        self.filler[name] = true
    end
    -- Card row -> its check (Buddy Bot's weapon card has none).
    self.card_location = { [names.COMPENDIUM.Weapons] = {}, [names.COMPENDIUM.Enemies] = {} }
    for _, row in ipairs(ids.WEAPON_CARD_CHECK_ROWS or {}) do
        self.card_location[names.COMPENDIUM.Weapons][row] = ids.WEAPON_CARD[row]
    end
    for row, name in pairs(ids.ENEMY_CARD or {}) do
        self.card_location[names.COMPENDIUM.Enemies][row] = name
    end
    self.trap = {}
    for _, name in ipairs(ids.TRAPS or {}) do
        self.trap[name] = names.TRAP[name]
    end
    self.special_weapon = {}
    for _, name in ipairs(ids.SPECIAL_WEAPONS) do
        self.special_weapon[name] = true
    end

    self.items = {}         -- every item received, in server order (item names)
    self.counts = {}        -- item name -> how many received
    self.granting = false
    self.dirty = true -- scan the save as soon as it can be read
    self.revoke_rewards = {} -- EPermanentReward values to take back from the game
    self.revoke_after_run = {} -- the same, but only once back at the basecamp
    self.revoke_artefacts = false
    self.revoke_classes = {} -- DT_PlayerClasses rows to take back
    self.revoke_crystals = {} -- DT_Levels rows whose crystal to take back
    self.revoke_stories = {} -- data log rows found as pickups, taken back (the log is only for a Data Log item)
    self.regranted = {}      -- grants made again because the save lost them
    self.pending_splashes = {} -- { splash =, key =, tries = }: splashes that had no widget on screen yet
    self.weapon_swaps = {}   -- item -> { tries =, next_at = }: picked-up special weapons to swap
    self.camp_ticks = 0      -- ticks since the player has been at the basecamp
    self.settle_ticks = Logic.BASECAMP_SETTLE_TICKS
    self.filler_failures = {} -- item index -> failed tries to give it
    self.pending_traps = rqap.get("pending_traps") or {} -- traps received, waiting for their moment
    self.pending_filler = rqap.get("pending_filler") or {} -- { name =, tries = }: filler to give again
    -- Filler received at the basecamp that has to wait for the next stage (its popup can't show there).
    -- Test 29: it used to hold up every item behind it, so a Data Log waited behind a card.
    self.camp_waiting = rqap.get("camp_waiting") or {}
    self.grant_errors = {}    -- error message -> times it was logged
    self.verify_grants = false
    self.deathlink_pending_until = nil
    self.reported = {}      -- one-time log lines
    self.slot_data = rqap.get("slot_data") or {}
    -- DT_MetaRewards row -> what its basecamp purchase holds (kept for playing offline)
    self.basecamp_scouts = rqap.get("basecamp_scouts") or {}
    self.awarded_logs = rqap.get("awarded_logs") or {} -- data logs unlocked by an item (builds before test 35)
    self.received_logs = rqap.get("received_logs") or {} -- data logs received as items (popup only, see apply_data_log)
    self.descriptions_pending = next(self.basecamp_scouts) ~= nil
    self.description_tries = 0
    return self
end

-- Logging ------------------------------------------------------------------------------------------

function Logic:log(text)
    self.rqap.log(text)
end

function Logic:log_once(key, text)
    if not self.reported[key] then
        self.reported[key] = true
        self:log(text)
    end
end

-- On screen (Dominic, 0.3.0): items received and sent and hints (the server's lines), the connection, Wrench and
-- Power Cell amounts, the goal and DeathLink. Everything else goes to the log only.
function Logic:notify(text)
    self:log(text)
    self.game.message(text)
end

-- Connection ---------------------------------------------------------------------------------------

function Logic:connect()
    self.rqap.connect(self.ids.SLOT_DATA_KEYS)
end

function Logic:start()
    local config = self.rqap.config()
    if config.auto_connect and config.slot ~= "" and config.slot ~= "YourSlotName" then
        self:connect()
    else
        self:notify("Archipelago: not connected. Press F7 to enter the server and slot (or the console: ap_connect)")
    end
end

function Logic:option(key, default)
    local value = self.slot_data[key]
    if value == nil then
        return default
    end
    return value
end

function Logic:option_on(key)
    local value = self:option(key, 0)
    return value == true or (type(value) == "number" and value ~= 0)
end

-- Called often from the game thread: picks up what the server sent and applies it.
-- Where the time of a tick goes (main.lua logs slow ticks): part name -> ms, in order.
Logic.clock = os.clock
function Logic:lap(name)
    local now = Logic.clock()
    local parts = self.tick_parts
    if parts then
        parts[#parts + 1] = { name, (now - self.lap_at) * 1000 }
    end
    self.lap_at = now
end

function Logic:tick(now)
    self.now = now or self.now or 0
    self.tick_parts = {}
    self.lap_at = Logic.clock()
    self.tick_snapshot = nil
    local update = self.rqap.poll()
    if update then
        if update.connected then
            self.slot_data = update.slot_data or {}
            self.rqap.set("slot_data", self.slot_data)
            self:notify("Archipelago: connected")
            self.class_descriptions_done = false
            self.card_multiplier_done = false
            self:scout_basecamp()
        end
        if update.scouted then
            self:on_scouted(update.scouted)
        end
        if update.items then
            self:set_items(update.items)
        end
        for _, message in ipairs(update.messages or {}) do
            self:log(message)
            self.game.message(message)
        end
        for _, death in ipairs(update.deaths or {}) do
            self:receive_death(death, now)
        end
    end
    if self.game.ready() then
        -- Also scan now and then: not every way the game unlocks things goes through a hook.
        self.ticks_since_scan = (self.ticks_since_scan or 0) + 1
        self:lap("server")
        if self.dirty or self.ticks_since_scan >= Logic.SCAN_EVERY_TICKS then
            self.ticks_since_scan = 0
            self:scan()
            self:lap("save scan")
        end
        self.verify_grants = self.ticks_since_scan == 0
        if not self.game.in_run() and (not self.game.at_basecamp or self.game.at_basecamp()) then
            if self.camp_ticks == 0 then
                self.camp_visits = (self.camp_visits or 0) + 1
            end
            self.camp_ticks = self.camp_ticks + 1
            if self.camp_ticks >= self.settle_ticks and not self.camp_reconciled then
                self.camp_reconciled = self:reconcile_special_weapons()
            end
        else
            self.camp_ticks = 0
            self.camp_reconciled = false
        end
        self:apply_revocations()
        self:apply_save_revocations()
        self:lap("take-backs")
        self:watch_for_reset()
        self:sync_grants()
        self.quiet_grants = false -- the grants a progress reset asked for are done
        self:lap("grants")
        if not self.save_set_up and self.items_known and self:has_slot_data() then
            local snapshot = self.game.snapshot()
            if snapshot then
                self.save_set_up = true
                self:setup_save(snapshot)
            end
        end
        self:apply_one_shot_items()
        if self.game.expire_camp_popups then
            self.game.expire_camp_popups()
        end
        self:apply_pending_traps()
        self:apply_pending_filler()
        self:show_pending_splashes()
        self:lap("items and splashes")
        if self.game.in_run() then
            self:apply_upgrades()
            self:apply_weapon_swaps()
            self.was_in_run = true
            self.run_seen = true
        else
            self.stage_upgrades = nil
            if self.was_in_run then
                -- Back at the basecamp: write the class texts again in case the table was reloaded.
                self.was_in_run = false
                for value in pairs(self.revoke_after_run) do
                    if not self:owns(self.item_by_reward[value]) then
                        self.revoke_rewards[value] = true
                    end
                end
                self.revoke_after_run = {}
                -- The run's last stage (won or not) only has a rank if the run recap recorded one.
                if self.run_level then
                    -- After a boss kill the game's last rank is that stage's; after a death it is the
                    -- one before (already paid), so only the run recap may answer then.
                    local boss_won = self.boss_level == self.run_level
                    self:on_level_end(self.run_level, boss_won, self.now, not boss_won)
                    self.run_level = nil
                end
            end
        end
        -- Every arrival at the basecamp (from the menu or a run): the data tables may have been reloaded
        -- with the map (test 7: the upgrade descriptions were the game's own again, and the class
        -- texts only changed after the basecamp was entered a second time).
        local at_camp = self.game.at_basecamp and self.game.at_basecamp() or false
        if at_camp and not self.was_at_camp then
            self:log("At the basecamp: writing the table changes again")
            self:reset_table_edits()
        end
        self.was_at_camp = at_camp
        self:cancel_pickup_wrenches()
        self:watch_wrenches()
        self:apply_rank_bonus(now or 0)
        self:apply_descriptions()
        self:apply_class_descriptions()
        self:apply_card_multiplier()
        self:apply_key_pickups()
        self:lap("run and table edits")
        if self.game.patch_class_texts and not self.game.in_run() and self.ticks_since_scan == 0 then
            self.game.patch_class_texts()
            self:lap("class texts")
        end
    end
end

-- "part 1.2 ms, ..." for the parts of the last tick that took 0.5 ms or more.
function Logic:tick_parts_text()
    local listed = {}
    for _, part in ipairs(self.tick_parts or {}) do
        if part[2] >= 0.5 then
            listed[#listed + 1] = ("%s %.1f ms"):format(part[1], part[2])
        end
    end
    return #listed > 0 and table.concat(listed, ", ") or "no part over 0.5 ms"
end

-- Marks every change to a game data table as not done, so it is written again.
function Logic:reset_table_edits()
    self.class_descriptions_done = false
    self.card_multiplier_done = false
    self.key_pickups_state = nil
    self.key_pickup_tries = 0
    self.descriptions_pending = next(self.basecamp_scouts) ~= nil
    self.description_tries = 0
end

-- Basecamp board descriptions ---------------------------------------------------------------------

Logic.DESCRIPTION_RETRY_TICKS = 40

-- Basecamp purchase location id -> DT_MetaRewards row.
function Logic:basecamp_locations()
    local result = {}
    for row, entry in pairs(self.names.META_REWARD) do
        local purchases = self.ids.BASECAMP_PURCHASE[entry[1]]
        local id = purchases and self.ids.LOCATIONS[purchases[entry[2]]]
        if id then
            result[id] = row
        end
    end
    return result
end

-- Asks the server what every basecamp purchase holds. They are in every seed (scouting a location
-- the seed doesn't have would fail on the server).
function Logic:scout_basecamp()
    local list = {}
    for id in pairs(self:basecamp_locations()) do
        list[#list + 1] = id
    end
    table.sort(list)
    self.rqap.scout(list)
end

function Logic:on_scouted(scouted)
    local rows = self:basecamp_locations()
    local changed = false
    for _, entry in ipairs(scouted) do
        local row = rows[entry.location]
        if row then
            local item = entry.item_name
            if entry.own then
                item = self.item_names[entry.item] or item
            end
            if item == nil or item == "" or item:find("^Unknown") then
                item = "an item"
            end
            self.basecamp_scouts[row] = { item = item, player = entry.player_name, own = entry.own == true }
            changed = true
        end
    end
    if changed then
        self.rqap.set("basecamp_scouts", self.basecamp_scouts)
        self.descriptions_pending = true
        self.description_tries = 0
    end
end

-- The description a basecamp upgrade gets: whose item it holds. A Roboquest basecamp upgrade keeps
-- the game's own description of it under that line.
function Logic:upgrade_description(scout)
    local line = (scout.player or "Someone") .. "'s " .. scout.item
    local description = { text = line }
    if scout.own then
        local upgrade = scout.item:match("^Basecamp: (.+)$")
        local rows = upgrade and self.names.META_REWARD_ROWS[upgrade]
        if rows and rows[1] then
            description.from_row = rows[1]
        end
    end
    return description
end

-- Writes the descriptions into the game's upgrade table once it is loaded.
function Logic:apply_descriptions()
    if not self.descriptions_pending or not self.game.set_upgrade_descriptions then
        return
    end
    if self.description_tries > 0 then
        self.description_tries = self.description_tries - 1
        return
    end
    local spec = {}
    for row, scout in pairs(self.basecamp_scouts) do
        spec[row] = self:upgrade_description(scout)
    end
    local changed, problem = self.game.set_upgrade_descriptions(spec)
    if changed then
        self.descriptions_pending = false
        self:log("Basecamp upgrade descriptions now name what each upgrade holds (" .. tostring(changed) .. " changed)")
    else
        self.description_tries = Logic.DESCRIPTION_RETRY_TICKS
        self:log_once("descriptions", "Basecamp upgrade descriptions not changed yet: " .. tostring(problem))
    end
end

-- The text on locked classes in the basecamp: where in the multiworld each class is.
function Logic:class_description(class)
    local found = (self:option("class_locations", {}) or {})[class]
    if type(found) ~= "table" then
        return nil
    end
    if found.start then
        return "Your starting class"
    end
    if not found.location then
        return nil
    end
    -- Dominic (test 32): "Unlocked by <player>'s <location>", the player whose world holds the check.
    local player = found.player or self.rqap.config().slot
    return ("Unlocked by %s's %s"):format(player, found.location)
end

function Logic:apply_class_descriptions()
    if self.class_descriptions_done or not self.game.set_class_descriptions or not self:has_slot_data() then
        return
    end
    if (self.class_description_tries or 0) > 0 then
        self.class_description_tries = self.class_description_tries - 1
        return
    end
    local spec = {}
    for row, class in pairs(self.names.CLASS) do
        spec[row] = self:class_description(class)
    end
    if not next(spec) then
        self.class_descriptions_done = true -- an older seed without class_locations
        return
    end
    local changed, problem = self.game.set_class_descriptions(spec)
    if changed then
        self.class_descriptions_done = true
        self:log("Locked classes now say where they are (" .. tostring(changed) .. " changed)")
    else
        self.class_description_tries = Logic.DESCRIPTION_RETRY_TICKS
        self:log_once("class_descriptions", "Class unlock texts not changed yet: " .. tostring(problem))
    end
end

-- Cards need fewer kills: card_multiplier percent (300 = a third of the kills).
Logic.CARD_RATE_CHECK_SECONDS = 2

function Logic:apply_card_multiplier()
    if self.game.card_table_key then
        -- Tests 34-35: a new map brings a new game state with its own copy of the table, and the stage's first
        -- enemies may be set up before "Run started"; the chances are written as soon as the copy changes.
        local key = self.game.card_table_key()
        if key and key ~= self.card_table_key then
            if self.card_table_key then
                self.card_multiplier_done = false
            end
            self.card_table_key = key
        end
    end
    if self.card_multiplier_done and self.game.card_rates_intact and (self.now or 0) >= (self.next_card_rate_check or 0) then
        -- Test 34: the first stage of a run dropped no enemy cards; the table is checked every few seconds and
        -- written again as soon as the game has put its own values back.
        self.next_card_rate_check = (self.now or 0) + Logic.CARD_RATE_CHECK_SECONDS
        if self.game.card_rates_intact() == false then
            self.card_multiplier_done = false
            self:log("Enemy card chances were back to the game's own; writing them again")
        end
    end
    if self.card_multiplier_done or not self.game.set_card_multiplier or not self:has_slot_data() then
        return
    end
    if (self.card_multiplier_tries or 0) > 0 then
        self.card_multiplier_tries = self.card_multiplier_tries - 1
        return
    end
    -- Dominic (test 33): enemy drops and weapon progression are separate options; card_multiplier is the
    -- older seeds' one option for both.
    local percent = self:option("enemy_card_drop_rate", self:option("card_multiplier", 100))
    if percent == 100 then
        self.card_multiplier_done = true
        return
    end
    local changed, problem, sample = self.game.set_card_multiplier(percent)
    if problem then
        self.card_multiplier_tries = Logic.DESCRIPTION_RETRY_TICKS
        self:log_once("card_multiplier", "Card drop rates not changed yet: " .. tostring(problem))
    else
        self.card_multiplier_done = true
        self:log(("Enemy cards drop %d%% as often (%d rows changed; %s)"):format(percent, changed,
            tostring(sample or "nothing read back")))
    end
end

-- How much faster weapon cards fill up from kills, in percent (the game adds to a weapon's card per kill).
function Logic:weapon_card_percent()
    if not self:has_slot_data() then
        return 100
    end
    return self:option("weapon_card_progression", self:option("card_multiplier", 100))
end

-- Keys: the game spawns no key pickup while the player has its door, so the door lists of the key rows
-- are emptied. Until that has worked (or if it can't), a received key sends its Find check itself.
Logic.KEY_LIST_TRIES = 3
function Logic:apply_key_pickups()
    if self.key_pickups_state == "ok" or not self.game.clear_key_door_checks or not self:has_slot_data() then
        return
    end
    if (self.key_pickup_wait or 0) > 0 then
        self.key_pickup_wait = self.key_pickup_wait - 1
        return
    end
    -- Only for keys whose pickup hasn't been found: a found key's pickup should stay away.
    local rows = {}
    for item, row in pairs(self.names.KEY_ROW) do
        if not self:key_found(item) then
            rows[row] = true
        end
    end
    local changed, problem = self.game.clear_key_door_checks(rows)
    if problem then
        self.key_pickup_wait = Logic.DESCRIPTION_RETRY_TICKS
        self.key_pickup_tries = (self.key_pickup_tries or 0) + 1
        self:log_once("key_pickups", "Key door lists not emptied yet: " .. tostring(problem))
        if self.key_pickup_tries >= Logic.KEY_LIST_TRIES then
            self.key_pickups_state = "failed"
        end
    else
        self.key_pickups_state = "ok"
        self:log(("Key pickups now stay with their door open (%d rows changed)"):format(changed))
    end
end

-- True once the Find check of a key item or a quest item is done.
function Logic:key_found(item)
    local location = self.ids.LOCATIONS[self.ids.KEY_FIND[item] or self.ids.QUEST_ITEM_FIND[item] or ""]
    return location ~= nil and self.rqap.is_checked(location)
end

-- A key or quest item pickup that is in the level (both are AInteractiveKey): true if it should go (its
-- check is done, so it only gives a second splash and sound).
function Logic:key_pickup_unwanted(class)
    local item = self.names.KEY_PICKUP[class] or self.names.QUEST_ITEM_PICKUP[class]
    return item ~= nil and self:key_found(item)
end

-- An item pickup in the level (Buddy Bot): true once its check is done, so it no longer spawns.
function Logic:item_pickup_unwanted(class)
    local item = self.names.ITEM_PICKUP[class]
    local spot = self.names.CLASS_SPOT_PICKUP and self.names.CLASS_SPOT_PICKUP[class]
    local name = item and (self.ids.GADGET_FIND[item] or self.ids.QUEST[item]) or (spot and self.ids.CLASS_SPOT[spot])
    local location = name and self.ids.LOCATIONS[name]
    return location ~= nil and self.rqap.is_checked(location)
end

-- The classes item_pickup_unwanted knows (each looked up by name: FindAllOf only finds an exact class).
function Logic:watched_pickup_classes()
    local classes = {}
    for class in pairs(self.names.ITEM_PICKUP) do
        classes[#classes + 1] = class
    end
    for class in pairs(self.names.CLASS_SPOT_PICKUP or {}) do
        classes[#classes + 1] = class
    end
    table.sort(classes)
    return classes
end

-- Received items -----------------------------------------------------------------------------------

function Logic:set_items(item_ids)
    self.items_known = true
    local known = math.max(#self.items, self.rqap.get("items_applied") or 0)
    self.items = {}
    self.counts = {}
    for index, id in ipairs(item_ids) do
        local name = self.item_names[id]
        if not name then
            self:log_once("unknown_item_" .. id, "Received an unknown item id " .. id)
            name = "?"
        end
        self.items[index] = name
        self.counts[name] = (self.counts[name] or 0) + 1
    end
    -- A trap that arrives while the player is at the basecamp is ignored (Dominic, test 27). So is one that
    -- arrives before the first run since the game started (test 29: the start inventory's Stun Trap came
    -- at the connect, before the basecamp had loaded, and fired when the run began).
    local before_runs = not self.run_seen and not self.game.in_run()
    if self.trap and (before_runs or (self.game.at_basecamp and self.game.at_basecamp())) then
        local ignored = self.rqap.get("ignored_traps") or {}
        local changed = false
        for index = known + 1, #self.items do
            if self.trap[self.items[index]] then
                ignored[tostring(index)] = true
                changed = true
            end
        end
        if changed then
            self.rqap.set("ignored_traps", ignored)
        end
    end
end

function Logic:owns(item)
    return (self.counts[item] or 0) > 0
end

function Logic:crystal_count()
    return self.counts[self.ids.POWER_CRYSTAL] or 0
end

-- The stages whose crystals stand for the Power Crystals received, in the order they are given. Dominic (test 36):
-- the blue crystal always came first, so the seed shuffles the order (slot power_crystal_order); older seeds
-- and a list that doesn't name the six stages keep the fixed order.
function Logic:crystal_stages()
    local order = self.slot_data and self.slot_data.power_crystal_order
    local fixed = self.ids.POWER_CRYSTAL_STAGES
    if type(order) ~= "table" or #order ~= #fixed then
        return fixed
    end
    local known, seen = {}, {}
    for _, stage in ipairs(fixed) do
        known[stage] = true
    end
    for _, stage in ipairs(order) do
        if not known[stage] or seen[stage] then
            return fixed
        end
        seen[stage] = true
    end
    return order
end

function Logic:required_crystals()
    return self:option("required_power_crystals", self.ids.POWER_CRYSTAL_COUNT)
end

function Logic:starting_class()
    return self.names.STARTING_CLASS[self:option("starting_class", 0)] or self.ids.STARTING_CLASS
end

-- Runs fn with the unlock hooks muted. Returns fn's result, false if it raised.
function Logic:grant(fn)
    self.granting = true
    local ok, result = pcall(fn)
    self.granting = false
    self:absorb()
    self.last_wrenches = nil -- whatever the mod gave is not a pickup
    if not ok then
        -- The same error can repeat every tick (test 10: 4779 times, which slowed the game); it is
        -- logged the first few times and then every 200th.
        local message = tostring(result)
        local key = message:match("^[^\n]*")
        self.grant_errors[key] = (self.grant_errors[key] or 0) + 1
        local count = self.grant_errors[key]
        if count <= 3 or count % 200 == 0 then
            self:log("Grant failed" .. (count > 3 and (" (" .. count .. " times)") or "") .. ": " .. message)
        end
        return false
    end
    return result
end

-- Grants each permanent item once per profile. The game saves what it was given in the profile's
-- separate save, so "granted" (kept in the AP profile) stays in step with it.
-- splash = { kind, value }: the game's unlock splash to show for it, unless the game showed one itself.
-- present (optional): returns false when what was granted is no longer in the save. Test 9 crashed the
-- game 25 s after Captain Mc Slice was granted and the save never got it, yet it was marked granted. It
-- is only asked when the save is scanned, and a key is granted again once per session at most.
function Logic:grant_once(key, fn, splash, present)
    local granted = self.rqap.get("granted") or {}
    if granted[key] then
        if not (self.verify_grants and present) or self.regranted[key] or present() ~= false then
            return
        end
        self.regranted[key] = true
        self:log("Granted " .. key .. " earlier, but it is not in the save; granting it again")
        granted[key] = nil
        self.rqap.set("granted", granted)
    end
    self.splashed = {}
    if type(splash) == "function" then
        splash = splash()
    end
    if splash and splash[1] == "class" and splash[2] == self:starting_class_row() then
        splash = nil -- test 32 (Dominic): the starting class showed its unlock splash in the first run
    end
    if self.quiet_grants then
        splash = nil -- given again after a progress reset: nothing new to announce
    end
    if self:grant(fn) then
        granted[key] = true
        self.rqap.set("granted", granted)
        self:log("Granted " .. key)
        if splash and not self.splashed[splash[1] .. ":" .. tostring(splash[2])] then
            local shown = self:grant(function() return self.game.show_unlock(splash[1], splash[2]) end)
            self:log((shown and "Showed the unlock splash for " or "No unlock splash now (shown later in a run) for ") .. key)
            if not shown then
                self.pending_splashes[#self.pending_splashes + 1] = { splash = splash, key = key, tries = 0 }
            end
        end
    end
end

function Logic:forget_grant(key)
    local granted = self.rqap.get("granted") or {}
    if granted[key] then
        granted[key] = nil
        self.rqap.set("granted", granted)
    end
end

-- The seed's options are known (from this session's connection or the last one).
function Logic:has_slot_data()
    return next(self.slot_data) ~= nil
end

-- A class the player may have: the starting class or one received.
function Logic:class_allowed(row)
    local class = self.names.CLASS[row]
    return class == nil or class == self:starting_class() or self:owns("Class: " .. class)
end

-- Unlock splashes ----------------------------------------------------------------------------------

-- The game is showing its unlock splash. During a grant this is the item arriving, so the mod doesn't
-- show it again. Otherwise "hide" when it is for something the mod takes back.
function Logic:starting_class_row()
    if not self:has_slot_data() then
        return nil
    end
    return self.class_row_by_name[self:starting_class()]
end

function Logic:on_splash(kind, value)
    if self.granting then
        if kind == "story" and self.quiet_stories then
            return "hide" -- logs unlocked again after a reset of all of them
        end
        if kind == "class" and value ~= nil and value == self:starting_class_row() then
            return "hide" -- the starting class is owned from the start, nothing to announce (test 32)
        end
        self.splashed = self.splashed or {}
        self.splashed[kind .. ":" .. tostring(value)] = true
        return nil
    end
    local hide = false
    if kind == "class" then
        -- Classes only come from Archipelago, and the mod shows their splash while granting. A class spot's
        -- pickup is a check (test 36: Ranger's lost javelin showed the class splash with Ranger owned).
        hide = true
    elseif kind == "artefact" then
        local gadget = self.names.ARTEFACT[value]
        hide = gadget ~= nil and not self:owns(gadget)
    elseif kind == "reward" then
        if self.key_by_reward[value] then
            return "hide" -- a key reward is never kept; received keys show their splash on arrival
        end
        local item = self.item_by_reward[value]
        item = item and (self.names.REWARD_ITEM_NAME[item] or item)
        hide = item ~= nil and not self:owns(item)
    elseif kind == "crystal" then
        hide = not self:granted_crystal_rows()[value]
    elseif kind == "collectable" then
        hide = self.names.KEY_COLLECTABLE[value] == true
        local quest_item = self.quest_item_by_row[value]
        if quest_item and not self:owns(quest_item) then
            hide = true -- the pickup is a check; the item comes from Archipelago
        end
    elseif kind == "story" then
        -- "None" is the row a stopped unlock was handed (test 12: it was shown, with its sound). While logs are
        -- items, the game's own popup (a pickup) is hidden; received logs show theirs while granting (test 37).
        hide = value == "None" or self:logs_are_items()
    end
    return hide and "hide" or nil
end

-- First-time setup of a new save, once the seed's options are known: past the tutorial, and only
-- the classes the seed allows.
function Logic:setup_save(snapshot)
    if not self:has_slot_data() or not self.items_known then
        return
    end
    if self:option("skip_tutorial", 1) ~= 0 and self.game.tutorial_done() == false then
        local done = self:grant(function() return self.game.skip_tutorial() end)
        self:log(done and "Skipped the tutorial" or "Could not skip the tutorial")
    end
    local pending = {}
    for row in pairs((snapshot or {}).classes or {}) do
        if not self:class_allowed(row) then
            pending[row] = true
        end
    end
    if next(pending) then
        self:revoke_from_save(pending, self.game.remove_class, "class")
    end
    local current = self.game.current_class()
    if current and not self:class_allowed(current) then
        local start = self.class_row_by_name[self:starting_class()]
        self:grant(function() return self.game.select_class(start) end)
        self:log("Switched to the starting class " .. self:starting_class())
    end
end

-- Whether the save holds a value: nil when it can't be read now.
function Logic:in_save(set, key)
    -- One snapshot per verification, not one per grant (reading the whole save is not cheap).
    local snapshot = self.verify_snapshot
    if not snapshot then
        return nil
    end
    return snapshot[set][tostring(key)] == true
end

function Logic:reward_in_save(value)
    local have = self.game.has_permanent_reward(value)
    return have
end

function Logic:sync_grants()
    local game = self.game
    local names = self.names
    self.verify_snapshot = self.verify_grants and (self.tick_snapshot or game.snapshot()) or nil
    -- Grants go through the player too (its runtime copy, and the game's splash), except the ones a
    -- progress reset makes again outside a run, which the next run reads from the save.
    local announce = not (self.quiet_grants and not game.in_run())

    if not self:has_slot_data() then
        return -- the starting class isn't known yet
    end
    local start_class = self:starting_class()
    self:grant_once("class:" .. start_class, function()
        return game.unlock_class(self.class_row_by_name[start_class])
    end, nil, function() return self:in_save("classes", self.class_row_by_name[start_class]) end)
    if not self.start_spot_sent then
        -- The starting class is owned from the start, so the game never unlocks it at its spot and the
        -- spot's check could not be found (test 20: Commando; test 19: Ranger's lost javelin was gone).
        self.start_spot_sent = true
        self:check(self.ids.CLASS_SPOT[start_class])
    end

    local crystal_stages = self:crystal_stages()
    for i = 1, math.min(self:crystal_count(), #crystal_stages) do
        local level = self.level_row_by_stage[crystal_stages[i]]
        self:grant_once("crystal:" .. i, function()
            return game.add_crystal(level, announce)
        end, { "crystal", level }, function() return self:in_save("crystals", level) end)
    end

    for _, gadget in ipairs(self.ids.GADGETS) do
        if self:owns(gadget) then
            self:grant_once("gadget:" .. gadget, function()
                local row = self.artefact_row_by_gadget[gadget]
                local ok = game.unlock_artefact(row, announce)
                if names.ITEM_REWARD[gadget] then
                    ok = game.unlock_permanent_reward(names.ITEM_REWARD[gadget]) and ok
                end
                -- Equipped on arrival, like a gadget found in the game.
                if ok and not game.equip_artefact(row) then
                    self:log("Could not equip " .. gadget)
                end
                return ok
            end, { "artefact", self.artefact_row_by_gadget[gadget] },
                function() return self:in_save("artefacts", self.artefact_row_by_gadget[gadget]) end)
        end
    end

    for _, key in ipairs(self.ids.KEY_ITEMS) do
        if self:owns(key) then
            -- The door, not the key: a key in the save stops its pickup from spawning (test 5).
            -- The splash still shows the key.
            self:grant_once("door:" .. key, function()
                return game.unlock_permanent_reward(names.KEY_DOOR[key], announce)
            end, { "reward", names.KEY_REWARD[key] }, function() return self:reward_in_save(names.KEY_DOOR[key]) end)
            -- With its door open the game doesn't spawn the key's pickup either (test 6), so finding
            -- the key counts as done.
            local find = self.ids.LOCATIONS[self.ids.KEY_FIND[key]]
            if self.key_pickups_state == "failed" and find and not self.rqap.is_checked(find) then
                self:log("The " .. key .. " pickup won't appear with its door open; sending its check")
                self:check(self.ids.KEY_FIND[key])
            end
        end
    end

    for _, class in ipairs(self.ids.CLASSES) do
        if self:owns("Class: " .. class) then
            self:grant_once("class:" .. class, function()
                return game.unlock_class(self.class_row_by_name[class])
            end, { "class", self.class_row_by_name[class] },
                function() return self:in_save("classes", self.class_row_by_name[class]) end)
        end
    end

    if self:owns("Basecamp: Collector") then
        -- No splash of the mod's own: test 8 crashed the game inside OnUnlockedPermanentReward for the
        -- Collector, which has no splash.
        self:grant_once("npc:Collector", function()
            return game.unlock_permanent_reward(names.ITEM_REWARD["Collector"], announce)
        end, nil, function() return self:reward_in_save(names.ITEM_REWARD["Collector"]) end)
    end
    if self:owns("Basecamp: Burger Bill") then
        self:grant_once("npc:Burger Bill", function()
            return game.unlock_permanent_reward(names.ITEM_REWARD["Burger Bill"], announce)
        end, nil, function() return self:reward_in_save(names.ITEM_REWARD["Burger Bill"]) end)
    end
    for _, weapon in ipairs(self.ids.SPECIAL_WEAPONS) do
        if self:owns(weapon) then
            local reward = names.ITEM_REWARD[weapon]
            self:grant_once("weapon:" .. weapon, function()
                return game.unlock_permanent_reward(reward, announce)
            end, function()
                -- Test 9 crashed in the mod's own splash when the weapon was found in the same run and
                -- is the one in use (it stays in the save until the basecamp): then there is no new
                -- unlock for the game to show, so none is forced.
                if game.has_permanent_reward(reward) then
                    return nil
                end
                return { "reward", reward }
            end, function() return self:reward_in_save(reward) end)
        end
    end
    for _, item in ipairs(self.ids.QUEST_ITEMS) do
        if self:owns(item) then
            local reward = names.ITEM_REWARD[item]
            self:grant_once("quest item:" .. item, function()
                return game.unlock_permanent_reward(reward, announce)
            end, { "reward", reward }, function() return self:reward_in_save(reward) end)
            -- A collectable the save has doesn't spawn its pickup (as with keys, test 5), so the pickup's
            -- check would be out of reach.
            local find = self.ids.LOCATIONS[self.ids.QUEST_ITEM_FIND[item]]
            if find and not self.rqap.is_checked(find) and self:reward_in_save(reward) then
                self:log("The " .. item .. " pickup won't appear now that the item is here; sending its check")
                self:check(self.ids.QUEST_ITEM_FIND[item])
            end
        end
    end
    if self:owns(self.ids.ENDLESS_MODE) then
        self:grant_once("endless", function()
            return game.unlock_permanent_reward(names.ITEM_REWARD["Endless Mode"])
        end)
    end
end

-- Basecamp upgrades received from Archipelago, as DT_MetaRewards rows.
function Logic:owned_meta_rewards()
    local rows = {}
    for _, upgrade in ipairs(self.ids.BASECAMP_UPGRADES) do
        local count = self.counts["Basecamp: " .. upgrade.name] or 0
        local level_rows = self.names.META_REWARD_ROWS[upgrade.name] or {}
        for level = 1, math.min(count, upgrade.levels) do
            if level_rows[level] then
                rows[#rows + 1] = level_rows[level]
            end
        end
    end
    return rows
end

-- A stage started. Each stage spawns a new player character, and the game applies the upgrades
-- bought at the basecamp to it; the ones received from Archipelago are applied the same way.
-- EXPERIMENTAL: assumes CreateMetaReward(row, false) applies an upgrade the way the board does.
function Logic:on_stage_start(first_of_run)
    -- Test 32: cards came no faster in the runs; the data tables may be loaded again with each map, so the
    -- drop chances are written again at each stage (as the basecamp does for every table change).
    self.card_multiplier_done = false
    if self.game.remove_camp_popups then
        self.game.remove_camp_popups() -- the in-game screen has its own
    end
    if first_of_run then
        self:log("Run started")
        self.ranked_levels = {}
    elseif self.run_level and self.entered_level ~= self.run_level then
        -- A new stage of the same run: the one before it was finished (test 6: the stage-end hook
        -- never fired).
        self:on_level_end(self.run_level, nil, self.now or 0)
    end
    self.run_level = self.entered_level
    self.stage_upgrades = {}
    self.stage_started_at = self.now or 0
    self:apply_upgrades()
end

-- Applies the received basecamp upgrades this stage's character doesn't have yet (also the ones
-- that arrive during the stage).
function Logic:apply_upgrades()
    if not self.stage_upgrades then
        return
    end
    local applied = 0
    for _, row in ipairs(self:owned_meta_rewards()) do
        if not self.stage_upgrades[row] then
            self.stage_upgrades[row] = true
            if self:grant(function() return self.game.create_meta_reward(row) end) then
                applied = applied + 1
            else
                self:log("Could not apply basecamp upgrade " .. row)
            end
        end
    end
    if applied > 0 then
        self:log("Applied " .. applied .. " Archipelago basecamp upgrades")
    end
end

-- Wrench multiplier: the game adds wrenches in several ways that don't go through a hookable call,
-- so the mod watches the total during a run and adds the extra share of every increase.
function Logic:watch_wrenches()
    local percent = self:option("wrench_multiplier", 100)
    local amount = self.game.wrench_amount and self.game.wrench_amount()
    if percent == 100 or not amount or not self.game.in_run() then
        self.last_wrenches = nil
        return
    end
    local last = self.last_wrenches
    self.last_wrenches = amount
    if last and amount > last then
        local extra = math.floor((amount - last) * (percent - 100) / 100 + 0.5)
        if extra > 0 and self:grant(function() return self.game.grant_wrench(extra) end) then
            self:log(("Wrench multiplier: +%d for %d picked up"):format(extra, amount - last))
            self.last_wrenches = self.game.wrench_amount() or (amount + extra)
        end
    end
end

-- One-shot items (filler) are applied once each, in order, while a run is going.
-- Splashes of received items that could not be shown when they arrived (no splash widget on screen, e.g.
-- at the basecamp): tried again in a run every few seconds, a few times at most.
Logic.SPLASH_RETRY_SECONDS = 5
Logic.SPLASH_TRIES = 6
function Logic:show_pending_splashes()
    -- Test 32: at the basecamp too (the mod's copy of the unlock widget shows them there).
    local at_camp = self.game.at_basecamp and self.game.at_basecamp() and self.camp_ticks >= self.settle_ticks
    if #self.pending_splashes == 0 or not (self.game.in_run() or at_camp) then
        return
    end
    if self.now < (self.next_splash_try or 0) then
        return
    end
    self.next_splash_try = self.now + Logic.SPLASH_RETRY_SECONDS
    local entry = self.pending_splashes[1]
    local shown = self:grant(function() return self.game.show_unlock(entry.splash[1], entry.splash[2]) end)
    if not shown and not self.game.in_run() then
        return -- test 35: a key received at the basecamp used up its tries there and never showed in the run
    end
    entry.tries = entry.tries + 1
    if shown or entry.tries >= Logic.SPLASH_TRIES then
        table.remove(self.pending_splashes, 1)
        self:log((shown and "Showed the unlock splash for " or "Gave up on the unlock splash for ") .. entry.key)
    end
end

-- Filler that can be given at the basecamp when its splash can be seen there (Dominic, test 22).
Logic.CAMP_FILLER_SPLASH = { log = "story", card = "card" }

function Logic:apply_one_shot_items()
    -- Once a stage has started: what arrives before that waits for the start of the next run, except
    -- Data Logs and cards at the basecamp while their splash can be shown there.
    local in_stage = self.game.in_run() and self.stage_upgrades
    local at_camp = not in_stage and self.camp_ticks >= self.settle_ticks
    if not in_stage and not at_camp then
        return
    end
    if #self.camp_waiting > 0 then
        -- In a stage everything waiting is given; at the basecamp, what can show its popup by now.
        local kept = {}
        for _, name in ipairs(self.camp_waiting) do
            if in_stage or self:camp_splash_ready(name) then
                self:give_filler(name)
            else
                kept[#kept + 1] = name
            end
        end
        if #kept ~= #self.camp_waiting then
            self.camp_waiting = kept
            self.rqap.set("camp_waiting", kept)
        end
    end
    local applied = self.rqap.get("items_applied") or 0
    local start = applied
    while applied < #self.items do
        local name = self.items[applied + 1]
        local wait = false
        if at_camp and self.filler[name] then
            local ready, why = self:camp_splash_ready(name)
            if not ready then
                self:log(("%s waits for the next stage: at the basecamp %s"):format(name, tostring(why)))
                self.camp_waiting[#self.camp_waiting + 1] = name
                self.rqap.set("camp_waiting", self.camp_waiting)
                wait = true
            end
        end
        if self.trap[name] then
            if (self.rqap.get("ignored_traps") or {})[tostring(applied + 1)] then
                self:log(name .. " ignored: it arrived while at the basecamp")
            else
                -- Traps go to their own queue, so one waiting for a stage holds nothing else up.
                self.pending_traps[#self.pending_traps + 1] = name
                self.rqap.set("pending_traps", self.pending_traps)
            end
        end
        if self.filler[name] and not wait then
            self:give_filler(name)
        end
        applied = applied + 1
    end
    if applied ~= start then
        self.rqap.set("items_applied", applied)
    end
end

-- Whether a filler item's popup can show at the basecamp now (only Data Logs and cards can).
function Logic:camp_splash_ready(name)
    local named = self.named[name]
    local kind = named and Logic.CAMP_FILLER_SPLASH[named.kind]
    if not kind or not self.game.splash_ready then
        return false, "it is given in a run"
    end
    return self.game.splash_ready(kind)
end

function Logic:give_filler(name)
    if self:apply_filler(name) then
        self:log("Gave " .. name)
    else
        -- Test 24: an Enemy Card the game couldn't give yet (no missing card listed at a run's
        -- start) held up everything behind it. It is now retried on its own.
        self:log("Could not give " .. name .. " yet; trying again every " .. Logic.PENDING_RETRY_SECONDS .. " s")
        self.pending_filler[#self.pending_filler + 1] = { name = name, tries = 1 }
        self.rqap.set("pending_filler", self.pending_filler)
    end
end

-- A rarity between the seed's bounds; lower rarities are more common.
function Logic:roll_rarity()
    local low = self:option("pickup_min_rarity", 0)
    local high = math.max(low, self:option("pickup_max_rarity", 3))
    local total = 0
    for rarity = low, high do
        total = total + (Logic.RARITY_WEIGHTS[rarity] or 1)
    end
    local roll = self.random(total)
    for rarity = low, high do
        roll = roll - (Logic.RARITY_WEIGHTS[rarity] or 1)
        if roll <= 0 then
            return rarity
        end
    end
    return low
end

function Logic:apply_pending_filler()
    if #self.pending_filler == 0 or not (self.game.in_run() and self.stage_upgrades) then
        return
    end
    local now = self.now or 0
    if now < (self.next_pending_filler_at or 0) then
        return
    end
    self.next_pending_filler_at = now + Logic.PENDING_RETRY_SECONDS
    local kept = {}
    for _, entry in ipairs(self.pending_filler) do
        if self:apply_filler(entry.name) then
            self:log("Gave " .. entry.name .. " (try " .. (entry.tries + 1) .. ")")
        else
            entry.tries = entry.tries + 1
            if entry.tries < Logic.PENDING_GIVE_UP_TRIES then
                kept[#kept + 1] = entry
            elseif self.named[entry.name] and self.named[entry.name].kind == "card" then
                self:log("Could not give " .. entry.name .. " after " .. entry.tries .. " tries; giving Wrenches instead")
                self:apply_filler("Wrench")
            else
                self:log("Giving up on " .. entry.name .. " after " .. entry.tries .. " tries")
            end
        end
    end
    self.pending_filler = kept
    self.rqap.set("pending_filler", kept)
end

-- Fires the queued traps once a stage has started (one received at the basecamp never gets here).
function Logic:apply_pending_traps()
    local name = self.pending_traps[1]
    if not name then
        return
    end
    local now = self.now or 0
    if not (self.game.in_run() and self.stage_upgrades) or now < (self.stage_started_at or 0) + Logic.TRAP_SETTLE_SECONDS
        or now < (self.next_trap_at or 0) then
        return
    end
    if not self:apply_trap(name, self.trap[name]) then
        self.trap_failures = (self.trap_failures or 0) + 1
        if self.trap_failures < Logic.ITEM_GIVE_UP_TRIES then
            return
        end
        self:log("Giving up on " .. name .. " after " .. self.trap_failures .. " tries")
    end
    self.trap_failures = 0
    table.remove(self.pending_traps, 1)
    self.rqap.set("pending_traps", self.pending_traps)
    self.next_trap_at = now + Logic.TRAP_SPACING_SECONDS
end

function Logic:apply_trap(name, trap)
    local game = self.game
    if trap.corrupted then
        local row = self:grant(function() return game.give_corrupted_item() end)
        if row then
            self.corrupted_failures = 0
            self:log("Trap: " .. name .. " gave " .. tostring(row))
            self:log("Trap fired: " .. name)
            return true
        end
        -- Every corrupted item owned, or none could be rolled: a Stun Trap instead (the plan).
        self.corrupted_failures = (self.corrupted_failures or 0) + 1
        if self.corrupted_failures < Logic.ITEM_GIVE_UP_TRIES then
            return false
        end
        self.corrupted_failures = 0
        self:log("No corrupted item could be given; a Stun Trap instead")
        return self:apply_trap("Stun Trap", self.names.TRAP["Stun Trap"])
    end
    local duration = self:option("trap_duration", Logic.TRAP_DURATION)
    if self:grant(function() return game.apply_status(trap.status, duration) end) then
        self:log(("Trap: %s (status %d, %d s)"):format(name, trap.status, duration))
        self:log("Trap fired: " .. name)
        return true
    end
    return false
end

function Logic:apply_filler(name)
    local game = self.game
    if name == "Wrench" or name == "Power Cells" then
        local key = name == "Wrench" and "wrench_filler" or "power_cell_filler"
        local low = math.max(1, self:option(key .. "_minimum", Logic.FILLER_MIN))
        local high = math.max(low, self:option(key .. "_maximum", Logic.FILLER_MAX))
        local amount = self.random(low, high)
        local grant = name == "Wrench" and game.grant_wrench or game.grant_power_cells
        if self:grant(function() return grant(amount) end) then
            self:notify(("Archipelago: %d %s"):format(amount, name == "Wrench" and "Wrenches" or "Power Cells"))
            if name == "Wrench" then
                self.last_wrenches = nil -- not a pickup
            end
            return true
        end
        return false
    elseif name == "Random Item" then
        -- The rolled rarity, else a lower one; after many tries in a run, Wrenches instead.
        local low = self:option("pickup_min_rarity", 0)
        for rarity = self:roll_rarity(), low, -1 do
            if self:grant(function() return game.give_random_item(rarity) end) then
                self.item_failures = 0
                self:log("Gave a random item")
                return true
            end
        end
        self.item_failures = (self.item_failures or 0) + 1
        if self.item_failures >= Logic.ITEM_GIVE_UP_TRIES then
            self.item_failures = 0
            self:log("Could not drop a Random Item; giving Wrenches instead")
            return self:apply_filler("Wrench")
        end
        return false
    elseif self.named[name] and self.named[name].kind == "card" then
        return self:apply_card(name, self.named[name])
    elseif self.named[name] and self.named[name].kind == "log" then
        return self:apply_data_log(name, self.named[name].row)
    end
    return true
end

-- Whether a received card's notification or log's popup should wait (NOTICE_GAP_SECONDS after the game's own).
function Logic:notice_waits(heard_at, name)
    if not heard_at or not self.game.in_run() then
        return false
    end
    local left = heard_at + Logic.NOTICE_GAP_SECONDS - (self.now or 0)
    if left <= 0 then
        return false
    end
    self:log(("%s waits %.1f s: the game showed its own notification a moment ago"):format(name, left))
    return true
end

-- A "Data Log: <title>" item shows the game's data log popup, but the log is not unlocked: the game never
-- places the pickup of an unlocked log (The Oracle, test 33), and the pickup is the check. The log joins the
-- compendium when its pickup is found, which also pays its 3 wrenches (Dominic, test 34: logs stay items).
function Logic:apply_data_log(name, row)
    local game = self.game
    if self:notice_waits(self.story_heard_at, name) then
        return false
    end
    self.received_logs[row] = true
    self.rqap.set("received_logs", self.received_logs)
    if game.is_story_unlocked(row) then
        -- Test 35: the popup still shows (Historic Footsteps arrived after its pickup was found and showed nothing).
        self:log(name .. ": " .. row .. " is already unlocked")
    end
    if game.show_story_notice then
        local ok, shown, why = pcall(function()
            return self:grant(function() return game.show_story_notice(row) end)
        end)
        self:log(name .. ": " .. ((ok and shown) and "showed the data log popup" or
            ("no data log popup (" .. tostring(ok and why or shown) .. ")")) .. "; " .. row .. " joins the compendium when its pickup is found")
    end
    self:log("Given: " .. name)
    return true
end

-- Locations ----------------------------------------------------------------------------------------

function Logic:check(location_name)
    if not location_name then
        return
    end
    if location_name == self.ids.CLASS_SPOT[self:starting_class()] and self:option("starting_class_spot", 1) == 0 then
        return -- Dominic (2026-12-07): the starting class's spot is no check (older seeds have one)
    end
    local id = self.ids.LOCATIONS[location_name]
    if not id then
        self:log("Unknown location " .. location_name)
        return
    end
    if not self.rqap.is_checked(id) then
        self:log("Check: " .. location_name)
        self.rqap.check(id)
    end
end

-- Unlocks are read from the save, not from the hooks' arguments: the game replays every saved unlock
-- (achievements, permanent rewards, basecamp upgrades) each time it loads the profile. A hook only
-- marks the save as worth comparing; scan() compares it with what was seen before, and only what is
-- new in the save counts.
Logic.SNAPSHOT_KINDS = { "rewards", "artefacts", "classes", "crystals", "achievements" }

function Logic:on_permanent_reward() self:mark_dirty() end
function Logic:on_artefact() self:mark_dirty() end
function Logic:on_class() self:mark_dirty() end
function Logic:on_crystal() self:mark_dirty() end
function Logic:on_achievement() self:mark_dirty() end

function Logic:mark_dirty()
    if not self.granting then
        self.dirty = true
    end
end

-- Compares the save with the last snapshot and handles what is new. The first snapshot of a profile
-- is the baseline: whatever a fresh save starts with is not a check.
function Logic:scan()
    local snapshot = self.game.snapshot()
    if not snapshot then
        return false
    end
    self.tick_snapshot = snapshot -- the grant check in this tick reads the same save
    self.dirty = false
    local seen = self.rqap.get("seen")
    if seen and self.save_set_up and Logic.looks_reset(seen, snapshot) then
        self:on_save_reset("the save lost almost every unlock")
        return true
    end
    if seen then
        local handlers = {
            rewards = function(key) self:process_permanent_reward(tonumber(key)) end,
            artefacts = function(key) self:process_artefact(key) end,
            classes = function(key) self:process_class(key) end,
            crystals = function(key) self:process_crystal(key) end,
            achievements = function(key) self:process_achievement(key) end,
        }
        for _, kind in ipairs(Logic.SNAPSHOT_KINDS) do
            local before = seen[kind] or {}
            for _, key in ipairs(sorted_keys(snapshot[kind] or {})) do
                if not before[key] then
                    handlers[kind](key)
                end
            end
        end
    else
        self:log("Recorded the save's starting unlocks")
    end
    self.rqap.set("seen", snapshot)
    self:scan_weapon_cards()
    self:scan_boss_cards()
    return true
end

-- More new weapon cards in one scan than a player can earn in a few seconds: taken as the game's
-- answer changing (a profile loading), not as cards earned.
Logic.MAX_NEW_WEAPON_CARDS = 10

-- Test 26: weapon cards are earned by kills with the weapon, inside the game's own code, so no hook on
-- the game instance sees them. The compendium is compared with the last scan instead; a card the mod
-- gave (received from Archipelago) doesn't count. The first answer of a profile is the baseline.
function Logic:scan_weapon_cards()
    if not self.game.owned_cards then
        return
    end
    local owned = self.game.owned_cards(self.names.COMPENDIUM.Weapons)
    if not owned then
        return
    end
    local seen = self.rqap.get("seen_weapon_cards")
    local count = 0
    for _ in pairs(owned) do count = count + 1 end
    if not seen then
        self:log(("Recorded the weapon cards the save starts with (%d)"):format(count))
        self.rqap.set("seen_weapon_cards", owned)
        return
    end
    local new = {}
    for _, row in ipairs(sorted_keys(owned)) do
        if not seen[row] then
            new[#new + 1] = row
        end
    end
    if #new == 0 then
        return
    end
    if #new > Logic.MAX_NEW_WEAPON_CARDS then
        self:log(("%d new weapon cards at once (%d owned); taken as the new baseline, not as checks"):format(#new, count))
    else
        for _, row in ipairs(new) do
            self:on_weapon_card(row, "save scan")
        end
    end
    self.rqap.set("seen_weapon_cards", owned)
end

-- A weapon card the player earned (seen by the weapon widget's listener, or by the save scan).
function Logic:on_weapon_card(row, source)
    if self.granting or not row or row == "" or row == "None" then
        return
    end
    if (self.rqap.get("weapon_cards") or {})[row] then
        return
    end
    if self.card_notice == row then
        return -- the notification of a received card, not a card earned (test 32)
    end
    self:log(("Weapon card earned: %s (%s)"):format(row, source or "weapon widget"))
    if source == nil then
        self.card_heard_at = self.now -- the game shows its notification (the save scan's source shows none)
    end
    self:record_card(row, self.names.COMPENDIUM.Weapons)
end

-- Takes the save as it is now as seen, without checks (after the mod changed it itself).
function Logic:absorb()
    local snapshot = self.game.snapshot()
    if snapshot and self.rqap.get("seen") then
        self.rqap.set("seen", snapshot)
    end
end

function Logic:process_permanent_reward(value)
    local name = self.names.PERMANENT_REWARD_NAME[value] or tostring(value)
    self:log("New permanent reward " .. name .. " (" .. value .. ")")

    local key = self.key_by_reward[value]
    if key then
        -- Picking up a key is a check; the key reward never stays (received keys open their door).
        self:check(self.ids.KEY_FIND[key])
        self.revoke_rewards[value] = true
    end
    local item = self.item_by_reward[value]
    if item then
        self:check(self.ids.GADGET_FIND[item] or self.ids.QUEST_ITEM_FIND[item])
        if not self:owns(self.names.REWARD_ITEM_NAME[item] or item) then
            if self.names.SWAP_WEAPON[item] and self.game.in_run() then
                self.weapon_swaps[item] = { tries = 0, next_at = 0 }
            end
            if self.special_weapon[item] and self.game.in_run() then
                -- Test 6: while Buddy Bot is around the game grants his reward again every few seconds,
                -- so taking it back in the run loops. It is taken back at the basecamp instead.
                self.revoke_after_run[value] = true
            else
                self.revoke_rewards[value] = true
            end
        end
    end
    local quest = self.names.QUEST_REWARD[value]
    if quest then
        self:check(self.ids.QUEST[quest])
    end
    local spot_class = self.names.CLASS_SPOT_REWARD[value]
    if spot_class then
        -- The spot's pickup was taken, or the game marked the spot done because the class is owned
        -- (then the pickup no longer spawns, so the check would be out of reach otherwise).
        self:check(self.ids.CLASS_SPOT[spot_class])
    end
end

-- Test 37: Buddy Bot's reward, held back until the basecamp (revoke_after_run), stayed when the game was closed
-- during the run: the list only lives in memory, and the next session took the save as it found it. Once
-- the basecamp has settled, each special weapon's reward in the save is checked against the items received.
function Logic:reconcile_special_weapons()
    if not (self.items_known and self:has_slot_data()) or not self.game.has_permanent_reward then
        return false
    end
    for value, item in pairs(self.item_by_reward) do
        if self.special_weapon[item] and not self:owns(self.names.REWARD_ITEM_NAME[item] or item)
            and self.game.has_permanent_reward(value) then
            self:log(("%s's reward (%s) is in the save but the item wasn't received; taking it back"):format(item,
                tostring(value)))
            self.revoke_rewards[value] = true
        end
    end
    return true
end

-- Special weapons picked up before Archipelago sent them: swapped for a random weapon (the check is
-- sent by the reward). Tried every second until the weapon is in the player's hands.
Logic.SWAP_TRIES = 15
function Logic:apply_weapon_swaps()
    for item, swap in pairs(self.weapon_swaps) do
        if self:owns(item) then
            self.weapon_swaps[item] = nil
        elseif self.now >= swap.next_at then
            local row = self.game.swap_weapon(self.names.SWAP_WEAPON[item], self.names.SWAP_EXCLUDED_WEAPONS,
                self.random)
            if row then
                self.weapon_swaps[item] = nil
                self:log(("%s comes from Archipelago, swapped for a %s"):format(item, row))
                if self.game.rescan_pickups then
                    self.game.rescan_pickups()
                end
            else
                swap.tries = swap.tries + 1
                swap.next_at = self.now + 1
                if swap.tries >= Logic.SWAP_TRIES then
                    self.weapon_swaps[item] = nil
                    self:log(("Could not swap %s for another weapon (%s)"):format(item,
                        row == false and "the swap failed" or "not in the player's hands"))
                end
            end
        end
    end
end

function Logic:process_artefact(row)
    local gadget = self.names.ARTEFACT[row]
    self:log("New gadget " .. tostring(row))
    if not gadget then
        return
    end
    self:check(self.ids.GADGET_FIND[gadget])
    if not self:owns(gadget) then
        self:check(self.ids.QUEST[self.names.ARTEFACT_QUEST[row]])
        self.revoke_artefacts = true
    end
end

function Logic:process_class(row)
    local class = self.names.CLASS[row]
    self:log("New class " .. tostring(row))
    if class then
        self:check(self.ids.CLASS_SPOT[class])
        if not self:class_allowed(row) then
            self.revoke_classes[row] = true
        end
    end
end

function Logic:process_crystal(level_row)
    local stage = self.names.LEVEL[level_row]
    self:log("New power crystal of " .. tostring(level_row))
    if stage then
        self:check(self.ids.CRYSTAL_BY_STAGE[stage])
    end
    if not self:granted_crystal_rows()[level_row] then
        self.revoke_crystals[level_row] = true
    end
end

-- The game's crystals stand for the Power Crystals received: the first N stages' crystals (in the seed's
-- order) for N received, so the game's own count matches.
function Logic:granted_crystal_rows()
    local rows = {}
    local crystal_stages = self:crystal_stages()
    for i = 1, math.min(self:crystal_count(), #crystal_stages) do
        rows[self.level_row_by_stage[crystal_stages[i]]] = true
    end
    return rows
end

-- Dominic (2026-12-07): one option per kind of card ("weapon" or "enemy"), weapon_cards and enemy_cards, makes
-- that kind both items and checks. Older seeds have Card Checks (both kinds checks) and Card Filler (both items).
function Logic:card_kind_option(kind)
    local value = self.slot_data and self.slot_data[kind .. "_cards"]
    if value == nil then
        return nil
    end
    return tonumber(value) ~= 0 and value ~= false
end

function Logic:card_checks_on(kind)
    local own = self:card_kind_option(kind)
    if own ~= nil then
        return own
    end
    return self:option("card_checks", 0) ~= 0
end

-- Whether cards of the kind are Archipelago items (seeds before test 35: Card Filler on). Dominic (test 34):
-- cards are checks only, and a card found in the game shows its own notification.
function Logic:cards_are_items(kind)
    local own = self:card_kind_option(kind)
    if own ~= nil then
        return own
    end
    return self:option("card_items", 1) ~= 0 and self:option("card_filler", 0) ~= 0
end

-- Dominic (test 37): while cards and logs are Archipelago items, only a received one shows its notification; a
-- card found or earned, or a log picked up, is a check and shows nothing. kind: "weapon" or "enemy".
function Logic:hides_found_cards(kind)
    return self:card_checks_on(kind) and self:cards_are_items(kind)
end

function Logic:logs_are_items()
    return self:option("data_log_checks", 0) ~= 0
end

-- A data log pickup's unlock: its check. The game unlocks the log as usual, with its popup and its 3 wrenches
-- (test 35 build: a received log only shows its popup, so the pickup is what unlocks it). Never "block" now.
function Logic:on_story(row)
    if self.granting then
        return
    end
    if self.awarded_logs[row] and not (self.game.in_run() and self.stage_upgrades) then
        return -- the game replays unlocked logs at the basecamp; that isn't finding the pickup
    end
    if self.awarded_logs[row] then
        self:log("Found the pickup of a data log that was already awarded: " .. row)
    end
    self:check(self.ids.DATA_LOG[row])
    if self:logs_are_items() then
        return "quiet" -- the log unlocks as in the game, without its popup (Dominic, test 37)
    end
    self.story_heard_at = self.now
    return nil
end

-- Test 15: a data log pays 3 wrenches when its pickup is grabbed and 3 more when the log arrives as an
-- item. The pickup is only a check, so the wrenches it paid are taken back (up to what came in right after it).
function Logic:cancel_pickup_wrenches()
    local pending = self.pickup_wrenches
    if not pending then
        return
    end
    if (self.now or 0) > pending.until_at or not pending.base then
        self.pickup_wrenches = nil
        return
    end
    local amount = self.game.wrench_amount and self.game.wrench_amount()
    if not amount or amount <= pending.base then
        return -- not paid yet
    end
    self.pickup_wrenches = nil
    local owed = math.min(amount - pending.base, DATA_LOG_WRENCHES)
    if self:grant(function() return self.game.take_wrenches(owed) end) then
        self:log(("Took back the %d wrenches of a data log pickup (the log pays them when it arrives)"):format(owed))
        self.last_wrenches = nil -- not a pickup
    end
end

-- The unlock of a log could not be stopped: it is taken back at the basecamp instead.
function Logic:story_block_failed(row)
    self:log("The unlock of data log " .. row .. " was not stopped; it will be taken back at the basecamp")
    self.no_story_block = true -- the next ones are taken back the same way
    self.revoke_stories[row] = true
end

-- A data log pickup that should be in the level although its log is unlocked: the log was received from
-- Archipelago and its pickup check isn't done (Dominic, test 29: "Judged" was received, so the pickup set up
-- in the next stage saw its log unlocked and hid itself, and the check was out of reach).
function Logic:story_pickup_wanted_back(row)
    local location = self.ids.DATA_LOG[row]
    if not location or self:option("data_log_checks", 0) == 0 or not self.awarded_logs[row] then
        return false
    end
    local id = self.ids.LOCATIONS[location]
    return id ~= nil and not self.rqap.is_checked(id)
end

-- A data log pickup that is in the level: true if it should go. Its check is done and the log was not
-- sent from Archipelago (a log that was sent keeps its pickup until the pickup is found).
function Logic:story_pickup_unwanted(row)
    local location = self.ids.DATA_LOG[row]
    if not location or self:option("data_log_checks", 0) == 0 or self.awarded_logs[row] then
        return false
    end
    local id = self.ids.LOCATIONS[location]
    return id ~= nil and self.rqap.is_checked(id)
end

function Logic:on_level(level_row)
    local stage = self.names.LEVEL[level_row]
    if not stage then
        self:log_once("level_" .. tostring(level_row), "Entered level " .. tostring(level_row) .. " (not a stage the mod knows)")
        return
    end
    self.entered_level = level_row
    self:check(self.ids.STAGE_ENTRY[stage])
end

-- A stage ended; its rank is looked up from tick a moment later. Each stage of a run counts once,
-- however many ways its end is noticed. recap_only: only the run recap's rank for that stage counts
-- (the game's "last rank" would be an earlier stage's).
function Logic:on_level_end(level_row, boss_stage, now, recap_only)
    if not level_row or level_row == "None" then
        return
    end
    self.ranked_levels = self.ranked_levels or {}
    if self.ranked_levels[level_row] then
        return
    end
    self.ranked_levels[level_row] = true
    self.pending_rank = {
        level = level_row, boss = boss_stage or self.boss_level == level_row, at = now, recap_only = recap_only,
    }
    self.boss_level = nil
end

-- Bonus wrenches for an S or A rank, doubled on a stage with a boss.
function Logic:apply_rank_bonus(now)
    local pending = self.pending_rank
    if not pending or pending.done or now - pending.at < Logic.RANK_DELAY then
        return
    end
    local rank, source = self.game.stage_rank(pending.level, pending.recap_only)
    if rank == nil then
        if now - pending.at > Logic.RANK_GIVE_UP then
            pending.done = true
            self:log("No rank found for " .. tostring(pending.level))
        end
        return
    end
    pending.done = true
    local name = Logic.RANK_NAMES[rank] or tostring(rank)
    self:log(("Stage %s finished with rank %s (%s)%s"):format(tostring(pending.level), name, tostring(source),
        pending.boss and ", boss stage" or ""))
    local bonus = 0
    if rank == 0 then
        bonus = self:option("s_rank_wrenches", 0)
    elseif rank == 1 then
        bonus = self:option("a_rank_wrenches", 0)
    end
    if pending.boss then
        bonus = bonus * 2
    end
    if bonus > 0 and self:grant(function() return self.game.grant_wrench(bonus) end) then
        self:notify(("%s rank: %d bonus Wrenches"):format(name, bonus))
        self.last_wrenches = nil -- not a pickup
    end
end

function Logic:on_boss_killed(level_row)
    self.boss_level = level_row
    local stage = self.names.LEVEL[level_row]
    self:log("Boss defeated in " .. tostring(level_row))
    if self:bosses_by_card() then
        self.dirty = true -- the boss's card is the check: the save scan looks for it
    elseif stage then
        self:check(self.ids.BOSS_BY_STAGE[stage])
    end
    local bonus = self:option("boss_wrench_bonus", 0)
    if bonus > 0 and self:grant(function() return self.game.grant_wrench(bonus) end) then
        self:notify(("Boss bonus: %d Wrenches"):format(bonus))
        self.last_wrenches = nil -- not a pickup
    end
end

-- Whether the game may apply a basecamp upgrade's effect: only the upgrades received from
-- Archipelago (test 5: buying Bazaar Bob and Smithing Joe brought them to the basecamp). Rows the
-- mod doesn't know (board markers) are left alone.
function Logic:allow_meta_reward(row)
    if self.granting or not self:has_slot_data() or not self.items_known then
        return true
    end
    if self.names.GADGET_BUNDLE[row] or self.names.OFF_BOARD_META_REWARD[row] then
        return false -- off the board: the gadgets are items of their own, the rest aren't in the world
    end
    if not self.names.META_REWARD[row] then
        return true
    end
    for _, owned in ipairs(self:owned_meta_rewards()) do
        if owned == row then
            return true
        end
    end
    return false
end

function Logic:on_meta_reward(row, just_bought)
    if self.granting or not just_bought then
        return
    end
    local entry = self.names.META_REWARD[row]
    if entry then
        -- Progressive (Dominic, test 22): any tier bought sends the upgrade's lowest tier not sent yet, so
        -- a later tier's check can't come first.
        local purchases = self.ids.BASECAMP_PURCHASE[entry[1]] or {}
        local location = purchases[entry[2]]
        for _, name in ipairs(purchases) do
            local id = self.ids.LOCATIONS[name]
            if id and not self.rqap.is_checked(id) then
                location = name
                break
            end
        end
        self:check(location)
        self:log_once("meta_" .. row, "Bought basecamp upgrade " .. row .. "; its effect comes from Archipelago instead")
        return
    end
    self:log("Bought unknown basecamp upgrade " .. tostring(row))
end

function Logic:process_achievement(game_id)
    self:log("New achievement " .. tostring(game_id))
    for location, id in pairs(self:option("achievement_ids", {})) do
        if id == game_id then
            self:check(location)
        end
    end
end

-- A card in the compendium, found or received: with Card Checks on, its own check (Dominic, 2026-12-02:
-- every card is its own check; a received card can't be found any more, so it sends its check too).
function Logic:record_card(card, category)
    local kind
    if category == self.names.COMPENDIUM.Weapons then
        kind = "weapon"
    elseif category == self.names.COMPENDIUM.Enemies then
        kind = "enemy"
    else
        return
    end
    local cards = self.rqap.get(kind .. "_cards") or {}
    if not cards[card] then
        cards[card] = true
        self.rqap.set(kind .. "_cards", cards)
    end
    if not self:card_checks_on(kind) then
        return -- test 17: card checks were sent with the card checks off
    end
    local location = self.card_location[category][card]
    if location then
        self:check(location)
    else
        self:log_once("no_card_check_" .. tostring(card), "The card " .. tostring(card) .. " has no check")
    end
end

-- Returns "hide" when the game's card notification should not show: when cards are also items, a card
-- found in the game is only a check sent to Archipelago (test 19: found cards were announced, received ones
-- were not; Dominic wanted it the other way round). With cards checks only (test 34), it shows.
function Logic:on_card(card, category)
    if self.granting then
        return "show" -- a card the mod gives is recorded by apply_card
    end
    self:log(("Card found: %s (category %s)"):format(tostring(card), tostring(category)))
    self:record_card(card, category)
    if category == self.names.COMPENDIUM.Enemies and self.names.BOSS_CARD[card] then
        self:on_boss_card(card)
    end
    local kind = (category == self.names.COMPENDIUM.Weapons and "weapon")
        or (category == self.names.COMPENDIUM.Enemies and "enemy") or nil
    if kind and self:hides_found_cards(kind) then
        return "hide"
    end
    self.card_heard_at = self.now
    return "show"
end

-- A boss's enemy card: the game drops it when the boss is beaten for the first time, so it is the boss
-- check of the stage it drops in (the boss's death is the other way the check is sent).
function Logic:on_boss_card(card)
    local level = self.game.current_level()
    local stage = level and self.names.LEVEL[level]
    self:log(("Boss card %s looted in %s"):format(tostring(card), tostring(level)))
    if self:bosses_by_card() then
        self:check(self.ids.BOSS_BY_CARD[card])
    elseif stage and self.ids.BOSS_BY_STAGE[stage] then
        self:check(self.ids.BOSS_BY_STAGE[stage])
    end
end

-- Dominic (test 37): Oasis, Quarry and the Ruins draw their boss from one pool, so boss checks are one per boss
-- (slot boss_by_card; older seeds have one per stage). A boss's card drops the first time it is beaten and is
-- never an Archipelago item, so a boss card that is new in the compendium is that boss's check. The first
-- answer of a profile is the baseline.
function Logic:bosses_by_card()
    return self:option("boss_by_card", 0) ~= 0
end

function Logic:scan_boss_cards()
    if not self:bosses_by_card() or not self.game.card_owned or not self.ids.BOSS_BY_CARD then
        return
    end
    local owned = {}
    for row in pairs(self.ids.BOSS_BY_CARD) do
        if self.game.card_owned(row, self.names.COMPENDIUM.Enemies) == true then
            owned[row] = true
        end
    end
    local seen = self.rqap.get("seen_boss_cards")
    if not seen then
        self.rqap.set("seen_boss_cards", owned)
        return
    end
    local changed = false
    for _, row in ipairs(sorted_keys(owned)) do
        if not seen[row] then
            changed = true
            self:log("Boss card " .. row .. " is in the compendium now")
            self:check(self.ids.BOSS_BY_CARD[row])
        end
    end
    if changed then
        self.rqap.set("seen_boss_cards", owned)
    end
end

-- Dominic (test 29): an item received from Archipelago never counts as a check (received cards were
-- sending their own card checks, which set off chains). A received card is noted (for the log and the
-- state file) but not unlocked, see apply_card.
function Logic:note_received_card(card, category)
    local kind = category == self.names.COMPENDIUM.Weapons and "weapon" or "enemy"
    local key = "received_" .. kind .. "_cards"
    local cards = self.rqap.get(key) or {}
    if not cards[card] then
        cards[card] = true
        self.rqap.set(key, cards)
    end
end

-- A "<name> Card" item (Dominic, test 29: "Notify until found"): the game's card notification shows, but the
-- card is not put in the compendium. The game only drops cards the player doesn't have, so an unlocked card
-- could never be found again and its check would be out of reach. Found or earned later, it is a check.
function Logic:apply_card(name, card)
    local game = self.game
    local owned = game.card_owned and game.card_owned(card.row, card.category)
    if not owned and self:notice_waits(self.card_heard_at, name) then
        return false
    end
    self:note_received_card(card.row, card.category)
    if owned then
        self:log(name .. ": " .. card.row .. " is already in the compendium")
    else
        local shown, why = false, "no way to show it"
        if game.show_card_notice then
            -- Test 32: the notification is the compendium delegate's listeners called directly, and one of
            -- them is the weapon widget the mod watches for earned weapon cards, so each received weapon
            -- card read as earned and sent its own check (item chains). While it shows, that isn't a card.
            self.card_notice = card.row
            local ok, a, b = pcall(game.show_card_notice, card.row, card.category)
            self.card_notice = nil
            if ok then
                shown, why = a, b
            else
                why = tostring(a)
            end
        end
        self:log(name .. ": notification " .. (shown and "shown" or ("not shown: " .. tostring(why)))
            .. "; the card joins the compendium once it is found")
    end
    self:log("Given: " .. name)
    return true
end

-- Goal ---------------------------------------------------------------------------------------------

-- goal: 0 Power Crystals, 1 Classes, 2 both.
function Logic:classes_goal()
    local goal = self:option("goal", 0)
    return goal == 1 or goal == 2
end

function Logic:crystals_goal()
    local goal = self:option("goal", 0)
    return goal == 0 or goal == 2
end

-- Whether a win on the current difficulty counts, and the difficulty's row name.
function Logic:difficulty_counts()
    local rows = self.ids.DIFFICULTY_ROWS
    local need = self:option("required_difficulty", 0)
    local current = self.game.current_difficulty()
    if need <= 0 then
        return true, current
    end
    for i, row in ipairs(rows) do
        if row == current then
            return i - 1 >= need, current
        end
    end
    -- Better a win that counts by mistake than one the player can't get counted.
    self:log("Unknown difficulty " .. tostring(current) .. "; counting the win")
    return true, current
end

function Logic:won_classes()
    local won = self.rqap.get("won_classes") or {}
    local count = 0
    for _ in pairs(won) do
        count = count + 1
    end
    return won, count
end

function Logic:reach_goal()
    if not self.rqap.goal_done() then
        self:notify("Archipelago: goal complete!")
    end
    self.rqap.goal()
end

function Logic:on_end_game(victory)
    if not victory then
        return
    end
    local counts, difficulty = self:difficulty_counts()
    self:log("Final boss beaten on " .. tostring(difficulty))
    if not counts then
        local need = self.ids.DIFFICULTY_ROWS[self:option("required_difficulty", 0) + 1]
        self:notify(("Archipelago: this win was on %s; the goal needs %s or harder."):format(
            self.names.DIFFICULTY[difficulty] or tostring(difficulty), self.names.DIFFICULTY[need] or tostring(need)))
        return
    end
    local have_crystals, need_crystals = self:crystal_count(), self:required_crystals()
    local crystals_ok = not self:crystals_goal() or have_crystals >= need_crystals
    if self:classes_goal() then
        -- Every win counts for its class, with or without the crystals.
        local row = self.game.current_class()
        local class = row and self.names.CLASS[row]
        local won = self:won_classes()
        if class and not won[class] then
            won[class] = true
            self.rqap.set("won_classes", won)
        end
        local _, have = self:won_classes()
        local need = self:option("required_classes", 1)
        if have >= need and crystals_ok then
            self:reach_goal()
        elseif have >= need then
            self:notify(("Archipelago: %d of %d classes done, but you hold %d of %d Power Crystals. Find the rest and win again."):format(
                have, need, have_crystals, need_crystals))
        else
            self:notify(("Archipelago: won as %s. %d of %d classes done; win with another class."):format(
                class or tostring(row), have, need))
        end
        return
    end
    if crystals_ok then
        self:reach_goal()
    else
        self:notify(("Archipelago: final boss beaten, but you hold %d of %d Power Crystals. Find the rest and win again."):format(have_crystals, need_crystals))
    end
end

-- DeathLink ----------------------------------------------------------------------------------------

function Logic:receive_death(death, now)
    if not self:option_on("death_link") then
        return
    end
    self:notify(("DeathLink: %s died%s"):format(death.source or "someone",
        (death.cause and death.cause ~= "") and (" (" .. death.cause .. ")") or ""))
    if self.game.in_run() then
        -- The death this causes is not sent back. The window is long enough for a death that waits for the
        -- game's death animation; after a DeathLink the run is over, so no death of the player's own falls in it.
        self.deathlink_pending_until = (now or 0) + Logic.DEATHLINK_ECHO_SECONDS
        self:grant(function() return self.game.kill_player() end)
    end
end

function Logic:on_local_death(now)
    self:log("Died")
    if self.deathlink_pending_until and (now or 0) <= self.deathlink_pending_until then
        -- This death came from a DeathLink; don't send it back.
        self.deathlink_pending_until = nil
        return
    end
    if self:option_on("death_link") then
        self.rqap.death("Roboquest: " .. self.rqap.config().slot .. " was destroyed")
        self:log("DeathLink sent")
    end
end

-- Taking back vanilla unlocks ----------------------------------------------------------------------

-- Run from tick, outside the game's own unlock call.
function Logic:apply_revocations()
    local game = self.game
    if next(self.revoke_rewards) then
        local remove = self.revoke_rewards
        self.revoke_rewards = {}
        local taken = self:grant(function()
            local keep = {}
            for value = 0, self.names.PERMANENT_REWARD_MAX do
                if not remove[value] and game.has_permanent_reward(value) then
                    keep[#keep + 1] = value
                end
            end
            if not game.clear_permanent_rewards() then
                return false
            end
            for _, value in ipairs(keep) do
                game.unlock_permanent_reward(value)
            end
            -- The level in progress has the player's own copy (test 4: a taken-back key stayed in
            -- the inventory until the basecamp).
            if game.remove_player_reward then
                for value in pairs(remove) do
                    game.remove_player_reward(value)
                end
            end
            -- Test 29 (Dominic): a picked-up key also stayed in the run's key display, which only adds
            -- entries when a reward is unlocked; the key's entry is taken off it (test 30).
            local key_rows = {}
            for value in pairs(remove) do
                local key = self.key_by_reward[value]
                if key and self.names.KEY_ROW[key] then
                    key_rows[#key_rows + 1] = self.names.KEY_ROW[key]
                end
            end
            if #key_rows > 0 and game.refresh_collectables then
                game.refresh_collectables(key_rows)
            end
            return true
        end)
        for value in pairs(remove) do
            local name = self.names.PERMANENT_REWARD_NAME[value] or tostring(value)
            if taken then
                self:log("Took back " .. name .. "; it comes from Archipelago")
            else
                self:log("Could not take back " .. name)
            end
        end
    end
    if self.revoke_artefacts then
        self.revoke_artefacts = false
        local taken = self:grant(function()
            local equipped = {}
            for _, gadget in ipairs(self.ids.GADGETS) do
                local row = self.artefact_row_by_gadget[gadget]
                equipped[row] = self:owns(gadget) and game.is_equipped(row)
            end
            -- A gadget picked up in a level is equipped at once; take it off the player too.
            if game.unequip_artefact then
                for _, gadget in ipairs(self.ids.GADGETS) do
                    local row = self.artefact_row_by_gadget[gadget]
                    if not self:owns(gadget) then
                        game.unequip_artefact(row)
                    end
                end
            end
            if not game.reset_artefacts() then
                return false
            end
            for _, gadget in ipairs(self.ids.GADGETS) do
                if self:owns(gadget) then
                    local row = self.artefact_row_by_gadget[gadget]
                    game.unlock_artefact(row)
                    if equipped[row] then
                        game.equip_artefact(row)
                    end
                end
            end
            return true
        end)
        self:log(taken and "Took back gadgets the game unlocked on its own; they come from Archipelago"
            or "Could not take back gadgets the game unlocked on its own")
    end
end

-- Classes and crystals the game unlocked on its own: removed from the save.
function Logic:revoke_from_save(pending, remove, what)
    for _, row in ipairs(sorted_keys(pending)) do
        local taken = self:grant(function() return remove(row) end)
        self:log((taken and "Took back " or "Could not take back ") .. what .. " " .. row .. "; it comes from Archipelago")
        if taken and what == "class" and self.names.CLASS[row] then
            -- If it was granted before (e.g. as the default starting class), grant it again when received.
            self:forget_grant("class:" .. self.names.CLASS[row])
        end
    end
end

function Logic:apply_save_revocations()
    if next(self.revoke_classes) then
        local pending = self.revoke_classes
        self.revoke_classes = {}
        self:revoke_from_save(pending, self.game.remove_class, "class")
    end
    if next(self.revoke_stories) and not self.game.in_run() and self.camp_ticks >= self.settle_ticks then
        -- At the basecamp only (see A.reset_stories), once it has settled: test 11 crashed when the reset
        -- and the unlock came in the first frame of the basecamp, while the player and HUD were loading.
        -- Clear the logs and unlock the awarded ones again.
        local keep = {}
        for row in pairs(self.awarded_logs) do
            keep[#keep + 1] = row
        end
        table.sort(keep)
        local pending = self.revoke_stories
        self.revoke_stories = {}
        self.quiet_stories = true
        local reset = self:grant(function() return self.game.reset_stories(keep) end)
        self.quiet_stories = false
        for _, row in ipairs(sorted_keys(pending)) do
            self:log((reset and "Took back" or "Could not take back") .. " data log " .. row .. "; it comes from Archipelago")
        end
    end
    if next(self.revoke_crystals) then
        local pending = self.revoke_crystals
        self.revoke_crystals = {}
        self:revoke_from_save(pending, self.game.remove_crystal, "the Power Crystal of")
    end
end

-- Console helpers ----------------------------------------------------------------------------------

function Logic:status_text()
    local config = self.rqap.config()
    local progress
    local parts = {}
    if self:classes_goal() then
        local _, have = self:won_classes()
        parts[#parts + 1] = ("%d/%d classes won"):format(have, self:option("required_classes", 1))
    end
    if self:crystals_goal() then
        parts[#parts + 1] = ("%d/%d Power Crystals"):format(self:crystal_count(), self:required_crystals())
    end
    progress = table.concat(parts, ", ")
    return ("Archipelago %s: %s as %s on %s, %d items, %s, goal %s"):format(
        self.rqap.version, self.rqap.status(), config.slot ~= "" and config.slot or "(no slot)", config.server,
        #self.items, progress, self.rqap.goal_done() and "done" or "not done")
        .. (", %s, level %s"):format(self.game.in_run() and "in a run" or "not in a run", tostring(self.game.current_level()))
end

-- Progress reset in the game's settings (Dominic, 2026-12-09): the game starts its save over, in the AP
-- profile's separate save while the mod runs (the normal save is not touched). The mod then sets the fresh
-- save up as at the start of a seed: the tutorial skipped, the starting class, every received item given
-- again (without their splashes). Checks stay sent, and Wrenches, Power Cells and other one-time filler
-- are not given twice. A reset shows as the tutorial no longer being done, or the save losing almost every
-- unlock at once.
Logic.RESET_MIN_UNLOCKS = 4
Logic.RESET_TICKS = 4 -- about a second
local RESET_KINDS = { "rewards", "artefacts", "classes", "crystals" }

function Logic.looks_reset(before, now)
    local function count(snapshot)
        local n = 0
        for _, kind in ipairs(RESET_KINDS) do
            for _ in pairs(snapshot[kind] or {}) do
                n = n + 1
            end
        end
        return n
    end
    local had, has = count(before), count(now)
    return had >= Logic.RESET_MIN_UNLOCKS and has * 4 <= had and has <= 2
end

function Logic:watch_for_reset()
    if not self.save_set_up or not self.game.tutorial_done then
        return
    end
    local done = self.game.tutorial_done()
    if done == true then
        self.last_tutorial_done = true
        self.tutorial_lost_ticks = 0
    elseif done == false and self.last_tutorial_done then
        -- Only a lasting change counts, not one read while the game loads its save.
        self.tutorial_lost_ticks = (self.tutorial_lost_ticks or 0) + 1
        if self.tutorial_lost_ticks >= Logic.RESET_TICKS then
            self:on_save_reset("the tutorial is no longer done")
        end
    end
end

-- The game made new save files (BP_AGameInstance:CreateSaveFiles): compare the save at once.
function Logic:on_save_files_created()
    self:log("The game created new save files")
    self.dirty = true
end

function Logic:on_save_reset(why)
    self:log("The game's progress was reset (" .. why .. "): setting the save up again for Archipelago")
    self.save_set_up = false
    self.last_tutorial_done = nil
    self.tutorial_lost_ticks = 0
    self.rqap.set("granted", nil)
    self.regranted = {}
    self.quiet_grants = true
    self.camp_reconciled = false
    local snapshot = self.game.snapshot()
    if snapshot then
        self.rqap.set("seen", snapshot)
    end
    self:log("Progress reset: the tutorial is skipped and the items are given again")
end

-- Forget what was granted, so everything received is granted again (e.g. after the save was reset).
function Logic:resync()
    self.rqap.set("granted", nil)
    self:log("Will grant all received items again")
end

return Logic

-- The Fanny Pack (artefact row BackPack) is in the game's files but was never finished: it gives a third
-- weapon slot, but no key reaches the third weapon, and the gadget area at the basecamp has no entry for it,
-- so it can't be taken off (Dominic, 2026-12-21). This adds both.
--
-- Key 3. The game binds Switch1 and Switch2 to weapons and Switch3 only to the tabs of the player info panel.
-- Read from the exe, Switch2's handler does this: when input is allowed and the player holds more than one
-- weapon, it remembers the current weapon's index in APlayerController.lastSwitchIndex, writes 1 to the
-- player's "switch to" index and starts the Switch action. The animation then calls UpdateCurrentWeapon,
-- which takes the weapon at that index from weaponsList. The same is done here with index 2. Not
-- OnServerSwitch: it changes currentWeapon alone and leaves both indexes behind.
--
-- The gadget area. WGT_ArtefactSelector holds 11 entries placed by hand, none for BackPack. A twelfth is
-- made the way the widget makes its own extra entries in its cheat menu mode: create it, set its row, add it
-- to the wrap box, register it. The click then runs the game's own code, and with no icon of its own the
-- entry shows the game's fallback gadget icon.
local FannyPack = {}

local ROW = "BackPack"
local PLAYER_CLASS = "/Script/RoboQuest.Character_Player"
local SELECTOR = "WGT_ArtefactSelector_C"
local ENTRY_CLASS = "/Game/Blueprint/HUD/Basecamp/WGT_ArtefactSelector_Entry.WGT_ArtefactSelector_Entry_C"

-- Two int32 fields of Character_Player the game doesn't expose; UE4SS reads and writes them as custom
-- properties. A game update could move them, so the current index is compared with the weapon in hand
-- before anything is written.
local INDEX_FIELDS = { RQAPWeaponIndex = 0x4EB8, RQAPSwitchToIndex = 0x4EBC }
local ACTION_SWITCH = 5 -- EAction::Switch
local THIRD = 2 -- weaponsList index, from 0

FannyPack.SCAN_SECONDS = 0.5 -- how often the basecamp is checked for an open gadget area

local env -- what rqap_game.lua hands over: see its Game.install
local fields_ready = false
local next_scan = 0
local failed = {} -- addresses of gadget areas the entry could not be added to
local logged = {}

local function log_once(key, text)
    if not logged[key] then
        logged[key] = true
        env.log(text)
    end
end

local function input_enabled(object)
    local ok, enabled = pcall(function() return object:IsInputEnabled() end)
    return ok and enabled == true
end

-- Key 3: switches to the third weapon. Returns whether the switch started.
function FannyPack.switch_to_third()
    if not fields_ready or env.menu_open() then
        return false
    end
    local player, controller = env.player(), env.controller()
    if not env.valid(player) or not env.valid(controller) then
        return false
    end
    local weapons = {}
    pcall(env.each_element, player.weaponsList, function(weapon) weapons[#weapons + 1] = weapon end)
    if not env.valid(weapons[THIRD + 1]) or not input_enabled(controller) or not input_enabled(player) then
        return false
    end
    local ok, index = pcall(function() return player.RQAPWeaponIndex end)
    if ok and index == THIRD then
        return false -- already in hand
    end
    local current = player.currentWeapon
    local expected = ok and type(index) == "number" and weapons[index + 1] or nil
    if not env.valid(expected) or not env.valid(current) or env.address(expected) ~= env.address(current) then
        -- Also the case for a moment during a switch, so this doesn't turn the key off.
        log_once("index", ("Key 3: the game's weapon index (%s) doesn't match the weapon in hand; not switching")
            :format(tostring(index)))
        return false
    end
    local ok_switch, result = pcall(function()
        player.RQAPSwitchToIndex = THIRD
        if player.RQAPSwitchToIndex ~= THIRD then
            error("the index could not be written")
        end
        controller.lastSwitchIndex = index -- what the "last weapon" button goes back to
        return player:TryStartAction(ACTION_SWITCH)
    end)
    log_once(ok_switch and "switched" or "switch failed", ok_switch
        and ("Key 3: switching from weapon %d to weapon 3 (started: %s)"):format(index + 1, tostring(result))
        or "Key 3 failed: " .. tostring(result))
    return ok_switch and result == true
end

-- The gadget area's entry for the row, nil when it has none.
local function find_entry(box)
    local entry
    env.each_element(box:GetAllChildren(), function(child)
        local ok, row = pcall(function() return child.RowHandle.RowName:ToString() end)
        if ok and row == ROW then
            entry = child
        end
    end)
    return entry
end

-- The menu shows an entry's name and description in a tooltip, with the icon from its row. The entry shows a
-- fallback icon for a row without one, the tooltip doesn't, so the row copy the entry holds gets the same
-- icon. The entry fills that copy a moment after it is added, so this is looked at again.
local function give_icon(entry)
    pcall(function()
        local icon = entry.Image_Icon.Brush.ResourceObject
        if not env.valid(entry.Row.IconOutline) and env.valid(icon) then
            entry.Row.IconOutline = icon
        end
    end)
end

local function add_entry(selector)
    local box = selector.WBox_ArtefactContents
    local present = find_entry(box)
    if present then
        give_icon(present)
        return false
    end
    local class = StaticFindObject(ENTRY_CLASS)
    local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if not env.valid(class) or not env.valid(library) then
        error("the entry's class is not loaded")
    end
    local entry = library:Create(env.world(), class, env.controller())
    if not env.valid(entry) then
        error("the entry could not be created")
    end
    entry.RowHandle.RowName = FName(ROW) -- before it is added: adding it makes it read its row
    entry.ArtefactSelectorRef = selector
    box:AddChildToWrapBox(entry)
    selector:RegisterEntry(entry)
    -- The menu connects its entries to the tooltip once, when it opens; this one comes later. The first
    -- in-game test had no name for that reason.
    local menu = selector.WidgetParentRef
    if env.valid(menu) then
        local ok, err = pcall(function() entry.OnSelectedArtefact:Add(menu, FName("DisplayArtefactTooltip")) end)
        if not ok then
            log_once("tooltip", "Fanny Pack: no name in the gadget area: " .. tostring(err))
        end
    end
    return true
end

-- Called every tick: gives an open gadget area its Fanny Pack entry once the item has been received.
function FannyPack.update()
    if env.clock() < next_scan then
        return
    end
    next_scan = env.clock() + FannyPack.SCAN_SECONDS
    if not env.at_basecamp() or not env.owns() then
        failed = {}
        return
    end
    -- The class is only loaded with the gadget area; a cheap look before searching all objects.
    if not env.valid(StaticFindObject(ENTRY_CLASS)) then
        return
    end
    for _, selector in ipairs(FindAllOf(SELECTOR) or {}) do
        -- The class's own template objects have no list.
        if env.valid(selector) and env.valid(selector.WBox_ArtefactContents) and not failed[env.address(selector)] then
            local ok, result = pcall(add_entry, selector)
            if not ok then
                failed[env.address(selector)] = true
                env.log("Fanny Pack: could not add it to the gadget area: " .. tostring(result))
            elseif result then
                env.log("Fanny Pack: added to the gadget area")
            end
        end
    end
end

function FannyPack.install(env_)
    env, fields_ready, next_scan, failed, logged = env_, false, 0, {}, {}
    if type(RegisterCustomProperty) ~= "function" or type(PropertyTypes) ~= "table"
        or type(RegisterKeyBind) ~= "function" or type(Key) ~= "table" then
        env.log("Key 3 is off: this UE4SS has no custom properties or key binds")
        return
    end
    for name, offset in pairs(INDEX_FIELDS) do
        local ok, err = pcall(RegisterCustomProperty, {
            Name = name,
            Type = PropertyTypes.IntProperty,
            BelongsToClass = PLAYER_CLASS,
            OffsetInternal = offset,
        })
        if not ok then
            env.log("Key 3 is off: " .. tostring(err))
            return
        end
    end
    local ok, err = pcall(RegisterKeyBind, Key.THREE, function()
        ExecuteInGameThread(function()
            local ok_switch, switch_err = pcall(FannyPack.switch_to_third)
            if not ok_switch then
                log_once("key", "Key 3 failed: " .. tostring(switch_err))
            end
        end)
    end)
    fields_ready = ok
    if not ok then
        env.log("Key 3 is off: " .. tostring(err))
    end
end

return FannyPack

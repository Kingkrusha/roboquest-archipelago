-- rqap_game.lua's splash handling against fake UE4SS objects: the unlock hooks clear a delegate for an
-- unwanted splash and put its listeners back afterwards.

local function object(fields)
    local o = fields or {}
    o.valid = true
    function o:IsValid() return self.valid end
    return o
end

-- listeners: { { object, function name }, ... }; GetBindings gives entries shaped like UE4SS's.
local function fake_delegate(listeners)
    local d = { listeners = {}, cleared = 0, added = {} }
    for _, listener in ipairs(listeners or {}) do
        d.listeners[#d.listeners + 1] = listener
    end
    function d:Clear() self.cleared = self.cleared + 1; self.listeners = {} end
    function d:Add(target, name)
        self.added[#self.added + 1] = name
        self.listeners[#self.listeners + 1] = { target, name }
    end
    function d:GetBindings()
        local result = {}
        for _, listener in ipairs(self.listeners) do
            result[#result + 1] = { Object = listener[1], FunctionName = { ToString = function() return listener[2] end } }
        end
        return result
    end
    return d
end

local function fake_world(delegates)
    local player = object({ DelegateOnUnlockClass = delegates.class })
    local controller = object({ DelegateOnUnlockStory = delegates.story })
    local widget = object({})
    local hooks = {}
    _G.RQAP = { log = function() end }
    _G.FName = function(name) return name end
    _G.StaticFindObject = function() return nil end
    _G.RegisterHook = function(path, pre, post) hooks[path] = { pre = pre, post = post } end
    _G.FindAllOf = function() return nil end
    _G.FindFirstOf = function(class)
        if class == "World" then
            return object({ GameState = object({ GetLocalPlayerRef = function() return player end }) })
        elseif class == "BP_IngamePlayerController_C" then
            return controller
        elseif class == "UnlockTextWidget" or class == "StoryCapsuleEntryWidget" then
            return widget
        end
        return nil
    end
    player.OnBlueprintGetUnlockTextWidget = function() return widget end
    return hooks
end

local function load_game(delegates, logic_fields)
    local hooks = fake_world(delegates)
    package.loaded.rqap_game = nil
    local Game = require("rqap_game")
    local now = 100
    local logic = { granting = false }
    for k, v in pairs(logic_fields or {}) do logic[k] = v end
    logic.on_class = logic.on_class or function() end
    logic.on_splash = logic.on_splash or function() return "hide" end
    Game.install(logic, function() return now end)
    Game.register_pending_hooks()
    return Game, hooks, logic, function(seconds) now = now + seconds end
end

local CLASS_HOOK = "/Game/Blueprint/GameSystem/GameInstance/BP_AGameInstance.BP_AGameInstance_C:UnlockPlayerClass"

test("an unwanted class splash clears the delegate and gives the listeners back later", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedClass" } })
    local Game, hooks, logic, advance = load_game({ class = delegate })
    hooks[CLASS_HOOK].pre({}, { get = function() return "Ranger" end })
    check_eq(delegate.cleared, 1, "cleared before the game's call")
    hooks[CLASS_HOOK].post()
    Game.update_overlay()
    check_eq(#delegate.listeners, 0, "still cleared right after the call")
    advance(1)
    Game.update_overlay()
    check_eq(#delegate.listeners, 1, "listener restored")
    check_eq(delegate.added[1], "OnUnlockedClass")
end)

test("a splash the mod wants finds the listeners in place", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedClass" } })
    local Game, hooks, logic, advance = load_game({ class = delegate }, { granting = true })
    hooks[CLASS_HOOK].pre({}, { get = function() return "Recon" end })
    check_eq(delegate.cleared, 0, "not cleared while granting")
end)

test("a grant right after an unwanted splash restores the listeners first", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedClass" } })
    local Game, hooks, logic, advance = load_game({ class = delegate })
    hooks[CLASS_HOOK].pre({}, { get = function() return "Ranger" end })
    hooks[CLASS_HOOK].post()
    logic.granting = true
    hooks[CLASS_HOOK].pre({}, { get = function() return "Recon" end })
    check_eq(#delegate.listeners, 1, "restored before the wanted splash")
end)

test("a delegate that can't be given its listeners again is left alone afterwards", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedClass" } })
    function delegate:Add() error("no Add") end
    function delegate:AddUnique() error("no AddUnique") end
    local Game, hooks, logic, advance = load_game({ class = delegate })
    hooks[CLASS_HOOK].pre({}, { get = function() return "Ranger" end })
    hooks[CLASS_HOOK].post()
    advance(1)
    Game.update_overlay()
    hooks[CLASS_HOOK].pre({}, { get = function() return "Gunner" end })
    check_eq(delegate.cleared, 1, "not cleared again once stuck")
end)

test("a call that never reports back is undone after a few seconds", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedClass" } })
    local Game, hooks, logic, advance = load_game({ class = delegate })
    hooks[CLASS_HOOK].pre({}, { get = function() return "Ranger" end })
    advance(1)
    Game.update_overlay()
    check_eq(#delegate.listeners, 0, "not yet")
    advance(3)
    Game.update_overlay()
    check_eq(#delegate.listeners, 1, "restored late")
end)

local STORY_HOOK = "/Script/RoboQuest.APlayerController:UnlockStory"

test("a stopped data log unlock clears its delegate, plays the pickup's sound and restores later", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedStory" }, { object({}), "OnUnlockedStory" }, { object({}), "OnStoryHud" } })
    local played = {}
    local sound = object({})
    local statics = object({})
    function statics:PlaySound2D(_, s) played[#played + 1] = s end
    local Game, hooks, logic, advance = load_game({ story = delegate }, {
        on_story = function() return "block" end,
    })
    _G.StaticFindObject = function(path)
        if path:find("SC_Pickup_Card", 1, true) then
            return sound
        end
        return statics
    end
    local row = { value = "Citizen_Canyon_01" }
    function row:get() return self.value end
    function row:set(name) self.value = name end
    hooks[STORY_HOOK].pre({}, row)
    check_eq(row.value, "None", "row replaced")
    check_eq(delegate.cleared, 1, "delegate cleared")
    check_eq(played[1], sound, "pickup sound played")
    hooks[STORY_HOOK].post()
    advance(1)
    Game.update_overlay()
    check_eq(#delegate.listeners, 3, "every listener back")
    check_eq(delegate.added[3], "OnStoryHud", "including the ones that are not splash widgets")
end)

test("a delegate whose listeners can't be read is not cleared", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedClass" } })
    function delegate:GetBindings() error("no GetBindings") end
    local Game, hooks = load_game({ class = delegate })
    hooks[CLASS_HOOK].pre({}, { get = function() return "Ranger" end })
    check_eq(delegate.cleared, 0, "left alone")
    check_eq(#delegate.listeners, 1, "listeners kept")
end)

test("the mod's own splash goes to the widget the delegate calls", function()
    local shown = {}
    local listener = object({})
    function listener:OnUnlockedClass(name) shown[#shown + 1] = name end
    local delegate = fake_delegate({ { listener, "OnUnlockedClass" } })
    local Game = load_game({ class = delegate })
    check(Game.adapter.show_unlock("class", "Recon"), "splash called")
    check_eq(shown[1], "Recon", "listener widget used")
end)

test("a class splash from the mod is broadcast through the delegate when it can be", function()
    local listener = object({})
    local delegate = fake_delegate({ { listener, "OnUnlockedClass" } })
    local broadcast = {}
    function delegate:Broadcast(name) broadcast[#broadcast + 1] = name end
    local Game = load_game({ class = delegate })
    check(Game.adapter.show_unlock("class", "Recon"), "splash shown")
    check_eq(broadcast[1], "Recon", "broadcast")
end)

test("a class the mod unlocks also calls the player's class unlock event", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedClass" } })
    local Game = load_game({ class = delegate })
    local called = {}
    local player = FindFirstOf("World").GameState:GetLocalPlayerRef()
    function player:OnBlueprintUnlockClass(name) called[#called + 1] = name end
    Game.adapter.show_unlock("class", "Recon")
    check_eq(called[1], "Recon", "the event was called")
end)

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

-- The game's text splash widget, as read from its code: one splash at a time, the rest queued; HideMe (called
-- when the popup animation ends) starts the next queued one or folds the widget away. Calls go through the
-- hooks the way ProcessEvent does it in the game.
local WIDGET = "/Script/RoboQuest.UnlockTextWidget:"
function fake_text_widget(hooks)
    local w = object({ shown = {}, queue = {}, visibility = 1, playing = {}, visibility_set = 0, ended = {} })
    w.Popup = object({ name = "Popup" })
    w.PopupBig = object({ name = "PopupBig" })
    w.QueuedText = { GetArrayNum = function() return #w.queue end }
    local function through(fn, inner, ...)
        local hook = hooks[WIDGET .. fn]
        if hook and hook.pre then hook.pre({ get = function() return w end }, ...) end
        inner(...)
        if hook and hook.post then hook.post({ get = function() return w end }, ...) end
    end
    local function display(row)
        if next(w.playing) then
            w.queue[#w.queue + 1] = row
        else
            w.shown[#w.shown + 1] = row
            w.visibility = 4
            w.playing[w.Popup] = true
        end
    end
    function w:GetVisibility() return self.visibility end
    function w:SetVisibility() self.visibility_set = self.visibility_set + 1 end
    function w:SetRenderOpacity() self.visibility_set = self.visibility_set + 1 end
    function w:IsAnimationPlaying(animation) return self.playing[animation] == true end
    function w:HideMe()
        through("HideMe", function()
            if #w.queue > 0 then
                local row = table.remove(w.queue, 1)
                w.shown[#w.shown + 1] = row
                w.playing[w.Popup] = true
            else
                w.visibility = 1
            end
        end)
    end
    function w:StopAnimation(animation)
        if self.playing[animation] then
            self.playing[animation] = nil
            self.ended[#self.ended + 1] = self.shown[#self.shown]
            self:HideMe()
        end
    end
    function w:finish() -- the popup animation reaches its end
        self:StopAnimation(self.Popup)
    end
    function w:OnUnlockedClass(row)
        through("OnUnlockedClass", function(r) display(type(r) == "table" and r:get() or r) end, row)
    end
    function w:OnUnlockedCrystal(row)
        through("OnUnlockedCrystal", function(r) display(type(r) == "table" and r:get() or r) end, row)
    end
    return w
end

local function row_param(name)
    return { get = function() return name end, set = function() end }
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
    local delegate = fake_delegate({})
    local Game, hooks = load_game({ class = delegate }, { on_splash = function() return nil end })
    local widget = fake_text_widget(hooks)
    delegate.listeners = { { widget, "OnUnlockedClass" } }
    local broadcast = {}
    function delegate:Broadcast(name)
        broadcast[#broadcast + 1] = name
        widget:OnUnlockedClass(name)
    end
    check(Game.adapter.show_unlock("class", "Recon"), "splash shown")
    check_eq(broadcast[1], "Recon", "broadcast")
    check_eq(#widget.shown, 1, "shown once, not called again directly")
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

test("an unwanted splash that reaches the widget is ended through its animation, never hidden", function()
    local Game, hooks = load_game({ class = fake_delegate({}) })
    local widget = fake_text_widget(hooks)
    widget:OnUnlockedClass(row_param("Ranger"))
    check_eq(widget.shown[1], "Ranger", "the game started it")
    check_eq(widget.ended[1], "Ranger", "ended right away")
    check_eq(widget.visibility, 1, "folded away by HideMe")
    check_eq(widget.visibility_set, 0, "visibility and opacity left alone")
end)

test("a wanted splash plays to its end", function()
    local Game, hooks = load_game({ class = fake_delegate({}) }, { on_splash = function() return nil end })
    local widget = fake_text_widget(hooks)
    widget:OnUnlockedClass(row_param("Recon"))
    check_eq(#widget.ended, 0, "not ended")
    check_eq(widget.visibility, 4, "on screen")
end)

test("an unwanted splash queued behind a wanted one is ended once it starts, the next one plays", function()
    local unwanted = { Ranger = true }
    local Game, hooks = load_game({ class = fake_delegate({}) }, {
        on_splash = function(_, _, value) return unwanted[value] and "hide" or nil end,
    })
    local widget = fake_text_widget(hooks)
    widget:OnUnlockedClass(row_param("Recon"))
    widget:OnUnlockedClass(row_param("Ranger"))
    widget:OnUnlockedClass(row_param("Engineer"))
    check_eq(#widget.queue, 2, "two waiting")
    widget:finish() -- Recon ends, Ranger starts
    check_eq(widget.shown[2], "Ranger")
    Game.update_overlay()
    check_eq(widget.ended[2], "Ranger", "Ranger ended on the next tick")
    check_eq(widget.shown[3], "Engineer", "Engineer started")
    Game.update_overlay()
    check_eq(#widget.ended, 2, "Engineer plays on")
end)

test("a received crystal's splash plays the class unlock sound when it starts (Dominic, test 36)", function()
    local played = {}
    local sound = object({ name = "BlueprintUnlock" })
    local statics = object({})
    function statics:PlaySound2D(_, s) played[#played + 1] = s end
    local Game, hooks = load_game({ class = fake_delegate({}) }, { on_splash = function() return nil end })
    _G.StaticFindObject = function(path)
        if path:find("SC_Feedback_BlueprintUnlock", 1, true) then
            return sound
        end
        return statics
    end
    local widget = fake_text_widget(hooks)
    widget:OnUnlockedCrystal(row_param("Oasis_Corrupt"))
    check_eq(#played, 1, "played with the splash")
    check_eq(played[1], sound, "the class unlock sound")
    widget:OnUnlockedClass(row_param("Recon"))
    widget:OnUnlockedCrystal(row_param("Quarry_Corrupt"))
    check_eq(#widget.queue, 2, "two waiting")
    Game.update_overlay()
    check_eq(#played, 1, "the queued crystal hasn't started")
    widget:finish() -- the first crystal ends, Recon starts
    Game.update_overlay()
    check_eq(#played, 1, "not with the class splash (it has its own)")
    widget:finish() -- Recon ends, the second crystal starts
    Game.update_overlay()
    check_eq(#played, 2, "played when the queued crystal starts")
    widget:OnUnlockedClass(row_param("Engineer"))
    Game.update_overlay()
    check_eq(#played, 2, "nothing for a class splash")
end)

test("the basecamp unlock text copy is centered and as wide as its content, like in the HUD (test 36)", function()
    local created
    local class = object({})
    local library = object({})
    function library:Create()
        created = object({ size = { X = 0, Y = 0 } })
        function created:AddToViewport() self.in_viewport = true end
        function created:IsInViewport() return self.in_viewport == true end
        function created:IsVisible() return true end
        function created:GetDesiredSize() return self.size end
        function created:SetPositionInViewport(p) self.position = p; self.anchors = "reset" end
        function created:SetDesiredSizeInViewport(size) self.viewport_size = size; self.anchors = "reset" end
        function created:SetAnchorsInViewport(a) self.anchors = a end
        function created:SetAlignmentInViewport(a) self.alignment = a end
        function created:SetRenderTranslation(t) self.translation = t end
        function created:OnUnlockedStory(row) self.story = row end
        return created
    end
    local Game = load_game({ class = fake_delegate({}), story = fake_delegate({}) })
    _G.StaticFindObject = function(path)
        if path:find("WidgetBlueprintLibrary", 1, true) then
            return library
        elseif path:find("WGT_UnlockText", 1, true) then
            return class
        end
        return nil
    end
    Game.adapter.at_basecamp = function() return true end
    check(Game.adapter.show_story_notice("Scientist_Oasis_01"), "shown at the basecamp")
    check(created, "the copy was made")
    check_eq(created.anchors.Minimum.X, 0.5, "anchored at the middle")
    check_eq(created.anchors.Maximum.X, 0.5, "not stretched across")
    check_eq(created.anchors.Minimum.Y .. "-" .. created.anchors.Maximum.Y, "0-1", "the full height, as in the HUD's overlay")
    check_eq(created.alignment.X, 0.5, "centered on its anchor")
    check_eq(created.translation.Y, 396, "moved down as in the HUD")
    created.size = { X = 830, Y = 300 } -- the popup is showing: its content has a width now
    Game.adapter.expire_camp_popups()
    check_eq(created.viewport_size.X, 830, "its own width")
    check_eq(created.anchors.Maximum.Y, 1, "the anchors set again after the size")
end)

test("a skipped unwanted call does not end the splash already on screen", function()
    local unwanted = { Ranger = true }
    local Game, hooks = load_game({ class = fake_delegate({}) }, {
        on_splash = function(_, _, value) return unwanted[value] and "hide" or nil end,
    })
    local widget = fake_text_widget(hooks)
    widget:OnUnlockedClass(row_param("Recon"))
    -- A handler that skips (a row the game doesn't know) shows nothing and queues nothing.
    local hook = hooks[WIDGET .. "OnUnlockedClass"]
    hook.pre({ get = function() return widget end }, row_param("Ranger"))
    hook.post({ get = function() return widget end }, row_param("Ranger"))
    check_eq(#widget.ended, 0, "Recon still on screen")
end)

test("a widget with splashes waiting and nothing playing is freed", function()
    local Game, hooks, logic, advance = load_game({ class = fake_delegate({}) }, { on_splash = function() return nil end })
    local widget = fake_text_widget(hooks)
    widget:OnUnlockedClass(row_param("Recon"))
    widget:OnUnlockedClass(row_param("Engineer"))
    widget.playing = {} -- the animation was lost (e.g. frozen by an older build)
    Game.update_overlay()
    advance(3)
    Game.update_overlay()
    check_eq(widget.shown[2], "Engineer", "the waiting splash started")
end)

test("a splash that plays far too long is ended", function()
    local Game, hooks, logic, advance = load_game({ class = fake_delegate({}) }, { on_splash = function() return nil end })
    local widget = fake_text_widget(hooks)
    widget:OnUnlockedClass(row_param("Recon"))
    Game.update_overlay()
    advance(20)
    Game.update_overlay()
    check_eq(widget.ended[1], "Recon", "ended")
end)

test("the reward and gadget calls on the player gate the same delegates", function()
    local reward = fake_delegate({ { object({}), "OnUnlockedPermanentReward" } })
    local artefact = fake_delegate({ { object({}), "OnUnlockedArtefact" } })
    local hooks_ = fake_world({})
    local player = FindFirstOf("World").GameState:GetLocalPlayerRef()
    player.DelegateOnUnlockPermanentReward = reward
    player.DelegateUnlockArtefact = artefact
    package.loaded.rqap_game = nil
    local Game = require("rqap_game")
    local logic = { granting = false, on_splash = function() return "hide" end }
    Game.install(logic, function() return 0 end)
    Game.register_pending_hooks()
    hooks_["/Script/RoboQuest.Character_Player:OnMulticastUnlockPermanentReward"].pre({}, { get = function() return 7 end })
    hooks_["/Script/RoboQuest.Character_Player:UnlockNewArtefact"].pre({}, row_param("Grapple"))
    check_eq(reward.cleared, 1, "reward delegate cleared")
    check_eq(artefact.cleared, 1, "gadget delegate cleared")
end)

test("missing cards are read from the plain table a returned array becomes", function()
    local Game = load_game({ class = fake_delegate({}) })
    local world = FindFirstOf("World")
    local gs = world.GameState
    function gs:GetMissingWeaponCards() return { { get = function() return "Pistol" end }, "Shotgun" } end
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    local rows = Game.adapter.missing_cards(0)
    check(rows ~= nil, "read")
    check_eq(rows and rows[1], "Pistol")
    check_eq(rows and rows[2], "Shotgun")
end)

test("missing cards are every compendium row without its card, not the game's short list (test 25)", function()
    local Game = load_game({ class = fake_delegate({}) })
    local world = FindFirstOf("World")
    local gs = world.GameState
    function gs:GetEnemyRowNamesForCompendium() return { "Drone", "Mole", "GunPawn" } end
    function gs:GetMissingEnemyCards() return { "Drone" } end
    world.OwningGameInstance = object({})
    function world.OwningGameInstance:IsCompendiumEntryUpgraded(row, category)
        return tostring(row) == "Mole" and category == 1
    end
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    local rows = Game.adapter.missing_cards(1)
    check_eq(rows and table.concat(rows, ","), "Drone,GunPawn", "all without a card")
end)

test("owned cards are the compendium rows with their card; a weapon card still missing is upgraded (test 26)", function()
    local Game = load_game({ class = fake_delegate({}) })
    local world = FindFirstOf("World")
    local gs = world.GameState
    function gs:GetWeaponRowNamesForCompendium() return { "Pistol", "Shotgun" } end
    local owned = { Shotgun = true }
    local calls = {}
    world.OwningGameInstance = object({})
    local gi = world.OwningGameInstance
    function gi:IsCompendiumEntryUpgraded(row, category) return category == 0 and owned[tostring(row)] == true end
    function gi:OnLootCompendiumCard(row) calls[#calls + 1] = "loot:" .. tostring(row) end
    function gi:AddEntryToCompendium(row) calls[#calls + 1] = "add:" .. tostring(row) end
    function gi:UpgradeCompendiumEntry(row)
        calls[#calls + 1] = "upgrade:" .. tostring(row)
        owned[tostring(row)] = true
        return true
    end
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    local set = Game.adapter.owned_cards(0)
    check(set and set.Shotgun and not set.Pistol, "owned set")
    check(Game.adapter.grant_card("Pistol", 0), "granted")
    check_eq(table.concat(calls, ","), "loot:Pistol,add:Pistol,upgrade:Pistol")
    check(Game.adapter.owned_cards(0).Pistol, "owned now")
end)

test("a pickup is put away without being destroyed", function()
    local Game = load_game({ class = fake_delegate({}) })
    local calls = {}
    local actor = object({})
    function actor:SetActorHiddenInGame(hidden) calls[#calls + 1] = "hidden:" .. tostring(hidden) end
    function actor:SetActorEnableCollision(on) calls[#calls + 1] = "collision:" .. tostring(on) end
    function actor:K2_GetActorLocation() return { X = 1, Y = 2, Z = 3 } end
    function actor:K2_SetActorLocation(location) calls[#calls + 1] = "moved:" .. location.Z end
    function actor:K2_DestroyActor() calls[#calls + 1] = "destroyed" end
    check(Game.put_away(actor), "put away")
    check(Game.put_away(actor), "again")
    local text = table.concat(calls, ",")
    check(not text:find("destroyed", 1, true), "never destroyed")
    check_eq(select(2, text:gsub("moved", "")), 1, "moved once")
    check(text:find("hidden:true", 1, true) and text:find("collision:false", 1, true), "hidden, no collision")
end)

test("a card found while it is a check gets no notification; one the mod gives does", function()
    local Game = load_game({ class = fake_delegate({}) })
    local listener = object({})
    local cards = fake_delegate({ { listener, "OnUpgradeCompendiumEntry" } })
    local world = FindFirstOf("World")
    world.OwningGameInstance = object({ DelegateOnUpgradeCompendiumEntry = cards })
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    local hooks_ = {}
    _G.RegisterHook = function(path, pre, post) hooks_[path] = { pre = pre, post = post } end
    local wanted = "hide"
    local logic = { granting = false, on_splash = function() return "hide" end, on_card = function() return wanted end }
    Game.install(logic, function() return 0 end)
    Game.register_pending_hooks()
    local hook = hooks_["/Script/RoboQuest.AGameInstance:OnLootCompendiumCard"]
    hook.pre({}, { get = function() return "Pistol" end }, { get = function() return 0 end })
    check_eq(cards.cleared, 1, "cleared for a found card")
    logic.granting = true
    hook.pre({}, { get = function() return "Shotgun" end }, { get = function() return 0 end })
    check_eq(#cards.listeners, 1, "listener back for a card the mod gives")
end)

test("a data log the mod gives right after a stopped pickup still reaches the splash", function()
    local listener = object({})
    local story = fake_delegate({ { listener, "OnUnlockedStory" } })
    local Game, hooks, logic = load_game({ story = story }, {
        on_story = function(self, row) if not self.granting then return "block" end end,
        story_block_failed = function() end,
    })
    local hook = hooks["/Script/RoboQuest.APlayerController:UnlockStory"]
    local row = { value = "IRIS_Fields_01" }
    function row:get() return self.value end
    function row:set(v) self.value = v end
    hook.pre({}, row) -- the pickup: stopped, listeners cleared
    check_eq(#story.listeners, 0, "cleared for the pickup")
    logic.granting = true
    hook.pre({}, { get = function() return "IRIS_Fields_01" end, set = function() end }) -- the item, same moment
    check_eq(#story.listeners, 1, "listener back for the item")
end)

test("Buddy Bot is swapped through a pool pickup and EquipWeapon, not the affix-copying pool equip (test 21)", function()
    local Game = load_game({})
    local function weapon(class)
        return object({ Level = 3, GetClass = function()
            return { GetFName = function() return { ToString = function() return class end } end }
        end })
    end
    local buddy = weapon("BP_BuddyBot_C")
    local new_gun = weapon("BP_DualMachineGun_C")
    local pickup = object({ SpawnedWeapon = new_gun })
    local calls = {}
    local player = object({ currentWeapon = buddy, weaponsList = { buddy } })
    function player:EquipWeapon(w, p, switch_on, erase)
        calls[#calls + 1] = { "EquipWeapon", w, p, switch_on, erase }
        self.currentWeapon, self.weaponsList = w, { w }
    end
    function player:OnEquipWeaponFromSpecificPool() calls[#calls + 1] = { "pool equip" } end
    function player:OnThrowWeapon() calls[#calls + 1] = { "throw" } end
    function new_gun:SetWeaponLevel(level) self.Level = level end
    local gs = object({ GetLocalPlayerRef = function() return player end })
    function gs:GetWeaponRowNamesForCompendium() return { "BuddyBot", "DualMachineGun" } end
    function gs:GetSpecificWeaponPickupFromPool(row, level)
        calls[#calls + 1] = { "pickup", row, level }
        return pickup
    end
    _G.FindFirstOf = function(class)
        if class == "World" then
            return object({ GameState = gs })
        end
        return nil
    end
    local row = Game.adapter.swap_weapon("BuddyBot", {}, function() return 1 end)
    check_eq(row, "DualMachineGun", "swapped")
    check_eq(calls[1][1], "pickup", "a pickup from the pool")
    check_eq(calls[1][3], 1, "level 1: the level is stars, not quality")
    check_eq(calls[2][1], "EquipWeapon", "equipped like a pickup")
    check(calls[2][2] == new_gun and calls[2][3] == pickup and calls[2][4] == true and calls[2][5] == true,
        "the pickup's weapon, switched to, in the held weapon's place")
    check_eq(#calls, 2, "no pool equip and nothing thrown")
    check_eq(new_gun.Level, 1, "level set")

    player.currentWeapon = weapon("BP_Shotgun_C") -- Buddy Bot held, but not in hand: wait
    check_eq(Game.adapter.swap_weapon("BuddyBot", {}, function() return 1 end), nil, "not while another weapon is out")
end)

-- Test 30: the card notification sits inside the HUD, so its own IsInViewport is false; only the HUD's is.
local function widget_in(outer, fields)
    local w = object(fields or {})
    w.visible = true
    function w:IsVisible() return self.visible end
    function w:IsInViewport() return self.top == true end
    function w:GetOuter() return outer end
    return w
end

test("a widget inside the on-screen HUD counts as on screen; a hidden HUD or a widget off screen doesn't (test 30)", function()
    local Game = load_game({ class = fake_delegate({}) })
    local A = Game.adapter
    local hud = widget_in(nil)
    hud.top = true
    local tree = object({}) -- a widget tree: no IsVisible or IsInViewport
    function tree:GetOuter() return hud end
    local card = widget_in(tree)
    check(A.in_view(card), "part of the HUD")
    card.visible = false
    check(not A.in_view(card), "a hidden widget")
    check(A.in_view(card, true), "its own visibility left out (collapsed between cards)")
    card.visible = true
    hud.visible = false
    check(not A.in_view(card, true), "the HUD itself hidden")
    hud.visible = true
    hud.top = false
    check(not A.in_view(card), "the HUD not on screen")
end)

test("enemy card chances go into the game state's own table and every loaded copy; a reset is noticed (tests 34-35)", function()
    local Game = load_game({ class = fake_delegate({}) })
    local function fake_table(id)
        local rows = { SmallBot = { Enemy = { CompendiumCardLootChance = 2 } }, Boss = { Enemy = { CompendiumCardLootChance = 0 } } }
        local t = object({ rows = rows })
        function t:GetAddress() return id end
        function t:GetFullName() return "DataTable /Game/Data/DT_Enemy.DT_Enemy" end
        function t:GetRowNames() return { "SmallBot", "Boss" } end
        function t:FindRow(row) return rows[row] end
        return t
    end
    local own, stale = fake_table(1), fake_table(2)
    local state = object({ DT_Enemy = own })
    local world = object({ GameState = state })
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    _G.StaticFindObject = function(path) return path:find("DT_Enemy", 1, true) and stale or nil end
    local A = Game.adapter
    check_eq(A.card_table_key(), "1", "the game state's copy")
    local changed, problem = A.set_card_multiplier(10000)
    check(not problem, "no problem: " .. tostring(problem))
    check_eq(changed, 1, "one row with a chance")
    check_eq(own.rows.SmallBot.Enemy.CompendiumCardLootChance, 100, "the game state's copy is written")
    check_eq(stale.rows.SmallBot.Enemy.CompendiumCardLootChance, 100, "and the other copy")
    check_eq(own.rows.Boss.Enemy.CompendiumCardLootChance, 0, "no chance stays none")
    check_eq(A.card_rates_intact(), true, "read back")
    own.rows.SmallBot.Enemy.CompendiumCardLootChance = 2
    check_eq(A.card_rates_intact(), false, "a reset is noticed (test 35: the check never ran)")
    state.DT_Enemy = fake_table(3)
    check_eq(A.card_table_key(), "3", "a new map's copy")
end)

test("a received data log calls the story popup listeners on screen with its row, unlocking nothing (test 34)", function()
    local hud = widget_in(nil)
    hud.top = true
    local calls = {}
    local text = widget_in(hud)
    text.OnUnlockedStory = function(_, row) calls[#calls + 1] = tostring(row) end
    local off_screen = widget_in(nil)
    off_screen.OnUnlockedStory = function() calls[#calls + 1] = "off screen" end
    local story = fake_delegate({ { text, "OnUnlockedStory" }, { off_screen, "OnUnlockedStory" } })
    local Game = load_game({ class = fake_delegate({}), story = story })
    Game.adapter.at_basecamp = function() return true end
    local at_camp = Game.adapter.show_story_notice("Scientist_Oasis_01")
    check(not at_camp and #calls == 0, "at the basecamp only the unlock text copy, not every listener (test 35: two popups)")
    Game.adapter.at_basecamp = function() return false end
    local ok = Game.adapter.show_story_notice("Scientist_Oasis_01")
    check(ok, "shown")
    check_eq(#calls, 1, "one call")
    check(calls[1]:find("Scientist_Oasis_01", 1, true), "with its row")
end)

test("a received card calls the notification inside the HUD with its row (test 30)", function()
    local Game = load_game({ class = fake_delegate({}) })
    local hud = widget_in(nil)
    hud.top = true
    local calls = {}
    local displayer = widget_in(hud)
    displayer.visible = false
    displayer.OnUpgradeCompendiumEntry = function(_, row, category) calls[#calls + 1] = row .. "/" .. tostring(category) end
    local off_screen = widget_in(nil)
    off_screen.OnUpgradeCompendiumEntry = function() calls[#calls + 1] = "off screen" end
    local cards = fake_delegate({ { displayer, "OnUpgradeCompendiumEntry" }, { off_screen, "OnUpgradeCompendiumEntry" } })
    local world = FindFirstOf("World")
    world.OwningGameInstance = object({ DelegateOnUpgradeCompendiumEntry = cards })
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    local ok = Game.adapter.show_card_notice("ShieldBot", 1)
    check(ok, "shown")
    check_eq(#calls, 1, "one call")
    check_eq(calls[1], "ShieldBot/1", "row and category")
end)

test("a Fantastic swap weapon gets an Epic affix amount and new affixes; an Epic one is kept (test 30)", function()
    local Game = load_game({})
    local function weapon(class, amount, color)
        local w = object({ Level = 3, AffixAmount = amount, CurrentAffixBundle = { Color = color }, rerolls = {},
            GetClass = function()
                return { GetFName = function() return { ToString = function() return class end } end }
            end })
        function w:SetWeaponLevel(level) self.Level = level end
        function w:RerollRandomAffixes(keep)
            self.rerolls[#self.rerolls + 1] = keep
            self.CurrentAffixBundle = { Color = (self.AffixAmount >= 10 and 4) or (self.AffixAmount >= 6 and 3) or 2 }
        end
        return w
    end
    local function swap_to(new_gun)
        local buddy = weapon("BP_BuddyBot_C", 10, 4)
        local pickup = object({ SpawnedWeapon = new_gun, AffixAmount = new_gun.AffixAmount })
        local player = object({ currentWeapon = buddy, weaponsList = { buddy } })
        function player:EquipWeapon(w) self.currentWeapon, self.weaponsList = w, { w } end
        local gs = object({ GetLocalPlayerRef = function() return player end })
        function gs:GetWeaponRowNamesForCompendium() return { "BuddyBot", "TommyGun" } end
        function gs:GetSpecificWeaponPickupFromPool() return pickup end
        _G.FindFirstOf = function(class)
            if class == "World" then return object({ GameState = gs }) end
            return nil
        end
        check_eq(Game.adapter.swap_weapon("BuddyBot", {}, function() return 1 end), "TommyGun", "swapped")
        return pickup
    end
    local fantastic = weapon("BP_TommyGun_C", 10, 4)
    local pickup = swap_to(fantastic)
    check_eq(fantastic.AffixAmount, 6, "Epic affix amount")
    check_eq(pickup.AffixAmount, 6, "the pickup's too")
    check_eq(fantastic.rerolls[1], false, "rerolled with a new bundle")
    check_eq(fantastic.CurrentAffixBundle.Color, 3, "Epic")
    local epic = weapon("BP_TommyGun_C", 7, 3)
    swap_to(epic)
    check_eq(#epic.rerolls, 0, "an Epic weapon is left as it is")
    check_eq(epic.AffixAmount, 7, "amount kept")
end)

test("a taken-back key's entry leaves the run's key display; other keys stay (test 30)", function()
    local Game = load_game({})
    local function entry(row)
        local e = object({ CollectableRowName = { ToString = function() return row end }, removed = false })
        function e:RemoveFromParent() self.removed = true end
        return e
    end
    local ruins, quarry = entry("RuinsKey"), entry("QuarryKey")
    _G.FindAllOf = function(class)
        if class == "WGT_Collectable_Entry_C" then return { ruins, quarry } end
        return nil
    end
    check(Game.adapter.refresh_collectables({ "RuinsKey" }), "removed")
    check(ruins.removed, "the Ruins Key entry")
    check(not quarry.removed, "the Quarry Key entry stays")
    check(not Game.adapter.refresh_collectables({ "TechRoomKey" }), "nothing for a key not on display")
end)

test("each weapon card increase the widget hears gets the rest of the multiplier once, after the game's call (tests 33, 35)", function()
    local Game, hooks = load_game({ class = fake_delegate({}) }, { weapon_card_percent = function() return 2000 end })
    local hook = hooks["/Script/RoboQuest.CurrentWeaponWatcher:OnIncreaseCompendiumWeaponCompletion"]
    check(hook ~= nil, "hooked")
    local calls = {}
    local gi = object({})
    function gi:IncreaseCompendiumWeaponCompletion(row, amount)
        calls[#calls + 1] = { row, amount }
        hook.pre({}, { get = function() return row end }) -- the game tells the widget again
    end
    local world = FindFirstOf("World")
    world.OwningGameInstance = gi
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    hook.pre({}, { get = function() return "LongBow" end })
    check_eq(#calls, 0, "nothing inside the game's own call (test 35: the card was completed twice)")
    Game.add_weapon_progress()
    check_eq(#calls, 1, "one extra increase a moment later, not a loop")
    check_eq(calls[1][1], "LongBow", "for that weapon")
    check_eq(calls[1][2], 19, "19 more at 2000%")
    function gi:IsCompendiumEntryUpgraded() return true end
    hook.pre({}, { get = function() return "LongBow" end })
    Game.add_weapon_progress()
    check_eq(#calls, 1, "nothing more once the card is owned")
end)

test("an earned weapon card's notification is held back while cards are items, and the listeners come back (test 37)", function()
    local card_delegate = fake_delegate({ { object({}), "OnUpgradeCompendiumEntry" }, { object({}), "OnCardShown" } })
    local hides = true
    local Game, hooks, _, advance = load_game({ class = fake_delegate({}) }, {
        weapon_card_percent = function() return 100 end,
        hides_found_cards = function() return hides end,
    })
    local gi = object({ DelegateOnUpgradeCompendiumEntry = card_delegate })
    local world = FindFirstOf("World")
    world.OwningGameInstance = gi
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    local hook = hooks["/Script/RoboQuest.CurrentWeaponWatcher:OnIncreaseCompendiumWeaponCompletion"]
    hook.pre({}, { get = function() return "LongBow" end })
    check_eq(card_delegate.cleared, 1, "cleared before the game completes the card")
    hook.post({}, { get = function() return "LongBow" end })
    advance(1)
    Game.update_overlay()
    check_eq(#card_delegate.listeners, 2, "every listener back afterwards")
    hides = false -- cards are not items: the game's notification stays
    hook.pre({}, { get = function() return "LongBow" end })
    check_eq(card_delegate.cleared, 1, "left alone")
end)

test("a picked-up data log unlocks without its popup while logs are items; the pickup sound plays (test 37)", function()
    local delegate = fake_delegate({ { object({}), "OnUnlockedStory" }, { object({}), "OnStoryHud" } })
    local played = {}
    local statics = object({})
    function statics:PlaySound2D(_, s) played[#played + 1] = s end
    local sound = object({})
    local Game, hooks, _, advance = load_game({ story = delegate }, { on_story = function() return "quiet" end })
    _G.StaticFindObject = function(path)
        if path:find("SC_Pickup_Card", 1, true) then
            return sound
        end
        return statics
    end
    local row = { value = "Johnny_Oasis_02" }
    function row:get() return self.value end
    function row:set(name) self.value = name end
    hooks[STORY_HOOK].pre({}, row)
    check_eq(row.value, "Johnny_Oasis_02", "the log still unlocks")
    check_eq(delegate.cleared, 1, "its popup's listeners cleared")
    check_eq(played[1], sound, "the pickup sound stands in")
    hooks[STORY_HOOK].post()
    advance(1)
    Game.update_overlay()
    check_eq(#delegate.listeners, 2, "listeners back")
end)

-- The player for the DeathLink tests: a stat component holding the health, and the game's death call
-- (ACharacter:OnMulticastDeath), which marks the player dead unless `stays_alive`.
local function deathlink_player(class_chain, stays_alive)
    local player = FindFirstOf("World").GameState:GetLocalPlayerRef()
    local stats = object({ health = 80, minimised = {} })
    function stats:GetStatCurrentValue(stat) return stat == 0 and self.health or 5 end
    function stats:MinimiseStat(stat)
        self.minimised[#self.minimised + 1] = stat
        if stat == 0 then self.health = 0 end
    end
    player.bIsDead = false
    player.deaths, player.damage, player.server_damage = 0, {}, 0
    function player:GetComponentByClass(class) return class and class.name == "AStatManager" and stats or nil end
    function player:OnMulticastDeath()
        self.deaths = self.deaths + 1
        if not stays_alive then self.bIsDead = true end
    end
    function player:OnServerApplyDamage() self.server_damage = self.server_damage + 1 end
    function player:OnApplyDamage(amount, impact, instigator) self.damage[#self.damage + 1] = { amount, instigator } end
    -- class_chain: full names from the player's class up, as GetFullName gives them.
    local classes = {}
    for index, full in ipairs(class_chain) do
        classes[index] = object({ full = full })
    end
    for index, class in ipairs(classes) do
        function class:GetFullName() return self.full end
        function class:GetSuperStruct() return classes[index + 1] end
    end
    function player:GetClass() return classes[1] end
    return player, stats
end

local function deathlink_objects(functions)
    _G.StaticFindObject = function(path)
        if path == "/Script/RoboQuest.AStatManager" then
            return object({ name = "AStatManager" })
        end
        if functions[path] then
            return object({})
        end
        return nil
    end
end

test("a DeathLink empties the player's health and calls the game's own death, not the server damage call (test 38)", function()
    local Game, _, _, advance = load_game({ class = fake_delegate({}) })
    local logs = {}
    RQAP.log = function(text) logs[#logs + 1] = text end
    deathlink_objects({})
    local player, stats = deathlink_player({ "BlueprintGeneratedClass /Game/Blueprint/Player/BP_APlayer.BP_APlayer_C" })
    check(Game.adapter.kill_player(), "the call went through")
    check_eq(stats.minimised[1], 0, "the Health stat (EStat 0) emptied")
    check_eq(player.deaths, 1, "OnMulticastDeath called once")
    check_eq(player.server_damage, 0, "OnServerApplyDamage is not used: it skips the local player")
    check(logs[#logs]:find("before health 80, dead false, after health 0, dead true", 1, true), "both states logged: " .. logs[#logs])
    advance(2)
    Game.update_overlay()
    check(logs[#logs]:find("the player is down", 1, true), "checked again a moment later")
    check_eq(#player.damage, 0, "no fallback needed")
    check(Game.adapter.kill_player(), "a second death while down")
    check_eq(player.deaths, 1, "not called again for a player already down")
end)

test("a DeathLink that leaves the player alive tries the player blueprint's OnApplyDamage once (test 38)", function()
    local Game, _, _, advance = load_game({ class = fake_delegate({}) })
    local logs = {}
    RQAP.log = function(text) logs[#logs + 1] = text end
    deathlink_objects({ ["/Game/Blueprint/Player/BP_APlayer.BP_APlayer_C:OnApplyDamage"] = true })
    local player = deathlink_player({
        "BlueprintGeneratedClass /Game/Blueprint/Player/BP_Player_Ranger.BP_Player_Ranger_C",
        "BlueprintGeneratedClass /Game/Blueprint/Player/BP_APlayer.BP_APlayer_C",
        "Class /Script/RoboQuest.Character_Player",
    }, true)
    Game.adapter.kill_player()
    check_eq(#player.damage, 0, "the game's death is tried first")
    advance(2)
    Game.update_overlay()
    check_eq(#player.damage, 1, "then the blueprint's damage, found on a parent blueprint")
    check(player.damage[1][1] >= 1000000, "enough to destroy")
    check_eq(player.damage[1][2], player, "the player as the instigator, as the game's own default death info has it")
    advance(2)
    Game.update_overlay()
    check_eq(#player.damage, 1, "only once")
    check(logs[#logs]:find("still lives after both ways", 1, true), "reported: " .. logs[#logs])
end)

test("a DeathLink never calls the interface's OnApplyDamage on a player whose blueprint doesn't override it (test 38)", function()
    local Game, _, _, advance = load_game({ class = fake_delegate({}) })
    local logs = {}
    RQAP.log = function(text) logs[#logs + 1] = text end
    deathlink_objects({ ["/Script/RoboQuest.Character_Player:OnApplyDamage"] = true })
    local player = deathlink_player({
        "BlueprintGeneratedClass /Game/Blueprint/Player/BP_APlayer.BP_APlayer_C",
        "Class /Script/RoboQuest.Character_Player",
    }, true)
    Game.adapter.kill_player()
    advance(2)
    Game.update_overlay()
    check_eq(#player.damage, 0, "native classes are not asked")
    check(logs[#logs]:find("no OnApplyDamage to try", 1, true), "reported: " .. logs[#logs])
end)

test("an earned weapon card held back from its notification asks for a save scan at once (test 38)", function()
    local dirty = 0
    local Game, hooks = load_game({ class = fake_delegate({}) }, {
        weapon_card_percent = function() return 100 end,
        hides_found_cards = function() return true end,
        mark_dirty = function() dirty = dirty + 1 end,
    })
    local gi = object({ DelegateOnUpgradeCompendiumEntry = fake_delegate({ { object({}), "OnUpgradeCompendiumEntry" } }) })
    local world = FindFirstOf("World")
    world.OwningGameInstance = gi
    _G.FindFirstOf = (function(original)
        return function(class)
            if class == "World" then return world end
            return original(class)
        end
    end)(FindFirstOf)
    hooks["/Script/RoboQuest.CurrentWeaponWatcher:OnIncreaseCompendiumWeaponCompletion"].pre({}, { get = function() return "LongBow" end })
    check_eq(dirty, 1, "the next tick's scan finds the card, not the periodic one up to 5 s later")
end)

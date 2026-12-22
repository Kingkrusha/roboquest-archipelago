-- rqap_fannypack.lua: key 3 for the third weapon and the Fanny Pack's entry in the gadget area.

local function object(fields)
    local o = fields or {}
    o.valid = true
    function o:IsValid() return self.valid end
    return o
end

-- How the game's Switch action behaves: it switches to weaponsList[switch-to index].
local function setup(count, held)
    local w = { logs = {}, now = 0, camp = false, owns = true, menu = false, selectors = {}, started = 0, props = {} }
    local weapons = {}
    for i = 1, count do weapons[i] = object({ name = "weapon " .. i }) end
    w.player = object({ weaponsList = weapons, currentWeapon = weapons[held], RQAPWeaponIndex = held - 1,
        RQAPSwitchToIndex = held - 1, input = true })
    function w.player:IsInputEnabled() return self.input end
    function w.player:TryStartAction(action)
        check_eq(action, 5, "the Switch action")
        w.started = w.started + 1
        self.RQAPWeaponIndex = self.RQAPSwitchToIndex
        self.currentWeapon = self.weaponsList[self.RQAPWeaponIndex + 1]
        return true
    end
    w.controller = object({ lastSwitchIndex = 0, IsInputEnabled = function() return true end })
    _G.PropertyTypes = { IntProperty = "int" }
    _G.Key = { THREE = "3" }
    _G.RegisterCustomProperty = function(info) w.props[info.Name] = info end
    _G.RegisterKeyBind = function(key, fn) if key == "3" then w.press = fn end end
    _G.ExecuteInGameThread = function(fn) fn() end
    _G.FName = function(name) return { ToString = function() return name end } end
    w.entry_class = object({})
    w.fallback_icon = object({})
    _G.StaticFindObject = function(path)
        if path:find("Default__WidgetBlueprintLibrary", 1, true) then
            return object({ Create = function(_, _, class)
                check_eq(class, w.entry_class, "class")
                return object({
                    RowHandle = {}, Row = {},
                    Image_Icon = { Brush = { ResourceObject = w.fallback_icon } },
                    OnSelectedArtefact = { Add = function(_, target, fn)
                        w.bound = { target = target, fn = fn:ToString() }
                    end },
                })
            end })
        end
        return w.entry_class
    end
    _G.FindAllOf = function() w.searches = (w.searches or 0) + 1; return w.selectors end
    package.loaded.rqap_fannypack = nil
    w.module = require("rqap_fannypack")
    w.module.install({
        log = function(text) w.logs[#w.logs + 1] = text end,
        clock = function() return w.now end,
        valid = function(o) return o ~= nil and o.IsValid ~= nil and o:IsValid() end,
        address = function(o) return o end,
        each_element = function(list, fn) for _, e in ipairs(list) do fn(e) end end,
        world = function() return object({}) end,
        player = function() return w.player end,
        controller = function() return w.controller end,
        at_basecamp = function() return w.camp end,
        owns = function() return w.owns end,
        menu_open = function() return w.menu end,
    })
    function w.tick() w.now = w.now + 1; w.module.update() end
    return w
end

local function selector()
    local s = object({ registered = {}, WidgetParentRef = object({}) })
    local children = { object({ RowHandle = { RowName = FName("Grapple") } }) }
    s.children = children
    s.WBox_ArtefactContents = object({
        GetAllChildren = function() return children end,
        AddChildToWrapBox = function(_, child)
            check_eq(child.RowHandle.RowName:ToString(), "BackPack", "row set before it is added")
            children[#children + 1] = child
        end,
    })
    function s:RegisterEntry(entry) self.registered[#self.registered + 1] = entry end
    return s
end

test("key 3 switches to the third weapon the way the game's keys do", function()
    local w = setup(3, 2)
    check_eq(w.props.RQAPWeaponIndex.OffsetInternal, 0x4EB8, "current index")
    check_eq(w.props.RQAPSwitchToIndex.OffsetInternal, 0x4EBC, "switch-to index")
    w.press()
    check_eq(w.player.currentWeapon.name, "weapon 3", "in hand")
    check_eq(w.controller.lastSwitchIndex, 1, "the last weapon button goes back")
    w.press()
    check_eq(w.started, 1, "already in hand")
end)

test("key 3 does nothing with two weapons, in a menu or without input", function()
    local w = setup(2, 1)
    w.press()
    check_eq(w.started, 0, "two weapons")
    w = setup(3, 1)
    w.menu = true
    w.press()
    check_eq(w.started, 0, "connection screen open")
    w.menu, w.player.input = false, false
    w.press()
    check_eq(w.started, 0, "no input")
    check_eq(w.player.RQAPSwitchToIndex, 0, "index untouched")
end)

test("key 3 writes nothing when the index isn't the weapon in hand (a changed game)", function()
    local w = setup(3, 1)
    w.player.RQAPWeaponIndex = 1078530011
    w.press()
    check_eq(w.started, 0, "not started")
    check_eq(w.player.RQAPSwitchToIndex, 0, "index untouched")
    check_eq(#w.logs, 1, "logged")
end)

test("the gadget area gets one Fanny Pack entry", function()
    local w = setup(2, 1)
    w.camp = true
    local s = selector()
    w.selectors = { object({}), s } -- the first: a template without a list
    w.tick()
    w.tick()
    check_eq(#s.children, 2, "one entry added")
    check_eq(#s.registered, 1, "registered once")
    check_eq(s.children[2].ArtefactSelectorRef, s, "knows its area")
    check_eq(w.bound.target, s.WidgetParentRef, "its name goes through the menu's tooltip")
    check_eq(w.bound.fn, "DisplayArtefactTooltip", "tooltip function")
    check_eq(s.children[2].Row.IconOutline, w.fallback_icon, "the tooltip gets the entry's icon")
    local again = selector() -- opened again: a new widget
    w.selectors = { again }
    w.tick()
    check_eq(#again.children, 2, "added to the new one")
end)

test("no Fanny Pack entry before the item is received, or in a run", function()
    local w = setup(2, 1)
    local s = selector()
    w.selectors = { s }
    w.tick()
    w.camp, w.owns = true, false
    w.tick()
    check_eq(#s.children, 1, "nothing added")
    check_eq(w.searches, nil, "and nothing searched")
end)

test("a gadget area that refuses the entry is not tried every tick", function()
    local w = setup(2, 1)
    w.camp = true
    local s = selector()
    s.RegisterEntry = function() error("no") end
    s.WBox_ArtefactContents.AddChildToWrapBox = function() error("no") end
    w.selectors = { s }
    w.tick()
    w.tick()
    check_eq(#w.logs, 1, "logged once")
end)

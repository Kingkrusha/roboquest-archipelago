-- rqap_connect.lua (the connection screen) against fake UMG objects and a fake native bridge.

local function world()
    local w = { constructed = {}, viewport = {}, input = {}, pc = nil, binds = {} }
    local function object(class)
        local o = { class = class, valid = true }
        function o:IsValid() return self.valid end
        return o
    end
    local library = object("library")
    function library:SetInputMode_UIOnlyEx(pc, focus) w.input[#w.input + 1] = { "ui", focus } end
    function library:SetInputMode_GameOnly() w.input[#w.input + 1] = { "game" } end
    function library:SetInputMode_GameAndUIEx() w.input[#w.input + 1] = { "game and ui" } end
    function _G.StaticFindObject(path)
        if path == "/Script/UMG.Default__WidgetBlueprintLibrary" then return library end
        return object(path)
    end
    function _G.FName(name) return name end
    function _G.FText(text) return { text = text, ToString = function() return text end } end
    function _G.StaticConstructObject(class, outer, name)
        local kind = class.class:match("UMG%.(.+)$")
        local o = object(kind)
        o.outer, o.name = outer, name
        w.constructed[kind] = w.constructed[kind] or {}
        table.insert(w.constructed[kind], o)
        local function slot() return setmetatable({}, { __index = function() return function() end end }) end
        if kind == "UserWidget" then
            function o:AddToViewport() w.viewport[self] = true end
            function o:RemoveFromParent() w.viewport[self] = nil end
        elseif kind == "CanvasPanel" then
            function o:AddChildToCanvas() return slot() end
        elseif kind == "VerticalBox" then
            function o:AddChildToVerticalBox() return slot() end
        elseif kind == "HorizontalBox" then
            function o:AddChildToHorizontalBox() return slot() end
        elseif kind == "TextBlock" then
            o.Font = {}
            function o:SetText(text) self.text = text.text end
        elseif kind == "EditableTextBox" then
            o.WidgetStyle = { Font = {} }
            function o:SetText(text) self.text = text.text end
            function o:GetText() return FText(self.text) end
            function o:SetHintText(text) self.hint = text.text end
            function o:SetIsPassword(on) self.password = on end
        elseif kind == "Button" then
            function o:SetContent(child) self.content = child end
            function o:IsPressed() return self.down == true end
        elseif kind == "Border" then
            function o:SetContent(child) self.content = child end
            function o:SetBrushColor() end
            function o:SetPadding() end
        end
        return o
    end
    function _G.FindFirstOf(class)
        if class == "PlayerController" then return w.pc end
        return nil
    end
    function _G.RegisterKeyBind(key, fn) w.binds[key] = fn end
    _G.Key = { F7 = "F7", RETURN = "RETURN" }
    function _G.ExecuteInGameThread(fn) fn() end
    package.loaded.UEHelpers = nil
    package.preload.UEHelpers = function() error("no helpers here") end
    w.new_pc = function()
        w.pc = object("pc")
        w.pc.bShowMouseCursor = false
        return w.pc
    end
    return w
end

local function bridge(config)
    local b = { cfg = config, state = "disconnected", saved = {}, connects = 0, disconnects = 0 }
    function b.config() return b.cfg end
    function b.status() return b.state end
    function b.set_connection(server, slot, password)
        b.saved[#b.saved + 1] = { server, slot, password }
        b.cfg.server, b.cfg.slot = server, slot
        if password ~= nil then b.cfg.has_password = password ~= "" end
    end
    function b.disconnect() b.disconnects = b.disconnects + 1; b.state = "disconnected" end
    return b
end

local function load(config)
    local w = world()
    package.loaded.rqap_connect = nil
    local Connect = require("rqap_connect")
    local b = bridge(config or { server = "archipelago.gg:38281", slot = "YourSlotName", has_password = false })
    local logic = { connect = function() b.connects = b.connects + 1; b.state = "connecting" end }
    local now = 0
    Connect.install(b, logic, function() return now end)
    return Connect, w, b, function(seconds) now = now + seconds end
end

local function fields(w) return w.constructed.EditableTextBox end
local function buttons(w) return w.constructed.Button end
local function click(Connect, b)
    b.down = true
    Connect.poll()
    b.down = false
    Connect.poll()
end

test("the connection screen waits for a player controller, then opens with the saved server and no placeholder slot", function()
    local Connect, w = load()
    check(not Connect.open(), "no controller yet")
    w.new_pc()
    Connect.poll()
    check(Connect.is_open(), "opened once there is one")
    check_eq(fields(w)[1].text, "archipelago.gg:38281", "server")
    check_eq(fields(w)[2].text, "", "the example's slot name is not filled in")
    check(fields(w)[3].password, "password hidden")
    check(w.pc.bShowMouseCursor, "mouse shown")
    check_eq(w.input[1][1], "ui", "keyboard to the panel")
    check(w.input[1][2] == fields(w)[2], "the slot field has focus")
end)

test("Connect saves what was typed and connects; the panel closes a little after the server accepts", function()
    local Connect, w, b, wait = load()
    w.new_pc()
    Connect.open()
    fields(w)[1].text = " localhost:38281 "
    fields(w)[2].text = "RQTest"
    click(Connect, buttons(w)[1])
    check_eq(#b.saved, 1, "saved")
    check_eq(b.saved[1][1], "localhost:38281", "server trimmed")
    check_eq(b.saved[1][2], "RQTest", "slot")
    check_eq(b.saved[1][3], "", "no password")
    check_eq(b.connects, 1, "connected")
    b.state = "connected"
    Connect.poll()
    check(Connect.is_open(), "still showing the result")
    local status = w.constructed.TextBlock
    local shown = false
    for _, block in ipairs(status) do
        if block.text == "Connected as RQTest." then shown = true end
    end
    check(shown, "status line says connected")
    wait(3)
    Connect.poll()
    check(not Connect.is_open(), "closed")
    check(not w.pc.bShowMouseCursor, "mouse hidden again")
    check_eq(w.input[#w.input][1], "game", "game input back")
end)

test("opened while connected, the panel stays until closed (0.3.0 test: it closed before Dominic could type)", function()
    local Connect, w, b, wait = load({ server = "localhost:38281", slot = "RQTest" })
    b.state = "connected"
    w.new_pc()
    Connect.open()
    Connect.poll()
    wait(10)
    Connect.poll()
    check(Connect.is_open(), "still open")
    -- Connecting from it to another server closes it once that one accepts.
    fields(w)[1].text = "localhost:38282"
    click(Connect, buttons(w)[1])
    check_eq(b.connects, 1, "connected again")
    b.state = "connected"
    Connect.poll()
    wait(3)
    Connect.poll()
    check(not Connect.is_open(), "closed after the new connection")
end)

test("an empty slot name isn't sent; Close closes; the saved password is kept when left empty", function()
    local Connect, w, b = load({ server = "localhost:1", slot = "Me", has_password = true })
    w.new_pc()
    Connect.open()
    fields(w)[2].text = ""
    click(Connect, buttons(w)[1])
    check_eq(b.connects, 0, "nothing sent")
    fields(w)[2].text = "Me"
    b.state = "refused"
    click(Connect, buttons(w)[1])
    check_eq(#b.saved, 0, "same server and slot, password kept: nothing to save")
    check_eq(b.disconnects, 1, "the refused connection dropped first")
    check_eq(b.connects, 1, "connected again")
    click(Connect, buttons(w)[2])
    check(not Connect.is_open(), "closed")
end)

test("a refused slot opens the screen; F7 toggles it; Enter connects (test: Dominic 2026-12-04)", function()
    local Connect, w, b = load({ server = "localhost:1", slot = "Me", has_password = false })
    w.new_pc()
    Connect.poll()
    check(not Connect.is_open(), "closed while all is well")
    b.state = "refused"
    Connect.poll()
    check(Connect.is_open(), "opened when refused")
    w.binds.F7()
    check(not Connect.is_open(), "F7 closes")
    w.binds.F7()
    check(Connect.is_open(), "F7 opens")
    w.binds.RETURN()
    Connect.poll()
    check_eq(b.connects, 1, "Enter connects")
    check(Connect.needs_setup({ slot = "YourSlotName" }) and Connect.needs_setup({ slot = "" }), "needs setup")
    check(not Connect.needs_setup({ slot = "Me" }), "a real slot doesn't")
end)

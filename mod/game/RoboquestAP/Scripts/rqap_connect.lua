-- The connection screen (Dominic, 2026-12-04): a small panel in the middle of the screen where the server
-- address, slot name and password are typed in, with Connect and Close buttons. F7 (or the console command
-- ap_menu) opens and closes it; it opens by itself when no slot is set up yet or the server refused the slot.
--
-- Built at runtime like the on-screen messages: a UserWidget with a widget tree of stock UMG widgets. Lua
-- can't bind the buttons' click events, so while the panel is open it is polled every few frames: a button
-- that was pressed and is let go counts as a click, and Enter connects. Connect saves config.json through the
-- native part (RQAP.set_connection) and connects. If anything here fails, the console commands still work.
-- UNCONFIRMED in game: all of it.

local Connect = {
    KEY = "F7",
    POLL_MS = 40,
    CLOSE_AFTER_CONNECT = 2, -- seconds the panel stays up showing "Connected"
    PLACEHOLDER_SLOT = "YourSlotName", -- config.example.json's
}

local rqap, logic, clock
local log = function(text)
    if RQAP and RQAP.log then
        RQAP.log(tostring(text))
    else
        print("[RoboquestAP] " .. tostring(text) .. "\n")
    end
end

local panel -- { widget =, server =, slot =, password =, connect =, close =, status = }
local open = false
local want_open = false -- open as soon as there is a player controller
local was_cursor = false
local pressed = {} -- button name -> it was down at the last poll
local connected_at = nil
-- Only a connection made from the panel closes it by itself: opened with F7 while already connected, it stays
-- (Dominic, 0.3.0 test: it closed before he could type).
local connecting = false
local last_status = nil
local serial = 0
local disabled = false
local enter_queued = false

local function valid(object)
    return object ~= nil and object.IsValid ~= nil and object:IsValid()
end

local function find(path)
    local object = StaticFindObject(path)
    if not valid(object) then
        error("missing " .. path)
    end
    return object
end

local function controller()
    local ok, helpers = pcall(require, "UEHelpers")
    if ok and helpers and helpers.GetPlayerController then
        local ok_pc, pc = pcall(helpers.GetPlayerController)
        if ok_pc and valid(pc) then
            return pc
        end
    end
    local ok_pc, pc = pcall(FindFirstOf, "PlayerController")
    return ok_pc and valid(pc) and pc or nil
end

local function widget_library()
    return find("/Script/UMG.Default__WidgetBlueprintLibrary")
end

local function construct(class, outer, name)
    serial = serial + 1
    return StaticConstructObject(find("/Script/UMG." .. class), outer, FName("RQAP_Connect_" .. name .. "_" .. serial))
end

local function text_block(tree, text, size)
    local block = construct("TextBlock", tree, "Text")
    block:SetText(FText(text))
    pcall(function() block.Font.Size = size or 20 end)
    return block
end

local function add(box, child, top)
    local slot = box:AddChildToVerticalBox(child)
    pcall(function() slot:SetPadding({ Left = 0, Top = top or 6, Right = 0, Bottom = 0 }) end)
    return slot
end

local function field(tree, box, label, value, hint)
    add(box, text_block(tree, label, 18), 12)
    local edit = construct("EditableTextBox", tree, "Field")
    edit:SetText(FText(value or ""))
    pcall(function() edit:SetHintText(FText(hint or "")) end)
    pcall(function() edit.WidgetStyle.Font.Size = 20 end)
    add(box, edit, 4)
    return edit
end

local function button(tree, label)
    local b = construct("Button", tree, "Button")
    b:SetContent(text_block(tree, label, 20))
    return b
end

local function build(outer)
    local config = rqap.config()
    local widget = construct("UserWidget", outer, "Panel")
    local tree = construct("WidgetTree", widget, "Tree")
    widget.WidgetTree = tree
    local canvas = construct("CanvasPanel", tree, "Canvas")
    tree.RootWidget = canvas
    local border = construct("Border", tree, "Background")
    pcall(function() border:SetBrushColor({ R = 0.02, G = 0.02, B = 0.05, A = 0.92 }) end)
    pcall(function() border:SetPadding({ Left = 28, Top = 22, Right = 28, Bottom = 22 }) end)
    local slot = canvas:AddChildToCanvas(border)
    pcall(function() slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } }) end)
    pcall(function() slot:SetAlignment({ X = 0.5, Y = 0.5 }) end)
    pcall(function() slot:SetPosition({ X = 0, Y = 0 }) end)
    pcall(function() slot:SetSize({ X = 640, Y = 470 }) end)
    local box = construct("VerticalBox", tree, "Box")
    border:SetContent(box)
    add(box, text_block(tree, "Archipelago", 32), 0)
    local slot_value = config.slot ~= Connect.PLACEHOLDER_SLOT and config.slot or ""
    local p = { widget = widget }
    p.server = field(tree, box, "Server address", config.server, "archipelago.gg:38281")
    p.slot = field(tree, box, "Slot name", slot_value, "Your slot name from the YAML")
    p.password = field(tree, box, "Password",
        "", config.has_password and "(saved; type a new one to change it)" or "Leave empty if the room has none")
    pcall(function() p.password:SetIsPassword(true) end)
    local buttons = construct("HorizontalBox", tree, "Buttons")
    p.connect = button(tree, "Connect")
    p.close = button(tree, "Close")
    local first = buttons:AddChildToHorizontalBox(p.connect)
    pcall(function() first:SetPadding({ Left = 0, Top = 0, Right = 16, Bottom = 0 }) end)
    buttons:AddChildToHorizontalBox(p.close)
    add(box, buttons, 18)
    p.status = text_block(tree, "", 18)
    add(box, p.status, 14)
    add(box, text_block(tree, Connect.KEY .. " opens and closes this panel. Enter connects.", 14), 10)
    widget:AddToViewport(2000)
    return p
end

local function read(edit)
    local ok, text = pcall(function() return edit:GetText():ToString() end)
    return ok and tostring(text):match("^%s*(.-)%s*$") or ""
end

local function set_status(text)
    if panel and valid(panel.status) then
        pcall(function() panel.status:SetText(FText(text)) end)
    end
end

local STATUS_TEXT = {
    connecting = "Connecting ...",
    connected = "Connected.",
    refused = "The server refused the connection: check the slot name and password.",
    disconnected = "Not connected.",
    wrong_seed = "This save profile belongs to another seed. Set a new \"profile\" in config.json and restart the game.",
}

-- The profile the game started with. A mod build that makes a profile for a new seed by itself (2026-12-09)
-- writes the new one into config.json when it meets the new seed; an older build leaves it as it was.
local start_profile = nil

local function status_text(status)
    local text = STATUS_TEXT[status] or tostring(status)
    if status == "connected" then
        text = "Connected as " .. tostring(rqap.config().slot) .. "."
    elseif status == "wrong_seed" then
        local profile = rqap.config().profile
        if start_profile and profile and profile ~= start_profile then
            text = "This is a new seed. Close the game and start it again to play it on a fresh save."
        end
    end
    return text
end

function Connect.close()
    if not open then
        return
    end
    open = false
    connected_at = nil
    connecting = false
    pressed = {}
    if panel and valid(panel.widget) then
        pcall(function() panel.widget:RemoveFromParent() end)
    end
    panel = nil
    local pc = controller()
    if pc then
        pcall(function() pc.bShowMouseCursor = was_cursor end)
        pcall(function()
            if was_cursor then
                widget_library():SetInputMode_GameAndUIEx(pc, nil, 0, false)
            else
                widget_library():SetInputMode_GameOnly(pc)
            end
        end)
    end
end

-- Opens the panel; false (and want_open kept) while there is no player controller yet.
function Connect.open()
    if open or disabled then
        return open
    end
    local pc = controller()
    if not pc then
        want_open = true
        return false
    end
    local ok, result = pcall(build, pc)
    if not ok then
        disabled = true
        want_open = false
        log("Connection screen is off: " .. tostring(result) .. ". Use the console: ap_connect <server:port> <slot> [password]")
        return false
    end
    panel, open, want_open = result, true, false
    last_status = nil
    local ok_cursor, cursor = pcall(function() return pc.bShowMouseCursor end)
    was_cursor = ok_cursor and cursor == true
    pcall(function() pc.bShowMouseCursor = true end)
    local focus_ok, err = pcall(function() widget_library():SetInputMode_UIOnlyEx(pc, panel.slot, 0) end)
    if not focus_ok then
        log("Connection screen: keyboard focus not set: " .. tostring(err))
    end
    set_status(status_text(rqap.status()))
    log("Connection screen opened")
    return true
end

function Connect.toggle()
    if open then
        Connect.close()
    else
        Connect.open()
    end
end

function Connect.is_open()
    return open
end

-- Saves what was typed and connects (again).
function Connect.submit()
    if not open then
        return
    end
    local server, slot, password = read(panel.server), read(panel.slot), read(panel.password)
    if server == "" or slot == "" then
        set_status("Enter the server address and your slot name.")
        return
    end
    local config = rqap.config()
    if password == "" and config.has_password and config.server == server and config.slot == slot then
        password = nil -- keep the saved one
    end
    if password ~= nil then
        rqap.set_connection(server, slot, password)
    elseif config.server ~= server or config.slot ~= slot then
        rqap.set_connection(server, slot)
    end
    if rqap.status() ~= "disconnected" then
        rqap.disconnect()
    end
    log("Connection screen: connecting to " .. server .. " as " .. slot)
    logic:connect()
    connected_at = nil
    connecting = true
    set_status(status_text(rqap.status()))
end

local function clicked(name, b)
    local ok, down = pcall(function() return b:IsPressed() end)
    down = ok and down == true
    local was = pressed[name]
    pressed[name] = down
    return was and not down
end

-- Called often from the game thread (every POLL_MS).
local watched_status = nil -- the connection's state at the last poll, open or not
function Connect.poll()
    local ok_status, now_status = pcall(rqap.status)
    if ok_status and now_status ~= watched_status then
        watched_status = now_status
        Connect.on_status(now_status)
    end
    if want_open and not open then
        Connect.open()
    end
    if enter_queued then
        enter_queued = false
        Connect.submit()
    end
    if not open then
        return
    end
    if not panel or not valid(panel.widget) then
        -- A level load took the panel away: built again.
        open, panel = false, nil
        Connect.open()
        return
    end
    if clicked("connect", panel.connect) then
        Connect.submit()
    elseif clicked("close", panel.close) then
        Connect.close()
        return
    end
    local status = rqap.status()
    if status ~= last_status then
        last_status = status
        set_status(status_text(status))
        if status == "connected" and connecting then
            connecting = false
            connected_at = clock()
        end
    end
    if connected_at and clock() - connected_at >= Connect.CLOSE_AFTER_CONNECT then
        Connect.close()
    end
end

-- The server said no (wrong slot or password): the panel opens so it can be fixed.
function Connect.on_status(status)
    if (status == "refused" or status == "wrong_seed") and not open then
        want_open = true
    end
end

-- Whether the saved connection can't be used as it is (no slot yet).
function Connect.needs_setup(config)
    return config.slot == nil or config.slot == "" or config.slot == Connect.PLACEHOLDER_SLOT
end

function Connect.install(rqap_, logic_, clock_)
    rqap, logic, clock = rqap_, logic_, clock_
    local ok, config = pcall(rqap.config)
    start_profile = ok and type(config) == "table" and config.profile or nil
    if type(RegisterKeyBind) == "function" and type(Key) == "table" then
        pcall(RegisterKeyBind, Key[Connect.KEY], function()
            ExecuteInGameThread(Connect.toggle)
        end)
        pcall(RegisterKeyBind, Key.RETURN, function()
            if open then
                enter_queued = true
            end
        end)
    end
end

return Connect

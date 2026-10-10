-- On-screen notifications: the last few Archipelago messages (items received and sent, DeathLink,
-- connection) in a corner of the screen, each for a few seconds.
--
-- The game has no text chat, so this builds a small UMG widget at runtime (a UserWidget holding one
-- TextBlock) and adds it to the viewport. The game removes it when a level loads; it is rebuilt on
-- the next message. If anything here fails, messages still go to the log and the UE4SS console.

local Overlay = {
    MAX_LINES = 4,  -- older lines make way for new ones
    SECONDS = 10,
}

local log = function(text)
    if RQAP and RQAP.log then
        RQAP.log(tostring(text))
    else
        print("[RoboquestAP] " .. tostring(text) .. "\n")
    end
end

local lines = {}         -- { text = ..., expires = ... }, oldest first
local widget, text_block
local serial = 0
local disabled = false
local dirty = false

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

local function build(outer)
    serial = serial + 1
    local suffix = tostring(serial)
    local new_widget = StaticConstructObject(find("/Script/UMG.UserWidget"), outer, FName("RQAP_Overlay_" .. suffix))
    local tree = StaticConstructObject(find("/Script/UMG.WidgetTree"), new_widget, FName("RQAP_OverlayTree_" .. suffix))
    new_widget.WidgetTree = tree
    local canvas = StaticConstructObject(find("/Script/UMG.CanvasPanel"), tree, FName("RQAP_OverlayCanvas_" .. suffix))
    tree.RootWidget = canvas
    local text = StaticConstructObject(find("/Script/UMG.TextBlock"), tree, FName("RQAP_OverlayText_" .. suffix))
    pcall(function() text:SetShadowOffset({ X = 1.5, Y = 1.5 }) end)
    pcall(function() text:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.9 }) end)
    pcall(function() text.Font.Size = 30 end)
    local slot = canvas:AddChildToCanvas(text)
    slot:SetAutoSize(true)
    slot:SetPosition({ X = 40, Y = 180 })
    new_widget:AddToViewport(1000)
    widget, text_block = new_widget, text
    if serial == 1 then
        log("On-screen messages: widget added to the screen")
    end
end

local function ensure_widget(outer)
    if valid(widget) and valid(text_block) then
        local ok, shown = pcall(function() return widget:IsInViewport() end)
        if ok and shown then
            return true
        end
    end
    if not valid(outer) then
        return false
    end
    build(outer)
    return true
end

-- Queues a line. Shown on the next update.
function Overlay.show(text, now)
    lines[#lines + 1] = { text = tostring(text), expires = (now or 0) + Overlay.SECONDS }
    while #lines > Overlay.MAX_LINES do
        table.remove(lines, 1)
    end
    dirty = true
end

-- Call from the game thread now and then. outer is the game instance (keeps the widget's world).
function Overlay.update(now, outer)
    if disabled then
        return
    end
    for i = #lines, 1, -1 do
        if lines[i].expires <= now then
            table.remove(lines, i)
            dirty = true
        end
    end
    if not dirty then
        return
    end
    if #lines == 0 and not valid(widget) then
        dirty = false
        return
    end
    local ok, err = pcall(function()
        if not ensure_widget(outer) then
            return
        end
        local texts = {}
        for i, line in ipairs(lines) do
            texts[i] = line.text
        end
        text_block:SetText(FText(table.concat(texts, "\n")))
        dirty = false
    end)
    if not ok then
        disabled = true
        log("On-screen messages are off: " .. tostring(err))
    end
end

return Overlay

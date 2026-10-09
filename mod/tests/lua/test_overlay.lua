-- rqap_overlay.lua against fake UMG objects, shaped like UE4SS's Lua objects.

local function fake_umg()
    local umg = { built = 0, viewport = {} }
    local function object(class)
        local o = { class = class, valid = true }
        function o:IsValid() return self.valid end
        return o
    end
    function _G.StaticFindObject(path) return object(path) end
    function _G.FName(name) return name end
    function _G.FText(text) return { text = text } end
    function _G.StaticConstructObject(class, outer, name)
        local o = object(class.class)
        o.outer, o.name = outer, name
        if class.class == "/Script/UMG.UserWidget" then
            umg.built = umg.built + 1
            function o:AddToViewport() umg.viewport[self] = true end
            function o:IsInViewport() return umg.viewport[self] == true end
        elseif class.class == "/Script/UMG.CanvasPanel" then
            function o:AddChildToCanvas()
                return { SetAutoSize = function() end, SetPosition = function() end }
            end
        elseif class.class == "/Script/UMG.TextBlock" then
            o.Font = {}
            function o:SetText(text) umg.text = text.text end
        end
        return o
    end
    return umg
end

local function fresh_overlay()
    package.loaded.rqap_overlay = nil
    return require("rqap_overlay")
end

test("overlay shows the latest lines and expires them", function()
    local umg = fake_umg()
    local Overlay = fresh_overlay()
    local gi = { IsValid = function() return true end }
    for i = 1, 7 do
        Overlay.show("line " .. i, 0)
    end
    Overlay.update(1, gi)
    check_eq(umg.built, 1, "one widget")
    check_eq(umg.text, "line 3\nline 4\nline 5\nline 6\nline 7", "last five lines")
    Overlay.show("late", 5)
    Overlay.update(6, gi)
    check_eq(umg.text, "line 4\nline 5\nline 6\nline 7\nlate", "still five")
    Overlay.update(Overlay.SECONDS + 1, gi)
    check_eq(umg.text, "late", "old lines expire")
    Overlay.update(Overlay.SECONDS + 6, gi)
    check_eq(umg.text, "", "empty when all expired")
end)

test("overlay rebuilds after a level load removes it", function()
    local umg = fake_umg()
    local Overlay = fresh_overlay()
    local gi = { IsValid = function() return true end }
    Overlay.show("one", 0)
    Overlay.update(0, gi)
    umg.viewport = {} -- the game cleared the viewport
    Overlay.show("two", 1)
    Overlay.update(1, gi)
    check_eq(umg.built, 2, "rebuilt")
    check_eq(umg.text, "one\ntwo", "both lines")
end)

test("overlay turns itself off when UMG is missing", function()
    fake_umg()
    _G.StaticFindObject = function() return nil end
    local Overlay = fresh_overlay()
    Overlay.show("one", 0)
    Overlay.update(0, { IsValid = function() return true end }) -- must not raise
    Overlay.show("two", 0)
    Overlay.update(0, { IsValid = function() return true end })
end)

-- Runs the real main.lua under rqap_lua_host: the real native bridge (offline) and a stand-in for the
-- UE4SS API, to catch load errors and check the hooks and commands are wired up.
--   rqap_lua_host <scratch mod dir> tests/lua/host_main.lua <path to game/RoboquestAP/Scripts>
local scripts = arg[1]
package.path = scripts .. "/?.lua;" .. package.path

local hooks, commands, loops = {}, {}, {}
function RegisterHook(path, fn) hooks[path] = fn end
function RegisterConsoleCommandHandler(name, fn) commands[name] = fn end
function LoopAsync(ms, fn) loops[#loops + 1] = fn end
function ExecuteInGameThread(fn) fn() end
function FindFirstOf() return nil end
function FName(text) return { ToString = function() return text end } end

local function fail(message)
    error(message, 2)
end

assert(RQAP and RQAP.version, "native bridge missing")
dofile(scripts .. "/main.lua")

-- Hooks get registered on the first tick.
assert(#loops == 1, "one game loop")
loops[1]()
local expected = {
    "/Game/Blueprint/GameSystem/GameInstance/BP_AGameInstance.BP_AGameInstance_C:UnlockPermanentReward",
    "/Script/RoboQuest.APlayerController:OnClientEndGame",
    "/Script/RoboQuest.Character_Player:CreateMetaReward",
}
for _, path in ipairs(expected) do
    if not hooks[path] then fail("hook not registered: " .. path) end
end
for _, name in ipairs({ "ap_connect", "ap_status", "ap_disconnect", "ap_say", "ap_resync" }) do
    if not commands[name] then fail("command missing: " .. name) end
end

-- A key found in the game becomes a check in the real AP profile (offline: saved, sent later).
local param = function(value) return { get = function() return value end } end
hooks["/Game/Blueprint/GameSystem/GameInstance/BP_AGameInstance.BP_AGameInstance_C:UnlockPermanentReward"](nil, param(8))
local ids = require("rqap_ids")
assert(RQAP.is_checked(ids.LOCATIONS["Find Quarry Key"]), "key check recorded")

-- Story unlocks pass an FName.
hooks["/Script/RoboQuest.APlayerController:UnlockStory"](nil, param(FName("Slim_Ruins_01")))
assert(RQAP.is_checked(ids.LOCATIONS["Data Log: Slim (Ruins 1)"]), "data log check recorded")

-- Console: set the connection; config.json is written by the native side.
commands.ap_connect("ap_connect localhost:1 Tester", { "localhost:1", "Tester" }, nil)
assert(RQAP.config().slot == "Tester", "slot saved")
RQAP.disconnect()
commands.ap_status("ap_status", {}, nil)

-- Values survive the JSON round trip.
RQAP.set("probe", { a = 1, list = { 1, 2, 3 }, flag = true })
local probe = RQAP.get("probe")
assert(probe.a == 1 and #probe.list == 3 and probe.flag == true, "get/set round trip")
RQAP.set("probe", nil)
assert(RQAP.get("probe") == nil, "set nil removes")
print("host_main: ok")

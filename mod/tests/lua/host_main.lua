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
function FName(text) return { ToString = function() return text end } end

-- A stand-in game instance whose save holds UE4SS-style containers.
local function param(value) return { get = function() return value end } end
local function tset(values)
    return { values = values, ForEach = function(self, fn) for _, v in ipairs(self.values) do fn(param(v)) end end }
end
local function tarray(values)
    return { values = values, ForEach = function(self, fn) for i, v in ipairs(self.values) do fn(i, param(v)) end end }
end
local function tmap(entries)
    return { entries = entries, ForEach = function(self, fn) for k, v in pairs(self.entries) do fn(param(FName(k)), param(v)) end end }
end
local valid = function() return true end
local save = {
    IsValid = valid,
    PermanentRewards = tset({ 59 }),
    UnlockedArtefacts = tset({}),
    UnlockedPlayerClasses = tset({ FName("Guardian") }),
    CrystalsFound = tmap({}),
    Achievements = tarray({}),
}
local game_instance = { IsValid = valid, SaveGameProfile = save }
function FindFirstOf(name)
    if name == "BP_AGameInstance_C" then return game_instance end
    return nil
end

local function fail(message)
    error(message, 2)
end

assert(RQAP and RQAP.version, "native bridge missing")
dofile(scripts .. "/main.lua")

-- Hooks get registered on the first tick.
assert(#loops == 2, "the game loop and the connection screen's")
loops[1]()
local expected = {
    "/Game/Blueprint/GameSystem/GameInstance/BP_AGameInstance.BP_AGameInstance_C:UnlockPermanentReward",
    "/Script/RoboQuest.APlayerController:OnClientEndGame",
    "/Script/RoboQuest.Character_Player:CreateMetaReward",
}
for _, path in ipairs(expected) do
    if not hooks[path] then fail("hook not registered: " .. path) end
end
for _, name in ipairs({ "ap_connect", "ap_status", "ap_disconnect", "ap_say", "ap_resync", "ap_menu" }) do
    if not commands[name] then fail("command missing: " .. name) end
end

-- A key found in the game becomes a check in the real AP profile (offline: saved, sent later).
-- The first tick recorded the save's starting unlocks; a replayed one is not a check.
local unlock = hooks["/Game/Blueprint/GameSystem/GameInstance/BP_AGameInstance.BP_AGameInstance_C:UnlockPermanentReward"]
unlock(nil, param(59))
loops[1]()
local ids = require("rqap_ids")
assert(#RQAP.checked() == 0, "replayed unlock is not a check")
RQAP.scout({ 1, 2 }) -- not connected: nothing happens
table.insert(save.PermanentRewards.values, 8)
unlock(nil, param(8))
loops[1]()
assert(RQAP.is_checked(ids.LOCATIONS["Find Quarry Key"]), "key check recorded")
assert(RQAP.get("seen").rewards["8"], "save snapshot kept in the profile")

-- Story unlocks pass an FName.
hooks["/Script/RoboQuest.APlayerController:UnlockStory"](nil, param(FName("Slim_Ruins_01")))
assert(RQAP.is_checked(ids.LOCATIONS["Data Log: Genius Investment"]), "data log check recorded")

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

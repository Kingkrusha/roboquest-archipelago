-- RoboquestAP: Archipelago multiworld support for Roboquest.
--
-- The native half (dlls/main.dll) installs the RQAP global before this script runs: the server
-- connection, the AP profile and the separate save. This script hooks the game and runs the rules
-- in rqap_logic.lua.

if not RQAP then
    -- Probe mode: without the native part, only log the game events the mod listens to, so the hooks
    -- can be checked with a stock UE4SS before the mod DLL is built.
    print("[RoboquestAP] The native part (dlls/main.dll) is not loaded; Archipelago is off. Probe mode: logging game events.\n")
    require("rqap_probe")
    return
end

local ids = require("rqap_ids")
local names = require("rqap_names")
local Logic = require("rqap_logic")
local Game = require("rqap_game")

local function now()
    return os.clock()
end

local logic = Logic.new(RQAP, Game.adapter, ids, names)
Game.install(logic, now)
RQAP.log("RoboquestAP " .. RQAP.version .. " loaded")

-- Game-thread loop: registers hooks as their classes load, then polls the server.
local TICK_MS = 250
local hook_attempts = 0

local function tick()
    if hook_attempts >= 0 then
        hook_attempts = hook_attempts + 1
        if Game.register_pending_hooks() then
            hook_attempts = -1
        elseif hook_attempts == 240 then -- about a minute
            Game.report_pending_hooks()
        end
    end
    local ok, err = pcall(logic.tick, logic, now())
    if not ok then
        RQAP.log("tick failed: " .. tostring(err))
    end
    Game.update_overlay()
end

if LoopInGameThreadWithDelay then
    LoopInGameThreadWithDelay(TICK_MS, tick)
else
    LoopAsync(TICK_MS, function()
        ExecuteInGameThread(tick)
        return false
    end)
end

logic:start()

-- Console commands (open the console with the ~ key) ---------------------------------------------

local function reply(output, text)
    RQAP.log(text)
    if output and output.Log then
        pcall(output.Log, output, text)
    end
end

RegisterConsoleCommandHandler("ap_connect", function(_, params, output)
    if #params >= 2 then
        RQAP.set_connection(params[1], params[2], params[3] or "")
    elseif #params == 1 then
        reply(output, "Usage: ap_connect <server:port> <slot> [password]")
        return true
    end
    reply(output, "Connecting to " .. RQAP.config().server .. " ...")
    logic:connect()
    return true
end)

RegisterConsoleCommandHandler("ap_disconnect", function(_, _, output)
    RQAP.disconnect()
    reply(output, "Disconnected from Archipelago")
    return true
end)

RegisterConsoleCommandHandler("ap_status", function(_, _, output)
    reply(output, logic:status_text())
    return true
end)

RegisterConsoleCommandHandler("ap_say", function(full_command, _, output)
    local text = tostring(full_command):match("^%S+%s+(.+)$")
    if text then
        RQAP.say(text)
    else
        reply(output, "Usage: ap_say <message>")
    end
    return true
end)

RegisterConsoleCommandHandler("ap_resync", function(_, _, output)
    logic:resync()
    reply(output, "All received items will be granted again")
    return true
end)

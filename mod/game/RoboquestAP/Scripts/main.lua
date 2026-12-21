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

local Connect = require("rqap_connect")

local logic = Logic.new(RQAP, Game.adapter, ids, names)
Game.install(logic, now)
Connect.install(RQAP, logic, now)
Game.menu_open = Connect.is_open -- typing a 3 there is not a weapon switch
RQAP.log("RoboquestAP " .. RQAP.version .. " loaded")

-- Game-thread loop: registers hooks as their classes load, then polls the server.
local TICK_MS = 250
local hook_attempts = 0

-- Time the mod takes in the game thread (test 21 felt choppy). A slow tick is logged with where its time
-- went, at most every 10 s, and every minute a summary with the hooks' time. os.clock is wall time on
-- Windows.
local SLOW_TICK_MS = 12
local REPORT_SECONDS = 60
local perf = { ticks = 0, ms = 0, max = 0, slow = 0, since = now(), slow_logged_at = -100 }

local function report_perf(at)
    if at - perf.since < REPORT_SECONDS then
        return
    end
    RQAP.log(("Mod time in the last %d s: %d ticks, average %.2f ms, slowest %.1f ms, %d over %d ms; %s"):format(
        math.floor(at - perf.since + 0.5), perf.ticks, perf.ticks > 0 and perf.ms / perf.ticks or 0, perf.max,
        perf.slow, SLOW_TICK_MS, Game.hook_report()))
    perf.ticks, perf.ms, perf.max, perf.slow, perf.since = 0, 0, 0, 0, at
end

-- Hooks on Blueprint functions register once their class has loaded (some only in a level), so the
-- pending ones are tried again: every tick for the first minute, then every 2 s. Test 22: a hook that
-- never registered was tried every tick, and each failed try took about 25 ms, so every tick was slow.
local HOOK_RETRY_TICKS = 8
local hook_ms = 0

local function tick()
    local started = now()
    hook_ms = 0
    if hook_attempts >= 0 then
        hook_attempts = hook_attempts + 1
        if hook_attempts <= 240 or hook_attempts % HOOK_RETRY_TICKS == 0 then
            if Game.register_pending_hooks() then
                hook_attempts = -1
            elseif hook_attempts == 240 then -- about a minute
                Game.report_pending_hooks()
            end
            hook_ms = (now() - started) * 1000
        end
    end
    Game.begin_tick()
    local ok, err = pcall(logic.tick, logic, started)
    if not ok then
        RQAP.log("tick failed: " .. tostring(err))
    end
    local logic_done = now()
    pcall(Game.update_overlay)
    Game.end_tick()
    local finished = now()
    local ms = (finished - started) * 1000
    perf.ticks, perf.ms = perf.ticks + 1, perf.ms + ms
    perf.max = math.max(perf.max, ms)
    if ms >= SLOW_TICK_MS then
        perf.slow = perf.slow + 1
        if finished - perf.slow_logged_at >= 10 then
            perf.slow_logged_at = finished
            RQAP.log(("Slow tick: %.1f ms (hook registration %.1f ms; %s; screen and pickup scans %.1f ms)"):format(
                ms, hook_ms, logic:tick_parts_text(), (finished - logic_done) * 1000))
        end
    end
    report_perf(finished)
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
if Connect.needs_setup(RQAP.config()) then
    Connect.open() -- once there is a player controller (the title screen)
end

-- The connection screen is polled more often than the rest, so its buttons notice a click.
local function connect_poll()
    local ok, err = pcall(Connect.poll)
    if not ok then
        RQAP.log("Connection screen poll failed: " .. tostring(err))
    end
end
if LoopInGameThreadWithDelay then
    LoopInGameThreadWithDelay(Connect.POLL_MS, connect_poll)
else
    LoopAsync(Connect.POLL_MS, function()
        ExecuteInGameThread(connect_poll)
        return false
    end)
end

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

RegisterConsoleCommandHandler("ap_menu", function(_, _, output)
    ExecuteInGameThread(Connect.toggle)
    reply(output, "Connection screen toggled (" .. Connect.KEY .. ")")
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

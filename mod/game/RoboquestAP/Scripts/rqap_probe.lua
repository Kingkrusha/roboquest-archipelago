-- Probe mode (main.lua loads this when dlls/main.dll is missing): installs the same hooks as the real
-- mod, but every event is only logged. Used to confirm hook names and parameter values in the game.
--
-- Console: ap_probe prints the current level, whether a run is going, and the permanent rewards held.

local Game = require("rqap_game")
local names = require("rqap_names")

local function show(value)
    if type(value) == "boolean" or type(value) == "number" or type(value) == "string" then
        return tostring(value)
    end
    return type(value)
end

-- Any logic method the hooks call is logged with its arguments.
local probe = setmetatable({}, {
    __index = function(_, method)
        return function(_, ...)
            local parts = {}
            for i = 1, select("#", ...) do
                parts[#parts + 1] = show((select(i, ...)))
            end
            print(("[RoboquestAP probe] %s(%s)\n"):format(method, table.concat(parts, ", ")))
        end
    end,
})

Game.install(probe, os.clock)

local attempts = 0
LoopAsync(1000, function()
    ExecuteInGameThread(function()
        if attempts < 0 then
            return
        end
        attempts = attempts + 1
        if Game.register_pending_hooks() then
            print("[RoboquestAP probe] all hooks registered\n")
            attempts = -1
        elseif attempts == 60 then
            Game.report_pending_hooks()
        end
    end)
    return attempts < 0
end)

local function state_lines()
    local A = Game.adapter
    local lines = {
        "ready=" .. tostring(A.ready()) .. " in_run=" .. tostring(A.in_run()) .. " level=" .. tostring(A.current_level()),
    }
    if not A.ready() then
        return lines
    end
    local held = {}
    for value = 0, names.PERMANENT_REWARD_MAX do
        if A.has_permanent_reward(value) then
            held[#held + 1] = (names.PERMANENT_REWARD_NAME[value] or "?") .. "(" .. value .. ")"
        end
    end
    lines[#lines + 1] = "permanent rewards: " .. (#held > 0 and table.concat(held, ", ") or "none")
    return lines
end

RegisterConsoleCommandHandler("ap_probe", function(_, _, output)
    for _, line in ipairs(state_lines()) do
        print("[RoboquestAP probe] " .. line .. "\n")
        if output and output.Log then
            pcall(output.Log, output, line)
        end
    end
    return true
end)

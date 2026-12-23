-- Minimal test runner: lua5.4 tests/lua/run.lua (from the repo's mod/ folder or anywhere).
local here = arg[0]:match("^(.*)[/\\]") or "."
package.path = here .. "/?.lua;" .. here .. "/../../game/RoboquestAP/Scripts/?.lua;" .. package.path

local failures, count = 0, 0
local current

function check(condition, message)
    if not condition then
        failures = failures + 1
        io.stderr:write(("  %s: %s\n"):format(current, message or "check failed"))
        io.stderr:write(debug.traceback("", 2):gsub("\n", "\n    ") .. "\n")
    end
end

function check_eq(actual, expected, message)
    check(actual == expected, ("%s: expected %s, got %s"):format(message or "value", tostring(expected), tostring(actual)))
end

local tests = {}
function test(name, fn)
    tests[#tests + 1] = { name = name, fn = fn }
end

for _, file in ipairs({ "test_logic", "test_names", "test_overlay", "test_game", "test_connect", "test_fannypack" }) do
    require(file)
end

for _, t in ipairs(tests) do
    current = t.name
    count = count + 1
    local before = failures
    local ok, err = pcall(t.fn)
    if not ok then
        failures = failures + 1
        io.stderr:write(("  %s: error: %s\n"):format(t.name, tostring(err)))
    end
    print((failures == before and "PASS " or "FAIL ") .. t.name)
end
print(("%d tests, %d failures"):format(count, failures))
os.exit(failures == 0 and 0 or 1)

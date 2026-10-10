-- Every apworld name the hand-written game tables use must exist in the generated IDs.
local ids = require("rqap_ids")
local names = require("rqap_names")

test("game tables only use apworld names", function()
    for row, gadget in pairs(names.ARTEFACT) do
        check(ids.ITEMS[gadget], "artefact " .. row .. " -> " .. gadget)
    end
    for row, class in pairs(names.CLASS) do
        check(ids.ITEMS["Class: " .. class], "class " .. row)
    end
    for row, stage in pairs(names.LEVEL) do
        check(ids.STAGE_ENTRY[stage], "level " .. row .. " -> " .. stage)
    end
    for key in pairs(names.KEY_REWARD) do
        check(ids.ITEMS[key], "key " .. key)
    end
    for row, key in pairs(names.KEY_COLLECTABLE) do
        check(names.KEY_REWARD[key], "collectable " .. row .. " -> " .. key)
    end
    for _, quest in pairs(names.QUEST_REWARD) do
        check(ids.QUEST[quest], "quest " .. quest)
    end
    for row, entry in pairs(names.META_REWARD) do
        local purchases = ids.BASECAMP_PURCHASE[entry[1]]
        check(purchases and purchases[entry[2]], "meta reward " .. row)
        check(ids.ITEMS["Basecamp: " .. entry[1]], "upgrade item " .. entry[1])
    end
    check(ids.ITEMS["Basecamp: Collector"], "collector")
end)

test("every apworld thing has a game name", function()
    local gadgets = {}
    for _, gadget in pairs(names.ARTEFACT) do gadgets[gadget] = true end
    for _, gadget in ipairs(ids.GADGETS) do
        check(gadgets[gadget], "gadget " .. gadget)
    end
    for _, key in ipairs(ids.STAGE_UNLOCK_ITEMS) do
        check(names.KEY_REWARD[key], "key " .. key)
    end
    local stages = {}
    for _, stage in pairs(names.LEVEL) do stages[stage] = true end
    for stage in pairs(ids.STAGE_ENTRY) do
        check(stages[stage], "stage " .. stage)
    end
    for _, upgrade in ipairs(ids.BASECAMP_UPGRADES) do
        local rows = names.META_REWARD_ROWS[upgrade.name]
        check(rows and #rows == upgrade.levels, "rows for every level of " .. upgrade.name)
    end
end)

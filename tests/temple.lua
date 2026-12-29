local addon, api = ...
local options = {
    zone = "Sunken Temple", expenses = true, hourly = "1 / 5", daily = "23 / 30",
    nextSeconds = 1385, items = {},
}
local s = addon.StartSession(GetTime, 1)
local events = {}
local function drop(id, name, qty, price, color)
    options.items[id] = { name = name, color = color, icon = id }
    s:Record(#s.batches + 1, "loot", qty, id, { "vendor" }, { vendor = price })
end
local green = { .32, .94, .36 }
s:SetExpense("supplies", 50000)
for i, seconds in ipairs({ 491, 514, 496, 522 }) do
    if i > 1 then
        s:Location(nil)
        api.advance(64)
        s:Location(i)
    end
    api.advance(seconds)
    s:Record("k" .. i, "kills", ({ 87, 87, 89, 84 })[i])
    s:Record("c" .. i, "coins", i == 4 and 13500 or 99700)
    drop(12662, "Demonic Rune", ({ 1, 2, 1, 2 })[i], 0, green)
    if i < 4 then
        drop(8170, "Rugged Leather", 35, 2500)
        drop(4304, "Thick Leather", 10, 1200)
        drop(14047, "Runecloth", 15, 400)
        drop(4338, "Mageweave Cloth", 10, 390)
        if i == 1 then drop(1645, "Moonberry Juice", 1, 100) end
    else
        drop(8170, "Rugged Leather", 20, 2500)
        drop(8170, "Rugged Leather", 15, 2500)
        drop(90001, "Dazzling Longsword", 1, 75000, { .31, .68, 1 })
        drop(4304, "Thick Leather", 24, 1200)
        drop(15412, "Green Dragonscale", 5, 2000, green)
    end
end
local p = addon.NewPanel(UIParent, options, function(action, item)
    events[#events + 1] = item or action
    if action == "pause" then s:Pause()
    elseif action == "resume" then s:Resume()
    elseif action == "stop" then s:Stop() end
end)
p:SetSession(s)
return p, s, events

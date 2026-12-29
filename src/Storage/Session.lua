local _, addon = ...

-- Version 1 stores plain values only. Rebuild clocks, run references, item
-- aggregates and pending requests from these records in a fresh Lua runtime.
local function fields(t, names)
    assert(type(t) == "table")
    for key in pairs(t) do
        assert(type(key) == "string" and key:match("^%a+$"))
        assert((" " .. names .. " "):find(" " .. key .. " ", 1, true))
    end
end

local function array(t)
    local n, highest = 0, 0
    for key in pairs(t) do
        assert(type(key) == "number" and key >= 1 and key % 1 == 0)
        n = n + 1
        highest = math.max(highest, key)
    end
    assert(n == highest)
    return t
end

local function text(v)
    assert(type(v) == "string" and #v > 0 and #v <= 512)
    return v
end

local function amount(v)
    assert(addon.CheckAmount(v) <= 9007199254740991)
    return v
end

local function seconds(v)
    assert(type(v) == "number" and v >= 0 and v < math.huge)
    return v
end

local function rule(input)
    if input == nil then return end
    if input.personal ~= nil then
        fields(input, "personal")
        return { personal = amount(input.personal) }
    end
    local out = {}
    for i, name in ipairs(array(input)) do
        assert((name == "awaitQuality" and #input == 1) or
            (name ~= "personal" and addon.PriceLabels[name]))
        out[i] = name
    end
    assert(#out > 0)
    return out
end

function addon.ItemReference(id, link)
    if type(link) ~= "string" or #link > 512 then return end
    local digits, rest = link:match("^item:(%d+)(.*)$")
    if tonumber(digits) == id and (rest == "" or rest:match("^:[%d:%-]*$")) then return link end
end

local function batch(b)
    local copy = {
        item = amount(b.item), quantity = amount(b.quantity), at = seconds(b.at),
        price = b.price, source = b.source, observedPrice = b.observedPrice,
        observedSource = b.observedSource, edited = b.edited, pendingRule = rule(b.pendingRule),
    }
    assert(copy.item > 0 and copy.quantity > 0)
    assert(b.edited == nil or b.edited == true)
    assert((b.price == nil) == (b.pendingRule ~= nil))
    for _, pair in ipairs({ { b.price, b.source }, { b.observedPrice, b.observedSource } }) do
        if pair[1] ~= nil then
            amount(amount(pair[1]) * b.quantity)
            assert(addon.PriceLabels[text(pair[2])])
        else
            assert(pair[2] == nil)
        end
    end
    if not b.edited then
        assert(b.price == b.observedPrice and b.source == b.observedSource)
    end
    return copy
end

local function scope(t)
    return { elapsed = t.clock:Elapsed(), coins = t.coins, kills = t.kills }
end

local function snapshot(c)
    local s = c.session
    local data = {
        version = 1, state = s.state, total = scope(s.total), runs = {}, batches = {},
        overrides = {}, costs = {}, generations = {}, lastDungeon = c.lastDungeon, lines = {},
        current = s.current and s.current.index,
        zone = s.state ~= "stopped" and s.farm or c.options.zone,
    }
    for key, run in pairs(s.byInstance) do
        local saved = scope(run)
        saved.key = key
        data.runs[run.index] = saved
    end
    for i, b in ipairs(s.batches) do
        local saved = batch(b)
        saved.run = b.run and b.run.index
        data.batches[i] = saved
    end
    for id, cost in pairs(s.costs) do
        data.costs[id] = { amount = cost.amount, run = cost.run and cost.run.index }
    end
    for id, value in pairs(s.overrides) do data.overrides[id] = rule(value) end
    for name, value in pairs(c.generations) do data.generations[name] = value end
    for key in pairs(s.events) do
        if type(key) == "string" and key:match("^CHAT_MSG_%u+:%d+$") then data.lines[key] = true end
    end
    return data
end

local function restoreScope(t, saved)
    t.coins, t.kills = amount(saved.coins), amount(saved.kills)
    t.clock = addon.NewClock(GetTime, seconds(saved.elapsed))
end

local function restore(data)
    fields(data, "version state total runs batches overrides costs generations lastDungeon lines current zone")
    assert(data.version == 1)
    assert(data.state == "paused" or data.state == "running" or data.state == "stopped")
    local s = addon.StartSession(GetTime)
    fields(data.total, "elapsed coins kills")
    restoreScope(s.total, data.total)
    local duration, coins, kills = 0, 0, 0
    for i, saved in ipairs(array(data.runs)) do
        fields(saved, "elapsed coins kills key")
        local key = text(saved.key)
        assert(not s.byInstance[key])
        local run = addon.NewScope(GetTime)
        restoreScope(run, saved)
        run.index = i
        s.byInstance[key], s.runs[i] = run, run
        duration = duration + saved.elapsed
        coins, kills = coins + run.coins, kills + run.kills
    end
    assert(duration <= data.total.elapsed + 0.01 and coins <= s.total.coins and kills <= s.total.kills)
    if data.current ~= nil then
        local run = assert(s.runs[data.current])
        -- A stopped panel shows the final run even when viewed in another zone.
        if data.state == "stopped" then s.current = run end
    end
    local pending = {}
    for i, saved in ipairs(array(data.batches)) do
        fields(saved, "item quantity at price source observedPrice observedSource edited pendingRule run")
        local b = batch(saved)
        assert(b.at <= data.total.elapsed + 0.01)
        if saved.run ~= nil then b.run = assert(s.runs[saved.run]) end
        s.batches[i] = b
        addon.ApplyBatch(s.total, b, 1)
        if b.run then addon.ApplyBatch(b.run, b, 1) end
        local id = "restored:" .. i
        s.events[id] = b
        if b.price == nil then
            local waiting = pending[b.item] or {}
            pending[b.item] = waiting
            waiting[#waiting + 1] = id
        end
    end
    for id, saved in pairs(data.costs) do
        fields(saved, "amount run")
        if type(id) == "number" then amount(id) else text(id) end
        assert(amount(saved.amount) > 0)
        if saved.run ~= nil then assert(s.runs[saved.run]) end
        s:SetExpense(id, saved.amount, saved.run)
    end
    for id, value in pairs(data.overrides) do
        assert(amount(id) > 0)
        s.overrides[id] = rule(value)
    end
    local generations, lines = {}, {}
    for key, n in pairs(data.generations) do generations[text(key)] = amount(n) end
    if data.lastDungeon ~= nil then text(data.lastDungeon) end
    for key, seen in pairs(data.lines) do
        assert(text(key):match("^CHAT_MSG_%u+:%d+$") and seen == true)
        lines[key] = true
    end
    -- Wait for the world to identify the current dungeon before starting either timer.
    s.state = data.state == "stopped" and "stopped" or "paused"
    return { session = s, pending = pending, generations = generations, lines = lines,
        lastDungeon = data.lastDungeon, running = data.state == "running", zone = text(data.zone) }
end

-- Keep optional tooltip metadata outside the strict v1 recovery snapshot.
function addon.SaveItemLinks(s)
    local links = {}
    for i,b in ipairs(s.batches) do links[i] = addon.ItemReference(b.item,b.link) end
    return links
end

function addon.RestoreItemLinks(s,links)
    if type(links) ~= "table" then return end
    for i,b in ipairs(s.batches) do
        b.link = addon.ItemReference(b.item,links[i])
        if b.link then
            s.total.items[b.item].link = b.link
            if b.run then b.run.items[b.item].link = b.link end
        end
    end
end

function addon.ReadSession(data)
    local ok, result = pcall(restore, data)
    if ok then return result end
end

function addon.WriteSession(controller)
    local ok, data = pcall(snapshot, controller)
    if ok and addon.ReadSession(data) then return data end
end

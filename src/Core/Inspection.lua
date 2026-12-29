local _, addon = ...

-- Requote the original winning source once per item/source pair. Missing
-- quotes retain the recorded batch value and flag the estimate as partial.
function addon.CurrentQuote(provider,cache,drop)
    if not drop.price or not drop.source then return end
    local code = drop.item..":"..drop.source
    if cache[code] == nil then
        local _,quotes = provider:Prices(drop.item,{drop.source})
        cache[code] = quotes[drop.source] or false
    end
    return cache[code]
end

function addon.DropKey(drop)
    local id,personal = drop.item,drop.source == "personal"
    local link = addon.ItemReference(id,drop.link)
    -- Distinguish random suffixes without splitting stacks by unique ID.
    local suffix = link and link:match("^item:%d+:%d*:%d*:%d*:%d*:%d*:([%-0-9]+)")
    local key = tostring(id)..(personal and ":personal" or "")
    if tonumber(suffix) and tonumber(suffix) ~= 0 then key = key..":"..suffix end
    return key,link
end

function addon.InspectSession(row, current)
    local r = row.data
    local v = {runs={}, loot={}, vendor=0, market=0, personal=0, between=r.seconds, quantity=0}
    local grouped, cache = {}, {}
    for i,run in ipairs(r.runs) do
        if run.key:match("^party:") or run.key:match("^raid:") then v.dungeon = true end
        v.runs[i] = {elapsed=run.elapsed,kills=run.kills,coins=run.coins,gross=run.coins,
            vendor=0,market=0,quantity=0}
        v.between = math.max(0,v.between-run.elapsed)
    end
    for _,entry in pairs(r.expenses or {}) do
        local run = v.runs[entry.run]
        if run then run.costs = (run.costs or 0)+entry.amount end
    end
    for _,drop in ipairs(r.drops) do
        local id, qty, price, source = drop.item, drop.quantity, drop.price, drop.source
        local personal = source == "personal"
        local key,link = addon.DropKey(drop)
        local item = grouped[key]
        if not item then
            item = {id=id,name=drop.name or ("Item "..id),quantity=0,value=0,original=0,personal=personal}
            grouped[key],v.loot[#v.loot+1] = item,item
        end
        item.link = link or item.link
        if current and not personal and source then
            local quote = addon.CurrentQuote(current,cache,drop)
            if quote then price = quote else item.fallback,v.partial = true,true end
        end
        if not price then item.pending,v.partial = true,true end
        local amount = qty*(price or 0)
        item.original = item.original + qty*(drop.price or 0)
        item.quantity,item.value = item.quantity+qty,item.value+amount
        v.quantity = v.quantity+qty
        local field = personal and "personal" or source == "vendor" and "vendor" or "market"
        v[field] = v[field]+amount
        local run = v.runs[drop.run]
        if run then
            run.quantity = run.quantity+qty
            if not personal then
                run[field] = run[field]+amount
                run.gross = run.gross+amount
            end
        end
    end
    table.sort(v.loot,function(a,b)
        if a.value ~= b.value then return a.value > b.value end
        if a.id ~= b.id then return a.id < b.id end
        if a.personal == b.personal then return (a.link or "") < (b.link or "") end
        return b.personal and not a.personal
    end)
    v.maxGross = 0
    for _,run in ipairs(v.runs) do v.maxGross = math.max(v.maxGross,run.gross) end
    v.gross = r.coins+v.market+v.vendor
    v.profit = v.gross-row.deducted
    v.rate = addon.Hourly(v.profit,r.seconds)
    return v
end

function addon.SessionSummary(row, dungeon)
    local r = row.data
    local function plain(n)
        return (addon.PanelMoney(n):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
    end
    local seconds = math.floor(r.seconds)
    local duration = string.format("%dm %02ds",math.floor(seconds/60),seconds%60)
    if seconds >= 3600 then duration = addon.PanelClock(seconds) end
    local runs = dungeon and (" | "..#r.runs..(#r.runs == 1 and " run" or " runs")) or ""
    local name = row.farm:gsub("[|%c]","")
    local tail = " | "..plain(row.rate).."/h | "..plain(row.profit).." | "..duration..runs
    if #name+#tail > 210 then name = "Session" end
    return "[LootFlow] "..name..tail
end

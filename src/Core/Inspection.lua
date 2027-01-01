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

function addon.InspectSession(row, current, sharedQuotes)
    local r = row.data
    local v = {runs={}, loot={}, vendor=0, market=0, personal=0, between=r.seconds, quantity=0}
    local grouped, cache = {}, sharedQuotes or {}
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
            item = {id=id,key=key,name=drop.name or ("Item "..id),quantity=0,value=0,original=0,personal=personal}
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

-- Summarize all timed runs on this side. Only the pace gap needs a match.
local function runSummary(runs)
    local total,count,fastest,slowest = 0,0,math.huge,0
    for _,run in ipairs(runs) do
        local t = run.elapsed
        if t and t>0 then
            total,count = total+t,count+1
            fastest,slowest = math.min(fastest,t),math.max(slowest,t)
        end
    end
    if count>0 then return {average=total/count,fastest=fastest,slowest=slowest} end
end

-- Each side uses its own session clock and recorded expense policy. Share
-- quotes only within this pair so both sides see the same market snapshot.
function addon.CompareSessions(a,b,provider)
    if not a or not b or a.data == b.data then return end
    local quotes,items = {},{}
    local pair = {runs={},matched=0,canRate=a.seconds>0 and b.seconds>0}
    for i,row in ipairs({a,b}) do
        local v = addon.InspectSession(row,provider,quotes)
        pair[i] = {row=row,value=v,quantity=0,timing=runSummary(v.runs)}
        pair.partial = pair.partial or v.partial
        for _,item in ipairs(v.loot) do
            if not item.personal then
                local entry = items[item.key] or {item=item}
                entry[i],items[item.key] = item,entry
                pair[i].quantity = pair[i].quantity+item.quantity
            end
        end
    end
    pair.items = items
    local left,right = pair[1].value.runs,pair[2].value.runs
    local sum = 0
    for i=1,math.max(#left,#right) do
        local x,y = left[i] and left[i].elapsed,right[i] and right[i].elapsed
        local run = {name="Run "..i,kind="time",x,y}
        if x and y and x>0 and y>0 then
            run.gap = x-y
            pair.matched,sum = pair.matched+1,sum+run.gap
        end
        pair.runs[i] = run
    end
    if pair.matched>0 then pair.pace = sum/pair.matched end
    return pair
end

function addon.ComparisonMetrics(pair,hourly)
    local a,b = pair[1],pair[2]
    hourly = hourly and pair.canRate
    local function scale(n,side)
        return hourly and addon.Hourly(n,side.row.seconds) or n
    end
    local function metric(name,kind,x,y)
        x,y = scale(x,a),scale(y,b)
        return {name=name,kind=kind,x,y,gap=x-y}
    end
    local net = metric("Net profit","gold",a.value.profit,b.value.profit)
    local overview = {net,metric("Kills","count",a.row.data.kills,b.row.data.kills),
        metric("Items","count",a.quantity,b.quantity)}
    if #a.value.runs>0 and #b.value.runs>0 then
        overview[3] = metric("Runs","count",#a.value.runs,#b.value.runs)
    end
    local breakdown = {
        metric("Coins","gold",a.row.data.coins,b.row.data.coins),
        metric("Vendor loot","gold",a.value.vendor,b.value.vendor),
        metric("Market loot","gold",a.value.market,b.value.market),
        metric("Deducted expenses","cost",a.row.deducted,b.row.deducted),net,
    }
    -- Bars compare quantities. Order items by the absolute earnings difference.
    local loot = {}
    for _,entry in pairs(pair.items) do
        local x,y = entry[1] or {},entry[2] or {}
        local m = metric(entry.item.name,"loot",x.quantity or 0,y.quantity or 0)
        m.item = entry.item
        m.partial = x.pending or y.pending or x.fallback or y.fallback
        m.gap = scale(x.value or 0,a)-scale(y.value or 0,b)
        loot[#loot+1] = m
    end
    table.sort(loot,function(x,y)
        if math.abs(x.gap) ~= math.abs(y.gap) then return math.abs(x.gap)>math.abs(y.gap) end
        return x.item.key<y.item.key
    end)
    return {Overview=overview,Loot=loot,Runs=pair.runs,Breakdown=breakdown}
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

local _, addon = ...
local function bucket()
    return { rows={}, profit=0, seconds=0, coins=0, vendor=0, market=0, costs=0, pending=0 }
end

local function add(b, row)
    b.rows[#b.rows+1] = row
    b.profit = b.profit + row.profit
    b.seconds = b.seconds + row.seconds
    b.rate = addon.Hourly(b.profit, b.seconds)
    b.coins = b.coins + row.data.coins
    b.vendor = b.vendor + row.data.vendor
    b.market = b.market + row.data.market
    b.costs = b.costs + row.deducted
    b.pending = b.pending + row.data.pending
end

local function calendar(now, period)
    -- Step between local noons so DST transitions cannot skip or repeat a date.
    local t = date("*t", now)
    local noon = time({year=t.year, month=t.month, day=t.day, hour=12})
    local days, lookup = {}, {}
    local firstMonth = t.year*12 + t.month - 5
    for offset=0,183 do
        local stamp = noon - offset*86400
        local d = date("*t", stamp)
        if period == 0 and d.year*12+d.month < firstMonth then break end
        local day = bucket()
        day.stamp, day.weekday, day.day = stamp, (d.wday+5)%7, d.day
        day.label = date("%b %d", stamp)
        table.insert(days, 1, day)
        lookup[date("%Y%m%d", stamp)] = day
        if #days == period then break end
    end
    return days, lookup, date("%Y%m%d", noon - (2*#days-1)*86400)
end

local function best(target, candidate, field)
    if candidate[field] and (not target or candidate[field] > target[field]) then return candidate end
    return target
end

function addon.Overview(db, now, filters)
    local days, lookup, previous = calendar(now, db.period)
    local first = date("%Y%m%d", days[1].stamp)
    local view = {days=days, current=bucket(), prior=bucket(), active=0, farms={}, drops={},
        choices={character={}, farm={}}}
    local groups, seen = {}, {character={}, farm={}}
    for i=#db.sessions,1,-1 do
        local r = db.sessions[i]
        local farm = addon.FarmName(db,r.farm,r.profile)
        local match = true
        for key, values in pairs(view.choices) do
            local value = key == "farm" and farm or r[key]
            if not seen[key][value] then
                values[#values+1], seen[key][value] = value, true
            end
            if filters[key] and value ~= filters[key] then match = false end
        end
        local key = date("%Y%m%d", r.ended)
        local day = lookup[key]
        if match and (day or (key >= previous and key < first)) then
            local costs = r.deduct and r.costs or 0
            local profit = r.coins + r.vendor + r.market - costs
            local row = {farm=farm,data=r, day=day, profit=profit, seconds=r.seconds, deducted=costs,
                rate=addon.Hourly(profit, r.seconds)}
            if day then
                if #day.rows == 0 then view.active = view.active + 1 end
                add(day, row)
                add(view.current, row)
                view.fastest = best(view.fastest, row, "rate")
                view.richest = best(view.richest, row, "profit")
                if not groups[farm] then
                    local group = bucket()
                    group.name = farm
                    groups[farm] = group
                    view.farms[#view.farms+1] = group
                end
                add(groups[farm], row)
                -- Rank individual items, not stack totals. Keep just three.
                for _, drop in ipairs(r.drops) do
                    if drop.price and drop.price > 0 and drop.source ~= "personal" then
                        for rank=1,3 do
                            if not view.drops[rank] or drop.price > view.drops[rank].price then
                                table.insert(view.drops, rank, {price=drop.price, row=row, item=drop.item,
                                    name=drop.name or ("Item " .. drop.item)})
                                view.drops[4] = nil
                                break
                            end
                        end
                    end
                end
            else
                add(view.prior, row)
            end
        end
    end
    for _, day in ipairs(days) do
        if #day.rows > 0 then view.bestDay = best(view.bestDay, day, "profit") end
    end
    for _, values in pairs(view.choices) do table.sort(values) end
    table.sort(view.farms, function(a,b)
        if a.rate == b.rate then return a.name < b.name end
        return (a.rate or -math.huge) > (b.rate or -math.huge)
    end)
    return view
end

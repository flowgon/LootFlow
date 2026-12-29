local _, addon = ...

-- IDs are append-only indices. The automatic location profile uses ID zero.
function addon.FarmName(db,place,id)
    local p = db.profiles and db.profiles[id]
    if p and p.place == place then return p.name.." · "..place end
    return place
end

function addon.FarmChoices(db,place)
    local ids,default = {0},0
    for i,p in ipairs(db.profiles or {}) do
        if p.place == place then
            ids[#ids+1] = i
            if p.default then default = i end
        end
    end
    return ids,default
end

function addon.SetDefaultFarm(db,place,id)
    local ids = addon.FarmChoices(db,place)
    if id ~= 0 and not (db.profiles and db.profiles[id] and db.profiles[id].place == place) then return end
    for i=2,#ids do db.profiles[ids[i]].default = ids[i] == id end
end

function addon.UnusedFarm(db,id,active)
    local p = db.profiles and db.profiles[id]
    if not p or p.deleted or id == active then return false end
    for _,r in ipairs(db.sessions) do
        if r.profile == id then return false end
    end
    return true
end

function addon.DeleteFarm(db,id,active)
    if not addon.UnusedFarm(db,id,active) then return false end
    -- Other characters may have saved an ID. Never reuse a removed slot.
    db.profiles[id] = {deleted=true}
    return true
end

function addon.SaveFarm(db,place,id,text)
    local name = text:match("^%s*(.-)%s*$")
    if name == "" or name:find("[|%c]") or name:find("·") or #name:gsub("[\128-\191]","") > 40 then
        return nil,"Use 1–40 characters without markup or separators."
    end
    local profiles = db.profiles or {}
    if id and (not profiles[id] or profiles[id].place ~= place) then return nil,"Select a custom farm." end
    if not id and #profiles >= 500 then return nil,"Profile limit reached." end
    for i,p in ipairs(profiles) do
        if place == p.place and i ~= id and p.name:lower() == name:lower() then
            return nil,"This location already has a farm with that name."
        end
    end
    if name:lower() == place:lower() then return nil,"This name belongs to the automatic farm." end
    id = id or #profiles+1
    profiles[id] = profiles[id] or {place=place}
    profiles[id].name = name
    db.profiles = profiles
    return id
end

local function dungeon(r)
    for _,run in ipairs(r.runs or {}) do
        if run.key:match("^party:") or run.key:match("^raid:") then return true end
    end
    return false
end

-- Cache provider reads across the entire filtered comparison.
function addon.FarmReport(rows,provider,kind)
    local groups,list,cache = {},{},{}
    for _,row in ipairs(rows) do
        local r = row.data
        local indoor = dungeon(r)
        local category = indoor and "Dungeon" or "Outdoor"
        if kind == "All" or kind == category then
            local key = category..":"..row.farm
            local g = groups[key]
            if not g then
                g = {key=key,name=row.farm,kind=category,seconds=0,profit=0,costs=0,count=0,
                    runs=0,delta=0,changes={},items={}}
                groups[key],list[#list+1] = g,g
            end
            g.seconds,g.profit = g.seconds+row.seconds,g.profit+row.profit
            g.costs,g.count = g.costs+row.deducted,g.count+1
            if indoor then g.runs = g.runs+#r.runs end
            for _,b in ipairs(r.drops) do
                if b.source ~= "personal" then
                    local item = g.items[b.item]
                    if not item then
                        item = {name=b.name or ("Item "..b.item),delta=0}
                        g.items[b.item],g.changes[#g.changes+1] = item,item
                    end
                    local price = addon.CurrentQuote(provider,cache,b)
                    if price then
                        local change = (price-b.price)*b.quantity
                        item.delta,g.delta = item.delta+change,g.delta+change
                    else
                        item.partial,g.partial = true,true
                    end
                end
            end
        end
    end
    for _,g in ipairs(list) do
        g.rate = addon.Hourly(g.profit,g.seconds)
        g.today = addon.Hourly(g.profit+g.delta,g.seconds)
        table.sort(g.changes,function(a,b)
            if math.abs(a.delta) == math.abs(b.delta) then return a.name < b.name end
            return math.abs(a.delta) > math.abs(b.delta)
        end)
    end
    for _,g in ipairs(list) do
        if g.rate and g.profit > 0 then g.change = 100*g.delta/g.profit end
    end
    return list
end

function addon.SortFarms(list,key,ascending)
    table.sort(list,function(a,b)
        local x,y = a[key],b[key]
        if x == y then return a.key < b.key end
        if x == nil then return false end
        if y == nil then return true end
        if ascending then return x < y end
        return x > y
    end)
end

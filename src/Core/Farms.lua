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
    if not addon.FarmRoutes(p) then return false end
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

-- Plans are optional. Never let a damaged extension hide otherwise valid history.
local function clean(text,max)
    if type(text)~="string" or #text>4*max or text:find("[|%c]") then return end
    text = text:match("^%s*(.-)%s*$")
    if text~="" and #text:gsub("[\128-\191]","")<=max then return text end
end

local function validID(id)
    return id==nil or (type(id)=="number" and id>0 and id<1e9 and id%1==0)
end

-- The structured order is authoritative. The summary remains readable by
-- earlier pickers. Always copy steps before editing or saving a snapshot.
local function copySteps(steps)
    if type(steps)~="table" or #steps<1 or #steps>64 then return end
    local copy,names,seen,count = {},{},{},0
    for i,b in pairs(steps) do
        if type(i)~="number" or i%1~=0 or i<1 or i>#steps or type(b)~="table" then return end
        for k in pairs(b) do
            if k~="name" and k~="id" and k~=13 and k~=14 then return end
        end
        local name = clean(b.name,256)
        if not name or name~=b.name or seen[name:lower()] or not validID(b.id) or seen[b.id]
            or not validID(b[13]) or not validID(b[14]) or (b[13] and b[13]==b[14]) then return end
        count,seen[name:lower()] = count+1,true
        if b.id then seen[b.id]=true end
        copy[i],names[i] = {name=name,id=b.id,[13]=b[13],[14]=b[14]},name
    end
    if count==#steps then return copy,table.concat(names,", ") end
end

function addon.RoutePlan(name,sequence,opening,steps)
    name = clean(name,40)
    if not name or name:lower()=="no route" then return end
    if opening~=nil and opening~="" then
        opening = clean(opening,96)
        if not opening then return end
    end
    if steps~=nil then
        local copy,summary = copySteps(steps)
        if not copy or (sequence~=nil and sequence~=summary) then return end
        return {name=name,bosses=summary,opening=opening,steps=copy}
    end
    if type(sequence)~="string" or #sequence>1024 then return end
    local bosses = {}
    for entry in (sequence..","):gmatch("(.-),") do
        local boss = clean(entry,60)
        if not boss or #bosses>=16 then return end
        bosses[#bosses+1] = boss
    end
    local order = table.concat(bosses,", ")
    if #order>1024 then return end
    return {name=name,bosses=order,opening=opening~="" and opening or nil}
end

function addon.SameRoute(a,b)
    if not a or not b or a.name~=b.name or a.bosses~=b.bosses or a.opening~=b.opening then return false end
    if not a.steps or not b.steps then return a.steps==b.steps end
    if #a.steps~=#b.steps then return false end
    for i,x in ipairs(a.steps) do
        local y=b.steps[i]
        if x.name~=y.name or x.id~=y.id or x[13]~=y[13] or x[14]~=y[14] then return false end
    end
    return true
end

function addon.FarmRoutes(p)
    if not validID(p.routeSerial) then return end
    if p.routes==nil then return {} end
    if type(p.routes)~="table" then return end
    local n,seen = 0,{}
    for i,r in pairs(p.routes) do
        if type(i)~="number" or i%1~=0 or i<1 or i>12 or type(r)~="table" then return end
        for k in pairs(r) do
            if k~="name" and k~="bosses" and k~="opening" and k~="steps" and k~="serial" then return end
        end
        if r.serial~=nil and (not validID(r.serial) or r.serial>(p.routeSerial or 0)) then return end
        local plan = addon.RoutePlan(r.name,r.bosses,r.opening,r.steps)
        if not plan or plan.name~=r.name or plan.bosses~=r.bosses or plan.opening~=r.opening
            or seen[r.name:lower()] then return end
        n,seen[r.name:lower()] = n+1,true
    end
    for i=1,n do if not p.routes[i] then return end end
    return p.routes
end

function addon.SaveRoute(p,original,name,steps,opening)
    local routes = addon.FarmRoutes(p)
    if not routes then return nil,"Unrecognized routes kept. Editing unavailable." end
    if not original and #routes>=12 then return nil,"This farm already has 12 routes." end
    if not steps[1] then return nil,"Add a boss first." end
    local plan = addon.RoutePlan(name,nil,opening,steps)
    if not plan then return nil,"Use a name of 1–40 characters and distinct bosses." end
    local index
    for i,r in ipairs(routes) do
        if r==original then index=i
        elseif r.name:lower()==plan.name:lower() then return nil,"That route name is already in use." end
    end
    if original and not index then return nil,"Route changed. Reopen it to edit." end
    -- Never transfer permission to a replacement route with the same name.
    if original and original.serial and addon.SameRoute(original,plan) then
        plan.serial=original.serial
    else
        if (p.routeSerial or 0)>=999999999 then return nil,"Route revision limit reached." end
        p.routeSerial=(p.routeSerial or 0)+1
        plan.serial=p.routeSerial
    end
    if original and p.defaultRoute==original.name then p.defaultRoute=plan.name end
    routes[index or #routes+1] = plan
    p.routes = routes
    return plan
end

function addon.FarmPlans(db,place)
    local ids,default = addon.FarmChoices(db,place)
    local list,favorite = {},nil
    for _,id in ipairs(ids) do
        local p = id~=0 and db.profiles[id]
        local function add(route)
            local choice = {place=place,id=id,name=p and p.name or place,route=route}
            list[#list+1] = choice
            if id==default and (not favorite or (route and p.defaultRoute==route.name)) then
                favorite = choice
            end
        end
        add()
        if p then for _,route in ipairs(addon.FarmRoutes(p) or {}) do add(route) end end
    end
    return list,favorite
end

function addon.CanChangeFarm(s)
    return s.state~="stopped" and s.total.kills==0 and s.total.coins==0 and #s.batches==0 and not s.hasBoss
end

-- A route is a view of actual credits. A detour never counts as a planned
-- kill. Passing a step moves the pointer forward without inventing a time.
function addon.RouteProgress(route,run)
    local steps=route.steps
    if not steps then
        steps={}
        for name in route.bosses:gmatch("%s*([^,]+)") do steps[#steps+1]={name=name} end
    end
    local bosses,byName=run.bosses or {},{}
    for id,name in pairs(bosses) do
        if byName[name] then byName[name]=false
        elseif byName[name]==nil then byName[name]=id end
    end
    local view={steps=steps,done={},times={},count=0,index=1}
    for i,step in ipairs(steps) do
        local id=step.id or byName[step.name]
        if id and bosses[id] then
            view.done[i]=true
            view.times[i]=run.splits and run.splits[id]
            view.count=view.count+1
            view.index=i+1
        end
    end
    return view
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

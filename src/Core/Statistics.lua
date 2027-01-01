local _, addon = ...

-- A session can cross several instances or use a custom farm label.
-- Only the run's physical key identifies where that run happened.
function addon.InstanceName(key)
    if type(key) ~= "string" or #key > 512 or key:find("[|%c]") then return end
    return key:match("^party:(.+):%d+$") or key:match("^raid:(.+):%d+$")
end

function addon.ValidEncounter(id,name)
    return type(id)=="number" and id>0 and id<1e9 and id%1==0
        and type(name)=="string" and #name<=256 and name:find("%S") and not name:find("[|%c]")
end

-- One credit per encounter per run, even if both notifications arrive.
function addon.RecordBoss(c,id,name)
    local s = c.session
    if not s or s.state~="running" or not s.current or not addon.InstanceName(c.instance)
        or s.byInstance[c.instance]~=s.current or not addon.ValidEncounter(id,name) then return end
    local run = s.current
    local p = c.returning
    if p and p.run==run then
        -- A confirmed offline reset can split this run after the first kill.
        if not p.newBosses then
            p.newBosses,p.priorBosses = {},{}
            for key,value in pairs(run.bosses or {}) do p.priorBosses[key]=value end
        end
        p.newBosses[id]=name
    end
    run.bosses = run.bosses or {}
    run.bosses[id]=name
    s.hasBoss = true
end

-- Round-trip local time to reject rollover (e.g. Feb 30) and DST gaps.
local function parse(text)
    local y,m,d,h,n = text:match("^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d)$")
    if not y or tonumber(y)<2000 or tonumber(y)>2099 then return end
    local ok,t = pcall(time,{year=tonumber(y),month=tonumber(m),day=tonumber(d),
        hour=tonumber(h),min=tonumber(n),sec=0})
    if ok and t and t>0 and date("%Y-%m-%d %H:%M",t)==text then return t end
end

function addon.StatisticsRange(now,period,first,last)
    if period==0 then return 0,math.huge end
    if period>0 then return now-period*86400,now end
    local a,b = parse(first),parse(last)
    if not a or not b then return nil,"Use local time in YYYY-MM-DD HH:MM format." end
    if a>b then return nil,"Start must be before the end." end
    return a,b+59
end

local function normalize(s)
    return (s:lower():gsub("’",""):gsub("[%s'%-]",""))
end

local function ranked(a,b)
    if a.count~=b.count then return a.count>b.count end
    if a.last~=b.last then return a.last>b.last end
    return a.name<b.name
end

function addon.DungeonReport(db,first,last,character)
    local report = {groups={},characters={},unassigned=0}
    local groups,characters = {},{}
    for _,r in ipairs(db.sessions) do
        if not characters[r.character] then
            characters[r.character] = true
            table.insert(report.characters,r.character)
        end
        if first and first<=r.ended and r.ended<=last and (not character or r.character==character) then
            for _,run in ipairs(r.runs) do
                local info = run.stats
                local name = addon.InstanceName(info and info.key or run.key)
                if name then
                    local g = groups[name]
                    if not g then
                        g = {name=name,search=normalize(name),count=0,seconds=0,last=0,
                            sessions={},covered=0,bosses={},byID={}}
                        groups[name]=g
                        table.insert(report.groups,g)
                    end
                    g.count,g.seconds = g.count+1,g.seconds+run.elapsed
                    g.last = math.max(g.last,r.ended)
                    if g.sessions[#g.sessions]~=r.id then table.insert(g.sessions,r.id) end
                    if info and next(info.bosses) then
                        g.covered = g.covered+1
                        for id,boss in pairs(info.bosses) do
                            local b = g.byID[id]
                            if not b then
                                b = {count=0,last=0}
                                g.byID[id]=b
                                table.insert(g.bosses,b)
                            end
                            b.count=b.count+1
                            if r.ended>=b.last then
                                b.name,b.search,b.last = boss,normalize(boss),r.ended
                            end
                        end
                    end
                elseif run.key:match("^manual:closed:") then
                    report.unassigned = report.unassigned+1
                end
            end
        end
    end
    table.sort(report.characters)
    table.sort(report.groups,ranked)
    for _,g in ipairs(report.groups) do table.sort(g.bosses,ranked) end
    return report
end

-- Text changes only scan the aggregate. Count a mixed session once in the header.
function addon.FilterDungeons(report,query)
    local needle = normalize(query)
    local result,seen = {rows={},runs=0,sessions=0},{}
    for _,g in ipairs(report.groups) do
        local bosses = g.bosses
        if not g.search:find(needle,1,true) then
            bosses = {}
            for _,b in ipairs(g.bosses) do
                if b.search:find(needle,1,true) then table.insert(bosses,b) end
            end
        end
        if bosses==g.bosses or #bosses>0 then
            table.insert(result.rows,{group=g,bosses=bosses})
            result.runs=result.runs+g.count
            for _,id in ipairs(g.sessions) do
                if not seen[id] then
                    seen[id]=true
                    result.sessions=result.sessions+1
                end
            end
        end
    end
    return result
end

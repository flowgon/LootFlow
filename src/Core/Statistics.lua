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
    local timed = s.route and s.profilePlace==addon.InstanceName(c.instance)
    if p and p.run==run then
        -- A confirmed offline reset can split this run after the first kill.
        if not p.newBosses then
            p.newBosses,p.priorBosses = {},{}
            for key,value in pairs(run.bosses or {}) do p.priorBosses[key]=value end
        end
        if timed and not p.newBosses[id] then
            p.newSplits=p.newSplits or {}
            p.newSplits[id]=math.max(0,run.clock:Elapsed()-p.elapsed)
        end
        p.newBosses[id]=name
    end
    run.bosses = run.bosses or {}
    local fresh=not run.bosses[id]
    -- Sample on first credit, independent of visibility, combat exit and gear.
    if timed and fresh then
        run.splits=run.splits or {}
        run.splits[id]=run.clock:Elapsed()
    end
    if fresh then s.statsRevision = s.statsRevision + 1 end
    run.awaitingDungeon = nil
    run.bosses[id]=name
    s.hasBoss = true
    return fresh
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

local function newGroup(name)
    return {name=name,search=normalize(name),count=0,seconds=0,last=0,
        sessions={},covered=0,bosses={},byID={}}
end

-- Saved IDs start at one. Zero represents the entire active session, even
-- when it contributes to several dungeons or has more than one run.
local function addRun(g,id,ended,elapsed,bosses)
    g.count,g.seconds = g.count+1,g.seconds+elapsed
    g.last = math.max(g.last,ended)
    if id==0 then g.live=(g.live or 0)+1 end
    if g.sessions[#g.sessions]~=id then table.insert(g.sessions,id) end
    if not bosses or not next(bosses) then return end
    g.covered=g.covered+1
    for key,name in pairs(bosses) do
        local b = g.byID[key]
        if not b then
            b = {count=0,last=0}
            g.byID[key]=b
            table.insert(g.bosses,b)
        end
        b.count=b.count+1
        if id==0 then b.live=(b.live or 0)+1 end
        if ended>=b.last then
            b.name,b.search,b.last = name,normalize(name),ended
        end
    end
end

function addon.DungeonReport(db,first,last,character)
    local report = {groups={},characters={},unassigned=0,changeAt=math.huge}
    local groups,characters = {},{}
    for _,r in ipairs(db.sessions) do
        if not characters[r.character] then
            characters[r.character] = true
            table.insert(report.characters,r.character)
        end
        if first and first<=r.ended and (not character or r.character==character) then
            -- A rolling window only needs a new history scan at a boundary.
            local change = r.ended>last and r.ended or r.ended+(last-first)+1
            report.changeAt=math.min(report.changeAt,change)
            if r.ended<=last then
                for _,run in ipairs(r.runs) do
                    local info = run.stats
                    local name = addon.InstanceName(info and info.key or run.key)
                    if name then
                        if not (info and info.empty) then
                            groups[name]=groups[name] or newGroup(name)
                            addRun(groups[name],r.id,r.ended,run.elapsed,info and info.bosses)
                        end
                    elseif run.key:match("^manual:closed:") then
                        report.unassigned=report.unassigned+1
                    end
                end
            end
        end
    end
    table.sort(report.characters)
    for _,g in pairs(groups) do
        table.sort(g.bosses,ranked)
        table.insert(report.groups,g)
    end
    table.sort(report.groups,ranked)
    return report
end

local function copy(t)
    local out={}
    for k,v in pairs(t) do out[k]=v end
    return out
end

-- Overlay the live run objects on a cached report. Copy only affected
-- dungeons so repeated updates cannot accumulate credit or mutate history.
function addon.LiveDungeons(saved,s,now,player,include)
    if not s or s.state=="stopped" then return saved end
    local report=copy(saved)
    report.characters=copy(saved.characters)
    local known=false
    for _,name in ipairs(report.characters) do
        if name==player then known=true break end
    end
    if not known then
        table.insert(report.characters,player)
        table.sort(report.characters)
    end
    if not include then return report end
    report.state=s.state
    report.groups=copy(saved.groups)
    local index={}
    for i,g in ipairs(report.groups) do index[g.name]=i end
    for key,run in pairs(s.byInstance) do
        local name=addon.InstanceName(run.archivedInstance or key)
        if name and addon.HasDungeonActivity(run) then
            local i=index[name] or #report.groups+1
            local g=report.groups[i]
            if not g then
                g=newGroup(name)
            elseif not g.live then
                g=copy(g)
                g.sessions=copy(g.sessions)
                g.bosses,g.byID={},copy(g.byID)
                for id,b in pairs(g.byID) do
                    g.byID[id]=copy(b)
                    table.insert(g.bosses,g.byID[id])
                end
            end
            report.groups[i],index[name]=g,i
            local elapsed=run.clock:Elapsed()
            addRun(g,0,now,elapsed,run.bosses)
            if run==s.current then
                report.timed,report.elapsed=g,elapsed
            end
        elseif not name and key:match("^manual:closed:") then
            report.unassigned=report.unassigned+1
        end
    end
    for _,g in ipairs(report.groups) do
        if g.live then table.sort(g.bosses,ranked) end
    end
    table.sort(report.groups,ranked)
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

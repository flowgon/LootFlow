local _, addon = ...
-- Stop recording at the budget instead of silently evicting results.
local sessionLimit, detailLimit = 2000, 50000
local function list(t, limit)
    assert(type(t) == "table" and #t <= limit)
    local count = 0
    for i in pairs(t) do
        assert(type(i) == "number" and i % 1 == 0 and i >= 1 and i <= #t)
        count = count + 1
    end
    assert(count == #t)
    return count
end

local function number(n)
    return type(n) == "number" and n >= 0 and n < 1e16
end

local function checkStats(run,stats)
    if stats==nil then return 0 end
    assert(type(stats)=="table" and addon.InstanceName(stats.key))
    assert(run.key==stats.key or run.key:match("^manual:closed:%d+$"))
    assert(type(stats.bosses)=="table")
    assert(stats.empty==nil or (stats.empty==true and not next(stats.bosses)))
    local n = 0
    for id,name in pairs(stats.bosses) do
        assert(addon.ValidEncounter(id,name))
        n=n+1
    end
    return n
end

-- Optional metadata lives alongside the v1 snapshot so older clients can
-- still restore the session. Copy it again at Stop to isolate history.
function addon.SaveRunStats(s,data)
    local entries = {}
    for i,run in ipairs(s.runs) do
        local empty = not addon.HasDungeonActivity(run)
        if run.bosses or run.archivedInstance or empty then
            local key = run.archivedInstance or data.runs[i].key
            if addon.InstanceName(key) then
                local bosses = {}
                for id,name in pairs(run.bosses or {}) do bosses[id]=name end
                -- Keep the financial split intact. Legacy history has no empty marker.
                local splits
                if run.splits and next(run.splits) then
                    splits={}
                    for id,t in pairs(run.splits) do splits[id]=t end
                end
                entries[i]={key=key,bosses=bosses,empty=empty or nil,splits=splits}
            end
        end
    end
    if next(entries) then return entries end
end

local function checkEntries(data,entries)
    assert(type(entries)=="table")
    for i,info in pairs(entries) do
        checkStats(assert(data.runs[i]),info)
    end
end

function addon.RestoreRunStats(s,data,entries)
    if entries==nil then return true end
    if not pcall(checkEntries,data,entries) then return false end
    local intact=true
    for i,info in pairs(entries) do
        local run = s.runs[i]
        run.awaitingDungeon = info.empty
        if info.key~=data.runs[i].key then run.archivedInstance=info.key end
        if next(info.bosses) then
            run.bosses,s.hasBoss = {},true
            for id,name in pairs(info.bosses) do run.bosses[id]=name end
        end
        -- Recover valid boss records even if optional timing data is damaged.
        if info.splits~=nil then
            local times={}
            if type(info.splits)=="table" then
                for id,t in pairs(info.splits) do
                    if info.bosses[id] and number(t) and t<=data.runs[i].elapsed+.01 then times[id]=t
                    else intact=false end
                end
            else intact=false end
            if next(times) then run.splits=times end
        end
    end
    return intact
end

local function validate(db)
    assert(db.version == 1 and (db.period == 7 or db.period == 14 or db.period == 0))
    list(db.sessions, sessionLimit)
    if db.profiles ~= nil then
        list(db.profiles,500)
        for _,p in ipairs(db.profiles) do
            if p.deleted then
                assert(p.deleted == true and not p.place and not p.name)
            else
                assert(type(p.place) == "string" and #p.place > 0 and #p.place <= 512)
                assert(type(p.name) == "string" and #p.name > 0 and #p.name <= 160 and not p.name:find("[|%c]"))
                assert(p.default == nil or type(p.default) == "boolean")
            end
        end
    end
    local details = 0
    for i, r in ipairs(db.sessions) do
        assert(r.id == i and number(r.ended) and r.ended >= 946684800 and r.ended < 4102444800)
        if r.profile then assert(db.profiles[r.profile].place == r.farm) end
        for _, name in ipairs({"farm", "character"}) do
            assert(type(r[name]) == "string" and #r[name] > 0 and #r[name] <= 512)
        end
        for _, key in ipairs({"seconds","coins","vendor","market","costs","personal","pending","kills"}) do
            assert(number(r[key]))
        end
        assert(type(r.deduct) == "boolean" and type(r.expenses) == "table")
        for _, cost in pairs(r.expenses) do
            assert(number(cost.amount))
            details = details + 1
        end
        details = details + list(r.drops, detailLimit) + list(r.runs, detailLimit)
        assert(details <= detailLimit)
        for _, run in ipairs(r.runs) do
            assert(number(run.elapsed) and number(run.coins) and number(run.kills) and type(run.key) == "string")
            details = details + checkStats(run,run.stats)
            assert(details<=detailLimit)
        end
        for _, d in ipairs(r.drops) do
            assert(number(d.item) and d.item > 0 and number(d.quantity) and d.quantity > 0)
            assert(d.price == nil or (number(d.price) and addon.PriceLabels[d.source]))
            assert(d.name == nil or type(d.name) == "string")
        end
    end
    return details
end

function addon.LoadHistory()
    if LootFlowHistoryDB == nil then LootFlowHistoryDB = { version=1, period=0, sessions={} } end
    local ok, count = pcall(validate, LootFlowHistoryDB)
    if ok then return { db=LootFlowHistoryDB, details=count } end
    return { db={period=0, sessions={}}, warning="History unavailable. Existing data kept." }
end

function addon.DeleteHistory(h, record)
    if not h.details or not record then return end
    local rows = h.db.sessions
    if rows[record.id] ~= record then return end
    table.remove(rows, record.id)
    -- In version 1 IDs are array positions. Selection uses record identity.
    for i=record.id,#rows do rows[i].id = i end
    h.details = h.details - #record.drops - #record.runs
    for _,run in ipairs(record.runs) do h.details = h.details - checkStats(run,run.stats) end
    for _ in pairs(record.expenses) do h.details = h.details - 1 end
    h.warning = nil
    return true
end

function addon.RecordHistory(c)
    local h, s = c.history, c.session
    if not h or h.warning then return end
    local t = s.total
    if t.coins == 0 and t.kills == 0 and #s.batches == 0 and t.costs == 0 and not s.hasBoss then return end
    local rows, count = h.db.sessions, #s.batches + #s.runs
    for _,run in ipairs(s.runs) do
        for _ in pairs(run.bosses or {}) do count=count+1 end
    end
    for _ in pairs(s.costs) do count = count + 1 end
    if #rows >= sessionLimit or h.details + count > detailLimit then
        h.warning = "History full. New session not saved to history."
        return h.warning
    end
    local data = addon.WriteSession(c)
    if not data then return "Could not record this result in history." end
    for i,info in pairs(addon.SaveRunStats(s,data) or {}) do data.runs[i].stats=info end
    local farm = s.farm or data.zone
    for _, run in ipairs(data.runs) do
        local dungeon = run.key:match("^party:(.+):%d+$") or run.key:match("^raid:(.+):%d+$")
        if dungeon then farm = dungeon break end
    end
    -- Copy only financial and run details. Never retain recovery event IDs.
    for i, d in ipairs(data.batches) do
        d.link = addon.ItemReference(d.item,s.batches[i].link)
        local info = c.options.items[d.item]
        d.name = info and info.name
    end
    local r = {
        id=#rows+1, ended=GetServerTime and GetServerTime() or time(),
        character=UnitName("player") or "Unknown",
        realm="Unknown", -- Older v1 readers require a nonempty string. Forever ignores it.
        farm=farm, zone=data.zone, seconds=data.total.elapsed, coins=t.coins, kills=t.kills,
        vendor=t.vendor, market=t.market, personal=t.personal, pending=t.pending,
        costs=t.costs, deduct=c.options.expenses == true, expenses=data.costs,
        runs=data.runs, drops=data.batches,
    }
    rows[r.id] = r
    if s.profilePlace == farm and s.profile and s.profile > 0 then
        r.profile,r.route = s.profile,s.route
    end
    h.details = h.details + count
end

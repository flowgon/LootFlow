local _, addon = ...
local floor, format = math.floor, string.format
local missing = "—"
-- Barlow lacks U+25C7. Tile 11 is the personal-value outline diamond.
addon.PersonalMark = "|TInterface\\AddOns\\LootFlow\\Media\\Graphite.tga:12:12:0:0:128:128:96:128:64:96|t"

local function clock(seconds)
    if seconds == nil then return missing end
    local h, m, s = floor(seconds / 3600), floor(seconds / 60) % 60, floor(seconds) % 60
    return (h > 0 and h .. ":" or "") .. format("%02d:%02d", m, s)
end

local function groupedNumber(value)
    local digits = tostring(value):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (digits:gsub("^,", ""))
end
addon.GroupedNumber = groupedNumber

local function money(value, personal, pending, grouped)
    if value == nil then return missing end
    local abs = math.abs(value)
    local prefix = (personal and addon.PersonalMark .. " " or "") .. (value < 0 and "-" or "")
    local suffix = pending and " ?" or ""
    local copper = floor(abs + 0.5)
    if copper < 100 then
        return prefix .. copper .. "|cffe09970c|r" .. suffix
    elseif copper < 10000 then
        return prefix .. floor(copper / 100) .. "|cffbec6d2s|r "
            .. format("%02d", copper % 100) .. "|cffe09970c|r" .. suffix
    end
    local silver = floor(abs / 100 + 0.5)
    local gold = tostring(floor(silver / 100))
    if grouped then
        gold = groupedNumber(gold)
    end
    return prefix .. gold .. "|cffffc45ag|r "
        .. format("%02d", silver % 100) .. "|cffbec6d2s|r" .. suffix
end

addon.PanelMoney = money
addon.PanelClock = clock

function addon.HourlyTip(visits,hourly,entries24h,wait)
    local rows = {}
    if not hourly then
        return "Hourly lockouts", "", {{"Entry history unavailable"}}
    end
    if #visits==0 then
        rows[1] = {"No active hourly lockouts"}
    else
        rows[1] = {"DUNGEON", "FREES IN", "caption"}
        local marked
        for i,v in ipairs(visits) do
            local nextUp = not marked and v.seconds and v.seconds==wait
            local suffix = v.inside and "  ·  Inside" or nextUp and "  ·  Next" or ""
            rows[i+1] = {v.name..suffix, v.seconds and clock(v.seconds) or "Pending", nextUp and "accent"}
            marked = marked or nextUp
        end
    end
    rows[#rows+1] = {"All dungeons", (5-hourly).." of 5 used", "footer"}
    rows[#rows+1] = {"Last 24 hours", entries24h..(entries24h==1 and " entry" or " entries")}
    return "Hourly lockouts", hourly.." remaining", rows
end

function addon.IncomeTip(session, options, hint)
    if not session then return end
    local t = addon.Totals(session.total, options.expenses, options.personal)
    local pending = t.pending>0
    local rows = {
        {"Coin looted", money(t.coins)},
        {"Loot value", money(t.vendor+t.market,false,pending)},
        {"Gross", money(t.gross,false,pending)},
        {options.expenses and "Expenses" or "Expenses (off)", money(t.costs)},
        {"Net profit", money(t.net,false,pending), "subtotal"},
        {"Personal value", money(t.personal,true)},
    }
    if options.personal and t.personal>0 then
        rows[#rows+1] = {"Financial / h", money(t.financialRate,false,pending)}
    end
    rows[#rows+1] = {"Gold / h", money(t.displayRate,options.personal and t.personal>0,pending), "accent"}
    if hint then rows[#rows+1] = {hint,nil,"footer"} end
    local count = #session.runs
    return "Session earnings", count..(count==1 and " run" or " runs"), rows
end

function addon.PanelFigures(scope, options)
    local t = addon.Totals(scope, options.expenses, options.personal)
    local marked = options.personal and t.personal > 0
    return {
        time = clock(t.seconds), kills = options.unknownKills and missing or tostring(t.kills),
        total = money(t.display, marked, t.pending > 0),
        rate = money(t.displayRate, marked, t.pending > 0),
    }
end

function addon.PanelSummary(session, options)
    local run = session and session.current
    local t = session and addon.PanelFigures(session.total, options)
    local r = run and addon.PanelFigures(run, options)
    return {
        zone = options.profile or options.zone or "LootFlow",
        state = session and session.state or "idle",
        rate = t and t.rate or missing, total = t and t.total or missing,
        label = options.expenses and "Net profit" or "Gold total",
        time = t and t.time or "00:00", kills = t and t.kills ~= missing and t.kills .. " kills" or missing,
        run = run and "RUN " .. run.index or "RUN", runTime = r and r.time or missing,
        runKills = r and r.kills or missing, runGold = r and r.total or missing,
        hourly = options.hourly or missing, entries24h = options.entries24h or missing,
        nextEntry = options.pendingExit and "Pending" or clock(options.nextSeconds),
    }
end

-- The open run (including a paused one) and zero-length splits are not
-- useful pace comparisons. Between entries the times reflect play so far.
function addon.PanelPace(session)
    local sum, count, best, index = 0, 0
    for i,run in ipairs(session.runs) do
        if run ~= session.current or session.state == "stopped" then
            local seconds = run.clock:Elapsed()
            if seconds > 0 then
                sum, count = sum + seconds, count + 1
                if not best or seconds < best then best, index = seconds, i end
            end
        end
    end
    if best then return clock(math.floor(sum/count + .5)), index, clock(best) end
end

function addon.PanelLoot(view, session, selected, visible)
    local run = selected or (session and session.current)
    local scope = session and (not view.whole and run or session.total)
    if scope ~= view.scope then
        view.offset, view.scope, view.revision, view.loot = 0, scope, nil, {}
    end
    if scope and scope.revision ~= view.revision then
        local anchor = view.offset > 0 and view.loot[view.offset + 1]
        view.loot = addon.SortedLoot(scope)
        view.revision = scope.revision
        if anchor then
            for i, row in ipairs(view.loot) do
                if row.item == anchor.item then view.offset = i - 1 break end
            end
        end
    end
    view.offset = math.max(0, math.min(view.offset, #view.loot - (visible or view.count)))
    return run and not view.whole and "Run " .. run.index or "Session"
end

function addon.PanelPrice(row)
    if row.pending == row.quantity then return "Pending" end
    return money(row.value, row.personal > 0, row.pending > 0)
end

-- Per-character display choices. Leave an unfamiliar saved table untouched.
local defaults = { legendary=true, epic=true, rare=false, valuable=false, milestone=false, fastest=false,
    edge=false, intensity=80, duration=2.5, threshold=50, milestoneGold=100 }
local limits = { intensity={10,100,10}, duration={1,5,.5}, threshold={1,9999,1} }
local milestones = {25,50,100,250,500,1000}
local milestoneIndex = {}
for i,amount in ipairs(milestones) do milestoneIndex[amount] = i end

function addon.StepMilestone(gold,step)
    local index = milestoneIndex[gold]
    if index then return milestones[index+step] end
end

function addon.HighlightOptions(layout)
    local saved = layout.highlights
    if saved == nil then return defaults end
    if type(saved) ~= "table" then return defaults, true end
    for k,v in pairs(saved) do
        local range = limits[k]
        if type(v) ~= type(defaults[k]) or (k=="milestoneGold" and not milestoneIndex[v]) or
            (range and (v < range[1] or v > range[2] or v % range[3] ~= 0)) then
            return defaults, true
        end
    end
    local opts = {}
    for k,v in pairs(defaults) do opts[k] = v end
    for k,v in pairs(saved) do opts[k] = v end
    return opts
end

function addon.ChangeHighlight(layout,key,value)
    local _,locked = addon.HighlightOptions(layout)
    if locked or (key=="milestoneGold" and not milestoneIndex[value]) then return end
    local range = limits[key]
    if range then value = math.max(range[1],math.min(range[2],value)) end
    layout.highlights = layout.highlights or {}
    layout.highlights[key] = value
end

-- Compare completed runs at the same precision as the tracker clock. A first
-- completion, a tie or an empty split cannot establish a new personal best.
function addon.FasterRun(session,run)
    if not run or run.index < 2 or (run.kills==0 and run.coins==0 and not next(run.items)) then return end
    local seconds = floor(run.clock:Elapsed())
    if seconds <= 0 then return end
    local matched = false
    for _,other in ipairs(session.runs) do
        if other ~= run and other ~= session.current and
            (other.kills>0 or other.coins>0 or next(other.items)) then
            local t = floor(other.clock:Elapsed())
            if t > 0 then
                if seconds >= t then return end
                matched = true
            end
        end
    end
    if matched then return seconds end
end

function addon.LootHighlight(opts,quality,batch)
    if opts.legendary and quality == 5 then return "legendary" end
    if opts.epic and quality == 4 then return "epic" end
    if opts.valuable and batch.price and batch.source ~= "personal"
        and batch.price * batch.quantity >= opts.threshold * 10000 then return "valuable" end
    if opts.rare and quality == 3 then return "rare" end
end

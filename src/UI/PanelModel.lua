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
        gold = gold:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    end
    return prefix .. gold .. "|cffffc45ag|r "
        .. format("%02d", silver % 100) .. "|cffbec6d2s|r" .. suffix
end

addon.PanelMoney = money
addon.PanelClock = clock

function addon.HourlyTip(options)
    local visits, rows = {}, {}
    local hourly, daily, wait
    if options.hourlyVisits then hourly,daily,wait = options.hourlyVisits(visits) end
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
            local suffix = not v.seconds and "  ·  Inside" or nextUp and "  ·  Next" or ""
            rows[i+1] = {v.name..suffix, v.seconds and clock(v.seconds) or "1h from exit", nextUp and "accent"}
            marked = marked or nextUp
        end
    end
    if daily==0 then rows[#rows+1] = {"Daily limit  ·  Next entry", clock(wait)}
    elseif #visits==0 and wait then rows[#rows+1] = {"Next daily slot",clock(wait)} end
    rows[#rows+1] = {"All dungeons", (5-hourly).." of 5 used", "footer"}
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
        hourly = options.hourly or missing, daily = options.daily or missing,
        nextEntry = options.afterExit and "1h from exit" or clock(options.nextSeconds),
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

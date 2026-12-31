local _, addon = ...
local R = {}
addon.Rivals = R

-- Monday 00:00 UTC. Keep the two boards independent of dashboard filters.
function R.Week(stamp)
    return math.floor((stamp - 345600) / 604800)
end

function R.Attempt(r)
    if r.soloDungeon ~= true or r.seconds < 1800 or #r.runs == 0 then return end
    local entry = {name=r.soloOwner, dungeon=r.farm, week=R.Week(r.ended),
        seconds=math.floor(r.seconds), kills=r.kills, coins=r.coins, count=#r.runs,
        runs={}, items={}, mine=true}
    for i,run in ipairs(r.runs) do entry.runs[i] = math.floor(run.elapsed) end
    for _,drop in ipairs(r.drops) do
        entry.items[drop.item] = (entry.items[drop.item] or 0) + drop.quantity
    end
    return entry
end

-- Cache one quote per item for the board. Never consult personal prices,
-- source selections, recorded sale estimates or the expense ledger.
function R.Price(c,id)
    local info = c:Metadata(id)
    if not info or not info.vendor then return end
    local value,source = info.vendor,"Vendor"
    if not addon.IsGear(info.classID,info.equipLoc) then
        local q = addon.PriceQuotes(id,value,{"tsmMarket","auctionator"})
        if q.tsmMarket then value,source = q.tsmMarket,"TSM Market"
        elseif q.auctionator then value,source = q.auctionator,"Auctionator" end
    end
    return {name=info.name,icon=info.icon,vendor=info.vendor,market=value,source=source}
end

local function score(e,mode,prices,quote)
    local total,vendor = e.coins or e.summary,e.coins or e.summary
    if e.summary then
        if mode ~= "Vendor" then return end
    else
        local missing = false
        for id,qty in pairs(e.items) do
            if prices[id] == nil then prices[id] = quote(id) or false end
            local p = prices[id]
            if p then
                total = total + qty*(mode == "Vendor" and p.vendor or p.market)
                vendor = vendor + qty*p.vendor
            else missing = true end
        end
        if missing then return nil,true end
    end
    return {entry=e,name=e.name,total=total,vendor=vendor,rate=math.floor(total*3600/e.seconds+.5)}
end

function R.Board(entries,week,mode,prices,quote)
    local board = {byName={},list={},pending=0,summaries=0}
    for _,e in ipairs(entries) do
        if e.week == week then
            local group = board.byName[e.dungeon]
            if not group then
                group = {name=e.dungeon,best={},rows={}}
                board.byName[e.dungeon] = group
                table.insert(board.list,group)
            end
            local s,missing = score(e,mode,prices,quote)
            if missing then board.pending = board.pending + 1
            elseif s then
                local prev = group.best[e.name]
                if not prev or s.rate > prev.rate then group.best[e.name] = s end
            else board.summaries = board.summaries + 1 end
        end
    end
    table.sort(board.list,function(a,b) return a.name < b.name end)
    for _,g in ipairs(board.list) do
        for _,s in pairs(g.best) do table.insert(g.rows,s) end
        table.sort(g.rows,function(a,b)
            if a.rate == b.rate then return a.name < b.name end
            return a.rate > b.rate
        end)
        for i,s in ipairs(g.rows) do
            s.rank = i > 1 and g.rows[i-1].rate == s.rate and g.rows[i-1].rank or i
            if s.entry.mine then g.me = s else g.other = g.other or s end
        end
        g.first = g.rows[1]
    end
    return board
end

-- Produce the same ordered item rows for inspection and comparison.
function R.Items(left,right,prices,mode,hourly)
    local items,seen = {},{}
    if not left.entry.items or (right and not right.entry.items) then return items end
    for _,s in ipairs({left,right}) do
        for id in pairs(s.entry.items) do
            if not seen[id] then
                seen[id] = true
                local p = prices[id]
                local function count(row)
                    if not row then return 0 end
                    return (row.entry.items[id] or 0) * (hourly and 3600/row.entry.seconds or 1)
                end
                local a,b = count(left),count(right)
                local unit = mode == "Vendor" and p.vendor or p.market
                table.insert(items,{id=id,price=p,a=a,b=b,unit=unit,gap=(a-b)*unit})
            end
        end
    end
    table.sort(items,function(a,b)
        if math.abs(a.gap) == math.abs(b.gap) then return a.id < b.id end
        return math.abs(a.gap) > math.abs(b.gap)
    end)
    return items
end

-- Pair splits by run number. Unmatched runs still count for the session rate.
function R.MatchedRuns(a,b)
    local count = math.min(#a,#b)
    if count == 0 then return 0 end
    local delta = 0
    for i=1,count do delta = delta+a[i]-b[i] end
    return count,delta/count
end

-- Only describe a share when it contributes in the direction of the gap.
-- An offsetting gain can make an individual difference larger than the net.
function R.GapShare(part,gap)
    if part*gap <= 0 or math.abs(part)>math.abs(gap) then return end
    return math.floor(100*part/gap+.5)
end

function R.Breakdown(me,other,hourly)
    local function split(player)
        local e = player.entry
        -- Scale each component before display rounding. Subtracting rounded
        -- rates can change a gap by a silver at the half-silver boundary.
        local factor = hourly and 3600/e.seconds or 1
        return {coins=e.coins*factor,items=(player.total-e.coins)*factor,
            gross=hourly and player.rate or player.total}
    end
    local a,b = split(me),split(other)
    local coins,items = a.coins-b.coins,a.items-b.items
    local byItems = math.abs(items) >= math.abs(coins)
    local share = R.GapShare(byItems and items or coins,items+coins)
    return a,b,byItems,share
end

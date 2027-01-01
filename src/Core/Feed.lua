local _, addon = ...

-- Only preferences are persisted. Positions use the feed's own scaled coordinates.
local defaults = {
    enabled=true, items=true, coins=true, value=true, sessionsOnly=false,
    style="Ledger", outline="Thin", duration=5, rows=5, up=true, width=316, scale=100, opacity=100,
    x=-340, y=-125,
}
local ranges = {
    duration={2,10}, rows={2,8}, width={220,520}, scale={70,140}, opacity={0,100},
    x={-100000,100000}, y={-100000,100000},
}

local disabled = {enabled=false}
setmetatable(disabled,{__index=defaults})

function addon.FeedOptions(layout)
    local saved = layout.feed
    if saved == nil then return defaults end
    if type(saved) ~= "table" then return disabled,true end
    local out = {}
    for key,default in pairs(defaults) do
        local v,range = saved[key],ranges[key]
        if v == nil then v = default end
        -- Older previews offered an icon-only style. Keep its saved data intact.
        if key=="style" and v=="Icons" then v="Ledger" end
        if type(v) ~= type(default)
            or (range and not (v >= range[1] and v <= range[2]))
            or (range and key ~= "x" and key ~= "y" and v%1 ~= 0)
            or (key=="outline" and v~="Off" and v~="Thin" and v~="Thick")
            or (key=="style" and v~="Ledger" and v~="Slim") then
            return disabled,true
        end
        out[key] = v
    end
    return out
end

local Stream = {}
Stream.__index = Stream

function addon.NewFeedStream()
    return setmetatable({rows={},recent={},cursor=0},Stream)
end

function Stream:Push(key,drop,opts,now)
    if not opts.enabled or (drop.item and not opts.items) or (not drop.item and not opts.coins) then return end
    -- Keep deduplication bounded even on characters that never start a session.
    for _,seen in ipairs(self.recent) do if key==seen then return end end
    self.cursor = self.cursor%64+1
    self.recent[self.cursor] = key
    -- A receipt can arrive before the next fade tick. Only roll up coins
    -- while the previous row is still visible, including its fade-out.
    self:Expire(now,opts.duration)
    local rows = self.rows
    for i,prev in ipairs(rows) do
        if prev.item == drop.item and prev.price == drop.price and prev.source == drop.source
            and (not drop.item or now-prev.at <= .75) then
            drop.count = drop.count + prev.count
            drop.appeared = prev.appeared or prev.at
            table.remove(rows,i)
            break
        end
    end
    drop.at = now
    table.insert(rows,1,drop)
    while #rows>opts.rows do table.remove(rows) end
    return true
end

function Stream:Expire(now,duration)
    local rows = self.rows
    while #rows>0 and now-rows[#rows].at >= duration+.4 do table.remove(rows) end
    return #rows
end

function addon.FeedAlpha(elapsed,duration,age)
    local progress = math.max(0,math.min(1,(age or elapsed)/.15))
    return math.max(0,math.min(progress*(2-progress),1-(elapsed-duration)/.4))
end

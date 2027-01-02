local _, addon = ...
local R = {}
addon.Resets = R
local prefix = "LootFlowReset1"
local lifetime = 3600
local function now() return (GetServerTime or time)() end

local function readable(v)
    return not issecretvalue or not issecretvalue(v)
end

local function party()
    return IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid())
end

local function member(unit)
    -- Forever returns the surname separately. Addon whispers use the
    -- complete name, and two party members can share a first name.
    local first, surname = UnitName(unit)
    if not readable(first) or not readable(surname) or type(first) ~= "string" or first == "" then return end
    if type(surname) == "string" and surname ~= "" then return first.." "..surname end
    local full = GetUnitName and GetUnitName(unit)
    if not readable(full) then return end
    if type(full) == "string" and full ~= "" then return full end
    return first
end

local function leader()
    if not party() or not UnitIsGroupLeader then return end
    for i=1,4 do
        local unit = "party"..i
        if UnitIsGroupLeader(unit) then return member(unit) end
    end
end

-- A same-account leader may have logged off before the main can ask.
-- Keep one optional receipt outside the strict v1 recovery and entry formats.
local function handoff(c)
    local h = c.history
    if not h or not h.details then return end
    local v = h.db.dungeonReturn
    if v ~= nil then
        if type(v) ~= "table" or type(v.owner) ~= "string" or type(v.name) ~= "string"
            or type(v.at) ~= "number" or v.at <= 0 or v.at % 1 ~= 0
            or (v.reset ~= nil and v.reset ~= true) then return end
        for k in pairs(v) do
            if k ~= "owner" and k ~= "name" and k ~= "at" and k ~= "reset" then return end
        end
    end
    return h.db,v
end

function R.Save(c,links)
    local name = c.instance and c.instance:match("^party:(.+):%d+$")
    if not name or c.session.state == "stopped" or not c.session.current or not party() then return end
    local at = now()
    links.visit = {name=name,at=at}
    local db = handoff(c)
    local owner = member("player")
    if db and owner then db.dungeonReturn = {name=name,at=at,owner=owner} end
end

function R.Connect(frame,c)
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage then return end
    local ok,result = pcall(C_ChatInfo.RegisterAddonMessagePrefix,prefix)
    if not ok or (result ~= 0 and result ~= true) then return end
    local registered,value = pcall(frame.RegisterEvent,frame,"CHAT_MSG_ADDON")
    c.resetChannel = registered and value ~= false
end

-- Called only on a localized reset success outside the instance. Never
-- infer a reset from a logout, a reset request or a failed reset.
function R.Success(c,name)
    if not party() or not UnitIsGroupLeader or not UnitIsGroupLeader("player") or not UnitIsConnected then return end
    local _,v = handoff(c)
    local at = now()
    c.receipts = c.receipts or {}
    for who,r in pairs(c.receipts) do
        if at-r.at > lifetime then c.receipts[who] = nil end
    end
    for i=1,4 do
        local unit = "party"..i
        local who = member(unit)
        local online = who and UnitIsConnected(unit)
        if who and readable(online) and online == false then
            c.receipts[who] = {name=name,at=at}
            if v and v.owner == who and v.name == name and at >= v.at and at-v.at <= lifetime then
                v.reset = true
            end
        end
    end
end

local function send(target,data)
    if #data <= 240 then
        pcall(C_ChatInfo.SendAddonMessage,prefix,data,"WHISPER",target)
    end
end

function R.Receive(c,key,data,channel,sender)
    if not readable(key) or not readable(channel) or not readable(sender) or not readable(data) then return end
    if key ~= prefix or channel ~= "WHISPER" or type(sender) ~= "string" or type(data) ~= "string"
        or #data > 240 or not party() or not UnitIsGroupLeader then return end
    local token = data:match("^Q:(%d+)$")
    if token then
        local r = c.receipts and c.receipts[sender]
        if not r or not UnitIsGroupLeader("player") or #token > 16 then return end
        local age = now()-r.at
        if age < 0 or age > lifetime then return end
        for i=1,4 do
            if member("party"..i) == sender then
                c.receipts[sender] = nil
                send(sender,"R:"..token..":"..r.at..":"..r.name)
                return
            end
        end
        return
    end
    local p = c.returning
    if not p or not p.asked or sender ~= p.asked or sender ~= leader() or now()-p.at > 10 then return end
    local id,stamp,name = data:match("^R:(%d+):(%d+):(.+)$")
    if id ~= p.token or name ~= p.name then return end
    local at = tonumber(stamp)
    if at >= p.left and at <= p.at and p.at-at <= lifetime then c:ConfirmReturn(p.key) end
end

local function offer(c,p)
    if c.returning ~= p then return end
    if not c.returnPrompt then
        c.returnPrompt = addon.NewEntryPrompt(function(expected) c:ConfirmReturn(expected) end,
            true,function() c:EndReturn() end)
    end
    c.returnPrompt:Offer(p.name,p.key)
end

function R.Check(c)
    local s,key = c.session,c.instance
    local name = key and key:match("^party:(.+):%d+$")
    if not name or not s.current or s.state == "stopped" then return end
    local links = LootFlowItemLinksDB
    local visit = type(links) == "table" and links.visit
    local at = now()
    local left = type(visit) == "table" and visit.name == name and visit.at
    if type(left) ~= "number" or left <= 0 or left % 1 ~= 0 or left > at then left = nil end
    if not left and not party() then return end
    local db,v = handoff(c)
    local run = s.current
    local p = {key=key,name=name,run=run,at=at,left=left,
        elapsed=run.clock:Elapsed(),coins=run.coins,kills=run.kills,batches=#s.batches,
        awaitingDungeon=run.awaitingDungeon}
    c.returning = p
    if v and v.owner == member("player") then
        db.dungeonReturn = nil
        if v.name == name and v.at == left and v.reset and at-left <= lifetime then
            return c:ConfirmReturn(key)
        end
    end
    if not left or at-left > lifetime or not c.resetChannel or not C_Timer or not C_Timer.After then
        return offer(c,p)
    end
    -- Give the roster time to populate. Only the current leader receives
    -- the request. The token links a response to this login, not a player.
    p.token = tostring(math.random(100000,999999))
    local function ask()
        if c.returning ~= p then return end
        local target = leader()
        if target and (not p.asked or p.asked == target) then
            p.asked = target
            send(target,"Q:"..p.token)
        end
    end
    ask()
    C_Timer.After(1,ask)
    C_Timer.After(2.5,function() offer(c,p) end)
end

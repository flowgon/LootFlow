local _, addon = ...
local R = addon.Rivals
local prefix = "LootFlowR1"
local channels = {Guild="GUILD",Party="PARTY",Friends="WHISPER"}
local audiences = {GUILD="Guild",PARTY="Party",WHISPER="Friends"}

local function safe(text)
    return type(text) == "string" and #text > 0 and #text <= 80 and not text:find("[|%c;]")
end

function R.Friends()
    local names,api = {},C_FriendList
    if api and api.GetNumFriends and api.GetFriendInfoByIndex then
        for i=1,api.GetNumFriends() do
            local f = api.GetFriendInfoByIndex(i)
            if f and f.connected and safe(f.name) then table.insert(names,f.name) end
        end
    end
    table.sort(names)
    return names
end

local function available(scope,target)
    if scope == "Guild" then return IsInGuild and IsInGuild() end
    if scope == "Party" then return IsInGroup and IsInGroup() and IsInRaid and not IsInRaid() end
    if scope == "Friends" then
        for _,name in ipairs(R.Friends()) do if name == target then return true end end
    end
end

-- Losing solo eligibility is permanent for the attempt. A recovered
-- session has no continuous roster observation and stays history-only.
function R.Observe(c,start)
    local s = c.session
    if not s or s.state == "stopped" then return end
    local dungeon = c.instance and c.instance:match("^party:(.+):%d+$")
    if start then s.contender = dungeon end
    if not c.rosterEvents or not IsInGroup or IsInGroup() or (c.instance and dungeon ~= s.contender) then
        s.contender = nil
    end
end

function R.Entries(c,scope)
    local list = {}
    local player = addon.CharacterName("player")
    for _,r in ipairs(c.history.db.sessions) do
        if player and r.soloOwner == player then
            local e = R.Attempt(r)
            if e then table.insert(list,e) end
        end
    end
    for _,e in ipairs(c.exchange[scope] or {}) do
        if available(scope,e.name) then table.insert(list,e) end
    end
    return list
end

-- Only a single selected record is transmitted. The client supplies
-- the sender. No profile names, links, GUIDs or custom prices on the wire.
local function encode(s,level)
    local e = s.entry
    if not e.mine or not safe(e.dungeon) then return end
    local header = table.concat({e.dungeon,e.week,e.seconds,e.count,e.kills},";")
    if level == "Summary" then return header..";S;"..s.vendor end
    if level ~= "Detailed" then return end
    local drops = {}
    for id,n in pairs(e.items) do table.insert(drops,id.."x"..n) end
    return header..";D;"..e.coins..";"..table.concat(e.runs,",")..";"..table.concat(drops,",")
end

local function uint(value,max)
    assert(value and value:match("^%d+$") and #value <= 11)
    local n = tonumber(value)
    assert(n <= max)
    return n
end

local function decode(data,sender)
    local dungeon,week,seconds,count,kills,level,body = data:match("^([^;]+);(%d+);(%d+);(%d+);(%d+);([SD]);(.+)$")
    assert(safe(dungeon))
    local current = R.Week(GetServerTime())
    local e = {name=sender,dungeon=dungeon,week=uint(week,current),seconds=uint(seconds,604800),
        count=uint(count,200),kills=uint(kills,1000000)}
    assert(e.seconds >= 1800 and e.count > 0 and e.week >= current-1)
    if level == "S" then e.summary = uint(body,99999999999) return e end
    local coins,runs,drops = body:match("^(%d+);([%d,]+);([%dx,]*)$")
    e.coins,e.runs,e.items = uint(coins,99999999999),{},{}
    local elapsed = 0
    for part in (runs..","):gmatch("(.-),") do
        local n = uint(part,e.seconds)
        elapsed = elapsed + n
        table.insert(e.runs,n)
    end
    assert(#e.runs == e.count and elapsed <= e.seconds)
    if drops ~= "" then
        for pair in (drops..","):gmatch("(.-),") do
            local id,n = pair:match("^(%d+)x(%d+)$")
            id,n = uint(id,10000000),uint(n,1000000)
            assert(id > 0 and n > 0 and not e.items[id])
            e.items[id] = n
        end
    end
    return e
end

local function repaint(c)
    local d = c.dashboard
    if d and d.inRivals and d.frame:IsShown() and d.db == c.history.db then d.rivals:Changed() end
end

-- Records and partial messages are bounded and live only until logout/reload.
function R.Receive(c,key,data,channel,sender)
    if not c.exchange.ready then return end
    if issecretvalue and (issecretvalue(key) or issecretvalue(data) or issecretvalue(sender) or issecretvalue(channel)) then return end
    local scope = audiences[channel]
    if not scope or key ~= prefix or not safe(sender) or type(data) ~= "string" or #data > 220 then return end
    local player = addon.CharacterName("player")
    if not player or sender == player or not available(scope,sender) then return end
    local list = c.exchange[scope]
    local buffer = scope..":"..sender
    local pending = c.exchange.pending
    if data == "X" then
        pending[buffer] = nil
        for i=#list,1,-1 do if list[i].name == sender then table.remove(list,i) end end
        repaint(c)
        return
    end
    local serial,i,n,body = data:match("^(%d%d%d%d):([1-8])/([1-8]):(.+)$")
    if not serial or i > n then return end
    local now = GetTime()
    local p = pending[buffer]
    if i == "1" then
        local count = 0
        for k,v in pairs(pending) do
            if now-v.at > 10 then pending[k] = nil else count = count+1 end
        end
        if count >= 32 then return end
        p = {id=serial,n=n,at=now}
        pending[buffer] = p
    end
    if not p or now-p.at > 10 or p.id ~= serial or p.n ~= n or tonumber(i) ~= #p+1 then return end
    table.insert(p,body)
    if i ~= n then return end
    pending[buffer] = nil
    local ok,e = pcall(decode,table.concat(p),sender)
    if not ok then return end
    for j=#list,1,-1 do
        local old = list[j]
        if old.name == sender and old.week == e.week and old.dungeon == e.dungeon then table.remove(list,j) end
    end
    if #list >= 150 then return end
    table.insert(list,e)
    repaint(c)
end

function R.PartyChanged(c)
    local names = {}
    for i=1,4 do names[i] = addon.CharacterName("party"..i) or "" end
    local roster = table.concat(names,";")
    if c.exchange.roster ~= roster or not available("Party") then
        c.exchange.roster = roster
        R.ResetAudience(c,"Party")
    end
end

function R.GuildChanged(c)
    local x = c.exchange
    local name = GetGuildInfo and GetGuildInfo("player")
    if not name or name ~= x.guild then
        x.guild = name
        R.ResetAudience(c,"Guild")
    end
end

function R.FriendsChanged(c)
    local list = c.exchange.Friends
    for i=#list,1,-1 do
        if not available("Friends",list[i].name) then table.remove(list,i) end
    end
    if c.dashboard and c.dashboard.rivals and c.dashboard.rivals.scope=="Friends" then repaint(c) end
end

function R.ResetAudience(c,scope)
    local x = c.exchange
    x[scope] = {}
    for key in pairs(x.pending) do
        if key:sub(1,#scope+1) == scope..":" then x.pending[key] = nil end
    end
    x.generation[scope] = (x.generation[scope] or 0)+1
    if c.dashboard and c.dashboard.rivals and c.dashboard.rivals.scope==scope then repaint(c) end
end

function R.Send(c,scope,target,level,record)
    local x,d = c.exchange,c.dashboard
    if not d or not d.inRivals or not d.rivals or d.rivals.db ~= c.history.db or d.db ~= c.history.db or not d.frame:IsShown() then return end
    if not x.ready then return "Addon messaging is unavailable." end
    if not available(scope,target) then return "Join this audience or choose an online friend first." end
    if x.busy or (x.nextSend or 0) > GetTime() then return "Please wait a few seconds before sending again." end
    if scope ~= "Friends" then target = nil end
    local packets = {}
    if level == "Withdraw" then packets[1] = "X"
    else
        local data = record and encode(record,level)
        if not data or #data > 1600 then return "Record too large or unavailable. Try a Vendor summary." end
        local player = addon.CharacterName("player")
        if not player or not record or record.entry.name ~= player then return "Record unavailable." end
        local ok = pcall(decode,data,player)
        if not ok then return "Record is outside the sharing limits." end
        x.serial = ((x.serial or 0)+1)%10000
        local n = math.ceil(#data/200)
        for i=1,n do
            packets[i] = string.format("%04d:%d/%d:",x.serial,i,n)..data:sub(200*i-199,200*i)
        end
    end
    if #packets > 1 and not (C_Timer and C_Timer.After) then return "Timer unavailable." end
    local generation = x.generation[scope]
    x.busy,x.nextSend,x.status = true,GetTime()+4,"Sending…"
    local function send(i)
        local ok,code
        if generation == x.generation[scope] and available(scope,target) and d.db == c.history.db then
            ok,code = pcall(C_ChatInfo.SendAddonMessage,prefix,packets[i],channels[scope],target)
        end
        if not ok or (code ~= 0 and code ~= true) then
            x.status = "Send interrupted. Check your audience and try again."
        elseif packets[i+1] then
            C_Timer.After(.35,function() send(i+1) end)
            return
        else
            x.status = level == "Withdraw" and "Withdrawal requested. Copies may remain." or "Record sent. Delivery is not guaranteed."
        end
        x.busy = nil
        repaint(c)
    end
    send(1)
    return x.status
end

function R.Connect(frame,c)
    local function register(event)
        local ok,result = pcall(frame.RegisterEvent,frame,event)
        return ok and result ~= false
    end
    c.exchange = {Guild={},Party={},Friends={},pending={},generation={}}
    c.exchange.guild = GetGuildInfo and GetGuildInfo("player")
    c.rosterEvents = register("GROUP_ROSTER_UPDATE")
    R.PartyChanged(c)
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage then return end
    local ok,result = pcall(C_ChatInfo.RegisterAddonMessagePrefix,prefix)
    c.exchange.ready = ok and (result == 0 or result == true) and c.rosterEvents
        and register("PLAYER_GUILD_UPDATE") and register("FRIENDLIST_UPDATE") and register("CHAT_MSG_ADDON")
end

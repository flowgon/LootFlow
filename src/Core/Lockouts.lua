local _, addon = ...
local hour, day = 3600, 86400
local Ledger = {}
Ledger.__index = Ledger

-- Character-local observations, independent of sessions and their clocks.
local function valid(data)
    if type(data) ~= "table" or data.version ~= 1 or type(data.entries) ~= "table" then return false end
    for key in pairs(data) do
        if key ~= "version" and key ~= "entries" then return false end
    end
    local count, previous = 0, 0
    for key in pairs(data.entries) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 or key > #data.entries then return false end
        count = count + 1
    end
    if count ~= #data.entries then return false end
    for _, row in ipairs(data.entries) do
        if type(row) ~= "table" or type(row.name) ~= "string" or row.name == "" then return false end
        for key in pairs(row) do
            if key ~= "name" and key ~= "at" and key ~= "reset" then return false end
        end
        if row.reset ~= nil and row.reset ~= true then return false end
        if type(row.at) ~= "number" or row.at % 1 ~= 0 or row.at < previous then return false end
        previous = row.at
    end
    return true
end

function addon.NewLedger(data, now)
    if not valid(data) or not now then return end
    return setmetatable({ entries = data.entries, now = now, exits = {} }, Ledger)
end

local function timestamp(self)
    local t = self.now()
    local log = self.entries
    if type(t) ~= "number" or t <= 0 or t % 1 ~= 0 or (#log > 0 and log[#log].at > t) then return end
    return t
end

function Ledger:Time()
    local t = timestamp(self)
    if not t then return end
    local log = self.entries
    while log[1] and log[1].at + day <= t do
        -- A long visit can leave the entry window before its slot frees.
        local left = self.exits[log[1]]
        if log[1]==self.inside or (left and left+hour>t) then break end
        self.exits[table.remove(log,1)] = nil
    end
    return t
end

function Ledger:Last(name)
    for i = #self.entries, 1, -1 do
        local row = self.entries[i]
        if not name or row.name == name then return row end
    end
end

-- Keep the strict v1 entry log intact. The optional per-character recovery
-- data stores exits by distance from the newest entry so pruning old days
-- cannot shift a timestamp onto a different visit.
function Ledger:RestoreExits(saved)
    if saved==nil then return end
    self.unrecognized = saved
    if type(saved)~="table" then return end
    local exits,now = {},timestamp(self)
    if not now then return end
    for offset,v in pairs(saved) do
        if type(offset)~="number" or offset<1 or offset%1~=0 or type(v)~="table"
            or type(v.name)~="string" or type(v.at)~="number" or type(v.left)~="number"
            or v.at%1~=0 or v.left%1~=0 or v.left<v.at or v.left>now then return end
        for key in pairs(v) do
            if key~="name" and key~="at" and key~="left" then return end
        end
        local row = self.entries[#self.entries-offset+1]
        if row and row.name==v.name and row.at==v.at then exits[row]=v.left end
    end
    self.exits,self.unrecognized = exits,nil
end

function Ledger:SaveExits()
    if self.unrecognized~=nil then return self.unrecognized end
    local now = self:Time()
    if not now then return end
    local saved = {}
    for i,row in ipairs(self.entries) do
        -- A logout inside may be followed by a party reset. Record the last
        -- observation without manufacturing an exit event during a UI reload.
        local left = row==self.inside and now or self.exits[row]
        if left and left+hour>now then
            saved[#self.entries-i+1] = {name=row.name,at=row.at,left=left}
        end
    end
    return next(saved) and saved or nil
end

function Ledger:Leave()
    local row = self.inside
    if row then self.exits[row]=self:Time() end
    self.inside = nil
end

function Ledger:Resume(name)
    local row = self:Last(name)
    local t = self:Time()
    if row and not row.reset and t and (self.exits[row] or row.at)+hour>t then
        self.inside = row
    end
end

function Ledger:Enter(name, returnedAt)
    local t = self:Time()
    if not t then return end
    local last = self:Last(name)
    if returnedAt then
        local latest = self.entries[#self.entries]
        if returnedAt > t or returnedAt + day <= t or (latest and returnedAt < latest.at) then return end
        if last then last.reset = true end
    elseif last and not last.reset and (self.exits[last] or last.at) + hour > t then
        -- Returning to the same copy within its hour does not use another slot.
        self.inside = last
        return
    end
    self.inside = { name = name, at = returnedAt or t }
    self.entries[#self.entries + 1] = self.inside
    return true
end

function Ledger:Reset(name)
    local last = self:Last(name)
    if last then last.reset = true end
end

local function freesFirst(a,b)
    if a.inside~=b.inside then return b.inside end
    if a.seconds==b.seconds then return a.index<b.index end
    return a.seconds<b.seconds
end

local function expiresAt(self,row)
    return (self.exits[row] or row.at)+hour
end

-- Only an open tooltip requests the individual visits. Never sort the saved log.
local function remaining(self,t,details)
    if not t then return end
    -- Preview the current copy from its original entry, even after a
    -- reload. Its preview can never release a slot or outrank an exit.
    local expires,preview,entries24h = {},nil,0
    for i,row in ipairs(self.entries) do
        if row.at+day>t then entries24h=entries24h+1 end
        local inside = row==self.inside
        local expiry = expiresAt(self,row)
        local seconds = expiry-t
        if inside then
            if row.at+hour>t then preview=row.at+hour-t end
            seconds = preview
        elseif expiry>t then expires[#expires+1]=expiry end
        if details and (inside or expiry>t) then
            details[#details+1]={name=row.name,index=i,inside=inside,seconds=seconds}
        end
    end
    if details then table.sort(details,freesFirst) end
    table.sort(expires)
    local count = #expires+(self.inside and 1 or 0)
    local expiry = expires[math.max(1,count-4)]
    return math.max(0, 5 - count), entries24h, expiry and expiry - t or preview
end

function Ledger:Remaining(details)
    return remaining(self,self:Time(),details)
end

-- Only the live controller polls. Tooltip and panel reads never consume
-- alerts. The first observation skips expirations during logout or reload.
function Ledger:PollExpirations()
    local now,previous = timestamp(self),self.checkedAt
    if not now or (previous and now<=previous) then return end
    self.checkedAt = now
    if not previous then return end
    local expired = 0
    for _,row in ipairs(self.entries) do
        local expiry = expiresAt(self,row)
        if row~=self.inside and expiry>previous and expiry<=now then
            expired = expired+1
        end
    end
    if expired>0 then return expired,(remaining(self,now)) end
end

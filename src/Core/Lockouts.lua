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

function Ledger:Time()
    local t = self.now()
    local log = self.entries
    if type(t) ~= "number" or t <= 0 or t % 1 ~= 0 or (#log > 0 and log[#log].at > t) then return end
    while log[1] and log[1].at + day <= t do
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
    local exits,now = {},self:Time()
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
    self.inside = nil
    if row then self.exits[row]=self:Time() end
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
    if a.seconds==b.seconds then return a.index<b.index end
    return (a.seconds or math.huge)<(b.seconds or math.huge)
end

-- Only an open tooltip requests the individual visits. Never sort the saved log.
function Ledger:Remaining(details)
    local t = self:Time()
    if not t then return end
    -- A return to an earlier dungeon can reorder exits. Reserve the current
    -- slot immediately but only start its countdown once the player leaves.
    local expires,inside = {},0
    for i,row in ipairs(self.entries) do
        local expiry = (self.exits[row] or row.at)+hour
        if row==self.inside then inside=1
        elseif expiry>t then expires[#expires+1]=expiry end
        if details and (row==self.inside or expiry>t) then
            details[#details+1]={name=row.name,index=i,seconds=row~=self.inside and expiry-t or nil}
        end
    end
    if details then table.sort(details,freesFirst) end
    table.sort(expires)
    local count = #expires+inside
    local expiry = expires[math.max(1,count-4)]
    local n = #self.entries
    if n >= 30 then
        local daily = self.entries[n - 29].at + day
        expiry = math.max(daily, count >= 5 and expiry or 0)
    elseif count==0 and n > 0 then
        expiry = self.entries[1].at + day
    end
    return math.max(0, 5 - count), math.max(0, 30 - n), expiry and expiry - t
end

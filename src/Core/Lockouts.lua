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
    return setmetatable({ entries = data.entries, now = now }, Ledger)
end

function Ledger:Time()
    local t = self.now()
    local log = self.entries
    if type(t) ~= "number" or t <= 0 or t % 1 ~= 0 or (#log > 0 and log[#log].at > t) then return end
    while log[1] and log[1].at + day <= t do table.remove(log, 1) end
    return t
end

function Ledger:Last(name)
    for i = #self.entries, 1, -1 do
        local row = self.entries[i]
        if not name or row.name == name then return row end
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
    elseif last and not last.reset and last.at + hour > t then
        -- Returning to the same copy within its hour does not use another slot.
        return
    end
    self.entries[#self.entries + 1] = { name = name, at = returnedAt or t }
    return true
end

function Ledger:Reset(name)
    local last = self:Last(name)
    if last then last.reset = true end
end

function Ledger:Remaining()
    local t = self:Time()
    if not t then return end
    local count, expiry = 0, nil
    for i = #self.entries, 1, -1 do
        local row = self.entries[i]
        if row.at + hour <= t then break end
        count = count + 1
        expiry = row.at + hour
        -- With extra observations, a slot frees when the fifth newest expires.
        if count == 5 then break end
    end
    local n = #self.entries
    if n >= 30 then
        local daily = self.entries[n - 29].at + day
        expiry = math.max(daily, count >= 5 and expiry or 0)
    elseif not expiry and n > 0 then
        expiry = self.entries[1].at + day
    end
    return math.max(0, 5 - count), math.max(0, 30 - n), expiry and expiry - t
end

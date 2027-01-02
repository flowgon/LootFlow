local name, addon = ...
local Updates = addon.Updates
local Client = {}
Client.__index = Client
local prefix = "LootFlowVer1"
local sources = "Check CurseForge or GitHub Releases."

local function readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function metadata()
    local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local ok, version = pcall(get, name, "Version")
    if ok and readable(version) and type(version) == "string" then
        return (version:gsub("^[vV]", ""))
    end
end

local function member(check)
    if not check then return false end
    local ok, value = pcall(check)
    return ok and readable(value) and value == true
end

local function group()
    if member(IsInRaid) then return "RAID" end
    if member(IsInGroup) then return "PARTY" end
end

local function joined(channel)
    if channel == "GUILD" then return member(IsInGuild) end
    return channel == group()
end

local function other(sender)
    if type(sender) ~= "string" or sender == "" then return false end
    local first, last = UnitName("player")
    if not readable(first) or not readable(last) or type(first) ~= "string" then return false end
    local full = first
    if type(last) == "string" and last ~= "" then full = first.." "..last end
    local who = sender:match("^[^-]+")
    return who and who ~= first and who ~= full
end

local function announce(message)
    DEFAULT_CHAT_FRAME:AddMessage("|TInterface\\AddOns\\LootFlow\\Media\\Brilliant:14:14|t |cff94ded0LootFlow|r  "..message)
end

function Client:Status()
    local db = self.db
    local text = self.version and "Installed v"..self.version or "Installed version unknown"
    if not db then return announce(text.."  ·  Update settings unavailable. Existing data kept.") end
    if not self.stable then return announce(text.."  ·  Version sharing inactive on this build.") end
    if not db.enabled then return announce(text.."  ·  Update notices and sharing off.") end
    if db.seen and Updates.Rank(db.seen) > self.rank then
        text = text.."  ·  Newer version seen: v"..db.seen..". "..sources
    else
        text = text.."  ·  No newer version seen."
    end
    if not self.connected then text = text.."  Version sharing unavailable." end
    announce(text)
end

-- Only announce on joining a channel. Regular roster churn is not a join.
function Client:Roster()
    for _,channel in ipairs({"GUILD","PARTY","RAID"}) do
        if joined(channel) then
            if not self.channels[channel] then
                local start = math.max(GetTime(),self.cooldown[channel] or 0)
                self.channels[channel] = {hello=start+math.random(6,12)}
            end
        else
            self.channels[channel] = nil
        end
    end
end

function Client:Receive(key, data, channel, sender)
    if not readable(key) or key ~= prefix or not readable(channel) or not readable(data)
        or not readable(sender) or type(channel) ~= "string" then return end
    local slot = self.channels[channel]
    local rank = Updates.Rank(data)
    if not slot or not rank or not joined(channel) or not other(sender) then return end
    local db = self.db
    local now = GetTime()
    if rank >= self.rank then
        -- Another client has already answered any older peer on this channel.
        slot.reply = nil
        if rank > self.rank and (not db.seen or rank > Updates.Rank(db.seen)) then
            db.seen = data
            self.due = self.due or now+5
        end
    elseif not slot.hello and not slot.reply then
        -- A late joiner may have missed our greeting. Queue one answer after
        -- the cooldown, still cancellable if an equal or newer peer responds.
        slot.reply = math.max(now,self.cooldown[channel] or 0)+math.random(1,5)
    end
end

local function safeToNotify(c)
    local s = c.session
    if not c.worldReady or c.recovery or (s and s.state == "running" and s.current) then return false end
    if not InCombatLockdown and not UnitAffectingCombat then return false end
    if InCombatLockdown then
        local locked = InCombatLockdown()
        if not readable(locked) or locked then return false end
    end
    if UnitAffectingCombat then
        local combat = UnitAffectingCombat("player")
        if not readable(combat) or combat then return false end
    end
    return true
end

-- Reuse the controller's half-second tick. No periodic broadcasts or polling
-- of the roster while idle. Recheck membership before each delayed send.
function Client:Tick(c)
    if not self.active or not c.worldReady then return end
    local now = GetTime()
    for channel,slot in pairs(self.channels) do
        local at = slot.hello or slot.reply
        if at and now >= at then
            slot.hello, slot.reply = nil, nil
            if joined(channel) then
                self.cooldown[channel] = now+60
                pcall(C_ChatInfo.SendAddonMessage, prefix, self.version, channel)
            end
        end
    end
    if not self.due or now < self.due or not safeToNotify(c) then return end
    self.due = nil
    local version = Updates.Pending(self.db,self.rank)
    if not version then return end
    announce("|cff94ded0v"..version.."|r detected. You have v"..self.version..". "..sources)
    self.db.shown = version
end

function Client:Connect()
    if self.connected or not C_ChatInfo or not C_ChatInfo.SendAddonMessage then return end
    local ok, result = pcall(C_ChatInfo.RegisterAddonMessagePrefix,prefix)
    if not ok or (result ~= 0 and result ~= true) then return end
    local frame = CreateFrame("Frame")
    local registered, value = pcall(frame.RegisterEvent,frame,"CHAT_MSG_ADDON")
    if not registered or value == false then return end
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","PLAYER_GUILD_UPDATE"}) do
        pcall(frame.RegisterEvent,frame,event)
    end
    frame:SetScript("OnEvent",function(_,event,...)
        if not self.active then return end
        if event == "CHAT_MSG_ADDON" then self:Receive(...) else self:Roster() end
    end)
    self.connected = true
end

function Client:Refresh()
    self.channels, self.due = {}, nil
    self.active = self.db and self.db.enabled and self.stable
    if not self.active then return end
    if Updates.Pending(self.db,self.rank) then self.due = GetTime()+12 end
    self:Connect()
    if self.connected then self:Roster() end
end

function Client:Toggle()
    if not self.db then return end
    self.db.enabled = not self.db.enabled
    if not self.db.enabled then self.db.seen = self.db.shown end
    self:Refresh()
end

function addon.NewUpdates()
    local version = metadata()
    local rank = Updates.Rank(version)
    local client = setmetatable({db=Updates.Load(), version=version, rank=rank, cooldown={},
        stable=rank and rank >= Updates.Rank("0.2.1")},Client)
    client:Refresh()
    return client
end

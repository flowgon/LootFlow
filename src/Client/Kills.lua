local _, addon = ...
local damage = {
    SWING_DAMAGE = true, RANGE_DAMAGE = true, SPELL_DAMAGE = true,
    SPELL_PERIODIC_DAMAGE = true, DAMAGE_SHIELD = true,
}

-- Prefer an explicit kill credit. Lethal direct damage also works when the
-- client omits PARTY_KILL. Never infer ownership from a nearby death alone.
local function count(c)
    if not c.session or c.session.state ~= "running" then return end
    c.serial = c.serial + 1
    c.session:Record("kill:" .. c.serial, "kills", 1)
end

local function record(c, _, event, _, source, _, _, _, target, _, _, _, ...)
    if event ~= "PARTY_KILL" and not damage[event] then return end
    if type(target) ~= "string" or not target:match("^Creature%-") then return end
    if not source or (source ~= UnitGUID("player") and source ~= UnitGUID("pet")) then return end
    if event ~= "PARTY_KILL" then
        local overkill = select(event == "SWING_DAMAGE" and 2 or 5, ...)
        if type(overkill) ~= "number" or overkill < 0 then return end
    end
    local now = GetTime()
    if now >= c.nextCleanup then
        for guid, at in pairs(c.deaths) do
            if now - at >= 10 then c.deaths[guid] = nil end
        end
        c.nextCleanup = now + 10
    end
    if c.deaths[target] and now - c.deaths[target] < 10 then return end
    c.deaths[target] = now
    count(c)
    -- The normal one-second panel clock coalesces large pulls.
end

function addon.RegisterKills(frame, c)
    -- Optional signals on Forever. Never derive named encounters from UNIT_DIED.
    for _,event in ipairs({"BOSS_KILL","ENCOUNTER_END"}) do
        local ok, registered = pcall(frame.RegisterEvent,frame,event)
        if ok and registered~=false then c.bossEvents=true end
    end
    c.deaths, c.nextCleanup = {}, 0
    -- Forever can restrict combat-log access. Subscribe to only one feed.
    if type(issecretvalue) == "function" then
        local ok, registered = pcall(frame.RegisterEvent, frame, "UNIT_DIED")
        if ok and registered ~= false then
            c.options.unknownKills = false
            return
        end
    end
    if type(CombatLogGetCurrentEventInfo) ~= "function" or type(UnitGUID) ~= "function" then return end
    local ok, registered = pcall(frame.RegisterEvent, frame, "COMBAT_LOG_EVENT_UNFILTERED")
    c.options.unknownKills = not ok or registered == false
end

local function secret(value)
    return type(issecretvalue)=="function" and issecretvalue(value)
end

function addon.Encounter(c,event,id,name,_,_,success)
    if not c.session or c.session.state~="running" or not c.instance then return end
    if secret(id) or secret(name) then return end
    if event=="ENCOUNTER_END" and (secret(success) or (success~=1 and success~=true)) then return end
    local zone,kind = GetInstanceInfo()
    if secret(zone) or secret(kind) or (kind~="party" and kind~="raid") then return end
    if addon.InstanceName(c.instance)==zone and addon.RecordBoss(c,id,name) and c.gear then
        c.gear:Credit(id,name)
    end
end

function addon.UnitDied(c, guid)
    -- Only inspect the secrecy flag. No identity or killer is available
    -- for these deaths, so nearby kills can contribute to the count.
    if issecretvalue(guid) then count(c) end
end

local function readEvent(c)
    record(c, CombatLogGetCurrentEventInfo())
end

function addon.CombatEvent(c)
    if c.options.unknownKills or not c.session or c.session.state == "stopped" then return end
    if not pcall(readEvent, c) then
        c.options.unknownKills = true
    end
end

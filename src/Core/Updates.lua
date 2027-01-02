local _, addon = ...
local Updates = {}
addon.Updates = Updates

-- The entire wire format is a canonical, bounded, three-part release number.
-- Never accept display text, links, or a development suffix from a peer.
function Updates.Rank(value)
    if type(value) ~= "string" or #value > 14 then return end
    local a,b,c = value:match("^(%d+)%.(%d+)%.(%d+)$")
    if not a or #a > 4 or #b > 4 or #c > 4 then return end
    if a:match("^0%d") or b:match("^0%d") or c:match("^0%d") then return end
    return (tonumber(a)*10000 + tonumber(b))*10000 + tonumber(c)
end

-- Independent account data. Never repair or overwrite an unknown format.
function Updates.Load()
    if LootFlowUpdatesDB == nil then LootFlowUpdatesDB = {version=1, enabled=true} end
    local db = LootFlowUpdatesDB
    if type(db) ~= "table" or db.version ~= 1 or type(db.enabled) ~= "boolean" then return end
    for k in pairs(db) do
        if k ~= "version" and k ~= "enabled" and k ~= "seen" and k ~= "shown" then return end
    end
    if db.seen ~= nil and not Updates.Rank(db.seen) then return end
    if db.shown ~= nil and (not Updates.Rank(db.shown) or not db.seen
        or Updates.Rank(db.shown) > Updates.Rank(db.seen)) then return end
    return db
end

function Updates.Pending(db, installed)
    if db.enabled and db.seen and db.seen ~= db.shown and Updates.Rank(db.seen) > installed then
        return db.seen
    end
end

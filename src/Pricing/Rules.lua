local _, addon = ...

function addon.ValidMoney(value)
    return type(value) == "number" and value >= 0 and value <= 99999999999 and value % 1 == 0
end

local function validRule(rule, item)
    if item and type(rule) == "table" and rule.personal ~= nil then
        for key in pairs(rule) do if key ~= "personal" then return false end end
        return addon.ValidMoney(rule.personal) and rule.personal > 0
    end
    if type(rule) ~= "table" or #rule == 0 then return false end
    local seen = {}
    for i, key in pairs(rule) do
        if type(i) ~= "number" or i < 1 or i > #rule or i % 1 ~= 0 then return false end
        if not addon.PriceLabels[key] or key == "personal" or seen[key] then return false end
        seen[key] = true
    end
    for i = 1, #rule do if not rule[i] then return false end end
    return true
end

local function valid(db)
    if type(db) ~= "table" or db.version ~= 1 then return false end
    for key in pairs(db) do
        if key == "personal" or key == "expenses" or key == "autoStart" or key == "askStart" then
            if type(db[key]) ~= "boolean" then return false end
        elseif key ~= "version" and key ~= "quality" and key ~= "items" then return false end
    end
    if type(db.quality) ~= "table" or type(db.items) ~= "table" then return false end
    for quality, rule in pairs(db.quality) do
        if type(quality) ~= "number" or quality < 0 or quality > 5
            or quality % 1 ~= 0 or not validRule(rule) then return false end
    end
    for id, rule in pairs(db.items) do
        if type(id) ~= "number" or id <= 0 or id % 1 ~= 0 or not validRule(rule, true) then return false end
    end
    return true
end

function addon.LoadPricing()
    local defaults = { version = 1, quality = {}, items = {} }
    if LootFlowPricingDB == nil then LootFlowPricingDB = defaults end
    if valid(LootFlowPricingDB) then return LootFlowPricingDB, false end
    return defaults, true
end

function addon.QualityRule(db, quality)
    if quality == nil then return { "awaitQuality" } end
    return db.quality[quality] or { "vendor" }
end

function addon.ToggleSource(rule, key)
    local selected, result = {}, {}
    for _, source in ipairs(rule) do selected[source] = true end
    selected[key] = not selected[key]
    for _, source in ipairs(addon.PriceSources) do
        if selected[source] then result[#result + 1] = source end
    end
    if #result > 0 then return result end
end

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

-- The client groups ore with stone and bars, and older items can report
-- generic trade goods. Identify raw materials by ID, independent of locale.
addon.PriceCategories = { "Herbs", "Ore", "Skinning", "Cloth", "Enchanting", "Gear" }
local materials = {}
local function register(category, ids)
    for _,id in ipairs(ids) do materials[id] = category end
end

register("Herbs", {
    765,785,2447,2449,2450,2452,2453,3355,3356,3357,3358,3369,3818,3819,3820,3821,
    4625,8153,8831,8836,8838,8839,8845,8846,13463,13464,13465,13466,13467,13468,
    19726,248821,248822,248823,249274,249396,249399,249424,
})
register("Ore", {2770,2771,2772,2775,2776,3858,7911,10620,11370,18562,248815,249391,249425,249426})
register("Skinning", {
    783,2318,2319,2934,4232,4234,4235,4304,4461,5082,5784,5785,6470,6471,7072,
    7286,7287,7392,7428,8154,8165,8167,8169,8170,8171,8368,12607,15408,15410,
    15412,15414,15415,15416,15417,15419,15422,15423,17012,19767,19768,20381,
    20498,20500,20501,248824,248825,249427,249428,249429,
})
register("Cloth", {2589,2592,4306,4338,14047,14256,266143})
register("Enchanting", {
    10938,10939,10940,10978,10998,11082,11083,11084,11134,11135,11137,11138,11139,
    11174,11175,11176,11177,11178,14343,14344,16202,16203,16204,20725,
})

function addon.DefaultCategory(id, info)
    if materials[id] then return materials[id] end
    if not info then return end
    if addon.IsGear(info.classID,info.equipLoc) then return "Gear" end
    if info.classID == 7 and info.subclassID == 9 then return "Herbs" end
    if info.classID == 7 and info.subclassID == 12 then return "Enchanting" end
end

local recognized = {}
for _,name in ipairs(addon.PriceCategories) do recognized[name] = true end

function addon.ValidItemID(id)
    return type(id)=="number" and id>=1 and id<=2147483647 and id%1==0
end

-- A single entry per ID makes two simultaneous assignments impossible.
-- false means uncategorized. Remember the original group for uncached gear.
function addon.LoadMembership()
    if LootFlowMembershipDB == nil then LootFlowMembershipDB = {} end
    local db = LootFlowMembershipDB
    if type(db)~="table" then return {},true end
    for id,edit in pairs(db) do
        if not addon.ValidItemID(id) or type(edit)~="table"
            or (edit.original~=false and not recognized[edit.original])
            or (edit.category~=false and not recognized[edit.category])
            or edit.category==edit.original then return {},true end
        for key in pairs(edit) do
            if key~="original" and key~="category" then return {},true end
        end
    end
    return db,false
end

function addon.PriceCategory(id,info,changes)
    local edit = changes and changes[id]
    if edit then return edit.category or nil end
    return addon.DefaultCategory(id,info)
end

function addon.CategoryItems(c)
    local ids = {}
    local function include(id,name)
        if addon.ValidItemID(id) then ids[id] = name or ids[id] or true end
    end
    for id in pairs(materials) do include(id) end
    for id in pairs(c.membership) do include(id) end
    for id in pairs(c.pricing.items) do include(id) end
    for id,info in pairs(c.options.items) do include(id,info.name) end
    if c.session then
        for id in pairs(c.session.total.items) do include(id) end
    end
    if c.history then
        for _,session in ipairs(c.history.db.sessions) do
            for _,drop in ipairs(session.drops) do include(drop.item,drop.name) end
        end
    end
    return ids
end

function addon.CategoryOrigin(c,id,info)
    local edit = c.membership[id]
    if edit then return edit.original,edit.category end
    local base = addon.DefaultCategory(id,info) or false
    return base,base
end

function addon.IsCategory(name)
    return recognized[name]==true
end

function addon.ValidCategory(key,rule)
    for _,category in ipairs(addon.PriceCategories) do
        if key == category and validRule(rule) then
            for _,source in ipairs(rule) do
                if source == "tsmDisenchant" and key ~= "Gear" then return false end
            end
            return true
        end
    end
    return false
end

-- Keep new rules separate so older clients can still read their pricing DB.
function addon.LoadCategories()
    if LootFlowCategoryDB == nil then LootFlowCategoryDB = {} end
    if type(LootFlowCategoryDB) ~= "table" then return {},true end
    for key,rule in pairs(LootFlowCategoryDB) do
        if not addon.ValidCategory(key,rule) then return {},true end
    end
    return LootFlowCategoryDB,false
end

function addon.InheritedRule(c,id,info)
    local category = addon.PriceCategory(id,info,c.membership)
    local rule = c.categories and c.categories[category]
    if rule then return rule,category end
    return addon.QualityRule(c.pricing,info and info.quality)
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

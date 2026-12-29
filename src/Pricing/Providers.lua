local _, addon = ...

addon.PriceSources = { "vendor", "auctionator", "tsmMin", "tsmMarket", "tsmDisenchant" }
local tsmKeys = { tsmMin = "DBMinBuyout", tsmMarket = "DBMarket", tsmDisenchant = "Destroy" }
addon.PriceLabels = {
    vendor = "Vendor", auctionator = "Auctionator", tsmMin = "TSM Min Buyout",
    tsmMarket = "TSM Market", tsmDisenchant = "TSM Disenchant", personal = "Personal value",
}

local function auctionAPI()
    local api = type(Auctionator) == "table" and Auctionator.API
    local v1 = type(api) == "table" and api.v1
    if type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function" then return v1 end
end

local function tsmAPI()
    if type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function" then
        return TSM_API
    end
end

function addon.MarketStatus()
    return "Auctionator " .. (auctionAPI() and "detected" or "unavailable")
        .. "    /    TSM " .. (tsmAPI() and "detected" or "unavailable")
end

local function quote(source, id)
    local price, age
    if source == "auctionator" then
        local api = auctionAPI()
        if not api then return nil, "Unavailable" end
        price = api.GetAuctionPriceByItemID("LootFlow", id)
        if type(api.GetAuctionAgeByItemID) == "function" then
            local ok, days = pcall(api.GetAuctionAgeByItemID, "LootFlow", id)
            if ok and type(days) == "number" and days >= 0 then age = days end
        end
    else
        local api = tsmAPI()
        if not api then return nil, "Unavailable" end
        local key = tsmKeys[source]
        price = api.GetCustomPriceValue(key, "i:" .. id)
    end
    if price == nil then return nil, "No quote" end
    if type(price) ~= "number" or price <= 0 or price % 1 ~= 0 or price > 9007199254740991 then
        return nil, "Invalid"
    end
    if age and age > 21 then return nil, "Stale" end
    return price, age and (age .. "d") or "Age unknown"
end

-- Read only requested providers at acquisition, explicit edits or inspection.
-- Vendor is a fallback, never a competing bid unless selected.
local accessories = { INVTYPE_NECK = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true }

function addon.IsGear(classID, equipLoc)
    return classID == 2 or classID == 4 or accessories[equipLoc] == true
end

function addon.PriceQuotes(id, vendor, rule, classID, equipLoc)
    local prices, status = { vendor = vendor, fallback = vendor }, {}
    for _, source in ipairs(rule) do
        if source == "tsmDisenchant" and not addon.IsGear(classID,equipLoc) then
            status[source] = classID and "Gear only" or "Class unknown"
        elseif source == "auctionator" or tsmKeys[source] then
            local ok, value, detail = pcall(quote, source, id)
            if ok then prices[source], status[source] = value, detail
            else status[source] = "Error" end
        end
    end
    return prices, status
end

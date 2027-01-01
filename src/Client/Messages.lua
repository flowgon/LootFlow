local _, addon = ...

-- Forever returns the surname separately. Chat senders and whisper
-- targets use the complete name, even when first names are shared.
function addon.CharacterName(unit)
    local first, surname = UnitName(unit)
    if issecretvalue and (issecretvalue(first) or issecretvalue(surname)) then return end
    if type(first) ~= "string" or first == "" then return end
    if type(surname) == "string" and surname ~= "" then return first.." "..surname end
    local full = GetUnitName and GetUnitName(unit)
    if issecretvalue and issecretvalue(full) then return end
    if type(full) == "string" and full ~= "" then return full end
    return first
end

-- Translate the client's format strings once. Preserve argument order for
-- positional locales such as "%2$d x %1$s". Unsupported formats fail closed.
local function compile(template)
    if type(template) ~= "string" or template == "" then return end
    local pattern, order, pos = "^", {}, 1
    while pos <= #template do
        local first, last, index, kind = template:find("%%(%d*%$?)([ds%%])", pos)
        local literal = template:sub(pos, first and first - 1 or #template)
        if literal:find("%%") then return end
        pattern = pattern .. literal:gsub("(%W)", "%%%1")
        if not first then break end
        if kind == "%" then
            pattern = pattern .. "%%"
        else
            order[#order + 1] = tonumber(index:match("%d+")) or #order + 1
            pattern = pattern .. (kind == "d" and "(%d+)" or "(.+)")
        end
        pos = last + 1
    end
    if #order == 0 then return end
    pattern = pattern .. "$"
    return function(text)
        local values = { text:match(pattern) }
        if not values[1] then return end
        local args = {}
        for i, value in ipairs(values) do args[order[i]] = value end
        return args[1], args[2]
    end
end

local function matches(template)
    return compile(template) or function() end
end

local function copper(amount)
    if not amount then return end
    local total, found = 0, {}
    -- Require the whole amount to consist of known denominations.
    amount = amount:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    amount = amount:gsub("|TInterface[\\/]MoneyFrame[\\/]UI%-(%a+)Icon[^|]*|t", " %1")
    for _, unit in ipairs({
        { GOLD_AMOUNT, "Gold", 10000 }, { SILVER_AMOUNT, "Silver", 100 },
        { COPPER_AMOUNT, "Copper", 1 },
    }) do
        local function add(n)
            if found[unit[3]] then return "?" end
            found[unit[3]] = true
            total = total + tonumber(n) * unit[3]
            return ""
        end
        local label = unit[1] and unit[1]:match("^%%d%s*(.+)$")
        if label then
            amount = amount:gsub("(%d+)%s*" .. label:gsub("(%W)", "%%%1"), add)
        end
        amount = amount:gsub("(%d+)%s*" .. unit[2], add)
    end
    if total > 0 and total <= 9007199254740991 and not amount:find("[^%s,]") then return total end
end

function addon.ClientMessages()
    local multiple = matches(LOOT_ITEM_SELF_MULTIPLE)
    local single = matches(LOOT_ITEM_SELF)
    local money, guild = matches(YOU_LOOT_MONEY), matches(YOU_LOOT_MONEY_GUILD)
    local success = matches(INSTANCE_RESET_SUCCESS)
    return {
        item = function(text)
            local link, quantity = multiple(text)
            if not link then link, quantity = single(text), 1 end
            if not link then return end
            local raw = link:gsub("^|c%x%x%x%x%x%x%x%x", ""):gsub("^|cnIQ%d+:", ""):gsub("|r$", "")
            local digits, rest = raw:match("^|Hitem:(%d+)([^|]*)|h[^|]+|h$")
            if not digits or (rest ~= "" and rest:sub(1, 1) ~= ":") then return end
            local id = tonumber(digits)
            local count = tonumber(quantity)
            if id and id > 0 and id <= 2147483647 and count and count > 0 and count <= 2147483647 then
                return id, count, "item:" .. digits .. rest
            end
        end,
        coins = function(text)
            local amount = guild(text) or money(text)
            return copper(amount)
        end,
        reset = success,
    }
end

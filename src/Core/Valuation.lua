local _, addon = ...

function addon.CheckAmount(amount)
    assert(type(amount) == "number" and amount >= 0 and amount % 1 == 0, "Invalid amount")
    return amount
end

-- Pass only usable quotes. A missing quote differs from a known zero.
function addon.SelectPrice(rule, quotes)
    if rule.personal ~= nil then
        return addon.CheckAmount(rule.personal), "personal"
    end
    local best, source
    for _, key in ipairs(rule) do
        local amount = quotes[key]
        if amount ~= nil and addon.CheckAmount(amount) > (best or -1) then
            best, source = amount, key
        end
    end
    if best == nil and quotes.fallback ~= nil then
        return addon.CheckAmount(quotes.fallback), "vendor"
    end
    return best, source
end

function addon.Hourly(copper, seconds)
    if seconds > 0 then return copper * 3600 / seconds end
end

function addon.NewScope(now)
    return {
        clock = addon.NewClock(now), coins = 0, kills = 0, costs = 0,
        vendor = 0, market = 0, personal = 0, pending = 0, items = {}, revision = 0,
    }
end

-- Add a batch or reverse its previous contribution before an explicit edit.
function addon.ApplyBatch(scope, batch, sign)
    local id = batch.item
    scope.revision = scope.revision + 1
    local row = scope.items[id] or { item = id, quantity = 0, value = 0, pending = 0, personal = 0 }
    scope.items[id] = row
    local count = sign * batch.quantity
    row.quantity = row.quantity + count
    if batch.price == nil then
        row.pending = row.pending + count
        scope.pending = scope.pending + count
    else
        local field = batch.source
        if field ~= "personal" and field ~= "vendor" then field = "market" end
        local value = count * batch.price
        if field == "personal" then row.personal = row.personal + value end
        scope[field] = scope[field] + value
        row.value = row.value + value
    end
end

function addon.SortedLoot(scope)
    local rows = {}
    for _, row in pairs(scope.items) do
        rows[#rows + 1] = {
            item = row.item, quantity = row.quantity, value = row.value, pending = row.pending,
            personal = row.personal,
        }
    end
    table.sort(rows, function(a, b)
        if a.value == b.value then return a.item < b.item end
        return a.value > b.value
    end)
    return rows
end

function addon.Totals(scope, expenses, personal)
    local seconds = scope.clock:Elapsed()
    local gross = scope.coins + scope.vendor + scope.market
    local net = gross - scope.costs
    local financial = expenses and net or gross
    local display = financial + (personal and scope.personal or 0)
    return {
        seconds = seconds, kills = scope.kills, coins = scope.coins,
        vendor = scope.vendor, market = scope.market, pending = scope.pending,
        gross = gross, costs = scope.costs, net = net, personal = scope.personal,
        financial = financial, display = display,
        financialRate = addon.Hourly(financial, seconds),
        displayRate = addon.Hourly(display, seconds),
    }
end

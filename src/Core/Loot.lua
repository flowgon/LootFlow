local _,addon = ...

-- Keep personal and financial observations separate even for the same item.
-- The category filter applies to individual batches before aggregation.
function addon.LootReport(rows,category,provider)
    local result = {quantity=0,Market=0,Vendor=0,Personal=0,items={}}
    local cache,groups = {},{}
    for _,row in ipairs(rows) do
        for _,drop in ipairs(row.data.drops) do
            local source = drop.source
            local kind = not drop.price and "Unpriced" or source == "personal" and "Personal"
                or source == "vendor" and "Vendor" or "Market"
            local qty = drop.quantity
            local amount = qty*(drop.price or 0)
            local value,missing = amount,false
            if provider and kind ~= "Personal" and drop.price then
                local quote = addon.CurrentQuote(provider,cache,drop)
                if quote then value = qty*quote else missing,result.partial = true,true end
            end
            result.quantity = result.quantity+qty
            result[kind] = (result[kind] or 0)+value
            if category == "All" or category == kind then
                local key,link = addon.DropKey(drop)
                local item = groups[key]
                if not item then
                    item = {key=key,id=drop.item,name=drop.name or ("Item "..drop.item),
                        personal=kind=="Personal",quantity=0,total=0,recorded=0,sources={},recent={},quotes={}}
                    groups[key] = item
                    result.items[#result.items+1] = item
                end
                item.link = link or item.link
                item.quantity = item.quantity+qty
                item.recorded = item.recorded+amount
                item.total = item.total+value
                item.partial = item.partial or missing
                item.pending = item.pending or kind=="Unpriced"
                local label = addon.PriceLabels[source] or "Unpriced"
                item.sources[label] = (item.sources[label] or 0)+qty
                if source and drop.price then
                    local q = item.quotes[source] or {item=item.id,source=source,quantity=0,price=0}
                    item.quotes[source] = q
                    q.quantity,q.price = q.quantity+qty,q.price+amount
                end
                local recent = item.recent
                local last = recent[#recent]
                if last and last.row == row then last.quantity = last.quantity+qty
                elseif #recent < 3 then recent[#recent+1] = {row=row,quantity=qty} end
            end
        end
    end
    for _,item in ipairs(result.items) do
        item.unit = item.total/item.quantity
        local names = {}
        for name in pairs(item.sources) do names[#names+1] = name end
        table.sort(names,function(a,b)
            if item.sources[a] == item.sources[b] then return a<b end
            return item.sources[a]>item.sources[b]
        end)
        item.source = table.concat(names,"  ·  ")
    end
    return result
end

function addon.LootImpact(item,provider,today)
    if today then return item.total-item.recorded,item.partial end
    local delta,partial = 0,false
    for _,q in pairs(item.quotes) do
        local quote = addon.CurrentQuote(provider,{},q)
        if quote then delta = delta+quote*q.quantity-q.price else partial = true end
    end
    return delta,partial
end

function addon.FilterLoot(items,query,order,ascending)
    local list = {}
    local lower = strlower or string.lower
    local find = lower(query:match("^%s*(.-)%s*$"))
    for _,item in ipairs(items) do
        if lower(item.title or item.name):find(find,1,true) or tostring(item.id)==find then
            list[#list+1] = item
        end
    end
    table.sort(list,function(a,b)
        if a[order] == b[order] then return a.key < b.key end
        if ascending then return a[order] < b[order] end
        return a[order] > b[order]
    end)
    return list
end

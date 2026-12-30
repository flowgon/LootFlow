local _, addon = ...
local E = {sources={"tsmMin","auctionator","tsmMarket","vendor","fixed"}}
addon.Expenses = E

local function int(n,max)
    return type(n)=="number" and n%1==0 and n>=1 and n<=max
end

local function fields(t,allowed)
    for k in pairs(t) do
        assert(type(k)=="string" and (" "..allowed.." "):find(" "..k.." ",1,true))
    end
end

local function list(t,limit)
    assert(#t<=limit)
    local n = 0
    for i in pairs(t) do assert(int(i,#t)) n=n+1 end
    assert(n==#t)
    return t
end

local function validName(name)
    return type(name)=="string" and name:find("%S") and not name:find("[|%c]")
        and #name<=120 and #name:gsub("[\128-\191]","")<=30
end

local function validate(db)
    fields(db,"version nextID presets")
    assert(db.version==1 and int(db.nextID,2147483647))
    local ids,names,auto = {},{},{}
    for _,p in ipairs(list(db.presets,40)) do
        fields(p,"id name place profile auto items")
        assert(int(p.id,db.nextID-1) and not ids[p.id])
        assert(validName(p.name) and not names[p.name:lower()])
        ids[p.id],names[p.name:lower()] = true,true
        assert(p.auto==nil or type(p.auto)=="boolean")
        if p.place then
            assert(type(p.place)=="string" and #p.place>0 and #p.place<=512 and not p.place:find("[|%c]"))
            assert(p.profile==0 or int(p.profile,500))
            if p.auto then
                local key = p.profile..":"..p.place
                assert(not auto[key])
                auto[key] = true
            end
        else
            assert(p.place==nil and p.profile==nil and not p.auto)
        end
        local items = {}
        for _,r in ipairs(list(p.items,30)) do
            fields(r,"item qty source fixed perRun every")
            assert(int(r.item,2147483647) and not items[r.item] and int(r.qty,999))
            items[r.item] = true
            assert(type(r.perRun)=="boolean")
            -- Without an interval the original Session / Each run rules apply.
            assert(r.every==nil or (int(r.every,999) and (not r.perRun or r.every>=2)))
            local found
            for _,key in ipairs(E.sources) do if key==r.source then found=true end end
            assert(found and (r.fixed==nil or (addon.ValidMoney(r.fixed) and r.fixed>0)))
            assert(r.source~="fixed" or r.fixed)
        end
    end
end

function E.New()
    return {version=1,nextID=1,presets={}}
end

function E.Load()
    if LootFlowExpenseDB==nil then LootFlowExpenseDB=E.New() end
    if pcall(validate,LootFlowExpenseDB) then return LootFlowExpenseDB end
    return E.New(),true
end

function E.Name(db,p,name)
    name = name:match("^%s*(.-)%s*$")
    if not validName(name) then return nil,"Use 1–30 characters without markup." end
    for _,other in ipairs(db.presets) do
        if p~=other and name:lower()==other.name:lower() then return nil,"That preset already exists." end
    end
    if not p then
        if #db.presets>=40 or db.nextID>=2147483647 then return nil,"Preset limit reached." end
        p = {id=db.nextID,items={}}
        db.nextID = db.nextID+1
        table.insert(db.presets,p)
    end
    p.name = name
    return p
end

function E.Add(p,id)
    if not int(id,2147483647) then return "Enter an item ID or Shift-click a bag item." end
    if #p.items>=30 then return "This preset already has 30 items." end
    for _,r in ipairs(p.items) do
        if r.item==id then return "Already included. Adjust its quantity instead." end
    end
    table.insert(p.items,{item=id,qty=1,source="tsmMin",perRun=false})
end

function E.Match(db,s,automatic)
    if not s then return end
    for i,p in ipairs(db.presets) do
        if p.place and p.place==s.profilePlace and p.profile==s.profile and (not automatic or p.auto) then
            return p,i
        end
    end
end

function E.Automatic(db,p)
    if not p.place then return "Assign a farm first." end
    for _,other in ipairs(db.presets) do
        if other~=p and other.auto and other.place==p.place and other.profile==p.profile then
            return "Turn off automatic charges for "..other.name.." first."
        end
    end
    p.auto = not p.auto
end

function E.Quote(c,r)
    if r.source=="fixed" then return r.fixed end
    -- A vendor fallback is a sale price, not a missing purchase quote.
    local _,quotes = c:Prices(r.item,{r.source})
    local n = quotes[r.source]
    if addon.ValidMoney(n) and n>0 then return n end
end

-- Keep v1 recovery and history records readable by older clients. Expense IDs
-- already accept strings. Encode the original unit cost and source so a later
-- correction never depends on current prices or a renamed/deleted preset.
function E.Details(id,cost)
    if type(id)~="string" then return end
    local minute,supply = id:match("^minute:(%d+):(supply:.+)$")
    if minute then
        if cost.run or not addon.ValidMoney(tonumber(minute)) then return end
        minute,id = tonumber(minute),supply
    end
    local pid,item,scope,source,unit,name = id:match("^supply:(%d+):(%d+):(%d+):(%a+):(%d+):(.+)$")
    pid,item,scope,unit = tonumber(pid),tonumber(item),tonumber(scope),tonumber(unit)
    if not int(pid,2147483647) or not int(item,2147483647) or not validName(name)
        or not addon.ValidMoney(unit) or unit==0 or not int(cost.amount/unit,999)
        or scope~=(cost.run and cost.run.index or 0) then return end
    for _,key in ipairs(E.sources) do
        if key==source then
            return {preset=pid,item=item,source=source,unit=unit,qty=cost.amount/unit,name=name,minute=minute}
        end
    end
end

function E.Rows(s)
    local rows = {}
    if not s then return rows end
    for id,cost in pairs(s.costs) do
        local row = E.Details(id,cost) or {}
        row.id,row.amount,row.run = id,cost.amount,cost.run and cost.run.index
        rows[#rows+1] = row
    end
    table.sort(rows,function(a,b)
        if a.run~=b.run then return (a.run or 0)>(b.run or 0) end
        if a.minute~=b.minute then return (a.minute or -1)>(b.minute or -1) end
        return tostring(a.id)<tostring(b.id)
    end)
    return rows
end

local function writable(c,s)
    return s and s==c.session and s.state=="running" and not c.readOnly and not c.pricingLocked
end

local function update(c,enable)
    if enable then c.options.expenses,c.pricing.expenses=true,true end
    c.panel:Refresh()
end

function E.Minute(s)
    return math.floor(s.total.clock:Elapsed()/60)
end

-- A manual Apply targets the selected run and the current session interval.
-- Automatic events only add supplies due at that particular boundary.
local function due(r,run,phase,minute)
    if r.perRun then
        return phase~="minute" and run and (run-1)%(r.every or 1)==0
    end
    if phase=="run" then return false end
    if not r.every then return phase~="minute" end
    local at = minute-minute%r.every
    return not phase or at==minute,at
end

-- The ledger previews the same missing lines that Apply will price again
-- before committing. Selecting a preset never changes booked charges.
function E.Plan(c,s,p,run,automatic,minute)
    if not writable(c,s) or not p then return nil,"Start or resume a session first." end
    if run and not s.runs[run] then return nil,"Select an existing run." end
    minute = minute or E.Minute(s)
    -- Skip scanning the ledger on minutes with no scheduled items.
    if automatic=="minute" then
        local pending = false
        for _,r in ipairs(p.items) do
            if due(r,run,automatic,minute) then pending=true break end
        end
        if not pending then return 0,"No new charges for this scope." end
    end
    local charged,any,timed = {},{},{}
    local entries,amount = {},0
    for id,cost in pairs(s.costs) do
        local row = E.Details(id,cost)
        if row and row.preset==p.id then
            any[row.item] = true
            if row.minute then
                timed[row.item] = math.max(timed[row.item] or 0,row.minute)
            elseif not cost.run or cost.run.index==run then charged[row.item]=true end
        end
    end
    for _,r in ipairs(p.items) do
        local scope = r.perRun and run or nil
        local eligible,at = due(r,run,automatic,minute)
        local booked = charged[r.item]
        if at then
            booked = (timed[r.item] and timed[r.item]>=at) or (at==0 and any[r.item])
        elseif not r.perRun then booked=any[r.item] end
        if eligible and not booked then
            local unit = E.Quote(c,r)
            if not unit then
                local info = c:Metadata(r.item)
                return nil,"No quote for "..(info and info.name or "item "..r.item)..". Nothing added.",nil,r.item
            end
            local id = table.concat({"supply",p.id,r.item,scope or 0,r.source,unit,p.name},":")
            if at then id="minute:"..at..":"..id end
            local value = unit*r.qty
            amount = amount+value
            entries[#entries+1] = {id=id,value=value,run=scope,item=r.item,qty=r.qty,minute=at}
        end
    end
    if #entries==0 then return 0,"No new charges for this scope." end
    if not addon.ValidMoney(s.total.costs+amount) then return nil,"Expense limit reached." end
    return amount,nil,entries
end

function E.Apply(c,s,p,run,automatic,minute)
    local amount,reason,entries = E.Plan(c,s,p,run,automatic,minute)
    if not entries then return amount,reason end
    for _,e in ipairs(entries) do s:SetExpense(e.id,e.value,e.run) end
    update(c,not automatic)
    return amount
end

function E.Change(c,s,row,amount,run)
    if not writable(c,s) or not addon.ValidMoney(amount) then return false end
    local id = row and row.id
    if row then
        local old = s.costs[id]
        if not old or old.amount~=row.amount then return false end
        run = old.run and old.run.index
        if row.unit and (amount%row.unit~=0 or amount>999*row.unit) then return false end
    else
        if amount==0 or (run and not s.runs[run]) then return false end
        id = 1
        while s.costs[id] do id=id+1 end
    end
    if amount>0 and not addon.ValidMoney(s.total.costs-(row and row.amount or 0)+amount) then return false end
    s:SetExpense(id,amount,run)
    update(c,not row)
    return true
end

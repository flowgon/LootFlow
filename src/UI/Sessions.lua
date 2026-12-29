local _, addon = ...
local ui, clock = addon.Graphite, addon.PanelClock
local kit = ui.dashboard
local label, tab, money, wheel = kit.label, kit.tab, kit.money, kit.wheel
local muted, mint, white = ui.muted, ui.mint, {.96,.97,.99}
local Sessions = {}
Sessions.__index = Sessions

local function stamp(r)
    return date("%b %d, %Y  %H:%M",r.ended).."   ·   "..r.character
end

local function action(f,x,y,w,text,fn,style)
    return ui.action(ui.button(f,x,y,w,30,text,fn),style)
end

local function clamp(offset,n,visible)
    return math.max(0,math.min(offset,n-visible))
end

function Sessions:List()
    local n = #self.rows
    self.offset = clamp(self.offset,n,#self.buttons)
    for i,b in ipairs(self.buttons) do
        local row = self.rows[i+self.offset]
        b.row = row
        b:SetShown(row ~= nil)
        if row then
            local r = row.data
            b.active:SetShown(self.record == r)
            b.edge:SetShown(self.record == r)
            ui.fit(b.name,15,row.farm)
            ui.fit(b.rate,14,money(row.rate).."/h")
            ui.fit(b.sub,12,date("%b %d %H:%M",r.ended).."  ·  "..r.character.."  ·  "..clock(r.seconds))
            ui.fit(b.net,12,money(row.profit))
        end
    end
    self.count:SetText(n == 0 and "No results" or
        (self.offset+1).."–"..math.min(n,self.offset+#self.buttons).." / "..n.."     ·     Recorded")
    for key,b in pairs(self.sorts) do b:Select(key == self.sort) end
end

local function runLine(b,run,i,open)
    local text = "Run "..i
    ui.fit(b.time,13,clock(run.elapsed))
    ui.fit(b.kills,13,run.kills.." kills")
    ui.fit(b.items,13,run.quantity.." items")
    if not open then return "+   "..text,money(run.gross) end
    return "−   "..text,money(run.gross),"Coin  "..money(run.coins).."      Vendor  "..money(run.vendor)..
        "      Market  "..money(run.market)..(run.costs and "    Costs  "..money(run.costs) or "")
end

function ui.itemDetails(item)
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    local name,quality,icon
    if get then
        local title,_,q,_,_,_,_,_,_,texture = get(item.link or item.id)
        name,quality,icon = title,q,texture
    end
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    item.title = name or item.name
    item.color = color and {color.r,color.g,color.b} or white
    item.icon = icon or 134400
    item.waiting = not name or not icon or quality == nil
end

local function lootLine(b,item,today)
    ui.itemDetails(item)
    b.name:SetTextColor(unpack(item.color))
    b.item,b.link,b.count = item.id,item.link or "item:"..item.id,item.quantity
    b.waiting = item.waiting
    b.icon:SetTexture(item.icon)
    b.quantity:SetText("×"..item.quantity)
    b.amount = money(item.value,item.personal)
    local sub
    if item.personal then sub = "Personal value excluded"
    elseif item.pending then sub = "Unpriced at stop"
    elseif today then
        local delta = item.value-item.original
        local sign = delta < 0 and "|cffff8a7a" or delta > 0 and "|cff94ded0+" or ""
        sub = (item.fallback and "Missing quote  ·  Recorded  " or "Recorded  ")..money(item.original)
            .."     Change  "..sign..money(delta).."|r"
    end
    return item.title,b.amount,sub
end

function Sessions:ItemReady(id)
    if self.page ~= "Loot" or not self.record then return end
    for _,b in ipairs(self.lines) do
        if b.item == id and b.waiting then return self:Details() end
    end
end

function Sessions:Details()
    local v, r, page = self.value,self.record,self.page
    local earnings = {
        {"Coins",r.coins},{"Vendor loot",v.vendor},{"Market loot",v.market},
        {"Gross",v.gross},{r.deduct and "Expenses" or "Expenses disabled",-self.row.deducted},
        {"Net profit",v.profit},{"Personal value",v.personal},
    }
    local runs = page == "Runs"
    local data = runs and v.runs or page == "Loot" and v.loot or earnings
    for i,name in ipairs({"Runs","Loot","Earnings"}) do
        local b = self.tabs[name]
        ui.place(b,self.inspector,15+(i-(v.dungeon and 1 or 2))*100,135,100,29)
        b:SetShown(name ~= "Runs" or v.dungeon == true)
        b:Select(name == page)
    end
    local n = #data
    self.start = clamp(self.start,n,#self.lines)
    self.range:SetText(n == 0 and "No items" or
        (self.start+1).."–"..math.min(self.start+#self.lines,n).." / "..n)
    for k,b in ipairs(self.lines) do
        local i = k+self.start
        local entry = data[i]
        local loot = page == "Loot" and entry ~= nil
        b.icon:SetShown(loot)
        b.quantity:SetShown(loot)
        b.item,b.waiting = nil,nil
        if not loot then ui.closeItem(b) end
        b:SetShown(entry ~= nil)
        if entry then
            local name,amount,sub
            local net = page == "Earnings" and i == 6
            b.name:SetTextColor(unpack(net and mint or white))
            b.sub:SetTextColor(unpack(loot and muted or mint))
            if runs then name,amount,sub = runLine(b,entry,i,i == self.expanded)
            elseif loot then name,amount,sub = lootLine(b,entry,self.today)
            else name,amount = entry[1],money(entry[2]) end
            b.index = i
            local bar = runs and entry.gross > 0
            b.bar:SetShown(bar)
            b.track:SetShown(runs)
            if bar then ui.place(b.bar,b,0,33,math.max(1,494*entry.gross/v.maxGross),2) end
            for j,column in ipairs({b.time,b.kills,b.items}) do
                column:SetShown(runs)
                if runs then ui.place(column,b,86+(j-1)*86,0,82,sub and 17 or 33) end
            end
            b.hoverFill:SetColorTexture(1,1,1,(runs or loot) and .07 or 0)
            ui.place(b.name,b,loot and 43 or 9,0,loot and 255 or runs and 75 or 320,sub and 17 or 33)
            ui.place(b.sub,b,loot and 43 or 9,16,loot and 255 or 320,17)
            ui.fit(b.name,13,name)
            ui.fit(b.price,14,amount)
            ui.fit(b.sub,11,sub or "")
            if loot and GameTooltip:IsOwned(b) then ui.showItem(b) end
        end
    end
    local note = runs and ("Gross per run     ·     Time outside runs  "..clock(v.between)) or
        page == "Loot" and (v.quantity.." items    ·    Personal value excluded") or "Net excludes personal value"
    if self.today then note = (v.partial and "Partial estimate" or "Estimate").."    ·    "..note end
    ui.fit(self.note,12,note)
end

function Sessions:Select(row,today)
    self.pending = nil
    self.confirm:Hide()
    self.actions:Show()
    self.row,self.record,self.today = row,row and row.data,today == true
    self.inspector:SetShown(row ~= nil)
    self.empty:SetShown(not row)
    self:List()
    if not row then self.value = nil return end
    local r = row.data
    local v = addon.InspectSession(row,today and self.dashboard.controller)
    self.value = v
    self.recorded:Select(not today)
    self.estimate:Select(self.today)
    ui.fit(self.name,19,row.farm)
    ui.fit(self.subtitle,13,stamp(r)..(v.dungeon and ("   ·   "..#v.runs.." runs") or ""))
    for i,text in ipairs({money(v.rate),money(v.profit),clock(r.seconds),tostring(r.kills)}) do
        ui.fit(self.stats[i],18,text)
    end
    self.page = self.preferred or "Runs"
    if not v.dungeon and self.page == "Runs" then self.page = "Loot" end
    self.start,self.expanded = 0,nil
    self.message:SetText(today and "Share uses recorded earnings" or "Share opens a chat draft")
    self:Details()
end

function Sessions:Refresh()
    local list = {}
    for i,row in ipairs(self.dashboard.view.current.rows) do list[i] = row end
    local key = self.sort
    table.sort(list,function(a,b)
        local av,bv = a[key] or -math.huge,b[key] or -math.huge
        if av ~= bv then return av > bv end
        if a.data.ended ~= b.data.ended then return a.data.ended > b.data.ended end
        return a.data.id > b.data.id
    end)
    self.rows,self.offset = list,0
    local index = 1
    for i,row in ipairs(list) do if row.data == self.record then index = i break end end
    self.offset = index-1
    self:Select(list[index])
end

local function share(s)
    if not s.row or s.pending then return end
    local open = ChatFrame_OpenChat or (ChatFrameUtil and ChatFrameUtil.OpenChat)
    local box = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() or
        (DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox)
    if box and box:GetText() ~= "" then
        s.message:SetText("Finish your chat draft first")
        return
    end
    local text = addon.SessionSummary(s.row,s.value.dungeon):gsub("|","||")
    if not open or #text > 240 or not pcall(open,text) then
        s.message:SetText("Chat draft unavailable")
    end
end

local function makeList(s)
    local f = kit.card(s.frame,0,0,302,513)
    s.sorts,s.buttons = {},{}
    for i,key in ipairs({"date","rate","profit","seconds"}) do
        s.sorts[key] = tab(f,11+(i-1)*70,10,70,30,({"Date","Gold / h","Profit","Time"})[i],function()
            s.sort,s.record = key,nil
            s:Refresh()
        end)
    end
    local function scroll(step)
        s.offset = s.offset+step
        s:List()
    end
    wheel(f,scroll)
    for i=1,8 do
        local b = ui.button(f,9,47+(i-1)*53,284,51,"",function(button) s:Select(button.row) end)
        if i%2 == 0 then ui.rect(b,0,0,284,51,{1,1,1,.03}) end
        b.active = ui.rect(b,0,0,284,51,{.14,.24,.23},"BORDER")
        b.edge = ui.rect(b,0,0,2,51,mint,"ARTWORK")
        b.name = label(b,10,4,159,23,15,"",white,nil,true)
        b.rate = label(b,172,4,103,23,14,"",mint,"RIGHT",true)
        b.sub = label(b,10,26,174,20,12,"",muted)
        b.net = label(b,186,26,89,20,12,"",muted,"RIGHT")
        wheel(b,scroll)
        s.buttons[i] = b
    end
    s.count = label(f,16,474,270,30,12,"",muted)
end

local function makeActions(s,f)
    local d = s.dashboard
    ui.rect(f,15,458,494,1,ui.line)
    local a = ui.place(CreateFrame("Frame",nil,f),f,15,468,494,34)
    local c = ui.place(CreateFrame("Frame",nil,f),f,15,464,494,44)
    s.actions,s.confirm = a,c
    s.message = label(a,0,0,252,31,12,"",muted)
    s.share = action(a,271,0,108,"Share",function() share(s) end,"primary")
    s.delete = action(a,389,0,105,"Delete",function()
        s.pending = s.record
        ui.fit(s.question,14,"Delete "..s.row.farm.."?")
        ui.fit(s.identity,12,stamp(s.record))
        a:Hide()
        c:Show()
    end,"destructive")
    s.question = label(c,0,0,270,21,14,"",white,nil,true)
    s.identity = label(c,0,21,270,20,12,"",muted)
    s.cancel = action(c,277,6,92,"Cancel",function()
        s.pending = nil
        c:Hide()
        a:Show()
    end)
    s.remove = action(c,379,6,115,"Confirm delete",function()
        local h = d.controller.history
        if s.pending and s.pending == s.record and d.db == h.db and d.inSessions and d.frame:IsShown() then
            addon.DeleteHistory(h,s.pending)
            d:Refresh()
        end
    end,"destructive")
    c:SetScript("OnHide",function() s.pending = nil end)
end

function addon.NewSessions(d)
    local s = setmetatable({dashboard=d,sort="date",page="Runs",stats={},tabs={},lines={}},Sessions)
    s.frame = ui.place(CreateFrame("Frame",nil,d.frame),d.frame,158,105,838,513)
    makeList(s)
    s.empty = label(s.frame,330,210,490,70,15,"No completed sessions here. Try another period or clear filters.",muted,"CENTER")
    local f = kit.card(s.frame,314,0,524,513)
    s.inspector = f
    s.name = label(f,16,10,270,29,19,"",white,nil,true)
    s.subtitle = label(f,16,40,492,22,13,"",muted)
    s.recorded = tab(f,294,11,101,28,"Recorded",function() s:Select(s.row) end)
    s.estimate = tab(f,395,11,113,28,"Today’s prices",function() s:Select(s.row,true) end)
    s.estimate.tip = "Estimate using the original price sources"
    s.estimate.note = "Missing quotes keep their recorded value. See Loot for changes."
    kit.tooltip(s.estimate)
    ui.rect(f,15,70,494,57,ui.surface)
    for i,title in ipairs({"GOLD / H","NET PROFIT","DURATION","KILLS"}) do
        local x = 25+(i-1)*123
        label(f,x,74,114,20,12,title,i==1 and mint or muted,nil,true)
        s.stats[i] = label(f,x,93,114,29,18,"",white,nil,true)
    end
    for i,name in ipairs({"Runs","Loot","Earnings"}) do
        s.tabs[name] = tab(f,15+(i-1)*100,135,100,29,name,function()
            s.preferred,s.page,s.start = name,name,0
            s:Details()
        end)
    end
    s.range = label(f,330,135,177,29,12,"",muted,"RIGHT")
    local function scroll(step)
        s.start = s.start+step
        s:Details()
    end
    wheel(f,scroll)
    for i=1,7 do
        local b = ui.button(f,15,171+(i-1)*37,494,35,"",function(button)
            if s.page ~= "Runs" then return end
            if s.expanded == button.index then s.expanded = nil else s.expanded = button.index end
            s:Details()
        end)
        if i%2 == 1 then ui.rect(b,0,0,494,35,{1,1,1,.035}) end
        b.track = ui.rect(b,0,33,494,2,ui.line,"BORDER")
        b.bar = ui.rect(b,0,33,1,2,{.36,.71,.65},"ARTWORK")
        b.time = label(b,86,0,82,33,13,"",white)
        b.kills = label(b,172,0,82,33,13,"",white)
        b.items = label(b,258,0,82,33,13,"",white)
        b.name = label(b,9,0,320,34,13,"",white)
        b.history = true
        ui.itemHover(b)
        b.icon = ui.place(b:CreateTexture(nil,"ARTWORK"),b,8,4,27,27)
        b.quantity = label(b,303,0,54,34,12,"",muted,"RIGHT")
        b.price = label(b,361,0,123,34,14,"",white,"RIGHT",true)
        b.sub = label(b,9,17,320,18,11,"",mint)
        wheel(b,scroll)
        s.lines[i] = b
    end
    s.note = label(f,16,428,490,27,12,"",muted)
    makeActions(s,f)
    return s
end

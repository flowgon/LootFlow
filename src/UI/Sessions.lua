local _, addon = ...
local ui, clock = addon.Graphite, addon.PanelClock
local kit = ui.dashboard
local label, tab, money, wheel = kit.label, kit.tab, kit.money, kit.wheel
local muted, mint, white = ui.muted, ui.mint, {.96,.97,.99}
local iris,loss = {.63,.69,.91},{1,.54,.48}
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

-- Scrolling can replace the row under a stationary pointer.
local function markSession(b)
    local candidate = b.picking and b.hovered and not b.selected
    local accent = candidate and iris or mint
    b.candidate:SetShown(candidate)
    b.edge:SetShown(b.selected or candidate)
    b.edge:SetColorTexture(unpack(accent))
    local badge = b.picking and (b.selected or candidate)
    b.badge:SetShown(badge)
    b.letter:SetShown(badge)
    if badge then
        b.badge:SetColorTexture(unpack(accent))
        b.letter:SetText(candidate and "B" or "A")
    end
end

local function leaveSession(b)
    b.hovered = false
    if b.picking then markSession(b) end
end

function Sessions:List()
    local n = #self.rows
    self.offset = clamp(self.offset,n,#self.buttons)
    self.listScroll(self.offset,n,#self.buttons)
    for i,b in ipairs(self.buttons) do
        local row = self.rows[i+self.offset]
        b.row = row
        b:SetShown(row ~= nil)
        if row then
            local r = row.data
            b.selected = self.record == r
            b.active:SetShown(b.selected)
            b.hoverFill:SetShown(not self.picking)
            if b.picking ~= self.picking then
                -- Reserve the badge space for every choice so hover never moves the name.
                b.picking = self.picking
                ui.place(b.name,b,b.picking and 35 or 10,4,b.picking and 134 or 159,23)
                b.name.lastText = nil
            end
            markSession(b)
            ui.fit(b.name,15,row.farm)
            ui.fit(b.rate,14,money(row.rate).."/h")
            ui.fit(b.sub,12,date("%b %d %H:%M",r.ended).."  ·  "..r.character.."  ·  "..clock(r.seconds))
            ui.fit(b.net,12,money(row.profit))
        end
    end
    self.count:SetText(n == 0 and "No results" or
        (self.offset+1).."–"..math.min(n,self.offset+#self.buttons).." / "..n..
        (self.picking and "     ·     Choose session B" or "     ·     Recorded"))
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
    if self.comparison and self.comparison.pair then
        for _,b in ipairs(self.comparison.lines) do
            if b.item == id and b.waiting then return self.comparison:DrawRows() end
        end
        return
    end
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
    self.detailScroll(self.start,n,#self.lines)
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

function Sessions:PriceProvider()
    return self.dashboard.controller
end

function Sessions:Select(row,today,picking)
    if self.comparison then self.comparison:Close() end
    self.listFrame:Show()
    self.picking = picking and row ~= nil and #self.rows>1 or false
    self.pick:SetShown(self.picking)
    self.pending = nil
    self.confirm:Hide()
    self.actions:SetShown(not self.picking)
    self.row,self.record,self.today = row,row and row.data,today == true
    self.inspector:SetShown(row ~= nil)
    self.empty:SetShown(not row)
    self:List()
    if not row then self.value = nil return end
    local r = row.data
    local v = addon.InspectSession(row,today and self:PriceProvider())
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
    self.compare:SetEnabled(#self.rows>1)
    self.compare:SetAlpha(#self.rows>1 and 1 or .48)
    self.message:SetText(#self.rows<2 and "Need two sessions" or
        (today and "Share uses saved prices" or "Share opens a draft"))
    self:Details()
end

function Sessions:Refresh(sorting)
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
    local keep = sorting and self.picking
    self:Select(list[index],keep and self.today,keep)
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
    s.listFrame = f
    s.listScroll,s.listThumb = kit.scrollbar(f,296,47,422)
    s.sorts,s.buttons = {},{}
    for i,key in ipairs({"date","rate","profit","seconds"}) do
        s.sorts[key] = tab(f,11+(i-1)*70,10,70,30,({"Date","Gold / h","Profit","Time"})[i],function()
            s.sort = key
            if not s.picking then s.record = nil end
            s:Refresh(true)
        end)
    end
    local function scroll(step)
        s.offset = s.offset+step
        s:List()
    end
    wheel(f,scroll)
    for i=1,8 do
        local b = ui.button(f,9,47+(i-1)*53,284,51,"",function(button)
            if not s.picking then return s:Select(button.row) end
            if button.row.data ~= s.record then s:Compare(button.row) end
        end)
        if i%2 == 0 then ui.rect(b,0,0,284,51,{1,1,1,.03}) end
        b.active = ui.rect(b,0,0,284,51,{.14,.24,.23},"BORDER")
        b.edge = ui.rect(b,0,0,2,51,mint,"ARTWORK")
        b.candidate = ui.rect(b,0,0,284,51,{.60,.50,1,.32},"BORDER")
        b.badge = ui.rect(b,10,6,19,19,mint,"ARTWORK")
        b.letter = label(b,10,6,19,19,13,"A",ui.surface,"CENTER",true)
        b.hovered = false
        b:SetScript("OnEnter",function(button)
            button.hovered = true
            if button.picking then markSession(button) end
        end)
        b:SetScript("OnLeave",leaveSession)
        b:SetScript("OnHide",leaveSession)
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
    s.compare = action(a,0,0,104,"Compare",function()
        if #s.rows>1 then s:Select(s.row,s.today,true) end
    end,"primary")
    s.message = label(a,115,0,151,31,12,"",muted)
    s.share = action(a,271,0,108,"Share",function() share(s) end)
    s.pick = ui.place(CreateFrame("Frame",nil,f),f,15,468,494,34)
    label(s.pick,0,0,374,30,14,"Choose session B from the list on the left.",mint)
    s.cancelPick = action(s.pick,389,0,105,"Cancel",function() s:Select(s.row,s.today) end)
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
    s.recorded = tab(f,294,11,101,28,"Recorded",function() s:Select(s.row,false,s.picking) end)
    s.estimate = tab(f,395,11,113,28,"Today’s prices",function() s:Select(s.row,true,s.picking) end)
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
    s.detailScroll,s.detailThumb = kit.scrollbar(f,514,171,257)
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

local Comparison = {}
Comparison.__index = Comparison
local visibleRuns = 3

local function number(n,hourly)
    return string.format(hourly and "%.1f" or "%.0f",n)
end

local function difference(n,kind,hourly)
    if not n then return "—",muted end
    local precision = (kind=="count" and hourly) and 10 or 1
    if math.abs(n)*precision < .5 then return "Even",muted end
    local lower = kind=="time" or kind=="cost"
    local color = (n<0)==lower and mint or loss
    if kind=="time" then
        return clock(math.abs(n)+.5)..(n<0 and " faster" or " slower"),color
    end
    local value = kind=="count" and number(n,hourly) or money(n)
    return (n>0 and "+" or "")..value,color
end

local function drawMetric(b,m,first,hourly,net)
    local item = m and m.item
    b.item,b.waiting = nil,nil
    if not item then ui.closeItem(b) end
    b:SetShown(m ~= nil)
    if not m then return end
    b.divider:SetShown(m==net)
    b.icon:SetShown(item ~= nil)
    if item then
        ui.itemDetails(item)
        b.icon:SetTexture(item.icon)
        b.item,b.waiting,b.link = item.id,item.waiting,item.link or "item:"..item.id
        if GameTooltip:IsOwned(b) then ui.showItem(b) end
    end
    b.name:SetTextColor(unpack(item and item.color or white))
    ui.fit(b.name,14,item and item.title..(m.partial and " *" or "") or m.name)
    local peak = math.max(math.abs(m[1] or 0),math.abs(m[2] or 0))
    local negative = (m[1] or 0)<0 or (m[2] or 0)<0
    local origin,width = negative and 418 or 300,negative and 118 or 236
    b.zero:SetShown(negative)
    for i,side in ipairs(b.sides) do
        local n = m[i==1 and first or 3-first]
        side.track:SetShown(n~=nil)
        side.bar:SetShown(n~=nil and n~=0)
        if n and n~=0 then
            local w = math.max(1,width*math.abs(n)/peak)
            ui.place(side.bar,b,n<0 and origin-w or origin,8+(i-1)*19,w,10)
        end
        local value = "—"
        if n and not (item and n==0) then
            if m.kind=="time" then value = clock(n)
            elseif item or m.kind=="count" then value = number(n,hourly)
            else value = money(n) end
        end
        side.text:SetTextColor(unpack(value=="—" and muted or side.color))
        ui.fit(side.text,13,value)
    end
    local gap,color = difference(m.gap and (first==1 and m.gap or -m.gap),m.kind,hourly)
    b.gap:SetTextColor(unpack(color))
    ui.fit(b.gap,14,gap)
end

function Comparison:DrawRows()
    local rows = self.metrics[self.page]
    local runs = self.page=="Runs"
    local n,limit = #rows,runs and visibleRuns or #self.lines
    self.offset = clamp(self.offset,n,limit)
    self.scroll(self.offset,runs and 0 or n,limit)
    self.runScroll(self.offset,runs and n or 0,limit)
    self.range:SetText(n>limit and (self.offset+1).."–"..(self.offset+limit).." / "..n or "")
    self.empty:SetShown(n==0)
    for i,b in ipairs(self.lines) do
        drawMetric(b,i<=limit and rows[self.offset+i] or nil,self.first,self.hourly,
            self.page=="Breakdown" and self.metrics.Overview[1])
    end
end

local function describe(side)
    local r = side.row.data
    local splits = #r.runs
    return clock(r.seconds)..(splits>0 and "   ·   "..splits..(splits==1 and " run" or " runs") or "")
end

function Comparison:Draw()
    local page,pair,first = self.page,self.pair,self.first
    local runs = page=="Runs"
    local suffix = self.hourly and " / h" or ""
    local net = self.metrics.Overview[1]
    self.runSummary:SetShown(runs)
    for i,box in ipairs(self.headers) do
        local index = i==1 and first or 3-first
        local side = pair[index]
        local key = i==1 and "A" or "B"
        local title = key.."  ·  "..side.row.farm
        ui.fit(box.name,15,title)
        box.legend:SetText(title)
        if pair[1].row.farm==pair[2].row.farm or box.legend:IsTruncated() then
            box.legend:SetText(key.."  ·  #"..side.row.data.id)
        end
        if runs then
            box.runName:SetText(box.legend:GetText())
            for field,text in pairs(box.times) do
                ui.fit(text,14,side.timing and clock(side.timing[field]+.5) or "—")
            end
        end
        ui.fit(box.identity,12,stamp(side.row.data).."   ·   #"..side.row.data.id)
        ui.fit(box.net,22,money(net[index])..suffix)
        ui.fit(box.duration,13,describe(side))
    end
    local gap,color = difference(first==1 and net.gap or -net.gap,"gold")
    self.gap:SetTextColor(unpack(color))
    ui.fit(self.gap,17,gap)
    self.netLabel:SetText(self.hourly and "NET PROFIT / H   ·   A − B" or "TOTAL NET PROFIT   ·   A − B")
    self.recorded:Select(not self.today)
    self.estimate:Select(self.today)
    for name,b in pairs(self.tabs) do b:Select(name==page) end
    self.tabs.Runs:SetShown(#pair.runs>0)
    ui.place(self.tabs.Breakdown,self.frame,#pair.runs>0 and 315 or 210,160,105,33)
    self.total:SetShown(not runs)
    self.rate:SetShown(not runs)
    self.total:Select(not self.hourly)
    self.rate:Select(self.hourly)
    self.rate:SetEnabled(pair.canRate)
    self.rate:SetAlpha(pair.canRate and 1 or .45)
    self.heading:SetText(runs and "Run time" or (page=="Loot" and "Items" or page)..suffix)
    self.column:SetText(runs and "Time gap" or (page=="Loot" and "Gold gap" or "A − B")..suffix)
    self:DrawRows()
    local pace = pair.pace and difference(first==1 and pair.pace or -pair.pace,"time")
    local timing = pace and ("A vs B    "..pace.."    ·    "..pair.matched.." matched "..
        (pair.matched==1 and "run" or "runs")) or "No matching timed runs"
    local top = self.metrics.Loot[1]
    local driver,driverColor = "No difference in item value",muted
    if top and math.abs(top.gap)>=.5 then
        local delta
        delta,driverColor = difference(first==1 and top.gap or -top.gap,"gold")
        driver = "Largest loot gap    "..top.item.name.."    "..delta..suffix
    end
    self.summary:SetShown(page=="Overview")
    self.driver:SetTextColor(unpack(driverColor))
    ui.fit(self.driver,14,driver)
    ui.fit(self.pace,13,#pair.runs>0 and timing or "Session time includes all active farming time.")
    local note = runs and timing or page=="Loot" and "Bars show quantities. Gold gaps use each session’s item values."
        or page=="Breakdown" and "Expenses use each session’s settings at stop."
        or "Net profit includes recorded deductions. Rates include time between runs."
    if page=="Loot" and pair.partial then note = "* Missing quotes keep recorded values. Unpriced drops count as zero." end
    if not pair.canRate and not runs then note = "Hourly rates need two timed sessions." end
    local price = pair.partial and (self.today and "Partial estimate" or "Unpriced loot")
        or self.today and "Estimate" or "Recorded"
    ui.fit(self.note,12,price.."    ·    "..note)
end

function Comparison:Price(today)
    local pair = self.pair
    self.today = today
    self.pair = addon.CompareSessions(pair[1].row,pair[2].row,today and self.host:PriceProvider())
    self.metrics = addon.ComparisonMetrics(self.pair,self.hourly)
    self.offset = 0
    self:Draw()
end

function Comparison:Close()
    for _,b in ipairs(self.lines) do ui.closeItem(b) end
    self.frame:Hide()
    self.pair,self.metrics = nil,nil
end

local function makeComparison(s)
    local c = setmetatable({host=s,lines={},headers={},tabs={}},Comparison)
    local f = ui.place(CreateFrame("Frame",nil,s.frame),s.frame,0,0,838,513)
    c.frame = f
    local function back(picking)
        local row = c.pair[c.first].row
        for i,v in ipairs(s.rows) do if v==row then s.offset=i-1 break end end
        s:Select(row,c.today,picking)
    end
    c.back = action(f,0,0,103,"< Sessions",function() back(false) end)
    label(f,121,0,195,30,18,"Head-to-head",white,nil,true)
    c.change = action(f,464,0,134,"Change B",function() back(true) end)
    c.recorded = tab(f,620,0,101,30,"Recorded",function() c:Price(false) end)
    c.estimate = tab(f,721,0,117,30,"Today’s prices",function() c:Price(true) end)
    c.estimate.tip,c.estimate.note = "Estimate both sessions using their original sources","Missing quotes keep their recorded value."
    kit.tooltip(c.estimate)
    local banner = kit.card(f,0,40,838,110)
    for i,color in ipairs({mint,iris}) do
        local x = i==1 and 9 or 533
        c.headers[i] = {
            name=label(banner,x,5,296,22,15,"",color,"CENTER",true),
            identity=label(banner,x,27,296,20,12,"",muted,"CENTER"),
            net=label(banner,x,48,296,31,22,"",white,"CENTER",true),
            duration=label(banner,x,80,296,22,13,"",muted,"CENTER"),
        }
        local key = 284+(i-1)*193
        ui.rect(f,key,208,19,5,color)
        c.headers[i].legend = label(f,key+26,196,158,28,13,"",color)
    end
    c.netLabel = label(banner,307,10,224,20,12,"",muted,"CENTER")
    c.gap = label(banner,307,30,224,28,17,"",mint,"CENTER",true)
    c.swap = action(banner,363,66,112,"Swap A / B",function()
        c.first = 3-c.first
        c:Draw()
    end)
    for i,page in ipairs({"Overview","Loot","Runs","Breakdown"}) do
        c.tabs[page] = tab(f,(i-1)*105,160,105,33,page,function()
            c.page,c.offset = page,0
            c:Draw()
        end)
    end
    local function mode(hourly)
        c.hourly = hourly and c.pair.canRate
        c.metrics = addon.ComparisonMetrics(c.pair,c.hourly)
        c.offset = 0
        c:Draw()
    end
    c.total = tab(f,628,160,105,33,"Total",function() mode(false) end)
    c.rate = tab(f,733,160,105,33,"Per hour",function() mode(true) end)
    c.heading = label(f,12,196,265,28,13,"",muted)
    c.column = label(f,680,196,140,28,13,"",muted,"RIGHT")
    c.scroll,c.thumb = kit.scrollbar(f,834,224,233)
    c.runScroll,c.runThumb = kit.scrollbar(f,834,224,visibleRuns*47-2)
    local function scroll(step)
        c.offset = c.offset+step
        c:DrawRows()
    end
    wheel(f,scroll)
    for i=1,5 do
        local b = ui.button(f,0,224+(i-1)*47,830,45,"")
        ui.rect(b,0,0,830,45,i%2==1 and ui.surface or ui.bar)
        b.hoverFill:SetColorTexture(mint[1],mint[2],mint[3],.09)
        b.divider = ui.rect(b,0,0,830,1,ui.line,"BORDER")
        b.name = label(b,44,0,246,45,14,"",white,nil,true)
        b.icon = ui.place(b:CreateTexture(nil,"ARTWORK"),b,9,9,27,27)
        b.gap = label(b,676,0,144,45,14,"",white,"RIGHT")
        b.zero = ui.rect(b,418,5,1,35,muted,"OVERLAY")
        b.sides = {}
        for j,color in ipairs({mint,iris}) do
            local y = 8+(j-1)*19
            b.sides[j] = {
                color=color,
                track=ui.rect(b,300,y,236,10,ui.line,"BORDER"),
                bar=ui.rect(b,300,y,236,10,color,"ARTWORK"),
                text=label(b,542,y-5,122,20,13,"",color,"RIGHT"),
            }
        end
        b.categoryItem = true
        ui.itemHover(b)
        wheel(b,scroll)
        c.lines[i] = b
    end
    c.empty = label(f,10,280,818,40,15,"Neither session has loot to compare.",muted,"CENTER")
    c.summary = kit.card(f,0,376,838,81)
    c.driver = label(c.summary,15,9,804,30,14,"",mint)
    c.pace = label(c.summary,15,40,804,30,13,"",white)
    c.runSummary = kit.card(f,0,376,838,81)
    label(c.runSummary,15,0,195,27,14,"Run summary",mint,nil,true)
    for j,title in ipairs({"Average","Fastest","Slowest"}) do
        label(c.runSummary,220+(j-1)*204,0,180,27,13,title,muted,"CENTER")
    end
    ui.rect(c.runSummary,15,27,808,1,ui.line)
    for i,color in ipairs({mint,iris}) do
        local y = 28+(i-1)*25
        c.headers[i].runName = label(c.runSummary,15,y,195,25,13,"",color)
        local times = {}
        c.headers[i].times = times
        for j,field in ipairs({"average","fastest","slowest"}) do
            times[field] = label(c.runSummary,220+(j-1)*204,y,180,25,14,"",color,"CENTER")
        end
    end
    c.note = label(f,12,469,694,31,12,"",muted)
    c.range = label(f,709,469,111,31,12,"",muted,"RIGHT")
    return c
end

function Sessions:Compare(row)
    if not self.comparison then self.comparison = makeComparison(self) end
    local c = self.comparison
    self.picking = false
    self.listFrame:Hide()
    self.inspector:Hide()
    c.first,c.page,c.offset = 1,"Overview",0
    c.pair = addon.CompareSessions(self.row,row,self.today and self:PriceProvider())
    c.today,c.hourly = self.today,c.pair.canRate
    c.metrics = addon.ComparisonMetrics(c.pair,c.hourly)
    c.frame:Show()
    c:Draw()
end

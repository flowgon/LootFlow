local _,addon = ...
local ui = addon.Graphite
local kit = ui.dashboard
local label,card,tab,money,wheel = kit.label,kit.card,kit.tab,kit.money,kit.wheel
local muted,mint,white,loss = ui.muted,ui.mint,{.96,.97,.99},{1,.54,.48}
local Loot = {}
Loot.__index = Loot

local function number(n)
    return (tostring(n):reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,",""))
end

local function bind(b,item)
    if not item.title then ui.itemDetails(item) end
    b.item,b.link,b.count = item.id,item.link or "item:"..item.id,item.quantity
    b.amount = money(item.total,item.personal,item.pending or item.partial)
    b.icon:SetTexture(item.icon)
    b.name:SetTextColor(unpack(item.color))
    if GameTooltip:IsOwned(b) then ui.showItem(b) end
end

function Loot:Inspect(item)
    self.selected = item
    local h = self.detail
    h:SetShown(item ~= nil)
    if not item then ui.closeItem(h.header) return end
    bind(h.header,item)
    ui.fit(h.header.name,17,item.title)
    ui.fit(h.source,12,item.source)
    ui.fit(h.quantity,14,number(item.quantity))
    ui.fit(h.unit,14,money(item.unit,nil,item.pending or item.partial))
    ui.fit(h.total,16,h.header.amount)
    h.totalLabel:SetText(item.personal and "Personal value" or "Total value")
    local note,color = "Excluded from earnings",muted
    h.changeLabel:SetText(item.personal and "Personal value" or "Today vs recorded")
    if item.pending then note = "Unpriced at stop"
    elseif not item.personal then
        local delta,partial = addon.LootImpact(item,self.provider,self.today)
        if delta == 0 then
            if partial then note = "Missing quote"
            elseif item.sources[addon.PriceLabels.vendor] == item.quantity then note = "Vendor price"
            else note = "Unchanged" end
        else
            note = (delta>0 and "+" or "")..money(delta)..(partial and "  (partial)" or "")
        end
        color = delta<0 and loss or delta>0 and mint or muted
    end
    h.change:SetTextColor(unpack(color))
    ui.fit(h.change,13,note)
    for i,b in ipairs(h.recent) do
        local recent = item.recent[i]
        b:SetShown(recent ~= nil)
        if recent then
            local r = recent.row.data
            b.row = recent.row
            ui.fit(b.name,13,b.row.farm)
            ui.fit(b.sub,12,date("%b %d  %H:%M",r.ended).."   ·   "..r.character)
            ui.fit(b.count,13,"×"..number(recent.quantity).."   ›")
        end
    end
end

function Loot:Draw()
    local n = #self.list
    local offset = math.max(0,math.min(self.offset,n-#self.rows))
    self.offset = offset
    for i,b in ipairs(self.rows) do
        local item = self.list[offset+i]
        b.entry = item
        b:SetShown(item ~= nil)
        if item then
            bind(b,item)
            b.active:SetShown(item == self.selected)
            b.edge:SetShown(item == self.selected)
            ui.fit(b.name,14,item.title)
            ui.fit(b.sub,12,item.source)
            ui.fit(b.qty,13,"×"..number(item.quantity))
            ui.fit(b.value,14,b.amount)
            ui.fit(b.unit,12,money(item.unit))
        else
            ui.closeItem(b)
        end
    end
    self.thumb:SetShown(n>#self.rows)
    if n>#self.rows then
        local size = math.max(15,322*#self.rows/n)
        ui.place(self.thumb,self.table,487,36+(322-size)*offset/(n-#self.rows),3,size)
    end
    self.count:SetText(n>0 and (offset+1).."–"..math.min(n,offset+#self.rows).." / "..number(n) or "")
end

function Loot:Filter()
    self.list = addon.FilterLoot(self.report.items,self.search:GetText(),self.order,self.ascending)
    for key,b in pairs(self.headers) do
        b.caption:SetTextColor(unpack(key==self.order and mint or muted))
        ui.place(b.caption,b,0,0,b:GetWidth()-(key==self.order and 17 or 0),30)
        b.arrow:SetShown(key==self.order)
        b.arrow:SetRotation(self.ascending and math.pi or 0)
    end
    self.offset = 0
    local empty = #self.list == 0
    self.empty:SetShown(empty)
    self.table:SetShown(not empty)
    self.placeholder:SetShown(self.search:GetText()=="")
    self.clear:SetShown(self.search:GetText()~="")
    self:Inspect(self.list[1])
    self:Draw()
end

function Loot:Refresh()
    local d = self.dashboard
    if self.db ~= d.db then
        self.db,self.selected,self.report = d.db,nil,nil
        self.category,self.today,self.order,self.ascending = "All",false,"total",false
        self.search:SetText("")
    end
    self.provider = d.controller
    local key = self.selected and self.selected.key
    self.report = addon.LootReport(d.view.current.rows,self.category,self.today and self.provider)
    local r = self.report
    local values = {number(r.quantity),money(r.Market),money(r.Vendor),money(r.Personal,true)}
    for i,text in ipairs(values) do ui.fit(self.stats[i],20,text) end
    for name,b in pairs(self.tabs) do b:Select(name==self.category) end
    self.recorded:Select(not self.today)
    self.estimate:Select(self.today)
    self.info:SetText(r.partial and "? Missing quotes keep recorded prices" or
        self.today and "Today's estimates   ·   Original sources" or "Recorded values   ·   All item types")
    self:Filter()
    if key then
        for i,item in ipairs(self.list) do
            if item.key == key then
                self.offset = math.max(0,i-#self.rows)
                self:Inspect(item)
                self:Draw()
                break
            end
        end
    end
end

function Loot:ItemReady(id)
    local changed = false
    for _,b in ipairs(self.rows) do
        local item = b.entry
        if item and item.id == id and item.waiting then ui.itemDetails(item) changed = true end
    end
    local selected = self.selected
    if selected and selected.id == id and (selected.waiting or changed) then
        if selected.waiting then ui.itemDetails(selected) end
        self:Inspect(selected)
        changed = true
    end
    if changed then self:Draw() end
end

local function makeTable(s)
    local f = card(s.frame,0,116,494,397)
    s.table = f
    label(f,53,3,155,30,12,"Item",muted,nil,true)
    for _,col in ipairs({{"Quantity","quantity",213,77},{"Unit","unit",297,81},{"Value","total",382,94}}) do
        local key = col[2]
        local b = ui.button(f,col[3],3,col[4],30,col[1],function()
            s.ascending,s.order = s.order==key and not s.ascending,key
            s:Filter()
        end)
        b.caption:SetJustifyH("RIGHT")
        b.arrow = ui.icon(b,"down",col[4]-14,8,14,mint)
        s.headers[key] = b
    end
    local function scroll(step)
        s.offset = s.offset+step
        s:Draw()
    end
    wheel(f,scroll)
    for i=1,7 do
        local b = ui.button(f,7,36+(i-1)*46,477,44,"",function(owner)
            s.search:ClearFocus()
            s:Inspect(owner.entry)
            s:Draw()
        end)
        if i%2==0 then ui.rect(b,0,0,477,44,{1,1,1,.035}) end
        b.active = ui.rect(b,0,0,477,44,{.14,.24,.23},"BORDER")
        b.edge = ui.rect(b,0,0,2,44,mint,"ARTWORK")
        b.icon = ui.place(b:CreateTexture(nil,"ARTWORK"),b,8,7,30,30)
        b.name = label(b,46,2,166,22,14,"",white,nil,true)
        b.sub = label(b,46,23,166,19,12,"",muted)
        b.qty = label(b,214,0,69,44,13,"",muted,"RIGHT")
        b.unit = label(b,288,0,83,44,12,"",muted,"RIGHT")
        b.value = label(b,377,0,92,44,14,"",white,"RIGHT",true)
        b.history = true
        ui.itemHover(b)
        wheel(b,scroll)
        s.rows[i] = b
    end
    s.thumb = ui.rect(f,487,36,3,322,mint,"ARTWORK")
    s.info = label(f,14,362,335,29,12,"",muted)
    s.count = label(f,350,362,126,29,12,"",muted,"RIGHT")
end

local function makeInspector(s)
    local f = card(s.frame,506,116,332,397)
    s.detail = f
    local h = ui.place(CreateFrame("Button",nil,f),f,10,7,312,51)
    f.header = h
    h.history = true
    ui.itemHover(h)
    h.icon = ui.place(h:CreateTexture(nil,"ARTWORK"),h,4,5,40,40)
    h.name = label(h,55,1,253,26,17,"",white,nil,true)
    h.amount = ""
    f.source = label(h,55,26,253,21,12,"",muted)
    ui.rect(f,13,62,306,1,ui.line)
    label(f,15,68,129,24,13,"Quantity",muted)
    label(f,15,94,129,24,13,"Avg. unit value",muted)
    f.totalLabel = label(f,15,120,129,24,14,"Total value",white,nil,true)
    f.quantity = label(f,146,68,171,24,14,"",white,"RIGHT")
    f.unit = label(f,146,94,171,24,14,"",white,"RIGHT")
    f.total = label(f,146,120,171,24,16,"",white,"RIGHT",true)
    ui.rect(f,13,150,306,31,ui.surface)
    f.changeLabel = label(f,20,151,131,29,12,"Today vs recorded",muted)
    f.change = label(f,152,151,159,29,13,"",mint,"RIGHT")
    label(f,15,186,299,23,12,"LAST COLLECTED",mint,nil,true)
    f.recent = {}
    for i=1,3 do
        local b = ui.button(f,10,210+(i-1)*43,312,42,"",function(owner)
            local d = s.dashboard
            d.selected = owner.row
            d:Page("sessions")
        end)
        b.name = label(b,5,0,222,21,13,"",white,nil,true)
        b.sub = label(b,5,20,222,20,12,"",muted)
        b.count = label(b,232,0,74,42,13,"",muted,"RIGHT")
        f.recent[i] = b
    end
    f.edit = ui.action(ui.button(f,14,350,304,33,"Edit pricing",function()
        if not s.selected then return end
        s.search:ClearFocus()
        local c = s.dashboard.controller
        c:Action("item",s.selected.id)
        local editor = c.editor.frame
        editor:ClearAllPoints()
        editor:SetPoint("CENTER",s.dashboard.frame,"CENTER",0,0)
        editor:SetFrameStrata("FULLSCREEN_DIALOG")
    end),"primary")
end

function addon.NewLoot(d)
    local s = setmetatable({dashboard=d,category="All",order="total",ascending=false,today=false,
        stats={},headers={},tabs={},rows={}},Loot)
    local f = ui.place(CreateFrame("Frame",nil,d.frame),d.frame,158,105,838,513)
    f:Hide()
    s.frame = f
    for i,title in ipairs({"ITEMS LOOTED","MARKET VALUE","VENDOR VALUE","PERSONAL VALUE"}) do
        local tile = card(f,(i-1)*212,0,202,65)
        label(tile,13,5,176,21,12,title,i==1 and mint or muted,nil,true)
        s.stats[i] = label(tile,13,25,176,33,20,"",white,nil,true)
    end
    for i,category in ipairs({"All","Market","Vendor","Personal"}) do
        s.tabs[category] = tab(f,(i-1)*79,76,79,30,category,function()
            s.category = category
            s:Refresh()
        end)
    end
    local box = card(f,328,76,260,30)
    s.searchBorder = ui.rect(box,0,0,260,30,ui.line,"BORDER")
    ui.rect(box,1,1,258,28,ui.surface,"ARTWORK")
    s.lens = ui.icon(box,"search",8,7,16,muted)
    local search = ui.place(CreateFrame("EditBox",nil,box),box,31,0,196,30)
    s.search = search
    search:SetAutoFocus(false)
    search:SetFont(STANDARD_TEXT_FONT,14,"")
    s.placeholder = label(box,31,0,196,30,13,"Search items or ID",muted)
    local function focus(active)
        s.searchBorder:SetColorTexture(unpack(active and mint or ui.line))
        s.lens:SetVertexColor(unpack(active and mint or muted))
    end
    search:SetScript("OnEditFocusGained",function() focus(true) end)
    search:SetScript("OnEditFocusLost",function() focus(false) end)
    search:SetScript("OnTextChanged",function() if s.report then s:Filter() end end)
    search:SetScript("OnEscapePressed",function() search:ClearFocus() end)
    search:SetScript("OnEnterPressed",function() search:ClearFocus() end)
    search:SetScript("OnHide",function() search:ClearFocus() focus(false) end)
    s.clear = ui.button(box,229,0,30,30,"",function() search:SetText("") search:ClearFocus() end)
    ui.icon(s.clear,"close",8,8,14,muted)
    s.recorded = tab(f,600,76,111,30,"Recorded",function() s.today=false s:Refresh() end)
    s.estimate = tab(f,711,76,127,30,"Today’s prices",function() s.today=true s:Refresh() end)
    makeTable(s)
    makeInspector(s)
    s.empty = card(f,0,116,838,397)
    label(s.empty,60,130,718,40,16,"No matching loot. Try another period or clear filters.",muted,"CENTER")
    s.reset = ui.action(ui.button(s.empty,329,185,180,32,"Clear item filters",function()
        s.category = "All"
        search:SetText("")
        search:ClearFocus()
        s:Refresh()
    end))
    return s
end

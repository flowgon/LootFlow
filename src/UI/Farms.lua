local _,addon = ...
local ui = addon.Graphite
local kit = ui.dashboard
local label,tab,card,money,wheel = kit.label,kit.tab,kit.card,kit.money,kit.wheel
local mint,muted,white,loss = ui.mint,ui.muted,{.96,.97,.99},{1,.54,.48}
local Farms = {}
Farms.__index = Farms

local function action(f,x,y,w,text,fn,style)
    return ui.action(ui.button(f,x,y,w,30,text,fn),style)
end

local function clamp(i,n,limit)
    return math.max(0,math.min(i,n-limit))
end

local function signed(n)
    return (n>0 and "+" or "")..money(n)
end

local function impact(field,g)
    local parts = {}
    for _,item in ipairs(g.changes) do
        if item.delta ~= 0 or item.partial then
            parts[#parts+1] = item.name.."  "..signed(item.delta)..(item.partial and " *" or "")
            if #parts == 2 then break end
        end
    end
    ui.fit(field,13,#parts == 0 and "No change in item prices" or table.concat(parts,"     ·     "))
end

function Farms:Rank()
    local n = #self.list
    self.offset = clamp(self.offset,n,#self.rows)
    for i,b in ipairs(self.rows) do
        local index = i+self.offset
        local g = self.list[index]
        b:SetShown(g ~= nil)
        if g then
            b.index = index
            b.active:SetShown(index == self.first)
            b.rank:SetText(index)
            ui.fit(b.name,15,g.name)
            b.sub:SetText(g.kind.."   ·   "..g.count..(g.count == 1 and " session" or " sessions"))
            ui.fit(b.duration,13,addon.PanelClock(g.seconds))
            ui.fit(b.rate,15,money(g.rate))
            ui.fit(b.today,15,money(g.today)..(g.partial and " *" or ""))
            b.delta:SetTextColor(unpack(g.delta < 0 and loss or g.delta > 0 and mint or muted))
            ui.fit(b.delta,14,g.rate and g.profit > 0 and string.format("%+.1f%%",100*g.delta/g.profit) or "—")
        end
    end
    self.count:SetText(n == 0 and "" or (self.offset+1).."–"..math.min(n,self.offset+#self.rows).." / "..n)
    local g = self.list[self.first]
    self.detail:SetShown(g ~= nil)
    self.empty:SetShown(g == nil)
    if g then
        ui.fit(self.detail.name,16,g.name)
        ui.fit(self.detail.change,14,"Net change   "..signed(g.delta))
        impact(self.detail.items,g)
    end
end

local function makeRank(s)
    local f = card(s.frame,0,45,838,330)
    s.rank = f
    for _,h in ipairs({{"Farm",42,280},{"Time",329,103},{"Recorded / h",448,125},
        {"Today / h",588,125},{"Change",728,93}}) do
        label(f,h[2],4,h[3],28,12,h[1],muted,h[1]=="Farm" and "LEFT" or "RIGHT",true)
    end
    s.empty = label(f,15,125,808,60,15,"No farms in this selection. Try another period or clear filters.",muted,"CENTER")
    local function scroll(step)
        s.offset = s.offset+step
        s:Rank()
    end
    wheel(f,scroll)
    for i=1,6 do
        local b = ui.button(f,8,36+(i-1)*48,822,46,"",function(owner)
            if s.second == owner.index then s.second = s.first end
            s.first = owner.index
            s:Rank()
        end)
        if i%2 == 0 then ui.rect(b,0,0,822,46,{1,1,1,.035}) end
        b.active = ui.rect(b,0,0,822,46,{.14,.24,.23},"BORDER")
        b.rank = label(b,3,0,29,46,13,"",mint,"CENTER")
        b.name = label(b,34,2,278,23,15,"",white,nil,true)
        b.sub = label(b,34,24,278,19,12,"",muted)
        b.duration = label(b,321,0,103,46,13,"",muted,"RIGHT")
        b.rate = label(b,440,0,125,46,15,"",white,"RIGHT",true)
        b.today = label(b,580,0,125,46,15,"",mint,"RIGHT",true)
        b.delta = label(b,720,0,93,46,14,"",white,"RIGHT")
        wheel(b,scroll)
        s.rows[i] = b
    end
    local h = card(s.frame,0,386,838,87)
    s.detail = h
    h.name = label(h,17,7,410,30,16,"",white,nil,true)
    h.change = label(h,432,7,245,30,14,"",mint,"RIGHT")
    h.items = label(h,17,41,802,30,13,"",muted)
    h.compare = action(h,698,9,123,"Compare  ›",function() s:Show("Compare") end,"primary")
end

function Farms:Compare()
    local ok = #self.list >= 2
    self.compareEmpty:SetShown(not ok)
    for i,f in ipairs(self.pair) do
        f:SetShown(ok)
        if ok then
            local g = self.list[i == 1 and self.first or self.second]
            ui.fit(f.name,17,g.name)
            ui.fit(f.meta,13,g.kind.."   ·   "..g.count..(g.count == 1 and " session" or " sessions")..
                "   ·   "..addon.PanelClock(g.seconds))
            ui.fit(f.rate,25,money(g.rate))
            local values = {money(g.today)..(g.partial and " *" or ""),money(g.profit),
                money(g.profit+g.delta),money(-g.costs),g.runs>0 and money(g.profit/g.runs) or "—"}
            for j,text in ipairs(values) do
                f.values[j]:SetShown(j ~= 5 or g.runs>0)
                f.titles[j]:SetShown(j ~= 5 or g.runs>0)
                ui.fit(f.values[j],15,text)
            end
            impact(f.items,g)
        end
    end
end

local function makeCompare(s)
    s.compareEmpty = label(s.frame,0,185,838,54,15,"Include at least two farms to compare. Try clearing filters.",muted,"CENTER")
    for i,key in ipairs({"first","second"}) do
        local f = card(s.frame,(i-1)*425,45,413,428)
        s.pair[i] = f
        local function step(direction)
            local other = key=="first" and s.second or s.first
            s[key] = (s[key]-1+direction)%#s.list+1
            if s[key] == other then
                if key == "first" then s.second = (other-1-direction)%#s.list+1
                else s.first = (other-1-direction)%#s.list+1 end
            end
            s:Compare()
        end
        f.prev = action(f,13,12,32,"<",function() step(-1) end)
        f.next = action(f,368,12,32,">",function() step(1) end)
        f.name = label(f,49,10,315,34,17,"",white,"CENTER",true)
        f.meta = label(f,14,48,385,24,13,"",muted,"CENTER")
        ui.rect(f,15,81,383,73,ui.surface)
        label(f,21,86,371,22,12,"RECORDED GOLD / H",mint,"CENTER",true)
        f.rate = label(f,21,107,371,39,25,"",white,"CENTER",true)
        f.values,f.titles = {},{}
        for j,title in ipairs({"Today’s GOLD / H","Recorded net","Estimated net","Expenses","Recorded net / run"}) do
            local y = 164+(j-1)*37
            f.titles[j] = label(f,19,y,175,33,14,title,muted)
            f.values[j] = label(f,196,y,197,33,15,"",j==1 and mint or white,"RIGHT",true)
        end
        ui.rect(f,15,355,383,1,ui.line)
        label(f,18,362,370,23,12,"LARGEST PRICE CHANGES",mint)
        f.items = label(f,18,386,377,29,13,"",muted)
    end
end

function Farms:Edit(id)
    local m,db = self.manage,self.d.db
    m.input:ClearFocus()
    m.editing = id
    m.editor:SetShown(id ~= nil)
    m.hint:SetText("Changing the default leaves current and completed sessions alone.")
    if id then
        m.input:SetText(id == 0 and "" or db.profiles[id].name)
        m.save.caption:SetText(id == 0 and "Create farm" or "Save name")
        if m.input.SetFocus then m.input:SetFocus() end
    end
end

function Farms:Manage()
    local m,db = self.manage,self.d.db
    local places,counts,seen = {},{},{}
    local function include(place)
        if place and not seen[place] then places[#places+1],seen[place] = place,true end
    end
    local current = self.d.controller.options.zone or "LootFlow"
    include(current)
    for _,r in ipairs(db.sessions) do
        include(r.farm)
        local k = r.profile or r.farm
        counts[k] = (counts[k] or 0)+1
    end
    for _,p in ipairs(db.profiles or {}) do include(p.place) end
    table.sort(places)
    if not seen[m.place] then
        m.place = current
        for i,name in ipairs(places) do if name == current then m.offset = i-1 end end
    end
    m.offset = clamp(m.offset,#places,#m.locations)
    m.page:SetText((m.offset+1).."–"..math.min(#places,m.offset+#m.locations).." / "..#places)
    for i,b in ipairs(m.locations) do
        b.place = places[i+m.offset]
        b:SetShown(b.place ~= nil)
        if b.place then
            ui.fit(b.caption,14,b.place)
            b:Select(b.place == m.place)
        end
    end
    ui.fit(m.title,18,m.place)
    local ids,default = addon.FarmChoices(db,m.place)
    m.start = clamp(m.start,#ids,#m.rows)
    m.info:SetText("All characters   ·   Profiles "..(m.start+1).."–"..math.min(#ids,m.start+#m.rows).." / "..#ids..
        "   ·   Independent of filters")
    for i,b in ipairs(m.rows) do
        local id = ids[i+m.start]
        b.id = id
        b:SetShown(id ~= nil)
        if id then
            local custom = id ~= 0
            local n = counts[custom and id or m.place] or 0
            ui.fit(b.name,15,custom and db.profiles[id].name or m.place)
            b.meta:SetText((custom and "Custom" or "Automatic").."    ·    "..n..(n==1 and " session" or " sessions"))
            b.rename:SetShown(custom)
            b.use:SetShown(id ~= default)
            b.default:SetShown(id == default)
        end
    end
    ui.fit(m.next,16,addon.FarmName(db,m.place,default))
end

local function makeManage(s)
    local root = ui.place(CreateFrame("Frame",nil,s.frame),s.frame,0,45,838,468)
    local nav = card(root,0,0,252,468)
    local m = card(root,264,0,574,468)
    m.root,m.offset,m.start,m.locations,m.rows = root,0,0,{},{}
    s.manage = m
    label(nav,16,8,110,34,16,"Locations",white,nil,true)
    m.page = label(nav,124,8,112,34,12,"",muted,"RIGHT")
    local function scroll(step)
        m.offset = m.offset+step
        s:Manage()
    end
    wheel(nav,scroll)
    for i=1,10 do
        local b = tab(nav,10,47+(i-1)*41,232,38,"",function(owner)
            m.place,m.start = owner.place,0
            s:Edit()
            s:Manage()
        end)
        wheel(b,scroll)
        m.locations[i] = b
    end
    m.title = label(m,16,10,391,31,18,"",white,nil,true)
    m.new = action(m,437,11,122,"+ New farm",function() s:Edit(0) end,"primary")
    m.info = label(m,16,43,536,22,12,"",muted)
    local function more(step)
        m.start = m.start+step
        s:Manage()
    end
    wheel(m,more)
    for i=1,4 do
        local b = card(m,14,73+(i-1)*53,546,50)
        ui.rect(b,0,0,546,50,ui.surface,"BORDER")
        b.name = label(b,11,3,287,24,15,"",white,nil,true)
        b.meta = label(b,11,26,287,20,12,"",muted)
        b.default = label(b,302,9,119,30,13,"Default",mint,"CENTER")
        b.use = action(b,302,9,119,"Set default",function()
            addon.SetDefaultFarm(s.d.db,m.place,b.id)
            s:Manage()
        end)
        b.rename = action(b,432,9,103,"Rename",function() s:Edit(b.id) end)
        wheel(b,more)
        m.rows[i] = b
    end
    local e = ui.place(CreateFrame("Frame",nil,m),m,14,296,546,34)
    m.editor = e
    m:Hide()
    e:Hide()
    ui.rect(e,0,0,299,32,ui.line)
    ui.rect(e,1,1,297,30,ui.surface,"BORDER")
    local box = ui.place(CreateFrame("EditBox",nil,e),e,8,0,283,32)
    m.input = box
    box:SetAutoFocus(false)
    box:SetFont(STANDARD_TEXT_FONT,14,"")
    m:Show()
    box:SetScript("OnHide",function() box:ClearFocus() end)
    box:SetScript("OnEscapePressed",function() s:Edit() end)
    local function save()
        if not m.editing then return end
        local db = s.d.db
        local old = addon.FarmName(db,m.place,m.editing)
        local id,err = addon.SaveFarm(db,m.place,m.editing ~= 0 and m.editing or nil,box:GetText())
        if not id then m.hint:SetText(err) return end
        if m.editing ~= 0 and s.d.filters.farm == old then s.d.filters.farm = addon.FarmName(db,m.place,id) end
        local ids = addon.FarmChoices(db,m.place)
        for i,k in ipairs(ids) do if k == id then m.start = i-1 end end
        s:Edit()
        s.d:Refresh()
        s.d.controller.panel:Refresh()
    end
    box:SetScript("OnEnterPressed",save)
    m.save = action(e,311,1,118,"Save name",save,"primary")
    m.cancel = action(e,440,1,106,"Cancel",function() s:Edit() end)
    ui.rect(m,14,344,546,74,ui.surface)
    ui.rect(m,14,344,2,74,mint,"BORDER")
    label(m,28,351,507,22,12,"NEXT SESSION HERE",mint)
    m.next = label(m,28,375,510,32,16,"",white,nil,true)
    m.hint = label(m,15,426,544,30,13,"",muted)
end

function Farms:Show(page)
    self.page = page
    self:Edit()
    local manage = page == "Manage farms"
    for name,b in pairs(self.tabs) do b:Select(name == page) end
    for kind,b in pairs(self.kinds) do
        b:SetShown(not manage)
        b:Select(kind == self.kind)
    end
    self.rank:SetShown(page == "Rankings")
    self.detail:Hide()
    self.count:SetShown(page == "Rankings")
    self.note:SetShown(not manage)
    self.compareEmpty:Hide()
    for _,f in ipairs(self.pair) do f:Hide() end
    self.manage.root:SetShown(manage)
    if manage then
        if self.manage.db ~= self.d.db then
            self.manage.db,self.manage.place = self.d.db,nil
            self.manage.start = 0
        end
        self:Manage()
    elseif page == "Compare" then self:Compare()
    else self:Rank() end
end

function Farms:Refresh()
    local d = self.d
    if not d.controller.history.details and d.db == d.controller.history.db then
        self.tabs["Manage farms"]:Hide()
        self.page = "Rankings"
    end
    self.list = addon.FarmReport(d.view.current.rows,d.controller,self.kind)
    self.first,self.second,self.offset = 1,2,0
    self:Show(self.page)
end

function addon.NewFarms(d)
    local s = setmetatable({d=d,tabs={},kinds={},rows={},pair={},kind="All",page="Rankings"},Farms)
    local f = ui.place(CreateFrame("Frame",nil,d.frame),d.frame,158,105,838,513)
    s.frame = f
    for i,name in ipairs({"Rankings","Compare","Manage farms"}) do
        s.tabs[name] = tab(f,(i-1)*124,0,124,34,name,function() s:Show(name) end)
    end
    for i,kind in ipairs({"All","Dungeon","Outdoor"}) do
        s.kinds[kind] = tab(f,556+(i-1)*94,0,94,34,kind,function()
            s.kind = kind
            s:Refresh()
        end)
    end
    makeRank(s)
    makeCompare(s)
    makeManage(s)
    s.count = label(f,707,479,125,30,12,"",muted,"RIGHT")
    s.note = label(f,4,479,700,30,12,"Today uses the original sources.   * Missing quotes retain recorded values.",muted)
    return s
end

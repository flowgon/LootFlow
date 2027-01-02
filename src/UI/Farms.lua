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

local scrollbar = kit.scrollbar

function Farms:Sort(key)
    local first,second = self.list[self.first],self.list[self.second]
    if key then self.ascending,self.sort = self.sort == key and not self.ascending,key end
    addon.SortFarms(self.list,self.sort,self.ascending)
    for i,g in ipairs(self.list) do
        if g == first then self.first = i elseif g == second then self.second = i end
    end
    for field,b in pairs(self.headers) do
        local active = field == self.sort
        b.caption:SetTextColor(unpack(active and mint or muted))
        b.arrow:SetShown(active)
        b.arrow:SetRotation(self.ascending and math.pi or 0)
    end
    self.offset = 0
    if key then self:Rank() end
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
    self.scroll(self.offset,n,#self.rows)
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
            ui.fit(b.delta,14,g.change and string.format("%+.1f%%",g.change) or "—")
        end
    end
    self.count:SetText(n == 0 and "" or (self.offset+1).."–"..math.min(n,self.offset+#self.rows).." / "..n)
    local g = self.list[self.first]
    self.detail:SetShown(g ~= nil)
    self.empty:SetShown(g == nil)
    if g then
        ui.fit(self.detail.name,16,g.name)
        ui.fit(self.detail.change,14,"Net change   "..signed(g.delta))
        self.detail.change:SetTextColor(unpack(g.delta < 0 and loss or mint))
        impact(self.detail.items,g)
    end
end

local function makeRank(s)
    local f = card(s.frame,0,45,838,330)
    s.rank = f
    s.headers,s.sort,s.ascending = {},"rate",false
    s.scroll = scrollbar(f,832,36,286)
    label(f,42,4,270,28,12,"Farm",muted,nil,true)
    for _,h in ipairs({{"Time",329,103,"seconds"},{"Recorded / h",448,125,"rate"},
        {"Today / h",588,125,"today"},{"Change",728,93,"change"}}) do
        local b = ui.button(f,h[2],4,h[3],28,h[1],function() s:Sort(h[4]) end)
        b.caption:SetJustifyH("RIGHT")
        b.arrow = ui.icon(b,"down",2,7,14,mint)
        s.headers[h[4]] = b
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

local function winner(field,a,b)
    field:SetTextColor(unpack(a and b and a>b and mint or white))
end

local function metrics(g)
    return {g.today,g.profit,g.profit+g.delta,-g.costs,g.runs>0 and g.profit/g.runs or nil}
end

function Farms:Compare()
    self.dropdown:Hide()
    local ok = #self.list >= 2
    self.compareEmpty:SetShown(not ok)
    for i,f in ipairs(self.pair) do
        f:SetShown(ok)
        if ok then
            local g = self.list[i == 1 and self.first or self.second]
            local other = self.list[i == 1 and self.second or self.first]
            ui.fit(f.name,17,g.name)
            ui.fit(f.meta,13,g.kind.."   ·   "..g.count..(g.count == 1 and " session" or " sessions")..
                "   ·   "..addon.PanelClock(g.seconds))
            ui.fit(f.rate,25,money(g.rate))
            winner(f.rate,g.rate,other.rate)
            local values,against = metrics(g),metrics(other)
            for j=1,5 do
                f.values[j]:SetShown(j ~= 5 or g.runs>0)
                f.titles[j]:SetShown(j ~= 5 or g.runs>0)
                ui.fit(f.values[j],15,money(values[j])..(j==1 and g.partial and " *" or ""))
                winner(f.values[j],j~=4 and values[j],against[j])
            end
            impact(f.items,g)
        end
    end
end

local function picker(s)
    local layer = ui.place(CreateFrame("Button",nil,s.frame),s.frame,-158,-105,1016,636)
    layer:SetFrameStrata("FULLSCREEN_DIALOG")
    layer:SetScript("OnClick",function() layer:Hide() end)
    layer:Hide()
    s.dropdown = layer
    local menu = CreateFrame("Frame",nil,layer)
    local edge = ui.framed(menu,0,0,315,36,ui.line,ui.surface)
    local scroll = scrollbar(menu,309,3,240)
    local choices = {}
    local function fill()
        local n = #s.list
        layer.offset = clamp(layer.offset,n,#choices)
        scroll(layer.offset,n,#choices)
        for i,b in ipairs(choices) do
            b.index = i+layer.offset
            local g = s.list[b.index]
            b:SetShown(g ~= nil)
            if g then
                ui.fit(b.caption,13,g.name)
                b:Select(s[layer.key] == b.index)
            end
        end
    end
    local function move(step)
        layer.offset = layer.offset+step
        fill()
    end
    for i=1,8 do
        local b = tab(menu,3,3+(i-1)*30,304,30,"",function(owner)
            local key = layer.key
            local other = key=="first" and "second" or "first"
            if owner.index == s[other] then s[other] = s[key] end
            s[key] = owner.index
            s:Compare()
        end)
        wheel(b,move)
        choices[i] = b
    end
    layer.choices = choices
    return function(key,button)
        layer.key,layer.offset = key,s[key]-1
        menu:ClearAllPoints()
        menu:SetPoint("TOPLEFT",button,"BOTTOMLEFT",0,-3)
        local height = 6+30*math.min(#s.list,#choices)
        menu:SetSize(315,height)
        ui.place(edge,menu,0,0,315,height)
        fill()
        layer:Show()
    end
end

local function makeCompare(s)
    local open = picker(s)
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
        f.choose = ui.action(ui.button(f,49,12,315,30,"",function(owner) open(key,owner) end),"filter")
        f.choose.arrow = ui.icon(f.choose,"down",292,8,14,muted)
        f.name = label(f.choose,8,0,278,30,17,"",white,"CENTER",true)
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
    m.routes:Hide()
    m.input:ClearFocus()
    m.pending = nil
    m.confirm:Hide()
    m.editing = id
    m.editor:SetShown(id ~= nil)
    m.hint:SetText("Changing the default leaves current and completed sessions alone.")
    if id then
        m.input:SetText(id == 0 and "" or db.profiles[id].name)
        m.save.caption:SetText(id == 0 and "Create farm" or "Save name")
        if m.input.SetFocus then m.input:SetFocus() end
    end
end

local function activeProfile(d)
    local s = d.controller.session
    if d.db == d.controller.history.db and s and s.state ~= "stopped" then return s.profile end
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
    m.scroll(m.offset,#places,#m.locations)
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
    m.profiles(m.start,#ids,#m.rows)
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
            b.routes:SetShown(custom)
            b.rename:SetShown(custom)
            b.delete:SetShown(custom and n == 0 and activeProfile(self.d) ~= id and addon.FarmRoutes(db.profiles[id])~=nil)
            b.use:SetShown(id ~= default)
            b.default:SetShown(id == default)
        end
    end
    local _,choice = addon.FarmPlans(db,m.place)
    ui.fit(m.next,16,addon.FarmName(db,m.place,default)..(choice.route and "  ·  "..choice.route.name or ""))
end

local function routeManager(s,m)
    local f = card(m,0,0,574,468)
    m.routes = f
    if f.SetFrameLevel then f:SetFrameLevel(m:GetFrameLevel()+5) end
    f:EnableMouse(true)
    f:Hide()
    f.title = label(f,16,9,443,32,18,"",white,nil,true)
    f.done = action(f,467,10,91,"Done",function()
        f:Hide()
        s:Manage()
    end)
    label(f,16,51,530,23,13,"SAVED ROUTES",mint)
    local scroll = scrollbar(f,564,80,332)
    local function refresh()
        local routes = addon.FarmRoutes(f.profile)
        f.offset = clamp(f.offset,#routes,#f.rows)
        scroll(f.offset,#routes,#f.rows)
        f.empty:SetShown(#routes==0)
        for i,b in ipairs(f.rows) do
            local r = routes[i+f.offset]
            b:SetShown(r~=nil)
            b.route = r
            if r then
                local auto=f.db==s.d.controller.history.db and s.d.controller.gear:Enabled(f.id,r)
                ui.fit(b.name,15,auto and (r.name.."  ·  Auto-equip") or r.name)
                ui.fit(b.path,13,r.bosses)
                b.remove.caption:SetText(f.pending==r and "Confirm" or "Delete")
            end
        end
    end
    local function more(step)
        ui.hideTip(f)
        f.offset,f.pending = f.offset+step,nil
        refresh()
    end
    wheel(f,more)
    f.empty = label(f,16,153,542,86,15,"Choose New route to plan your boss order and trinkets.",muted,"CENTER")
    f.rows = {}
    for i=1,7 do
        local b = ui.button(f,16,80+(i-1)*48,542,46,"",function() end)
        f.rows[i] = b
        ui.rect(b,0,0,542,46,ui.surface)
        b.name = label(b,10,2,323,22,15,"",white,nil,true)
        b.path = label(b,10,24,323,20,13,"",muted)
        b:SetScript("OnEnter",function() ui.planTip(b,f,{name=f.profile.name,route=b.route}) end)
        b:SetScript("OnLeave",ui.hideTip)
        b:SetScript("OnHide",ui.hideTip)
        b.edit = action(b,346,8,83,"Edit",function()
            if b.route then f.builder:Open(f.db,f.profile,b.route,f.id) end
        end)
        wheel(b.edit,more)
        b.remove = action(b,438,8,94,"Delete",function()
            if not f:IsVisible() or f.db~=s.d.db or f.profile~=f.db.profiles[f.id] or not b.route then return end
            local routes = addon.FarmRoutes(f.profile)
            if not routes or routes[i+f.offset]~=b.route then return end
            if f.pending==b.route then
                if f.db==s.d.controller.history.db then s.d.controller.gear:Save(f.id,b.route,nil,false) end
                table.remove(routes,i+f.offset)
                if f.profile.defaultRoute==b.route.name then f.profile.defaultRoute=nil end
                f.pending=nil
                s.d.controller:PlansChanged()
            else f.pending=b.route end
            refresh()
        end,"destructive")
        wheel(b,more)
        wheel(b.remove,more)
    end
    f.note = label(f,16,413,401,36,13,"Hover to preview. Edit to set auto-equip per character.",muted)
    f.new = action(f,427,417,131,"+ New route",function()
        f.builder:Open(f.db,f.profile,nil,f.id)
    end,"primary")
    f.builder = addon.NewRouteBuilder(f,s.d.controller.gear,function(original,name,steps,opening,auto)
        if f.db~=s.d.db or f.profile~=f.db.profiles[f.id] then return end
        if auto and not s.d.controller.gear:Available(f.db,f.id) then return end
        local route,reason=addon.SaveRoute(f.profile,original,name,steps,opening)
        if not route then ui.fit(f.builder.note,13,reason) return end
        if f.db==s.d.controller.history.db then s.d.controller.gear:Save(f.id,original,route,auto) end
        f:Open(f.id,original and f.offset or #f.profile.routes-#f.rows)
        s.d.controller:PlansChanged()
    end)
    function f:Open(id,offset)
        local p = s.d.db.profiles[id]
        if not addon.FarmRoutes(p) then m.hint:SetText("Unrecognized routes kept. Editing unavailable.") return end
        self.id,self.profile,self.db,self.offset,self.pending = id,p,s.d.db,offset or 0,nil
        ui.fit(self.title,18,"Routes  ·  "..p.name)
        self.builder:Hide()
        refresh()
        self:Show()
    end
end

local function makeManage(s)
    local root = ui.place(CreateFrame("Frame",nil,s.frame),s.frame,0,45,838,468)
    local nav = card(root,0,0,252,468)
    local m = card(root,264,0,574,468)
    m.root,m.offset,m.start,m.locations,m.rows = root,0,0,{},{}
    s.manage = m
    m.scroll = scrollbar(nav,245,47,407)
    m.profiles = scrollbar(m,565,73,209)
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
        b.name = label(b,11,3,178,24,15,"",white,nil,true)
        b.meta = label(b,11,26,178,20,12,"",muted)
        b.default = label(b,194,9,96,30,13,"Default",mint,"CENTER")
        b.use = action(b,194,9,96,"Set default",function()
            s:Edit()
            addon.SetDefaultFarm(s.d.db,m.place,b.id)
            s.d.controller:PlansChanged()
            s:Manage()
        end)
        b.routes = action(b,298,9,74,"Routes",function() s:Edit() m.routes:Open(b.id) end)
        b.rename = action(b,380,9,76,"Rename",function() s:Edit(b.id) end)
        b.delete = action(b,464,9,72,"Delete",function()
            s:Edit()
            if not addon.UnusedFarm(s.d.db,b.id,activeProfile(s.d)) then return end
            m.pending = b.id
            local p = s.d.db.profiles[b.id]
            ui.fit(m.question,14,"Delete "..p.name.."?")
            if p.default then m.hint:SetText("The automatic farm will become the default.") end
            if p.routes and next(p.routes) then m.hint:SetText("Deleting this farm also removes its routes.") end
            m.confirm:Show()
        end,"destructive")
        wheel(b,more)
        m.rows[i] = b
    end
    local confirm = ui.place(CreateFrame("Frame",nil,m),m,14,296,546,34)
    m.confirm = confirm
    m.question = label(confirm,4,0,303,32,14,"",white)
    m.remove = action(confirm,311,1,118,"Confirm delete",function()
        if m.pending and m.db == s.d.db and s.d.inFarms and s.d.frame:IsShown() then
            addon.DeleteFarm(s.d.db,m.pending,activeProfile(s.d))
            s:Edit()
            s:Manage()
            s.d.controller:PlansChanged()
        end
    end,"destructive")
    m.keep = action(confirm,440,1,106,"Cancel",function() s:Edit() end)
    local e = ui.place(CreateFrame("Frame",nil,m),m,14,296,546,34)
    m.editor = e
    m:Hide()
    e:Hide()
    ui.framed(e,0,0,299,32,ui.line,ui.surface)
    local box = ui.place(CreateFrame("EditBox",nil,e),e,8,0,283,32)
    m.input = box
    box:SetAutoFocus(false)
    ui.inputFont(box)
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
        s.d.controller:PlansChanged()
    end
    box:SetScript("OnEnterPressed",save)
    m.save = action(e,311,1,118,"Save name",save,"primary")
    m.cancel = action(e,440,1,106,"Cancel",function() s:Edit() end)
    ui.rect(m,14,344,546,74,ui.surface)
    ui.rect(m,14,344,2,74,mint,"BORDER")
    label(m,28,351,507,22,12,"NEXT SESSION HERE",mint)
    m.next = label(m,28,375,510,32,16,"",white,nil,true)
    m.hint = label(m,15,426,544,30,13,"",muted)
    routeManager(s,m)
end

function Farms:Show(page)
    self.dropdown:Hide()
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
    self:Sort()
    self.first,self.second = 1,2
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

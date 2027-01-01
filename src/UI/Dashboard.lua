local addonName, addon = ...
local ui, clock = addon.Graphite, addon.PanelClock
local mint, muted, line = ui.mint, ui.muted, ui.line
local white, loss, ink = {.96,.97,.99}, {1,.54,.48}, {.072,.076,.088}
local width, height = 1016, 636
local Dashboard = {}
Dashboard.__index = Dashboard

local function money(value, personal, pending)
    return addon.PanelMoney(value, personal, pending, true)
end

local function duration(seconds)
    if seconds < 3600 then return clock(seconds) end
    return string.format("%dh %02dm",math.floor(seconds/3600),math.floor(seconds/60)%60)
end

local function label(f,x,y,w,h,size,text,color,align,strong)
    return ui.label(f,x,y,w,h,size,align,text,color,strong)
end

local function card(f,x,y,w,h)
    local box = ui.place(CreateFrame("Frame", nil, f),f,x,y,w,h)
    ui.rect(box,0,0,w,h,ui.bar)
    return box
end

local function tab(f,x,y,w,h,text,fn)
    return ui.tab(ui.button(f,x,y,w,h,text,fn))
end

local function wheel(f,fn)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel",function(_,delta) fn(delta > 0 and -1 or 1) end)
end

local function tooltip(b)
    b:SetScript("OnEnter", function()
        if not b.tip then return end
        ui.hint(b,b,b.tip,b.note)
    end)
    b:SetScript("OnLeave", ui.hideTip)
    b:SetScript("OnHide", ui.hideTip)
end

ui.dashboard = {label=label,card=card,tab=tab,wheel=wheel,money=money,tooltip=tooltip}

function ui.dashboard.scrollbar(f,x,y,h)
    local track = ui.rect(f,x,y,3,h,ui.line,"BORDER")
    local thumb = ui.rect(f,x,y,3,h,mint,"ARTWORK")
    return function(offset,n,visible)
        track:SetShown(n>visible)
        thumb:SetShown(n>visible)
        if n>visible then
            local size = math.max(16,h*visible/n)
            ui.place(thumb,f,x,y+(h-size)*offset/(n-visible),3,size)
        end
    end,thumb
end

local periods = {[0]="6 months", [7]="7 days", [14]="14 days"}
local defaults = {character="All characters",farm="All farms"}
local function filters(d)
    local f = d.frame
    local keys, gap = {"period","character","farm"}, 12
    local fieldWidth = (780-gap*(#keys-1))/#keys
    local menu = CreateFrame("Frame",nil,f)
    local edge = ui.framed(menu,0,0,fieldWidth,32,line,ui.surface)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    d.menu, d.filters, d.controls = menu, {}, {}
    menu:SetScript("OnHide",function()
        if menu.key then d.controls[menu.key]:SetOpen(false) end
    end)
    local choices = {}
    d.choices = choices
    local function caption(key,value)
        if d.inStatistics and key=="period" then return d.statistics.periods[value] end
        return periods[value] or value or defaults[key]
    end
    local function fill()
        local key, list = menu.key, menu.list
        local selected = key=="period" and d.db.period or d.filters[key]
        if d.inStatistics then selected=d.statistics[key] end
        for i,b in ipairs(choices) do
            local index = menu.offset+i
            local value = list[index]
            b:SetShown(value ~= nil)
            if value ~= nil then
                b.value = value
                ui.fit(b.caption,13,caption(key,value))
                b:Select((selected or false)==value)
            end
        end
    end
    local function selectChoice(b)
        if d.inStatistics then d.statistics[menu.key]=b.value or nil
        elseif menu.key == "period" then d.db.period = b.value
        else d.filters[menu.key] = b.value or nil end
        d:Refresh()
    end
    for i=1,9 do choices[i] = tab(menu,2,2+(i-1)*28,fieldWidth-4,28,"",selectChoice) end
    wheel(menu,function(step)
        menu.offset = math.max(0,math.min(#menu.list-9,menu.offset+step))
        fill()
    end)
    for i,key in ipairs(keys) do
        local x = 158+(i-1)*(fieldWidth+gap)
        local function open()
            if menu:IsShown() and menu.key == key then menu:Hide() return end
            menu:Hide()
            local list = d.inStatistics and {0,1,3,7,14,30,-1} or {0,7,14}
            if key ~= "period" then
                list = {false}
                local values = d.inStatistics and d.statistics.report.characters or d.view.choices[key]
                for _, value in ipairs(values) do list[#list+1] = value end
            end
            menu.key, menu.list, menu.offset = key,list,0
            local h = 4+28*math.min(9,#list)
            ui.place(menu,f,x,46,fieldWidth,h)
            ui.place(edge,menu,0,0,fieldWidth,h)
            fill()
            d.controls[key]:SetOpen(true)
            menu:Show()
        end
        local b = ui.action(ui.button(f,x,10,fieldWidth,32,"",open),"filter")
        ui.place(b.caption,b,4,0,fieldWidth-31,32)
        b.arrow = ui.icon(b,"down",fieldWidth-25,9,14,muted)
        d.controls[key] = b
    end
    menu:Hide()
end

local function delta(now,prev)
    if not now or not prev or prev == 0 then return "No comparison",muted end
    local n = (now-prev)/math.abs(prev)*100
    return string.format("%+.0f%%  vs prior period",n), n < 0 and loss or mint
end

local function stats(d)
    local v = d.view
    local a, p = v.current, v.prior
    local values = {money(a.rate), money(a.profit), duration(a.seconds), tostring(#a.rows)}
    for i,key in ipairs({"rate","profit","seconds","count"}) do
        local b = d.cards[i]
        ui.fit(b.value,23,values[i])
        local text, color = delta(a[key],p[key])
        if i == 4 then text,color = v.active.." active days",muted end
        ui.fit(b.change,12,text)
        b.change:SetTextColor(unpack(color))
    end
end

local heat = {{.20,.21,.24},{.15,.30,.29},{.20,.43,.40},{.26,.57,.53},{.37,.72,.66},mint}
local function formatMetric(d,day)
    if d.metric == "seconds" then return duration(day.seconds) end
    return money(day[d.metric])
end

local function plot(d)
    local graph, days = d.graph, d.view.days
    local calendar = d.db.period == 0
    graph.title:SetText(calendar and "Activity" or "Daily performance")
    for key,b in pairs(graph.tabs) do b:Select(d.metric == key) end
    local high, low, peak = 0,0,nil
    for _,day in ipairs(days) do
        local v = day[d.metric]
        if v and #day.rows > 0 then
            high, low = math.max(v,high),math.min(v,low)
            if not peak or v > peak[d.metric] then peak = day end
        end
    end
    local range = math.max(1,high-low)
    local zero = 50+math.floor(112*high/range)
    graph.axis:SetShown(not calendar)
    if not calendar then ui.place(graph.axis,graph,14,zero,488,1) end
    for _,t in ipairs(graph.labels) do t:Hide() end
    for _,t in ipairs(graph.week) do t:SetShown(calendar) end
    local months, start = 0, days[1].weekday
    for i,b in ipairs(graph.cells) do
        local day = days[i]
        b:SetShown(day ~= nil)
        if day then
            local v = day[d.metric] or 0
            local active = #day.rows > 0
            local chosen = d.day == day
            b.day = day
            b.tip = date("%A, %b %d",day.stamp)
            b.note = active and (#day.rows.." sessions   ·   "..formatMetric(d,day)) or "No sessions"
            if calendar then
                local x = 43+math.floor((start+i-1)/7)*16
                local y = 62+day.weekday*16
                if day.day == 1 then
                    months = months + 1
                    local t = graph.labels[months]
                    t:Show()
                    ui.place(t,graph,x,39,42,19)
                    t:SetText(date("%b",day.stamp))
                end
                ui.place(b,graph,x,y,15,15)
                local level = active and 2+math.floor(4*math.max(v,0)/math.max(1,high)) or 1
                local color = v < 0 and loss or heat[level]
                b.fill:SetColorTexture(unpack(color))
                ui.place(b.fill,b,1,1,13,13)
            else
                local w = math.floor(488/#days)
                local x = 14+(i-1)*w
                ui.place(b,graph,x,42,w,143)
                local h = math.max(2,math.floor(112*math.abs(v)/range))
                ui.place(b.fill,b,math.floor(w*.20),zero-42-(v>=0 and h or 0),math.floor(w*.60),h)
                b.fill:SetColorTexture(unpack(not active and line or v<0 and loss or mint))
                local t = graph.labels[i]
                t:Show()
                ui.place(t,graph,x,166,w,19)
                t:SetText(tostring(day.day))
            end
            b.selection:SetShown(chosen)
            b.selection:ClearAllPoints()
            b.selection:SetAllPoints(b)
        end
    end
    graph.peak.day = peak
    graph.peak.caption:SetText(peak and ("Peak   "..peak.label.."    "..formatMetric(d,peak)) or "No activity")
    graph.legend:SetShown(calendar)
end

local function highlights(d)
    local box,v = d.highlights,d.view
    for key,b in pairs(box.tabs) do b:Select(d.tab == key) end
    for _,b in ipairs(box.rows) do b:Hide() end
    local function entry(i,name,sub,value,target)
        local b = box.rows[i]
        b:Show()
        b.target = target
        ui.fit(b.name,14,name)
        ui.fit(b.sub,12,sub)
        ui.fit(b.value,15,value)
    end
    if d.tab == "Records" then
        local r = v.fastest
        if r then entry(1,"Best GOLD / H",r.farm.."  ·  "..r.day.label,money(r.rate),r) end
        r = v.richest
        if r then entry(2,"Best session",r.farm.."  ·  "..r.day.label,money(r.profit),r) end
        local day = v.bestDay
        if day then entry(3,"Best day",day.label.."  ·  "..duration(day.seconds),money(day.profit),day) end
    elseif d.tab == "Drops" then
        for i,drop in ipairs(v.drops) do
            entry(i,drop.name,drop.row.farm.."  ·  "..drop.row.day.label,money(drop.price),drop.row)
        end
    else
        for i=1,math.min(3,#v.farms) do
            local farm = v.farms[i]
            entry(i,farm.name,#farm.rows.." sessions   ·   GOLD / H",money(farm.rate),farm.name)
        end
    end
    box.empty:SetShown(not v.bestDay or (d.tab == "Drops" and #v.drops == 0))
    box.empty:SetText(d.tab == "Drops" and "No priced drops" or "No records for this period")
end

local function details(d)
    local box = d.recent
    local scope = d.day or d.view.current
    local rows = scope.rows
    d.offset = math.max(0,math.min(d.offset,#rows-5))
    box.scroll(d.offset,#rows,#box.rows)
    box.title:SetText(d.day and (d.day.label.."   ·   "..#rows.." sessions") or "Recent sessions")
    box.clear:SetShown(d.day ~= nil)
    box.count:SetText(#rows > 5 and (d.offset+1).."–"..(d.offset+5).." / "..#rows or "")
    box.empty:SetShown(#rows == 0)
    box.empty:SetText(d.day and "No sessions on this day." or #d.db.sessions > 0
        and "No sessions here. Try another period or clear filters." or "Stop a session with loot or kills to see it here.")
    for i,b in ipairs(box.rows) do
        local row = rows[d.offset+i]
        b:SetShown(row ~= nil)
        if row then
            local r = row.data
            b.row = row
            b.when:SetText(date(d.day and "%H:%M" or "%b %d",r.ended))
            ui.fit(b.farm,13,row.farm)
            ui.fit(b.player,12,r.character)
            ui.fit(b.time,12,clock(r.seconds))
            ui.fit(b.value,14,money(row.profit,nil,r.pending>0))
            b.tip = r.character.."  ·  "..date("%b %d, %H:%M",r.ended)
            b.note = row.farm.."   ·   "..money(row.rate).." / h   ·   "..r.kills.." kills"
            b.active:SetShown(row == d.selected)
        end
    end
    local r = d.selected
    local t = r and r.data or scope
    local earnings = d.earnings
    earnings.title:SetText(r and "Session earnings" or d.day and "Day earnings" or "Period earnings")
    local gross = t.coins+t.vendor+t.market
    local w = math.floor(274*(t.coins+t.vendor)/math.max(1,gross))
    earnings.base:SetColorTexture(unpack(gross>0 and {.49,.56,.78} or line))
    earnings.part:SetSize(math.max(1,w),5)
    earnings.part:SetShown(w>0)
    local values = {t.coins,t.vendor,t.market,-(r and r.deducted or scope.costs),r and r.profit or scope.profit}
    for i,value in ipairs(values) do ui.fit(earnings.values[i],14,money(value,nil,i==5 and t.pending>0)) end
end

function Dashboard:Choose(day,row)
    self.menu:Hide()
    self.day,self.selected,self.offset = day,row,0
    if row then
        for i,v in ipairs(day.rows) do if v == row then self.offset = i-1 break end end
    end
    plot(self)
    details(self)
end

function Dashboard:Refresh()
    self.menu:Hide()
    if self.inSettings then return self.preferences:Refresh() end
    if self.inStatistics then return self.statistics:Refresh() end
    local filtered = next(self.filters) ~= nil
    self.reset:SetEnabled(filtered)
    self.reset:SetAlpha(filtered and 1 or .48)
    self.day,self.selected,self.offset = nil,nil,0
    local now = GetServerTime and GetServerTime() or time()
    self.view = addon.Overview(self.db,now,self.filters)
    local days = self.view.days
    ui.fit(self.range,13,date("%b %d, %Y",days[1].stamp).."   –   "..date("%b %d, %Y",now)..(self.inSessions and "" or "    ·    Recorded earnings"))
    local prefix = self.view.current.pending > 0 and "Some loot was unpriced at stop." or "Personal value excluded"
    ui.fit(self.status,12,self.controller.history.warning or prefix)
    for k,b in pairs(self.controls) do
        ui.fit(b.caption,13,k == "period" and periods[self.db.period] or self.filters[k] or defaults[k])
    end
    if self.inSessions then return self.sessions:Refresh() end
    if self.inFarms then return self.farms:Refresh() end
    if self.inLoot then return self.loot:Refresh() end
    stats(self)
    plot(self)
    highlights(self)
    details(self)
end

function Dashboard:Page(page)
    local sessions,farms = page == "sessions",page == "farms"
    self.inLoot = page == "loot"
    self.inStatistics = page=="statistics"
    self.inSettings = page == "settings" and addon.NewSettings ~= nil
    self.settings:Select(self.inSettings)
    for _,b in pairs(self.controls) do b:SetShown(not self.inSettings) end
    for _,b in ipairs({self.range,self.status,self.reset,self.backdrop}) do b:SetShown(not self.inSettings) end
    if self.inSettings and not self.preferences then self.preferences = addon.NewSettings(self) end
    if self.preferences then self.preferences.frame:SetShown(self.inSettings) end
    local overview = not sessions and not farms and not self.inLoot and not self.inSettings and not self.inStatistics
    self.statisticsButton:Select(self.inStatistics)
    if self.inStatistics then
        self.controls.farm:Hide()
        self.statistics = self.statistics or addon.NewStatistics(self)
    end
    if self.statistics then self.statistics.frame:SetShown(self.inStatistics) end
    self.lootButton:Select(self.inLoot)
    if self.inLoot and not self.loot then self.loot = addon.NewLoot(self) end
    if self.loot then
        self.loot.search:ClearFocus()
        self.loot.frame:SetShown(self.inLoot)
    end
    self.inSessions,self.inFarms = sessions,farms
    self.title:SetText(sessions and "Sessions" or farms and "Farms" or self.inLoot and "Loot"
        or self.inStatistics and "Statistics" or self.inSettings and "Settings" or "Overview")
    self.overview:Select(overview)
    self.farmsButton:Select(farms)
    if farms and not self.farms then self.farms = addon.NewFarms(self) end
    if self.farms then self.farms.frame:SetShown(farms) end
    self.sessionsButton:Select(sessions)
    for _,box in ipairs(self.cards) do box:SetShown(overview) end
    for _,box in ipairs({self.graph,self.highlights,self.recent,self.earnings}) do box:SetShown(overview) end
    if sessions and not self.sessions then self.sessions = addon.NewSessions(self) end
    if self.sessions then
        self.sessions.frame:SetShown(sessions)
        if sessions and self.selected then self.sessions.record = self.selected.data end
    end
    self:Refresh()
end

function Dashboard:Open(page)
    ui.setScale(self.frame,math.min(1,(UIParent:GetWidth()-20)/width,(UIParent:GetHeight()-20)/height))
    self.frame:Show()
    self:Page(page)
end

local function makeGraph(d)
    local g = card(d.frame,158,202,516,222)
    d.graph = g
    g.title = label(g,16,6,205,29,16,"",white,nil,true)
    g.tabs, g.cells, g.labels, g.week = {}, {}, {}, {}
    for i,key in ipairs({"profit","rate","seconds"}) do
        local title = ({"Profit","GOLD / H","Time"})[i]
        g.tabs[key] = tab(g,248+(i-1)*84,6,84,28,title,function()
            d.metric = key
            plot(d)
        end)
    end
    g.axis = ui.rect(g,14,160,488,1,line,"BORDER")
    for i=1,14 do g.labels[i] = label(g,0,0,40,19,12,"",muted,"CENTER") end
    for i,name in ipairs({"Mon","Wed","Fri","Sun"}) do
        g.week[i] = label(g,7,60+(i-1)*32,32,18,11,name,muted)
    end
    local function selectDay(b)
        if b.day then d:Choose(b.day) end
    end
    for i=1,184 do
        local b = ui.place(CreateFrame("Button",nil,g),g,0,0,15,15)
        b.selection = b:CreateTexture(nil,"BACKGROUND")
        b.selection:SetColorTexture(.7,1,.94,.33)
        b.fill = ui.rect(b,1,1,13,13,line,"ARTWORK")
        local hover = b:CreateTexture(nil,"HIGHLIGHT")
        hover:SetColorTexture(1,1,1,.15)
        hover:SetAllPoints(b)
        b:SetScript("OnClick",selectDay)
        tooltip(b)
        g.cells[i] = b
    end
    g.legend = ui.place(CreateFrame("Frame",nil,g),g,14,187,190,27)
    label(g.legend,0,0,32,27,11,"Less",muted)
    for i,color in ipairs(heat) do ui.rect(g.legend,34+(i-1)*15,8,11,11,color) end
    label(g.legend,128,0,40,27,11,"More",muted)
    g.peak = ui.button(g,242,187,260,27,"",selectDay)
    g.peak.caption:SetTextColor(unpack(mint))
end

local function makeHighlights(d)
    local box = card(d.frame,688,202,308,222)
    d.highlights = box
    label(box,16,6,190,29,16,"Highlights",white,nil,true)
    box.tabs,box.rows = {},{}
    box.empty = label(box,12,106,284,35,13,"",muted,"CENTER")
    for i,key in ipairs({"Records","Drops","Farms"}) do
        box.tabs[key] = tab(box,12+(i-1)*94,39,94,27,key,function()
            d.tab = key
            highlights(d)
        end)
    end
    for i=1,3 do
        local b = ui.button(box,10,70+(i-1)*49,288,48,"",function(self)
            local target = self.target
            if type(target) == "string" then d.filters.farm=target d:Refresh()
            elseif target.day and target.data then d:Choose(target.day,target)
            else d:Choose(target) end
        end)
        b.hoverFill:SetColorTexture(.58,.87,.82,.10)
        ui.rect(b,5,11,2,26,mint)
        b.name = label(b,16,3,164,22,14,"",white,nil,true)
        b.sub = label(b,16,23,260,20,12,"",muted)
        b.value = label(b,183,3,99,23,15,"",mint,"RIGHT",true)
        box.rows[i] = b
    end
end

local function makeDetails(d)
    local box = card(d.frame,158,438,516,180)
    d.recent = box
    box.scroll,box.thumb = ui.dashboard.scrollbar(box,509,39,134)
    box.title = label(box,16,6,220,30,16,"",white,nil,true)
    box.count = label(box,248,6,96,30,12,"",muted,"RIGHT")
    box.clear = ui.button(box,370,6,130,30,"Full period",function() d:Choose() end)
    box.clear.caption:SetTextColor(unpack(mint))
    box.empty = label(box,14,72,488,36,14,"",muted,"CENTER")
    box.rows = {}
    local function scroll(step)
        d.offset = d.offset+step
        details(d)
    end
    wheel(box,scroll)
    for i=1,5 do
        local b = ui.button(box,10,39+(i-1)*27,496,26,"",function(self)
            if d.selected == self.row then d.selected = nil else d.selected = self.row end
            details(d)
        end)
        if i%2 == 0 then b.stripe = ui.rect(b,0,0,496,26,{1,1,1,.035}) end
        b.hoverFill:SetColorTexture(.58,.87,.82,.13)
        b.active = ui.rect(b,0,0,496,26,{.14,.24,.23},"BORDER")
        b.when = label(b,6,0,59,26,12,"",muted)
        b.farm = label(b,67,0,148,26,13,"",white)
        b.player = label(b,220,0,90,26,12,"",muted)
        b.time = label(b,314,0,68,26,12,"",muted,"RIGHT")
        b.value = label(b,386,0,104,26,14,"",white,"RIGHT",true)
        wheel(b,scroll)
        tooltip(b)
        box.rows[i] = b
    end
    local e = card(d.frame,688,438,308,180)
    d.earnings = e
    e.title = label(e,17,6,275,30,16,"",white,nil,true)
    e.base = ui.rect(e,17,41,274,5,line,"BORDER")
    e.part = ui.rect(e,17,41,274,5,mint,"ARTWORK")
    ui.rect(e,17,142,274,1,line,"BORDER")
    e.values = {}
    for i,key in ipairs({"Coins","Vendor loot","Market loot","Expenses","Net profit"}) do
        local y = i == 5 and 146 or 51+(i-1)*22
        label(e,17,y,120,23,13,key,i==5 and mint or muted)
        e.values[i] = label(e,142,y,149,23,14,"",white,"RIGHT",i==5)
    end
end

function addon.NewDashboard(c)
    local f = CreateFrame("Frame","LootFlowDashboard",UIParent)
    f:Hide()
    local d = setmetatable({frame=f,controller=c,db=c.history.db,metric="profit",tab="Records"},Dashboard)
    f:SetSize(width,height)
    f:SetPoint("CENTER",UIParent,"CENTER",0,0)
    -- Keep the window together above DIALOG journals and below our menus and editors.
    f:SetFrameStrata("FULLSCREEN")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",function() f:StartMoving() end)
    f:SetScript("OnDragStop",function() f:StopMovingOrSizing() end)
    if UISpecialFrames then table.insert(UISpecialFrames,"LootFlowDashboard") end
    -- Leave a real window onto the game under the Settings preview.
    d.backdrop = ui.rect(f,0,0,width,height,ink)
    d.surround = {
        ui.rect(f,0,0,158,height,ink), ui.rect(f,996,0,20,height,ink),
        ui.rect(f,158,608,838,28,ink), ui.rect(f,158,0,838,149,ink),
        ui.rect(f,158,149,492,459,ink),
    }
    ui.rect(f,0,0,138,height,ui.surface,"BORDER")
    ui.rect(f,0,0,width,52,ui.bar,"ARTWORK")
    ui.rect(f,0,0,width,2,mint,"OVERLAY")
    ui.icon(f,"mark",14,15,23)
    label(f,43,9,92,34,19,"LootFlow",white,nil,true)
    d.close = ui.button(f,964,10,32,32,"",function() f:Hide() end)
    ui.icon(d.close,"close",7,7,18,muted)
    d.close.tip = "Close dashboard"
    tooltip(d.close)
    local function reset()
        if d.inStatistics then return d.statistics:Reset() end
        d.filters = {}
        d:Refresh()
    end
    d.overview = ui.withIcon(tab(f,10,69,118,36,"Overview",function() d:Page("overview") end),"tracker",mint)
    d.overview:Select(true)
    d.sessionsButton = ui.withIcon(tab(f,10,110,118,36,"Sessions",function() d:Page("sessions") end),"swap")
    d.farmsButton = ui.withIcon(tab(f,10,151,118,36,"Farms",function() d:Page("farms") end),"pin")
    d.lootButton = ui.withIcon(tab(f,10,192,118,36,"Loot",function() d:Page("loot") end),"bag")
    d.statisticsButton = tab(f,10,233,118,36,"Statistics",function() d:Page("statistics") end)
    ui.place(d.statisticsButton.caption,d.statisticsButton,33,0,81,36)
    d.statisticsButton.caption:SetJustifyH("LEFT")
    for i,h in ipairs({7,14,10}) do ui.rect(d.statisticsButton,6+i*5,25-h,3,h,muted,"ARTWORK") end
    d.settings = ui.withIcon(tab(f,10,274,118,36,"Settings",function()
        if addon.NewSettings then d:Page("settings")
        else f:Hide() c:Action("settings") end
    end),"settings")
    ui.rect(f,10,488,118,1,line,"BORDER")
    label(f,12,498,112,22,11,"TRACKER",muted)
    d.showTracker = ui.withIcon(ui.action(ui.button(f,10,527,118,34,"",function()
        c.panel:ToggleVisibility()
        if d.inSettings and d.preferences.tab == "Appearance" then d.preferences:Refresh() end
    end),"primary"),"tracker",mint)
    c.panel.onVisibilityChanged = function(shown)
        ui.fit(d.showTracker.caption,13,shown and "Hide tracker" or "Show tracker")
    end
    c.panel.onVisibilityChanged(c.panel.frame:IsShown())
    d.unlock = ui.withIcon(ui.action(ui.button(f,10,569,118,34,"Unlock",function()
        f:Hide()
        addon.Unlock(c.panel)
    end)),"unlock")
    local metadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local version = metadata and metadata(addonName, "Version")
    local caption = version and version ~= "" and "v" .. version:gsub("^[vV]", "") or "Version unknown"
    d.version = label(f,10,606,118,24,12,caption,muted,"CENTER")
    d.title = label(f,158,61,126,37,22,"Overview",white,nil,true)
    d.range = label(f,286,65,344,30,13,"",muted)
    d.status = label(f,635,65,235,30,12,"",muted,"RIGHT")
    d.reset = ui.withIcon(ui.action(ui.button(f,884,65,112,30,"Clear filters",reset)),"reset")
    filters(d)
    f:SetScript("OnHide",function() d.menu:Hide() end)
    f:SetScript("OnMouseDown",function() d.menu:Hide() end)
    d.cards = {}
    for i,title in ipairs({"GOLD / H","NET PROFIT","FARM TIME","SESSIONS"}) do
        local b = card(f,158+(i-1)*212,105,202,83)
        label(b,14,6,174,19,12,title,i==1 and mint or muted,nil,true)
        b.value = label(b,14,24,174,31,23,"",white,nil,true)
        b.change = label(b,14,55,176,21,12,"",muted)
        d.cards[i] = b
    end
    makeGraph(d)
    makeHighlights(d)
    makeDetails(d)
    return d
end

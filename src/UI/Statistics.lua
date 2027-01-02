local _,addon = ...
local ui = addon.Graphite
local kit = ui.dashboard
local label,card,wheel = kit.label,kit.card,kit.wheel
local mint,muted,white = ui.mint,ui.muted,{.96,.97,.99}
local Statistics = {}
Statistics.__index = Statistics
Statistics.periods = {[0]="All history","Last 24 hours",[3]="Last 3 days",[7]="Last 7 days",
    [14]="Last 14 days",[30]="Last 30 days",[-1]="Custom range"}

local function count(n,text)
    return n.." "..text..(n==1 and "" or "s")
end

local function duration(t)
    if t<60 then return math.floor(t).."s" end
    if t<3600 then return math.floor(t/60).."m" end
    return string.format("%dh %02dm",math.floor(t/3600),math.floor(t/60)%60)
end

-- Each ranked row has at least one run or kill. Keep small counts visible.
local function rankBar(b,y,width,n,peak)
    ui.place(b.bar,b,0,y,math.max(6,width*n/peak),2)
end

-- Fixed row pools. Wheel movement and selection never rebuild the report.
local function viewport(s,x,w,y,height,slots)
    local f = card(s.frame,x,105,w,472)
    f.rows,f.offset = {},0
    f.scroll,f.thumb = kit.scrollbar(f,w-6,y,slots*height-2)
    f.range = label(f,w-135,439,120,28,12,"",muted,"RIGHT")
    function f:Scroll(step)
        self.offset=math.max(0,math.min(self.offset+step,#self.list-slots))
        self.scroll(self.offset,#self.list,slots)
        self.range:SetText(#self.list>slots and (self.offset+1).."–"..(self.offset+slots).." / "..#self.list or "")
        for i,b in ipairs(self.rows) do
            local item = self.list[self.offset+i]
            b:SetShown(item~=nil)
            if item then self.paint(b,item) end
        end
    end
    local function move(step) f:Scroll(step) end
    wheel(f,move)
    for i=1,slots do
        local b = ui.place(CreateFrame("Frame",nil,f),f,8,y+(i-1)*height,w-20,height-2)
        if i%2==1 then ui.rect(b,0,0,w-20,height-2,ui.surface) end
        wheel(b,move)
        f.rows[i]=b
    end
    return f
end

local function subtitle(b,g)
    ui.fit(b.sub,12,count(#g.sessions,"session").."   ·   "..duration(g.seconds))
end

local function makeList(s)
    local f = viewport(s,0,375,37,44,9)
    s.left=f
    label(f,16,3,200,30,12,"DUNGEON",mint,nil,true)
    label(f,271,3,82,30,12,"RUNS",mint,"RIGHT",true)
    f.empty=label(f,18,168,339,64,14,"",muted,"CENTER")
    f.total=label(f,16,439,212,28,12,"",muted)
    for _,b in ipairs(f.rows) do
        b.active=ui.rect(b,0,0,355,42,{.14,.24,.23},"BORDER")
        b.edge=ui.rect(b,0,0,3,42,mint,"ARTWORK")
        b.bar=ui.rect(b,0,40,355,2,{.58,.87,.82,.58},"ARTWORK")
        b.name=label(b,10,1,207,21,15,"",white,nil,true)
        b.sub=label(b,10,20,207,18,12,"",muted)
        b.gain=label(b,219,0,55,40,13,"",mint,"RIGHT")
        b.runs=label(b,278,0,66,40,18,"",mint,"RIGHT",true)
        b.pick=ui.button(b,0,0,355,42,"",function(owner)
            s.dashboard.menu:Hide()
            s:Select(owner.item)
        end)
        wheel(b.pick,function(step) f:Scroll(step) end)
    end
    f.paint=function(b,item)
        local g=item.group
        b.pick.item=item
        b.active:SetShown(s.selected==item)
        b.edge:SetShown(s.selected==item)
        ui.fit(b.name,15,g.name)
        subtitle(b,g)
        ui.fit(b.gain,13,g.live and "+"..g.live or "")
        ui.fit(b.runs,18,tostring(g.count))
        rankBar(b,40,355,g.count,f.list[1].group.count)
    end
end

local function makeDetail(s)
    local f = viewport(s,387,451,137,33,9)
    s.right=f
    f.name=label(f,16,7,419,29,19,"",white,nil,true)
    f.last=label(f,16,36,419,21,13,"",muted)
    ui.rect(f,12,61,427,40,ui.surface,"BORDER")
    f.runs=label(f,23,61,145,40,20,"",mint,nil,true)
    f.sessions=label(f,168,61,118,40,14,"",white,"CENTER")
    f.duration=label(f,292,61,134,40,14,"",white,"RIGHT")
    f.heading=label(f,16,104,260,30,12,"",mint,nil,true)
    f.gain=label(f,266,104,78,30,12,"SESSION",mint,"RIGHT",true)
    label(f,348,104,81,30,12,"KILLS",mint,"RIGHT",true)
    f.empty=label(f,20,224,411,50,14,"No boss data for these runs",muted,"CENTER")
    f.note=label(f,16,439,295,28,12,"",muted)
    for _,b in ipairs(f.rows) do
        b.bar=ui.rect(b,0,29,431,2,{.58,.87,.82,.38},"ARTWORK")
        b.name=label(b,10,0,336,31,14,"",white)
        b.gain=label(b,270,0,65,31,14,"",mint,"RIGHT")
        b.kills=label(b,348,0,72,31,15,"",white,"RIGHT",true)
    end
    f.paint=function(b,boss)
        local width=s.selected.group.live and 254 or 336
        if b.name:GetWidth()~=width then
            ui.place(b.name,b,10,0,width,31)
            b.name.lastText=nil
        end
        ui.fit(b.name,14,boss.name)
        ui.fit(b.gain,14,boss.live and "+"..boss.live or "")
        ui.fit(b.kills,15,tostring(boss.count))
        rankBar(b,29,431,boss.count,s.selected.group.bosses[1].count)
    end
end

function Statistics:Select(item,keep)
    self.selected=item
    self.left:Scroll(0)
    local f=self.right
    f.list,f.offset=item and item.bosses or {},keep and f.offset or 0
    f:Scroll(0)
    f:SetShown(item~=nil)
    self.blank:SetShown(not item)
    if not item then return end
    local g=item.group
    ui.fit(f.name,19,g.name)
    f.gain:SetShown(g.live~=nil)
    f.last:SetText(g.live and "+"..count(g.live,"run").." this session" or
        "Last session   ·   "..date("%b %d, %Y   %H:%M",g.last))
    ui.fit(f.runs,20,count(g.count,"run"))
    ui.fit(f.sessions,14,count(#g.sessions,"session"))
    ui.fit(f.duration,14,duration(g.seconds))
    f.heading:SetText(item.bosses==g.bosses and "BOSS" or "MATCHING BOSSES")
    f.empty:SetShown(#f.list==0)
    ui.fit(f.note,12,g.covered>0 and "Boss kills recorded in "..g.covered.." of "..count(g.count,"run") or "")
end

function Statistics:Filter(keep)
    local d = self.dashboard
    local text=self.search:GetText()
    self.placeholder:SetShown(text=="")
    self.clear:SetShown(text~="")
    local filtered=self.period~=0 or self.character~=nil or text~=""
    d.reset:SetEnabled(filtered)
    d.reset:SetAlpha(filtered and 1 or .48)
    local result=addon.FilterDungeons(self.report,text)
    local rows=result.rows
    ui.fit(d.range,14,count(result.runs,"run").."    ·    "..count(result.sessions,"session").."    ·    "..count(#rows,"dungeon"))
    self.left.list,self.left.offset=rows,keep and self.left.offset or 0
    self.left.empty:SetShown(#rows==0)
    self.left.empty:SetText(self.invalid and "Check the date range below." or "No matching dungeon runs")
    self.left.total:SetText(count(#rows,"dungeon"))
    if keep and self.selected then
        for _,item in ipairs(rows) do
            if item.group.name==self.selected.group.name then return self:Select(item,true) end
        end
    elseif self.report.state then
        local current=addon.InstanceName(d.controller.instance)
        for i,item in ipairs(rows) do
            if item.group.name==current then
                self.left.offset=math.max(0,i-#self.left.rows)
                return self:Select(item)
            end
        end
    end
    self:Select(rows[1])
end

function Statistics:Refresh(keep,reuse)
    local d=self.dashboard
    if self.db~=d.db then
        self.db,self.period,self.character,self.initialized=d.db,0,nil,nil
        self.report=nil
        self.search:SetText("")
    end
    local now=GetServerTime and GetServerTime() or time()
    local custom=self.period==-1
    self.dates:SetShown(custom)
    self.scope:SetShown(not custom)
    if custom and not self.initialized then
        self.initialized=true
        self.first:SetText(date("%Y-%m-%d %H:%M",now-3*86400))
        self.last:SetText(date("%Y-%m-%d %H:%M",now))
    end
    local first,last=addon.StatisticsRange(now,self.period,self.first:GetText(),self.last:GetText())
    self.invalid=not first
    local c=d.controller
    local s=d.db==c.history.db and c.session or nil
    if not reuse or not self.saved or (self.period>0 and now>=self.saved.changeAt) then
        self.saved=addon.DungeonReport(d.db,first,last,self.character)
    end
    local player=UnitName("player") or "Unknown"
    local include=first and first<=now and now<=last and (not self.character or self.character==player)
    self.report=addon.LiveDungeons(self.saved,s,now,player,include)
    self.session,self.state,self.revision=s,s and s.state,s and s.statsRevision
    self.nextUpdate=now+1
    self.boundary=custom and first and (now<first and first or last+1) or nil
    if self.boundary and self.boundary<=now then self.boundary=nil end
    ui.fit(d.controls.period.caption,13,self.periods[self.period])
    ui.fit(d.controls.character.caption,13,self.character or "All characters")
    local status="Completed sessions"
    if self.report.state then
        local pending=s.current and c.instance and not addon.HasDungeonActivity(s.current)
        status=self.state=="paused" and "PAUSED" or "LIVE"
        local detail=pending and "Waiting for activity" or "Includes this session"
        if s.current and c.instance then detail="Run "..s.current.index.."   ·   "..(pending and detail or "Counted") end
        status="|cff94ded0"..status.."|r   ·   "..detail
    end
    if s and s.historyError then status="Session not saved to history" end
    ui.fit(d.status,12,c.history.warning or status)
    if not custom then
        self.scope:SetText(self.period==0 and (self.report.state and "All history and current session" or "All saved sessions") or
            "By session end   ·   "..date("%b %d, %H:%M",first).." – "..date("%b %d, %H:%M",last))
    end
    local note = "Boss kills require a running session. Older history has no boss data."
    if not d.controller.bossEvents then note="Boss events unavailable. Saved kills are still shown." end
    if self.report.unassigned>0 then note=count(self.report.unassigned,"unassigned split").." excluded. Older history has no boss data." end
    self.note:SetTextColor(unpack(self.invalid and {1,.54,.48} or muted))
    ui.fit(self.note,12,self.invalid and last or note)
    self:Filter(keep)
end

-- Only installed on the Statistics page. Coalesce bursts into one paint
-- on the next visible frame and tick just the active dungeon's duration.
function Statistics:Update()
    local d=self.dashboard
    if d.db~=d.controller.history.db then return end
    local s=d.controller.session
    if self.session~=s or (s and (self.state~=s.state or self.revision~=s.statsRevision)) then
        return self:Refresh(true,true)
    end
    local now=GetServerTime and GetServerTime() or time()
    if now<self.nextUpdate then return end
    self.nextUpdate=now+1
    if (self.period>0 and now>=self.saved.changeAt) or (self.boundary and now>=self.boundary) then
        return self:Refresh(true,true)
    end
    local g=self.report.timed
    if not g or self.state~="running" then return end
    local elapsed=s.current.clock:Elapsed()
    g.seconds=g.seconds+(elapsed-self.report.elapsed)
    self.report.elapsed=elapsed
    for _,b in ipairs(self.left.rows) do
        if b.pick.item and b.pick.item.group==g then subtitle(b,g) end
    end
    if self.selected and self.selected.group==g then ui.fit(self.right.duration,14,duration(g.seconds)) end
end

function Statistics:Reset()
    self.period,self.character=0,nil
    self.search:SetText("")
    self.search:ClearFocus()
    self:Refresh()
end

local function input(parent,x,y,w,inset)
    local box=card(parent,x,y,w,32)
    local border=ui.framed(box,0,0,w,32,ui.line,ui.surface,"BORDER","ARTWORK")
    local edit=ui.place(CreateFrame("EditBox",nil,box),box,inset,0,w-2*inset,32)
    edit:SetAutoFocus(false)
    ui.inputFont(edit)
    edit:SetScript("OnEditFocusGained",function() border:SetColorTexture(unpack(mint)) end)
    edit:SetScript("OnEditFocusLost",function() border:SetColorTexture(unpack(ui.line)) end)
    edit:SetScript("OnHide",function() edit:ClearFocus() end)
    edit:SetScript("OnEnterPressed",function() edit:ClearFocus() end)
    edit:SetScript("OnEscapePressed",function() edit:ClearFocus() end)
    return edit,box
end

function addon.NewStatistics(d)
    local s=setmetatable({dashboard=d,period=0},Statistics)
    local f=ui.place(CreateFrame("Frame",nil,d.frame),d.frame,158,0,838,618)
    f:Hide()
    s.frame=f
    f:SetScript("OnHide",function() s.session=nil end)
    f:SetScript("OnUpdate",function() s:Update() end)
    local search,box=input(f,528,10,252,31)
    if search.SetMaxLetters then search:SetMaxLetters(80) end
    s.search=search
    ui.icon(box,"search",8,8,16,muted)
    s.placeholder=label(box,31,0,190,32,13,"Search dungeons or bosses",muted)
    s.clear=ui.button(box,222,1,29,30,"",function() search:SetText("") search:ClearFocus() end)
    ui.icon(s.clear,"close",8,8,14,muted)
    search:SetScript("OnTextChanged",function() if s.report then s:Filter() end end)
    s.scope=label(f,0,583,389,34,12,"",muted)
    s.note=label(f,390,583,448,34,12,"",muted,"RIGHT")
    s.dates=ui.place(CreateFrame("Frame",nil,f),f,0,583,389,34)
    label(s.dates,0,0,36,32,12,"From",muted)
    s.first=input(s.dates,38,0,145,8)
    label(s.dates,191,0,22,32,12,"To",muted)
    s.last=input(s.dates,215,0,145,8)
    for _,edit in ipairs({s.first,s.last}) do
        if edit.SetMaxLetters then edit:SetMaxLetters(16) end
        edit:SetScript("OnTextChanged",function(_,user)
            if user then s:Refresh() end
        end)
    end
    makeList(s)
    makeDetail(s)
    s.blank=card(f,387,105,451,472)
    label(s.blank,16,168,419,64,14,"Select a dungeon to see its boss kills.",muted,"CENTER")
    return s
end

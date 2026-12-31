local _,addon = ...
local ui,R = addon.Graphite,addon.Rivals
local kit = ui.dashboard
local label,money,clock = kit.label,kit.money,addon.PanelClock
local mint,muted,white,loss = ui.mint,ui.muted,{.96,.97,.99},{1,.56,.47}
local selected,indigo = {.15,.24,.23},{.62,.68,.91}
local View = {}
View.__index = View

local function signed(n)
    return (n > 0 and "+" or "")..money(n)
end

local function action(f,x,y,w,text,fn,style)
    return ui.action(ui.button(f,x,y,w,32,text,fn),style)
end

-- Keep the rows and scrollbar alive when switching records or scrolling.
local function grid(parent,x,y,w,height,limit,columns)
    local f = ui.place(CreateFrame("Frame",nil,parent),parent,x,y,w,height*limit)
    local rail = ui.rect(f,w-3,0,3,height*limit,ui.line,"BORDER")
    local thumb = ui.rect(f,w-3,0,3,height*limit,mint,"ARTWORK")
    f.rows,f.data,f.offset = {},{},0
    function f:Paint()
        local n = #self.data
        self.offset = math.max(0,math.min(self.offset,n-limit))
        rail:SetShown(n>limit)
        thumb:SetShown(n>limit)
        if n>limit then
            local size = math.max(18,height*limit*limit/n)
            ui.place(thumb,self,w-3,(height*limit-size)*self.offset/(n-limit),3,size)
        end
        for i,b in ipairs(self.rows) do
            local item = self.data[i+self.offset]
            b:SetShown(item ~= nil)
            if item then
                b.item = item
                if b.paintScene then b.paintScene(item[1]) end
                b.tip,b.note = item.tip,item.note
                b.fill:SetColorTexture(unpack(item.active and selected or i%2==1 and ui.surface or ui.bar))
                b.stripe:SetShown(item.active or false)
                b.icon:SetShown(item.icon ~= nil)
                if item.icon then b.icon:SetTexture(item.icon) end
                for j,col in ipairs(columns) do
                    local t = b.fields[j]
                    ui.fit(t,col[5],item[j] or "")
                    t:SetTextColor(unpack(item.colors and item.colors[j] or col[7] or white))
                end
                if b.paintBars then b.paintBars(item) end
            end
        end
    end
    function f:Fill(rows,key,focus)
        if key ~= self.key then self.offset = focus and math.max(0,focus-limit) or 0 end
        self.key,self.data = key,rows
        self:Paint()
    end
    kit.wheel(f,function(step) f.offset = f.offset+step f:Paint() end)
    for i=1,limit do
        local b = ui.button(f,0,(i-1)*height,w-8,height-2,"",function(row)
            if row.item.click then row.item.click() end
        end)
        kit.tooltip(b)
        b.fields = {}
        b.fill = ui.rect(b,0,0,w-8,height-2,ui.bar)
        b.stripe = ui.rect(b,0,0,2,height-2,mint,"BORDER")
        b.icon = ui.place(b:CreateTexture(nil,"ARTWORK"),b,9,(height-28)/2,26,26)
        for j,c in ipairs(columns) do
            b.fields[j] = label(b,c[1],c[2],c[3],c[4],c[5],"",c[7],c[6],c[8])
        end
        f.rows[i] = b
    end
    return f
end

local function picker(v,f,x,y,w,choose)
    local b = action(f,x,y,w,"",function(self)
        local m = v.menu
        local close = m:IsShown() and m.owner == self
        m:Hide()
        if close or #self.list == 0 then return end
        m.owner = self
        self:SetOpen(true)
        local h = math.min(8,#self.list)*32+8
        ui.place(m,f,x,y+34,w,h)
        ui.place(m.edge,m,0,0,w,h)
        ui.place(m.grid,m,4,4,w-1,h-8)
        local rows,focus = {},1
        for i,item in ipairs(self.list) do
            if item == self.value then focus = i end
            rows[i] = {item,active=item==self.value,click=function()
                m:Hide()
                v.confirm,v.notice = nil,nil
                choose(item)
                v:Refresh()
            end}
        end
        m:Show()
        m.grid:Fill(rows,rows,focus)
    end,"filter")
    b.arrow = ui.icon(b,"down",w-24,9,14,muted)
    ui.place(b.caption,b,4,0,w-30,32)
    function b:Set(value,list)
        self.value,self.list = value,list
        ui.fit(self.caption,13,value or "None available")
    end
    return b
end

function View:Go(page)
    self.page,self.confirm,self.notice = page,nil,nil
    self:Refresh()
end

function View:Changed()
    self.confirm = nil
    self:Refresh()
end

function View:ItemReady(id)
    if self.prices[id] == false then
        self.prices[id] = nil
        self:Changed()
    end
end

function View:Refresh()
    local d = self.dashboard
    self.menu:Hide()
    if self.db ~= d.db then
        self.db,self.page,self.prices,self.scope = d.db,"Standings",{},"Guild"
        self.mode,self.period,self.inspect,self.detail = "Market","This week","Loot","Loot"
        self.dungeon,self.rival,self.target,self.confirm,self.notice = nil,nil,nil,nil,nil
        self.hourly = true
    end
    local c = d.controller
    local week = R.Week(GetServerTime()) - (self.period == "Last week" and 1 or 0)
    local entries = R.Entries(c,self.scope)
    local board = R.Board(entries,week,self.mode,self.prices,function(id) return R.Price(c,id) end)
    self.board = board
    local group = board.byName[self.dungeon] or board.list[1]
    local names = {}
    for i,g in ipairs(board.list) do names[i] = g.name end
    self.dungeon = group and group.name
    self.scopeButton:Set(self.scope,{"Guild","Party","Friends"})
    self.periodButton:Set(self.period,{"This week","Last week"})
    self.modeButton:Set(self.mode,{"Market","Vendor"})
    self.dungeonButton:Set(self.dungeon,names)
    self.dungeonButton:SetShown(self.page ~= "Dungeon chase" and group ~= nil)
    local status = "Manual sharing   ·   Solo   ·   30 min minimum   ·   Monday UTC   ·   "..(self.mode == "Vendor" and "Vendor prices" or "Your market prices")
    if board.pending > 0 then status = status.."   ·   "..board.pending.." awaiting prices" end
    if board.summaries > 0 then status = status.."   ·   Summaries on Vendor" end
    ui.fit(self.status,12,status)
    self.group = group
    for name,b in pairs(self.tabs) do b:Select(name == self.page) end
    for name,f in pairs(self.pages) do f:SetShown(name == self.page) end
    local chosen = group and (group.best[self.rival] or group.other or group.me)
    if group and self.page=="Head-to-head" and chosen==group.me then chosen=group.other end
    self.rival = chosen and chosen.name
    if self.page == "Standings" then self:Standings(group,chosen)
    elseif self.page == "Dungeon chase" then self:Chase(group)
    elseif self.page == "Head-to-head" then self:Compare(group,chosen)
    elseif self.page == "Sharing" then self:Sharing(group)
    else self:Prices(group,chosen) end
end

local function makeStandings(v,f)
    local left = kit.card(f,0,0,326,495)
    left.heading = label(left,14,7,208,32,16,"",white,nil,true)
    label(left,223,7,86,32,12,"GOLD / H",muted,"RIGHT")
    v.records = grid(left,12,43,310,59,6,{
        {4,0,31,56,15,"CENTER",mint,true},{39,4,145,25,15,nil,white,true},
        {39,28,155,22,12,nil,muted},{184,4,108,25,15,"RIGHT",white,true},{189,28,103,22,12,"RIGHT",muted}})
    ui.rect(left,14,414,298,1,ui.line)
    left.gap = label(left,14,420,298,28,14,"",mint)
    left.hint = label(left,14,449,298,28,13,"",muted)
    local right = kit.card(f,338,0,500,495)
    right.heading = label(right,14,7,310,32,17,"",white,nil,true)
    right.rank = label(right,320,7,166,32,13,"",mint,"RIGHT")
    ui.rect(right,14,44,472,67,ui.surface)
    right.metrics = {}
    for i,title in ipairs({"GOLD / H","DURATION","RUNS","KILLS"}) do
        local x = 25+(i-1)*118
        label(right,x,50,106,22,12,title,i==1 and mint or muted)
        right.metrics[i] = label(right,x,72,106,30,17,"",white,nil,true)
    end
    right.tabs = {}
    for i,title in ipairs({"Loot","Runs"}) do
        right.tabs[title] = kit.tab(right,14+(i-1)*84,120,84,31,title,function() v.inspect=title v:Refresh() end)
    end
    right.total = label(right,185,120,300,31,13,"",mint,"RIGHT")
    v.details = grid(right,14,159,480,45,6,{
        {43,0,220,43,14,nil,white,true},{268,0,74,43,13,"RIGHT",muted},{344,0,117,43,14,"RIGHT"}})
    right.message = label(right,14,246,472,35,14,"",muted,"CENTER")
    right.chase = action(right,14,447,156,"Dungeon chase",function() v:Go("Dungeon chase") end)
    v.compare = action(right,317,447,168,"Head-to-head",function() v:Go("Head-to-head") end,"primary")
    v.left,v.right = left,right
end

function View:Standings(g,s)
    local rows = {}
    local l,r = self.left,self.right
    l.heading:SetText(self.scope.." records")
    for i,p in ipairs(g and g.rows or {}) do
        local e = p.entry
        rows[i] = {"#"..p.rank,p.name..(e.mine and "  ·  You" or ""),clock(e.seconds).."  ·  "..e.count.." runs",
            money(p.rate),e.mine and "Local" or e.summary and "Summary" or "Detailed",
            active=s==p,colors={[2]=e.mine and mint or white},
            click=function() self.rival=p.name self:Refresh() end}
    end
    self.records:Fill(rows,g and g.name or "")
    local me = g and g.me
    l.gap:SetText(me and (me.rank==1 and "Your record leads" or "Gap to first    "..money(g.first.rate-me.rate).." / h") or "No qualifying attempt yet")
    l.hint:SetText(self.scope=="Friends" and "Only online character friends." or "Local records stay private until sent.")
    r.heading:SetText(s and s.name or "Start a solo dungeon session")
    r.rank:SetText(s and "#"..s.rank or "")
    local e = s and s.entry
    local stats = s and {money(s.rate),clock(e.seconds),e.count,e.kills} or {}
    for i,t in ipairs(r.metrics) do ui.fit(t,17,tostring(stats[i] or "—")) end
    for title,b in pairs(r.tabs) do b:Select(self.inspect==title) end
    r.total:SetText(s and "Total   "..money(s.total) or "")
    local message = "Start inside a dungeon. Stay solo for 30 minutes, then stop."
    if self.board.pending > 0 then message = "Loading item prices. Check Prices for details."
    elseif self.board.summaries > 0 then message = "Switch to Vendor to see summary records." end
    r.message:SetText(not e and message or e.summary and "This player shared a summary only." or "")
    local details = {}
    if e and e.items then
        if self.inspect == "Loot" then
            for i,t in ipairs(R.Items(s,nil,self.prices,self.mode)) do
                details[i] = {t.price.name,"×"..t.a,money(t.a*t.unit),icon=t.price.icon,tip=t.price.name,note=money(t.unit).." per item"}
            end
            table.insert(details,{"Coins","",money(e.coins)})
        else
            for i,duration in ipairs(e.runs) do details[i] = {"Run "..i,"",clock(duration)} end
        end
    end
    self.details:Fill(details,self.inspect..(self.rival or "")..(self.dungeon or ""))
    self.compare:SetShown(me ~= nil and s ~= me)
end

-- Two columns of 256 x 80 illustrations, in scripts/banners.py order.
-- Unknown and localized names get the mountain pass, never a random dungeon.
local scenes = {
    ["Blackrock Depths"]=1, ["Blackrock Spire"]=1, ["Lower Blackrock Spire"]=1, ["Upper Blackrock Spire"]=1,
    ["Maraudon"]=2, ["Shadowfang Keep"]=3, ["Sunken Temple"]=4, ["The Temple of Atal'Hakkar"]=4,
    ["Temple of Atal'Hakkar"]=4, ["Zul'Farrak"]=5, ["Dire Maul"]=6, ["The Deadmines"]=7,
    ["Deadmines"]=7, ["Scarlet Monastery"]=8, ["Stratholme"]=9, ["Wailing Caverns"]=10,
    ["Scholomance"]=11,
}
local function landscape(b)
    local art = ui.place(b:CreateTexture(nil,"ARTWORK"),b,3,0,226,70)
    art:SetTexture("Interface\\AddOns\\LootFlow\\Media\\Dungeons.tga")
    b.banner = art
    local last
    function b.paintScene(name)
        local scene = scenes[name] or 0
        if scene == last then return end
        last = scene
        local x,y = scene%2*256,math.floor(scene/2)*80
        -- Inset the crop to keep adjacent scenes out of the filtered edges.
        art:SetTexCoord((x+1)/512,(x+255)/512,(y+1)/512,(y+79)/512)
    end
end

local function makeChase(v,f)
    for i,c in ipairs({{"DUNGEON",14},{"RANK",245},{"YOUR GOLD / H",366},{"LEADER",538},{"GAP / H",701}}) do
        label(f,c[2],0,123,30,12,c[1],muted,i>2 and "RIGHT" or "LEFT")
    end
    v.chase = grid(f,0,36,846,72,5,{
        {14,39,207,30,16,nil,white,true},{245,0,95,70,16,nil,mint,true},
        {349,8,140,28,16,"RIGHT",white,true},{349,35,140,23,12,"RIGHT",muted},
        {521,8,140,28,16,"RIGHT",white,true},{521,35,140,23,12,"RIGHT",muted},
        {685,0,139,70,16,"RIGHT",mint,true}})
    for _,b in ipairs(v.chase.rows) do landscape(b) end
    local box = kit.card(f,0,414,838,81)
    v.targetName = label(box,15,7,456,30,16,"",white,nil,true)
    v.goal = label(box,15,38,456,28,13,"",muted)
    action(box,488,24,138,"Standings",function() v:Go("Standings") end)
    v.challenge = action(box,638,24,184,"Compare",function()
        v.rival=v.group.other.name
        v:Go("Head-to-head")
    end,"primary")
end

function View:Chase(group)
    local rows,focus = {},1
    for i,g in ipairs(self.board.list) do
        local me,first = g.me,g.first
        if g == group then focus = i end
        rows[i] = {g.name,me and "#"..me.rank.." / "..#g.rows or "—",me and money(me.rate) or "—",
            me and me.entry.count.." runs" or "",first and money(first.rate) or "—",first and first.name or "",
            me and (me.rank==1 and "First" or money(first.rate-me.rate)) or "—",active=g==group,
            click=function() self.dungeon,self.rival=g.name,nil self:Refresh() end}
    end
    self.chase:Fill(rows,self.period..self.scope,focus)
    local me,other = group and group.me,group and group.other
    local goal = "Finish a qualifying session to set a target."
    if me and other then
        local gap = other.rate-me.rate
        goal = gap>0 and "To tie over 30 minutes, earn "..money(gap/2).." above your pace."
            or gap==0 and "You are tied for first." or "Your lead is "..money(-gap).." per hour."
        ui.fit(self.challenge.caption,13,"Compare "..other.name)
    elseif me then goal = "Your record is the first on this board." end
    self.challenge:SetShown(me~=nil and other~=nil)
    ui.fit(self.targetName,16,group and group.name or "Dungeon chase")
    ui.fit(self.goal,13,goal)
end

-- Every row uses a shared zero and scale. The two values sit directly
-- beside their bars and keep the same order even when colours look alike.
local plotX,plotWidth = 303,236
local function comparisonBars(b)
    b.bars,b.tracks = {},{}
    for j,color in ipairs({mint,indigo}) do
        local y = j==1 and 8 or 27
        b.tracks[j] = ui.rect(b,plotX,y,plotWidth,10,ui.line,"BORDER")
        b.bars[j] = ui.rect(b,plotX,y,plotWidth,10,color,"ARTWORK")
    end
    function b.paintBars(item)
        local values = item.bars
        local peak = math.max(values[1] or 0,values[2] or 0)
        for j,bar in ipairs(b.bars) do
            local value = values[j]
            b.tracks[j]:SetShown(value ~= nil)
            bar:SetShown((value or 0)>0)
            if value and value>0 then
                ui.place(bar,b,plotX,j==1 and 8 or 27,math.max(1,plotWidth*value/peak),10)
            end
        end
    end
end

local function makeCompare(v,f)
    local top = kit.card(f,0,0,838,114)
    v.opponent = picker(v,top,568,8,252,function(name) v.rival=name end)
    v.lead = label(top,284,24,270,62,17,"",mint,"CENTER",true)
    v.mine = label(top,18,8,252,32,15,"",mint,"CENTER",true)
    v.sides = {}
    for i,x in ipairs({18,568}) do
        v.sides[i] = {label(top,x,40,252,41,26,"",white,"CENTER",true),
            label(top,x,81,252,25,13,"",muted,"CENTER")}
    end
    v.compareTabs = {}
    for i,name in ipairs({"Overview","Loot","Runs","Breakdown","Total","Per hour"}) do
        local x = i<5 and (i-1)*106 or 626+(i-5)*106
        v.compareTabs[name] = kit.tab(f,x,124,106,32,name,function()
            if i>=5 then v.hourly=name=="Per hour" else v.detail=name end
            v:Refresh()
        end)
    end
    v.metric = label(f,12,164,276,25,13,"",muted)
    v.gapLabel = label(f,683,164,138,25,13,"",muted,"RIGHT")
    ui.rect(f,plotX,169,18,5,mint)
    ui.rect(f,plotX,178,18,5,ui.line)
    label(f,plotX+26,164,48,25,13,"You",mint)
    ui.rect(f,plotX+80,169,18,5,ui.line)
    ui.rect(f,plotX+80,178,18,5,indigo)
    v.opponentKey = label(f,plotX+106,164,256,25,13,"",indigo)
    v.duel = grid(f,0,193,846,47,5,{
        {44,0,246,45,14,nil,white,true},{548,3,121,20,13,"RIGHT",mint},{548,22,121,20,13,"RIGHT",indigo},
        {683,0,138,45,14,"RIGHT"}})
    for _,b in ipairs(v.duel.rows) do comparisonBars(b) end
    local box = kit.card(f,0,346,838,144)
    v.summary = box
    box.heading = label(box,16,6,620,28,16,"",mint,nil,true)
    box.unit = label(box,646,6,176,28,12,"",muted,"RIGHT")
    ui.rect(box,16,38,806,1,ui.line)
    box.labels,box.details = {},{}
    for i=1,3 do
        local y = 44+(i-1)*31
        box.labels[i] = label(box,16,y,154,29,13,"",muted)
        box.details[i] = label(box,178,y,644,29,14,"",white)
    end
    v.insight = label(f,12,440,810,40,14,"",mint)
end

local function timeGap(delta)
    if not delta then return "—" end
    if delta==0 then return "Tied" end
    local n = math.floor(math.abs(delta)+.5)
    local time = n==0 and "<1s" or n.."s"
    if n>=3600 then time = clock(n)
    elseif n>=60 then time = math.floor(n/60).."m"..(n%60>0 and " "..(n%60).."s" or "") end
    return time..(delta<0 and " faster" or " slower")
end

local function runInsight(a,b)
    local count,delta = R.MatchedRuns(a.runs,b.runs)
    if count==0 then return "No matched runs." end
    if count==1 then
        return delta==0 and "You tied on the only matched run." or "You were "..timeGap(delta).." on the only matched run."
    end
    local scope = count.." matched runs"
    if delta==0 then return "Same average time across "..scope.."." end
    return "You averaged "..timeGap(delta).." across "..scope.."."
end

local function lootInsight(top,gap,hourly)
    if not top then return "No items recorded." end
    if math.abs(top.gap)<.5 then return "Both players earned the same value from each item." end
    local value = money(math.abs(top.gap))..(hourly and " / h" or "")
    local text = top.price.name.."   ·   "..value..(top.gap>0 and " more" or " less")
    local share = R.GapShare(top.gap,gap)
    if share and share>0 then
        text = text.."   ·   "..share.."% of the "..(hourly and "hourly" or "total").." gap"
    end
    return text
end

local function showSummary(box,title,unit,lines)
    box:Show()
    box.heading:SetText(title)
    box.unit:SetText(unit)
    for i,line in ipairs(lines) do
        box.labels[i]:SetText(line[1])
        ui.fit(box.details[i],14,line[2])
    end
end

local function mainDifference(a,b,byItems,share,hourly)
    local gap = a.gross-b.gross
    if gap==0 then
        return math.abs(a.coins-b.coins)<.5 and "Coins and item value are tied." or "Coins and item value cancel out for a tie."
    end
    local source = byItems and "Item value" or "Looted gold"
    if not share then
        return byItems and "Coins offset part of the item value gap." or "Items offset part of the coin gap."
    end
    return source.." accounts for "..share.."% of the "..money(math.abs(gap))..(hourly and " hourly" or " total").." gap."
end

function View:Compare(g,s)
    local me = g and g.me
    local options = {}
    for _,p in ipairs(g and g.rows or {}) do if p~=me then table.insert(options,p.name) end end
    self.opponent:Set(s and s.name,options)
    self.mine:SetText(me and me.name.."  ·  You" or "You")
    local both = me and s
    local gap = both and me.rate-s.rate
    ui.fit(self.lead,17,both and (gap==0 and "Tied" or (gap>0 and "You lead   " or "Behind   ")..money(math.abs(gap)).." / h") or "Waiting for records")
    for i,side in ipairs(self.sides) do
        local p = me
        if i==2 then p=s end
        ui.fit(side[1],26,p and money(p.rate).." / h" or "—")
        side[2]:SetText(p and clock(p.entry.seconds).."  ·  "..p.entry.count..(p.entry.count==1 and " run" or " runs") or "")
    end
    local page = self.detail
    local hourly = self.hourly and page~="Runs"
    for name,b in pairs(self.compareTabs) do
        local unit = name=="Total" or name=="Per hour"
        b:SetShown(not unit or page~="Runs")
        b:Select(name==page or name==(hourly and "Per hour" or "Total"))
    end
    local suffix = hourly and " / h" or ""
    self.metric:SetText((page=="Loot" and "Items" or page)..suffix)
    self.gapLabel:SetText(page=="Runs" and "Time gap" or (page=="Loot" and "Gold gap" or "Your gap")..suffix)
    ui.fit(self.opponentKey,13,s and s.name or "Opponent")
    local rows = {}
    local function row(name,a,b,fmt,diff,icon)
        local left,right = fmt(a),fmt(b)
        local change = a and b and (a-b) or 0
        if page=="Runs" then change = -change end
        table.insert(rows,{name,left,right,diff or "",icon=icon,bars={a,b},
            colors={[4]=change>0 and mint or change<0 and loss or muted}})
    end
    self.summary:Hide()
    local hint = "You need a qualifying record and a rival in the same dungeon."
    if both then
        local a,b = me.entry,s.entry
        local function number(n) return string.format(hourly and "%.1f" or "%.0f",n) end
        local function metric(name,x,y)
            x,y = x*(hourly and 3600/a.seconds or 1),y*(hourly and 3600/b.seconds or 1)
            row(name,x,y,number,number(x-y))
        end
        local function amount(name,x,y) row(name,x,y,money,signed(x-y)) end
        if page=="Overview" then
            amount("Gross value",hourly and me.rate or me.total,hourly and s.rate or s.total)
            metric("Kills",a.kills,b.kills)
            metric("Runs",a.count,b.count)
            local function pair(x,y) return "You   "..x.."     ·     "..s.name.."   "..y end
            showSummary(self.summary,"Session pace","PER RUN",{
                {"Average gross",pair(money(me.total/a.count),money(s.total/b.count))},
                {"Average time",pair(clock(math.floor(a.seconds/a.count+.5)),clock(math.floor(b.seconds/b.count+.5)))},
                {"Session clock","Includes time between runs. Rankings always use gold per hour."},
            })
        elseif b.summary then hint = "Summary only. This player kept loot, splits and earnings details private."
        elseif page=="Breakdown" then
            local x,y,byItems,share = R.Breakdown(me,s,hourly)
            amount("Coins",x.coins,y.coins)
            amount("Items",x.items,y.items)
            amount("Gross value",x.gross,y.gross)
            local top = R.Items(me,s,self.prices,self.mode,hourly)[1]
            showSummary(self.summary,"What's driving the difference?",hourly and "PER HOUR" or "TOTAL",{
                {"Earnings",mainDifference(x,y,byItems,share,hourly)},
                {"Largest loot gap",lootInsight(top,x.gross-y.gross,hourly)},
                {"Run pace",runInsight(a,b)},
            })
        elseif page=="Runs" then
            for i=1,math.max(#a.runs,#b.runs) do
                local x,y = a.runs[i],b.runs[i]
                row("Run "..i,x,y,clock,timeGap(x and y and x-y))
            end
            hint = runInsight(a,b)
        else
            local items = R.Items(me,s,self.prices,self.mode,hourly)
            for _,t in ipairs(items) do row(t.price.name,t.a,t.b,number,signed(t.gap),t.price.icon) end
            hint = lootInsight(items[1],hourly and gap or me.total-s.total,hourly)
            if items[1] and math.abs(items[1].gap)>=.5 then hint = "Largest loot gap    "..hint end
        end
    end
    self.duel:Fill(rows,page..(self.dungeon or "")..(s and s.name or ""))
    self.insight:SetShown(not self.summary:IsShown())
    ui.fit(self.insight,14,self.summary:IsShown() and "" or hint)
end

local function makePrices(v,f)
    local box = kit.card(f,0,0,838,495)
    label(box,16,9,690,32,17,"Price index",mint,nil,true)
    label(box,16,45,806,24,13,"Market uses your TSM Market quotes, then Auctionator, then vendor. Gear always uses vendor.",white)
    label(box,16,71,806,24,13,"Everyone on your screen uses the same quotes. Another player's market view can differ.",muted)
    label(box,16,97,806,24,13,"Gross value includes coins. Personal prices, item overrides and expenses never change rank.",muted)
    label(box,16,136,760,26,12,"ITEMS IN THIS DUNGEON",mint)
    v.index = grid(box,14,166,818,43,7,{{44,0,405,41,14},{455,0,175,41,13,"RIGHT",muted},{645,0,150,41,14,"RIGHT"}})
    action(box,658,10,165,"Refresh prices",function() v.prices={} v:Refresh() end)
end

function View:Prices(g)
    local seen,rows = {},{}
    for _,s in ipairs(g and g.rows or {}) do
        for id in pairs(s.entry.items or {}) do
            if not seen[id] then
                local p = self.prices[id]
                local vendor = self.mode=="Vendor"
                table.insert(rows,{p.name,vendor and "Vendor" or p.source,money(vendor and p.vendor or p.market),icon=p.icon})
                seen[id] = true
            end
        end
    end
    for id,p in pairs(self.prices) do
        if p==false then table.insert(rows,{"Item "..id,"Awaiting item data","—"}) end
    end
    table.sort(rows,function(a,b) return a[1]<b[1] end)
    self.index:Fill(rows,self.dungeon)
end

local function makeSharing(v,f)
    local box = kit.card(f,0,0,838,495)
    label(box,18,14,790,32,18,"Private by default",mint,nil,true)
    label(box,18,52,790,26,14,"Choose one record and audience. New attempts are never sent automatically.",white)
    label(box,18,80,790,26,13,"Guild and Party send to the entire channel. Friends sends to one online character friend.",muted)
    v.recipient = picker(v,box,564,114,252,function(name) v.target=name end)
    v.shareHeading = label(box,18,114,540,32,15,"",mint,nil,true)
    ui.rect(box,18,160,798,1,ui.line)
    label(box,18,171,790,27,13,"Summary includes your name, dungeon, week, duration, kills, run count and vendor value.",white)
    label(box,18,199,790,27,13,"Detailed includes coins, item IDs, quantities and run times so others can price your loot.",white)
    label(box,18,227,790,27,13,"A new share replaces your previous record for that dungeon and week on receiving clients.",muted)
    v.shareStatus = label(box,18,263,797,32,15,"",mint)
    v.sendButtons = {}
    for i,level in ipairs({"Summary","Detailed","Withdraw"}) do
        v.sendButtons[level] = action(box,18+(i-1)*205,302,194,level,function()
            if v.db~=v.dashboard.controller.history.db then return end
            v.confirm,v.notice = level,nil
            v:Sharing(v.group)
        end,level=="Withdraw" and "destructive" or "secondary")
    end
    v.send = action(box,428,302,388,"Confirm",function()
        if not v.confirm or v.db~=v.dashboard.controller.history.db then return end
        local level = v.confirm
        v.confirm = nil
        local c = v.dashboard.controller
        local name = v.scope=="Friends" and v.target or nil
        v.notice = R.Send(c,v.scope,name,level,v.group and v.group.me)
        if c.exchange.busy then v.notice=nil end
        v:Refresh()
    end,"primary")
    v.cancel = action(box,18,302,155,"Cancel",function() v:Changed() end)
    ui.rect(box,18,357,798,1,ui.line)
    label(box,18,370,798,25,13,"Withdraw requests removal of all your records from this audience. Offline or saved copies may remain.",muted)
    label(box,18,398,798,25,13,"Received records last until reload or logout. These are friendly comparisons. Reports are self-submitted.",muted)
    label(box,18,426,798,25,13,"Only use Detailed if you are comfortable sharing the full item list with everyone in the audience.",muted)
end

function View:Sharing(group)
    local c = self.dashboard.controller
    local friends = self.scope=="Friends"
    local names = friends and R.Friends() or {}
    self.recipient:SetShown(friends)
    self.recipient:Set(self.target or "Choose a friend",names)
    local me = group and group.me
    local audience = friends and (self.target or "a friend") or self.scope
    local ready = (not friends or self.target~=nil) and c.exchange.ready and self.db==c.history.db and not c.exchange.busy
    local text = audience.."   ·   "..(me and group.name.."   ·   "..money(me.rate).." / h" or "No eligible record")
    ui.fit(self.shareHeading,15,text)
    local hint = self.notice or c.exchange.status or (self.mode=="Vendor" and "Choose a sharing level to review before sending." or "Switch to Vendor for summary sharing.")
    if not c.exchange.ready then hint="Addon messaging unavailable." end
    if self.db~=c.history.db then hint="Sample only. Sharing is disabled." end
    if self.confirm then
        local verb = self.confirm=="Withdraw" and "Request withdrawal from " or "Send "..self.confirm.." to "
        ui.fit(self.send.caption,13,verb..audience)
        hint = self.confirm=="Withdraw" and "This covers all dungeons and weeks." or "Review the audience above. Sending is a one-time action."
    end
    ui.fit(self.shareStatus,14,hint)
    for level,b in pairs(self.sendButtons) do
        local enabled = ready and (level=="Withdraw" or (me~=nil and (level=="Detailed" or self.mode=="Vendor")))
        b:SetEnabled(enabled)
        b:SetAlpha(enabled and 1 or .42)
        b:SetShown(not self.confirm)
    end
    self.send:SetShown(self.confirm~=nil)
    self.cancel:SetShown(self.confirm~=nil)
end

function addon.NewRivals(d)
    local f = ui.place(CreateFrame("Frame",nil,d.frame),d.frame,158,0,838,636)
    local v = setmetatable({frame=f,dashboard=d,tabs={},pages={}},View)
    local menu = CreateFrame("Frame",nil,f)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    menu.edge = ui.framed(menu,0,0,252,32,ui.line,ui.surface)
    menu.grid = grid(menu,4,4,251,32,8,{{8,0,225,30,13,"CENTER"}})
    menu:SetScript("OnHide",function() if menu.owner then menu.owner:SetOpen(false) end end)
    menu:Hide()
    v.menu = menu
    f:SetScript("OnHide",function() menu:Hide() v.confirm=nil end)
    d.frame:HookScript("OnHide",function() menu:Hide() v.confirm=nil end)
    d.frame:HookScript("OnMouseDown",function() menu:Hide() end)
    v.scopeButton = picker(v,f,0,10,252,function(x) v.scope,v.rival,v.target=x,nil,nil end)
    v.periodButton = picker(v,f,264,10,252,function(x) v.period=x end)
    v.modeButton = picker(v,f,528,10,252,function(x) v.mode=x end)
    v.dungeonButton = picker(v,f,586,62,252,function(x) v.dungeon,v.rival=x,nil end)
    local builders = {makeStandings,makeChase,makeCompare,makePrices,makeSharing}
    for i,name in ipairs({"Standings","Dungeon chase","Head-to-head","Prices","Sharing"}) do
        local x = ({86,182,304,419,495})[i]
        local w = ({96,122,115,76,80})[i]
        v.tabs[name] = kit.tab(f,x,62,w,32,name,function() v:Go(name) end)
        local page = ui.place(CreateFrame("Frame",nil,f),f,0,106,838,495)
        v.pages[name] = page
        builders[i](v,page)
    end
    v.status = label(f,0,603,838,32,12,"",muted)
    return v
end

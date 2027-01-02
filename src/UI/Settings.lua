local _, addon = ...
local ui = addon.Graphite
local label, tab, card = ui.dashboard.label, ui.dashboard.tab, ui.dashboard.card
local place, rect, mint, muted = ui.place, ui.rect, ui.mint, ui.muted
local Settings = {}
Settings.__index = Settings

local function frame(parent,x,y,w,h)
    return place(CreateFrame("Frame",nil,parent),parent,x,y,w,h)
end

local function action(parent,x,y,w,text,fn,primary)
    return ui.action(ui.button(parent,x,y,w,32,text,fn),primary and "primary" or "secondary")
end

local function option(parent,x,y,w,text,fn)
    return ui.option(ui.button(parent,x,y,w,32,text,fn))
end

local function heading(parent,y,title)
    label(parent,16,y,parent:GetWidth()-32,25,12,title,mint,nil,true)
    rect(parent,16,y+27,parent:GetWidth()-32,1,ui.line,"BORDER")
end

local function note(parent,y,text)
    return label(parent,16,y,parent:GetWidth()-32,24,12,text,muted)
end

-- Fixed time and quotes make different layout and pricing choices comparable.
local drops = {
    {10634,"Mindseye Circle",1,3,8399,201099,133352,4},
    {15416,"Black Dragonscale",5,1,1000,21600,134309},
    {8170,"Rugged Leather",35,1,500,1300,134251},
    {4304,"Thick Leather",45,1,300,480,134257},
    {14047,"Runecloth",18,1,400,640,132903},
    {8150,"Deeprock Salt",3,1,250,810,133849},
    {12662,"Demonic Rune",2,2,0,0,134417},
}

local function sample(c,opts,cost)
    local now = 0
    local s = addon.StartSession(function() return now end,"sample")
    s:Record("first","coins",270000)
    s:Record("firstKills","kills",73)
    now = 1120
    s:NextRun("sample")
    s:Record("coins","coins",50100)
    s:Record("kills","kills",72)
    s:SetExpense(1,cost*10000)
    for _,drop in ipairs(drops) do
        local id,name,n,q,v,m,icon,classID = unpack(drop)
        local tint = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        opts.items[id] = {name=name,icon=icon,color=tint and {tint.r,tint.g,tint.b}}
        local rule = c.pricing.items[id] or addon.InheritedRule(c,id,{quality=q,classID=classID})
        if id == 12662 and not c.pricing.items[id] then rule = {personal=100000} end
        s:Record(id,"loot",n,id,rule,{vendor=v,auctionator=m,tsmMin=m,
            tsmMarket=math.floor(m*1.05),tsmDisenchant=q==3 and 9650 or nil,fallback=v})
    end
    now = 2195
    return s
end

function ui.unlockSample(c,options)
    return sample(c,options,0)
end

local function preview(s)
    local f = s.frame
    local top = card(f,650,105,346,44)
    label(top,12,6,130,32,12,"LIVE PREVIEW",mint,nil,true)
    s.scene = tab(top,139,6,92,32,"Sample",function() s.game=false s:Refresh() end)
    s.world = tab(top,233,6,107,32,"See-through",function() s.game=true s:Refresh() end)
    local well = frame(f,650,149,346,459)
    s.top,s.well,s.bands = top,well,{}
    s.sceneArt = frame(well,0,0,346,459)
    for i=0,26 do
        local a = math.sin(i/26*math.pi)
        s.bands[i] = rect(s.sceneArt,0,i*17,346,17,{.075+a*.09,.14+a*.15,.16+a*.12})
    end
    -- Give Bar its normal screen width before fitting the rendered frame.
    s.stage = frame(well,0,0,UIParent:GetWidth(),UIParent:GetHeight())
    s.tracker = addon.NewPanel(s.stage,{items={},layout={},zone="Sunken Temple",
        hourly="3 / 5",entries24h="2",nextSeconds=1019},nil)
    s.shield = frame(well,0,0,346,459)
    s.shield:EnableMouse(true)
    if s.shield.SetFrameLevel then s.shield:SetFrameLevel(well:GetFrameLevel()+20) end
    s.hidden = label(s.shield,10,205,326,36,15,"Tracker hidden",mint,"CENTER")
    s.caption = label(f,650,609,346,23,11,"",muted,"CENTER")
end

function Settings:Preview()
    local p,live = self.tracker,self.c.panel
    local layout = ui.copyLayout(live.layout)
    local mode = layout.mode
    local wide = mode=="bar"
    local w,h = wide and 838 or 346,wide and 166 or 459
    local x,y = 996-w,608-h
    local back = self.d.surround
    back[4]:SetSize(838,y)
    back[5]:SetShown(not wide)
    place(self.well,self.frame,x,y,w,h)
    place(self.top,self.frame,x,y-44,346,44)
    self.sceneArt:SetSize(w,h)
    for i,band in pairs(self.bands) do
        place(band,self.sceneArt,0,math.floor(i*h/27),w,math.ceil(h/27))
    end
    self.shield:SetSize(w,h)
    place(self.hidden,self.shield,10,h/2-18,w-20,36)
    self.scene:Select(not self.game)
    self.world:Select(self.game)
    self.sceneArt:SetShown(not self.game)
    local visible = self.showHighlights or live.frame:IsShown()
    self.hidden:SetShown(not visible)
    self.stage:SetShown(visible)
    p.layout, p.closed = layout,live.closed
    if p.bar then p.bar.cfg = layout.segments or ui.barDefaults() end
    p.options.personal,p.options.expenses = self.c.options.personal,self.c.options.expenses
    p:SetLayout(mode)
    p:SetRows(live.count)
    p:SetSession(sample(self.c,p.options,self.sampleCost))
    local f = p.frame
    f:SetClampedToScreen(false)
    f:SetScript("OnUpdate",nil)
    local padding = self.showHighlights and 38 or 20
    local extra = self.showHighlights and 38 or 0
    local scale = math.min(f:GetScale(),(w-padding)/f:GetWidth(),(h-padding-extra)/f:GetHeight())
    ui.setScale(f,scale)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT",self.stage,"TOPLEFT",(w/scale-f:GetWidth())/2,-((h+extra)/scale-f:GetHeight())/2)
    self.caption:SetText("Sunken Temple   ·   Sample loot and prices   ·   "..math.floor(scale*100+.5).."%")
end

local function preference(s,f,y,key,title)
    s.toggles[key] = option(f,15,y,446,title,function()
        local c = s.c
        if c.pricingLocked or (key=="askStart" and c.options.autoStart) then return end
        c.options[key] = not c.options[key]
        c.pricing[key] = c.options[key]
        if c.options.autoStart or not c.options.askStart then c:DismissPrompt() end
        c.panel:Refresh()
        s:Refresh()
    end)
end

local function summary(f,title,rows,height)
    local box = card(f,492,0,346,height or 503)
    heading(box,12,title)
    local fields = {}
    for i,name in ipairs(rows) do
        local y = 52+(i-1)*80
        label(box,16,y,314,24,13,name,muted)
        fields[i] = label(box,16,y+24,314,32,17,"",mint,nil,true)
    end
    return fields
end

local function characterOption(s,f,y,key,title)
    s[key] = option(f,15,y,446,title,function()
        local p = s.c.panel
        local layout = p.options.layout
        if layout[key]~=nil and type(layout[key])~="boolean" then return end
        if key=="lockoutAlert" then
            -- Skip any expiry since the last timer tick while muted.
            if layout[key]==false then s.c:CheckLockouts() end
        else
            p:DismissConfirmation()
        end
        layout[key] = layout[key]==false
        s:Refresh()
    end)
end

local function tracking(s,f)
    s.rules = summary(f,"CURRENT SETTINGS",{"Dungeon entry","Personal value in live totals","Expense deductions"},280)
    local help = card(f,492,296,346,207)
    heading(help,8,"UPDATES  ·  ACCOUNT")
    s.updates = option(help,15,44,316,"Update notices and version sharing",function()
        s.c.updates:Toggle()
        s:Refresh()
    end)
    note(help,80,"Shares only your version with group and guild.")
    note(help,102,"Only you see the chat notice.")
    heading(help,132,"AFTER A SESSION")
    note(help,166,"Stop saves results. Clear keeps your history.")
    heading(f,12,"INSTANCE ENTRY")
    preference(s,f,48,"autoStart","Start automatically on dungeon entry")
    preference(s,f,85,"askStart","Ask before starting a session")
    note(f,119,"Manual start is the default. Auto-start skips the prompt.")
    characterOption(s,f,148,"lockoutAlert","Show a chat alert when an hourly lockout expires")
    heading(f,198,"LIVE TOTALS")
    preference(s,f,236,"personal","Include personal value in gold and GOLD / H")
    note(f,272,"Personal values stay separate from recorded earnings.")
    heading(f,314,"TRACKER CONFIRMATIONS")
    characterOption(s,f,352,"confirmStop","Ask before stopping a session")
    characterOption(s,f,394,"confirmNextRun","Ask before manually starting the next run")
    note(f,438,"Character-specific settings. Automatic runs are unaffected.")
end

local function step(s,f,y,key,title,min,max,delta)
    label(f,16,y,223,32,14,title)
    s[key] = label(f,311,y,106,32,14,"",mint,"CENTER",true)
    local function adjust(n)
        local p = s.c.panel
        local layout,mode = p.layout,p.layout.mode
        if key == "costExample" then
            s.sampleCost = math.max(min,math.min(max,s.sampleCost+n))
        elseif key == "rows" then
            p:SetRows(p.count+n)
            layout.lootRows = p.count
        else
            layout.geometry = layout.geometry or {}
            local g = layout.geometry[mode] or {}
            layout.geometry[mode] = g
            g[key] = math.max(min,math.min(max,(g[key] or 100)+n))
            p:ApplyGeometry()
        end
        s:Refresh()
    end
    s[key.."Less"] = action(f,270,y,40,"−",function() adjust(-delta) end)
    s[key.."More"] = action(f,418,y,42,"+",function() adjust(delta) end)
end

local function fontPicker(s,f)
    local p = s.c.panel
    local menu = place(CreateFrame("Button",nil,f),f,-158,-105,1016,636)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetScript("OnClick",function() menu:Hide() end)
    menu:SetScript("OnUpdate",function()
        if IsMouseButtonDown and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
            and not menu:IsMouseOver() then menu:Hide() end
    end)
    menu:Hide()
    local box = frame(menu,240,149,288,296)
    ui.framed(box,0,0,288,296,ui.line,ui.surface)
    box:EnableMouse(true)
    local rows,limit = {},7
    local prev,nextPage
    local range = label(box,56,258,176,32,12,"",muted,"CENTER")
    local empty = label(box,6,117,276,32,13,"No matching fonts",muted,"CENTER")
    local field = frame(box,6,6,276,30)
    ui.framed(field,0,0,276,30,mint,ui.bar)
    ui.icon(field,"search",7,7,16,mint)
    local search = place(CreateFrame("EditBox",nil,field),field,29,0,239,30)
    s.fontSearch = search
    search:SetAutoFocus(false)
    search.fixedFace = true
    ui.inputFont(search)
    local hint = label(field,29,0,239,30,13,"Search fonts",muted)
    local function fill(offset)
        local count = #menu.list
        menu.offset = math.max(0,math.min(count-limit,offset))
        for i,b in ipairs(rows) do
            local item = menu.list[i+menu.offset]
            b:SetShown(item~=nil)
            if item then
                ui.fit(b.caption,13,item.name)
                b:Select(item.key==p.layout.font)
            end
        end
        prev:SetEnabled(menu.offset>0)
        nextPage:SetEnabled(menu.offset+limit<count)
        empty:SetShown(count==0)
        range:SetText(count==0 and "0 results" or (menu.offset+1).."–"..math.min(menu.offset+limit,count).." / "..count)
    end
    local function choose(key)
        menu:Hide()
        s.c.fontName = ui.selectFont(key)
        p.layout.font = s.c.fontName and key or nil
        p:Refresh()
        s:Refresh()
        if key and not s.c.fontName then ui.fit(s.fontButton.caption,13,"Unavailable · using Barlow") end
    end
    search:SetScript("OnTextChanged",function()
        local query = search:GetText():lower()
        hint:SetShown(query=="")
        menu.list = {}
        for _,item in ipairs(menu.all) do
            if item.name:lower():find(query,1,true) then
                menu.list[#menu.list+1] = item
            end
        end
        fill(0)
    end)
    search:SetScript("OnEscapePressed",function() menu:Hide() end)
    search:SetScript("OnEnterPressed",function()
        local first = menu.list[menu.offset+1]
        if first and search:GetText()~="" then choose(first.key) end
    end)
    -- Keep the recovery controls legible even with a symbol font selected.
    local function safe(text)
        text.fixedFace = true
        ui.fit(text,13,text:GetText() or "")
    end
    for i=1,limit do
        local b = tab(box,5,41+(i-1)*30,278,30,"",function()
            choose(menu.list[i+menu.offset].key)
        end)
        safe(b.caption)
        rows[i] = b
    end
    prev = action(box,6,258,44,"<",function() fill(menu.offset-limit) end)
    nextPage = action(box,238,258,44,">",function() fill(menu.offset+limit) end)
    safe(prev.caption)
    safe(nextPage.caption)
    safe(range)
    safe(hint)
    safe(empty)
    ui.dashboard.wheel(box,function(n) fill(menu.offset+n) end)
    safe(label(f,16,8,64,32,14,"Font"))
    local function open()
        menu.all = ui.fontChoices()
        search:SetText("")
        hint:Show()
        menu.list = menu.all
        local index = 1
        for i,item in ipairs(menu.list) do
            if item.key==p.layout.font then index=i break end
        end
        fill(index-1)
        menu:Show()
        search:SetFocus()
        s.fontButton:SetOpen(true)
    end
    local b = ui.action(ui.button(f,82,8,288,32,"",open),"filter")
    b.arrow = ui.icon(b,"down",263,9,14,muted)
    place(b.caption,b,8,0,248,32)
    safe(b.caption)
    s.fontButton,s.fontMenu,s.fontRows = b,menu,rows
    s.resetFont = action(f,378,8,82,"Default",function() choose(nil) end)
    safe(s.resetFont.caption)
    menu:SetScript("OnHide",function()
        search:ClearFocus()
        b:SetOpen(false)
    end)
    f:SetScript("OnHide",function() menu:Hide() end)
end

local triggers = {
    {"legendary","Legendary drop"},
    {"epic","Epic drop"},
    {"rare","Rare drop"},
    {"valuable","Valuable drop · stack value"},
    {"milestone","Gold milestone · before expenses"},
    {"fastest","Fastest run this session"},
}

function Settings:TestHighlight(key)
    self.testKey = key
    local opts = addon.HighlightOptions(self.c.options.layout)
    local value = key=="milestone" and opts.milestoneGold or key=="fastest" and 710 or nil
    self.tracker:Highlight(key,value,opts,true)
end

local function highlights(s,parent)
    local f = card(parent,0,0,476,260)
    local controls = frame(parent,0,266,346,237)
    s.triggers,s.effects = f,controls
    s.alerts,s.tests,s.adjust = {},{},{}
    heading(f,6,"TRACKER HIGHLIGHTS")
    local function change(key,value,example)
        addon.ChangeHighlight(s.c.options.layout,key,value)
        s.c.panel:ClearHighlight()
        s:Refresh()
        if example then s:TestHighlight(example) end
    end
    for i,entry in ipairs(triggers) do
        local key,title = unpack(entry)
        local y = 39+(i-1)*36
        s.alerts[key] = option(f,16,y,348,title,function()
            local opts = addon.HighlightOptions(s.c.options.layout)
            change(key,not opts[key])
        end)
        rect(f,367,y,3,32,ui.highlights[key].color,"ARTWORK")
        s.tests[key] = action(f,375,y,85,"Test",function() s:TestHighlight(key) end)
    end
    s.effectFill = rect(controls,0,0,346,237,ui.bar)
    s.glow = tab(controls,16,8,154,32,"Soft glow",function()
        change("edge",false,s.testKey or "epic")
    end)
    s.edge = tab(controls,176,8,154,32,"Top edge",function()
        change("edge",true,s.testKey or "epic")
    end)
    local function stepper(y,key,name,delta,suffix)
        local row = {suffix=suffix}
        s.adjust[key] = row
        local function step(sign)
            local opts = addon.HighlightOptions(s.c.options.layout)
            if key=="milestoneGold" then
                local amount = addon.StepMilestone(opts.milestoneGold,sign)
                if amount then change(key,amount,"milestone") end
                return
            end
            local large = key=="threshold" and IsShiftKeyDown and IsShiftKeyDown()
            change(key,opts[key]+sign*delta*(large and 10 or 1),
                key=="threshold" and "valuable" or s.testKey or "epic")
        end
        label(controls,16,y,137,32,13,name)
        row.less = action(controls,156,y,34,"−",function() step(-1) end)
        row.value = label(controls,191,y,104,32,14,"",mint,"CENTER",true)
        row.more = action(controls,296,y,34,"+",function() step(1) end)
    end
    stepper(46,"intensity","Intensity",10,"%")
    stepper(82,"duration","Duration",.5," s")
    stepper(118,"threshold","Valuable at",1,"g")
    stepper(154,"milestoneGold","Milestone every",nil,"g")
    s.effectHint = note(controls,189,"")
    note(controls,209,"Test plays a sample even when disabled.")
end

local function feedControls(s,parent)
    local v = {frame=frame(parent,0,0,838,503),checks={},styles={},outlines={},steps={},views={}}
    s.feedView = v
    local f = card(v.frame,0,0,476,503)
    local right = card(v.frame,492,0,346,503)
    local area = frame(right,0,46,346,326)
    v.preview = area
    local function showOpacity(value)
        v.opacity:Range(0,100,value)
        v.percent:SetText(value.."%")
    end
    local function showOutline(value)
        for key,b in pairs(v.outlines) do b:Select(key==value) end
    end
    local layout = s.c.options.layout
    local function change(key,value)
        local _,locked = addon.FeedOptions(layout)
        if locked then return end
        layout.feed = layout.feed or {}
        layout.feed[key] = value
        if key=="opacity" then
            showOpacity(value)
            addon.FeedBackground(area.sample,value)
            if not s.c.feed.editing then addon.FeedBackground(s.c.feed.frame,value) end
            return
        elseif key=="outline" then
            showOutline(value)
            addon.FeedOutline(area.sample,value)
            if not s.c.feed.editing then addon.FeedOutline(s.c.feed.frame,value) end
            return
        end
        if not s.c.feed.editing then s.c.feed:Clear() end
        v:Refresh()
    end
    heading(f,10,"LOOT FEED")
    local function check(key,x,y,w,text)
        v.checks[key] = option(f,x,y,w,text,function()
            change(key,not addon.FeedOptions(layout)[key])
        end)
    end
    check("enabled",16,46,444,"Show loot feed")
    check("sessionsOnly",16,84,258,"Active sessions only")
    check("up",280,84,180,"Grow upward")
    check("items",16,122,126,"Items")
    check("coins",148,122,126,"Coins")
    check("value",280,122,180,"Stack value")
    heading(f,167,"DISPLAY")
    for i,style in ipairs({"Ledger","Slim"}) do
        v.styles[style] = tab(f,16+(i-1)*225,204,219,32,style,function() change("style",style) end)
    end
    local function number(key,y,title,suffix,lo,hi)
        local function step(delta) change(key,addon.FeedOptions(layout)[key]+delta) end
        label(f,22,y,210,32,14,title)
        v.steps[key] = {
            less=action(f,244,y,42,"-",function() step(-1) end),
            value=label(f,289,y,126,32,14,"",mint,"CENTER",true),
            more=action(f,418,y,42,"+",function() step(1) end),
            lo=lo,hi=hi,suffix=suffix,
        }
    end
    number("duration",248,"Show before fading"," s",2,10)
    number("rows",286,"Maximum rows","",2,8)
    label(f,22,324,163,32,14,"Background opacity")
    v.percent = label(f,185,324,49,32,14,"",mint,"RIGHT",true)
    v.opacity = ui.slider(f,244,331,216,function(value) change("opacity",value) end)
    label(f,22,362,140,32,14,"Font outline")
    for i,style in ipairs({"Off","Thin","Thick"}) do
        v.outlines[style] = tab(f,168+(i-1)*99,362,94,32,style,function() change("outline",style) end)
    end
    v.hint = note(f,396,"")
    note(f,418,"Drag in Edit Mode or use Unlock to move and resize.")
    v.unlock = action(f,16,449,444,"Move & resize",function()
        s.d.frame:Hide()
        addon.Unlock(s.c.panel,true)
    end,true)
    heading(right,10,"SAMPLE PREVIEW")
    rect(area,0,0,346,326,{.08,.14,.15})
    for i,mode in ipairs({"Still","Burst","Idle"}) do
        v.views[mode] = tab(right,16+(i-1)*106,382,102,32,mode,function() v:Refresh(mode) end)
    end
    note(right,421,"Samples never affect your session.")
    v.test = action(right,16,449,314,"Test on screen",function()
        s.d.frame:Hide()
        s.c.feed:Test()
    end)
    function v:Refresh(mode)
        local o,locked = addon.FeedOptions(layout)
        for key,b in pairs(self.checks) do
            b:Select(o[key])
            b:SetEnabled(not locked)
        end
        for key,b in pairs(self.styles) do
            b:Select(o.style==key)
            b:SetEnabled(not locked)
        end
        for key,row in pairs(self.steps) do
            row.value:SetText(o[key]..row.suffix)
            row.less:SetEnabled(not locked and o[key]>row.lo)
            row.more:SetEnabled(not locked and o[key]<row.hi)
        end
        self.unlock:SetEnabled(not locked)
        self.opacity:SetEnabled(not locked)
        showOpacity(o.opacity)
        for _,b in pairs(self.outlines) do b:SetEnabled(not locked) end
        showOutline(o.outline)
        self.test:SetEnabled(not locked and (o.coins or o.items))
        self.hint:SetText(locked and "Unknown settings preserved. Editing disabled."
            or not (o.coins or o.items) and "Select Items or Coins to show drops."
            or o.sessionsOnly and "Paused and stopped sessions stay quiet."
            or "Shows your loot even with the tracker hidden.")
        for key,b in pairs(self.views) do b:Select(key==(mode or "Still")) end
        addon.FeedPreview(area,o,mode)
    end
end

local function appearance(s,parent)
    s.appearanceTabs = frame(s.frame,292,64,698,33)
    s.trackerTab = tab(s.appearanceTabs,0,0,112,32,"Tracker",function()
        s.showFeed = false
        s.showHighlights = false
        s:Refresh()
    end)
    s.highlightsTab = tab(s.appearanceTabs,118,0,124,32,"Highlights",function()
        s.showFeed = false
        s.showHighlights = true
        s:Refresh()
    end)
    s.feedTab = tab(s.appearanceTabs,248,0,112,32,"Loot feed",function()
        s.showHighlights,s.showFeed = false,true
        s:Refresh()
    end)
    label(s.appearanceTabs,374,0,320,32,12,"Changes apply immediately to this character.",muted)
    feedControls(s,parent)
    highlights(s,parent)
    local f = frame(parent,0,0,476,503)
    s.trackerControls = f
    local p = s.c.panel
    s.appearanceFill = rect(f,0,0,476,503,ui.bar)
    fontPicker(s,f)
    s.layouts = {}
    for i,mode in ipairs({"panel","compact","bar"}) do
        s.layouts[mode] = tab(f,15+(i-1)*150,47,146,34,mode:gsub("^.",string.upper),function()
            if p.bar then p.bar:Close() end
            p:SetLayout(mode)
            if p.layout.hidden then p.frame:Hide() end
            s:Refresh()
        end)
    end
    s.visible = option(f,15,91,220,"Show tracker",function()
        p:ToggleVisibility()
        s:Refresh()
    end)
    s.unlock = action(f,241,91,220,"Unlock mode",function()
        s.d.frame:Hide()
        addon.Unlock(p)
    end)
    step(s,f,137,"opacity","Background opacity",0,100,5)
    step(s,f,177,"scale","Tracker scale",70,140,5)
    s.panelBox = frame(f,0,224,476,250)
    heading(s.panelBox,0,"PANEL LOOT")
    s.list = option(s.panelBox,15,42,446,"Show loot list",function()
        p.closed = not p.closed
        p.layout.collapsed = p.closed
        p:Refresh()
        s:Refresh()
    end)
    step(s,s.panelBox,88,"rows","Visible rows",1,12,1)
    note(s.panelBox,134,"Scroll the loot list to browse additional drops.")
    s.small = frame(f,0,224,476,250)
    heading(s.small,0,"COMPACT")
    note(s.small,42,"Both timers stay visible. Switch to Panel to browse loot.")
    s.barBox = frame(f,492,0,346,278)
    local b = s.barBox
    rect(b,0,0,346,278,ui.bar)
    s.stack = option(b,10,10,166,"Two-level labels",function()
        p.bar.cfg.stacked = not p.bar.cfg.stacked
        p.bar:Arrange()
        s:Refresh()
    end)
    s.order = action(b,180,10,156,"Edit order on Bar",function()
        s.d.frame:Hide()
        p.layout.hidden = nil
        p.frame:Show()
        p.bar:Close()
        p.bar:Toggle(p.bar.editor,p.frame)
        p.bar:EditOrder(true)
    end)
    s.segments = {}
    for i=1,10 do
        s.segments[i] = option(b,10+(i-1)%2*165,52+math.floor((i-1)/2)*38,161,"",function()
            local cfg = p.bar.cfg
            local key = cfg.order[i]
            if cfg.hidden[key] then cfg.hidden[key] = nil
            elseif p.bar.active > 1 then cfg.hidden[key] = true end
            p.bar:Arrange()
            s:Refresh()
        end)
    end
    label(b,13,240,320,26,12,"Keep at least one block visible.",muted)
end
local function editor(s,id)
    local c = s.c
    if c.editor then c.editor.frame:Hide() end
    s.search:ClearFocus()
    c:Action(id and "item" or "breakdown",id)
    if not c.editor then return end
    local f = c.editor.frame
    c.editor:CenterOnDashboard(s.d.frame)
    if s.editor ~= f then
        s.editor = f
        f:HookScript("OnHide",function()
            if s.d.inSettings and s.d.frame:IsShown() then s:Refresh() end
        end)
    end
end

function Settings:FindItem()
    local raw = self.search:GetText()
    local id = tonumber(raw:match("item:(%d+)") or raw:match("^%s*(%d+)%s*$"))
    self.waiting = nil
    if not id or id < 1 or id > 2147483647 then
        self.message:SetText("Enter an item ID or Shift-click an item from your bags.")
        return
    end
    if not self.c:Metadata(id) then
        self.waiting = id
        self.message:SetText("Waiting for item "..id..". Check the ID if it stays unavailable.")
        return
    end
    self.search:SetText("")
    editor(self,id)
end

function Settings:ItemReady(id,success)
    if self.tab=="Expenses" then return self.expenseView:ItemReady(id,success) end
    if self.browser and self.browser.group then self.browser:ItemReady(id,success) end
    if self.waiting ~= id then
        if success and self.tab=="Pricing" and self.ids[self.index]==id then self:ShowOverride() end
        return
    end
    self.waiting = nil
    if success and self.c:Metadata(id) then self:FindItem()
    else self.message:SetText("Item not found. Check the ID or try a bag link.") end
end

local descriptions = {
    Herbs = "Gathered herbs including Dreamfoil, Black Lotus and Demonsage.",
    Ore = "Raw ore including Heavy Thorium. Bars, stone and gems are separate.",
    Skinning = "Raw leather, hides, scales and chitin, including Pristine Scale.",
    Cloth = "Loose cloth such as Runecloth and Felcloth. Excludes bolts.",
    Enchanting = "Enchanting dusts, essences, shards and Nexus Crystals.",
    Gear = "Weapons and armor of every quality, including rings, necklaces and trinkets.",
}

local function sourceGrid(s,f,categories)
    local grid = frame(f,0,49,838,228)
    local names = {"Poor","Common","Uncommon","Rare","Epic","Legendary"}
    local column = (f:GetWidth()-(categories and 264 or 158))/#addon.PriceSources
    label(grid,16,0,120,26,13,categories and "Category" or "Quality",muted)
    for i,key in ipairs(addon.PriceSources) do
        local title = label(grid,142+(i-1)*column,0,column,26,13,"",muted,"CENTER")
        ui.fit(title,13,addon.PriceLabels[key])
    end
    for i,name in ipairs(categories and addon.PriceCategories or names) do
        local q,y = i-1,29+(i-1)*33
        local cells = {}
        if categories then
            local title = ui.button(grid,16,y,120,29,name,function()
                s.search:ClearFocus()
                s.waiting = nil
                s.matrixPage:Hide()
                s.browser:Open(name)
            end)
            s.categoryNames[name] = title
            ui.place(title.caption,title,0,0,100,29)
            ui.fit(title.caption,13,name)
            title.caption:SetJustifyH("LEFT")
            ui.icon(title,"right",102,8,13,mint)
            title.tip,title.note = "Browse "..name,descriptions[name]
            ui.dashboard.tooltip(title)
            s.categoryCells[name] = cells
            s.resets[name] = ui.action(ui.button(grid,720,y,102,29,"",function()
                s.c:ChangeCategory(name)
                s:Refresh()
            end))
        else
            local tint = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
            label(grid,16,y,120,29,14,name,tint and {tint.r,tint.g,tint.b} or muted)
            s.matrix[q] = cells
        end
        for j,key in ipairs(addon.PriceSources) do
            local x = 144+(j-1)*column
            if categories and key=="tsmDisenchant" and name~="Gear" then
                label(grid,x,y,column-4,29,13,"—",muted,"CENTER")
            else
                local b = ui.button(grid,x,y,column-4,29,"",function()
                    if categories then s.c:ChangeCategory(name,key)
                    else s.c:ChangeRule(q,nil,key) end
                    s:Refresh()
                end)
                cells[key] = ui.option(b,true)
            end
        end
    end
    return grid
end

local function pricing(s,f)
    local function matrix(categories)
        s.browser:Close()
        s.matrixPage:Show()
        s.byCategory = categories
        s:Refresh()
    end
    s.qualityTab = tab(f,15,10,124,32,"Quality",function() matrix(false) end)
    s.categoryTab = tab(f,143,10,124,32,"Categories",function() matrix(true) end)
    s.status = label(f,412,10,410,32,12,"",mint,"RIGHT")
    s.browser = addon.NewCategoryBrowser(s.c,f,function() matrix(true) end)
    f = frame(f,0,46,838,457)
    s.matrixPage = f
    s.ruleHelp = note(f,9,"")
    s.categoryNames = {}
    s.matrix,s.categoryCells,s.resets = {},{},{}
    s.qualityGrid = sourceGrid(s,f,false)
    s.categoryGrid = sourceGrid(s,f,true)
    heading(f,284,"ITEM OVERRIDES")
    local box = frame(f,16,322,323,32)
    ui.framed(box,0,0,323,32,ui.line,ui.surface)
    local input = place(CreateFrame("EditBox",nil,box),box,8,1,307,30)
    s.search = input
    input:SetAutoFocus(false)
    ui.inputFont(input)
    local hint = label(box,9,0,306,32,12,"Item ID or Shift-click a bag item",muted)
    input:SetScript("OnTextChanged",function()
        s.waiting = nil
        hint:SetShown(input:GetText()=="")
    end)
    input:SetScript("OnEnterPressed",function() s:FindItem() end)
    input:SetScript("OnEscapePressed",function() input:ClearFocus() end)
    input:SetScript("OnHide",function() input:ClearFocus() s.waiting=nil end)
    ui.bindItemInput(input)
    s.edit = action(f,347,322,113,"Edit item",function() s:FindItem() end,true)
    s.message = note(f,379,"")
    local function stepBy(n)
        if #s.ids==0 then return end
        s.index = (s.index-1+n)%#s.ids+1
        s:ShowOverride()
    end
    s.prev = action(f,478,322,36,"<",function() stepBy(-1) end)
    s.override = action(f,521,322,258,"",function()
        if s.ids[s.index] then editor(s,s.ids[s.index]) end
    end)
    s.next = action(f,786,322,36,">",function() stepBy(1) end)
end

function Settings:ShowOverride()
    local id = self.ids[self.index]
    local info = id and self.c:Metadata(id)
    local text = id and (self.index.." / "..#self.ids.."    "..(info and info.name or "Item "..id))
    ui.fit(self.override.caption,13,text or "No item overrides")
    self.override:SetEnabled(id~=nil)
    self.prev:SetEnabled(#self.ids>1)
    self.next:SetEnabled(#self.ids>1)
end

local function expenses(s,f)
    s.expenseView = addon.NewExpenseView(s,f)
    f = s.expenseView.options
    heading(f,12,"SESSION EXPENSES")
    preference(s,f,54,"expenses","Deduct expenses from profit and GOLD / H")
    note(f,102,"Right-click GOLD / H on the Panel for the session ledger.")
    note(f,127,"Manual charges or enabling Auto turn on deductions.")
    note(f,151,"Turning deductions off keeps entries and shows gross earnings.")
    heading(f,199,"CURRENT SESSION")
    s.cost = note(f,241,"")
    s.manage = action(f,16,282,222,"Manage expenses",function() editor(s) end,true)
    heading(f,321,"SAMPLE CALCULATION")
    s.sampleCost = 5
    step(s,f,359,"costExample","Sample expense",0,40,1)
    s.example = summary(f,"SAMPLE SESSION",{"Gross earnings","Expense deducted","Financial profit","Financial profit / h"},430)
    note(f,404,"This cost never enters your session or history.")
end

function Settings:Refresh()
    local c = self.c
    local p = c.panel
    local mode = p.layout.mode
    self.liveMode,self.liveVisible,self.liveClosed = mode,p.frame:IsShown(),p.closed
    self.liveState = c.session and c.session.state
    for name,b in pairs(self.tabs) do
        self.pages[name]:SetShown(self.tab==name)
        b:Select(self.tab==name)
    end
    for key,b in pairs(self.toggles) do
        local enabled = not c.pricingLocked and not (key=="askStart" and c.options.autoStart)
        b:Select(c.options[key]==true)
        b:SetEnabled(enabled)
        b:SetAlpha(enabled and 1 or .45)
    end
    for name,b in pairs(self.layouts) do b:Select(mode==name) end
    local fontName = self.c.fontName or (p.layout.font and "Unavailable · using Barlow" or "Barlow Semi Condensed")
    ui.fit(self.fontButton.caption,13,fontName)
    self.visible:Select(p.frame:IsShown())
    self.list:Select(not p.closed)
    self.panelBox:SetShown(mode=="panel")
    self.small:SetShown(mode=="compact")
    self.appearanceFill:SetSize(476,mode=="bar" and 278 or 503)
    self.barBox:SetShown(mode=="bar")
    local g = (p.layout.geometry or {})[mode] or {}
    self.opacity:SetText((g.opacity or 100).."%")
    self.scale:SetText((g.scale or 100).."%")
    self.rows:SetText(tostring(p.count))
    if mode=="bar" then
        local cfg = p.bar.cfg
        self.stack:Select(cfg.stacked)
        for i,key in ipairs(cfg.order) do
            self.segments[i].caption:SetText(ui.barSpec[key][1])
            self.segments[i]:Select(not cfg.hidden[key])
        end
    end
    if self.tab=="Pricing" then
        self.status:SetText(addon.MarketStatus())
        local categories = self.byCategory==true
        self.qualityTab:Select(not categories)
        self.categoryTab:Select(categories)
        self.qualityGrid:SetShown(not categories)
        self.categoryGrid:SetShown(categories)
        local locked = c.pricingLocked or (categories and c.categoriesLocked)
        self.ruleHelp:SetText(categories and "Click a category to manage items. Reset restores quality pricing. Item overrides always win."
            or "Highest selected quote wins. Vendor is the fallback. Category and item rules take priority.")
        for row,cells in pairs(categories and self.categoryCells or self.matrix) do
            local active,rule = {}
            if categories then
                rule = c.categories[row]
                local reset = self.resets[row]
                reset.caption:SetText(rule and "Reset" or "By quality")
                reset:SetEnabled(rule~=nil and not locked)
                reset:SetAlpha(rule and 1 or .5)
            else
                rule = addon.QualityRule(c.pricing,row)
            end
            for _,key in ipairs(rule or {}) do active[key]=true end
            for key,b in pairs(cells) do
                b:Select(active[key]==true)
                b:SetEnabled(not locked)
            end
        end
        self.ids = {}
        for id in pairs(c.pricing.items) do table.insert(self.ids,id) end
        table.sort(self.ids)
        self.index = math.min(self.index or 1,math.max(1,#self.ids))
        self:ShowOverride()
        self.message:SetText(locked and "Editing disabled for these rules. Unrecognized settings have been preserved."
            or "Changes reprice active loot and leave history intact.")
    end
    local running = c.session and c.session.state=="running"
    self.manage:SetEnabled(not not running)
    self.manage:SetAlpha(running and 1 or .45)
    self.cost:SetText(running and "Recorded costs    "..addon.PanelMoney(c.session.total.costs)
        or "Start or resume a session to manage expenses.")
    local show = self.tab=="Appearance"
    self.intro:SetShown(not show)
    self.appearanceTabs:SetShown(show)
    local feed = self.showFeed and not self.showHighlights
    self.feedTab:Select(feed==true)
    self.feedView.frame:SetShown(feed==true)
    if show and feed then self.feedView:Refresh() end
    self.trackerTab:Select(not self.showHighlights and not feed)
    self.highlightsTab:Select(self.showHighlights==true)
    self.trackerControls:SetShown(not self.showHighlights and not feed)
    self.triggers:SetShown(self.showHighlights==true)
    self.effects:SetShown(self.showHighlights==true)
    if show and self.showHighlights then
        local wide = mode=="bar"
        place(self.effects,self.pages.Appearance,wide and 492 or 65,wide and 0 or 266,346,237)
        place(self.effectFill,self.effects,wide and 0 or -65,0,wide and 346 or 476,wide and 278 or 237)
        local opts,locked = addon.HighlightOptions(c.options.layout)
        for key,b in pairs(self.alerts) do
            b:Select(opts[key])
            b:SetEnabled(not locked)
        end
        self.glow:Select(not opts.edge)
        self.edge:Select(opts.edge)
        self.glow:SetEnabled(not locked)
        self.edge:SetEnabled(not locked)
        for key,row in pairs(self.adjust) do
            local amount = opts[key]
            local preset = key=="milestoneGold"
            row.value:SetText((preset and addon.GroupedNumber(amount) or amount)..row.suffix)
            row.less:SetEnabled(not locked and (not preset or addon.StepMilestone(amount,-1)~=nil))
            row.more:SetEnabled(not locked and (not preset or addon.StepMilestone(amount,1)~=nil))
        end
        self.effectHint:SetText(locked and "Unknown settings preserved. Editing disabled."
            or "Hold Shift to change the stack threshold by 10g.")
    end
    show = show and not feed
    self.d.backdrop:SetShown(not show)
    if show and not self.tracker then preview(self) end
    if self.tracker then
        if not show then self.tracker:ClearHighlight() end
        self.top:SetShown(show)
        self.well:SetShown(show)
        self.caption:SetShown(show)
    end
    if show then
        self:Preview()
    elseif self.tab=="Tracking" then
        local updates = c.updates.db
        self.updates:Select(updates and updates.enabled or false)
        self.updates:SetEnabled(updates ~= nil)
        for _,key in ipairs({"confirmStop","confirmNextRun","lockoutAlert"}) do
            local value = p.options.layout[key]
            self[key]:Select(value~=false)
            self[key]:SetEnabled(value==nil or type(value)=="boolean")
        end
        self.rules[1]:SetText(c.options.autoStart and "Start automatically" or c.options.askStart and "Ask first" or "Manual")
        self.rules[2]:SetText(c.options.personal and "Included" or "Excluded")
        self.rules[3]:SetText(c.options.expenses and "On" or "Off")
    elseif self.tab=="Expenses" then
        self.expenseView:Refresh()
        local session = sample(c,{items={}},self.sampleCost)
        local t = addon.Totals(session.total,c.options.expenses,false)
        self.costExample:SetText(self.sampleCost.."g")
        self.example[1]:SetText(addon.PanelMoney(t.gross))
        self.example[2]:SetText(addon.PanelMoney(c.options.expenses and t.costs or 0))
        self.example[3]:SetText(addon.PanelMoney(t.financial))
        self.example[4]:SetText(addon.PanelMoney(t.financialRate))
    end
end

function Settings:SelectTab(name)
    self.browser:Close()
    self.matrixPage:Show()
    self.waiting = nil
    self.search:ClearFocus()
    self.tab = name
    self:Refresh()
end

local function headerTab(f,x,name,fn)
    local b = ui.action(ui.button(f,x,9,184,34,name,fn),"filter")
    local tint = rect(b,1,1,182,32,{mint[1],mint[2],mint[3],.15},"ARTWORK")
    b.underline = rect(b,0,32,184,2,mint,"OVERLAY")
    function b:Select(active)
        self:SetOpen(active)
        tint:SetShown(active)
        self.underline:SetShown(active)
        self.caption:SetTextColor(unpack(active and mint or muted))
    end
    return b
end

function addon.NewSettings(d)
    local f = frame(d.frame,0,0,1016,636)
    f:Hide()
    local s = setmetatable({frame=f,d=d,c=d.controller,toggles={},tabs={},pages={},tab="Tracking"},Settings)
    s.intro = label(f,292,64,697,31,13,"Settings apply immediately. Sample loot and costs stay separate from your session.",muted)
    local builders = {Tracking=tracking,Appearance=appearance,Pricing=pricing,Expenses=expenses}
    for i,name in ipairs({"Tracking","Appearance","Pricing","Expenses"}) do
        s.tabs[name] = headerTab(f,158+(i-1)*195,name,function()
            s:SelectTab(name)
        end)
        local wide = name=="Pricing" or name=="Expenses"
        s.pages[name] = (name=="Appearance" and frame or card)(f,158,105,wide and 838 or 476,503)
        builders[name](s,s.pages[name])
    end
    -- Slash commands, entry prompts and tracker buttons also work with the dashboard open.
    f:SetScript("OnUpdate",function()
        local p,session = s.c.panel,s.c.session
        if s.liveMode ~= p.layout.mode or s.liveVisible ~= p.frame:IsShown()
            or s.liveClosed ~= p.closed or s.liveState ~= (session and session.state) then
            s:Refresh()
        end
    end)
    f:SetScript("OnHide",function()
        if s.tracker then s.tracker:ClearHighlight() end
        s.browser:Close()
        s.matrixPage:Show()
        s.waiting = nil
        s.search:ClearFocus()
        if s.editor then s.editor:Hide() end
    end)
    return s
end

local _,addon = ...
local ui,E = addon.Graphite,addon.Expenses
local label,tab,money,wheel = ui.dashboard.label,ui.dashboard.tab,ui.dashboard.money,ui.dashboard.wheel
local muted,mint,place = ui.muted,ui.mint,ui.place
local View = {}
View.__index = View

local function box(f,x,y,w,h,fill)
    local frame = place(CreateFrame("Frame",nil,f),f,x,y,w,h)
    if fill then ui.rect(frame,0,0,w,h,fill) end
    return frame
end

local function button(f,x,y,w,text,fn,style)
    return ui.action(ui.button(f,x,y,w,30,text,fn),style)
end

local function selector(b,symbol)
    local w = b:GetWidth()
    b.symbol = ui.icon(b,symbol or "down",w-20,8,14,mint)
    place(b.caption,b,4,0,w-25,30)
    return b
end

-- Use the footer so hovering a control never covers another supply.
local function hint(v,b,text)
    b:HookScript("OnEnter",function()
        v.hintOwner = b
        ui.fit(v.hint,12,text())
        v.feedback:Hide()
        v.hint:Show()
    end)
    local function clear()
        if v.hintOwner~=b then return end
        v.hintOwner = nil
        v.hint:Hide()
        v.feedback:Show()
    end
    b:HookScript("OnLeave",clear)
    b:HookScript("OnHide",clear)
    b:HookScript("OnClick",clear)
end

local function enable(b,on)
    b:SetEnabled(not not on)
    b:SetAlpha(on and 1 or .42)
end

local function input(f,x,y,w,hint)
    local holder = box(f,x,y,w,30)
    ui.framed(holder,0,0,w,30,ui.line,ui.surface)
    local b = place(CreateFrame("EditBox",nil,holder),holder,7,0,w-14,30)
    b.holder = holder
    b:SetAutoFocus(false)
    ui.inputFont(b)
    local text = label(holder,8,0,w-16,30,12,hint,muted)
    b:SetScript("OnTextChanged",function() text:SetShown(b:GetText()=="") end)
    b:SetScript("OnEscapePressed",function() b:ClearFocus() end)
    b:SetScript("OnHide",function() b:ClearFocus() end)
    return b
end

local function source(r)
    return addon.PriceLabels[r.source] or "Fixed cost"
end

local function scope(run,minute)
    if minute then return "Session · "..minute.."m" end
    return run and "Run "..run or "Session"
end

local function frequency(r)
    if r.every then return "Every "..r.every..(r.perRun and " runs" or " min") end
    return r.perRun and "Each run" or "Session"
end

local timings = {"At session start","At each run start","From Run 1","Active session time"}

local function intervalValue(field)
    local n = tonumber(field:GetText():match("^%s*(%d+)%s*$") or "")
    if not n or n<1 or n>999 then return nil,"Enter a whole number from 1 to 999." end
    return n
end

function View:Schedule()
    if self.intervalRuns==nil then return end
    local n,err = intervalValue(self.interval)
    ui.fit(self.error,12,err or "")
    self.schedule:SetShown(n~=nil)
    local runs = self.intervalRuns
    local unit = runs and "run" or "minute"
    ui.fit(self.intervalHelp,13,unit..(n==1 and "" or "s")..(runs and "" or " of active session time"))
    if not n then return end
    local times = {}
    for i=0,3 do
        times[i+1] = runs and "Run "..(1+i*n) or (i==0 and "Start" or (i*n).." min")
    end
    ui.fit(self.schedule,13,table.concat(times,"    ·    ").."    …")
end

local function clamp(offset,n,limit)
    return math.max(0,math.min(offset,n-limit))
end

function View:Close()
    self.intervalRuns,self.timings = nil,nil
    self.tip.owner=nil
    self.tip:Hide()
    self.modal:Hide()
    self.name:ClearFocus()
    self.interval:ClearFocus()
    self.item:ClearFocus()
    self.search:ClearFocus()
    self.scroll:SetScript("OnUpdate",nil)
    self.priceRow,self.choices,self.matches = nil,nil,nil
    self.waiting,self.confirm,self.pick = nil,nil,nil
end

function View:ShowPage(page)
    self:Close()
    self.page,self.offset = page,0
    if page=="Presets" then self.run=self.current end
    if page=="Options" then return self.settings:Refresh() end
    self:Refresh()
end

local rowHeight = 35

function View:Pick(index)
    local choose = self.pick
    if not choose or not index then return end
    self:Close()
    choose(index)
end

function View:Choices(offset)
    local n,limit = #self.matches,self.limit
    self.start = clamp(offset,n,limit)
    for i,b in ipairs(self.buttons) do
        local k = i<=self.pinned and 1 or self.matches[i-self.pinned+self.start]
        b.index = k
        b:SetShown(k~=nil)
        if k then
            local active = k==self.selected
            b:Select(active)
            b.check:SetShown(active)
            ui.fit(b.caption,13,self.choices[k])
            if self.timings then
                b.price:SetTextColor(unpack(muted))
                ui.fit(b.price,12,timings[k])
            elseif self.priceRow then
                local key = E.sources[k]
                local cost = E.Quote(self.c,{item=self.priceRow.item,source=key,fixed=self.priceRow.fixed})
                local text = cost and money(cost) or "No quote"
                if key=="fixed" then text = (cost and text or "Set cost").."  ›" end
                b.price:SetTextColor(unpack(active and mint or muted))
                ui.fit(b.price,13,text)
            end
        end
    end
    self.noMatches:SetShown(n==0 and self.searchable)
    self.scroll:SetShown(n>limit)
    self.range:SetShown(n>limit)
    if n>limit then
        local height = limit*rowHeight-1
        local thumb = math.max(18,height*limit/n)
        self.travel = height-thumb
        place(self.scroll.thumb,self.scroll,5,self.travel*self.start/(n-limit),3,thumb)
        self.range:SetText((self.start+1).."–"..(self.start+limit).." / "..n)
    end
end

function View:FilterChoices()
    local query = self.search:GetText():lower():match("^%s*(.-)%s*$")
    self.searchHint:SetShown(self.search:GetText()=="")
    self.clearSearch:SetShown(self.search:GetText()~="")
    self.matches = {}
    -- Keep original indexes when filtering so a click always targets the
    -- displayed farm, preset or run. The first fixed row stays out of search.
    for k=1+self.pinned,#self.choices do
        if self.choices[k]:lower():find(query,1,true) then
            self.matches[#self.matches+1] = k
        end
    end
    local center = (self.selected or 1)-self.pinned-math.ceil(self.limit/2)
    self:Choices(query=="" and center or 0)
end

function View:Prompt(title,kind,fn,value,runs)
    self:Close()
    self.modal:Show()
    self.menu:SetShown(kind=="menu")
    self.dialog:SetShown(kind~="menu")
    self.confirm = fn
    ui.fit(self.title,15,title)
    ui.fit(self.error,12,"")
    self.save.caption:SetText(kind=="delete" and "Delete" or "Save")
    self.name.holder:SetShown(kind=="name")
    self.interval.holder:SetShown(kind=="interval")
    self.intervalPrefix:SetShown(kind=="interval")
    self.intervalHelp:SetShown(kind=="interval")
    self.schedule:Hide()
    self.amountFrame:SetShown(kind=="money")
    self.warning:SetShown(kind=="delete")
    if kind=="interval" then
        self.intervalRuns = runs
        self.interval:SetText(tostring(value))
        self:Schedule()
        self.interval:SetFocus()
        self.interval:HighlightText()
    elseif kind=="money" then self.amount:Set(value)
    elseif kind=="name" then self.name:SetText(value or "") self.name:SetFocus() end
end

function View:Choose(kind,title,choices,selected,fn,priceRow)
    self:Prompt(title,"menu")
    self.search:SetText("")
    self.pick,self.choices,self.selected,self.priceRow = fn,choices,selected,priceRow
    self.timings = kind=="frequency"
    self.pinned = (kind=="farms" or kind=="runs") and 1 or 0
    self.searchable = (kind=="farms" and #choices>1) or #choices>#self.buttons
    local rows = math.min(#choices,#self.buttons)
    self.limit = rows-self.pinned
    local top = self.searchable and 85 or 45
    local bottom = top+rows*rowHeight
    local h = bottom+58
    local m = self.menu
    place(m,self.modal,313,math.floor((636-h)/2),390,h)
    place(self.menuBorder,m,0,0,390,h)
    place(self.menuLine,m,13,bottom+4,364,1)
    place(self.cancelMenu,m,276,bottom+15,101,30)
    place(self.range,m,17,bottom+15,220,30)
    self.searchBox:SetShown(self.searchable)
    self.searchHint:SetText("Search "..kind)
    if self.searchable then self.search:SetFocus() end
    ui.fit(self.menuTitle,15,title)
    for i,b in ipairs(self.buttons) do
        place(b,m,12,top+(i-1)*rowHeight,355,34)
        place(b.caption,b,29,0,self.timings and 158 or priceRow and 192 or 318,34)
        place(b.price,b,self.timings and 192 or 225,0,self.timings and 152 or 119,34)
        b.price:SetShown(self.timings or priceRow~=nil)
    end
    local first = top+self.pinned*rowHeight
    place(self.scroll,m,367,first,13,math.max(1,self.limit*rowHeight-1))
    place(self.scroll.rail,self.scroll,5,0,3,self.scroll:GetHeight())
    place(self.noMatches,m,12,first,355,34)
    self:FilterChoices()
end

local function choiceMenu(v,mask)
    local m = box(mask,313,125,390,386)
    m:EnableMouse(true)
    v.menu,v.buttons = m,{}
    v.menuBorder = ui.framed(m,0,0,390,386,ui.line,ui.surface)
    ui.rect(m,0,0,390,2,mint,"OVERLAY")
    v.menuTitle = label(m,16,10,360,29,15,"",mint,nil,true)
    local field = box(m,13,43,364,32)
    v.searchBox = field
    ui.framed(field,0,0,364,32,mint,ui.bar)
    ui.icon(field,"search",8,8,16,mint)
    local search = place(CreateFrame("EditBox",nil,field),field,31,0,298,32)
    v.search = search
    search:SetAutoFocus(false)
    ui.inputFont(search)
    v.searchHint = label(field,31,0,298,32,13,"",muted)
    v.clearSearch = ui.button(field,332,1,30,30,"",function()
        search:SetText("")
        search:SetFocus()
    end)
    ui.icon(v.clearSearch,"close",8,8,14,muted)
    search:SetScript("OnTextChanged",function() if v.choices then v:FilterChoices() end end)
    search:SetScript("OnEscapePressed",function() v:Close() end)
    search:SetScript("OnEnterPressed",function()
        if v.matches and search:GetText():find("%S") then v:Pick(v.matches[v.start+1]) end
    end)
    local function scroll(step)
        if v.matches and #v.matches>v.limit then v:Choices(v.start+step) end
    end
    wheel(m,scroll)
    wheel(search,scroll)
    for i=1,8 do
        local b = tab(m,12,45,355,34,"",function(owner) v:Pick(owner.index) end)
        b.caption:SetJustifyH("LEFT")
        b.check = ui.icon(b,"check",7,10,14,mint)
        b.price = label(b,225,0,119,34,13,"",muted,"RIGHT")
        wheel(b,scroll)
        v.buttons[i] = b
    end
    v.noMatches = label(m,12,0,355,34,13,"No matches",muted,"CENTER")
    v.menuLine = ui.rect(m,13,0,364,1,ui.line)
    v.range = label(m,17,0,220,30,12,"",muted)
    v.cancelMenu = button(m,276,0,101,"Cancel",function() v:Close() end)

    local track = box(m,367,0,13,1)
    v.scroll = track
    track:EnableMouse(true)
    wheel(track,scroll)
    track.rail = ui.rect(track,5,0,3,1,ui.line)
    track.thumb = ui.rect(track,5,0,3,18,mint,"ARTWORK")
    local grab
    local function mouseY()
        return track:GetTop()-select(2,GetCursorPosition())/track:GetEffectiveScale()
    end
    local function drag()
        local offset = (mouseY()-grab)/v.travel
        v:Choices(math.floor(offset*(#v.matches-v.limit)+.5))
    end
    track:SetScript("OnMouseDown",function(_,key)
        if key~="LeftButton" then return end
        local within = mouseY()-v.travel*v.start/(#v.matches-v.limit)
        local height = track.thumb:GetHeight()
        grab = within>=0 and within<=height and within or height/2
        drag()
        track:SetScript("OnUpdate",drag)
    end)
    local function stop() track:SetScript("OnUpdate",nil) end
    track:SetScript("OnMouseUp",stop)
    track:SetScript("OnHide",stop)
end

local function dialogs(v,f)
    local mask = place(CreateFrame("Button",nil,f),f,-158,-105,1016,636)
    mask:SetFrameStrata("FULLSCREEN_DIALOG")
    mask:SetScript("OnClick",function() v:Close() end)
    ui.rect(mask,0,0,1016,636,{0,0,0,.68})
    v.modal = mask
    local d = box(mask,297,224,422,188,ui.surface)
    d:EnableMouse(true)
    v.dialog = d
    ui.rect(d,0,0,422,2,mint,"BORDER")
    v.title = label(d,18,11,387,29,15,"",mint,nil,true)
    v.name = input(d,19,53,382,"Preset name")
    v.intervalPrefix = label(d,19,53,90,30,13,"Charge every")
    v.interval = input(d,111,53,60,"Count")
    v.intervalHelp = label(d,181,53,223,30,13,"",muted)
    v.schedule = label(d,19,94,384,26,13,"",mint)
    v.interval:HookScript("OnTextChanged",function() v:Schedule() end)
    v.warning = label(d,19,52,384,32,13,"Existing charges and completed sessions stay intact.",muted)
    local amounts = box(d,19,53,380,30)
    v.amount = ui.moneyInputs(amounts,0,0)
    v.amountFrame = amounts
    v.error = label(d,19,94,384,26,12,"",{1,.57,.45})
    button(d,163,139,112,"Cancel",function() v:Close() end)
    local function confirm()
        if not v.confirm then return end
        local error = v.confirm()
        if error then ui.fit(v.error,12,error) return end
        v:Close()
        v:Refresh()
    end
    v.save = button(d,284,139,117,"Save",confirm,"primary")
    v.name:SetScript("OnEnterPressed",confirm)
    v.name:SetScript("OnEscapePressed",function() v:Close() end)
    v.interval:SetScript("OnEnterPressed",confirm)
    v.interval:SetScript("OnEscapePressed",function() v:Close() end)
    choiceMenu(v,mask)
    mask:Hide()
end

function View:Name(p)
    self:Prompt(p and "Rename preset" or "New preset","name",function()
        local result,err = E.Name(self.c.expenseDB,p,self.name:GetText())
        if err then return err end
        self.preset,self.offset = result,0
        if not p then self.first=#self.c.expenseDB.presets-1 end
    end,p and p.name)
end

function View:Farm()
    local c,p = self.c,self.preset
    local db = c.history and c.history.db or {}
    local places,farms,names = {},{},{"Unassigned"}
    local function add(name) if name and name~="" then places[name]=true end end
    add(c.options.zone)
    add(c.session and c.session.profilePlace)
    for _,r in ipairs(db.sessions or {}) do add(r.farm) end
    for _,profile in ipairs(db.profiles or {}) do add(profile.place) end
    for _,preset in ipairs(c.expenseDB.presets) do add(preset.place) end
    for location in pairs(places) do
        for _,id in ipairs(addon.FarmChoices(db,location)) do
            table.insert(farms,{place=location,profile=id,title=addon.FarmName(db,location,id)})
        end
    end
    table.sort(farms,function(a,b) return a.title<b.title end)
    local selected = 1
    for i,a in ipairs(farms) do
        names[i+1] = a.title
        if p.place==a.place and p.profile==a.profile then selected=i+1 end
    end
    self:Choose("farms","Assign to farm",names,selected,function(i)
        local a = farms[i-1] or {}
        if p.place~=a.place or p.profile~=a.profile then
            p.place,p.profile,p.auto = a.place,a.profile,nil
        end
        self:Refresh()
    end)
end

function View:Frequency(r,name)
    local selected = r.every and (r.perRun and 3 or 4) or (r.perRun and 2 or 1)
    local choices = {"Once per session","Each run","Every X runs  ›","Every X minutes  ›"}
    if r.every then choices[selected]=frequency(r).."  ›" end
    self:Choose("frequency","Frequency  ·  "..name,choices,selected,function(i)
        if i<=2 then
            r.perRun,r.every = i==2,nil
            self:Refresh()
            return
        end
        local runs = i==3
        self:Prompt("Frequency  ·  "..name,"interval",function()
            local n,err = intervalValue(self.interval)
            if not n then return err end
            r.perRun,r.every = runs,n
            if runs and n==1 then r.every=nil end
        end,selected==i and r.every or (runs and 3 or 60),runs)
    end)
end

function View:Source(r,name)
    local names,selected = {},1
    for i,key in ipairs(E.sources) do
        names[i] = addon.PriceLabels[key] or "Fixed cost per item"
        if r.source==key then selected=i end
    end
    self:Choose("prices","Unit cost source  ·  "..name,names,selected,function(i)
        local key = E.sources[i]
        if key=="fixed" then
            self:Prompt("Fixed cost per item","money",function()
                local n = self.amount:Read()
                if not n then return "Enter a positive amount. Silver and copper must be 0–99." end
                r.fixed,r.source = n,key
            end,r.fixed)
        else r.source=key self:Refresh() end
    end,r)
end

function View:Add()
    local raw = self.item:GetText()
    local id = tonumber(raw:match("item:(%d+)") or raw:match("^%s*(%d+)%s*$"))
    self.waiting = nil
    if id and id>0 and id<=2147483647 and not self.c:Metadata(id) then
        self.waiting = id
        ui.fit(self.feedback,12,"Waiting for item "..id..".")
        return
    end
    local err = E.Add(self.preset,id)
    if err then ui.fit(self.feedback,12,err) return end
    self.item:SetText("")
    self.item:ClearFocus()
    self.offset = #self.preset.items-1
    self:Refresh()
end

function View:ItemReady(id,success)
    if self.waiting==id then
        self.waiting=nil
        if success then self:Add() else ui.fit(self.feedback,12,"Item not found.") end
    elseif success and self.missing and self.missing[id] then self:Refresh()
    elseif success and self.pendingItems and self.pendingItems[id] then
        if self.page=="Ledger" then self:PreviewCharges() else self:Refresh() end
    end
    if success and self.priceRow and self.priceRow.item==id then self:Choices(0) end
end

function View:Manual(row)
    local s,run = self.session,self.run
    if row then run=row.run end
    self:Prompt("Manual cost   ·   "..scope(run),"money",function()
        local n = self.amount:Read()
        if not n then return "Enter a positive amount. Silver and copper must be 0–99." end
        if not E.Change(self.c,s,row,n,run) then return "Cannot edit this session or amount." end
        self.offset=0
    end,row and row.amount)
end

local function nothingDue(run)
    return run and "Nothing due for Run "..run.."." or "No session charges due."
end

function View:Apply()
    local n,reason = E.Apply(self.c,self.session,self.preset,self.run)
    if n and n>0 then self:ShowPage("Ledger")
    else self:Refresh() end
    if n==0 then reason=nothingDue(self.run) end
    ui.fit(self.feedback,12,reason or ("Added "..money(n).." to this session."))
end

function View:SelectPreset(p)
    self:Close()
    self.preset,self.offset = p,0
    self.item:SetText("")
    self:Refresh()
end

local function change(v,b,delta)
    local r = b.row
    local qty = r.qty+delta
    if qty<1 or qty>999 then return end
    if v.page=="Ledger" then
        if not E.Change(v.c,v.session,r,r.unit*qty) then
            ui.fit(v.feedback,12,"Could not change this entry.")
            return
        end
    else r.qty=qty end
    v:Refresh()
end

local function buildRows(v,parent)
    local function scroll(step)
        v.offset=v.offset+step
        v:Rows()
    end
    local f = box(parent,0,85,602,257)
    v.list=f
    wheel(f,scroll)
    v.itemTitle = label(f,11,0,164,25,12,"Item",muted)
    label(f,177,0,87,25,12,"Quantity",muted,"CENTER")
    v.freqTitle = label(f,269,0,89,25,12,"Frequency",muted,"CENTER")
    label(f,365,0,113,25,12,"Unit cost",muted,"CENTER")
    label(f,478,0,74,25,12,"Cost",muted,"RIGHT")
    v.empty = label(f,8,90,580,40,14,"",muted,"CENTER")
    v.rows = {}
    for i=1,5 do
        local y = 26+(i-1)*46
        local b = box(f,0,y,596,44,i%2==1 and ui.surface or ui.bar)
        local hover = ui.button(b,0,0,175,44,"",function() end)
        hover.categoryItem=true
        ui.itemHover(hover)
        wheel(hover,scroll)
        b.hover = hover
        b.icon = place(hover:CreateTexture(nil,"ARTWORK"),hover,5,8,28,28)
        b.name = label(hover,39,2,134,21,13,"",nil,nil,true)
        b.note = label(hover,39,22,134,19,11,"",muted)
        b.less = button(b,177,7,26,"−",function() change(v,b,-1) end)
        b.qty = label(b,203,7,35,30,13,"",nil,"CENTER")
        b.more = button(b,238,7,26,"+",function() change(v,b,1) end)
        b.frequency = selector(button(b,268,7,98,"",function()
            v:Frequency(b.row,b.name:GetText())
        end,"filter"))
        hint(v,b.frequency,function()
            local r = b.row
            if not r.every then return "Charge once per session, each run or at a custom interval." end
            if r.perRun then return "Charge on runs 1, "..(1+r.every)..", "..(1+2*r.every).." and so on." end
            return "Charge at session start and every "..r.every.." min. Pauses and offline time are excluded."
        end)
        b.scope = label(b,272,7,91,30,13,"",muted,"CENTER")
        b.source = selector(button(b,370,7,105,"",function()
            v:Source(b.row,b.name:GetText())
        end,"filter"))
        hint(v,b.source,function() return "Click to choose a price source or enter a fixed cost." end)
        b.unit = label(b,370,7,105,30,13,"",muted,"CENTER")
        b.cost = label(b,477,7,76,30,14,"",nil,"RIGHT",true)
        b.edit = button(b,177,7,87,"Edit",function() v:Manual(b.row) end)
        b.remove = button(b,562,7,28,"×",function()
            if v.page=="Ledger" then
                if not E.Change(v.c,v.session,b.row,0) then return end
            else table.remove(v.preset.items,v.offset+i) end
            v:Refresh()
        end,"destructive")
        v.rows[i] = b
    end
    f.rail = ui.rect(f,598,26,3,228,ui.line)
    f.thumb = ui.rect(f,598,26,3,228,mint,"ARTWORK")
end

function View:Rows()
    local ledger = self.page=="Ledger"
    local entries = ledger and E.Rows(self.session) or self.preset and self.preset.items or {}
    local n,size = #entries,#self.rows
    self.offset=clamp(self.offset,n,size)
    self.list.rail:SetShown(n>size)
    self.list.thumb:SetShown(n>size)
    if n>size then
        local h = math.max(12,228*size/n)
        place(self.list.thumb,self.list,598,26+(228-h)*self.offset/(n-size),3,h)
    end
    self.itemTitle:SetText(ledger and "Recorded charges" or "Item")
    self.freqTitle:SetText(ledger and "Charged to" or "Frequency")
    self.empty:SetShown(n==0)
    self.empty:SetText(ledger and "No costs recorded yet." or "Add an item below to set its cost and frequency.")
    self.missing = {}
    for i,b in ipairs(self.rows) do
        local r = entries[i+self.offset]
        b.row = r
        b:SetShown(r~=nil)
        ui.closeItem(b.hover)
        if r then
            local info = r.item and self.c:Metadata(r.item)
            -- A name can be available before the item texture or vendor quote.
            local icon = info and info.icon
            if r.item and not icon then
                local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
                if instant then icon = select(5,instant(r.item)) end
            end
            if r.item and (not info or not info.icon) then self.missing[r.item]=true end
            b.hover.item,b.hover.link = r.item,r.item and "item:"..r.item
            b.icon:SetTexture(icon or 134400)
            b.icon:SetShown(r.item~=nil)
            ui.fit(b.name,13,info and info.name or r.item and "Item "..r.item or "Manual cost")
            ui.fit(b.note,11,ledger and (r.name or "Entered by hand") or source(r))
            b.qty:SetText(r.qty or "")
            b.qty:SetShown(r.qty~=nil)
            b.edit:SetShown(not r.item)
            b.less:SetShown(r.item~=nil)
            b.more:SetShown(r.item~=nil)
            b.frequency:SetShown(not ledger)
            b.source:SetShown(not ledger)
            b.scope:SetShown(ledger)
            b.unit:SetShown(ledger)
            local editable = not ledger or self.running
            enable(b.less,editable and r.qty and r.qty>1)
            enable(b.more,editable and r.qty and r.qty<999)
            enable(b.remove,editable)
            enable(b.edit,editable)
            if ledger then
                ui.fit(b.scope,13,scope(r.run,r.minute))
                ui.fit(b.unit,13,money(r.unit))
                ui.fit(b.cost,14,money(r.amount))
            else
                ui.fit(b.frequency.caption,13,frequency(r))
                local unit = self.quotes[r]
                ui.fit(b.source.caption,13,unit and money(unit) or "No quote")
                ui.fit(b.cost,14,money(unit and unit*r.qty))
            end
        end
    end
end

-- The first session charge and the first run can occur at different times.
-- Show the next repeat after the current boundary, independently of Apply.
local function repeats(r,run,minute)
    if r.perRun then
        local every = r.every or 1
        local nextRun = 1+math.ceil(run/every)*every
        return frequency(r).."  ·  Next Run "..nextRun
    end
    if not r.every then return "Session start" end
    if not minute then return frequency(r).."  ·  From start" end
    return frequency(r).."  ·  Next "..(minute-minute%r.every+r.every).." min"
end

-- A single non-interactive flyout for expense summaries. Fit even a full
-- 30-item preset inside the dashboard by splitting long lists in two.
local function breakdown(v)
    local tip = box(v.frame,0,0,1,1)
    v.tip = tip
    tip:SetFrameStrata("TOOLTIP")
    tip:SetClampedToScreen(true)
    tip:Hide()
    tip.border = ui.framed(tip,0,0,390,90,ui.line,ui.surface)
    tip.rule = ui.rect(tip,0,0,390,2,mint,"ARTWORK")
    tip.title = label(tip,13,7,365,24,14,"",mint,nil,true)
    tip.footer = label(tip,13,0,365,25,12,"",muted)
    tip.rows = {}
    local function bind(owner)
        owner:EnableMouse(true)
        owner:SetScript("OnEnter",function()
            tip.owner=owner
            v:Breakdown()
        end)
        local function hide()
            if tip.owner==owner then tip.owner=nil tip:Hide() end
        end
        owner:SetScript("OnLeave",hide)
        owner:SetScript("OnHide",hide)
    end
    bind(v.preview)
    bind(v.recurring)
end

function View:Breakdown()
    local tip,p = self.tip,self.preset
    if not tip.owner then return end
    local plan = tip.owner==self.recurring
    local lines = plan and p and p.items or self.preview.lines
    if not p or not lines or #lines==0 or plan~=(self.page=="Presets") then
        tip:Hide()
        return
    end
    local rows = #lines>15 and math.ceil(#lines/2) or #lines
    local width,height = rows<#lines and 800 or 400,64+rows*20
    tip:ClearAllPoints()
    tip:SetSize(width,height)
    if plan then tip:SetPoint("BOTTOMRIGHT",tip.owner,"TOPRIGHT",0,6)
    else tip:SetPoint("TOPRIGHT",tip.owner,"BOTTOMRIGHT",0,-6) end
    place(tip.border,tip,0,0,width,height)
    place(tip.rule,tip,0,0,width,2)
    ui.fit(tip.title,14,(plan and "Cost schedule" or "To add").."  ·  "..p.name)
    local footer = "Apply checks prices again."
    if plan then
        footer = (p.auto and "Auto on" or "Manual").."   ·   Start  "..money(self.once).."   ·   Run 1  "..money(self.each)
    end
    place(tip.footer,tip,13,height-30,374,24)
    ui.fit(tip.footer,12,footer)
    local s = self.session
    local active = s and s.state~="stopped"
    local run,minute = active and #s.runs or 0,active and E.Minute(s) or nil
    for i,line in ipairs(lines) do
        local row = tip.rows[i]
        if not row then
            row = box(tip,0,0,400,20)
            row.name = label(row,13,0,208,20,12,"")
            row.detail = label(row,225,0,162,20,12,"",mint,"RIGHT")
            tip.rows[i]=row
        end
        place(row,tip,i>rows and 400 or 0,32+((i-1)%rows)*20,400,20)
        local name,detail = line.name,line.cost
        if plan then
            local info = self.c:Metadata(line.item)
            name = line.qty.."× "..(info and info.name or "Item "..line.item)
            detail = repeats(line,run,minute)
        end
        place(row.name,row,13,0,plan and 186 or 276,20)
        place(row.detail,row,plan and 205 or 295,0,plan and 182 or 92,20)
        ui.fit(row.name,12,name)
        ui.fit(row.detail,12,detail)
        row:Show()
    end
    for i=#lines+1,#tip.rows do tip.rows[i]:Hide() end
    tip:Show()
end

function View:PreviewCharges()
    local p,preview = self.preset,self.preview
    self.previewMinute = self.session and E.Minute(self.session)
    self.pendingItems = {}
    local amount,reason,entries,missing
    if not p then reason = "Create a preset in the library."
    elseif #p.items==0 then reason = "This preset has no items."
    elseif not self.running then reason = "Start or resume a session to add charges."
    else
        amount,reason,entries,missing = E.Plan(self.c,self.session,p,self.run)
    end
    if missing then self.pendingItems[missing]=true end
    -- Keep missing prices retryable, including providers without item events.
    enable(self.apply,amount and amount>0 or missing)
    if amount==0 then reason=nothingDue(self.run) end
    if self.page=="Presets" then return reason end
    preview.lines = {}
    local names = {}
    for i,e in ipairs(entries or {}) do
        local info = self.c:Metadata(e.item)
        if not info or not info.name then self.pendingItems[e.item]=true end
        local name = e.qty.."× "..(info and info.name or "Item "..e.item)
        preview.lines[i] = {name=name.."  ·  "..scope(e.run,e.minute),cost=money(e.value)}
        if i<=2 then names[i]=name end
    end
    if #preview.lines>2 then names[3]="+"..(#preview.lines-2).." more" end
    ui.fit(preview.items,12,reason or table.concat(names,"   ·   "))
    ui.fit(preview.total,13,amount and money(amount) or "—")
    preview.amount = amount
    self:Totals()
    self:Breakdown()
end

function View:Totals()
    local c,s = self.c,self.session
    local t = s and addon.Totals(s.total,c.options.expenses,false) or {}
    local totals = {t.gross,t.costs,t.financial,t.financialRate}
    for i,value in ipairs(self.stats) do ui.fit(value,18,money(totals[i])) end
    self.netLabel:SetText(c.options.expenses and "NET PROFIT" or "GROSS TOTAL")
    local pending = self.preview.amount or 0
    self.projectedCosts:SetShown(pending>0)
    self.projectedNet:SetShown(pending>0)
    if pending>0 then
        -- Manual Apply enables deductions, including any previously recorded costs.
        local netLabel = c.options.expenses and "After Apply" or "Net after Apply"
        ui.fit(self.projectedCosts,11,"After Apply  "..money(t.costs+pending))
        ui.fit(self.projectedNet,11,netLabel.."  "..money(t.net-pending))
    end
end

function View:Refresh(message)
    local c = self.settings.d.expensePreview or self.settings.c
    local s,db = c.session,c.expenseDB
    local run = s and s.current and s.current.index
    if c~=self.c or self.session~=s or self.current~=run then
        self:Close()
        self.c,self.session,self.current,self.run = c,s,run,run
        self.first,self.offset = 0,0
        self.preset = E.Match(db,s,true) or E.Match(db,s) or db.presets[1]
        self.item:SetText("")
    end
    local sample = c~=self.settings.c
    if sample and self.page=="Options" then self.page="Presets" end
    self.tabs.Options:SetShown(not sample)
    self.running = s and s.state=="running" and not c.readOnly and not c.pricingLocked
    self.state,self.amountSeen,self.deductSeen = s and s.state,s and s.total.costs,c.options.expenses
    local ledger,options = self.page=="Ledger",self.page=="Options"
    for name,b in pairs(self.tabs) do b:Select(self.page==name) end
    self.options:SetShown(options)
    self.work:SetShown(not options)
    self.toggle:SetShown(not options)
    self.toggle:Select(c.options.expenses==true)
    enable(self.toggle,not c.pricingLocked)
    self.context:SetText(sample and "SAMPLE ONLY" or s and (s.state=="running" and "LIVE SESSION" or s.state:upper()) or "IDLE")
    if options then return end
    self.library:SetShown(not ledger)
    self.summary:SetShown(ledger)
    self.details:SetShown(ledger or self.preset~=nil)
    self.noSelection:SetShown(not ledger and not self.preset)
    self.form:SetShown(not ledger)
    self.tools:SetShown(ledger)
    place(self.list,self.details,0,ledger and 122 or 85,602,257)
    self.newItem:SetShown(not ledger)
    local p = self.preset
    self.first=clamp(self.first,#db.presets,#self.presets)
    for i,b in ipairs(self.presets) do
        local entry = db.presets[self.first+i]
        b:SetShown(entry~=nil)
        if entry then
            b:Select(entry==p)
            ui.fit(b.caption,14,entry.name)
            ui.fit(b.sub,11,(entry.auto and "Auto · " or "")..(entry.place or "Unassigned"))
        end
    end
    enable(self.new,not c.expensesLocked)
    self.count:SetText(#db.presets.." saved")
    self.libraryTrack:SetShown(#db.presets>#self.presets)
    if #db.presets>#self.presets then
        local h = 332*#self.presets/#db.presets
        place(self.libraryTrack,self.library,188,40+332*self.first/#db.presets,3,h)
    end
    self.noSelection:SetText(c.expensesLocked and "Unknown preset data preserved. Editing is disabled." or "Create a preset to reuse supplies across sessions.")
    if not ledger and not p then return end
    local reason
    if not ledger then
        ui.fit(self.heading,16,p.name)
        local history = c.history and c.history.db or {}
        local assigned = p.place and addon.FarmName(history,p.place,p.profile)
        if p.profile and p.profile>0 and assigned==p.place then assigned="Farm removed" end
        ui.fit(self.farm.caption,13,assigned or "Assign farm")
        self.auto:Select(p.auto==true)
        enable(self.auto,p.place and assigned~="Farm removed" and not c.pricingLocked)
        local once,each,intervals = 0,0,false
        self.quotes={}
        for _,r in ipairs(p.items) do
            local unit = E.Quote(c,r)
            if r.every then intervals=true end
            self.quotes[r]=unit
            if not unit then reason="Choose a unit cost for missing quotes."
            elseif r.perRun then each=each+unit*r.qty
            else once=once+unit*r.qty end
        end
        self.once,self.each = once,each
        self.recurring:SetShown(intervals and not reason)
        ui.fit(self.estimate,13,reason or (intervals and "Initial cost  "..money(once+each).."  ·  Recurring costs  ›"
            or "Session  "..money(once).."     Each run  "..money(each)))
        reason = self:PreviewCharges()
        self:Breakdown()
    else
        ui.fit(self.choose.caption,13,p and p.name or "Create a preset first")
        enable(self.choose,p~=nil)
        self.scope.caption:SetText(self.run and scope(self.run) or "Session only")
        enable(self.scope,s and #s.runs>0)
        enable(self.manual,self.running)
        ui.fit(self.zone,14,s and (s.profilePlace or s.farm) or "No session")
        self:PreviewCharges()
    end
    self:Rows()
    local target = self.run
    local caption = target and "Apply · Run "..target or "Apply · Session"
    self.apply.caption:SetText(caption)
    local help = ledger and "Hover over To add for details. Apply checks prices again."
        or self.recurring:IsShown() and "Hover over Recurring costs to see the schedule."
        or "Choose a frequency and a unit cost for each item."
    if not self.running then
        help = ledger and "Start or resume a session to record expenses."
            or "Edit frequency and unit cost here. Start or resume to apply."
    elseif not target then help="Session only. Per-run supplies need a selected run." end
    ui.fit(self.feedback,12,message or self.running and reason or help)
end

local function library(v,f)
    local lib = box(f,0,0,194,438,ui.surface)
    v.library = lib
    label(lib,11,8,102,25,12,"PRESETS",mint,nil,true)
    v.count = label(lib,110,8,73,25,12,"",muted,"RIGHT")
    local function scroll(step)
        v.first = v.first+step
        v:Refresh()
    end
    wheel(lib,scroll)
    v.presets = {}
    for i=1,6 do
        local b = tab(lib,8,40+(i-1)*56,178,53,"",function()
            v:SelectPreset(v.c.expenseDB.presets[v.first+i])
        end)
        place(b.caption,b,8,3,162,23)
        b.caption:SetJustifyH("LEFT")
        b.sub = label(b,8,26,162,20,11,"",muted)
        wheel(b,scroll)
        v.presets[i]=b
    end
    v.new = button(lib,10,395,174,"+ New preset",function() v:Name() end,"primary")
    v.libraryTrack = ui.rect(lib,188,40,3,332,mint,"ARTWORK")
    v.noSelection = label(f,207,168,600,50,15,"",muted,"CENTER")
    local form = box(v.details,0,0,602,82)
    v.form = form
    v.heading = label(form,4,0,386,30,16,"",nil,nil,true)
    v.rename = button(form,403,0,96,"Rename",function() v:Name(v.preset) end)
    v.delete = button(form,506,0,94,"Delete",function()
        local p = v.preset
        v:Prompt("Delete "..p.name.."?","delete",function()
            local presets = v.c.expenseDB.presets
            for i,entry in ipairs(presets) do
                if entry==p then table.remove(presets,i) break end
            end
            v.preset,v.offset = presets[1],0
            v.item:SetText("")
        end)
    end,"destructive")
    label(form,4,42,45,30,12,"Farm",muted)
    v.farm = selector(button(form,47,42,315,"",function() v:Farm() end))
    v.auto = ui.option(ui.button(form,370,42,230,30,"Charge automatically",function()
        local err = E.Automatic(v.c.expenseDB,v.preset)
        if not err and v.preset.auto and not v.c.pricingLocked then
            v.c.options.expenses,v.c.pricing.expenses=true,true
            v.c.panel:Refresh()
        end
        v:Refresh(err or (v.preset.auto and "Auto on. Deductions enabled. Existing runs stay unchanged." or "Auto off. Recorded charges stay intact."))
    end))
    local add = box(v.details,0,347,602,33)
    v.newItem=add
    v.item = input(add,1,1,237,"Item ID or Shift-click a bag item")
    ui.bindItemInput(v.item)
    v.item:HookScript("OnTextChanged",function() v.waiting=nil end)
    v.item:SetScript("OnEnterPressed",function() v:Add() end)
    v.add = button(add,244,1,88,"+ Add item",function() v:Add() end)
    v.estimate = label(add,337,1,260,30,13,"",mint,"RIGHT")
    v.recurring = box(add,337,1,260,30)
end

local function ledger(v,f)
    local panel = box(f,0,0,194,438,ui.surface)
    v.summary = panel
    label(panel,13,8,169,25,12,"THIS SESSION",mint,nil,true)
    v.zone = label(panel,13,36,169,24,14,"",nil,nil,true)
    ui.rect(panel,12,70,170,1,ui.line)
    v.stats={}
    for i,name in ipairs({"GROSS","EXPENSES","NET PROFIT","GOLD / H"}) do
        local y = 87+(i-1)*84
        local title = label(panel,14,y,165,22,12,name,i==4 and mint or muted,nil,true)
        if i==3 then v.netLabel=title end
        v.stats[i] = label(panel,14,y+23,165,32,18,"",nil,nil,true)
        if i==2 then v.projectedCosts = label(panel,14,y+55,165,20,11,"",muted) end
        if i==3 then v.projectedNet = label(panel,14,y+55,165,20,11,"",muted) end
    end
    local tools = box(v.details,0,0,602,119)
    v.tools=tools
    label(tools,2,1,245,24,12,"Preset to apply",muted)
    label(tools,261,1,158,24,12,"Run items & manual costs",muted)
    v.choose = selector(button(tools,1,29,249,"",function()
        local list,names,index = v.c.expenseDB.presets,{}
        for i,p in ipairs(list) do
            names[i]=p.name
            if p==v.preset then index=i end
        end
        v:Choose("presets","Choose preset",names,index,function(i) v:SelectPreset(list[i]) end)
    end))
    v.scope = selector(button(tools,259,29,159,"",function()
        local names={"Session only"}
        for i in ipairs(v.session.runs) do names[i+1]=scope(i) end
        v:Choose("runs","Charge to",names,(v.run or 0)+1,function(i)
            v.run=i>1 and i-1 or nil
            v:Refresh()
        end)
    end))
    v.manual = button(tools,429,29,170,"+ Manual cost",function() v:Manual() end)
    local preview = box(tools,1,70,599,40,ui.surface)
    v.preview=preview
    ui.rect(preview,0,0,2,40,mint,"BORDER")
    label(preview,11,0,59,40,12,"TO ADD",mint,nil,true)
    preview.items = label(preview,73,0,408,40,12,"")
    preview.total = label(preview,485,0,103,40,13,"",mint,"RIGHT",true)
end

function addon.NewExpenseView(settings,f)
    local v = setmetatable({settings=settings,page="Presets",frame=f,tabs={},offset=0,first=0},View)
    local labels = {"Preset library","Session ledger","Options"}
    for i,key in ipairs({"Presets","Ledger","Options"}) do
        v.tabs[key] = tab(f,13+(i-1)*133,9,130,32,labels[i],function() v:ShowPage(key) end)
    end
    v.context=label(f,418,10,166,30,12,"",mint,"RIGHT",true)
    v.toggle=ui.option(ui.button(f,605,10,218,30,"Deduct expenses",function()
        local c = v.c
        if c.pricingLocked then return end
        c.options.expenses = not c.options.expenses
        c.pricing.expenses = c.options.expenses
        c.panel:Refresh()
        v:Refresh()
    end))
    v.options=box(f,0,53,476,440)
    local work = box(f,14,51,810,438)
    v.work = work
    v.details = box(work,208,0,602,438)
    library(v,work)
    ledger(v,work)
    breakdown(v)
    buildRows(v,v.details)
    ui.rect(v.details,0,388,600,1,ui.line)
    v.feedback=label(v.details,0,396,444,34,12,"",muted)
    v.hint=label(v.details,0,396,444,34,12,"",mint)
    v.hint:Hide()
    v.apply=button(v.details,452,399,147,"Apply",function() v:Apply() end,"primary")
    dialogs(v,f)
    f:SetScript("OnHide",function() v:Close() end)
    local elapsed=0
    f:SetScript("OnUpdate",function(_,dt)
        elapsed = elapsed+dt
        if elapsed<.5 or not v.c then return end
        elapsed=0
        local s=v.c.session
        if s~=v.session or v.current~=(s and s.current and s.current.index)
            or v.state~=(s and s.state) or v.amountSeen~=(s and s.total.costs)
            or v.deductSeen~=v.c.options.expenses then
            if v.page=="Options" then v.settings:Refresh() else v:Refresh() end
        elseif v.page=="Ledger" then
            if s and v.previewMinute~=E.Minute(s) then v:PreviewCharges() else v:Totals() end
        elseif v.page=="Presets" and v.preset and s and v.previewMinute~=E.Minute(s) then
            v:Refresh()
        end
    end)
    return v
end

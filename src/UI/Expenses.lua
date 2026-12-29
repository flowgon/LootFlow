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

local function scope(run)
    return run and "Run "..run or "Session"
end

local function clamp(offset,n,limit)
    return math.max(0,math.min(offset,n-limit))
end

function View:Close()
    self.modal:Hide()
    self.name:ClearFocus()
    self.item:ClearFocus()
    self.waiting,self.confirm,self.pick = nil,nil,nil
end

function View:ShowPage(page)
    self:Close()
    self.page,self.offset = page,0
    if page=="Presets" then self.run=self.current end
    if page=="Options" then return self.settings:Refresh() end
    self:Refresh()
end

function View:Choices()
    self.start = clamp(self.start,#self.choices,#self.buttons)
    for i,b in ipairs(self.buttons) do
        local k = i+self.start
        b:SetShown(self.choices[k]~=nil)
        if self.choices[k] then
            b:Select(k==self.selected)
            ui.fit(b.caption,13,self.choices[k])
        end
    end
    enable(self.prev,self.start>0)
    enable(self.next,self.start+#self.buttons<#self.choices)
end

function View:Prompt(title,kind,fn,value)
    self:Close()
    self.modal:Show()
    self.menu:SetShown(kind=="menu")
    self.dialog:SetShown(kind~="menu")
    self.confirm = fn
    ui.fit(self.title,15,title)
    self.error:SetText("")
    self.save.caption:SetText(kind=="delete" and "Delete" or "Save")
    self.name.holder:SetShown(kind=="name")
    self.amountFrame:SetShown(kind=="money")
    self.warning:SetShown(kind=="delete")
    if kind=="money" then self.amount:Set(value)
    elseif kind=="name" then self.name:SetText(value or "") self.name:SetFocus() end
end

function View:Choose(title,choices,selected,fn)
    self:Prompt(title,"menu")
    self.pick,self.choices,self.selected = fn,choices,selected
    self.start = (selected or 1)-1
    ui.fit(self.menuTitle,15,title)
    self:Choices()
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
    local m = box(mask,313,125,390,386,ui.surface)
    m:EnableMouse(true)
    v.menu,v.buttons = m,{}
    ui.rect(m,0,0,390,2,mint,"BORDER")
    v.menuTitle = label(m,16,10,360,29,15,"",mint,nil,true)
    for i=1,8 do
        v.buttons[i] = tab(m,12,43+35*(i-1),366,34,"",function()
            local choose = v.pick
            v:Close()
            if choose then choose(v.start+i) end
        end)
    end
    local function scroll(delta) v.start=v.start+delta v:Choices() end
    v.prev = button(m,13,340,65,"<",function() scroll(-8) end)
    v.next = button(m,84,340,65,">",function() scroll(8) end)
    button(m,276,340,102,"Cancel",function() v:Close() end)
    wheel(m,scroll)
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
    self:Choose("Assign to farm",names,selected,function(i)
        local a = farms[i-1] or {}
        if p.place~=a.place or p.profile~=a.profile then
            p.place,p.profile,p.auto = a.place,a.profile,nil
        end
        self:Refresh()
    end)
end

function View:Source(r,name)
    local names,selected = {},1
    for i,key in ipairs(E.sources) do
        names[i] = addon.PriceLabels[key] or "Fixed cost per item"
        if r.source==key then selected=i end
    end
    self:Choose("Unit cost source  ·  "..name,names,selected,function(i)
        local key = E.sources[i]
        if key=="fixed" then
            self:Prompt("Fixed cost per item","money",function()
                local n = self.amount:Read()
                if not n then return "Enter a positive amount. Silver and copper must be 0–99." end
                r.fixed,r.source = n,key
            end,r.fixed)
        else r.source=key self:Refresh() end
    end)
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
    elseif success and self.missing and self.missing[id] then self:Refresh() end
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

function View:Apply()
    local n,reason = E.Apply(self.c,self.session,self.preset,self.run)
    if n and n>0 then self:ShowPage("Ledger") end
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
    label(f,11,0,164,25,12,"Item",muted)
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
        b.frequency = selector(button(b,272,7,91,"",function()
            b.row.perRun=not b.row.perRun
            v:Refresh()
        end,"filter"),"swap")
        hint(v,b.frequency,function()
            return b.row.perRun and "Click to charge once per session instead."
                or "Click to charge for each run instead."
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
    v.track = ui.rect(f,598,26,3,228,ui.line)
    v.thumb = ui.rect(f,598,26,3,228,mint,"ARTWORK")
end

function View:Rows()
    local ledger = self.page=="Ledger"
    local entries = ledger and E.Rows(self.session) or self.preset and self.preset.items or {}
    local n,size = #entries,#self.rows
    self.offset=clamp(self.offset,n,size)
    self.track:SetShown(n>size)
    self.thumb:SetShown(n>size)
    if n>size then
        local h = math.max(12,228*size/n)
        place(self.thumb,self.list,598,26+(228-h)*self.offset/(n-size),3,h)
    end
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
                b.scope:SetText(scope(r.run))
                ui.fit(b.unit,13,money(r.unit))
                ui.fit(b.cost,14,money(r.amount))
            else
                ui.fit(b.frequency.caption,13,r.perRun and "Each run" or "Session")
                local unit = self.quotes[r]
                ui.fit(b.source.caption,13,unit and money(unit) or "No quote")
                ui.fit(b.cost,14,money(unit and unit*r.qty))
            end
        end
    end
end

function View:Totals()
    local c,s = self.c,self.session
    local t = s and addon.Totals(s.total,c.options.expenses,false) or {}
    local totals = {t.gross,t.costs,t.financial,t.financialRate}
    for i,value in ipairs(self.stats) do ui.fit(value,18,money(totals[i])) end
    self.netLabel:SetText(c.options.expenses and "NET PROFIT" or "GROSS TOTAL")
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
    self.newItem:SetShown(not ledger)
    self:Totals()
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
        local once,each = 0,0
        self.quotes={}
        for _,r in ipairs(p.items) do
            local unit = E.Quote(c,r)
            self.quotes[r]=unit
            if not unit then reason="Choose a unit cost for missing quotes."
            elseif r.perRun then each=each+unit*r.qty
            else once=once+unit*r.qty end
        end
        ui.fit(self.estimate,13,reason or ("Session  "..money(once).."     Each run  "..money(each)))
    else
        ui.fit(self.choose.caption,13,p and p.name or "Create a preset first")
        enable(self.choose,p~=nil)
        self.scope.caption:SetText(self.run and scope(self.run) or "Session only")
        enable(self.scope,s and #s.runs>0)
        enable(self.manual,self.running)
        ui.fit(self.zone,14,s and (s.profilePlace or s.farm) or "No session")
    end
    self:Rows()
    local target = ledger and self.run or run
    local caption = target and "Apply · Run "..target or "Apply · Session"
    self.apply.caption:SetText(caption)
    enable(self.apply,self.running and p and #p.items>0)
    local help = ledger and "Apply adds missing charges only. Corrections affect this session only."
        or "Click frequency to switch timing or unit cost to choose a price source."
    if not self.running then
        help = ledger and "Start or resume a session to record expenses."
            or "Edit frequency and unit cost here. Start or resume to apply."
    elseif not target then help="Session only. Per-run supplies need a selected run." end
    ui.fit(self.feedback,12,message or help)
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
    end
    local tools = box(v.details,0,0,602,83)
    v.tools=tools
    label(tools,2,1,245,24,12,"Preset",muted)
    label(tools,261,1,158,24,12,"Run items & manual costs",muted)
    v.choose = selector(button(tools,1,29,249,"",function()
        local list,names,index = v.c.expenseDB.presets,{}
        for i,p in ipairs(list) do
            names[i]=p.name
            if p==v.preset then index=i end
        end
        v:Choose("Choose preset",names,index,function(i) v:SelectPreset(list[i]) end)
    end))
    v.scope = selector(button(tools,259,29,159,"",function()
        local names={"Session only"}
        for i in ipairs(v.session.runs) do names[i+1]=scope(i) end
        v:Choose("Charge to",names,(v.run or 0)+1,function(i)
            v.run=i>1 and i-1 or nil
            v:Refresh()
        end)
    end))
    v.manual = button(tools,429,29,170,"+ Manual cost",function() v:Manual() end)
    ui.rect(tools,0,76,600,1,ui.line)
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
        elseif v.page=="Ledger" then v:Totals() end
    end)
    return v
end

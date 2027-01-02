local _,addon = ...
local ui = addon.Graphite
local kit = ui.dashboard
local label,card,wheel = kit.label,kit.card,kit.wheel
local mint,muted,white = ui.mint,ui.muted,{.96,.97,.99}

local function action(f,x,y,w,text,fn,style)
    return ui.action(ui.button(f,x,y,w,30,text,fn),style)
end

local function picture(f,x,y,size)
    return ui.place(f:CreateTexture(nil,"OVERLAY"),f,x,y,size,size)
end

local function portrait(t,b)
    t:SetTexture(134400)
    if b.display and SetPortraitTextureFromCreatureDisplayID then
        pcall(SetPortraitTextureFromCreatureDisplayID,t,b.display)
    end
end

local function readable(v)
    if not issecretvalue or not issecretvalue(v) then return v end
end

local function itemID(v)
    v=readable(v)
    if type(v)=="number" and v>0 and v<1e9 and v%1==0 then return v end
end

-- Read-only. Store item IDs, never bag coordinates, links or cursor contents.
function addon.RouteItem(id)
    if not id then return "Keep equipped" end
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local name = get and readable(get(id))
    local icon = instant and readable(select(5,instant(id)))
    return name or ("Item #"..id),icon or 134400
end

local function scanBags(seen)
    local items = {}
    local api = C_Container
    local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if not (api and api.GetContainerNumSlots and api.GetContainerItemID and instant) then return items end
    for bag=0,4 do
        for pos=1,readable(api.GetContainerNumSlots(bag)) or 0 do
            local id=itemID(api.GetContainerItemID(bag,pos))
            if id and not seen[id] and readable(select(4,instant(id)))=="INVTYPE_TRINKET" then
                local name,icon=addon.RouteItem(id)
                items[#items+1]={id=id,name=name,icon=icon}
                seen[id]=true
            end
        end
    end
    table.sort(items,function(a,b) return a.name<b.name end)
    return items
end

local function equipped(slot)
    if GetInventoryItemID then return itemID(GetInventoryItemID("player",slot)) end
end

local function trinkets()
    local items,seen={},{}
    for slot=13,14 do
        local ok,id=pcall(equipped,slot)
        if ok and id then
            local name,icon=addon.RouteItem(id)
            items[#items+1]={id=id,name=name,icon=icon,worn=slot}
            seen[id]=true
        end
    end
    local pinned=#items
    local ok,bag=pcall(scanBags,seen)
    if ok then
        for _,item in ipairs(bag) do items[#items+1]=item end
    end
    return items,pinned
end

local function clamp(i,n,limit)
    return math.max(0,math.min(i,n-limit))
end

local function copy(steps)
    local list={}
    for i,b in ipairs(steps) do
        list[i]={name=b.name,id=b.id,display=b.display,[13]=b[13],[14]=b[14]}
    end
    return list
end

local function snapshot(steps)
    local list=copy(steps)
    for _,b in ipairs(list) do b.display=nil end
    return list
end

local function unused(e)
    local choices,used={},{}
    for _,b in ipairs(e.steps) do
        used[b.name:lower()]=true
        if b.id then used[b.id]=true end
    end
    for _,b in ipairs(e.catalog) do
        if not used[b.name:lower()] and not used[b.id] then choices[#choices+1]=b end
    end
    return choices
end

local function makePicker(e)
    local cover = ui.place(CreateFrame("Frame",nil,e),e,0,0,838,468)
    e.picker=cover
    if cover.SetFrameLevel then cover:SetFrameLevel(e:GetFrameLevel()+8) end
    cover:EnableMouse(true)
    ui.rect(cover,0,0,838,468,{0,0,0,.53})
    local f = card(cover,228,40,382,388)
    f:EnableMouse(true)
    cover:SetScript("OnMouseDown",function() cover:Hide() end)
    cover:Hide()
    ui.rect(f,0,0,382,2,mint,"BORDER")
    local title=label(f,15,7,281,32,16,"",white,nil,true)
    cover.close=action(f,301,8,68,"Close",function() cover:Hide() end)
    local scroll=kit.scrollbar(f,373,49,287)
    cover.rows={}
    cover.note=label(f,14,342,350,34,13,"",muted)
    local function draw(delta)
        local items,pinned=cover.items,cover.pinned
        cover.offset=clamp(cover.offset+delta,#items,#cover.rows)
        scroll(cover.offset,#items-pinned,#cover.rows-pinned)
        for i,row in ipairs(cover.rows) do
            local b=items[i<=pinned and i or i+cover.offset]
            row.entry=b
            row:SetShown(b~=nil)
            if b then
                if cover.slot then row.icon:SetTexture(b.icon) else portrait(row.icon,b) end
                ui.fit(row.name,14,b.name)
                row.extra:SetText(b.worn and ("Equipped · "..b.worn) or cover.slot and ("#"..b.id) or "+")
                row.line:SetShown(b.worn~=nil)
            end
        end
        if cover.slot then
            cover.note:SetText(#items==0 and "No trinkets found." or
                (pinned.." equipped   ·   "..(#items-pinned).." in bags   ·   Plan slot "..cover.slot))
        else
            cover.note:SetText(#items==0 and "No more bosses to add." or ("Choose a boss to add.    "..#items.." available"))
        end
    end
    wheel(cover,draw)
    wheel(f,draw)
    local function choose(row)
        local b,slot=row.entry,cover.slot
        if not b or not cover:IsVisible() then return end
        if slot then
            local current=e.steps[e.index]
            if current[27-slot]==b.id then
                cover.note:SetText("Already assigned to the other slot.")
                return
            end
            local found=false
            cover.items,cover.pinned=trinkets()
            for _,item in ipairs(cover.items) do if item.id==b.id then found=true end end
            if not found then
                draw(0)
                cover.note:SetText("Trinkets changed. Choose again.")
                return
            end
            e:Remember()
            current[slot]=b.id
            e:Render()
        else
            e:Append({b})
        end
        cover:Hide()
    end
    for i=1,8 do
        local row=ui.button(f,12,49+(i-1)*36,354,34,"",choose)
        cover.rows[i]=row
        ui.rect(row,0,0,354,34,ui.surface)
        row.line=ui.rect(row,0,0,2,34,mint,"BORDER")
        row.icon=picture(row,7,3,28)
        row.name=label(row,44,0,204,34,14,"",white)
        row.extra=label(row,250,0,94,34,13,"",mint,"RIGHT")
        wheel(row,draw)
    end
    function cover:Open(slot)
        e.name:ClearFocus()
        self.slot,self.offset=slot,0
        if slot then self.items,self.pinned=trinkets()
        else self.items,self.pinned=unused(e),0 end
        ui.fit(title,16,slot and ("Trinkets  ·  For slot "..slot) or e.place)
        draw(0)
        self:Show()
    end
end

local function makeOrder(e)
    local f=card(e,0,50,341,361)
    label(f,11,7,96,31,13,"BOSS ORDER",mint)
    e.add=action(f,112,7,94,"+ Add boss",function() e.picker:Open() end)
    e.all=action(f,211,7,119,"Add all bosses",function() e:Append(unused(e)) end,"primary")
    e.count=label(f,212,7,117,30,13,"",muted,"RIGHT")
    e.empty=label(f,10,109,321,76,15,"",muted,"CENTER")
    e.scroll=kit.scrollbar(f,335,46,267)
    e.rows={}
    local function more(delta)
        e.offset=clamp(e.offset+delta,#e.steps,#e.rows)
        e:Render()
    end
    wheel(f,more)
    local function target()
        for _,b in ipairs(e.rows) do
            if b:IsShown() and b:IsMouseOver() then return b.index end
        end
    end
    local function finish()
        e:SetScript("OnUpdate",nil)
        for _,b in ipairs(e.rows) do b.marker:Hide() end
        e.drag=nil
    end
    e:SetScript("OnHide",finish)
    for i=1,4 do
        local b=ui.button(f,9,46+(i-1)*68,322,63,"",function(row) e:Select(row.index) end)
        e.rows[i]=b
        b.fill=ui.rect(b,0,0,322,63,ui.surface)
        b.line=ui.rect(b,0,0,3,63,mint,"BORDER")
        b.marker=ui.rect(b,0,0,322,2,mint,"OVERLAY")
        b.marker:Hide()
        b.num=label(b,5,0,25,63,13,"",muted,"CENTER")
        b.icon=picture(b,31,12,39)
        b.title=label(b,78,6,181,25,15,"",white,nil,true)
        b.meta=label(b,78,31,181,24,13,"",muted)
        b.items={[13]=picture(b,263,18,24),[14]=picture(b,291,18,24)}
        wheel(b,more)
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart",function()
            e:Select(b.index)
            e.drag=b.index
            e:SetScript("OnUpdate",function()
                local to=target()
                for _,r in ipairs(e.rows) do
                    local active=to~=nil and r.index==to and to~=e.drag
                    r.marker:SetShown(active)
                    if active then ui.place(r.marker,r,0,to>e.drag and 61 or 0,322,2) end
                end
            end)
        end)
        b:SetScript("OnDragStop",function()
            local from,to=e.drag,target()
            finish()
            if from and to then e:Move(from,to) end
        end)
    end
    label(f,12,321,139,30,12,"Drag to reorder",muted)
    local function arrow(x,delta)
        local b=action(f,x,321,36,"",function() e:Move(e.index,e.index+delta) end)
        b.arrow=ui.icon(b,"right",9,6,18,muted)
        b.arrow:SetRotation(-delta*math.pi/2)
        return b
    end
    e.up,e.down=arrow(157,-1),arrow(198,1)
    e.remove=action(f,239,321,92,"Remove",function()
        if not e.steps[e.index] then return end
        e:Remember()
        table.remove(e.steps,e.index)
        e:Select(math.min(e.index,#e.steps))
    end,"destructive")
end

local function makeDetail(e)
    local f=card(e,351,50,487,361)
    e.blank=label(f,18,125,451,94,15,"Select a boss to plan both trinket slots.",muted,"CENTER")
    local d=ui.place(CreateFrame("Frame",nil,f),f,0,0,487,361)
    e.detail=d
    d.number=label(d,14,9,119,23,13,"",mint)
    d.after=label(d,134,9,338,23,13,"",muted,"RIGHT")
    d.icon=picture(d,14,37,44)
    d.title=label(d,68,34,400,29,19,"",white,nil,true)
    d.meta=label(d,68,61,400,21,13,"",muted)
    for slot=13,14 do
        local r=card(d,12,94+(slot-13)*65,463,60)
        d[slot]=r
        ui.rect(r,0,0,463,60,ui.surface,"BORDER")
        label(r,3,0,37,60,13,tostring(slot),muted,"CENTER")
        r.icon=picture(r,40,13,34)
        r.item=label(r,83,5,213,27,15,"",white,nil,true)
        r.meta=label(r,83,30,218,23,12,"",muted)
        r.clear=action(r,309,15,62,"Clear",function()
            e:Remember()
            e.steps[e.index][slot]=nil
            e:Render()
        end)
        r.change=action(r,377,15,78,"Change",function() e.picker:Open(slot) end)
    end
    d.use=action(d,13,231,123,"Use equipped",function()
        local a,b=equipped(13),equipped(14)
        if not (a or b) or a==b then
            ui.fit(e.note,13,"Equip distinct trinkets to copy this pair.")
            return
        end
        e:Remember()
        local step=e.steps[e.index]
        step[13],step[14]=a,b
        e:Render()
    end)
    label(d,148,231,321,30,13,"Copy the trinkets you’re wearing.",muted)
    d.note=label(d,14,268,457,36,13,"",muted)
    ui.rect(d,14,310,459,1,ui.line)
    label(d,14,317,100,34,13,"Next boss",muted)
    d.next=label(d,116,317,354,34,14,"",white,"RIGHT")
end

local function changes(steps,i)
    if i==1 then return "Run start" end
    local n=0
    for slot=13,14 do
        local id=steps[i][slot]
        if id then
            local j=i-1
            while j>0 and not steps[j][slot] do j=j-1 end
            if j==0 or steps[j][slot]~=id then n=n+1 end
        end
    end
    return n==0 and "Keep equipped" or n==1 and "1 change" or "2 changes"
end

local function enable(b,value)
    b:SetEnabled(value)
    b:SetAlpha(value and 1 or .42)
end

function addon.NewRouteBuilder(host,gear,save)
    local e=card(host,-264,0,838,468)
    if e.SetFrameLevel then e:SetFrameLevel(host:GetFrameLevel()+8) end
    e:EnableMouse(true)
    ui.rect(e,0,0,838,468,ui.surface,"BORDER")
    e:Hide()
    label(e,12,7,92,32,13,"ROUTE NAME",mint)
    ui.framed(e,106,7,264,32,ui.line,ui.bar,"BORDER","ARTWORK")
    e.name=ui.place(CreateFrame("EditBox",nil,e),e,115,7,246,32)
    e.name:SetAutoFocus(false)
    ui.inputFont(e.name)
    e.name:SetScript("OnHide",function(b) b:ClearFocus() end)
    e.name:SetScript("OnEscapePressed",function(b) b:ClearFocus() end)
    e.name:SetScript("OnEnterPressed",function(b) b:ClearFocus() end)
    e.context=label(e,382,7,340,32,14,"",muted,"RIGHT")
    e.preview=action(e,735,8,92,"Preview",function(b)
        local plan=addon.RoutePlan(e.name:GetText(),nil,e.opening,snapshot(e.steps))
        if plan then ui.planTip(b,e,{name=e.farm,route=plan})
        else ui.fit(e.note,13,"Enter a route name and add distinct bosses to preview.") end
    end)
    e.preview:SetScript("OnLeave",ui.hideTip)
    e.preview:SetScript("OnHide",ui.hideTip)
    makeOrder(e)
    makeDetail(e)
    makePicker(e)
    e.auto=action(e,12,424,138,"Auto-equip off",function()
        e.enabledForRoute=not e.enabledForRoute
        e:Render()
    end)
    e.note=label(e,161,420,365,37,13,"",muted)
    e.undo=action(e,535,424,79,"Undo",function()
        local previous=table.remove(e.history)
        if previous then
            e.steps=previous.steps
            e:Select(previous.index)
        end
    end)
    e.cancel=action(e,622,424,86,"Cancel",function() e:Hide() end)
    e.save=action(e,716,424,111,"Save route",function()
        if not e:IsVisible() then return end
        if e.enabledForRoute then
            local assigned=false
            for _,step in ipairs(e.steps) do
                if step[13] or step[14] then assigned=true break end
            end
            if not assigned then return ui.fit(e.note,13,"Assign a trinket or turn off auto-equip.") end
        end
        save(e.original,e.name:GetText(),snapshot(e.steps),e.opening,e.enabledForRoute)
    end,"primary")

    function e:Remember()
        if #self.history>=32 then table.remove(self.history,1) end
        table.insert(self.history,{steps=copy(self.steps),index=self.index})
    end
    function e:Select(index)
        self.index=index
        self.offset=math.max(index-#self.rows,math.min(index-1,self.offset))
        self:Render()
    end
    function e:Move(from,to)
        if from==to or not self.steps[from] or not self.steps[to] then return end
        self:Remember()
        table.insert(self.steps,to,table.remove(self.steps,from))
        self:Select(to)
    end
    function e:Append(entries)
        if #entries==0 or #self.steps+#entries>64 then return end
        self:Remember()
        local first=#self.steps+1
        for _,entry in ipairs(entries) do
            self.steps[#self.steps+1]={name=entry.name,display=entry.display,id=entry.id}
        end
        self:Select(first)
    end
    function e:Render()
        local steps,i,d=self.steps,self.index,self.detail
        local n,selected=#steps,steps[i]
        self.offset=clamp(self.offset,n,#self.rows)
        self.scroll(self.offset,n,#self.rows)
        self.detail:SetShown(selected~=nil)
        self.blank:SetShown(selected==nil)
        self.auto:SetOpen(self.enabledForRoute)
        self.auto.caption:SetText(self.enabledForRoute and "Auto-equip on" or "Auto-equip off")
        self.auto.caption:SetTextColor(unpack(self.enabledForRoute and mint or white))
        enable(self.auto,self.canEquip)
        ui.fit(self.note,13,not self.canEquip and "Auto-equip unavailable here." or self.enabledForRoute
            and "This character  ·  Starts next run. Swaps may start cooldowns."
            or "This character  ·  Manual gear. Save to apply.")
        self.empty:SetShown(n==0)
        self.empty:SetText(#self.catalog==0 and "No known bosses for this location." or "Add a boss or start with the full list.")
        self.all:SetShown(n==0 and #self.catalog>0)
        self.count:SetShown(n>0)
        self.count:SetText(n..(n==1 and " boss" or " bosses"))
        enable(self.add,n<64 and #unused(self)>0)
        enable(self.up,i>1)
        enable(self.down,i<n)
        enable(self.remove,n>0)
        enable(self.undo,#self.history>0)
        enable(self.save,n>0)
        for k,r in ipairs(self.rows) do
            local index=k+self.offset
            local step=steps[index]
            r.index=index
            r:SetShown(step~=nil)
            if step then
                r.fill:SetColorTexture(unpack(index==i and {.145,.245,.235} or ui.surface))
                r.line:SetShown(index==i)
                r.num:SetText(tostring(index))
                portrait(r.icon,step)
                ui.fit(r.title,15,step.name)
                r.title:SetTextColor(unpack(index==i and mint or white))
                r.meta:SetText(changes(steps,index))
                for slot=13,14 do
                    local _,icon=addon.RouteItem(step[slot])
                    r.items[slot]:SetShown(icon~=nil)
                    if icon then r.items[slot]:SetTexture(icon) end
                end
            end
        end
        if not selected then return end
        d.number:SetText("STEP "..i.." OF "..n)
        ui.fit(d.after,13,i==1 and "Run start" or "After "..steps[i-1].name)
        portrait(d.icon,selected)
        ui.fit(d.title,19,selected.name)
        d.meta:SetText(changes(steps,i))
        for slot=13,14 do
            local r,id=d[slot],selected[slot]
            local name,icon=addon.RouteItem(id)
            ui.fit(r.item,15,name)
            r.meta:SetText(id and ("Item #"..id) or "No change planned")
            r.clear:SetShown(id~=nil)
            r.icon:SetShown(id~=nil)
            if id then r.icon:SetTexture(icon) end
        end
        ui.fit(d.note,13,i==1 and self.opening and ("Original note   ·   "..self.opening)
            or "On-use effects may have a cooldown after equipping.")
        ui.fit(d.next,14,steps[i+1] and steps[i+1].name or "End of route")
    end

    function e:Open(db,p,route,id)
        self.canEquip=gear:Available(db,id)
        self.enabledForRoute=self.canEquip and gear:Enabled(id,route) or false
        local location,_,_,_,_,_,_,map=GetInstanceInfo()
        self.place,self.farm,self.original=p.place,p.name,route
        self.catalog=addon.RouteBosses(db,p.place,location==p.place and map or addon.RouteMap(p.place))
        self.steps,self.history,self.offset={}, {},0
        self.opening=route and route.opening
        if route then
            if route.steps then self.steps=copy(route.steps)
            else
                for name in route.bosses:gmatch("%s*([^,]+)") do
                    table.insert(self.steps,{name=name})
                end
            end
            for _,b in ipairs(self.steps) do
                for _,entry in ipairs(self.catalog) do
                    if (b.id and entry.id==b.id) or entry.name:lower()==b.name:lower() then
                        b.display,b.id=entry.display,b.id or entry.id
                        break
                    end
                end
            end
        end
        ui.fit(self.context,14,p.name.."   ·   "..p.place)
        self.name:SetText(route and route.name or "")
        self.picker:Hide()
        self:Select(#self.steps>0 and 1 or 0)
        self:Show()
        if not route and self.name.SetFocus then self.name:SetFocus() end
    end
    return e
end

local _,addon=...
local ui=addon.Graphite
local label,place,rect,fit=ui.label,ui.place,ui.rect,ui.fit
local mint,muted,white=ui.mint,ui.muted,{.965,.965,.98}
local amber={1,.8,.42}
local maxRows=6
local sample={name="Landslide First",steps={
    {name="Landslide",id=426,[13]=272438,[14]=274761},
    {name="Princess Theradras",id=429,[13]=278419,[14]=2820},
    {name="Rotgrip",id=428,[13]=291869,[14]=13968},
    {name="Tinkerer Gizlock",id=427,[13]=272438,[14]=13968}
}}
local sampleTimes={134,348,490,658}

-- Store custom gaps in UIParent units between facing edges. Tracker layouts
-- and the route can change size and scale independently.
local edges={
    left={"TOPRIGHT","TOPLEFT",1,1,-1,1},
    right={"TOPLEFT","TOPRIGHT",-1,1,1,1},
    above={"BOTTOMLEFT","TOPLEFT",-1,-1,-1,1},
    below={"TOPLEFT","BOTTOMLEFT",-1,1,-1,-1},
    overlap={"TOPLEFT","TOPLEFT",-1,1,-1,1},
}

function addon.ValidCompanion(layout)
    if layout.companionMode~=nil and layout.companionMode~="next" then return false end
    local pos=layout.companion
    if pos==nil then return true end
    return type(pos)=="table" and (pos.follow==nil or edges[pos.follow]~=nil)
        and (pos.height==nil or (type(pos.height)=="number" and pos.height>0 and pos.height<100000))
end

local function bounds(f)
    local x,y=f:GetCenter()
    local s=f:GetScale()
    if x and y then return x*s,y*s,f:GetWidth()*s/2,f:GetHeight()*s/2 end
end

local function remember(f,layout,owner)
    local x,y,w,h=bounds(f)
    if not x then return end
    if not owner then
        local cx,cy=UIParent:GetCenter()
        layout.companion={x=(x-cx)/f:GetScale(),y=(y-cy)/f:GetScale(),height=f:GetHeight()}
        return
    end
    local tx,ty,tw,th=bounds(owner)
    if not tx then return end
    local side=x+w<=tx-tw and "left" or x-w>=tx+tw and "right"
        or y+h<=ty-th and "below" or y-h>=ty+th and "above" or "overlap"
    local e=edges[side]
    layout.companion={follow=side,x=x+e[3]*w-tx-e[5]*tw,y=y+e[4]*h-ty-e[6]*th}
end

local function position(f,layout,owner,w,h)
    local g=(layout.geometry or {}).companion or {}
    ui.setScale(f,.88*(g.scale or 100)/100)
    f:SetSize(w,h)
    if f.dragging then return end
    f:ClearAllPoints()
    local pos=layout.companion
    if pos and pos.follow then
        local e=edges[pos.follow]
        f:SetPoint(e[1],owner,e[2],pos.x/f:GetScale(),pos.y/f:GetScale())
    elseif pos then
        -- Keep a detached header still as the body grows or shrinks.
        f:SetPoint("CENTER",UIParent,"CENTER",pos.x,pos.y+((pos.height or h)-h)/2)
    else
        local x,y=owner:GetCenter()
        local scale=owner:GetScale()
        local left=((x or 0)-owner:GetWidth()/2)*scale
        local right=UIParent:GetWidth()-left-owner:GetWidth()*scale
        if layout.mode=="bar" or math.max(left,right)<w*f:GetScale()+14 then
            if (y or 0)*scale>UIParent:GetHeight()/2 then
                f:SetPoint("TOP",owner,"BOTTOM",0,-12)
            else
                f:SetPoint("BOTTOM",owner,"TOP",0,12)
            end
        elseif left>=right then
            f:SetPoint("TOPRIGHT",owner,"TOPLEFT",-12,0)
        else
            f:SetPoint("TOPLEFT",owner,"TOPRIGHT",12,0)
        end
    end
    f.body:SetAlpha((g.opacity or 100)/100)
    f.head:SetAlpha((g.opacity or 100)/100)
end

function addon.CompanionFollows(layout)
    return not layout.companion or layout.companion.follow~=nil
end

function addon.ToggleCompanionFollow(f,layout,owner)
    remember(f,layout,not addon.CompanionFollows(layout) and owner or nil)
end

local function newLayoutMenu(f,p)
    local menu=CreateFrame("Frame","LootFlowRouteLayoutMenu",UIParent)
    menu:Hide()
    menu:SetSize(202,152)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    if UISpecialFrames then table.insert(UISpecialFrames,"LootFlowRouteLayoutMenu") end
    ui.framed(menu,0,0,202,152,ui.line,ui.surface)
    local function choice(y,text,action,hint)
        local b=ui.button(menu,5,y,192,34,text,function()
            menu:Hide()
            action(p.layout)
            f:Refresh()
        end)
        ui.tab(b)
        place(b.caption,b,10,0,157,34)
        b.caption:SetJustifyH("LEFT")
        b.check=ui.icon(b,"check",166,9,16,mint)
        b.check:Hide()
        if hint then
            b:SetScript("OnEnter",function() ui.hint(b,menu,text,hint) end)
            b:SetScript("OnLeave",ui.hideTip)
            b:SetScript("OnHide",ui.hideTip)
        end
        return b
    end
    menu.split=choice(5,"Split list",function(l) l.companionMode=nil end)
    menu.nextBoss=choice(39,"Next boss",function(l) l.companionMode="next" end)
    rect(menu,12,75,178,1,ui.line,"ARTWORK")
    menu.follow=choice(79,"Follow tracker",function(l)
        addon.ToggleCompanionFollow(f,l,p.frame)
    end,"Move with the tracker from here. Turn off to stay in place.")
    menu.reset=choice(113,"Reset route position",function(l)
        l.companion=nil
    end,"Follow from the default side. Keep your layout, size and appearance.")
    menu:SetScript("OnUpdate",function()
        if IsMouseButtonDown and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
            and not menu:IsMouseOver() and not f.layoutButton:IsMouseOver() then menu:Hide() end
    end)
    return menu
end

local function layoutControls(f,p)
    local function mark(b,on)
        b:Select(on)
        b.check:SetShown(on)
    end
    f.layoutButton=ui.iconButton(f,0,"tracker","Route layout",function(b)
        f.menu=f.menu or newLayoutMenu(f,p)
        local menu=f.menu
        if menu:IsShown() then return menu:Hide() end
        local l=p.layout
        mark(menu.split,l.companionMode==nil)
        mark(menu.nextBoss,l.companionMode=="next")
        mark(menu.follow,addon.CompanionFollows(l))
        local _,y=b:GetCenter()
        local below=y*b:GetEffectiveScale()/UIParent:GetEffectiveScale()>menu:GetHeight()+24
        menu:ClearAllPoints()
        menu:SetPoint(below and "TOP" or "BOTTOM",b,below and "BOTTOM" or "TOP",0,below and -4 or 4)
        menu:Show()
    end,3)
    f.layoutButton.symbolIcon:SetVertexColor(unpack(mint))

    f:SetMovable(true)
    f.handle=CreateFrame("Frame",nil,f)
    f.handle:EnableMouse(true)
    f.handle:RegisterForDrag("LeftButton")
    local function start()
        p:DismissForDrag()
        f.dragging=true
        f:StartMoving()
    end
    local function stop(save)
        if not f.dragging then return end
        f:StopMovingOrSizing()
        f.dragging=nil
        if save and f:IsVisible() then
            remember(f,p.layout)
            f:Refresh()
        end
    end
    local function finish() stop(true) end
    f.handle:SetScript("OnDragStart",start)
    f.handle:SetScript("OnDragStop",finish)
    ui.draggableButton(f.layoutButton,start,finish)
    ui.draggableButton(f.hideButton,start,finish)
    f:SetScript("OnHide",function()
        if f.menu then f.menu:Hide() end
        stop(false)
    end)
end

local function newRow(f)
    local row=CreateFrame("Frame",nil,f)
    row.fill=rect(row,0,0,220,28,{.15,.24,.23})
    row.check=ui.icon(row,"check",5,6,16,mint)
    row.number=label(row,2,0,21,28,12,"CENTER","",muted)
    row.name=label(row,27,0,140,28,14)
    row.time=label(row,170,0,70,28,13,"RIGHT")
    return row
end

local function drawRow(row,view,i,w)
    local done,current=view.done[i],i==view.index
    local skipped=i<view.index and not done
    row.fill:SetShown(current)
    place(row.fill,row,0,0,w,28)
    row.check:SetShown(done or current)
    ui.tile(row.check,done and "check" or "right")
    row.number:SetShown(not done and not current)
    row.number:SetText(i)
    place(row.name,row,27,0,w-104,28)
    fit(row.name,14,view.steps[i].name)
    row.name:SetTextColor(unpack(current and mint or done and white or muted))
    place(row.time,row,w-76,0,68,28)
    row.time:SetTextColor(unpack((current or done) and mint or muted))
    fit(row.time,13,done and addon.PanelClock(view.times[i]) or current and "Next" or skipped and "Skipped" or "—")
end

local function newFocus(f,c)
    local focus=CreateFrame("Frame",nil,f)
    focus.heading=label(focus,12,4,114,22,12,"LEFT","",mint)
    focus.name=label(focus,12,26,150,30,19,"LEFT","",white,true)
    focus.previous=label(focus,12,66,150,26,13,"LEFT","",muted)
    focus.split=label(focus,170,66,80,26,13,"RIGHT","",muted)
    focus.bars={}
    local pair=ui.button(f,0,0,52,30,"",function(b)
        if not c then return end
        ui.hideTip(b)
        f.details=not f.details
        f:Refresh()
    end)
    f.pair=pair
    for n=13,14 do
        local x=4+(n-13)*24
        pair[n]=place(pair:CreateTexture(nil,"OVERLAY"),pair,x,5,20,20)
        pair[n].slot=label(pair,x,5,20,20,12,"CENTER",tostring(n),muted)
    end
    pair:EnableMouse(c~=nil)
    pair:SetScript("OnEnter",function()
        ui.hint(pair,f,f.details and "Hide trinket names" or "Show trinket names",
            f.items[13].name:GetText().." + "..f.items[14].name:GetText())
    end)
    pair:SetScript("OnLeave",ui.hideTip)
    pair:SetScript("OnHide",ui.hideTip)
    return focus
end

local function drawFocus(f,view,step,w)
    local n,index=#view.steps,view.index
    place(f,f:GetParent(),0,36,w,94)
    f.heading:SetText(step and "NEXT BOSS" or "FINISHED")
    place(f.name,f,12,26,w-108,30)
    fit(f.name,19,(step or view.steps[n]).name)
    f.previous:SetShown(step~=nil)
    f.split:SetShown(step~=nil)
    if step then
        place(f.previous,f,12,66,w-108,26)
        fit(f.previous,13,index==1 and "Run start" or view.steps[index-1].name)
        place(f.split,f,w-92,66,80,26)
        fit(f.split,13,addon.PanelClock(index==1 and 0 or view.times[index-1]))
    end
    local gap=n>24 and 1 or 3
    local span=(w-24+gap)/n
    for i=1,math.max(n,#f.bars) do
        local bar=f.bars[i]
        if not bar then
            bar=rect(f,0,0,4,4,ui.line)
            f.bars[i]=bar
        end
        bar:SetShown(i<=n)
        if i<=n then
            place(bar,f,12+(i-1)*span,58,span-gap,4)
            bar:SetColorTexture(unpack(view.done[i] and mint or i==index and amber or ui.line))
        end
    end
end

local function equipment(f,step,w,y,compact,inset)
    f.pair:SetShown(compact and step~=nil)
    if compact then place(f.pair,f,w-62-inset,y-31,52,30) end
    for n=13,14 do
        local line=f.items[n]
        line:SetShown(step~=nil and (not compact or f.details==true))
        if step then
            place(line,f,12,y+25*(n-13),w-24,24)
            local ok,text,icon=pcall(addon.RouteItem,step[n])
            if not ok then text,icon="Item #"..tostring(step[n]),134400 end
            line.icon:SetShown(icon~=nil)
            if icon then line.icon:SetTexture(icon) end
            line.slot:SetShown(not icon)
            if compact then
                local small=f.pair[n]
                small:SetShown(icon~=nil)
                if icon then small:SetTexture(icon) end
                small.slot:SetShown(not icon)
            end
            place(line.name,line,28,0,w-52,24)
            fit(line.name,13,text)
        end
    end
end

local tones={idle=amber,off=muted,error={1,.55,.49}}
local buttonHeight=32
local function sampleButton(f,text,style)
    local b=ui.action(ui.button(f,0,0,100,buttonHeight,text,nil),style)
    b.title=text
    b:EnableMouse(false)
    b:SetEnabled(false)
    return b
end

local function gearButton(f,c,action,text,hint)
    local resume=action=="resume"
    local b=ui.button(f,0,0,100,buttonHeight,text,function(self)
        ui.hideTip(self)
        local press=self.press
        self.press=nil
        if press and (press.run~=f.run or press.route~=f.route or press.index~=f.index) then return end
        if not self:IsVisible() or not self.ready or not c.panel.frame:IsVisible()
            or c.panel.layout.hideRoute then return end
        c.gear:Request(action,f.run,f.route,f.index)
        f:Refresh()
    end)
    b:SetScript("OnMouseDown",function(self)
        self.press={run=f.run,route=f.route,index=f.index}
    end)
    b.title=text
    b.hoverFill:ClearAllPoints()
    b.hoverFill:SetAllPoints(b)
    b:SetScript("OnEnter",function()
        ui.hint(b,f,text,hint)
    end)
    b:SetScript("OnLeave",ui.hideTip)
    b:SetScript("OnHide",ui.hideTip)
    return ui.action(b,resume and "primary" or "secondary")
end

local function showButton(b,show,ready,f,x,y,w)
    b.ready=show and ready or false
    b:SetShown(show or false)
    if show then
        place(b,f,x,y,w,buttonHeight)
        if b.rowWidth~=w then
            b.rowWidth=w
            place(b.border,b,0,0,w,buttonHeight)
            place(b.caption,b,10,0,w-20,buttonHeight)
            b.caption.lastText=nil
            fit(b.caption,13,b.title)
        end
        b:SetEnabled(b.ready)
        b:SetAlpha(b.ready and 1 or .45)
    end
end

function addon.NewCompanion(c)
    local f=CreateFrame("Frame",nil,UIParent)
    f:Hide()
    f:SetFrameStrata("LOW")
    f:SetClampedToScreen(true)
    f.body=rect(f,0,36,280,204,ui.surface)
    f.head=rect(f,0,0,280,36,ui.bar,"BORDER")
    f.edge=rect(f,0,0,280,2,mint,"ARTWORK")
    f.border=ui.outline(f,ui.line)
    f.title=label(f,12,2,180,34,16,"LEFT","",white,true)
    f.count=label(f,180,2,60,34,14,"RIGHT","",mint,true)
    f.hideButton=ui.button(f,250,6,24,24,"",function() if c then c.panel:ToggleRoute() end end)
    ui.icon(f.hideButton,"hide",5,5,14)
    f.phase=label(f,13,36,162,28,12,"LEFT","",muted)
    f.clock=label(f,170,36,80,28,14,"RIGHT","",white,true)
    f.line=rect(f,10,170,240,1,ui.line,"ARTWORK")
    f.status=label(f,13,176,240,30,13,"LEFT","",mint)
    f.focus=newFocus(f,c)
    ui.dragGrip(f,13)
    if c then
        layoutControls(f,c.panel)
        f.once=gearButton(f,c,"once","Equip once","Equip this step only. Use effects may go on cooldown.")
        f.resume=gearButton(f,c,"resume","Resume auto-equip","Equip this step now and continue after boss kills.")
        f.reason=ui.button(f,0,0,1,1,"",function() end)
        f.reason:SetScript("OnEnter",function(b) ui.hint(b,f,f.statusText,f.detail) end)
        f.reason:SetScript("OnLeave",ui.hideTip)
        f.reason:SetScript("OnHide",ui.hideTip)
    else
        -- Preview controls are decoration only. No controller or gear handlers.
        f.hideButton:Hide()
        f.layoutIcon=ui.icon(f,"tracker",0,11,16,mint)
        f.mockOnce=sampleButton(f,"Equip once","secondary")
        f.mockResume=sampleButton(f,"Resume auto-equip","primary")
    end
    f.rows,f.items={},{}
    for i=1,maxRows do f.rows[i]=newRow(f) end
    for n=13,14 do
        local line=CreateFrame("Frame",nil,f)
        line.icon=place(line:CreateTexture(nil,"OVERLAY"),line,0,2,20,20)
        line.slot=label(line,0,0,20,24,12,"CENTER",tostring(n),muted)
        line.name=label(line,28,0,200,24,13)
        f.items[n]=line
    end

    function f:Draw(layout,owner,route,run,elapsed,paused,previewButtons)
        local view=addon.RouteProgress(route,run)
        local n,index=#view.steps,view.index
        if n==0 then return self:Hide() end
        local step=view.steps[index]
        local count=math.min(n,maxRows)
        if run~=self.run or index~=self.index or route~=self.route then
            self.run,self.index,self.route=run,index,route
            self.offset=math.max(0,math.min(index-2,n-count))
        end
        local compact=layout.companionMode=="next"
        self.limit=n-count
        local w=((layout.geometry or {}).companion or {}).width or 280
        if self.lastWidth~=w or self.compact~=compact then
            self.lastWidth,self.compact=w,compact
            self.title.lastText,self.status.lastText,self.phase.lastText=nil,nil,nil
            self.focus.name.lastText,self.focus.previous.lastText=nil,nil
            for _,row in ipairs(self.rows) do row.name.lastText=nil end
            for _,line in pairs(self.items) do line.name.lastText=nil end
        end
        local foot=compact and (step and 130 or 106) or 68+count*29
        local status,tone,once,resume,detail
        if not step then
            status=view.count==n and "Route complete" or "Route ended  ·  Bosses skipped"
        elseif c then
            status,tone,once,resume,detail=c.gear:Status(run,index)
        elseif previewButtons then
            status,tone,once,resume="Inactive after reload","idle",true,true
        else status="Trinkets verified" end
        local gearHeight=step and (not compact or self.details) and 89 or 36
        local h=foot+gearHeight+((once or resume) and (buttonHeight+10) or 0)
        position(self,layout,owner,w,h)
        place(self.body,self,0,36,w,h-36)
        place(self.head,self,0,0,w,36)
        place(self.edge,self,0,0,w,2)
        self.border(w,h)
        place(self.title,self,21,2,w-146,34)
        fit(self.title,16,route.name)
        place(self.count,self,w-123,2,56,34)
        self.count:SetText(view.count.." / "..n)
        if c then
            place(self.handle,self,0,0,w-64,36)
            place(self.layoutButton,self,w-64,3,30,32)
        else
            place(self.layoutIcon,self,w-30,11,16,16)
        end
        place(self.hideButton,self,w-32,6,24,24)
        local phase=paused and "PAUSED" or "RUN "..run.index
        self.focus:SetShown(compact)
        self:EnableMouseWheel(c~=nil and not compact and self.limit>0)
        if compact then
            drawFocus(self.focus,view,step,w)
            place(self.phase,self,w-110,40,98,22)
            self.phase:SetJustifyH("RIGHT")
            place(self.clock,self,w-92,62,80,30)
        else
            if not step then phase="FINISH" end
            if self.limit>0 then phase=phase.."   ·   "..(self.offset+1).."–"..(self.offset+count).." / "..n end
            place(self.phase,self,13,36,w-110,28)
            self.phase:SetJustifyH("LEFT")
            place(self.clock,self,w-92,36,79,28)
        end
        fit(self.phase,12,phase)
        if not step then elapsed=view.times[n] end
        fit(self.clock,compact and 18 or 14,addon.PanelClock(elapsed))
        for i,row in ipairs(self.rows) do
            row:SetShown(not compact and i<=count)
            if not compact and i<=count then
                place(row,self,6,64+29*(i-1),w-12,28)
                drawRow(row,view,i+self.offset,w-12)
            end
        end
        place(self.line,self,12,foot,w-24,1)
        -- Leave the sample's lower-right resize grip clear of both icons.
        local inset=not c and compact and step and h-foot==36 and math.ceil(24/self:GetScale())-10 or 0
        local statusWidth=w-(compact and step and 78 or 26)-inset
        place(self.status,self,13,foot,statusWidth,32)
        self.status:SetTextColor(unpack(tones[tone] or mint))
        fit(self.status,13,status)
        if c then
            self.statusText,self.detail=status,detail
            place(self.reason,self,13,foot,statusWidth,32)
            self.reason:SetShown(detail~=nil)
        end
        local ready=c and (once or resume) and c.gear:Ready()
        -- Share the inner width with an eight-unit gap. A lone action fills the row.
        local y,inner=foot+gearHeight,w-24
        local left=once and resume and math.floor((inner-8)*.4) or inner
        local right=once and resume and inner-8-left or inner
        showButton(self.once or self.mockOnce,once,ready,self,12,y,left)
        showButton(self.resume or self.mockResume,resume,ready,self,w-12-right,y,right)
        equipment(self,step,w,foot+31,compact,inset)
        self:Show()
    end

    function f:Sample(layout,owner,done,previewButtons)
        if c then return end
        done=done or 1
        local run={index=1,bosses={},splits={}}
        for i=1,done do
            local step=sample.steps[i]
            run.bosses[step.id],run.splits[step.id]=step.name,sampleTimes[i]
        end
        self:Draw(layout,owner,sample,run,(sampleTimes[done] or 0)+38,false,previewButtons)
    end
    if c then
        function f:Refresh()
            local p,s=c.panel,c.session
            local run=s and s.current
            if not run or not s.route or s.state=="stopped" or p.layout.hideRoute or not p.frame:IsShown()
                or (p.tools and p.tools.original) or c.returning or not c.instance
                or not c.instance:match("^party:") or addon.InstanceName(c.instance)~=s.profilePlace
                or s.byInstance[c.instance]~=run then return self:Hide() end
            self:Draw(p.layout,p.frame,s.route,run,run.clock:Elapsed(),s.state=="paused")
        end
        f:SetScript("OnMouseWheel",function(self,delta)
            self.offset=math.max(0,math.min(self.offset-delta,self.limit))
            self:Refresh()
        end)
    end
    return f
end

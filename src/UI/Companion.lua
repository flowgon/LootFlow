local _,addon=...
local ui=addon.Graphite
local label,place,rect,fit=ui.label,ui.place,ui.rect,ui.fit
local mint,muted,white=ui.mint,ui.muted,{.965,.965,.98}
local amber={1,.8,.42}
local maxRows=6
local sample={name="Landslide First",steps={
    {name="Landslide",id=426},
    {name="Princess Theradras",id=429,[13]=278419,[14]=2820},
    {name="Rotgrip",id=428},{name="Tinkerer Gizlock",id=427}
}}

-- Follow the active tracker until the player chooses a custom position.
local function position(f,layout,owner,w,h)
    local g=(layout.geometry or {}).companion or {}
    ui.setScale(f,.88*(g.scale or 100)/100)
    f:SetSize(w,h)
    f:ClearAllPoints()
    local pos=layout.companion
    if pos then
        f:SetPoint("CENTER",UIParent,"CENTER",pos.x,pos.y)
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

local function equipment(f,step,w,y)
    for n=13,14 do
        local line=f.items[n]
        line:SetShown(step~=nil)
        if step then
            place(line,f,12,y+25*(n-13),w-24,24)
            local ok,text,icon=pcall(addon.RouteItem,step[n])
            if not ok then text,icon="Item #"..tostring(step[n]),134400 end
            line.icon:SetShown(icon~=nil)
            if icon then line.icon:SetTexture(icon) end
            line.slot:SetShown(not icon)
            place(line.name,line,28,0,w-52,24)
            fit(line.name,13,text)
        end
    end
end

local tones={idle=amber,off=muted,error={1,.55,.49}}
local buttonHeight=32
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
    if c then
        f.once=gearButton(f,c,"once","Equip once","Equip this step only. Use effects may go on cooldown.")
        f.resume=gearButton(f,c,"resume","Resume auto-equip","Equip this step now and continue after boss kills.")
        f.reason=ui.button(f,0,0,1,1,"",function() end)
        f.reason:SetScript("OnEnter",function(b) ui.hint(b,f,f.statusText,f.detail) end)
        f.reason:SetScript("OnLeave",ui.hideTip)
        f.reason:SetScript("OnHide",ui.hideTip)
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

    function f:Draw(layout,owner,route,run,elapsed,paused)
        local view=addon.RouteProgress(route,run)
        local n,index=#view.steps,view.index
        local step=view.steps[index]
        local count=math.min(n,maxRows)
        if run~=self.run or index~=self.index or route~=self.route then
            self.run,self.index,self.route=run,index,route
            self.offset=math.max(0,math.min(index-2,n-count))
        end
        self.limit=n-count
        local w=((layout.geometry or {}).companion or {}).width or 280
        local foot=68+count*29
        local status,tone,once,resume,detail
        if not step then
            status=view.count==n and "Route complete" or "Route ended  ·  Bosses skipped"
        elseif c then
            status,tone,once,resume,detail=c.gear:Status(run,index)
        else status="Trinkets verified" end
        local h=foot+(step and 89 or 36)+((once or resume) and (buttonHeight+10) or 0)
        position(self,layout,owner,w,h)
        place(self.body,self,0,36,w,h-36)
        place(self.head,self,0,0,w,36)
        place(self.edge,self,0,0,w,2)
        self.border(w,h)
        place(self.title,self,12,2,w-112,34)
        fit(self.title,16,route.name)
        place(self.count,self,w-100,2,62,34)
        self.count:SetText(view.count.." / "..n)
        place(self.hideButton,self,w-32,6,24,24)
        local phase=not step and "FINISH" or paused and "PAUSED" or "RUN "..run.index
        if self.limit>0 then phase=phase.."   ·   "..(self.offset+1).."–"..(self.offset+count).." / "..n end
        place(self.phase,self,13,36,w-110,28)
        fit(self.phase,12,phase)
        place(self.clock,self,w-92,36,79,28)
        if not step then elapsed=view.times[n] end
        fit(self.clock,14,addon.PanelClock(elapsed))
        for i,row in ipairs(self.rows) do
            row:SetShown(i<=count)
            if i<=count then
                place(row,self,6,64+29*(i-1),w-12,28)
                drawRow(row,view,i+self.offset,w-12)
            end
        end
        place(self.line,self,12,foot,w-24,1)
        place(self.status,self,13,foot,w-26,32)
        self.status:SetTextColor(unpack(tones[tone] or mint))
        fit(self.status,13,status)
        if c then
            self.statusText,self.detail=status,detail
            place(self.reason,self,13,foot,w-26,32)
            self.reason:SetShown(detail~=nil)
            local ready=(once or resume) and c.gear:Ready()
            -- Share the inner width with an eight-unit gap. A lone action fills the row.
            local y,inner=foot+89,w-24
            local left=once and resume and math.floor((inner-8)*.4) or inner
            local right=once and resume and inner-8-left or inner
            showButton(self.once,once,ready,self,12,y,left)
            showButton(self.resume,resume,ready,self,w-12-right,y,right)
        end
        equipment(self,step,w,foot+31)
        self:Show()
    end

    function f:Sample(layout,owner)
        self:Draw(layout,owner,sample,{index=1,bosses={[426]="Landslide"},splits={[426]=134}},172,false)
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
        f:EnableMouseWheel(true)
        f:SetScript("OnMouseWheel",function(self,delta)
            self.offset=math.max(0,math.min(self.offset-delta,self.limit))
            self:Refresh()
        end)
    end
    return f
end

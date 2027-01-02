local _,addon = ...
local ui = addon.Graphite
local kit,mint,muted = ui.dashboard,ui.mint,ui.muted
local label,button = kit.label,ui.button

-- Draw the star with the same pixel-aligned fills as the tracker. User fonts
-- need not contain star glyphs.
local function star(b)
    local parts = {}
    local function strip(x,y,w)
        parts[#parts+1] = ui.rect(b,x,y,w,2,muted,"ARTWORK")
    end
    for i,w in ipairs({2,4,6,18,14,10,10}) do strip(18-w/2,8+2*i,w) end
    strip(12,24,5)
    strip(19,24,5)
    strip(11,26,3)
    strip(22,26,3)
    function b:Select(on)
        for _,t in ipairs(parts) do
            if on then t:SetColorTexture(1,.79,.35) else t:SetColorTexture(.41,.44,.49) end
        end
        self.tip = on and "Default for this location" or "Make default for this location"
    end
    kit.tooltip(b)
end

local function preview(b,host,get)
    b:HookScript("OnEnter",function() ui.planTip(b,host,get()) end)
    b:HookScript("OnLeave",ui.hideTip)
    b:HookScript("OnHide",ui.hideTip)
end

function addon.NewFarmPicker()
    local f = CreateFrame("Frame",nil,UIParent)
    f:Hide()
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f.border = ui.framed(f,0,0,376,120,ui.line,ui.surface)
    ui.rect(f,1,1,374,40,ui.bar,"ARTWORK")
    ui.rect(f,0,0,376,2,mint,"OVERLAY")
    label(f,14,4,140,34,16,"Farm & route",mint,nil,true)
    f.place = label(f,154,4,176,34,13,"",muted,"RIGHT")
    f.close = button(f,337,5,32,32,"×",function() f:Hide() end)
    f.note = label(f,14,0,350,34,13,"",muted)
    f.scroll = kit.scrollbar(f,369,48,258)
    f.rows = {}
    local function scroll(step)
        ui.hideTip(f)
        f.offset = f.offset+step
        f:Refresh()
    end
    kit.wheel(f,scroll)
    for i=1,5 do
        local y = 48+(i-1)*52
        local b = button(f,10,y,354,49,"",function(owner)
            if f.choose and not f.locked then f.choose(owner.plan,"choose") end
        end)
        f.rows[i] = b
        b.fill = ui.rect(b,0,0,354,49,ui.bar)
        b.line = ui.rect(b,0,0,3,49,mint,"ARTWORK")
        b.name = label(b,42,3,220,23,16,"",nil,nil,true)
        b.route = label(b,42,25,220,20,13,"",muted)
        b.star = button(b,4,5,36,38,"",function()
            if f.choose then f.choose(b.plan,"default") end
        end)
        star(b.star)
        b.use = ui.action(button(b,268,8,78,33,"Start",function()
            if f.choose then f.choose(b.plan,f.session and "choose" or "start") end
        end),"primary")
        b.check = ui.icon(b,"check",13,16,17,mint)
        b.status = label(b,263,7,88,35,13,"",mint,"CENTER")
        preview(b,f,function() return b.plan end)
        preview(b.use,f,function() return b.plan end)
        for _,part in ipairs({b,b.star,b.use}) do kit.wheel(part,scroll) end
    end

    function f:Refresh(first)
        local list,favorite,current = self.plans()
        local s = self.session
        local locked = s and not addon.CanChangeFarm(s)
        if locked then list={current} end
        self.locked = locked
        self.state,self.costs = s and s.state,s and s.total.costs
        if first then
            self.offset=0
            for i,plan in ipairs(list) do if current==plan then self.offset=math.max(0,i-5) break end end
        end
        self.offset = math.max(0,math.min(self.offset,#list-5))
        self.scroll(self.offset,#list,5)
        local h = 84+52*math.min(5,#list)
        self:SetSize(376,h)
        ui.place(self.border,self,0,0,376,h)
        ui.place(self.note,self,14,h-36,350,32)
        ui.fit(self.place,13,current.place)
        ui.fit(self.note,13,locked and "Kills or loot recorded. Stop to change farm or route."
            or s and s.total.costs>0 and "Existing costs stay. No new starting charges."
            or s and "Switch until the first kill, item or coin."
            or "Star a default or choose once. Hover for boss order.")
        for i,b in ipairs(self.rows) do
            local plan = list[i+self.offset]
            b.plan = plan
            b:SetShown(plan~=nil)
            if plan then
                local on = plan==current
                b.line:SetShown(on)
                if on then b.fill:SetColorTexture(.14,.24,.23) else b.fill:SetColorTexture(unpack(ui.bar)) end
                ui.fit(b.name,16,plan.name)
                local route=plan.route and plan.route.name or "No route"
                ui.fit(b.route,13,plan.auto and (route.."  ·  Auto-equip") or route)
                b.route:SetTextColor(unpack(on and mint or muted))
                b.star:Select(plan==favorite)
                b.star:SetShown(not s)
                b.use:SetShown(not s or not on)
                b.use.caption:SetText(s and "Switch" or "Start")
                b.status:SetShown(s~=nil and on)
                b.status:SetText(s and s.state=="paused" and "Paused" or "Active")
                b.check:SetShown(s~=nil and on)
            end
        end
        ui.attach(self,self.host)
    end
    function f:Open(host,session,valid,choose,plans)
        ui.hideTip()
        if self.host then self.host.farmPicker=nil end
        host.farmPicker=self
        self.host,self.session,self.valid,self.choose,self.plans = host,session,valid,choose,plans
        self:Refresh(true)
        self:Show()
    end
    f:SetScript("OnHide",function()
        ui.hideTip(f)
        if f.host then f.host.farmPicker=nil end
        f.host,f.session,f.valid,f.choose,f.plans = nil,nil,nil,nil,nil
    end)
    f:SetScript("OnUpdate",function(_,dt)
        f.elapsed = (f.elapsed or 0)+dt
        if f.elapsed<.15 then return end
        f.elapsed=0
        if not f.valid() then f:Hide()
        elseif f.session and (f.session.state~=f.state or f.session.total.costs~=f.costs or
                (not f.locked and not addon.CanChangeFarm(f.session))) then
            ui.hideTip(f)
            f:Refresh()
        end
    end)
    return f
end

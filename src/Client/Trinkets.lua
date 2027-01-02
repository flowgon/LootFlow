local addonName,addon = ...

-- Only the character owns consent. Bind it to the farm, route generation
-- and reviewed assignments. No running state or pending request is saved.
local function signature(p,r)
    local parts={p.place,tostring(r.serial)}
    for _,step in ipairs(r.steps) do
        parts[#parts+1]=table.concat({step.name,step.id or 0,step[13] or 0,step[14] or 0},"|")
    end
    return table.concat(parts,"\n")
end

local function preferences(c,id)
    local layout=c.options.layout
    if layout~=LootFlowLayoutDB or c.readOnly or not id or id==0 then return end
    local saved=layout.trinketPlans
    if saved==nil then return {} end
    if type(saved)=="table" and saved.version==1 and type(saved.profiles)=="table" then
        local group=saved.profiles[id]
        if group==nil then return {} end
        if type(group)=="table" then
            for key,v in pairs(group) do
                if type(key)~="string" or type(v)~="string" then return end
            end
            return group
        end
    end
end

local function permitted(c,id,r)
    if not r or not r.serial or not r.steps then return false end
    local group=preferences(c,id)
    local p=c.history.db.profiles and c.history.db.profiles[id]
    return group and p and group[r.name]==signature(p,r) or false
end

local function report(text,once)
    DEFAULT_CHAT_FRAME:AddMessage("|cff83dfc8LootFlow|r  "..(once and "Equip once" or "Auto-equip").."  ·  "..text)
end

local function safe(value)
    if issecretvalue and issecretvalue(value) then error("Restricted value") end
    return value
end

local function flag(v)
    v=safe(v)
    assert(v==false or v==true or v==0 or v==1)
    return v==true or v==1
end

local function fighting()
    return flag(UnitAffectingCombat("player")) or flag(InCombatLockdown())
end

local function worn(slot)
    local id=safe(GetInventoryItemID("player",slot))
    assert(type(id)=="number" and id>0 and id%1==0)
    return id
end

local function blocked()
    if flag(UnitIsDeadOrGhost("player")) then return "Player dead or ghost." end
    if safe(GetCursorInfo())~=nil then return "Cursor busy." end
    if safe(UnitCastingInfo("player")) or safe(UnitChannelInfo("player")) then return "Casting or channeling." end
    for _,name in ipairs({"TradeFrame","MerchantFrame","BankFrame","MailFrame","AuctionHouseFrame"}) do
        local f=_G[name]
        if f and f:IsShown() then return "Inventory window open." end
    end
end

-- Preflight the entire outstanding pair before each numeric request.
-- A bag source must be unique, already bound and still at the same address.
local function sources(q)
    local wanted={}
    for n=13,14 do
        local id=q.step[n]
        if id and id~=q.expected[n] then
            if id==q.expected[27-n] then return nil,"Item worn in the other slot." end
            wanted[id]=n
        end
    end
    local items={}
    if not next(wanted) then return items end
    for bag=0,4 do
        local size=safe(C_Container.GetContainerNumSlots(bag))
        assert(type(size)=="number" and size>=0 and size<=128 and size%1==0)
        for pos=1,size do
            local id=safe(C_Container.GetContainerItemID(bag,pos))
            local n=wanted[id]
            if n then
                local info=safe(C_Container.GetContainerItemInfo(bag,pos))
                local _,_,_,kind=C_Item.GetItemInfoInstant(id)
                if items[n] or safe(kind)~="INVTYPE_TRINKET" or not info or safe(info.itemID)~=id
                    or safe(info.stackCount)~=1 or safe(info.isBound)~=true or safe(info.isLocked)~=false then
                    return nil,"Check slot "..n.." for duplicate, unbound or locked items."
                end
                items[n]=bag*256+pos
            end
        end
    end
    for _,n in pairs(wanted) do
        if not items[n] or (q.sources and q.sources[n]~=items[n]) then
            return nil,"Trinket missing or moved for slot "..n.."."
        end
    end
    return items
end

local function nextIndex(steps,index,id,name)
    for i=index,#steps do
        local step=steps[i]
        if step.id==id or (not step.id and step.name==name) then return i+1 end
    end
end

function addon.NewTrinkets(c)
    local g={}
    local events=CreateFrame("Frame")
    local timer=CreateFrame("Frame",nil,UIParent)
    g.timer=timer
    local run,issue
    -- Only diagnostic state survives a stop. Never persist an armed request.
    local inactive=setmetatable({},{__mode="k"})
    local function stop(reason)
        local old=run
        run=nil
        timer:SetScript("OnUpdate",nil)
        if not old then return end
        local uncertain=old.swap and old.swap.sent~=nil
        if uncertain then
            reason=(reason or "Interrupted.").." Check both slots manually."
        end
        local label="Inactive for this run"
        if uncertain then label="Switching stopped  ·  Check slots"
        elseif reason=="Manual trinket change." then label="Manual override"
        elseif reason then label=old.once and "Equip once failed" or "Switching stopped" end
        inactive[old.current]={label=label,detail=reason,locked=uncertain,once=old.once}
        if reason then report(label.."  ·  "..reason,old.once) end
    end
    function g:Recovered(reload)
        local current=c.session.current
        if current then inactive[current]={label=reload and "Inactive after reload" or "Inactive after login"} end
    end
    local function check(ok,why)
        if not ok then issue=why error("trinket check",0) end
    end
    local function guard(fn,...)
        issue=nil
        if not pcall(fn,...) then stop(issue or "Client check unavailable.") end
    end
    local function real()
        return not (c.dashboard and c.dashboard.frame:IsShown() and c.dashboard.db~=c.history.db)
            and not (c.panel.tools and c.panel.tools.original)
            and (not c.gearGuard or c.gearGuard())
    end
    function g:Available(db,id)
        return db==c.history.db and c.bossEvents and not self.unavailable and preferences(c,id)~=nil
    end
    function g:Enabled(id,r)
        return permitted(c,id,r)
    end
    local function selected(s)
        local p=c.history.db.profiles and c.history.db.profiles[s.profile]
        if not p or type(p.routes)~="table" or p.place~=s.profilePlace or not s.route or not s.route.steps then return false end
        for _,r in ipairs(p.routes) do
            if r==s.route then return true end
        end
        return false
    end
    -- Visibility is advisory. Revalidate the live selection and both slots on click.
    function g:Status(current,index)
        local s=c.session
        if not s or s.current~=current or not s.route then return "No active route","off" end
        if s.state=="paused" then return "Paused  ·  Planned trinkets","idle" end
        if run then
            if run.current~=current or run.index~=index then return "Checking route","idle" end
            if run.swap then
                if run.combat then return "Queued  ·  Waiting for combat to end","idle" end
                return run.once and "Equipping once" or "Checking trinkets","idle"
            end
            local step=run.route.steps[index]
            if not step[13] and not step[14] then return "Keep equipped" end
            return "Trinkets verified"
        end
        local step=s.route.steps and s.route.steps[index]
        if not step then return "No planned trinkets","off" end
        if not selected(s) then return "Route changed  ·  Plan only","idle" end
        if not self:Available(c.history.db,s.profile) then return "Switching unavailable","error" end
        local auto=permitted(c,s.profile,s.route)
        local note=inactive[current]
        local once=step[13]~=nil or step[14]~=nil
        if note and note.detail and (auto or note.locked or note.once) then
            local tone=note.label=="Manual override" and "idle" or "error"
            return note.label,tone,once and not note.locked,auto and not note.locked,note.detail
        end
        if not auto then return "Auto-equip off","off",once end
        return note and note.label or "Inactive for this run","idle",once,true
    end
    function g:Save(id,old,r,on)
        local group=preferences(c,id)
        if not group then return end
        if old then group[old.name]=nil end
        if on and r then group[r.name]=signature(c.history.db.profiles[id],r) end
        local layout=c.options.layout
        if not layout.trinketPlans and next(group) then layout.trinketPlans={version=1,profiles={}} end
        if layout.trinketPlans then layout.trinketPlans.profiles[id]=next(group) and group or nil end
        if run and run.route==old then stop("Route settings changed.") end
    end
    function g:Command(off)
        local s=c.session
        if off then
            if not s or not s.route then return report("No session route selected.") end
            self:Save(s.profile,s.route,nil,false)
            stop()
            return report("Off for this route on this character.")
        end
        if not s or not s.route or not s.current or s.state=="stopped" then
            return report("No active dungeon route.")
        end
        local v=addon.RouteProgress(s.route,s.current)
        local step=v.steps[v.index]
        if not step then return report("Route ended.") end
        local label,_,_,resume,detail=self:Status(s.current,v.index)
        report("Step "..v.index.."  ·  "..step.name.."  ·  "..label..
            (detail and "  ·  "..detail or "")..(resume and "  ·  Resume from the route companion." or ""))
    end
    function g:Cancel()
        stop()
    end
    function g:Pause()
        if not run then return end
        if run.swap then return stop("Session paused.") end
        run.combat,run.exit=nil,nil
    end

    local function context()
        local s=c.session
        local zone,kind=GetInstanceInfo()
        check(s==run.session and s.state=="running" and s.current==run.current
            and s.current.clock==run.clock and s.route==run.route and s.profile==run.profile
            and c.instance==run.key and s.byInstance[run.key]==s.current and not c.returning
            and not c.recovery and c.worldReady and real() and safe(kind)=="party"
            and safe(zone)==s.profilePlace and zone==addon.InstanceName(c.instance)
            and (run.once or permitted(c,s.profile,s.route)),"Run or route changed.")
        if run.clicked then
            check(selected(s) and signature(c.history.db.profiles[s.profile],s.route)==run.plan
                and addon.RouteProgress(s.route,s.current).index==run.index,"Displayed step changed.")
        end
    end

    local function tick()
        local now,q=GetTime(),run.swap
        if run.combat then
            check(now-q.queued<180,"Combat exit timed out.")
            return
        end
        context()
        check(now<=q.deadline,"Swap timed out.")
        if fighting() then
            check(not q.sent and not q.opening,"Combat or lockdown resumed.")
            return
        end
        local reason=blocked()
        check(not reason,reason)
        local locked=flag(IsInventoryItemLocked(13)) or flag(IsInventoryItemLocked(14))
        for n=13,14 do
            local actual=worn(n)
            check(actual==q.expected[n] or (q.busy==n and actual==q.step[n]),"Trinkets changed.")
        end
        if q.busy then
            local n=q.busy
            if locked or now-q.sent<.35 or worn(n)~=q.step[n] then return end
            q.expected[n],q.busy,q.deadline=q.step[n],nil,now+1
            if q.step[27-n] and q.step[27-n]~=q.expected[27-n] then return end
        end
        check(not locked,"Trinket slot locked.")
        local items,why=sources(q)
        check(items,why)
        if not next(items) then
            timer:SetScript("OnUpdate",nil)
            run.swap=nil
            if run.once then
                inactive[run.current]={label="Auto-equip inactive"}
                report(q.step.name.."  ·  Trinkets verified. Automatic switching remains inactive.",true)
                run=nil
            elseif run.clicked or q.sent then
                local result=(q.step[13] or q.step[14]) and "Trinkets verified." or "Keep equipped."
                report(q.step.name.."  ·  "..result)
                run.clicked,run.plan=nil,nil
            end
            return
        end
        q.sources=items
        local n=items[13] and 13 or 14
        check(not q.requested[n] and not fighting(),"Unsafe request.")
        q.requested[n],q.busy,q.sent,q.deadline=true,n,now,now+3
        local ok,result=pcall(C_Item.EquipItemByName,q.step[n],n)
        check(ok and safe(result)~=false,"Slot "..n.." request failed.")
    end
    local function queue(index,opening)
        local step=run.route.steps[index]
        if not step then stop() return end
        local now=GetTime()
        run.index=index
        run.swap={step=step,expected=run.expected,queued=now,opening=opening,requested={},
            deadline=(opening and now or run.exit or now)+2}
        timer:SetScript("OnUpdate",function() guard(tick) end)
    end
    local function begin(s,index,action)
        run={session=s,current=s.current,clock=s.current.clock,key=c.instance,
            route=s.route,profile=s.profile,index=index,once=action=="once",clicked=action}
        if action then run.plan=signature(c.history.db.profiles[s.profile],s.route) end
        context()
        check(c.bossEvents and not g.unavailable,"Required events unavailable.")
        check(not fighting(),"Already in combat.")
        run.expected={[13]=worn(13),[14]=worn(14)}
        queue(index,true)
    end
    local function start()
        local s=c.session
        if not s or s.state~="running" or not s.current or not s.route or not c.instance
            or not c.instance:match("^party:") or not permitted(c,s.profile,s.route)
            or not real() or c.returning or addon.HasDungeonActivity(s.current) then return end
        if not selected(s) or not addon.FarmRoutes(c.history.db.profiles[s.profile]) then return end
        if inactive[s.current] and inactive[s.current].locked then return end
        inactive[s.current]=nil
        begin(s,1)
    end
    local function request(action,current,route,index)
        local s=c.session
        if run or not s or s.state~="running" or current~=s.current or route~=s.route
            or not current or not route or not real() or c.returning or c.recovery
            or not c.instance or not c.instance:match("^party:") or not selected(s)
            or not addon.FarmRoutes(c.history.db.profiles[s.profile])
            or addon.RouteProgress(route,current).index~=index then return end
        local _,_,once,resume=g:Status(current,index)
        if not ((action=="once" and once) or (action=="resume" and resume)) then return end
        if not g:Ready() then return end
        begin(s,index,action)
        local items,why=sources(run.swap)
        check(items,why)
        run.swap.sources=items
    end
    local function ready()
        return real() and not fighting() and not blocked()
    end
    function g:Ready()
        local ok,value=pcall(ready)
        return ok and value
    end
    function g:Request(action,current,route,index)
        guard(request,action,current,route,index)
    end
    function g:Start()
        stop()
        guard(start)
    end
    local function credit(id,name)
        if not run then return end
        if run.clicked then
            if addon.RouteProgress(run.route,run.current).index~=run.index then stop("Displayed step changed.") end
            return
        end
        context()
        local index=nextIndex(run.route.steps,run.index,id,name)
        if not index then return end
        check(run.combat or (run.exit and GetTime()-run.exit<=2),"No matching combat window.")
        check(not run.swap or (run.combat and not run.swap.sent),"Another swap pending.")
        queue(index,false)
    end
    function g:Credit(id,name)
        guard(credit,id,name)
    end
    local function event(key,arg)
        if not run then return end
        if key=="PLAYER_REGEN_DISABLED" then
            if run.session.state~="running" then return end
            check(not run.swap,"Combat started during a swap.")
            run.combat,run.exit=true,nil
        elseif key=="PLAYER_REGEN_ENABLED" then
            if run.combat then
                run.combat,run.exit=nil,GetTime()
                if run.swap then run.swap.deadline=run.exit+2 end
            end
        elseif key=="PLAYER_EQUIPMENT_CHANGED" then
            local n=safe(arg)
            if (n==13 or n==14) and not (run.swap and run.swap.busy==n) then
                check(worn(n)==run.expected[n],"Manual trinket change.")
            end
        elseif key=="ADDON_ACTION_BLOCKED" or key=="ADDON_ACTION_FORBIDDEN" then
            if safe(arg)==addonName then stop("Client blocked the request.") end
        elseif key=="PLAYER_LEAVING_WORLD" or key=="PLAYER_LOGOUT" then stop()
        elseif key=="PLAYER_DEAD" then stop("Player died.")
        elseif run.swap then stop("Inventory interaction.") end
    end
    events:SetScript("OnEvent",function(_,key,arg) guard(event,key,arg) end)
    for _,key in ipairs({"PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_EQUIPMENT_CHANGED",
        "PLAYER_DEAD","PLAYER_LEAVING_WORLD","PLAYER_LOGOUT","TRADE_SHOW","MERCHANT_SHOW","BANKFRAME_OPENED"}) do
        local ok,registered=pcall(events.RegisterEvent,events,key)
        if not ok or registered==false then g.unavailable=true end
    end
    for _,key in ipairs({"ADDON_ACTION_BLOCKED","ADDON_ACTION_FORBIDDEN"}) do
        pcall(events.RegisterEvent,events,key)
    end
    return g
end

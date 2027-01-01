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

local function report(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff83dfc8LootFlow|r  Auto-equip  ·  "..text)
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
    local function stop(reason)
        local old=run
        run=nil
        timer:SetScript("OnUpdate",nil)
        if old and old.swap and old.swap.sent then
            reason=(reason or "Interrupted.").." Check both slots manually."
        end
        if old and reason then report("Stopped for this run. "..reason) end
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
    -- The companion only observes this state. It cannot queue or retry swaps.
    function g:Status(current,index)
        if not run or run.current~=current or run.index~=index then return "Manual gear" end
        if run.swap then
            if run.combat then return "Queued  ·  Waiting for combat to end" end
            return "Checking trinkets"
        end
        local step=run.route.steps[index]
        if not step[13] and not step[14] then return "Keep equipped" end
        return "Trinkets verified"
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
        if run then return report("Step "..run.index.."  ·  "..run.route.steps[run.index].name) end
        if s and permitted(c,s.profile,s.route) then
            return report("Inactive. Select this route for a fresh run to start again.")
        end
        report("Inactive. Enable per route in Manage farms and save before starting a new run.")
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
            and permitted(c,s.profile,s.route),"Run or route changed.")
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
            if q.sent then report(q.step.name.."  ·  Trinkets verified.") end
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
    local function start()
        local s=c.session
        if not s or s.state~="running" or not s.current or not s.route or not c.instance
            or not c.instance:match("^party:") or not permitted(c,s.profile,s.route)
            or not real() or c.returning or addon.HasDungeonActivity(s.current) then return end
        local profile=c.history.db.profiles[s.profile]
        local found=false
        for _,r in ipairs(addon.FarmRoutes(profile) or {}) do if r==s.route then found=true end end
        if not found then return end
        run={session=s,current=s.current,clock=s.current.clock,key=c.instance,
            route=s.route,profile=s.profile,index=1}
        context()
        check(c.bossEvents and not g.unavailable,"Required events unavailable.")
        check(not fighting(),"Already in combat.")
        run.expected={[13]=worn(13),[14]=worn(14)}
        queue(1,true)
    end
    function g:Start()
        stop()
        guard(start)
    end
    local function credit(id,name)
        if not run then return end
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

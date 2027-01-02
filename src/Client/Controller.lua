local _, addon = ...
local Controller = {}
Controller.__index = Controller

local function notice(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff83dfc8LootFlow|r  " .. text)
end

local function location()
    local name, kind = GetInstanceInfo()
    if name and name ~= "" and (kind == "party" or kind == "raid") then
        return name, kind .. ":" .. name
    end
    return GetZoneText() or "LootFlow"
end

local function samePlan(a,b)
    return a and b and a.place==b.place and a.id==b.id and a.name==b.name and a.route==b.route
end

local function setPlan(s,choice)
    s.profilePlace,s.profile,s.route = choice.place,choice.id,choice.route
end

function Controller:Plans(place)
    local list,default = addon.FarmPlans(self.history.db,place)
    for _,plan in ipairs(list) do plan.auto=self.gear:Enabled(plan.id,plan.route) end
    local s = self.session
    if s and s.state~="stopped" then
        for _,plan in ipairs(list) do
            if plan.id==s.profile and plan.route==s.route then return list,default,plan end
        end
        -- A saved route can have been removed from another character.
        local current = {place=place,id=s.profile,name=addon.FarmName(self.history.db,place,s.profile),route=s.route}
        table.insert(list,1,current)
        return list,default,current
    end
    for _,plan in ipairs(list) do
        if samePlan(self.nextPlan,plan) then return list,default,plan end
    end
    return list,default,default
end

function Controller:PickProfile(place)
    local s = self.session
    if not self.history or not s or s.state=="stopped" then return end
    local list,choice = addon.FarmPlans(self.history.db,place)
    for _,plan in ipairs(list) do
        if samePlan(self.nextPlan,plan) then choice=plan break end
    end
    self.nextPlan = nil
    setPlan(s,choice)
end

function Controller:ProfileLabel()
    local s,db = self.session,self.history and self.history.db
    self.options.canSwitch = false
    if not db or not db.profiles or self.recovery or self.readOnly then return end
    local place = self.place or self.options.zone
    local active = s and s.state~="stopped"
    if active and s.profilePlace~=place then return end
    local id = active and s.profile or nil
    for i,p in ipairs(db.profiles) do
        if p.place==place then
            self.options.canSwitch = true
            if not active and p.default then id=i end
        end
    end
    if not self.options.canSwitch then return end
    -- The amounts still on screen belong to the stopped session.
    if s and s.state=="stopped" then return end
    local nextPlan = self.nextPlan
    if not active and nextPlan and nextPlan.place==place then id=nextPlan.id end
    local p = db.profiles[id]
    return p and p.place==place and p.name or place
end

local function here(c,place,key)
    local zone,base = location()
    local actual = base and base..":"..(c.generations[zone] or 0)
    return not c.recovery and not c.readOnly and place==zone and key==c.instance and actual==key
end

function Controller:OpenPicker(prompt)
    local place,key = location(),self.instance
    local s = self.session
    local active = s and s.state~="stopped"
    if not self.history or not here(self,place,key) or (active and s.profilePlace~=place) then return end
    local host = prompt or self.panel.frame
    if not self.picker then self.picker = addon.NewFarmPicker() end
    local f = self.picker
    if f:IsShown() and f.host==host then f:Hide() return end
    local function valid()
        return self.session==s and (not s or (s.state~="stopped")==active)
            and self.instance==key and self.place==place and host:IsVisible()
            and (not prompt or (prompt.entry==key and self.options.askStart and not self.options.autoStart))
    end
    local function choose(plan,action)
        if not valid() or not here(self,place,key) then f:Hide() return end
        local list = self:Plans(place)
        local found
        for _,option in ipairs(list) do if samePlan(option,plan) then found=option break end end
        if not found then f:Hide() notice("Farm or route changed. Choose again.") return end
        if active then
            self:CheckSupplies()
            if not addon.CanChangeFarm(s) or action~="choose" then return f:Refresh() end
            local change = s.profile~=plan.id
            self.gear:Cancel()
            setPlan(s,plan)
            if change and s.total.costs==0 then
                if s.state=="paused" then s.pendingPreset=true else self:ChargeSupplies("start") end
            end
        elseif action=="default" then
            local db = self.history.db
            addon.SetDefaultFarm(db,place,plan.id)
            if plan.id~=0 then db.profiles[plan.id].defaultRoute = plan.route and plan.route.name end
            self.nextPlan = nil
            local d = self.dashboard
            if d and d.db==db and d.inFarms and d.farms and d.farms.page=="Manage farms" then d.farms:Manage() end
        else
            self.nextPlan = plan
        end
        if self.prompt and self.prompt:IsShown() then self:UpdateOffer() end
        if action=="default" then f:Refresh() else f:Hide() end
        if action=="start" then
            if prompt then prompt:Accept() else self:Action("play") end
        end
        self.panel:Refresh()
    end
    f:Open(host,active and s or nil,valid,choose,function() return self:Plans(place) end)
end

function Controller:CheckLockouts()
    if not self.worldReady or not self.ledger then return end
    local count,available = self.ledger:PollExpirations()
    if not available or self.options.layout.lockoutAlert==false then return end
    local message = count==1 and "Instance lockout expired." or count.." instance lockouts expired."
    DEFAULT_CHAT_FRAME:AddMessage("|cff94ded0LootFlow|r  "..message.."  |cff94ded0"..available.."/5 entries available.|r")
end

function Controller:UpdateEntries(visits)
    local options = self.options
    options.profile = self:ProfileLabel()
    options.hourly, options.entries24h, options.nextSeconds = nil, nil, nil
    options.pendingExit = nil
    if not self.ledger then return end
    local hourly, entries24h, wait = self.ledger:Remaining(visits)
    if hourly then
        options.hourly = hourly .. " / 5"
        options.entries24h = tostring(entries24h)
        options.nextSeconds = wait
        options.pendingExit = hourly<5 and not wait
    end
    return hourly, entries24h, wait
end

function Controller:DismissPrompt()
    if self.prompt then self.prompt:Hide() end
    if self.picker then self.picker:Hide() end
end

function Controller:UpdateOffer()
    if not self.history then return end
    local list,_,selected = self:Plans(self.prompt.place)
    self.prompt:ShowPlan(#list>1 and selected or nil)
end

function Controller:PlansChanged()
    if self.dashboard and self.dashboard.db~=self.history.db then return end
    if self.picker then self.picker:Hide() end
    if self.nextPlan then
        local _,_,choice = self:Plans(self.nextPlan.place)
        if not samePlan(self.nextPlan,choice) then self.nextPlan=nil end
    end
    if self.prompt and self.prompt:IsShown() then self:UpdateOffer() end
    self.panel:Refresh()
end

function Controller:Ask(name, key)
    if not self.prompt then
        self.prompt = addon.NewEntryPrompt(function(expected)
            if not self.options.askStart or self.options.autoStart or self.readOnly or self.recovery then return end
            if self.session and self.session.state ~= "stopped" then return end
            local zone, base = location()
            if not base or self.instance ~= expected or base .. ":" .. (self.generations[zone] or 0) ~= expected then return end
            self.options.zone = zone
            self:Start()
        end,nil,nil,function(prompt) self:OpenPicker(prompt) end)
    end
    self.prompt:Offer(name, key)
    self:UpdateOffer()
end

function Controller:ChargeSupplies(phase,minute)
    local s = self.session
    if not s or s.state~="running" then return end
    local p = addon.Expenses.Match(self.expenseDB,s,true)
    if not p then return end
    local n,reason = addon.Expenses.Apply(self,s,p,s.current and s.current.index,phase,minute)
    if not n then notice(reason.." Check Settings > Expenses.")
    elseif n>0 then notice(p.name.."  ·  Recorded "..addon.PanelMoney(n).." in expenses.") end
end

-- Use active session time, even with the tracker hidden. Cross each minute
-- once so removing a charge doesn't cause the next frame to put it back.
function Controller:CheckSupplies()
    local s = self.session
    if not s or s.state~="running" then return end
    local minute = addon.Expenses.Minute(s)
    local previous = self.supplyMinute or minute
    if minute<=previous then return end
    self.supplyMinute = minute
    for at=previous+1,minute do self:ChargeSupplies("minute",at) end
end

local function gross(s)
    return s.total.coins+s.total.vendor+s.total.market
end

local function canHighlight(c)
    local p = c.panel
    return c.session and c.session.state=="running" and p.frame:IsVisible()
        and not (p.tools and p.tools.original)
end

-- Only acquisitions can cross a milestone. Repricing, resuming a session
-- and changing expense settings must never manufacture a celebration.
local function milestone(c,before,opts)
    if not opts.milestone then return end
    local step = opts.milestoneGold*10000
    local n = math.floor(gross(c.session)/step)
    -- Store gold, since a player can change the interval during a session.
    local gold = n*opts.milestoneGold
    if n > math.floor(before/step) and gold > (c.lastMilestone or 0) then
        c.lastMilestone = gold
        c.panel:Highlight("milestone",gold,opts)
    end
end

-- Keep short-lived references only for drops whose quality or value may
-- still arrive. Never derive notifications by scanning recovered batches.
local function dropHighlight(c,batch,opts,previous)
    local info = c.options.items[batch.item]
    local quality = info and info.quality
    local key = addon.LootHighlight(opts,quality,batch)
    if key and key~=previous then c.panel:Highlight(key,nil,opts) end
    local pending = not quality and (opts.legendary or opts.epic or opts.rare) or
        (not batch.price and (opts.valuable or opts.milestone))
    return pending,key
end

local function acquired(c,batch,before)
    if not canHighlight(c) then return end
    local opts = addon.HighlightOptions(c.options.layout)
    if batch then
        local pending,key = dropHighlight(c,batch,opts)
        if pending then
            local list = c.recentDrops or {}
            c.recentDrops = list
            if #list >= 64 then table.remove(list,1) end
            list[#list+1] = {batch=batch,at=GetTime(),price=batch.price,key=key}
        end
    end
    milestone(c,before,opts)
end

local function settled(c,id)
    local list = c.recentDrops
    if not list then return end
    if not canHighlight(c) then c.recentDrops=nil return end
    local opts = addon.HighlightOptions(c.options.layout)
    local added = 0
    for i=#list,1,-1 do
        local drop = list[i]
        local batch = drop.batch
        if batch.edited or GetTime()-drop.at>5 then
            table.remove(list,i)
        elseif batch.item==id then
            if not drop.price and batch.price and batch.source~="personal" then
                added = added+batch.quantity*batch.price
                drop.price = batch.price
            end
            local pending,key = dropHighlight(c,batch,opts,drop.key)
            drop.key = key
            if not pending then table.remove(list,i) end
        end
    end
    if #list==0 then c.recentDrops=nil end
    if added>0 then milestone(c,gross(c.session)-added,opts) end
end

local function completedRun(c,run)
    if not run or not canHighlight(c) then return end
    local opts = addon.HighlightOptions(c.options.layout)
    if not opts.fastest then return end
    local seconds = addon.FasterRun(c.session,run)
    if seconds and run ~= c.lastBest then
        c.lastBest = run
        c.panel:Highlight("fastest",seconds,opts)
    end
end

function Controller:Start(skipOpening)
    self.lastMilestone,self.lastBest,self.recentDrops = nil,nil,nil
    self:DismissPrompt()
    self.stoppedZone = nil
    self.options.layout.cleared = nil
    self.session = addon.StartSession(GetTime, self.instance)
    self.supplyMinute = 0
    self.session.farm = self.options.zone
    self:PickProfile(self.options.zone)
    self.session.profileDungeon = self.instance ~= nil
    self.pending = {}
    self.panel:SetSession(self.session)
    self:ChargeSupplies("start")
    if not skipOpening then self.gear:Start() end
    if self.editor and self.editor.sessionPage then self.editor:OpenSession() end
end

function Controller:EndReturn()
    self.returning = nil
    if self.returnPrompt then self.returnPrompt:Hide() end
end

function Controller:ConfirmReturn(expected)
    local p,s = self.returning,self.session
    self:EndReturn()
    if not p or p.key ~= expected or self.instance ~= expected or not s or s.state == "stopped"
        or s.current ~= p.run then return end
    local name,base = location()
    if name ~= p.name or base ~= "party:"..name then return end
    local n = (self.generations[name] or 0)+1
    -- Do not let a conflicting saved generation overwrite another run.
    if s.byInstance[base..":"..n] then return end
    self.generations[name] = n
    self.instance = base..":"..n
    if self.ledger then
        self.ledger:Enter(name,p.at)
    end
    s:SplitReturn(self.instance,p)
    self.gear:Start()
    completedRun(self,p.run)
    self.panel.whole = false
    self:ChargeSupplies("run")
    self.panel:Refresh()
end

function Controller:Zone(initial, reload, priorKey)
    local name, key = location()
    self.place = name
    if self.nextPlan and self.nextPlan.place~=name then self.nextPlan=nil end
    if self.recovery or not self.worldReady then
        self.options.zone = name
        self.panel:Refresh()
        return
    end
    self.options.zone = self.stoppedZone or name
    -- The map alone cannot distinguish two visits to the same dungeon.
    if key then
        self.lastDungeon = name
        key = key .. ":" .. (self.generations[name] or 0)
    end
    if key ~= self.instance then
        self.gear:Cancel()
        self:CheckSupplies()
        self:DismissPrompt()
        self:EndReturn()
        if self.ledger and self.instance then self.ledger:Leave() end
        local dungeon = key and key:match("^party:")
        -- Reloading or resuming inside the same run is not an entry. Party
        -- resets during logout are counted separately on confirmation.
        if dungeon and self.ledger and (reload or key == priorKey) then
            self.ledger:Resume(name)
        elseif dungeon and self.ledger then
            local counted = self.ledger:Enter(name)
            local s = self.session
            if counted and s and s.state ~= "stopped" and s.byInstance[key] then
                -- A new entry after the old slot expired can reuse the map key.
                self.generations[name] = (self.generations[name] or 0) + 1
                key = "party:" .. name .. ":" .. self.generations[name]
            end
        end
        local fresh=key and self.session and not self.session.byInstance[key]
        self.instance = key
        local before = self.session and #self.session.runs
        if self.session then
            local run = self.session.current
            self.session:Location(key)
            if not initial and self.session.current~=run then completedRun(self,run) end
        end
        if key and self.session and not self.session.profileDungeon then
            self:PickProfile(name)
            self.session.profileDungeon = true
        end
        if before and #self.session.runs>before then self:ChargeSupplies("run") end
        if fresh and not initial then self.gear:Start() end
        if key and not self.readOnly and not (initial and self.options.layout.cleared) and
            (not self.session or (self.session.state == "stopped" and not initial)) then
            if dungeon and self.options.autoStart then
                self.options.zone = name
                self:Start(reload)
            elseif self.options.askStart and not self.options.autoStart and not reload then
                self:Ask(name, key)
            end
        end
    end
    self.panel:Refresh()
end

function Controller:SaveExits()
    if not self.ledger or not self.worldReady then return end
    local exits = self.ledger:SaveExits()
    if LootFlowItemLinksDB==nil and exits then LootFlowItemLinksDB={} end
    if type(LootFlowItemLinksDB)=="table" then LootFlowItemLinksDB.hourlyExits=exits end
end

function Controller:Save()
    self:CheckSupplies()
    if self.readOnly or self.recovery or not self.session then return end
    local data = addon.WriteSession(self)
    if data then
        local links = addon.SaveItemLinks(self.session)
        links.statistics = addon.SaveRunStats(self.session,data)
        if type(LootFlowItemLinksDB)=="table" then
            links.unrecognizedStatistics = self.unrecognizedStatistics or LootFlowItemLinksDB.unrecognizedStatistics
        end
        if type(LootFlowItemLinksDB)=="table" then links.hourlyExits=LootFlowItemLinksDB.hourlyExits end
        LootFlowItemLinksDB = links
        LootFlowItemLinksDB.profile = self.session.profile
        LootFlowItemLinksDB.route = self.session.route
        LootFlowItemLinksDB.pendingPreset = self.session.pendingPreset
        if addon.Resets then addon.Resets.Save(self,LootFlowItemLinksDB) end
        LootFlowSessionDB = data
    else
        notice("Unable to save this session. Previous data left intact.")
    end
end

function Controller:EnterWorld(reload)
    local initial = not self.worldReady
    self.worldReady = true
    if initial and self.ledger then self.ledger:PollExpirations() end
    local saved = self.recovery
    if not saved then return self:Zone(initial, reload) end
    self.recovery = nil
    if saved.session.state == "stopped" and self.options.layout.cleared then
        self.generations, self.lastDungeon = saved.generations, saved.lastDungeon
        return self:Zone(true, reload)
    end
    self.session, self.pending = saved.session, saved.pending
    self.lastMilestone = math.floor(gross(self.session)/10000)
    self.supplyMinute = addon.Expenses.Minute(self.session)
    addon.RestoreItemLinks(self.session,LootFlowItemLinksDB)
    if type(LootFlowItemLinksDB)=="table" then
        if not addon.RestoreRunStats(self.session,LootFlowSessionDB,LootFlowItemLinksDB.statistics) then
            self.unrecognizedStatistics = LootFlowItemLinksDB.statistics
            notice("Unrecognized boss records kept separately. Continuing this session.")
        end
    end
    self.session.farm = saved.zone
    local place = saved.zone
    for _,run in ipairs(LootFlowSessionDB.runs) do
        local dungeon = run.key:match("^party:(.+):%d+$") or run.key:match("^raid:(.+):%d+$")
        if dungeon then place,self.session.profileDungeon = dungeon,true break end
    end
    local id = type(LootFlowItemLinksDB) == "table" and LootFlowItemLinksDB.profile
    local profiles = self.history and self.history.db.profiles
    self.session.profilePlace = place
    self.session.profile = profiles and profiles[id] and profiles[id].place == place and id or 0
    if self.session.profile~=0 then
        local r = LootFlowItemLinksDB.route
        if type(r)=="table" then
            self.session.route = addon.RoutePlan(r.name,r.bosses,r.opening,r.steps)
            for _,route in ipairs(addon.FarmRoutes(profiles[id]) or {}) do
                if route.serial==r.serial and addon.SameRoute(route,self.session.route) then
                    self.session.route=route
                end
            end
        end
    end
    if type(LootFlowItemLinksDB)=="table" and LootFlowItemLinksDB.pendingPreset==true
        and self.session.profile==id and addon.CanChangeFarm(self.session) then self.session.pendingPreset=true end
    if self.session.state == "stopped" then self.stoppedZone = saved.zone end
    self.generations, self.lastDungeon = saved.generations, saved.lastDungeon
    -- A new login may reuse line IDs. Only carry them through a UI reload.
    if reload then
        for key in pairs(saved.lines) do self.session.events[key] = true end
    end
    local prior = LootFlowSessionDB.current and LootFlowSessionDB.runs[LootFlowSessionDB.current]
    self.instance = nil
    local priorKey = prior and self.session.state ~= "stopped" and prior.key
    self:Zone(true, reload, priorKey)
    if not self.instance then self.session:Location(nil) end
    if saved.running then self.session:Resume() end
    self.gear:Recovered(reload)
    if initial and not reload and priorKey and priorKey == self.instance and addon.Resets then
        addon.Resets.Check(self)
    end
    for id in pairs(self.session.total.items) do
        self:Resolve(id)
    end
    self.panel:SetSession(self.session)
end

local function openDashboard(c, mode)
    if not (c.history and addon.NewDashboard and addon.Overview) then
        notice("Restart Forever to load the dashboard.")
        return
    end
    if c.editor then c.editor.frame:Hide() end
    c.dashboard = c.dashboard or addon.NewDashboard(c)
    c.dashboard:Open(mode)
end

function Controller:Action(action, item)
    if action~="profile" and self.picker then self.picker:Hide() end
    if action == "dashboard" then return openDashboard(self, "overview") end
    if action == "expenses" then
        openDashboard(self,"settings")
        local settings = self.dashboard and self.dashboard.preferences
        if settings then
            settings:SelectTab("Expenses")
            settings.expenseView:ShowPage("Ledger")
        end
        return
    end
    if self.recovery then return end
    local s = self.session
    if action == "play" and (not s or s.state == "stopped") then
        self.stoppedZone = nil
        self.worldReady = true
        self:Zone(true)
        if self.session == s then self:Start() end
    elseif action == "profile" then
        self:OpenPicker()
    elseif action == "pause" and s then
        self:CheckSupplies()
        self.panel:ClearHighlight()
        s:Pause()
        self.gear:Pause()
    elseif action == "resume" and s then
        s:Resume()
        if s.pendingPreset then
            s.pendingPreset = nil
            if s.total.costs==0 and addon.CanChangeFarm(s) then self:ChargeSupplies("start") end
        end
    elseif action == "stop" and s and s.state ~= "stopped" then
        self:CheckSupplies()
        self:EndReturn()
        self.stoppedZone = self.options.zone
        self.recentDrops = nil
        completedRun(self,s.current)
        s:Stop()
        self.gear:Cancel()
        if self.history then
            local ok, warning = pcall(addon.RecordHistory, self)
            s.historyError = not ok or warning~=nil or self.history.warning~=nil
            if not ok then notice("Unable to record history. Your session is still available.")
            elseif warning then notice(warning) end
            local d=self.dashboard
            if d and d.frame:IsShown() then
                if d.inStatistics then d.statistics:Refresh(true) else d:Refresh() end
            end
        end
    elseif action == "clear" and s and s.state == "stopped" then
        -- Preserve the stopped recovery snapshot, including results history could not store.
        self:Save()
        self.options.layout.cleared = true
        self.session, self.stoppedZone, self.pending = nil, nil, {}
        self.options.zone = location()
        if self.editor then self.editor.frame:Hide() end
        if self.panel.bar then self.panel.bar:Close() end
        self.panel:SetSession(nil)
    elseif action == "nextRun" and s and s.state ~= "stopped" then
        self:EndReturn()
        local run = s.current
        if s:NextRun(self.instance) then
            self.gear:Start()
            completedRun(self,run)
            self:ChargeSupplies("run")
            self.panel.whole = false
            if self.panel.bar then self.panel.bar.loot.whole = false end
        end
    elseif action == "reset" then
        if self.instance then
            notice("Leave the instance before resetting.")
        elseif ResetInstances then
            ResetInstances()
        else
            notice("Instance reset is unavailable.")
        end
    elseif action == "settings" or action == "item" or action == "breakdown" then
        if item and self.pending[item] then self:Resolve(item) end
        if not self.editor then self.editor = addon.NewPriceEditor(self) end
        self.editor:Open(item)
        if action == "breakdown" then self.editor:OpenSession() end
    end
end

function Controller:Metadata(id)
    local cached = self.options.items[id]
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    if cached and cached.vendor ~= nil and cached.quality ~= nil then
        if not cached.icon and get then cached.icon = select(10,get(id)) end
        return cached
    end
    if not get then return end
    local name, _, quality, _, _, _, _, _, equipLoc, icon, vendor, classID, subclassID = get(id)
    if not name then return end
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if type(vendor) ~= "number" or vendor < 0 or vendor % 1 ~= 0 then vendor = nil end
    self.options.items[id] = {
        name = name, icon = icon, vendor = vendor, quality = quality, classID = classID, subclassID = subclassID, equipLoc = equipLoc,
        color = color and { color.r, color.g, color.b },
    }
    return self.options.items[id]
end

function Controller:Prices(id, rule)
    local info = self:Metadata(id) or {}
    if not rule or rule[1] == "awaitQuality" then
        rule = self.pricing.items[id] or addon.InheritedRule(self,id,info)
    end
    if rule[1] == "awaitQuality" then return rule, {} end
    return rule, addon.PriceQuotes(id, info.vendor, rule, info.classID, info.equipLoc)
end

function Controller:ChangeRule(quality, item, source, personal)
    if self.pricingLocked then return end
    local db = self.pricing
    if item and personal then
        if not addon.ValidMoney(personal) or personal == 0 then return end
        db.items[item] = { personal = personal }
        db.personal, self.options.personal = true, true
    elseif source then
        local base = item and (db.items[item] or addon.InheritedRule(self,item,self.options.items[item] or {quality=quality}))
            or addon.QualityRule(db, quality)
        local rule = addon.ToggleSource(base, source)
        if not rule then return end
        if item then db.items[item] = rule else db.quality[quality] = rule end
    elseif item then
        db.items[item] = nil
    end
    self:RepriceMatching(item,quality)
end

function Controller:ChangeCategory(category,source)
    if self.pricingLocked or self.categoriesLocked then return end
    local rule = self.categories[category]
    if source then
        local nextRule = addon.ToggleSource(rule or {},source)
        if not nextRule or not addon.ValidCategory(category,nextRule) then return end
        self.categories[category] = nextRule
    elseif rule then
        self.categories[category] = nil
    else return end
    self:RepriceMatching(nil,nil,category)
end

function Controller:CanEditMembership()
    return not (self.pricingLocked or self.categoriesLocked or self.membershipLocked)
end

function Controller:SetMembership(id,target,expected)
    if not self:CanEditMembership() or not addon.ValidItemID(id)
        or (target~=false and target~=nil and not addon.IsCategory(target)) then return end
    local info = self:Metadata(id)
    local original,current = addon.CategoryOrigin(self,id,info)
    -- Require an explicit, still-current source for moves. Restoring a saved
    -- exception is safe even if the client no longer recognizes this ID.
    if expected~=current or (target~=nil and not info and not original) then return end
    if target==nil or target==original then
        self.membership[id] = nil
    elseif target~=current then
        self.membership[id] = {original=original,category=target}
    else return end
    -- If both categories use quality pricing, keep the acquisition quote.
    local nextGroup = addon.PriceCategory(id,info,self.membership)
    if self.categories[current] or self.categories[nextGroup] then
        self:RepriceMatching(nil,nil,nil,{[id]=true})
    end
    return true
end

function Controller:RestoreMembership(name)
    if not self:CanEditMembership() or not addon.IsCategory(name) then return end
    local changed = {}
    for id,edit in pairs(self.membership) do
        if edit.original==name or edit.category==name then
            self.membership[id] = nil
            if self.categories[edit.original] or self.categories[edit.category] then changed[id] = true end
        end
    end
    if next(changed) then self:RepriceMatching(nil,nil,nil,changed) end
end

function Controller:RepriceMatching(item,quality,category,changed)
    local s = self.session
    if not s or s.state == "stopped" then return end
    local affected = {}
    for id in pairs(s.total.items) do
        local info = self.options.items[id]
        local group = addon.PriceCategory(id,info,self.membership)
        local match = (changed and changed[id]) or (category and category == group)
            or (quality and info and info.quality == quality and not self.categories[group])
        if id == item or (not item and match and not self.pricing.items[id] and not s.overrides[id]) then
            local rule, quotes = self:Prices(id)
            s:Reprice(id, nil, rule, quotes)
            affected[id] = true
            self.pending[id] = nil
        end
    end
    -- An edit may turn a known price back into a pending one.
    for key, batch in pairs(s.events) do
        if type(batch) == "table" and affected[batch.item] and batch.price == nil then
            local list = self.pending[batch.item] or {}
            self.pending[batch.item] = list
            list[#list + 1] = key
        end
    end
    self.panel:Refresh()
end

function Controller:Resolve(id)
    local waiting = self.pending[id]
    if not self.session or not self.session.total.items[id] then
        -- Historical items can reach the editor without an active session.
        if self.editor and self.editor.item == id and self.editor.frame:IsShown() then
            self:Metadata(id)
            self.editor:Refresh()
        end
        return
    end
    if not waiting or self.session.state == "stopped" then
        self:Metadata(id)
        settled(self,id)
        if self.editor and self.editor.item == id and self.editor.frame:IsShown() then self.editor:Refresh() end
        self.panel:Refresh()
        return
    end
    local unresolved = {}
    for _, key in ipairs(waiting) do
        local b = self.session.events[key]
        local rule, quotes = self:Prices(id, b.pendingRule)
        if not self.session:Resolve(key, quotes, rule) then
            unresolved[#unresolved + 1] = key
        end
    end
    self.pending[id] = #unresolved > 0 and unresolved or nil
    settled(self,id)
    if self.editor and self.editor.item == id and self.editor.frame:IsShown() then self.editor:Refresh() end
    self.panel:Refresh()
end

-- The gear was already valued at acquisition. Exclude only quantities from
-- a matching disenchant window, never all enchanting materials in a session.
function Controller:Disenchanted()
    self.deCast = GetTime()
end

function Controller:LootWindow()
    if self.windowOpen then return end
    self.windowOpen, self.outputs = true, nil
    if not GetNumLootItems or not GetLootSlotLink or not GetLootSlotInfo then return end
    local now, slots = GetTime(), {}
    local itemSource = false
    for i = 1, GetNumLootItems() do
        local guid = GetLootSourceInfo and GetLootSourceInfo(i)
        if type(guid) == "string" then
            if guid:match("^Creature%-") or guid:match("^GameObject%-") then
                self.deCast = nil
                return
            end
            if guid:match("^Item%-") then itemSource = true end
        end
        local link = GetLootSlotLink(i)
        local id = link and tonumber(link:match("|Hitem:(%d+)"))
        local _, _, quantity = GetLootSlotInfo(i)
        if id and type(quantity) == "number" and quantity > 0 then
            slots[id] = (slots[id] or 0) + quantity
        end
    end
    if not next(slots) then
        self.windowOpen = nil
        return
    end
    self.outputs = { slots = slots, time = now, itemSource = itemSource,
        matched = self.deCast and math.abs(self.deCast - now) <= 2 }
end

function Controller:CloseLoot()
    self.windowOpen = nil
    if self.outputs then
        self.outputs.closed = GetTime()
        if self.deCast and math.abs(self.deCast - self.outputs.time) <= 2 then
            self.outputs.matched = true
        end
    end
    self.deCast = nil
end

function Controller:DisenchantOutput(id, count)
    local w = self.outputs
    if not w or (w.closed and GetTime() - w.closed > 1) then return false end
    local available = w.slots[id] or 0
    if available < count then return false end
    if not w.matched then
        w.matched = self.deCast and math.abs(self.deCast - w.time) <= 2
        if not w.matched and w.itemSource then
            local get = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
            if get then
                local _, _, _, _, _, class, subclass = get(id)
                w.matched = class == 7 and subclass == 12
            end
        end
    end
    if not w.matched then return false end
    w.slots[id] = available - count
    return true
end

local function feedItem(c,key,id,count,batch)
    local o = addon.FeedOptions(c.options.layout)
    if not o.enabled or not o.items or c.feed.editing then return end
    local price,source,rule
    if batch then
        price,source,rule = batch.observedPrice,batch.observedSource,batch.pendingRule
    elseif o.value then
        local quotes
        rule,quotes = c:Prices(id)
        price,source = addon.SelectPrice(rule,quotes)
    end
    local info = c:Metadata(id) or {}
    c.feed:Push(key,{item=id,count=count,name=info.name,icon=info.icon,color=info.color,
        price=price,source=source,rule=rule})
end

function Controller:Chat(event, text, line)
    -- Protected chat still has string type, but cannot be pattern-matched.
    if issecretvalue and issecretvalue(text) then return end
    if type(text) ~= "string" then return end
    if event == "CHAT_MSG_SYSTEM" then
        local name = self.messages.reset(text)
        if name and not self.instance and addon.Resets then addon.Resets.Success(self,name) end
        if name and not self.instance and (name == self.lastDungeon or (self.ledger and self.ledger:Last(name))) then
            if self.ledger then self.ledger:Reset(name) end
            self.generations[name] = (self.generations[name] or 0) + 1
        end
        return
    end
    local s = self.session
    local outside = not s or s.state=="stopped"
    local o = addon.FeedOptions(self.options.layout)
    local ambient = o.enabled and not o.sessionsOnly and not self.feed.editing
    if outside and not ambient then return end
    -- Keep readable loot and money on the existing missing-ID path.
    if issecretvalue and issecretvalue(line) then line = nil end
    self.serial = self.serial + 1
    local key = event .. (type(line) == "number" and line > 0 and ":" .. line or ":local:" .. self.serial)
    if event == "CHAT_MSG_LOOT" then
        local id, count, link = self.messages.item(text)
        if not id then return end
        if not outside and s.events[key] then return end
        if outside or s.state=="paused" then
            if not outside then s.events[key] = true end
            if ambient and o.items and not self:DisenchantOutput(id,count) then feedItem(self,key,id,count) end
            return
        end
        if self:DisenchantOutput(id, count) then
            s.events[key] = true
            return
        end
        local rule, quotes = self:Prices(id, s.overrides[id])
        local before = gross(s)
        if not s:Record(key, "loot", count, id, rule, quotes) then return end
        -- Preserve the actual drop for history, even across a reload.
        s.events[key].link = link
        s.total.items[id].link = link
        if s.current then s.current.items[id].link = link end
        acquired(self,s.events[key],before)
        -- A fresh drop can populate the cache even when the earlier item
        -- notification was missed. Resolve only unsettled batches.
        if self.pending[id] and s.events[key].price ~= nil then self:Resolve(id) end
        if s.events[key].price == nil then
            local waiting = self.pending[id] or {}
            self.pending[id] = waiting
            waiting[#waiting + 1] = key
        end
        feedItem(self,key,id,count,s.events[key])
    elseif event == "CHAT_MSG_MONEY" then
        local coins = self.messages.coins(text)
        if not coins then return end
        if outside or s.state=="paused" then
            if not outside then
                if s.events[key] then return end
                s:Record(key,"coins",coins)
            end
            if ambient then self.feed:Push(key,{count=coins}) end
            return
        end
        local before = gross(s)
        if not s:Record(key, "coins", coins) then return end
        acquired(self,nil,before)
        self.feed:Push(key,{count=coins})
    end
    self.panel:Refresh()
end

local function loadLayout()
    if LootFlowLayoutDB == nil then LootFlowLayoutDB = { version = 1 } end
    local db = LootFlowLayoutDB
    if type(db) ~= "table" or db.version ~= 1 then return {} end
    if db.mode ~= nil and db.mode ~= "compact" and db.mode ~= "panel" and db.mode ~= "bar" then return {} end
    if db.lootRows ~= nil and (type(db.lootRows) ~= "number" or db.lootRows % 1 ~= 0
        or db.lootRows < 1 or db.lootRows > 12) then return {} end
    for _, key in ipairs({"collapsed","cleared","hidden"}) do
        if db[key] ~= nil and type(db[key]) ~= "boolean" then return {} end
    end
    if addon.ValidGeometry and not addon.ValidGeometry(db) then return {} end
    if db.segments ~= nil and (not addon.ValidBar or not addon.ValidBar(db.segments)) then return {} end
    for _, key in ipairs({ "compact", "panel", "bar", "companion" }) do
        local pos = db[key]
        if pos ~= nil and not (type(pos) == "table" and type(pos.x) == "number"
            and type(pos.y) == "number" and math.abs(pos.x) < 100000 and math.abs(pos.y) < 100000) then
            return {}
        end
    end
    return db
end

local function showHelp()
    local prefix = SLASH_LOOTFLOW2 or SLASH_LOOTFLOW1
    notice(SLASH_LOOTFLOW2 and "Commands  /lf or /lootflow" or "Commands  /lootflow")
    local function line(suffix, description)
        DEFAULT_CHAT_FRAME:AddMessage("|cff94ded0" .. prefix .. suffix .. "|r  " .. description)
    end
    line("", "Show the tracker")
    line(" hide", "Hide the tracker")
    line(" toggle", "Show or hide without pausing")
    line(" panel", "Show the full panel with loot")
    line(" compact", "Show the compact tracker")
    line(" bar", "Show the horizontal bar")
    line(" setup", "Open pricing and session settings")
    line(" sessions", "Browse completed sessions")
    line(" loot", "Browse items from completed sessions")
    line(" farms", "Rank, compare and manage farms")
    line(" gear", "Show auto-equip status. Use gear off to disable the session route")
    line(" route", "Show or hide the route companion")
    line(" statistics", "Browse dungeon runs and boss kills")
    line(" settings", "Open dashboard settings and live preview")
    line(" dashboard", "Open history (also /lootflow overview)")
    line(" unlock", "Move, resize or adjust opacity")
    line(" home", "Restore this layout's default position")
    line(" minimap", "Show or hide the minimap button")
    line(" version", "Show installed version and newer releases seen")
    line(" help", "List commands")
end

local function shortcutTaken()
    -- Check both imported commands and aliases waiting for the chat system.
    if hash_SlashCmdList and hash_SlashCmdList["/LF"] then return true end
    for key, value in pairs(_G) do
        if type(key) == "string" and key:match("^SLASH_.+%d+$")
            and type(value) == "string" and value:lower() == "/lf" then
            return true
        end
    end
    return false
end

function addon.Connect()
    local c = setmetatable({
        options = { items = {}, unknownKills = true }, messages = addon.ClientMessages(),
        serial = 0, pending = {}, generations = {},
    }, Controller)
    c.pricing, c.pricingLocked = addon.LoadPricing()
    c.expenseDB,c.expensesLocked = addon.Expenses.Load()
    if c.expensesLocked then notice("Unknown expense presets. Existing data kept.") end
    c.categories, c.categoriesLocked = addon.LoadCategories()
    c.membership, c.membershipLocked = addon.LoadMembership()
    if c.membershipLocked then notice("Unknown category membership. Existing data kept.") end
    if c.pricingLocked then c.categories = {} end
    if c.categoriesLocked then notice("Unknown category settings. Existing category data kept.") end
    if addon.LoadHistory then
        c.history = addon.LoadHistory()
        if c.history.warning then notice(c.history.warning) end
    end
    c.options.autoStart = c.pricing.autoStart
    c.options.askStart = c.pricing.askStart
    if LootFlowEntriesDB == nil then LootFlowEntriesDB = { version = 1, entries = {} } end
    c.ledger = addon.NewLedger(LootFlowEntriesDB, GetServerTime or time)
    if c.ledger then
        -- Recover recent exits before pruning entries older than 24 hours.
        if type(LootFlowItemLinksDB)=="table" then
            c.ledger:RestoreExits(LootFlowItemLinksDB.hourlyExits)
        end
        c.ledger:Time()
        local last = c.ledger:Last()
        c.lastDungeon = last and last.name
    else
        notice("Entry counters unavailable. Existing lockout data left untouched.")
    end
    c.options.updateEntries = function(visits) return c:UpdateEntries(visits) end
    c.options.planPreview = function()
        if not c.options.canSwitch then return end
        local _,_,plan = c:Plans(c.place or c.options.zone)
        return plan
    end
    c.options.expenses, c.options.personal = c.pricing.expenses, c.pricing.personal
    if c.pricingLocked then notice("Unknown pricing settings. Using vendor defaults without saving changes.") end
    c.options.layout = loadLayout()
    c.fontName = addon.Graphite.selectFont(c.options.layout.font)
    c.options.rows = c.options.layout.lootRows
    c.panel = addon.NewPanel(UIParent, c.options, function(...) c:Action(...) end)
    c.gear = addon.NewTrinkets(c)
    c.panel.companion = addon.NewCompanion(c)
    c.feed = addon.NewFeed(c)
    c.panel.feed = c.feed
    c.panel.onHighlightCleared = function() c.recentDrops = nil end
    c.updates = addon.NewUpdates()
    c.expenseTimer = CreateFrame("Frame",nil,UIParent)
    local elapsed = 0
    c.expenseTimer:SetScript("OnUpdate",function(_,dt)
        elapsed = elapsed+dt
        if elapsed<.5 then return end
        elapsed=0
        c:CheckSupplies()
        c:CheckLockouts()
        c.updates:Tick(c)
    end)
    if c.options.layout.hidden then c.panel.frame:Hide() end
    if LootFlowSessionDB ~= nil then
        c.recovery = addon.ReadSession(LootFlowSessionDB)
        if not c.recovery then
            c.readOnly = true
            notice("Unrecognised session data. Saving disabled for this login. Existing data kept.")
        end
    end
    c:Zone()
    SLASH_LOOTFLOW1 = "/lootflow"
    if not shortcutTaken() then SLASH_LOOTFLOW2 = "/lf" end
    local function dispatch(command)
        local mode = command:lower():match("^%s*(.-)%s*$")
        if mode=="gear" or mode=="gear off" then return c.gear:Command(mode=="gear off") end
        if mode=="route" then
            c.panel:ToggleRoute()
            return notice(c.panel.layout.hideRoute and "Route hidden." or "Route shown with the tracker during dungeon routes.")
        end
        if mode == "help" then return showHelp() end
        if mode == "version" then return c.updates:Status() end
        if mode == "minimap" then
            if c.minimap then
                local hide = c.minimap:IsShown()
                c.options.layout.minimapHidden = hide
                c.minimap:SetShown(not hide)
            end
            return
        end
        local tools = c.panel.tools
        if mode == "unlock" then
            if c.dashboard then c.dashboard.frame:Hide() end
            if c.editor then c.editor.frame:Hide() end
            if addon.Unlock then addon.Unlock(c.panel) else notice("Restart Forever to load Unlock Mode.") end
            return
        end
        if tools and tools.original then tools:Finish(false) end
        if mode == "dashboard" or mode == "overview" or mode == "sessions" or mode == "loot" or mode == "settings" or mode == "farms" or mode == "statistics" then
            openDashboard(c, mode)
        elseif mode == "setup" then
            c:Action("settings")
        elseif mode == "toggle" then
            c.panel:ToggleVisibility()
        elseif mode == "compact" or mode == "panel" or mode == "bar" then
            c.panel.layout.hidden = nil
            c.panel:SetLayout(mode)
        elseif mode == "home" then
            c.panel:Home()
        else
            c.panel.layout.hidden = mode == "hide"
            c.panel.frame:SetShown(mode ~= "hide")
        end
    end
    SlashCmdList.LOOTFLOW = dispatch
    if addon.NewMinimapButton then
        c.minimap = addon.NewMinimapButton(c.options.layout, dispatch, c.panel)
    end
    return c
end

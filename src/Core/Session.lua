local _, addon = ...
local Session = {}
Session.__index = Session

-- The client adapter supplies a stable key for each confirmed instance entry.
function addon.StartSession(now, instance)
    local self = setmetatable({
        now = now, state = "running", total = addon.NewScope(now), runs = {},
        byInstance = {}, batches = {}, events = {}, costs = {}, overrides = {},
    }, Session)
    self.total.clock:Resume()
    self:Location(instance)
    return self
end

-- The physical entry key always refers to its latest run. Older runs keep
-- unique keys so the existing snapshot format preserves their loot and costs.
local manual = "manual:open"
local function archive(self, key)
    local old = self.byInstance[key]
    if old then
        if key ~= manual then old.archivedInstance = key end
        self.byInstance["manual:closed:" .. old.index] = old
        self.byInstance[key] = nil
    end
end

local function empty(run)
    -- A pending or zero-value item is still loot. Expenses alone are not.
    return run and not run.bosses and run.kills == 0 and run.coins == 0 and next(run.items) == nil
end

function Session:RunIsEmpty()
    return empty(self.current)
end

function addon.HasDungeonActivity(run)
    return run and not run.awaitingDungeon and not empty(run)
end

-- Return true only if the loot view should switch to a new run.
function Session:NextRun(instance)
    if self.state == "stopped" then return false end
    if self:RunIsEmpty() then
        local run = self.current
        run.clock = addon.NewClock(self.now)
        if self.state == "running" then run.clock:Resume() end
        return false
    end
    local key = instance or manual
    archive(self, key)
    self:Location(key)
    return true
end

function Session:Location(instance)
    if self.state == "stopped" then return end
    self.statsRevision = (self.statsRevision or 0) + 1
    if self.current then self.current.clock:Pause() end
    self.current = nil
    -- A run started outside follows the player into the next instance.
    local open = self.byInstance[manual]
    if open and instance and instance ~= manual then
        archive(self, instance)
        -- Outdoor activity follows the tracker split but cannot earn a dungeon run.
        open.awaitingDungeon = true
        self.byInstance[instance], self.byInstance[manual] = open, nil
    elseif open and not instance then
        instance = manual
    end
    if instance == nil then return end
    local run = self.byInstance[instance]
    if not run then
        run = addon.NewScope(self.now)
        self.byInstance[instance] = run
        self.runs[#self.runs + 1] = run
        run.index = #self.runs
    end
    self.current = run
    if self.state == "running" then run.clock:Resume() end
end

-- Confirmation can arrive a few seconds after login. Transfer only the
-- active time and observations since recovery. Session totals stay intact.
function Session:SplitReturn(key, checkpoint)
    local old = self.current
    self:Location(key)
    local run = self.current
    local elapsed = math.max(0, old.clock:Elapsed() - checkpoint.elapsed)
    old.awaitingDungeon = checkpoint.awaitingDungeon
    if checkpoint.newBosses then
        old.bosses = next(checkpoint.priorBosses) and checkpoint.priorBosses or nil
        run.bosses = checkpoint.newBosses
        run.splits = checkpoint.newSplits
        for id in pairs(old.splits or {}) do
            if not checkpoint.priorBosses[id] then old.splits[id]=nil end
        end
    end
    old.clock = addon.NewClock(self.now, checkpoint.elapsed)
    run.clock = addon.NewClock(self.now, elapsed)
    if self.state == "running" then run.clock:Resume() end
    run.coins, run.kills = old.coins - checkpoint.coins, old.kills - checkpoint.kills
    old.coins, old.kills = checkpoint.coins, checkpoint.kills
    for i = checkpoint.batches + 1, #self.batches do
        local b = self.batches[i]
        if b.run == old then
            addon.ApplyBatch(old, b, -1)
            if old.items[b.item].quantity == 0 then old.items[b.item] = nil end
            b.run = run
            addon.ApplyBatch(run, b, 1)
            run.items[b.item].link = b.link
        end
    end
end

function Session:Pause()
    if self.state ~= "running" then return end
    self.state = "paused"
    self.total.clock:Pause()
    if self.current then self.current.clock:Pause() end
end

function Session:Resume()
    if self.state ~= "paused" then return end
    self.state = "running"
    self.total.clock:Resume()
    if self.current then self.current.clock:Resume() end
end

function Session:Stop()
    self:Pause()
    self.state = "stopped"
end

local function copyRule(rule)
    if not rule then return nil end
    local copy = { personal = rule.personal }
    for i, key in ipairs(rule) do copy[i] = key end
    return copy
end

local function apply(self, batch, sign)
    addon.ApplyBatch(self.total, batch, sign)
    if batch.run then addon.ApplyBatch(batch.run, batch, sign) end
end

-- IDs identify observations, never item types. Remember ignored paused events too.
function Session:Record(id, kind, amount, item, qualityRule, quotes)
    if self.state == "stopped" or self.events[id] then return false end
    assert(id ~= nil, "Missing event ID")
    if self.state == "paused" then
        self.events[id] = true
        return false
    end
    local first = self.current and not addon.HasDungeonActivity(self.current)
    if kind == "coins" or kind == "kills" then
        addon.CheckAmount(amount)
        self.total[kind] = self.total[kind] + amount
        if self.current then self.current[kind] = self.current[kind] + amount end
        self.events[id] = true
    elseif kind == "loot" then
        assert(addon.CheckAmount(amount) > 0 and addon.CheckAmount(item) > 0, "Invalid drop")
        local rule = self.overrides[item] or qualityRule
        local price, source = addon.SelectPrice(rule, quotes)
        local batch = {
            item = item, quantity = amount, run = self.current, at = self.total.clock:Elapsed(),
            observedPrice = price, observedSource = source, price = price, source = source,
            pendingRule = price == nil and copyRule(rule) or nil,
        }
        self.events[id] = batch
        self.batches[#self.batches + 1] = batch
        apply(self, batch, 1)
    else
        return false
    end
    if first and amount > 0 then
        self.current.awaitingDungeon = nil
        self.statsRevision = self.statsRevision + 1
    end
    return true
end

-- Only a previously pending observation can accept a delayed quote.
function Session:Resolve(id, quotes, qualityRule)
    local batch = self.events[id]
    if self.state == "stopped" or type(batch) ~= "table" or batch.price ~= nil then return false end
    local rule = batch.pendingRule
    if rule[1] == "awaitQuality" and qualityRule then rule = qualityRule end
    local price, source = addon.SelectPrice(rule, quotes)
    if price == nil then return false end
    apply(self, batch, -1)
    batch.price, batch.source = price, source
    batch.pendingRule = nil
    if not batch.edited then batch.observedPrice, batch.observedSource = price, source end
    apply(self, batch, 1)
    return true
end

-- A nil override restores the quality rule. Ordinary quote refreshes never call this.
function Session:Reprice(item, override, qualityRule, quotes)
    if self.state == "stopped" then return false end
    local price, source = addon.SelectPrice(override or qualityRule, quotes)
    self.overrides[item] = copyRule(override)
    for _, batch in ipairs(self.batches) do
        if batch.item == item then
            apply(self, batch, -1)
            batch.price, batch.source, batch.edited = price, source, true
            batch.pendingRule = price == nil and copyRule(override or qualityRule) or nil
            apply(self, batch, 1)
        end
    end
    return true
end

-- Corrections replace the same entry. A zero removes it.
function Session:SetExpense(id, amount, runIndex)
    if self.state ~= "running" then return false end
    addon.CheckAmount(amount)
    local run = self.runs[runIndex]
    assert(id ~= nil and (not runIndex or run), "Invalid expense scope")
    local old = self.costs[id]
    if old then
        self.total.costs = self.total.costs - old.amount
        if old.run then old.run.costs = old.run.costs - old.amount end
    end
    self.costs[id] = nil
    if amount > 0 then
        self.costs[id] = { amount = amount, run = run }
        self.total.costs = self.total.costs + amount
        if run then run.costs = run.costs + amount end
    end
    return true
end

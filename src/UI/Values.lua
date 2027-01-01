local _, addon = ...
local ui = addon.Graphite

local currency = { {1,.77,.35}, {.75,.79,.84}, {.88,.6,.44} }
local function inputs(parent, x, y)
    local boxes = {}
    local offsets = { 0, 100, 158 }
    for i, unit in ipairs({ "g", "s", "c" }) do
        local w, left = i == 1 and 78 or 36, x + offsets[i]
        ui.framed(parent, left, y, w, 30, ui.line, ui.bar)
        local focus = ui.rect(parent, left, y+28, w, 2, ui.mint, "ARTWORK")
        focus:Hide()
        local box = CreateFrame("EditBox", nil, parent)
        box:SetAutoFocus(false)
        box:SetScript("OnEditFocusGained", function() focus:Show() end)
        box:SetScript("OnEditFocusLost", function() focus:Hide() end)
        box:SetScript("OnHide", function() box:ClearFocus() end)
        box:SetPoint("TOPLEFT", parent, "TOPLEFT", left + 4, -y)
        box:SetSize(w - 8, 30)
        ui.inputFont(box)
        box:SetScript("OnEscapePressed", function() box:ClearFocus() end)
        box:SetScript("OnEnterPressed", function() box:ClearFocus() end)
        ui.label(parent, left + w + 4, y, 15, 30, 13, "LEFT", unit, currency[i], true)
        boxes[i] = box
    end
    function boxes:Set(value)
        local n = value or 0
        local parts = { math.floor(n / 10000), math.floor(n / 100) % 100, n % 100 }
        for i, box in ipairs(self) do box:SetText(value and tostring(parts[i]) or "") end
    end
    function boxes:Read()
        local value = 0
        for i, box in ipairs(self) do
            local raw = box:GetText()
            if not raw:match("^%d*$") then return end
            local n = tonumber(raw) or 0
            if i > 1 and n >= 100 then return end
            value = value * 100 + n
        end
        if addon.ValidMoney(value) and value > 0 then return value end
    end
    return boxes
end

ui.moneyInputs = inputs

local function breakdown(editor)
    local s, opts = editor.controller.session, editor.controller.options
    if not s then return "Start a session to record expenses.", "" end
    local t = addon.Totals(s.total, opts.expenses, opts.personal)
    local money = addon.PanelMoney
    return "Gross   " .. money(t.gross) .. "     Costs   " .. money(t.costs) .. "     Net   " .. money(t.net),
        "Financial / h   " .. money(t.financialRate) .. "     Personal   " .. money(t.personal, true)
end

local function selectCost(e, id)
    local s = e.controller.session
    e.owner, e.selected = s, id
    e.cost:Set(id and s.costs[id].amount)
    e:RefreshSession()
end

local function changeCost(e, remove)
    local s = e.controller.session
    if not s or s.state ~= "running" or s ~= e.owner then
        e.hint:SetText("Open Session while tracking to change expenses.")
        return
    end
    local amount = remove and 0 or e.cost:Read()
    if not amount then
        e.hint:SetText("Enter a positive amount. Silver and copper must be 0–99.")
        return
    end
    local id = e.selected
    if remove and not id then return end
    local row = id and {id=id,amount=s.costs[id] and s.costs[id].amount}
    if not addon.Expenses.Change(e.controller,s,row,amount) then
        e.hint:SetText("Cannot change that expense. Check the session and amount.")
        return
    end
    selectCost(e, nil)
end

function addon.AttachValues(e)
    local c = e.controller
    ui.label(e.detail, 18, 243, 145, 30, 13, "LEFT", addon.PersonalMark .. " Personal / item")
    e.personal = inputs(e.detail, 162, 243)
    e.apply = ui.button(e.detail, 390, 243, 190, 30, "Set personal value", function()
        local value = e.personal:Read()
        if not value then
            e.hint:SetText("Enter a positive amount. Silver and copper must be 0–99.")
            return
        end
        c:ChangeRule(e.quality, e.item, nil, value)
        e:Refresh()
    end)
    ui.action(e.apply, "primary")
    local f = CreateFrame("Frame", nil, e.frame)
    e.values = f
    f:SetPoint("TOPLEFT", e.frame, "TOPLEFT", 0, -50)
    f:SetSize(640, 342)
    function e:OpenSession()
        self.sessionPage, self.item = true, nil
        ui.fit(self.title, 16, "LootFlow   ·   Setup")
        selectCost(self, nil)
        self:Refresh()
    end
    local function toggle(key)
        if c.pricingLocked then return end
        if key == "askStart" and c.options.autoStart then return end
        c.options[key] = not c.options[key]
        c.pricing[key] = c.options[key]
        if c.options.autoStart or not c.options.askStart then c:DismissPrompt() end
        c.panel:Refresh()
        e:RefreshSession()
    end
    e.include = ui.button(f, 15, 8, 290, 32, "", function() toggle("personal") end)
    e.deduct = ui.button(f, 325, 8, 290, 32, "", function() toggle("expenses") end)
    e.autoStart = ui.button(f, 15, 300, 290, 30, "", function() toggle("autoStart") end)
    e.askStart = ui.button(f, 325, 300, 290, 30, "", function() toggle("askStart") end)
    ui.option(e.include)
    ui.option(e.deduct)
    ui.option(e.autoStart)
    ui.option(e.askStart)
    e.include.caption:SetText("Include personal value")
    e.deduct.caption:SetText("Deduct expenses")
    e.autoStart.caption:SetText("Auto-start on dungeon entry")
    e.askStart.caption:SetText("Ask on instance entry")
    ui.rect(f, 15, 50, 600, 66, ui.bar)
    ui.rect(f, 15, 50, 3, 66, ui.mint, "BORDER")
    e.summary = ui.label(f, 29, 55, 580, 26, 14, "LEFT", "", nil, true)
    e.extra = ui.label(f, 29, 83, 580, 26, 13, "LEFT", "", ui.muted)
    ui.label(f, 18, 128, 144, 25, 12, "LEFT", "MANUAL COSTS", ui.mint, true)
    ui.rect(f, 162, 140, 280, 1, ui.line)
    e.ledger = ui.action(ui.button(f,465,125,150,29,"Expense ledger",function()
        c:Action("expenses")
    end),"primary")
    e.previous = ui.button(f, 15, 159, 84, 30, "Previous", function() e:Browse(-1) end)
    e.entry = ui.label(f, 100, 159, 180, 30, 13, "CENTER")
    e.next = ui.button(f, 280, 159, 75, 30, "Next", function() e:Browse(1) end)
    e.new = ui.button(f, 465, 159, 150, 30, "New expense", function() selectCost(e, nil) end)
    e.cost = inputs(f, 18, 199)
    e.save = ui.button(f, 252, 199, 168, 30, "", function() changeCost(e, false) end)
    e.remove = ui.button(f, 465, 199, 150, 30, "Remove", function() changeCost(e, true) end)
    for _, b in ipairs({e.previous, e.next, e.new}) do ui.action(b) end
    ui.action(e.save, "primary")
    ui.action(e.remove, "destructive")
    ui.label(f, 18, 233, 600, 27, 12, "LEFT", "Adding a cost enables deductions. Turning them off keeps your entries.", ui.muted)
    ui.label(f, 18, 270, 160, 25, 12, "LEFT", "INSTANCE ENTRY", ui.mint, true)
    ui.rect(f, 144, 282, 471, 1, ui.line)
    function e:Browse(delta)
        local s = c.session
        if not s or s ~= self.owner then return end
        local ids = {}
        for id, cost in pairs(s.costs) do
            if not cost.run and not addon.Expenses.Details(id,cost) then ids[#ids + 1] = id end
        end
        if #ids == 0 then return end
        table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
        local index = delta == 1 and 0 or 1
        for i, id in ipairs(ids) do if id == self.selected then index = i end end
        selectCost(self, ids[(index - 1 + delta) % #ids + 1])
    end
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = elapsed % 1
            local first, second = breakdown(e)
            e.summary:SetText(first)
            e.extra:SetText(second)
        end
    end)
    function e:RefreshSession()
        self.autoStart:Select(c.options.autoStart == true)
        self.askStart:SetEnabled(not c.options.autoStart and not c.pricingLocked)
        self.askStart:SetAlpha(c.options.autoStart and .45 or 1)
        self.askStart:Select(c.options.askStart == true)
        self.include:Select(c.options.personal == true)
        self.deduct:Select(c.options.expenses == true)
        local first, second = breakdown(self)
        self.summary:SetText(first)
        self.extra:SetText(second)
        self.entry:SetText(self.selected and "Expense " .. self.selected or "New entry")
        self.save.caption:SetText(self.selected and "Update expense" or "Add expense")
        self.remove:SetShown(self.selected ~= nil)
        self.hint:SetText(c.options.autoStart and "Auto-start takes priority. Your prompt preference is saved."
            or "Entry preferences apply to all characters. Expenses apply to this session only.")
    end
end

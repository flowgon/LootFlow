local _, addon = ...
local ui = addon.Graphite
local rect, label, button, place = ui.rect, ui.label, ui.button, ui.place
local edge, mint, muted = { .24, .25, .28 }, ui.mint, ui.muted
local keys = { "zone", "rate", "total", "run", "session", "entries", "loot", "runGold", "kills", "next" }
-- Preferred widths include both gutters and the separator.
local spec = {
    zone = { "Location", 116, 106 }, rate = { "Gold / H", 155, 114 },
    total = { "Total gold", 116, 95 }, run = { "Run time", 91, 73 },
    session = { "Session time", 105, 76 }, entries = { "Entries", 127, 100 },
    loot = { "Loot", 62, 58 }, runGold = { "Run gold", 125, 92 },
    kills = { "Kills", 108, 86 }, next = { "Next entry", 96, 80 },
}
ui.barSpec = spec
local Bar = {}
Bar.__index = Bar

local function defaults()
    local config = { order = {}, hidden = {}, stacked = true }
    for i, key in ipairs(keys) do
        config.order[i] = key
        if i > 7 then config.hidden[key] = true end
    end
    return config
end

ui.barDefaults = defaults

function addon.ValidBar(cfg)
    if type(cfg) ~= "table" or type(cfg.stacked) ~= "boolean" or type(cfg.order) ~= "table"
        or type(cfg.hidden) ~= "table" or #cfg.order ~= #keys then return false end
    if cfg.width ~= nil and not (type(cfg.width) == "number" and cfg.width >= 240 and cfg.width <= 100000) then
        return false
    end
    local seen, count = {}, 0
    for i = 1, #keys do
        local key = cfg.order[i]
        if not spec[key] or seen[key] then return false end
        seen[key] = true
        if not cfg.hidden[key] then count = count + 1 end
    end
    for key, value in pairs(cfg.hidden) do
        if not seen[key] or value ~= true then return false end
    end
    return count > 0
end

local dismiss = ui.hideTip

local function popup(b, width, height)
    local box = CreateFrame("Frame", nil, b.frame)
    box:Hide()
    box:SetSize(width, height)
    box:SetFrameStrata("DIALOG")
    box:SetClampedToScreen(true)
    box:EnableMouse(true)
    ui.framed(box, 0, 0, width, height, edge, ui.surface)
    button(box, width-61, 5, 54, 28, "Close", function() box:Hide() end)
    return box
end

function Bar:Close()
    self.editor:Hide()
    self.loot.box:Hide()
end

function Bar:Toggle(box, owner)
    local open = not box:IsShown()
    self:Close()
    if not open then return end
    local _, y = self.frame:GetCenter()
    local _, middle = self.panel.parent:GetCenter()
    local below = y * self.frame:GetScale() > middle
    box:ClearAllPoints()
    box:SetPoint(below and "TOP" or "BOTTOM", owner, below and "BOTTOM" or "TOP", 0, below and -6 or 6)
    box:Show()
    self.panel:Refresh()
end

local function lootWindow(b)
    local box = popup(b, 320, 189)
    local view = { box = box, rows = {}, count = 7, offset = 0, loot = {}, options = b.panel.options }
    function view:Send(action, item)
        box:Hide()
        b.panel:Send(action, item)
    end
    view.scopeButton = button(box, 8, 5, 114, 28, "", function()
        view.whole = not view.whole
        b.panel:Refresh()
    end)
    view.coin = label(box, 125, 5, 126, 28, 12, "CENTER", "", muted)
    view.list = place(CreateFrame("Frame", nil, box), box, 0, 39, 318, view.count * ui.rowHeight)
    view.empty = label(view.list, 14, 0, 290, 28, 12, "LEFT", "No loot yet", muted)
    view.thumb = rect(view.list, 313, 0, 3, 10, mint)
    for i = 1, view.count do view.rows[i] = ui.makeRow(view.list, i, view) end
    view.list:EnableMouseWheel(true)
    view.list:SetScript("OnMouseWheel", function(_, delta)
        view.offset = view.offset - delta
        b.panel:Refresh()
    end)
    return view
end

-- Only show short action hints after a deliberate hover, clear of the strip.
local function hint(b, owner, key)
    local function clear()
        if b.dragging == owner then return end
        owner:SetScript("OnUpdate", nil)
        dismiss(owner)
    end
    owner:SetScript("OnEnter", function()
        if b.editing then return end
        local elapsed = 0
        owner:SetScript("OnUpdate", function(_, dt)
            elapsed = elapsed + dt
            if elapsed < .65 then return end
            owner:SetScript("OnUpdate", nil)
            if b.editing then return end
            if key=="entries" or key=="next" then
                ui.lockouts(owner,b.frame,b.panel,true)
            elseif (key=="rate" or key=="total") and b.panel.session then
                ui.earnings(owner,b.frame,b.panel,"Click for session details",true)
            else
                ui.hint(owner,b.frame,key and "Click for session details" or owner.hint,nil,true)
            end
        end)
    end)
    owner:SetScript("OnLeave", clear)
    owner:SetScript("OnMouseDown", clear)
    owner:SetScript("OnHide", clear)
end

function Bar:CancelDrag()
    if self.dragging then
        self.dragging:SetScript("OnUpdate", nil)
        self.dragging:SetAlpha(1)
        self.dragging = nil
    end
    self.marker:Hide()
end

function Bar:EditOrder(enabled)
    self:CancelDrag()
    self.editing = enabled
    self.editor.edit.caption:SetText(enabled and "Done" or "Edit Order")
    for _, cell in pairs(self.cells) do
        cell.editLine:SetShown(enabled)
        dismiss(cell)
    end
    self:Arrange()
end

-- Find an insertion gap in the visible order. Leave hidden slots untouched.
function Bar:DropGap()
    local x, y = GetCursorPosition()
    local f = self.frame
    local cx, cy = f:GetCenter()
    local scale = f:GetEffectiveScale()
    x = x / scale - cx + f:GetWidth()/2
    if math.abs(y / scale - cy) > f:GetHeight()/2 or x < 21 or x > self.endX then
        self.marker:Hide()
        return
    end
    local gap, at = 1, self.endX
    for _, key in ipairs(self.cfg.order) do
        if not self.cfg.hidden[key] then
            local cell = self.cells[key]
            if x < cell.startX + cell:GetWidth()/2 then
                at = cell.startX
                break
            end
            if cell ~= self.dragging then gap = gap + 1 end
        end
    end
    place(self.marker, f, at-1, 3, 3, f:GetHeight()-5)
    self.marker:Show()
    return gap
end

function Bar:Drop(key)
    local gap = self:DropGap()
    self:CancelDrag()
    if not gap then return end
    local order, visible, slots = self.cfg.order, {}, {}
    for i, id in ipairs(order) do
        if not self.cfg.hidden[id] then
            slots[#slots+1] = i
            if id ~= key then visible[#visible+1] = id end
        end
    end
    table.insert(visible, gap, key)
    for i, slot in ipairs(slots) do order[slot] = visible[i] end
    self:Arrange()
end

local function settings(b)
    local box = popup(b, 606, 254)
    rect(box, 0, 0, 606, 2, mint, "ARTWORK")
    ui.icon(box, "mark", 13, 11, 17)
    label(box, 38, 5, 134, 28, 15, "LEFT", "Bar settings", nil, true)
    local function layout(mode)
        b:Close()
        b.panel:SetLayout(mode)
    end
    button(box, 316, 5, 64, 28, "Panel", function() layout("panel") end)
    button(box, 382, 5, 82, 28, "Compact", function() layout("compact") end)
    button(box, 466, 5, 66, 28, "Setup", function() b:Close() b.panel:Send("settings") end)
    rect(box, 12, 38, 582, 1, edge, "ARTWORK")
    label(box, 16, 46, 80, 28, 13, "LEFT", "Labels")
    local function style(stacked)
        b.cfg.stacked = stacked
        b:Arrange()
    end
    box.inline = button(box, 95, 46, 84, 28, "Inline", function() style(false) end)
    box.stacked = button(box, 182, 46, 94, 28, "Two-level", function() style(true) end)
    box.edit = button(box, 175, 5, 116, 28, "Edit Order", function() b:EditOrder(not b.editing) end)
    ui.tab(box.inline)
    ui.tab(box.stacked)
    ui.action(box.edit, "primary")
    box:SetScript("OnHide", function() if b.editing then b:EditOrder(false) end end)
    box.count = label(box, 300, 46, 287, 28, 12, "RIGHT", "", muted)
    box.rows = {}
    for i = 1, #keys do
        local x, y = 12 + (i-1)%3 * 195, 84 + math.floor((i-1)/3)*40
        local function shift(delta)
            local j = i + delta
            if not b.cfg.order[j] then return end
            b.cfg.order[i], b.cfg.order[j] = b.cfg.order[j], b.cfg.order[i]
            b:Arrange()
        end
        rect(box, x, y, 190, 33, ui.bar, "ARTWORK")
        local toggle = button(box, x, y, 132, 33, "", function()
            local key = b.cfg.order[i]
            if b.cfg.hidden[key] then b.cfg.hidden[key] = nil
            elseif b.active > 1 then b.cfg.hidden[key] = true end
            b:Arrange()
        end)
        ui.option(toggle)
        box.rows[i] = toggle
        local left = button(box, x+132, y, 29, 33, "<", function() shift(-1) end)
        local right = button(box, x+161, y, 29, 33, ">", function() shift(1) end)
        toggle.earlier, toggle.later = left, right
        left:SetShown(i > 1)
        right:SetShown(i < #keys)
    end
    return box
end

local function segment(b, key)
    local cell = button(b.frame, 0, 0, 1, 1, "", function(owner)
        if b.editing then return end
        dismiss(owner)
        if key == "zone" and b.panel.options.canSwitch then
            b:Close()
            b.panel:Send("profile")
        elseif key == "loot" then
            b:Toggle(b.loot.box, owner)
        elseif key == "rate" or key == "total" or key == "runGold" then
            b:Close()
            b.panel:Send("breakdown")
        else
            b:Toggle(b.editor, b.frame)
        end
    end)
    cell.divider = rect(cell, 0, 0, 1, 1, edge)
    cell.title = label(cell, 0, 0, 1, 1, 11, "CENTER", "", key == "rate" and mint or muted)
    cell.value = label(cell, 0, 0, 1, 1, 13, "CENTER", "", nil, true)
    cell.editLine = rect(cell, 0, 0, 1, 2, mint, "OVERLAY")
    cell.editLine:Hide()
    if key=="zone" then
        cell:SetScript("OnEnter",function() if not b.editing then ui.farmHint(cell,b.panel) end end)
        cell:SetScript("OnLeave",ui.hideTip)
        cell:SetScript("OnHide",ui.hideTip)
    elseif key=="rate" or key=="total" or key=="runGold" or key=="entries" or key=="next" then
        hint(b, cell, key)
    end
    cell:RegisterForDrag("LeftButton")
    cell:SetScript("OnDragStart", function()
        if not b.editing then return end
        b.dragging = cell
        cell:SetAlpha(.5)
        cell:SetScript("OnUpdate", function() b:DropGap() end)
    end)
    cell:SetScript("OnDragStop", function()
        if b.dragging == cell then b:Drop(key) end
    end)
    return cell
end

function Bar:Arrange(width)
    local cfg, f, box = self.cfg, self.frame, self.editor
    local stacked = cfg.stacked
    local index, height = stacked and 3 or 2, stacked and 52 or 36
    local desired, count = 0, 0
    for i, key in ipairs(cfg.order) do
        local visible = not cfg.hidden[key]
        if visible then desired, count = desired + spec[key][index], count + 1 end
        self.cells[key]:SetShown(visible)
        box.rows[i].caption:SetText(spec[key][1])
        box.rows[i]:Select(visible)
    end
    self.active = count
    box.count:SetText(self.editing and "Drag blocks on the Bar, then click Done" or count .. " active   ·   < > to reorder")
    box.inline:Select(not stacked)
    box.stacked:Select(stacked)
    local start = 21 + self.dashboardButton:GetWidth()
    local fixed = start + 23 + 30 * #self.controls
    local maxWidth = math.floor(self.panel.parent:GetWidth() / f:GetScale())
    local minWidth = math.max(240, fixed + math.ceil(desired * .82))
    self.minWidth = math.min(minWidth, maxWidth)
    local w = math.min(maxWidth, math.max(minWidth, width or cfg.width or desired + fixed))
    if width then cfg.width = w end
    f:SetSize(w, height)
    self.outline(w, height)
    place(self.body, f, 0, 0, w, height)
    place(self.accent,f,0,0,w,2)
    local x, used = start, 0
    for _, key in ipairs(cfg.order) do
        if not cfg.hidden[key] then
            local cell = self.cells[key]
            used = used + spec[key][index]
            local right = start + math.floor((w-fixed)*used/desired+.5)
            local span = right-x
            cell.startX = x
            place(cell.editLine, cell, 4, height-6, span-8, 2)
            place(cell, f, x, 2, span, height-3)
            place(cell.hoverFill, cell, 0, 0, span, height-3)
            place(cell.divider, cell, span-1, 7, 1, height-17)
            local top = stacked and 19 or 0
            place(cell.title, cell, 3, 1, math.max(1,span-6), 18)
            place(cell.value, cell, 4, top, math.max(1,span-8), height-3-top)
            cell.value.lastText, cell.title.lastText = nil, nil
            cell.title:SetShown(stacked)
            x = right
        end
    end
    self.endX = x
    local y = (height-32)/2
    for i, control in ipairs(self.controls) do place(control, f, x+(i-1)*30, y, 30, 32) end
    place(self.move, f, 1, y, 20, 32)
    place(self.dashboardButton, f, 21, y, 30, 32)
    place(self.resize, f, w-22, y, 21, 32)
    if self.panel.frame == f then self.panel:Refresh() end
end

function Bar:Refresh(d)
    self.data = d
    local running = d.state == "running"
    ui.tile(self.play.symbolIcon, running and "pause" or "play")
    self.play.hint = d.actionLabel
    local captions = { zone="Location", rate="GOLD / H", total=self.panel.options.expenses and "Net" or "Total",
        run=d.run:gsub("RUN","Run"), session=running and "Session" or d.state:gsub("^%l",string.upper),
        entries="Hour  ·  24h", runGold="Run gold", kills="Kills", next="Next", loot="Loot" }
    if self.panel.options.canSwitch then captions.zone="Farm  >" end
    local hour = d.hourly:gsub(" / ","/")
    local stacked = self.cfg.stacked
    self.values = { zone=d.zone, rate=d.rate, total=d.total, run=d.runTime, session=d.time,
        entries=stacked and hour.."   "..d.entries24h or "H "..hour.."   24h "..d.entries24h,
        runGold=d.runGold, kills=d.runKills.." / "..d.kills:gsub(" kills",""), next=d.nextEntry,
        loot=stacked and "Open" or "Loot" }
    for key, cell in pairs(self.cells) do
        if cell:IsShown() then
            local value = self.values[key]
            if stacked then
                ui.fit(cell.title, 11, captions[key])
            elseif key=="zone" and self.panel.options.canSwitch then
                value = "|cff94ded0> |r"..value
            elseif key ~= "zone" and key ~= "entries" and key ~= "loot" then
                local color = key == "rate" and "|cff94ded0" or "|cffb8bdc7"
                value = color .. captions[key] .. "|r  " .. value
            end
            ui.fit(cell.value, key == "rate" and 16 or 13, value)
        end
    end
    local view = self.loot
    if view.box:IsShown() then
        local scope = addon.PanelLoot(view, self.panel.session)
        view.scopeButton.caption:SetText(scope .. " loot  >")
        view.coin:SetText(view.scope and "Coin  "..addon.PanelMoney(view.scope.coins) or "")
        addon.DrawLoot(view)
    end
end

function addon.NewBar(p)
    local f, finish = ui.trackerFrame(p.parent, p, "bar")
    local cfg = p.layout.segments or defaults()
    p.layout.segments = cfg
    local b = setmetatable({ frame=f, panel=p, cfg=cfg, cells={} }, Bar)
    b.outline = ui.outline(f, edge)
    b.body = ui.band(f, 0, 4, 4, ui.surface)
    b.accent = rect(f, 0, 0, 1, 2, mint, "OVERLAY")
    for _, key in ipairs(keys) do b.cells[key] = segment(b, key) end
    b.loot, b.editor = lootWindow(b), settings(b)
    b.settings = ui.iconButton(f, 0, "settings", "Bar settings", function() b:Toggle(b.editor, f) end)
    b.dashboardButton = ui.dashboardButton(p, f, 21, 0, 18)
    hint(b, b.dashboardButton)
    b.play = ui.iconButton(f, 0, "play", "Start", function() ui.play(p) end)
    b.play.symbolIcon:SetVertexColor(unpack(mint))
    b.stop = ui.iconButton(f, 0, "stop", "Stop session", function(owner) p:StopOrClear(owner) end)
    b.reset = ui.iconButton(f, 0, "reset", "Reset instances", function() p:Send("reset") end)
    b.nextRun = ui.nextRunButton(p, f, 0, 0)
    b.layoutButton = ui.layoutButton(p, f, 0)
    b.controls = { b.layoutButton, b.settings, b.play, b.nextRun, b.stop, b.reset }
    for _, control in ipairs(b.controls) do hint(b, control) end
    b.marker = rect(f, 0, 0, 3, 1, mint, "OVERLAY")
    b.marker:Hide()
    b.move = button(f, 0, 0, 20, 32, "", function() end)
    b.resize = button(f, 0, 0, 21, 32, "", function() end)
    for _, x in ipairs({ 7, 12 }) do
        for y = 10, 20, 5 do rect(b.move, x, y, 2, 2, muted) end
        rect(b.resize, x, 10, 2, 12, muted)
    end
    b.move:RegisterForDrag("LeftButton")
    b.move:SetScript("OnDragStart", function() b:Close() f:StartMoving() end)
    b.move:SetScript("OnDragStop", finish)
    b.resize:RegisterForDrag("LeftButton")
    b.resize:SetScript("OnDragStart", function(handle)
        b:Close()
        local start, initial = GetCursorPosition(), f:GetWidth()
        local x, y = f:GetCenter()
        local cx, cy = p.parent:GetCenter()
        handle:SetScript("OnUpdate", function()
            local delta = (GetCursorPosition()-start) / f:GetEffectiveScale()
            b:Arrange(math.floor(initial+delta+.5))
            f:ClearAllPoints()
            f:SetPoint("CENTER", p.parent, "CENTER", x-cx/f:GetScale()+(f:GetWidth()-initial)/2, y-cy/f:GetScale())
        end)
    end)
    local function endResize(handle)
        handle:SetScript("OnUpdate", nil)
        finish()
    end
    b.resize:SetScript("OnDragStop", endResize)
    b.resize:SetScript("OnHide", function(handle) handle:SetScript("OnUpdate", nil) end)
    f:HookScript("OnHide", function() b:Close() end)
    b:Arrange()
    return b
end

local _, addon = ...
local ui = addon.Graphite
local names = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }
local mint = ui.mint
local Editor = {}
Editor.__index = Editor

local function selected(rule, source)
    for _, key in ipairs(rule) do
        if key == source then return true end
    end
end

local function money(v)
    if not v then return "No quote" end
    return addon.PanelMoney(v)
end

function Editor:Open(id)
    local c, f = self.controller, self.frame
    f:SetFrameStrata("DIALOG")
    self.item, self.sessionPage = id, false
    local rule = id and c.pricing.items[id]
    self.personal:Set(rule and rule.personal)
    local info = id and c:Metadata(id) or {}
    self.quality = info.quality
    ui.fit(self.title, 16, "LootFlow")
    f:ClearAllPoints()
    local panel = c.panel.frame
    if id and panel:GetCenter() then
        local right = panel:GetCenter() * panel:GetScale() < UIParent:GetWidth() / 2
        f:SetPoint(right and "TOPLEFT" or "TOPRIGHT", panel,
            right and "TOPRIGHT" or "TOPLEFT", right and 8 or -8, 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    self:Refresh()
    f:Show()
end

function Editor:Refresh()
    local c, id = self.controller, self.item
    local db = c.pricing
    self.pricingButton:Select(not self.sessionPage)
    self.sessionButton:Select(self.sessionPage)
    self.values:SetShown(self.sessionPage)
    self.status:SetShown(not self.sessionPage)
    self.help:SetShown(not self.sessionPage)
    if self.sessionPage then
        self.matrix:Hide()
        self.detail:Hide()
        self:RefreshSession()
        return
    end
    self.status:SetText(addon.MarketStatus())
    self.help:SetText(id and "Unit prices   /   The winning source is highlighted."
        or "Set quality defaults here. For category rules, open Dashboard > Settings > Pricing.")
    self.matrix:SetShown(not id)
    self.detail:SetShown(id ~= nil)
    self.hint:SetText(c.pricingLocked and "Unrecognised settings. Editing disabled."
        or "Keep at least one source. Changes reprice the active session immediately.")
    if not id then
        for quality, cells in pairs(self.cells) do
            local rule = addon.QualityRule(db, quality)
            for key, cell in pairs(cells) do
                local enabled = selected(rule, key)
                cell:Select(not not enabled)
            end
        end
        return
    end
    local info = c.options.items[id] or {}
    ui.fit(self.title, 16, info.name or "Item " .. id)
    self.quality = info.quality
    local inherited, category = addon.InheritedRule(c,id,info)
    local rule = db.items[id] or inherited
    local prices, status = addon.PriceQuotes(id, info.vendor, addon.PriceSources, info.classID, info.equipLoc)
    local price, chosen = addon.SelectPrice(rule, prices)
    if rule[1] == "awaitQuality" then price, chosen = nil, nil end
    for key, row in pairs(self.offers) do
        local enabled = selected(rule, key)
        row:Select(not not enabled)
        row.winning:SetShown(key == chosen)
        row.amount:SetTextColor(unpack(key == chosen and mint or { .96, .97, .98 }))
        row.amount:SetText(money(prices[key]))
        row.note:SetText(status[key] or "")
    end
    local origin = category and (category.." rule") or "quality defaults"
    ui.fit(self.inherit.caption,13,(db.items[id] and "Use " or "Using ")..origin)
    local group = addon.PriceCategory(id,info,c.membership)
    if group then self.help:SetText(group.."   /   Unit prices   /   The winning source is highlighted.") end
    self.inherit:SetEnabled(db.items[id] ~= nil)
    self.inherit:SetAlpha(db.items[id] and 1 or .6)
    local label = chosen and addon.PriceLabels[chosen] or "Pending"
    if chosen == "vendor" and not selected(rule, "vendor") then label = "Vendor fallback" end
    self.winner:SetText("Current quote     " .. label .. (price and "    " .. money(price) or ""))
    local last
    if c.session then
        for i = #c.session.batches, 1, -1 do
            if c.session.batches[i].item == id then last = c.session.batches[i] break end
        end
    end
    self.recorded:SetText("Last batch     " .. (last and addon.PriceLabels[last.source] or "Pending")
        .. (last and last.price and "    " .. money(last.price) or ""))
end

local function choice(editor, parent, x, y, quality, key)
    local cell = ui.button(parent, x, y, 92, 29, "", function()
        editor.controller:ChangeRule(quality or editor.quality, editor.item, key)
        editor:Refresh()
    end)
    return ui.option(cell, true)
end

function addon.NewPriceEditor(controller)
    local f = CreateFrame("Frame", nil, UIParent)
    -- Never expose a partially constructed editor or its keyboard inputs.
    f:Hide()
    f:SetScale(.82)
    local e = setmetatable({ frame = f, controller = controller, cells = {}, offers = {} }, Editor)
    f:SetSize(640, 432)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() f:StartMoving() end)
    f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    ui.framed(f, 0, 0, 640, 432, ui.line, ui.surface)
    ui.rect(f, 1, 1, 638, 44, ui.bar, "ARTWORK")
    ui.rect(f, 0, 0, 640, 2, mint, "OVERLAY")
    ui.icon(f, "mark", 15, 13, 20, mint)
    e.title = ui.label(f, 44, 7, 224, 30, 16, "LEFT", "LootFlow", nil, true)
    e.unlock = ui.button(f, 274, 7, 86, 30, "Unlock", function()
        f:Hide()
        if addon.Unlock then addon.Unlock(controller.panel) end
    end)
    ui.action(e.unlock)
    e.pricingButton = ui.button(f, 364, 7, 84, 30, "Pricing", function() e:Open(nil) end)
    e.sessionButton = ui.button(f, 450, 7, 98, 30, "Session", function() e:OpenSession() end)
    ui.tab(e.pricingButton)
    ui.tab(e.sessionButton)
    ui.action(ui.button(f, 558, 7, 64, 30, "Close", function() f:Hide() end))
    ui.rect(f, 1, 390, 638, 41, ui.bar, "ARTWORK")
    ui.rect(f, 1, 390, 638, 1, ui.line, "OVERLAY")
    e.status = ui.label(f, 18, 50, 494, 22, 12, "LEFT", "", mint)
    e.help = ui.label(f, 18, 73, 606, 21, 12, "LEFT", "", ui.muted)
    e.hint = ui.label(f, 18, 398, 602, 24, 12, "LEFT", "", ui.muted)
    local function section()
        local box = CreateFrame("Frame", nil, f)
        box:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -100)
        box:SetSize(640, 295)
        return box
    end
    e.matrix, e.detail = section(), section()
    ui.rect(e.matrix, 14, 0, 612, 25, ui.bar)
    ui.label(e.matrix, 24, 0, 86, 24, 11, "LEFT", "QUALITY", ui.muted, true)
    for quality = 0, 5 do
        local y = 31 + quality * 42
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        local tint = color and { color.r, color.g, color.b } or ui.muted
        ui.rect(e.matrix, 15, y+7, 3, 15, tint)
        ui.label(e.matrix, 25, y, 86, 29, 13, "LEFT", names[quality], tint, true)
        if quality < 5 then ui.rect(e.matrix, 14, y+35, 612, 1, ui.bar) end
        e.cells[quality] = {}
        for i, key in ipairs(addon.PriceSources) do
            local x = 113 + (i - 1) * 102
            if quality == 0 then ui.label(e.matrix, x - 5, 0, 102, 24, 11, "CENTER", addon.PriceLabels[key]) end
            e.cells[quality][key] = choice(e, e.matrix, x, y, quality, key)
        end
    end
    for i, key in ipairs(addon.PriceSources) do
        local y = (i - 1) * 33
        ui.label(e.detail, 18, y, 124, 29, 13, "LEFT", addon.PriceLabels[key])
        local row = choice(e, e.detail, 145, y, nil, key)
        row.winning = ui.rect(e.detail, 10, y+2, 3, 25, mint, "ARTWORK")
        row.amount = ui.label(e.detail, 250, y, 152, 29, 14, "RIGHT", "", nil, true)
        row.note = ui.label(e.detail, 418, y, 198, 29, 12, "RIGHT", "", ui.muted)
        e.offers[key] = row
    end
    ui.rect(e.detail, 12, 165, 616, 61, ui.bar)
    ui.rect(e.detail, 12, 165, 3, 61, mint, "BORDER")
    e.winner = ui.label(e.detail, 24, 167, 398, 28, 13, "LEFT", "", mint)
    e.recorded = ui.label(e.detail, 24, 196, 398, 25, 13)
    e.inherit = ui.button(e.detail, 426, 179, 192, 32, "", function()
        if controller.pricing.items[e.item] then
            controller:ChangeRule(e.quality, e.item, nil)
            e:Open(e.item)
        end
    end)
    ui.action(e.inherit)
    addon.AttachValues(e)
    return e
end

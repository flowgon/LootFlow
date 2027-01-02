local _, addon = ...
local ui = addon.Graphite
local names = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }
local mint = ui.mint
local boxBorder = { .38, .41, .45 }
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

-- Compare available space in UIParent units. An attached window follows the
-- tracker directly and reconsiders its side when the drag finishes.
function ui.attach(f,panel)
    local sw,sh = UIParent:GetWidth(),UIParent:GetHeight()
    local scale = math.min(.82,(sw-12)/f:GetWidth(),(sh-12)/f:GetHeight())
    ui.setScale(f,scale)
    f:ClearAllPoints()
    local x,y = panel:GetCenter()
    if not panel:IsVisible() or not x or not y then
        f:SetPoint("CENTER",UIParent,"CENTER",0,0)
        return
    end
    local s = panel:GetScale()
    local left,right = (x-panel:GetWidth()/2)*s,sw-(x+panel:GetWidth()/2)*s
    local below,above = (y-panel:GetHeight()/2)*s,sh-(y+panel:GetHeight()/2)*s
    local gap = 10/scale
    if math.max(left,right)<f:GetWidth()*scale+16 and math.max(above,below)>=f:GetHeight()*scale+16 then
        if below>=above then f:SetPoint("TOP",panel,"BOTTOM",0,-gap)
        else f:SetPoint("BOTTOM",panel,"TOP",0,gap) end
    elseif right>left then
        f:SetPoint("TOPLEFT",panel,"TOPRIGHT",gap,0)
    else
        f:SetPoint("TOPRIGHT",panel,"TOPLEFT",-gap,0)
    end
    return true
end

function Editor:Place()
    local f,panel = self.frame,self.controller.panel.frame
    self.attached = nil
    if not ui.attach(f,panel) then return end
    self.attached = panel
    if not self.watched[panel] then
        self.watched[panel] = true
        panel:HookScript("OnDragStop",function()
            if self.attached==panel and f:IsShown() then self:Place() end
        end)
    end
end

function Editor:CenterOnDashboard(host)
    self.attached = nil
    self.frame:ClearAllPoints()
    self.frame:SetPoint("CENTER",host,"CENTER",0,0)
    self.frame:SetFrameStrata("FULLSCREEN_DIALOG")
end

function Editor:Open(id,keepPosition)
    local c, f = self.controller, self.frame
    if not keepPosition then
        f:SetFrameStrata("DIALOG")
        self:Place()
    end
    self.item, self.sessionPage = id, false
    local rule = id and c.pricing.items[id]
    self.personal:Set(rule and rule.personal)
    local info = id and c:Metadata(id) or {}
    self.quality = info.quality
    ui.fit(self.title, 16, "LootFlow   ·   Setup")
    self:Refresh()
    f:Show()
end

function Editor:Refresh()
    local c, id = self.controller, self.item
    local db = c.pricing
    self.pricingButton:Select(not self.sessionPage)
    self.sessionButton:Select(self.sessionPage)
    self.values:SetShown(self.sessionPage)
    self.heading:SetShown(not self.sessionPage)
    self.status:SetShown(not self.sessionPage)
    self.help:SetShown(not self.sessionPage)
    if self.sessionPage then
        self.matrix:Hide()
        self.detail:Hide()
        self:RefreshSession()
        return
    end
    self.heading:SetText(id and "ITEM PRICING" or "QUALITY DEFAULTS")
    self.status:SetText(addon.MarketStatus())
    self.help:SetText(id and "Unit prices   /   The winning source is highlighted."
        or "Highest selected price wins. Manage categories in Dashboard > Settings > Pricing.")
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
                cell:SetEnabled(not c.pricingLocked)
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
    local cell = ui.button(parent, x, y, quality and 100 or 92, quality and 42 or 29, "", function()
        editor.controller:ChangeRule(quality or editor.quality, editor.item, key)
        editor:Refresh()
    end)
    if not quality then return ui.option(cell, true) end
    -- Entire cells are clickable. Only the checkboxes carry a selected fill.
    cell.boxEdge,cell.boxFill = ui.framed(cell,41,12,18,18,boxBorder,ui.surface,"ARTWORK","ARTWORK")
    cell.check = ui.icon(cell,"check",41,12,18,ui.surface)
    function cell:Select(active)
        self.boxEdge:SetColorTexture(unpack(active and mint or boxBorder))
        self.boxFill:SetColorTexture(unpack(active and mint or ui.surface))
        self.check:SetShown(active)
    end
    return cell
end

function addon.NewPriceEditor(controller)
    local f = CreateFrame("Frame", nil, UIParent)
    -- Never expose a partially constructed editor or its keyboard inputs.
    f:Hide()
    f:SetScale(.82)
    local e = setmetatable({ frame = f, controller = controller, cells = {}, offers = {}, watched = {} }, Editor)
    f:SetSize(640, 432)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() e.attached=nil f:StartMoving() end)
    f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    f:SetScript("OnHide",function() e.attached=nil f:StopMovingOrSizing() end)
    ui.framed(f, 0, 0, 640, 432, ui.line, ui.surface)
    ui.rect(f, 1, 1, 638, 44, ui.bar, "ARTWORK")
    ui.rect(f, 0, 0, 640, 2, mint, "OVERLAY")
    ui.icon(f, "mark", 15, 13, 20)
    e.title = ui.label(f, 44, 7, 224, 30, 16, "LEFT", "LootFlow", nil, true)
    e.unlock = ui.button(f, 274, 7, 86, 30, "Unlock", function()
        f:Hide()
        if addon.Unlock then addon.Unlock(controller.panel) end
    end)
    ui.action(e.unlock)
    e.pricingButton = ui.button(f, 364, 7, 84, 30, "Pricing", function() e:Open(nil,true) end)
    e.sessionButton = ui.button(f, 450, 7, 98, 30, "Session", function() e:OpenSession() end)
    ui.tab(e.pricingButton)
    ui.tab(e.sessionButton)
    ui.action(ui.button(f, 558, 7, 64, 30, "Close", function() f:Hide() end))
    ui.rect(f, 1, 390, 638, 41, ui.bar, "ARTWORK")
    ui.rect(f, 1, 390, 638, 1, ui.line, "OVERLAY")
    e.heading = ui.label(f, 16, 50, 182, 22, 12, "LEFT", "", mint, true)
    e.status = ui.label(f, 200, 50, 424, 22, 12, "RIGHT", "", ui.muted)
    e.help = ui.label(f, 18, 73, 606, 21, 12, "LEFT", "", ui.muted)
    e.hint = ui.label(f, 18, 398, 602, 24, 12, "LEFT", "", ui.muted)
    local function section()
        local box = CreateFrame("Frame", nil, f)
        box:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -100)
        box:SetSize(640, 295)
        return box
    end
    e.matrix, e.detail = section(), section()
    ui.rect(e.matrix, 14, 0, 612, 29, ui.bar)
    ui.label(e.matrix, 25, 0, 92, 29, 12, "LEFT", "Quality", ui.muted, true)
    for i,key in ipairs(addon.PriceSources) do
        local title = ui.label(e.matrix,126+(i-1)*100,0,100,29,12,"CENTER","",ui.muted,true)
        ui.fit(title,12,addon.PriceLabels[key])
    end
    for quality = 0, 5 do
        local y = 29 + quality * 42
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        local tint = color and { color.r, color.g, color.b } or ui.muted
        if quality%2==1 then ui.rect(e.matrix,14,y,612,42,{.12,.13,.145}) end
        ui.rect(e.matrix,14,y+11,3,20,tint,"ARTWORK")
        ui.label(e.matrix,25,y,99,42,14,"LEFT",names[quality],tint,true)
        ui.rect(e.matrix,14,y+41,612,1,ui.bar,"BORDER")
        e.cells[quality] = {}
        for i, key in ipairs(addon.PriceSources) do
            local x = 126 + (i - 1) * 100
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

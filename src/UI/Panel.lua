local _, addon = ...
local width, rowHeight, maxRows = 320, 20, 12
local white, muted = { .965, .965, .98 }, { .72, .74, .78 }
local edge, surface, bar = { .21, .22, .245 }, { .098, .102, .114 }, { .141, .145, .161 }
local mint = { 148/255, 222/255, 208/255 }
local media = "Interface\\AddOns\\LootFlow\\Media\\"
local regular, strong = media .. "BarlowSemiCondensed-Medium.ttf", media .. "BarlowSemiCondensed-SemiBold.ttf"
local tiles = { mark=0, settings=1, hide=2, dot=3, down=4, right=5, swap=6, pause=7, play=8,
    stop=9, reset=10, check=12, close=13, unlock=14, tracker=15 }
local Panel = {}
Panel.__index = Panel

-- Keep logical layout coordinates intact. Round decoration in physical pixels
-- so opposite edges stay one pixel apart even at fractional tracker scales.
local strokes = {}
local function pixelsPerUnit(parent)
    local height = UIParent:GetHeight()
    if GetPhysicalScreenSize and height > 0 then
        local _, physical = GetPhysicalScreenSize()
        if physical and physical > 0 then
            return physical / height * parent:GetEffectiveScale() / UIParent:GetEffectiveScale()
        end
    end
    return parent:GetEffectiveScale()
end

local function anchor(widget, parent, x, y, w, h)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    widget:SetSize(w, h)
end

local function paint(box, r, scale)
    local function round(n) return math.floor(n * scale + .5) end
    local min = r.inner and 3 or 1
    local x,y = round(r.x),round(r.y)
    local w = r.w == 1 and 1 or math.max(min,round(r.w))
    local h = r.h == 1 and 1 or math.max(min,round(r.h))
    -- Adjacent translucent fills must share an edge even at fractional scales.
    if r.band then h = round(r.y + r.h) - y end
    if r.right then x = x - 1 end
    if r.bottom then y = y - 1 end
    anchor(box,r.parent,x/scale,y/scale,w/scale,h/scale)
    if r.inner then
        anchor(r.inner,r.parent,(x+1)/scale,(y+1)/scale,(w-2)/scale,(h-2)/scale)
    end
    r.scale = scale
end

local function refreshPixels()
    for box,r in pairs(strokes) do
        local scale = pixelsPerUnit(r.parent)
        if scale ~= r.scale then paint(box,r,scale) end
    end
end

local function setScale(frame, scale)
    if frame:GetScale() == scale then return end
    frame:SetScale(scale)
    refreshPixels()
end

local function place(widget, parent, x, y, w, h)
    if parent.layoutParts then
        parent.layoutParts[widget] = { x, y, w, h }
    end
    local r = strokes[widget]
    if r then
        r.parent,r.x,r.y,r.w,r.h = parent,x,y,w,h
        paint(widget,r,pixelsPerUnit(parent))
    else
        anchor(widget,parent,x,y,w,h)
    end
    return widget
end

local function rect(parent, x, y, w, h, color, layer)
    local box = parent:CreateTexture(nil, layer or "BACKGROUND")
    box:SetColorTexture(unpack(color))
    if w <= 3 or h <= 3 then strokes[box] = {} end
    return place(box, parent, x, y, w, h)
end

local function framed(parent,x,y,w,h,border,fill,outerLayer,innerLayer)
    local box = parent:CreateTexture(nil,outerLayer or "BACKGROUND",nil,-1)
    local inner = parent:CreateTexture(nil,innerLayer or "BORDER")
    box:SetColorTexture(unpack(border))
    inner:SetColorTexture(unpack(fill))
    strokes[box] = {inner=inner}
    return place(box,parent,x,y,w,h),inner
end

-- Record original positions once so repeated width previews never accumulate rounding.
local function responsive(frame, base, stretch, stretchHitArea)
    local parts = frame.layoutParts
    frame.layoutParts = nil
    frame.reflow = function(delta)
        for widget, pos in pairs(parts) do
            local x, y, w, h = unpack(pos)
            -- Explicit stretch targets include the Compact title and its hit area.
            if widget == stretch or widget == stretchHitArea or w >= base - 4 then
                w = w + delta
            elseif base == 266 then
                if x >= 138 then x = x + delta
                elseif x == 100 then w = w + delta
                elseif x == 102 then x = x + delta / 2
                elseif w >= 100 then w = w + delta end
            elseif base == 318 and x == 129 then x = x + delta / 2
            elseif x >= 185 then
                x = x + delta
            elseif x >= 78 then
                x = x + delta / 2
            elseif w >= 140 then
                w = w + delta
            end
            place(widget, frame, x, y, w, h)
            widget.lastText = nil
        end
    end
end

-- Fill the full width under the one-pixel overlay, with no logical-unit inset.
local function band(f, y, w, h, color)
    local box = f:CreateTexture(nil, "BORDER")
    box:SetColorTexture(unpack(color))
    strokes[box] = {band=true}
    return place(box, f, 0, y, w, h)
end

local function outline(f, color)
    local function side() return rect(f,0,0,1,1,color,"OVERLAY") end
    local left, right, bottom = side(), side(), side()
    strokes[right].right, strokes[bottom].bottom = true, true
    return function(w, h)
        place(left, f, 0, 0, 1, h)
        place(right, f, w, 0, 1, h)
        place(bottom, f, 0, h, w, 1)
    end
end

local dashboardTiles = {pin=0,bag=1,search=2}
local function tile(texture, name)
    if texture.symbol == name then return end
    local dashboard = dashboardTiles[name]
    if dashboard then
        texture:SetTexture(media .. "Dashboard.tga")
        texture:SetTexCoord(dashboard/4,(dashboard+1)/4,0,1)
        texture.symbol = name
        return
    end
    if dashboardTiles[texture.symbol] then texture:SetTexture(media .. "Graphite.tga") end
    local index = tiles[name]
    local u, v = index % 4 / 4, math.floor(index / 4) / 4
    texture:SetTexCoord(u, u + .25, v, v + .25)
    texture.symbol = name
end

local function icon(parent, name, x, y, size, color)
    -- The header and summary fills also use ARTWORK. Keep symbols above them.
    local t = parent:CreateTexture(nil, "OVERLAY")
    t:SetTexture(media .. "Graphite.tga")
    -- The Brilliant tile already carries the mint and gold from the artwork.
    if name ~= "mark" then t:SetVertexColor(unpack(color or muted)) end
    tile(t, name)
    return place(t, parent, x, y, size, size)
end

-- Only store a selection key. Shared fonts belong to the addon providing them.
local fonts, activeFace = {}, nil
local function sharedFonts()
    if not LibStub then return end
    local lib = LibStub:GetLibrary("LibSharedMedia-3.0",true)
    if lib then return lib:HashTable("font") end
end

local function fontChoices()
    local list = {{name="Barlow Semi Condensed (default)"}}
    local function add(key,name,path)
        if type(path)=="string" and path~="" then
            list[#list+1] = {key=key,name=name,path=path}
        end
    end
    add("game","WoW default",STANDARD_TEXT_FONT)
    add("damage","WoW damage",DAMAGE_TEXT_FONT)
    add("names","WoW unit names",UNIT_NAME_FONT)
    local ok,shared = pcall(sharedFonts)
    if ok and type(shared)=="table" then
        local names = {}
        for name in pairs(shared) do
            if type(name)=="string" and name~="" then names[#names+1] = name end
        end
        table.sort(names,function(a,b) return a:lower()<b:lower() end)
        for _,name in ipairs(names) do add("shared:"..name,name,shared[name]) end
    end
    return list
end

local function applyFace(font,size)
    local flags = font.faceFlags or ""
    if activeFace and not font.fixedFace then
        local ok,success = pcall(font.SetFont,font,activeFace,size,flags)
        if ok and success then return end
    end
    if not font:SetFont(font.face,size,flags) then font:SetFont(STANDARD_TEXT_FONT,size,flags) end
end

local function typography(font, size)
    -- One step for body text and labels, preserving the headline and clock.
    if size <= 16 then size = size + 1 end
    applyFace(font,size)
end

local function label(parent, x, y, w, h, size, align, text, color, bold)
    local font = parent:CreateFontString(nil, "OVERLAY")
    font.face = bold and strong or regular
    fonts[font] = size
    typography(font, size)
    font:SetTextColor(unpack(color or white))
    font:SetJustifyH(align or "LEFT")
    font:SetWordWrap(false)
    font:SetText(text or "")
    return place(font, parent, x, y, w, h)
end

local function button(parent, x, y, w, h, text, click)
    local b = place(CreateFrame("Button", nil, parent), parent, x, y, w, h)
    b.caption = label(b, 0, 0, w, h, 13, "CENTER", text)
    b.hoverFill = rect(b, 0, 0, w, h, { .95, .98, 1, .09 }, "HIGHLIGHT")
    b:SetScript("OnClick", click)
    return b
end

addon.Graphite = { rect = rect, label = label, button = button, icon = icon, bar = bar, surface = surface, muted = muted, mint = mint }
local ui = addon.Graphite

-- Integer slider shared by layout editors and the dashboard. Poll only while held.
function ui.slider(parent,x,y,w,change,begin,finish)
    local s = button(parent,x,y,w,18,"",function() end)
    -- Keep the unused track visible on both the settings card and dark editors.
    rect(s,0,8,w,2,{.36,.39,.43})
    s.fill = rect(s,0,8,1,2,mint,"ARTWORK")
    s.knob = rect(s,0,4,4,10,mint,"OVERLAY")
    function s:Range(low,high,value)
        self.low,self.high = low,high
        local ratio = math.max(0,math.min(1,(value-low)/math.max(1,high-low)))
        place(self.fill,self,0,8,math.max(1,w*ratio),2)
        place(self.knob,self,math.floor((w-4)*ratio+.5),4,4,10)
    end
    local function stop()
        if not s.start then return end
        s:SetScript("OnUpdate",nil)
        s.start,s.last = nil,nil
        if finish then finish() end
    end
    local function update()
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then stop() return end
        local ratio = math.max(0,math.min(1,(GetCursorPosition()/s:GetEffectiveScale()-s.start)/w))
        local value = math.floor(s.low+ratio*(s.high-s.low)+.5)
        if value~=s.last then
            s.last = value
            change(value)
        end
    end
    s:SetScript("OnMouseDown",function(_,mouse)
        if mouse~="LeftButton" then return end
        s.start = s:GetLeft()
        if not s.start then return end
        if begin then begin() end
        s:SetScript("OnUpdate",update)
        update()
    end)
    s:SetScript("OnMouseUp",stop)
    s:SetScript("OnHide",stop)
    return s
end

local function iconButton(parent, x, name, hint, action, y)
    local b = button(parent, x, y or 6, 30, 32, "", function(self)
        ui.hideTip(self)
        action(self)
    end)
    b.hint = hint
    if name == "nextRun" then
        icon(b, "play", 5, 8, 16, mint)
        rect(b, 19, 10, 2, 12, mint, "OVERLAY")
    else
        b.symbolIcon = icon(b, name, 7, 8, 16)
    end
    b:SetScript("OnEnter", function()
        ui.hint(b, parent, b.hint)
    end)
    b:SetScript("OnLeave", ui.hideTip)
    b:SetScript("OnHide", ui.hideTip)
    return b
end

-- The Brilliant mark is the same shortcut in all three tracker layouts.
function addon.Graphite.dashboardButton(p, f, x, y, size)
    local b = iconButton(f, x, "mark", "Open dashboard", function()
        if p.layoutMenu then p.layoutMenu:Hide() end
        if p.bar then p.bar:Close() end
        p:Send("dashboard")
    end, y)
    place(b.symbolIcon, b, (30-size)/2, (32-size)/2, size, size)
    return b
end

local function newLayoutMenu(p)
    local menu = CreateFrame("Frame", "LootFlowLayoutMenu", p.parent)
    menu:Hide()
    menu:SetSize(174, 182)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    if UISpecialFrames then table.insert(UISpecialFrames, "LootFlowLayoutMenu") end
    framed(menu, 0, 0, 174, 182, ui.line, surface)
    menu.choices = {}
    for i, mode in ipairs({ "panel", "compact", "bar" }) do
        local row = button(menu, 5, 5 + (i-1)*34, 164, 33, mode:gsub("^.", string.upper), function()
            menu:Hide()
            if p.layout.mode ~= mode then p:SetLayout(mode) end
        end)
        ui.tab(row)
        place(row.caption, row, 34, 0, 105, 33)
        row.caption:SetJustifyH("LEFT")
        local w = i == 3 and 18 or 14
        local h = ({ 18, 12, 6 })[i]
        local x, y = 18-w/2, 16-h/2
        rect(row, x, y, w, h, muted, "ARTWORK")
        rect(row, x+1, y+2, w-2, h-3, surface, "OVERLAY")
        row.check = icon(row, "check", 139, 8, 16, mint)
        menu.choices[mode] = row
    end
    rect(menu, 9, 109, 156, 1, ui.line, "ARTWORK")
    menu.route = ui.withIcon(button(menu, 5, 112, 164, 31, "", function()
        menu:Hide()
        p:ToggleRoute()
    end), "pin")
    menu.unlock = ui.withIcon(button(menu, 5, 146, 164, 31, "Unlock mode", function()
        menu:Hide()
        addon.Unlock(p)
    end), "unlock")
    -- Dismiss without capturing clicks intended for the game.
    menu:SetScript("OnUpdate", function()
        if IsMouseButtonDown and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
            and not menu:IsMouseOver() and not menu.owner:IsMouseOver() then menu:Hide() end
    end)
    return menu
end

function addon.Graphite.layoutButton(p, f, x, y)
    local owner
    owner = iconButton(f, x, "tracker", "Switch tracker layout", function()
        if not p.layoutMenu then p.layoutMenu = newLayoutMenu(p) end
        local menu = p.layoutMenu
        if menu:IsShown() then menu:Hide() return end
        if p.bar then p.bar:Close() end
        menu.owner = owner
        menu.route.caption:SetText(p.layout.hideRoute and "Show route" or "Hide route")
        for mode, row in pairs(menu.choices) do
            row:Select(mode == p.layout.mode)
            row.check:SetShown(mode == p.layout.mode)
        end
        local _, center = owner:GetCenter()
        local _, middle = p.parent:GetCenter()
        local below = center * f:GetScale() > middle
        menu:ClearAllPoints()
        menu:SetPoint(below and "TOP" or "BOTTOM", owner, below and "BOTTOM" or "TOP", 0, below and -5 or 5)
        menu:Show()
    end, y)
    owner.symbolIcon:SetVertexColor(unpack(mint))
    f:HookScript("OnHide", function()
        if p.layoutMenu and p.layoutMenu.owner == owner then p.layoutMenu:Hide() end
    end)
    return owner
end

local function nextRunButton(p, f, x, y)
    return iconButton(f, x, "nextRun", "End this run and start the next", function(owner)
        p:Request(owner,"nextRun")
    end, y)
end
addon.Graphite.nextRunButton = nextRunButton

-- A separate non-modal frame keeps entry prompts available with the panel hidden.
function addon.NewEntryPrompt(accept, returning, decline, choose)
    local f = CreateFrame("Frame", nil, UIParent)
    f:Hide()
    f:SetFrameStrata("DIALOG")
    f:SetSize(368, 158)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 150)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    framed(f, 0, 0, 368, 158, edge, surface)
    rect(f, 1, 1, 366, 38, bar, "ARTWORK")
    f.mark = icon(f, "mark", 13, 10, 19)
    label(f, 39, 5, 68, 28, 13, "LEFT", "LootFlow", mint, true)
    local zone = label(f, 110, 5, 241, 28, 13, "RIGHT", "", muted)
    local title = label(f, 18, 48, 332, 24, 16, "LEFT", returning and "Did your party reset the dungeon?" or "No session is running.")
    local note = label(f, 18, 72, 332, 21, 14, "LEFT", returning and "A new run counts one dungeon entry." or "Do you want to start one?", muted)
    if choose then
        f.choose = ui.action(button(f,262,54,90,34,"Change",function() choose(f) end))
        f.preview = button(f,16,44,240,54,"",function() choose(f) end)
        f.preview:SetScript("OnEnter",function(b) ui.planTip(b,f,f.plan) end)
        f.preview:SetScript("OnLeave",ui.hideTip)
        f.preview:SetScript("OnHide",ui.hideTip)
        function f:ShowPlan(plan)
            self.plan = plan
            self.choose:SetShown(plan~=nil)
            self.preview:SetShown(plan~=nil)
            title:SetSize(plan and 236 or 332,24)
            note:SetSize(plan and 236 or 332,21)
            ui.fit(title,16,plan and plan.name or "No session is running.")
            ui.fit(note,14,plan and (plan.route and plan.route.name or "No route") or "Do you want to start one?")
            note:SetTextColor(unpack(plan and mint or muted))
        end
    end
    f.later = button(f, 16, 107, 136, 34, returning and "Same run" or "Not now", function()
        f:Hide()
        if decline then decline() end
    end)
    function f:Accept()
        if not f:IsShown() then return end
        local key = f.entry
        f:Hide()
        if key then accept(key) end
    end
    f.start = button(f, 160, 107, 192, 34, returning and "New run" or "Start session", function() f:Accept() end)
    rect(f.later, 0, 0, 136, 34, bar)
    rect(f.start, 0, 0, 192, 34, { .51, .88, .78 })
    f.start.caption:SetTextColor(.06, .13, .12)
    f:SetScript("OnHide", function() f.entry = nil end)
    function f:Offer(name, key)
        self.entry,self.place = key,name
        zone:SetText(name)
        self:Show()
    end
    return f
end

function ui.farmHint(b,p)
    local plan = p.options.planPreview and p.options.planPreview()
    if plan then ui.planTip(b,p.frame,plan,true) end
end

local function profileButton(p,f,x,y,w,h)
    local b = button(f,x,y,w,h,"",function() p:Send("profile") end)
    -- The farm button changes width with its tracker. Its highlight must follow
    -- both edges so it never paints behind the adjacent header controls.
    b.hoverFill:ClearAllPoints()
    b.hoverFill:SetAllPoints(b)
    local arrow = icon(b,"down",w-15,5,14,mint)
    arrow:ClearAllPoints()
    arrow:SetPoint("RIGHT",b,"RIGHT",-1,0)
    b:SetScript("OnEnter",function() ui.farmHint(b,p) end)
    b:SetScript("OnLeave",ui.hideTip)
    b:SetScript("OnHide",ui.hideTip)
    return b
end

local function closeItem(row)
    if GameTooltip and GameTooltip:IsOwned(row) then GameTooltip:Hide() end
end

local function showItem(row)
    if not row.item then return end
    ui.hideTip()
    local right = row:GetCenter() * row:GetEffectiveScale() < UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2
    GameTooltip:SetOwner(row, right and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
    GameTooltip:SetHyperlink(row.link)
    if row.categoryItem then
        GameTooltip:AddDoubleLine("LootFlow  ·  Item ID", tostring(row.item), .51, .88, .78, 1, 1, 1)
    else
        GameTooltip:AddDoubleLine("LootFlow  x" .. row.count, row.amount, .51, .88, .78, 1, 1, 1)
        if not row.history then GameTooltip:AddLine("Click to edit pricing", .73, .78, .85) end
    end
    GameTooltip:Show()
end

local function itemHover(b)
    b:SetScript("OnEnter", showItem)
    b:SetScript("OnLeave", closeItem)
    b:SetScript("OnHide", closeItem)
end
addon.Graphite.itemHover, addon.Graphite.showItem, addon.Graphite.closeItem = itemHover, showItem, closeItem

local function makeRow(parent, index, panel)
    local b = button(parent, 0, (index - 1) * rowHeight, 312, rowHeight, "", function(self)
        closeItem(self)
        if self.item then panel:Send("item", self.item) end
    end)
    itemHover(b)
    b.icon = place(b:CreateTexture(nil, "ARTWORK"), b, 10, 1, 18, 18)
    b.title = label(b, 33, 0, 141, rowHeight, 12)
    b.quantity = label(b, 175, 0, 42, rowHeight, 11, "RIGHT", "", muted)
    b.price = label(b, 219, 0, 87, rowHeight, 12, "RIGHT")
    return b
end

local function play(p)
    local state = p.session and p.session.state
    p:Send(state == "running" and "pause" or state == "paused" and "resume" or "play")
end

local function positionTracker(frame, parent, mode, pos)
    frame:ClearAllPoints()
    if pos then
        frame:SetPoint("CENTER", parent, "CENTER", pos.x, pos.y)
    elseif mode == "bar" then
        frame:SetPoint("TOP", parent, "TOP", 0, -32)
    else
        frame:SetPoint("RIGHT", parent, "RIGHT", -64, 0)
    end
end

function ui.dragGrip(f, top)
    for x=8,12,4 do
        for y=top,top+12,4 do rect(f,x,y,2,2,muted,"OVERLAY") end
    end
end

-- Use the client's drag threshold. Suppress any release click even after
-- OnDragStop. A fresh press restores the button's normal action.
function ui.draggableButton(b, start, finish)
    local click = b:GetScript("OnClick")
    local moving, dragged
    b:RegisterForDrag("LeftButton")
    b:HookScript("OnMouseDown", function(_, key)
        if key=="LeftButton" then dragged=false end
    end)
    b:SetScript("OnClick", function(self, ...)
        if not dragged then click(self, ...) end
    end)
    b:SetScript("OnDragStart", function(self)
        moving,dragged=true,true
        start(self)
    end)
    local function stop(self)
        if not moving then return end
        moving=false
        finish(self)
    end
    b:SetScript("OnDragStop", stop)
    b:HookScript("OnHide", stop)
end

function Panel:DismissForDrag()
    self:DismissConfirmation()
    ui.hideTip()
    if self.layoutMenu then self.layoutMenu:Hide() end
    if self.companion and self.companion.menu then self.companion.menu:Hide() end
    if self.frame.farmPicker then self.frame.farmPicker:Hide() end
    if self.bar then self.bar:Close() end
end

local function trackerFrame(parent, p, mode)
    local f = CreateFrame("Frame", nil, parent)
    -- Keep the passive HUD behind inventory windows. Unlock previews set their own layer.
    if parent==UIParent then f:SetFrameStrata("LOW") end
    f:Hide()
    f:SetScale(.88)
    positionTracker(f, parent, mode, p.layout[mode])
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    local function start()
        p:DismissForDrag()
        f:StartMoving()
    end
    f.beginDrag = start
    f:SetScript("OnDragStart", start)
    local function finish()
        f:StopMovingOrSizing()
        if not f:IsVisible() then return end
        local x, y = f:GetCenter()
        local cx, cy = parent:GetCenter()
        if x and cx then
            p.layout[mode] = { x = x - cx / f:GetScale(), y = y - cy / f:GetScale() }
        end
    end
    f.finishDrag = finish
    f:SetScript("OnDragStop", finish)
    local function visibilityChanged()
        if p.frame == f and p.onVisibilityChanged then p.onVisibilityChanged(f:IsShown()) end
    end
    f:SetScript("OnHide", function()
        if p.frame == f then
            p:DismissConfirmation()
            p:ClearHighlight()
            if p.companion then p.companion:Hide() end
        end
        ui.hideTip(f)
        f:StopMovingOrSizing()
        visibilityChanged()
    end)
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed >= 1 then
            elapsed = elapsed % 1
            p:Refresh()
        end
    end)
    f:SetScript("OnShow", function()
        p:Refresh()
        visibilityChanged()
    end)
    return f, finish
end

local function metric(p, f, x,y,w,h, income)
    local region = place(CreateFrame("Frame", nil, f), f, x,y,w,h)
    region:EnableMouse(true)
    region:RegisterForDrag("LeftButton")
    region:SetScript("OnDragStart", f.beginDrag)
    region:SetScript("OnDragStop", f.finishDrag)
    region:SetScript("OnEnter", function()
        if income then ui.earnings(region,f,p,"Right-click for the expense ledger")
        else ui.lockouts(region,f,p) end
    end)
    if income then
        region:SetScript("OnMouseUp",function(_,key)
            if key=="RightButton" then ui.hideTip(region) p:Send("expenses") end
        end)
    end
    region:SetScript("OnLeave", ui.hideTip)
    region:SetScript("OnHide", ui.hideTip)
    return region
end

local function compactPanel(parent, p)
    local f = trackerFrame(parent, p, "compact")
    local c = { frame = f }
    f:SetSize(266, 136)
    c.outline = outline(f, edge)
    f.layoutParts = {}
    c.header = band(f, 0, 266, 34, bar)
    rect(f, 0, 0, 266, 2, mint, "OVERLAY")
    c.body = band(f, 34, 266, 64, surface)
    rect(f, 0, 34, 266, 1, edge, "ARTWORK")
    rect(f, 147, 46, 1, 41, edge, "ARTWORK")
    c.footer = band(f, 98, 266, 38, bar)
    rect(f, 0, 98, 266, 1, edge, "ARTWORK")
    ui.dragGrip(f,11)
    c.dashboardButton = addon.Graphite.dashboardButton(p, f, 15, 2, 18)
    c.clear = iconButton(f, 138, "close", "Clear finished result", function() p:Send("clear") end, 2)
    c.nextRun = nextRunButton(p, f, 138, 2)
    c.zone = label(f, 45, 5, 90, 25, 14, "LEFT", "", white, true)
    c.profile = profileButton(p,f,45,5,90,25)
    c.play = iconButton(f, 169, "play", "Start", function() play(p) end, 2)
    c.play.symbolIcon:SetVertexColor(unpack(mint))
    c.reset = iconButton(f, 200, "reset", "Reset instances", function() p:Send("reset") end, 2)
    c.layoutButton = addon.Graphite.layoutButton(p, f, 231, 2)
    for _,b in ipairs({c.dashboardButton,c.profile,c.nextRun,c.clear,c.play,c.reset,c.layoutButton}) do
        ui.draggableButton(b,f.beginDrag,f.finishDrag)
    end
    label(f, 12, 41, 126, 18, 11, "LEFT", "GOLD / H", mint, true)
    c.rate = label(f, 12, 58, 128, 34, 26, "LEFT", "", white, true)
    c.run = label(f, 156, 45, 44, 20, 11, "LEFT", "", muted)
    c.runTime = label(f, 201, 45, 54, 20, 13, "RIGHT", "", white, true)
    c.status = label(f, 156, 67, 44, 20, 11, "LEFT", "", muted)
    c.time = label(f, 201, 67, 54, 20, 13, "RIGHT", "", white, true)
    c.total = label(f, 12, 105, 88, 24, 14, "LEFT", "", white, true)
    c.hourly = label(f, 102, 105, 70, 24, 12, "CENTER")
    c.entries24h = label(f, 175, 105, 80, 24, 12, "RIGHT")
    c.summary = metric(p,f,1,35,146,63,true)
    c.income = metric(p,f,1,99,99,36,true)
    c.entries = metric(p,f,100,99,165,36)
    responsive(f, 266, c.zone, c.profile)
    return c
end

function Panel:ApplyGeometry()
    local mode, f = self.layout.mode, self.frame
    local g = (self.layout.geometry or {})[mode] or {}
    local alpha = (g.opacity or 100) / 100
    setScale(f, .88 * (g.scale or 100) / 100)
    if mode == "bar" then
        self.bar.body:SetAlpha(alpha)
        self.bar:Arrange()
    elseif mode == "compact" then
        local c, w = self.compact, g.width or 266
        f:SetSize(w, 136)
        f.reflow(w-266)
        c.outline(w, 136)
        c.header:SetAlpha(alpha)
        c.body:SetAlpha(alpha)
        c.footer:SetAlpha(alpha)
    else
        local w = g.width or width
        self.width, self.height = w, nil
        f.reflow(w-width)
        self.footer.reflow(w-width)
        for _, bg in ipairs(self.backgrounds) do bg:SetAlpha(alpha) end
    end
    positionTracker(f, self.parent, mode, self.layout[mode])
    self:Refresh()
end

function Panel:ToggleVisibility()
    self.layout.hidden = self.frame:IsShown()
    self.frame:SetShown(not self.layout.hidden)
end

function Panel:ToggleRoute()
    self.layout.hideRoute=not self.layout.hideRoute
    self:Refresh()
end

function Panel:Home()
    local mode = self.layout.mode
    self.layout[mode] = nil
    positionTracker(self.frame, self.parent, mode)
    self.frame:Show()
end

function Panel:SetLayout(mode)
    if self.tools and self.tools.original then self:ClearHighlight() end
    if self.layoutMenu then self.layoutMenu:Hide() end
    if mode == "bar" and not self.bar then
        if not addon.NewBar then
            DEFAULT_CHAT_FRAME:AddMessage("LootFlow  Restart Forever to load Bar mode.")
            return
        end
        self.bar = addon.NewBar(self)
    end
    if mode == "bar" then self.layout.segments = self.bar.cfg end
    local target = mode == "bar" and self.bar.frame or mode == "compact" and self.compact.frame or self.full
    if self.frame ~= target then
        self.frame:Hide()
        self.frame = target
    end
    self.layout.mode = mode
    self:ApplyGeometry()
    target:Show()
end

-- Browsing is local to the panel. Never change which run receives drops.
local historyTint = { mint[1], mint[2], mint[3], .13 }
local detailHeight = rowHeight + 2

local function browse(p, page)
    if not p.session then return end
    if type(page) == "number" then
        local run = p.session.runs[page]
        if not run then return end
        if run == p.session.current then page = "current" end
    end
    if page == "runs" and type(p.browse) == "number" then
        -- Arrows may have taken us beyond the old window. Scroll only as
        -- far as needed on return, then let the player scroll freely.
        p.inspected = p.browse
        local position = #p.session.runs - p.inspected
        local visible = math.max(1,p.count-2)
        p.runOffset = math.min(position,math.max(p.runOffset,position-visible+1))
    end
    p.whole = page == "session"
    p.browse = (page == "runs" or type(page) == "number") and page or nil
    if not p.browse then p.inspected, p.runOffset = nil, 0 end
    if p.closed then p.closed, p.layout.collapsed = false, false end
    p:Refresh()
end

local function runColumns(parent, heading)
    local color = heading and muted or white
    parent.name = label(parent, 0, 0, 1, rowHeight, 12, "LEFT", "Run", color)
    parent.duration = label(parent, 0, 0, 1, rowHeight, 12, "RIGHT", "Time", color, not heading)
    parent.kills = label(parent, 0, 0, 1, rowHeight, 12, "RIGHT", "Kills", color)
    parent.gold = label(parent, 0, 0, 1, rowHeight, 12, "RIGHT", "Gold", color)
end

local function arrangeColumns(row, w, inset)
    local space = w - 2*inset
    place(row.name, row, inset, 0, space*.22, rowHeight)
    place(row.duration, row, inset+space*.22, 0, space*.24, rowHeight)
    place(row.kills, row, inset+space*.46, 0, space*.16, rowHeight)
    place(row.gold, row, inset+space*.63, 0, space*.37, rowHeight)
end

local function runBrowser(p, f)
    local function tab(x, w, text, page)
        return addon.Graphite.tab(button(f,x,258,w,27,text,function() browse(p,page) end))
    end
    p.runTab = tab(30,62,"","current")
    p.sessionTab = tab(94,65,"Session","session")
    p.runsTab = tab(161,49,"Runs","runs")
    p.lootTitle = label(f,30,257,62,30,13,"LEFT","Loot",muted)
    p.coin = label(f,214,257,96,30,12,"RIGHT","",muted)
    local list = CreateFrame("Frame", nil, f)
    p.runList, p.runOffset = list, 0
    list.rows = {}
    list.heading = CreateFrame("Frame", nil, list)
    runColumns(list.heading,true)
    list.average = label(list,0,0,1,rowHeight,12,"LEFT","",muted)
    list.best = label(list,0,0,1,rowHeight,12,"RIGHT","",mint)
    list.thumb = rect(list,0,0,3,10,mint)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel",function(_, delta)
        p.runOffset = p.runOffset - delta
        p:Refresh()
    end)
    local detail = CreateFrame("Frame", nil, f)
    p.detail = detail
    detail.fill = rect(detail,0,0,width-2,detailHeight,historyTint)
    detail.line = rect(detail,0,detailHeight,width-2,1,{mint[1],mint[2],mint[3],.35},"BORDER")
    strokes[detail.line].bottom = true
    runColumns(detail)
    detail.name:SetTextColor(unpack(mint))
    detail.kills:SetJustifyH("LEFT")
    local function arrow(step)
        local b = button(detail,0,0,26,detailHeight,"",function()
            if type(p.browse) == "number" then browse(p,p.browse+step) end
        end)
        b.arrow = icon(b,"right",4,2,18,mint)
        if step < 0 then b.arrow:SetRotation(math.pi) end
        return b
    end
    detail.prev,detail.next = arrow(-1),arrow(1)
end

local function runRow(p)
    local b = button(p.runList,0,0,1,rowHeight,"",function(self)
        if self.index then browse(p,self.index) end
    end)
    runColumns(b)
    b.inspected = rect(b,1,0,width-9,rowHeight,historyTint)
    b.arrow = icon(b,"right",0,3,14,mint)
    b.current = rect(b,3,2,2,rowHeight-4,mint,"BORDER")
    return b
end

-- Construct only when a controller supplies the session and action handlers.
function addon.NewPanel(parent, options, dispatch)
    local p = setmetatable({
        parent = parent, layout = options.layout or {}, options = options, dispatch = dispatch, fields = {}, rows = {},
        offset = 0, loot = {},
    }, Panel)
    local f = trackerFrame(parent, p, "panel")
    p.frame, p.full = f, f
    p.compact = compactPanel(parent, p)
    p.outline = outline(f, { .28, .285, .31 })
    p.body = band(f, 145, width, 146, surface)
    p.footerFill = band(f, 291, width, 50, bar)
    f.layoutParts = {}
    local header = band(f, 0, width, 43, bar)
    rect(f, 0, 0, width, 2, mint, "OVERLAY")
    local metrics = band(f, 43, width, 102, { .12, .14, .15 })
    for _, y in ipairs({ 43, 145, 199, 253 }) do rect(f, 0, y, width, 1, edge, "ARTWORK") end
    rect(f, 219, 60, 1, 70, edge, "ARTWORK")
    local function field(key, x, y, w, size, align, color)
        p.fields[key] = label(f, x, y, w, size + 8, size, align, "", color, not color)
    end
    ui.dragGrip(f,15)
    p.dashboardButton = addon.Graphite.dashboardButton(p, f, 16, 6, 21)
    p.mark = p.dashboardButton.symbolIcon
    field("zone", 48, 10, 168, 16)
    p.profile = profileButton(p,f,48,10,168,24)
    p.layoutButton = addon.Graphite.layoutButton(p, f, 220)
    p.settings = iconButton(f, 251, "settings", "Setup", function() p:Send("settings") end)
    p.hide = iconButton(f, 282, "hide", "Hide panel  ·  /lootflow to reopen", function() p.layout.hidden = true f:Hide() end)
    for _,b in ipairs({p.dashboardButton,p.profile,p.layoutButton,p.settings,p.hide}) do
        ui.draggableButton(b,f.beginDrag,f.finishDrag)
    end
    p.rateTitle = label(f, 14, 53, 190, 18, 12, "LEFT", "GOLD / H", mint, true)
    field("rate", 14, 69, 198, 32)
    field("label", 14, 112, 60, 13, "LEFT", muted)
    field("total", 80, 110, 135, 16)
    p.summary = metric(p,f,8,48,208,93,true)
    p.entries = metric(p,f,1,200,width-2,53)
    p.live = icon(f, "dot", 243, 62, 12, mint)
    field("status", 225, 58, 81, 12, "RIGHT", muted)
    field("time", 222, 77, 84, 24, "RIGHT")
    field("kills", 222, 111, 84, 12, "RIGHT", muted)
    local columns = {
        { "run", "runTime", "HOURLY", "hourly", 14, "LEFT" },
        { "KILLS", "runKills", "LAST 24H", "entries24h", 111, "CENTER" },
        { "RUN GOLD", "runGold", "NEXT ENTRY", "nextEntry", 208, "RIGHT" },
    }
    for i, col in ipairs(columns) do
        local x, align = col[5], col[6]
        if i == 1 then field("run", x, 153, 98, 11, align, muted)
        else label(f, x, 153, 98, 19, 11, align, col[1], muted) end
        field(col[2], x, 171, 98, 15, align)
        label(f, x, 207, 98, 19, 11, align, col[3], muted)
        field(col[4], x, 225, 98, 15, align)
    end
    p.nextRun = nextRunButton(p, f, 75, 156)
    p.toggle = button(f, 2, 257, 28, 30, "", function()
        p.closed = not p.closed
        p.layout.collapsed = p.closed
        p:Refresh()
    end)
    p.chevron = icon(p.toggle, "down", 7, 8, 14)
    p.list = CreateFrame("Frame", nil, f)
    p.list:EnableMouseWheel(true)
    p.list:SetScript("OnMouseWheel", function(_, delta)
        p.offset = p.offset - delta
        p:Refresh()
    end)
    p.empty = label(p.list, 14, 0, 292, 29, 12, "LEFT", "No loot yet", muted)
    p.thumb = rect(p.list, 313, 0, 3, 10, mint)
    p.footer = CreateFrame("Frame", nil, f)
    responsive(f, width, p.fields.total)
    runBrowser(p,f)
    p.footer.layoutParts = {}
    p.backgrounds = { header, metrics, p.body, p.footerFill }
    rect(p.footer, 0, 0, 318, 1, edge, "BORDER")
    p.play = button(p.footer, 13, 9, 109, 31, "", function() play(p) end)
    rect(p.play, 0, 0, 109, 31, { .165, .21, .215 })
    p.play.caption:SetTextColor(unpack(mint))
    p.stop = button(p.footer, 129, 9, 86, 31, "Stop", function(owner) p:StopOrClear(owner) end)
    p.reset = button(p.footer, 219, 9, 86, 31, "Reset", function() p:Send("reset") end)
    p.actionIcon = icon(p.play, "play", 20, 8, 15, mint)
    p.stopIcon = icon(p.stop, "stop", 16, 8, 15)
    icon(p.reset, "reset", 13, 8, 15)
    place(p.play.caption, p.play, 38, 0, 53, 31)
    place(p.stop.caption, p.stop, 33, 0, 46, 31)
    place(p.reset.caption, p.reset, 31, 0, 39, 31)
    responsive(p.footer, width)
    p.closed = p.layout.collapsed
    p:SetRows(options.rows or 7)
    p:SetLayout(p.layout.mode or "panel")
    return p
end

function Panel:StopOrClear(owner)
    if not self.session then return end
    if self.session.state == "stopped" then return self:Send("clear") end
    self:Request(owner,"stop")
end

function Panel:DismissConfirmation()
    if self.confirmation then self.confirmation:Hide() end
end

function Panel:Send(action, item)
    self:DismissConfirmation()
    if self.dispatch then self.dispatch(action, item) end
    self:Refresh()
end

function Panel:SetSession(session)
    self:DismissConfirmation()
    self:ClearHighlight()
    self.session, self.whole = session, false
    self.browse, self.inspected, self.runOffset, self.runCount = nil, nil, 0, 0
    self:Refresh()
end

function Panel:SetRows(count)
    self.height = nil
    self.count = math.max(1, math.min(maxRows, math.floor(count)))
    for i = #self.rows + 1, self.count do self.rows[i] = makeRow(self.list, i, self) end
    local rows = self.runList.rows
    for i = #rows + 1, math.max(1,self.count-2) do rows[i] = runRow(self) end
    self:Refresh()
end

local function fit(font, size, text)
    if font.lastText == text and font.lastSize == size then return end
    font.lastSize = size
    font.lastText = text
    font:SetText(text)
    typography(font, size)
    while size > 9 and font:IsTruncated() do
        size = size - 1
        typography(font, size)
    end
end

local function refreshCompact(c, data)
    local running = data.state == "running"
    tile(c.play.symbolIcon, running and "pause" or "play")
    c.play.hint = data.actionLabel
    fit(c.zone, 14, data.zone)
    fit(c.rate, 26, data.rate)
    fit(c.run, 11, data.run:gsub("RUN", "Run"))
    fit(c.runTime, 13, data.runTime)
    fit(c.status, 11, running and "Session" or data.state:gsub("^%l", string.upper))
    fit(c.time, 13, data.time)
    fit(c.total, 14, data.total)
    fit(c.hourly, 12, "Hour  " .. data.hourly:gsub(" / ", "/"))
    fit(c.entries24h, 12, "24h  " .. data.entries24h)
    c.nextEntry = data.nextEntry
end

local function scrollThumb(thumb, parent, x, top, visible, total, offset)
    thumb:SetShown(total > visible)
    if total > visible then
        local track = visible * rowHeight
        local h = math.max(10, track * visible / total)
        local y = (track - h) * offset / (total - visible)
        place(thumb, parent, x, top+y, 3, h)
    end
end

local function showFigures(row, run, options, detail)
    local data = addon.PanelFigures(run, options)
    fit(row.name,12,"Run "..run.index)
    fit(row.duration,12,data.time)
    local suffix = detail and not options.unknownKills and (data.kills == "1" and " kill" or " kills") or ""
    fit(row.kills,12,data.kills..suffix)
    fit(row.gold,12,data.total)
end

local function drawRuns(p, w, visible)
    local list, s = p.runList, p.session
    local count = #s.runs
    p.runOffset = math.max(0,math.min(p.runOffset,count-visible))
    local first = p.runOffset + 1
    fit(p.coin,12,first.."–"..math.min(count,first+visible-1).." / "..count)
    local average, best, fastest = addon.PanelPace(s)
    fit(list.average,12,average and "Average  "..average or "No past times")
    fit(list.best,12,best and "Fastest  Run "..best.." · "..fastest or "")
    list.heading.gold:SetText(p.options.expenses and "Net" or "Gold")
    scrollThumb(list.thumb,list,w-7,rowHeight,visible,count,p.runOffset)
    for i,row in ipairs(list.rows) do
        local run = i <= visible and s.runs[count-p.runOffset-i+1]
        row.index = run and run.index or nil
        row:SetShown(not not run)
        row.inspected:SetShown(row.index ~= nil and row.index == p.inspected)
        if run then
            local current = s.current == run and s.state ~= "stopped"
            row.current:SetShown(current)
            row.name:SetTextColor(unpack(current and mint or white))
            row.duration:SetTextColor(unpack(run.index == best and mint or white))
            showFigures(row,run,p.options)
        end
    end
end

local function layoutRuns(p, w, slots)
    local list = p.runList
    place(p.coin,p.full,214,257,w-224,30)
    place(list,p.full,0,289,w-2,slots*rowHeight)
    place(list.heading,list,0,0,w-16,rowHeight)
    arrangeColumns(list.heading,w-16,12)
    for i,row in ipairs(list.rows) do
        place(row,list,0,i*rowHeight,w-8,rowHeight)
        row.hoverFill:SetSize(w-8,rowHeight)
        row.inspected:SetSize(w-9,rowHeight)
        arrangeColumns(row,w-16,12)
        place(row.arrow,row,w-24,3,14,14)
    end
    local bottom = (slots-1)*rowHeight
    place(list.average,list,12,bottom,w*.4,rowHeight)
    place(list.best,list,w*.45,bottom,w*.55-12,rowHeight)
    -- Use the space above the first loot row without moving the footer.
    local d, space = p.detail, w-60
    place(d,p.full,1,289+rowHeight-detailHeight,w-2,detailHeight)
    d.fill:SetSize(w-2,detailHeight)
    place(d.line,d,0,detailHeight,w-2,1)
    place(d.next,d,w-28,0,26,detailHeight)
    local function column(field,x,span)
        place(field,d,29+x,0,span,detailHeight)
        field.lastText = nil
    end
    local fieldWidth = math.floor(space*.215)
    local kills = 2*fieldWidth + 12
    local gold = kills + fieldWidth + 4
    column(d.name,0,fieldWidth-2)
    column(d.duration,fieldWidth,fieldWidth)
    column(d.kills,kills,fieldWidth)
    column(d.gold,gold,space-gold)
end

local function refreshBrowser(p)
    local s = p.session
    local count = s and #s.runs or 0
    local current = s and s.current
    if p.runCount ~= count or (current and p.browse == current.index) then
        p.runCount, p.browse, p.inspected, p.runOffset = count, nil, nil, 0
    end
    if current and p.inspected == current.index then p.inspected = nil end
    local listing = p.browse == "runs"
    local selected = type(p.browse) == "number" and s.runs[p.browse]
    p.lootTitle:SetShown(not current)
    p.runTab:SetShown(current ~= nil)
    p.runsTab:SetShown(count > 0)
    p.runTab:Select(not p.browse and not p.whole and current ~= nil)
    p.sessionTab:Select(not p.browse and (p.whole or not current))
    p.runsTab:Select(not not p.browse)
    if current then fit(p.runTab.caption,13,"Run "..current.index) end
    if selected then
        p.detail.prev:SetEnabled(selected.index > 1)
        p.detail.prev:SetAlpha(selected.index > 1 and 1 or .3)
        p.detail.next:SetEnabled(selected.index < count)
        p.detail.next:SetAlpha(selected.index < count and 1 or .3)
    end
    -- Reserve a heading, at least one result and the pace summary even
    -- when the player normally displays just one or two loot rows.
    local slots = p.browse and math.max(3,p.count) or p.count
    local visible = selected and math.min(p.count, slots-1) or p.count
    if not listing then
        addon.PanelLoot(p,s,selected,visible)
        fit(p.coin,12,p.scope and ("Coin  " .. addon.PanelMoney(p.scope.coins)) or "")
    end
    p.list:SetShown(not p.closed and not listing)
    p.runList:SetShown(not p.closed and listing)
    p.detail:SetShown(not p.closed and not not selected)
    return slots, visible, selected
end

function Panel:Refresh()
    if self.companion then self.companion:Refresh() end
    if self.confirmation then self.confirmation:Refresh() end
    -- Sample the ledger once for this tracker and its open card. Only the
    -- minimap can still need that sample while the tracker is hidden.
    local tip = ui.tooltip
    local watching = tip and tip.entryPanel==self
    local shown = self.frame:IsShown()
    if not shown and not watching then return end
    local visits = watching and {} or nil
    local hourly,entries24h,wait
    if self.options.updateEntries then hourly,entries24h,wait = self.options.updateEntries(visits) end
    if watching then tip:Render(visits,hourly,entries24h,wait) end
    if not shown then return end
    local picker = self.options.canSwitch == true
    self.profile:SetShown(picker)
    self.compact.profile:SetShown(picker)
    local data = addon.PanelSummary(self.session, self.options)
    data.actionLabel = data.state == "running" and "Pause" or data.state == "paused" and "Resume" or "Start"
    local finished = data.state == "stopped"
    local stop = self.layout.mode == "bar" and self.bar.stop or self.stop
    stop:SetEnabled(data.state ~= "idle")
    stop:SetAlpha(data.state == "idle" and .35 or 1)
    stop.hint = finished and "Clear finished result" or "Stop session"
    tile(stop.symbolIcon or self.stopIcon, finished and "close" or "stop")
    self.stop.caption:SetText(finished and "Clear" or "Stop")
    self.compact.clear:SetShown(finished)
    self.compact.nextRun:SetShown(not finished)
    local advance = self.layout.mode == "bar" and self.bar.nextRun
        or self.layout.mode == "compact" and self.compact.nextRun or self.nextRun
    local active = data.state == "running" or data.state == "paused"
    advance.hint = active and self.session:RunIsEmpty() and "Restart the empty run timer"
        or "End this run and start the next"
    advance:SetEnabled(active)
    -- Let the header underneath an unavailable Compact action receive drags.
    if advance==self.compact.nextRun then advance:EnableMouse(active) end
    advance:SetAlpha(active and 1 or .3)
    if self.bar and self.frame == self.bar.frame then
        self.bar:Refresh(data)
        return
    end
    local compact = self.frame == self.compact.frame
    local header = compact and self.compact.profile or self.profile
    local zone = compact and self.compact.zone or self.fields.zone
    local usable = header:GetWidth()-(picker and 16 or 0)
    if usable~=zone:GetWidth() then zone:SetSize(usable,header:GetHeight()) zone.lastText=nil end
    if self.frame == self.compact.frame then
        refreshCompact(self.compact, data)
        return
    end
    data.status = data.state == "running" and "SESSION" or string.upper(data.state)
    self.live:SetShown(data.state == "running")
    tile(self.actionIcon, data.state == "running" and "pause" or "play")
    local sizes = { zone = 16, label = 13, rate = 32, time = 24, total = 16, runGold = 15 }
    for key, font in pairs(self.fields) do
        if sizes[key] then fit(font, sizes[key], data[key]) else font:SetText(data[key]) end
    end
    fit(self.play.caption, 13, data.actionLabel)
    local slots, visible, inspected = refreshBrowser(self)
    local inset = inspected and rowHeight or 0
    tile(self.chevron, self.closed and "right" or "down")
    local height = self.closed and 0 or slots * rowHeight + 6
    local w = self.width or width
    if self.height ~= height or self.inset ~= inset then
        self.height, self.inset = height, inset
        self.frame:SetSize(w, 341 + height)
        self.outline(w, 341 + height)
        place(self.body, self.frame, 0, 145, w, 146 + height)
        place(self.footerFill, self.frame, 0, 291 + height, w, 50)
        for i, row in ipairs(self.rows) do
            local y = (i-1)*rowHeight
            place(row, self.list, 0, y, w-8, rowHeight)
            row.hoverFill:SetSize(w-8, rowHeight)
            row.title:SetSize(w-179, rowHeight)
            place(row.quantity, row, w-145, 0, 42, rowHeight)
            place(row.price, row, w-101, 0, 87, rowHeight)
        end
        place(self.footer, self.frame, 1, 291 + height, w-2, 49)
        place(self.list, self.frame, 0, 289+inset, w-2, visible * rowHeight)
        layoutRuns(self,w,slots)
    end
    if self.closed then return end
    if self.browse == "runs" then return drawRuns(self,w,slots-2) end
    if inspected then showFigures(self.detail,inspected,self.options,true) end
    addon.DrawLoot(self,visible)
end

function addon.DrawLoot(self,visible)
    visible = visible or self.count
    self.empty:SetShown(#self.loot == 0)
    scrollThumb(self.thumb,self.list,(self.width or width)-7,0,visible,#self.loot,self.offset)
    for i, row in ipairs(self.rows) do
        local entry = i <= visible and self.loot[self.offset + i]
        if entry then
            local info = (self.options.items or {})[entry.item] or {}
            local link = self.scope.items[entry.item].link or "item:" .. entry.item
            local amount = addon.PanelPrice(entry)
            local changed = row.link ~= link or row.count ~= entry.quantity or row.amount ~= amount
            row.link, row.count, row.amount = link, entry.quantity, amount
            row.item = entry.item
            row.icon:SetTexture(info.icon or 134400)
            row.title:SetText(info.name or "Item " .. entry.item)
            row.title:SetTextColor(unpack(info.color or white))
            fit(row.quantity, 11, "×" .. entry.quantity)
            fit(row.price, 12, amount)
            row:Show()
            -- The same button can represent a different drop without a mouse move.
            if changed and GameTooltip and GameTooltip:IsOwned(row) then showItem(row) end
        else
            row.item = nil
            row:Hide()
        end
    end
end

ui.fontChoices = fontChoices

function ui.inputFont(box)
    box.face = regular
    fonts[box] = 14
    box.editFont = true
    applyFace(box,14)
end

local function refreshFont(font,size)
    if font.editFont then
        applyFace(font,size)
    elseif font.lastSize then
        font.lastText = nil
        fit(font,font.lastSize,font:GetText() or "")
    else
        typography(font,size)
    end
end

function ui.setFontFlags(font,flags)
    if (font.faceFlags or "")==flags then return end
    font.faceFlags = flags
    refreshFont(font,fonts[font])
end

local probe
function ui.selectFont(key)
    local chosen
    if type(key)=="string" then
        for _,entry in ipairs(fontChoices()) do
            if entry.key == key then chosen = entry break end
        end
    end
    if chosen then
        if not probe then
            probe = UIParent:CreateFontString(nil,"BACKGROUND")
            probe:Hide()
        end
        local ok,success = pcall(probe.SetFont,probe,chosen.path,14,"")
        if not ok or not success then chosen = nil end
    end
    local path = chosen and chosen.path
    if activeFace ~= path then
        activeFace = path
        for font,size in pairs(fonts) do refreshFont(font,size) end
    end
    return chosen and chosen.name
end

ui.outline, ui.band = outline, band
ui.framed, ui.refreshPixels, ui.setScale = framed, refreshPixels, setScale
ui.trackerFrame, ui.place, ui.fit = trackerFrame, place, fit
ui.iconButton, ui.icon, ui.tile = iconButton, icon, tile
ui.play, ui.makeRow, ui.rowHeight = play, makeRow, rowHeight

-- Shared Graphite settings controls. All decoration stays in the owning frame.
local selected = { .145, .245, .235 }
local idle = { .145, .153, .17 }
local line = { .24, .25, .28 }
ui.line = line

-- A single passive card for LootFlow information. Item links stay on GameTooltip.
function ui.hideTip(owner)
    local tip = ui.tooltip
    if tip and (not owner or tip.owner==owner or tip.host==owner) then
        tip.owner,tip.host,tip.model,tip.entryPanel = nil,nil,nil,nil
        tip:Hide()
    end
end

-- Convert both frames to UIParent coordinates before choosing an outside edge.
local function dock(tip,w,h)
    local sw,sh = UIParent:GetWidth(),UIParent:GetHeight()
    local function center(f)
        local scale = f:GetEffectiveScale()/UIParent:GetEffectiveScale()
        local x,y = f:GetCenter()
        if x and y then return x*scale,sh-y*scale,scale end
    end
    local x,y,scale = center(tip.host)
    local cx,cy = center(tip.owner)
    if not x or not cx then return false end
    local dx,dy = tip.host:GetWidth()*scale/2+8,tip.host:GetHeight()*scale/2+8
    local left,right,above,below = x-dx-w,x+dx,y-dy-h,y+dy
    local px,py = cx-w/2,cy-36
    local function side()
        if (tip.pointerX or cx)<=x and left>=0 then return left end
        if right+w<=sw then return right end
        if left>=0 then return left end
    end
    local function vertical()
        if cy<=y and above>=0 then return above end
        if below+h<=sh then return below end
        if above>=0 then return above end
    end
    local sx,sy = side(),vertical()
    if sx and not (sy and tip.horizontal) then
        px=sx
        if tip.panel then py=tip.action=="stop" and y+dy-8-h or cy-h/2 end
    elseif sy then py=sy
    else px = cx<sw/2 and sw-w or 0 end
    place(tip,UIParent,math.max(0,math.min(px,sw-w)),math.max(0,math.min(py,sh-h)),w,h)
    tip:Show()
    return true
end

local function renderTip(tip,...)
    local title,meta,lines = tip.model(...)
    if not title then return ui.hideTip() end
    local w,h = tip.width, #lines==0 and 38 or 46+#lines*23
    if h>UIParent:GetHeight() then
        local limit = math.max(1,math.floor((UIParent:GetHeight()-46)/23))
        lines[limit] = {"+"..(#lines-limit+1).." more"}
        for i=#lines,limit+1,-1 do lines[i]=nil end
        h = 46+#lines*23
    end
    if tip:GetWidth()~=w or tip:GetHeight()~=h or tip.hasMeta~=(meta~="") then
        tip.hasMeta = meta~=""
        place(tip.border,tip,0,0,w,h)
        place(tip.header,tip,1,1,w-2,36)
        place(tip.rule,tip,0,0,w,2)
        place(tip.title,tip,13,3,tip.hasMeta and w-125 or w-26,33)
        place(tip.meta,tip,w-111,3,98,33)
        tip.title.lastText = nil
    end
    fit(tip.title,15,title)
    fit(tip.meta,12,meta)
    for i,values in ipairs(lines) do
        local left,right,kind = unpack(values,1,3)
        local r = tip.rows[i]
        if not r then
            r = CreateFrame("Frame",nil,tip)
            r.fill = rect(r,0,0,w-2,23,selected)
            r.divider = rect(r,12,0,w-26,1,line)
            r.left = label(r,0,0,1,23,13)
            r.right = label(r,0,0,1,23,13,"RIGHT","",white,true)
            tip.rows[i] = r
        end
        local split = right and 104 or 0
        if r:GetWidth()~=w-2 or r.split~=split then
            r.split,r.left.lastText = split,nil
            place(r,tip,1,40+23*(i-1),w-2,23)
            place(r.fill,r,0,0,w-2,23)
            place(r.divider,r,12,0,w-26,1)
            place(r.left,r,12,0,w-26-split,23)
            place(r.right,r,w-115,0,102,23)
        end
        r.fill:SetShown(kind=="accent")
        r.divider:SetShown(kind=="subtotal" or kind=="footer")
        local color = kind=="accent" and mint or kind=="subtotal" and white or kind and muted
        r.left:SetTextColor(unpack(color or muted))
        r.right:SetTextColor(unpack(color or white))
        local size = kind=="caption" and 11 or kind=="footer" and 12 or 13
        fit(r.left,size,left)
        fit(r.right,size,right or "")
        r:Show()
    end
    for i=#lines+1,#tip.rows do tip.rows[i]:Hide() end
    if not dock(tip,w,h) then ui.hideTip() end
end

local function showTip(owner,host,w,model,horizontal,live,entryPanel)
    if ui.confirmation and ui.confirmation:IsShown() then return end
    local tip = ui.tooltip
    if not tip then
        tip = CreateFrame("Frame",nil,UIParent)
        ui.tooltip = tip
        tip:Hide()
        tip:SetFrameStrata("TOOLTIP")
        tip:SetClampedToScreen(true)
        tip:EnableMouse(false)
        tip.border = framed(tip,0,0,w,38,line,surface)
        tip.header = rect(tip,1,1,w-2,36,bar,"ARTWORK")
        tip.rule = rect(tip,0,0,w,2,mint,"OVERLAY")
        tip.title = label(tip,0,0,w,33,15,"LEFT","",mint,true)
        tip.meta = label(tip,0,0,98,33,12,"RIGHT","",muted)
        tip.rows = {}
        tip.Render = renderTip
        tip:SetScript("OnUpdate",function(self,dt)
            if not self.owner or not self.owner:IsVisible() then return ui.hideTip() end
            if not self.live then return end
            if self.entryPanel and self.entryPanel.frame:IsShown() then return end
            self.elapsed = self.elapsed+dt
            if self.elapsed>=1 then
                self.elapsed = self.elapsed%1
                if self.entryPanel then self.entryPanel:Refresh() else self:Render() end
            end
        end)
    end
    tip.owner,tip.host,tip.width,tip.model = owner,host,w,model
    tip.pointerX = GetCursorPosition and GetCursorPosition()/UIParent:GetEffectiveScale()
    tip.horizontal,tip.live,tip.elapsed,tip.entryPanel = horizontal,live,0,entryPanel
    if entryPanel then entryPanel:Refresh() else tip:Render() end
end

function ui.planTip(owner,host,plan,header)
    if not plan then return end
    showTip(owner,host,380,function()
        local lines = {{plan.route and plan.route.name or "No route",nil,"accent"}}
        if plan.route then
            local steps = plan.route.steps
            if steps then
                for i,b in ipairs(steps) do
                    if i>12 then lines[#lines+1]={"And "..(#steps-12).." more"} break end
                    lines[#lines+1]={i.."   "..b.name}
                end
            else
                for name in plan.route.bosses:gmatch("%s*([^,]+)") do
                    lines[#lines+1] = {#lines.."   "..name}
                end
            end
            if steps and (steps[1][13] or steps[1][14]) then
                lines[#lines+1] = {"Opening trinkets",nil,"footer"}
                for slot=13,14 do
                    local id = steps[1][slot]
                    if id then lines[#lines+1] = {(addon.RouteItem(id))} end
                end
            elseif plan.route.opening then
                lines[#lines+1] = {"Opening trinkets",nil,"footer"}
                lines[#lines+1] = {plan.route.opening}
            end
        else
            lines[2] = {"Track this farm without a boss order."}
        end
        if header then lines[#lines+1]={"Click to open Farm & route",nil,"footer"} end
        return plan.name,"",lines
    end)
end

function ui.hint(owner,host,title,note,horizontal)
    showTip(owner,host,note and 380 or 280,function()
        return title,"",note and {{note}} or {}
    end,horizontal)
end

function ui.earnings(owner,host,p,hint,horizontal)
    showTip(owner,host,280,function()
        return addon.IncomeTip(p.session,p.options,hint)
    end,horizontal,true)
end

function ui.lockouts(owner,host,panel,horizontal,minimap)
    showTip(owner,host,280,function(...)
        local title,meta,rows = addon.HourlyTip(...)
        if minimap then
            title = "LootFlow  ·  Hourly"
            rows[#rows+1] = {"Left-click","Toggle tracker"}
            rows[#rows+1] = {"Right-click","Dashboard"}
            if owner:GetParent()==Minimap then rows[#rows+1] = {"Drag to move",nil,"footer"} end
        end
        return title,meta,rows
    end,horizontal,true,panel)
end

local styles = {
    secondary = { fill=idle, edge={.31,.33,.36}, text=white },
    primary = { fill=selected, edge={.26,.48,.44}, text=mint },
    filter = { fill={.10,.105,.12}, edge={.30,.32,.35}, text=white },
    destructive = { fill={.235,.15,.16}, edge={.48,.29,.29}, text={1,.66,.61} },
}

function ui.action(b, kind)
    local w, h = b:GetWidth(), b:GetHeight()
    local style = styles[kind or "secondary"]
    b.border = framed(b,0,0,w,h,style.edge,style.fill)
    b.caption:SetTextColor(unpack(style.text))
    b.hoverFill:SetColorTexture(1,1,1,.045)
    local function paint()
        local edge = style.edge
        if b.open then edge = mint
        elseif b.over then edge = kind == "destructive" and style.text or {.40,.67,.62} end
        b.border:SetColorTexture(unpack(edge))
        if b.arrow then b.arrow:SetVertexColor(unpack(b.open and mint or muted)) end
    end
    function b:SetOpen(open)
        self.open = open
        paint()
    end
    b:HookScript("OnEnter", function() b.over = true paint() end)
    b:HookScript("OnLeave", function() b.over = false paint() end)
    b:HookScript("OnHide", function() b.over = false paint() end)
    return b
end

-- Only tracker clicks come through Request. Dungeon transitions can supersede
-- an open question, including an empty run acquiring its first drop.
local function confirmationValid(f)
    local p,s = f.panel,f.session
    return p and p.frame==f.host and f.owner:IsVisible() and p.session==s
        and s.state==f.state and s.current==f.run and #s.runs==f.count
        and (not f.run or f.run.clock==f.runClock)
        and (f.action=="stop" or s:RunIsEmpty()==f.empty)
        and p.options.zone==f.zone and GetTime()<f.expires
end

local function newConfirmation()
    local f = CreateFrame("Frame","LootFlowTrackerConfirmation",UIParent)
    f:Hide()
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    if UISpecialFrames then table.insert(UISpecialFrames,"LootFlowTrackerConfirmation") end
    framed(f,0,0,268,110,line,surface)
    f.rule = rect(f,0,0,268,2,mint,"OVERLAY")
    f.title = label(f,13,9,165,24,16,"LEFT","",white,true)
    f.time = label(f,180,9,75,24,13,"RIGHT","",muted)
    f.detail = label(f,13,33,242,22,13,"LEFT","",muted)
    f.cancel = ui.action(button(f,13,64,103,33,"Cancel",function() f:Hide() end))
    local function confirm(b)
        if not f:IsShown() or b~=f.accept then return end
        if not confirmationValid(f) then return f:Hide() end
        local panel,action = f.panel,f.action
        f:Hide()
        panel:Send(action)
    end
    f.stop = ui.action(button(f,123,64,132,33,"Stop session",confirm),"destructive")
    f.advance = ui.action(button(f,123,64,132,33,"",confirm),"primary")
    function f:Refresh()
        if not confirmationValid(self) then return self:Hide() end
        local scope = self.action=="nextRun" and self.run or self.session.total
        fit(self.time,13,addon.PanelClock(scope.clock:Elapsed()))
    end
    local function outside()
        if f.owner and not f:IsMouseOver() and not f.owner:IsMouseOver() then f:Hide() end
    end
    f:SetScript("OnEvent",outside)
    f:SetScript("OnShow",function()
        f.listen = pcall(f.RegisterEvent,f,"GLOBAL_MOUSE_DOWN")
    end)
    f:SetScript("OnUpdate",function()
        if not confirmationValid(f) then return f:Hide() end
        if not f.listen and IsMouseButtonDown and
            (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) then outside() end
    end)
    function f:Reset()
        if self.listen then self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end
        if self.owner then self.owner.pendingFill:Hide() end
        if self.panel then self.panel.confirmation = nil end
        self.listen,self.panel,self.host,self.owner = nil,nil,nil,nil
        self.session,self.run,self.runClock = nil,nil,nil
    end
    f:SetScript("OnHide",f.Reset)
    return f
end

function Panel:Request(owner,action)
    local s = self.session
    if not self.dispatch or not s or s.state=="stopped" or not owner:IsVisible() then return end
    local stop = action=="stop"
    local key = stop and "confirmStop" or "confirmNextRun"
    if (self.options.layout or self.layout)[key]==false then return self:Send(action) end
    local f = ui.confirmation or newConfirmation()
    ui.confirmation = f
    -- A second click on the original control cancels. Only the separate
    -- action button on the card can accept, even on a double-click.
    local same = f.owner==owner
    f:Hide()
    if same then return end
    ui.hideTip()
    local run,n = s.current,#s.runs
    local title,detail,caption
    if stop then
        title,detail = "Stop session?", "End tracking and keep the result."
        if n>1 then detail = "All "..n.." runs will be saved." end
    elseif s:RunIsEmpty() then
        title,detail,caption = "Restart timer?", "Only the timer for Run "..run.index.." restarts.", "Restart timer"
    else
        title = run and "End Run "..run.index.."?" or "Start a run?"
        detail,caption = "This won't reset the dungeon.", "Start Run "..(n+1)
    end
    local color = stop and styles.destructive.text or mint
    f.rule:SetColorTexture(unpack(color))
    f.title:SetTextColor(unpack(color))
    fit(f.title,16,title)
    fit(f.detail,13,detail)
    if caption then fit(f.advance.caption,13,caption) end
    f.accept = stop and f.stop or f.advance
    f.stop:SetShown(stop)
    f.advance:SetShown(not stop)
    f.panel,f.host,f.owner,f.action = self,self.frame,owner,action
    f.horizontal = self.layout.mode=="bar"
    f.session,f.state,f.run,f.count = s,s.state,run,n
    f.runClock,f.empty = run and run.clock,s:RunIsEmpty()
    f.zone,f.expires = self.options.zone,GetTime()+8
    self.confirmation = f
    if not owner.pendingFill then
        owner.pendingFill = owner:CreateTexture(nil,"BACKGROUND")
        owner.pendingFill:SetAllPoints(owner)
        owner.pendingFill:SetColorTexture(color[1],color[2],color[3],.16)
    end
    owner.pendingFill:Show()
    if not dock(f,268,110) then return f:Reset() end
    f:Refresh()
end

function ui.withIcon(b, symbol, color)
    local w,h = b:GetWidth(),b:GetHeight()
    b.symbol = icon(b,symbol,10,(h-16)/2,16,color)
    place(b.caption,b,33,0,w-37,h)
    b.caption:SetJustifyH("LEFT")
    fit(b.caption,13,b.caption:GetText() or "")
    return b
end

function ui.tab(b)
    local w, h = b:GetWidth(), b:GetHeight()
    local fill = rect(b, 1, 0, w-2, h, selected)
    b.underline = rect(b, 1, h-2, w-2, 2, mint, "BORDER")
    function b:Select(active)
        fill:SetShown(active)
        self.underline:SetShown(active)
        self.caption:SetTextColor(unpack(active and mint or muted))
    end
    b:Select(false)
    return b
end

function ui.option(b, centered)
    local w, h = b:GetWidth(), b:GetHeight()
    local x, y = centered and (w-16)/2 or 9, (h-16)/2
    rect(b, 1, 1, w-2, h-2, idle)
    b.fill = rect(b, 1, 1, w-2, h-2, selected, "BORDER")
    local border = { .33, .36, .39 }
    b.boxEdge,b.boxFill = framed(b,x,y,16,16,border,idle,"ARTWORK","ARTWORK")
    b.check = icon(b, "check", x, y, 16, mint)
    if not centered then
        place(b.caption, b, 33, 0, w-36, h)
        b.caption:SetJustifyH("LEFT")
    end
    function b:Select(active)
        self.fill:SetShown(active)
        self.boxFill:SetColorTexture(unpack(active and selected or idle))
        self.check:SetShown(active)
        self.caption:SetTextColor(unpack(active and mint or muted))
    end
    b:Select(false)
    return b
end

ui.highlights = {
    legendary = { priority=6, color={1,.50,0} },
    epic      = { priority=5, color={.79,.44,1} },
    valuable  = { priority=4, color={1,.75,.32} },
    rare      = { priority=3, color={.27,.64,1} },
    milestone = { priority=2, color={1,.83,.43} },
    fastest   = { priority=1, color=mint },
}

-- Match alpha at adjacent stops so the light falls off continuously. Keep
-- the single bright top line separate for the reduced effect.
local captionWidth,captionHeight,captionGap = 228,32,8
local function makeHalo(host)
    local f = CreateFrame("Frame",nil,host)
    f:Hide()
    f:SetAllPoints(host)
    f:EnableMouse(false)
    f.strips = {}
    local function strip(a,b,x,y,dx,dy,w,h,axis,low,high)
        local t = f:CreateTexture(nil,"OVERLAY")
        t:SetSize(w,h)
        t:SetPoint(a,f,a,x,y)
        t:SetPoint(b,f,b,dx,dy)
        t:SetColorTexture(1,1,1)
        if axis and t.SetGradient and CreateColor then
            t.axis,t.low,t.high = axis,low,high
        elseif axis then
            t:SetAlpha((low+high)/2)
        end
        f.strips[#f.strips+1] = t
    end
    strip("TOPLEFT","TOPRIGHT",0,1,0,1,1,3)
    strip("BOTTOMLEFT","BOTTOMRIGHT",0,-1,0,-1,1,1)
    strip("TOPLEFT","BOTTOMLEFT",-1,1,-1,-1,1,1)
    strip("TOPRIGHT","BOTTOMRIGHT",1,1,1,-1,1,1)
    local inner,near = 1,.78
    for _,stop in ipairs({{3,.40},{6,.17},{10,.055},{16,0}}) do
        local d,far = unpack(stop)
        local width = d-inner
        strip("TOPLEFT","TOPRIGHT",-inner,d,inner,d,1,width,"VERTICAL",near,far)
        strip("BOTTOMLEFT","BOTTOMRIGHT",-inner,-d,inner,-d,1,width,"VERTICAL",far,near)
        strip("TOPLEFT","BOTTOMLEFT",-d,d,-d,-d,width,1,"HORIZONTAL",far,near)
        strip("TOPRIGHT","BOTTOMRIGHT",d,d,d,-d,width,1,"HORIZONTAL",near,far)
        inner,near = d,far
    end
    f.banner = CreateFrame("Frame",nil,f)
    f.banner:SetSize(captionWidth,captionHeight)
    f.border = framed(f.banner,0,0,captionWidth,captionHeight,mint,surface)
    f.text = label(f.banner,10,0,captionWidth-20,captionHeight,16,"CENTER","",mint,true)
    f:SetScript("OnHide",function(self) self:SetScript("OnUpdate",nil) end)
    return f
end

local function stopColor(spec,alpha)
    spec.stops = spec.stops or {}
    if not spec.stops[alpha] then
        local r,g,b = unpack(spec.color)
        spec.stops[alpha] = CreateColor(r,g,b,alpha)
    end
    return spec.stops[alpha]
end

-- The sample has reserved space above it. For live layouts, measure the
-- viewport in the tracker's own units so anchors and margins use one scale.
local function positionCaption(f)
    local banner = f.banner
    local above,dx,gap = true,0,captionGap
    if f.liveCaption then
        local host = f:GetParent()
        local x,y = host:GetCenter()
        if not x or not y then banner:Hide() return end
        local ratio = UIParent:GetEffectiveScale()/host:GetEffectiveScale()
        local w,h = UIParent:GetWidth()*ratio,UIParent:GetHeight()*ratio
        if w<captionWidth or h<captionHeight then banner:Hide() return end
        local half = host:GetHeight()/2
        local top,bottom = h-y-half,y-half
        -- The roomier side faces the screen centre. Prefer above on a tie.
        above = top>=bottom
        -- If neither side fits, give up the gap first, then overlap only
        -- as much of the tracker as needed to keep the caption on screen.
        gap = math.min(captionGap,math.max(top,bottom)-captionHeight)
        local margin = captionWidth/2
        dx = math.max(margin,math.min(x,w-margin))-x
    end
    if banner.above~=above or banner.dx~=dx or banner.gap~=gap then
        banner.above,banner.dx,banner.gap = above,dx,gap
        banner:ClearAllPoints()
        banner:SetPoint(above and "BOTTOM" or "TOP",f,above and "TOP" or "BOTTOM",dx,above and gap or -gap)
    end
    if not banner:IsShown() then banner:Show() end
end

local function fadeHighlight(f)
    local t = (GetTime()-f.started)/f.duration
    if t >= 1 then f:Hide() return end
    if f.liveCaption then positionCaption(f) end
    local opacity = math.min(1,t/.12,(1-t)/.55)
    f:SetAlpha(f.strength*opacity*opacity*(3-2*opacity))
end

function Panel:ClearHighlight()
    if self.frame.halo then self.frame.halo:Hide() end
    if self.onHighlightCleared then self.onHighlightCleared() end
end

function Panel:Highlight(key,value,opts,sample)
    local host,spec = self.frame,ui.highlights[key]
    if not spec or not host:IsVisible() or (self.tools and self.tools.original) then return end
    local f = host.halo or makeHalo(host)
    host.halo = f
    if not sample and f:IsShown() and GetTime()-f.started < f.duration
        and spec.priority <= ui.highlights[f.event].priority then return end
    f.event,f.started,f.duration,f.strength = key,GetTime(),opts.duration,opts.intensity/100
    for i,strip in ipairs(f.strips) do
        strip:SetShown(i==1 or not opts.edge)
        if strip.axis then
            strip:SetGradient(strip.axis,stopColor(spec,strip.low),stopColor(spec,strip.high))
        else
            strip:SetVertexColor(unpack(spec.color))
        end
    end
    local text
    if key=="milestone" then text = addon.GroupedNumber(value).."g earned this session"
    elseif key=="fastest" then text = "Fastest run   ·   "..addon.PanelClock(value) end
    f.liveCaption = text~=nil and not sample
    if text then
        positionCaption(f)
        f.border:SetColorTexture(unpack(spec.color))
        f.text:SetTextColor(unpack(spec.color))
        fit(f.text,16,text)
    else
        f.banner:Hide()
    end
    f:SetAlpha(0)
    f:SetScript("OnUpdate",fadeHighlight)
    f:Show()
end

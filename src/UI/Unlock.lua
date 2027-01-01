local _, addon = ...
local ui = addon.Graphite
local rect, label, button, place = ui.rect, ui.label, ui.button, ui.place
local mint, muted = ui.mint, ui.muted
local modes = { "panel", "compact", "bar" }
local limits = { panel={300, 480}, compact={250, 400}, feed={220,520} }
local W, H = 288, 342
local Tools = {}
Tools.__index = Tools

local function clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end

local function round(v)
    return math.floor(v + .5)
end

local function valid(v, lo, hi)
    return v == nil or (type(v) == "number" and v >= lo and v <= hi)
end

function addon.ValidGeometry(layout)
    if layout.grid ~= nil and type(layout.grid) ~= "boolean" then return false end
    if layout.snap ~= nil and type(layout.snap) ~= "boolean" then return false end
    if layout.geometry == nil then return true end
    if type(layout.geometry) ~= "table" then return false end
    for _, mode in ipairs(modes) do
        local g, range = layout.geometry[mode], limits[mode]
        if g ~= nil then
            if type(g) ~= "table" or not valid(g.scale,70,140) or not valid(g.opacity,0,100) then return false end
            if range and not valid(g.width,range[1],range[2]) then return false end
        end
    end
    return true
end

-- The working layout stays separate from SavedVariables, even across a reload.
local function copy(t, seen)
    if type(t) ~= "table" then return t end
    seen = seen or {}
    if seen[t] then return seen[t] end
    local out = {}
    seen[t] = out
    for k, v in pairs(t) do out[k] = copy(v, seen) end
    return out
end

ui.copyLayout = copy

local function target(p)
    if p.tools.editingFeed then return p.feed.frame,"feed",addon.FeedOptions(p.layout) end
    return p.frame,p.layout.mode,(p.layout.geometry or {})[p.layout.mode] or {}
end

local function center(p)
    local f = target(p)
    local x, y = f:GetCenter()
    local cx, cy = p.parent:GetCenter()
    local scale = f:GetScale()
    return x * scale - cx, y * scale - cy
end

local function move(p, x, y)
    local f = target(p)
    local scale = f:GetScale()
    local dx = math.max(0, (p.parent:GetWidth()/scale - f:GetWidth())/2)
    local dy = math.max(0, (p.parent:GetHeight()/scale - f:GetHeight())/2)
    local pos = { x=clamp(x/scale, -dx, dx), y=clamp(y/scale, -dy, dy) }
    if p.tools.editingFeed then
        p.layout.feed = p.layout.feed or {}
        p.layout.feed.x,p.layout.feed.y = pos.x,pos.y
    else
        p.layout[p.layout.mode] = pos
    end
    f:ClearAllPoints()
    f:SetPoint("CENTER", p.parent, "CENTER", pos.x, pos.y)
end

function Tools:Checkpoint()
    local stack = self.history
    if #stack >= 40 then table.remove(stack, 1) end
    stack[#stack+1] = {layout=copy(self.p.layout),feed=self.editingFeed}
end

function Tools:Select(mode)
    local p = self.p
    if mode=="feed" then
        if p.bar then p.bar:Close() end
        self.editingFeed = true
        p.feed:Edit(p.layout)
        self:Refresh()
        return
    end
    if self.editingFeed then p.feed:CloseEditor() end
    self.editingFeed = false
    if p.bar then
        p.bar:Close()
        p.bar.cfg = p.layout.segments or ui.barDefaults()
        if mode == "bar" then p.layout.segments = p.bar.cfg end
    end
    p:SetLayout(mode)
    self:Refresh()
end

function Tools:Finish(save)
    local p, db = self.p, self.original
    self.cover:SetScript("OnUpdate", nil)
    self.box:SetScript("OnUpdate", nil)
    self.sliding = nil
    self.cover:Hide()
    self.box:Hide()
    self.grid:Hide()
    if save then
        for _, name in ipairs({ "mode", "panel", "compact", "bar", "geometry", "segments", "snap", "grid", "feed" }) do
            db[name] = p.layout[name]
        end
    end
    local stayHidden = not self.wasShown and (not save or self.editingFeed)
    p.layout = db
    self:Select(db.mode)
    if save and not stayHidden then db.hidden = nil end
    if stayHidden then p.frame:Hide() end
    self.original, self.history = nil, nil
end

function Tools:Adjust(key, value)
    local p = self.p
    local layout = p.layout
    local f,mode = target(p)
    local x, y = center(p)
    if key == "width" and mode == "bar" then
        p.bar:Arrange(value)
    else
        local range = limits[mode]
        local g
        if mode=="feed" then
            layout.feed = layout.feed or {}
            g = layout.feed
        else
            layout.geometry = layout.geometry or {}
            g = layout.geometry[mode] or {}
            layout.geometry[mode] = g
        end
        if key == "width" then g.width = clamp(round(value), range[1], range[2])
        elseif key == "scale" then g.scale = clamp(value,70,140)
        else g.opacity = clamp(value,0,100) end
        if mode=="feed" then p.feed:Edit(layout) else p:ApplyGeometry() end
        if key == "scale" and layout[mode] then move(p, x, y) end
    end
    self:Refresh()
end

function Tools:Drag(resize)
    local p = self.p
    local x, y = center(p)
    local startX, startY = GetCursorPosition()
    local f, scale = target(p), p.parent:GetEffectiveScale()
    local width = f:GetWidth()
    self:Checkpoint()
    self.cover:SetScript("OnUpdate", function()
        local mx, my = GetCursorPosition()
        local dx, dy = (mx-startX)/scale, (my-startY)/scale
        local function snap(v) return p.layout.snap and round(v/10)*10 or round(v) end
        if resize then
            local w = snap(width + dx/f:GetScale())
            if w == f:GetWidth() then return end
            self:Adjust("width", w)
            move(p, x + (f:GetWidth()-width)*f:GetScale()/2, y)
        else
            move(p, snap(x+dx), snap(y+dy))
        end
        self:Refresh()
    end)
end

function Tools:Grid()
    local grid, parent = self.grid, self.p.parent
    grid:SetShown(self.p.layout.grid == true)
    if not grid:IsShown() then return end
    local w, h = parent:GetWidth(), parent:GetHeight()
    if grid.w == w and grid.h == h then return end
    grid.w, grid.h = w, h
    local n = 0
    local function line(x, y, width, height, axis)
        n = n+1
        grid.lines[n] = grid.lines[n] or rect(grid,0,0,1,1,mint)
        local texture = grid.lines[n]
        place(texture, grid, x, y, width, height)
        texture:SetAlpha(axis and .55 or .15)
        texture:Show()
    end
    for i=-math.floor(w/100), math.floor(w/100) do line(w/2+i*50,0,1,h,i==0) end
    for i=-math.floor(h/100), math.floor(h/100) do line(0,h/2+i*50,w,1,i==0) end
    for i=n+1,#grid.lines do grid.lines[i]:Hide() end
end

function Tools:Refresh()
    if not self.box:IsShown() then return end
    local p, box = self.p, self.box
    local layout = p.layout
    local f,mode,g = target(p)
    local x, y = center(p)
    local w, h = f:GetWidth()*f:GetScale(), f:GetHeight()*f:GetScale()
    local sw, sh = p.parent:GetWidth(), p.parent:GetHeight()
    local left, top = (sw-w)/2+x, (sh-h)/2-y
    local tx, ty = left, top
    if mode ~= "bar" and left+w+W+18 <= sw then tx = left+w+12
    elseif mode ~= "bar" and left >= W+18 then tx = left-W-12
    elseif top+h+H+18 <= sh then tx, ty = left+(w-W)/2, top+h+12
    elseif top >= H+18 then tx, ty = left+(w-W)/2, top-H-12
    elseif left >= W+18 then tx = left-W-12
    else tx = left+w+12 end
    if not self.sliding then
        place(box, p.parent, clamp(tx,6,sw-W-6),clamp(ty,6,sh-H-6),W,H)
    end
    self.cover:ClearAllPoints()
    self.cover:SetPoint("CENTER", f, "CENTER", 0, 0)
    self.cover:SetSize(w,h)
    place(self.grip, self.cover, w-24, h-24, 24, 24)
    self.position:SetText(("X  %d     Y  %d"):format(round(x), round(y)))
    for _, name in ipairs({"panel","compact","bar","feed"}) do
        self[name]:Select(mode == name)
    end
    for key, slider in pairs(self.sliders) do
        local low, high, value = slider.low, slider.high, g[key] or 100
        if key == "width" then
            local range = limits[mode]
            low, high, value = range and range[1] or p.bar.minWidth,
                range and range[2] or math.floor(sw/f:GetScale()), f:GetWidth()
        end
        slider.low, slider.high = low, high
        local ratio = clamp((value-low)/math.max(1,high-low),0,1)
        place(slider.fill,slider,0,8,math.max(1,108*ratio),2)
        place(slider.knob, slider, round(104*ratio), 4, 4, 10)
    end
    self.width:SetText(tostring(round(f:GetWidth())))
    self.scale:SetText((g.scale or 100).."%")
    self.opacity:SetText((g.opacity or 100).."%")
    self.gridButton:Select(layout.grid == true)
    self.snapButton:Select(layout.snap == true)
    self.undo:SetEnabled(#self.history > 0)
    self:Grid()
end

local function createTools(p)
    local self = setmetatable({ p=p }, Tools)
    local function frame(strata)
        local f = CreateFrame("Frame", nil, p.parent)
        f:Hide()
        f:SetFrameStrata(strata)
        return f
    end
    local grid = frame("BACKGROUND")
    self.grid, grid.lines = grid, {}
    grid:SetAllPoints(p.parent)
    local cover = frame("DIALOG")
    self.cover = cover
    self.grip = button(cover,0,0,24,24,"",function() end)
    for i=1,3 do
        rect(self.grip, 18-i*4, 17, 2, 2, mint)
        for j=1,3-i do rect(self.grip,18-i*4,17-j*4,2,2,mint) end
    end
    for _, handle in ipairs({cover, self.grip}) do
        handle:EnableMouse(true)
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", function(owner) self:Drag(owner == self.grip) end)
        handle:SetScript("OnDragStop", function() cover:SetScript("OnUpdate", nil) end)
    end
    local box = frame("FULLSCREEN_DIALOG")
    self.box = box
    box:EnableMouse(true)
    box:SetClampedToScreen(true)
    ui.framed(box,0,0,W,H,{.26,.28,.31},ui.surface)
    rect(box,0,0,W,2,mint,"ARTWORK")
    ui.icon(box,"mark",12,13,16)
    label(box,34,8,100,26,15,"LEFT","Unlock Mode",nil,true)
    self.position = label(box,131,8,142,26,12,"RIGHT","",muted)
    for i, mode in ipairs({"panel","compact","bar","feed"}) do
        self[mode] = button(box,12+(i-1)*66,39,66,28,mode:gsub("^%l",string.upper), function()
            if (self.editingFeed and "feed" or p.layout.mode) == mode then return end
            self:Checkpoint()
            self:Select(mode)
        end)
        ui.tab(self[mode])
    end
    self.sliders = {}
    local function control(key, title, y, step, low, high)
        label(box,16,y-2,112,18,12,"LEFT",title)
        local slider = button(box,16,y+14,108,18,"",function() end)
        self.sliders[key] = slider
        slider.low, slider.high = low, high
        rect(slider,0,8,108,2,ui.bar)
        slider.fill = rect(slider,0,8,1,2,mint,"ARTWORK")
        slider.knob = rect(slider,0,4,4,10,mint,"OVERLAY")
        local function stop()
            box:SetScript("OnUpdate",nil)
            self.sliding = nil
            self:Refresh()
        end
        slider:SetScript("OnMouseDown", function(_, mouse)
            if mouse ~= "LeftButton" then return end
            self:Checkpoint()
            self.sliding = true
            local start = slider:GetLeft()
            local last
            local function update()
                if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then stop() return end
                local ratio = clamp((GetCursorPosition()/slider:GetEffectiveScale()-start)/108,0,1)
                local value = round(slider.low + ratio*(slider.high-slider.low))
                if last ~= value then
                    last = value
                    self:Adjust(key,value)
                end
            end
            box:SetScript("OnUpdate",update)
            update()
        end)
        slider:SetScript("OnMouseUp",stop)
        self[key] = label(box,164,y,68,30,14,"CENTER","",mint,true)
        local function change(dir)
            self:Checkpoint()
            local f,_,g = target(p)
            local value = key=="width" and f:GetWidth() or g[key] or 100
            self:Adjust(key,value+step*dir)
        end
        self[key.."Less"] = button(box,126,y,36,30,"-",function() change(-1) end)
        self[key.."More"] = button(box,234,y,36,30,"+",function() change(1) end)
    end
    control("width","Width",74,10)
    control("scale","Scale",106,5,70,140)
    control("opacity","Background",138,5,0,100)
    rect(box,14,174,260,1,ui.bar,"ARTWORK")
    label(box,16,182,72,28,12,"LEFT","Nudge",muted)
    local function nudge(name, index, dx, dy)
        self[name] = button(box,82+index*48,182,48,28,name,function()
            self:Checkpoint()
            local x, y = center(p)
            move(p,x+dx,y+dy)
            self:Refresh()
        end)
    end
    nudge("Left",0,-1,0)
    nudge("Up",1,0,1)
    nudge("Down",2,0,-1)
    nudge("Right",3,1,0)
    local function toggle(key)
        self:Checkpoint()
        p.layout[key] = not p.layout[key]
        self:Refresh()
    end
    self.gridButton = button(box,12,214,129,28,"",function() toggle("grid") end)
    self.snapButton = button(box,147,214,129,28,"",function() toggle("snap") end)
    self.undo = button(box,12,249,129,30,"Undo",function()
        if #self.history == 0 then return end
        local last = table.remove(self.history)
        p.layout = last.layout
        self:Select(last.feed and "feed" or p.layout.mode)
    end)
    self.reset = button(box,147,249,129,30,"Reset layout",function()
        self:Checkpoint()
        local layout = p.layout
        if self.editingFeed then
            for _,key in ipairs({"x","y","width","opacity","scale"}) do
                if layout.feed then layout.feed[key] = nil end
            end
            self:Select("feed")
            return
        end
        local mode = layout.mode
        layout[mode] = nil
        if layout.geometry then layout.geometry[mode] = nil end
        if mode == "bar" then layout.segments.width = nil end
        self:Select(mode)
    end)
    ui.option(self.gridButton)
    ui.option(self.snapButton)
    self.gridButton.caption:SetText("Grid")
    self.snapButton.caption:SetText("Snap 10")
    ui.action(self.undo)
    ui.action(self.reset)
    self.save = button(box,12,291,129,36,"Save",function() self:Finish(true) end)
    ui.action(self.save,"primary")
    self.cancel = button(box,147,291,129,36,"Cancel",function() self:Finish(false) end)
    ui.action(self.cancel)
    return self
end

function addon.Unlock(p,feed)
    if not p.tools then p.tools = createTools(p) end
    local t = p.tools
    if t.original then return end
    if p.feed then p.feed:NativeExit() end
    local _,locked = addon.FeedOptions(p.layout)
    t.feed:SetEnabled(not locked and p.feed~=nil)
    t.original, t.wasShown, t.history = p.layout, p.frame:IsShown(), {}
    p.layout = copy(p.layout)
    t.box:Show()
    t.cover:Show()
    t:Select(feed and not locked and p.feed and "feed" or p.layout.mode)
end

local _, addon = ...
local ui = addon.Graphite
local rect, label, button, place = ui.rect, ui.label, ui.button, ui.place
local mint, muted = ui.mint, ui.muted
local modes = { "panel", "compact", "bar", "companion" }
local limits = { panel={300, 480}, compact={250, 400}, feed={220,520}, companion={240,420} }
local W = 288
local targets = {"panel","compact","bar","feed","companion"}
local titles = {panel="Panel",compact="Compact",bar="Bar",feed="Loot Feed",companion="Route"}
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
    if addon.ValidCompanion and not addon.ValidCompanion(layout) then return false end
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

local function center(f)
    local x,y = f:GetCenter()
    local cx,cy = UIParent:GetCenter()
    local scale = f:GetScale()
    if not x or not y then return 0,0 end
    return x*scale-cx,y*scale-cy
end

local function move(t,x,y)
    local f,mode,layout = t.frames[t.mode],t.mode,t.work
    local scale = f:GetScale()
    local dx = math.max(0,(UIParent:GetWidth()/scale-f:GetWidth())/2)
    local dy = math.max(0,(UIParent:GetHeight()/scale-f:GetHeight())/2)
    x,y = clamp(x/scale,-dx,dx),clamp(y/scale,-dy,dy)
    layout[mode] = layout[mode] or {}
    if mode=="companion" then
        layout.companion.follow=nil
        layout.companion.height=f:GetHeight()
    end
    layout[mode].x,layout[mode].y = x,y
    f:ClearAllPoints()
    f:SetPoint("CENTER",UIParent,"CENTER",x,y)
end

function Tools:Checkpoint()
    local stack = self.history
    if #stack >= 40 then table.remove(stack,1) end
    stack[#stack+1] = {layout=copy(self.work),mode=self.mode}
end

-- One isolated sample drives all three tracker views. Nothing here changes
-- the live panel's session, active mode, visibility preference or run selection.
function Tools:Render(mode)
    local v,f,layout = self.preview,self.frames[mode],self.work
    if mode=="companion" then
        return f:Sample(layout,self.frames[layout.mode],self.sampleDone,self.sampleButtons)
    end
    if mode=="feed" then
        if not self.feedLocked then self.p.feed:Edit(layout) end
        return
    end
    v.layout = {mode=mode,geometry=layout.geometry,[mode]=layout[mode]}
    v.frame = f
    v.closed = layout.collapsed
    v.bar.cfg = layout.segments or ui.barDefaults()
    f:Show()
    if mode=="panel" then v:SetRows(layout.lootRows or self.p.count) end
    v:ApplyGeometry()
    -- Both unplaced tracker layouts normally share the right anchor.
    -- Separate their samples until a position is explicitly chosen.
    if mode~="bar" and not layout[mode] and mode~=self.original.mode
        and (mode=="compact" or self.original.mode=="compact") then
        f:ClearAllPoints()
        f:SetPoint("LEFT",UIParent,"LEFT",64,0)
    end
end

function Tools:RenderAll()
    for _,mode in ipairs(targets) do self:Render(mode) end
end

-- Animate preview roots independently of row fades, background settings and drag scripts.
local function fadeStep(t,dt)
    local running = false
    for _,mode in ipairs(targets) do
        local c = t.covers[mode]
        if c.elapsed then
            c.elapsed = c.elapsed+dt
            local u = math.min(1,c.elapsed/.15)
            local mix = u*u*(3-2*u)
            c.contentAlpha = c.fromContent+(c.toContent-c.fromContent)*mix
            c.chromeAlpha = c.fromChrome+(c.toChrome-c.fromChrome)*mix
            t.frames[mode]:SetAlpha(c.contentAlpha)
            c:SetAlpha(c.chromeAlpha)
            if u==1 then c.elapsed=nil else running=true end
        end
    end
    if not running then t.box:SetScript("OnUpdate",nil) end
end

function Tools:Focus()
    if not self.original then return end
    local focused = self.dragging or self.editor:IsShown()
    for _,mode in ipairs(targets) do
        local c = self.covers[mode]
        local selected = focused and mode==self.mode
        c.emphasis:SetShown(selected)
        if mode~="feed" or not self.feedLocked then
            local dim = focused and not selected
            local hover = dim and not self.dragging and c.hover
            local content = hover and .75 or dim and .3 or 1
            local chrome = hover and .75 or dim and .5 or 1
            if content~=c.toContent or chrome~=c.toChrome then
                c.fromContent,c.fromChrome = c.contentAlpha,c.chromeAlpha
                c.toContent,c.toChrome,c.elapsed = content,chrome,0
                self.box:SetScript("OnUpdate",self.fade)
            end
        end
    end
end

function Tools:Select(mode,open)
    if mode=="feed" and self.feedLocked then return end
    self.mode = mode
    self.cover = self.covers[mode]
    self.grip = self.cover.grip
    self.editor:SetShown(open==true)
    self:Refresh()
    self:Focus()
end

function Tools:Finish(save)
    local p,db = self.p,self.original
    if not db then return end
    self.original = nil
    self.dragging = nil
    self.box:SetScript("OnUpdate",nil)
    self.sliding = nil
    self.editor:Hide()
    self.box:Hide()
    self.grid:Hide()
    for _,mode in ipairs(targets) do
        local cover = self.covers[mode]
        cover:SetScript("OnUpdate",nil)
        cover.hover,cover.elapsed = nil,nil
        cover.contentAlpha,cover.chromeAlpha,cover.toContent,cover.toChrome = 1,1,1,1
        cover:SetAlpha(1)
        if mode~="feed" or not self.feedLocked then self.frames[mode]:SetAlpha(1) end
        cover:Hide()
        if mode~="feed" then self.frames[mode]:Hide() end
    end
    if not self.feedLocked then
        p.feed:CloseEditor()
        p.feed.frame:SetFrameStrata("HIGH")
    end
    if save then
        for _,name in ipairs({"panel","compact","bar","companion","companionMode","geometry","segments","snap","grid","feed","lootRows","collapsed"}) do
            db[name] = self.work[name]
        end
        if p.bar then p.bar.cfg = db.segments or ui.barDefaults() end
        p.closed = db.collapsed
        p:SetRows(db.lootRows or p.count)
        p:ApplyGeometry()
    end
    p.frame:SetShown(self.wasShown)
    self.history,self.work = nil,nil
end

function Tools:Options()
    local layout = self.work
    if self.mode=="feed" then return addon.FeedOptions(layout) end
    return (layout.geometry or {})[self.mode] or {}
end

function Tools:Adjust(key,value)
    local mode,layout = self.mode,self.work
    local f = self.frames[mode]
    local x,y = center(f)
    if mode=="bar" and key=="width" then
        layout.segments = layout.segments or ui.barDefaults()
        layout.segments.width = clamp(round(value),self.preview.bar.minWidth,
            math.max(240,math.floor(UIParent:GetWidth()/f:GetScale())))
    else
        local g
        if mode=="feed" then
            layout.feed = layout.feed or {}
            g = layout.feed
        else
            layout.geometry = layout.geometry or {}
            layout.geometry[mode] = layout.geometry[mode] or {}
            g = layout.geometry[mode]
        end
        if key=="width" then g.width = clamp(round(value),unpack(limits[mode]))
        elseif key=="scale" then g.scale = clamp(value,70,140)
        else g.opacity = clamp(value,0,100) end
    end
    self:Render(mode)
    if key=="scale" and layout[mode] and not (mode=="companion" and layout.companion.follow) then
        move(self,x,y)
    end
    self:Refresh()
end

function Tools:Drag(mode,resize)
    self.dragging = true
    self.reopen = resize or self.editor:IsShown()
    self:Select(mode,false)
    local cover,f = self.cover,self.frames[mode]
    local x,y = center(f)
    local startX,startY = GetCursorPosition()
    local width,scale = f:GetWidth(),UIParent:GetEffectiveScale()
    self:Checkpoint()
    cover:SetScript("OnUpdate",function()
        local mx,my = GetCursorPosition()
        local dx,dy = (mx-startX)/scale,(my-startY)/scale
        local function snap(v) return self.work.snap and round(v/10)*10 or round(v) end
        if resize then
            local w = snap(width+dx/f:GetScale())
            if w==f:GetWidth() then return end
            self:Adjust("width",w)
            if mode~="companion" or not addon.CompanionFollows(self.work) then
                move(self,x+(f:GetWidth()-width)*f:GetScale()/2,y)
            end
        else
            move(self,snap(x+dx),snap(y+dy))
        end
        self:Refresh()
    end)
end

function Tools:Grid()
    local grid, parent = self.grid, self.p.parent
    grid:SetShown(self.work.grid == true)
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

local function attach(t,mode)
    local f,cover = t.frames[mode],t.covers[mode]
    local active = t.original.mode==mode
    local selected = mode==t.mode
    local scale = f:GetScale()
    local w,h = f:GetWidth()*scale,f:GetHeight()*scale
    local _,y = center(f)
    local above = UIParent:GetHeight()/2-y-h/2>=26
    if cover.selected~=selected then
        cover.selected = selected
        f:SetFrameStrata(selected and "FULLSCREEN" or "DIALOG")
        if cover.SetFrameLevel then cover:SetFrameLevel(selected and 25 or 10) end
    end
    cover:ClearAllPoints()
    cover:SetPoint("CENTER",f,"CENTER",0,0)
    cover:SetSize(w,h)
    cover.outline(w,h)
    cover.emphasis.outline(w-2,h-2)
    place(cover.emphasis.top,cover.emphasis,0,0,w-2,1)
    place(cover.top,cover,0,0,w,1)
    place(cover.grip,cover,w-24,h-24,24,24)
    place(cover.tag,cover,0,above and -23 or h,math.min(w,140),23)
    cover.tag.caption:SetText(titles[mode]..(mode=="companion" and "   ·   SAMPLE" or active and "   ·   ACTIVE" or ""))
    if mode=="companion" then
        cover.pair:SetShown(f.pair:IsShown())
        place(cover.layout,cover,w-44*scale,0,44*scale,36*scale)
    end
    cover.tag:Select(selected)
    cover:Show()
end

local function bounds(f)
    local x,y = center(f)
    local w,h = f:GetWidth()*f:GetScale(),f:GetHeight()*f:GetScale()
    local left,top = UIParent:GetWidth()/2+x-w/2,UIParent:GetHeight()/2-y-h/2
    return {left=left,top=top,right=left+w,bottom=top+h}
end

local function sampleBounds(f)
    local b = bounds(f)
    if b.top>=26 then b.top=b.top-23 else b.bottom=b.bottom+23 end
    return b
end

local function placeEditor(t)
    local sw,sh = UIParent:GetWidth(),UIParent:GetHeight()
    local height = t.editor:GetHeight()
    local toolbar = bounds(t.box)
    local target,others = nil,{}
    for _,mode in ipairs(targets) do
        if t.covers[mode]:IsShown() then
            local b = sampleBounds(t.frames[mode])
            if mode==t.mode then target=b else others[#others+1]=b end
        end
    end
    local cx,cy = (target.left+target.right-W)/2,(target.top+target.bottom-height)/2
    local best
    -- Keep the toolbar accessible, then protect the selection. Prefer covering
    -- fewer neighbours, breaking ties by area and distance from the selection.
    local function consider(x,y)
        x,y = clamp(x,6,sw-W-6),clamp(y,6,sh-height-6)
        local function overlap(b)
            return math.max(0,math.min(x+W,b.right)-math.max(x,b.left))
                *math.max(0,math.min(y+height,b.bottom)-math.max(y,b.top))
        end
        local count,area = 0,0
        for _,b in ipairs(others) do
            local a = overlap(b)
            if a>0 then count,area=count+1,area+a end
        end
        local score = {overlap(toolbar),overlap(target),count,area,math.abs(x-cx)+math.abs(y-cy)}
        if best then
            for i,v in ipairs(score) do
                if v>best[i] then return end
                if v<best[i] then break end
                if i==#score then return end
            end
        end
        best = score
        best.x,best.y = x,y
    end
    for _,x in ipairs({target.right+12,target.left-W-12}) do
        consider(x,cy)
        if toolbar.bottom+8>cy and toolbar.bottom+8<target.bottom then consider(x,toolbar.bottom+8) end
        if toolbar.top-8<cy+height and toolbar.top-8>target.top then consider(x,toolbar.top-height-8) end
    end
    for _,y in ipairs({target.bottom+12,target.top-height-12}) do
        consider(cx,y)
        -- A neighbouring preview can cover the space above or below the
        -- selection. Try sliding the editor just clear of that preview.
        for _,b in ipairs(others) do
            consider(b.left-W-8,y)
            consider(b.right+8,y)
        end
        if toolbar.left-8<cx+W and toolbar.left-8>target.left then consider(toolbar.left-W-8,y) end
        if toolbar.right+8>cx and toolbar.right+8<target.right then consider(toolbar.right+8,y) end
    end
    place(t.editor,UIParent,best.x,best.y,W,height)
end

function Tools:Refresh()
    if not self.original then return end
    local mode,layout = self.mode,self.work
    -- Re-evaluate the default side when the active tracker crosses the screen.
    if mode==layout.mode and not layout.companion and not self.dragging then
        self:Render("companion")
    end
    local f,g = self.frames[mode],self:Options()
    local x,y = center(f)
    local sw = UIParent:GetWidth()
    for _,name in ipairs(targets) do
        self[name]:Select(name==mode)
        if name~="feed" or not self.feedLocked then attach(self,name) end
    end
    self.position:SetText(("X %d   Y %d"):format(round(x),round(y)))
    self.title:SetText(titles[mode])
    local height = ({panel=327,compact=253,bar=290,feed=401,companion=425})[mode]
    self.editor:SetSize(W,height)
    place(self.fill,self.editor,0,0,W,height)
    self.border(W,height)
    self.extraRows:SetShown(mode=="feed" or mode=="panel")
    self.durationBox:SetShown(mode=="feed")
    self.pairs:SetShown(mode~="compact")
    self.routeControls:SetShown(mode=="companion")
    self.feedButtons:SetShown(mode=="feed")
    place(self.reset,self.editor,12,height-42,129,30)
    place(self.resetWide,self.editor,12,height-42,264,30)
    self.reset:SetShown(mode=="feed")
    self.resetWide:SetShown(mode~="feed")
    if mode=="companion" then
        self.pairA.caption:SetText("Split list")
        self.pairB.caption:SetText("Next boss")
        self.pairA:Select(layout.companionMode==nil)
        self.pairB:Select(layout.companionMode=="next")
        self.follow.caption:SetText("Follow tracker  ·  "..titles[layout.mode])
        self.follow:Select(addon.CompanionFollows(layout))
        local count=#f.route.steps
        self.sampleProgress:SetText("Sample  "..self.sampleDone.." / "..count)
        self.previousStep:SetEnabled(self.sampleDone>0)
        self.nextStep:SetEnabled(self.sampleDone<count)
        self.previewButtons:Select(self.sampleButtons)
        self.previewButtons:SetEnabled(self.sampleDone<count)
        self.previewButtons:SetAlpha(self.sampleDone<count and 1 or .45)
    elseif mode=="panel" then
        self.rowAmount:SetText(tostring(layout.lootRows or self.p.count))
        self.rowsLess:SetEnabled((layout.lootRows or self.p.count)>1)
        self.rowsMore:SetEnabled((layout.lootRows or self.p.count)<12)
        self.pairA.caption:SetText("Show loot")
        self.pairB.caption:SetText("Hide loot")
        self.pairA:Select(not layout.collapsed)
        self.pairB:Select(layout.collapsed==true)
    elseif mode=="bar" then
        local cfg = self.preview.bar.cfg
        self.pairA.caption:SetText(cfg.stacked and "Two levels" or "Inline")
        self.pairB.caption:SetText(cfg.hidden.entries and "Show hourly" or "Hide hourly")
        self.pairA:Select(cfg.stacked)
        self.pairB:Select(not cfg.hidden.entries)
        self.pairB:SetEnabled(cfg.hidden.entries or self.preview.bar.active>1)
    elseif mode=="feed" then
        self.rowAmount:SetText(tostring(g.rows))
        self.rowsLess:SetEnabled(g.rows>2)
        self.rowsMore:SetEnabled(g.rows<8)
        self.seconds:SetText(g.duration.." s")
        self.secondsLess:SetEnabled(g.duration>2)
        self.secondsMore:SetEnabled(g.duration<10)
        self.pairA.caption:SetText("Ledger")
        self.pairB.caption:SetText("Slim")
        self.pairA:Select(g.style=="Ledger")
        self.pairB:Select(g.style=="Slim")
        self.up:Select(g.up)
        self.down:Select(not g.up)
    end
    if mode~="bar" then self.pairB:SetEnabled(true) end
    place(self.pairs,self.editor,12,mode=="companion" and 187 or mode=="bar" and 207 or 244,264,30)
    if self.editor:IsShown() and not self.sliding then placeEditor(self) end
    for key, slider in pairs(self.sliders) do
        local low, high, value = slider.low, slider.high, g[key] or 100
        if key == "width" then
            local range = limits[mode]
            low, high, value = range and range[1] or self.preview.bar.minWidth,
                range and range[2] or math.floor(sw/f:GetScale()), f:GetWidth()
        end
        slider:Range(low,high,value)
    end
    self.width:SetText(tostring(round(f:GetWidth())))
    self.scale:SetText((g.scale or 100).."%")
    self.opacity:SetText((g.opacity or 100).."%")
    self.gridButton:Select(layout.grid == true)
    self.snapButton:Select(layout.snap == true)
    self.undo:SetEnabled(#self.history > 0)
    self:Grid()
end

local function frame(parent,strata,name,level)
    local f = CreateFrame("Frame",name,parent)
    f:Hide()
    f:SetFrameStrata(strata)
    if f.SetFrameLevel and level then f:SetFrameLevel(level) end
    return f
end

local function createCover(self,mode)
    local f = self.frames[mode]
    local cover = CreateFrame("Button",nil,UIParent)
    cover:Hide()
    cover:SetFrameStrata("FULLSCREEN_DIALOG")
    cover.outline = ui.outline(cover,mint)
    cover.top = rect(cover,0,0,1,1,mint)
    cover.contentAlpha,cover.chromeAlpha,cover.toContent,cover.toChrome = 1,1,1,1
    local inset = CreateFrame("Frame",nil,cover)
    cover.emphasis = inset
    inset:EnableMouse(false)
    inset:SetPoint("TOPLEFT",cover,"TOPLEFT",1,-1)
    inset:SetPoint("BOTTOMRIGHT",cover,"BOTTOMRIGHT",-1,1)
    inset.outline = ui.outline(inset,mint)
    inset.top = rect(inset,0,0,1,1,mint)
    cover.tag = ui.tab(button(cover,0,0,140,23,"",function() self:Select(mode,true) end))
    local fill = cover.tag:CreateTexture(nil,"BACKGROUND",nil,-1)
    fill:SetAllPoints(cover.tag)
    fill:SetColorTexture(unpack(ui.surface))
    if mode=="companion" then
        -- The cover owns all input, including header drag, above the sample.
        cover.layout=button(cover,0,0,1,1,"",function() self:Select(mode,true) end)
        cover.layout.hoverFill:ClearAllPoints()
        cover.layout.hoverFill:SetAllPoints(cover.layout)
        cover.pair=CreateFrame("Button",nil,cover)
        cover.pair:SetAllPoints(f.pair)
        cover.pair:SetScript("OnClick",function(b)
            ui.hideTip(b)
            f.details=not f.details
            self:Render(mode)
            self:Select(mode,true)
        end)
        cover.pair:SetScript("OnEnter",function(b)
            ui.hint(b,cover,f.details and "Hide trinket names" or "Show trinket names",
                f.items[13].name:GetText().." + "..f.items[14].name:GetText())
        end)
        cover.pair:SetScript("OnLeave",ui.hideTip)
        cover.pair:SetScript("OnHide",ui.hideTip)
    end
    cover.grip = button(cover,0,0,24,24,"",function() self:Select(mode,true) end)
    for i=1,3 do
        rect(cover.grip,18-i*4,17,2,2,mint)
        for j=1,3-i do rect(cover.grip,18-i*4,17-j*4,2,2,mint) end
    end
    cover:SetScript("OnClick",function() self:Select(mode,true) end)
    for _,handle in ipairs({cover,cover.grip,cover.tag,cover.layout}) do
        handle:EnableMouse(true)
        handle:SetScript("OnEnter",function()
            cover.hover = true
            self:Focus()
        end)
        handle:SetScript("OnLeave",function()
            cover.hover = nil
            self:Focus()
        end)
        ui.draggableButton(handle,function(owner)
            ui.hideTip()
            self:Drag(mode,owner==cover.grip)
        end,function()
            cover:SetScript("OnUpdate",nil)
            if not self.dragging then return end
            self.dragging = nil
            self:Select(mode,self.reopen)
        end)
    end
    if mode~="feed" then
        f:SetScript("OnUpdate",nil)
        f:SetScript("OnShow",nil)
    end
    return cover
end

-- Store fractions of the available travel so edge placements survive a
-- resolution change or the switch between one and two rows of controls.
local function toolbarTravel(box)
    local scale = box:GetScale()
    return math.max(0,(UIParent:GetWidth()-box:GetWidth()*scale)/2),
           math.max(0,(UIParent:GetHeight()-box:GetHeight()*scale)/2)
end

local function toolbarPosition(pos)
    return type(pos)=="table" and type(pos.x)=="number" and type(pos.y)=="number"
        and math.abs(pos.x)<=1 and math.abs(pos.y)<=1
end

local function createToolbar(self)
    local box = frame(UIParent,"FULLSCREEN_DIALOG","LootFlowUnlockToolbar",60)
    self.box = box
    box:EnableMouse(true)
    box:SetMovable(true)
    box:SetClampedToScreen(true)
    box:RegisterForDrag("LeftButton")
    box:SetScript("OnDragStart",function() box:StartMoving() end)
    box:SetScript("OnDragStop",function()
        box:StopMovingOrSizing()
        -- The editor's own position is independent of Save, Cancel and Undo.
        local db = self.original
        if not db then return end
        if db.unlockToolbar==nil or toolbarPosition(db.unlockToolbar) then
            local x,y = center(box)
            local dx,dy = toolbarTravel(box)
            db.unlockToolbar = {x=dx>0 and clamp(x/dx,-1,1) or 0,
                                y=dy>0 and clamp(y/dy,-1,1) or 0}
        end
        self:Refresh()
    end)
    box:SetScript("OnHide",function() box:StopMovingOrSizing() self:Finish(false) end)
    if UISpecialFrames then table.insert(UISpecialFrames,"LootFlowUnlockToolbar") end
    ui.icon(box,"mark",13,16,16)
    label(box,35,9,92,30,15,"LEFT","Unlock Mode",mint,true)
    self.toolbarFill = ui.framed(box,0,0,828,48,ui.line,ui.surface)
    self.toolbarEdge = rect(box,0,0,828,2,mint,"ARTWORK")
    for i,mode in ipairs(targets) do
        self[mode] = ui.tab(button(box,130+(i-1)*76,9,76,30,titles[mode],function()
            self:Select(mode,true)
        end))
    end
    local function toggle(key)
        self:Checkpoint()
        self.work[key] = not self.work[key]
        self:Refresh()
    end
    self.gridButton = ui.option(button(box,0,0,72,30,"Grid",function() toggle("grid") end))
    self.snapButton = ui.option(button(box,0,0,86,30,"Snap 10",function() toggle("snap") end))
    self.undo = ui.action(button(box,0,0,63,30,"Undo",function()
        if #self.history==0 then return end
        local last = table.remove(self.history)
        self.work = last.layout
        self:RenderAll()
        self:Select(last.mode,self.editor:IsShown())
    end))
    self.cancel = ui.action(button(box,0,0,68,30,"Cancel",function() self:Finish(false) end))
    self.save = ui.action(button(box,0,0,68,30,"Save",function() self:Finish(true) end),"primary")
end

function Tools:Toolbar()
    local small = UIParent:GetWidth()<926
    local w,h = small and 524 or 910,small and 85 or 48
    local box = self.box
    box:SetSize(w,h)
    box:SetScale(math.min(1,(UIParent:GetWidth()-12)/w))
    box:ClearAllPoints()
    local pos,scale = self.original.unlockToolbar,box:GetScale()
    local dx,dy = toolbarTravel(box)
    if toolbarPosition(pos) then
        box:SetPoint("CENTER",UIParent,"CENTER",pos.x*dx/scale,pos.y*dy/scale)
    else
        -- Keep the top centre clear of the Bar sample and its title.
        local bar,top = sampleBounds(self.frames.bar),14
        if bar.left<UIParent:GetWidth()-dx and bar.right>dx and bar.top<top+h*scale+12 then
            top = bar.bottom+12
        end
        box:SetPoint("TOP",UIParent,"TOP",0,-math.min(top,2*dy)/scale)
    end
    place(self.toolbarFill,box,0,0,w,h)
    place(self.toolbarEdge,box,0,0,w,2)
    local x,y = small and 73 or 520,small and 46 or 9
    for _,b in ipairs({self.gridButton,self.snapButton,self.undo,self.cancel,self.save}) do
        place(b,box,x,y,b:GetWidth(),30)
        x = x+b:GetWidth()+5
    end
end

local function createEditor(self)
    local box = frame(UIParent,"FULLSCREEN_DIALOG",nil,45)
    self.editor = box
    box:EnableMouse(true)
    box:SetClampedToScreen(true)
    self.fill = rect(box,0,0,W,253,ui.surface)
    self.border = ui.outline(box,ui.line)
    rect(box,0,0,W,2,mint,"ARTWORK")
    self.title = label(box,13,8,106,26,15,"LEFT","",mint,true)
    self.position = label(box,112,8,132,26,12,"RIGHT","",muted)
    self.close = ui.action(button(box,251,7,26,26,"×",function() box:Hide() end))
    local function outside()
        if not box:IsShown() or box:IsMouseOver() or self.box:IsMouseOver() then return end
        for _,c in pairs(self.covers) do
            if c:IsShown() and (c:IsMouseOver() or c.tag:IsMouseOver()) then return end
        end
        box:Hide()
    end
    box:SetScript("OnEvent",outside)
    box:SetScript("OnShow",function()
        self.listen = pcall(box.RegisterEvent,box,"GLOBAL_MOUSE_DOWN")
    end)
    box:SetScript("OnHide",function()
        if self.listen then box:UnregisterEvent("GLOBAL_MOUSE_DOWN") end
        self.sliding = nil
        self:Focus()
    end)
    self.sliders = {}
    local function control(key, title, y, step, low, high)
        label(box,16,y-2,112,18,12,"LEFT",title)
        local slider = ui.slider(box,16,y+14,108,function(value)
            self:Adjust(key,value)
        end,function()
            self:Checkpoint()
            self.sliding = true
        end,function()
            self.sliding = nil
            self:Refresh()
        end)
        self.sliders[key] = slider
        slider.low,slider.high = low,high
        self[key] = label(box,164,y,68,30,14,"CENTER","",mint,true)
        local function change(dir)
            self:Checkpoint()
            local f,g = self.frames[self.mode],self:Options()
            local value = key=="width" and f:GetWidth() or g[key] or 100
            self:Adjust(key,value+step*dir)
        end
        self[key.."Less"] = button(box,126,y,36,30,"-",function() change(-1) end)
        self[key.."More"] = button(box,234,y,36,30,"+",function() change(1) end)
    end
    control("width","Width",42,10)
    control("scale","Scale",74,5,70,140)
    control("opacity","Background",106,5,0,100)
    rect(box,14,141,260,1,ui.bar,"ARTWORK")
    label(box,16,149,72,28,12,"LEFT","Nudge",muted)
    local function nudge(name, index, dx, dy)
        self[name] = button(box,82+index*48,149,48,28,name,function()
            self:Checkpoint()
            local x,y = center(self.frames[self.mode])
            move(self,x+dx,y+dy)
            self:Refresh()
        end)
    end
    nudge("Left",0,-1,0)
    nudge("Up",1,0,1)
    nudge("Down",2,0,-1)
    nudge("Right",3,1,0)
    local function group(y)
        return place(CreateFrame("Frame",nil,box),box,12,y,264,30)
    end
    local function edit(fn)
        self:Checkpoint()
        local layout,mode = self.work,self.mode
        if mode=="feed" then layout.feed = layout.feed or {} end
        if mode=="bar" then layout.segments = layout.segments or ui.barDefaults() end
        fn(layout,mode)
        self:Render(mode)
        self:Refresh()
    end
    local function number(parent,title,key)
        label(parent,4,0,104,30,13,"LEFT",title)
        local function change(n)
            edit(function(layout,mode)
                if mode=="panel" then
                    layout.lootRows = clamp((layout.lootRows or self.p.count)+n,1,12)
                else
                    local field = key=="rows" and "rows" or "duration"
                    layout.feed[field] = clamp(self:Options()[field]+n,2,key=="rows" and 8 or 10)
                end
            end)
        end
        self[key.."Less"] = ui.action(button(parent,114,0,36,30,"−",function() change(-1) end))
        self[key.."More"] = ui.action(button(parent,222,0,36,30,"+",function() change(1) end))
        return label(parent,152,0,68,30,14,"CENTER","",mint,true)
    end
    self.extraRows,self.durationBox = group(207),group(281)
    self.rowAmount = number(self.extraRows,"Loot rows","rows")
    self.seconds = number(self.durationBox,"Show for","seconds")
    self.pairs = group(244)
    local function choose(first)
        edit(function(layout,mode)
            if mode=="panel" then layout.collapsed = not first
            elseif mode=="feed" then layout.feed.style = first and "Ledger" or "Slim"
            elseif mode=="companion" then layout.companionMode = not first and "next" or nil
            elseif first then layout.segments.stacked = not layout.segments.stacked
            else
                local hidden = layout.segments.hidden
                if hidden.entries then hidden.entries = nil
                elseif self.preview.bar.active>1 then hidden.entries = true end
            end
        end)
    end
    self.pairA = ui.tab(button(self.pairs,0,0,129,30,"",function() choose(true) end))
    self.pairB = ui.tab(button(self.pairs,135,0,129,30,"",function() choose(false) end))
    local route=group(224)
    self.routeControls=route
    route:SetSize(264,147)
    self.follow=ui.option(button(route,0,0,264,30,"Follow tracker",function()
        edit(function(layout)
            addon.ToggleCompanionFollow(self.frames.companion,layout,self.frames[layout.mode])
        end)
    end))
    self.resetPosition=ui.action(button(route,0,37,264,30,"Reset route position",function()
        edit(function(layout) layout.companion=nil end)
    end))
    rect(route,0,73,264,1,ui.bar,"ARTWORK")
    -- Simulated progress and gear controls are never saved or added to Undo.
    local function preview(delta)
        local count=#self.frames.companion.route.steps
        if delta then self.sampleDone=clamp(self.sampleDone+delta,0,count)
        else self.sampleButtons=not self.sampleButtons end
        self:Render("companion")
        self:Refresh()
    end
    self.sampleProgress=label(route,4,80,170,30,13,"LEFT","",muted)
    self.previousStep=ui.action(button(route,180,80,39,30,"<",function() preview(-1) end))
    self.nextStep=ui.action(button(route,225,80,39,30,">",function() preview(1) end))
    self.previewButtons=ui.option(button(route,0,117,264,30,"Preview gear buttons",function() preview() end))
    self.feedButtons = group(318)
    local function grow(up) edit(function(layout) layout.feed.up=up end) end
    self.down = ui.tab(button(self.feedButtons,0,0,129,30,"Grow down",function() grow(false) end))
    self.up = ui.tab(button(self.feedButtons,135,0,129,30,"Grow up",function() grow(true) end))
    self.test = ui.action(button(self.feedButtons,135,41,129,30,"Test feed",function()
        self.p.feed:Edit(self.work,true)
    end),"primary")
    local function reset()
        edit(function(layout,mode)
            if mode=="feed" then
                for _,key in ipairs({"x","y","width","opacity","scale"}) do layout.feed[key]=nil end
            else
                layout[mode] = nil
                if layout.geometry then layout.geometry[mode]=nil end
                if mode=="bar" then layout.segments.width=nil end
            end
        end)
    end
    self.reset = ui.action(button(box,12,359,129,30,"Reset layout",reset))
    self.resetWide = ui.action(button(box,12,211,264,30,"Reset layout",reset))
end

local function createTools(p)
    local self = setmetatable({p=p,covers={}},Tools)
    self.fade = function(_,dt) fadeStep(self,dt) end
    local grid = frame(UIParent,"BACKGROUND")
    self.grid,grid.lines = grid,{}
    grid:SetAllPoints(UIParent)
    local opts = {items={},layout={},zone="Sunken Temple",hourly="3 / 5",entries24h="2",nextSeconds=1019}
    local v = addon.NewPanel(UIParent,opts,nil)
    self.preview = v
    v.bar = addon.NewBar(v)
    self.frames = {panel=v.full,compact=v.compact.frame,bar=v.bar.frame,feed=p.feed.frame}
    self.frames.companion = addon.NewCompanion()
    for _,mode in ipairs(targets) do self.covers[mode] = createCover(self,mode) end
    createToolbar(self)
    createEditor(self)
    return self
end

function addon.Unlock(p,feed)
    if not p.tools then p.tools = createTools(p) end
    local t = p.tools
    if t.original then return end
    p.feed:NativeExit()
    local _,locked = addon.FeedOptions(p.layout)
    t.feedLocked = locked
    t.feed:SetEnabled(not locked)
    t.feed:SetAlpha(locked and .45 or 1)
    t.original,t.wasShown,t.history,t.work = p.layout,p.frame:IsShown(),{},copy(p.layout)
    t.sampleDone,t.sampleButtons,t.frames.companion.details=1,false,false
    p:DismissConfirmation()
    p.frame:Hide()
    local v = t.preview
    v.options.personal,v.options.expenses = p.options.personal,p.options.expenses
    v:SetSession(ui.unlockSample(p.feed.c,v.options))
    t:RenderAll()
    t.covers.feed.selected = nil
    t:Toolbar()
    t.box:Show()
    t:Select(feed and not locked and "feed" or p.layout.mode,feed and not locked)
end

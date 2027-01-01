local _, addon = ...
local ui = addon.Graphite
local rect, label, place = ui.rect, ui.label, ui.place
local Feed = {}
Feed.__index = Feed
local samples = {
    {item=10634,name="Mindseye Circle",icon=133352,color={.12,.58,1},count=1,price=201099},
    {count=4275},
    {item=8170,name="Rugged Leather",icon=134251,count=7,price=1300},
    {item=12662,name="Demonic Rune",icon=134417,color={.12,1,.12},count=2,price=100000,source="personal"},
    {item=14047,name="Runecloth",icon=132903,count=18,price=640},
}
local heights = {Ledger=36,Slim=26}
local outlines = {Off="",Thin="OUTLINE",Thick="THICKOUTLINE"}

local function outlineRow(row,style)
    local flags = outlines[style]
    ui.setFontFlags(row.name,flags)
    ui.setFontFlags(row.count,flags)
    ui.setFontFlags(row.money,flags)
end

local function makeRow(parent)
    local f = CreateFrame("Frame",nil,parent)
    f:EnableMouse(false)
    f.fill = rect(f,0,0,100,30,{.065,.07,.085})
    f.tint = rect(f,0,0,3,30,ui.mint,"BORDER")
    f.icon = f:CreateTexture(nil,"ARTWORK")
    f.name = label(f,0,0,100,24,14,"LEFT","",nil,true)
    f.count = label(f,0,0,36,24,12,"RIGHT","",ui.muted)
    f.money = label(f,0,0,100,24,13,"RIGHT","")
    return f
end

local function draw(f,i,d,o)
    local h,w = heights[o.style],f:GetWidth()
    local row = f.pool[i] or makeRow(f)
    f.pool[i] = row
    outlineRow(row,o.outline)
    local coin,slim = not d.item,o.style=="Slim"
    local tint = d.color or (coin and {1,.79,.32} or {.96,.97,.99})
    local height = h-2
    local hasValue = coin or o.value
    local right = hasValue and math.min(100,math.floor(w*.32)) or 0
    local count = d.count>1 and not coin and 42 or 0
    local left = slim and 10 or 40
    place(row,f,0,(o.up and o.rows-i or i-1)*h,w,height)
    place(row.fill,row,0,0,w,height)
    row.fill:SetAlpha(o.opacity/100)
    place(row.tint,row,0,0,3,height)
    row.tint:SetColorTexture(unpack(tint))
    row.icon:SetShown(not slim)
    if not slim then
        place(row.icon,row,6,3,28,28)
        row.icon:SetTexture(coin and 133784 or d.icon or 134400)
    end
    place(row.name,row,left,0,w-left-count-right-12,height)
    row.name:SetTextColor(unpack(tint))
    row.name:SetText(coin and "Coins" or d.name or ("Item "..d.item))
    row.count:SetShown(count>0)
    if count>0 then
        place(row.count,row,w-10-right-count,0,count,height)
        ui.fit(row.count,12,"×"..d.count)
    end
    row.money:SetShown(hasValue)
    if hasValue then
        place(row.money,row,w-right-8,0,right,height)
        local amount = coin and d.count or (d.price and d.price*d.count)
        ui.fit(row.money,13,amount and addon.PanelMoney(amount,d.source=="personal") or "…")
    end
    row:SetAlpha(1)
    row:Show()
end

local function container(parent)
    local f = CreateFrame("Frame",nil,parent)
    f:Hide()
    f:EnableMouse(false)
    f.pool = {}
    return f
end

local function clear(f)
    f:SetScript("OnUpdate",nil)
    for _,row in ipairs(f.pool) do row:Hide() end
    f:Hide()
end

local function sample(f,o,animate,editor)
    clear(f)
    local n = 0
    for _,d in ipairs(samples) do
        if editor or (d.item and o.items) or (not d.item and o.coins) then
            n = n+1
            draw(f,n,d,o)
            if n==o.rows then break end
        end
    end
    f:Show()
    if not animate then return end
    local start = GetTime()
    local function tick()
        local elapsed = GetTime()-start
        for i=1,n do
            local age = elapsed-(n-i)*.175
            f.pool[i]:SetAlpha(addon.FeedAlpha(age,o.duration))
        end
        if elapsed>=o.duration+.4+(n-1)*.175 then
            if editor then sample(f,o,false,true) else clear(f) end
        end
    end
    f:SetScript("OnUpdate",tick)
    tick()
end

function addon.FeedPreview(parent,o,mode)
    local f = parent.sample or container(parent)
    parent.sample = f
    if mode=="Idle" then clear(f) return end
    local scale = math.min(1,314/o.width,310/(heights[o.style]*o.rows))
    f:SetScale(scale)
    f:SetSize(o.width,heights[o.style]*o.rows)
    f:ClearAllPoints()
    f:SetPoint("CENTER",parent,"CENTER",0,0)
    sample(f,o,mode=="Burst")
end

-- Preserve the hold time and animation of any rows already on screen.
function addon.FeedBackground(f,opacity)
    if not f then return end
    for _,row in ipairs(f.pool) do row.fill:SetAlpha(opacity/100) end
end

function addon.FeedOutline(f,style)
    if not f then return end
    for _,row in ipairs(f.pool) do outlineRow(row,style) end
end

function Feed:Position(o)
    local f = self.frame
    f:SetSize(o.width,heights[o.style]*o.rows)
    f:SetScale(o.scale/100)
    local dx = math.max(0,(UIParent:GetWidth()/f:GetScale()-f:GetWidth())/2)
    local dy = math.max(0,(UIParent:GetHeight()/f:GetScale()-f:GetHeight())/2)
    f:ClearAllPoints()
    local x,y = math.max(-dx,math.min(dx,o.x)),math.max(-dy,math.min(dy,o.y))
    f:SetPoint("CENTER",UIParent,"CENTER",x,y)
    if self.native and self.handle then
        local h = self.handle
        local w,height = f:GetWidth()*f:GetScale(),f:GetHeight()*f:GetScale()
        h:SetSize(w,height)
        local below = y>0
        local left = (UIParent:GetWidth()-216)/2+x*f:GetScale()
        local top = UIParent:GetHeight()/2-y*f:GetScale()+(below and height/2+6 or -height/2-38)
        place(h.actions,UIParent,math.max(0,math.min(left,UIParent:GetWidth()-216)),top,216,32)
    end
    return x,y
end

function Feed:Clear()
    self.stream.rows = {}
    clear(self.frame)
end

-- A real receipt always takes priority over an on-screen sample.
function Feed:Test()
    if self.editing or #self.stream.rows>0 then return end
    local o = addon.FeedOptions(self.c.options.layout)
    self:Position(o)
    sample(self.frame,o,true)
end

function Feed:Render(o)
    local f,rows = self.frame,self.stream.rows
    self:Position(o)
    for i,d in ipairs(rows) do draw(f,i,d,o) end
    for i=#rows+1,#f.pool do f.pool[i]:Hide() end
    f:Show()
    local function tick()
        local now = GetTime()
        local n = self.stream:Expire(now,o.duration)
        if n==0 then clear(f) return end
        for i,row in ipairs(f.pool) do
            if i>n then row:Hide()
            else
                local d = rows[i]
                row:SetAlpha(addon.FeedAlpha(now-d.at,o.duration,now-(d.appeared or d.at)))
            end
        end
    end
    f:SetScript("OnUpdate",tick)
    tick()
end

function Feed:Push(key,drop)
    local o = addon.FeedOptions(self.c.options.layout)
    if not self.editing and self.stream:Push(key,drop,o,GetTime()) then self:Render(o) end
end

function Feed:Resolve(id)
    local dirty
    for _,d in ipairs(self.stream.rows) do
        if d.item==id and (not d.name or not d.price or not d.icon) then
            local info = self.c:Metadata(id) or {}
            d.name,d.icon,d.color = info.name,info.icon,info.color
            if not d.price and addon.FeedOptions(self.c.options.layout).value then
                d.price,d.source = addon.SelectPrice(self.c:Prices(id,d.rule))
            end
            dirty = true
        end
    end
    if dirty then self:Render(addon.FeedOptions(self.c.options.layout)) end
end

function Feed:Edit(layout,animate)
    local o = addon.FeedOptions(layout)
    self:Clear()
    self.editing = true
    self:Position(o)
    if not self.outline then
        self.outline = self.frame:CreateTexture(nil,"BACKGROUND")
        self.outline:SetAllPoints(self.frame)
        self.outline:SetColorTexture(.3,.9,.8,.14)
    end
    self.outline:Show()
    sample(self.frame,o,animate,true)
end

function Feed:CloseEditor()
    self.editing = nil
    self.outline:Hide()
    self:Clear()
end

-- Edit Mode owns its layout. Only write the character's LootFlow offsets.
function Feed:NativeSave()
    if not self.native or not self.native.dirty then return end
    local layout = self.c.options.layout
    local _,locked = addon.FeedOptions(layout)
    if locked then return end
    layout.feed = layout.feed or {}
    layout.feed.x,layout.feed.y = self.native.x,self.native.y
    self.native.dirty = nil
end

function Feed:NativeExit()
    if not self.native then return end
    self.handle:SetScript("OnUpdate",nil)
    self.handle:Hide()
    self.native = nil
    self:CloseEditor()
end

function Feed:NativeEnter()
    local c = self.c
    if c.panel.tools and c.panel.tools.original then c.panel.tools:Finish(false) end
    local o = addon.FeedOptions(c.options.layout)
    if not o.enabled or self.native then return end
    self.native = ui.copyLayout(o)
    self:Edit(c.options.layout)
    local h = self.handle
    if not h then
        h = CreateFrame("Frame",nil,UIParent)
        self.handle = h
        h:SetFrameStrata("FULLSCREEN_DIALOG")
        h:EnableMouse(true)
        h:SetClampedToScreen(true)
        h:SetPoint("CENTER",self.frame,"CENTER",0,0)
        local actions = CreateFrame("Frame",nil,h)
        h.actions = actions
        rect(actions,0,0,216,32,ui.surface)
        label(actions,6,0,84,32,13,"LEFT","Loot Feed",ui.mint,true)
        h.save = ui.action(ui.button(actions,90,2,60,28,"Save",function()
            self:NativeSave()
            self:NativeExit()
        end),"primary")
        h.cancel = ui.action(ui.button(actions,152,2,62,28,"Cancel",function() self:NativeExit() end))
        h:RegisterForDrag("LeftButton")
        h:SetScript("OnDragStart",function()
            local startX,startY = GetCursorPosition()
            local x,y = self.frame:GetCenter()
            local cx,cy = UIParent:GetCenter()
            local scale = self.frame:GetScale()
            h:SetScript("OnUpdate",function()
                local mx,my = GetCursorPosition()
                local eff = self.frame:GetEffectiveScale()
                self.native.x = x-cx/scale+(mx-startX)/eff
                self.native.y = y-cy/scale+(my-startY)/eff
                self.native.dirty = true
                self.native.x,self.native.y = self:Position(self.native)
            end)
        end)
        h:SetScript("OnDragStop",function() h:SetScript("OnUpdate",nil) end)
    end
    self:Position(self.native)
    h:Show()
end

function addon.NewFeed(c)
    local self = setmetatable({c=c,frame=container(UIParent),stream=addon.NewFeedStream()},Feed)
    self.frame:SetFrameStrata("HIGH")
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter",Feed.NativeEnter,self)
        EventRegistry:RegisterCallback("EditMode.SavedLayouts",Feed.NativeSave,self)
        EventRegistry:RegisterCallback("EditMode.Exit",Feed.NativeExit,self)
    end
    return self
end

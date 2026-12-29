local _,addon = ...
local ui = addon.Graphite
local label,tab,wheel = ui.dashboard.label,ui.dashboard.tab,ui.dashboard.wheel
local muted,mint,white = ui.muted,ui.mint,{.96,.97,.99}
local Browser = {}
Browser.__index = Browser
local scrollX,scrollY,scrollHeight = 594,145,238

local descriptions = {
    Herbs = "Gathered herbs such as Dreamfoil and Black Lotus",
    Ore = "Raw ore, excluding bars, gems and stone",
    Skinning = "Leather, hides, scales and chitin",
    Cloth = "Loose cloth, excluding bolts",
    Enchanting = "Dusts, essences, shards and crystals",
    Gear = "Known weapons, armor and accessories",
}

local function frame(parent,x,y,w,h)
    local f = ui.place(CreateFrame("Frame",nil,parent),parent,x,y,w,h)
    ui.rect(f,0,0,w,h,ui.surface)
    return f
end

function ui.bindItemInput(input)
    input:SetScript("OnReceiveDrag",function()
        if not GetCursorInfo then return end
        local kind,id = GetCursorInfo()
        if kind=="item" and id then
            input:SetText(tostring(id))
            if ClearCursor then ClearCursor() end
        end
    end)
    if hooksecurefunc and ChatEdit_InsertLink then
        hooksecurefunc("ChatEdit_InsertLink",function(link)
            if input:IsVisible() and input:HasFocus() and type(link)=="string" then
                local id = link:match("item:(%d+)")
                if id then input:SetText(id) end
            end
        end)
    end
end

local function enable(button,value)
    button:SetEnabled(not not value)
    button:SetAlpha(value and 1 or .45)
end

function Browser:Close()
    self.group,self.waiting,self.pending,self.catalog = nil,nil,nil,nil
    self.list,self.queue,self.dirty,self.feedback = nil,nil,nil,nil
    self.search:ClearFocus()
    self.prompt:Hide()
    self.frame:Hide()
    self.back:Hide()
    for _,b in ipairs(self.rows) do ui.closeItem(b) end
end

function Browser:Open(group)
    self.catalog = {}
    local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    for id,name in pairs(addon.CategoryItems(self.c)) do
        local info = self.c.options.items[id]
        -- Determine gear from known IDs without requesting an entire history
        -- of full tooltips. Fetch names for the active list in small batches.
        if not info and instant and not addon.DefaultCategory(id) then
            local found,_,_,slot,icon,class,sub = instant(id)
            if found then info = {classID=class,subclassID=sub,equipLoc=slot,icon=icon} end
        end
        self.catalog[id] = {id=id,info=info,name=type(name)=="string" and name or nil}
    end
    self.frame:Show()
    self.back:Show()
    self:Select(group)
end

function Browser:Select(group,adding)
    self.group,self.adding,self.filter,self.offset = group,adding,"All",0
    self.waiting,self.pending,self.feedback = nil,nil,nil
    self.prompt:Hide()
    self.search:ClearFocus()
    self.search:SetText("")
    self.hint:SetText(adding and "Search known items, enter an ID or Shift-click a bag item" or "Search items or ID")
    self.add.caption:SetText(adding and "Look up" or "+ Add item")
    ui.fit(self.title,17,adding and "Add to "..group or group)
    ui.fit(self.subtitle,12,adding and "Enter an ID for new items" or descriptions[group])
    self.restore:SetShown(not adding)
    self.done.caption:SetText(adding and "Cancel" or "Done")
    self:Refresh()
    if adding then self.search:SetFocus() end
end

local function match(item,query)
    return tostring(item.id):find(query,1,true) or item.title:lower():find(query,1,true)
end

function Browser:Refresh()
    local query = self.search:GetText():lower():match("^%s*(.-)%s*$")
    query = query:match("item:(%d+)") or query
    self.hint:SetShown(query=="")
    self.clear:SetShown(query~="")
    local counts,totals = {All=0,Default=0,Custom=0,Excluded=0},{}
    local edited = false
    self.list,self.queue = {},{}
    for id,item in pairs(self.catalog) do
        local info = self.c.options.items[id] or item.info
        local base,owner = addon.CategoryOrigin(self.c,id,info)
        item.owner = owner
        if owner then totals[owner] = (totals[owner] or 0)+1 end
        local origin
        if owner==self.group then
            origin = base==owner and "Default" or "Custom"
            counts.All = counts.All+1
        elseif base==self.group then origin = "Excluded" end
        if origin then
            counts[origin] = counts[origin]+1
            if origin~="Default" then edited=true end
        end
        if not item.queried and not (info and info.name)
            and ((not info and not base) or ((self.adding or origin) and not item.name)) then
            table.insert(self.queue,item)
        end
        local visible = self.adding and owner~=self.group or not self.adding and origin
            and (self.filter=="All" and owner==self.group or self.filter==origin)
        if visible then
            item.title = (info and info.name) or item.name or ("Item "..id)
            item.icon = info and info.icon or 134400
            item.color = info and info.color or white
            item.origin = self.adding and (owner or "Unassigned") or origin
            if match(item,query) then table.insert(self.list,item) end
        end
    end
    table.sort(self.list,function(a,b)
        if a.title==b.title then return a.id<b.id end
        return a.title<b.title
    end)
    for name,b in pairs(self.groups) do
        b:Select(self.group==name)
        b.count:SetText(tostring(totals[name] or 0))
    end
    for name,b in pairs(self.filters) do
        b:SetShown(not self.adding)
        b:Select(self.filter==name)
        ui.fit(b.caption,13,name.."  "..counts[name])
    end
    self.instructions:SetShown(self.adding)
    if #self.list==0 then
        local unknownGear = self.group=="Gear" and self.filter=="All" and not self.adding
            and query=="" and counts.All==0
        ui.fit(self.empty,14,unknownGear and "Gear appears here as you loot it or add items." or "No matching items")
    end
    self.origin:SetText(self.adding and "Current category" or "Origin")
    local unlocked = self.c:CanEditMembership()
    enable(self.add,unlocked)
    enable(self.restore,unlocked and edited)
    self:Draw()
end

function Browser:Draw()
    local n,limit = #self.list,#self.rows
    local offset = math.max(0,math.min(self.offset,n-limit))
    self.offset = offset
    for i,b in ipairs(self.rows) do
        local item = self.list[offset+i]
        b.entry = item
        b:SetShown(item~=nil)
        if item then
            if not item.queried and item.name and not self.c.options.items[item.id] then
                item.queried = true
                if self.c:Metadata(item.id) then self.dirty=true end
            end
            b.item,b.link = item.id,"item:"..item.id
            b.icon:SetTexture(item.icon)
            b.name:SetTextColor(unpack(item.color))
            ui.fit(b.name,14,item.title)
            b.origin:SetTextColor(unpack(item.origin=="Custom" and mint or muted))
            ui.fit(b.origin,12,item.origin=="Custom" and "+  Custom" or item.origin)
            local verb = self.adding and (item.owner and "Move" or "Add")
                or item.origin=="Excluded" and "Restore" or item.origin=="Custom" and "Remove" or "Exclude"
            b.action.caption:SetText(verb)
            enable(b.action,self.c:CanEditMembership())
            if GameTooltip:IsOwned(b) then ui.showItem(b) end
        else ui.closeItem(b) end
    end
    self.empty:SetShown(n==0)
    self.track:SetShown(n>limit)
    self.thumb:SetShown(n>limit)
    if n>limit then
        local size = math.max(16,scrollHeight*limit/n)
        local y = scrollY+(scrollHeight-size)*offset/(n-limit)
        ui.place(self.thumb,self.right,scrollX,y,3,size)
    end
    local text = n>0 and (offset+1).."–"..math.min(n,offset+limit).." / "..n or "0 items"
    if not self.c:CanEditMembership() then text="Editing disabled. Saved data preserved."
    elseif self.waiting then text="Waiting for item "..self.waiting.."…"
    elseif self.feedback then text=self.feedback end
    ui.fit(self.message,12,text)
end

function Browser:Feedback(text)
    self.feedback = text
    ui.fit(self.message,12,text)
end

-- Don't request every possible item when opening Settings. Coalesce late
-- responses so that rows and counts only redraw once per batch.
function Browser:Load()
    local dirty = self.dirty
    self.dirty = nil
    for i=1,8 do
        local item = table.remove(self.queue)
        if not item then break end
        item.queried = true
        if self.c:Metadata(item.id) then item.resolved,dirty=true,true end
    end
    if dirty then self:Refresh() end
end

function Browser:ItemReady(id,success)
    if self.waiting==id then
        self.waiting = nil
        if success and self.c:Metadata(id) then self:Pick(id)
        else self:Feedback("Item unavailable. Check the ID.") end
    elseif success and self.catalog[id] and not self.catalog[id].resolved then
        if self.c:Metadata(id) then
            self.catalog[id].resolved = true
            self.dirty=true
            if self.pending and self.pending.id==id then self:ShowItem(id) end
        end
    end
end

function Browser:ShowItem(id)
    local p,entry = self.dialog,self.catalog[id]
    local info = self.c.options.items[id] or entry.info or {}
    p.icon:SetTexture(info.icon or 134400)
    p.item:SetTextColor(unpack(info.color or white))
    ui.fit(p.item,15,info.name or entry.name or "Item")
    ui.fit(p.itemID,12,"ID "..id)
end

function Browser:Ask(id,owner)
    self.search:ClearFocus()
    self.waiting = nil
    self.pending = {id=id,owner=owner}
    local p,group = self.dialog,self.group
    p.icon:SetShown(id~=nil)
    p.item:SetShown(id~=nil)
    p.itemID:SetShown(id~=nil)
    p.resetLabel:SetShown(id==nil)
    if id then
        p.title:SetText((owner and "Move to " or "Add to ")..group.."?")
        self:ShowItem(id)
        ui.fit(p.line1,13,owner and ("This will move the item from "..owner.." to "..group..".")
            or ("This item will follow "..group.." pricing when configured."))
        ui.fit(p.line2,13,owner and "Each item belongs to only one category to avoid conflicting prices."
            or "Otherwise, quality pricing applies.")
        p.confirm.caption:SetText(owner and "Move item" or "Add item")
    else
        p.title:SetText("Restore "..group.." defaults?")
        ui.fit(p.line1,13,"Remove custom additions and restore all default items,")
        ui.fit(p.line2,13,"including items moved to other categories. Price sources stay intact.")
        p.confirm.caption:SetText("Restore defaults")
    end
    self.prompt:Show()
end

function Browser:Pick(id)
    if not self.c:CanEditMembership() or self.pending then return end
    if not addon.ValidItemID(id) then
        self:Feedback("Enter an item ID or choose a result.")
        return
    end
    local info = self.c:Metadata(id)
    if not info then
        self.waiting = id
        self:Draw()
        return
    end
    self.catalog[id] = {id=id,info=info,resolved=true}
    local _,owner = addon.CategoryOrigin(self.c,id,info)
    if owner==self.group then
        self:Select(self.group)
        self.search:SetText(tostring(id))
        self:Refresh()
        self:Feedback("Already in "..self.group..".")
        return
    end
    self:Ask(id,owner)
end

function Browser:Lookup()
    local raw = self.search:GetText()
    local id = tonumber(raw:match("item:(%d+)") or raw:match("^%s*(%d+)%s*$"))
    if not id and #self.list==1 and raw:find("%S") then id=self.list[1].id end
    self:Pick(id)
end

function Browser:Change(item)
    if not item or not self.c:CanEditMembership() or self.pending then return end
    if self.adding then return self:Pick(item.id) end
    if item.origin=="Excluded" and item.owner then return self:Ask(item.id,item.owner) end
    local target
    if item.origin=="Default" then target=false end
    local ok = self.c:SetMembership(item.id,target,item.owner)
    self.feedback = nil
    self:Refresh()
    if not ok then self:Feedback("Item unavailable. Try again.") end
end

local function prompt(s)
    local shade = ui.place(CreateFrame("Frame",nil,s.frame),s.frame,0,0,808,440)
    ui.rect(shade,0,0,808,440,{0,0,0,.62})
    shade:EnableMouse(true)
    if shade.SetFrameLevel then shade:SetFrameLevel(s.frame:GetFrameLevel()+15) end
    s.prompt = shade
    local p = frame(shade,172,106,464,224)
    s.dialog = p
    p:EnableMouse(true)
    ui.rect(p,0,0,464,42,ui.bar,"BORDER")
    ui.rect(p,0,0,464,2,mint,"ARTWORK")
    ui.icon(p,"mark",15,13,18,mint)
    p.title = label(p,42,0,400,42,16,"",white,nil,true)
    p.icon = ui.place(p:CreateTexture(nil,"ARTWORK"),p,16,50,28,28)
    p.item = label(p,54,50,288,28,15,"",white,nil,true)
    p.itemID = label(p,348,50,100,28,12,"",muted,"RIGHT")
    p.resetLabel = label(p,16,50,432,28,15,"Reset category membership only",mint,nil,true)
    p.line1 = label(p,16,84,432,22,13,"",muted)
    p.line2 = label(p,16,106,432,22,13,"",muted)
    label(p,16,136,432,22,12,"Individual prices and recorded sessions stay intact.",muted)
    p.cancel = ui.action(ui.button(p,213,176,90,32,"Cancel",function()
        s.pending=nil
        shade:Hide()
    end))
    p.confirm = ui.action(ui.button(p,312,176,136,32,"",function()
        local request = s.pending
        if not request then return end
        local ok = true
        if request.id then
            ok = s.c:SetMembership(request.id,s.group,request.owner)
        else s.c:RestoreMembership(s.group) end
        s:Select(s.group)
        if not ok then s:Feedback("Item changed. Try again.") end
    end),"primary")
    shade:Hide()
end

local function controls(s,f,back)
    s.title = label(f,14,4,204,36,17,"",white,nil,true)
    s.subtitle = label(f,224,4,364,36,12,"",muted,"RIGHT")
    local box = ui.place(CreateFrame("Frame",nil,f),f,14,44,458,32)
    local border = ui.framed(box,0,0,458,32,ui.line,ui.surface)
    local lens = ui.icon(box,"search",8,8,16,muted)
    local input = ui.place(CreateFrame("EditBox",nil,box),box,31,1,394,30)
    s.search = input
    input:SetAutoFocus(false)
    ui.inputFont(input)
    ui.bindItemInput(input)
    s.hint = label(box,31,0,398,32,12,"",muted)
    local function focus(active)
        border:SetColorTexture(unpack(active and mint or ui.line))
        lens:SetVertexColor(unpack(active and mint or muted))
    end
    input:SetScript("OnEditFocusGained",function() focus(true) end)
    input:SetScript("OnEditFocusLost",function() focus(false) end)
    input:SetScript("OnTextChanged",function()
        s.offset,s.waiting,s.feedback = 0,nil,nil
        if s.group then s:Refresh() end
    end)
    input:SetScript("OnEnterPressed",function()
        if s.adding then s:Lookup() else input:ClearFocus() end
    end)
    input:SetScript("OnEscapePressed",function()
        input:ClearFocus()
        if s.adding then s:Select(s.group) end
    end)
    input:SetScript("OnHide",function() input:ClearFocus() focus(false) end)
    s.clear = ui.button(box,426,0,32,32,"",function() input:SetText("") input:ClearFocus() end)
    ui.icon(s.clear,"close",9,9,14,muted)
    s.add = ui.action(ui.button(f,481,44,107,32,"",function()
        if s.adding then s:Lookup() else s:Select(s.group,true) end
    end),"primary")
    for i,name in ipairs({"All","Default","Custom","Excluded"}) do
        s.filters[name] = tab(f,14+(i-1)*121,82,119,30,"",function()
            s.filter,s.offset,s.feedback = name,0,nil
            s:Refresh()
        end)
    end
    s.instructions = label(f,14,82,574,30,12,"Choose a result below or look up a bag item by link or ID.",muted)
    ui.rect(f,14,389,574,1,ui.line)
    s.restore = ui.button(f,14,398,145,32,"Restore defaults",function() s:Ask() end)
    ui.withIcon(s.restore,"reset")
    s.message = label(f,161,398,321,32,12,"",muted,"CENTER")
    s.done = ui.action(ui.button(f,492,398,96,32,"Done",function()
        if s.adding then s:Select(s.group) else back() end
    end),"primary")
end

local function rows(s,f)
    label(f,22,116,270,28,12,"Item",muted)
    s.origin = label(f,345,116,136,28,12,"Origin",muted)
    label(f,491,116,97,28,12,"Action",muted,"CENTER")
    s.empty = label(f,14,223,574,44,14,"No matching items",muted,"CENTER")
    local function scroll(step)
        s.offset = s.offset+step
        s:Draw()
    end
    wheel(f,scroll)
    for i=1,7 do
        local b = ui.button(f,14,145+(i-1)*34,574,33,"",function(owner)
            if s.adding then s:Change(owner.entry) end
        end)
        if i%2==1 then ui.rect(b,0,0,574,33,{1,1,1,.04}) end
        b.icon = ui.place(b:CreateTexture(nil,"ARTWORK"),b,8,4,25,25)
        b.name = label(b,42,0,277,33,14,"",white,nil,true)
        b.origin = label(b,331,0,136,33,12,"",muted)
        b.action = ui.button(b,477,0,97,33,"",function() s:Change(b.entry) end)
        b.action.caption:SetTextColor(unpack(mint))
        b.categoryItem = true
        ui.itemHover(b)
        wheel(b,scroll)
        wheel(b.action,scroll)
        s.rows[i] = b
    end
    s.track = ui.rect(f,scrollX,scrollY,3,scrollHeight,ui.line,"BORDER")
    s.thumb = ui.rect(f,scrollX,scrollY,3,scrollHeight,mint,"ARTWORK")
end

function addon.NewCategoryBrowser(c,parent,back)
    local f = ui.place(CreateFrame("Frame",nil,parent),parent,15,50,808,440)
    f:Hide()
    local s = setmetatable({c=c,frame=f,rows={},groups={},filters={}},Browser)
    s.back = ui.action(ui.button(parent,277,10,135,32,"‹  Pricing matrix",back))
    s.back:Hide()
    local left = frame(f,0,0,193,440)
    label(left,14,5,165,33,12,"CATEGORIES",muted,nil,true)
    for i,name in ipairs(addon.PriceCategories) do
        local b = tab(left,9,41+(i-1)*42,175,38,name,function() s:Select(name) end)
        ui.place(b.caption,b,9,0,113,38)
        b.caption:SetJustifyH("LEFT")
        ui.fit(b.caption,13,name=="Gear" and "Known gear" or name)
        b.count = label(b,123,0,43,38,12,"",muted,"RIGHT")
        s.groups[name] = b
    end
    for i,line in ipairs({"One category per item.","Moving an item keeps its","individual pricing rule."}) do
        label(left,15,327+i*21,166,21,12,line,muted)
    end
    s.right = frame(f,205,0,603,440)
    controls(s,s.right,back)
    rows(s,s.right)
    prompt(s)
    f:SetScript("OnUpdate",function()
        if s.group and not s.pending and (s.dirty or #s.queue>0) then s:Load() end
    end)
    return s
end

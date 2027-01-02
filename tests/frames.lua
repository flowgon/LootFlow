-- Record the subset of frame calls the panel makes. No client or display required.
local oldCreate = CreateFrame
local Widget = {}
Widget.__index = Widget
local function new(kind, parent, layer)
    local w = setmetatable({ kind = kind, parent = parent, layer = layer, shown = true,
        children = {}, scripts = {} }, Widget)
    if parent then table.insert(parent.children, w) end
    return w
end
UIParent = new("Frame")
STANDARD_TEXT_FONT = "test"
GameTooltip = { calls = 0 }
function GameTooltip:IsOwned(row) return self.owner == row end
function GameTooltip:SetOwner(row, side) self.owner, self.side = row, side end
function GameTooltip:SetText(text) self.title = text end
function GameTooltip:SetHyperlink(link) self.link, self.calls = link, self.calls + 1 end
function GameTooltip:AddDoubleLine(left, right) self.left, self.right = left, right end
function GameTooltip:AddLine(line) self.hint = line end
function GameTooltip:Show() self.visible = true end
function GameTooltip:Hide() self.visible, self.owner = false, nil end
function CreateFrame(kind, name, parent)
    if not parent then return oldCreate(kind) end
    assert(kind == "Frame" or kind == "Button" or kind == "EditBox")
    return new(kind, parent)
end
function Widget:CreateTexture(_, layer) return new("texture", self, layer) end
function Widget:CreateFontString(_, layer) return new("font", self, layer) end
function Widget:SetAllPoints(parent) self.all = parent end
function Widget:ClearAllPoints() self.x, self.y = nil, nil end
function Widget:SetPoint(anchor, parent, relative, x, y)
    if parent == self.parent then
        assert(anchor == relative or (anchor == "TOP" and relative == "BOTTOM")
            or (anchor == "BOTTOM" and relative == "TOP"))
    end
    self.relative = relative
    self.anchor = anchor
    self.x, self.y = x, -y
end
function GameTooltip:ClearAllPoints() self.anchor = nil end
function GameTooltip:SetPoint(anchor, owner, relative, x, y)
    self.anchor, self.relative, self.y = anchor, relative, y
end
function Widget:GetHeight() return self.h or 1080 end
function Widget:GetParent() return self.parent end
function Widget:GetLeft() return self.x or 0 end
function Widget:GetWidth() return self.w or 1920 end
function Widget:SetScale(scale) self.scale = scale end
function Widget:GetScale() return self.scale or 1 end
function Widget:GetEffectiveScale()
    return self:GetScale() * (self.parent and self.parent:GetEffectiveScale() or 1)
end
function Widget:GetCenter() return self.center or 960, self.centerY or 540 end
function Widget:SetFrameStrata(value) self.strata = value end
function Widget:SetEnabled(value) self.enabled = value end
function Widget:SetAlpha(value) self.alpha = value end
function Widget:SetSize(w, h) self.w, self.h = w, h end
function Widget:SetFont(face, size, flags)
    if failCustomFonts and face ~= STANDARD_TEXT_FONT then return false end
    if self.kind == "EditBox" then
        assert(type(flags) == "string", "EditBox:SetFont requires flags")
        assert(self.auto == false, "Disable autofocus before configuring the input")
        local ancestor = self.parent
        while ancestor and ancestor:IsShown() do ancestor = ancestor.parent end
        assert(self.fontPath or ancestor, "Construct inputs inside a hidden editor")
    end
    self.size, self.fontPath, self.flags = size, face, flags
    return true
end
function Widget:SetTextColor(...) self.color = {...} end
function Widget:SetColorTexture(...) self.color = {...} end
function CreateColor(r,g,b,a) return {r=r,g=g,b=b,a=a} end
function Widget:SetGradient(axis,low,high)
    assert(axis=="HORIZONTAL" or axis=="VERTICAL")
    self.gradient = {axis=axis,low=low,high=high}
end
function Widget:SetTexture(icon) self.icon = icon end
function Widget:SetTexCoord(...) self.coords = {...} end
function Widget:SetRotation(value) self.rotation = value end
function Widget:SetVertexColor(...) self.tint = {...} end
function Widget:SetJustifyH(align) self.align = align end
function Widget:SetWordWrap(value) self.wrap = value end
function Widget:SetText(text) self.text = text end
function Widget:GetText() return self.text or "" end
function Widget:SetAutoFocus(value) self.auto = value end
function Widget:SetFocus() self.focus = true end
function Widget:HighlightText() self.highlighted = true end
function Widget:HasFocus() return self.focus end
function Widget:IsVisible()
    return self.shown and (not self.parent or not self.parent.IsVisible or self.parent:IsVisible())
end
function Widget:ClearFocus() self.focus = false end
function Widget:IsTruncated()
    local plain = self.text:gsub("|T.-|t", "XX"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[\128-\191]", "")
    return #plain * self.size * .52 > self.w
end
function Widget:SetMovable(value) self.movable = value end
function Widget:SetClampedToScreen(value) self.clamped = value end
function Widget:EnableMouse(value) self.mouse = value end
function Widget:EnableMouseWheel(value) self.wheel = value end
function Widget:RegisterForDrag(key) self.drag = key end
function Widget:RegisterForClicks(...) self.clicks = {...} end
function Widget:StartMoving() self.moving = true end
function Widget:StopMovingOrSizing() self.moving = false end
function Widget:SetScript(key, fn) self.scripts[key] = fn end
function Widget:GetScript(key) return self.scripts[key] end
function Widget:HookScript(key, fn)
    local previous = self.scripts[key]
    self.scripts[key] = function(...)
        if previous then previous(...) end
        fn(...)
    end
end
function Widget:Fire(key, ...)
    if self.scripts[key] then self.scripts[key](self, ...) end
end
function Widget:IsShown() return self.shown end
function Widget:Hide() self:SetShown(false) end
function Widget:Show() self:SetShown(true) end
function Widget:SetShown(value)
    if value == self.shown then return end
    self.shown = value
    self:Fire(value and "OnShow" or "OnHide")
end

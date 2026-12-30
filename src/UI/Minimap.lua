local _, addon = ...

local dismiss = addon.Graphite.hideTip

function addon.NewMinimapButton(layout, command, options)
    if not Minimap then return end
    local b = CreateFrame("Button", "LootFlowMinimapButton", Minimap)
    b:SetSize(32, 32)
    b:SetFrameStrata("MEDIUM")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(136467) -- UI-Minimap-Background
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER", b, "CENTER", 0, 0)
    local rim = b:CreateTexture(nil, "ARTWORK")
    rim:SetTexture(136430) -- MiniMap-TrackingBorder
    rim:SetSize(54, 54)
    rim:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    -- Drawers commonly replace the icon's texture coordinates and anchors.
    b.icon = b:CreateTexture(nil, "OVERLAY")
    b.icon:SetTexture("Interface\\AddOns\\LootFlow\\Media\\Brilliant.tga")
    b.icon:SetSize(22, 22)
    b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)

    local angle = layout.minimapAngle
    if type(angle) ~= "number" or not (math.abs(angle) <= math.pi) then
        angle = math.rad(-150)
    end
    local function position()
        if b:GetParent() ~= Minimap then return end
        local x, y = math.cos(angle), math.sin(angle)
        if GetMinimapShape and GetMinimapShape() == "SQUARE" then
            local edge = math.max(math.abs(x), math.abs(y))
            x, y = x / edge, y / edge
        end
        b:ClearAllPoints()
        b:SetPoint("CENTER", Minimap, "CENTER", x * (Minimap:GetWidth()/2 + 5),
            y * (Minimap:GetHeight()/2 + 5))
    end
    local function drag()
        if b:GetParent() ~= Minimap then return end
        local cx, cy = Minimap:GetCenter()
        if not cx or not cy then return end
        local mx, my = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        angle = math.atan2(my/scale - cy, mx/scale - cx)
        layout.minimapAngle = angle
        position()
    end
    local function stop()
        b:SetScript("OnUpdate", nil)
        dismiss(b)
    end
    b:SetScript("OnDragStart", function()
        if b:GetParent() ~= Minimap then return end
        dismiss(b)
        b:SetScript("OnUpdate", drag)
    end)
    b:SetScript("OnDragStop", stop)
    b:SetScript("OnHide", stop)
    b:SetScript("OnShow", position)
    Minimap:HookScript("OnSizeChanged", position)
    b:SetScript("OnEnter", function()
        addon.Graphite.lockouts(b,b,options,false,true)
    end)
    b:SetScript("OnLeave", dismiss)
    b:SetScript("OnClick", function(_, key)
        dismiss(b)
        command(key == "RightButton" and "dashboard" or "toggle")
    end)
    position()
    b:SetShown(layout.minimapHidden ~= true)
    return b
end

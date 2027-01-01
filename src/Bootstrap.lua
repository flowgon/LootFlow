local name, addon = ...

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if (...) ~= name then return end
        self:UnregisterEvent(event)
        addon.sessionClock = addon.NewClock(GetTime)
        self:RegisterEvent("PLAYER_LOGIN")
        return
    end
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent(event)
        addon.controller = addon.Connect()
        addon.RegisterKills(self, addon.controller)
        if addon.Resets then addon.Resets.Connect(self,addon.controller) end
        local unavailable = {}
        for _, key in ipairs({
            "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED",
            "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "ZONE_CHANGED_NEW_AREA", "CHAT_MSG_SYSTEM",
            "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "GET_ITEM_INFO_RECEIVED",
            "UNIT_SPELLCAST_SUCCEEDED", "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED",
        }) do
            -- One missing event must not disable later subscriptions.
            local ok, registered = pcall(self.RegisterEvent, self, key)
            if not ok or registered == false then unavailable[#unavailable + 1] = key end
        end
        if #unavailable > 0 then
            DEFAULT_CHAT_FRAME:AddMessage("LootFlow  Unavailable events: " .. table.concat(unavailable, ", "))
        end
        return
    end
    local c = addon.controller
    if event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
        addon.Graphite.refreshPixels()
        if c.editor and c.editor.attached then c.editor:Place() end
        local tools = c.panel.tools
        if tools and tools.original then
            tools:Toolbar(false)
            tools:RenderAll()
            tools:Refresh()
        elseif c.feed and c.feed.frame:IsShown() then
            c.feed:Position(c.feed.native or addon.FeedOptions(c.panel.layout))
        end
    elseif event == "CHAT_MSG_ADDON" then
        addon.Resets.Receive(c,...)
    elseif event == "UNIT_DIED" then
        addon.UnitDied(c, ...)
    elseif event == "BOSS_KILL" or event == "ENCOUNTER_END" then
        addon.Encounter(c,event,...)
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        addon.CombatEvent(c)
    elseif event == "PLAYER_LOGOUT" then
        c:Save()
        c:SaveExits()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, _, spell = ...
        if unit == "player" and spell == 13262 then c:Disenchanted() end
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        c:LootWindow()
    elseif event == "LOOT_CLOSED" then
        c:CloseLoot()
    elseif event == "PLAYER_ENTERING_WORLD" then
        local _, reload = ...
        c:EnterWorld(reload)
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        c:Zone()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        local id, success = ...
        if success then c:Resolve(id) end
        if success and c.feed then c.feed:Resolve(id) end
        local d = c.dashboard
        if success and d and d.inSessions and d.frame:IsShown() then d.sessions:ItemReady(id) end
        if d and d.inSettings and d.frame:IsShown() then d.preferences:ItemReady(id,success) end
        if success and d and d.inLoot and d.frame:IsShown() then d.loot:ItemReady(id) end
    else
        c:Chat(event, (...), select(11, ...))
    end
end)

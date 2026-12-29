local frames, seconds = {}, 0
local api = { actions = {} }
date, time = os.date, os.time
function UnitName() return "Vale" end
function GetRealmName() return "Test Realm" end

function GetTime()
    return seconds
end

function api.advance(delta)
    assert(delta >= 0, "Test time cannot go backwards")
    seconds = seconds + delta
end

function CreateFrame(kind)
    assert(kind == "Frame", "Unsupported frame type")
    local frame = { registered = {} }
    function frame:RegisterEvent(event)
        if api.unavailable == event then error("Unsupported test event") end
        self.registered[event] = true
    end
    function frame:UnregisterEvent(event)
        self.registered[event] = nil
    end
    function frame:SetScript(script, callback)
        assert(script == "OnEvent", "Unsupported script")
        self.handler = callback
    end
    frames[#frames + 1] = frame
    return frame
end

function api.emit(event, ...)
    for _, frame in ipairs(frames) do
        if frame.registered[event] then
            frame.handler(frame, event, ...)
        end
    end
end

-- Record attempted actions in memory only.
function ResetInstances()
    table.insert(api.actions, "reset")
end
function SendChatMessage()
    table.insert(api.actions, "chat")
end

return api

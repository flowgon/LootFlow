local _, addon = ...

-- A running interval belongs to one client process. Only elapsed time can
-- cross a logout boundary, never the previous process's start timestamp.
function addon.NewClock(now, elapsed)
    local accumulated = elapsed or 0
    local started
    local clock = {}

    function clock:Resume()
        if not started then
            started = now()
        end
    end

    function clock:Elapsed()
        if started then
            return accumulated + (now() - started)
        end
        return accumulated
    end

    function clock:Pause()
        accumulated = self:Elapsed()
        started = nil
    end

    return clock
end

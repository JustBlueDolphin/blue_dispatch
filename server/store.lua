-- Changes to live calls never yield between checking permissions, changing state and publishing it.
-- Queue the SQL in the same order. Each batch is atomic and replayable, including its numbered log entries.
local store = {}
local pending, running = {}, false
local function drain()
    while #pending > 0 do
        local batch = pending
        pending = {}
        local ok, saved = pcall(MySQL.transaction.await, batch)
        while not ok or not saved do
            lib.print.error('Dispatch changes waiting for the database, retrying in 5 seconds')
            Wait(5000)
            ok, saved = pcall(MySQL.transaction.await, batch)
        end
    end
    running = false
end

function store.add(sql, values)
    pending[#pending + 1] = { query = sql, values = values }
    if running then return end
    running = true
    CreateThread(drain)
end

-- Reads following a write wait for committed history, never report stale data as current.
function store.flush()
    for _ = 1, 100 do
        if not running then return end
        Wait(20)
    end
    error('History is still saving')
end

return store

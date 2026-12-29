-- Live mutations never yield halfway through updating the board. A single writer commits
-- their SQL in order. Keep statements replayable (absolute values and numbered log rows).
local store = {}
local pending, active = {}, nil
local issued, committed = 0, 0
local running, stalled = false, false
local journalKey, journalled
local HIGH_WATER <const> = 512

-- A resource-local write-ahead copy covers a restart during a transaction, including
-- the gap between the commit and clearing the copy. Replay precedes the live snapshot.
function store.recover()
    if not GetResourceKvpString or not SetResourceKvp or not DeleteResourceKvp then return end
    local key = 'dispatch:pending:v1:' .. assert(MySQL.scalar.await('SELECT DATABASE()'))
    local raw = GetResourceKvpString(key)
    if raw then
        local ok, batches = pcall(json.decode, raw)
        assert(ok and type(batches) == 'table' and #batches > 0, 'Unreadable pending dispatch journal')
        for _, batch in ipairs(batches) do
            assert(type(batch) == 'table' and #batch > 0, 'Invalid pending dispatch batch')
            assert(MySQL.transaction.await(batch), 'Could not replay pending dispatch changes')
        end
        DeleteResourceKvp(key)
        lib.print.info('Recovered pending dispatch changes')
    end
    journalKey = key
end

local function checkpoint()
    if not journalKey or journalled == issued then return end
    local batches = {}
    if active then batches[1] = active end
    if #pending > 0 then batches[#batches + 1] = pending end
    if #batches == 0 then return end
    local ok = pcall(function()
        local raw = assert(json.encode(batches))
        SetResourceKvp(journalKey, raw)
        assert(GetResourceKvpString(journalKey) == raw)
    end)
    if ok then
        journalled = issued
    else
        lib.print.error('Dispatch could not journal unsaved changes. Keep the resource running until they commit.')
    end
end

if AddEventHandler then
    AddEventHandler('onResourceStop', function(name)
        if name == GetCurrentResourceName() then checkpoint() end
    end)
end

local function drain()
    while #pending > 0 do
        active, pending = pending, {}
        checkpoint()
        local ok, saved = pcall(MySQL.transaction.await, active)
        while not ok or not saved do
            stalled = true
            checkpoint()
            lib.print.error(('%d dispatch statements waiting for the database. Retrying in 5 seconds.'):format(issued - committed))
            Wait(5000)
            ok, saved = pcall(MySQL.transaction.await, active)
        end
        committed = committed + #active
        active, stalled = nil, false
    end
    running = false
    if journalKey and journalled then
        DeleteResourceKvp(journalKey)
        journalled = nil
    end
end

-- Apply backpressure at the start of a mutation, never halfway through a group action.
-- In-flight writes and mandatory disconnect cleanup can still finish in order.
function store.canWrite()
    if stalled or issued - committed >= HIGH_WATER then
        return false, 'Dispatch is waiting for the database. Try again shortly.'
    end
    return true
end

function store.add(sql, values)
    issued = issued + 1
    pending[#pending + 1] = { query = sql, values = values }
    if running then return end
    running = true
    CreateThread(drain)
end

-- Wait for this operation's last statement, even when a busy shift keeps adding more.
function store.confirm()
    local target = issued
    if committed >= target then return true end
    checkpoint()
    for _ = 1, 100 do
        if stalled then break end
        Wait(20)
        if committed >= target then return true end
    end
    return false, 'The board changed but the database has not confirmed the save. Check before retrying.'
end

function store.flush()
    if not store.confirm() then error('History is still saving') end
end

return store

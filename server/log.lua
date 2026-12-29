local store = require 'server.store'
local viewers = require 'server.viewers'
local policy = require 'shared.policy'

local log = {}
local watching = {}

local function visibleEntry(v, entry)
    if v.service == 'police' and entry.kind == 'handover' then
        return { at = entry.at, kind = entry.kind, who = entry.who, text = 'Transport updated' }
    end
    return entry
end

function log.clear(src)
    watching[src] = nil
end

function log.add(call, kind, who, text)
    local entry = { at = os.time(), kind = kind, who = who, text = policy.text(text, 600) or kind }
    call.logCount = (call.logCount or 0) + 1
    store.add([[INSERT INTO blue_dispatch_log (call_id, seq, at, kind, who, text)
        VALUES (?, ?, FROM_UNIXTIME(?), ?, NULLIF(?, ''), ?) ON DUPLICATE KEY UPDATE seq = seq]],
        { call.id, call.logCount, entry.at, kind, who or '', entry.text })
    for src, watch in pairs(watching) do
        if watch.id == call.id then
            local v = viewers.current[src]
            if v and v.citizenid == watch.cid and policy.canSee(v, call) then
                TriggerClientEvent('blue_dispatch:client:panel', src, 'log', { id = call.id, entry = visibleEntry(v, entry) })
            else
                watching[src] = nil
            end
        end
    end
end

function log.read(id, v)
    local entries = MySQL.query.await([[SELECT UNIX_TIMESTAMP(at) AS at, kind, who, text FROM blue_dispatch_log
        WHERE call_id = ? ORDER BY seq]], { id }) or {}
    if v and v.service == 'police' then
        for i, entry in ipairs(entries) do entries[i] = visibleEntry(v, entry) end
    end
    return entries
end

function log.watch(v, call)
    -- A write may land while a query yields. Subscribe only at a consistent boundary.
    for _ = 1, 3 do
        store.flush()
        local entries = log.read(call.id, v)
        if call.status ~= 'open' or not viewers.same(v) or not policy.canSee(v, call) then break end
        if #entries == call.logCount then
            watching[v.src] = { id = call.id, cid = v.citizenid }
            return { ok = true, log = entries }
        end
    end
    return { ok = false, error = 'Call changed, open it again' }
end

return log

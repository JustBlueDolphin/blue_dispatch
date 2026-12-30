-- Server-only projections for the paired tablet. Use the same live service and duty rules as CAD.
local board = require 'server.board'
local calls = require 'server.calls'
local policy = require 'shared.policy'
local viewers = require 'server.viewers'
local settings = require 'server.settings'
local options = require 'server.mdtOptions'

local function viewer(src)
    if type(src) == 'number' and src > 0 then return viewers.resolve(src) end
end

exports('GetMdtBoard', function(src)
    if not options.allows(GetInvokingResource(), 'liveBoard') then return nil, 'dispatch_unavailable' end
    local v = viewer(src)
    if not v then return nil, 'no_permission' end
    local units, positions = board.mdtSnapshot()
    if not units then return nil, 'dispatch_unavailable' end

    local out = { me = { citizenid = v.citizenid, service = v.service }, calls = {}, units = {} }
    local onMap, incoming, visible = settings.get().unitsOnMap, {}, {}
    if v.service == 'hospital' then
        for _, c in pairs(calls.active) do
            if c.handover and c.transportUnit then incoming[c.transportUnit] = true end
        end
    end
    for _, u in ipairs(units) do
        local cid = u.citizenid
        local transport = incoming[cid] and u.service == 'ems'
        if policy.seesUnit(v, u) or transport then
            local row = { citizenid = cid, service = u.service, callsign = u.callsign, name = u.name, status = u.status }
            local p = onMap and (v.service ~= 'hospital' or transport) and positions[cid]
            if p then row.x, row.y = p[1], p[2] end
            out.units[#out.units + 1], visible[cid] = row, true
        end
    end
    for _, c in pairs(calls.active) do
        if policy.canSee(v, c) then
            local crew = {}
            for cid in pairs(c.units) do
                if visible[cid] then crew[#crew + 1] = cid end
            end
            table.sort(crew)
            out.calls[#out.calls + 1] = { id = c.id, code = c.code, title = c.title, priority = c.priority,
                x = c.x, y = c.y, created = c.created, status = c.status, service = c.service,
                shared = c.shared == true, units = crew }
        end
    end
    return out
end)

-- No call description, caller contact, radio, bed or patient details in the report feed.
-- Dispatch writes the log in sequence. Read a bounded tail without flushing the global write queue.
exports('GetCallUpdates', function(src, id)
    local caller = GetInvokingResource()
    if not options.allows(caller, 'syncUpdates') then return nil, 'dispatch_unavailable' end
    local v = viewer(src)
    if not v then return nil, 'no_permission' end
    id = policy.int(id, 1, 4294967295)
    if not id then return nil, 'bad_request' end
    local active = calls.get(id)
    local call = active
    if not call then
        local row = MySQL.single.await([[SELECT service, shared, status, handover FROM blue_dispatch_calls
            WHERE id = ? AND status = 'closed']], { id })
        if not row then return nil, 'dispatch_unavailable' end
        call = calls.unpack(row)
    end
    if not policy.canSee(v, call) then return nil, 'restricted' end
    local rows = MySQL.query.await([[SELECT seq, UNIX_TIMESTAMP(at) AS at, kind, who, text FROM blue_dispatch_log
        WHERE call_id = ? ORDER BY seq DESC LIMIT 100]], { id })
    if not rows or not options.allows(caller, 'syncUpdates') then return nil, 'dispatch_unavailable' end
    if not viewers.same(v) or not policy.canSee(v, call) then return nil, 'restricted' end
    if calls.get(id) ~= active then return nil, 'dispatch_unavailable' end
    local out = {}
    for i = #rows, 1, -1 do
        local entry = rows[i]
        out[#out + 1] = { at = entry.at, by = entry.who, kind = entry.kind,
            text = entry.kind == 'handover' and 'Transport updated' or entry.text }
    end
    return out, { total = rows[1] and rows[1].seq or 0, status = call.status }
end)

return true

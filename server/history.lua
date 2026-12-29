local policy = require 'shared.policy'
local config = require 'shared.config'
local calls = require 'server.calls'
local log = require 'server.log'
local store = require 'server.store'
local viewers = require 'server.viewers'

local history = {}

local function failed()
    return { ok = false, error = 'Call not found or access changed' }
end

-- Apply the same scope as policy.canSee before counting, searching or paginating.
local function scope(v)
    if v.service == 'dispatch' then return '1 = 1' end
    if v.service == 'hospital' then return "(c.service = 'hospital' OR c.handover IS NOT NULL)" end
    if v.service == 'ems' then return "(c.service = 'ems' OR (c.service = 'police' AND c.shared = 1))" end
    return "(c.service = 'police' OR (c.service = 'ems' AND c.shared = 1))"
end

local function hydrate(rows)
    local ids, index = {}, {}
    for _, row in ipairs(rows) do
        ids[#ids + 1] = row.id
        index[row.id] = calls.unpack(row)
    end
    if #ids == 0 then return end
    local units = MySQL.query.await([[SELECT call_id, citizenid, name, callsign, service,
        UNIX_TIMESTAMP(attached_at) AS attached, UNIX_TIMESTAMP(arrived_at) AS arrived,
        UNIX_TIMESTAMP(left_at) AS departed, assigned_by AS assignedBy
        FROM blue_dispatch_units WHERE call_id IN (]] .. string.rep('?,', #ids - 1) .. '?)', ids)
    for _, u in ipairs(units) do
        local c = index[u.call_id]
        u.call_id = nil
        c.units[u.citizenid] = u
        if u.arrived then
            -- Older reassignments overwrote the first join. Arrival is the latest possible first join.
            u.attached = math.min(u.attached, u.arrived)
            local response = math.max(0, u.arrived - c.created)
            c.responseSeconds = math.min(c.responseSeconds or response, response)
        end
    end
end

function history.search(v, data)
    local page = policy.int(data.page or 1, 1, 100000)
    local days = policy.int(data.days, 1, 3650)
    local service = policy.text(data.service, 12)
    if not page or data.days and not days or service and not policy.SERVICES[service] then return failed() end
    local query = calls.select .. "c.status = 'closed' AND " .. scope(v)
    local args = {}
    local function add(condition, value)
        query = query .. ' AND ' .. condition
        args[#args + 1] = value
    end
    local code, text = policy.text(data.code, 12), policy.text(data.text, 80)
    if service then add('c.service = ?', service) end
    if code then add('c.code = ?', code) end
    if days then add('c.closed_at >= FROM_UNIXTIME(?)', os.time() - days * 86400) end
    if data.mine == true then
        add('EXISTS (SELECT 1 FROM blue_dispatch_units u WHERE u.call_id = c.id AND u.citizenid = ?)', v.citizenid)
    end
    if text then
        add([[LOCATE(?, CONCAT_WS(' ', c.id, c.code, c.title, c.description, c.outcome, c.outcome_note, c.vehicle)) > 0]], text)
    end
    args[#args + 1] = (page - 1) * 25
    store.flush()
    local rows = MySQL.query.await(query .. ' ORDER BY c.closed_at DESC, c.id DESC LIMIT 26 OFFSET ?', args)
    local more = #rows > 25
    rows[26] = nil
    hydrate(rows)
    if not viewers.same(v) then return failed() end
    local results = {}
    for _, c in ipairs(rows) do
        if not calls.active[c.id] and policy.canSee(v, c) then results[#results + 1] = calls.view(c, v) end
    end
    return { ok = true, rows = results, more = more }
end

local reopening = {}
local function closed(v, id, reopen)
    store.flush()
    local row = MySQL.single.await(calls.select .. "c.status = 'closed' AND c.id = ? AND " .. scope(v), { id })
    if not row or calls.active[id] then return failed() end
    if reopen then
        local call = calls.unpack(row)
        if not viewers.same(v) or not policy.canEdit(v, call) or not calls.reopen(call, viewers.name(v)) then return failed() end
        return { ok = true, id = id }
    end
    hydrate({ row })
    local entries = log.read(id, v)
    if not viewers.same(v) or calls.active[id] or not policy.canSee(v, row) or #entries ~= row.logCount then return failed() end
    return { ok = true, call = calls.view(row, v), log = entries }
end

function history.info(v, data, reopen)
    local id = policy.int(data.id, 1, 4294967295)
    if not id or calls.active[id] or reopening[id] then return failed() end
    if not reopen then return closed(v, id, false) end
    reopening[id] = true
    local ok, result = pcall(closed, v, id, true)
    reopening[id] = nil
    return ok and result or failed()
end

function history.stats(v, data)
    local days = policy.int(data.days, 1, 30)
    if days ~= 1 and days ~= 7 and days ~= 30 then return failed() end
    local args = { os.time() - days * 86400 }
    local where = ' WHERE c.created_at >= FROM_UNIXTIME(?) AND ' .. scope(v)
    store.flush()
    local codes = MySQL.query.await([[SELECT c.code, COUNT(*) AS n,
        SUM(GREATEST(0, TIMESTAMPDIFF(SECOND, c.created_at, r.arrival))) AS seconds, COUNT(r.arrival) AS responded
        FROM blue_dispatch_calls c LEFT JOIN (SELECT call_id, MIN(arrived_at) AS arrival
        FROM blue_dispatch_units WHERE arrived_at IS NOT NULL GROUP BY call_id) r ON r.call_id = c.id]]
        .. where .. ' GROUP BY c.code ORDER BY n DESC, c.code', args)
    local roster = MySQL.query.await([[SELECT u.citizenid, MAX(u.name) AS name, MAX(u.callsign) AS callsign,
        COUNT(*) AS calls, ROUND(AVG(GREATEST(0, TIMESTAMPDIFF(SECOND, c.created_at, u.arrived_at)))) AS avgResponse
        FROM blue_dispatch_calls c JOIN blue_dispatch_units u ON u.call_id = c.id]]
        .. where .. ' GROUP BY u.citizenid ORDER BY calls DESC, name', args)
    if not viewers.same(v) then return failed() end
    local count, seconds, responded, open = 0, 0, 0, 0
    for _, row in ipairs(codes) do
        count, seconds, responded = count + row.n, seconds + (row.seconds or 0), responded + row.responded
        row.label = config.codes[row.code] and config.codes[row.code].label or row.code
        row.seconds, row.responded = nil, nil
    end
    for _, u in ipairs(roster) do u.avgResponse = tonumber(u.avgResponse) end
    for _, call in pairs(calls.active) do
        if policy.canSee(v, call) then open = open + 1 end
    end
    return { ok = true, calls = count, perCode = codes, perUnit = roster, open = open,
        avgResponse = responded > 0 and math.floor(seconds / responded + 0.5) or nil }
end

function history.caller(src, data)
    store.flush()
    local rows = MySQL.query.await([[SELECT id, title, status, UNIX_TIMESTAMP(created_at) AS created
        FROM blue_dispatch_calls WHERE caller = ? AND origin IN ('911', '311') ORDER BY id DESC LIMIT 5]],
        { data.citizenid })
    local now = viewers.player(src)
    if not now or now.citizenid ~= data.citizenid then return failed() end
    for _, r in ipairs(rows) do
        local call = calls.active[r.id]
        r.status, r.units, r.state = nil, 0, call and 'received' or 'closed'
        if call then
            for _, u in pairs(call.units) do
                r.units = r.units + 1
                if u.arrived then r.state = 'onscene' elseif r.state ~= 'onscene' then r.state = 'enroute' end
            end
        end
        r.canCancel = calls.canCancel(call)
    end
    return { ok = true, calls = rows }
end

return history

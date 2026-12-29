-- Active calls live in memory. The only yield in a new call is its reserved insert.
local policy = require 'shared.policy'
local settings = require 'server.settings'
local viewers = require 'server.viewers'
local store = require 'server.store'
local log = require 'server.log'

local calls = { active = {} }
local dedupe = {}
local MAX_UNITS <const> = 32
local MAX_UPDATES <const> = 12
local TRACKER_TIMEOUT <const> = 30

local function rememberUpdate(call, entry)
    local list = call.callerUpdates or {}
    list[#list + 1] = entry
    if #list > MAX_UPDATES then table.remove(list, 1) end
    call.callerUpdates = list
end

local function runtimeState(c)
    return json.encode({
        revision = c.revision, callerUpdates = c.callerUpdates, cleared = c.cleared,
        lastReportAt = c.lastReportAt, basePriority = c.basePriority, hadArrival = c.hadArrival,
        remindAfter = c.remindAfter, follows = c.follows, followUntil = c.followUntil,
        transported = c.transported,
    })
end

local function unitList(call)
    local out = {}
    for _, u in pairs(call.units) do out[#out + 1] = u end
    table.sort(out, function(a, b)
        if a.attached == b.attached then return a.citizenid < b.citizenid end
        return a.attached < b.attached
    end)
    return out
end

function calls.ownsDistress(call, cid)
    return cid ~= nil and not call.cleared and (call.origin == 'backup' or call.origin == 'panic')
        and (call.follows == cid or call.caller == cid or call.incidentKey == call.origin .. ':' .. cid)
end

function calls.canCancel(call)
    return call ~= nil and not call.hadArrival and not call.handover and not call.transported
end

function calls.view(call, v)
    local handover = call.handover
    if handover and v.service == 'police' then
        handover = { hospital = handover.hospital, label = handover.label }
    end
    return {
        id = call.id, service = call.service, shared = call.shared, code = call.code, title = call.title,
        description = call.description, priority = call.priority, status = call.status,
        x = call.x, y = call.y, z = call.z, created = call.created, updated = call.updated, origin = call.origin,
        callerNumber = call.callerNumber, vehicle = call.vehicle, tracker = call.tracker,
        bed = v.service ~= 'police' and call.bed or nil,
        units = unitList(call), mine = call.units[v.citizenid] ~= nil, canEdit = policy.canEdit(v, call),
        distance = call.distance, reports = call.reports, radius = call.radius, primary = call.primary, backup = call.backup,
        follows = call.follows, handover = handover, logCount = call.logCount, anonymous = call.anonymous,
        transportUnit = call.transportUnit, cleared = call.cleared == true, revision = call.revision,
        callerUpdates = call.callerUpdates, ownDistress = calls.ownsDistress(call, v.citizenid),
        closed = call.closed, closedBy = call.closedBy, outcome = call.outcome, outcomeNote = call.outcomeNote,
        responseSeconds = call.responseSeconds,
    }
end

function calls.snapshot(v)
    local out = {}
    for _, call in pairs(calls.active) do
        if policy.canSee(v, call) then out[#out + 1] = calls.view(call, v) end
    end
    table.sort(out, function(a, b) return a.id > b.id end)
    return out
end

function calls.push(call, before, reason, only)
    for src, v in pairs(viewers.current) do
        if call.status == 'open' and policy.canSee(v, call) then
            local notify = not only or only == v.citizenid or only == v.service
                or type(only) == 'table' and only[v.citizenid]
            TriggerClientEvent('blue_dispatch:client:call', src, calls.view(call, v), notify and reason or nil)
        elseif policy.canSee(v, call) or (before and policy.canSee(v, before)) then
            TriggerClientEvent('blue_dispatch:client:call', src, { id = call.id, status = 'closed' }, nil)
        end
    end
end

function calls.tone(call, name, attachedOnly)
    for src, v in pairs(viewers.current) do
        if policy.canSee(v, call) and (not attachedOnly or call.units[v.citizenid]) then
            TriggerClientEvent('blue_dispatch:client:panel', src, 'tone', { name = name })
        end
    end
end

local function saveUnit(call, u, left)
    store.add([[INSERT INTO blue_dispatch_units
        (call_id, citizenid, name, callsign, service, attached_at, arrived_at, left_at, assigned_by)
        VALUES (?, ?, ?, NULLIF(?, ''), ?, FROM_UNIXTIME(?), FROM_UNIXTIME(NULLIF(?, 0)),
        FROM_UNIXTIME(NULLIF(?, 0)), NULLIF(?, '')) ON DUPLICATE KEY UPDATE
        name = VALUES(name), callsign = VALUES(callsign), service = VALUES(service),
        attached_at = LEAST(attached_at, VALUES(attached_at)),
        arrived_at = COALESCE(LEAST(arrived_at, VALUES(arrived_at)), arrived_at, VALUES(arrived_at)),
        left_at = VALUES(left_at), assigned_by = VALUES(assigned_by)]],
        { call.id, u.citizenid, u.name, u.callsign or '', u.service, u.attached, u.arrived or 0,
          left and os.time() or 0, u.assignedBy or '' })
end

local function touch(c)
    c.updated = os.time()
    c.revision = (c.revision or 0) + 1
    c.savedAt = c.updated
    store.add([[UPDATE blue_dispatch_calls SET shared = ?, status = ?, x = ?, y = ?, z = ?,
        bed = NULLIF(?, ''), tracker = ?, updated_at = FROM_UNIXTIME(?), closed_at = FROM_UNIXTIME(NULLIF(?, 0)),
        title = ?, description = ?, priority = ?, reports = ?, radius = NULLIF(?, 0),
        primary_unit = NULLIF(?, ''), backup = NULLIF(?, ''), outcome = NULLIF(?, ''),
        outcome_note = NULLIF(?, ''), closed_by = NULLIF(?, ''), handover = NULLIF(?, ''),
        incident_key = NULLIF(?, ''), reminders = ?, runtime_state = ?, created_at = FROM_UNIXTIME(?) WHERE id = ?]], {
        c.shared and 1 or 0, c.status, c.x, c.y, c.z, c.bed and json.encode(c.bed) or '',
        c.tracker and 1 or 0, c.updated, c.closed or 0, c.title, c.description, c.priority, c.reports,
        c.radius or 0, c.primary or '', c.backup or '', c.outcome or '', c.outcomeNote or '', c.closedBy or '',
        c.handover and json.encode(c.handover) or '', c.incidentKey or '', c.reminders or 0, runtimeState(c), c.created, c.id,
    })
end

function calls.change(call, kind, who, text, reason, only, before)
    log.add(call, kind, who, text)
    if kind == 'caller' then rememberUpdate(call, { at = os.time(), seq = call.logCount, text = text }) end
    touch(call)
    calls.push(call, before, reason, only)
end

function calls.create(data)
    if store.canWrite and not store.canWrite() then return nil, false end
    for k, d in pairs(dedupe) do
        if d.expires and d.expires <= os.time() then dedupe[k] = nil end
    end
    local waited = 0
    while data.key and dedupe[data.key] and dedupe[data.key].token do
        local reservation = dedupe[data.key]
        if data.shared then reservation.share = true end
        if waited >= 50 then return nil, false end
        Wait(100)
        if reservation.cancelled then return nil, false end
        waited = waited + 1
    end
    local existing = data.key and dedupe[data.key] and calls.active[dedupe[data.key].id]
    if existing then
        existing.reports = existing.reports + 1
        existing.lastReportAt = os.time()
        if data.tracker then existing.tracker, existing.lastPing = true, os.time() end
        if data.shared and not existing.shared then
            existing.shared = true
            log.add(existing, 'shared', nil, 'Shared with police and EMS')
        end
        if data.moves then
            existing.x, existing.y, existing.z = data.coords.x, data.coords.y, data.coords.z
            existing.radius = data.radius
        end
        local escalated = data.priority < existing.priority
        if existing.basePriority and not data.backup then
            existing.basePriority = math.min(existing.basePriority, data.priority)
        end
        if data.backup and existing.backup ~= 'code3' then existing.backup = data.backup end
        if escalated or data.reason == 'panic' or data.backup then
            existing.priority = math.min(existing.priority, data.priority)
            existing.cleared, existing.remindAfter, existing.reminders = nil, os.time(), 0
        end
        if data.follows then
            existing.follows, existing.followUntil = data.follows, os.time() + 600
        end
        calls.change(existing, 'reported', data.who, data.origin:find('^auto:') and data.description or data.title,
            data.reason or (escalated and 'new' or nil))
        return existing, true
    end

    local now = os.time()
    local call = {
        service = data.service, shared = data.shared == true, code = data.code, title = data.title,
        description = data.description or '', priority = data.priority, status = 'open',
        x = data.coords.x, y = data.coords.y, z = data.coords.z, origin = data.origin,
        caller = data.caller, callerNumber = data.callerNumber, vehicle = data.vehicle, tracker = data.tracker == true,
        created = now, updated = now, units = {}, anonymous = data.anonymous == true,
        reports = 1, radius = data.radius, logCount = 0, savedAt = now, reminders = 0,
        follows = data.follows, followUntil = data.follows and now + 600, backup = data.backup,
        incidentKey = data.lifetime and data.key or nil,
        lastReportAt = now, lastPing = data.tracker and now, revision = 1,
    }

    local token = {}
    if data.key then dedupe[data.key] = { token = token } end
    local ok, id = pcall(MySQL.insert.await, [[INSERT INTO blue_dispatch_calls (service, shared, code, title,
        description, priority, status, x, y, z, origin, caller, caller_number, vehicle, tracker, created_at,
        updated_at, anonymous, radius, backup, incident_key, runtime_state)
        VALUES (?, ?, ?, ?, ?, ?, 'open', ?, ?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), NULLIF(?, ''), ?,
            FROM_UNIXTIME(?), FROM_UNIXTIME(?), ?, NULLIF(?, 0), NULLIF(?, ''), NULLIF(?, ''), ?)]], {
        call.service, call.shared and 1 or 0, call.code, call.title, call.description, call.priority,
        call.x, call.y, call.z, call.origin, call.caller or '', call.callerNumber or '',
        call.vehicle and json.encode(call.vehicle) or '', call.tracker and 1 or 0, now, now,
        call.anonymous and 1 or 0, call.radius or 0, call.backup or '', call.incidentKey or '', runtimeState(call),
    })
    local mine = data.key and dedupe[data.key] and dedupe[data.key].token == token
    if not ok or not id or id == 0 then
        if mine then dedupe[data.key] = nil end
        error('call insert failed')
    end
    call.id = id
    calls.active[id] = call
    log.add(call, 'created', data.who, call.title)
    if data.tracker and data.key and not mine then
        -- A stop event can arrive while the insert yields. Never announce a cancelled pin.
        calls.close(call, nil, 'other', 'Tracking stopped before the first ping')
        return nil, false
    end
    if mine and dedupe[data.key].share and not call.shared then
        call.shared = true
        touch(call)
    end
    if mine then
        local reservation = { id = id }
        if not data.lifetime then reservation.expires = os.time() + (data.keySeconds or 30) end
        dedupe[data.key] = reservation
    elseif call.incidentKey then
        -- A server revive superseded this insert. Never restore the old link on this or a later start.
        call.incidentKey = nil
        touch(call)
    end
    calls.push(call, nil, data.reason)
    if call.service == 'police' or call.shared then
        TriggerEvent('blue_dispatch:server:callCreated', {
            id = id, service = call.service, shared = call.shared, code = call.code, title = call.title,
            x = call.x, y = call.y, z = call.z, origin = call.origin, radius = call.radius,
            sceneCoords = data.sceneCoords,
        })
    end
    return call, false
end

function calls.forget(key)
    local old = dedupe[key]
    if not old then return end
    old.cancelled = true
    dedupe[key] = nil
    local c = calls.active[old.id]
    if c and c.incidentKey == key then
        c.incidentKey = nil
        store.add('UPDATE blue_dispatch_calls SET incident_key = NULL WHERE id = ?', { c.id })
    end
end

function calls.forUnit(cid, except)
    local best
    for id, c in pairs(calls.active) do
        if id ~= except and c.units[cid] and (not best or c.units[cid].attached > best.units[cid].attached
            or c.units[cid].attached == best.units[cid].attached and id > best.id) then best = c end
    end
    return best
end

function calls.restoreStatus(cid, except)
    local v = viewers.byCitizen(cid)
    local s = v and viewers.status(cid)
    if v and (s == 'enroute' or s == 'onscene' or s == 'transporting') then
        for id, c in pairs(calls.active) do
            if id ~= except and c.transportUnit == cid and c.handover then
                viewers.setStatus(v, 'transporting')
                return
            end
        end
        local other = calls.forUnit(cid, except)
        viewers.setStatus(v, other and (other.units[cid].arrived and 'onscene' or 'enroute') or 'available')
    end
end

function calls.canAttach(call, members)
    local count = 0
    for _ in pairs(call.units) do count = count + 1 end
    for _, v in ipairs(members) do
        if not call.units[v.citizenid] then count = count + 1 end
    end
    if count > MAX_UNITS then return false, 'Not enough space on call #' .. call.id end
    return true
end

-- Preflight without yielding, then publish the final roster once to each viewer.
function calls.attachMany(call, members, by)
    local ok, err = calls.canAttach(call, members)
    if not ok then return false, err end
    local added = {}
    for _, v in ipairs(members) do
        local cid = v.citizenid
        if not call.units[cid] then
            local u = { citizenid = cid, name = v.name, callsign = v.callsign, service = v.service,
                attached = os.time(), assignedBy = by }
            call.units[cid], added[cid] = u, true
            call.primary = call.primary or cid
            saveUnit(call, u)
            if viewers.status(cid) ~= 'transporting' then viewers.setStatus(v, 'enroute') end
            log.add(call, by and 'assigned' or 'attached', by or viewers.name(v),
                by and ('Assigned ' .. viewers.name(v)) or 'En route')
        end
    end
    if next(added) then
        touch(call)
        calls.push(call, nil, by and 'assigned' or nil, added)
    end
    return true
end

function calls.attach(call, v, by)
    return calls.attachMany(call, { v }, by)
end

function calls.arrive(call, v)
    local u = call.units[v.citizenid]
    if not u or u.arrived then return end
    u.arrived = os.time()
    call.hadArrival = true
    saveUnit(call, u)
    if viewers.status(u.citizenid) == 'enroute' then viewers.setStatus(v, 'onscene') end
    calls.change(call, 'arrived', viewers.name(v), ('On scene after %d seconds'):format(u.arrived - call.created))
end

local function removeUnit(call, cid, who, decline, keepFollows)
    local u = call.units[cid]
    if not u then return end
    call.units[cid] = nil
    if not next(call.units) then call.remindAfter, call.reminders = os.time(), 0 end
    saveUnit(call, u, true)
    if call.primary == cid then
        local first = unitList(call)[1]
        call.primary = first and first.citizenid
    end
    if not keepFollows and call.follows == cid then call.follows = nil end
    if call.handover and call.transportUnit == cid then
        call.handover, call.transportUnit = nil, nil
        log.add(call, 'handover', viewers.name(u), 'Transport cancelled')
    end
    calls.restoreStatus(cid, call.id)
    log.add(call, decline and 'declined' or 'detached', who or viewers.name(u),
        decline and 'Declined assignment' or ('Detached ' .. viewers.name(u)))
end

function calls.detachMany(call, members, who, decline, keepFollows)
    local before = { service = call.service, shared = call.shared, handover = call.handover }
    local changed = false
    for _, member in ipairs(members) do
        if call.units[member.citizenid] then
            removeUnit(call, member.citizenid, who, decline, keepFollows)
            changed = true
        end
    end
    if not changed then return false end
    if before.handover and not call.handover then
        for other, unit in pairs(call.units) do
            if not policy.canSee(unit, call) then removeUnit(call, other) end
        end
    end
    touch(call)
    calls.push(call, before)
    return true
end

function calls.detach(call, cid, who, decline, keepFollows)
    local unit = call.units[cid]
    if unit then return calls.detachMany(call, { unit }, who, decline, keepFollows) end
end

function calls.detachAll(cid, keepFollows)
    for _, call in pairs(calls.active) do
        calls.detach(call, cid, nil, nil, keepFollows)
        if not keepFollows and call.follows == cid then
            -- Keep the distress owner addressable after the moving pin disappears.
            call.follows = nil
            touch(call)
            calls.push(call)
        end
    end
end

function calls.close(call, who, outcome, text)
    if call.status ~= 'open' then return end
    call.status, call.closed, call.closedBy = 'closed', os.time(), who or 'Dispatch'
    call.outcome, call.outcomeNote = outcome or 'other', text or ''
    call.follows, call.incidentKey, call.tracker = nil, nil, false
    calls.active[call.id] = nil
    for k, d in pairs(dedupe) do
        if d.id == call.id then dedupe[k] = nil end
    end
    for cid, u in pairs(call.units) do
        saveUnit(call, u, true)
        calls.restoreStatus(cid, call.id)
    end
    calls.change(call, 'closed', call.closedBy, call.outcome .. (text and ' - ' .. text or ''))
end

function calls.share(call, share, who)
    if call.shared == share then return end
    local before = { service = call.service, shared = call.shared, handover = call.handover }
    call.shared = share
    for cid, u in pairs(call.units) do
        if not policy.canSee(u, call) then removeUnit(call, cid) end
    end
    if before.handover and not call.handover then
        for cid, u in pairs(call.units) do
            if not policy.canSee(u, call) then removeUnit(call, cid) end
        end
    end
    calls.change(call, 'shared', who, share and 'Shared with police and EMS' or 'Sharing stopped', nil, nil, before)
end

function calls.move(call, coords, tracking)
    local wasTracking = call.tracker
    call.x, call.y, call.z = coords.x, coords.y, coords.z
    call.tracker = tracking
    if tracking then call.lastPing = os.time() end
    if (tracking and store.canWrite and not store.canWrite())
        or (call.follows or tracking and wasTracking) and os.time() - (call.savedAt or 0) < 30 then
        call.updated = os.time()
    else
        touch(call)
    end
    calls.push(call)
end

function calls.setBed(call, bed)
    call.bed = bed
    touch(call)
    calls.push(call)
end

function calls.get(id)
    id = policy.int(id, 1, 4294967295)
    return id and calls.active[id]
end

function calls.findByCaller(citizenid, service)
    local best, bestRank
    for _, call in pairs(calls.active) do
        if call.caller == citizenid and (call.service == service or service == 'ems' and call.shared) then
            local rank = service == 'ems' and call.handover and 2 or call.origin == 'panic' and 0 or 1
            if not best or rank > bestRank or (rank == bestRank and (call.created > best.created
                or call.created == best.created and call.id > best.id)) then
                best, bestRank = call, rank
            end
        end
    end
    return best
end

function calls.merge(call, into, who)
    if call == into or call.service ~= into.service then return false, 'Pick another call of the same service' end
    if call.tracker or into.tracker or (call.incidentKey or ''):find('^tracker:') or (into.incidentKey or ''):find('^tracker:') then
        return false, 'Stop tracking before merging vehicle incidents'
    end
    if call.incidentKey and into.incidentKey and call.incidentKey ~= into.incidentKey then
        return false, 'Separate incident sources need separate calls'
    end
    if call.origin == 'backup' or call.origin == 'panic' or into.origin == 'backup' or into.origin == 'panic' then
        return false, 'Resolve the standalone distress request separately'
    end
    if call.handover and into.handover then return false, 'Two transports need separate calls' end
    if call.follows and into.follows and call.follows ~= into.follows then return false, 'Two moving units need separate calls' end
    local count = #unitList(into)
    for cid in pairs(call.units) do
        if not into.units[cid] then count = count + 1 end
    end
    if count > MAX_UNITS then return false, 'Too many units' end
    into.shared = into.shared or call.shared
    into.handover, into.transportUnit = into.handover or call.handover, into.transportUnit or call.transportUnit
    if call.follows then into.follows, into.followUntil = call.follows, call.followUntil end
    if call.backup or into.backup then
        into.basePriority = math.min(into.basePriority or into.priority, call.basePriority or call.priority)
    end
    if call.backup and into.backup ~= 'code3' then into.backup = call.backup end
    if into.backup or not call.cleared then into.cleared = nil end
    into.created = math.min(into.created, call.created)
    into.hadArrival = into.hadArrival or call.hadArrival
    into.transported = into.transported or call.transported
    into.lastReportAt = math.max(into.lastReportAt or into.created, call.lastReportAt or call.created)
    into.priority, into.reports = math.min(into.priority, call.priority), into.reports + call.reports
    into.primary = into.primary or call.primary
    -- Include responders who already left, even if the source has no current units.
    store.add([[INSERT INTO blue_dispatch_units
        (call_id, citizenid, name, callsign, service, attached_at, arrived_at, left_at, assigned_by)
        SELECT ?, citizenid, name, callsign, service, first_join, first_arrival, left_at, assigned_by
        FROM (SELECT citizenid, name, callsign, service, attached_at AS first_join, arrived_at AS first_arrival,
            left_at, assigned_by FROM blue_dispatch_units WHERE call_id = ?) AS prior
        ON DUPLICATE KEY UPDATE attached_at = LEAST(attached_at, VALUES(attached_at)),
            arrived_at = COALESCE(LEAST(arrived_at, VALUES(arrived_at)), arrived_at, VALUES(arrived_at))]],
        { into.id, call.id })
    for cid, u in pairs(call.units) do
        local dest = into.units[cid] or u
        dest.attached = math.min(dest.attached, u.attached)
        if u.arrived then
            dest.arrived = math.min(dest.arrived or u.arrived, u.arrived)
            into.hadArrival = true
        end
        into.units[cid] = dest
        saveUnit(into, dest)
    end
    for _, d in pairs(dedupe) do
        if d.id == call.id then d.id = into.id end
    end
    into.incidentKey = into.incidentKey or call.incidentKey
    for _, update in ipairs(call.callerUpdates or {}) do
        log.add(into, 'caller', 'Caller #' .. call.id, update.text)
        rememberUpdate(into, { seq = into.logCount, at = update.at, text = update.text })
    end
    calls.change(into, 'merged', who, ('Merged #%d - %s'):format(call.id, call.title))
    log.add(call, 'merged', who, 'Merged into #' .. into.id)
    calls.close(call, who, 'other', 'Merged into #' .. into.id)
    return true
end

function calls.reopen(c, who)
    if calls.active[c.id] then return false end
    c.status, c.closed, c.closedBy, c.outcome, c.outcomeNote = 'open', nil, nil, nil, nil
    c.units, c.primary, c.bed, c.handover, c.backup, c.reminders = {}, nil, nil, nil, nil, 0
    c.remindAfter, c.tracker = os.time(), false
    c.follows, c.followUntil, c.transportUnit, c.cleared = nil, nil, nil, nil
    c.priority, c.basePriority = c.basePriority or c.priority, nil
    calls.active[c.id] = c
    calls.change(c, 'reopened', who, 'Reopened')
    return true
end

local function decode(value)
    if not value then return end
    local ok, decoded = pcall(json.decode, value)
    if ok and type(decoded) == 'table' then return decoded end
end

calls.select = [[SELECT c.id, c.service, c.shared, c.code, c.title, c.description, c.priority, c.status,
    c.x, c.y, c.z, c.origin, c.caller, c.caller_number AS callerNumber, c.vehicle, c.bed, c.handover,
    c.outcome, c.outcome_note AS outcomeNote, c.closed_by AS closedBy, c.reports, c.radius, c.backup,
    c.primary_unit AS primaryUnit, c.anonymous, c.incident_key AS incidentKey, c.reminders, c.runtime_state AS runtimeState,
    UNIX_TIMESTAMP(c.created_at) AS created, UNIX_TIMESTAMP(c.updated_at) AS updated,
    UNIX_TIMESTAMP(c.closed_at) AS closed,
    EXISTS (SELECT 1 FROM blue_dispatch_log a WHERE a.call_id = c.id AND a.kind = 'arrived') AS hadArrival,
    (SELECT COUNT(*) FROM blue_dispatch_log l WHERE l.call_id = c.id) AS logCount
    FROM blue_dispatch_calls c WHERE ]]

function calls.unpack(r)
    local state = decode(r.runtimeState) or {}
    r.runtimeState = nil
    r.revision = tonumber(state.revision) or 1
    r.transported = state.transported == true
    r.cleared, r.basePriority = state.cleared == true, tonumber(state.basePriority)
    r.lastReportAt, r.remindAfter = tonumber(state.lastReportAt) or r.created, tonumber(state.remindAfter)
    if type(state.callerUpdates) == 'table' then r.callerUpdates = state.callerUpdates end
    if type(state.follows) == 'string' and tonumber(state.followUntil) then
        r.follows, r.followUntil = state.follows, tonumber(state.followUntil)
    end
    r.hadArrival = r.hadArrival == 1 or r.hadArrival == true or state.hadArrival == true
    r.shared = r.shared == 1 or r.shared == true
    r.anonymous = r.anonymous == 1 or r.anonymous == true
    r.vehicle, r.bed, r.handover = decode(r.vehicle), decode(r.bed), decode(r.handover)
    r.primary, r.tracker, r.units = r.primaryUnit, false, {}
    r.logCount = tonumber(r.logCount) or 0
    return r
end

function calls.load()
    local rows = assert(MySQL.query.await(calls.select .. 'c.status = ?', { 'open' }))
    local legacy, casualties = {}, {}
    for _, r in ipairs(rows) do
        if not r.runtimeState then legacy[r.id] = r end
        calls.unpack(r)
        if r.incidentKey and r.incidentKey:find('^down:') then casualties[r.incidentKey] = true end
    end
    -- Older builds left Code 4 incidents open. Preserve them for review, but never
    -- resume a cleared alarm or reuse its pin for a new distress request.
    if next(legacy) then
        local updates = assert(MySQL.query.await([[SELECT l.call_id, l.seq, UNIX_TIMESTAMP(l.at) AS at, l.kind, l.text
            FROM blue_dispatch_log l JOIN blue_dispatch_calls c ON c.id = l.call_id
            WHERE c.status = 'open' AND c.runtime_state IS NULL
            AND l.kind IN ('caller', 'clear', 'reported', 'backup', 'reopened') ORDER BY l.call_id, l.seq]]))
        for _, row in ipairs(updates) do
            local c = legacy[row.call_id]
            if c then
                if row.kind == 'caller' then
                    rememberUpdate(c, { seq = row.seq, at = row.at, text = row.text })
                else
                    c.cleared = row.kind == 'clear'
                    if row.kind == 'reported' then c.lastReportAt = row.at end
                end
            end
        end
    end
    if next(casualties) then
        for src, player in pairs(viewers.core('GetQBPlayers') or {}) do
            local data = player.PlayerData
            if data and data.citizenid and tonumber(src) and Player(tonumber(src)).state.isDead == true then
                casualties['down:' .. data.citizenid] = nil
            end
        end
    end
    -- A restart ends active assignments and transports. Keep unit history and all timeline entries.
    MySQL.update.await([[UPDATE blue_dispatch_units u JOIN blue_dispatch_calls c ON c.id = u.call_id
        SET u.left_at = NOW() WHERE c.status = 'open' AND u.left_at IS NULL]])
    MySQL.update.await([[UPDATE blue_dispatch_calls SET primary_unit = NULL, bed = NULL, tracker = 0, handover = NULL
        WHERE status = 'open']])
    for _, c in ipairs(rows) do
        if c.primary then c.reminders, c.remindAfter = 0, os.time() end
        c.bed, c.primary, c.handover = nil, nil, nil
        calls.active[c.id] = c
        if casualties[c.incidentKey] then
            -- Do not link a later laststand to a patient who recovered while dispatch was offline.
            c.incidentKey = nil
            touch(c)
        elseif legacy[c.id] and (c.origin == 'backup' or c.origin == 'panic') and c.incidentKey then
            if c.cleared then
                c.incidentKey = nil
            else
                local owner = c.incidentKey:match('^' .. c.origin .. ':(.+)$')
                if owner and c.updated + 600 > os.time() then c.follows, c.followUntil = owner, c.updated + 600 end
            end
        end
        if c.incidentKey then dedupe[c.incidentKey] = { id = c.id } end
        if c.logCount == 0 then log.add(c, 'created', nil, c.title) end
    end
end

function calls.tick(now)
    local writable = not store.canWrite or store.canWrite()
    local interval = settings.get().remindSeconds
    local limit = now - settings.get().autoCloseMinutes * 60
    for _, c in pairs(calls.active) do
        if c.tracker and now - (c.lastPing or c.updated) >= TRACKER_TIMEOUT then
            c.queuedPing = nil
            if writable then
                calls.move(c, c, false)
            else
                -- Live status is ephemeral. Recovery also requires a fresh ping.
                c.tracker = false
                calls.push(c)
            end
        end
        if writable and c.follows then
            local unit = viewers.byCitizen(c.follows)
            local ped = unit and GetPlayerPed(unit.src)
            if (not unit and not (viewers.suspended and viewers.suspended(c.follows))) or now >= c.followUntil then
                c.follows = nil
                touch(c)
                calls.push(c)
            elseif ped and ped ~= 0 then
                local coords = policy.coords(GetEntityCoords(ped))
                if coords and (coords.x ~= c.x or coords.y ~= c.y or coords.z ~= c.z) then
                    calls.move(c, coords, false)
                end
            end
        end
        if writable and not next(c.units) then
            if c.updated < limit and not c.follows then
                calls.close(c, nil, 'other', 'Auto-closed after inactivity')
            elseif c.priority == 1 and not c.cleared and interval > 0 and c.reminders < 3
                and now >= (c.remindAfter or c.created) + interval then
                c.reminders, c.remindAfter = c.reminders + 1, now
                store.add('UPDATE blue_dispatch_calls SET reminders = ?, runtime_state = ? WHERE id = ?',
                    { c.reminders, runtimeState(c), c.id })
                calls.push(c, nil, 'waiting')
            end
        end
    end
end

return calls

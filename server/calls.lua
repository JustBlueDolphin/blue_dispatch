-- Active calls live in memory. The only yield in a new call is its reserved insert.
local policy = require 'shared.policy'
local settings = require 'server.settings'
local viewers = require 'server.viewers'
local store = require 'server.store'
local log = require 'server.log'

local calls = { active = {} }
local dedupe = {}
local MAX_UNITS <const> = 32

local function unitList(call)
    local out = {}
    for _, u in pairs(call.units) do out[#out + 1] = u end
    table.sort(out, function(a, b)
        if a.attached == b.attached then return a.citizenid < b.citizenid end
        return a.attached < b.attached
    end)
    return out
end

function calls.view(call, v)
    return {
        id = call.id, service = call.service, shared = call.shared, code = call.code, title = call.title,
        description = call.description, priority = call.priority, status = call.status,
        x = call.x, y = call.y, z = call.z, created = call.created, updated = call.updated, origin = call.origin,
        callerNumber = call.callerNumber, vehicle = call.vehicle, tracker = call.tracker,
        bed = v.service ~= 'police' and call.bed or nil,
        units = unitList(call), mine = call.units[v.citizenid] ~= nil, canEdit = policy.canEdit(v, call),
        distance = call.distance, reports = call.reports, radius = call.radius, primary = call.primary, backup = call.backup,
        follows = call.follows, handover = call.handover, logCount = call.logCount, anonymous = call.anonymous,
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
        attached_at = VALUES(attached_at), arrived_at = COALESCE(arrived_at, VALUES(arrived_at)),
        left_at = VALUES(left_at), assigned_by = VALUES(assigned_by)]],
        { call.id, u.citizenid, u.name, u.callsign or '', u.service, u.attached, u.arrived or 0,
          left and os.time() or 0, u.assignedBy or '' })
end

local function touch(c)
    c.updated = os.time()
    c.savedAt = c.updated
    store.add([[UPDATE blue_dispatch_calls SET shared = ?, status = ?, x = ?, y = ?, z = ?,
        bed = NULLIF(?, ''), tracker = ?, updated_at = FROM_UNIXTIME(?), closed_at = FROM_UNIXTIME(NULLIF(?, 0)),
        title = ?, description = ?, priority = ?, reports = ?, radius = NULLIF(?, 0),
        primary_unit = NULLIF(?, ''), backup = NULLIF(?, ''), outcome = NULLIF(?, ''),
        outcome_note = NULLIF(?, ''), closed_by = NULLIF(?, ''), handover = NULLIF(?, ''),
        incident_key = NULLIF(?, ''), reminders = ? WHERE id = ?]], {
        c.shared and 1 or 0, c.status, c.x, c.y, c.z, c.bed and json.encode(c.bed) or '',
        c.tracker and 1 or 0, c.updated, c.closed or 0, c.title, c.description, c.priority, c.reports,
        c.radius or 0, c.primary or '', c.backup or '', c.outcome or '', c.outcomeNote or '', c.closedBy or '',
        c.handover and json.encode(c.handover) or '', c.incidentKey or '', c.reminders or 0, c.id,
    })
end

function calls.change(call, kind, who, text, reason, only, before)
    log.add(call, kind, who, text)
    touch(call)
    calls.push(call, before, reason, only)
end

function calls.create(data)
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
        if data.shared and not existing.shared then
            existing.shared = true
            log.add(existing, 'shared', nil, 'Shared with police and EMS')
        end
        if data.moves then
            existing.x, existing.y, existing.z = data.coords.x, data.coords.y, data.coords.z
            existing.radius = data.radius
        end
        if data.reason == 'panic' then existing.priority = 1 end
        if data.backup then
            existing.backup = data.backup
            existing.priority = math.min(existing.priority, data.priority)
        end
        if data.follows then
            existing.follows, existing.followUntil = data.follows, os.time() + 600
        end
        calls.change(existing, 'reported', data.who, data.origin:find('^auto:') and data.description or data.title, data.reason)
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
    }

    local token = {}
    if data.key then dedupe[data.key] = { token = token } end
    local ok, id = pcall(MySQL.insert.await, [[INSERT INTO blue_dispatch_calls (service, shared, code, title,
        description, priority, status, x, y, z, origin, caller, caller_number, vehicle, tracker, created_at,
        updated_at, anonymous, radius, backup, incident_key)
        VALUES (?, ?, ?, ?, ?, ?, 'open', ?, ?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), NULLIF(?, ''), ?,
            FROM_UNIXTIME(?), FROM_UNIXTIME(?), ?, NULLIF(?, 0), NULLIF(?, ''), NULLIF(?, ''))]], {
        call.service, call.shared and 1 or 0, call.code, call.title, call.description, call.priority,
        call.x, call.y, call.z, call.origin, call.caller or '', call.callerNumber or '',
        call.vehicle and json.encode(call.vehicle) or '', call.tracker and 1 or 0, now, now,
        call.anonymous and 1 or 0, call.radius or 0, call.backup or '', call.incidentKey or '',
    })
    local mine = data.key and dedupe[data.key] and dedupe[data.key].token == token
    if not ok or not id or id == 0 then
        if mine then dedupe[data.key] = nil end
        error('call insert failed')
    end
    call.id = id
    calls.active[id] = call
    log.add(call, 'created', data.who, call.title)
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
            x = call.x, y = call.y, z = call.z, origin = call.origin,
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

local function release(cid, except)
    local v = viewers.byCitizen(cid)
    local s = v and viewers.status(cid)
    if v and (s == 'enroute' or s == 'onscene' or s == 'transporting') then
        local other = calls.forUnit(cid, except)
        viewers.setStatus(v, other and (other.units[cid].arrived and 'onscene' or 'enroute') or 'available')
    end
end

function calls.attach(call, v, by)
    if call.units[v.citizenid] then return true end
    if #unitList(call) >= MAX_UNITS then return false, 'This call has the most units it can take' end
    local u = { citizenid = v.citizenid, name = v.name, callsign = v.callsign, service = v.service,
        attached = os.time(), assignedBy = by }
    call.units[v.citizenid] = u
    if not call.primary then call.primary = v.citizenid end
    saveUnit(call, u)
    viewers.setStatus(v, 'enroute')
    calls.change(call, by and 'assigned' or 'attached', by or viewers.name(v),
        by and ('Assigned ' .. viewers.name(v)) or 'En route', by and 'assigned' or nil, u.citizenid)
    return true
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
    release(cid, call.id)
    log.add(call, decline and 'declined' or 'detached', who or viewers.name(u),
        decline and 'Declined assignment' or ('Detached ' .. viewers.name(u)))
end

function calls.detach(call, cid, who, decline, keepFollows)
    if not call.units[cid] then return end
    local before = { service = call.service, shared = call.shared, handover = call.handover }
    removeUnit(call, cid, who, decline, keepFollows)
    if before.handover and not call.handover then
        for other, unit in pairs(call.units) do
            if not policy.canSee(unit, call) then removeUnit(call, other) end
        end
    end
    touch(call)
    calls.push(call, before)
end

function calls.detachAll(cid, keepFollows)
    for _, call in pairs(calls.active) do
        calls.detach(call, cid, nil, nil, keepFollows)
        if not keepFollows and call.follows == cid then
            if call.origin == 'backup' and call.incidentKey then calls.forget(call.incidentKey) end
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
        release(cid, call.id)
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
    if (call.follows or tracking and wasTracking) and os.time() - (call.savedAt or 0) < 30 then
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
    local best
    for _, call in pairs(calls.active) do
        if call.caller == citizenid and call.service == service and (not best or call.id > best.id) then best = call end
    end
    return best
end

function calls.merge(call, into, who)
    if call == into or call.service ~= into.service then return false, 'Pick another call of the same service' end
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
    if call.backup and into.backup ~= 'code3' then into.backup = call.backup end
    into.priority, into.reports = math.min(into.priority, call.priority), into.reports + call.reports
    into.primary = into.primary or call.primary
    for cid, u in pairs(call.units) do
        if not into.units[cid] then
            into.units[cid] = u
            saveUnit(into, u)
        end
    end
    for _, d in pairs(dedupe) do
        if d.id == call.id then d.id = into.id end
    end
    into.incidentKey = into.incidentKey or call.incidentKey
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
    c.primary_unit AS primaryUnit, c.anonymous, c.incident_key AS incidentKey, c.reminders,
    UNIX_TIMESTAMP(c.created_at) AS created, UNIX_TIMESTAMP(c.updated_at) AS updated,
    UNIX_TIMESTAMP(c.closed_at) AS closed,
    EXISTS (SELECT 1 FROM blue_dispatch_log a WHERE a.call_id = c.id AND a.kind = 'arrived') AS hadArrival,
    (SELECT COUNT(*) FROM blue_dispatch_log l WHERE l.call_id = c.id) AS logCount
    FROM blue_dispatch_calls c WHERE ]]

function calls.unpack(r)
    r.hadArrival = r.hadArrival == 1 or r.hadArrival == true
    r.shared = r.shared == 1 or r.shared == true
    r.anonymous = r.anonymous == 1 or r.anonymous == true
    r.vehicle, r.bed, r.handover = decode(r.vehicle), decode(r.bed), decode(r.handover)
    r.primary, r.tracker, r.units = r.primaryUnit, false, {}
    r.logCount = tonumber(r.logCount) or 0
    return r
end

function calls.load()
    local rows = assert(MySQL.query.await(calls.select .. 'c.status = ?', { 'open' }))
    -- A restart ends active assignments and transports. Keep unit history and all timeline entries.
    MySQL.update.await([[UPDATE blue_dispatch_units u JOIN blue_dispatch_calls c ON c.id = u.call_id
        SET u.left_at = NOW() WHERE c.status = 'open' AND u.left_at IS NULL]])
    MySQL.update.await([[UPDATE blue_dispatch_calls SET primary_unit = NULL, bed = NULL, tracker = 0, handover = NULL
        WHERE status = 'open']])
    for _, row in ipairs(rows) do
        local c = calls.unpack(row)
        c.bed, c.primary, c.handover = nil, nil, nil
        calls.active[c.id] = c
        if c.incidentKey then dedupe[c.incidentKey] = { id = c.id } end
        if c.logCount == 0 then log.add(c, 'created', nil, c.title) end
    end
end

function calls.tick(now)
    local interval = settings.get().remindSeconds
    local limit = now - settings.get().autoCloseMinutes * 60
    for _, c in pairs(calls.active) do
        if c.follows then
            local unit = viewers.byCitizen(c.follows)
            local ped = unit and GetPlayerPed(unit.src)
            if not unit or now >= c.followUntil then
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
        if not next(c.units) then
            if c.updated < limit and not c.follows then
                calls.close(c, nil, 'other', 'Auto-closed after inactivity')
            elseif c.priority == 1 and interval > 0 and c.reminders < 3
                and now >= (c.remindAfter or c.created) + interval * (c.reminders + 1) then
                c.reminders = c.reminders + 1
                store.add('UPDATE blue_dispatch_calls SET reminders = ? WHERE id = ?', { c.reminders, c.id })
                calls.push(c, nil, 'waiting')
            end
        end
    end
end

return calls

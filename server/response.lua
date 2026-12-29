local calls = require 'server.calls'
local viewers = require 'server.viewers'
local beds = require 'server.beds'
local policy = require 'shared.policy'
local log = require 'server.log'

local response = {}
local function fail(errorText) return { ok = false, error = errorText } end
local function position(v)
    local ped = GetPlayerPed(v.src)
    return ped ~= 0 and policy.coords(GetEntityCoords(ped))
end

local levels = { code2 = 'Backup Code 2', code3 = 'Backup Code 3', police = 'Police needed',
    ems = 'Medic needed', clear = 'Code 4 - enough units' }
local backupPriority = { code2 = 2, code3 = 1 }

local function isDistress(call)
    return call.origin == 'backup' or call.origin == 'panic'
end

local function selectCall(cid, id, level)
    if id ~= nil then
        local call = calls.get(id)
        if not call then return nil, 'No active call' end
        return call
    end
    local selected, multiple, own
    for _, c in pairs(calls.active) do
        local mine = level and calls.ownsDistress(c, cid)
        if mine and level == 'clear' then
            if own then return nil, ('Choose which distress call to clear (#%d or #%d)'):format(own.id, c.id) end
            own = c
        elseif mine or c.units[cid] then
            if selected then multiple = true end
            selected = c
        end
    end
    if own then return own end
    if multiple then return nil, 'You have several calls. Choose a specific call' end
    return selected
end

local function changed(call, data)
    return data.revision ~= nil and (not call or data.revision ~= call.revision)
end

-- Only reverse the priority boost we applied. An independent escalation takes precedence.
local function underlyingPriority(call)
    if call.priority == backupPriority[call.backup] then return call.basePriority or call.priority end
    return call.priority
end

function response.backup(v, data)
    local level, cid = data.level, v.citizenid
    local title = levels[level]
    if not title then return fail('Choose a backup level') end
    local call, err = selectCall(cid, data.id, level)
    if err then return fail(err) end
    if changed(call, data) then return fail('Call changed, open it again') end
    local code = level == 'code2' and 'code2' or 'code3'
    if call then
        -- Hospital staff can still end their own panic even though they cannot see street calls.
        local own = calls.ownsDistress(call, cid)
        if not own and (not policy.canSee(v, call) or not (call.units[cid] or v.canAssign)) then
            return fail('Join the call first')
        end
        if level == 'clear' then
            if isDistress(call) then
                if not own and not policy.canEdit(v, call) then return fail('Only its own service can close this call') end
                if call.handover then return fail('Finish the patient transport before closing this call') end
                call.backup = nil
                calls.close(call, viewers.name(v), 'other', title)
            else
                call.priority, call.basePriority = underlyingPriority(call), nil
                call.backup, call.cleared = nil, true
                calls.change(call, 'clear', viewers.name(v), title)
            end
            calls.tone(call, 'clear')
            return { ok = true, id = call.id, level = 'clear' }
        end
        if code == 'code2' and (call.backup == 'code3' or call.origin == 'panic') then
            return fail('Clear Code 3 before requesting Code 2')
        end
        if (level == 'ems' or level == 'police') and call.service == 'hospital' then
            return fail('Use panic to call street units to the hospital')
        end
        if (level == 'ems' or level == 'police') and call.service ~= level and not call.shared then
            if not policy.canEdit(v, call) then return fail('Only its own service can share this call') end
            call.shared = true
            log.add(call, 'shared', viewers.name(v), 'Shared with police and EMS')
        end
        if not isDistress(call) then call.basePriority = underlyingPriority(call) end
        if call.origin == 'backup' and call.backup == 'code2' and code == 'code3' then
            call.title = call.title:gsub('^' .. levels.code2, levels.code3)
        end
        if call.backup ~= code then call.reminders, call.remindAfter = 0, os.time() end
        call.backup, call.cleared = code, nil
        call.priority = math.min(call.priority, backupPriority[code])
        calls.change(call, 'backup', viewers.name(v), title, 'backup')
    elseif level == 'clear' then
        return fail('No active call')
    else
        local p = position(v)
        if not p then return fail('No position available') end
        local service = v.service == 'dispatch' and 'police' or v.service
        local shared = level == 'ems' or level == 'police'
        if shared and service == 'hospital' then service = level end
        call = calls.create({
            service = service, shared = shared, code = '10-78', priority = backupPriority[code],
            title = policy.text(title .. ' - ' .. viewers.name(v), 80), origin = 'backup', coords = p,
            key = 'backup:' .. cid, lifetime = true, backup = code, follows = cid, moves = true,
            reason = 'backup', who = viewers.name(v),
        })
        if not call then return fail('Backup is still saving') end
    end
    return { ok = true, id = call.id, level = call.backup }
end

local conditions = { stable = true, serious = true, critical = true }

local function optionalText(value, limit)
    if value == nil or type(value) == 'string' and not value:find('[^%s%c]') then return '' end
    return policy.text(value, limit)
end

local function otherTransport(cid, call)
    for _, c in pairs(calls.active) do
        if c ~= call and c.transportUnit == cid and c.handover then return c end
    end
end

local function endTransport(call, v, complete)
    local before = { service = call.service, shared = call.shared, handover = call.handover }
    call.handover, call.transportUnit = nil, nil
    if complete then call.transported = true end
    for cid, u in pairs(call.units) do
        if not policy.canSee(u, call) then calls.detach(call, cid) end
    end
    calls.change(call, 'handover', viewers.name(v), complete and 'Transport completed' or 'Transport cancelled', nil, nil, before)
    calls.restoreStatus(v.citizenid)
end

function response.transport(v, data)
    if v.service ~= 'ems' then return fail('EMS only') end
    if data.cancel ~= nil and type(data.cancel) ~= 'boolean' then return fail('Bad request') end
    if data.complete ~= nil and type(data.complete) ~= 'boolean' or data.complete and data.cancel then return fail('Bad request') end
    if (data.cancel or data.complete) and data.id == nil then return fail('Choose a transport first') end
    local cid = v.citizenid
    local call, err = selectCall(cid, data.id)
    if err then return fail(err) end
    if changed(call, data) then return fail('Call changed, open it again') end
    if data.cancel or data.complete then
        if not call.handover or call.transportUnit ~= cid then return fail('You are not transporting on this call') end
        endTransport(call, v, data.complete)
        return { ok = true, id = call.id }
    end
    local h = beds.hospital(data.hospital)
    local dest = h and (h.coords or h.beds[1] and h.beds[1].coords)
    if not dest or not conditions[data.condition] then return fail('Choose a hospital and condition') end
    local note = optionalText(data.note, 200)
    if not note then return fail('Invalid handover note') end
    if Player(v.src).state.isDead then return fail('Unit unavailable') end
    if call and (not policy.canSee(v, call) or not call.units[cid]) then return fail('Join the call first') end
    local previous = otherTransport(cid, call)
    if previous then return fail('Finish the transport on #' .. previous.id .. ' first') end
    if not call then
        local p = position(v)
        if not p then return fail('No position available') end
        local repeated
        call, repeated = calls.create({ service = 'ems', code = '10-53', title = 'Patient transfer', priority = 2,
            coords = p, origin = 'unit:' .. cid, key = 'transport:' .. cid, who = viewers.name(v) })
        if not call then return fail('Transport is still saving') end
        -- The insert yields. A second assignment may already have a patient by the time it returns.
        if not viewers.same(v) or Player(v.src).state.isDead or otherTransport(cid, call) then
            if not repeated and not next(call.units) and not call.handover then
                calls.close(call, viewers.name(v), 'other', 'Transport not started')
            end
            return fail('Unit unavailable')
        end
    end
    if (call.handover or call.transportUnit) and call.transportUnit ~= cid then
        return fail('Another unit is transporting')
    end
    if call.handover and data.note == nil then note = call.handover.note or '' end
    if not call.units[cid] then
        local attached, reason = calls.attach(call, v)
        if not attached then return fail(reason) end
    end
    local p = position(v)
    local distance = p and math.floor(math.sqrt((dest.x - p.x)^2 + (dest.y - p.y)^2)) or nil
    call.transportUnit = cid
    call.handover = { hospital = h.id, label = h.label, condition = data.condition,
        note = note, by = viewers.name(v), at = os.time() }
    call.distance = distance
    viewers.setStatus(v, 'transporting')
    calls.change(call, 'handover', viewers.name(v), h.label .. ' - ' .. data.condition, 'handover', 'hospital')
    call.distance = nil
    return { ok = true, id = call.id }
end

function response.edit(v, data)
    local c = calls.get(data.id)
    if not c or not policy.canEdit(v, c) then return fail('Only its own service can edit the call') end
    if changed(c, data) then return fail('Call changed, open it again') end
    local p, changes = nil, {}
    if data.x ~= nil or data.y ~= nil or data.place ~= nil then
        if not v.canAssign then return fail('Only supervisors and dispatch can move calls') end
        if data.place ~= 'map' and data.place ~= 'waypoint' then return fail('Choose a map location') end
        p = policy.place(data.x, data.y)
        if not p or c.follows or c.tracker then return fail('Cannot move this call there') end
    end
    local title, priority = policy.text(data.title, 80), policy.int(data.priority, 1, 3)
    local description = optionalText(data.description, 500)
    if data.title ~= nil and not title or data.priority ~= nil and not priority or not description then
        return fail('Invalid call details')
    end
    local required = c.origin == 'panic' and 1 or backupPriority[c.backup]
    if priority and required and priority > required then return fail('Clear backup before lowering priority') end
    if title and title ~= c.title then c.title = title; changes[#changes + 1] = title end
    if priority and priority ~= c.priority then
        if priority < c.priority then c.cleared = nil end
        if c.backup and not isDistress(c) then c.basePriority = priority end
        c.priority, c.reminders, c.remindAfter = priority, 0, os.time()
        changes[#changes + 1] = 'Priority ' .. priority
    end
    if p then
        c.x, c.y, c.z, c.radius = p.x, p.y, p.z, nil
        changes[#changes + 1] = 'Location updated'
    end
    if data.description ~= nil and description ~= c.description then
        c.description = description
        changes[#changes + 1] = 'Description updated'
    end
    if #changes == 0 then return fail('No changes') end
    calls.change(c, 'edited', viewers.name(v), table.concat(changes, ', '))
    return { ok = true }
end

function response.hit(v, data)
    if v.service ~= 'police' then return fail('Police only') end
    local plate = policy.text(data.plate, 16)
    local hit = plate and require('server.reader').lastHit(v.src, plate)
    if not hit then return fail('No recent hit on that plate') end
    local title = hit.kind == 'stolen' and 'Stolen vehicle' or hit.kind == 'bolo' and 'Wanted vehicle' or 'Plate alert'
    local c = calls.create({ service = 'police', code = hit.kind == 'stolen' and '10-60' or '10-38',
        title = title .. ' - ' .. hit.plate,
        coords = { x = hit.x, y = hit.y, z = hit.z or 0.0 }, priority = 2, origin = 'reader',
        key = 'reader:' .. hit.plate, keySeconds = 180, moves = true, who = viewers.name(v),
        description = policy.text(hit.text, 500), vehicle = {
            plate = hit.plate, model = hit.model, stolen = hit.kind == 'stolen',
        },
    })
    return c and { ok = true, id = c.id } or fail('Please try again')
end

return response

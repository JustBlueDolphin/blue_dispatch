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

function response.backup(v, data)
    local level, cid = data.level, v.citizenid
    local title = levels[level]
    if not title then return fail('Choose a backup level') end
    local call = calls.get(data.id)
    if data.id == nil then
        call = calls.forUnit(cid)
        if not call then
            for _, c in pairs(calls.active) do
                if c.follows == cid and (not call or call.id < c.id) then call = c end
            end
        end
    end
    if call then
        -- Hospital staff never see street calls, but whoever a call follows can still raise or end it.
        if call.follows ~= cid and (not policy.canSee(v, call) or not (call.units[cid] or v.canAssign)) then
            return fail('Join the call first')
        end
        if level == 'clear' then
            if call.incidentKey and call.origin == 'backup' then calls.forget(call.incidentKey) end
            call.backup, call.follows = nil, nil
            calls.change(call, 'clear', viewers.name(v), title)
            calls.tone(call, 'clear')
            return { ok = true, id = call.id }
        end
        if (level == 'ems' or level == 'police') and call.service == 'hospital' then
            return fail('Use panic to call street units to the hospital')
        end
        if (level == 'ems' or level == 'police') and call.service ~= level and not call.shared then
            if not policy.canEdit(v, call) then return fail('Only its own service can share this call') end
            call.shared = true
            log.add(call, 'shared', viewers.name(v), 'Shared with police and EMS')
        end
        if call.backup ~= 'code3' then call.backup = level == 'code2' and 'code2' or 'code3' end
        call.priority = math.min(call.priority, call.backup == 'code3' and 1 or 2)
        calls.change(call, 'backup', viewers.name(v), title, 'backup')
    elseif data.id ~= nil or level == 'clear' then
        return fail('No active call')
    else
        local p = position(v)
        if not p then return fail('No position available') end
        local code = level == 'code2' and 'code2' or 'code3'
        local service = v.service == 'dispatch' and 'police' or v.service
        local shared = level == 'ems' or level == 'police'
        if shared and service == 'hospital' then service = level end
        call = calls.create({
            service = service, shared = shared, code = '10-78', priority = code == 'code3' and 1 or 2,
            title = policy.text(title .. ' - ' .. viewers.name(v), 80), origin = 'backup', coords = p,
            key = 'backup:' .. cid, lifetime = true, backup = code, follows = cid, moves = true,
            reason = 'backup', who = viewers.name(v),
        })
        if not call then return fail('Backup is still saving') end
    end
    return { ok = true, id = call.id }
end

local conditions = { stable = true, serious = true, critical = true }
local function cancel(call, v)
    local before = { service = call.service, shared = call.shared, handover = call.handover }
    call.handover, call.transportUnit = nil, nil
    for cid, u in pairs(call.units) do
        if not policy.canSee(u, call) then calls.detach(call, cid) end
    end
    calls.change(call, 'handover', viewers.name(v), 'Transport cancelled', nil, nil, before)
    local u = call.units[v.citizenid]
    viewers.setStatus(v, u and (u.arrived and 'onscene' or 'enroute') or 'available')
end

function response.transport(v, data)
    if v.service ~= 'ems' then return fail('EMS only') end
    local cid, previous = v.citizenid, nil
    for _, c in pairs(calls.active) do
        if c.transportUnit == cid then previous = c end
    end
    if data.cancel == true then
        if not previous then return fail('No active transport') end
        cancel(previous, v)
        return { ok = true }
    end
    local h = beds.hospital(data.hospital)
    if not h or not conditions[data.condition] then return fail('Choose a hospital and condition') end
    if Player(v.src).state.isDead then return fail('Unit unavailable') end
    local call = calls.get(data.id)
    if data.id == nil then call = calls.forUnit(cid) end
    if not call and data.id == nil then
        local p = position(v)
        if not p then return fail('No position available') end
        call = calls.create({ service = 'ems', code = '10-53', title = 'Patient transfer', priority = 2,
            coords = p, origin = 'unit:' .. cid, key = 'transport:' .. cid, who = viewers.name(v) })
        if not call or not viewers.same(v) or Player(v.src).state.isDead then return fail('Unit unavailable') end
        calls.attach(call, v)
    end
    if not call or not policy.canSee(v, call) or not call.units[cid] then return fail('Join the call first') end
    if call.transportUnit and call.transportUnit ~= cid then return fail('Another unit is transporting') end
    if previous and previous ~= call and calls.active[previous.id] == previous then cancel(previous, v) end
    call.transportUnit = cid
    call.handover = { hospital = h.id, label = h.label, condition = data.condition,
        note = policy.text(data.note, 200) or '', by = viewers.name(v), at = os.time() }
    local p = position(v)
    local dest = h.coords or h.beds[1].coords
    call.distance = p and math.floor(math.sqrt((dest.x - p.x)^2 + (dest.y - p.y)^2)) or nil
    viewers.setStatus(v, 'transporting')
    calls.change(call, 'handover', viewers.name(v), h.label .. ' - ' .. data.condition, 'handover', 'hospital')
    call.distance = nil
    return { ok = true, id = call.id }
end

function response.edit(v, data)
    local c = calls.get(data.id)
    if not c or not policy.canEdit(v, c) then return fail('Only its own service can edit the call') end
    local p, changes = nil, {}
    if data.x ~= nil or data.y ~= nil then
        if not v.canAssign then return fail('Only supervisors and dispatch can move calls') end
        if data.place ~= 'map' and data.place ~= 'waypoint' then return fail('Choose a map location') end
        p = policy.place(data.x, data.y)
        if not p or c.follows or c.tracker then return fail('Cannot move this call there') end
    end
    local title, priority = policy.text(data.title, 80), policy.int(data.priority, 1, 3)
    if data.title ~= nil and not title or data.priority ~= nil and not priority
        or data.description ~= nil and type(data.description) ~= 'string' then return fail('Invalid call details') end
    if title and title ~= c.title then c.title = title; changes[#changes + 1] = title end
    if priority and priority ~= c.priority then
        c.priority, c.reminders, c.remindAfter = priority, 0, os.time()
        changes[#changes + 1] = 'Priority ' .. priority
    end
    if p then
        c.x, c.y, c.z, c.radius = p.x, p.y, p.z, nil
        changes[#changes + 1] = 'Location updated'
    end
    if data.description ~= nil then
        c.description = policy.text(data.description, 500) or ''
        changes[#changes + 1] = 'Description updated'
    end
    if #changes == 0 then return fail('No changes') end
    calls.change(c, 'edited', viewers.name(v), table.concat(changes, ', '))
    return { ok = true }
end

function response.hit(v, data)
    if v.service ~= 'police' then return fail('Police only') end
    local plate = policy.text(data.plate, 12)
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

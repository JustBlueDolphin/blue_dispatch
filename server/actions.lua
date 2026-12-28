-- What players do from the page. Every action re-reads the player's job here; nothing from the page is trusted.
local config = require 'shared.config'
local policy = require 'shared.policy'
local settings = require 'server.settings'
local viewers = require 'server.viewers'
local calls = require 'server.calls'
local beds = require 'server.beds'
local board = require 'server.board'
local sources = require 'server.sources'

local units = require 'server.units'
local log = require 'server.log'
local history = require 'server.history'
local response = require 'server.response'

local buckets = {}

local function fail(err) return { ok = false, error = err } end
local OK <const> = { ok = true }

---Registers a callback for on-duty units. `burst`/`refill` rate-limit it per player.
local function action(name, burst, refill, fn, public)
    lib.callback.register('blue_dispatch:' .. name, function(src, data)
        if not policy.take(buckets, name .. ':' .. src, burst, refill, os.time()) then return fail('Slow down') end
        if data ~= nil and type(data) ~= 'table' then return fail('Bad request') end
        data = data or {}
        local ok, result = pcall(function()
            if public then return fn(src, data) end
            local v = viewers.resolve(src)
            if not v then return fail('Go on duty first') end
            return fn(v, data)
        end)
        if not ok then
            lib.print.error(('%s failed: %s'):format(name, result))
            return fail('Something went wrong')
        end
        return result
    end)
end

local function visibleCall(v, id)
    local call = calls.get(id)
    if not call or not policy.canSee(v, call) then return nil end
    return call
end

action('ready', 3, 5, function(v)
    board.refresh(v, true)
    return OK
end)

action('attach', 10, 1, function(v, data)
    local call = visibleCall(v, data.id)
    if not call then return fail('That call is gone') end

    if data.detach ~= nil and type(data.detach) ~= 'boolean' then return fail('Bad request') end
    local target = v
    local selfAction = data.citizenid == nil or data.citizenid == v.citizenid
    if not selfAction then
        if not v.canAssign then return fail('Only supervisors and dispatch can assign units') end
        local known = type(data.citizenid) == 'string' and viewers.byCitizen(data.citizenid)
        target = known and viewers.same(known)
        if not target or not policy.seesUnit(v, target) or not policy.canSee(target, call) then
            return fail('That unit is unavailable')
        end
    end
    if data.detach == true then
        local members = selfAction and units.groupMembers(target.citizenid) or { target }
        local removed = false
        for _, m in ipairs(members) do
            if call.units[m.citizenid] then
                calls.detach(call, m.citizenid, viewers.name(v))
                removed = true
            end
        end
        if not removed then return fail('Unit is not assigned') end
        return OK
    end
    if viewers.status(target.citizenid) == 'out' or Player(target.src).state.isDead then return fail('Unit unavailable') end
    local members = units.groupMembers(target.citizenid)
    local ok, err = calls.attach(call, target, not selfAction and viewers.name(v) or nil)
    if not ok then return fail(err) end
    for _, m in ipairs(members) do
        if m.citizenid ~= target.citizenid and not call.units[m.citizenid]
            and policy.canSee(m, call) and viewers.status(m.citizenid) ~= 'out'
            and not Player(m.src).state.isDead then
            calls.attach(call, m, not selfAction and viewers.name(v) or nil)
        end
    end
    return OK
end)

action('joinGroup', 5, 2, function(v, data)
    local targetCid = type(data.citizenid) == 'string' and data.citizenid or nil
    if not targetCid then return fail('Pick a unit to join') end
    local known = viewers.byCitizen(targetCid)
    local target = known and viewers.same(known)
    if not target or not policy.seesUnit(v, target) then return fail('That unit is unavailable') end
    local ok, err = units.joinGroup(v, target.citizenid)
    if not ok then return fail(err) end
    -- Auto-attach the joining officer to any active calls the group is already on.
    if viewers.status(v.citizenid) ~= 'out' and not Player(v.src).state.isDead then
        local seenCalls = {}
        for _, m in ipairs(units.groupMembers(v.citizenid)) do
            if m.citizenid ~= v.citizenid then
                for id, call in pairs(calls.active) do
                    if not seenCalls[id] and call.units[m.citizenid] and not call.units[v.citizenid] and policy.canSee(v, call) then
                        seenCalls[id] = true
                        calls.attach(call, v)
                    end
                end
            end
        end
    end
    pcall(board.tick)
    return OK
end)

action('leaveGroup', 5, 2, function(v)
    if not units.leaveGroup(v.citizenid) then return fail('You are not in a patrol group') end
    pcall(board.tick)
    return OK
end)

action('decline', 5, 2, function(v, data)
    local c = visibleCall(v, data.id)
    local u = c and c.units[v.citizenid]
    if not u or not u.assignedBy then return fail('No assignment to decline') end
    calls.detach(c, v.citizenid, viewers.name(v), true)
    return OK
end)

action('share', 5, 2, function(v, data)
    local call = visibleCall(v, data.id)
    if not call then return fail('That call is gone') end
    if not policy.canEdit(v, call) then return fail('Only its own service can share this call') end
    if type(data.share) ~= 'boolean' or call.service == 'hospital' then return fail('Cannot share this call') end
    calls.share(call, data.share, viewers.name(v))
    return OK
end)

action('closeCall', 5, 2, function(v, data)
    local call = visibleCall(v, data.id)
    if not call then return fail('That call is gone') end
    if not policy.canEdit(v, call) then return fail('Only its own service can close this call') end
    if data.outcome ~= nil and data.outcome ~= '' then
        local valid = false
        for _, option in ipairs(config.outcomes[call.service]) do
            if option.value == data.outcome then valid = true end
        end
        if not valid then return fail('Pick a result') end
    end
    calls.close(call, viewers.name(v), policy.text(data.outcome, 16), policy.text(data.text, 500))
    return OK
end)

action('create', 2, 10, function(v, data)
    local code = policy.text(data.code, 12)
    local info = code and config.codes[code]
    if not info then return fail('Pick a code') end

    local service = v.service
    if service == 'dispatch' then service = data.service end
    if not policy.SERVICES[service] then return fail('Pick police or EMS') end
    if info.service ~= 'both' and info.service ~= service then return fail('That code belongs to the other service') end

    local title = policy.text(data.title, 80)
    local priority = policy.int(data.priority, 1, 3)
    if not title then return fail('Give the call a title') end
    if not priority then return fail('Pick a priority') end

    local coords
    if data.place == 'waypoint' or data.place == 'map' then
        coords = policy.place(data.x, data.y)
    elseif data.place == 'here' or data.place == nil then
        local ped = GetPlayerPed(v.src)
        coords = ped ~= 0 and policy.coords(GetEntityCoords(ped))
    end
    if not coords then return fail('Try again in a moment') end

    local call = calls.create({
        service = service, code = code, title = title, description = policy.text(data.description, 500),
        priority = priority, coords = coords, origin = 'unit:' .. v.citizenid, who = viewers.name(v),
    })
    return { ok = true, id = call.id }
end)

action('reply', 3, 10, function(v, data)
    local call = visibleCall(v, data.id)
    if not call then return fail('That call is gone') end
    if not call.callerNumber then return fail('The caller has no phone number') end
    local message = policy.text(data.message, 200)
    if not message then return fail('Type a message') end
    local ok, err = sources.reply(call.callerNumber, message)
    if ok and calls.active[call.id] == call then calls.change(call, 'note', viewers.name(v), 'To caller - ' .. message) end
    return ok and OK or fail(err)
end)

action('status', 5, 1, function(v, data)
    return units.status(v, data.value) and OK or fail('Unknown status')
end)

action('plate', 3, 2, function(v, data)
    if v.service ~= 'police' and v.service ~= 'dispatch' then return fail('Police and dispatch only') end

    local plate
    if data.netId then
        local netId = policy.int(data.netId, 1, 65535)
        if not netId then return fail('Bad vehicle') end
        local entity = NetworkGetEntityFromNetworkId(netId)
        if entity == 0 or GetEntityType(entity) ~= 2 then return fail('No vehicle there') end
        if #(GetEntityCoords(entity) - GetEntityCoords(GetPlayerPed(v.src))) > 30.0 then return fail('That vehicle is too far') end
        plate = policy.text(GetVehicleNumberPlateText(entity), 12)
    else
        plate = policy.text(data.plate, 12)
    end
    if not plate then return fail('Type a plate') end

    local result, err = sources.plate(plate:upper())
    if not result or not viewers.same(v) then return fail(err or 'Unit unavailable') end
    result.ok = true
    return result
end)

action('bedNote', 10, 1, function(v, data)
    if v.service == 'police' then return fail('EMS and dispatch only') end
    local ok, err = beds.note(data.hospital, data.index, data.note, data.patient)
    return ok and OK or fail(err)
end)

action('note', 6, 2, function(v, data)
    local c, text = visibleCall(v, data.id), policy.text(data.text, 500)
    if not c or not text then return fail('Select a call and type a note') end
    calls.change(c, 'note', viewers.name(v), text)
    return OK
end)

action('callLog', 6, 1, function(v, data)
    local c = visibleCall(v, data.id)
    return c and log.watch(v, c) or fail('No such call')
end)

action('merge', 3, 5, function(v, data)
    local a, b = visibleCall(v, data.id), visibleCall(v, data.into)
    if not v.canAssign or not policy.canEdit(v, a) or not policy.canEdit(v, b) then return fail('Cannot merge these calls') end
    local ok, err = calls.merge(a, b, viewers.name(v))
    return ok and OK or fail(err)
end)

action('edit', 5, 2, response.edit)
action('transport', 3, 5, response.transport)
action('backup', 3, 10, response.backup)
action('hitCall', 3, 10, response.hit)
action('history', 5, 2, history.search)
action('callInfo', 6, 1, history.info)
action('stats', 3, 5, history.stats)
action('reopen', 3, 5, function(v, data) return history.info(v, data, true) end)
action('panic', 2, 10, function(v)
    local call, err = sources.panic(v)
    return call and { ok = true, id = call.id } or fail(err)
end)

action('locate', 8, 1, function(v, data)
    local cached = type(data.citizenid) == 'string' and viewers.byCitizen(data.citizenid)
    local u = cached and viewers.same(cached)
    if not u or v.service == 'hospital' or not policy.seesUnit(v, u) or not units.mappable(u) then
        return fail('Unit unavailable')
    end
    local p = units.position(u)
    return p and { ok = true, x = p[1], y = p[2] } or fail('No position available')
end)

action('broadcast', 2, 20, function(v, data)
    if not v.canAssign then return fail('Only supervisors and dispatch can broadcast') end
    local text, service = policy.text(data.text, 240), data.service
    if not text or service ~= nil and not policy.SERVICES[service] and service ~= 'dispatch' then return fail('Bad message') end
    local message = { from = viewers.name(v), text = text, at = os.time() }
    for src, unit in pairs(viewers.current) do
        if (not service or service == unit.service) and viewers.same(unit) then
            TriggerClientEvent('blue_dispatch:client:panel', src, 'broadcast', message)
        end
    end
    return OK
end)

-- Client exports still perform their own radio and MDT checks.
action('joinRadio', 4, 2, function(_, data)
    local n = data.channel
    if type(n) ~= 'number' or not (n == 0 or n >= 1 and n <= 10000)
        or data.slot ~= 1 and data.slot ~= 2 then return fail('Check the channel and slot') end
    return OK
end)

action('openMdt', 5, 2, function(v, data)
    if data.kind == 'plate' and v.service ~= 'police' and v.service ~= 'dispatch' then return fail('Police only') end
    if data.callId and not visibleCall(v, data.callId) then return fail('No such call') end
    if data.kind == 'report' then
        if not data.callId and not policy.int(data.value, 1, 4294967295) then return fail('Select a report') end
    elseif data.kind == 'medical' then
        if not data.callId or v.service ~= 'ems' and v.service ~= 'hospital' then return fail('Select a call') end
    elseif data.kind ~= 'person' and data.kind ~= 'plate' or not policy.text(data.value, 50) then
        return fail('Select an MDT record')
    end
    return OK
end)

-- The settings page. Staff only, by ACE, checked on open and on save.
local function isAdmin(src)
    return IsPlayerAceAllowed(tostring(src), 'blue_dispatch.admin')
end

RegisterCommand('dispatchadmin', function(src)
    if src == 0 or not policy.take(buckets, 'admin:' .. src, 3, 5, os.time()) then return end
    if not isAdmin(src) then
        viewers.core('Notify', src, 'You can\'t open the dispatch settings.', 'error')
        return
    end
    TriggerClientEvent('blue_dispatch:client:admin', src, settings.public())
end, false)

action('quietHere', 3, 3, function(src)
    if not isAdmin(src) then return fail('Admin only') end
    local ped = GetPlayerPed(src)
    local p = ped ~= 0 and GetEntityCoords(ped)
    if not p or not policy.place(p.x, p.y) then return fail('No position available') end
    return { ok = true, x = p.x, y = p.y }
end, true)

action('adminSave', 2, 5, function(src, data)
    if not isAdmin(src) then return fail('You can\'t change the dispatch settings') end
    local ok, err = settings.save(data)
    if not ok then return fail(err) end
    lib.print.info(('%s (%s) saved the dispatch settings'):format(GetPlayerName(src), src))
    for viewerSrc in pairs(viewers.current) do
        TriggerClientEvent('blue_dispatch:client:panel', viewerSrc, 'config', {
            popups = settings.get().popups, plateReader = settings.get().plateReader, unitsOnMap = settings.get().unitsOnMap,
        })
    end
    return OK
end, true)

action('emergency', 3, 10, function(src, data)
    if type(data.emergency) ~= 'boolean' then return fail('Choose emergency or non-emergency') end
    local ok, err = sources.emergency(src, data.service, data.emergency, data.message, data.anonymous == true)
    if ok then return OK end
    if type(err) == 'number' then return { ok = false, error = ('Wait %d seconds before calling again.'):format(err), wait = err } end
    return fail(err)
end, true)

action('emergencyStatus', 5, 2, function(src)
    local player = viewers.player(src)
    return player and history.caller(src, player) or fail('Log in first')
end, true)

local function callerAction(src, data, cancel)
    local player, call = viewers.player(src), calls.get(data.id)
    if not player or not call or call.caller ~= player.citizenid or call.origin ~= '911' and call.origin ~= '311' then
        return fail('No such call')
    end
    local message = cancel and 'Caller requested cancellation' or policy.text(data.message, 300)
    if not message then return fail('Type a message') end
    calls.change(call, 'caller', 'Caller', message)
    calls.tone(call, 'message', true)
    if cancel and not call.hadArrival then calls.close(call, 'Caller', 'other', 'Cancelled by caller') end
    return OK
end

action('emergencyUpdate', 3, 10, callerAction, true)
action('emergencyCancel', 2, 15, function(src, data) return callerAction(src, data, true) end, true)

AddEventHandler('playerDropped', function()
    local src = tostring(source)
    for key in pairs(buckets) do
        if key:sub(-#src - 1) == ':' .. src then buckets[key] = nil end
    end
end)

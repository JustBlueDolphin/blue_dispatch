-- Where calls come from: other resources' exports, the stock job scripts' events, and citizens (911 / 311).
local config = require 'shared.config'
local policy = require 'shared.policy'
local settings = require 'server.settings'
local calls = require 'server.calls'
local viewers = require 'server.viewers'

local sources = {}
local buckets = {}

local function pedCoords(src)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and policy.coords(GetEntityCoords(ped)) or nil
end

local function player(src)
    return viewers.player(src)
end

local function fullName(data)
    return ('%s %s'):format(data.charinfo.firstname, data.charinfo.lastname)
end

---@return table? { plate, model, colour }
local function vehicleInfo(value)
    if type(value) ~= 'table' then return nil end
    local plate = policy.text(value.plate, 12)
    if not plate then return nil end
    return { plate = plate, model = policy.text(value.model, 40), colour = policy.text(value.colour, 40), stolen = value.stolen == true }
end

local function started(resource)
    return GetResourceState(resource) == 'started'
end

---Validates an export payload into calls.create data.
local function alertData(data, origin)
    if type(data) ~= 'table' then return nil, 'bad_request' end
    local service = data.service or 'police'
    if not policy.SERVICES[service] then return nil, 'bad_service' end
    local out = {
        service = service, shared = data.shared == true, origin = origin,
        code = policy.text(data.code, 12), title = policy.text(data.title, 80),
        radius = policy.int(data.radius, 1, 1000), description = policy.text(data.description, 300), priority = policy.int(data.priority or 2, 1, 3),
        coords = policy.coords(data.coords), vehicle = vehicleInfo(data.vehicle),
    }
    if not out.code or not out.title or not out.priority or not out.coords then return nil, 'bad_request' end
    -- Same producer, title, code and ten-metre cell within 30 seconds joins the open call.
    local key = policy.text(data.key, 64)
    out.key = origin .. ':' .. service .. ':' .. (key or ('%s:%s:%d:%d'):format(out.code, out.title, math.floor(out.coords.x / 10), math.floor(out.coords.y / 10)))
    return out
end

---exports.blue_dispatch:Alert({ service = 'police'|'ems'|'hospital', radius?, code, title, description?, priority? 1-3, coords,
---  vehicle? { plate, model, colour }, shared?, key? }) -> callId | nil, err
---Server only, and only from resources trusted for that service on the settings page.
exports('Alert', function(data)
    local caller = GetInvokingResource()
    if not caller then return nil, 'no_permission' end

    local clean, err = alertData(data, 'export:' .. caller)
    if not clean then return nil, err end
    if not settings.trusts(caller, clean.service) then return nil, 'not_trusted' end
    if not policy.take(buckets, 'export:' .. caller, 10, 1, os.time()) then return nil, 'rate_limited' end

    local ok, call = pcall(calls.create, clean)
    if not ok or not call then return nil, 'busy' end
    return call.id
end)

---exports.blue_dispatch:Tracker({ key, coords, plate?, model?, colour?, stop? }) -> callId | nil, err
---A stolen car's GPS tracker. The caller decides it may be followed (tracker fitted and reported stolen).
---One police call per key; each ping moves it. `stop` ends tracking but leaves the call open.
local trackers = {}
exports('Tracker', function(data)
    local caller = GetInvokingResource()
    if not caller or type(data) ~= 'table' then return nil, 'bad_request' end
    if not settings.trusts(caller, 'police') then return nil, 'not_trusted' end

    local key = policy.text(data.key, 64)
    if not key then return nil, 'bad_request' end
    key = caller .. ':' .. key

    local call = trackers[key] and calls.active[trackers[key]]
    if data.stop then
        if call then calls.move(call, { x = call.x, y = call.y, z = call.z }, false) end
        calls.forget('tracker:' .. key)
        trackers[key] = nil
        return call and call.id
    end

    local coords = policy.coords(data.coords)
    if not coords then return nil, 'bad_request' end

    if call then
        calls.move(call, coords, true)
        return call.id
    end

    if not policy.take(buckets, 'export:' .. caller, 10, 1, os.time()) then return nil, 'rate_limited' end
    local vehicle = vehicleInfo(data)
    if vehicle then vehicle.stolen = true end
    local ok, created = pcall(calls.create, {
        service = 'police', code = '10-60', priority = 2, coords = coords, origin = 'export:' .. caller, tracker = true,
        key = 'tracker:' .. key, lifetime = true, moves = true, title = 'Stolen vehicle, GPS tracker pinging', vehicle = vehicle,
        description = 'The owner reported this vehicle stolen. Its tracker sends its position.',
    })
    if not ok or not created then return nil, 'busy' end
    call = created
    trackers[key] = call.id
    return call.id
end)

local function handoverScope(handover)
    if type(handover) ~= 'table' or not handover.hospital then return nil end
    return { hospital = handover.hospital }
end

---Read-only call lookups for the MDT. The MDT checks its own permissions before showing one.
local function readCall(id)
    local call = calls.get(id)
    local units = {}
    if call then
        for cid in pairs(call.units) do units[#units + 1] = cid end
        return { id = call.id, service = call.service, shared = call.shared, code = call.code, title = call.title,
            description = call.description, priority = call.priority, status = call.status, x = call.x, y = call.y, z = call.z,
            created = call.created, updated = call.updated, units = units, vehicle = call.vehicle, radius = call.radius,
            handover = handoverScope(call.handover) }
    end

    require('server.store').flush()
    local row = MySQL.single.await([[SELECT id, service, shared, code, title, description, priority, status, x, y, z, vehicle, handover, radius,
        UNIX_TIMESTAMP(created_at) AS created, UNIX_TIMESTAMP(updated_at) AS updated, UNIX_TIMESTAMP(closed_at) AS closed
        FROM blue_dispatch_calls WHERE id = ?]], { tonumber(id) })
    if not row then return nil end
    if row.vehicle then row.vehicle = json.decode(row.vehicle) end
    if row.handover then
        local ok, decoded = pcall(json.decode, row.handover)
        row.handover = ok and handoverScope(decoded) or nil
    end
    row.shared = row.shared == 1 or row.shared == true
    for _, u in ipairs(MySQL.query.await('SELECT citizenid FROM blue_dispatch_units WHERE call_id = ?', { row.id }) or {}) do
        units[#units + 1] = u.citizenid
    end
    row.units = units
    return row
end

exports('GetCall', function(id)
    if not tonumber(id) then return nil end
    return readCall(id)
end)

---@param filter { citizenid?: string, since?: integer, limit?: integer }?
exports('GetCalls', function(filter)
    filter = type(filter) == 'table' and filter or {}
    require('server.store').flush()
    local limit = policy.int(filter.limit or 25, 1, 100) or 25
    local since = tonumber(filter.since) or 0
    local cid = policy.text(filter.citizenid, 50)
    local rows
    if cid then
        rows = MySQL.query.await([[SELECT c.id FROM blue_dispatch_calls c JOIN blue_dispatch_units u ON u.call_id = c.id
            WHERE u.citizenid = ? AND c.created_at >= FROM_UNIXTIME(?) ORDER BY c.id DESC LIMIT ?]], { cid, since, limit })
    else
        rows = MySQL.query.await('SELECT id FROM blue_dispatch_calls WHERE created_at >= FROM_UNIXTIME(?) ORDER BY id DESC LIMIT ?', { since, limit })
    end
    local out = {}
    for _, r in ipairs(rows or {}) do out[#out + 1] = readCall(r.id) end
    return out
end)

-- blue_vin: police inspected a stolen car's VIN. Local event only: never RegisterNetEvent this one.
AddEventHandler('blue_vin:stolenHit', function(_, vin, entity, record)
    if not started('blue_vin') or type(vin) ~= 'string' or type(record) ~= 'table' then return end
    local ok, coords = pcall(function() return policy.coords(GetEntityCoords(entity)) end)
    if not ok or not coords then return end
    calls.create({
        service = 'police', code = '10-60', priority = 2, coords = coords, origin = 'blue_vin',
        title = 'Stolen vehicle found by VIN check', description = 'VIN ' .. vin:sub(1, 32),
        vehicle = vehicleInfo({ plate = record.plate, model = record.model, stolen = true }),
        key = 'blue_vin:' .. vin, keySeconds = 180,
    })
end)

---Per-player limit for events a client can send: three, then one every 20 seconds.
local function playerAllowed(src, what)
    return policy.take(buckets, what .. ':' .. src, 3, 20, os.time())
end

-- Panic has a distinct reservation from medical reports, even for an injured officer.
function sources.panic(v)
    if not playerAllowed(v.src, 'panic') then return nil, 'Slow down' end
    local coords = pedCoords(v.src)
    if not coords then return nil, 'No position available' end
    local job = v.service == 'ems' and 'Medic' or v.service == 'police' and 'Officer' or 'Unit'
    local call = calls.create({
        service = v.service == 'ems' and 'ems' or 'police', shared = true, code = '10-99', priority = 1,
        coords = coords, origin = 'panic', title = policy.text(job .. ' in distress - ' .. viewers.name(v), 80),
        description = 'Panic button pressed.', caller = v.citizenid, follows = v.citizenid,
        key = 'panic:' .. v.citizenid, lifetime = true, moves = true, reason = 'panic', who = viewers.name(v),
    })
    return call, 'Panic is still saving'
end

RegisterNetEvent('police:server:policeAlert', function()
    local src = tonumber(source)
    if not src or src <= 0 or not started('qbx_police') or GetInvokingResource() then return end
    local v = viewers.resolve(src)
    if v and v.service == 'police' then pcall(sources.panic, v) end
end)

-- The job's emergencyAlert handler invokes this once and owns its legacy fallback.
exports('MedicPanic', function(src)
    if GetInvokingResource() ~= 'qbx_ambulancejob' then return false end
    local v = viewers.resolve(src)
    if not v or v.service ~= 'ems' and v.service ~= 'hospital' then return false end
    local ok, call, err = pcall(sources.panic, v)
    return ok and (call ~= nil or err == 'Slow down')
end)

-- shortcut: medical state is client-reported. Only a server-issued revive resets the casualty and its limit.
local downPending = {}
local function personDown(src, origin)
    if downPending[src] or not playerAllowed(src, 'down') then return end
    local first = player(src)
    if not first then return end
    local reservation = {}
    downPending[src] = reservation
    SetTimeout(1500, function()
        if downPending[src] ~= reservation then return end
        downPending[src] = nil
        local data = player(src)
        if not data or data.citizenid ~= first.citizenid or Player(src).state.isDead ~= true then return end
        if not policy.take(buckets, 'downcid:' .. data.citizenid, 1, 45, os.time()) then return end
        local coords = pedCoords(src)
        local officer = data.job.type == 'leo' and data.job.onduty
        local ok, call = false, nil
        if coords then
            ok, call = pcall(calls.create, {
                service = 'ems', shared = officer, code = '10-52', priority = officer and 1 or 2,
                coords = coords, origin = origin, title = officer and 'Officer down, medic needed' or 'Person down',
                description = (officer and 'An on-duty officer is down.' or 'Someone is unconscious and needs a medic.')
                    .. ' Reported by their own medical state.',
                caller = data.citizenid, key = 'down:' .. data.citizenid, lifetime = true,
            })
        end
        if not ok or not call then TriggerEvent('blue_dispatch:server:downFailed', src, data.citizenid) end
    end)
end

RegisterNetEvent('qbx_medical:server:onPlayerLaststand', function()
    if started('qbx_medical') then personDown(source, 'qbx_medical') end
end)

AddEventHandler('qbx_medical:server:reviveIssued', function(target)
    if GetInvokingResource() ~= 'qbx_medical' then return end
    local function reset(src)
        local data = src and player(src)
        if not data then return end
        downPending[src] = nil
        buckets['downcid:' .. data.citizenid] = nil
        calls.forget('down:' .. data.citizenid)
    end
    if tonumber(target) ~= -1 then return reset(tonumber(target)) end
    for src in pairs(viewers.core('GetQBPlayers') or {}) do reset(tonumber(src)) end
end)

-- The "press G to call EMS" prompt while down, and qbx_police's officer-down copy for EMS. The text is ignored.
RegisterNetEvent('hospital:server:ambulanceAlert', function()
    local src = source
    if not started('qbx_ambulancejob') then return end
    local data = player(src)
    -- An officer's panic button sends this too while standing: that call is already shared with EMS.
    if data and data.job.type == 'leo' and data.job.onduty and not Player(src).state.isDead then return end
    personDown(src, 'qbx_ambulancejob')
end)

-- xt-prison sets GlobalState.prisonAlarms on the server when an inmate escapes or a break-in hack trips the alarm.
-- Clients can't write GlobalState directly; xt-prison's setters are patched to check the inmate or hack items (patches.md).
AddStateBagChangeHandler('prisonAlarms', 'global', function(_, _, value)
    if value ~= true or not started('xt-prison') then return end
    -- calls.create waits on the database, and a state bag handler may not yield.
    CreateThread(function()
        local p = config.prison
        calls.create({
            service = 'police', code = '10-98', priority = 1, coords = { x = p.x, y = p.y, z = p.z }, origin = 'xt-prison',
            title = 'Prison break', description = 'Bolingbroke alarms are sounding.',
            key = 'xt-prison', keySeconds = 120,
        })
    end)
end)

---A citizen's 911 / 311 call. `service`: 'police', 'ems' or 'both'.
---@return boolean ok, string|integer? errOrWait
function sources.emergency(src, service, emergency, message, anonymous)
    if service ~= 'police' and service ~= 'ems' and service ~= 'both' then return false, 'Pick police, EMS or both' end
    message = policy.text(message, 300)
    if not message or #message < 3 then return false, 'Say what is happening' end

    local data = player(src)
    local coords = pedCoords(src)
    if not data or not coords then return false, 'Try again in a moment' end

    local cooldown = settings.get().cooldown
    local bucketKey = '911:' .. data.citizenid
    local bucket = buckets[bucketKey]
    local now = os.time()
    if bucket and now < bucket then return false, bucket - now end
    -- Reserved now so a second call can't slip in while this one saves; handed back if the save fails.
    buckets[bucketKey] = now + cooldown

    local number
    if not anonymous and started('qbx_phone') then
        local ok, result = pcall(function() return exports.qbx_phone:GetPhoneNumber(src) end)
        number = ok and type(result) == 'string' and result or nil
    end

    local ok, call = pcall(calls.create, {
        service = service == 'ems' and 'ems' or 'police', shared = service == 'both',
        code = emergency and '911' or '311', priority = emergency and 1 or 3, coords = coords, origin = emergency and '911' or '311',
        title = (emergency and '911' or '311') .. ': ' .. policy.text(message, 60), description = message,
        caller = data.citizenid, callerNumber = number, anonymous = anonymous,
    })
    if not ok or not call then
        if not ok then lib.print.error(('911 call failed: %s'):format(call)) end
        buckets[bucketKey] = bucket
        return false, 'Try again in a moment'
    end
    return true
end

AddEventHandler('playerDropped', function()
    local src = source
    buckets['panic:' .. src] = nil
    buckets['down:' .. src] = nil
    downPending[src] = nil
end)

local function command(name, service, emergency)
    RegisterCommand(name, function(src, args)
        if src == 0 then return end
        local ok, err = sources.emergency(src, service, emergency, table.concat(args, ' '))
        local text = ok and 'Your call went through. Stay where you are if you can.'
            or type(err) == 'number' and ('Wait %d seconds before calling again.'):format(err)
            or err
        viewers.core('Notify', src, text, ok and 'success' or 'error')
    end, false)
end
command('911', 'both', true)
command('311', 'police', false)

---For sending a reply to a 911 caller's phone.
function sources.reply(number, message)
    if not started('qbx_phone') then return false, 'The phone system is off' end
    local ok, result = pcall(function() return exports.qbx_phone:SendMessage('911', number, message) end)
    if not ok or not result then return false, 'The text could not be sent' end
    return true
end

---Plate check: uses blue_vin when running, otherwise falls back to stock Qbox player_vehicles.
function sources.plate(plate)
    if started('blue_vin') then
        local ok, result = pcall(function()
            local vin = exports.blue_vin:GetVinByPlate(plate)
            local record = vin and exports.blue_vin:GetRecord(vin)
            if not record then return { plate = plate } end
            local owner
            if record.citizenid then
                local p = viewers.core('GetPlayerByCitizenId', record.citizenid) or viewers.core('GetOfflinePlayer', record.citizenid)
                owner = p and p.PlayerData and fullName(p.PlayerData) or nil
            end
            return { plate = plate, vin = vin, model = record.model, owner = owner, ownerCitizenid = record.citizenid,
                stolen = exports.blue_vin:IsStolen(vin) == true }
        end)
        if not ok then return nil, 'Plate check failed' end
        return result
    end

    local ok, result = pcall(function()
        local row = MySQL.single.await('SELECT citizenid, vehicle AS model, plate FROM player_vehicles WHERE UPPER(TRIM(plate)) = ? LIMIT 1', { plate })
        if not row then return { plate = plate } end
        local owner
        if row.citizenid then
            local p = viewers.core('GetPlayerByCitizenId', row.citizenid) or viewers.core('GetOfflinePlayer', row.citizenid)
            owner = p and p.PlayerData and fullName(p.PlayerData) or nil
        end
        local info = row.model and viewers.core('GetVehiclesByName', row.model)
        return {
            plate = plate,
            model = info and info.name or row.model,
            owner = owner,
            ownerCitizenid = row.citizenid,
            stolen = false,
        }
    end)
    if not ok then return nil, 'Plate check failed' end
    return result
end

return sources

-- Where calls come from: other resources' exports, the stock job scripts' events, and citizens (911 / 311).
local config = require 'shared.config'
local policy = require 'shared.policy'
local settings = require 'server.settings'
local calls = require 'server.calls'
local store = require 'server.store'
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
    local plate = policy.text(value.plate, 16)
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

-- The active call (or the coroutine doing its first insert) owns the entry. Closing it releases the key.
local trackers = setmetatable({}, { __mode = 'v' })
for _, call in pairs(calls.active) do
    if call.incidentKey and call.incidentKey:sub(1, 8) == 'tracker:' then trackers[call.incidentKey] = call end
end

local PING_INTERVAL <const> = 1000
local function publishPing(call, coords)
    call.nextPingAt, call.queuedPing = GetGameTimer() + PING_INTERVAL, nil
    calls.move(call, coords, true)
end

-- Publish the leading position immediately and retain only the latest position during a burst.
local function moveTracker(key, call, coords)
    local delay = (call.nextPingAt or 0) - GetGameTimer()
    if not call.tracker or delay <= 0 or delay > PING_INTERVAL then return publishPing(call, coords) end
    if call.queuedPing then
        call.queuedPing.coords = coords
        return
    end
    local queued = { coords = coords }
    call.queuedPing = queued
    SetTimeout(delay, function()
        if call.queuedPing ~= queued or trackers[key] ~= call or calls.active[call.id] ~= call
            or call.incidentKey ~= key or not call.tracker then return end
        publishPing(call, queued.coords)
    end)
end

---exports.blue_dispatch:Tracker({ key, coords, plate?, model?, colour?, stop? }) -> callId | nil, err
---A stolen car's GPS tracker. The caller decides it may be followed (tracker fitted and reported stolen).
---One police call per key. `stop` ends tracking but leaves the call open at the last reported position.
exports('Tracker', function(data)
    local caller = GetInvokingResource()
    if not caller or type(data) ~= 'table' then return nil, 'bad_request' end
    if not settings.trusts(caller, 'police') then return nil, 'not_trusted' end

    local key = policy.text(data.key, 64)
    if not key then return nil, 'bad_request' end
    key = 'tracker:' .. caller .. ':' .. key

    local call = trackers[key]
    if call and call.id and (calls.active[call.id] ~= call or call.incidentKey ~= key) then
        trackers[key], call = nil, nil
    end
    if data.stop then
        trackers[key] = nil
        calls.forget(key)
        if not call or not call.id then return nil end
        local last = call.queuedPing and call.queuedPing.coords or call
        call.queuedPing = nil
        calls.move(call, last, false)
        return call.id
    end

    local coords = policy.coords(data.coords)
    if not coords then return nil, 'bad_request' end

    if call then
        if not call.id then
            call.coords = coords
            return nil, 'busy'
        end
        moveTracker(key, call, coords)
        return call.id
    end

    if not policy.take(buckets, 'export:' .. caller, 10, 1, os.time()) then return nil, 'rate_limited' end
    local vehicle = vehicleInfo(data)
    if vehicle then vehicle.stolen = true end
    -- A stop can cancel this reservation and a new ping can replace it before the insert returns.
    local pending = {}
    trackers[key] = pending
    local ok, created = pcall(calls.create, {
        service = 'police', code = '10-60', priority = 2, coords = coords, origin = 'export:' .. caller, tracker = true,
        key = key, lifetime = true, moves = true, title = 'Stolen vehicle with GPS tracker', vehicle = vehicle,
        description = 'The owner reported this vehicle stolen. The pin shows its last reported position.',
    })
    if trackers[key] ~= pending then
        -- A callCreated listener can stop a pin after the insert, before create returns.
        if ok and created and created.tracker and not created.incidentKey then
            calls.move(created, pending.coords or created, false)
        end
        return nil, 'cancelled'
    end
    if not ok or not created or calls.active[created.id] ~= created or created.incidentKey ~= key then
        trackers[key] = nil
        return nil, 'busy'
    end
    trackers[key] = created
    if pending.coords then publishPing(created, pending.coords) end
    return created.id
end)

local function handoverScope(handover)
    if type(handover) ~= 'table' or not handover.hospital then return nil end
    return { hospital = handover.hospital }
end

---Read-only call lookups for the MDT. The MDT checks its own permissions before showing one.
local function liveCall(call)
    local units = {}
    for cid in pairs(call.units) do units[#units + 1] = cid end
    return { id = call.id, service = call.service, shared = call.shared, code = call.code, title = call.title,
        description = call.description, priority = call.priority, status = call.status, x = call.x, y = call.y, z = call.z,
        created = call.created, updated = call.updated, units = units, vehicle = call.vehicle, radius = call.radius,
        handover = handoverScope(call.handover) }
end

local callSelect <const> = [[SELECT c.id, c.service, c.shared, c.code, c.title, c.description, c.priority, c.status,
    c.x, c.y, c.z, c.vehicle, c.handover, c.radius, UNIX_TIMESTAMP(c.created_at) AS created,
    UNIX_TIMESTAMP(c.updated_at) AS updated, UNIX_TIMESTAMP(c.closed_at) AS closed
    FROM blue_dispatch_calls c ]]

local function decode(value)
    if not value then return nil end
    local ok, decoded = pcall(json.decode, value)
    if ok and type(decoded) == 'table' then return decoded end
end

-- Keep the filtered SQL order. Live calls show current units only, archived calls show every responder.
local function readCalls(rows)
    local ids, units = {}, {}
    for i, row in ipairs(rows) do
        local call = calls.get(row.id)
        if call then
            rows[i] = liveCall(call)
        else
            row.vehicle = decode(row.vehicle)
            row.handover = handoverScope(decode(row.handover))
            row.shared = row.shared == 1 or row.shared == true
            row.units = {}
            ids[#ids + 1], units[row.id] = row.id, row.units
        end
    end
    if #ids == 0 then return rows end
    local responders = MySQL.query.await('SELECT call_id, citizenid FROM blue_dispatch_units WHERE call_id IN ('
        .. string.rep('?,', #ids - 1) .. '?)', ids)
    for _, u in ipairs(responders or {}) do
        local list = units[u.call_id]
        list[#list + 1] = u.citizenid
    end
    return rows
end

local function readCall(id)
    id = policy.int(id, 1, 4294967295)
    if not id then return nil end
    local call = calls.get(id)
    if call then return liveCall(call) end
    store.flush()
    local row = MySQL.single.await(callSelect .. 'WHERE c.id = ?', { id })
    return row and readCalls({ row })[1]
end

exports('GetCall', readCall)

-- The caller supplies its server-side player source. Recheck the viewer after archive reads.
exports('GetCallFor', function(src, id, purpose)
    local caller = GetInvokingResource()
    local link = require 'server.mdtOptions'
    purpose = purpose or 'reports'
    if (purpose ~= 'reports' and purpose ~= 'medical') or not link.allows(caller, purpose) then
        return nil, 'no_permission'
    end
    local v = type(src) == 'number' and viewers.resolve(src)
    if not v then return nil, 'no_permission' end
    local call = readCall(id)
    if not call or not viewers.same(v) or not link.allows(caller, purpose) then return nil, 'restricted' end
    local active = calls.get(call.id)
    if active then call = liveCall(active) end
    if not policy.canSee(v, call) then return nil, 'restricted' end
    return call, v.service
end)

---@param filter { citizenid?: string, since?: integer, limit?: integer }?
exports('GetCalls', function(filter)
    filter = type(filter) == 'table' and filter or {}
    store.flush()
    local limit = policy.int(filter.limit or 25, 1, 100) or 25
    local since = tonumber(filter.since) or 0
    local cid = policy.text(filter.citizenid, 50)
    local rows
    if cid then
        rows = MySQL.query.await(callSelect .. [[JOIN blue_dispatch_units u ON u.call_id = c.id
            WHERE u.citizenid = ? AND c.created_at >= FROM_UNIXTIME(?) ORDER BY c.id DESC LIMIT ?]], { cid, since, limit })
    else
        rows = MySQL.query.await(callSelect .. 'WHERE c.created_at >= FROM_UNIXTIME(?) ORDER BY c.id DESC LIMIT ?', { since, limit })
    end
    return readCalls(rows or {})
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
---@return boolean ok, string|integer? errOrWait, integer? callId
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
    local writable, err = store.canWrite()
    if not writable then return false, err end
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
    return true, nil, call.id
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
        if ok then ok, err = store.confirm() end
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

---Only use stock Qbox when the VIN resource and its registry are both absent.
function sources.plate(plate)
    local registry = GetResourceState('blue_vin')
    local unavailable = { plate = plate, unavailable = true }
    local ok, result = pcall(function()
        local row, vin, stolen, err
        if registry == 'started' then
            vin, err = exports.blue_vin:GetVinByPlate(plate)
            if err then return unavailable end
            if not vin then return { plate = plate } end
            row, err = exports.blue_vin:GetRecord(vin)
            if err or type(row) ~= 'table' or row.scratched or row.status == 'scratched' then return unavailable end
            if row.vin and row.vin ~= vin then return unavailable end
            if row.plate and (policy.text(row.plate, 17) or ''):upper() ~= plate then return unavailable end
            stolen, err = exports.blue_vin:IsStolen(vin)
            if err or type(stolen) ~= 'boolean' then return unavailable end
        elseif registry == 'missing' then
            -- A removed registry can still have protected registrations in the database.
            local stock = MySQL.scalar.await([[SELECT NOT EXISTS (SELECT 1 FROM information_schema.TABLES
                WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'blue_vin_vehicles')]])
            if (stock ~= 1 and stock ~= true) or GetResourceState('blue_vin') ~= 'missing' then return unavailable end
            row = MySQL.single.await([[SELECT MAX(citizenid) AS citizenid, MAX(vehicle) AS model
                FROM player_vehicles WHERE UPPER(TRIM(plate)) = ? HAVING COUNT(*) = 1]], { plate })
            if not row then return { plate = plate } end
        else
            return unavailable
        end
        -- Resolve only the registered vehicle. Both registries can store a spawn code.
        local model = policy.text(row.model, 60)
        local info = model and viewers.core('GetVehiclesByName', model:lower())
        local brand
        if type(info) == 'table' then
            brand = policy.text(info.brand, 60)
            model = policy.text(info.name, 60) or model
        end
        local owner
        if row.citizenid then
            local p = viewers.core('GetPlayerByCitizenId', row.citizenid) or viewers.core('GetOfflinePlayer', row.citizenid)
            owner = p and p.PlayerData and fullName(p.PlayerData) or nil
        end
        if GetResourceState('blue_vin') ~= registry then return unavailable end
        return { plate = plate, vin = vin, brand = brand, model = model, owner = owner, ownerCitizenid = row.citizenid, stolen = stolen }
    end)
    if not ok then return unavailable end
    return result
end

return sources

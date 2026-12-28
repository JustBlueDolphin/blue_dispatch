-- One list for the board and the reader. A BOLO without a plate is for people looking at the board only.
local policy = require 'shared.policy'
local settings = require 'server.settings'
local viewers = require 'server.viewers'
local reader = {}

local function started(resource)
    return GetResourceState(resource) == 'started'
end

local function plateOf(value)
    local plate = policy.text(value, 16)
    return plate and plate:upper()
end

local function stolenList()
    -- SearchRecords paginates every registration (100 per page plus a COUNT) and has no stolen filter.
    -- One read of blue_vin's public, unscratched stolen plates. No VIN, owner or history leaves the registry.
    return MySQL.query.await([[SELECT vehicle_id AS id, plate, model, UNIX_TIMESTAMP(stolen_at) AS created
        FROM blue_vin_vehicles WHERE status = 'stolen' AND stolen_at IS NOT NULL AND plate IS NOT NULL
        ORDER BY stolen_at DESC, vehicle_id]])
end

local wanted, bolos, refreshAt = {}, {}, 0
local plates, crews, recent, rates = {}, {}, {}, {}

function reader.wanted()
    local now = os.time()
    if now < refreshAt then return wanted end
    refreshAt = now + 60 -- reserve before either dependency can yield
    local list, index = {}, {}
    if started('blue_vin') then
        local ok, rows = pcall(stolenList)
        if ok and type(rows) == 'table' then
            for _, row in ipairs(rows) do
                local plate = plateOf(row.plate)
                if plate then
                    list[#list + 1] = {
                        id = row.id or plate, kind = 'stolen', plate = plate, model = policy.text(row.model, 60),
                        text = 'Reported stolen', created = tonumber(row.created) or 0, mdt = false,
                    }
                end
            end
        end
    end
    if started('blue_mdt') then
        local ok, rows = pcall(function() return exports.blue_mdt:ActiveBolos() end)
        if ok and type(rows) == 'table' then
            for _, row in ipairs(rows) do
                if type(row) == 'table' and (type(row.id) == 'number' or type(row.id) == 'string') then
                    list[#list + 1] = {
                        id = row.id, kind = 'bolo', plate = plateOf(row.plate), model = policy.text(row.model, 60),
                        name = policy.text(row.name, 80), text = policy.text(row.text, 300) or 'Active BOLO',
                        by = policy.text(row.by, 80), created = tonumber(row.created) or 0, mdt = true,
                    }
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.created ~= b.created then return a.created > b.created end
        if a.kind ~= b.kind then return a.kind < b.kind end
        return tostring(a.id) < tostring(b.id)
    end)
    for _, row in ipairs(list) do
        if row.kind == 'bolo' and row.plate and not index[row.plate] then index[row.plate] = row end
    end
    wanted, bolos = list, index
    return wanted
end

-- One lookup per distinct plate per minute across all patrols. A second reader can retry on its next sweep
-- while exports are waiting. Never cache owner identities or send them to the panel.
local bandTones = { clean = 'green', moderate = 'amber', high = 'red', extreme = 'red' }
local function lookup(plate, now)
    local entry = plates[plate]
    if entry and now < entry.expires then return entry.ready and entry or nil end
    entry = { expires = now + 60, flags = {} }
    plates[plate] = entry
    local registered, checked
    if started('blue_vin') then
        local ok, vin = pcall(function() return exports.blue_vin:GetVinByPlate(plate) end)
        checked = ok
        if ok and vin then
            registered = true
            local success, result = pcall(function() return exports.blue_vin:IsStolen(vin) end)
            entry.stolen = success and result == true
        end
    end
    if started('blue_mdt') then
        local ok, result = pcall(function() return exports.blue_mdt:PlateFlags(plate) end)
        if ok and type(result) == 'table' then
            registered = registered or type(result.owner) == 'string' and result.owner ~= ''
            for _, flag in ipairs(type(result.flags) == 'table' and result.flags or {}) do
                local text = type(flag) == 'table' and policy.text(flag.text, 150)
                if text and (flag.kind == 'warrant' or flag.kind == 'licence') then
                    entry.flags[#entry.flags + 1] = { kind = flag.kind, text = text, tone = flag.tone == 'red' and 'red' or 'amber' }
                end
            end
        end
    end
    -- Skip the extra owner check for ordinary traffic. The mechanic also verifies ownership if VIN is down.
    if (registered or not checked) and started('blue_mechanic') then
        local ok, info = pcall(function() return exports.blue_mechanic:getSmogBand(plate) end)
        local value = ok and type(info) == 'table' and policy.int(info.value, 0, 100000)
        local band = value and policy.text(info.label, 32)
        if band then entry.smog = { value = value, band = band, tone = bandTones[info.id] or 'grey' } end
    end
    entry.ready = true
    return entry
end

local function details(plate, entry)
    local flags, reasons = {}, {}
    local function add(kind, text, tone)
        flags[#flags + 1] = { kind = kind, text = text, tone = tone }
        if kind ~= 'smog' then reasons[#reasons + 1] = text end
    end
    local bolo = started('blue_mdt') and bolos[plate]
    if entry.stolen and started('blue_vin') then add('stolen', 'Reported stolen', 'red') end
    if bolo then add('bolo', 'BOLO: ' .. bolo.text, 'red') end
    if started('blue_mdt') then
        for _, flag in ipairs(entry.flags) do add(flag.kind, flag.text, flag.tone) end
    end
    local smog = started('blue_mechanic') and entry.smog or nil
    local limit = settings.get().smogLimit or 599
    if smog and limit > 0 and smog.value > limit then
        add('smog', ('Smog %d, limit %d'):format(smog.value, limit), 'amber')
    end
    local tone
    for _, flag in ipairs(flags) do if tone ~= 'red' then tone = flag.tone end end
    local alarm = #reasons > 0 and flags[1].kind or nil
    local text = table.concat(reasons, '. ')
    if alarm == 'bolo' and #reasons == 1 then text = bolo.text end
    return flags, tone, smog, alarm, text, bolo and bolo.model or nil
end

local function policeCar(src)
    if not settings.get().plateReader or GetPlayerRoutingBucket(src) ~= 0 then return end
    local unit = viewers.resolve(src)
    if not unit or unit.service ~= 'police' then return end
    local ped = GetPlayerPed(src)
    local car = ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    if car == 0 or not DoesEntityExist(car) or GetEntityRoutingBucket(car) ~= 0 then return end
    if GetPedInVehicleSeat(car, -1) ~= ped and GetPedInVehicleSeat(car, 0) ~= ped then return end
    return car, unit.citizenid
end

local helicopters = {}
for _, model in ipairs({ 'polmav', 'onx_polmav', 'onx_polmav2', 'onx_polcon' }) do
    helicopters[joaat(model) & 0xffffffff] = true
end

local function emergency(car)
    -- GET_VEHICLE_CLASS is client-only. Qbox caches the model classes on the server.
    local model = GetEntityModel(car)
    if helicopters[model & 0xffffffff] then return true end
    local class = viewers.core('GetVehicleClass', model)
    if class ~= nil then return class == 18 end
    local vehicle = viewers.core('GetVehiclesByHash', model)
    return vehicle and vehicle.category == 'emergency'
end

local function target(car, netId)
    local entity = NetworkGetEntityFromNetworkId(netId)
    if entity == 0 or entity == car or not DoesEntityExist(entity) or GetEntityType(entity) ~= 2
        or GetEntityRoutingBucket(entity) ~= 0 then return end
    local a, b = GetEntityCoords(car), GetEntityCoords(entity)
    local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
    local airborne = helicopters[GetEntityModel(car) & 0xffffffff]
    local range = airborne and 60 or 30
    if dx^2 + dy^2 + dz^2 > range^2 then return end
    local heading = math.rad(GetEntityHeading(car))
    local along = dy * math.cos(heading) - dx * math.sin(heading)
    local across = dx * math.cos(heading) + dy * math.sin(heading)
    -- Allow space for a wide car and a tick of network movement, never a scan across the street.
    if airborne then
        if dz >= 0 or along < 0 or math.abs(across) > 6 or math.abs(along + dz * 0.75) > 9 then return end
    elseif math.abs(dz) > math.max(5, math.abs(along) * 0.6) or math.abs(across) > 4.5 or math.abs(along) < math.abs(across) then
        return
    end
    local plate = plateOf(GetVehicleNumberPlateText(entity))
    if plate then return plate, entity, b, along >= 0 end
end

local function notify(src, cid, hit)
    local seen = recent[src]
    if not seen or seen.cid ~= cid then
        seen = { cid = cid, hits = {} }
        recent[src] = seen
    end
    table.insert(seen.hits, 1, hit)
    seen.hits[11] = nil
    TriggerClientEvent('blue_dispatch:client:panel', src, 'hit', hit)
end

function reader.lastHit(src, plate)
    local seen = recent[src]
    local unit = seen and viewers.resolve(src)
    if not unit or unit.service ~= 'police' or unit.citizenid ~= seen.cid then return end
    plate = plateOf(plate)
    for _, hit in ipairs(seen.hits) do
        if hit.plate == plate and os.time() - hit.at < 180 then return hit end
    end
end

local sweep = 0
local function expire(now)
    if now < sweep then return end
    sweep = now + 60
    for plate, entry in pairs(plates) do
        if now >= entry.expires then plates[plate] = nil end
    end
    for car, crew in pairs(crews) do
        for plate, untilAt in pairs(crew.hits) do
            if now >= untilAt then crew.hits[plate] = nil end
        end
        if not DoesEntityExist(car) then crews[car] = nil end
    end
end

-- The history belongs to the patrol vehicle. A new passenger sees the same last twenty plates.
local historyRates = {}
RegisterNetEvent('blue_dispatch:server:readHistory', function()
    local src = source
    if not policy.take(historyRates, src, 3, 1, os.time()) then return end
    local car, cid = policeCar(src)
    if not car or not emergency(car) then return end
    local current, character = policeCar(src)
    if current ~= car or cid ~= character then return end
    TriggerClientEvent('blue_dispatch:client:reads', src, NetworkGetNetworkIdFromEntity(car), crews[car] and crews[car].reads or {})
end)

RegisterNetEvent('blue_dispatch:server:readPlate', function(netId)
    local src = source
    if type(netId) ~= 'number' or not policy.int(netId, 1, 65535) then return end
    if not policy.take(rates, src, 4, 500, GetGameTimer()) then return end
    local car, cid = policeCar(src)
    if not car then return end
    local plate, entity = target(car, netId)
    if not plate or not emergency(car) then return end
    local now = os.time()
    expire(now)
    reader.wanted()
    local entry = lookup(plate, now)
    if not entry then return end

    -- Recheck after yielding. Never put an old plate's flags on a replacement car.
    local current, character = policeCar(src)
    if current ~= car or character ~= cid then return end
    local actual, vehicle, p, ahead = target(car, netId)
    if actual ~= plate or vehicle ~= entity then return end
    now = os.time()
    local flags, tone, smog, alarm, text, fallback = details(plate, entry)
    local crew = crews[car] or { reads = {}, hits = {}, last = {} }
    crews[car] = crew
    local previous = crew.last[ahead]
    local read
    if not previous or previous.plate ~= plate or previous.tone ~= tone or now - previous.seen > 3 then
        local info = viewers.core('GetVehiclesByHash', GetEntityModel(vehicle))
        read = { plate = plate, model = info and policy.text(info.name, 60) or fallback, ahead = ahead, at = now, tone = tone }
        table.insert(crew.reads, 1, read)
        crew.reads[21] = nil
        crew.last[ahead] = { plate = plate, tone = tone, model = read.model }
    end
    crew.last[ahead].seen = now

    local hit
    if alarm and (crew.hits[plate] or 0) <= now then
        crew.hits[plate] = now + 180
        hit = {
            plate = plate, model = crew.last[ahead].model, kind = alarm, text = text,
            x = p.x, y = p.y, z = p.z, street = '', at = now, ahead = ahead,
        }
    end
    local remaining = alarm and math.max(0, (crew.hits[plate] or 0) - now - 165) or 0
    local carId = NetworkGetNetworkIdFromEntity(car)
    local function deliver(to, citizenid)
        TriggerClientEvent('blue_dispatch:client:reading', to, carId, netId, plate, flags, smog, remaining, read)
        if hit then notify(to, citizenid, hit) end
    end
    deliver(src, cid)
    if not read and not hit then return end
    for other, unit in pairs(viewers.current) do
        if other ~= src and unit.service == 'police' then
            local ped = GetPlayerPed(other)
            if ped ~= 0 and GetVehiclePedIsIn(ped, false) == car then
                local currentCar, otherCid = policeCar(other)
                if currentCar == car and otherCid == unit.citizenid then deliver(other, otherCid) end
            end
        end
    end
end)

AddEventHandler('playerDropped', function()
    recent[source], rates[source], historyRates[source] = nil, nil, nil
end)

AddEventHandler('entityRemoved', function(entity) crews[entity] = nil end)
AddEventHandler('onResourceStop', function(name)
    if name == 'blue_vin' then plates = {} end
    if name == 'blue_mdt' then bolos = {} end
end)

return reader

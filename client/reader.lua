-- Vehicle and speed are local display data. The server sees only the target network ID.
local state = require 'client.state'
local policy = require 'shared.policy'
local unitConvar = GetConvar and GetConvar('blue_dispatch:unit', ''):lower() or ''
local unit, factor
if unitConvar == 'kmh' then
    unit, factor = 'kmh', 3.6
elseif unitConvar == 'mph' then
    unit, factor = 'mph', 2.23694
else
    local hud = LoadResourceFile('blue_hud', 'configs/config.lua') or ''
    local metric = hud:match('useMPH%s*=%s*false')
    unit, factor = metric and 'kmh' or 'mph', metric and 3.6 or 2.23694
end
local helicopters = {}
for _, name in ipairs({ 'polmav', 'onx_polmav', 'onx_polmav2', 'onx_polcon' }) do
    helicopters[joaat(name)] = true
end

local car, airborne, manual, boardOpen
local rows, reads, warned = {}, {}, {}
local generation, nextScan = 0, 0
local lastPacket, queued, nextSend = nil, nil, 0

local function eligible()
    return car and DoesEntityExist(car) and (cache.seat == -1 or cache.seat == 0)
        and state.onDuty and state.me and state.me.service == 'police' and state.settings.plateReader
end

local function enabled() return eligible() and state.prefs.reader end

local function sendPanel(data)
    -- Changes during a tick replace the waiting snapshot, including a hide on leaving the vehicle.
    local wait = nextSend - GetGameTimer()
    if wait > 0 then
        if not queued then
            SetTimeout(wait, function()
                local latest = queued
                queued = nil
                if latest then sendPanel(latest) end
            end)
        end
        queued = data
        return
    end
    queued = nil
    local encoded = json.encode(data)
    if encoded == lastPacket then return end
    lastPacket, nextSend = encoded, GetGameTimer() + 250
    state.send('reader', data)
end

local function clear()
    if boardOpen or next(reads) then state.send('reads', {}) end
    if lastPacket or queued then sendPanel({ shown = false, unit = unit, own = 0, limit = state.prefs.readerLimit }) end
    rows, reads, warned, manual, boardOpen, nextScan = {}, {}, {}, false, false, 0
end

local function belongs(id)
    return enabled() and NetworkGetEntityIsNetworked(car) and NetworkGetNetworkIdFromEntity(car) == id
end

RegisterNetEvent('blue_dispatch:client:reads', function(id, history)
    if source ~= 65535 or not belongs(id) or not state.boardOpen then return end
    reads = history
    state.send('reads', reads)
end)

RegisterNetEvent('blue_dispatch:client:reading', function(id, netId, plate, flags, smog, hold, read, stolenUnknown)
    if source ~= 65535 or not belongs(id) then return end
    -- Cars can cross while an export is yielding. No flags, hold or smog may transfer between plates.
    for _, row in pairs(rows) do
        if row.netId == netId and row.plate == plate then
            row.flags, row.smog, row.stolenUnknown = flags, smog, stolenUnknown
            local now = GetGameTimer()
            if hold > 0 and (row.untilAt or 0) <= now then row.untilAt = now + hold * 1000 end
        end
    end
    if read and boardOpen and state.boardOpen then
        table.insert(reads, 1, read)
        reads[21] = nil
        state.send('reads', reads)
    end
end)

local function speed(entity)
    return math.floor(GetEntitySpeed(entity) * factor + 0.5)
end

local function plateOf(entity)
    local plate = policy.text(GetVehicleNumberPlateText(entity), 16)
    return plate and plate:upper()
end

local function locked(row)
    return manual or (row and row.untilAt and row.untilAt > GetGameTimer()) or false
end

local colorNames = {
    [0] = 'Black', [1] = 'Graphite', [2] = 'Black Steel', [3] = 'Dark Silver', [4] = 'Silver', [5] = 'Blue Silver',
    [6] = 'Steel Grey', [7] = 'Shadow Silver', [8] = 'Stone Silver', [9] = 'Midnight Silver', [10] = 'Gun Metal',
    [11] = 'Anthracite', [12] = 'Matte Black', [13] = 'Matte Grey', [14] = 'Light Grey', [27] = 'Red', [28] = 'Torino Red',
    [29] = 'Formula Red', [30] = 'Blaze Red', [31] = 'Grace Red', [32] = 'Garnet Red', [35] = 'Candy Red',
    [36] = 'Sunrise Orange', [38] = 'Orange', [42] = 'Yellow', [49] = 'Dark Green', [50] = 'Racing Green',
    [52] = 'Olive Green', [53] = 'Green', [54] = 'Blue Green', [61] = 'Midnight Blue', [62] = 'Dark Blue',
    [63] = 'Saxony Blue', [64] = 'Blue', [65] = 'Mariner Blue', [67] = 'Diamond Blue', [68] = 'Surf Blue',
    [70] = 'Ultra Blue', [71] = 'Purple', [72] = 'Spinnaker Blue', [73] = 'Ultra Blue', [88] = 'Taxi Yellow',
    [89] = 'Race Yellow', [90] = 'Bronze', [94] = 'Brown', [96] = 'Chocolate Brown', [106] = 'Cream', [107] = 'Cream',
    [111] = 'White', [112] = 'Frost White', [120] = 'Chrome', [131] = 'Matte White', [134] = 'Pure White',
    [135] = 'Hot Pink', [136] = 'Salmon Pink', [137] = 'Pink', [138] = 'Orange', [139] = 'Green', [140] = 'Blue',
    [141] = 'Black Blue', [142] = 'Black Purple', [143] = 'Black Red', [145] = 'Purple', [148] = 'Matte Purple',
    [150] = 'Lava Red',
}

local function colorOf(entity)
    if not GetVehicleColours then return nil end
    local primary = GetVehicleColours(entity)
    return colorNames[primary] or nil
end

local function display(side)
    local row = rows[side]
    if not row then return end
    local hold = locked(row)
    if not hold then
        if not DoesEntityExist(row.entity) or not IsEntityAVehicle(row.entity) or plateOf(row.entity) ~= row.plate then
            rows[side] = nil
            return
        end
        row.speed = speed(row.entity)
    end
    if not manual then
        local limit, now = state.prefs.readerLimit, GetGameTimer()
        if limit > 0 and row.speed > limit and (warned[row.netId] or 0) <= now then
            warned[row.netId] = now + 30000
            state.send('tone', { name = 'speed' })
        end
    end
    return {
        plate = row.plate, model = row.model, color = row.color, at = row.at,
        speed = row.speed, locked = hold, flags = row.flags, smog = row.smog, stolenUnknown = row.stolenUnknown,
    }
end

local function probe(side)
    if locked(rows[side]) then return end
    local from = GetEntityCoords(car)
    local to
    if airborne then
        local angle = math.rad(GetEntityHeading(car))
        -- 36 m ahead and 48 m down, independent of aircraft bank and pitch.
        to = { x = from.x - math.sin(angle) * 36, y = from.y + math.cos(angle) * 36, z = from.z - 48 }
    else
        to = GetOffsetFromEntityInWorldCoords(car, 0.0, side == 'front' and 30.0 or -30.0, 0.0)
    end
    -- Vehicles only: a wide capsule also intersects the road. Check walls and props after the hit.
    return StartShapeTestCapsule(from.x, from.y, from.z, to.x, to.y, to.z, airborne and 3.5 or 2.0, 2, car, 7)
end

local function result(side, handle)
    local status, hit, _, _, entity = GetShapeTestResult(handle)
    if status == 1 then return handle end
    if locked(rows[side]) then return end
    local old = rows[side]
    rows[side] = nil
    if status ~= 2 or (hit ~= true and hit ~= 1) or entity == 0 or entity == car or not DoesEntityExist(entity)
        or not IsEntityAVehicle(entity) or not NetworkGetEntityIsNetworked(entity)
        or not HasEntityClearLosToEntity(car, entity, 17) then return end
    local a, b = GetEntityCoords(car), GetEntityCoords(entity)
    if (a.x-b.x)^2 + (a.y-b.y)^2 + (a.z-b.z)^2 > (airborne and 60 or 30)^2 then return end
    local plate, netId = plateOf(entity), NetworkGetNetworkIdFromEntity(entity)
    if not plate then return end
    if old and old.netId == netId and old.entity == entity and old.plate == plate then
        rows[side] = old
    else
        local code = GetDisplayNameFromVehicleModel(GetEntityModel(entity))
        local label = GetLabelText(code)
        rows[side] = {
            entity = entity, netId = netId, plate = plate, speed = speed(entity), flags = {},
            model = label and label ~= 'NULL' and label or code,
            color = colorOf(entity),
            at = GetCloudTimeAsInt and GetCloudTimeAsInt() or nil,
        }
    end
    TriggerServerEvent('blue_dispatch:server:readPlate', netId)
end

local function sweep(run)
    local started = GetGameTimer()
    nextScan = started + 1000
    for id, expiry in pairs(warned) do if expiry <= started then warned[id] = nil end end
    local front = probe('front')
    local rear = not airborne and probe('rear')
    while front or rear do
        Wait(0)
        if run ~= generation or not enabled() then return end
        if front then front = result('front', front) end
        if rear then rear = result('rear', rear) end
        if GetGameTimer() - started >= 250 then
            if front and not locked(rows.front) then rows.front = nil end
            if rear and not locked(rows.rear) then rows.rear = nil end
            break
        end
    end
end

local function watch(vehicle)
    generation = generation + 1
    local run = generation
    clear()
    car = nil
    if not vehicle or not DoesEntityExist(vehicle) then return end
    airborne = helicopters[GetEntityModel(vehicle)] == true
    if not airborne and GetVehicleClass(vehicle) ~= 18 then return end
    car = vehicle
    CreateThread(function()
        local active = false
        while run == generation and DoesEntityExist(vehicle) do
            local start = GetGameTimer()
            if enabled() then
                active = true
                if boardOpen ~= state.boardOpen then
                    boardOpen = state.boardOpen
                    if boardOpen then TriggerServerEvent('blue_dispatch:server:readHistory') end
                end
                if not manual and start >= nextScan then sweep(run) end
                if run ~= generation then return end
                if enabled() then
                    sendPanel({
                        shown = true, unit = unit, own = speed(vehicle), limit = state.prefs.readerLimit, held = manual,
                        front = display('front'), rear = display('rear'),
                    })
                end
            elseif active then
                clear()
                active = false
            end
            Wait(math.max(1, 250 - (GetGameTimer() - start)))
        end
        if run == generation then clear() end
    end)
end

local function toggle()
    if not eligible() then return end
    state.setPrefs({ reader = not state.prefs.reader })
    if not state.prefs.reader then clear() end
end

lib.addKeybind({ name = 'blue_dispatch_reader', description = 'Toggle plate reader', defaultKey = 'LBRACKET', onPressed = toggle })
lib.addKeybind({
    name = 'blue_dispatch_reader_lock', description = 'Hold or release both reader rows', defaultKey = 'RBRACKET',
    onPressed = function()
        if not enabled() then return end
        manual = not manual and next(rows) ~= nil -- a hold stops the scan, so only with a car to hold
        if not manual then nextScan = 0 end
    end,
})
RegisterCommand('platereader', toggle, false)
lib.onCache('vehicle', watch)
watch(cache.vehicle)

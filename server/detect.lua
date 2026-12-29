-- The game can report only its own actions. All incident data is a snapshot taken here, before the caller delay.
local policy = require 'shared.policy'
local settings = require 'server.settings'
local viewers = require 'server.viewers'
local calls = require 'server.calls'
local prison = require('shared.config').prison
local kinds = {}
for _, item in ipairs(require 'shared.alerts') do kinds[item.kind] = item end

local distances = { shots = 120, fight = 40, explosion = 150, crash = 80, armed = 40, reckless = 40 }
local sight = { fight = true, armed = true, reckless = true }

local function distance2(a, b)
    return (a.x - b.x)^2 + (a.y - b.y)^2 + (a.z - b.z)^2
end

-- Gabz mapdata, gabz-doorlocks/{ammunation,mrpd}.lua: the two range doors and the MRPD double doors.
-- Limit these to the range floor so a street above it isn't quiet.
local ranges = {
    { x = 8.49, y = -1094.39, z = 29.91, radius = 18 },
    { x = 827.27, y = -2164.65, z = 29.74, radius = 18 },
    { x = 486.82, y = -1002.90, z = 30.79, radius = 16 },
}

local function inside(p, zone)
    return (p.x - zone.x)^2 + (p.y - zone.y)^2 <= zone.radius^2
end

local function quiet(p, kind)
    if inside(p, prison) then return true end
    -- blue_testgrounds/travel.lua: 1,200 m square including the crash lanes and south annex.
    if p.x >= -4800 and p.x <= -3600 and p.y >= -1900 and p.y <= -700 and GetResourceState('blue_testgrounds') == 'started' then return true end
    if kind == 'shots' or kind == 'armed' or kind == 'explosion' then
        for _, range in ipairs(ranges) do
            if math.abs(p.z - range.z) <= 4 and inside(p, range) then return true end
        end
    end
    for _, zone in ipairs(settings.get().quietZones) do
        if inside(p, zone) then return true end
    end
end

-- Qbox's table uses signed hashes, network damage events can use unsigned ones.
local weapons = {}
local gunTypes = {
    Pistol = true, Shotgun = true, ['Assault Rifle'] = true, ['Heavy Weapons'] = true,
    ['Light Machine Gun'] = true, ['Submachine Gun'] = true, ['Sniper Rifle'] = true,
}
for hash, item in pairs(viewers.core('GetWeapons') or {}) do
    if gunTypes[item.weapontype] then weapons[hash & 0xffffffff] = 'gun' end
    if item.weapontype == 'Melee' then weapons[hash & 0xffffffff] = 'melee' end
end
weapons[joaat('WEAPON_NAVYCARBINE') & 0xffffffff] = 'gun' -- ox_inventory addition
for _, name in ipairs({ 'STUNGUN', 'STUNGUN_MP', 'FLAREGUN', 'SNOWLAUNCHER', 'FIREWORK' }) do
    weapons[joaat('WEAPON_' .. name) & 0xffffffff] = nil
end

local function silenced(src)
    if GetResourceState('ox_inventory') ~= 'started' then return false end
    local ok, slot = pcall(function() return exports.ox_inventory:GetCurrentWeapon(src) end)
    local components = ok and slot and slot.metadata and slot.metadata.components
    if type(components) ~= 'table' then return false end
    for _, item in pairs(components) do
        if item == 'at_suppressor_light' or item == 'at_suppressor_heavy' then return true end
    end
    return false
end

-- GTA paint indices grouped into colours a bystander might name.
local colours = {}
for shade, ids in pairs({
    black = { 0, 1, 2, 11, 12, 15, 21, 147 }, grey = { 3, 6, 7, 8, 9, 10, 13, 14, 16, 18, 19, 22, 23, 24, 26, 156 },
    silver = { 4, 5, 17, 20, 25, 117, 118, 119, 120 }, red = { 27, 28, 29, 30, 31, 35, 39, 43, 44, 46, 47, 48, 150 },
    ['dark red'] = { 32, 33, 34, 40, 45, 143 }, orange = { 36, 38, 41, 123, 124, 130, 138 },
    green = { 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 92, 125, 128, 133, 139, 144, 151, 152, 155 },
    ['dark blue'] = { 61, 62, 75, 76, 84, 141 }, purple = { 71, 72, 142, 145, 148, 149 },
    yellow = { 42, 88, 89, 91, 126 }, gold = { 37, 90, 158, 159 }, pink = { 135, 136, 137 },
    white = { 107, 111, 112, 113, 121, 122, 131, 132, 134 }, brown = { 108, 109, 110, 114, 115, 116, 129, 153, 154 },
}) do
    for _, id in ipairs(ids) do colours[id] = shade end
end
for i = 63, 87 do colours[i] = colours[i] or 'blue' end
for i = 94, 106 do colours[i] = 'brown' end

local directions = { 'north', 'northwest', 'west', 'southwest', 'south', 'southeast', 'east', 'northeast' }
local function description(kind, data, car)
    -- A network explosion's sender may just own a destroyed vehicle. Never identify them as the cause.
    if kind == 'explosion' then return 'A loud blast was heard. The cause is unknown.' end
    local gender = data.charinfo and data.charinfo.gender
    local person = gender == 0 and 'Man' or gender == 1 and 'Woman' or 'Person'
    if kind == 'fight' then return person .. ' seen fighting.' end
    if kind == 'armed' then return person .. ' pointing a gun.' end
    if car == 0 then return person .. ' on foot.' end
    local info = viewers.core('GetVehiclesByHash', GetEntityModel(car))
    local model = info and policy.text(info.name, 40) or 'vehicle'
    local primary, secondary = GetVehicleColours(car)
    local colour, trim = colours[primary], colours[secondary]
    if colour and trim and trim ~= colour then colour = colour .. ' and ' .. trim end
    local vehicle = (colour and colour .. ' ' or '') .. model
    local article = vehicle:match('^[AEIOUaeiou]') and 'an ' or 'a '
    local text = person .. ' in ' .. article .. vehicle
    local plate = policy.text(GetVehicleNumberPlateText(car), 12)
    if plate and #plate >= 4 and plate:match('^%w%w%w') then text = text .. ', plate starts with ' .. plate:sub(1, 3) end
    if kind ~= 'crash' and GetEntitySpeed(car) > 2 then
        text = text .. ', heading ' .. directions[math.floor((GetEntityHeading(car) + 22.5) / 45) % 8 + 1]
    end
    return text .. '.'
end

local function playerWitness(src, p, distance, visiblePed)
    for _, id in ipairs(GetPlayers()) do
        local other = tonumber(id)
        if other ~= src and GetPlayerRoutingBucket(other) == 0 then
            local ped = GetPlayerPed(other)
            if ped ~= 0 and (not visiblePed or ped == visiblePed) and GetEntityHealth(ped) > 100
                and distance2(p, GetEntityCoords(ped)) <= distance^2
                and not Player(other).state.isDead then return true end
        end
    end
end

-- Reserve the real spot before calls.create can yield. Never group by a grid boundary or by the blurred pin.
local inserting = {}
local spots = setmetatable({}, { __mode = 'k' })
local serial = 0
local function scene(kind, p)
    local prefix = 'auto:' .. kind .. ':'
    for key, location in pairs(inserting) do
        if key:sub(1, #prefix) == prefix and distance2(location, p) <= 100^2 then return key end
    end
    for _, call in pairs(calls.active) do
        local key = call.incidentKey
        -- Ten minutes without news: a new incident gets its own call, with sound and popup.
        if key and key:sub(1, #prefix) == prefix and os.time() - (call.lastReportAt or call.created) < 600
            and distance2(spots[call] or call, p) <= 100^2 then return key end
    end
    serial = serial + 1
    return ('%s%d:%d:%d'):format(prefix, os.time(), GetGameTimer(), serial)
end

local function publish(report)
    local kind, p = report.kind, report.point
    if not settings.get().alerts[kind].on or quiet(p, kind) then return end
    local def, coords = kinds[kind], p
    local radius
    if kind == 'shots' or kind == 'explosion' then
        radius = math.random(25, 60)
        local angle, offset = math.random() * 2 * math.pi, radius * (0.5 + math.random() * 0.45)
        coords = { x = p.x + math.sin(angle) * offset, y = p.y + math.cos(angle) * offset, z = p.z }
    end
    local key = scene(kind, p)
    inserting[key] = inserting[key] or p
    local ok, call = pcall(calls.create, {
        service = 'police', shared = kind == 'crash' or kind == 'explosion', origin = 'auto:' .. kind,
        title = def.label, code = def.code, priority = def.priority, description = report.description,
        coords = coords, sceneCoords = p, radius = radius, key = key, lifetime = true, moves = kind == 'reckless',
    })
    if ok and call then
        spots[call] = kind == 'reckless' and p or spots[call] or inserting[key] or p
    else
        lib.print.warn(('Could not save %s alert'):format(kind))
    end
    -- A waiter timing out cannot release the first writer's spot.
    if inserting[key] == p then inserting[key] = nil end
end

local attempts, limits, cooldowns, pending = {}, {}, {}, {}
local ticket, sweep = 0, 0

local function witnessed(report)
    local now, cid, kind = os.time(), report.citizenid, report.kind
    local alert = settings.get().alerts[kind]
    local pauses = cooldowns[cid] or {}
    if not alert.on or (pauses[kind] or 0) > now or not policy.take(limits, cid, 3, 20, now) then return end
    pauses[kind] = now + alert.cooldown
    cooldowns[cid] = pauses
    SetTimeout(math.random(2500, 5000), function() publish(report) end)
end

-- A response can only confirm a server-issued, short-lived request for this source. No client-provided position.
RegisterNetEvent('blue_dispatch:server:witness', function(id, netId)
    local src = source
    if type(id) ~= 'number' or type(netId) ~= 'number' or not policy.int(netId, 1, 65535) then return end
    local report = pending[id]
    if not report or report.src ~= src then return end
    pending[id] = nil
    local ped = NetworkGetEntityFromNetworkId(netId)
    if ped == 0 or not DoesEntityExist(ped) or GetEntityType(ped) ~= 1
        or GetEntityRoutingBucket(ped) ~= 0 or GetEntityHealth(ped) <= 100 then return end
    if IsPedAPlayer(ped) then
        if sight[report.kind] and playerWitness(src, report.point, distances[report.kind], ped) then witnessed(report) end
        return
    end
    local pop = GetEntityPopulationType(ped)
    if pop < 1 or pop > 5 or distance2(report.point, GetEntityCoords(ped)) > distances[report.kind]^2 then return end
    witnessed(report)
end)

local function inspect(src, kind, explosion, damage)
    local now = os.time()
    if not src or src <= 0 or not settings.get().alerts[kind].on then return end
    if not policy.take(attempts, src, 4, 1, now) or GetPlayerRoutingBucket(src) ~= 0 then return end
    local data = viewers.player(src)
    if not data or not data.citizenid or not data.job then return end
    if data.job.onduty and (data.job.type == 'leo' or data.job.type == 'ems') then return end
    if (tonumber(data.metadata and data.metadata.injail) or 0) > 0 then return end
    local pauses = cooldowns[data.citizenid]
    if pauses and (pauses[kind] or 0) > now then return end
    local ped = GetPlayerPed(src)
    local here = ped ~= 0 and policy.coords(GetEntityCoords(ped))
    if not here or quiet(here, kind) then return end
    local p = explosion or here
    if explosion and (distance2(here, p) > 60^2 or quiet(p, kind)) then return end
    local car = GetVehiclePedIsIn(ped, false)
    if kind == 'crash' or kind == 'reckless' then
        -- shortcut: only the driver's game has the speed and occupant health samples from before the crash.
        -- A bogus report is restricted to that driver's current car, position and server-side limits.
        if car == 0 and kind == 'crash' then -- thrown out: the car they just drove, still close by
            car = GetVehiclePedIsIn(ped, true)
            if car == 0 or not DoesEntityExist(car) or GetLastPedInVehicleSeat(car, -1) ~= ped
                or distance2(here, GetEntityCoords(car)) > 60^2 then return end
        elseif car == 0 or GetPedInVehicleSeat(car, -1) ~= ped then return end
        if kind == 'reckless' and GetEntitySpeed(car) * 3.6 < 170 then return end
    elseif kind ~= 'explosion' then
        local weapon = GetCurrentPedWeapon(ped) & 0xffffffff
        if kind == 'fight' then
            if car ~= 0 or weapons[weapon] ~= 'melee' then return end
            if damage then
                if damage.weaponType & 0xffffffff ~= weapon or not policy.int(damage.hitGlobalId, 1, 65535) then return end
                local hit = NetworkGetEntityFromNetworkId(damage.hitGlobalId)
                if hit == 0 or hit == ped or not DoesEntityExist(hit) or GetEntityType(hit) ~= 1
                    or GetEntityRoutingBucket(hit) ~= 0 or distance2(p, GetEntityCoords(hit)) > 6^2 then return end
            end
        elseif weapons[weapon] ~= 'gun' or (kind == 'shots' and silenced(src)) or (kind == 'armed' and car ~= 0) then
            return
        end
    end
    if now >= sweep then
        sweep = now + 300
        for cid, bucket in pairs(limits) do
            if now - bucket.at > 3600 then cooldowns[cid], limits[cid] = nil, nil end
        end
    end
    local report = { src = src, citizenid = data.citizenid, kind = kind, point = p, description = description(kind, data, car) }
    if not sight[kind] and playerWitness(src, p, distances[kind]) then return witnessed(report) end
    ticket = ticket + 1
    local id = ticket
    pending[id] = report
    SetTimeout(1800, function() pending[id] = nil end)
    TriggerClientEvent('blue_dispatch:client:witness', src, id, p, distances[kind], sight[kind] == true)
end

RegisterNetEvent('blue_dispatch:server:detect', function(kind)
    if type(kind) ~= 'string' or not kinds[kind] or kind == 'explosion' then return end
    inspect(source, kind)
end)

-- OneSync only forwards damage to remotely owned entities. Ignore bullets here: misses also count as shots,
-- and neither sustained automatic fire nor an NPC firing under a player's ownership should do work per hit.
AddEventHandler('weaponDamageEvent', function(sender, event)
    if type(event) ~= 'table' or type(event.weaponType) ~= 'number' or not math.tointeger(event.weaponType)
        or weapons[event.weaponType & 0xffffffff] ~= 'melee' then return end
    inspect(tonumber(sender), 'fight', nil, event)
end)

-- eExplosionTag: steam, flame jets, hydrants, gas jets, bullets, smoke, gas, flare, extinguisher, bird,
-- fireworks, snowball, water and non-explosive mines. These effects can repeat many times a second.
local harmless = {}
for _, tag in ipairs({ 11, 12, 13, 14, 18, 19, 20, 21, 22, 24, 33, 35, 38, 39, 66, 67, 68, 74, 75, 76, 77 }) do
    harmless[tag] = true
end
AddEventHandler('explosionEvent', function(sender, event)
    if type(event) ~= 'table' or event.isAudible == false or event.isAudible == 0
        or event.damageScale == 0 then return end -- damage 0 is an effect: qbx_fireworks uses types 45 and 61 that way
    local tag = policy.int(event.explosionType, 0, 83)
    if not tag or harmless[tag] then return end
    local point = policy.coords({ x = event.posX, y = event.posY, z = event.posZ })
    if point then inspect(tonumber(sender), 'explosion', point) end
end)

AddEventHandler('playerDropped', function()
    local src = source
    attempts[src] = nil
    for id, report in pairs(pending) do if report.src == src then pending[id] = nil end end
end)

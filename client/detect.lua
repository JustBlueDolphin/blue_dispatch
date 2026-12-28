-- Only the local player's own actions. No name, position, vehicle, target or weapon in a report.
local state = require 'client.state'
local sent = {}

local function report(kind)
    local now = GetGameTimer()
    if not state.settings.alerts[kind] or (sent[kind] and now - sent[kind] < 5000) then return end
    sent[kind] = now
    TriggerServerEvent('blue_dispatch:server:detect', kind)
end

-- Asked for ambient witnesses and for visual incidents where a wall can block a nearby player's view.
RegisterNetEvent('blue_dispatch:client:witness', function(ticket, point, distance, sight)
    if source ~= 65535 then return end
    for _, ped in ipairs(GetGamePool('CPed')) do
        if ped ~= cache.ped and DoesEntityExist(ped) then
            local pop = GetEntityPopulationType(ped)
            if ((sight and IsPedAPlayer(ped)) or (pop >= 1 and pop <= 5 and IsPedHuman(ped))) and not IsPedDeadOrDying(ped, true)
                and NetworkGetEntityIsNetworked(ped) then
                local p = GetEntityCoords(ped)
                if (p.x - point.x)^2 + (p.y - point.y)^2 + (p.z - point.z)^2 <= distance^2
                    and (not sight or HasEntityClearLosToEntity(ped, cache.ped, 17)) then
                    TriggerServerEvent('blue_dispatch:server:witness', ticket, NetworkGetNetworkIdFromEntity(ped))
                    return
                end
            end
        end
    end
end)

-- entityDamaged includes locally-owned NPCs, which don't generate weaponDamageEvent on the server.
local unarmed, melee = joaat('WEAPON_UNARMED'), joaat('GROUP_MELEE')
AddEventHandler('entityDamaged', function(victim, culprit, weapon)
    if culprit ~= cache.ped or victim == culprit or not state.settings.alerts.fight then return end
    -- The game may give this hash unsigned.
    if weapon & 0xffffffff ~= unarmed & 0xffffffff and GetWeapontypeGroup(weapon) ~= melee then return end
    if DoesEntityExist(victim) and IsEntityAPed(victim) and IsPedHuman(victim) then report('fight') end
end)

local guns = {}
for _, group in ipairs({ 'PISTOL', 'SMG', 'RIFLE', 'MG', 'SHOTGUN', 'SNIPER', 'HEAVY' }) do
    guns[joaat('GROUP_' .. group)] = true
end
local ignore = {}
for _, name in ipairs({ 'STUNGUN', 'STUNGUN_MP', 'FLAREGUN', 'SNOWLAUNCHER', 'FIREWORK' }) do
    ignore[joaat('WEAPON_' .. name)] = true
end

local function firearm(weapon)
    return weapon and weapon ~= unarmed and not ignore[weapon] and guns[GetWeapontypeGroup(weapon)]
end

-- Catch a single shot before ox_lib's next weapon cache change, too.
AddEventHandler('CEventGunShot', function(_, shooter)
    if shooter == cache.ped and state.settings.alerts.shots and firearm(GetSelectedPedWeapon(shooter))
        and not IsPedCurrentWeaponSilenced(shooter) then report('shots') end
end)

local weaponRun, driveRun = 0, 0

local function watchWeapon(weapon)
    weaponRun = weaponRun + 1
    local run = weaponRun
    if not firearm(weapon) then return end
    CreateThread(function()
        local aiming
        while run == weaponRun do
            local enabled = state.settings.alerts
            if not enabled.shots and not enabled.armed then return end
            local ped = cache.ped
            if IsPedShooting(ped) then
                aiming = nil
                if enabled.shots and not IsPedCurrentWeaponSilenced(ped) then report('shots') end
            elseif enabled.armed and not cache.vehicle and IsPlayerFreeAiming(cache.playerId) then
                local now = GetGameTimer()
                aiming = aiming or now
                -- A quick look down the sights, holstering, and sustained firing aren't extra calls.
                if now - aiming >= 2500 and (not sent.shots or now - sent.shots >= 10000) then report('armed') end
            else
                aiming = nil
            end
            Wait(enabled.shots and 0 or 100)
        end
    end)
end

local function occupants(car, seats)
    local health = { [cache.ped] = GetEntityHealth(cache.ped) }
    for seat = 0, seats - 1 do
        if not IsVehicleSeatFree(car, seat) then
            local ped = GetPedInVehicleSeat(car, seat)
            if ped ~= 0 then health[ped] = GetEntityHealth(ped) end
        end
    end
    return health
end

local function injured(health)
    for ped, before in pairs(health) do
        if DoesEntityExist(ped) and GetEntityHealth(ped) < before then return true end
    end
end

local function watchDriver()
    driveRun = driveRun + 1
    local run = driveRun
    -- ox_lib fires the change before replacing the cached value. Seat and vehicle can change together.
    SetTimeout(0, function()
        local car = cache.vehicle
        if run ~= driveRun or not car or cache.seat ~= -1 or not DoesEntityExist(car) then return end
        local class = GetVehicleClass(car)
        if (class >= 13 and class <= 16) or class == 21 then return end
        local seats = GetVehicleMaxNumberOfPassengers(car)
        local speed, sampled, health, engine, fast, impact
        while run == driveRun and DoesEntityExist(car) and GetPedInVehicleSeat(car, -1) == cache.ped do
            local enabled = state.settings.alerts
            if not enabled.crash and not enabled.reckless then return end
            local now, current = GetGameTimer(), GetEntitySpeed(car) * 3.6
            if enabled.crash then
                if health and now - sampled <= 250 and speed - current > 80 then
                    impact = { health = health, engine = engine, untilAt = now + 350 }
                end
                -- Damage can arrive a few ticks after the deceleration, especially for a passenger.
                if impact and now <= impact.untilAt then
                    if injured(impact.health) or (impact.engine > 0 and GetVehicleEngineHealth(car) <= 0) then
                        report('crash')
                        impact = nil
                    end
                else
                    impact = nil
                end
                if current > 80 then
                    health, engine = occupants(car, seats), GetVehicleEngineHealth(car)
                else
                    health = nil
                end
            else
                health, impact = nil, nil
            end
            if enabled.reckless and current > 180 and (not sampled or now - sampled <= 500) then
                fast = fast or now
                if now - fast >= 6000 then report('reckless') end
            else
                fast = nil
            end
            speed, sampled = current, now
            Wait(enabled.crash and 100 or 250)
        end
        -- Thrown out: the seat is empty before the next sample, and the injury can come with the landing.
        local before = impact and impact.health or health and GetGameTimer() - sampled <= 250
            and DoesEntityExist(car) and speed - GetEntitySpeed(car) * 3.6 > 80 and health
        if before then
            Wait(1500)
            if injured(before) then report('crash') end
        end
    end)
end

lib.onCache('weapon', watchWeapon)
lib.onCache('seat', watchDriver)
lib.onCache('vehicle', watchDriver)

local function resume()
    if cache.weapon then watchWeapon(cache.weapon) end
    if cache.vehicle then watchDriver() end
end

AddStateBagChangeHandler('blueDispatchAlerts', 'global', function() SetTimeout(0, resume) end)
resume()

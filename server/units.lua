local viewers = require 'server.viewers'
local calls = require 'server.calls'
local settings = require 'server.settings'
local policy = require 'shared.policy'

local units = {}
local down = {}
local vehicles = {} -- last sampled network IDs, for group-only refreshes
local memberGroup = {} -- citizenid -> groupId (leader's citizenid)
local groupOrder = {} -- groupId -> array of citizenids in join order
local MAX_GROUP <const> = 4
local ARRIVAL_RADIUS <const> = 60.0
local ARRIVAL_HEIGHT <const> = 8.0
local ARRIVAL_SPEED <const> = 3.0 -- metres per second
local departments = { police = 'LSPD', bcso = 'BCSO', sasp = 'SASP', ambulance = 'EMS', hospital = 'PILLBOX' }
local types = { bike = 'bike', bicycle = 'bike', heli = 'heli', plane = 'plane', boat = 'boat', submarine = 'boat' }

function units.groupOf(cid)
    return cid and memberGroup[cid] or nil
end

function units.groupMembers(cid)
    local gid = cid and memberGroup[cid]
    local order = gid and groupOrder[gid]
    if not order then
        local self = cid and viewers.byCitizen(cid)
        return self and { self } or {}
    end
    local out = {}
    for _, memberCid in ipairs(order) do
        local v = viewers.byCitizen(memberCid)
        if v then out[#out + 1] = v end
    end
    return out, #out ~= #order
end

function units.leaveGroup(cid)
    local gid = cid and memberGroup[cid]
    if not gid then return false end
    memberGroup[cid] = nil
    local order = groupOrder[gid]
    if not order then return true end
    for i = #order, 1, -1 do
        if order[i] == cid then table.remove(order, i) end
    end
    if #order <= 1 then
        for _, remaining in ipairs(order) do memberGroup[remaining] = nil end
        groupOrder[gid] = nil
    elseif gid == cid then
        local newLeader = order[1]
        groupOrder[gid] = nil
        groupOrder[newLeader] = order
        for _, remaining in ipairs(order) do memberGroup[remaining] = newLeader end
    end
    return true
end

function units.joinGroup(v, targetCid)
    if not v or type(targetCid) ~= 'string' or targetCid == '' then return false, 'Invalid unit' end
    if targetCid == v.citizenid then return false, 'Cannot join yourself' end
    if v.service == 'dispatch' or v.service == 'hospital' then return false, 'Your service cannot form patrol groups' end
    local target = viewers.byCitizen(targetCid)
    if not target or target.service ~= v.service then return false, 'Unit is not available to join' end

    local existingGid = memberGroup[targetCid]
    if existingGid and existingGid == memberGroup[v.citizenid] then return true end

    local targetOrder = existingGid and groupOrder[existingGid]
    if targetOrder and #targetOrder >= MAX_GROUP then return false, 'That unit group is full' end

    units.leaveGroup(v.citizenid)

    local gid = memberGroup[targetCid]
    if not gid then
        gid = targetCid
        groupOrder[gid] = { targetCid, v.citizenid }
        memberGroup[targetCid] = gid
        memberGroup[v.citizenid] = gid
    else
        local order = groupOrder[gid]
        order[#order + 1] = v.citizenid
        memberGroup[v.citizenid] = gid
    end
    return true
end

local function channel(value)
    if type(value) == 'number' and value > 0 and value <= 10000 then return value end
    return 0
end

function units.radio(src)
    local state = Player(src).state
    return channel(state.radioChannel), channel(state.radioChannel2)
end

-- Only use ground-level, slow samples in the shared world. Aircraft and private
-- interiors need manual 10-97, since a dispatch pin has no matching instance ID.
local function canSampleArrival(v, ped, entity, kind)
    if kind == 'heli' or kind == 'plane' or v.inProperty then return false end
    if GetPlayerRoutingBucket and GetPlayerRoutingBucket(v.src) ~= 0 then return false end
    if GetInteriorFromEntity and GetInteriorFromEntity(ped) ~= 0 then return false end
    if GetEntitySpeed then
        local speed = GetEntitySpeed(entity)
        return type(speed) == 'number' and speed >= 0 and speed <= ARRIVAL_SPEED
    end
    return kind == 'foot'
end

function units.position(v, checkArrival)
    local ped = GetPlayerPed(v.src)
    if ped == 0 or not DoesEntityExist(ped) then return end
    local p = policy.coords(GetEntityCoords(ped))
    if not p then return end
    local vehicle = GetVehiclePedIsIn(ped, false)
    local driving = vehicle ~= 0 and DoesEntityExist(vehicle)
    local kind = driving and (types[GetVehicleType(vehicle)] or 'car') or 'foot'
    local siren = driving and IsVehicleSirenOn(vehicle) and 1 or 0
    local entity = driving and vehicle or ped
    local z = checkArrival and canSampleArrival(v, ped, entity, kind) and p.z
    return { p.x, p.y, math.ceil(GetEntityHeading(entity)), kind, siren },
        driving and NetworkGetNetworkIdFromEntity(vehicle) or 0, z
end

function units.mappable(v)
    return v.service ~= 'hospital' and viewers.displayStatus(v) ~= 'out'
end

function units.status(v, value)
    if not viewers.setStatus(v, value) then return false end
    -- A deliberate 10-7 while down supersedes the automatic one.
    if down[v.src] then down[v.src].restore = nil end
    if value == 'out' then calls.detachAll(v.citizenid, Player(v.src).state.isDead) end
    if value == 'onscene' then
        local c = calls.forUnit(v.citizenid)
        if c then calls.arrive(c, v) end
    end
    return true
end

function units.checkIncapacity(v)
    local cid = v.citizenid
    local prior = down[v.src]
    if Player(v.src).state.isDead then
        if prior and prior.cid == cid then return end
        local status = viewers.status(cid)
        -- Assignment states end with their assignments. Keep independent choices
        -- such as busy, at hospital and a deliberate out-of-service status.
        if (status == 'enroute' or status == 'onscene' or status == 'transporting') and calls.forUnit(cid) then
            status = 'available'
        end
        down[v.src] = { cid = cid, restore = status ~= 'out' and status or nil }
        if status ~= 'out' then viewers.setStatus(v, 'out') end
        calls.detachAll(cid, true)
    elseif prior then
        down[v.src] = nil
        if prior.cid == cid and prior.restore and viewers.status(cid) == 'out' then
            viewers.setStatus(v, prior.restore)
        end
    end
end

local function assignments(v, position, z)
    local cid = v.citizenid
    local attached = {}
    for id, call in pairs(calls.active) do
        local u = call.units[cid]
        if u then
            attached[#attached + 1] = id
            -- policy.place uses zero for map and waypoint pins without a ground height.
            if z and not u.arrived and call.z and call.z ~= 0 and math.abs(call.z - z) <= ARRIVAL_HEIGHT
                and (call.x - position[1]) ^ 2 + (call.y - position[2]) ^ 2 <= ARRIVAL_RADIUS ^ 2 then
                calls.arrive(call, v)
            end
        end
    end
    -- Match calls.forUnit, including simultaneous assignments.
    table.sort(attached, function(a, b)
        local first, second = calls.active[a].units[cid].attached, calls.active[b].units[cid].attached
        if first == second then return a > b end
        return first > second
    end)
    return attached
end

local function row(v, position, z)
    local cid = v.citizenid
    local attached = assignments(v, position, z)
    local primary, secondary = units.radio(v.src)
    local gid = memberGroup[cid]
    return {
        citizenid = cid, name = v.name, callsign = v.callsign, service = v.service,
        status = viewers.displayStatus(v), channel = primary, channel2 = secondary,
        job = v.job, dept = departments[v.job] or (v.job or v.service):upper(), calls = attached,
        group = gid, groupLeader = gid == cid or nil, vehicle = vehicles[v.src] or 0,
    }
end

function units.clear(src, cid)
    down[src], vehicles[src] = nil, nil
    if cid then units.leaveGroup(cid) end
end

function units.snapshot(rosterOnly)
    local list, positions, sources = {}, {}, {}
    local counts = { police = 0, ems = 0, hospital = 0, dispatch = 0 }
    local auto = not rosterOnly and settings.get().autoOnScene
    for _, v in pairs(viewers.current) do
        local position, z
        if not rosterOnly then
            units.checkIncapacity(v)
            local active = viewers.displayStatus(v) ~= 'out'
            local ok, pos, vehicle, height = pcall(units.position, v, auto and active)
            vehicles[v.src] = ok and vehicle or 0
            if ok and pos and active then
                position, z = pos, height
                if v.service ~= 'hospital' then
                    positions[v.citizenid], sources[v.citizenid] = pos, v.src
                end
            end
        end
        list[#list + 1] = row(v, position, z)
        counts[v.service] = counts[v.service] + 1
    end
    table.sort(list, function(a, b) return (a.callsign or a.name) < (b.callsign or b.name) end)
    return list, counts, positions, sources
end

exports('SetStatus', function(src, value)
    local v = tonumber(src) and viewers.resolve(tonumber(src))
    return v and units.status(v, value) or false
end)

exports('OnDuty', function()
    local out = {}
    for src, known in pairs(viewers.current) do
        local v = viewers.same(known)
        if v then
            v.status = viewers.displayStatus(v)
            v.inProperty = nil
            v.channel, v.channel2 = units.radio(src)
            out[#out + 1] = v
        end
    end
    return out
end)

return units

local viewers = require 'server.viewers'
local calls = require 'server.calls'
local settings = require 'server.settings'
local policy = require 'shared.policy'

local units = {}
local down = {}
local memberGroup = {} -- citizenid -> groupId (leader's citizenid)
local groupOrder = {} -- groupId -> array of citizenids in join order
local MAX_GROUP <const> = 4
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
    return out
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

function units.position(v)
    local ped = GetPlayerPed(v.src)
    if ped == 0 or not DoesEntityExist(ped) then return end
    local p = policy.coords(GetEntityCoords(ped))
    if not p then return end
    local vehicle = GetVehiclePedIsIn(ped, false)
    local driving = vehicle ~= 0 and DoesEntityExist(vehicle)
    local kind = driving and (types[GetVehicleType(vehicle)] or 'car') or 'foot'
    local siren = driving and IsVehicleSirenOn(vehicle) and 1 or 0
    return { p.x, p.y, math.ceil(GetEntityHeading(driving and vehicle or ped)), kind, siren },
        driving and NetworkGetNetworkIdFromEntity(vehicle) or 0
end

function units.mappable(v)
    return v.service ~= 'hospital' and viewers.status(v.citizenid) ~= 'out'
end

function units.status(v, value)
    if (value == 'enroute' or value == 'onscene') and Player(v.src).state.isDead then return false end
    if not viewers.setStatus(v, value) then return false end
    if value == 'out' then calls.detachAll(v.citizenid) end
    if value == 'onscene' then
        local c = calls.forUnit(v.citizenid)
        if c then calls.arrive(c, v) end
    end
    return true
end

local function sample(v, position, list, counts, positions, sources)
    local cid = v.citizenid
    local dead = Player(v.src).state.isDead == true
    if dead and not down[v.src] then
        down[v.src] = cid
        calls.detachAll(cid, true)
        if viewers.status(cid) ~= 'out' then viewers.setStatus(v, 'out') end
    elseif not dead and down[v.src] then
        if down[v.src] == cid and viewers.status(cid) == 'out' then viewers.setStatus(v, 'available') end
        down[v.src] = nil
    end
    local attached = {}
    for id, call in pairs(calls.active) do
        local u = call.units[cid]
        if u then
            attached[#attached + 1] = id
            if position and not u.arrived and settings.get().autoOnScene
                and (call.x - position[1]) ^ 2 + (call.y - position[2]) ^ 2 <= 3600 then
                calls.arrive(call, v)
            end
        end
    end
    table.sort(attached)
    if position and units.mappable(v) then positions[cid], sources[cid] = position, v.src end
    local primary, secondary = units.radio(v.src)
    local gid = memberGroup[cid]
    local u = {
        citizenid = cid, name = v.name, callsign = v.callsign, service = v.service,
        status = viewers.status(cid), channel = primary, channel2 = secondary,
        job = v.job, dept = departments[v.job] or v.job:upper(), calls = attached,
        group = gid, groupLeader = gid == cid or nil,
    }
    list[#list + 1] = u
    counts[v.service] = counts[v.service] + 1
    return u
end

function units.clear(src, cid)
    down[src] = nil
    if cid then units.leaveGroup(cid) end
end

function units.snapshot()
    local list, positions, sources = {}, {}, {}
    local counts = { police = 0, ems = 0, hospital = 0, dispatch = 0 }
    for _, v in pairs(viewers.current) do
        local ok, pos, vehicle = pcall(units.position, v)
        local u = sample(v, ok and pos, list, counts, positions, sources)
        u.vehicle = vehicle or 0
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
            v.status = viewers.status(v.citizenid)
            v.channel, v.channel2 = units.radio(src)
            out[#out + 1] = v
        end
    end
    return out
end)

return units

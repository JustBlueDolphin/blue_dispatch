-- Bed board: mirrors who lies in which qbx_ambulancejob bed. Notes live in memory and clear with the bed.
local config = require 'shared.config'
local policy = require 'shared.policy'
local calls = require 'server.calls'
local viewers = require 'server.viewers'

local beds = {}

---@type { id: string, label: string, beds: { coords: vector3, patient: table?, since: integer?, note: string? }[] }[]
local hospitals = {}
local byId = {}

---Reads the hospitals and bed positions from qbx_ambulancejob's own config file, so the two never disagree.
local function loadHospitals()
    local source = LoadResourceFile('qbx_ambulancejob', 'config/shared.lua')
    if not source then return end

    local chunk = load(source, '@qbx_ambulancejob/config/shared.lua', 't', setmetatable({}, { __index = _G }))
    local ok, data = pcall(chunk or error)
    local list = ok and type(data) == 'table' and data.locations and data.locations.hospitals
    if type(list) ~= 'table' then
        lib.print.warn('could not read qbx_ambulancejob hospitals, the bed board stays empty')
        return
    end

    for id, h in pairs(list) do
        if type(h.beds) == 'table' then
            local entry = { id = id, label = config.hospitals[id] or id, coords = h.coords, beds = {} }
            for i, bed in ipairs(h.beds) do
                entry.beds[i] = { hospital = id, index = i, coords = vector3(bed.coords.x, bed.coords.y, bed.coords.z) }
            end
            hospitals[#hospitals + 1] = entry
            byId[id] = entry
        end
    end
    table.sort(hospitals, function(a, b) return a.label < b.label end)
end

loadHospitals()

function beds.locations()
    local list = {}
    for _, h in ipairs(hospitals) do
        local p = h.coords or h.beds[1] and h.beds[1].coords
        if p then list[#list + 1] = { id = h.id, label = h.label, x = p.x, y = p.y } end
    end
    return list
end

function beds.hospital(id)
    return byId[id]
end

local buckets = {}

---Empties a bed, and takes it off the patient's call if the call still points at this bed.
local function clear(bed)
    local call = bed.callId and calls.get(bed.callId)
    if call and call.bed and call.bed.hospital == bed.hospital and call.bed.index == bed.index then calls.setBed(call, nil) end
    bed.patient, bed.since, bed.note, bed.callId = nil, nil, nil, nil
end

local confirmed = false
local function occupy(hospitalId, index, src, since)
    local h = byId[hospitalId]
    local bed = h and type(index) == 'number' and h.beds[index]
    local data = bed and viewers.player(src)
    if not data or not data.charinfo then return end
    if not bed.patient or bed.patient.src ~= src or bed.patient.citizenid ~= data.citizenid
        or since and bed.since ~= since then
        for _, other in ipairs(hospitals) do
            for _, b in ipairs(other.beds) do
                if b.patient and (b == bed or b.patient.src == src) then clear(b) end
            end
        end
        bed.patient = { src = src, citizenid = data.citizenid, name = ('%s %s'):format(data.charinfo.firstname, data.charinfo.lastname) }
        bed.since = since or os.time()
    end
    local call = calls.findByCaller(data.citizenid, 'ems')
    if call and call.id ~= bed.callId then
        local old = bed.callId and calls.get(bed.callId)
        if old and old.bed and old.bed.hospital == hospitalId and old.bed.index == index then calls.setBed(old, nil) end
        bed.callId = call.id
        calls.setBed(call, { hospital = h.id, label = h.label, index = index })
    end
end

-- Only confirmed stays belong on the board. A reservation may never reach the bed.
local function recover()
    if GetResourceState('qbx_ambulancejob') ~= 'started' then return end
    local ok, rows = pcall(function() return exports.qbx_ambulancejob:GetBedOccupants() end)
    if not ok or type(rows) ~= 'table' then return end
    confirmed = true
    local occupied = {}
    for _, row in ipairs(rows) do
        local h = byId[row.hospital]
        local bed = h and h.beds[row.index]
        if bed and tonumber(row.src) then
            occupied[bed] = tonumber(row.src)
            occupy(row.hospital, row.index, tonumber(row.src), row.since)
        end
    end
    for _, h in ipairs(hospitals) do
        for _, bed in ipairs(h.beds) do
            if bed.patient and occupied[bed] ~= bed.patient.src then clear(bed) end
        end
    end
end

AddEventHandler('qbx_ambulancejob:server:bedOccupancyChanged', function(hospitalId, index, src, occupied, since)
    if GetInvokingResource() ~= 'qbx_ambulancejob' then return end
    confirmed = true
    local h = byId[hospitalId]
    local bed = h and h.beds[index]
    if occupied then
        occupy(hospitalId, index, src, since)
    elseif bed and bed.patient and bed.patient.src == src and bed.since == since then
        clear(bed)
    end
end)

AddEventHandler('onResourceStart', function(name)
    if name ~= 'qbx_ambulancejob' then return end
    SetTimeout(0, function()
        if #hospitals == 0 then loadHospitals() end
        recover()
    end)
end)
AddEventHandler('onResourceStop', function(name)
    if name ~= 'qbx_ambulancejob' then return end
    confirmed = false
    for _, h in ipairs(hospitals) do
        for _, bed in ipairs(h.beds) do if bed.patient then clear(bed) end end
    end
end)
recover()

-- Compatibility for ambulance resources without the occupancy event and export.
RegisterNetEvent('qbx_ambulancejob:server:playerEnteredBed', function(hospitalId, index)
    local src = source
    if confirmed or GetResourceState('qbx_ambulancejob') ~= 'started' then return end
    if not policy.take(buckets, src, 2, 15, os.time()) then return end
    local h = byId[hospitalId]
    local bed = h and type(index) == 'number' and h.beds[index]
    if not bed or #(GetEntityCoords(GetPlayerPed(src)) - bed.coords) > 6.0 then return end
    if bed.patient and GetPlayerPing(bed.patient.src) > 0
        and #(GetEntityCoords(GetPlayerPed(bed.patient.src)) - bed.coords) <= 6.0 then return end
    occupy(hospitalId, index, src)
end)

RegisterNetEvent('qbx_ambulancejob:server:playerLeftBed', function(hospitalId, index)
    if confirmed then return end
    local h = byId[hospitalId]
    local bed = h and type(index) == 'number' and h.beds[index]
    if bed and bed.patient and bed.patient.src == source then clear(bed) end
end)

AddEventHandler('playerDropped', function()
    local src = source
    buckets[src] = nil
    for _, h in ipairs(hospitals) do
        for _, bed in ipairs(h.beds) do
            if bed.patient and bed.patient.src == src then clear(bed) end
        end
    end
end)

---@return boolean ok, string? err
function beds.note(hospitalId, index, text, patient, since)
    local h = byId[hospitalId]
    local bed = h and policy.int(index, 1, #h.beds) and h.beds[index]
    if not bed then return false, 'No such bed' end
    if not bed.patient then return false, 'That bed is empty' end
    if bed.patient.citizenid ~= patient then return false, 'Someone else is in that bed now' end
    if since ~= nil and since ~= bed.since then return false, 'This patient has been readmitted. Check the new stay' end
    if type(text) ~= 'string' or not utf8.len(text) or utf8.len(text) > 80 then return false, 'Up to 80 characters' end
    bed.note = policy.text(text, 80)
    return true, nil, bed.note or ''
end

local nextRecovery = 0
local function reconcile()
    if confirmed then
        if os.time() >= nextRecovery then
            nextRecovery = os.time() + 15
            recover()
        end
        return
    end
    for _, h in ipairs(hospitals) do
        for _, bed in ipairs(h.beds) do
            local p = bed.patient
            if p and (GetPlayerPing(p.src) == 0 or #(GetEntityCoords(GetPlayerPed(p.src)) - bed.coords) > 6.0) then clear(bed) end
        end
    end
end

---A status change alone neither starts nor ends a patient handover.
function beds.snapshot(units)
    reconcile()
    local out = {}
    for _, h in ipairs(hospitals) do
        local list = {}
        for i, bed in ipairs(h.beds) do
            list[i] = {
                index = i, since = bed.since, note = bed.note,
                patient = bed.patient and { citizenid = bed.patient.citizenid, name = bed.patient.name } or nil,
            }
        end
        out[#out + 1] = { id = h.id, label = h.label, beds = list }
    end

    local incoming, medics = {}, {}
    for _, u in ipairs(units) do
        if u.service == 'ems' then medics[u.citizenid] = u end
    end
    for _, call in pairs(calls.active) do
        local u = medics[call.transportUnit]
        if call.handover and u and call.units[u.citizenid] then
            incoming[#incoming + 1] = { citizenid = u.citizenid, callsign = u.callsign, name = u.name,
                handover = call.handover, callId = call.id, code = call.code, title = call.title }
        end
    end
    table.sort(incoming, function(a, b) return a.callId < b.callId end)

    return { hospitals = out, incoming = incoming, locations = beds.locations() }
end

---The beds for the medical page of the MDT, which checks who may see each row. No calls or units.
exports('GetBedBoard', function()
    return beds.snapshot({}, true).hospitals
end)

return beds

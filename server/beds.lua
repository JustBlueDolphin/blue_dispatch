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
        local p = h.coords or h.beds[1].coords
        list[#list + 1] = { id = h.id, label = h.label, x = p.x, y = p.y }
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

-- qbx_ambulancejob's own net events. Registered here too so this resource receives them; the source is the
-- patient. The board mirrors qbx_ambulancejob, which takes the same event as the truth (and bills the sender
-- for it), so a fake event can only put the faker in a bed next to them, never move a real patient.
RegisterNetEvent('qbx_ambulancejob:server:playerEnteredBed', function(hospitalId, index)
    local src = source
    if GetResourceState('qbx_ambulancejob') ~= 'started' then return end
    if not policy.take(buckets, src, 2, 15, os.time()) then return end
    local h = byId[hospitalId]
    local bed = h and type(index) == 'number' and h.beds[index]
    local data = bed and viewers.player(src)
    if not data then return end
    if #(GetEntityCoords(GetPlayerPed(src)) - bed.coords) > 6.0 then return end
    if bed.patient and bed.patient.src == src then return end
    -- Someone else still lies there: a second event can't push them out.
    if bed.patient and GetPlayerPing(bed.patient.src) > 0
        and #(GetEntityCoords(GetPlayerPed(bed.patient.src)) - bed.coords) <= 6.0 then return end

    for _, other in ipairs(hospitals) do
        for _, b in ipairs(other.beds) do
            if b.patient and b.patient.src == src then clear(b) end
        end
    end
    -- The last patient left without an event: their note and call link go with them.
    if bed.patient then clear(bed) end

    bed.patient = { src = src, citizenid = data.citizenid, name = ('%s %s'):format(data.charinfo.firstname, data.charinfo.lastname) }
    bed.since = os.time()

    local call = calls.findByCaller(data.citizenid, 'ems')
    if call then
        bed.callId = call.id
        calls.setBed(call, { hospital = h.id, label = h.label, index = index })
    end
end)

RegisterNetEvent('qbx_ambulancejob:server:playerLeftBed', function(hospitalId, index)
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
function beds.note(hospitalId, index, text, patient)
    local h = byId[hospitalId]
    local bed = h and policy.int(index, 1, #h.beds) and h.beds[index]
    if not bed then return false, 'No such bed' end
    if not bed.patient then return false, 'That bed is empty' end
    if bed.patient.citizenid ~= patient then return false, 'Someone else is in that bed now' end
    bed.note = policy.text(text, 80)
    return true
end

---Empties beds whose patient left without an event (dropped, teleported, qbx_ambulancejob restarted).
---shortcut: a dispatch restart starts with an empty board until patients get into beds again; upgrade if
---qbx_ambulancejob ever exports who lies in which bed.
local function reconcile()
    for _, h in ipairs(hospitals) do
        for _, bed in ipairs(h.beds) do
            local p = bed.patient
            if p and (GetPlayerPing(p.src) == 0 or #(GetEntityCoords(GetPlayerPed(p.src)) - bed.coords) > 6.0) then clear(bed) end
        end
    end
end

local EMS_VIEW <const> = { service = 'ems' }

---What the board shows. `units` is the full on-duty unit list; incoming is EMS set to Transporting.
function beds.snapshot(units, hospitalOnly)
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

    local incoming = {}
    for _, u in ipairs(units) do
        if u.service == 'ems' and u.status == 'transporting' then
            local entry = { citizenid = u.citizenid, callsign = u.callsign, name = u.name }
            for _, call in pairs(calls.active) do
                if call.units[u.citizenid] and policy.canSee(EMS_VIEW, call) and call.transportUnit == u.citizenid then
                    entry.handover = call.handover
                    entry.callId, entry.code, entry.title = call.id, call.code, call.title
                end
            end
            if entry.handover or not hospitalOnly then incoming[#incoming + 1] = entry end
        end
    end

    return { hospitals = out, incoming = incoming }
end

---The beds for the medical page of the MDT, which checks who may see each row. No calls or units.
exports('GetBedBoard', function()
    return beds.snapshot({}, true).hospitals
end)

return beds

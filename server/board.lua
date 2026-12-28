-- Every two seconds: who came on or went off duty, and the units, radio and bed panels for each viewer.
-- Panels are only sent when they changed for that viewer.
local config = require 'shared.config'
local policy = require 'shared.policy'
local settings = require 'server.settings'
local viewers = require 'server.viewers'
local calls = require 'server.calls'
local beds = require 'server.beds'

local unitsApi = require 'server.units'
local log = require 'server.log'
local board = {}
local wanted = {}
local nextWanted = 0

---@type table<integer, table<string, string>> src -> panel -> last JSON sent
local sent = {}

local function codes()
    local out = {}
    for code, c in pairs(config.codes) do out[code] = { label = c.label, service = c.service } end
    return out
end
local CODES <const> = codes()

---@param v Viewer
function board.me(v)
    local ch, ch2 = unitsApi.radio(v.src)
    return {
        citizenid = v.citizenid, name = v.name, callsign = v.callsign, service = v.service,
        status = viewers.status(v.citizenid), admin = viewers.isAdmin(v), plate = v.service == 'police' or v.service == 'dispatch',
        channel = ch, channel2 = ch2, grade = v.grade, canAssign = v.canAssign,
        group = unitsApi.groupOf(v.citizenid) or false,
    }
end

local function sendIfChanged(src, panel, data)
    local encoded = json.encode(data)
    local last = sent[src]
    if last[panel] == encoded then return end
    last[panel] = encoded
    TriggerClientEvent('blue_dispatch:client:panel', src, panel, data)
end

---Sends everything to a viewer who just came on duty (or asked again after a page reload).
---@param v Viewer
function board.welcome(v)
    sent[v.src] = {}
    log.clear(v.src)
    TriggerClientEvent('blue_dispatch:client:init', v.src, {
        me = board.me(v), statuses = config.statuses, codes = CODES, now = os.time(),
        popups = settings.get().popups, plateReader = settings.get().plateReader,
        unitsOnMap = settings.get().unitsOnMap, hospitals = beds.locations(),
        outcomes = config.outcomes, alertKinds = settings.kinds,
    }, calls.snapshot(v))
end

---@param src integer
---@param v Viewer the viewer they were
local function farewell(src, v)
    sent[src] = nil
    unitsApi.clear(src, v.citizenid)
    log.clear(src)
    calls.detachAll(v.citizenid)
    viewers.clearStatus(v)
    if GetPlayerName(src) then TriggerClientEvent('blue_dispatch:client:logout', src) end
end

local function leave(src)
    local v = viewers.current[src]
    if not v then return end
    viewers.current[src] = nil
    farewell(src, v)
end

function board.refresh(v, force)
    local before = viewers.current[v.src]
    if before and (v.citizenid ~= before.citizenid or v.service ~= before.service or v.job ~= before.job) then
        leave(v.src)
        before = nil
    end
    viewers.current[v.src] = v
    if not before or force then
        viewers.setStatus(v, viewers.status(v.citizenid))
        board.welcome(v)
    end
end

AddEventHandler('playerDropped', function() leave(source) end)
AddEventHandler('QBCore:Server:OnPlayerUnload', leave)
AddEventHandler('QBCore:Server:SetDuty', function(src, onDuty)
    if not onDuty then leave(src) end
end)
AddEventHandler('QBCore:Server:OnJobUpdate', function(src)
    local v = viewers.resolve(src)
    if v then board.refresh(v) else leave(src) end
end)
AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for _, v in pairs(viewers.current) do viewers.clearStatus(v) end
    GlobalState.blueDispatchAlerts = {}
end)

local function channelKey(channel)
    if type(channel) ~= 'number' or channel <= 0 then return nil end
    return channel % 1 == 0 and tostring(math.floor(channel)) or tostring(channel)
end

---On-duty sources that could be units: qbx_core counts them itself, so no Player objects are copied here.
---@return table<integer, true>
local function candidates()
    local out = {}
    local function add(list)
        for _, src in ipairs(list or {}) do out[src] = true end
    end
    add(select(2, viewers.core('GetDutyCountType', 'leo')))
    add(select(2, viewers.core('GetDutyCountType', 'ems')))
    add(select(2, viewers.core('GetDutyCountJob', 'hospital')))
    for job in pairs(settings.get().dispatcherJobSet) do
        add(select(2, viewers.core('GetDutyCountJob', job)))
    end
    return out
end

local function tick()
    local seen = {}

    for src in pairs(candidates()) do
        local v = viewers.resolve(src)
        seen[src] = true
        if v then board.refresh(v) else leave(src) end
    end
    for src in pairs(viewers.current) do
        if not seen[src] then leave(src) end
    end

    calls.tick(os.time())
    local units, counts, positions, sources = unitsApi.snapshot()
    if os.time() >= nextWanted and counts.police + counts.dispatch > 0 then
        nextWanted = os.time() + 60
        CreateThread(function()
            local ok, list = pcall(function() return require('server.reader').wanted() end)
            if ok and type(list) == 'table' then wanted = list end
        end)
    end

    -- Only announced ambulances appear on the ward's incoming-patient map.
    local incoming = {}
    for _, call in pairs(calls.active) do
        if call.handover and call.transportUnit then incoming[call.transportUnit] = positions[call.transportUnit] end
    end
    local names = settings.get().channels
    local bedBoard

    for src, v in pairs(viewers.current) do
        local list, channels = {}, {}
        for _, u in ipairs(units) do
            if policy.seesUnit(v, u) then
                local visible = {}
                for _, id in ipairs(u.calls) do
                    if policy.canSee(v, calls.get(id)) then visible[#visible + 1] = id end
                end
                list[#list + 1] = {
                    citizenid = u.citizenid, name = u.name, callsign = u.callsign, service = u.service, status = u.status,
                    channel = u.channel, channel2 = u.channel2, vehicle = u.vehicle, job = u.job, dept = u.dept, calls = visible,
                    group = u.group, groupLeader = u.groupLeader,
                }
                local key = channelKey(u.channel)
                if key then channels[key] = (channels[key] or 0) + 1 end
                local key2 = channelKey(u.channel2)
                if key2 and key2 ~= key then channels[key2] = (channels[key2] or 0) + 1 end
            end
        end

        local radio = {}
        for key, count in pairs(channels) do
            radio[#radio + 1] = { channel = tonumber(key), name = names[key], count = count }
        end
        table.sort(radio, function(a, b) return a.channel < b.channel end)

        sendIfChanged(src, 'me', board.me(v))
        sendIfChanged(src, 'units', { counts = counts, list = list })
        sendIfChanged(src, 'radio', radio)

        if v.service == 'police' or v.service == 'dispatch' then sendIfChanged(src, 'wanted', wanted) end
        if v.service ~= 'hospital' then
            TriggerClientEvent('blue_dispatch:client:positions', src, positions, sources)
        else
            TriggerClientEvent('blue_dispatch:client:positions', src, incoming, {})
        end
        if v.service ~= 'police' then
            bedBoard = bedBoard or {}
            local key = v.service == 'hospital' and 'ward' or 'all'
            bedBoard[key] = bedBoard[key] or beds.snapshot(units, key == 'ward')
            sendIfChanged(src, 'beds', bedBoard[key])
        end
    end
end

CreateThread(function()
    while true do
        local ok, err = pcall(tick)
        if not ok then lib.print.error(('board tick failed: %s'):format(err)) end
        Wait(2000)
    end
end)

board.tick = tick
return board

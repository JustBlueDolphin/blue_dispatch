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
board.mdt = require('server.mdtOptions').effective
local latestUnits, latestPositions, sampledAt

-- The normal tick handles arrivals and incapacity. Tablet reads must never trigger either.
function board.mdtSnapshot()
    if not sampledAt or os.time() - sampledAt > 6 then return end
    return latestUnits, latestPositions
end
local wanted = {}
local nextWanted = 0
local VERIFY_GRACE <const> = 30 -- seconds to recover the same unit after a Qbox failure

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
        status = viewers.displayStatus(v), admin = viewers.isAdmin(v), plate = v.service == 'police' or v.service == 'dispatch',
        channel = ch, channel2 = ch2, grade = v.grade, canAssign = v.canAssign,
        mdt = board.mdt(),
        group = unitsApi.groupOf(v.citizenid) or false,
    }
end

local function sendIfChanged(src, panel, data, encoded)
    local last = sent[src]
    if not last then return end
    encoded = encoded or json.encode(data)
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
    local v = viewers.last(src)
    if not v then return end
    viewers.current[src], viewers.paused[src] = nil, nil
    farewell(src, v)
end

function board.refresh(v, force)
    if viewers.unloading[v.src] then return end
    local pending = viewers.paused[v.src]
    local before = viewers.last(v.src)
    if before and not viewers.sameUnit(v, before) then
        leave(v.src)
        before = nil
    end
    viewers.current[v.src], viewers.paused[v.src] = v, nil
    if not before or force or pending then
        -- A colleague may have closed or reassigned the call while this unit
        -- was absent from the delivery list and calls.restoreStatus skipped it.
        if before and pending and pending.assignment and pending.assignment ~= calls.forUnit(v.citizenid) then
            calls.restoreStatus(v.citizenid)
        end
        unitsApi.checkIncapacity(v)
        viewers.setStatus(v, viewers.status(v.citizenid))
        board.welcome(v)
    end
end

local function unload(src)
    local v = viewers.last(src)
    viewers.unloading[src] = v and v.citizenid or viewers.unloading[src] or true
    leave(src)
end

AddEventHandler('playerDropped', function()
    local src = source
    leave(src)
    viewers.unloading[src] = nil
end)
AddEventHandler('QBCore:Server:OnPlayerUnload', unload)
AddEventHandler('qbx_core:server:playerLoggedOut', unload)
AddEventHandler('QBCore:Server:PlayerLoaded', function(player)
    local src = player and player.PlayerData and player.PlayerData.source
    if src then viewers.unloading[src] = nil end
end)
AddEventHandler('QBCore:Server:SetDuty', function(src, onDuty)
    if not onDuty then leave(src) end
end)
AddEventHandler('QBCore:Server:OnJobUpdate', function(src, job)
    if job and job.onduty == false then return leave(src) end
    local v, unavailable = viewers.lookup(src)
    if unavailable then viewers.suspend(src)
    elseif v then board.refresh(v)
    else leave(src) end
end)
AddEventHandler('onResourceStop', function(name)
    if name ~= GetCurrentResourceName() then return end
    for _, v in pairs(viewers.current) do viewers.clearStatus(v) end
    for _, pending in pairs(viewers.paused) do viewers.clearStatus(pending.viewer) end
    GlobalState.blueDispatchAlerts = {}
end)

local function channelKey(channel)
    if type(channel) ~= 'number' or channel <= 0 then return nil end
    return channel % 1 == 0 and tostring(math.floor(channel)) or tostring(channel)
end

---A successful empty list means nobody is on duty. Failed or partial lists cannot prove a departure.
local function candidates()
    local out, failed = {}, {}
    local function add(key, count, list)
        if type(list) ~= 'table' or count ~= #list then
            failed[key] = true
            return
        end
        for i = 1, count do
            local src = tonumber(list[i])
            if not src or src <= 0 or src % 1 ~= 0 then
                failed[key] = true
                return
            end
            out[src] = true
        end
    end
    add('police', viewers.core('GetDutyCountType', 'leo'))
    add('ems', viewers.core('GetDutyCountType', 'ems'))
    add('hospital', viewers.core('GetDutyCountJob', 'hospital'))
    for job in pairs(settings.get().dispatcherJobSet) do
        add('dispatch:' .. job, viewers.core('GetDutyCountJob', job))
    end
    return out, failed
end

local function reconcile()
    local listed, failed = candidates()
    local ready, unavailable = {}, {}
    for src in pairs(listed) do
        ready[src], unavailable[src] = viewers.lookup(src)
    end
    -- Detaching one unit publishes calls. Remove every unverified recipient before the first detach.
    for src, v in pairs(viewers.current) do
        if not ready[src] or not viewers.sameUnit(v, ready[src]) then viewers.suspend(src) end
    end
    local now = os.time()
    for src, pending in pairs(viewers.paused) do
        local v = pending.viewer
        local key = v.service == 'dispatch' and 'dispatch:' .. v.job or v.service
        local retry = unavailable[src] or (not listed[src] and failed[key])
        if now - pending.since >= VERIFY_GRACE or (not ready[src] and not retry) then
            leave(src)
        elseif retry and pending.assignment == nil then
            pending.assignment = calls.forUnit(v.citizenid) or false
        end
    end
    for _, v in pairs(ready) do board.refresh(v) end
end

-- Visibility depends only on service. Build one filtered roster per audience, even
-- when a large patrol is watching a group change.
local function roster(v, units, counts, includeRadio)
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
            if includeRadio then
                local key = channelKey(u.channel)
                if key then channels[key] = (channels[key] or 0) + 1 end
                local key2 = channelKey(u.channel2)
                if key2 and key2 ~= key then channels[key2] = (channels[key2] or 0) + 1 end
            end
        end
    end

    local panels = { units = { counts = counts, list = list } }
    panels.encoded = json.encode(panels.units)
    if includeRadio then
        local names, radio = settings.get().channels, {}
        for key, count in pairs(channels) do
            radio[#radio + 1] = { channel = tonumber(key), name = names[key], count = count }
        end
        table.sort(radio, function(a, b) return a.channel < b.channel end)
        panels.radio = radio
    end
    return panels
end

local function sendRoster(units, counts, includeRadio)
    local byService = {}
    for src, v in pairs(viewers.current) do
        local panels = byService[v.service] or roster(v, units, counts, includeRadio)
        byService[v.service] = panels
        sendIfChanged(src, 'me', board.me(v))
        sendIfChanged(src, 'units', panels.units, panels.encoded)
        if panels.radio then sendIfChanged(src, 'radio', panels.radio) end
    end
end

local groupRefreshQueued = false
function board.refreshGroups()
    if groupRefreshQueued then return end
    groupRefreshQueued = true
    SetTimeout(0, function()
        groupRefreshQueued = false
        local units, counts = unitsApi.snapshot(true)
        sendRoster(units, counts, false)
    end)
end

local function tick()
    reconcile()
    calls.tick(os.time())
    local units, counts, positions, sources = unitsApi.snapshot()
    latestUnits, latestPositions, sampledAt = units, positions, os.time()
    local reader = counts.police + counts.dispatch > 0 and require 'server.reader'
    if reader and os.time() >= nextWanted then
        nextWanted = os.time() + 60
        CreateThread(function()
            local ok, list = pcall(reader.wanted)
            if ok and type(list) == 'table' then wanted = list end
        end)
    end

    -- Only announced ambulances appear on the ward's incoming-patient map.
    local incoming = {}
    for _, call in pairs(calls.active) do
        if call.handover and call.transportUnit then incoming[call.transportUnit] = positions[call.transportUnit] end
    end
    local bedBoard
    local wantedStatus = reader and reader.wantedStatus and reader.wantedStatus()
    sendRoster(units, counts, true)
    for src, v in pairs(viewers.current) do
        if v.service == 'police' or v.service == 'dispatch' then
            sendIfChanged(src, 'wanted', wanted)
            if wantedStatus then sendIfChanged(src, 'wantedStatus', wantedStatus) end
        end
        if v.service ~= 'hospital' then
            TriggerClientEvent('blue_dispatch:client:positions', src, positions, sources)
        else
            TriggerClientEvent('blue_dispatch:client:positions', src, incoming, {})
        end
        if v.service ~= 'police' then
            bedBoard = bedBoard or beds.snapshot(units)
            sendIfChanged(src, 'beds', bedBoard)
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

-- Dispatch board, full-screen console, popup controls and the phone app.
local RESOURCE <const> = GetCurrentResourceName()
local state = require 'client.state'
local units = require 'client.units'
local blips = require 'client.blips'
local menu = require 'client.menu'
local policy = require 'shared.policy'

local shown, focused, console, adminOpen, readying = false, false, false, false, false
local popupsOn = true
local known, popups = {}, {}
local holdStart, held, heldGroup, lastHit, hitPopup
local hitId = 0

local function send(action, data)
    SendNUIMessage({ action = action, data = data })
end

local function tone(name)
    send('tone', { name = name })
end

local function clearHit(popup)
    if not popup or hitPopup ~= popup then return end
    hitPopup = nil
    if held == popup then held = nil end
    send('hitClear', { hitId = popup.hitId })
end

local function preferences(data, persist)
    for _, key in ipairs({ 'muted', 'reader', 'route' }) do
        if type(data[key]) == 'boolean' then state.prefs[key] = data[key] end
    end
    if not state.prefs.reader then clearHit(hitPopup) end
    state.prefs.volume = policy.int(data.volume, 0, 100) or state.prefs.volume
    state.prefs.readerLimit = policy.int(data.readerLimit, 0, 250) or state.prefs.readerLimit
    local pos = data.readerPos
    if type(pos) == 'table' and type(pos.x) == 'number' and type(pos.y) == 'number'
        and pos.x >= 0 and pos.x <= 1 and pos.y >= 0 and pos.y <= 1 then
        state.prefs.readerPos = { x = pos.x, y = pos.y }
    end
    if persist then
        SetResourceKvp('preferences', json.encode(state.prefs))
        SetResourceKvpInt('muted', state.prefs.muted and 1 or 0)
        send('prefs', state.prefs)
        blips.route(known)
    end
end

state.send = send
state.setPrefs = function(data) preferences(data, true) end

local stored = GetResourceKvpString('preferences')
if stored then
    local ok, data = pcall(json.decode, stored)
    if ok and type(data) == 'table' then preferences(data) end
end

local function updateFocus()
    state.boardOpen = shown or console
    state.shown, state.console = shown, console
    local mouse = focused or adminOpen or console
    SetNuiFocus(mouse, mouse)
    SetNuiFocusKeepInput(false)
    send('visible', { shown = shown, focus = focused })
    send('console', { shown = console })
    if shown or console then send('positions', units.positions or {}) end
end

local function setVisible(nextShown, nextFocus)
    shown, focused, console = nextShown, nextShown and nextFocus or false, false
    updateFocus()
end

local function setConsole(open)
    console = open and state.onDuty or false
    focused = false
    if console then shown = false end
    updateFocus()
end

local function street(call)
    local s1, s2 = GetStreetNameAtCoord(call.x, call.y, call.z or 0.0)
    local name = GetStreetNameFromHashKey(s1) or ''
    if s2 ~= 0 then name = name .. ' / ' .. (GetStreetNameFromHashKey(s2) or '') end
    call.street = name
    call.area = GetLabelText(GetNameOfZone(call.x, call.y, call.z or 0.0))
    return call
end

local function clearPopup(id, expected)
    for i, p in ipairs(popups) do
        if p.id == id and (not expected or expected == p) then
            table.remove(popups, i)
            if held == p then held = nil end
            send('popupClear', { id = id })
            return
        end
    end
end

local function relevant(call, reason)
    if reason == 'waiting' then return not call.cleared and call.priority == 1 and not next(call.units) end
    if reason == 'backup' then return call.backup end
    if reason == 'handover' then return call.handover end
    return true
end

local function refreshPopup(call, old)
    if old and old.mine ~= call.mine then return clearPopup(call.id) end
    for _, p in ipairs(popups) do
        if p.id == call.id and not relevant(call, p.reason) then return clearPopup(call.id) end
    end
end

local function clearAll()
    blips.clear()
    units.clear()
    known, popups, held, heldGroup, lastHit, hitPopup = {}, {}, nil, nil, nil, nil
    send('popupClear', {})
end

local function showPopup(call, reason)
    if not relevant(call, reason) then return end
    local urgent = call.priority == 1 or reason == 'panic' or reason == 'assigned'
        or reason == 'backup' and call.backup == 'code3'
    if not urgent and (state.prefs.muted or not popupsOn or shown or console) then return end
    clearPopup(call.id)
    held, hitPopup = nil, nil -- the new call replaces the hit hint in the same NUI message
    if #popups >= 3 then clearPopup(popups[#popups].id) end
    local seconds = urgent and 12 or 8
    local hold = reason == 'assigned' and 'decline' or not call.mine and 'attach' or nil
    local popup = { id = call.id, untilAt = GetGameTimer() + seconds * 1000, hold = hold, reason = reason }
    table.insert(popups, 1, popup)
    local payload = {}
    for k, value in pairs(call) do payload[k] = value end
    payload.reason, payload.hold, payload.seconds = reason, hold, seconds
    send('popup', payload)
    local named = { assigned = true, panic = true, backup = true, handover = true }
    tone(named[reason] and reason or 'p' .. call.priority)
    SetTimeout(seconds * 1000, function() clearPopup(call.id, popup) end)
end

local function configure(data)
    popupsOn = data.popups ~= false
    state.settings.plateReader = data.plateReader == true
    state.settings.unitsOnMap = data.unitsOnMap == true
    if not state.settings.unitsOnMap then units.draw(units.positions or {}, {}) end
end

RegisterNetEvent('blue_dispatch:client:init', function(data, calls)
    clearAll()
    state.onDuty, state.me = true, data.me
    configure(data)
    data.muted, data.prefs = state.prefs.muted, state.prefs
    send('init', data)
    for _, call in ipairs(calls) do
        known[call.id] = street(call)
        blips.draw(call)
    end
    blips.route(known)
    send('calls', calls)
    if shown or console then updateFocus() end
    menu.update()
end)

RegisterNetEvent('blue_dispatch:client:call', function(call, reason)
    if not state.onDuty then return end
    if call.status ~= 'open' then
        known[call.id] = nil
        blips.remove(call.id)
        blips.route(known)
        clearPopup(call.id)
        send('call', call)
        return
    end
    local old = known[call.id]
    known[call.id] = street(call)
    blips.draw(call)
    local attached = call.mine and (not old or not old.mine)
    blips.route(known, attached and call.id or nil)
    send('call', call)
    refreshPopup(call, old)
    if not reason and not old and not call.mine and call.origin ~= 'unit:' .. state.me.citizenid then
        reason = 'new'
    end
    if reason then showPopup(call, reason) end
end)

RegisterNetEvent('blue_dispatch:client:positions', function(positions, sources)
    if not state.onDuty then return end
    units.draw(positions, sources)
    if shown or console then send('positions', positions) end
end)

local function hitEnabled(kind)
    local mdt = state.me.mdt
    if kind == 'bolo' then return not mdt or mdt.bulletins ~= false end
    if kind == 'warrant' or kind == 'licence' then return not mdt or mdt.plateFlags ~= false end
    return true
end

RegisterNetEvent('blue_dispatch:client:panel', function(name, data)
    if not state.onDuty then return end
    if name == 'config' then return configure(data) end
    if name == 'me' then
        state.me = data
        if lastHit and not hitEnabled(lastHit.kind) then
            lastHit = nil
            clearHit(hitPopup)
        end
    end
    if name == 'units' then units.roster(data) end
    if name == 'hit' then
        if not state.prefs.reader or state.me.service ~= 'police' or not data.plate or not hitEnabled(data.kind) then return end
        lastHit = { plate = data.plate, kind = data.kind }
        hitId = hitId + 1
        data.hitId = hitId
        local popup = { hitId = hitId, plate = data.plate, untilAt = GetGameTimer() + 8000, hold = 'hitCall' }
        held, hitPopup = nil, popup
        SetTimeout(8000, function() clearHit(popup) end)
        if not data.street or data.street == '' then street(data) end
        tone('plate')
    end
    if name == 'broadcast' then tone('message') end
    send(name, data)
end)

local function logout()
    state.onDuty, state.me = false, nil
    state.settings.plateReader = false
    clearAll()
    adminOpen = false
    setVisible(false, false)
    menu.update()
    send('logout', {})
end
RegisterNetEvent('blue_dispatch:client:logout', logout)
RegisterNetEvent('QBCore:Client:OnPlayerUnload', logout)

RegisterNetEvent('blue_dispatch:client:admin', function(settings)
    adminOpen = true
    send('admin', settings)
    SetNuiFocus(true, true)
end)

local function gps(id)
    local call = known[id]
    if not call then return false end
    SetNewWaypoint(call.x, call.y)
    return true
end

local function act(name, data)
    local ok, result = pcall(lib.callback.await, 'blue_dispatch:' .. name, false, data or {})
    if ok and type(result) == 'table' then return result end
    return { ok = false, error = 'No answer from the server' }
end

local function field(name, data)
    if not state.onDuty then return false end
    local result = act(name, data)
    if not result.ok then
        lib.notify({ description = result.error or 'Dispatch unavailable', type = 'error' })
    elseif state.me and state.me.service == 'hospital' and (name == 'panic' or name == 'backup') then
        lib.notify({ description = 'Dispatch has your message', type = 'success' }) -- street calls stay off the ward's board
    end
    return result.ok, result.error
end
menu.bind(field, setConsole)

local function panic()
    local ok, err = field('panic', {})
    return ok or err == 'Slow down' -- a recent press is already on the board, no old alarm on top
end
exports('Panic', panic)

local function bind(name, description, key, press, release)
    lib.addKeybind({ name = 'blue_dispatch_' .. name, description = description, defaultKey = key,
        onPressed = function() if state.onDuty then press() end end, onReleased = release })
end

local function boardKey() setVisible(not shown, false) end
local function consoleKey() setConsole(not console) end
bind('toggle', 'Dispatch board', 'F9', boardKey)
bind('focus', 'Dispatch mouse', 'F10', function() setVisible(true, not focused) end)
bind('panic', 'Dispatch panic', '', panic)
bind('console', 'Dispatch console', '', consoleKey)
bind('backup', 'Dispatch Code 3', '', function() field('backup', { level = 'code3' }) end)

local function callInHit(p)
    if p.pending then return end
    p.pending = true
    if field('hitCall', { plate = p.plate }) then clearHit(p) end
    p.pending = false
end

bind('hit', 'Call in latest plate hit', '', function()
    if hitPopup then return callInHit(hitPopup) end
    if lastHit then field('hitCall', { plate = lastHit.plate }) end
end)

-- G always routes a call. Only J can be claimed by a newer plate alert.
local function latestCall()
    local now = GetGameTimer()
    for _, p in ipairs(popups) do
        if p.untilAt > now and known[p.id] then return p end
    end
end

local function holdTarget()
    if hitPopup and state.prefs.reader and hitPopup.untilAt > GetGameTimer() then return hitPopup end
    return latestCall()
end

bind('popup_gps', 'Route to latest call', 'G', function()
    local p = latestCall()
    if p and gps(p.id) then lib.notify({ description = 'GPS set to the call.', type = 'inform' }) end
end)

bind('popup_attach_j', 'Hold to attach, decline or call in a plate hit', 'J', function()
    held, heldGroup, holdStart = holdTarget(), state.me.group, GetGameTimer()
end, function()
    local p, group = held, heldGroup
    held, heldGroup = nil, nil
    if not p or p ~= holdTarget() or not p.hold or p.pending or GetGameTimer() - holdStart < 650 then return end
    if p.hold == 'hitCall' then return callInHit(p) end
    if p.hold == 'attach' and state.me.group ~= group then
        return lib.notify({ description = 'Patrol group changed. Hold again to attach.', type = 'inform' })
    end
    p.pending = true
    local session = known
    if field(p.hold, { id = p.id, detach = false }) and known == session then
        clearPopup(p.id, p)
        lib.notify({ description = (p.hold == 'decline' and 'Declined #' or 'Attached to #') .. p.id, type = 'success' })
    end
    p.pending = false
end)

RegisterCommand('dispatch', function() if state.onDuty then boardKey() end end, false)
RegisterCommand('cad', function() if state.onDuty then consoleKey() end end, false)
RegisterCommand('panic', panic, false)
RegisterCommand('backup', function(_, args)
    local levels = { ['2'] = 'code2', ['3'] = 'code3', ems = 'ems', police = 'police', clear = 'clear' }
    field('backup', { level = levels[args[1] or '3'], id = args[2] })
end, false)

local function on(name, handler)
    RegisterNUICallback(name, function(data, cb)
        local ok, result = pcall(handler, type(data) == 'table' and data or {})
        if not ok then return cb({ ok = false, error = 'Action unavailable' }) end
        cb(result or { ok = true })
    end)
end

-- Always asks: after a client-only restart `onDuty` is false although the server still counts this unit.
-- The server answers with init only for on-duty units.
on('ready', function()
    updateFocus()
    -- Retry while the server is still starting (no callback yet); off duty answers "Go on duty first" and stops.
    if readying then return end
    readying = true
    CreateThread(function()
        for _ = 1, 5 do
            local result = act('ready')
            if result.ok or result.error ~= 'No answer from the server' then break end
            Wait(5000)
        end
        readying = false
    end)
end)

on('getConfig', function()
    return { primaryColor = GetConvar('ox:primaryColor', 'blue'), primaryShade = GetConvarInt('ox:primaryShade', 8) }
end)

on('focus', function(data)
    if data.on ~= true then adminOpen, console = false, false end
    setVisible(shown, data.on == true and state.onDuty)
end)

on('gps', function(data)
    if not gps(tonumber(data.id)) then return { ok = false, error = 'No active call' } end
end)

on('locate', function(data)
    local result = act('locate', data)
    if result.ok then SetNewWaypoint(result.x, result.y) end
    return result
end)

on('openConsole', function()
    if not state.onDuty then return { ok = false, error = 'Go on duty first' } end
    setConsole(true)
end)
on('closeConsole', function() setConsole(false) end)
on('prefs', function(data) preferences(data, true) end)
on('mute', function(data) preferences({ muted = data.on == true }, true) end)
on('adminOpen', function() ExecuteCommand('dispatchadmin') end)
on('adminClose', function()
    adminOpen = false
    updateFocus()
end)

for _, name in ipairs({ 'attach', 'decline', 'share', 'closeCall', 'reply', 'status', 'bedNote', 'note',
    'reopen', 'merge', 'backup', 'panic', 'transport', 'hitCall', 'broadcast', 'adminSave', 'quietHere',
    'emergency', 'emergencyStatus', 'emergencyUpdate', 'emergencyCancel', 'stats', 'history', 'callInfo', 'callLog',
    'create', 'edit', 'joinGroup', 'leaveGroup' }) do
    on(name, function(data)
        if name == 'create' or name == 'edit' then
            if data.place == 'waypoint' then
                local pin = GetFirstBlipInfoId(8)
                if not IsWaypointActive() or not DoesBlipExist(pin) then
                    return { ok = false, error = 'Set a waypoint on your map first' }
                end
                local point = GetBlipInfoIdCoord(pin)
                data.x, data.y = point.x, point.y
            elseif name == 'edit' and data.place == nil and data.x ~= nil and data.y ~= nil then
                data.place = 'map'
            end
        end
        local result = act(name, data)
        if result.ok and name == 'history' then
            for _, call in ipairs(result.rows) do street(call) end
        elseif result.ok and name == 'callInfo' then
            street(result.call)
        end
        return result
    end)
end

on('joinRadio', function(data)
    local check = act('joinRadio', data)
    if not check.ok then return check end
    if GetResourceState('mm_radio') == 'started' then
        local ok, result = pcall(function() return exports.mm_radio:TuneRadio(data.channel, data.slot) end)
        if not ok then
            ok, result = pcall(function()
                if data.channel == 0 then return exports.mm_radio:LeaveRadio(data.slot) end
                return exports.mm_radio:JoinRadio(data.channel, data.slot)
            end)
        end
        if ok and type(result) == 'table' then
            if result.ok == true then return { ok = true } end
            return { ok = false, error = type(result.error) == 'string' and result.error or 'Radio could not change channels' }
        end
        if not ok or result ~= true then
            return { ok = false, error = 'Radio could not change channels' }
        end
        return { ok = true }
    end
    if GetResourceState('pma-voice') == 'started' then
        if data.slot and data.slot ~= 1 then
            return { ok = false, error = 'Dual radio slots require mm_radio' }
        end
        -- The export only queues a request. The voice server can reject it and keep the old channel.
        local ok, accepted = pcall(function() return exports['pma-voice']:setRadioChannel(data.channel) end)
        if not ok or accepted == false then return { ok = false, error = 'Radio could not change channels' } end
        for attempt = 0, 40 do
            if GetResourceState('pma-voice') ~= 'started' then break end
            if tonumber(LocalPlayer.state.radioChannel) == data.channel then return { ok = true } end
            if attempt == 40 then break end
            Wait(50)
        end
        return { ok = false, error = 'Radio change unconfirmed. Check your channel.' }
    end
    return { ok = false, error = 'Radio unavailable' }
end)

---The vehicle straight ahead (up to 25 m), for the plate check.
local function vehicleAhead()
    local ped = cache.ped
    local from = GetEntityCoords(ped)
    local to = GetOffsetFromEntityInWorldCoords(cache.vehicle or ped, 0.0, 25.0, 0.0)
    local ray = StartShapeTestCapsule(from.x, from.y, from.z, to.x, to.y, to.z, 2.0, 10, cache.vehicle or ped, 7)
    local status, hit, entity, _
    local deadline = GetGameTimer() + 500
    repeat
        Wait(0)
        status, hit, _, _, entity = GetShapeTestResult(ray)
    until status ~= 1 or GetGameTimer() >= deadline
    if status == 2 and (hit == 1 or hit == true) and entity ~= 0 and IsEntityAVehicle(entity) and NetworkGetEntityIsNetworked(entity) then
        return NetworkGetNetworkIdFromEntity(entity)
    end
end

on('plate', function(data)
    if type(data.plate) == 'string' and data.plate ~= '' then return act('plate', { plate = data.plate }) end
    local netId = vehicleAhead()
    if not netId then return { ok = false, error = 'No vehicle in front of you' } end
    return act('plate', { netId = netId })
end)

local mdtFeature = { plate = 'shortcuts', person = 'shortcuts', report = 'reports', medical = 'medical' }
local function canOpenMdt(kind)
    local mdt = state.me and state.me.mdt
    return state.onDuty and mdt and mdt[mdtFeature[kind]] == true
end

on('openMdt', function(data)
    if GetResourceState('blue_mdt') ~= 'started' then return { ok = false, error = 'The MDT is off' } end
    if not canOpenMdt(data.kind) then return { ok = false, error = 'This MDT shortcut is unavailable' } end
    local page
    if data.kind == 'plate' then
        local plate = policy.text(data.value, 9)
        if not plate then return { ok = false, error = 'Select a valid plate' } end
        if #plate > 8 then return { ok = false, error = 'The MDT accepts plates up to 8 characters' } end
        page = { page = 'vehicle', params = { plate = plate } }
    elseif data.kind == 'report' and data.callId then
        page = { page = 'report-new', params = { call = tonumber(data.callId) } }
    elseif data.kind == 'medical' then
        page = { page = 'medical', params = { call = tonumber(data.callId) } }
    else
        page = { page = data.kind, params = { id = data.value } }
    end
    local result = act('openMdt', data)
    if not result.ok then return result end
    if not canOpenMdt(data.kind) or GetResourceState('blue_mdt') ~= 'started' then
        return { ok = false, error = 'This MDT shortcut is unavailable' }
    end
    adminOpen = false
    setVisible(false, false)
    local ok, opened = pcall(function()
        exports.blue_mdt:Open(page)
        return exports.blue_mdt:IsOpen()
    end)
    if not ok or not opened then return { ok = false, error = 'Could not open the MDT' } end
end)

local function registerPhoneApp()
    if GetResourceState('qbx_phone') ~= 'started' then return end
    pcall(function()
        exports.qbx_phone:RegisterApp({
            id = 'emergency',
            label = 'Emergency',
            url = ('https://cfx-nui-%s/web/build/phone.html'):format(RESOURCE),
            background = 'linear-gradient(160deg, #e03131, #862e2e)',
        })
    end)
end

AddEventHandler('onClientResourceStart', function(name)
    if name == 'qbx_phone' then registerPhoneApp() end
end)

CreateThread(function()
    Wait(1000)
    registerPhoneApp()
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= RESOURCE then return end
    clearAll()
    lib.removeRadialItem('blue_dispatch')
    SetNuiFocus(false, false)
end)

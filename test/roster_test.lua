-- Made with AI. Offline regression checks. Run lua5.4 test/roster_test.lua from the resource root.
local root = ... or '.'
local now, events, handlers, timers = 1000, {}, {}, {}
local people, states, coords = {}, {}, {}
local failed, missing, speed, bucket, interior, kind = false, nil, 0, 0, 0, 'automobile'
local core = {}
for src = 1, 3 do
    local medic = src == 3
    people[src] = { PlayerData = {
        source = src, citizenid = 'U' .. src, metadata = {}, charinfo = { firstname = 'Test', lastname = 'Unit' .. src },
        job = { name = medic and 'ambulance' or 'police', type = medic and 'ems' or 'leo', onduty = true },
    } }
    states[src] = { set = function(self, key, value) self[key] = value end }
    coords[src] = { x = 500, y = 500, z = 30 }
end
function core:GetPlayer(src)
    if src == missing then error('temporary player lookup failure') end
    return people[src]
end
function core:GetDutyCountType(service)
    if failed and service == 'leo' then error('temporary roster failure') end
    local out = {}
    for i, p in pairs(people) do
        local job = p.PlayerData.job
        if job.type == service and job.onduty then out[#out + 1] = i end
    end
    return #out, out
end
function core:GetDutyCountJob() return 0, {} end

local settings = { dispatcherJobSet = {}, supervisorGrade = 3, channels = {}, autoOnScene = true,
    autoCloseMinutes = 30, remindSeconds = 0 }
local modules = {
    ['server.store'] = { add = function() end },
    ['server.settings'] = { get = function() return settings end },
    ['server.beds'] = { locations = function() return {} end, snapshot = function() return {} end },
    ['server.reader'] = { wantedStatus = function() return { stale = true } end },
}
local env = setmetatable({
    os = { time = function() return now end }, json = { encode = tostring },
    exports = setmetatable({ qbx_core = core }, { __call = function() end }),
    lib = { print = { warn = function() end } },
    GetResourceState = function() return 'started' end, GetPlayerName = function() return 'Test' end,
    AddEventHandler = function(name, fn) handlers[name] = fn end, CreateThread = function() end,
    SetTimeout = function(_, fn) timers[#timers + 1] = fn end,
    TriggerClientEvent = function(name, src, data, panel)
        events[#events + 1] = { name = name:match('[^:]+$'), src = src, data = data, panel = panel }
    end,
    Player = function(src) return { state = states[src] } end, IsPlayerAceAllowed = function() return false end,
    GetPlayerPed = function(src) return src end, DoesEntityExist = function() return true end,
    GetEntityCoords = function(ped) return coords[ped] end, GetEntityHeading = function() return 90 end,
    GetVehiclePedIsIn = function(ped) return ped == 2 and 102 or 0 end, GetVehicleType = function() return kind end,
    IsVehicleSirenOn = function() return false end, NetworkGetNetworkIdFromEntity = function(id) return id end,
    GetEntitySpeed = function() return speed end, GetPlayerRoutingBucket = function() return bucket end,
    GetInteriorFromEntity = function() return interior end,
}, { __index = _G })
function env.require(name)
    if not modules[name] then
        modules[name] = assert(loadfile(root .. '/' .. name:gsub('%.', '/') .. '.lua', 't', env))()
    end
    return modules[name]
end
local board, viewers = env.require('server.board'), env.require('server.viewers')
local units, calls = env.require('server.units'), env.require('server.calls')
local function incident(id, z)
    local c = { id = id, created = now, updated = now, service = 'police', status = 'open', units = {},
        x = 100, y = 100, z = z, priority = 2, logCount = 0, reminders = 0 }
    calls.active[id] = c
    return c
end
local function roster(src)
    for _, u in ipairs(units.snapshot(true)) do if u.citizenid == 'U' .. src then return u end end
end
local function received(src, name, panel)
    for _, e in ipairs(events) do
        if e.src == src and e.name == name and (not panel or e.data == panel) then return e end
    end
end

board.tick()
assert(received(1, 'panel', 'wantedStatus') and not received(3, 'panel', 'wantedStatus'))
local near, older, map = incident(20, 30), incident(10, 30), incident(30, 0)
assert(units.joinGroup(viewers.current[2], 'U1'))
assert(calls.attach(near, viewers.current[2]))
assert(calls.attach(map, viewers.current[2]))
assert(roster(2).calls[1] == 30)
now = now + 5
assert(calls.attach(older, viewers.current[2]))
assert(roster(2).calls[1] == calls.forUnit('U2').id and roster(2).calls[1] == 10)
local label
modules['client.state'] = { settings = { unitsOnMap = true }, me = { citizenid = 'U1' } }
for _, name in ipairs({ 'SetBlipCoords', 'SetBlipSprite', 'SetBlipColour', 'SetBlipScale', 'SetBlipFlashes',
    'ShowHeadingIndicatorOnBlip', 'SetBlipRotation', 'BeginTextCommandSetBlipName', 'EndTextCommandSetBlipName' }) do
    env[name] = function() end
end
env.AddBlipForCoord = function() return 1 end
env.AddTextComponentSubstringPlayerName = function(value) label = value end
local client = env.require('client.units')
client.roster({ list = { roster(2) } })
client.draw({ U2 = { 100, 100, 0, 'car', 0 } }, { U2 = 2 })
assert(label:match('#10$'))
coords[2] = { x = 100, y = 100, z = 30 }
events = {}
board.refreshGroups()
board.refreshGroups()
assert(#timers == 1)
timers[1]()
assert(received(1, 'panel', 'units') and received(2, 'panel', 'me') and roster(2).vehicle == 102)
for _, e in ipairs(events) do assert(e.name == 'panel' and (e.data == 'units' or e.data == 'me')) end
assert(not near.hadArrival)

local function passing()
    board.tick()
    assert(not near.hadArrival and not map.hadArrival and viewers.status('U2') == 'enroute')
end
coords[2].z = 230
passing()
coords[2].z, speed = 30, 22
passing()
speed, bucket = 0, 12
passing()
bucket, interior = 0, 5
passing()
interior, kind = 0, 'heli'
passing()
kind, people[2].PlayerData.metadata.currentPropertyId = 'automobile', 17
passing()
people[2].PlayerData.metadata.currentPropertyId = nil
board.tick()
assert(near.hadArrival and older.hadArrival and not map.hadArrival)
calls.detach(older, 'U2')
assert(units.status(viewers.current[2], 'onscene') and map.hadArrival)

assert(units.status(viewers.current[1], 'busy'))
failed, events = true, {}
board.tick()
calls.push(near)
assert(not viewers.current[1] and not viewers.resolve(2) and viewers.suspended('U2') and viewers.current[3])
assert(not received(2, 'call') and not received(1, 'positions') and received(3, 'positions'))
failed = false
board.tick()
assert(received(2, 'init') and near.units.U2 and units.groupOf('U2') == 'U1' and viewers.status('U1') == 'busy')
missing, events = 2, {}
board.tick()
calls.push(near)
assert(not received(2, 'call') and received(1, 'call') and near.units.U2)
missing = nil
board.tick()
assert(viewers.status('U2') == 'onscene' and units.groupOf('U2') == 'U1')

local reassigned = incident(40, 0)
now = now + 1
assert(calls.attach(reassigned, viewers.current[2]))
missing = 2
board.tick()
calls.close(reassigned)
missing = nil
board.tick()
assert(viewers.status('U2') == 'onscene' and near.units.U2)

for _, status in ipairs({ 'busy', 'out', 'available' }) do
    assert(units.status(viewers.current[1], status))
    states[1].isDead = true
    board.tick()
    assert(viewers.status('U1') == 'out' and not units.status(viewers.current[1], 'available'))
    states[1].isDead = false
    board.tick()
    assert(viewers.status('U1') == status)
end
handlers['QBCore:Server:OnPlayerUnload'](1)
events = {}
board.tick()
handlers['qbx_core:server:playerLoggedOut'](1)
board.tick()
assert(not viewers.resolve(1) and not received(1, 'init') and not units.groupOf('U2'))
handlers['QBCore:Server:PlayerLoaded'](people[1])
board.tick()
assert(viewers.current[1])
failed = true
board.tick()
handlers['QBCore:Server:SetDuty'](2, false)
assert(not near.units.U2 and not states[2].dispatchStatus and not viewers.suspended('U2'))
now = now + 31
board.tick()
assert(not viewers.suspended('U1') and not states[1].dispatchStatus)
failed = false
board.tick()
assert(calls.attach(near, viewers.current[1]))
people[1].PlayerData.job.onduty, people[2].PlayerData.job.onduty = false, false
board.tick()
assert(not near.units.U1 and not viewers.suspended('U1') and not viewers.current[1])
handlers['QBCore:Server:OnPlayerUnload'](3)
people[3].PlayerData.citizenid = 'NEXT'
board.tick()
assert(viewers.current[3].citizenid == 'NEXT')
env.source = 3
handlers.playerDropped()
assert(not viewers.last(3) and not states[3].dispatchStatus)
print('Roster, suspension, unload, group refresh, arrival and revival checks passed.')

-- Made with AI. From the resource root run lua5.4 test/beds_test.lua.
-- Only the FiveM boundary, player registry and persistence are simulated.
local root = ... or '.'
local ambulance = 'qbx_ambulancejob'
local prefix = ambulance .. ':server:'
local now, running, occupants = 1000, false, {}
local invoking = ambulance
local patient = { citizenid = 'P1', charinfo = { firstname = 'Alex', lastname = 'Lee' } }
local medic = { src = 2, citizenid = 'M2', service = 'ems', name = 'Sam Hall', callsign = 'M-2', status = 'busy' }
local function vector(x, y, z)
    return setmetatable({ x = x, y = y, z = z }, {
        __sub = function(a, b) return vector(a.x - b.x, a.y - b.y, a.z - b.z) end,
        __len = function(v) return math.sqrt(v.x^2 + v.y^2 + v.z^2) end,
    })
end
local function incidents()
    local function row(id, service, shared)
        return { id = id, service = service, shared = shared, status = 'open', caller = patient.citizenid,
            origin = 'test', title = 'Incident ' .. id, code = '911', priority = 1, reports = 1,
            created = 900 + id, updated = 900 + id, x = 10, y = 20, z = 30, logCount = 1 }
    end
    local panic = row(4, 'police', true)
    panic.origin = 'panic'
    return { row(1, 'police', true), row(2, 'ems', false), row(3, 'police', false), panic }
end

-- Each dispatch boot gets fresh handlers, calls, bed state and exports. The
-- ambulance resource can keep its patients through a dispatch restart.
local function boot(configOnStart)
    local handlers, api, modules = {}, {}, {
        ['server.settings'] = {}, ['server.store'] = { add = function() end },
        ['server.viewers'] = {
            current = {},
            player = function(src) if src == 1 then return patient end end,
            byCitizen = function(cid) if cid == medic.citizenid then return medic end end,
            name = function(v) return v.name end,
            status = function() return medic.status end,
            setStatus = function(v, status) v.status = status end,
        },
    }
    local function listen(name, fn) handlers[name] = fn end
    local env = setmetatable({
        os = { time = function() return now end }, json = { encode = tostring },
        MySQL = { query = { await = incidents }, update = { await = function() end } },
        exports = setmetatable({ qbx_ambulancejob = {
            GetBedOccupants = function() assert(running); return occupants end,
        } }, { __call = function(_, name, fn) api[name] = fn end }),
        LoadResourceFile = function(resource, path)
            assert(resource == ambulance and path == 'config/shared.lua')
            if not running then return nil end
            if configOnStart and not running then return nil end
            return [[return { locations = { hospitals = { pillbox = { coords = vector3(10, 20, 30),
                beds = { { coords = vector3(10, 20, 30) }, { coords = vector3(12, 20, 30) } } } } } }]]
        end,
        GetResourceState = function() return running and 'started' or 'stopped' end,
        GetInvokingResource = function() return invoking end,
        SetTimeout = function(delay, fn) assert(delay == 0); fn() end,
        AddEventHandler = listen, RegisterNetEvent = listen,
        vector3 = vector, source = 1, GetPlayerPing = function() return 20 end,
        GetPlayerPed = function(src) return src end, GetEntityCoords = function() return vector(10, 20, 30) end,
        Player = function() return { state = {} } end,
    }, { __index = _G })
    env._G = env -- The hospital config is loaded in a child environment inheriting the FiveM globals.
    function env.require(name)
        if not modules[name] then
            modules[name] = assert(loadfile(root .. '/' .. name:gsub('%.', '/') .. '.lua', 't', env))()
        end
        return modules[name]
    end
    local calls = env.require('server.calls')
    calls.load()
    local beds = env.require('server.beds')
    return {
        calls = calls, beds = beds, response = env.require('server.response'), events = handlers,
        bed = function(index) return api.GetBedBoard()[1].beds[index or 1] end,
        incoming = function() return beds.snapshot({ medic }).incoming end,
    }
end
local function stay(since)
    return { hospital = 'pillbox', index = 1, src = 1, since = since }
end

local app = boot()
assert(#app.beds.snapshot({}).locations == 0, 'the hospital config is not readable yet')
running, occupants = true, { stay(970) }
app.events.onResourceStart(ambulance)
local sites = app.beds.snapshot({}).locations
assert(#sites == 1 and sites[1].id == 'pillbox' and sites[1].x == 10 and sites[1].y == 20)
assert(app.bed().since == 970 and app.bed().patient.name == 'Alex Lee')
local shared, newer, private = app.calls.get(1), app.calls.get(2), app.calls.get(3)
assert(newer.bed.index == 1 and not shared.bed and not private.bed and not app.calls.get(4).bed)

local changed = app.events[prefix .. 'bedOccupancyChanged']
invoking = nil
changed('pillbox', 1, 1, false, 970)
assert(app.bed().since == 970, 'the hospital owns confirmed releases')
invoking = ambulance
changed('pillbox', 1, 1, false, 970)
occupants = {}
assert(not app.bed().patient and not newer.bed)
app.events[prefix .. 'playerEnteredBed']('pillbox', 1)
assert(not app.bed().patient, 'legacy entry must not bypass a confirmed empty snapshot')

assert(#app.incoming() == 0, 'busy medic is not incoming')
medic.status = 'transporting'
assert(#app.incoming() == 0, 'a status without a handover is not an announcement')
assert(app.calls.attach(shared, medic))
assert(app.response.transport(medic, { id = shared.id, hospital = 'pillbox', condition = 'stable' }).ok)
medic.status = 'busy'
local incoming = app.incoming()
assert(#incoming == 1 and incoming[1].callId == shared.id and incoming[1].handover.hospital == 'pillbox')
occupants = { stay(now) }
changed('pillbox', 1, 1, true, now)
assert(shared.bed and not newer.bed and not private.bed, 'prefer an older shared call with an active handover')
assert(app.calls.view(shared, medic).bed.index == 1 and not app.calls.view(shared, { service = 'police' }).bed)

local function note(text, since)
    return app.beds.note('pillbox', 1, text, patient.citizenid, since)
end
local limit = string.rep(utf8.char(233), 80)
local ok, err, saved = note(limit, now)
assert(ok and not err and saved == limit)
assert(not note(limit .. 'a', now) and app.bed().note == limit, 'reject oversize notes without truncating')
assert(not note(string.char(255), now) and not app.beds.note('pillbox', 1, 'Wrong patient', 'P2', now))
ok, err, saved = note('  Ready\tfor discharge  ', now)
assert(ok and not err and saved == 'Ready for discharge' and app.bed().note == saved)
local revision = shared.revision
changed('pillbox', 1, 1, true, now)
app.events[prefix .. 'playerLeftBed']('pillbox', 1)
app.events[prefix .. 'playerEnteredBed']('pillbox', 2)
assert(not app.bed(2).patient and app.bed().note == saved and shared.revision == revision)

-- Same person, same bed, another stay. A delayed exit or save belongs to the first stay.
local previous = now
now = now + 5
occupants = { stay(now) }
changed('pillbox', 1, 1, true, now)
changed('pillbox', 1, 1, false, previous)
assert(app.bed().since == now and not app.bed().note and not note('Outdated', previous))
assert(note('New stay', now))
ok, err, saved = note('  ', now)
assert(ok and not err and saved == '' and not app.bed().note)
assert(app.response.transport(medic, { id = shared.id, cancel = true }).ok)
assert(#app.incoming() == 0)
now = now + 16
assert(app.bed().patient and not shared.bed and newer.bed, 'recovery must transfer the call link')
assert(note('Temporary', occupants[1].since))
app = boot()
assert(app.bed().since == occupants[1].since and not app.bed().note and app.calls.get(2).bed)
occupants, now = {}, now + 16
assert(not app.bed().patient and not app.calls.get(2).bed, 'snapshot heals a missed exit')
occupants = { stay(now) }
app.events[prefix .. 'bedOccupancyChanged']('pillbox', 1, 1, true, now)
running = false
app.events.onResourceStop(ambulance)
assert(not app.bed().patient and not app.calls.get(2).bed)
app = boot(true)
assert(#app.beds.locations() == 0)
running = true
app.events.onResourceStart(ambulance)
assert(app.bed().since == now and app.beds.snapshot({}).locations[1].id == 'pillbox')
print('Bed board passed startup, recovery, readmission, notes, shared calls and announced transport checks')

-- Pure rules with no natives or DB, so test.lua can check them offline.
local policy = {}
local config = require 'shared.config'
local kinds = require 'shared.alerts'

local SERVICES <const> = { police = true, ems = true, hospital = true }
policy.SERVICES = SERVICES

---Who sees a call: its own service, the other service when shared, dispatchers always.
---@param viewer { service: string }
---@param call { service: string, shared: boolean? }
function policy.canSee(viewer, call)
    if not viewer or not call then return false end
    if viewer.service == 'dispatch' then return true end
    if viewer.service == 'hospital' then return call.service == 'hospital' or type(call.handover) == 'table' end
    return viewer.service == call.service or (call.shared == true and call.service ~= 'hospital' and SERVICES[viewer.service] == true)
end

---Who may close or share a call: its own service and dispatchers. The other service only attaches.
function policy.canEdit(viewer, call)
    if not viewer or not call then return false end
    return viewer.service == 'dispatch' or viewer.service == call.service
end

---Street units share the map and roster. Hospital staff only get their own roster and dispatchers.
function policy.seesUnit(viewer, unit)
    return viewer.service == 'dispatch' or unit.service == 'dispatch' or unit.service == viewer.service
        or (viewer.service == 'police' and unit.service == 'ems') or (viewer.service == 'ems' and unit.service == 'police')
end

---Trimmed text of 1..max characters, control characters removed. nil when empty or not a string.
---@return string?
function policy.text(value, max)
    if type(value) ~= 'string' then return nil end
    if #value > 8192 or not utf8.len(value) then return nil end
    value = value:gsub('%c', ' '):gsub('^%s+', ''):reverse():gsub('^%s+', ''):reverse()
    if value == '' then return nil end
    if utf8.len(value) > max then value = value:sub(1, utf8.offset(value, max + 1) - 1) end
    if value == '' then return nil end
    return value
end

---@return integer?
function policy.int(value, min, max)
    value = tonumber(value)
    if not value or value ~= value or value % 1 ~= 0 or value < min or value > max then return nil end
    return math.floor(value)
end

---Finite world coordinates. Accepts vector3 or {x,y,z}.
---@return { x: number, y: number, z: number }?
function policy.coords(value)
    local t = type(value)
    if t ~= 'table' and t ~= 'vector3' and t ~= 'vector4' then return nil end
    local out = {}
    for _, key in ipairs({ 'x', 'y', 'z' }) do
        local n = value[key]
        if type(n) ~= 'number' or n ~= n or math.abs(n) > 16000 then return nil end
        out[key] = n + 0.0
    end
    return out
end

function policy.place(x, y)
    if type(x) == 'number' and x >= -6000 and x <= 8000 and type(y) == 'number' and y >= -6000 and y <= 9000 then
        return { x = x + 0.0, y = y + 0.0, z = 0.0 }
    end
end

---Token bucket: `burst` tokens, one back every `refill` seconds. Returns true and spends one when allowed.
---@param buckets table
function policy.take(buckets, key, burst, refill, now)
    local b = buckets[key]
    if not b then
        b = { tokens = burst, at = now }
        buckets[key] = b
    end
    b.tokens = math.min(burst, b.tokens + (now - b.at) / refill)
    b.at = now
    if b.tokens < 1 then return false end
    b.tokens = b.tokens - 1
    return true
end

---Validates a settings payload from the page. Returns the clean copy or nil, reason.
function policy.settings(data)
    if type(data) ~= 'table' then return nil, 'bad_request' end
    local out = { dispatcherJobs = {}, producers = {}, channels = {} }

    if type(data.dispatcherJobs) ~= 'table' or #data.dispatcherJobs > 16 then return nil, 'Too many dispatcher jobs' end
    for _, job in ipairs(data.dispatcherJobs) do
        if type(job) ~= 'string' or #job > 50 or not job:match('^[%w_-]+$') then return nil, 'Bad job name' end
        out.dispatcherJobs[#out.dispatcherJobs + 1] = job
    end

    if type(data.producers) ~= 'table' then return nil, 'bad_request' end
    local n = 0
    for resource, services in pairs(data.producers) do
        n = n + 1
        if n > 32 then return nil, 'Too many resources' end
        if type(resource) ~= 'string' or #resource > 64 or not resource:match('^[%w_-]+$') then return nil, 'Bad resource name' end
        if type(services) ~= 'table' then return nil, 'bad_request' end
        if #services > 3 then return nil, 'Too many services' end
        local clean = {}
        for _, s in ipairs(services) do
            if not SERVICES[s] then return nil, 'Bad service' end
            clean[#clean + 1] = s
        end
        if #clean > 0 then out.producers[resource] = clean end
    end

    out.autoCloseMinutes = policy.int(data.autoCloseMinutes, 5, 1440)
    if not out.autoCloseMinutes then return nil, 'Auto-close must be 5 to 1440 minutes' end
    out.cooldown = policy.int(data.cooldown, 10, 3600)
    if not out.cooldown then return nil, '911 cooldown must be 10 to 3600 seconds' end

    if type(data.channels) ~= 'table' then return nil, 'bad_request' end
    n = 0
    for channel, label in pairs(data.channels) do
        n = n + 1
        local number = tonumber(channel)
        if n > 64 or not number or number <= 0 or number > 10000 then return nil, 'Bad channel number' end
        label = policy.text(label, 32)
        if label then out.channels[tostring(number)] = label end
    end

    if type(data.popups) ~= 'boolean' then return nil, 'bad_request' end
    out.popups = data.popups
    local function value(k)
        if data[k] == nil then return config.defaults[k] end
        return data[k]
    end
    out.smogLimit = policy.int(value('smogLimit'), 0, 1500)
    if not out.smogLimit then return nil, 'Smog limit must be a whole number from 0 to 1500' end
    out.supervisorGrade = policy.int(value('supervisorGrade'), 0, 10)
    out.remindSeconds = policy.int(value('remindSeconds'), 0, 600)
    if not out.supervisorGrade or not out.remindSeconds then return nil, 'Check grade and reminder seconds' end
    for _, k in ipairs({ 'autoOnScene', 'unitsOnMap', 'plateReader' }) do
        out[k] = value(k)
        if type(out[k]) ~= 'boolean' then return nil, 'Bad switch' end
    end
    out.alerts, out.quietZones = {}, {}
    if data.alerts ~= nil and type(data.alerts) ~= 'table' then return nil, 'Bad alerts' end
    for _, kind in ipairs(kinds) do
        local alert = (data.alerts or {})[kind.kind]
        if alert == nil then alert = kind end
        if type(alert) ~= 'table' or type(alert.on) ~= 'boolean' then return nil, 'Bad alert switch' end
        local cooldown = policy.int(alert.cooldown, 10, 3600)
        if not cooldown then return nil, 'Alert cooldown must be 10 to 3600 seconds' end
        out.alerts[kind.kind] = { on = alert.on, cooldown = cooldown }
    end
    local zones = value('quietZones')
    if type(zones) ~= 'table' or #zones > 64 then return nil, 'Too many quiet zones' end
    for _, zone in ipairs(zones) do
        if type(zone) ~= 'table' or not policy.place(zone.x, zone.y) then return nil, 'Bad quiet zone location' end
        local label, radius = policy.text(zone.label, 60), policy.int(zone.radius, 10, 1000)
        if not label or not radius then return nil, 'Give each zone a name and radius (10 to 1000 m)' end
        out.quietZones[#out.quietZones + 1] = { label = label, radius = radius, x = zone.x, y = zone.y }
    end
    return out
end

return policy

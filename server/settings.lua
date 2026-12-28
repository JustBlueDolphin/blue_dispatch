-- The settings page's data: one JSON row. Loaded once at start, replaced on save.
local config = require 'shared.config'
local policy = require 'shared.policy'

local settings = { kinds = require 'shared.alerts' }
local current, saving

local function index(s)
    s.dispatcherJobSet = {}
    for _, job in ipairs(s.dispatcherJobs) do s.dispatcherJobSet[job] = true end
    local enabled = {}
    for kind, alert in pairs(s.alerts) do
        if alert.on then enabled[kind] = true end
    end
    GlobalState.blueDispatchAlerts = enabled
    return s
end

function settings.load()
    local row = MySQL.scalar.await('SELECT payload FROM blue_dispatch_settings WHERE id = 1')
    local saved
    if row then
        local valid, decoded = pcall(json.decode, row)
        if valid then saved = decoded end
    end
    local clean = row and saved and policy.settings(saved)

    if not clean then
        if saved then lib.print.warn('saved settings were invalid, using the defaults') end
        clean = assert(policy.settings(config.defaults))
        MySQL.insert.await('INSERT IGNORE INTO blue_dispatch_settings (id, payload) VALUES (1, ?)', { json.encode(clean) })
    end

    current = index(clean)
end

---@return table
function settings.get()
    return current
end

---The copy the settings page edits (no derived fields).
function settings.public()
    return {
        dispatcherJobs = current.dispatcherJobs, producers = current.producers,
        autoCloseMinutes = current.autoCloseMinutes, cooldown = current.cooldown,
        channels = current.channels, popups = current.popups, supervisorGrade = current.supervisorGrade,
        autoOnScene = current.autoOnScene, remindSeconds = current.remindSeconds,
        unitsOnMap = current.unitsOnMap, plateReader = current.plateReader,
        alerts = current.alerts, quietZones = current.quietZones, smogLimit = current.smogLimit,
    }
end

---@return boolean ok, string? err
function settings.save(data)
    if saving then return false, 'Settings are still saving' end
    local clean, err = policy.settings(data)
    if not clean then return false, err end
    saving = true
    local ok, changed = pcall(MySQL.update.await, 'INSERT INTO blue_dispatch_settings (id, payload) VALUES (1, ?) ON DUPLICATE KEY UPDATE payload = VALUES(payload)', { json.encode(clean) })
    saving = false
    if not ok or changed == nil then return false, 'Settings could not be saved' end
    current = index(clean)
    return true
end

---May `resource` raise alerts for `service`?
function settings.trusts(resource, service)
    local services = resource and current.producers[resource]
    if not services then return false end
    for _, s in ipairs(services) do
        if s == service then return true end
    end
    return false
end

return settings

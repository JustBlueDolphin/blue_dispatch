-- The settings page's data: one JSON row. Loaded once at start, replaced on save.
local config = require 'shared.config'
local policy = require 'shared.policy'

local settings = { kinds = require 'shared.alerts' }
local current, saving, payload, needsRepair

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
    local clean
    needsRepair = false
    if row == nil then
        clean = assert(policy.settings(config.defaults))
        clean.revision = 0
        row = assert(json.encode(clean))
        MySQL.insert.await('INSERT INTO blue_dispatch_settings (id, payload) VALUES (1, ?)', { row })
    else
        local valid, saved = pcall(json.decode, row)
        clean = valid and type(saved) == 'table' and policy.settings(saved)
        if clean then
            clean.revision = policy.int(saved.revision, 0, 9007199254740991) or 0
        else
            -- Preserve the original row for recovery. Never grant producers access by
            -- silently replacing a damaged configuration with all default integrations.
            lib.print.error('Invalid dispatch settings preserved. Review and repair them in /dispatchadmin.')
            clean = assert(policy.settings(config.defaults))
            clean.revision, clean.producers, clean.dispatcherJobs = 0, {}, {}
            needsRepair = true
        end
    end
    payload = row
    current = index(clean)
end

---@return table
function settings.get()
    return current
end

local function copy(data)
    if type(data) ~= 'table' then return data end
    local out = {}
    for k, v in pairs(data) do out[k] = copy(v) end
    return out
end

---An isolated editing snapshot without the derived job index.
function settings.public()
    return copy({
        revision = current.revision, needsRepair = needsRepair,
        dispatcherJobs = current.dispatcherJobs, producers = current.producers,
        autoCloseMinutes = current.autoCloseMinutes, cooldown = current.cooldown,
        channels = current.channels, popups = current.popups, supervisorGrade = current.supervisorGrade,
        autoOnScene = current.autoOnScene, remindSeconds = current.remindSeconds,
        unitsOnMap = current.unitsOnMap, plateReader = current.plateReader,
        alerts = current.alerts, quietZones = current.quietZones, smogLimit = current.smogLimit,
    })
end

local function conflict()
    return false, 'Dispatch settings changed. Review the latest version before saving.', current.revision
end

---@return boolean ok, string? err, number? revision
function settings.save(data)
    if saving then return false, 'Settings are still saving' end
    if type(data) ~= 'table' or data.revision ~= current.revision then return conflict() end
    if needsRepair and data.repair ~= true then return false, 'Confirm replacement of the unreadable settings first.' end
    local clean, err = policy.settings(data)
    if not clean then return false, err end
    clean.revision = current.revision + 1
    local encoded = assert(json.encode(clean))
    saving = true
    -- Also catch changes made outside this Lua instance between loading and saving.
    local ok, changed = pcall(MySQL.update.await,
        'UPDATE blue_dispatch_settings SET payload = ? WHERE id = 1 AND BINARY payload = BINARY ?',
        { encoded, payload })
    if ok and changed == 0 then
        local reloaded = pcall(settings.load)
        saving = false
        if reloaded then return conflict() end
        return false, 'Could not refresh the latest dispatch settings.'
    end
    saving = false
    if not ok or changed ~= 1 then return false, 'Settings could not be saved' end
    payload, needsRepair = encoded, false
    current = index(clean)
    return true, nil, clean.revision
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

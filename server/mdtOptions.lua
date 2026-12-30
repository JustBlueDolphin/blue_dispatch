-- Only publish local configuration. The other resource applies its own switches independently.
local config = require('shared.config').mdt or {}
local options = {}
local readers = require 'server.integrations'

-- Read-only projections can be consumed independently of the Blue-Box MDT.
function options.allows(caller, key)
    if caller == 'blue_mdt' then return options.effective()[key] == true end
    local rights = readers[caller]
    return type(rights) == 'table' and rights[key] == true
        and (key ~= 'syncUpdates' or rights.reports == true)
end
local names = { 'shortcuts', 'reports', 'medical', 'bulletins', 'plateFlags',
    'liveBoard', 'syncUpdates', 'beds', 'status', 'callsigns' }

function options.localFeatures()
    local flags = { enabled = config.enabled ~= false, scopedCalls = true }
    for _, key in ipairs(names) do flags[key] = flags.enabled and config[key] ~= false end
    flags.syncUpdates = flags.reports and flags.syncUpdates
    return flags
end

-- Cache only configuration during the roster tick. Player grants are always resolved separately.
local cached, second
function options.effective()
    local running = config.enabled ~= false and GetResourceState('blue_mdt') == 'started'
    local now = os.time()
    if running and cached and second == now then return cached end
    local flags = options.localFeatures()
    local other = { enabled = false }
    if running then
        local ok, result = pcall(function() return exports.blue_mdt:DispatchFeatures() end)
        if ok and type(result) == 'table' then
            other = result
        else
            -- Existing installations support shortcuts and the two reader feeds.
            other = { enabled = true, liveBoard = false, syncUpdates = false }
        end
    end
    for key, enabled in pairs(flags) do flags[key] = enabled and other.enabled ~= false and other[key] ~= false end
    flags.syncUpdates = flags.reports and flags.syncUpdates
    cached, second = flags, running and now or nil
    return flags
end

return options

-- Made with AI. Dispatch owns service eligibility. Only the MDT resolves department roles.
local config = require 'shared.config'
local access = {}

function access.required()
    local mode = config.mdt and config.mdt.permissions
    -- An omitted section keeps older configurations local. A misspelt mode must not grant access.
    return mode ~= nil and mode ~= 'local'
end

local function read(src)
    if exports.blue_mdt:IsReady() ~= true then return nil end
    return exports.blue_mdt:DispatchAccess(src)
end

---One live snapshot per lookup. A false assignment grant still allows viewing.
---@return boolean? canAssign nil denies board access
---@return boolean? retry a policy change is in progress
function access.check(src, citizenid)
    local mdt = config.mdt
    if mdt.permissions ~= 'required' or mdt.enabled == false or GetResourceState('blue_mdt') ~= 'started' then
        return nil
    end

    -- Roster reconciliation and crew actions must stay synchronous. resume guards both
    -- export lookups and lets us reject a yielding export before it can return stale grants.
    local thread = coroutine.create(read)
    local ok, grant, reason = coroutine.resume(thread, src)
    if not ok or coroutine.status(thread) ~= 'dead' or GetResourceState('blue_mdt') ~= 'started' then return nil end
    if grant == nil and reason == 'policy_unavailable' then return nil, true end
    if type(grant) ~= 'table' or grant.citizenid ~= citizenid or grant.view ~= true
        or type(grant.assign) ~= 'boolean' then return nil end
    return grant.assign
end

return access

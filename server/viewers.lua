-- Made with AI. On-duty Qbox services may also require a current MDT department grant.
local config = require 'shared.config'
local settings = require 'server.settings'
local policy = require 'shared.policy'
local mdtAccess = require 'server.mdtAccess'

local viewers = {}

---Only verified recipients belong here. Calls, log entries and positions all use this table.
---@type table<integer, Viewer>
viewers.current = {}

---@type table<integer, {viewer: Viewer, since: integer, assignment: table|false|nil}>
viewers.paused = {}
---@type table<integer, string|true> old character, or true if unknown, until the next login
viewers.unloading = {}

function viewers.suspend(src)
    local v = viewers.current[src]
    if not v then return end
    viewers.current[src] = nil
    viewers.paused[src] = { viewer = v, since = os.time() }
    -- An MDT change can pause delivery between ticks, before the board records the
    -- assignment it uses to recover a unit whose call ended during the pause.
    if mdtAccess.required() then
        local status = viewers.status(v.citizenid)
        if status == 'enroute' or status == 'onscene' or status == 'transporting' then
            viewers.paused[src].assignment = require('server.calls').forUnit(v.citizenid) or false
        end
    end
end

-- Calls and log entries go straight to current recipients between board ticks.
-- Stop delivery immediately and let the next reconciliation restore or remove the unit.
local function accessChanged(src)
    if not mdtAccess.required() then return end
    if src then return viewers.suspend(tonumber(src)) end
    for id in pairs(viewers.current) do viewers.suspend(id) end
end

if AddEventHandler then
    AddEventHandler('blue_mdt:dispatchAccessChanged', accessChanged)
    AddEventHandler('onResourceStop', function(name)
        if name == 'blue_mdt' then accessChanged() end
    end)
end

function viewers.suspended(citizenid)
    for _, pending in pairs(viewers.paused) do
        if pending.viewer.citizenid == citizenid then return true end
    end
    return false
end

function viewers.last(src)
    local pending = viewers.paused[src]
    return viewers.current[src] or pending and pending.viewer
end

function viewers.sameUnit(a, b)
    return a.citizenid == b.citizenid and a.service == b.service and a.job == b.job
end

---@type table<string, string> citizenid -> status value
local statuses = {}

local VALID = {}
for service, list in pairs(config.statuses) do
    VALID[service] = {}
    for _, s in ipairs(list) do VALID[service][s.value] = true end
end
VALID.dispatch = VALID.police

---@class Viewer
---@field src integer
---@field citizenid string
---@field name string
---@field callsign string?
---@field service 'police'|'ems'|'dispatch'|'hospital'
---@field grade integer
---@field canAssign boolean
---@field job string
---@field inProperty boolean?

---Calls a qbx_core export, guarded like every other resource (owner rule). nil when qbx_core is down or errors.
function viewers.core(name, ...)
    if GetResourceState('qbx_core') ~= 'started' then return nil end
    local args = table.pack(...)
    -- The export lookup itself can throw ("No such export"), so it happens inside the pcall too.
    local res = table.pack(pcall(function() return exports.qbx_core[name](exports.qbx_core, table.unpack(args, 1, args.n)) end))
    if not res[1] then
        lib.print.warn(('qbx_core:%s failed: %s'):format(name, res[2]))
        return nil
    end
    return table.unpack(res, 2, res.n)
end

---@param src integer
---@return table? PlayerData
function viewers.player(src)
    local player = viewers.core('GetPlayer', src)
    local data = type(player) == 'table' and player.PlayerData
    if type(data) ~= 'table' or type(data.citizenid) ~= 'string' or data.citizenid == ''
        or (data.source and tonumber(data.source) ~= src) then
        viewers.suspend(src)
        return nil
    end
    -- Qbox still returns the outgoing character between unload and unregister.
    local old = viewers.unloading[src]
    if old == true or old == data.citizenid then return nil end
    if old then viewers.unloading[src] = nil end -- a different character has taken this source
    return data
end

---The MDT owns callsigns and publishes them in a state bag. qbx's own metadata is the fallback: /callsign saves a number.
---@param src integer
---@param data table PlayerData
---@return string?
function viewers.callsign(src, data)
    local mdt = config.mdt
    local value
    if (not mdt or (mdt.enabled ~= false and mdt.callsigns ~= false))
        and require('server.mdtOptions').effective().callsigns then
        value = Player(src).state.mdtCallsign
    end
    if type(value) ~= 'string' and type(value) ~= 'number' then value = data.metadata and data.metadata.callsign end
    local callsign = policy.text(tostring(value or ''), 16)
    if callsign ~= 'NO CALLSIGN' then return callsign end
end

---Board reconciliation can retry a paused source. An incomplete lookup is not proof of duty-off.
---@param src integer
---@return Viewer?
---@return boolean? unavailable
function viewers.lookup(src)
    local data = viewers.player(src)
    if not data then return nil, true end

    local job = data.job
    if type(job) ~= 'table' or type(job.onduty) ~= 'boolean' then return nil, true end
    if not job.onduty then return nil end
    if type(data.charinfo) ~= 'table' or (data.metadata and type(data.metadata) ~= 'table')
        or (job.name ~= nil and type(job.name) ~= 'string')
        or (job.name == nil and type(job.type) ~= 'string') then return nil, true end
    local previous = viewers.last(src)
    if previous and previous.job and not job.name then return nil, true end

    local service
    if job.name == 'hospital' then
        service = 'hospital'
    elseif settings.get().dispatcherJobSet[job.name] then
        service = 'dispatch'
    elseif job.type == 'leo' then
        service = 'police'
    elseif job.type == 'ems' then
        service = 'ems'
    end
    if not service then return nil end

    local grade = tonumber(type(job.grade) == 'table' and job.grade.level) or 0
    local canAssign, retry
    if mdtAccess.required() then
        if not job.name or job.name == '' then return nil, true end
        canAssign, retry = mdtAccess.check(src, data.citizenid)
        if canAssign == nil then
            viewers.suspend(src)
            return nil, retry
        end
    else
        canAssign = service == 'dispatch' or grade >= settings.get().supervisorGrade
    end
    return {
        src = src,
        grade = grade, canAssign = canAssign,
        citizenid = data.citizenid,
        name = policy.text(('%s %s'):format(data.charinfo.firstname, data.charinfo.lastname), 80) or 'Unit',
        callsign = viewers.callsign(src, data),
        service = service,
        job = job.name,
        inProperty = data.metadata and data.metadata.currentPropertyId and true or nil,
    }
end

---A ready callback, export or delayed action must not bypass a failed roster check.
function viewers.resolve(src)
    if viewers.paused[src] then return nil end
    local v = viewers.lookup(src)
    if viewers.paused[src] then return nil end
    local known = viewers.current[src]
    if known and (not v or not viewers.sameUnit(known, v)) then
        viewers.suspend(src)
        return nil
    end
    if known then known.canAssign = v.canAssign end
    return v
end

---@param citizenid string
---@return string
function viewers.status(citizenid)
    return statuses[citizenid] or 'available'
end

-- The state bag can change between regular samples. Never advertise a down unit as available.
function viewers.displayStatus(v)
    return Player(v.src).state.isDead and 'out' or viewers.status(v.citizenid)
end

---@param v Viewer
---@param value string
---@return boolean
function viewers.setStatus(v, value)
    if not VALID[v.service][value] or (value ~= 'out' and Player(v.src).state.isDead) then return false end
    statuses[v.citizenid] = value
    Player(v.src).state:set('dispatchStatus', value, true)
    return true
end

---@param v { src: integer, citizenid: string }
function viewers.clearStatus(v)
    statuses[v.citizenid] = nil
    if GetPlayerName(v.src) then Player(v.src).state:set('dispatchStatus', nil, true) end
end

---@param citizenid string
---@return Viewer?
function viewers.byCitizen(citizenid)
    for _, v in pairs(viewers.current) do
        if v.citizenid == citizenid then return v end
    end
end

---@param v Viewer
function viewers.isAdmin(v)
    return IsPlayerAceAllowed(tostring(v.src), 'blue_dispatch.admin')
end

function viewers.same(v)
    local now = viewers.resolve(v.src)
    return now and viewers.sameUnit(v, now) and now
end

function viewers.name(v)
    if not v then return nil end
    return v.callsign and v.callsign .. ' ' .. v.name or v.name
end

return viewers

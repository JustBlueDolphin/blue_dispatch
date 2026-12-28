-- Who is on the board: on-duty police (job type leo), EMS (type ems) and dispatcher jobs from the settings.
local config = require 'shared.config'
local settings = require 'server.settings'
local policy = require 'shared.policy'

local viewers = {}

---Last resolved viewer per source, refreshed by the board loop every two seconds.
---@type table<integer, Viewer>
viewers.current = {}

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
    return player and player.PlayerData
end

---The MDT owns callsigns and publishes them in a state bag. qbx's own metadata is the fallback: /callsign saves a number.
---@param src integer
---@param data table PlayerData
---@return string?
function viewers.callsign(src, data)
    local value = Player(src).state.mdtCallsign
    if type(value) ~= 'string' and type(value) ~= 'number' then value = data.metadata.callsign end
    local callsign = policy.text(tostring(value or ''), 16)
    if callsign ~= 'NO CALLSIGN' then return callsign end
end

---Reads the player's job now. nil when they're not an on-duty unit.
---@param src integer
---@return Viewer?
function viewers.resolve(src)
    local data = viewers.player(src)
    if not data then return nil end

    local job = data.job
    if not job or not job.onduty then return nil end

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

    local grade = tonumber(job.grade and job.grade.level) or 0
    return {
        src = src,
        grade = grade, canAssign = service == 'dispatch' or grade >= settings.get().supervisorGrade,
        citizenid = data.citizenid,
        name = policy.text(('%s %s'):format(data.charinfo.firstname, data.charinfo.lastname), 80) or 'Unit',
        callsign = viewers.callsign(src, data),
        service = service,
        job = job.name,
    }
end

---@param citizenid string
---@return string
function viewers.status(citizenid)
    return statuses[citizenid] or 'available'
end

---@param v Viewer
---@param value string
---@return boolean
function viewers.setStatus(v, value)
    if not VALID[v.service][value] then return false end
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
    return now and now.citizenid == v.citizenid and now.service == v.service and now.job == v.job and now
end

function viewers.name(v)
    if not v then return nil end
    return v.callsign and v.callsign .. ' ' .. v.name or v.name
end

return viewers

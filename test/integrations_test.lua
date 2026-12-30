-- Made with AI. Run lua5.4 test/integrations_test.lua from the resource directory.
-- Exercise the real service rules and projections without FiveM, Qbox or a database.
local api, readers, flags = {}, {}, {}
local caller, started, current, onMap = 'blue_mdt', true, true, true
local call = { id = 19, title = 'Transfer', service = 'ems', status = 'open', units = { E = {} },
    handover = { note = 'Patient record' }, transportUnit = 'E', callerNumber = 'Private' }
local calls = { active = { [19] = call } }
function calls.get(id) return calls.active[id] end
local staff = {
    { citizenid = 'P', service = 'police' }, { citizenid = 'E', service = 'ems' },
    { citizenid = 'H', service = 'hospital' },
}
local function board()
    return staff, { E = { 11, 12 }, P = { 13, 14 } }
end
package.loaded['server.board'] = { mdtSnapshot = board }
package.loaded['server.settings'] = { get = function() return { unitsOnMap = onMap } end }
package.loaded['server.integrations'] = readers
package.loaded['server.calls'] = calls
package.loaded['server.viewers'] = {
    resolve = function(src) return staff[src] end,
    same = function(v) return current and v end,
}
function GetInvokingResource() return caller end
function GetResourceState() return started and 'started' or 'stopped' end
exports = setmetatable({ blue_mdt = { DispatchFeatures = function() return flags end } }, {
    __call = function(_, key, fn) api[key] = fn end,
})
MySQL = { query = { await = function(sql, values)
    assert(sql:find('LIMIT 100', 1, true) and values[1] == call.id)
    return {
        { seq = 101, at = 11, kind = 'handover', text = 'Patient record' },
        { seq = 100, at = 10, kind = 'note', text = 'Road open', who = 'E' },
    }
end } }
require 'server.mdtBridge'

assert(not api.GetMdtBoard(4))
local police = assert(api.GetMdtBoard(1))
assert(#police.calls == 0 and #police.units == 2)
local ward = assert(api.GetMdtBoard(3))
assert(#ward.calls == 1 and not ward.calls[1].handover and not ward.calls[1].callerNumber)
assert(#ward.units == 2 and ward.units[1].citizenid == 'E' and ward.units[1].x == 11)
onMap = false
assert(not api.GetMdtBoard(3).units[1].x)
assert(not api.GetCallUpdates(1, 19))
call.shared = true
local updates, state = api.GetCallUpdates(1, 19)
assert(state.total == 101 and updates[1].by == 'E' and updates[1].text == 'Road open')
assert(updates[2].text == 'Transport updated')
current = false
assert(not api.GetCallUpdates(1, 19))
current = true
started = false
assert(not api.GetMdtBoard(1))
caller = 'other'
assert(not api.GetMdtBoard(1))
readers.other = { liveBoard = true, syncUpdates = true }
assert(api.GetMdtBoard(1) and not api.GetCallUpdates(1, 19))
readers.other.reports = true
assert(api.GetCallUpdates(1, 19))
print('Dispatch viewer, map, handover, timeline and third-party checks passed.')

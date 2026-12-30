-- Made with AI. Run lua5.4 test/plate_test.lua from the resource directory.
-- Exercise the explicit plate lookup with a VIN registry and a stock Qbox installation.
local state, stock, stockReads = 'started', true, 0
local vehicles = { oracle2 = { brand = 'Ubermacht', name = 'Oracle XS' } }
local records = {
    LIVE123 = { vin = 'V1', plate = 'LIVE123', model = 'Oracle2', citizenid = 'C1' },
    CUSTOM = { vin = 'V2', plate = 'CUSTOM', model = 'addoncar' },
    SCRATCH = { vin = 'V3', plate = 'SCRATCH', model = 'oracle2', status = 'scratched' },
}
local registry = {}
function registry:GetVinByPlate(plate)
    return records[plate] and records[plate].vin
end
function registry:GetRecord(vin)
    for _, row in pairs(records) do
        if row.vin == vin then return row end
    end
end
function registry:IsStolen() return false end

package.loaded['server.settings'] = {}
package.loaded['server.store'] = {}
package.loaded['server.calls'] = { active = {} }
package.loaded['server.viewers'] = { core = function(name, key)
    -- Qbox returns the entire catalogue for an unknown key.
    if name == 'GetVehiclesByName' then return vehicles[key] or vehicles end
    if name == 'GetPlayerByCitizenId' and key == 'C1' then
        return { PlayerData = { charinfo = { firstname = 'Sam', lastname = 'Lee' } } }
    end
end }
function GetResourceState() return state end
function AddEventHandler() end
function AddStateBagChangeHandler() end
function RegisterCommand() end
function RegisterNetEvent() end
exports = setmetatable({ blue_vin = registry }, { __call = function() end })
MySQL = {
    scalar = { await = function() return stock end },
    single = { await = function(_, params)
        stockReads = stockReads + 1
        local row = records[params[1]]
        if row then return { model = row.model, citizenid = row.citizenid } end
    end },
}

local plate = require('server.sources').plate
local function noDetails(number, unavailable)
    local result = plate(number)
    assert(result.plate == number and result.unavailable == unavailable)
    assert(not result.brand and not result.model and not result.owner and not result.ownerCitizenid)
    assert(not result.vin and result.stolen == nil)
end

noDetails('SCRATCH', true)
state = 'stopped'
noDetails('LIVE123', true)
state, stock = 'missing', false -- A removed VIN resource can still have registry data.
noDetails('LIVE123', true)
assert(stockReads == 0)

stock = true
for _, source in ipairs({ 'started', 'missing' }) do
    state = source
    local result = plate('LIVE123')
    assert(result.brand == 'Ubermacht' and result.model == 'Oracle XS', source)
    assert(records.LIVE123.model == 'Oracle2')
    assert(result.owner == 'Sam Lee' and result.ownerCitizenid == 'C1')
    if source == 'started' then
        assert(result.vin == 'V1' and result.stolen == false)
    else
        assert(result.vin == nil and result.stolen == nil)
    end
    local custom = plate('CUSTOM')
    assert(custom.brand == nil and custom.model == 'addoncar')
    noDetails('UNKNOWN')
end
print('Dispatch plate registry and Qbox lookup checks passed.')

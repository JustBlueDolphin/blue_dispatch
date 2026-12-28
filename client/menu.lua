local state = require 'client.state'
local config = require 'shared.config'
local menu = {}
local act, console
local down = false

local function item(label, icon, name, data)
    return { label = label, icon = icon, onSelect = function()
        lib.hideRadial()
        act(name, data)
    end }
end

function menu.update()
    if down or not state.onDuty or not state.me then
        lib.removeRadialItem('blue_dispatch')
        return
    end
    local choices = {}
    for i, status in ipairs(config.statuses[state.me.service] or config.statuses.police) do
        choices[i] = item(status.label, 'circle-check', 'status', { value = status.value })
    end
    lib.registerRadial({ id = 'blue_dispatch_status', items = choices })
    lib.registerRadial({ id = 'blue_dispatch_menu', items = {
        item('Backup Code 2', 'car', 'backup', { level = 'code2' }),
        item('Backup Code 3', 'bullhorn', 'backup', { level = 'code3' }),
        item('Medic needed', 'truck-medical', 'backup', { level = 'ems' }),
        item('Police needed', 'shield', 'backup', { level = 'police' }),
        item('Code 4', 'check', 'backup', { level = 'clear' }),
        { label = 'Status', icon = 'list', menu = 'blue_dispatch_status' },
        item('Panic', 'circle-exclamation', 'panic', {}),
        { label = 'Console', icon = 'desktop', onSelect = function() lib.hideRadial(); console(true) end },
    } })
    -- ox_lib replaces by id. qbx_radialmenu removes only its own entries when it rebuilds.
    lib.addRadialItem({ id = 'blue_dispatch', label = 'Dispatch', icon = 'headset', menu = 'blue_dispatch_menu' })
end

function menu.bind(action, toggle)
    act, console = action, toggle
    down = LocalPlayer.state.isDead == true
    RegisterNetEvent('radialmenu:client:deadradial', function(value)
        down = value == true
        menu.update()
    end)
    AddEventHandler('onClientResourceStart', function(name)
        if name == 'qbx_radialmenu' then menu.update() end
    end)
    AddEventHandler('QBCore:Client:OnPlayerLoaded', function()
        down = LocalPlayer.state.isDead == true
        menu.update()
    end)
    RegisterNetEvent('QBCore:Client:SetDuty', function(onDuty)
        if not onDuty then lib.removeRadialItem('blue_dispatch') else menu.update() end
    end)
    RegisterNetEvent('QBCore:Client:OnJobUpdate', function() menu.update() end)
end

return menu

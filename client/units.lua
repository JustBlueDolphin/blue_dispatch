-- Distant units move on the server's two-second update. Streamed peds get smooth local updates.
local state = require 'client.state'
local config = require 'shared.config'
local units = {}
local roster, markers, sources = {}, {}, {}
local sprites <const> = { foot = 1, car = 225, bike = 348, heli = 43, plane = 307, boat = 427 }
local colours <const> = { police = 38, ems = 1, dispatch = 27 }
local labels = {}
for _, list in pairs(config.statuses) do
    for _, status in ipairs(list) do labels[status.value] = status.label end
end

local function remove(cid)
    if markers[cid] then RemoveBlip(markers[cid]) end
    markers[cid] = nil
end

function units.clear()
    for cid in pairs(markers) do remove(cid) end
    roster, sources, units.positions = {}, {}, {}
end

function units.roster(data)
    roster = {}
    for _, u in ipairs(data.list) do roster[u.citizenid] = u end
    for cid in pairs(markers) do
        if not roster[cid] or roster[cid].status == 'out' then remove(cid) end
    end
end

function units.draw(positions, serverIds)
    units.positions, sources = positions, serverIds
    for cid in pairs(markers) do
        if not positions[cid] or not state.settings.unitsOnMap then remove(cid) end
    end
    if not state.settings.unitsOnMap then return end
    for cid, pos in pairs(positions) do
        local u = roster[cid]
        if u and cid ~= state.me.citizenid and u.status ~= 'out' and u.service ~= 'hospital' then
            local blip = markers[cid] or AddBlipForCoord(pos[1], pos[2], 0.0)
            markers[cid] = blip
            SetBlipCoords(blip, pos[1], pos[2], 0.0)
            SetBlipSprite(blip, sprites[pos[4]] or 1)
            SetBlipColour(blip, colours[u.service] or 3)
            SetBlipScale(blip, 0.82)
            SetBlipFlashes(blip, pos[5] == 1)
            ShowHeadingIndicatorOnBlip(blip, true)
            SetBlipRotation(blip, math.ceil(pos[3]))
            local name = (u.callsign or u.dept) .. ' ' .. (u.name:match('%S+$') or u.name)
            local status = labels[u.status] or u.status
            if u.calls[1] then status = status .. ' #' .. u.calls[#u.calls] end
            BeginTextCommandSetBlipName('STRING')
            AddTextComponentSubstringPlayerName(name .. ' · ' .. status)
            EndTextCommandSetBlipName(blip)
        end
    end
end

CreateThread(function()
    while true do
        Wait(next(markers) and 100 or 1000)
        for cid, blip in pairs(markers) do
            local player = GetPlayerFromServerId(sources[cid])
            if player ~= -1 and NetworkIsPlayerActive(player) then
                local ped = GetPlayerPed(player)
                if ped ~= 0 and DoesEntityExist(ped) then
                    local p = GetEntityCoords(ped, false)
                    SetBlipCoords(blip, p.x, p.y, p.z)
                    SetBlipRotation(blip, math.ceil(GetEntityHeading(ped)))
                end
            end
        end
    end
end)

return units

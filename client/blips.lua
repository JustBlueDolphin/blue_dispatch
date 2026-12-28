local state = require 'client.state'
local blips = {}
local entries, routed = {}, nil
local colours <const> = { [1] = 1, [2] = 47, [3] = 3 }
local sprites <const> = {
    ['10-71'] = 110, ['10-32'] = 110, ['10-16'] = 225, ['10-60'] = 225,
    ['10-31'] = 458, ['10-52'] = 153, ['10-47'] = 153, ['10-53'] = 61,
    ['10-70'] = 436, ['10-50'] = 380, ['10-38'] = 380, ['10-55'] = 380,
    ['10-99'] = 161, ['10-78'] = 487, ['10-98'] = 188,
}

function blips.remove(id)
    local b = entries[id]
    if not b then return end
    if routed == id then
        SetBlipRoute(b.handle, false)
        routed = nil
    end
    RemoveBlip(b.handle)
    entries[id] = nil
end

function blips.clear()
    for id in pairs(entries) do blips.remove(id) end
end

function blips.route(known, preferred)
    local best, at
    if state.prefs.route then
        for id, call in pairs(known) do
            if call.mine then
                for _, u in ipairs(call.units) do
                    if u.citizenid == state.me.citizenid and not u.arrived then
                        if id == preferred or not best or u.attached > at or u.attached == at and id > best then
                            best, at = id, u.attached
                        end
                    end
                end
                if preferred and best == preferred then break end
            end
        end
    end
    if routed == best then return end
    if routed and entries[routed] then SetBlipRoute(entries[routed].handle, false) end
    routed = best
    if best and entries[best] then
        SetBlipRoute(entries[best].handle, true)
        SetBlipRouteColour(entries[best].handle, colours[known[best].priority])
    end
end

function blips.draw(c)
    local b = entries[c.id]
    if b and b.radius ~= c.radius then blips.remove(c.id); b = nil end
    if not b then
        local handle = c.radius and AddBlipForRadius(c.x, c.y, c.z, c.radius + 0.0) or AddBlipForCoord(c.x, c.y, c.z)
        b = { handle = handle, radius = c.radius }
        entries[c.id] = b
        SetBlipAsShortRange(handle, false)
    end
    local handle = b.handle
    SetBlipCoords(handle, c.x, c.y, c.z)
    if c.radius then
        SetBlipAlpha(handle, 105)
    else
        local sprite = c.backup and 487 or sprites[c.code] or (c.service == 'ems' and 153 or 280)
        if b.sprite ~= sprite then SetBlipSprite(handle, sprite); b.sprite = sprite end
        SetBlipScale(handle, 1.0)
        SetBlipFlashes(handle, c.priority == 1 and not c.mine)
    end
    SetBlipColour(handle, colours[c.priority] or 3)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(('#%d %s %s'):format(c.id, c.code, c.title))
    EndTextCommandSetBlipName(handle)
end

return blips

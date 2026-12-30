-- Runtime options are in /dispatchadmin. Resource links are configured here.
local function outcomes(values)
    local list = {}
    for value in values:gmatch('%w+') do
        list[#list + 1] = { value = value, label = value:gsub('^%l', string.upper) }
    end
    return list
end

return {
    -- Optional server links. See docs/PAIRING.md. Restart after changing.
    mdt = {
        enabled = true,
        permissions = 'local', -- 'required' also requires blue_mdt and cad.view / cad.assign
        shortcuts = true,
        reports = true,
        syncUpdates = true,
        medical = true,
        beds = true,
        liveBoard = true,
        status = true,
        callsigns = true,
        bulletins = true,
        plateFlags = true,
        plateHitEvent = false, -- opt in to local notifications for other server resources
    },
    outcomes = {
        police = outcomes('arrest citation warning report unfounded gone other'),
        ems = outcomes('treated transported refused unfounded gone other'),
        hospital = outcomes('treated referred gone other'),
    },
    -- 10-codes for calls. `service` picks who may start a call with it by hand: police, ems or both.
    codes = {
        ['10-99'] = { label = 'Officer or medic down', service = 'both' },
        ['911'] = { label = 'Emergency call', service = 'both' },
        ['311'] = { label = 'Non-emergency call', service = 'both' },
        ['10-16'] = { label = 'Vehicle theft', service = 'police' },
        ['10-60'] = { label = 'Stolen vehicle', service = 'police' },
        ['10-31'] = { label = 'Crime in progress', service = 'police' },
        ['10-70'] = { label = 'Explosion or fire', service = 'police' },
        ['10-32'] = { label = 'Armed person', service = 'police' },
        ['10-55'] = { label = 'Reckless driving', service = 'police' },
        ['10-78'] = { label = 'Backup requested', service = 'both' },
        ['10-54'] = { label = 'Hospital assistance', service = 'hospital' },
        ['10-71'] = { label = 'Shots fired', service = 'police' },
        ['10-10'] = { label = 'Fight', service = 'police' },
        ['10-80'] = { label = 'Pursuit', service = 'police' },
        ['10-38'] = { label = 'Traffic stop', service = 'police' },
        ['10-50'] = { label = 'Traffic collision', service = 'both' },
        ['10-98'] = { label = 'Prison break', service = 'police' },
        ['10-52'] = { label = 'Person down', service = 'ems' },
        ['10-47'] = { label = 'Injured person', service = 'ems' },
        ['10-53'] = { label = 'Patient transfer', service = 'ems' },
    },

    -- Unit statuses per service, in picker order. Dispatchers use the police list.
    statuses = {
        hospital = {
            { value = 'available', label = 'Available', code = '10-8', tone = 'green' },
            { value = 'enroute', label = 'En route', code = '10-76', tone = 'amber' },
            { value = 'onscene', label = 'On scene', code = '10-97', tone = 'blue' },
            { value = 'busy', label = 'With patient', code = '10-6', tone = 'amber' },
            { value = 'out', label = 'Out of service', code = '10-7', tone = 'grey' },
        },
        police = {
            { value = 'available', label = 'Available', code = '10-8', tone = 'green' },
            { value = 'enroute', label = 'En route', code = '10-76', tone = 'amber' },
            { value = 'onscene', label = 'On scene', code = '10-97', tone = 'blue' },
            { value = 'busy', label = 'Busy', code = '10-6', tone = 'amber' },
            { value = 'out', label = 'Out of service', code = '10-7', tone = 'grey' },
        },
        ems = {
            { value = 'available', label = 'Available', code = '10-8', tone = 'green' },
            { value = 'enroute', label = 'En route', code = '10-76', tone = 'amber' },
            { value = 'onscene', label = 'On scene', code = '10-97', tone = 'blue' },
            { value = 'busy', label = 'Busy', code = '10-6', tone = 'amber' },
            { value = 'transporting', label = 'Transporting', code = '10-53', tone = 'red' },
            { value = 'hospital', label = 'At hospital', code = '10-54', tone = 'blue' },
            { value = 'out', label = 'Out of service', code = '10-7', tone = 'grey' },
        },
    },

    -- qbx_ambulancejob hospital ids and the names doctors see.
    hospitals = { pillbox = 'Pillbox Medical', jail = 'Prison infirmary' },

    -- Bolingbroke, for prison-break alerts: xt-prison's break zone (configs/prisonbreak.lua).
    prison = { x = 1699.86, y = 2605.15, z = 45.56, radius = 200.0 },

    -- First-start settings. After that the settings page (DB) is the only source.
    defaults = {
        dispatcherJobs = {},
        producers = {
            blue_vehiclekeys = { 'police' },
            qbx_ambulancejob = { 'hospital' },
            qbx_police = { 'police' }, -- banks, the jewellery store, houses and drugs
            qbx_storerobbery = { 'police' },
            qbx_truckrobbery = { 'police' },
        },
        autoCloseMinutes = 30,
        cooldown = 60,
        channels = {},
        popups = true,
        supervisorGrade = 3,
        autoOnScene = true,
        remindSeconds = 60,
        unitsOnMap = true,
        plateReader = true,
        smogLimit = 599, -- blue_mechanic's High band starts at 600. The warning is strictly over the limit.
        quietZones = {},
    },
}

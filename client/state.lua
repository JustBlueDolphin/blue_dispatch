-- Required once by ox_lib. Keep this table alive across duty and character changes.
local state = {
    onDuty = false,
    boardOpen = false,
    me = nil,
    prefs = { muted = GetResourceKvpInt('muted') == 1, volume = 70, readerLimit = 0, reader = true, route = true },
    settings = { plateReader = false, alerts = GlobalState.blueDispatchAlerts or {} },
}

AddStateBagChangeHandler('blueDispatchAlerts', 'global', function(_, _, value)
    state.settings.alerts = value or {}
end)

return state

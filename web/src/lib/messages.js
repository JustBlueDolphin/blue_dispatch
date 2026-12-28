// The page consumes the same reducer in game, in the browser and in the Node tests.
export const actions = 'init visible console calls call units positions radio beds me popup popupClear admin logout tone wanted hit broadcast prefs log reader reads'.split(' ')
export const list = value => Array.isArray(value) ? value : Object.values(value ?? {})
export const draftKey = (hospital, bed) => `${hospital}:${bed.index}:${bed.patient?.citizenid ?? ''}`
const groups = data => Object.fromEntries(Object.entries(data ?? {}).map(([k, v]) => [k, list(v)]))
const by = (rows, key) => [...new Map(list(rows).filter(row => row?.[key] != null).map(row => [row[key], row])).values()]
const empty = item => !item || !Object.keys(item).length
const visible = (b, c) => c?.id != null && c.status !== 'closed' &&
    (b.me?.service !== 'hospital' || c.service === 'hospital' || c.handover?.hospital)
export function normCall(raw) {
    const call = { ...raw, units: by(raw.units, 'citizenid'), priority: +raw.priority || 3, reports: +raw.reports || 1 }
    for (const key of ['bed', 'vehicle', 'handover']) if (empty(call[key])) call[key] = null
    if (call.anonymous) delete call.callerNumber
    return call
}
export function initial() {
    return {
        me: null, shown: false, focus: false, console: false, admin: null, tab: 'live', side: 'units',
        statuses: {}, codes: {}, hospitals: [], alertKinds: [], outcomes: {}, skew: 0,
        prefs: { muted: false, reader: true, route: true, volume: 65, readerLimit: 0 },
        calls: [], units: { counts: {}, list: [] }, positions: {}, radio: [], beds: null, bedDrafts: {},
        reader: null, reads: [], wanted: [], hits: [], popups: [], hit: null, broadcast: null,
        selected: null, unit: null, creating: false, form: null, point: null, edit: null, moving: false, personal: false,
        logId: null, log: [], logToken: 0, logBusy: false, logError: '', session: 0,
    }
}

export function settings(data, kinds) {
    const alerts = { ...data.alerts }
    for (const { kind, on, cooldown } of kinds) alerts[kind] = { on, cooldown, ...alerts[kind] }
    return {
        autoCloseMinutes: 30, cooldown: 60, popups: true, supervisorGrade: 3, autoOnScene: true,
        remindSeconds: 60, unitsOnMap: true, plateReader: true, smogLimit: 599, ...data, alerts, quietZones: list(data.quietZones),
    }
}

function updateBeds(b, data) {
    const hospitals = by(data.hospitals, 'id').map(h => ({
        ...h, beds: by(h.beds, 'index').map(bed => ({ ...bed, patient: bed.patient?.citizenid ? bed.patient : null })),
    }))
    const notes = new Map(hospitals.flatMap(h => h.beds.filter(bed => bed.patient).map(bed => [draftKey(h.id, bed), bed.note ?? ''])))
    for (const [key, d] of Object.entries(b.bedDrafts)) {
        if (!notes.has(key) || (!d.saving && d.saved && notes.get(key) === d.text.trim())) delete b.bedDrafts[key]
    }
    b.beds = { hospitals, incoming: list(data.incoming) }
}

export function watch(b, id) {
    b.logId = id
    b.log = []
    b.logBusy = id != null
    b.logError = ''
    return ++b.logToken
}
export function finishLog(b, token, result) {
    if (b.logToken !== token) return
    b.logBusy = false
    b.logError = result.ok ? '' : result.error || 'Could not load the timeline'
    // A push can overtake the snapshot. Fold only its overlapping prefix into the snapshot.
    const rows = list(result.log)
    const same = (a, c) => ['at', 'kind', 'who', 'text'].every(k => a[k] === c[k])
    let overlap = Math.min(rows.length, b.log.length)
    while (overlap && !b.log.slice(0, overlap).every((entry, i) => same(entry, rows[rows.length - overlap + i]))) overlap--
    b.log = rows.concat(b.log.slice(overlap))
}

export function select(b, id = null, unit = null) {
    if (id !== b.selected || !id) watch(b, null)
    Object.assign(b, { selected: id, unit, creating: false, form: null, point: null, edit: null, moving: false, personal: false })
}

export function distance(origin, point) {
    if (![origin?.x, origin?.y, point?.[0], point?.[1]].every(Number.isFinite)) return Infinity
    return Math.hypot(origin.x - point[0], origin.y - point[1])
}
export function eligible(b, call) {
    return b.units.list.filter(u => u.status !== 'out' && u.service !== 'dispatch' &&
        (u.service === call.service || (call.shared && ['ems', 'police'].includes(u.service)) || (call.handover && u.service === 'hospital')) &&
        !call.units.some(other => other.citizenid === u.citizenid))
}
export function nearest(b, call) {
    return eligible(b, call).filter(u => u.status === 'available' && !u.calls.length)
        .map(unit => ({ unit, metres: distance(call, b.positions[unit.citizenid]) }))
        .sort((a, c) => a.metres - c.metres)
}

function forget(b, id) {
    if (b.selected === id) select(b)
    if (b.logId === id) watch(b, null)
    b.popups = b.popups.filter(p => p.id !== id)
}
function reset(b) {
    const { statuses, codes, prefs, skew, session, logToken } = b
    Object.assign(b, initial(), { statuses, codes, prefs, skew, session: session + 1, logToken: logToken + 1 })
}
export function receive(b, action, payload) {
    const data = payload ?? {}
    switch (action) {
        case 'logout': reset(b); break
        case 'init': {
            const changed = b.me && (b.me.service !== data.me?.service || b.me.citizenid !== data.me?.citizenid)
            if (changed) reset(b)
            if (!b.me && data.me?.service === 'hospital') b.side = 'beds'
            b.me = data.me ?? null
            b.skew = data.now ? data.now - Date.now() / 1000 : 0
            b.prefs = { ...b.prefs, muted: data.muted ?? b.prefs.muted, ...data.prefs }
            b.statuses = groups(data.statuses)
            b.codes = data.codes ?? {}
            b.hospitals = by(data.hospitals, 'id')
            b.alertKinds = by(data.alertKinds, 'kind')
            b.outcomes = groups(data.outcomes)
            break
        }
        case 'me': if (data.citizenid) b.me = { ...b.me, ...data }; break
        case 'prefs':
            b.prefs = { ...b.prefs, ...data }
            if (!b.prefs.reader) { b.reader = null; b.hit = null }
            break
        case 'reader':
            b.reader = null
            if (data.shown && b.me?.service==='police' && b.prefs.reader) {
                const row = r => r?.plate ? { ...r, flags: list(r.flags), smog: r.smog?.value != null ? r.smog : null } : null
                b.reader = { ...data, front: row(data.front), rear: row(data.rear) }
            }
            break
        case 'reads':
            b.reads = b.me?.service==='police' ? list(data).filter(r=>r?.plate).slice(0,20) : []
            break
        case 'visible':
            b.shown = !!data.shown
            b.focus = !!data.focus
            break
        case 'console':
            b.console = !!data.shown
            if (!b.console) b.tab = 'live'
            break
        case 'calls': {
            b.calls = by(data, 'id').filter(c => visible(b, c)).map(normCall)
            const ids = new Set(b.calls.map(c => c.id))
            if (b.selected != null && !ids.has(b.selected)) forget(b, b.selected)
            b.popups = b.popups.filter(p => ids.has(p.id))
            break
        }
        case 'call': {
            if (data.id == null) break
            const i = b.calls.findIndex(c => c.id === data.id)
            if (!visible(b, data)) {
                if (i >= 0) b.calls.splice(i, 1)
                forget(b, data.id)
            } else if (i < 0) b.calls.push(normCall(data))
            else b.calls[i] = normCall(data)
            break
        }
        case 'units':
            b.units = { counts: data.counts ?? {}, list: by(data.list, 'citizenid').map(u => ({ ...u, calls: list(u.calls) })) }
            if (b.unit && !b.units.list.some(u => u.citizenid === b.unit)) b.unit = null
            break
        case 'positions': b.positions = data; break
        case 'radio': b.radio = by(data, 'channel'); break
        case 'beds': updateBeds(b, data); break
        case 'admin': b.admin = settings(data, b.alertKinds); break
        case 'wanted': b.wanted = list(data); break
        case 'popup':
            if (visible(b, data)) {
                b.hit = null
                const popup = { ...normCall(data), expires: Date.now() + (+data.seconds || 8) * 1000 }
                b.popups = [popup, ...b.popups.filter(p => p.id !== popup.id)].slice(0, 3)
            }
            break
        case 'popupClear': b.popups = data.id == null ? [] : b.popups.filter(p => p.id !== data.id); break
        case 'hit':
            if (data.plate) {
                b.hits = [data, ...b.hits].slice(0, 10)
                b.hit = { ...data, expires: Date.now() + 8000 }
            }
            break
        case 'broadcast': b.broadcast = { ...data, expires: Date.now() + 10000 }; break
        case 'log': if (b.logId != null && b.logId === data.id && data.entry) b.log.push(data.entry); break
    }
}

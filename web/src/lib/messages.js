// The page consumes the same reducer in game, in the browser and in the Node tests.
export const actions = 'init visible console calls call units positions radio beds me popup popupClear admin logout tone wanted hit hitClear broadcast prefs log reader reads'.split(' ')
export const list = value => Array.isArray(value) ? value : Object.values(value ?? {})
export const draftKey = (hospital, bed) => `${hospital}:${bed.index}:${bed.patient?.citizenid ?? ''}:${bed.since ?? ''}`
const groups = data => Object.fromEntries(Object.entries(data ?? {}).map(([k, v]) => [k, list(v)]))
const by = (rows, key) => [...new Map(list(rows).filter(row => row?.[key] != null).map(row => [row[key], row])).values()]
const empty = item => !item || !Object.keys(item).length
const visible = (b, c) => c?.id != null && c.status !== 'closed' &&
    (b.me?.service !== 'hospital' || c.service === 'hospital' || c.handover?.hospital)
export function normCall(raw) {
    const call = { ...raw, units: by(raw.units, 'citizenid'), priority: +raw.priority || 3, reports: +raw.reports || 1 }
    call.callerUpdates = list(raw.callerUpdates)
        .filter(row => typeof row?.text === 'string' && row.text.trim())
        .map(({ at, text, seq }, i) => ({ at: +at || 0, text, seq: +seq || i + 1 }))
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
        reader: null, positionReader: false, reads: [], wanted: [], hits: [], popups: [], hit: null, broadcast: null,
        seenCallerUpdates: {}, replyDrafts: {}, notices: [], viewNotices: false,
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
    if (data.locations) b.hospitals = by(data.locations, 'id')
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
    delete b.seenCallerUpdates[id]
    delete b.replyDrafts[id]
    if (b.selected === id) select(b)
    if (b.logId === id) watch(b, null)
    b.popups = b.popups.filter(p => p.id !== id)
}

function relevant(call, reason) {
    if (reason === 'waiting') return !call.cleared && call.priority === 1 && !call.units.length
    if (reason === 'backup') return !!call.backup
    if (reason === 'handover') return !!call.handover
    return true
}

// Keep the original deadline and action. All incident data comes from the current snapshot.
function refreshPopup(p, call) {
    if (!call || !!p.mine !== !!call.mine || !relevant(call, p.reason)) return null
    const { reason, hold, seconds, expires } = p
    return { ...call, reason, hold, seconds, expires }
}

export function popupTargets(b) {
    const gps = b.popups[0] ?? null
    return { gps, hold: b.hit ?? (gps?.hold ? gps : null) }
}

export function expireNotifications(b, now) {
    b.popups = b.popups.filter(p => p.expires > now)
    if (b.hit?.expires <= now) b.hit = null
    if (b.broadcast?.expires <= now) b.broadcast = null
}

// Store display-only notices for this shift. Never replay a stale action from the archive.
function remember(b, title, body, sources) {
    const at = Date.now() / 1000 + b.skew
    const notice = { at, title, body }
    if (sources?.length) notice.sources = sources
    b.notices = [notice, ...b.notices].slice(0, 50)
}

const sourceFor = { bolo: 'bulletins', warrant: 'plateFlags', licence: 'plateFlags' }
const allowed = (b, row) => b.me?.mdt?.[sourceFor[row.kind]] !== false
// Older clients may still send vehicle names. Only explicit registration returns identify a car.
function cleanRead(b, { brand, make, model, boloModel, ...row }) {
    return b.me?.mdt?.[row.source] === false ? { ...row, source: null, tone: null } : row
}
function cleanHit(b, hit) {
    const row = cleanRead(b, hit)
    if (!row.reasons) return row
    const reasons = list(row.reasons).filter(reason => allowed(b, reason))
    return { ...row, reasons, text: reasons.map(reason => reason.text).join('. ') }
}

// A locked row or open popup may outlive the resource that supplied its flags.
function removeDisabled(b) {
    const mdt = b.me?.mdt
    if (mdt?.bulletins !== false && mdt?.plateFlags !== false) return
    if (mdt.bulletins === false) b.wanted = b.wanted.filter(w => allowed(b, w))
    for (const row of [b.reader?.front, b.reader?.rear]) {
        if (row) row.flags = row.flags.filter(flag => allowed(b, flag))
    }
    b.reads = b.reads.map(row => cleanRead(b, row))
    b.hits = b.hits.filter(hit => allowed(b, hit)).map(hit => cleanHit(b, hit))
    if (b.hit) b.hit = allowed(b, b.hit) ? cleanHit(b, b.hit) : null
    b.notices = b.notices.filter(n => !n.sources?.some(source => mdt[source] === false))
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
            b.positionReader = false
            if (!b.me && data.me?.service === 'hospital') b.side = 'beds'
            b.me = data.me ?? null
            removeDisabled(b)
            b.skew = data.now ? data.now - Date.now() / 1000 : 0
            b.prefs = { ...b.prefs, muted: data.muted ?? b.prefs.muted, ...data.prefs }
            if (!b.prefs.reader) { b.reader = null; b.hit = null }
            b.statuses = groups(data.statuses)
            b.codes = data.codes ?? {}
            b.hospitals = by(data.hospitals, 'id')
            b.alertKinds = by(data.alertKinds, 'kind')
            b.outcomes = groups(data.outcomes)
            break
        }
        case 'me': {
            if (!b.me || !data.citizenid) break
            if (data.citizenid !== b.me.citizenid || (data.service && data.service !== b.me.service)) reset(b)
            const previous = b.me?.mdt
            b.me = { ...b.me, ...data }
            if (previous?.bulletins !== b.me.mdt?.bulletins || previous?.plateFlags !== b.me.mdt?.plateFlags) removeDisabled(b)
            break
        }
        case 'prefs':
            b.prefs = { ...b.prefs, ...data }
            if (!b.prefs.reader) { b.reader = null; b.positionReader = false; b.hit = null }
            break
        case 'reader':
            b.reader = null
            if (data.shown && b.me?.service==='police' && b.prefs.reader) {
                const row = r => {
                    if (!r?.plate) return null
                    const read = cleanRead(b, r)
                    read.flags = list(r.flags).filter(flag => allowed(b, flag))
                    read.smog = r.smog?.value != null ? r.smog : null
                    return read
                }
                b.reader = { ...data, front: row(data.front), rear: row(data.rear) }
            } else b.positionReader = false
            break
        case 'reads':
            b.reads = b.me?.service==='police' ? list(data).filter(r=>r?.plate).slice(0,20).map(row => cleanRead(b, row)) : []
            break
        case 'visible':
            b.shown = !!data.shown
            b.focus = !!data.focus
            if (!b.shown || !b.focus) b.positionReader = false
            break
        case 'console':
            if (b.console !== !!data.shown) b.positionReader = false
            b.console = !!data.shown
            if (!b.console) b.tab = 'live'
            break
        case 'calls': {
            if (!b.me) break
            b.calls = by(data, 'id').filter(c => visible(b, c)).map(normCall)
            const calls = new Map(b.calls.map(c => [c.id, c]))
            if (b.selected != null && !calls.has(b.selected)) forget(b, b.selected)
            for (const id of Object.keys(b.seenCallerUpdates)) if (!calls.has(+id)) delete b.seenCallerUpdates[id]
            for (const [id, draft] of Object.entries(b.replyDrafts)) {
                if (draft.recipient !== calls.get(+id)?.callerNumber) delete b.replyDrafts[id]
            }
            b.popups = b.popups.map(p => refreshPopup(p, calls.get(p.id))).filter(Boolean)
            break
        }
        case 'call': {
            if (!b.me || data.id == null) break
            const i = b.calls.findIndex(c => c.id === data.id)
            if (!visible(b, data)) {
                if (i >= 0) b.calls.splice(i, 1)
                forget(b, data.id)
            } else {
                const call = normCall(data)
                if (b.replyDrafts[call.id]?.recipient !== call.callerNumber) delete b.replyDrafts[call.id]
                if (i < 0) b.calls.push(call)
                else b.calls[i] = call
                if (b.popups.some(p => p.id === call.id)) {
                    b.popups = b.popups.map(p => p.id === call.id ? refreshPopup(p, call) : p).filter(Boolean)
                }
            }
            break
        }
        case 'units':
            b.units = { counts: data.counts ?? {}, list: by(data.list, 'citizenid').map(u => ({ ...u, calls: list(u.calls) })) }
            if (b.unit && !b.units.list.some(u => u.citizenid === b.unit)) b.unit = null
            break
        case 'positions': b.positions = data; break
        case 'radio': b.radio = by(data, 'channel'); break
        case 'beds': updateBeds(b, data); break
        case 'admin': b.positionReader = false; b.admin = settings(data, b.alertKinds); break
        case 'wanted': b.wanted = list(data).filter(row => allowed(b, row)); break
        case 'popup':
            if (b.me && visible(b, data)) {
                const popup = { ...normCall(data), expires: Date.now() + (+data.seconds || 8) * 1000 }
                if (!relevant(popup, popup.reason)) break
                remember(b, '#' + popup.id + ' · ' + (popup.title || popup.code || 'Call'),
                    [popup.street, popup.area, popup.description, popup.handover?.note].filter(Boolean).join(' · '))
                b.hit = null
                b.popups = [popup, ...b.popups.filter(p => p.id !== popup.id)].slice(0, 3)
            }
            break
        case 'popupClear':
            if (data.id == null) { b.popups = []; b.hit = null }
            else b.popups = b.popups.filter(p => p.id !== data.id)
            break
        case 'hit':
            if (b.me && b.prefs.reader && data.plate && allowed(b, data)) {
                const hit = cleanHit(b, data)
                const sources = (hit.reasons ?? [hit]).map(reason => sourceFor[reason.kind]).filter(Boolean)
                remember(b, 'Plate alert · ' + hit.plate, [hit.street, hit.text].filter(Boolean).join(' · '), sources)
                b.hits = [hit, ...b.hits].slice(0, 10)
                b.hit = { ...hit, expires: Date.now() + 8000 }
            }
            break
        case 'hitClear':
            if (b.hit?.hitId === data.hitId) b.hit = null
            break
        case 'broadcast':
            if (b.me) {
                remember(b, 'Broadcast · ' + data.from, data.text)
                b.broadcast = { ...data, expires: Date.now() + 10000 }
            }
            break
        case 'log': if (b.logId != null && b.logId === data.id && data.entry) b.log.push(data.entry); break
    }
}

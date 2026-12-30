import test from 'node:test'
import assert from 'node:assert/strict'
import { initial, receive, select, nearest, watch, finishLog, expireNotifications, popupTargets, draftKey } from '../src/lib/messages.js'
import { availableCount, speedLabel, smogLabel } from '../src/lib/format.js'
import { PALETTES, actionInk } from '../ui/kit/accent.js'

function setup(role = 'dispatch') {
    const b = initial()
    const send = (action, data) => receive(b, action, data)
    send('init', { me: { citizenid: 'me', service: role, canAssign: true }, now: 123, prefs: { volume: 0 } })
    return { b, send }
}

test('switching off MDT feeds clears held alerts while keeping radar and stolen hits', () => {
    const { b, send } = setup('police')
    send('prefs', { reader: true })
    const reasons = [{ kind: 'stolen', text: 'Stolen' }, { kind: 'warrant', text: 'Warrant' }, { kind: 'bolo', text: 'BOLO' }]
    const front = { plate: 'ABC', locked: true, speed: 34, flags: reasons }
    send('reader', { shown: true, front })
    send('wanted', reasons.slice(2))
    send('hit', { ...reasons[0], plate: 'ABC', reasons })
    send('me', { citizenid: 'me', mdt: { plateFlags: false, bulletins: false } })
    assert.equal(b.reader.front.speed, 34)
    assert.equal(b.reader.front.locked, true)
    assert.deepEqual(b.reader.front.flags, [reasons[0]])
    assert.equal(b.hit.text, 'Stolen')
    assert.deepEqual(b.wanted, [])
    send('reader', { shown: true, front })
    send('wanted', reasons.slice(2))
    assert.deepEqual(b.reader.front.flags, [reasons[0]])
    assert.deepEqual(b.wanted, [])
})

test('empty Lua lists, partial snapshots and old settings', () => {
    for (const empty of [[], {}, undefined]) {
        const { b, send } = setup()
        for (const name of ['calls', 'call', 'me', 'beds', 'units', 'positions', 'radio', 'wanted', 'prefs', 'log', 'popupClear']) send(name, empty)
        send('calls', [{ id: 31, units: empty }, { id: 32 }, { id: 32 }, {}])
        assert.deepEqual(b.calls.map(c => c.units), [[], []])
        assert.equal(b.prefs.volume, 0)
        send('admin', { autoCloseMinutes: 110, popups: false, quietZones: empty })
        assert.equal(b.admin.autoCloseMinutes, 110)
        assert.equal(b.admin.popups, false)
        assert.equal(b.admin.supervisorGrade, 3)
        assert.deepEqual(b.admin.quietZones, [])
    }
})

test('late hospital startup and a new stay in the same bed', () => {
    const { b, send } = setup('ems')
    const bed = { index: 1, patient: { citizenid: 'C' }, since: 20 }
    const snapshot = { locations: [{ id: 'p', x: 10, y: 12 }], hospitals: [{ id: 'p', beds: [bed] }] }
    send('beds', snapshot)
    assert.equal(b.hospitals[0].id, 'p')
    b.bedDrafts[draftKey('p', bed)] = { text: 'first stay' }
    send('beds', snapshot)
    assert.equal(b.bedDrafts[draftKey('p', bed)].text, 'first stay')
    bed.since = 30
    send('beds', snapshot)
    assert.deepEqual(b.bedDrafts, {})
})

test('no street incident on the hospital board', () => {
    const { b, send } = setup('hospital')
    send('calls', [{ id: 1, service: 'police', shared: true }, { id: 2, handover: { hospital: 'pillbox' } }, { id: 3, service: 'hospital' }])
    assert.deepEqual(b.calls.map(c => c.id), [2, 3])
    send('call', { id: 2, service: 'ems' })
    assert.equal(b.calls.length, 1)
})

test('close during detail, late log, logout, bed replacement and popup stack', () => {
    const { b, send } = setup()
    send('call', { id: 7 })
    b.selected = 7
    const token = watch(b, 7)
    for (const id of [4, 5, 6, 7, 6]) send('popup', { id, reason: 'assigned', seconds: 9 })
    assert.deepEqual(b.popups.map(p => p.id), [6, 7, 5])
    send('call', { id: 7, status: 'closed' })
    finishLog(b, token, { ok: true, log: [{ text: 'old' }] })
    assert.equal(b.selected, null)
    assert.deepEqual(b.log, [])
    assert.deepEqual(b.popups.map(p => p.id), [6, 5])
    send('popupClear', {})
    assert.equal(b.popups.length, 0)
    const next = watch(b, 8)
    send('log', { id: 8, entry: { at: 12, kind: 'note', text: 'new' } })
    finishLog(b, next, { ok: true, log: [{ at: 11, text: 'first' }] })
    assert.deepEqual(b.log.map(e => e.text), ['first', 'new'])
    b.bedDrafts[draftKey('p', { index: 1, patient: { citizenid: 'C' } })] = { text: 'private' }
    send('beds', { hospitals: [{ id: 'p', beds: [{ index: 1, patient: { citizenid: 'other' } }] }] })
    assert.deepEqual(b.bedDrafts, {})
    for (let i = 0; i < 14; i++) send('hit', { plate: 'CAR' + i })
    assert.equal(b.hits.length, 10)
    send('logout', {})
    assert.equal(b.hits.length + b.log.length + b.calls.length, 0)
    assert.equal(b.me, null)
})

test('200 calls, 60 moving units and nearest eligible units', () => {
    const { b, send } = setup()
    send('console', { shown: true })
    send('calls', Array.from({ length: 200 }, (_, id) => ({ id: id + 1, x: 0, y: 0, service: 'police' })))
    send('units', { list: Array.from({ length: 60 }, (_, i) => ({ citizenid: 'u'+i, status: i ? 'available' : 'out', service: 'police', calls: {} })) })
    for (let t = 0; t < 60; t++) {
        send('positions', Object.fromEntries(b.units.list.map((u, i) => [u.citizenid, [i * 20 + t, t, 45, 'car', i % 2]])))
        assert.equal(nearest(b, b.calls[0])[0].unit.citizenid, 'u1')
    }
    assert.equal(b.calls.length, 200)
    assert.equal(Object.keys(b.positions).length, 60)
    b.selected = 12
    send('calls', {})
    assert.equal(b.selected, null)
})

test('automatic radar reads and matches omit vehicle names without changing wanted records', () => {
    const { b, send } = setup('police')
    const car = { plate: 'ONE', model: 'Oracle XS', brand: 'Ubermacht', make: 'Ubermacht', boloModel: true,
        speed: 52, color: 'Blue', kind: 'bolo', text: 'Check plate' }
    send('reader', { shown: true, front: car, rear: car })
    send('reads', [car])
    send('hit', car)
    send('wanted', [car])
    for (const row of [b.reader.front, b.reader.rear, b.reads[0], b.hits[0], b.hit]) {
        assert.equal(row.plate, 'ONE')
        for (const key of ['brand', 'make', 'model', 'boloModel']) assert.equal(key in row, false)
    }
    assert.equal(b.reader.front.speed, 52)
    assert.equal(b.reader.rear.color, 'Blue')
    assert.equal(b.hit.text, 'Check plate')
    assert.equal(b.wanted[0].model, 'Oracle XS')
})

test('reader snapshots replace both cars together, including flags, lock and missing smog', () => {
    const { b, send } = setup('police')
    send('prefs', { readerLimit: 0, readerPos: { x: .4, y: .6 } })
    send('reader', { shown:true, unit:'mph', own:53, limit:0, front:{plate:'ONE',locked:true,speed:65,
        flags:[{kind:'smog',tone:'amber',text:'Smog 640, limit 599'}], smog:{value:640,band:'High',tone:'amber'}},
        rear:{plate:'TWO',speed:46,flags:{},smog:{}} })
    assert.equal(b.reader.front.locked,true)
    assert.equal(b.reader.front.smog.value,640)
    assert.deepEqual(b.reader.rear.flags,[])
    assert.equal(b.reader.rear.smog,null)
    assert.equal(b.hits.length,0)
    send('reader', {shown:true,front:{plate:'TWO'},rear:{plate:'ONE',locked:true,flags:[{kind:'licence',tone:'amber'}]}})
    assert.equal(b.reader.front.smog,null)
    assert.deepEqual(b.reader.front.flags,[])
    assert.equal(b.reader.rear.locked,true)
    send('reader',{shown:true,front:{},rear:[]})
    assert.equal(b.reader.front,null)
    assert.equal(b.reader.rear,null)
    send('reads',Array.from({length:24},(_,i)=>({plate:'CAR'+i})))
    assert.equal(b.reads.length,20)
    assert.equal(b.reads[0].plate,'CAR0')
    send('reader',{shown:false})
    send('reads',{})
    assert.equal(b.reader,null)
    assert.equal(b.reads.length,0)
    send('reader',{shown:true,front:{plate:'NEW'}})
    send('logout',{})
    assert.equal(b.reader,null)
    assert.equal(b.prefs.readerLimit,0)
    assert.deepEqual(b.prefs.readerPos,{x:.4,y:.6})
    send('reader',{shown:true})
    assert.equal(b.reader,null)
})

test('an urgent popup wins the key hint over a previous plate hit and survives an open board',()=>{
    const {b,send}=setup('police')
    send('prefs',{muted:true})
    send('hit',{plate:'ONE',kind:'warrant',text:'Owner has an open warrant'})
    send('popup',{id:13,reason:'panic',hold:'attach',priority:1})
    send('visible',{shown:true,focus:true})
    assert.equal(b.hit,null)
    assert.equal(b.hits[0].kind,'warrant')
    assert.equal(b.popups[0].reason,'panic')
    assert.deepEqual(popupTargets(b), { gps: b.popups[0], hold: b.popups[0] })
    send('call',{id:13,status:'closed'})
    assert.equal(b.popups.length,0)
})

test('a newer hit leaves the GPS call intact and only the consumed hit loses its J hint', () => {
    const { b, send } = setup('police')
    send('prefs', { muted: true })
    send('popup', { id: 12, reason: 'assigned', mine: true, hold: 'decline' })
    send('popup', { id: 13, reason: 'panic', priority: 1, hold: 'attach' })
    for (const hitId of [1, 2]) send('hit', { plate: 'TEST', hitId })
    send('hitClear', { hitId: 1 })
    assert.equal(b.hit.hitId, 2)
    assert.equal(popupTargets(b).gps.id, 13)
    assert.equal(popupTargets(b).hold.hitId, 2)
    send('hitClear', { hitId: 2 })
    assert.equal(b.hit, null)
    assert.equal(b.hits.length, 2)
    assert.equal(popupTargets(b).hold.hold, 'attach')
    send('popupClear', { id: 13 })
    assert.equal(popupTargets(b).hold.hold, 'decline')
    send('hit', { plate: 'SECOND', hitId: 3 })
    send('popupClear', {})
    assert.equal(b.hit, null)
    assert.deepEqual(b.popups, [])
})

test('waiting notices use live call metadata without restarting timers and disappear on response', () => {
    const { b, send } = setup()
    const call = { id: 21, title: 'First title', street: 'Alta', priority: 1, units: {}, vehicle: { plate: 'OLD' } }
    send('popup', { ...call, reason: 'waiting', hold: 'attach', seconds: 12 })
    const expires = b.popups[0].expires
    send('call', { ...call, title: 'Corrected', street: 'Power', vehicle: {} })
    assert.equal(b.popups[0].title, 'Corrected')
    assert.equal(b.popups[0].street, 'Power')
    assert.equal(b.popups[0].vehicle, null)
    assert.equal(b.popups[0].reason, 'waiting')
    assert.equal(b.popups[0].hold, 'attach')
    assert.equal(b.popups[0].expires, expires)
    send('call', { ...call, units: [{ citizenid: 'partner' }] })
    assert.deepEqual(b.popups, [])
    send('popup', { ...call, reason: 'waiting' })
    send('calls', [{ ...call, priority: 2 }])
    assert.deepEqual(b.popups, [])
    send('popup', { ...call, reason: 'waiting' })
    send('call', { ...call, cleared: true })
    send('popup', { ...call, reason: 'waiting', cleared: true })
    send('popup', { ...call, reason: 'waiting', units: [{ citizenid: 'partner' }] })
    assert.deepEqual(popupTargets(b), { gps: null, hold: null })
})

test('snapshots refresh and retire notices, including superseded assignments and cleared backup', () => {
    const { b, send } = setup()
    send('popup', { id: 1, reason: 'assigned', mine: true, hold: 'decline' })
    send('popup', { id: 2, reason: 'backup', backup: 'code3' })
    send('popup', { id: 3, reason: 'handover', handover: { hospital: 'pillbox' } })
    send('calls', [{ id: 1, mine: false }, { id: 2 }, { id: 3, handover: { hospital: 'sandy' } }])
    assert.deepEqual(b.popups.map(p => p.id), [3])
    assert.equal(b.popups[0].handover.hospital, 'sandy')
    send('call', { id: 3 })
    assert.deepEqual(b.popups, [])
})

test('a plate notice expires independently of an urgent call and a broadcast', () => {
    const { b, send } = setup('police')
    send('popup', { id: 9, reason: 'panic', priority: 1, hold: 'attach', seconds: 12 })
    send('hit', { plate: 'NEW' })
    send('broadcast', { text: 'Briefing' })
    expireNotifications(b, b.hit.expires)
    assert.equal(b.hit, null)
    assert.equal(b.popups[0].id, 9)
    assert.equal(b.broadcast.text, 'Briefing')
    expireNotifications(b, b.popups[0].expires)
    assert.equal(b.broadcast, null)
    assert.deepEqual(b.popups, [])
})

test('caller messages normalise Lua lists and read markers belong to one call and session', () => {
    const { b, send } = setup()
    const update = { at: 101, text: 'Use the east gate', seq: 7 }
    send('calls', [{ id: 3, callerUpdates: { 1: { ...update, who: 'caller' } } }, { id: 4, callerUpdates: {} }])
    assert.deepEqual(b.calls.map(c => c.callerUpdates), [[update], []])
    b.seenCallerUpdates = { 3: 7, 4: 5 }
    send('call', { id: 3, callerUpdates: [update, { at: '102', text: 'Behind the loading dock', seq: '8' }] })
    assert.equal(b.calls[0].callerUpdates[1].seq, 8)
    assert.equal(b.seenCallerUpdates[3], 7)
    send('calls', [b.calls[0]])
    assert.deepEqual(b.seenCallerUpdates, { 3: 7 })
    send('call', { id: 3, status: 'closed' })
    assert.deepEqual(b.seenCallerUpdates, {})
    b.seenCallerUpdates[3] = 7
    send('popup', { id: 3 })
    send('me', { citizenid: 'other', service: 'police' })
    assert.deepEqual(b.seenCallerUpdates, {})
    assert.deepEqual(b.popups, [])
    send('logout')
    send('me', { citizenid: 'other', service: 'police' })
    send('calls', [{ id: 3, callerNumber: '555-0000' }])
    send('call', { id: 4, callerNumber: '555-0001' })
    send('popup', { id: 3 })
    send('hit', { plate: 'LATE' })
    assert.equal(b.me, null)
    assert.deepEqual(b.calls, [])
    assert.equal(b.hit, null)
    assert.deepEqual(b.popups, [])
})

test('reply drafts follow the call and recipient across selection, console and snapshot changes', () => {
    const { b, send } = setup()
    const first = { id: 98, callerNumber: '555-0198' }
    const second = { id: 97, callerNumber: '555-0197' }
    send('calls', [first, second])
    select(b, first.id)
    b.replyDrafts[first.id] = { recipient: first.callerNumber, text: 'Keep the gate open' }
    select(b, second.id)
    b.replyDrafts[second.id] = { recipient: second.callerNumber, text: 'Use the bridge' }
    send('console', { shown: true })
    send('call', { ...first, revision: 8 })
    send('calls', [second, first])
    select(b, first.id)
    assert.equal(b.replyDrafts[first.id].text, 'Keep the gate open')
    assert.equal(b.replyDrafts[second.id].text, 'Use the bridge')
    send('call', { ...second, status: 'closed' })
    assert.equal(b.replyDrafts[second.id], undefined)
    assert.equal(b.replyDrafts[first.id].text, 'Keep the gate open')
    send('calls', [])
    assert.deepEqual(b.replyDrafts, {})
})

test('a changed or withheld caller retires the draft on single and full updates', () => {
    for (const action of ['call', 'calls']) {
        for (const update of [{ callerNumber: '555-0199' }, { anonymous: true }, { callerNumber: null }]) {
            const { b, send } = setup()
            const call = { id: 9, callerNumber: '555-0198' }
            send('call', call)
            b.replyDrafts[9] = { recipient: call.callerNumber, text: 'Private reply' }
            const changed = { ...call, ...update }
            send(action, action === 'call' ? changed : [changed])
            assert.deepEqual(b.replyDrafts, {})
        }
    }
})

test('a new character, service or logout clears drafts and notification history', () => {
    for (const [action, data] of [
        ['me', { citizenid: 'other', service: 'dispatch' }],
        ['init', { me: { citizenid: 'me', service: 'ems' } }],
        ['logout'],
    ]) {
        const { b, send } = setup()
        send('call', { id: 9, callerNumber: '555-0198' })
        b.replyDrafts[9] = { recipient: '555-0198', text: 'Private reply' }
        send('broadcast', { from: 'Control', text: 'Shift briefing' })
        b.viewNotices = true
        send(action, data)
        assert.deepEqual(b.replyDrafts, {})
        assert.deepEqual(b.notices, [])
        assert.equal(b.viewNotices, false)
    }
})

test('notification history preserves 50 original messages without reviving expired GPS or hold targets', () => {
    const { b, send } = setup('police')
    for (let i = 1; i <= 50; i++) send('broadcast', { from: 'Control', text: 'Update ' + i })
    send('popup', { id: 42, title: 'Panic', reason: 'panic', hold: 'attach', description: 'East gate' })
    send('hit', { plate: 'TEST', hitId: 7, text: 'Confirm plate' })
    const text = 'Bridge closed. '.repeat(15) + 'Use the west entrance.'
    send('broadcast', { from: 'Control', text })
    b.viewNotices = true
    assert.equal(popupTargets(b).gps.id, 42)
    assert.equal(popupTargets(b).hold.hitId, 7)
    send('call', { id: 42, title: 'Updated', description: 'North gate' })
    expireNotifications(b, Infinity)
    assert.deepEqual(popupTargets(b), { gps: null, hold: null })
    assert.equal(b.notices.length, 50)
    assert.equal(b.notices.at(-1).body, 'Update 4')
    assert.deepEqual(b.notices.slice(0, 3).map(n => n.body), [text, 'Confirm plate', 'East gate'])
    for (const notice of b.notices) assert.deepEqual(Object.keys(notice).sort(), ['at', 'body', 'title'])
})

test('roster availability excludes dispatchers, assigned and unavailable responders', () => {
    const { b, send } = setup()
    send('units', { list: [
        { citizenid: 'me', service: 'dispatch', status: 'available' },
        { citizenid: 'A', service: 'police', status: 'available', calls: [42] },
        { citizenid: 'B', service: 'police', status: 'busy' },
        { citizenid: 'C', service: 'ems', status: 'enroute' },
    ] })
    assert.equal(availableCount(b.units.list), 0)
    send('units', { list: [...b.units.list, { citizenid: 'D', service: 'ems', status: 'available', calls: {} }] })
    assert.equal(availableCount(b.units.list), 1)
    assert.equal(availableCount(b.units.list.filter(u => u.service === 'police')), 0)
})

test('reader labels distinguish missing readings from zero and keep the speed unit together', () => {
    assert.equal(speedLabel(0, 'mph'), '0\u00a0mph')
    assert.equal(speedLabel(52, 'kmh'), '52\u00a0km/h')
    assert.equal(speedLabel(undefined, 'kmh'), '—')
    assert.equal(smogLabel({ value: 0, band: 'Low' }), '0 · Low')
    assert.equal(smogLabel({ value: 78 }), '78')
    assert.equal(smogLabel({}), '—')
})

test('filled action text reaches 4.5:1 across every kit swatch and both MDT amber states', () => {
    function luminance(hex) {
        const rgb = Buffer.from(hex.slice(1), 'hex')
        return [0.2126, 0.7152, 0.0722].reduce((sum, weight, i) => {
            const s = rgb[i] / 255
            return sum + weight * (s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4)
        }, 0)
    }
    for (const bg of [...Object.values(PALETTES).flat(), '#ffbf47', '#ffcb68']) {
        const fg = actionInk(bg)
        const [low, high] = [luminance(bg), luminance(fg)].sort((a, b) => a - b)
        const ratio = (high + 0.05) / (low + 0.05)
        assert.ok(ratio >= 4.5, fg + ' on ' + bg + ' has contrast ' + ratio)
    }
})

test('reader placement ends on loss of focus, visibility, reader, or session', () => {
    for (const [action, data] of [
        ['visible', { shown: true, focus: false }], ['visible', { shown: false }],
        ['reader', { shown: false }], ['prefs', { reader: false }], ['console', { shown: true }],
        ['admin', {}], ['logout'], ['init', { me: { citizenid: 'next', service: 'police' } }],
    ]) {
        const { b, send } = setup('police')
        send('visible', { shown: true, focus: true })
        send('reader', { shown: true })
        assert.equal(b.positionReader, false)
        b.positionReader = true
        send('reader', { shown: true, own: 35 })
        assert.equal(b.positionReader, true)
        send(action, data)
        assert.equal(b.positionReader, false, action)
    }
})

test('settings keep saved zeroes, disabled alerts, lists and radio decimals',()=>{
    const {b,send}=setup()
    send('init',{me:{service:'dispatch'},alertKinds:[{kind:'shots',on:true,cooldown:45},{kind:'reckless',on:false,cooldown:180}]})
    send('admin',{channels:{'1.5':'Command'},smogLimit:0,remindSeconds:0,alerts:{shots:{on:false,cooldown:125}},autoOnScene:false})
    assert.equal(b.admin.smogLimit,0)
    assert.equal(b.admin.remindSeconds,0)
    assert.equal(b.admin.autoOnScene,false)
    assert.equal(b.admin.channels['1.5'],'Command')
    assert.deepEqual(b.admin.alerts.shots,{on:false,cooldown:125})
    assert.deepEqual(b.admin.alerts.reckless,{on:false,cooldown:180})
})

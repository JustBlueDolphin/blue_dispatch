import test from 'node:test'
import assert from 'node:assert/strict'
import { initial, receive, nearest, watch, finishLog } from '../src/lib/messages.js'

function setup(role = 'dispatch') {
    const b = initial()
    const send = (action, data) => receive(b, action, data)
    send('init', { me: { citizenid: 'me', service: role, canAssign: true }, now: 123, prefs: { volume: 0 } })
    return { b, send }
}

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
    b.bedDrafts['p:1:C'] = { text: 'private' }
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
    send('call',{id:13,status:'closed'})
    assert.equal(b.popups.length,0)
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

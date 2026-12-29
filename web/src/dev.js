// Browser-only: fake the Lua side so the board can be previewed with `npm run dev`.
import { dispatch, mockNui } from '$kit'
import { board, choose, createAt } from './lib/store.svelte.js'

const seconds = () => Math.floor(Date.now() / 1000)
const now = seconds()

const STATUSES = {
    police: [
        { value: 'available', label: 'Available', code: '10-8', tone: 'green' },
        { value: 'enroute', label: 'En route', code: '10-76', tone: 'amber' },
        { value: 'onscene', label: 'On scene', code: '10-97', tone: 'blue' },
        { value: 'busy', label: 'Busy', code: '10-6', tone: 'amber' },
        { value: 'out', label: 'Out of service', code: '10-7', tone: 'grey' },
    ],
    ems: [
        { value: 'available', label: 'Available', code: '10-8', tone: 'green' },
        { value: 'enroute', label: 'En route', code: '10-76', tone: 'amber' },
        { value: 'onscene', label: 'On scene', code: '10-97', tone: 'blue' },
        { value: 'busy', label: 'Busy', code: '10-6', tone: 'amber' },
        { value: 'transporting', label: 'Transporting', code: '10-53', tone: 'red' },
        { value: 'hospital', label: 'At hospital', code: '10-54', tone: 'blue' },
        { value: 'out', label: 'Out of service', code: '10-7', tone: 'grey' },
    ],
}

// Mirrors shared/config.lua.
const CODES = {
    '10-99': { label: 'Officer or medic down', service: 'both' },
    911: { label: 'Emergency call', service: 'both' },
    311: { label: 'Non-emergency call', service: 'both' },
    '10-16': { label: 'Vehicle theft', service: 'police' },
    '10-60': { label: 'Stolen vehicle', service: 'police' },
    '10-31': { label: 'Crime in progress', service: 'police' },
    '10-71': { label: 'Shots fired', service: 'police' },
    '10-10': { label: 'Fight', service: 'police' },
    '10-80': { label: 'Pursuit', service: 'police' },
    '10-38': { label: 'Traffic stop', service: 'police' },
    '10-50': { label: 'Traffic collision', service: 'both' },
    '10-98': { label: 'Prison break', service: 'police' },
    '10-52': { label: 'Person down', service: 'ems' },
    '10-47': { label: 'Injured person', service: 'ems' },
    '10-53': { label: 'Patient transfer', service: 'ems' },
}

Object.assign(CODES, {
    '10-54': { label: 'Hospital assistance', service: 'hospital' },
    '10-70': { label: 'Explosion or fire', service: 'police' },
    '10-32': { label: 'Armed person', service: 'police' },
    '10-55': { label: 'Reckless driving', service: 'police' },
    '10-78': { label: 'Backup requested', service: 'both' },
})
STATUSES.hospital = STATUSES.police.map(s => s.value === 'busy' ? { ...s, label: 'With patient' } : s)
const alertKinds = [
    ['shots', 'Shots fired', 45], ['fight', 'Fight', 90], ['explosion', 'Explosion', 60],
    ['crash', 'Serious collision', 180], ['armed', 'Armed person', 120], ['reckless', 'Reckless driving', 180],
].map(([kind, label, cooldown], i) => ({ kind, label, cooldown, on: i < 4 }))
const results = { police: 'arrest citation warning report unfounded gone other', ems: 'treated transported refused unfounded gone other', hospital: 'treated referred gone other' }
const outcomes = Object.fromEntries(Object.entries(results).map(([s, words]) =>
    [s, words.split(' ').map(value => ({ value, label: value[0].toUpperCase() + value.slice(1) }))]))
const hospitals = [
    { id: 'pillbox', label: 'Pillbox Medical', x: 306, y: -595 },
    { id: 'paleto', label: 'Paleto Medical', x: -247, y: 6331 },
    { id: 'jail', label: 'Prison infirmary', x: 1770, y: 2570 },
]
const crew = [
    ['1A-12','Casey Michals','LSPD','enroute',-347,-838,'car',1],
    ['1A-14','Devin Saunders','LSPD','enroute',-347,-838,'car',1],
    ['2B-04','Elias Winchester','BCSO','onscene',715,-1459,'foot',3],
    ['1A-27','Catherine Heath','LSPD','available',-671,-392,'car',1],
    ['M-14','Mira Okafor','EMS','transporting',490,-1008,'car',19],
    ['M-22','Tom Lindqvist','EMS','available',-1317,-947,'car',19],
    ['AIR-1','Reese Walsh','SASP','available',881,-431,'heli',3],
    ['1L-02','Avery Flores','LSPD','available',-79,-289,'bike',1],
    ['M-09','Ben Walker','EMS','available',50,-1533,'car',19],
    ['3B-31','Naomi Cole','BCSO','busy',-995,-1381,'car',1],
    ['D-1','Jo Park','CAD','available',0,0,'foot',1],
    ['H-04','Leah Boyd','MED','busy',306,-595,'foot',19],
    ['1A-16','Max Chen','LSPD','available',1117,-1202,'car',1],
    ['3S-20','Sam Carter','SASP','available',-1446,-482,'car',1],
]
const serviceOf = dept => ({ CAD: 'dispatch', EMS: 'ems', MED: 'hospital' }[dept] || 'police')
const scenarios = [
    ['10-71','Shots fired',1,'Alta St','Pillbox Hill',-206,-1151,{ shared: true, radius: 58, reports: 4, description: 'Several shots heard outside the parking garage. A dark red Sultan left northbound. Plate starts with 24K.', callerNumber: '555-0142' }],
    ['911','Armed robbery at LTD',1,'Grove St','Davis',-49,-1750,{ origin:'911', shared:true, callerNumber:'555-0193',
        description:'Two people behind the counter. One is carrying a handgun.',
        callerUpdates:[{seq:2,at:now-45,text:'They left through the back door.'},{seq:3,at:now-16,text:'One person is hurt inside the store.'}] }],
    ['10-52','Person down',1,'Vespucci Blvd','Mission Row',415,-829,{ service:'ems', transportUnit:'U4', handover: { hospital:'pillbox', label: 'Pillbox Medical', condition:'critical', note:'Chest injury. Prepare a trauma bed.', by:'M-14', at:now-48 } }],
    ['10-50','Two vehicles blocking traffic',2,'Popular St','La Mesa',710,-1450,{ shared:true, description:'One driver trapped in the car. Traffic blocked both ways.', backup:'code2', reports:2 }],
    ['10-60','Stolen vehicle tracked',2,'Cougar Ave','Morningwood',-1307,-724,{ vehicle:{plate:'41XBL672', model:'Schwartzer', colour:'Black', stolen:true}, tracker:true }],
    ['10-47','Cyclist injured',2,'Elgin Ave','Vinewood',145,-145,{service:'ems', shared:true, description:'Caller waiting at the north entrance.'}],
    ['10-10','Fight outside the club',3,'Power St','Downtown',226,-1218,{ reports:2, cleared:true }],
    ['311','Noise complaint',3,'Forum Dr','Strawberry',-620,-1694,{ anonymous:true }],
    ['10-16','Vehicle break-in',3,'San Andreas Ave','Little Seoul',-934,-761,{}],
    ['10-54','Security needed at reception',2,'Elgin Ave','Pillbox Hill',306,-595,{service:'hospital',description:'Visitor refusing to leave the waiting area.'}],
]
const wanted = [
    ['41XBL672','Schwartzer','Black coupe. GPS tracker active.','stolen'],
    ['89JNV210','Sultan','Dark red, last seen near the casino.','bolo'],
    ['11HCP933','Bison','White pickup with a damaged tailgate.','stolen'],
    [null,'Baller','Silver, tinted windows, partial plate 20V.','bolo'],
    ['23SID420','Comet','Blue with white stripes.','bolo'],
].map(([plate,model,text,kind],i) => ({ id:i+1, plate,model,text,kind,by:'1L-02',created:now-1550*(i+1),mdt:kind==='bolo' }))
const hit = { ...wanted[0], hitId:1, street:'Cougar Ave', at:now, ahead:true, x:-1307,y:-724 }
const registry = new Map([
    [hit.plate, { model:hit.model, stolen:true, owner:'Mimi Price', ownerCitizenid:'C14', vin:'1HGCM82633A004352' }],
    ['89JNV210', { model:'Sultan', stolen:false, owner:'Ellis Chen', ownerCitizenid:'C15' }],
    ['89KPR251', { model:'Baller', stolen:false, owner:'Alex Hayes', ownerCitizenid:'C16' }],
    ['11HCP933', { model:'Bison', stolen:true }],
    ['23SID420', { model:'Comet', stolen:false }],
])
const BEDS = {
    hospitals: [
        {
            id: 'pillbox', label: 'Pillbox Medical',
            beds: [
                { index: 1, patient: { citizenid: 'C9', name: 'Connor O’Leary' }, since: now - 900, note: 'GSW, stable' },
                { index: 2, patient: { citizenid: 'C7', name: 'Ava Brandt' }, since: now - 120, note: '' },
                { index: 3, patient: null, since: null, note: '' },
            ],
        },
        { id: 'paleto', label: 'Paleto Medical', beds: [{ index: 1, patient: null }, { index: 2, patient: null }] },
    ],
}

const SETTINGS = {
    revision: 1,
    dispatcherJobs: ['dispatch'],
    producers: { blue_vehiclekeys: ['police'], qbx_ambulancejob: ['hospital'] },
    autoCloseMinutes: 30,
    cooldown: 60,
    channels: { 1: 'Main patrol', 1.5: 'Command', 3: 'Pursuit', 19: 'Medical' },
    popups: true, quietZones: [{label: 'Mission Row range', x: 478, y: -991, radius: 75}],
}


const args = new URLSearchParams(location.search)
const view = args.get('view') || 'police'
const role = args.get('role') || (['reader','reads','hit'].includes(view)?'police':null) || (['police','ems','supervisor','dispatch','hospital'].includes(view) ? view : 'dispatch')
const state = args.get('state') || view
const count = state === 'stress' ? 200 : state === 'busy' ? 30 : state === 'empty' ? 0 : 10
const units = Array.from({ length: state === 'stress' ? 60 : crew.length }, (_, i) => {
    const [callsign,name,dept,status,,,kind,channel] = crew[i % crew.length]
    const group = (i === 1 || i === 3) ? 'U1' : undefined
    const initial = count && group ? 'enroute' : !count && ['transporting','enroute','onscene'].includes(status) ? 'available' : status
    return { citizenid:'U'+i, callsign: i < crew.length ? callsign : '2A-'+i, name, dept, service: serviceOf(dept),
        status: state === 'unavailable' && initial === 'available' ? 'busy' : initial, channel, channel2: i % 3 ? 0 : 1.5,
        vehicle:kind === 'foot' ? 0 : i + 10, calls: i === 0 ? [848] : i === 4 ? [846] : i === 2 ? [845] : group ? [840] : [],
        group, groupLeader: group && i === 1 ? true : undefined }
})
if (state === 'stress') units.forEach((u, i) => {
    if (i >= crew.length) { u.service = i % 4 === 0 ? 'ems' : 'police'; u.status = 'available' }
    u.vehicle = i + 1000
})
if (!count || state === 'stress') {
    units[4].status = 'available'
    units[4].calls = []
}
const self = units[{ police:0, ems:4, dispatch:10, hospital:11, supervisor:7 }[role] ?? 0]
const me = { ...self, admin:true, canAssign:role === 'supervisor' || role === 'dispatch',
    plate:['police','supervisor','dispatch'].includes(role), grade:role === 'supervisor' ? 4 : 1 }
const canSee = (unit, c) => unit.service === 'dispatch' || c.service === unit.service ||
    (unit.service === 'hospital' ? !!c.handover : c.service !== 'hospital' && !!c.shared)
const canEdit = c => me.service === 'dispatch' || me.service === c.service
const assigned = (c, u) => c.units.find(row => row.citizenid === u.citizenid)
const unitFor = id => units.find(u => u.citizenid === id)
const groupOf = u => u.group ? units.filter(row => row.group === u.group) : [u]
const responder = ({citizenid, callsign, name, service}, attached, assignedBy) =>
    ({ citizenid, callsign, name, service, attached, assignedBy })
const calls = Array.from({ length: count }, (_, i) => {
    const [code,title,priority,street,area,x,y,details] = scenarios[i % scenarios.length]
    const id = 848-i
    const attached = units.filter(u => u.calls.includes(id)).map(u => ({
        ...responder(u, now-87-i*84, i === 0 ? 'D-1' : undefined),
        arrived:u.status === 'onscene' ? now-65 : undefined,
    }))
    const c = { id, code,title,priority,street,area,x,y,service:'police',status:'open',created:now-105-i*97,
        reports:1, revision:1, cleared:false, units:attached, primary:attached[0]?.citizenid, ...structuredClone(details) }
    if (!assigned(c, units[4])) { delete c.handover; delete c.transportUnit }
    if (state === 'stress') {
        c.x = (i%16)*165-1300
        c.y = Math.floor(i/16)*150-1800
    } else if (i >= 10) { c.x = (i*1139)%4700-2050; c.y = (i*697)%4200-2400 }
    c.mine = !!assigned(c, self)
    c.canEdit = canEdit(c)
    return c
}).filter(c => canSee(me, c))
const visibleUnits = units.filter(u => role === 'dispatch' || u.service === me.service || u.service === 'dispatch' ||
    (role !== 'hospital' && u.service !== 'hospital'))
const history = calls.slice(0,10).map((call,i) => {
    const c = structuredClone(call)
    for (const unit of c.units) {
        unit.attached -= 6100
        if (unit.arrived) unit.arrived -= 6100
    }
    for (const update of c.callerUpdates ?? []) update.at -= 6100
    if (c.handover) c.handover.at -= 6100
    return { ...c, id:640-i, created:c.created-6100, closed:c.created-5200,
        outcome:outcomes[c.service][i%3].value, closedBy:'1L-02', status:'closed', responseSeconds:54+i*20, outcomeNote:'Scene cleared. No further units needed.' }
})
const logs = new Map()
for (const c of [...calls, ...history]) {
    const rows = [{at:c.created, kind:'created', text:c.title + ' reported on ' + c.street}]
    if (c.reports > 1) rows.push({at:c.created+7, kind:'reported', text:'A second caller confirmed the location.'})
    for (const u of c.units) {
        rows.push({at:u.attached, kind:'assigned', who:u.assignedBy, text:'Assigned ' + u.callsign})
        if (u.arrived) rows.push({at:u.arrived, kind:'arrived', who:u.callsign, text:'On scene'})
    }
    for (const update of c.callerUpdates ?? []) rows.push({...update, kind:'caller'})
    if (c.status === 'closed') rows.push({at:c.closed, kind:'closed', who:c.closedBy, text:c.outcomeNote})
    logs.set(c.id, rows)
    c.logCount = rows.length
}

// Derive the roster and incoming patients from assignments on every push.
function publish() {
    for (const unit of units) {
        unit.calls = calls.filter(c => assigned(c, unit))
            .sort((a,b) => assigned(b, unit).attached - assigned(a, unit).attached || b.id - a.id).map(c => c.id)
    }
    Object.assign(me, self, {group:self.group || false})
    for (const c of calls) c.mine = !!assigned(c, self)
    dispatch('me', structuredClone(me))
    dispatch('units', { counts:Object.fromEntries(['police','ems','dispatch','hospital'].map(s => [s,units.filter(u=>u.service===s).length])), list:structuredClone(visibleUnits) })
    const visible = structuredClone(calls.filter(c => canSee(me, c)))
    if (me.service === 'police') {
        for (const c of visible) {
            if (c.handover) c.handover = { hospital:c.handover.hospital, label:c.handover.label }
        }
    } else {
        const incoming = []
        for (const c of calls) {
            const unit = c.handover && unitFor(c.transportUnit)
            if (!unit || !assigned(c,unit)) continue
            incoming.push({citizenid:unit.citizenid, callsign:unit.callsign, name:unit.name,
                callId:c.id, code:c.code, title:c.title, handover:c.handover})
        }
        incoming.sort((a,b) => a.callId - b.callId)
        dispatch('beds', structuredClone({...BEDS, incoming}))
    }
    dispatch('calls', visible)
    const channels = new Map()
    for (const u of visibleUnits) {
        for (const ch of new Set([u.channel, u.channel2])) if (ch) channels.set(ch, (channels.get(ch) || 0) + 1)
    }
    dispatch('radio', [...channels].sort(([a],[b]) => a-b).map(([channel,count]) => ({channel,count,name:SETTINGS.channels[channel]})))
}
let step = 0
function move() {
    if (!board.shown && !board.console) return
    const positions = {}
    for (const [i, u] of units.entries()) {
        if (u.status === 'out' || ['hospital','dispatch'].includes(u.service)) continue
        if (role === 'hospital' && !calls.some(c => c.handover && c.transportUnit === u.citizenid)) continue
        const [,,,,x,y,kind] = crew[i%crew.length]
        positions[u.citizenid] = [i < 14 ? x + step : (i*163+step)%3000-1500, i < 14 ? y : (i*237)%2800-2100, (i*55+step)%360,kind, +(i<2)]
    }
    dispatch('positions', positions)
    step += 30
}

const ok = {ok:true}
const fail = error => ({ok:false, error})
const duty = () => calls.filter(c => assigned(c,self))
const isDistress = c => ['backup','panic'].includes(c.origin)
const ownDistress = c => isDistress(c) && c.follows === self.citizenid
const ack = data => { publish(); return {...ok, ...data} }
let nextId = 850

function change(c, kind, text) {
    const entry = { at:seconds(), kind, who:self.callsign, text }
    c.updated = entry.at
    c.revision++
    const rows = logs.get(c.id)
    rows.push(entry)
    c.logCount = rows.length
    dispatch('log', { id:c.id, entry })
}
function addCall(fields) {
    const c = { id:++nextId, service:me.service === 'dispatch' ? 'police' : me.service, priority:2,
        created:seconds(), x:25, y:-670, street:'Alta St', ...fields, revision:0, reports:1, cleared:false, units:[], status:'open' }
    c.canEdit = canEdit(c)
    logs.set(c.id, [])
    calls.unshift(c)
    change(c, 'created', c.title)
    return c
}
function restore(unit) {
    if (!unit || !['enroute','onscene','transporting'].includes(unit.status)) return
    const other = calls.filter(c => assigned(c,unit))
        .sort((a,b) => assigned(b,unit).attached - assigned(a,unit).attached || b.id - a.id)
    if (other.some(c => c.transportUnit === unit.citizenid && c.handover)) unit.status = 'transporting'
    else unit.status = !other.length ? 'available' : assigned(other[0],unit).arrived ? 'onscene' : 'enroute'
}
function attach(c, members, by) {
    const added = members.filter(u => !assigned(c,u))
    if (!added.length) return
    for (const unit of added) {
        c.units.push(responder(unit, seconds(), by))
        c.primary ??= unit.citizenid
        if (unit.status !== 'transporting') unit.status = 'enroute'
    }
    change(c, by ? 'assigned' : 'attached', 'Assigned ' + added.map(u => u.callsign).join(', '))
}
function detach(c, members, decline = false) {
    const removed = members.filter(u => assigned(c,u))
    if (!removed.length) return
    c.units = c.units.filter(u => !removed.some(m => m.citizenid === u.citizenid))
    if (removed.some(u => u.citizenid === c.primary)) c.primary = c.units[0]?.citizenid
    if (removed.some(u => u.citizenid === c.follows)) delete c.follows
    removed.forEach(restore)
    change(c, decline ? 'declined' : 'detached', 'Detached ' + removed.map(u => u.callsign).join(', '))
}
function cancelTransport(c, complete = false) {
    const driver = unitFor(c.transportUnit)
    delete c.handover
    delete c.transportUnit
    detach(c, units.filter(u => !canSee(u,c)))
    restore(driver)
    change(c, 'handover', complete ? 'Transport completed' : 'Transport cancelled')
}
function leaveGroup() {
    const left = groupOf(self).filter(u => u !== self)
    self.group = self.groupLeader = undefined
    const leader = left.length > 1 && (left.find(u => u.groupLeader) || left[0])
    for (const u of left) {
        u.group = leader?.citizenid
        u.groupLeader = u === leader
    }
}
function closeCall(c, outcome = 'other', text = '') {
    Object.assign(c, {status:'closed', closed:seconds(), closedBy:me.callsign, outcome, outcomeNote:text, tracker:false})
    delete c.follows
    calls.splice(calls.indexOf(c),1)
    for (const row of c.units) restore(unitFor(row.citizenid))
    change(c, 'closed', outcome + (text ? ' - ' + text : ''))
    history.unshift(c)
}
function merge(c, into) {
    if (!me.canAssign || !into?.canEdit || into === c || into.service !== c.service) return fail('Cannot merge these calls')
    if (c.tracker || into.tracker) return fail('Stop tracking before merging vehicle incidents')
    if (isDistress(c) || isDistress(into)) return fail('Resolve the standalone distress request separately')
    if (c.handover && into.handover) return fail('Two transports need separate calls')
    const extra = c.units.filter(u => !assigned(into,u))
    if (into.units.length + extra.length > 32) return fail('Too many units')
    into.units.push(...structuredClone(extra))
    for (const row of c.units) {
        const saved = assigned(into,row)
        saved.attached = Math.min(row.attached,saved.attached)
        if (row.arrived) saved.arrived = Math.min(saved.arrived ?? row.arrived,row.arrived)
    }
    into.primary ??= c.primary
    into.shared ||= c.shared
    if (c.handover) Object.assign(into,{handover:c.handover,transportUnit:c.transportUnit})
    if (c.backup || into.backup) into.basePriority = Math.min(c.basePriority ?? c.priority,into.basePriority ?? into.priority)
    if (c.backup && into.backup !== 'code3') into.backup = c.backup
    into.cleared = !into.backup && !!c.cleared && !!into.cleared
    into.reports += c.reports
    into.created = Math.min(c.created,into.created)
    into.priority = Math.min(c.priority,into.priority)
    for (const update of c.callerUpdates || []) {
        change(into, 'caller', update.text)
        into.callerUpdates = [...(into.callerUpdates || []), { ...update, seq: into.logCount }].slice(-12)
    }
    change(into,'merged','Merged #' + c.id + ' - ' + c.title)
    closeCall(c,'other','Merged into #' + into.id)
    return ack({id:into.id})
}

function backup(c, level) {
    const labels = {code2:'Backup Code 2', code3:'Backup Code 3', ems:'Medic needed', police:'Police needed', clear:'Code 4 - enough units'}
    const title = labels[level]
    if (!title) return fail('Choose a backup level')
    if (!c) {
        const own = calls.filter(ownDistress)
        const options = level === 'clear' && own.length ? own : calls.filter(row => row.mine || ownDistress(row))
        if (options.length > 1) return fail('You have several calls. Choose a specific call')
        c = options[0]
    }
    if (c && !c.mine && !me.canAssign && !ownDistress(c)) return fail('Join the call first')
    if (level === 'clear') {
        if (!c) return fail('No active call')
        if (isDistress(c) && c.handover) return fail('Finish the patient transport before closing this call')
        delete c.backup
        if (isDistress(c)) closeCall(c,'other',title)
        else {
            c.priority = c.basePriority ?? c.priority
            delete c.basePriority
            c.cleared = true
            change(c,'clear',title)
        }
        return ack({id:c.id, level})
    }
    const code = level === 'code2' ? 'code2' : 'code3'
    const priority = code === 'code2' ? 2 : 1
    const shared = ['police','ems'].includes(level)
    if (!c) {
        c = addCall({ code:'10-78', origin:'backup', title:title+' - '+me.callsign, shared, priority,
            backup:code, follows:me.citizenid, ...(shared && me.service === 'hospital' ? {service:level} : {}) })
    } else {
        if (code === 'code2' && (c.backup === 'code3' || c.origin === 'panic')) return fail('Clear Code 3 before requesting Code 2')
        if (shared && c.service === 'hospital') return fail('Use panic to call street units to the hospital')
        if (shared && c.service !== level) c.shared = true
        if (!isDistress(c)) c.basePriority ??= c.priority
        c.priority = Math.min(priority,c.priority)
        c.backup = code
        c.cleared = false
        change(c,'backup',title)
    }
    return ack({id:c.id, level:code})
}
function transport(c,d) {
    if (me.service !== 'ems') return fail('EMS only')
    if (d.cancel || d.complete) {
        if (!c?.handover || c.transportUnit !== me.citizenid) return fail('You are not transporting on this call')
        cancelTransport(c,d.complete)
        return ack({id:c.id})
    }
    if (!c && duty().length > 1) return fail('You have several calls. Choose a specific call')
    c ??= duty()[0]
    const h = hospitals.find(row => row.id === d.hospital)
    if (!h || !['stable','serious','critical'].includes(d.condition)) return fail('Choose a hospital and condition')
    if (c && !c.mine) return fail('Join the call first')
    const previous = calls.find(row => row !== c && row.transportUnit === me.citizenid && row.handover)
    if (previous) return fail('Finish the transport on #' + previous.id + ' first')
    if (c?.handover && c.transportUnit !== me.citizenid) return fail('Another unit is transporting')
    if (!c) {
        c = addCall({code:'10-53', title:'Patient transfer'})
        attach(c,[self])
    }
    c.transportUnit = me.citizenid
    c.handover = { hospital:h.id, label:h.label, condition:d.condition, note:d.note ?? c.handover?.note ?? '', by:me.callsign, at:seconds() }
    self.status = 'transporting'
    change(c,'handover',h.label+' - '+d.condition)
    return ack({id:c.id})
}

const needsCall = new Set(['callLog','reply','note','share','attach','decline','edit','closeCall','merge'])
let conflict = state === 'conflict'
SETTINGS.needsRepair = state === 'repair'
for (const name of ['ready','focus','gps','openMdt','locate','adminClose','reply','bedNote','broadcast','panic','hitCall','adminSave',
    'adminOpen','openConsole','closeConsole','plate','quietHere','callLog','history','stats','callInfo','create','edit','closeCall',
    'reopen','merge','prefs','joinRadio','status','note','share','backup','attach','decline','transport','joinGroup','leaveGroup']) {
    mockNui(name, async (d={}) => {
        if (state === 'refused' && ['attach','joinRadio','note'].includes(name)) return fail('Unit unavailable. Choose another unit.')
        if (state === 'slow' && ['callLog','history','stats'].includes(name)) await new Promise(r => setTimeout(r,12000))
        if (state === 'slow' && name === 'attach') await new Promise(r => setTimeout(r,2600))
        const c = calls.find(c => c.id === d.id)
        if ((needsCall.has(name) || (d.id != null && ['backup','transport'].includes(name))) && !c) return fail('That call is gone')
        if (d.revision != null && name !== 'adminSave' && d.revision !== c?.revision) return fail('Call changed, open it again')
        if (['share','edit','closeCall','merge'].includes(name) && !c.canEdit) return fail('Only its own service can edit the call')
        switch (name) {
            case 'adminOpen': dispatch('admin',structuredClone(SETTINGS)); return ok
            case 'adminSave': {
                if (conflict) {
                    conflict = false
                    SETTINGS.revision++
                    SETTINGS.cooldown += 10
                }
                if (d.revision !== SETTINGS.revision) return {
                    ...fail('Dispatch settings changed. Review the latest version before saving.'),
                    conflict:true, current:structuredClone(SETTINGS),
                }
                if (SETTINGS.needsRepair && !d.repair) return fail('Confirm settings replacement first')
                Object.assign(SETTINGS, JSON.parse(JSON.stringify(d)), {revision:SETTINGS.revision+1, needsRepair:false, repair:false})
                updateReader()
                return ack({revision:SETTINGS.revision})
            }
            case 'openConsole': dispatch('console',{shown:true}); move(); return ok
            case 'closeConsole': dispatch('console',{shown:false}); return ok
            case 'focus': dispatch('visible',{shown:board.shown,focus:!!d.on}); return ok
            case 'plate': {
                if (!me.plate) return fail('Police and dispatch only')
                const plate = (d.plate ?? hit.plate).trim().toUpperCase()
                if (!plate) return fail('Type a plate')
                return state === 'registry-offline' ? {...ok,plate,unavailable:true} : {...ok,plate,...registry.get(plate)}
            }
            case 'hitCall': {
                const match = board.hits.find(h => h.plate === d.plate && seconds() - h.at < 180)
                if (!match) return fail('No recent hit on that plate')
                const previous = calls.find(row => row.origin === 'reader' && row.vehicle?.plate === d.plate && seconds()-row.created < 180)
                if (previous) return {...ok,id:previous.id}
                const stolen = match.kind === 'stolen'
                const title = stolen ? 'Stolen vehicle' : match.kind === 'bolo' ? 'Wanted vehicle' : 'Plate alert'
                const row = addCall({service:'police',code:stolen?'10-60':'10-38', origin:'reader', title:title+' - '+match.plate,
                    description:match.text, x:match.x, y:match.y, street:match.street, vehicle:{plate:match.plate, model:match.model, stolen}})
                return ack({id:row.id})
            }
            case 'quietHere': return {...ok,x:-215,y:-1053}
            case 'bedNote': {
                const bed = BEDS.hospitals.find(h => h.id === d.hospital)?.beds.find(b => b.index === d.index)
                if (!bed?.patient || d.patient !== bed.patient.citizenid) return fail('Patient changed. Check the bed again')
                if (d.note.includes('fail')) return fail('Too many notes, wait a moment')
                bed.note = d.note.trim()
                setTimeout(publish, 0)
                return {...ok,note:bed.note}
            }
            case 'callLog': return {...ok,log:structuredClone(logs.get(c.id))}
            case 'history': {
                const rows = history.filter(r => (!d.text || JSON.stringify(r).toLowerCase().includes(d.text.toLowerCase())) &&
                    (!d.service || r.service===d.service) && (!d.code || r.code===d.code) && (!d.mine || r.mine) &&
                    (!d.days || r.closed >= seconds()-86400*d.days))
                const start = ((d.page || 1)-1)*25
                return {...ok,rows:structuredClone(rows.slice(start,start+25)),more:rows.length>start+25}
            }
            case 'callInfo': {
                const call = history.find(h=>h.id===d.id)
                return call ? structuredClone({...ok,call,log:logs.get(call.id)}) : fail('No such call')
            }
            case 'stats': return {...ok,calls:count ? d.days*37 : 0,open:calls.length,avgResponse:83,
                perCode:[...new Set(calls.map(a=>a.code))].slice(0,8).map((code,i)=>({code,label:CODES[code]?.label,n:Math.max(1,9-i)*d.days})),
                perUnit:visibleUnits.map((u,i)=>({...u,calls:Math.max(0,14-i)*d.days,avgResponse:64+i*8}))}
            case 'status': {
                if (!STATUSES[self.service === 'dispatch' ? 'police' : self.service].some(s => s.value === d.value)) return fail('Unknown status')
                self.status = d.value
                if (d.value === 'out') {
                    for (const row of duty()) {
                        if (row.transportUnit === self.citizenid) cancelTransport(row)
                        detach(row,[self])
                    }
                }
                if (d.value === 'onscene') {
                    const row = calls.find(row => row.id === self.calls[0])
                    const unit = row && assigned(row,self)
                    if (unit && !unit.arrived) {
                        unit.arrived = seconds()
                        change(row,'arrived','On scene')
                    }
                }
                move()
                break
            }
            case 'joinRadio':
                if (state === 'pma' && d.slot !== 1) return fail('Dual radio slots require mm_radio')
                self[d.slot===1?'channel':'channel2']=d.channel
                break
            case 'prefs': dispatch('prefs',d); updateReader(); return ok
            case 'broadcast': dispatch('broadcast',{from:me.callsign,at:seconds(),text:d.text}); return ok
            case 'note': change(c,'note',d.text); break
            case 'reply':
                if (!c.callerNumber || c.anonymous) return fail('The caller has no phone number')
                change(c,'note','To caller - '+d.message)
                break
            case 'share':
                if (c.service === 'hospital') return fail('Cannot share this call')
                if (!d.share && c.service === 'police' && c.handover) return fail('Finish the patient transport before ending sharing')
                c.shared = d.share
                detach(c,units.filter(u=>!canSee(u,c)))
                change(c,'shared',d.share ? 'Shared with police and EMS' : 'Sharing stopped')
                break
            case 'panic': {
                const previous = calls.find(row => row.origin === 'panic' && ownDistress(row))
                const row = previous ?? addCall({service:me.service === 'ems' ? 'ems' : 'police', code:'10-99', priority:1, shared:true,
                    origin:'panic', follows:me.citizenid, title:'Panic - '+me.callsign})
                return ack({id:row.id})
            }
            case 'backup': return backup(c,d.level)
            case 'transport': return transport(c,d)
            case 'attach':
            case 'decline': {
                const decline = name === 'decline'
                const target = decline || !d.citizenid ? self : unitFor(d.citizenid)
                if (!target || !visibleUnits.includes(target) || !canSee(target,c)) return fail('That unit is unavailable')
                if (decline && !assigned(c,self)?.assignedBy) return fail('No assignment to decline')
                if (!me.canAssign && (target !== self || d.scope === 'individual')) return fail('Only supervisors and dispatch can assign units')
                const members = decline || d.scope === 'individual' ? [target] : groupOf(target)
                if (d.detach || decline) {
                    if (!members.some(u => assigned(c,u))) return fail('Unit is not assigned')
                    if (members.some(u => u.citizenid === c.transportUnit)) return fail('Finish the patient transport first')
                    detach(c,members,decline)
                } else {
                    if (target.status === 'out') return fail('Unit unavailable')
                    const eligible = [target,...members.filter(u=>u !== target && u.status !== 'out' && canSee(u,c))]
                    if (c.units.length + eligible.filter(u => !assigned(c,u)).length > 32) return fail('Not enough space on call #' + c.id)
                    attach(c,eligible,target === self ? undefined : me.callsign)
                }
                break
            }
            case 'joinGroup': {
                const target = unitFor(d.citizenid)
                if (!target || target === self || target.service !== me.service || !['ems','police'].includes(me.service)) return fail('Unit is not available to join')
                if (self.group && self.group === target.group) return ok
                const members = groupOf(target)
                if (members.length >= 4) return fail('That unit group is full')
                const pending = self.status === 'out' ? [] : calls.filter(row => !row.mine && members.some(u => assigned(row,u)))
                if (pending.some(row => row.units.length >= 32)) return fail('Not enough space on call')
                if (self.group) leaveGroup()
                if (!target.group) { target.group = target.citizenid; target.groupLeader = true }
                self.group = target.group
                for (const row of pending) attach(row,[self])
                break
            }
            case 'leaveGroup':
                if (!self.group) return fail('You are not in a patrol group')
                leaveGroup()
                break
            case 'edit': {
                const required = c.origin === 'panic' || c.backup === 'code3' ? 1 : c.backup === 'code2' ? 2 : 3
                if (d.priority > required) return fail('Clear backup before lowering priority')
                if (d.place || d.x != null || d.y != null) {
                    if (!me.canAssign || c.follows || c.tracker || !Number.isFinite(d.x) || !Number.isFinite(d.y)) return fail('Cannot move this call there')
                    Object.assign(c,{x:d.x,y:d.y,street:'Map location',radius:null})
                }
                if (d.priority < c.priority) {
                    c.cleared = false
                    if (c.backup && !isDistress(c)) c.basePriority = d.priority
                }
                for (const field of ['title','description','priority']) if (d[field] != null) c[field] = d[field]
                change(c,'edited','Updated incident details')
                break
            }
            case 'closeCall':
                if (c.handover) return fail('The transporting medic must finish the handover first')
                closeCall(c,d.outcome || 'other',d.text)
                break
            case 'merge': return merge(c,calls.find(row => row.id === d.into))
            case 'reopen': {
                const row = history.find(h=>h.id===d.id)
                if (!row?.canEdit) return fail('Cannot reopen this call')
                history.splice(history.indexOf(row),1)
                Object.assign(row, {status:'open', units:[], mine:false, cleared:false, priority:row.basePriority ?? row.priority})
                for (const k of ['closed','closedBy','outcome','outcomeNote','primary','handover','transportUnit','backup','basePriority','bed','follows','tracker']) delete row[k]
                calls.unshift(row)
                change(row,'reopened','Call reopened')
                return ack({id:row.id})
            }
            case 'create': {
                const service = me.service === 'dispatch' ? d.service : me.service
                if (!CODES[d.code] || !['both',service].includes(CODES[d.code].service)) return fail('Pick a code for this service')
                const spot = d.place === 'map' ? {x:d.x,y:d.y,street:'Map location'} : d.place === 'waypoint' ? {x:722,y:-918,street:'Waypoint'} : {}
                const row = addCall({service, code:d.code, title:d.title, description:d.description, priority:+d.priority, ...spot})
                return ack({id:row.id})
            }
            default: return ok
        }
        return ack()
    })
}

let reader
function updateReader() {
    if (!reader) return
    const shown = board.prefs.reader && SETTINGS.plateReader !== false
    dispatch('reader', {...reader, shown, limit:board.prefs.readerLimit})
}
mockNui('getConfig', () => ({primaryColor:'blue',primaryShade:8}))
export function load() {
    if (args.has('capture')) {
        const style=document.createElement('style')
        style.textContent='*,*::before,*::after{animation:none!important;transition:none!important}'
        document.head.append(style)
    }
    dispatch('init',{me:{...me},now,statuses:STATUSES,codes:CODES,hospitals,alertKinds,outcomes,prefs:{volume:65,reader:true,route:true,muted:false}})
    publish()
    if (me.plate) {
        const stale = state === 'stale' ? {bolo:now-240} : {}
        dispatch('wanted',wanted.map(w => ({...w,stale:!!stale[w.kind]})))
        dispatch('wantedStatus',stale)
    }
    const consoleView = ['console','history','numbers','wanted','busy','stress','unavailable','refused','slow'].includes(view)
    dispatch('visible',{shown:!consoleView && !['hidden','popup','admin','hit','reader'].includes(view),focus:state!=='drive'})
    if (consoleView) dispatch('console',{shown:true})
    move()
    if (view === 'admin') dispatch('admin',structuredClone(SETTINGS))
    if (state==='backup-popup') dispatch('popup',{...calls[3],priority:1,backup:'code3',hold:'attach',reason:'backup',seconds:12})
    if (['history','wanted','numbers'].includes(view)) board.tab=view
    if (args.has('side')) board.side=args.get('side')
    if (view === 'hit' || view==='reads') dispatch('hit', state==='warrant'?{...hit,kind:'warrant',text:'Owner has an open warrant'}:state==='licence'?{...hit,kind:'licence',text:'Owner has no driver licence'}:hit)
    if (view === 'police' || view==='reader' || view==='reads' || args.has('reader')) {
        const metric = args.get('unit') === 'kmh'
        dispatch('prefs',{readerLimit:metric ? 105 : 65})
        reader = {unit:metric ? 'kmh' : 'mph',own:metric ? 87 : 54,
            front:{plate:'41XBL672',model:'Schwartzer',color:'Black',at:now-14,speed:metric ? 132 : 82,locked:true,smog:{value:640,band:'High',tone:'amber'},
                flags:[{kind:'stolen',text:'Reported stolen — Tracker Pinging',tone:'red'},{kind:'smog',text:'Smog 640, limit 599',tone:'amber'}]},
            rear:{plate:'89KPR251',model:'Baller',color:'Silver',at:now-32,speed:metric ? 76 : 47,locked:false,smog:{value:200,band:'Clean',tone:'green'},flags:{}},
            ...(args.has('held')?{held:true,rear:null}:{})}
        updateReader()
        dispatch('reads',Array.from({length:20},(_,i)=>({plate:i?'8'+i+'KPR25':'41XBL672',ahead:i%2===0,at:now-i*22,model:['Schwartzer','Baller','Sultan','Bison'][i%4],tone:i===0?'red':i===3?'amber':null})))
        if(view==='reads') board.side='plate'
        if(args.has('outer')) document.querySelector('main').style.background='transparent'
    }
    if (state==='handover') dispatch('popup',{...calls.find(c=>c.handover),reason:'handover',seconds:12, distance:440})
    if (state==='broadcast') dispatch('broadcast',{at:now,from:'D-1',text:'Northbound lanes closed on Alta St. Use Power St.'})
    if (state === 'panic' || view === 'popup') {
        for(const [i,reason] of ['waiting','assigned','panic'].entries()) dispatch('popup',{...calls[i],reason,seconds:20,
            ...(i===2?{title:'Officer down · 1A-27',code:'10-99',priority:1,handover:null}:{}),hold:i===1?'decline':'attach'})
    }
    if (['close','merge','edit'].includes(state)) choose(calls.find(c=>c.canEdit)?.id)
    if (state === 'backup') choose(calls.find(c=>c.mine || me.canAssign)?.id)
    if (['reply','caller'].includes(state)) choose(calls.find(c=>c.callerUpdates)?.id)
    if (state === 'new') createAt()
    if (state === 'prefs') board.personal=true
    if (['console','unavailable','slow','refused','detail','timeline','transport'].includes(state)) choose((state==='transport' || role==='ems'?calls.find(c=>c.mine):calls[0])?.id)
    if (args.has('stale') && board.selected) {
        const selected = board.selected
        setTimeout(() => {
            const c = calls.find(row => row.id === selected)
            if (!c || board.selected !== selected) return
            change(c,'note','Second crew is approaching from the east.')
            publish()
        }, 1500)
    }
    if (state === 'stress') {
        const timer = setInterval(() => {
            if (!board.console || board.tab !== 'live' || document.hidden) return clearInterval(timer)
            move()
        }, 2000)
    }
}

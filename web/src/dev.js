// Browser-only: fake the Lua side so the board can be previewed with `npm run dev`.
import { dispatch, mockNui } from '$kit'
import { board, choose, createAt } from './lib/store.svelte.js'

const now = Math.floor(Date.now() / 1000)

const STATUSES = {
    police: [
        { value: 'available', label: 'Available', code: '10-8', tone: 'green' },
        { value: 'enroute', label: 'En route', code: '10-76', tone: 'amber' },
        { value: 'onscene', label: 'On scene', code: '10-97', tone: 'blue' },
        { value: 'busy', label: 'Busy', code: '10-6', tone: 'amber' },
        { value: 'out', label: 'Out of service', code: '10-7', tone: 'grey' },
    ],
    ems: [
        { value: 'available', label: 'Available', tone: 'green' },
        { value: 'enroute', label: 'En route', tone: 'amber' },
        { value: 'onscene', label: 'On scene', tone: 'blue' },
        { value: 'transporting', label: 'Transporting', tone: 'red' },
        { value: 'hospital', label: 'At hospital', tone: 'blue' },
        { value: 'out', label: 'Out of service', tone: 'grey' },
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
    ['911','Armed robbery at LTD',1,'Grove St','Davis',-49,-1750,{ callerNumber: '555-0193',description: 'Two people behind the counter. One is carrying a handgun.' }],
    ['10-52','Person down',1,'Vespucci Blvd','Mission Row',415,-829,{ service: 'ems', handover: { hospital:'pillbox', label: 'Pillbox Medical', condition:'critical', note:'Chest injury. Prepare a trauma bed.', by:'M-14', at:now-48 } }],
    ['10-50','Two vehicles blocking traffic',2,'Popular St','La Mesa',710,-1450,{ shared:true, description:'One driver trapped in the car. Traffic blocked both ways.', backup:'code2', reports:2 }],
    ['10-60','Stolen vehicle tracked',2,'Cougar Ave','Morningwood',-1307,-724,{ vehicle:{plate:'41XBL672', model:'Schwartzer', colour:'Black', stolen:true}, tracker:true }],
    ['10-47','Cyclist injured',2,'Elgin Ave','Vinewood',145,-145,{service:'ems', shared:true, description:'Caller waiting at the north entrance.'}],
    ['10-10','Fight outside the club',3,'Power St','Downtown',226,-1218,{ reports:2 }],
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
const hit = { ...wanted[0], street:'Cougar Ave', at:now, ahead:true, x:-1307,y:-724 }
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
    incoming: [{ citizenid: 'U4', callsign: 'M-14', name: 'Mira Okafor', callId: 846, code: '10-52', title: 'Person down' }],
}

const SETTINGS = {
    dispatcherJobs: ['dispatch'],
    producers: { blue_vehiclekeys: ['police'], qbx_ambulancejob: ['ems'] },
    autoCloseMinutes: 30,
    cooldown: 60,
    channels: { 1: 'Main patrol', 3: 'Pursuit', 19: 'Medical' },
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
    return { citizenid:'U'+i, callsign: i < crew.length ? callsign : '2A-'+i, name, dept, service: serviceOf(dept),
        status: state === 'unavailable' && status === 'available' ? 'busy' : status, channel, channel2: i % 3 ? 0 : 1.5,
        vehicle:kind === 'foot' ? 0 : i + 10, calls: i === 0 ? [848] : i === 4 ? [846] : i === 2 ? [845] : [],
        group, groupLeader: group && i === 1 ? true : undefined }
})
if (state==='stress') units.forEach((u,i)=>{u.service=i%4===0?'ems':'police';u.vehicle=i+1000})
const me = { ...units[{police:0,ems:4,dispatch:10,hospital:11,supervisor:7}[role] ?? 0], admin:true,
    canAssign: role === 'supervisor' || role === 'dispatch', plate:['police','supervisor','dispatch'].includes(role), grade: role === 'supervisor' ? 4 : 1 }
const calls = Array.from({ length: count }, (_, i) => {
    const [code,title,priority,street,area,x,y,details] = scenarios[i % scenarios.length]
    const id = 848-i
    const attached = units.filter(u => u.calls.includes(id)).map(u => ({ ...u, attached:now-87-i*84, arrived:u.status === 'onscene' ? now-65 : undefined }))
    const c = { id, code,title,priority,street,area,x,y,service:'police',status:'open',created:now-105-i*97,reports:1,
        units:attached, primary:attached[0]?.citizenid, mine:me.calls.includes(id), logCount:4,...details }
    if (state==='stress') {
        c.x = (i%16)*165-1300
        c.y = Math.floor(i/16)*150-1800
        c.handover=undefined
    } else if (i >= 10) { c.x = (i*1139)%4700-2050; c.y = (i*697)%4200-2400 }
    c.canEdit = c.service === me.service || me.service === 'dispatch'
    return c
}).filter(c => role === 'hospital' ? c.handover || c.service === 'hospital' : role === 'dispatch' || c.service === me.service || c.shared)
const visibleUnits = units.filter(u => role === 'dispatch' || u.service === me.service || u.service === 'dispatch' ||
    (role !== 'hospital' && u.service !== 'hospital'))
const trace = c => [
    {at:c.created, kind:'created',text:c.title + ' reported on ' + c.street},
    {at:c.created+7, kind:'reported',text:'A second caller confirmed the location.'},
    {at:c.created+18, kind:'assigned',who:'D-1',text:'Assigned 1A-12 and 1A-14'},
    {at:c.created+59, kind:'note',who:'1A-12',text:'Approaching from the south. Keep the north exit clear.'},
]
const history = calls.slice(0,10).map((c,i) => ({...c, id:740-i, created:c.created-6100, closed:c.created-5200,
    outcome:outcomes[c.service][i%3].value, closedBy:'1L-02', status:'closed', responseSeconds:54+i*20, outcomeNote:'Scene cleared. No further units needed.' }))
function publish() {
    dispatch('units', { counts:Object.fromEntries(['police','ems','dispatch','hospital'].map(s => [s,units.filter(u=>u.service===s).length])), list:structuredClone(visibleUnits) })
    dispatch('calls', structuredClone(calls))
}
let step = 0
function move() {
    if (!board.shown && !board.console) return
    const positions = {}
    for (const [i, u] of units.entries()) {
        if (role==='hospital' && i===4) {positions[u.citizenid]=[490,-1008,0,'car',1];continue}
        if (count !== 200 && (!visibleUnits.includes(u) || ['hospital','dispatch'].includes(u.service))) continue
        const [,,,,x,y,kind] = crew[i%crew.length]
        positions[u.citizenid] = [i < 14 ? x + step : (i*163+step)%3000-1500, i < 14 ? y : (i*237)%2800-2100, (i*55+step)%360,kind, +(i<2)]
    }
    dispatch('positions', positions)
    step += 30
}

const ok = {ok:true}
const log = (id, text, kind = 'note') => dispatch('log', { id, entry:{ at:Math.floor(Date.now()/1000),kind,who:me.callsign,text } })
for (const name of ['ready','focus','gps','openMdt','locate','adminClose','reply','bedNote','broadcast','panic','hitCall','adminSave',
    'adminOpen','openConsole','closeConsole','plate','quietHere','callLog','history','stats','callInfo','create','edit','closeCall',
    'reopen','merge','prefs','joinRadio','status','note','share','backup','attach','decline','transport','joinGroup','leaveGroup']) {
    mockNui(name, async (d={}) => {
        const c = calls.find(c=>c.id===d.id)
        if (state === 'refused' && ['attach','joinRadio','note'].includes(name)) return {ok:false,error:'Unit unavailable. Choose another unit.'}
        if (state === 'slow' && ['callLog','history','stats'].includes(name)) await new Promise(r => setTimeout(r,12000))
        if (state === 'slow' && name === 'attach') await new Promise(r => setTimeout(r,2600))
        switch (name) {
            case 'adminOpen': dispatch('admin',SETTINGS); break
            case 'adminSave': Object.assign(SETTINGS,structuredClone(JSON.parse(JSON.stringify(d)))); break
            case 'openConsole': dispatch('console',{shown:true}); move(); break
            case 'closeConsole': dispatch('console',{shown:false}); break
            case 'plate': return {...ok,...hit,plate:d.plate || hit.plate,stolen:true,owner:'Mimi Price'}
            case 'quietHere': return {...ok,x:-215,y:-1053}
            case 'bedNote': if (d.note.includes('fail')) return {ok:false,error:'Too many notes, wait a moment'}; break
            case 'callLog': return {...ok,log:c ? trace(c) : {}}
            case 'history': return {...ok,rows:history.filter(r => (!d.text || JSON.stringify(r).toLowerCase().includes(d.text.toLowerCase())) && (!d.service || r.service===d.service) && (!d.code || r.code===d.code) && (!d.mine || r.mine)),more:false}
            case 'callInfo': { const call = history.find(h=>h.id===d.id); return {...ok,call,log:trace(call)} }
            case 'stats': return {...ok,calls:count ? d.days*37 : 0,open:calls.length,avgResponse:83,perCode:calls.slice(0,8).map((a,i)=>({code:a.code,label:CODES[a.code].label,n:Math.max(1,9-i)*d.days})),perUnit:visibleUnits.map((u,i)=>({...u,calls:(14-i)*d.days,avgResponse:64+i*8}))}
            case 'status': me.status=d.value; Object.assign(units.find(u=>u.citizenid===me.citizenid),{status:d.value}); dispatch('me',{...me}); publish(); break
            case 'joinRadio': me[d.slot===1?'channel':'channel2']=d.channel; dispatch('me',{...me}); break
            case 'prefs': dispatch('prefs',d); break
            case 'broadcast': dispatch('broadcast',{from:me.callsign,at:now,text:d.text}); break
            case 'note': log(d.id,d.text); break
            case 'share': c.shared=d.share; break
            case 'backup': if (c) c.backup=d.level==='clear'?null:d.level; break
            case 'transport': if (c) c.handover={...d,label:hospitals.find(h=>h.id===d.hospital)?.label}; else if(d.cancel) calls.forEach(row=>delete row.handover); publish(); break
            case 'attach':
            case 'decline': {
                const selfAction = !d.citizenid || d.citizenid === me.citizenid
                const id = d.citizenid || me.citizenid
                const remove = d.detach || name === 'decline'
                const targetUnit = units.find(u => u.citizenid === id)
                const memberIds = (remove && !selfAction) || name === 'decline' || !targetUnit?.group
                    ? [id]
                    : units.filter(u => u.group === targetUnit.group).map(u => u.citizenid)
                for (const mid of memberIds) {
                    const mu = units.find(u => u.citizenid === mid)
                    c.units = c.units.filter(u => u.citizenid !== mid)
                    if (!remove && mu) {
                        c.units.push({ ...mu, attached: now })
                        if (!mu.calls.includes(c.id)) mu.calls.push(c.id)
                    } else if (mu) {
                        mu.calls = mu.calls.filter(cid => cid !== c.id)
                    }
                    if (mid === me.citizenid) c.mine = !remove
                }
                c.primary = c.units[0]?.citizenid
                log(c.id, remove ? 'Unit detached' : 'Unit assigned', 'assigned')
                publish()
                break
            }
            case 'joinGroup': {
                const target = units.find(u => u.citizenid === d.citizenid)
                const selfU = units.find(u => u.citizenid === me.citizenid)
                if (!target || !selfU || target.citizenid === selfU.citizenid || target.service !== selfU.service) {
                    return { ok: false, error: 'Unit is not available to join' }
                }
                // Leave old group first
                if (selfU.group) {
                    const oldG = selfU.group
                    selfU.group = undefined; selfU.groupLeader = undefined
                    const left = units.filter(u => u.group === oldG)
                    if (left.length <= 1) left.forEach(u => { u.group = undefined; u.groupLeader = undefined })
                    else if (!left.some(u => u.groupLeader)) {
                        const newLead = left[0].citizenid
                        left.forEach((u, idx) => { u.group = newLead; u.groupLeader = idx === 0 ? true : undefined })
                    }
                }
                const gid = target.group || target.citizenid
                if (!target.group) { target.group = gid; target.groupLeader = true }
                selfU.group = gid; selfU.groupLeader = undefined
                me.group = gid
                // Auto-attach me to any active calls the group is already on
                const members = units.filter(u => u.group === gid)
                for (const call of calls) {
                    if (members.some(m => call.units.some(a => a.citizenid === m.citizenid)) && !call.units.some(a => a.citizenid === me.citizenid)) {
                        call.units.push({ ...selfU, attached: now })
                        if (!selfU.calls.includes(call.id)) selfU.calls.push(call.id)
                        call.mine = true
                    }
                }
                dispatch('me', { ...me })
                publish()
                return ok
            }
            case 'leaveGroup': {
                const selfU = units.find(u => u.citizenid === me.citizenid)
                if (!selfU?.group) return { ok: false, error: 'Not in a group' }
                const oldG = selfU.group
                selfU.group = undefined; selfU.groupLeader = undefined; me.group = false
                const left = units.filter(u => u.group === oldG)
                if (left.length <= 1) left.forEach(u => { u.group = undefined; u.groupLeader = undefined })
                else if (!left.some(u => u.groupLeader)) {
                    const newLead = left[0].citizenid
                    left.forEach((u, idx) => { u.group = newLead; u.groupLeader = idx === 0 ? true : undefined })
                }
                dispatch('me', { ...me })
                publish()
                return ok
            }
            case 'edit': Object.assign(c,d); break
            case 'closeCall':
            case 'merge': calls.splice(calls.indexOf(c),1); dispatch('call',{...c,status:'closed'}); return ok
            case 'reopen':
            case 'create': {
                const id=d.id || Math.max(850,...calls.map(c=>c.id))+1
                calls.unshift({id,service:me.service,units:[],created:now,street:'Alta St',x:25,y:-670,canEdit:true,...(d.id ? history.find(h=>h.id===id) : d),status:'open'})
                publish()
                return {...ok,id}
            }
        }
        if(c && name!=='callLog') dispatch('call',structuredClone(c))
        return ok
    })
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
    dispatch('radio',[{channel:1,name:'Main patrol',count:7},{channel:1.5,name:'Command',count:3},{channel:3,name:'Tactical',count:2},{channel:19,name:'Medical',count:4}])
    if (['ems','hospital','dispatch'].includes(role)) dispatch('beds',BEDS)
    if (me.plate) dispatch('wanted',wanted)
    const consoleView = ['console','history','numbers','wanted','busy','stress','unavailable','refused','slow'].includes(view)
    dispatch('visible',{shown:!consoleView && !['hidden','popup','admin','hit','reader'].includes(view),focus:state!=='drive'})
    if (consoleView) dispatch('console',{shown:true})
    move()
    if (view === 'admin') dispatch('admin',SETTINGS)
    if (state==='backup-popup') dispatch('popup',{...calls[3],priority:1,backup:'code3',hold:'attach',reason:'backup',seconds:12})
    if (['history','wanted','numbers'].includes(view)) board.tab=view
    if (args.has('side')) board.side=args.get('side')
    if (view === 'hit' || view==='reads') dispatch('hit', state==='warrant'?{...hit,kind:'warrant',text:'Owner has an open warrant'}:state==='licence'?{...hit,kind:'licence',text:'Owner has no driver licence'}:hit)
    if (view === 'police' || view==='reader' || view==='reads' || args.has('reader')) {
        dispatch('prefs',{readerLimit:65})
        dispatch('reader',{shown:true,unit:'mph',own:54,limit:65,
            front:{plate:'41XBL672',model:'Schwartzer',color:'Blue',at:now-14,speed:82,locked:true,smog:{value:640,band:'High',tone:'amber'},
                flags:[{kind:'stolen',text:'Reported stolen — Tracker Pinging',tone:'red'},{kind:'smog',text:'Smog 640, limit 599',tone:'amber'}]},
            rear:{plate:'89KPR251',model:'Baller',color:'Silver',at:now-32,speed:47,locked:false,smog:{value:200,band:'Clean',tone:'green'},flags:{}},
            ...(args.has('held')?{held:true,rear:null}:{})})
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
    if (['close','merge','edit','reply','backup'].includes(state)) choose(calls[0]?.id)
    if (state === 'new') createAt()
    if (state === 'prefs') board.personal=true
    if (['console','unavailable','slow','refused','detail','timeline','transport'].includes(state)) choose((state==='transport' || role==='ems'?calls.find(c=>c.mine):calls[0])?.id)
    if (state === 'stress') {
        const timer = setInterval(() => {
            if (!board.console || board.tab !== 'live' || document.hidden) return clearInterval(timer)
            move()
        }, 2000)
    }
}

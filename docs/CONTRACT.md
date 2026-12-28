# blue_dispatch NUI & Server Contract

NUI messages use `{ action, data }`. Callbacks use `fetchNui(name, data)`. Every callback replies with `{ ok: true, ... }` or `{ ok: false, error }` except `getConfig`. Empty Lua tables may arrive as arrays or objects. Times are server Unix seconds unless specified. The client resolves streets and areas and stores preferences via resource KVP.

## Data Shapes

```
Service   'police' | 'ems' | 'hospital' | 'dispatch'
Owner     'police' | 'ems' | 'hospital'
Me        { citizenid, name, callsign?, service: Service, status, grade, canAssign, admin, plate, channel, channel2, group: string | false }
Unit      { citizenid, name, callsign?, service: Service, status, job, dept, channel, channel2, vehicle, calls: int[], group?: string, groupLeader?: boolean }
Assigned  { citizenid, name, callsign?, service: Service, attached, arrived?, assignedBy?, departed? }
Handover  { hospital, label, condition: 'stable'|'serious'|'critical', note, by, at }
Call      { id, service: Owner, shared, code, title, description, priority: 1|2|3, status: 'open'|'closed',
            x, y, z, street, area, created, updated, origin, callerNumber?, anonymous, tracker,
            vehicle?: { plate, model?, colour?, stolen }, bed?: { hospital, label, index },
            units: Assigned[], mine, canEdit, reports, radius?, primary?, backup?: 'code2'|'code3',
            follows?, handover?: Handover, distance?, logCount }
Closed    Call plus { closed, closedBy?, outcome?, outcomeNote?, responseSeconds? }
LogEntry  { at, kind, who?, text }
Status    { value, label, code, tone: 'green'|'amber'|'red'|'blue'|'grey' }
AlertKind { kind, label, code, priority, on, cooldown }
Wanted    { id, kind: 'stolen'|'bolo', plate?, model?, name?, text, by?, created, mdt }
Hit       { plate, model?, kind: 'stolen'|'bolo'|'warrant'|'licence', text, x, y, z?, street, area?, at, ahead }
ReaderRow { plate, model?, color?, at?, speed, locked, flags: [{ kind: 'stolen'|'bolo'|'warrant'|'licence'|'vin'|'smog',
            text, tone: 'red'|'amber' }], smog?: { value, band, tone: 'green'|'amber'|'red'|'grey' } }
Read      { plate, model?, at, ahead, tone?: 'red'|'amber' }
Prefs     { muted, volume: 0..100, reader, route, readerLimit: 0..250, readerPos?: { x: 0..1, y: 0..1 } }
Settings  { dispatcherJobs: string[], producers: { [resource]: Owner[] }, autoCloseMinutes: 5..1440,
            cooldown: 10..3600, channels: { [channel]: label }, popups, supervisorGrade: 0..10,
            autoOnScene, remindSeconds: 0..600, unitsOnMap, plateReader, smogLimit: 0..1500,
            alerts: { [kind]: { on, cooldown: 10..3600 } }, quietZones: [{ label, x, y, radius: 10..1000 }] }
```

- Channels are numbers including decimals, with `0` for unused. `vehicle` is a network ID or `0`.
- Patrol groups hold up to 4 units of the same service (`police` or `ems`). `group` is the leader's citizen ID. Attaching/detaching as a group member applies to all eligible members of that group.
- Police and EMS see their own and shared calls. Dispatch sees all. Hospital sees hospital calls and announced patients.

## Lua to Page (`SendNUIMessage`)

| Action | Payload |
| --- | --- |
| `init` | `{ me, statuses, codes, now, muted, prefs, popups, plateReader, unitsOnMap, outcomes, alertKinds, hospitals }` |
| `visible` | `{ shown, focus }` for the field HUD |
| `console` | `{ shown }` for the full-screen CAD console |
| `calls` | `Call[]` replaces the open list |
| `call` | `Call` upserts by ID (`{ id, status: 'closed' }` removes it) |
| `units` | `{ counts: { police, ems, hospital, dispatch }, list: Unit[] }` |
| `positions` | `{ [citizenid]: [x, y, heading, kind, siren] }` |
| `radio` | `[{ channel, name?, count }]` |
| `beds` | `{ hospitals, incoming }` for EMS, hospital and dispatch |
| `me` | `Me` |
| `popup` / `popupClear` | Urgent or new call popup stack |
| `tone` | `{ name }` WebAudio alert tone |
| `wanted` / `hit` | Wanted/BOLO list and live ALPR matches |
| `reader` / `reads` | Live front/rear plate reader snapshot and vehicle scan history |
| `broadcast` | `{ from, text, at }` |
| `prefs` | `Prefs` |
| `log` | `{ id, entry: LogEntry }` |
| `admin` | `Settings` opens the staff settings panel |
| `logout` | `{}` clears live state while keeping preferences |

## Page to Lua (`fetchNui`)

| Callback | Input | Effect / Reply |
| --- | --- | --- |
| `ready` | `{}` | Requests initial snapshots |
| `getConfig` | `{}` | `{ primaryColor, primaryShade }` |
| `focus` | `{ on }` | Releases mouse, admin and console when `false` |
| `openConsole`, `closeConsole` | `{}` | Open or close full-screen CAD console |
| `gps` / `locate` | `{ id }` / `{ citizenid }` | Sets GPS waypoint to call or unit |
| `attach` / `decline` | `{ id, citizenid?, detach }` / `{ id }` | Attaches/detaches self (and patrol group) or assigns another unit |
| `joinGroup` / `leaveGroup` | `{ citizenid }` / `{}` | Joins another officer's patrol group (auto-attaching to active calls) or leaves current group |
| `share` / `create` / `edit` / `closeCall` / `reopen` / `merge` | Call lifecycle mutations | Validated server-side by service & permissions |
| `note` / `callLog` / `history` / `callInfo` / `stats` | Call notes, archive & shift statistics | — |
| `backup` / `panic` / `transport` / `reply` / `broadcast` | Field operations & 911 replies | — |
| `status` | `{ value }` | Updates own unit status |
| `plate` / `hitCall` | `{ plate? }` / `{ plate }` | Runs manual/ahead plate lookup or creates call from ALPR hit |
| `joinRadio` | `{ channel, slot: 1 \| 2 }` | Tunes via `mm_radio` (dual-slot) or `pma-voice` (slot 1) |
| `openMdt` | `{ kind, value?, callId? }` | Opens matching page in `blue_mdt` if started |
| `bedNote` | `{ hospital, index, patient, note }` | Updates hospital bed note |
| `adminOpen`, `adminClose`, `adminSave`, `quietHere` | Staff settings (`blue_dispatch.admin` ACE) | — |
| `prefs` / `mute` | Preferences persisted in client KVP | — |

## Citizen Phone App (`qbx_phone` iframe)

Posts to `https://blue_dispatch/<callback>`:
- `emergency`: `{ service: 'police'|'ems'|'both', emergency, message, anonymous? }`
- `emergencyStatus`: `{}` -> own latest 5 emergency calls & status
- `emergencyUpdate`: `{ id, message }` -> appends caller update
- `emergencyCancel`: `{ id }` -> closes call before arrival or logs cancellation request

# blue_dispatch NUI & Server Contract

**Made with AI** for Blue-Box dispatch. FiveM, Qbox and the other integrations retain their original credits.

NUI messages use `{ action, data }`. Callbacks use `fetchNui(name, data)`. Every callback replies with `{ ok: true, ... }` or `{ ok: false, error }` except `getConfig`. Empty Lua tables may arrive as arrays or objects. Times are server Unix seconds unless specified. The client resolves streets and areas and stores operational preferences via resource KVP. The board and phone store display choices separately under `blue_dispatch.display` in local storage.

## Data Shapes

```
Service   'police' | 'ems' | 'hospital' | 'dispatch'
Owner     'police' | 'ems' | 'hospital'
Me        { citizenid, name, callsign?, service: Service, status, grade, canAssign, admin, plate, channel, channel2, group: string | false, mdt: MdtFlags }
MdtFlags  { enabled, shortcuts, reports, medical, bulletins, plateFlags, syncUpdates, liveBoard, callsigns, status, beds }
Unit      { citizenid, name, callsign?, service: Service, status, job, dept, channel, channel2, vehicle, calls: int[], group?: string, groupLeader?: boolean }
Assigned  { citizenid, name, callsign?, service: Service, attached, arrived?, assignedBy?, departed? }
Handover  { hospital, label, condition?: 'stable'|'serious'|'critical', note?, by?, at? }
Call      { id, service: Owner, shared, code, title, description, priority: 1|2|3, status: 'open'|'closed',
            x, y, z, street, area, created, updated, origin, callerNumber?, anonymous, tracker,
            vehicle?: { plate, model?, colour?, stolen }, bed?: { hospital, label, index },
            units: Assigned[], mine, canEdit, reports, radius?, primary?, backup?: 'code2'|'code3',
            follows?, ownDistress, handover?: Handover, transportUnit?, distance?, logCount, revision, cleared,
            callerUpdates?: [{ seq, at, text }] }
Closed    Call plus { closed, closedBy?, outcome?, outcomeNote?, responseSeconds? }
LogEntry  { at, kind, who?, text }
Status    { value, label, code, tone: 'green'|'amber'|'red'|'blue'|'grey' }
AlertKind { kind, label, code, priority, on, cooldown }
Wanted    { id, kind: 'stolen'|'bolo', plate?, model?, name?, text, by?, created, mdt, stale? }
Hit       { plate, kind: 'stolen'|'bolo'|'warrant'|'licence', text, x, y, z?, street, area?, at, ahead,
            reasons?: [{kind,text}] }
ReaderRow { plate, color?, at?, speed, locked, flags: [{ kind: 'stolen'|'bolo'|'warrant'|'licence'|'vin'|'smog',
            text, tone: 'red'|'amber' }], smog?: { value, band, tone: 'green'|'amber'|'red'|'grey' } }
Read      { plate, at, ahead, tone?: 'red'|'amber', source?: 'bulletins'|'plateFlags' }
Prefs     { muted, volume: 0..100, reader, route, readerLimit: 0..250, readerPos?: { x: 0..1, y: 0..1 } }
Settings  { revision, needsRepair?, dispatcherJobs: string[], producers: { [resource]: Owner[] }, autoCloseMinutes: 5..1440,
            cooldown: 10..3600, channels: { [channel]: label }, popups, supervisorGrade: 0..10,
            autoOnScene, remindSeconds: 0..600, unitsOnMap, plateReader, smogLimit: 0..1500,
            alerts: { [kind]: { on, cooldown: 10..3600 } }, quietZones: [{ label, x, y, radius: 10..1000 }] }
```

- Channels are numbers including decimals, with `0` for unused. `vehicle` is a network ID or `0`.
- Patrol groups hold up to 4 units of the same service (`police` or `ems`). `group` is the leader's citizen ID. Attaching/detaching as a group member applies to all eligible members of that group.
- Police and EMS see their own and shared calls. Dispatch sees all. Hospital sees hospital calls and announced patients.
- Unit call IDs are ordered by newest attachment, breaking ties by higher ID. A unit's first call can differ from the primary responder on each incident.
- The latest 12 caller updates are ordered by log sequence. The archive keeps the full log. The `cleared` flag records Code 4 independently of a unit's arrival.
- Police receive only the handover destination and the transporting unit. Handover log text is redacted for police. `GetCall` and `GetCalls` return only the hospital ID in a handover.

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
| `beds` | `{ hospitals, incoming, locations }` for EMS, hospital and dispatch. Only announced transports count as incoming. |
| `me` | `Me` |
| `popup` / `popupClear` | Urgent or new call popup stack |
| `tone` | `{ name }` WebAudio alert tone |
| `wanted` / `hit` | Wanted/BOLO list and live ALPR matches |
| `wantedStatus` | `{ bolo?, stolen? }` lists unavailable sources by last successful Unix time, or zero without a prior result |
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
| `attach` / `decline` | `{ id, citizenid?, detach, scope? }` / `{ id }` | Crew by default. Supervisors and dispatch may set `scope: 'individual'`. Decline applies to one assignment. |
| `joinGroup` / `leaveGroup` | `{ citizenid }` / `{}` | Joins another officer's patrol group (auto-attaching to active calls) or leaves current group |
| `share` / `create` / `edit` / `closeCall` / `reopen` / `merge` | Call lifecycle mutations | Validated server-side by service & permissions |
| `note` / `callLog` / `history` / `callInfo` / `stats` | Call notes, archive & shift statistics | — |
| `backup` | `{ id?, level, revision? }` | Returns `{ ok, id, level }`. Ambiguous calls require an ID. Clear prefers the requester's own distress call. |
| `transport` | `{ id?, revision?, hospital, condition, note? }` | Announce or update one patient. Only the transporting medic may send `{ id, revision, complete: true }` or `{ id, revision, cancel: true }`. |
| `panic` / `broadcast` | Field alarm and broadcast | — |
| `reply` | `{ id, message, recipient? }` | Texts the current caller. CAD sends the original phone number as `recipient` and the server rejects the reply if the caller number changed. Older clients can omit this check. |
| `status` | `{ value }` | Updates own unit status |
| `plate` / `hitCall` | `{ plate? }` / `{ plate }` | Runs manual/ahead plate lookup or creates call from ALPR hit |
| `joinRadio` | `{ channel, slot: 1 \| 2 }` | Tunes via `mm_radio` (dual-slot) or `pma-voice` (slot 1) |
| `openMdt` | `{ kind, value?, callId? }` | Opens matching page in `blue_mdt` if started |
| `bedNote` | `{ hospital, index, patient, since?, note }` | The stay time protects against readmission. Returns the saved text in `note`. Limit of 80 Unicode code points. |
| `adminOpen`, `adminClose`, `adminSave`, `quietHere` | Staff settings (`blue_dispatch.admin` ACE) | — |
| `prefs` / `mute` | Preferences persisted in client KVP | — |

### Concurrent changes

Include the revision displayed when starting an edit, sharing change, close, backup or handover. Send only changed edit fields. A stale revision is rejected. An active handover blocks closing the call. Settings saves require the original revision and return a new revision on success. A conflict returns `{ ok: false, conflict: true, current, error }`. Replacing an unreadable settings row requires `repair: true`.

Call mutations wait up to two seconds for the queued SQL transaction. A response with `ok: false, pending: true` means the board has already changed. Check its current state before retrying. The server retries failed batches every five seconds, limits new work during an outage and replays its resource KVP journal before loading open calls.

## Server integrations

Since v2.1.1, live reader rows, scan history, hits and calls created from hits omit the vehicle make and model. The explicit `plate` lookup returns `brand` and `model` when available from the registration. A missing registration leaves those fields empty even when the vehicle is in view.

See [pairing and viewer access](PAIRING.md) for the optional MDT role checks, scoped call exports and server-local plate hit notifications. Each resource advertises only its own feature switches through `GetMdtFeatures()` on Dispatch or `DispatchFeatures()` on the MDT. Always use the effective flags in `Me.mdt` for field controls. A feature flag alone never grants player access.

- `qbx_ambulancejob` emits the local server event `qbx_ambulancejob:server:bedOccupancyChanged(hospital, index, src, occupied, since)`. The patient server ID and Unix start time identify the stay. `exports.qbx_ambulancejob:GetBedOccupants()` returns confirmed stays as `{ hospital, index, src, since }[]`. These notifications never request treatment or billing.
- `qbx_medical:server:reviveIssued(target)` from `qbx_medical` releases the previous casualty key. Dispatch rechecks current medical state at startup. A failed duty lookup pauses delivery for up to 30 seconds while preserving assignments.
- `blue_dispatch:server:callCreated` carries `id, service, shared, code, title, x, y, z, origin, radius?, sceneCoords?` to local server listeners. Only the server hook receives the original location of a displaced automatic pin. The K9 integration filters eligible crime codes before registering a scene.
- `Tracker` uses a producer-specific key. A stop or 30 seconds without a ping clears the live indicator. A later ping can resume an expired track. Stop tracking before a merge. The history export batches archived units, and statistics count source and retained call IDs separately after a merge.
- `ActiveBolos()` from the updated MDT returns a table on success and `nil, error` on failure. A stale feed retains the previous snapshot and retries after five seconds. Plate lookup returns `unavailable: true` for a registry outage and omits unverified ownership and stolen status.

## Citizen Phone App (`qbx_phone` iframe)

The phone posts to `https://blue_dispatch/<callback>`.

| Callback | Input | Effect / Reply |
| --- | --- | --- |
| `emergency` | `{ service: 'police'\|'ems'\|'both', emergency, message, anonymous? }` | Returns `{ ok: true, id }` after confirmation. The numeric ID links the receipt to its exact call. With an older response lacking an ID, open the recent list without selecting a row. A cooldown rejection includes `wait` in seconds. |
| `emergencyStatus` | `{}` | Returns `{ ok: true, calls }` with up to five of the caller's latest 911 and 311 reports. Each row has `{ id, title, created, state, units, canCancel }`. States are `received`, `enroute`, `onscene` and `closed`. |
| `emergencyUpdate` | `{ id, message }` | Appends a caller update to an open call. |
| `emergencyCancel` | `{ id, ifEligible? }` | The phone sends `ifEligible: true`. The server rechecks eligibility before recording a cancellation and returns an error if it changed. |

The phone dismisses an open confirmation when `canCancel` becomes false. Only calls without any arrival or active or completed transport can close automatically. For compatibility, a cancellation request without `ifEligible` still records a caller message on an ineligible open call and leaves it open.

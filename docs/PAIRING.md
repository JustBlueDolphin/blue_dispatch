# Using blue_dispatch with blue_mdt

**Made with AI** for JustBlueDolphin’s Blue-Box resources. [Third-party credits](../THIRD_PARTY_NOTICES.md)

`blue_dispatch` runs the field HUD, dispatch console, speed radar and automatic licence plate reader (ALPR). Add [blue_mdt](https://github.com/JustBlueDolphin/blue_mdt) for records, a read-only live board and shared reports.

## Install on Qbox

1. Back up the database. Extract the releases to `resources/blue_mdt` and `resources/blue_dispatch`, each with its own `fxmanifest.lua` and `web/build`.
2. Enable OneSync and use `ox_lib` 3.30.0 or later. Follow this relative order in `server.cfg`, skipping resources your Qbox setup already starts.

   ```cfg
   ensure oxmysql
   ensure ox_lib
   ensure qbx_core
   ensure qbx_vehicles
   ensure blue_mdt
   ensure blue_dispatch
   ```

3. In `blue_mdt/config/modules.lua`, keep `cad` enabled for **Live dispatch** and its permissions. Leave the separate `dispatch` module disabled. Both resources update their tables automatically at startup.
4. Grant the `blue_dispatch.admin` ACE for `/dispatchadmin`. The separate `blue_mdt.admin` ACE includes access to sealed records.

**Dispatch alone** needs OneSync, `oxmysql`, `ox_lib` and `qbx_core`. Keep `mdt.permissions = 'local'` and set `mdt.enabled = false`. Calls, assignments, radar, plate scans and manual Qbox lookups still work.

**MDT alone** keeps its records and departments. Set `dispatchIntegration.enabled = false` to disable Dispatch links.

## Configure access and features

Edit `mdt` in [blue_dispatch/shared/config.lua](../shared/config.lua) and `dispatchIntegration` in `blue_mdt/config/server.lua`. Keep `enabled` and each desired feature `true` in both files (the default). Restart after editing.

| Switches | What they connect |
| --- | --- |
| `liveBoard` | Open calls, assignments and visible unit positions in the MDT |
| `callsigns`, `status` | MDT callsigns and unit status updates |
| `shortcuts` | Vehicle and person links from Dispatch |
| `reports`, `syncUpdates` | Reports linked to calls and their **Dispatch updates** timeline |
| `medical`, `beds` | **Treatment in MDT** for EMS and hospital staff, and hospital bed information |
| `bulletins`, `plateFlags` | Active BOLOs and registered-owner warrant and driver licence flags |

Go on duty with a Qbox job of type `leo` or `ems`, the `hospital` job, or a dispatcher job listed in **/dispatchadmin → Access**.

- With `permissions = 'local'` (default), dispatchers and units at or above the supervisor grade can assign others.
- With `permissions = 'required'`, Dispatch also checks the current primary MDT department. Grant `cad.view` for board access and `cad.assign` for assignments, splitting, moving, merging and broadcasts. Keep `dispatchIntegration.permissions = true`. Check your dispatcher job mapping and grants before switching. A higher Qbox grade alone cannot grant these rights. If the MDT is unavailable, access pauses.

## Check the pairing on duty

- Press **F9** or use `/dispatch` for the board. **F10** toggles the cursor. Manage calls and assignments in `/cad`.
- Open the tablet with **F11** or `/mdt`. Choose **Dispatch → Live dispatch** for the read-only view (`cad.view`).
- Right-click a call and choose **Open MDT report**. Authorised responders share one draft per call. **Dispatch updates** shows the linked timeline separately from the narrative. For one report per author per call, set `shareReports = false` in the MDT.

## Speed radar and plates

Enable **/dispatchadmin → Operations → Plate reader**. On-duty police in either front seat of a class 18 emergency vehicle see patrol speed and the speeds and plates of vehicles ahead and behind. Supported police helicopters scan forward and down.

| Control | Action |
| --- | --- |
| `[` or `/platereader` | Toggle scanning |
| `]` | Freeze both rows when a target is present. Press again to resume. |
| Hold **J** | Call in the displayed plate hit or perform the displayed call action |
| **G** | Route to the latest visible call popup |
| **Front** or **Rear** → **Run this plate** | Show the registered make and model in Dispatch when available |
| **Run plate** / **Return to live** | Look up a plate manually, then resume the live display |
| **Plate reader actions → Scan log** | Review the patrol vehicle’s last 20 reads |

Under **Unit actions → Alert preferences**, set **Speed alert limit** from 0 to 250. Zero disables the tone. Use `setr blue_dispatch:unit kmh` or `mph` before starting Dispatch. Otherwise it follows `blue_hud` and defaults to mph.

**Stock Qbox** uses unique registrations in `player_vehicles`. Run `qbx_vehicles` and keep `stockVehicles = true` in the MDT with `vehicles` and `people` enabled. Even without VINs, the reader matches vehicle BOLOs and flags open warrants or a missing driver licence for the registered owner. A plate match does not identify the driver.

**Optional blue_vin** adds stolen status, stolen plate hits and VIN inspection alerts. The MDT only uses stock mode when no VIN registry or history exists. A stopped registry prevents fallback. Treat missing stolen status as unknown.

## Other optional integrations

- `mm_radio` supports two radio slots. `pma-voice` provides single-channel tuning.
- `qbx_phone` adds the Emergency app and text replies. Citizens can still use `/911` and `/311` without a phone.
- `qbx_police` supports officer panic, `qbx_medical` reports downed players and `qbx_ambulancejob` supplies [bed occupancy](CONTRACT.md#server-integrations).
- `blue_mechanic` adds smog warnings, `blue_k9` uses eligible crime scenes and `xt-prison` supplies prison alarms.

## Viewer access for other resources

These optional **server** exports work even when `mdt.enabled = false`. Add the exact resource name to [server/integrations.lua](../server/integrations.lua) and restart Dispatch. Start with just the fields you need. The list starts empty. Configure `blue_mdt` separately with the switches above.

```lua
return {
    ['my_records'] = { liveBoard = true, reports = true, syncUpdates = true },
}
```

Use the requesting player's server source, obtained from your server callback. Keep the source and any local record permissions under server control. Check for a nil result and clear the old display on denial or outage.

| Export | Required option | Result |
| --- | --- | --- |
| `exports.blue_dispatch:GetMdtBoard(src)` | `liveBoard` | Visible open calls, assigned unit IDs and a roster with permitted map positions. Read every few seconds only while visible. |
| `exports.blue_dispatch:GetCallFor(src, id)` | `reports` | A visible call and the viewer's service. Pass `'medical'` as a third argument to use the separate `medical` switch. |
| `exports.blue_dispatch:GetCallUpdates(src, id)` | `reports` and `syncUpdates` | Latest 100 log rows in chronological order and a second result with `status` and `total`. A row carries `at`, `kind`, `text` and optional `by`. Handovers use generic text. |

All three require an eligible on-duty viewer and apply Dispatch's service and sharing rules. Use your own resource's record access checks as well. The original `GetCall`, `GetCalls`, `OnDuty` and `GetBedBoard` server exports are unscoped. The reader list applies only to the three viewer exports above.

## Connect a server resource

In **/dispatchadmin → Access → Scripts allowed to send alerts**, add the calling resource’s exact name, select its services and save. This server Lua example needs **Police** enabled.

```lua
local id, err = exports.blue_dispatch:Alert({
    service = 'police', code = '10-31', title = 'Shop alarm',
    coords = { x = 25.7, y = -1347.3, z = 29.5 }
})
if not id then print('Dispatch alert failed', err) end
```

- `Alert(data)` accepts `police`, `ems` or `hospital`. Optional fields include `priority` (1–3), `description`, `radius`, `vehicle`, `shared` and `key`. A rejected alert returns `nil` and a reason such as `not_trusted`.
- `exports.blue_dispatch:Tracker(data)` requires Police access. Reuse a `key` with fresh `coords` from the same resource to update a stolen-vehicle call. Include `plate`, `model` and `colour` if known. Send `{ key = key, stop = true }` to stop tracking while keeping the call open. The live indicator also expires after 30 seconds without a ping.
- `GetCall(id)`, `GetCalls(filter)`, `OnDuty()` and `GetBedBoard()` read calls, units and beds. Check player access before displaying results. `SetStatus(src, value)` updates an on-duty unit.
- `DownReady()` checks readiness. `UnitsOnMap()` checks whether map units are enabled. Only `qbx_ambulancejob` can call `MedicPanic(src)`.

Set `mdt.plateHitEvent = true` in Dispatch’s shared config (default `false`) to emit the local server event `blue_dispatch:server:plateHit(src, hit)`. Listen with `AddEventHandler` on the server. `src` is the scanning officer’s server ID. `hit` contains only `plate`, `time` (Unix seconds) and `kind` (`stolen`, `bolo`, `warrant` or `licence`). Speed tones and smog advisories alone do not trigger a hit.

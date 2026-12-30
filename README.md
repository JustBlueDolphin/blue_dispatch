# blue_dispatch

**Made with AI** for JustBlueDolphin's Blue-Box resource suite. Upstream FiveM, Qbox, ox_lib, oxmysql, radio, font and map contributors retain their own credits.

A FiveM dispatch HUD and full-screen CAD console for Police, EMS, Hospital and Dispatchers on Qbox. The default charcoal surfaces and amber controls follow [`blue_mdt`](https://github.com/JustBlueDolphin/blue_mdt).

[Download blue_dispatch.zip](https://github.com/JustBlueDolphin/blue_dispatch/releases/latest/download/blue_dispatch.zip) · [Installation](#installation) · [Controls & commands](#controls--commands) · [NUI & Server Contract](docs/CONTRACT.md)

## Dispatch v2.1.1 with the MDT

Dispatch works on its own. Pair it with [blue_mdt v0.5.0](https://github.com/JustBlueDolphin/blue_mdt/releases/tag/v0.5.0) for the following workflows.

| From Dispatch | In the MDT |
| --- | --- |
| Assign units in `/cad` | **F11 → Dispatch → Live dispatch** shows the read-only map, active calls and assignments for the viewer's service. |
| Right-click a call and choose **Open MDT report** | Authorised responders share one report per call by default. Newly attached officers join editable internal drafts on refresh. |
| Add a comment or update to a call | **Dispatch updates** shows the latest 100 entries alongside the report. The narrative stays separate. |
| Choose **Treatment in MDT** on an eligible medical call | EMS or hospital staff can confirm the patient and record care. Treatment links and bed information have separate switches. |

### Built-in speed radar and plate reader

**New in v2.1.1** — The front and rear rows pair each plate with a red seven-segment speed display. Set **Unit actions → Alert preferences → Speed alert limit** to see how far each vehicle is above or below the limit. Set it to zero to turn off the comparison.

The [radar](client/reader.lua) works without an MDT or separate radar resource. Enable **/dispatchadmin → Operations → Plate reader**, go on duty as police and sit in either front seat of a class 18 emergency vehicle. Press `[` or use `/platereader` to toggle scanning. Press `]` to hold or release both rows. Hold **J** for the displayed hit action.

Automatic scans, hit alerts and scan history omit the vehicle make and model. To check the registration, select **Front** or **Rear** in Dispatch and choose **Run this plate**. The result stays on that plate until you choose **Return to live**.

With the MDT and `qbx_vehicles` on clean Qbox, the reader checks vehicle BOLOs, registered-owner arrest warrants and driver licence flags. Person BOLOs appear on the Wanted board. Confirm the driver separately. Stolen status and VIN inspection require a compatible VIN provider. See [stock and VIN behaviour](docs/PAIRING.md#speed-radar-and-plates).

## Preview

### Earlier walkthrough · v2.0.0

This recording shows the earlier navy interface. The screenshots below show the current layout.

![blue_dispatch walkthrough showing the 4-panel HUD, inline call dropdowns, right-click context menus, patrol unit groups, radio tuning, and the CAD console](docs/images/demo.webp)

> **Full 1080p MP4 video:** [Watch / download `blue_dispatch_promo.mp4`](https://github.com/JustBlueDolphin/blue_dispatch/releases/download/v2.0.0/blue_dispatch_promo.mp4) (27s, 1920×1080 @ 30fps, edited & rendered in DaVinci Resolve).

### Screenshots

**4-Panel Field HUD (`F9` / `F10`)** — Active calls feed, front and rear plate reads, radio channels and the on-duty roster.

![4-panel MDT-styled field HUD](docs/images/field-hud.png)

**Inline Call Dropdown & Right-Click Context Menus** — Open any call inline while scrolling the rest of the feed, and right-click calls, units, radio channels, or the plate scanner for fast actions:

![Inline call dropdown and right-click context menu](docs/images/context-menu-groups.png)

**Full-Screen CAD Console (`/cad`)** — Live pan/zoom Los Santos map, unit & call markers, drag-and-drop unit assignment, history, wanted/BOLO board, and shift stats:

![Full-screen CAD console with live map](docs/images/cad-console.png)

## Highlights

- **Field HUD** — Use F9 to show the board and F10 to control it.
  - **Calls** show priority, response and backup separately. Choose **All** or **Unassigned**, then toggle **Compact** independently. Use **Nearest first** to sort by distance. Expand a call for its full report and vehicle information.
  - **Plate reader** shows front and rear plates, speed, smog and flags. In Dispatch, choose **Front** or **Rear** and select **Run this plate**, or use **Run plate** to enter a number. Only the lookup shows the registered make and model when available. Select **Return to live** to resume scanning. The scan log retains up to 20 reads.
  - **Radio channels** show linked calls and unit counts. Choose a channel to tune radio 1 or radio 2.
  - **Units on duty** lists crews, active channels, assignments and status codes. The available count excludes assigned, busy and dispatch units.
- **Patrol groups** let up to four officers or medics of the same service ride together. Right-click a partner under **Units on duty** and choose the **Join** action for their callsign. You join their current calls if eligible. Any member can attach or detach the crew. Dispatchers and supervisors can also change one officer's assignment. A full call rejects the whole group, and a medic must finish an active handover before the crew can detach.
- **Right-click context menus:** Right-click call cards, units, radio channels, the plate scanner, or panel headers for fast actions (Attach/Detach, GPS, Backup, MDT Report, Edit, Share, Merge, Close, Join Unit, Join Radio, Panic, Broadcast, Wanted/BOLOs, Hospital Beds, Alert Preferences).
- **Full CAD Console (`/cad`):** Live pan/zoom Los Santos map with unit & call markers, drag-and-drop unit assignment, call history search, Wanted/BOLO board, and shift statistics.
- **911 / 311 & Phone App:** Citizens can use `/911`, `/311`, or the built-in Emergency app (auto-registered when `qbx_phone` is running) with optional anonymous reporting, live call progress, and follow-up messages.
- **Automatic schema setup:** Creates and updates its own `blue_dispatch_*` tables automatically on startup via `oxmysql`.

## Using the board

- Open the **Unit actions** menu and choose **Alert preferences**. **MDT charcoal** is the default. Choose **Server colours** for the navy theme with the configured accent. This local preference also applies to the Emergency phone app. It is independent of your MDT settings.
- **HUD scale** adjusts automatically by default. A chosen size is limited to fit the screen. When driving, both panels reserve space for the minimap and instruments.
- Choose **Notification history** from the Dispatch menu to read the last 50 notifications for this shift. The live strip above the CAD map keeps the current GPS and plate shortcuts visible.
- In CAD, **Filter list** narrows the queue. The map retains all calls. Select a numbered group to choose an individual call or unit. Assign directly to a single pin or a queue row.
- Text drafts stay with the call and caller during the current session. Return to that call to resume or discard the draft. Changing character, losing the call or a change of caller clears it.

- Expand an incident to read the complete report and the latest 12 caller updates. Select the unread count to jump to the first unseen update. Older messages stay in the archived call log.
- **10-97** means on scene. **Code 4** means someone explicitly signalled enough units. For map or waypoint pins without a known height, aircraft and known private interiors, mark arrival manually. Automatic arrival requires a slow ground approach within 60 m horizontally and 8 m vertically.
- Use the backup picker if you have several incidents. Clearing standalone backup or panic closes that request. Clearing backup on an ordinary incident restores its underlying priority. A fresh emergency can escalate it again.
- The medic carrying the patient selects **Announce patient**. Use **Review changes** if another update arrives, then select **Complete handover** or **Cancel transport** on that incident. An active handover keeps the patient on Incoming across other assignments. Police see the destination on shared calls. The condition and handover note stay with EMS, hospital and dispatch.
- Plate lookups stay on screen until **Return to live**. Use alert preferences to position the floating reader. Cached wanted records are marked during an outage. A missing stolen status means the status is unknown.

## Installation

1. Download or clone this repository into your server's `resources` folder as `blue_dispatch` (with `fxmanifest.lua` directly inside).
2. Ensure the required dependencies start before `blue_dispatch`:
   - OneSync enabled
   - `oxmysql`
   - `ox_lib`
   - `qbx_core`
3. Add `ensure blue_dispatch` to your `server.cfg`.
4. Grant staff access to `/dispatchadmin` via ACE permissions:
   ```cfg
   add_ace group.admin blue_dispatch.admin allow
   ```
5. Optionally set the speed reader to `mph` or `kmh`. If unset, the reader follows the Blue HUD configuration and defaults to mph.
   ```cfg
   setr blue_dispatch:unit mph
   ```
6. Start the server and run `/dispatchadmin` in-game to configure dispatcher jobs, trusted alert producer resources, radio channel names, quiet zones, alert cooldowns, and auto-close timers.

### Choose a setup

| Setup | Configuration |
| --- | --- |
| Dispatch alone | Keep `mdt.permissions = 'local'` and set `mdt.enabled = false` in [shared/config.lua](shared/config.lua). Calls, assignments and radar stay available. |
| Dispatch with the MDT | Start `qbx_vehicles`, `blue_mdt` and `blue_dispatch` in that order after the dependencies. Keep the MDT's `cad` module on and its built-in `dispatch` module off. Enable the desired links in both `mdt` here and `dispatchIntegration` in the MDT's `config/server.lua`. |
| Shared department permissions | First grant `cad.view` to responders and `cad.assign` to supervisors in each primary MDT department. Then set `mdt.permissions = 'required'` here. Dispatch access pauses if the MDT becomes unavailable. |
| Other server resources | Add the exact resource name and allowed reads to [server/integrations.lua](server/integrations.lua). The list starts empty. Set `mdt.plateHitEvent = true` separately to receive local plate-hit notifications. |

See the [pairing guide](docs/PAIRING.md) for the switches, role checks and example integrations. Restart the changed resources after editing their configuration.

### Updating an existing server

Back up the resource, database and KVP storage together. Merge your settings into the supplied configuration so you keep the new `mdt` options. Start the updated resource once with schema upgrade permissions. It adds any missing recovery column and indexes automatically. No manual SQL import is required.

Schedule the restart between shifts. Open calls, caller updates, outcomes and unit history survive. Active assignments and handovers end on restart. Rejoin open calls and announce any ongoing transfers again. The updated ambulance integration restores occupied beds. Bed notes are temporary.

Older standalone alarms that were already marked Code 4 stay on the board for review without resuming alerts or following the officer. New standalone alarms close on Code 4.

If a save is pending, check the call before repeating the action. Dispatch retries failed writes and keeps a recovery journal in server resource KVP. Preserve that storage when moving the server. If another administrator saves first, review their changed fields in `/dispatchadmin` before resubmitting.

## Optional integrations

Optional resources are detected at runtime. Configure MDT links in [shared/config.lua](shared/config.lua).

| Resource | What it enables |
| --- | --- |
| `blue_mdt` | Open people, vehicles and treatment. Share reports, responder lists and call updates. View the CAD map in the tablet. Use optional role checks, BOLOs and registered-owner flags on clean Qbox or a compatible VIN registry. |
| `blue_vin` | VIN-backed plate checks, stolen vehicle hits, and VIN inspection alerts (falls back to stock Qbox `player_vehicles` if absent) |
| `mm_radio` | Dual-slot radio tuning from Radio Channels & Units (falls back to single-channel `pma-voice` if absent) |
| `pma-voice` | Single-channel radio tuning when `mm_radio` is not installed |
| `qbx_phone` | Registers the citizen Emergency 911/311 app, caller ID lookup, and 911 text replies |
| `qbx_ambulancejob` | Bed board, handovers and medic panic. Full manual placement, medic placement and restart recovery require the occupancy event and snapshot in the [integration contract](docs/CONTRACT.md#server-integrations). Legacy installations keep their existing entry and exit events. |
| `qbx_medical` | Automatic person-down and officer-down alerts on laststand. The server revive event separates successive incidents. |
| `blue_k9` | The updated tracking integration uses known crime scene positions and skips routine police calls. |
| `qbx_police` | Officer panic alerts (`police:server:policeAlert`) |
| `blue_mechanic` | Vehicle smog band warnings on the plate reader |
| `xt-prison` | Automatic Bolingbroke prison break alerts |

## Controls & commands

All keybinds are registered through `ox_lib` and can be remapped in FiveM's Key Bindings menu.

| Key / Command | Action |
| --- | --- |
| `F9` | Toggle field dispatch board |
| `F10` | Toggle mouse cursor on the field board (`Esc` releases) |
| `/cad` | Open full-screen CAD console |
| `G` | Route to the latest visible popup call, even when a plate hit appears |
| Hold `J` | Perform the displayed action. A changed target cancels the hold. |
| `[` / `]` | Toggle plate reader / lock or release scanned rows |
| `/backup <2\|3\|ems\|police\|clear> [call ID]` | Request or clear backup. For example, `/backup clear 42` resolves the request on call 42. |
| `/panic` | Trigger moving Code 3 panic alarm |
| `/911 <msg>` / `/311 <msg>` | Citizen emergency / non-emergency call |
| `/dispatchadmin` | Open server-wide dispatch settings (requires `blue_dispatch.admin` ACE) |

## Server exports

- `exports.blue_dispatch:Alert({ service, code, title, coords, priority?, description?, radius?, vehicle?, shared?, key? })` — creates a call from a resource trusted for that service in `/dispatchadmin`.
- `exports.blue_dispatch:Tracker({ key, coords, plate?, model?, colour?, stop? })` — creates or updates a live moving GPS tracker call.
- `exports.blue_dispatch:GetMdtBoard(src)`, `GetCallFor(src, id)` and `GetCallUpdates(src, id)` return data for an eligible viewer. [Enable the relevant reader options](docs/PAIRING.md#viewer-access-for-other-resources) before using these from another resource.
- `exports.blue_dispatch:GetCall(id)` / `exports.blue_dispatch:GetCalls(filter)` are unscoped, server-only queries. Keep them out of client callbacks.
- `exports.blue_dispatch:SetStatus(src, value)` / `exports.blue_dispatch:OnDuty()` — query or update on-duty unit state.

See [docs/CONTRACT.md](docs/CONTRACT.md) for the full NUI message and callback specification.

## Building the UI

Pre-built NUI assets are included in `web/build/`, so no build step is required to run the resource. To modify the Svelte UI or preview it locally with mock data:

```bash
cd web
npm install
npm run dev      # interactive browser preview with mock data (?view=police&tools=1)
npm test         # run state reducer unit tests
npm run build    # rebuild web/build/
```

From the resource root, run `lua5.4 test/roster_test.lua`, `lua5.4 test/beds_test.lua`, `lua5.4 test/integrations_test.lua` and `lua5.4 test/plate_test.lua` for offline roster, arrival, handover, bed recovery, integration and plate lookup checks.

## Licence

This resource uses the [Blue-Box Source-Available No-Resale License](LICENSE). You may run it on any FiveM server and share modifications for free under those terms. Resale, paid bundles and Cfx.re Asset Escrow distribution are prohibited.

Third-party packages, fonts, and the bundled GTA V map atlas tiles remain under their respective licences — see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and `web/public/map/LICENSE-gta-v-map.txt`.

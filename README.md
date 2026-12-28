# blue_dispatch

**Made with AI** for JustBlueDolphin's Blue-Box resource suite. Upstream FiveM, Qbox, ox_lib, oxmysql, radio, font and map contributors retain their own credits.

A FiveM dispatch HUD and full-screen CAD console for Police, EMS, Hospital and Dispatchers on Qbox. Built with the same flat navy visual style as [`blue_mdt`](https://github.com/JustBlueDolphin/blue_mdt).

[Download blue_dispatch.zip](https://github.com/JustBlueDolphin/blue_dispatch/releases/latest/download/blue_dispatch.zip) · [Installation](#installation) · [Controls & commands](#controls--commands) · [NUI & Server Contract](docs/CONTRACT.md)

## Preview

### Video Showcase (1080p @ 30fps)

![blue_dispatch walkthrough showing the 4-panel HUD, inline call dropdowns, right-click context menus, patrol unit groups, radio tuning, and the CAD console](docs/images/demo.webp)

> **Full 1080p MP4 video:** [Watch / download `blue_dispatch_promo.mp4`](https://github.com/JustBlueDolphin/blue_dispatch/releases/download/v2.0.0/blue_dispatch_promo.mp4) (27s, 1920×1080 @ 30fps, edited & rendered in DaVinci Resolve).

### Screenshots

**4-Panel Field HUD (`F9` / `F10`)** — Active calls feed, front/rear Plate Scanner, Radio Channels, and Available Units with Patrol Unit Groups:

![4-panel MDT-styled field HUD](docs/images/field-hud.png)

**Inline Call Dropdown & Right-Click Context Menus** — Open any call inline while scrolling the rest of the feed, and right-click calls, units, radio channels, or the plate scanner for fast actions:

![Inline call dropdown and right-click context menu](docs/images/context-menu-groups.png)

**Full-Screen CAD Console (`/cad`)** — Live pan/zoom Los Santos map, unit & call markers, drag-and-drop unit assignment, history, wanted/BOLO board, and shift stats:

![Full-screen CAD console with live map](docs/images/cad-console.png)

## Highlights

- **4-panel field HUD (`F9` / `F10`)**:
  - **Dispatch Calls (left):** Live calls feed with vertical status rails (`CODE 4`, `10-77`, `CODE 3`, `CODE 2`, `P1`), attached unit chips, vehicle info, `Close to me` proximity sort, `New` / `No Response` / `Collapsed` filters, and inline call dropdowns that keep the rest of the feed scrollable.
  - **Plate Scanner (top-right):** Front/rear ALPR readout with San Andreas plate visual, speed & smog rating, flagged alerts, `Run Plate` lookup, and scan log. Shows as a compact floating reader when driving with the board closed.
  - **Radio Channels (middle-right):** Active radio channels, linked active call badges, unit counts, and 1-click Radio 1 / Radio 2 tuning.
  - **Available Units (bottom-right):** Job filter, service counts, quick `10-8` / `10-76` / `10-97` / `10-6` / `10-7` status toggles, and **Patrol Unit Groups** (ride-along partners).
- **Patrol Unit Groups (Ride-Along):** Click or right-click any officer of your service in **Available Units** and pick **Join unit** (up to 4 officers). Joining auto-attaches you to the group's active calls, and whenever anyone in the group attaches or detaches from a call, the whole group connects or disconnects together.
- **Right-click context menus:** Right-click call cards, units, radio channels, the plate scanner, or panel headers for fast actions (Attach/Detach, GPS, Backup, MDT Report, Edit, Share, Merge, Close, Join Unit, Join Radio, Panic, Broadcast, Wanted/BOLOs, Hospital Beds, Alert Preferences).
- **Full CAD Console (`/cad`):** Live pan/zoom Los Santos map with unit & call markers, drag-and-drop unit assignment, call history search, Wanted/BOLO board, and shift statistics.
- **911 / 311 & Phone App:** Citizens can use `/911`, `/311`, or the built-in Emergency app (auto-registered when `qbx_phone` is running) with optional anonymous reporting, live call progress, and follow-up messages.
- **Automatic schema setup:** Creates and updates its own `blue_dispatch_*` tables automatically on startup via `oxmysql`.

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
5. *(Optional)* Set speed reader units (`mph` default, or `kmh`):
   ```cfg
   setr blue_dispatch:unit mph
   ```
6. Start the server and run `/dispatchadmin` in-game to configure dispatcher jobs, trusted alert producer resources, radio channel names, quiet zones, alert cooldowns, and auto-close timers.

## Optional integrations

All optional integrations are detected automatically at runtime via `GetResourceState`:

| Resource | What it enables |
| --- | --- |
| `blue_mdt` | Open vehicles, people, reports, and medical records directly from dispatch; live BOLO and warrant/licence plate flags |
| `blue_vin` | VIN-backed plate checks, stolen vehicle hits, and VIN inspection alerts (falls back to stock Qbox `player_vehicles` if absent) |
| `mm_radio` | Dual-slot radio tuning from Radio Channels & Units (falls back to single-channel `pma-voice` if absent) |
| `pma-voice` | Single-channel radio tuning when `mm_radio` is not installed |
| `qbx_phone` | Registers the citizen Emergency 911/311 app, caller ID lookup, and 911 text replies |
| `qbx_ambulancejob` | Live hospital bed board, patient transport handovers, and medic panic alerts |
| `qbx_medical` | Automatic person-down / officer-down alerts on laststand |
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
| `G` | Set GPS waypoint to latest popup call |
| Hold `J` | Attach to latest popup call, decline an assignment, or create a call from a plate hit |
| `[` / `]` | Toggle plate reader / lock or release scanned rows |
| `/backup <2\|3\|ems\|police\|clear>` | Request or clear backup |
| `/panic` | Trigger moving Code 3 panic alarm |
| `/911 <msg>` / `/311 <msg>` | Citizen emergency / non-emergency call |
| `/dispatchadmin` | Open server-wide dispatch settings (requires `blue_dispatch.admin` ACE) |

## Server exports

- `exports.blue_dispatch:Alert({ service, code, title, coords, priority?, description?, radius?, vehicle?, shared?, key? })` — creates a call from a resource trusted for that service in `/dispatchadmin`.
- `exports.blue_dispatch:Tracker({ key, coords, plate?, model?, colour?, stop? })` — creates or updates a live moving GPS tracker call.
- `exports.blue_dispatch:GetCall(id)` / `exports.blue_dispatch:GetCalls(filter)` — read-only call queries for external resources such as `blue_mdt`.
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

## Licence

This resource uses the [Blue-Box Source-Available No-Resale License](LICENSE). You may run it on any FiveM server and share modifications for free under those terms. Resale, paid bundles and Cfx.re Asset Escrow distribution are prohibited.

Third-party packages, fonts, and the bundled GTA V map atlas tiles remain under their respective licences — see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and `web/public/map/LICENSE-gta-v-map.txt`.

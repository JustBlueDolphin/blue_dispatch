<script module>
    // Both the menu and the drawer describe the people affected by the same server action.
    export function patrol(board, call, citizenid) {
        const list = board.units.list
        const group = list.find(u => u.citizenid === citizenid)?.group
        const members = group ? list.filter(u => u.group === group) : list.filter(u => u.citizenid === citizenid)
        const assigned = new Set(call.units.map(u => u.citizenid))
        const attached = members.filter(u => assigned.has(u.citizenid))
        return {
            attachCount: members.filter(u => u.status !== 'out' && !assigned.has(u.citizenid)).length,
            detachCount: attached.length,
            transporting: call.transportUnit === citizenid || attached.some(u => u.citizenid === call.transportUnit),
            signature: JSON.stringify(members.map(u => [u.citizenid, u.group, u.status === 'out', assigned.has(u.citizenid)])),
        }
    }
</script>

<script>
    import { board, clock, choose, assign } from '../lib/store.svelte.js'
    import { openMenu, requestCallMode } from '../lib/menu.svelte.js'
    import { act } from '../lib/nui.js'
    import { say } from '../lib/toast.svelte.js'
    import { sendBackup } from './Backup.svelte'
    import { ago, family, locationLabel, PRIORITY_TONE, SERVICE_LABEL, time } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'

    let { call, collapsed = false, expanded = false } = $props()
    let over = $state(false)

    const active = $derived(board.selected === call.id)
    const handover = $derived(board.me.service === 'hospital' && call.handover)

    const unread = $derived((call.callerUpdates || []).filter(entry => entry.seq > (board.seenCallerUpdates[call.id] || 0)).length)
    const allOnScene = $derived(call.units.length > 0 && call.units.every(u => u.arrived))
    const rail = $derived.by(() => {
        if (call.backup === 'code3') return { tone: 'red', label: 'CODE 3' }
        if (call.backup === 'code2') return { tone: 'amber', label: 'CODE 2' }
        if (call.cleared) return { tone: 'green', label: 'CODE 4' }
        if (call.priority === 1) return { tone: 'red', label: 'P1' }
        if (allOnScene) return { tone: 'blue', label: '10-97' }
        if (call.units.length) return { tone: 'amber', label: '10-77' }
        return { tone: PRIORITY_TONE[call.priority] || 'blue', label: '' }
    })

    // Never present a shared incident as having one channel when the crew is split.
    const callChannel = $derived.by(() => {
        const channels = new Set()
        for (const a of call.units) {
            const u = board.units.list.find(x => x.citizenid === a.citizenid)
            if (u?.channel && u.calls[0] === call.id) channels.add(u.channel)
        }
        return channels.size === 1 ? [...channels][0] : 0
    })

    function unitIcon(u) {
        const pos = board.positions[u.citizenid]
        if (pos && pos[3] && pos[3] !== 'foot') return pos[3]
        const live = board.units.list.find(x => x.citizenid === u.citizenid)
        if (live?.vehicle) return 'car'
        return 'user'
    }

    function drop(event) {
        over = false
        const cid = event.dataTransfer.getData('text/unit')
        if (cid && board.me.canAssign) assign(call.id, cid)
    }

    function onContext(event) {
        const me = board.me
        const { id, mine, backup, cleared, transportUnit, follows, shared, revision, callerNumber } = call
        const plate = call.vehicle?.plate
        const crew = patrol(board, call, me.citizenid)
        const groupSize = mine ? crew.detachCount : crew.attachCount
        const own = call.ownDistress || follows === me.citizenid
        const canBack = mine || me.canAssign || own
        const canClear = !['panic', 'backup'].includes(call.origin) || own || call.canEdit
        const emergency = backup === 'code3' || call.origin === 'panic'
        const others = board.calls.filter(c => c.id !== id && c.canEdit && c.service === call.service)
        function openCallMode(mode) {
            if (board.selected !== id) choose(id)
            requestCallMode(id, mode)
        }
        // Menu labels are snapshots. A partner may have changed the call before the click.
        function guard(action, valid = () => true) {
            return () => {
                const current = board.calls.find(c => c.id === id)
                if (!current || board.me?.citizenid !== me.citizenid || !valid(current)) {
                    say('Call #' + id + ' changed. Reopen its menu.', true)
                    return
                }
                action()
            }
        }
        const requestBackup = level => guard(() => sendBackup(level, id, revision), current =>
            current.backup === backup && current.cleared === cleared && current.follows === follows)
        const items = [
            {
                icon: call.mine ? 'x' : 'tick',
                label: call.mine
                    ? (groupSize > 1 ? `Detach group (${groupSize})` : 'Detach from call')
                    : (groupSize > 1 ? `Attach group (${groupSize})` : 'Attach to call'),
                active: !call.mine,
                disabled: mine ? crew.transporting : me.status === 'out',
                action: guard(() => act('attach', { id, detach: !!mine }), current =>
                    current.mine === mine && current.transportUnit === transportUnit &&
                    patrol(board, current, me.citizenid).signature === crew.signature),
            },
            {
                icon: 'pin',
                label: 'Set GPS waypoint',
                action: () => act('gps', { id }, 'GPS set'),
            },
            canBack && !emergency && {
                icon: 'backup',
                label: 'Request Backup (Code 3)',
                action: requestBackup('code3'),
            },
            canBack && !emergency && !backup && {
                icon: 'backup',
                label: 'Request Backup (Code 2)',
                action: requestBackup('code2'),
            },
            canBack && canClear && !cleared && {
                icon: 'tick',
                label: backup || emergency ? 'Clear backup (Code 4)' : 'Enough units (Code 4)',
                action: requestBackup('clear'),
            },
            { divider: true },
            me.plate && {
                icon: 'doc',
                label: 'Open MDT Report',
                action: () => act('openMdt', { kind: 'report', value: id, callId: id }),
            },
            ['ems', 'hospital'].includes(me.service) && {
                icon: 'medical',
                label: 'Treatment in MDT',
                action: () => act('openMdt', { kind: 'medical', callId: id }),
            },
            plate && me.plate && {
                icon: 'car',
                label: `Run ${plate} in MDT`,
                action: () => act('openMdt', { kind: 'plate', value: plate }),
            },
            call.callerNumber && {
                icon: 'phone',
                label: `Text caller (${call.callerNumber})`,
                action: guard(() => openCallMode('reply'), current => current.callerNumber === callerNumber),
            },
            me.service === 'ems' && mine && (!transportUnit || transportUnit === me.citizenid) && {
                icon: 'medical',
                label: call.handover ? 'Update transport' : 'Announce patient',
                action: guard(() => openCallMode('transport'), current => current.mine && current.transportUnit === transportUnit),
            },
            call.canEdit && { divider: true },
            call.canEdit && {
                icon: 'edit',
                label: 'Edit call',
                action: guard(() => openCallMode('edit'), current => current.canEdit),
            },
            call.canEdit && call.service !== 'hospital' && {
                icon: 'share',
                label: call.shared ? 'Stop sharing' : call.service === 'police' ? 'Share with EMS' : 'Share with police',
                action: guard(() => act('share', { id, share: !shared, revision }), current => current.canEdit && current.shared === shared),
            },
            call.canEdit && me.canAssign && others.length > 0 && {
                icon: 'arrow',
                label: 'Merge into another call…',
                action: guard(() => openCallMode('merge'), current => current.canEdit && board.me.canAssign),
            },
            call.canEdit && {
                icon: 'x',
                label: 'Close call…',
                danger: true,
                action: guard(() => openCallMode('close'), current => current.canEdit),
            },
        ]
        openMenu(event, {
            title: `${call.code || 'Call'} · #${id}`,
            subtitle: call.title || locationLabel(call),
            items,
        })
    }

    const visibleUnits = $derived(call.units.slice(0, 4))
    const extraUnits = $derived(Math.max(0, call.units.length - 4))
</script>

<button
    class={['call-card', { active, expanded, over, collapsed }]}
    aria-current={active}
    aria-expanded={expanded}
    data-call={call.id}
    style="--tone:var(--tone-{rail.tone})"
    onclick={() => choose(active ? null : call.id)}
    oncontextmenu={onContext}
    ondragover={(e) => { if (board.me.canAssign) { e.preventDefault(); over = true } }}
    ondragleave={() => over = false}
    ondrop={drop}
>
    <span class={['rail', { labelled: !!rail.label && !collapsed }]}>
        {#if rail.label && !collapsed}
            <span>{rail.label}</span>
        {/if}
    </span>

    <div class="content">
        <div class="top-row">
            <div class="top-left">
                <span class="cat-icon"><Icon name={family(call)} size={15} /></span>
                <span class="code-pill">{call.code || 'Call'}</span>
                {#if call.shared}
                    <span class="meta-tag">Shared</span>
                {:else if call.service !== board.me.service && board.me.service === 'dispatch'}
                    <span class="meta-tag">{SERVICE_LABEL[call.service]}</span>
                {/if}
                {#if call.tracker}
                    <span class="meta-tag tracker">Tracker</span>
                {/if}
            </div>

            <div class="top-right">
                {#if unread}
                    <span class="report-pill unread" aria-label="{unread} unread caller updates">
                        <Icon name="phone" size={11} />{unread} new
                    </span>
                {/if}
                {#if call.reports > 1}
                    <span class="report-pill" title="{call.reports} reports">
                        <Icon name="doc" size={11} />{call.reports}x
                    </span>
                {/if}
                {#if callChannel}
                    <span class="ch-pill">CH{callChannel}</span>
                {/if}
            </div>
        </div>

        <b class="call-title">{handover ? `${handover.label} · ${handover.condition}` : call.title || 'Untitled call'}</b>

        <div class="loc-row">
            <span class="truncate">{handover ? handover.note : locationLabel(call)}</span>
            <span class="num muted">#{call.id} · {collapsed ? ago(call.created, clock.now) : time(call.created).slice(0, 5)}</span>
        </div>

        {#if !collapsed && !expanded}
            {#if call.description && !handover}
                <div class="section">
                    <span class="sec-label">Description</span>
                    <div class="desc-well">{call.description}</div>
                </div>
            {/if}

            {#if call.units.length}
                <div class="section">
                    <span class="sec-label">Attached Units</span>
                    <div class="unit-chips">
                        {#each visibleUnits as u (u.citizenid)}
                            <span class={['u-chip', { mine: u.citizenid === board.me.citizenid }]}>
                                <Icon name={unitIcon(u)} size={12} />
                                {#if u.callsign}<span class="u-cs">{u.callsign}</span>{/if}
                                <span class="truncate">{u.name}</span>
                            </span>
                        {/each}
                        {#if extraUnits > 0}
                            <span class="u-chip more">+{extraUnits}</span>
                        {/if}
                    </div>
                </div>
            {/if}

            {#if call.vehicle}
                <div class="section">
                    <span class="sec-label">Vehicles Involved</span>
                    <div class={['veh-well', { stolen: call.vehicle.stolen }]}>
                        <span class="truncate">
                            {[call.vehicle.colour, call.vehicle.model].filter(Boolean).join(' ') || 'Vehicle'}
                            {#if call.vehicle.plate} — <span class="num">{call.vehicle.plate}</span>{/if}
                        </span>
                        {#if call.vehicle.stolen}<span class="stolen-tag">STOLEN</span>{/if}
                    </div>
                </div>
            {/if}
        {:else if collapsed && !expanded && call.units.length}
            <div class="compact-foot">
                <span class="sub">{call.mine ? 'You' + (call.units.length > 1 ? ` + ${call.units.length - 1}` : '') : `${call.units.length} ${call.units.length === 1 ? 'unit' : 'units'}`}</span>
            </div>
        {/if}
    </div>
</button>

<style>
    .call-card {
        display: flex;
        align-items: stretch;
        width: 100%;
        text-align: left;
        background: var(--card);
        border-radius: var(--radius-sm);
        box-shadow: inset 0 0 0 1px var(--line);
        overflow: hidden;
        transition: background-color 110ms var(--ease);
    }
    .call-card:hover { background: var(--card-hover); }
    .call-card.active, .call-card.over {
        background: var(--chosen);
        box-shadow: inset 0 0 0 1px var(--tone);
    }
    .call-card.expanded {
        border-bottom-left-radius: 0;
        border-bottom-right-radius: 0;
    }
    .call-card.expanded .call-title { display: block; overflow-wrap: anywhere; }
    .call-card.expanded .loc-row .truncate { white-space: normal; overflow-wrap: anywhere; }
    .report-pill.unread { color: var(--tone-amber); }

    .rail {
        flex: none;
        width: 4px;
        background: var(--tone);
        display: flex;
        align-items: center;
        justify-content: center;
    }
    .rail.labelled {
        width: 16px;
    }
    .rail > span {
        writing-mode: vertical-rl;
        transform: rotate(180deg);
        font: 800 9px/1 var(--font-mono);
        letter-spacing: 0.08em;
        color: var(--rail);
        white-space: nowrap;
        padding: 4px 0;
    }

    .content {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 4px;
        padding: 8px 10px;
    }
    .collapsed .content { padding: 7px 9px; gap: 2px; }

    .top-row {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 6px;
    }
    .top-left, .top-right {
        display: flex;
        align-items: center;
        gap: 5px;
        min-width: 0;
    }
    .cat-icon { color: var(--tone); display: inline-flex; flex: none; }

    .meta-tag {
        padding: 1px 5px;
        border-radius: 3px;
        font-size: 10px;
        font-weight: 600;
        background: var(--well);
        color: var(--text-muted);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .meta-tag.tracker { color: var(--tone-amber); }

    .report-pill {
        display: inline-flex;
        align-items: center;
        gap: 3px;
        padding: 1px 5px;
        border-radius: 3px;
        font: 600 10.5px/16px var(--font-mono);
        background: var(--well);
        color: var(--text-muted);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .ch-pill {
        padding: 1px 6px;
        border-radius: 3px;
        font: 700 10.5px/16px var(--font-mono);
        color: var(--tone);
        background: var(--well);
        box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--tone) 55%, var(--line));
    }

    .call-title {
        font-size: 13.5px;
        font-weight: 700;
        line-height: 1.3;
        color: var(--text);
        display: -webkit-box;
        -webkit-line-clamp: 2;
        line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
    }

    .loc-row {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 8px;
        font-size: 11.5px;
        color: var(--text-muted);
    }

    .section {
        display: flex;
        flex-direction: column;
        gap: 3px;
        margin-top: 2px;
    }
    .sec-label {
        font-size: 10.5px;
        font-weight: 600;
        color: var(--text-dim);
    }
    .desc-well {
        padding: 5px 7px;
        border-radius: var(--radius-sm);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
        font-size: 11.5px;
        line-height: 1.35;
        color: var(--text-muted);
        display: -webkit-box;
        -webkit-line-clamp: 2;
        line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
    }

    .unit-chips {
        display: flex;
        flex-wrap: wrap;
        gap: 4px;
    }
    .u-chip {
        display: inline-flex;
        align-items: center;
        gap: 4px;
        max-width: 100%;
        padding: 2px 6px;
        border-radius: 3px;
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
        font-size: 11px;
        color: var(--text-muted);
    }
    .u-chip.mine {
        background: var(--chosen);
        color: var(--text);
        box-shadow: inset 0 0 0 1px var(--border-strong);
    }
    .u-cs {
        font: 700 10.5px/1 var(--font-mono);
        color: var(--text);
    }
    .u-chip.more {
        font-weight: 700;
        color: var(--text);
    }

    .veh-well {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 6px;
        padding: 4px 7px;
        border-radius: var(--radius-sm);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
        font-size: 11.5px;
        font-weight: 600;
        color: var(--text);
    }
    .veh-well.stolen {
        box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--tone-red) 55%, var(--line));
    }
    .stolen-tag {
        flex: none;
        font: 700 9.5px/1 var(--font-mono);
        padding: 2px 4px;
        border-radius: 3px;
        background: color-mix(in srgb, var(--tone-red) 22%, var(--well));
        color: var(--tone-red);
    }
    .compact-foot { display: flex; justify-content: flex-end; }
</style>

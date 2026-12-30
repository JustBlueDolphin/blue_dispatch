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

    let { call, collapsed = false, driving = false, expanded = false } = $props()
    let over = $state(false)

    const active = $derived(board.selected === call.id)
    const handover = $derived(board.me.service === 'hospital' && call.handover)

    const unread = $derived((call.callerUpdates || []).filter(entry => entry.seq > (board.seenCallerUpdates[call.id] || 0)).length)
    const arrival = $derived(call.units.some(u => u.arrived))
    const response = $derived(arrival ? 'On scene' : call.units.length ? 'Assigned' : 'Unassigned')
    const backup = $derived(call.backup === 'code3' ? 'Code 3' : call.backup === 'code2' ? 'Code 2' : call.cleared ? 'Code 4' : '')
    const tone = $derived(PRIORITY_TONE[call.priority] || 'blue')
    function readUpdates() {
        if (!active) choose(call.id)
        requestCallMode(call.id, 'updates')
    }

    // Never present a shared incident as having one channel when the crew is split.
    const callChannel = $derived.by(() => {
        const channels = new Set()
        for (const a of call.units) {
            const u = board.units.list.find(x => x.citizenid === a.citizenid)
            if (u?.channel && u.calls[0] === call.id) channels.add(u.channel)
        }
        return channels.size === 1 ? [...channels][0] : 0
    })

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
                label: 'Set GPS',
                action: () => act('gps', { id }, 'GPS set'),
            },
            canBack && !emergency && {
                icon: 'backup',
                label: 'Request backup (Code 3)',
                action: requestBackup('code3'),
            },
            canBack && !emergency && !backup && {
                icon: 'backup',
                label: 'Request backup (Code 2)',
                action: requestBackup('code2'),
            },
            canBack && canClear && !cleared && {
                icon: 'tick',
                label: backup || emergency ? 'Clear backup (Code 4)' : 'Enough units (Code 4)',
                action: requestBackup('clear'),
            },
            { divider: true },
            me.plate && me.mdt?.reports !== false && {
                icon: 'doc',
                label: 'Open MDT report',
                action: () => act('openMdt', { kind: 'report', value: id, callId: id }),
            },
            ['ems', 'hospital'].includes(me.service) && me.mdt?.medical !== false && {
                icon: 'medical',
                label: 'Treatment in MDT',
                action: () => act('openMdt', { kind: 'medical', callId: id }),
            },
            plate && me.plate && me.mdt?.shortcuts !== false && {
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

    const units = $derived(call.units.slice(0, 2).map(u => u.callsign || u.name).join(' · '))
</script>

<div class={['incident', { expanded, active, collapsed, over }]} style="--tone:var(--tone-{tone})">
    <button
        class={['call-card', { active, expanded, over, collapsed, driving }]}
        aria-current={active}
        aria-expanded={board.console ? undefined : expanded}
        data-call={call.id}
        onclick={() => choose(active ? null : call.id)}
        oncontextmenu={onContext}
        ondragover={(e) => { if (board.me.canAssign) { e.preventDefault(); over = true } }}
        ondragleave={() => over = false}
        ondrop={drop}
    >
        <span class={['meta', { unread }]}>
            <strong class="tone">P{call.priority}</strong>
            <Icon name={family(call)} size={14} />
            <span class="code">{call.code || 'Call'}</span>
            <span>#{call.id}</span>
            <span class="time">{collapsed ? ago(call.created, clock.now) : time(call.created).slice(0, 5)}</span>
            {#if !unread}<span class="chevron" aria-hidden="true"></span>{/if}
        </span>
        <b class="call-title">{handover ? `${handover.label} · ${handover.condition}` : call.title || 'Untitled call'}</b>
        <span class="location truncate">{handover ? handover.note : locationLabel(call)}</span>
        <span class="response">
            <strong class={{ mine: call.mine }}>{call.mine ? 'You · ' : ''}{response}</strong>
            {#if backup}<strong class={call.cleared ? 'cleared' : 'amber'}>{backup}</strong>{/if}
            {#if call.vehicle?.stolen}<strong class="error">Stolen</strong>{/if}
            {#if call.tracker}<span>Tracker</span>{/if}
            {#if call.shared}<span>Shared</span>
            {:else if board.me.service === 'dispatch'}<span>{SERVICE_LABEL[call.service]}</span>{/if}
            {#if callChannel}<span class="num">CH{callChannel}</span>{/if}
            {#if !collapsed}
                {#if call.reports > 1}<span>{call.reports} reports</span>{/if}
                {#if units}<span class="truncate">{units}{call.units.length > 2 ? ' +' + (call.units.length - 2) : ''}</span>{/if}
            {/if}
        </span>
    </button>
    {#if unread}
        <button class="unread-link" aria-label="Read {unread} new updates for call #{call.id}" onclick={readUpdates} oncontextmenu={onContext}>
            <Icon name="phone" size={13}/>{unread} new
        </button>
    {/if}
</div>

<style>
    .incident {
        position: relative;
        background: var(--card);
        border-radius: var(--radius-sm);
        border-left: 3px solid var(--tone);
        transition: background-color 110ms var(--ease);
    }
    .incident:hover { background: var(--card-hover); }
    .incident.active, .incident.over { background: var(--chosen); box-shadow: inset 0 0 0 1px var(--tone); }
    .incident.expanded { border-radius: var(--radius-sm) var(--radius-sm) 0 0; }
    .call-card {
        display: grid;
        grid-template-columns: minmax(0, 1fr);
        gap: 4px;
        width: 100%;
        padding: 8px 12px;
        text-align: left;
        border-radius: inherit;
    }
    .call-card.driving { gap: 2px; }
    .call-card.collapsed { gap: 0; padding-block: 4px; }
    .meta, .response, .unread-link {
        display: flex;
        align-items: center;
        gap: 8px;
        font-size: 12px;
        line-height: 18px;
        color: var(--text-muted);
    }
    .meta { font-family: var(--font-mono); white-space: nowrap; }
    .meta.unread { padding-right: 76px; }
    .code { color: var(--text); text-overflow: ellipsis; overflow: hidden; }
    .time { margin-left: auto; }
    .response { flex-wrap: wrap; row-gap: 0; }
    .response strong { font-weight: 600; }
    .mine, .cleared { color: var(--tone-green); }
    .call-title { font-size: 15px; line-height: 1.3; font-weight: 650; color: var(--text); overflow-wrap: anywhere; }
    .collapsed .call-title { font-size: 14px; }
    .call-card:not(.expanded) .call-title { display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
    .location { color: var(--text-muted); font-size: 13px; line-height: 18px; }
    .expanded .location { white-space: normal; overflow-wrap: anywhere; }
    .chevron { width: 7px; height: 7px; border: solid currentColor; border-width: 0 1.5px 1.5px 0; transform: translateY(-2px) rotate(45deg); }
    .expanded .chevron { transform: translateY(2px) rotate(225deg); }
    .unread-link {
        position: absolute;
        top: 3px;
        right: 8px;
        min-height: 28px;
        border-radius: var(--radius-sm);
        color: var(--tone-amber);
        font-weight: 650;
        padding: 0 4px;
        gap: 4px;
    }
    .collapsed .unread-link { top: 0; }
    .unread-link:hover { background: var(--well); }
</style>

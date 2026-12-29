<script>
    import { Button, Toggle, Row, Input, Key } from '$kit'
    import { board, choose, assign, preference, statusList, statusOf } from '../lib/store.svelte.js'
    import { openMenu } from '../lib/menu.svelte.js'
    import { SERVICE_LABEL, PRIORITY_TONE, services } from '../lib/format.js'
    import { act } from '../lib/nui.js'
    import { tone } from '../lib/tone.js'
    import Icon from '../lib/Icon.svelte'
    import { patrol } from './CallCard.svelte'
    import Backup from './Backup.svelte'
    import Transport from './Transport.svelte'
    import Wanted from './Wanted.svelte'
    import Beds from './Beds.svelte'

    const me = $derived(board.me)
    let jobFilter = $state('all')
    let drawer = $state('') // '' | 'backup' | 'transport' | 'broadcast' | 'wanted' | 'beds'

    let text = $state('')
    let target = $state('')
    let sending = $state(false)
    let volume = $state(board.prefs.volume)
    let limit = $state(board.prefs.readerLimit)
    const validLimit = $derived(Number.isInteger(+limit) && limit !== '' && limit != null && +limit >= 0 && +limit <= 250)

    const counts = $derived(board.units.counts)
    const callById = $derived(new Map(board.calls.map(c => [c.id, c])))

    const filteredUnits = $derived(
        jobFilter === 'all'
            ? board.units.list
            : board.units.list.filter(u => u.service === jobFilter)
    )

    // Group explicitly paired patrol units first (leader at index 0), otherwise group same-vehicle occupants.
    const groups = $derived.by(() => {
        const rows = new Map()
        for (const u of filteredUnits) {
            const key = u.group ? 'grp:' + u.group : (u.vehicle ? 'car:' + u.vehicle : 'unit:' + u.citizenid)
            if (!rows.has(key)) rows.set(key, [])
            rows.get(key).push(u)
        }
        return [...rows.values()].map(list =>
            list.length > 1 ? list.slice().sort((a, b) => +(!!b.groupLeader) - +(!!a.groupLeader)) : list
        )
    })

    const myStatuses = $derived(statusList(me))
    const canGroup = $derived(!['dispatch', 'hospital'].includes(me.service))

    function toggleDrawer(name) {
        if (name === 'prefs') {
            board.personal = !board.personal
            drawer = ''
            return
        }
        board.personal = false
        drawer = drawer === name ? '' : name
    }

    function leaveGroupItem() {
        const group = me.group
        return group && {
            icon: 'x', label: 'Leave patrol group', danger: true,
            valid: () => me.group === group,
            action: () => act('leaveGroup', {}, 'Left patrol group'),
        }
    }

    function openHeaderMenu(e) {
        openMenu(e, {
            title: 'Unit Actions',
            subtitle: `${me.callsign || me.name} · ${SERVICE_LABEL[me.service]}`,
            items: [
                leaveGroupItem(),
                me.group && { divider: true },
                { icon: 'backup', label: 'Request backup…', active: drawer === 'backup', action: () => toggleDrawer('backup') },
                me.service === 'ems' && { icon: 'medical', label: 'Hospital transport…', active: drawer === 'transport', action: () => toggleDrawer('transport') },
                me.canAssign && { icon: 'megaphone', label: 'Broadcast to units…', active: drawer === 'broadcast', action: () => toggleDrawer('broadcast') },
                { divider: true },
                me.plate && !board.console && { icon: 'wanted', label: 'Wanted & BOLOs', active: drawer === 'wanted', action: () => toggleDrawer('wanted') },
                (board.beds || me.service === 'hospital') && { icon: 'beds', label: 'Hospital beds', active: drawer === 'beds', action: () => toggleDrawer('beds') },
                { icon: 'gear', label: 'Alert preferences', active: board.personal, action: () => toggleDrawer('prefs') },
                { divider: true },
                { icon: 'panic', label: 'Send Panic Alarm', danger: true, action: () => act('panic', {}, 'Panic sent') },
            ],
        })
    }

    function assignmentItems(unit) {
        const call = callById.get(board.selected)
        if (!me.canAssign || !call) return []
        const { id, transportUnit } = call
        const { citizenid, group } = unit
        const crew = patrol(board, call, citizenid)
        const detach = call.units.some(a => a.citizenid === citizenid)
        const count = detach ? crew.detachCount : crew.attachCount
        const item = (label, scope) => ({
            icon: detach ? 'x' : 'tick',
            label,
            danger: detach,
            disabled: detach ? (scope === 'individual' ? transportUnit === citizenid : crew.transporting) : unit.status === 'out',
            valid: () => {
                const current = callById.get(id)
                return current && me.canAssign && board.selected === id && current.transportUnit === transportUnit &&
                    patrol(board, current, citizenid).signature === crew.signature
            },
            action: () => assign(id, citizenid, detach, scope),
        })
        if (!group) return [{ divider: true }, item(detach ? `Remove from #${id}` : `Assign to #${id}`)]
        return [
            { divider: true },
            item(detach ? `Remove group (${count}) from #${id}` : `Assign group (${count}) to #${id}`),
            item(detach ? `Remove officer only from #${id}` : `Assign officer only to #${id}`, 'individual'),
        ]
    }

    function openUnitMenu(e, u) {
        const s = statusOf(u.service, u.status)
        const { citizenid, group, channel } = u
        const { group: myGroup, channel: radio1, channel2: radio2 } = me
        const currentUnit = () => board.units.list.find(row => row.citizenid === citizenid)
        const isSelf = citizenid === me.citizenid
        const sameGroup = !!myGroup && myGroup === group
        const canJoinTarget = !isSelf && canGroup && u.service === me.service && !sameGroup
        const callItems = u.calls.flatMap((id, i) => {
            const call = callById.get(id)
            if (!call) return []
            const crew = patrol(board, call, me.citizenid)
            const linked = () => currentUnit()?.calls.includes(id) && callById.has(id)
            return [
                {
                    icon: 'bell',
                    label: `View ${call.code} · #${id}`,
                    hint: i === 0 && u.calls.length > 1 ? 'Primary' : '',
                    valid: linked,
                    action: () => choose(id),
                },
                !call.mine && {
                    icon: 'tick',
                    label: myGroup ? `Attach group (${crew.attachCount}) to #${id}` : `Attach to ${call.code} · #${id}`,
                    disabled: me.status === 'out',
                    valid: () => linked() && !callById.get(id).mine && me.group === myGroup &&
                        patrol(board, callById.get(id), me.citizenid).signature === crew.signature,
                    action: () => act('attach', { id, detach: false }),
                },
            ]
        })

        openMenu(e, {
            title: `${u.callsign ? u.callsign + ' · ' : ''}${u.name}`,
            subtitle: `${u.dept || SERVICE_LABEL[u.service]} · ${s.label}${u.group ? ' · In group' : ''}`,
            items: [
                canJoinTarget && {
                    icon: 'user',
                    label: `Join ${u.callsign || u.name}'s unit`,
                    hint: 'Group',
                    active: true,
                    valid: () => me.group === myGroup && currentUnit()?.service === me.service && currentUnit().group === group,
                    action: () => act('joinGroup', { citizenid }, `Joined ${u.callsign || u.name}'s unit`),
                },
                (sameGroup || isSelf) && leaveGroupItem(),
                (canJoinTarget || sameGroup || (isSelf && me.group)) && { divider: true },
                !isSelf && u.status !== 'out' && u.service !== 'hospital' && me.service !== 'hospital' && {
                    icon: 'pin',
                    label: 'Set GPS to unit',
                    valid: () => currentUnit() && currentUnit().status !== 'out',
                    action: () => act('locate', { citizenid }, 'GPS set'),
                },
                !isSelf && channel && ![radio1, radio2].includes(channel) && {
                    icon: 'tower',
                    label: `Join their radio (CH${channel})`,
                    hint: 'R1',
                    valid: () => currentUnit()?.channel === channel && me.channel === radio1 && me.channel2 === radio2,
                    action: () => act('joinRadio', { channel, slot: 1 }, `Joined CH ${channel}`),
                },
                ...assignmentItems(u),
                callItems.length && { divider: true },
                ...callItems,
                { divider: true },
                {
                    icon: 'user',
                    label: 'Open profile in MDT',
                    valid: currentUnit,
                    action: () => act('openMdt', { kind: 'person', value: citizenid }),
                },
            ],
        })
    }

    function onUnitClick(e, u) {
        if (board.console) choose(null, board.unit === u.citizenid ? null : u.citizenid)
        else openUnitMenu(e, u)
    }

    async function broadcast() {
        if (sending || !text.trim()) return
        sending = true
        const ok = await act('broadcast', { text: text.trim(), service: target || undefined }, 'Broadcast sent')
        sending = false
        if (ok) { text = ''; drawer = '' }
    }
</script>

<section class="mdt-panel units-panel" aria-label="Available units">
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <header class="mdt-head" oncontextmenu={openHeaderMenu}>
        <span class="head-icon"><Icon name="shield" size={16} /></span>
        <span class="mdt-head-title">Available Units</span>

        <select class="job-select" aria-label="Filter by job" bind:value={jobFilter}>
            <option value="all">All</option>
            <option value="police">Police</option>
            <option value="ems">EMS</option>
            <option value="dispatch">Dispatch</option>
            <option value="hospital">Hospital</option>
        </select>

        <div class="unit-tools">
            <button class="tool panic-btn" title="Send panic alarm" aria-label="Panic alarm" onclick={() => act('panic', {}, 'Panic sent')}>
                <Icon name="panic" size={14} />
            </button>
            <button class={['tool', { current: !!drawer || board.personal }]} title="More unit actions (or right-click header)" aria-label="Unit actions menu" aria-haspopup="menu" onclick={openHeaderMenu}>
                <Icon name="more" size={15} />
            </button>
        </div>
    </header>

    <div class="sub-strip">
        <div class="counts">
            <span>Dispatch: <b>{counts.dispatch ?? 0}</b></span>
            <span>Police: <b>{counts.police ?? 0}</b></span>
            <span>EMS: <b>{counts.ems ?? 0}</b></span>
            {#if counts.hospital != null}
                <span>Hosp: <b>{counts.hospital}</b></span>
            {/if}
        </div>
        <div class="status-pills">
            {#each myStatuses as s (s.value)}
                <button
                    class={['st-pill', { on: me.status === s.value }]}
                    title="{s.code ? s.code + ' · ' : ''}{s.label}"
                    aria-pressed={me.status === s.value}
                    style="--tone:var(--tone-{s.tone})"
                    onclick={() => act('status', { value: s.value })}
                >
                    {s.code || s.label.slice(0, 5)}
                </button>
            {/each}
        </div>
    </div>

    {#if board.personal}
        <div class="scroll drawer-body stack text-sm">
            <div class="spread">
                <span class="section-title">Alert preferences</span>
                <button class="inline-action" onclick={() => board.personal = false}>Done</button>
            </div>
            <Row label="New-call popups" description="Urgent alerts still appear."><Toggle checked={!board.prefs.muted} onchange={v => preference({ muted: !v })} /></Row>
            <div class="sheet">
                <label><span class="spread"><b>Tone volume</b><span class="num">{volume}%</span></span>
                    <input type="range" min="0" max="100" bind:value={volume} onchange={e => preference({ volume: +e.currentTarget.value })} />
                </label>
                <Button size="sm" variant="outline" onclick={() => tone('assigned', volume)}>Test assignment tone</Button>
            </div>
            {#if me.service !== 'hospital'}<Row label="Route to assigned calls"><Toggle checked={board.prefs.route} onchange={v => preference({ route: v })} /></Row>{/if}
            {#if me.service === 'police'}
                <Row label="Plate reader" description="Scan vehicles ahead and behind."><Toggle checked={board.prefs.reader} onchange={v => preference({ reader: v })} /></Row>
                <Button size="sm" variant="outline" disabled={!board.reader || !(board.focus || board.console)}
                    onclick={() => board.positionReader = true}>Position plate reader</Button>
                {#if !board.reader}<p class="sub">Enable the reader in a patrol vehicle to position it.</p>{/if}
                <div class="sheet">
                    <Input label="Speed alert limit" type="number" hint="0 to 250 in HUD units · 0 turns off" bind:value={limit} />
                    <Button size="sm" disabled={!validLimit || +limit === board.prefs.readerLimit} onclick={() => preference({ readerLimit: +limit })}>Save speed limit</Button>
                    {#if !validLimit}<p class="error">Use a whole number from 0 to 250.</p>{/if}
                    <p class="line sub"><Key>[</Key> Toggle reader <Key>]</Key> Lock rows</p>
                </div>
            {/if}
        </div>
    {:else if drawer}
        <div class="scroll drawer-body text-sm">
            {#if drawer === 'backup'}<Backup done={() => drawer = ''} />
            {:else if drawer === 'transport'}<Transport done={() => drawer = ''} />
            {:else if drawer === 'wanted'}
                <div class="spread pb-2"><span class="section-title">Wanted & BOLOs</span><button class="inline-action" onclick={() => drawer = ''}>Close</button></div>
                <Wanted compact />
            {:else if drawer === 'beds'}
                <div class="spread pb-2"><span class="section-title">Hospital Beds</span><button class="inline-action" onclick={() => drawer = ''}>Close</button></div>
                {#if board.beds}<Beds />{:else}<p class="empty">Waiting for the bed board…</p>{/if}
            {:else if drawer === 'broadcast'}
                <fieldset disabled={sending} class="sheet">
                    <div class="spread"><b>Broadcast to units</b><button class="inline-action" onclick={() => drawer = ''}>Cancel</button></div>
                    <label><span class="caption">Service</span><select bind:value={target}><option value="">All services</option>{#each services as s}<option value={s.value}>{s.label}</option>{/each}</select></label>
                    <label><span class="caption">Message</span><textarea rows="3" maxlength="240" bind:value={text}></textarea></label>
                    <Button size="sm" disabled={!text.trim()} onclick={broadcast}>{sending ? 'Sending…' : 'Send broadcast'}</Button>
                </fieldset>
            {/if}
        </div>
    {:else}
        <div class="scroll unit-list">
            {#each groups as group (group[0].citizenid)}
                {const isPatrolGroup = $derived(group.length > 1 && !!group[0].group)}
                {const isMyGroup = $derived(isPatrolGroup && group[0].group === me.group)}
                <div class={['u-group', { shared: group.length > 1, 'my-group': isMyGroup }]}>
                    {#if isPatrolGroup}
                        <div class="group-bar">
                            <span class="group-label">Unit Group · {group.length}</span>
                            {#if isMyGroup}
                                <button class="group-leave" onclick={() => act('leaveGroup', {}, 'Left patrol group')}>Leave</button>
                            {/if}
                        </div>
                    {/if}
                    {#each group as u, j (u.citizenid)}
                        {const s = $derived(statusOf(u.service, u.status))}
                        {const active = $derived(board.console && board.unit === u.citizenid)}
                        {const pos = $derived(board.positions[u.citizenid])}
                        {const primaryCall = $derived(u.calls.length ? callById.get(u.calls[0]) : null)}
                        <button
                            class={['u-row', { active, indent: j > 0, 'is-me': u.citizenid === me.citizenid }]}
                            style="--tone:var(--tone-{s.tone})"
                            title="Click or right-click for unit actions (Join unit, GPS, MDT)"
                            aria-haspopup={board.console ? undefined : 'menu'}
                            onclick={(e) => onUnitClick(e, u)}
                            oncontextmenu={(e) => openUnitMenu(e, u)}
                            draggable={board.console && board.me.canAssign}
                            ondragstart={(e) => e.dataTransfer.setData('text/unit', u.citizenid)}
                        >
                            <span class="u-rail"></span>
                            <span class="u-icon" title={s.label}>
                                <Icon name={pos && pos[3] !== 'foot' ? pos[3] : u.vehicle ? 'car' : 'user'} size={14} />
                            </span>

                            {#if primaryCall}
                                <span class="code-pill" style="--tone:var(--tone-{PRIORITY_TONE[primaryCall.priority]})"
                                    title="Primary call #{primaryCall.id} · {primaryCall.title}">
                                    {primaryCall.code} #{primaryCall.id}{u.calls.length > 1 ? ' +' + (u.calls.length - 1) : ''}
                                </span>
                            {/if}

                            <span class="u-ident">
                                {#if u.callsign}<span class="u-cs">{u.callsign}</span>{/if}
                                <span class="u-name truncate">{u.name}</span>
                            </span>

                            <span class="u-channels">
                                {#if u.channel}<span class="ch-tag">CH{u.channel}</span>{/if}
                                {#if u.channel2}<span class="ch-tag">CH{u.channel2}</span>{/if}
                            </span>
                        </button>
                    {/each}
                </div>
            {:else}
                <div class="empty"><strong>No units on duty</strong>Units appear here when they sign on.</div>
            {/each}
        </div>
    {/if}
</section>

<style>
    .units-panel { flex: 1; min-height: 0; }
    .head-icon { color: var(--tone-blue); display: inline-flex; }

    .job-select {
        height: 24px;
        width: auto;
        padding: 0 6px;
        font-size: 11.5px;
        font-weight: 600;
        margin-left: auto;
    }

    .unit-tools {
        display: flex;
        align-items: center;
        gap: 2px;
    }
    .unit-tools .tool { width: 24px; height: 24px; }
    .panic-btn { color: var(--tone-red); }
    .panic-btn:hover { background: var(--red-dark); color: #fff; }

    .sub-strip {
        flex: none;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: 6px;
        padding: 6px 9px;
        background: var(--card);
        border-bottom: 1px solid var(--line);
    }
    .counts {
        display: flex;
        align-items: center;
        gap: 8px;
        font-size: 11px;
        color: var(--text-dim);
    }
    .counts b { color: var(--text); font-family: var(--font-mono); }

    .status-pills {
        display: flex;
        align-items: center;
        gap: 3px;
    }
    .st-pill {
        padding: 2px 6px;
        border-radius: 3px;
        font: 700 10.5px/15px var(--font-mono);
        color: var(--text-muted);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .st-pill:hover:not(.on) { background: var(--card-hover); color: var(--text); }
    .st-pill.on {
        background: var(--chosen);
        color: var(--text);
        box-shadow: inset 0 0 0 1px var(--tone);
    }

    .drawer-body { padding: 9px 10px; }

    .unit-list {
        display: flex;
        flex-direction: column;
        gap: 4px;
        padding: 6px 8px;
    }
    .u-group {
        display: flex;
        flex-direction: column;
        gap: 2px;
    }
    .u-group.shared {
        padding: 3px;
        border-radius: var(--radius-sm);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .u-group.my-group {
        box-shadow: inset 0 0 0 1px var(--border-strong);
    }
    .group-bar {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 2px 5px 3px;
    }
    .group-label {
        font: 700 10px/1 var(--font);
        letter-spacing: 0.05em;
        text-transform: uppercase;
        color: var(--tone-blue);
    }
    .group-leave {
        font-size: 10.5px;
        font-weight: 600;
        color: var(--tone-red);
    }
    .group-leave:hover { text-decoration: underline; }

    .u-row {
        display: flex;
        align-items: center;
        gap: 6px;
        width: 100%;
        min-height: 34px;
        padding: 4px 8px 4px 0;
        border-radius: var(--radius-sm);
        background: var(--card);
        box-shadow: inset 0 0 0 1px var(--line);
        text-align: left;
        overflow: hidden;
    }
    .u-row:hover { background: var(--card-hover); }
    .u-row.active { background: var(--chosen); box-shadow: inset 0 0 0 1px var(--border-strong); }
    .u-row.indent { padding-left: 10px; }
    .u-row.is-me .u-cs {
        background: var(--chosen);
        box-shadow: inset 0 0 0 1px var(--border-strong);
    }

    .u-rail {
        flex: none;
        align-self: stretch;
        width: 4px;
        margin: -4px 0;
        background: var(--tone);
    }
    .u-icon {
        flex: none;
        color: var(--text-muted);
        display: inline-flex;
        padding-left: 4px;
    }
    .u-ident {
        flex: 1;
        min-width: 0;
        display: flex;
        align-items: center;
        gap: 5px;
    }
    .u-cs {
        flex: none;
        padding: 1px 5px;
        border-radius: 3px;
        font: 700 10.5px/15px var(--font-mono);
        background: var(--well);
        color: var(--text);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .u-name {
        font-size: 12px;
        font-weight: 600;
        color: var(--text);
    }
    .u-channels {
        flex: none;
        display: flex;
        align-items: center;
        gap: 3px;
    }
    .ch-tag {
        padding: 1px 5px;
        border-radius: 3px;
        font: 700 10px/15px var(--font-mono);
        color: var(--text-muted);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
    }
</style>

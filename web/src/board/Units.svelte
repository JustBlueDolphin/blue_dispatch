<script>
    import { tick } from 'svelte'
    import Appearance from './Appearance.svelte'
    import { Button, Toggle, Row, Input, Key } from '$kit'
    import { board, choose, assign, preference, statusList, statusOf } from '../lib/store.svelte.js'
    import { openMenu } from '../lib/menu.svelte.js'
    import { SERVICE_LABEL, PRIORITY_TONE, availableCount, services } from '../lib/format.js'
    import { act } from '../lib/nui.js'
    import { tone } from '../lib/tone.js'
    import Icon from '../lib/Icon.svelte'
    import { patrol } from './CallCard.svelte'
    import Backup from './Backup.svelte'
    import Transport from './Transport.svelte'
    import Wanted from './Wanted.svelte'
    import Beds from './Beds.svelte'

    const me = $derived(board.me)
    const wantedLabel = $derived(me.mdt?.bulletins === false ? 'Wanted vehicles' : 'Wanted & BOLOs')
    let jobFilter = $state('all')
    let { drawer = $bindable(''), driving = false } = $props()
    let actionButton = $state()
    let form = $state()
    const editing = $derived(board.personal || !!drawer)
    const filter = $derived(driving ? 'all' : jobFilter)

    let text = $state('')
    let target = $state('')
    let sending = $state(false)
    let volume = $state(board.prefs.volume)
    let limit = $state(board.prefs.readerLimit)
    const validLimit = $derived(Number.isInteger(+limit) && limit !== '' && limit != null && +limit >= 0 && +limit <= 250)

    const counts = $derived(board.units.counts)
    const callById = $derived(new Map(board.calls.map(c => [c.id, c])))

    const filteredUnits = $derived(
        filter === 'all'
            ? board.units.list
            : board.units.list.filter(u => u.service === filter)
    )

    // Group explicitly paired patrol units first (leader at index 0), otherwise group same-vehicle occupants.
    const groups = $derived.by(() => {
        const rows = new Map()
        for (const u of filteredUnits) {
            const key = u.group ? 'grp:' + u.group : (u.vehicle ? 'car:' + u.vehicle : 'unit:' + u.citizenid)
            if (!rows.has(key)) rows.set(key, [])
            rows.get(key).push(u)
        }
        const grouped = [...rows.values()]
        for (const group of grouped) {
            if (group.length > 1) group.sort((a, b) => Number(!!b.groupLeader) - Number(!!a.groupLeader))
        }
        // With no mouse, put the player's crew in the visible part of the list.
        const mine = grouped.findIndex(group => group.some(u => u.citizenid === me.citizenid))
        if (mine > 0) grouped.unshift(...grouped.splice(mine, 1))
        return grouped
    })

    const myStatuses = $derived(statusList(me))
    const canGroup = $derived(!['dispatch', 'hospital'].includes(me.service))

    function closeDrawer() {
        board.personal = false
        drawer = ''
        tick().then(() => actionButton?.focus({ preventScroll: true }))
    }

    function toggleDrawer(name) {
        if (drawer === name || (name === 'prefs' && board.personal)) return closeDrawer()
        board.personal = name === 'prefs'
        drawer = board.personal ? '' : name
        tick().then(() => {
            if (!form || driving) return
            form.scrollTop = 0
            form.focus({ preventScroll: true })
        })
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
            title: 'Unit actions',
            subtitle: `${me.callsign || me.name} · ${SERVICE_LABEL[me.service]}`,
            items: [
                leaveGroupItem(),
                me.group && { divider: true },
                { icon: 'backup', label: 'Request backup…', active: drawer === 'backup', action: () => toggleDrawer('backup') },
                me.service === 'ems' && { icon: 'medical', label: 'Hospital transport…', active: drawer === 'transport', action: () => toggleDrawer('transport') },
                me.canAssign && { icon: 'megaphone', label: 'Broadcast to units…', active: drawer === 'broadcast', action: () => toggleDrawer('broadcast') },
                { divider: true },
                me.plate && !board.console && { icon: 'wanted', label: wantedLabel, active: drawer === 'wanted', action: () => toggleDrawer('wanted') },
                (board.beds || me.service === 'hospital') && { icon: 'beds', label: 'Hospital beds', active: drawer === 'beds', action: () => toggleDrawer('beds') },
                { icon: 'gear', label: 'Alert preferences', hint: 'Display', active: board.personal, action: () => toggleDrawer('prefs') },
                { divider: true },
                { icon: 'panic', label: 'Send panic alarm', danger: true, action: () => act('panic', {}, 'Panic sent') },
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
                callItems.length && { divider: true, label: 'Linked calls' },
                ...callItems,
                { divider: true },
                me.mdt?.shortcuts !== false && {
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
        if (ok) {
            text = ''
            if (drawer === 'broadcast') closeDrawer()
        }
    }
</script>

<section class="mdt-panel units-panel" aria-label="Units on duty">
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <header class="mdt-head" oncontextmenu={openHeaderMenu}>
        <span class="head-icon"><Icon name="shield" size={16} /></span>
        <span class="mdt-head-title">Units on duty</span>
        {#if !driving}
            {#if !editing}
                <select class="job-select" aria-label="Filter by job" bind:value={jobFilter}>
                    <option value="all">All ({board.units.list.length})</option>
                    {#each Object.entries(SERVICE_LABEL) as [value, label]}
                        <option {value}>{label} ({counts[value] ?? 0})</option>
                    {/each}
                </select>
            {/if}
            <div class="unit-tools">
                <button class="tool panic-btn" title="Send panic alarm" aria-label="Send panic alarm" onclick={() => act('panic', {}, 'Panic sent')}>
                    <Icon name="panic" size={18} />
                </button>
                <button class={['tool', { current: editing }]} bind:this={actionButton} title="More unit actions (or right-click header)"
                    aria-label="Unit actions menu" aria-haspopup="menu" onclick={openHeaderMenu}>
                    <Icon name="more" size={16} />
                </button>
            </div>
        {/if}
    </header>

    {#if !editing || driving}
        <div class="sub-strip">
            <div class="spread counts">
                <span>{filter === 'all' ? 'All services' : SERVICE_LABEL[filter]} · {filteredUnits.length} on duty</span>
                <span title="Available responders with no assigned calls">{availableCount(filteredUnits)} available</span>
            </div>
            {#if !driving && myStatuses.length}
                <div class="status-pills" role="group" aria-label="Your current status">
                    {#each myStatuses as s (s.value)}
                        <button
                            class={['st-pill', { on: me.status === s.value }]}
                            title="{s.code ? s.code + ' · ' : ''}{s.label}"
                            aria-label="{s.code ? s.code + ' · ' : ''}{s.label}"
                            aria-pressed={me.status === s.value}
                            style="--tone:var(--tone-{s.tone})"
                            onclick={() => act('status', { value: s.value })}
                        >
                            {s.code || s.label}
                        </button>
                    {/each}
                </div>
            {/if}
        </div>
        {#key driving}
            <div class="scroll unit-list">
                {#each groups as group (group[0].citizenid)}
                    {const isPatrolGroup = $derived(group.length > 1 && !!group[0].group)}
                    {const isMyGroup = $derived(isPatrolGroup && group[0].group === me.group)}
                    <div class="u-group">
                        {#if isPatrolGroup}
                            <div class="group-bar">
                                <span>{isMyGroup ? 'Your crew' : 'Patrol group'} · {group.length}</span>
                                {#if isMyGroup && !driving}
                                    <button class="group-leave" aria-label="Leave patrol group" onclick={() => act('leaveGroup', {}, 'Left patrol group')}>Leave</button>
                                {/if}
                            </div>
                        {/if}
                        {#each group as u (u.citizenid)}
                            {const s = $derived(statusOf(u.service, u.status))}
                            {const active = $derived(board.console && board.unit === u.citizenid)}
                            {const pos = $derived(board.positions[u.citizenid])}
                            {const primaryCall = $derived(callById.get(u.calls[0]))}
                            {const channels = $derived([u.channel, u.channel2].filter(Boolean).map(c => 'CH' + c).join(' · '))}
                            <button
                                class={['u-row', { active, 'is-me': u.citizenid === me.citizenid }]}
                                style="--tone:var(--tone-{s.tone})"
                                title={[u.callsign, u.name, s.label, channels, ...u.calls.map(id => '#' + id)].filter(Boolean).join(' · ')}
                                aria-haspopup={board.console ? undefined : 'menu'}
                                aria-pressed={board.console ? active : undefined}
                                onclick={(e) => onUnitClick(e, u)}
                                oncontextmenu={(e) => openUnitMenu(e, u)}
                                draggable={board.console && board.me.canAssign}
                                ondragstart={(e) => e.dataTransfer.setData('text/unit', u.citizenid)}
                            >
                                <span class="u-ident">
                                    <Icon name={pos && pos[3] !== 'foot' ? pos[3] : u.vehicle ? 'car' : 'user'} size={14} />
                                    {#if u.callsign}<span class="u-cs">{u.callsign}</span>{/if}
                                    <span class="u-name truncate">{u.name}</span>
                                </span>
                                <span class="u-status">{s.label}</span>
                                {#if u.calls.length || channels}
                                    <span class="u-details">
                                        {#if u.calls.length}
                                            <span class="u-call" style="--tone:var(--tone-{PRIORITY_TONE[primaryCall?.priority] || 'grey'})" title={primaryCall?.title}>
                                                {primaryCall?.code || ''} #{u.calls[0]}{u.calls.length > 1 ? ' +' + (u.calls.length - 1) : ''}
                                            </span>
                                        {/if}
                                        {#if channels}<span class="u-channels">{channels}</span>{/if}
                                    </span>
                                {/if}
                            </button>
                        {/each}
                    </div>
                {:else}
                    <div class="empty"><strong>No {filter === 'all' ? '' : SERVICE_LABEL[filter] + ' '}units on duty</strong>Units appear here when they sign on.</div>
                {/each}
            </div>
        {/key}
    {/if}

    {#if editing}
        <!-- Retain unfinished forms during the F10 driving view. -->
        <div class="drawer-body text-sm" hidden={driving} role="region" aria-label="Unit actions" tabindex="-1" bind:this={form}>
            {#if board.personal}
                <div class="spread drawer-head">
                    <span class="section-title">Alert preferences and display</span>
                    <button class="inline-action" onclick={closeDrawer}>Done</button>
                </div>
                <div class="scroll stack prefs">
                    <Row label="New-call popups" description="Urgent alerts still appear.">
                        <Toggle label="New-call popups" checked={!board.prefs.muted} onchange={v => preference({ muted: !v })} />
                    </Row>
                    <div class="sheet">
                        <label><span class="spread"><b>Tone volume</b><span class="num">{volume}%</span></span>
                            <input type="range" min="0" max="100" bind:value={volume} onchange={e => preference({ volume: +e.currentTarget.value })} />
                        </label>
                        <Button size="sm" variant="outline" onclick={() => tone('assigned', volume)}>Test assignment tone</Button>
                    </div>
                    {#if me.service !== 'hospital'}
                        <Row label="Route to assigned calls">
                            <Toggle label="Route to assigned calls" checked={board.prefs.route} onchange={v => preference({ route: v })} />
                        </Row>
                    {/if}
                    {#if me.service === 'police'}
                        <Row label="Plate reader" description="Scan vehicles ahead and behind.">
                            <Toggle label="Plate reader" checked={board.prefs.reader} onchange={v => preference({ reader: v })} />
                        </Row>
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
                    <Appearance />
                </div>
            {:else if drawer === 'broadcast'}
                <div class="spread drawer-head"><b>Broadcast to units</b><button class="inline-action" disabled={sending} onclick={closeDrawer}>Cancel</button></div>
                <div class="scroll">
                    <fieldset disabled={sending} class="sheet">
                        <label><span class="caption">Service</span><select bind:value={target}><option value="">All services</option>{#each services as s}<option value={s.value}>{s.label}</option>{/each}</select></label>
                        <label><span class="caption">Message</span><textarea rows="3" maxlength="240" bind:value={text}></textarea></label>
                    </fieldset>
                </div>
                <Button size="sm" disabled={sending || !text.trim()} onclick={broadcast}>{sending ? 'Sending…' : 'Send broadcast'}</Button>
            {:else if drawer === 'wanted'}
                <div class="spread drawer-head"><span class="section-title">{wantedLabel}</span><button class="inline-action" onclick={closeDrawer}>Close</button></div>
                <div class="scroll"><Wanted compact /></div>
            {:else if drawer === 'beds'}
                <div class="spread drawer-head"><span class="section-title">Hospital beds</span><button class="inline-action" onclick={closeDrawer}>Close</button></div>
                {#if board.beds}<div class="scroll"><Beds /></div>{:else}<p class="empty">Waiting for the bed board…</p>{/if}
            {:else}
                <div class="scroll">
                    {#if drawer === 'backup'}<Backup done={closeDrawer} />
                    {:else if drawer === 'transport'}<Transport done={closeDrawer} />
                    {/if}
                </div>
            {/if}
        </div>
    {/if}
</section>

<style>
    .units-panel { flex: 1; min-height: 0; }
    .head-icon { color: var(--tone-blue); display: inline-flex; }
    .mdt-head-title { flex: 1; }
    .job-select { height: 28px; width: auto; max-width: 104px; font-size: 12px; font-weight: 600; }
    .unit-tools { display: flex; align-items: center; gap: 8px; }
    .unit-tools .tool { width: 28px; height: 28px; }
    .unit-tools .panic-btn { width: 32px; height: 32px; color: var(--tone-red); }
    .panic-btn:hover { background: var(--red-dark); color: #fff; }

    .sub-strip {
        flex: none;
        display: grid;
        gap: 8px;
        padding: 8px 12px;
        border-bottom: 1px solid var(--line);
    }
    .counts { font-size: 12px; color: var(--text-muted); }
    .status-pills { display: flex; flex-wrap: wrap; gap: 4px; }
    .st-pill {
        min-width: 40px;
        min-height: 28px;
        flex: 1 0 auto;
        padding: 4px 2px;
        border-radius: var(--radius-sm);
        font: 600 12px/16px var(--font-mono);
        color: var(--text-muted);
        background: var(--card);
    }
    .st-pill:hover:not(.on) { background: var(--card-hover); color: var(--text); }
    .st-pill.on {
        background: var(--chosen);
        color: var(--text);
        box-shadow: inset 0 0 0 1px var(--tone);
    }

    .drawer-body:not([hidden]) {
        flex: 1;
        display: flex;
        flex-direction: column;
        min-height: 0;
        padding: 8px 12px 12px;
        gap: 8px;
    }
    .drawer-head { flex: none; }
    .drawer-head .inline-action { min-height: 28px; }
    .prefs { gap: 8px; }
    .unit-list { padding: 4px 12px 8px; }
    .u-group + .u-group, .u-row + .u-row { border-top: 1px solid var(--line); }
    .group-bar {
        display: flex;
        align-items: center;
        justify-content: space-between;
        min-height: 28px;
        font-size: 12px;
        font-weight: 600;
        color: var(--text-dim);
    }
    .group-leave {
        font-size: 12px;
        font-weight: 600;
        min-height: 28px;
        padding: 0 4px;
        color: var(--tone-red);
    }
    .group-leave:hover { text-decoration: underline; }

    .u-row {
        display: grid;
        grid-template-columns: minmax(0, 1fr) auto;
        align-items: center;
        column-gap: 8px;
        row-gap: 4px;
        width: 100%;
        min-height: 36px;
        padding: 6px 4px;
        text-align: left;
    }
    .u-row:hover { background: var(--card-hover); }
    .u-row.active { background: var(--chosen); }
    .u-row.is-me .u-cs { background: var(--chosen); }
    .u-ident { min-width: 0; display: flex; align-items: center; gap: 8px; }
    .u-ident :global(svg) { flex: none; color: var(--text-muted); }
    .u-cs {
        flex: none;
        padding: 2px 4px;
        border-radius: var(--radius-sm);
        font: 600 12px/16px var(--font-mono);
        background: var(--card);
        color: var(--text);
    }
    .u-name { font-size: 14px; font-weight: 600; color: var(--text); }
    .u-row:is(:hover, :focus-visible) .u-name { white-space: normal; overflow-wrap: anywhere; }
    .u-status { font-size: 12px; color: var(--tone); }
    .u-details {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 8px;
        grid-column: 1 / -1;
        padding-left: 22px;
        font: 600 12px/16px var(--font-mono);
    }
    .u-call { color: var(--tone); }
    .u-channels { margin-left: auto; color: var(--text-muted); }
</style>

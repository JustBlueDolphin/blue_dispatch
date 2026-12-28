<script>
    import { onMount, untrack } from 'svelte'
    import { Button, Input, Segmented, isBrowser } from '$kit'
    import { board, choose, assign } from '../lib/store.svelte.js'
    import { callIntent } from '../lib/menu.svelte.js'
    import { nearest, eligible, distance } from '../lib/messages.js'
    import { act } from '../lib/nui.js'
    import { family, PRIORITY_TONE, SERVICE_LABEL, locationLabel, priorities, range, time, conditionTone } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'
    import Status from '../lib/Status.svelte'
    import Transport from './Transport.svelte'
    import Backup from './Backup.svelte'

    let { call, inline = false } = $props()
    const initial = untrack(() => call)
    const id = initial.id
    const me = $derived(board.me)
    const groupSize = $derived(me?.group ? board.units.list.filter(u => u.group === me.group).length : 1)
    const h = $derived(call.handover)
    const options = $derived(eligible(board, call))
    const closest = $derived(nearest(board, call).slice(0, 3))
    const others = $derived(board.calls.filter(c => c.id !== id && c.canEdit && c.service === call.service))
    const canMove = $derived(me.canAssign && !call.tracker && !call.follows)
    const canBack = $derived(call.mine || me.canAssign || call.follows === me.citizenid)
    const outcomes = $derived(board.outcomes[call.service] || [])
    const medic = $derived(h && call.units.find(u => u.service === 'ems'))
    const dest = $derived(h && board.hospitals.find(d => d.id === h.hospital))
    let mode = $state(board.edit ? 'edit' : '')
    let pick = $state('')
    let closingNote = $state('')
    let text = $state('')
    let outcome = $state('')
    let into = $state('')
    const draft = () => ({ title: call.title || '', description: call.description || '', priority: call.priority })
    let edit = $state(board.edit || untrack(draft))
    let busy = $state(false)
    let formBox = $state()

    // React to right-click menu intents targeting this call (e.g. Edit, Close, Merge, Text caller).
    let lastSeq = untrack(() => callIntent.seq)
    $effect(() => {
        if (callIntent.id === id && callIntent.mode && callIntent.seq !== lastSeq) {
            lastSeq = callIntent.seq
            const target = callIntent.mode
            callIntent.mode = ''
            mode = ''
            show(target)
        }
    })

    onMount(() => {
        if (callIntent.id === id && callIntent.mode) {
            lastSeq = callIntent.seq
            const target = callIntent.mode
            callIntent.mode = ''
            show(target)
        }
        if (isBrowser) {
            const state = new URLSearchParams(location.search).get('state')
            if (['close', 'transport', 'edit', 'merge', 'backup', 'reply'].includes(state)) show(state)
            if (state === 'refused' || location.search.includes('view=refused')) assign(id, 'U3')
        }
    })
    function show(next = '') {
        mode = mode === next ? '' : next
        board.moving = mode === 'edit' && canMove && board.console
        board.point = null
        if (mode === 'edit') edit = draft()
        board.edit = mode === 'edit' ? edit : null
        if (mode) requestAnimationFrame(() => formBox?.scrollIntoView({ block: 'nearest' }))
    }
    async function submit(name, extra, success) {
        if (busy) return
        busy = true
        const result = await act(name, { id, ...extra }, success)
        busy = false
        if (result && board.selected === id) {
            if (name === 'reply') text = ''
            show()
        }
    }
    function move() {
        board.moving = true
        act('openConsole')
    }
</script>

<div class="details stack text-sm" class:inline style="--tone:var(--tone-{PRIORITY_TONE[call.priority]})">
    {#if !inline}
        <div class="spread">
            <div class="line">
                <span class="tone"><Icon name={family(call)} size={21} /></span>
                <span class="badge">{call.code}</span><span class="num tone">P{call.priority}</span>
                <b class="num">#{id}</b><span class="sub">{SERVICE_LABEL[call.service]}{call.shared ? ' · Shared' : ''}</span>
            </div>
            {#if board.console}<button class="tool" title="Show units" aria-label="Show units" onclick={() => choose()}><Icon name="x" size={18} /></button>{/if}
        </div>
        <div>
            <h2 class="title">{call.title}</h2>
            <p class="line mt-1 text-dark-2"><Icon name="pin" size={16} />{locationLabel(call)}{call.radius ? ' · ±' + range(call.radius) : ''}</p>
            <div class="spread sub mt-2">
                <span>{time(call.created)} · {call.reports} {call.reports === 1 ? 'report' : 'reports'}</span>
                {#if call.backup}<strong class="amber">Backup Code {call.backup === 'code3' ? 3 : 2}</strong>
                {:else if call.tracker || call.follows}<span class="tone">Live location</span>{/if}
            </div>
        </div>
        {#if call.description}<p class="select-text text-dark-2">{call.description}</p>{/if}
    {/if}

    {#if h}
        <section class="sheet">
            <div class="spread"><b>{h.label}</b><Status label={h.condition} tone={conditionTone[h.condition]} /></div>
            <p>{h.note}</p>
            <p class="sub">{h.by} · {time(h.at)} {medic && board.positions[medic.citizenid] ? ' · ' + range(distance(dest, board.positions[medic.citizenid])) : ''}</p>
        </section>
    {/if}
    {#if call.bed}<p class="sub">Bed {call.bed.index} · {call.bed.label}</p>{/if}
    {#if !inline && call.vehicle}
        <div class="spread sub">
            <span class="line flex-wrap">
                <span class="num text-text">{call.vehicle.plate || 'Plate unknown'}</span>
                {call.vehicle.colour || ''} {call.vehicle.model || ''}
                {#if call.vehicle.stolen}<b class="error">Stolen</b>{/if}
            </span>
            {#if call.vehicle.plate && me.plate}
                <button class="inline-action" onclick={() => act('openMdt', { kind: 'plate', value: call.vehicle.plate })}>Open in MDT</button>
            {/if}
        </div>
    {/if}
    {#if call.callerNumber || call.anonymous}
        <div class="spread sub">
            <span class="select-text">{call.anonymous ? 'Number withheld' : 'Caller · ' + call.callerNumber}</span>
            {#if !inline && call.callerNumber}<button class="inline-action" onclick={() => show('reply')}>Text caller</button>{/if}
        </div>
    {/if}

    <div class="line flex-wrap">
        <Button class="flex-1" size="sm" variant={call.mine ? 'outline' : 'filled'} onclick={() => act('attach', { id, detach: !!call.mine })}>
            {call.mine ? (groupSize > 1 ? `Detach group (${groupSize})` : 'Detach') : (groupSize > 1 ? `Attach group (${groupSize})` : 'Attach')}
        </Button>
        <Button class="flex-1" size="sm" variant="outline" onclick={() => act('gps', { id }, 'GPS set')}><Icon name="pin" size={14} />Set GPS</Button>
        {#if !inline && canBack}<Button size="sm" variant="outline" onclick={() => show('backup')}>Backup</Button>{/if}
    </div>
    {#if !inline && me.service === 'ems' && call.mine}
        <Button variant="outline" size="sm" onclick={() => show('transport')}>{h ? 'Update transport' : 'Announce patient'}</Button>
    {/if}

    {#if mode}
        <div bind:this={formBox}>
            {#if mode === 'backup'}<Backup {call} done={() => show()} />
            {:else if mode === 'transport'}<Transport {call} done={() => show()} />
            {:else}
                <fieldset class="sheet" disabled={busy}>
                    <div class="spread"><b>{{ reply: 'Text caller', edit: 'Edit call', close: 'Close call', merge: 'Merge calls' }[mode]} · #{id}</b>
                        <button class="inline-action" onclick={() => show()}>Cancel</button>
                    </div>
                    {#if mode === 'reply'}
                        <label><span class="caption">Message from 911</span><textarea rows="3" maxlength="200" bind:value={text}></textarea></label>
                        <Button size="sm" disabled={!text.trim()} onclick={() => submit('reply', { message: text.trim() }, 'Text sent')}>Send text</Button>
                    {:else if mode === 'edit'}
                        <Input label="Title" bind:value={edit.title} />
                        <label><span class="caption">Description</span><textarea rows="3" maxlength="500" bind:value={edit.description}></textarea></label>
                        <Segmented options={priorities} bind:value={edit.priority} />
                        {#if canMove}
                            {#if board.console}<p class="sub">{board.point ? 'New location · ' + board.point.x + ', ' + board.point.y : 'Click the map to move this call.'}</p>
                            {:else}<Button size="sm" variant="outline" onclick={move}>Move on map</Button>{/if}
                        {/if}
                        <Button size="sm" disabled={!edit.title.trim() || edit.title.length > 80} onclick={() => submit('edit', { ...edit, ...(board.point && canMove ? { place: 'map', ...board.point } : {}) }, 'Call updated')}>Save changes</Button>
                    {:else if mode === 'close'}
                        <label><span class="caption">Result</span>
                            <select bind:value={outcome}><option value="">Choose a result</option>
                                {#each outcomes as o}<option value={o.value}>{o.label}</option>{/each}
                            </select>
                        </label>
                        <label><span class="caption">Closing note</span><textarea rows="2" maxlength="500" bind:value={closingNote} placeholder="Optional"></textarea></label>
                        <Button variant="danger" disabled={!!outcomes.length && !outcome} onclick={() => submit('closeCall', { outcome, text: closingNote.trim() }, 'Call closed')}>Confirm close</Button>
                    {:else if mode === 'merge'}
                        <label><span class="caption">Keep this call</span><select bind:value={into}><option value="">Choose a call</option>
                            {#each others as c}<option value={c.id}>#{c.id} · {c.title}</option>{/each}
                        </select></label>
                        <p class="sub">Call #{id} will close. Its units will move to the selected call.</p>
                        <Button variant="danger" disabled={!others.some(c => c.id === into)} onclick={() => submit('merge', { into }, 'Calls merged')}>Confirm merge</Button>
                    {/if}
                </fieldset>
            {/if}
        </div>
    {/if}

    {#if call.units.length || !inline}
        <section class="sep stack">
            <h3 class="section-title">Responding units <span class="muted">· {call.units.length}</span></h3>
            {#each call.units as u (u.citizenid)}
                <div class="spread">
                    <div class="min-w-0">
                        <p class="truncate"><b class="num">{u.callsign || '—'}</b> {u.name} {u.citizenid === call.primary ? '· Primary' : ''}</p>
                        <p class="sub">Joined {time(u.attached)}{u.arrived ? ' · Arrived ' + time(u.arrived) : ' · En route'}</p>
                        {#if u.assignedBy}<p class="sub">Assigned by {u.assignedBy}</p>{/if}
                    </div>
                    {#if u.citizenid === me.citizenid && u.assignedBy}
                        <button class="inline-action" onclick={() => act('decline', { id }, 'Assignment declined')}>Decline</button>
                    {:else if me.canAssign}<button class="inline-action" onclick={() => assign(id, u.citizenid, true)}>Remove</button>{/if}
                </div>
            {:else}<p class="amber">Waiting for a unit</p>{/each}
        </section>
    {/if}

    {#if me.canAssign}
        <section class="sep stack">
            <h3 class="section-title">Nearest available</h3>
            {#each closest as row (row.unit.citizenid)}
                {@const u = row.unit}
                <div class="line"><span class="num">{u.callsign || u.dept}</span>
                    <span class="flex-1 truncate" title={u.name}>{u.name}</span>
                    <span class="num muted">{range(row.metres)}</span>
                    <Button size="sm" variant="outline" onclick={() => assign(id, u.citizenid)}>Assign</Button>
                </div>
            {:else}<p class="amber">No free units for this call.</p>{/each}
            {#if options.length}
                <label class="sub">Assign another unit
                    <span class="line mt-1"><select class="flex-1" bind:value={pick}>
                        <option value="">Select a unit</option>
                        {#each options as u (u.citizenid)}<option value={u.citizenid}>{u.callsign} · {u.name} ({u.dept})</option>{/each}
                    </select>
                    <Button size="sm" disabled={!options.some(u => u.citizenid === pick)} onclick={async () => { if (await assign(id, pick)) pick = '' }}>Assign</Button></span>
                </label>
            {/if}
        </section>
    {/if}

    {#if inline}
        <div class="drawer-hint">Right-click call for more actions (Edit, Backup, MDT, Close)</div>
    {:else}
        <div class="sep line flex-wrap">
            {#if call.canEdit}
                <Button size="sm" variant="outline" onclick={() => show('edit')}>Edit</Button>
                {#if call.service !== 'hospital'}
                    <Button size="sm" variant="outline" onclick={() => act('share', { id, share: !call.shared })}>{call.shared ? 'Stop sharing' : call.service === 'police' ? 'Share with EMS' : 'Share with police'}</Button>
                {/if}
                {#if me.canAssign && others.length}<Button size="sm" variant="outline" onclick={() => show('merge')}>Merge</Button>{/if}
                <Button size="sm" variant="danger" onclick={() => show('close')}>Close call</Button>
            {/if}
            {#if me.plate}<Button size="sm" variant="subtle" onclick={() => act('openMdt', { kind: 'report', value: id, callId: id })}>MDT report</Button>{/if}
            {#if ['ems', 'hospital'].includes(me.service)}<Button size="sm" variant="outline" onclick={() => act('openMdt', { kind: 'medical', callId: id })}>Treatment in MDT</Button>{/if}
        </div>
    {/if}
</div>

<style>
    .details.inline { gap: 8px; }
    .details.inline .sep { padding-top: 8px; }
    .drawer-hint {
        font-size: 11px;
        color: var(--text-dim);
        text-align: center;
        padding-top: 2px;
    }
</style>

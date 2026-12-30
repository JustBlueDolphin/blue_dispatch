<script>
    import { onMount, untrack, tick } from 'svelte'
    import { Button, Input, Segmented, isBrowser } from '$kit'
    import { board, choose, assign } from '../lib/store.svelte.js'
    import { callIntent, openMenu } from '../lib/menu.svelte.js'
    import { nearest, eligible, distance } from '../lib/messages.js'
    import { act } from '../lib/nui.js'
    import { say } from '../lib/toast.svelte.js'
    import { family, PRIORITY_TONE, SERVICE_LABEL, locationLabel, priorities, range, time, conditionTone } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'
    import Status from '../lib/Status.svelte'
    import Transport from './Transport.svelte'
    import Backup from './Backup.svelte'
    import { patrol } from './CallCard.svelte'

    let { call, inline = false } = $props()
    const initial = untrack(() => call)
    const id = initial.id
    const me = $derived(board.me)
    const crew = $derived(patrol(board, call, me.citizenid))
    const groupSize = $derived(call.mine ? crew.detachCount : crew.attachCount)
    const h = $derived(call.handover)
    const options = $derived(eligible(board, call))
    const closest = $derived(nearest(board, call).slice(0, 3))
    const others = $derived(board.calls.filter(c => c.id !== id && c.canEdit && c.service === call.service))
    const canMove = $derived(call.canEdit && me.canAssign && !call.tracker && !call.follows)
    const canBack = $derived(call.mine || me.canAssign || call.ownDistress || call.follows === me.citizenid)
    const outcomes = $derived(board.outcomes[call.service] || [])
    const dest = $derived(h && board.hospitals.find(d => d.id === h.hospital))
    const metres = $derived(distance(dest, board.positions[call.transportUnit]))
    const updates = $derived(call.callerUpdates || [])
    const savedDraft = untrack(() => board.edit?.id === id ? board.edit : null)
    let mode = $state(savedDraft ? 'edit' : '')
    let pick = $state('')
    let closingNote = $state('')
    let closeRevision = $state()
    const closeChanged = $derived(closeRevision !== call.revision)
    // The store owns the text while a drawer is closed or a different incident is selected.
    const reply = $derived(board.replyDrafts[id])
    const text = $derived(reply?.text ?? '')
    let failure = $state('')
    function writeReply(value) {
        if (!value) delete board.replyDrafts[id]
        else board.replyDrafts[id] = { text: value, recipient: call.callerNumber }
    }
    let updateList = $state()
    async function jumpToUpdate() {
        const first = updates.find(entry => entry.seq > (board.seenCallerUpdates[id] || 0))
        if (!first) return
        await tick()
        const row = updateList?.querySelector('[data-seq="' + first.seq + '"]')
        if (!row || board.selected !== id) return
        row.focus({ preventScroll: true })
        row.scrollIntoView({ block: 'center' })
    }
    let outcome = $state('')
    let into = $state('')
    function draft() {
        const base = { title: call.title || '', description: call.description || '', priority: call.priority }
        return { id, revision: call.revision, base, ...base }
    }
    let edit = $state(savedDraft || untrack(draft))
    const changes = $derived.by(() => {
        const values = {}
        for (const key of ['title', 'description', 'priority']) {
            if (edit[key] !== edit.base[key]) values[key] = edit[key]
        }
        if (board.point && canMove) Object.assign(values, { place: 'map', ...board.point })
        return values
    })
    const stale = $derived(edit.revision !== call.revision)
    function refreshDraft() {
        // Keep local changes for review, replacing only fields the operator never touched.
        const latest = draft()
        for (const key of Object.keys(latest.base)) {
            if (key in changes) latest[key] = changes[key]
        }
        edit = latest
        board.edit = edit
    }
    let busy = $state(false)
    let formBox = $state()
    let latestMessage = $state()

    // Opening an offscreen drawer must not mark a follow-up as read.
    $effect(() => {
        const latest = updates.at(-1)
        if (!latestMessage || !latest || (!board.focus && !board.console) ||
            (board.seenCallerUpdates[id] || 0) >= latest.seq) return
        const observer = new IntersectionObserver(([entry]) => {
            if (entry.isIntersecting && board.selected === id && entry.target.isConnected) {
                board.seenCallerUpdates[id] = Math.max(board.seenCallerUpdates[id] || 0, latest.seq)
            }
        })
        observer.observe(latestMessage)
        return () => observer.disconnect()
    })

    // React to right-click menu intents targeting this call (e.g. Edit, Close, Merge, Text caller).
    let lastSeq = untrack(() => callIntent.seq)
    $effect(() => {
        if (callIntent.id === id && callIntent.mode && callIntent.seq !== lastSeq) {
            lastSeq = callIntent.seq
            const target = callIntent.mode
            callIntent.mode = ''
            if (target === 'updates') { jumpToUpdate(); return }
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
            if (!savedDraft && ['close', 'transport', 'edit', 'merge', 'backup', 'reply'].includes(state)) show(state)
            if (state === 'refused' || location.search.includes('view=refused')) assign(id, 'U3')
        }
    })
    function show(next = '') {
        if (next === 'updates') { jumpToUpdate(); return }
        failure = ''
        mode = mode === next ? '' : next
        board.point = null
        if (mode === 'edit') edit = draft()
        if (mode === 'close') closeRevision = call.revision
        board.edit = mode === 'edit' ? edit : null
        if (mode) requestAnimationFrame(() => formBox?.scrollIntoView({ block: 'nearest' }))
    }
    async function submit(name, extra, success) {
        if (busy || board.selected !== id) return
        const sent = reply
        if (name === 'reply' && (!sent?.recipient || sent.recipient !== call.callerNumber)) return
        failure = ''
        busy = true
        const result = await act(name, { id, ...extra }, success, message => failure = message)
        busy = false
        if (result && name === 'reply' && board.replyDrafts[id] === sent) delete board.replyDrafts[id]
        if (result && board.selected === id && formBox?.isConnected && (name !== 'reply' || !reply)) show()
    }
    function removeOfficer(e, unit) {
        const citizenid = unit.citizenid
        const transportUnit = call.transportUnit
        const assigned = patrol(board, call, citizenid)
        const individual = () => assign(id, citizenid, true, 'individual')
        if (assigned.detachCount <= 1) return individual()
        const remove = group => {
            const current = board.calls.find(c => c.id === id)
            if (!current || board.selected !== id || !board.me.canAssign || current.transportUnit !== transportUnit ||
                patrol(board, current, citizenid).signature !== assigned.signature) {
                return say('The crew changed. Check the responding units again.', true)
            }
            return group ? assign(id, citizenid, true) : individual()
        }
        openMenu(e, {
            title: 'Remove from #' + id,
            items: [
                { icon: 'user', label: 'Remove ' + (unit.callsign || unit.name) + ' only', action: () => remove(false) },
                { icon: 'x', label: 'Remove group (' + assigned.detachCount + ')', disabled: assigned.transporting, danger: true, action: () => remove(true) },
            ],
        })
    }
    function assignLabel(cid) {
        const count = patrol(board, call, cid).attachCount
        return count > 1 ? 'Assign group (' + count + ')' : 'Assign'
    }
</script>

<div class={['details stack text-sm', { inline }]} style="--tone:var(--tone-{PRIORITY_TONE[call.priority]})">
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
                {:else if call.cleared}<strong>Code 4 · Enough units</strong>
                {:else if call.tracker || call.follows}<span class="tone">Live location</span>{/if}
            </div>
        </div>
    {:else if call.radius}
        <p class="sub">Search radius · ±{range(call.radius)}</p>
    {/if}
    {#if call.description}
        <p class="select-text text-dark-2 description">{call.description}</p>
    {/if}
    {#if updates.length}
        <section bind:this={updateList} class="caller-updates" aria-live="polite">
            <h3 class="section-title">Caller updates</h3>
            {#each updates as entry (entry.seq)}
                <p tabindex="-1" data-seq={entry.seq} class="select-text"><span class="num muted">{time(entry.at)}</span> {entry.text}</p>
            {/each}
            <div bind:this={latestMessage}></div>
        </section>
    {/if}

    {#if h}
        <section class="sheet">
            <div class="spread"><b>{h.label}</b>{#if h.condition}<Status label={h.condition} tone={conditionTone[h.condition]} />{/if}</div>
            {#if h.note}<p>{h.note}</p>{/if}
            {#if h.by || h.at || Number.isFinite(metres)}
                <p class="sub">{[h.by, h.at && time(h.at), Number.isFinite(metres) && range(metres)].filter(Boolean).join(' · ')}</p>
            {/if}
        </section>
    {/if}
    {#if call.bed}<p class="sub">Bed {call.bed.index} · {call.bed.label}</p>{/if}
    {#if call.vehicle}
        <div class="spread sub">
            <span class="line flex-wrap">
                <span class="num text-text">{call.vehicle.plate || 'Plate unknown'}</span>
                {call.vehicle.colour || ''} {call.vehicle.model || ''}
                {#if call.vehicle.stolen}<b class="error">Stolen</b>{/if}
            </span>
            {#if !inline && call.vehicle.plate && me.plate && me.mdt?.shortcuts !== false}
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
        <Button class="flex-1" size="sm" disabled={call.mine ? crew.transporting : me.status === 'out'} variant={call.mine ? 'outline' : 'filled'} onclick={() => act('attach', { id, detach: !!call.mine })}>
            {call.mine ? (groupSize > 1 ? `Detach group (${groupSize})` : 'Detach') : (groupSize > 1 ? `Attach group (${groupSize})` : 'Attach')}
        </Button>
        <Button class="flex-1" size="sm" variant="outline" onclick={() => act('gps', { id }, 'GPS set')}><Icon name="pin" size={14} />Set GPS</Button>
        {#if !inline && canBack}<Button size="sm" variant="outline" onclick={() => show('backup')}>Backup</Button>{/if}
    </div>
    {#if call.mine && crew.transporting}
        <p class="sub">Finish the patient transport before detaching {groupSize > 1 ? 'the group' : 'from this call'}.</p>
    {/if}
    {#if !inline && me.service === 'ems' && call.mine && (!call.transportUnit || call.transportUnit === me.citizenid)}
        <Button variant="outline" size="sm" onclick={() => show('transport')}>{h ? 'Update transport' : 'Announce patient'}</Button>
    {/if}

    {#if text && mode !== 'reply'}
        <button class="inline-action" onclick={() => show('reply')}>Resume draft · #{id}</button>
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
                    {#if failure}<p class="error" role="alert">{failure}</p>{/if}
                    {#if mode === 'reply'}
                        {#if call.callerNumber}
                            <label><span class="caption">Message from 911 · {call.callerNumber}</span><textarea rows="3" maxlength="200" value={text} oninput={e => writeReply(e.currentTarget.value)}></textarea></label>
                            <Button size="sm" disabled={!text.trim()} onclick={() => submit('reply', { message: text.trim(), recipient: reply.recipient }, 'Text sent')}>Send text</Button>
                            {#if text}<button class="inline-action" onclick={() => { writeReply(''); show() }}>Discard draft</button>{/if}
                        {:else}
                            <p class="error">This caller no longer has a phone number.</p>
                        {/if}
                    {:else if mode === 'edit'}
                        <Input label="Title" bind:value={edit.title} />
                        <label><span class="caption">Description</span><textarea rows="3" maxlength="500" bind:value={edit.description}></textarea></label>
                        <Segmented label="Priority" options={priorities} bind:value={edit.priority} />
                        {#if canMove}
                            {#if board.console}<p class="sub">{board.point ? 'New location · ' + board.point.x + ', ' + board.point.y : 'Click the map to move this call.'}</p>
                            {:else}<Button size="sm" variant="outline" onclick={() => act('openConsole')}>Move on map</Button>{/if}
                        {/if}
                        {#if stale}
                            <p class="amber">This call changed. Refresh to review the latest details alongside your edits.</p>
                            <Button size="sm" variant="outline" onclick={refreshDraft}>Refresh and keep my changes</Button>
                        {/if}
                        <Button size="sm" disabled={stale || !edit.title.trim() || edit.title.length > 80 || !Object.keys(changes).length} onclick={() => submit('edit', { revision: edit.revision, ...changes }, 'Call updated')}>Save changes</Button>
                    {:else if mode === 'close'}
                        <label><span class="caption">Result</span>
                            <select bind:value={outcome}><option value="">Choose a result</option>
                                {#each outcomes as o}<option value={o.value}>{o.label}</option>{/each}
                            </select>
                        </label>
                        <label><span class="caption">Closing note</span><textarea rows="2" maxlength="500" bind:value={closingNote} placeholder="Optional"></textarea></label>
                        {#if h}
                            <p class="amber">Patient transport to {h.label} is active. The transporting medic must complete or cancel the handover before this call can close.</p>
                            {#if me.service === 'ems' && call.mine && call.transportUnit === me.citizenid}
                                <Button size="sm" variant="outline" onclick={() => show('transport')}>Review transport</Button>
                            {/if}
                        {:else if closeChanged}
                            <p class="amber">Call #{id} changed. Review the latest details before closing it. Your result and note are saved here.</p>
                            <Button size="sm" variant="outline" onclick={() => closeRevision = call.revision}>Reload call and keep draft</Button>
                        {/if}
                        <Button variant="danger" disabled={!!h || closeChanged || (!!outcomes.length && !outcome)}
                            onclick={() => submit('closeCall', { revision: closeRevision, outcome, text: closingNote.trim() }, 'Call closed')}>Confirm close</Button>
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
                    {#if u.citizenid === call.transportUnit}
                        <span class="sub">Transporting</span>
                    {:else if u.citizenid === me.citizenid && u.assignedBy}
                        <button class="inline-action" onclick={() => act('decline', { id }, 'Assignment declined')}>Decline</button>
                    {:else if me.canAssign}<button class="inline-action" onclick={e => removeOfficer(e, u)}>Remove</button>{/if}
                </div>
            {:else}<p class="amber">Waiting for a unit</p>{/each}
        </section>
    {/if}

    {#if me.canAssign}
        <section class="sep stack">
            <h3 class="section-title">Nearest available</h3>
            {#each closest as row (row.unit.citizenid)}
                {const u = $derived(row.unit)}
                <div class="line"><span class="num">{u.callsign || u.dept}</span>
                    <span class="flex-1 truncate" title={u.name}>{u.name}</span>
                    <span class="num muted">{range(row.metres)}</span>
                    <Button size="sm" variant="outline" onclick={() => assign(id, u.citizenid)}>{assignLabel(u.citizenid)}</Button>
                </div>
            {:else}<p class="amber">No free units for this call.</p>{/each}
            {#if options.length}
                <label class="sub">Assign another unit
                    <span class="line mt-1"><select class="flex-1" bind:value={pick}>
                        <option value="">Select a unit</option>
                        {#each options as u (u.citizenid)}<option value={u.citizenid}>{u.callsign} · {u.name} ({u.dept})</option>{/each}
                    </select>
                    <Button size="sm" disabled={!options.some(u => u.citizenid === pick)} onclick={async () => { if (await assign(id, pick)) pick = '' }}>{assignLabel(pick)}</Button></span>
                </label>
            {/if}
        </section>
    {/if}

    {#if inline}
        <div class="drawer-hint">Right-click the call for more actions</div>
    {:else}
        <div class="sep line flex-wrap">
            {#if call.canEdit}
                <Button size="sm" variant="outline" onclick={() => show('edit')}>Edit</Button>
                {#if call.service !== 'hospital'}
                    <Button size="sm" variant="outline" onclick={() => act('share', { id, share: !call.shared, revision: call.revision })}>{call.shared ? 'Stop sharing' : call.service === 'police' ? 'Share with EMS' : 'Share with police'}</Button>
                {/if}
                {#if me.canAssign && others.length}<Button size="sm" variant="outline" onclick={() => show('merge')}>Merge</Button>{/if}
                <Button size="sm" variant="danger" onclick={() => show('close')}>Close call</Button>
            {/if}
            {#if me.plate && me.mdt?.reports !== false}<Button size="sm" variant="subtle" onclick={() => act('openMdt', { kind: 'report', value: id, callId: id })}>MDT report</Button>{/if}
            {#if ['ems', 'hospital'].includes(me.service) && me.mdt?.medical !== false}<Button size="sm" variant="outline" onclick={() => act('openMdt', { kind: 'medical', callId: id })}>Treatment in MDT</Button>{/if}
        </div>
    {/if}
</div>

<style>
    .details.inline { gap: 8px; }
    .description, .caller-updates p { white-space: pre-wrap; user-select: text; }
    .caller-updates { border-left: 2px solid var(--tone-blue); padding-left: 8px; }
    .caller-updates p { margin-top: 4px; padding: 4px; border-radius: var(--radius-sm); }
    .caller-updates p:focus { outline: 2px solid var(--accent-light); outline-offset: 1px; animation: update-cue 1.4s var(--ease); }
    @keyframes update-cue { from { background: var(--accent-25); } }
    .details.inline .sep { padding-top: 8px; }
    .drawer-hint {
        font-size: 12px;
        color: var(--text-dim);
        text-align: center;
        padding-top: 2px;
    }
</style>

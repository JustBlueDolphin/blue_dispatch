<script>
    import { untrack } from 'svelte'
    import { Button, Segmented } from '$kit'
    import { board } from '../lib/store.svelte.js'
    import { act } from '../lib/nui.js'
    let { call = null, done } = $props()
    const me = $derived(board.me.citizenid)
    const mine = $derived(board.calls.find(c => c.transportUnit === me && c.handover))
    const assigned = $derived(board.calls.filter(c => c.mine))
    const primary = $derived(board.units.list.find(u => u.citizenid === me)?.calls[0])
    const preferred = $derived(mine || assigned.find(c => c.id === primary) || assigned[0])
    let id = $state(untrack(() => call?.id ?? preferred?.id))
    const target = $derived(call || assigned.find(c => c.id === id))
    const owned = $derived(!!target?.handover && target.transportUnit === me)
    const start = untrack(() => target?.handover)
    let revision = $state(untrack(() => target?.revision))
    const stale = $derived(target && target.revision !== revision)
    let hospital = $state(start?.hospital || board.hospitals[0]?.id || '')
    let condition = $state(start?.condition || 'stable')
    let note = $state(start?.note || '')
    let saving = $state(false)
    let confirming = $state('')
    function loadCall(callId) {
        id = callId
        revision = target?.revision
        const handover = target?.handover
        hospital = handover?.hospital || board.hospitals[0]?.id || ''
        condition = handover?.condition || 'stable'
        note = handover?.note || ''
        confirming = ''
    }
    async function send(action = '') {
        if (saving || stale || (action && !owned) || (id && !target)) return
        saving = true
        const payload = action ? { id, revision, [action]: true } : { id, revision, hospital, condition, note: note.trim() }
        const message = action === 'complete' ? 'Handover completed · #' + id :
            action === 'cancel' ? 'Transport cancelled · #' + id : 'Hospital notified'
        const result = await act('transport', payload, message)
        saving = false
        if (result) done()
    }
</script>
<fieldset class="sheet" disabled={saving}>
    <div class="spread"><b>{owned ? 'Update transport' : 'Announce patient'}{id ? ' · #' + id : ''}</b><button class="inline-action" onclick={done}>Back</button></div>
    {#if !call && assigned.length}
        <label><span class="caption">Incident</span>
            <select value={id} onchange={event => loadCall(Number(event.currentTarget.value))}>
                {#if !target}<option value={id} disabled>Choose a call</option>{/if}
                {#each assigned as c (c.id)}<option value={c.id}>#{c.id} · {c.title}</option>{/each}
            </select>
        </label>
    {/if}
    {#if (!target && (id || assigned.length)) || (target && !target.mine)}
        <p class="amber">Assignments changed. Select the incident again.</p>
    {:else if target?.handover && !owned}
        <p class="sub">{target.handover.by || 'Another medic'} is handling this transport.</p>
    {:else if mine && mine.id !== id}
        <p class="amber">Finish your transport on #{mine.id} before announcing another patient.</p>
    {:else if stale}
        <p class="amber">Call #{id} changed. Review the latest handover before continuing.</p>
        <Button variant="outline" size="sm" onclick={() => loadCall(id)}>Reload handover</Button>
    {:else if confirming && owned}
        <p>{confirming === 'complete' ? 'Complete handover' : 'Cancel transport'} for #{id} {confirming === 'complete' ? 'at' : 'to'} {target.handover.label}?</p>
        <p class="sub">{target.handover.condition} · {target.handover.note || target.title}</p>
        {#if confirming === 'complete'}
            <Button size="sm" onclick={() => send('complete')}>Confirm handover</Button>
        {:else}
            <Button size="sm" variant="danger" onclick={() => send('cancel')}>Confirm cancellation</Button>
        {/if}
        <Button size="sm" variant="outline" onclick={() => confirming = ''}>Keep transport</Button>
    {:else}
        {#if !board.hospitals.length}
            <p class="amber">No hospital destinations are configured.</p>
        {:else}
            <label><span class="caption">Destination</span>
                <select bind:value={hospital}>{#each board.hospitals as h}<option value={h.id}>{h.label}</option>{/each}</select>
            </label>
            <span class="caption">Condition</span>
            <Segmented options={[{value:'stable',label:'Stable'},{value:'serious',label:'Serious'},{value:'critical',label:'Critical'}]} bind:value={condition} />
            <label><span class="caption">Handover note</span><textarea rows="2" maxlength="200" bind:value={note} placeholder="What should the team prepare?"></textarea></label>
            <Button disabled={!hospital} onclick={() => send()}>Notify hospital</Button>
        {/if}
        {#if owned}
            <Button size="sm" variant="outline" onclick={() => confirming = 'complete'}>Complete handover for #{id}…</Button>
            <Button size="sm" variant="danger" onclick={() => confirming = 'cancel'}>Cancel transport for #{id}…</Button>
        {/if}
    {/if}
</fieldset>

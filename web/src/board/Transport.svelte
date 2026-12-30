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
    const drafts = new Map()
    function snapshot(incident) {
        const h = incident?.handover
        const base = {
            hospital: h?.hospital || board.hospitals[0]?.id || '',
            condition: h?.condition || 'stable',
            note: h?.note || '',
        }
        return { base, revision: incident?.revision, ...base }
    }
    let draft = $state(untrack(() => snapshot(target)))
    const stale = $derived(target && target.revision !== draft.revision)
    const changed = $derived(Object.keys(draft.base).filter(key => draft[key] !== draft.base[key]))
    const destination = $derived(board.hospitals.find(h => h.id === draft.hospital))
    const blocked = $derived((target && (!target.mine || target.id !== id || (target.handover && !owned))) ||
        (!target && (id || assigned.length)) || (mine && mine.id !== id))
    let saving = $state(false)
    let confirming = $state('')
    let error = $state('')
    let reviewing = $state(false)
    function loadCall(next) {
        // Keep edits attached to this incident even when the medic checks a different one.
        if (id && changed.length) drafts.set(id, draft)
        else drafts.delete(id)
        id = next
        draft = drafts.get(id) || snapshot(target)
        reviewing = false
        error = ''
        confirming = ''
    }
    function review(keep) {
        if (blocked || !target) return
        const latest = snapshot(target)
        if (keep) for (const key of changed) latest[key] = draft[key]
        draft = latest
        drafts.delete(id)
        reviewing = keep
        error = ''
        confirming = ''
    }
    async function send(action = '') {
        if (saving || stale || blocked || (action ? !owned : !destination)) return
        saving = true
        error = ''
        const { revision, hospital, condition, note } = draft
        const payload = action ? { id, revision, [action]: true } : { id, revision, hospital, condition, note: note.trim() }
        const message = action === 'complete' ? 'Handover completed · #' + id :
            action === 'cancel' ? 'Transport cancelled · #' + id : 'Hospital notified'
        const result = await act('transport', payload, message, reason => error = reason)
        saving = false
        if (result) done()
    }
</script>

{#snippet localCopy()}
    <div class="copy">
        <b>Your draft · #{id}</b>
        <p>{destination?.label || 'Destination unavailable'} · {draft.condition}</p>
        <p>{draft.note || 'No note'}</p>
    </div>
{/snippet}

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
    {#if error}<p role="alert" class="error">{error}</p>{/if}
    {#if blocked && changed.length}{@render localCopy()}{/if}
    {#if (!target && (id || assigned.length)) || (target && (!target.mine || target.id !== id))}
        <p class="amber">Assignments changed. Select the incident again.</p>
    {:else if target?.handover && !owned}
        <p class="sub">{target.handover.by || 'Another medic'} is handling this transport.</p>
    {:else if mine && mine.id !== id}
        <p class="amber">Finish your transport on #{mine.id} before announcing another patient.</p>
    {:else if stale}
        <p class="amber" role="status">Call #{id} changed. Compare the handover before continuing.</p>
        <div class="copy">
            <b>Latest handover</b>
            {#if target.handover}
                <p>{target.handover.label} · {target.handover.condition}</p>
                <p>{target.handover.note || 'No note'}</p>
            {:else}<p>No active handover.</p>{/if}
        </div>
        {@render localCopy()}
        <Button size="sm" onclick={() => review(true)}>Review changes</Button>
        <Button variant="outline" size="sm" onclick={() => review(false)}>Discard my draft</Button>
    {:else if confirming && owned}
        <p>{confirming === 'complete' ? 'Complete handover' : 'Cancel transport'} for #{id} {confirming === 'complete' ? 'at' : 'to'} {target.handover.label}?</p>
        <p class="sub">{target.handover.condition} · {target.handover.note || target.title}</p>
        {#if confirming === 'complete'}
            <Button size="sm" onclick={() => send('complete')}>Confirm handover</Button>
        {:else}
            <Button size="sm" variant="danger" onclick={() => send('cancel')}>Confirm cancellation</Button>
        {/if}
        <Button size="sm" variant="outline" onclick={() => { confirming = ''; error = '' }}>Keep transport</Button>
    {:else}
        {#if !board.hospitals.length}
            <p class="amber">No hospital destinations are configured.</p>
        {:else}
            {#if reviewing}
                <p class="sub" role="status">Your edits are kept. Check the details before notifying the hospital.</p>
                <Button variant="outline" size="sm" onclick={() => review(false)}>Discard my draft</Button>
            {/if}
            <label><span class="caption">Destination</span>
                <select bind:value={draft.hospital}>
                    {#if !destination}<option value={draft.hospital} disabled>Choose a hospital</option>{/if}
                    {#each board.hospitals as h}<option value={h.id}>{h.label}</option>{/each}
                </select>
            </label>
            <span class="caption">Condition</span>
            <Segmented label="Condition" options={[{value:'stable',label:'Stable'},{value:'serious',label:'Serious'},{value:'critical',label:'Critical'}]} bind:value={draft.condition} />
            <label><span class="caption">Handover note</span><textarea rows="2" maxlength="200" bind:value={draft.note} placeholder="What should the team prepare?"></textarea></label>
            <Button disabled={!destination} onclick={() => send()}>{saving ? 'Notifying hospital…' : 'Notify hospital'}</Button>
        {/if}
        {#if owned}
            <Button size="sm" variant="outline" onclick={() => { confirming = 'complete'; error = '' }}>Complete handover for #{id}…</Button>
            <Button size="sm" variant="danger" onclick={() => { confirming = 'cancel'; error = '' }}>Cancel transport for #{id}…</Button>
        {/if}
    {/if}
</fieldset>

<style>
    .copy { border-left: 3px solid var(--line); padding-left: 8px; }
    .copy p { color: var(--text-muted); white-space: pre-wrap; }
</style>

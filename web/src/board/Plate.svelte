<script>
    import { Button, Input } from '$kit'
    import { board } from '../lib/store.svelte.js'
    import { time, hitLabel } from '../lib/format.js'
    import { act } from '../lib/nui.js'

    let plate = $state('')
    let result = $state(null)
    let busy = $state(false)
    const shortcuts = $derived(board.me.mdt?.shortcuts !== false)

    async function run(typed) {
        if (busy || (typed && !plate.trim())) return
        busy = true
        try {
            const answer = await act('plate', typed ? { plate: plate.trim() } : {})
            if (answer) {
                result = answer
                plate = answer.plate ?? plate
            }
        } finally {
            busy = false
        }
    }
</script>

<!-- Enter in the kit Input (which forwards no events) bubbles here. -->
<!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
<div class="flex items-end gap-1.5" onkeydown={(e) => e.key === 'Enter' && run(true)} role="search">
    <Input label="Plate" bind:value={plate} placeholder="12ABC345" class="min-w-0 flex-1" />
    <Button disabled={busy || !plate.trim()} onclick={() => run(true)}>{busy ? 'Checking' : 'Run'}</Button>
</div>
<Button variant="outline" disabled={busy} onclick={() => run(false)}>Check the car in front</Button>

{#if result}
    <div class="flex flex-col gap-1 rounded-box bg-surface p-3">
        <p class="flex items-center gap-2">
            <span class="font-display text-xl font-bold text-text uppercase">{result.plate}</span>
            {#if result.stolen}<span class="font-display text-sm font-bold uppercase" style="color: var(--tone-red)">Reported stolen</span>{/if}
        </p>
        <p><span class="text-muted">Model</span> {result.model ?? 'Unknown'}</p>
        <p><span class="text-muted">Owner</span> {result.owner ?? 'Unknown'}</p>
        {#if result.vin}<p><span class="text-muted">VIN</span> <span class="select-text">{result.vin}</span></p>{/if}
        {#if shortcuts}
            {#if result.ownerCitizenid}<Button size="sm" variant="outline" onclick={()=>act('openMdt',{kind:'person',value:result.ownerCitizenid})}>Owner in MDT</Button>{/if}
            <Button size="sm" variant="outline" class="mt-1" onclick={() => act('openMdt', { kind: 'plate', value: result.plate })}>Open in MDT</Button>
        {/if}
    </div>
{/if}

{#if board.me.service==='police'}
    <div class="spread sep"><b>Last plates · {board.reads.length}</b><span class="sub">This vehicle</span></div>
    <div class="reads">
        {#each board.reads as row}
            {#snippet contents()}
                <span class="num" style="color:{row.tone?'var(--tone-'+row.tone+')':'var(--text)'}">{row.plate}</span>
                <span class="truncate flex-1 text-left">{row.model || '—'}</span>
                <span class="sub">{row.ahead?'Front':'Rear'}</span><span class="num muted">{time(row.at)}</span>
            {/snippet}
            {#if shortcuts}
                <button class="line" onclick={()=>act('openMdt',{kind:'plate',value:row.plate})}>{@render contents()}</button>
            {:else}
                <div class="line">{@render contents()}</div>
            {/if}
        {:else}<p class="sub">No vehicles scanned yet.</p>{/each}
    </div>
    <div class="spread sep"><b>Recent matches</b><span class="sub">{board.prefs.reader?'Reader on':'Reader off'}</span></div>
    {#each board.hits as hit}
        <div class="sheet">
            <div class="spread"><b class="num">{hit.plate}</b><b class="amber">{hitLabel[hit.kind] || 'Plate alert'}</b><span class="sub">{time(hit.at)}</span></div>
            <p>{hit.model || 'Unknown model'} · {hit.ahead?'Ahead':'Behind'}</p>
            <p class="sub">{hit.street} · {hit.text}</p>
            <div class="pairs">
                {#if shortcuts}<Button size="sm" variant="outline" onclick={()=>act('openMdt',{kind:'plate',value:hit.plate})}>Open in MDT</Button>{/if}
                <Button size="sm" onclick={()=>act('hitCall',{plate:hit.plate},'Call created')}>Create call</Button>
            </div>
        </div>
    {:else}<p class="empty">No plate matches this shift.</p>{/each}
{/if}

<style>
    .reads { overflow-y:auto; max-height:224px; }
    .reads .line { width:100%; border-bottom:1px solid var(--border); padding:9px 4px; }
    .reads button:hover { background:var(--surface-hover); }
</style>

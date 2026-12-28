<script>
    import { Button, Input, Segmented } from '$kit'
    import { board } from '../lib/store.svelte.js'
    import { dateTime } from '../lib/format.js'
    import { act } from '../lib/nui.js'
    import Status from '../lib/Status.svelte'
    let { compact = false } = $props()
    let query = $state('')
    let kind = $state('all')
    const rows = $derived(board.wanted.filter(w=>(kind==='all' || w.kind===kind) &&
        [w.plate,w.model,w.name,w.text].join(' ').toLowerCase().includes(query.trim().toLowerCase())))
</script>

{#snippet record(w)}
    {#if w.plate}<Button size="sm" variant="outline" onclick={()=>act('openMdt',{kind:'plate',value:w.plate})}>Open in MDT</Button>{/if}
{/snippet}
{#snippet flag(w)}
    <Status tone={w.kind==='stolen'?'red':'amber'} label={w.kind==='stolen'?'Stolen':'BOLO'}/>
{/snippet}

<div class="stack" class:wide={!compact}>
    {#if !compact}<h2 class="title">Wanted vehicles · {rows.length}</h2>{/if}
    <div class:filters={!compact} class:stack={compact}>
        <Input label="Find a vehicle" placeholder="Plate, model or description" bind:value={query}/>
        <Segmented options={[{value:'all',label:'All'},{value:'bolo',label:'BOLO'},{value:'stolen',label:'Stolen'}]} bind:value={kind}/>
    </div>
    {#if !rows.length}<p class="empty">{board.wanted.length?'No matching vehicles.':'No wanted vehicles on file.'}</p>
    {:else if compact}
        {#each rows as w}
            <div class="sheet">
                <div class="spread"><b class="num">{w.plate || 'Unknown plate'}</b>{@render flag(w)}</div>
                <p><b>{w.model || w.name || ''}</b> {w.text}</p>
                <p class="sub">{w.by || (w.mdt?'MDT':'Vehicle register')} · {dateTime(w.created)}</p>
                {@render record(w)}
            </div>
        {/each}
    {:else}
        <div class="scroll"><table class="data">
            <thead><tr><th>Alert</th><th>Plate</th><th>Vehicle</th><th>Details</th><th>Reported by</th><th>Added</th><th></th></tr></thead>
            <tbody>{#each rows as w}
                <tr><td>{@render flag(w)}</td><td class="num">{w.plate || '—'}</td><td>{w.model || w.name || '—'}</td><td>{w.text}</td><td>{w.by || (w.mdt?'MDT':'Vehicle register')}</td><td>{dateTime(w.created)}</td><td>{@render record(w)}</td></tr>
            {/each}</tbody>
        </table></div>
    {/if}
</div>
<style>
    .wide { height:100%; padding:22px 26px; gap:20px; }
    .filters { display:grid; grid-template-columns:minmax(310px,460px) 300px; align-items:end; gap:16px; }
</style>

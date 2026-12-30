<script module>
    import { onMessage } from '$kit'
    import { board } from '../lib/store.svelte.js'

    // Status can arrive before the officer opens either view, even when there are no cached rows.
    let status = $state.raw(null)
    onMessage('wantedStatus', data => { status = { session: board.session, sources: data ?? {} } })
</script>

<script>
    import { Button, Input, Segmented } from '$kit'
    import { dateTime } from '../lib/format.js'
    import { act } from '../lib/nui.js'
    import Status from '../lib/Status.svelte'
    let { compact = false } = $props()
    let query = $state('')
    let kind = $state('all')
    const bulletins = $derived(board.me.mdt?.bulletins !== false)
    const shortcuts = $derived(board.me.mdt?.shortcuts !== false)
    const filter = $derived(bulletins ? kind : 'stolen')
    const stale = $derived(status?.session === board.session ? status.sources : {})
    const unavailable = $derived(['bolo','stolen'].filter(source => stale[source] != null && (filter === 'all' || filter === source)))
    const rows = $derived(board.wanted.filter(w=>(filter==='all' || w.kind===filter) &&
        [w.plate,w.model,w.name,w.text].join(' ').toLowerCase().includes(query.trim().toLowerCase())))
</script>

{#snippet record(w)}
    {#if shortcuts && w.plate}<Button size="sm" variant="outline" onclick={()=>act('openMdt',{kind:'plate',value:w.plate})}>Open in MDT<span class="sr-only"> {w.plate}</span></Button>{/if}
{/snippet}
{#snippet flag(w)}
    <Status tone={w.kind==='stolen'?'red':'amber'} label={w.kind==='stolen'?'Stolen':'BOLO'}/>
    {#if w.stale}<span class="stale">Cached</span>{/if}
{/snippet}

<div class={['stack', { wide: !compact }]}>
    {#if !compact}<h2 class="title">Wanted vehicles · {rows.length}</h2>{/if}
    <div class={compact ? 'stack' : 'filters'}>
        <Input label="Find a vehicle" placeholder="Plate, model or description" bind:value={query}/>
        {#if bulletins}<Segmented label="Alert type" options={[{value:'all',label:'All'},{value:'bolo',label:'BOLO'},{value:'stolen',label:'Stolen'}]} bind:value={kind}/>{/if}
    </div>
    {#each unavailable as source}
        <p class="stale" role="status">
            {source === 'bolo' ? 'BOLO list' : 'Stolen vehicle list'} unavailable.
            {stale[source] ? `Showing cached results from ${dateTime(stale[source])}.` : 'No cached results.'} Retrying…
        </p>
    {/each}
    {#if !rows.length}<p class="empty">{unavailable.length ? 'No matches in the available data.' : board.wanted.length ? 'No matching vehicles.' : 'No wanted vehicles on file.'}</p>
    {:else if compact}
        {#each rows as w (w)}
            <div class="sheet">
                <div class="spread"><b class="num">{w.plate || 'Unknown plate'}</b>{@render flag(w)}</div>
                <p><b>{w.model || w.name || ''}</b> {w.text}</p>
                <p class="sub">{w.by || (w.mdt?'MDT':'Vehicle register')} · {dateTime(w.created)}</p>
                {@render record(w)}
            </div>
        {/each}
    {:else}
        <div class="scroll"><table class="data">
            <thead><tr><th>Alert</th><th>Plate</th><th>Vehicle</th><th>Details</th><th>Reported by</th><th>Added</th>{#if shortcuts}<th></th>{/if}</tr></thead>
            <tbody>{#each rows as w (w)}
                <tr><td>{@render flag(w)}</td><td class="num">{w.plate || '—'}</td><td>{w.model || w.name || '—'}</td><td>{w.text}</td><td>{w.by || (w.mdt?'MDT':'Vehicle register')}</td><td>{dateTime(w.created)}</td>{#if shortcuts}<td>{@render record(w)}</td>{/if}</tr>
            {/each}</tbody>
        </table></div>
    {/if}
</div>
<style>
    .stale { color:var(--tone-amber); font-size:12px; font-weight:600; }
    .wide { height:100%; padding:24px; gap:16px; }
    .wide .scroll { overflow-x:auto; }
    h2.title { font-size:22px; }
    .filters { display:grid; grid-template-columns:minmax(310px,460px) 300px; align-items:end; gap:16px; }
</style>

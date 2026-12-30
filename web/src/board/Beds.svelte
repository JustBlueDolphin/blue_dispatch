<script>
    import { board, clock, choose, draftKey } from '../lib/store.svelte.js'
    import { distance } from '../lib/messages.js'
    import { ago, conditionTone, range } from '../lib/format.js'
    import Status from '../lib/Status.svelte'
    import BedNote from './BedNote.svelte'

    let ward
    const beds = $derived(board.beds.hospitals.flatMap(h => h.beds))
    const occupied = $derived(beds.filter(b => b.patient).length)

    function jump(selector) {
        const target = ward.querySelector(selector)
        if (!target) return
        target.focus({ preventScroll: true })
        target.scrollIntoView({ block: 'start' })
    }
</script>

<div class="ward" bind:this={ward}>
<nav aria-label="Ward sections">
    <button onclick={() => jump('.incoming')}>Incoming <span class="num">{board.beds.incoming.length}</span></button>
    <button disabled={!beds.length} onclick={() => jump(occupied ? '.occupied' : '.bed')}>
        Beds <span class="num">{occupied}/{beds.length}</span>
    </button>
</nav>
<section class="incoming" tabindex="-1" aria-label="Incoming patients">
    {#each board.beds.incoming as unit (unit.citizenid)}
        {const h = $derived(unit.handover || board.calls.find(c=>c.id===unit.callId)?.handover)}
        {const metres = $derived(unit.distance ?? distance(board.hospitals.find(d=>d.id===h?.hospital),board.positions[unit.citizenid]))}
        <div class="sheet">
            <div class="spread"><b>{unit.callsign} · {unit.name}</b>
                {#if unit.callId}<button class="inline-action" onclick={()=>choose(unit.callId)}>#{unit.callId}</button>{/if}
            </div>
            {#if h}
                <div class="spread"><span>{h.label}</span><Status tone={conditionTone[h.condition]} label={h.condition}/></div>
                {#if h.note?.length > 90}
                    <details>
                        <summary>Handover note for {unit.callsign}</summary>
                        <p>{h.note}</p>
                    </details>
                {:else if h.note}<p>{h.note}</p>{/if}
                {#if Number.isFinite(metres)}<span class="sub">{range(metres)} away</span>{/if}
            {:else}<p class="sub">{unit.title || 'Destination pending'}</p>{/if}
        </div>
    {:else}
        <p class="text-muted">No ambulance is transporting</p>
    {/each}
</section>

{#each board.beds.hospitals as hospital (hospital.id)}
    {const taken = $derived(hospital.beds.filter((b) => b.patient).length)}
    <section>
        <h3 class="spread heading">{hospital.label} <span class="num text-muted">{taken}/{hospital.beds.length}</span></h3>
        {#each hospital.beds as bed (draftKey(hospital.id, bed))}
            <div class={['bed', { occupied:!!bed.patient }]} tabindex="-1">
                <div class="flex items-center gap-2">
                    <span class="w-12 flex-none font-display font-bold text-text uppercase">Bed {bed.index}</span>
                    {#if bed.patient}
                        <span class="min-w-0 flex-1 truncate" title={bed.patient.name}>{bed.patient.name}</span>
                        <span class="text-xs text-muted">{bed.since ? ago(bed.since, clock.now) : ''}</span>
                    {:else}
                        <span class="flex-1 text-muted">Empty</span>
                    {/if}
                </div>
                {#if bed.patient}
                    <BedNote hospital={hospital.id} {bed} />
                {/if}
            </div>
        {/each}
    </section>
{:else}
    <p class="py-6 text-center text-muted">No hospital beds are listed.</p>
{/each}
</div>

<style>
    .ward { --navigation: 44px; }
    nav {
        position: sticky;
        top: 0;
        z-index: 2;
        display: flex;
        gap: 8px;
        height: var(--navigation);
        padding-block: 4px;
        background: var(--page);
    }
    nav button {
        flex: 1;
        background: var(--card);
        box-shadow: var(--inset);
        border-radius: var(--radius-sm);
        font-weight: 600;
    }
    nav button:hover:not(:disabled) { background: var(--card-hover); }
    nav .num,summary { color: var(--tone-blue); }
    summary { cursor: pointer; font-weight: 600; line-height: 28px; }
    section { display: flex; flex-direction: column; gap: 8px; }
    .incoming { scroll-margin-top: var(--navigation); margin-top: 4px; }
    .heading {
        position: sticky;
        top: var(--navigation);
        z-index: 1;
        min-height: 40px;
        padding: 8px;
        background: var(--page);
        border-bottom: 1px solid var(--line);
        font-family: var(--font-display);
        font-size: 15px;
        font-weight: 700;
        color: var(--text);
    }
    .bed {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 8px 12px;
        border-radius: var(--radius-sm);
        background: var(--card);
    }
    .bed, .bed :global(input) { scroll-margin-top: calc(var(--navigation) + 48px); }
    .bed:focus, .incoming:focus { outline: 2px solid var(--accent-light); outline-offset: -2px; }
</style>

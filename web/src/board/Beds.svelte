<script>
    import { board, clock, choose, draftKey } from '../lib/store.svelte.js'
    import { distance } from '../lib/messages.js'
    import { ago, conditionTone, range } from '../lib/format.js'
    import Status from '../lib/Status.svelte'
    import BedNote from './BedNote.svelte'
</script>

<section class="flex flex-col gap-1.5">
    <h3 class="heading">Incoming</h3>
    {#each board.beds.incoming as unit (unit.citizenid)}
        {const h = $derived(unit.handover || board.calls.find(c=>c.id===unit.callId)?.handover)}
        {const metres = $derived(unit.distance ?? distance(board.hospitals.find(d=>d.id===h?.hospital),board.positions[unit.citizenid]))}
        <div class="sheet">
            <div class="spread"><b>{unit.callsign} · {unit.name}</b>
                {#if unit.callId}<button class="inline-action" onclick={()=>choose(unit.callId)}>#{unit.callId}</button>{/if}
            </div>
            {#if h}
                <div class="spread"><span>{h.label}</span><Status tone={conditionTone[h.condition]} label={h.condition}/></div>
                <p>{h.note}</p>
                {#if Number.isFinite(metres)}<span class="sub">{range(metres)} away</span>{/if}
            {:else}<p class="sub">{unit.title || 'Destination pending'}</p>{/if}
        </div>
    {:else}
        <p class="text-muted">No ambulance is transporting</p>
    {/each}
</section>

{#each board.beds.hospitals as hospital (hospital.id)}
    {const taken = $derived(hospital.beds.filter((b) => b.patient).length)}
    <section class="flex flex-col gap-1">
        <h3 class="heading">{hospital.label} <span class="text-muted">{taken}/{hospital.beds.length}</span></h3>
        {#each hospital.beds as bed (draftKey(hospital.id, bed))}
            <div class="flex flex-col gap-1.5 rounded-box bg-surface px-2.5 py-1.5">
                <div class="flex items-center gap-2">
                    <span class="w-12 flex-none font-display font-bold text-text uppercase">Bed {bed.index}</span>
                    {#if bed.patient}
                        <span class="min-w-0 flex-1 truncate">{bed.patient.name}</span>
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

<style>
    .heading {
        font-family: var(--font-display);
        font-size: 15px;
        font-weight: 700;
        text-transform: uppercase;
        color: var(--text);
    }
</style>

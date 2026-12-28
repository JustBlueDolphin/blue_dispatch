<script>
    import { Segmented } from '$kit'
    import { request } from '../lib/nui.js'
    import { duration } from '../lib/format.js'
    import { list } from '../lib/messages.js'
    let days=$state(7), result=$state(null), retry=$state(0)
    const codes=$derived(list(result?.perCode))
    const max=$derived(Math.max(1,...codes.map(c=>c.n)))
    $effect(()=>{
        retry
        let active=true
        result=null
        request('stats',{days}).then(data=>{if(active) result=data})
        return ()=>active=false
    })
</script>

<div class="numbers">
    <div class="spread">
        <h2 class="title">Call activity</h2>
        <div class="w-[288px]"><Segmented bind:value={days} options={[{value:1,label:'24 hours'},{value:7,label:'7 days'},{value:30,label:'30 days'}]}/></div>
    </div>
    {#if !result}<p class="empty">Waiting for call totals…</p>
    {:else if !result.ok}<p class="error">{result.error} <button class="inline-action" onclick={()=>retry++}>Retry</button></p>
    {:else}
        <dl>
            {#each [['Calls received',result.calls ?? 0],['Open now',result.open ?? 0],['Average first response',duration(result.avgResponse)]] as pair}
                <div><dt class="muted">{pair[0]}</dt><dd>{pair[1]}</dd></div>
            {/each}
        </dl>
        <div class="columns">
            <section class="stack"><h3 class="title">Calls by code</h3>
                <div class="scroll stack">
                    {#each codes as c}
                        <div class="line stat">
                            <b class="num">{c.code}</b><span>{c.label}</span><div class="bar"><div style:width={100*c.n/max+'%'}></div></div><strong class="num">{c.n}</strong>
                        </div>
                    {:else}<p class="empty">No calls in this period.</p>{/each}
                </div>
            </section>
            <section class="stack"><h3 class="title">Response by unit</h3>
                <div class="scroll">
                    <table class="data">
                        <thead><tr><th>Unit</th><th>Name</th><th>Calls</th><th>Avg response</th></tr></thead>
                        <tbody>{#each list(result.perUnit) as u}
                            <tr><td class="num">{u.callsign || '—'}</td><td>{u.name}</td><td class="num">{u.calls}</td><td class="num">{duration(u.avgResponse)}</td></tr>
                        {/each}</tbody>
                    </table>
                    {#if !list(result.perUnit).length}<p class="empty">No unit responses in this period.</p>{/if}
                </div>
            </section>
        </div>
    {/if}
</div>

<style>
    .numbers { display:flex; flex-direction:column; flex:1; min-height:0; gap:24px; padding:24px 28px; background:var(--dark-8); }
    dl { display:flex; gap:12%; padding:22px 0; border-top:1px solid var(--border); border-bottom:1px solid var(--border); }
    dd { font:600 28px var(--font-mono); margin-top:6px; }
    .columns { display:grid; grid-template-columns:1fr 1fr; gap:36px; min-height:0; flex:1; }
    section { min-height:0; }
    .stat { display:grid; grid-template-columns:65px 180px 1fr 50px; padding:13px 0; }
    .stat strong { text-align:right; }
    .bar { background:var(--surface-hover); height:10px; border-radius:3px; overflow:hidden; }
    .bar div { background:var(--tone-blue); height:100%; }
</style>

<script>
    import { board, preference } from '../lib/store.svelte.js'
    import { appearance } from '../lib/appearance.svelte.js'
    import { speedLabel, smogLabel } from '../lib/format.js'
    import { act } from '../lib/nui.js'
    import Icon from '../lib/Icon.svelte'

    const reader = $derived(board.reader ?? {})
    const limit = $derived(reader.limit ?? board.prefs.readerLimit)
    const enabled = $derived(board.positionReader)
    const readings = $derived(['front', 'rear'].map(end => {
        const row = reader[end]
        const flags = row?.flags ?? []
        const tone = flags.some(f => f.tone === 'red') ? 'red' : flags.length ? 'amber' : null
        return { end, row, tone }
    }))
    let width = $state(window.innerWidth), height = $state(window.innerHeight)
    let panelWidth = $state(350), panelHeight = $state(210)
    let drag = $state(null)
    let saving = $state(false)
    const clamp = (n,a,b)=>Math.min(Math.max(n,a),Math.max(a,b))
    // Persist a fraction of the available travel. Changing resolution never puts the handle offscreen.
    const scale = $derived(appearance.scale)
    const freeX = $derived(Math.max(0,width-Math.ceil(panelWidth*scale)))
    const freeY = $derived(Math.max(0,height-Math.ceil(panelHeight*scale)))
    const pos = $derived(drag?.pos || board.prefs.readerPos)
    const x = $derived(clamp(pos ? Math.round(pos.x*freeX) : freeX-16,0,freeX))
    const y = $derived(clamp(Math.round((pos?.y ?? .32)*freeY),0,freeY))
    // Avoid alerts while driving. During placement the panel stays under the pointer.
    const conflict = $derived(!enabled && x<390*scale && (board.hit || board.popups.length || board.broadcast))
    const left = $derived(conflict ? Math.max(0,freeX-16) : x)
    function down(e) {
        if(!enabled || saving || drag || e.button!==0 || e.target.closest('button')) return
        drag={pointer:e.pointerId,dx:e.clientX-left,dy:e.clientY-y,pos}
        e.currentTarget.setPointerCapture(e.pointerId)
    }
    function move(e) {
        if(!enabled || saving || drag?.pointer!==e.pointerId) return
        drag.pos={x:clamp((e.clientX-drag.dx)/(freeX || 1),0,1),y:clamp((e.clientY-drag.dy)/(freeY || 1),0,1)}
    }
    async function release(e) {
        if(drag?.pointer!==e.pointerId) return
        move(e)
        saving = true
        try {
            await preference({ readerPos: { ...drag.pos } })
        } finally {
            saving = false
            drag = null
        }
    }
</script>

<svelte:window bind:innerWidth={width} bind:innerHeight={height}/>
<section class={['reader', { enabled }]} bind:offsetWidth={panelWidth} bind:offsetHeight={panelHeight}
    style:--reader-scale={scale} style:left={left+'px'} style:top={y+'px'} aria-label="Plate reader">
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <div class="spread head" onpointerdown={down} onpointermove={move} onpointerup={release} onpointercancel={()=>drag=null}>
        <b class="line">{#if enabled}<Icon name="move" size={15}/>{/if}Plate reader</b>
        {#if enabled}
            <span>Drag to position</span>
            <button class="inline-action" disabled={saving} onclick={() => board.positionReader = false}>{saving ? 'Saving…' : 'Done'}</button>
        {:else}
            <span>Patrol <b class="num">{speedLabel(reader.own, reader.unit)}</b></span>
            <span>Limit <b class="num">{limit ? speedLabel(limit, reader.unit) : 'Off'}</b></span>
        {/if}
    </div>
    {#each readings as { end, row: r, tone } (end + ':' + (r?.plate ?? ''))}
        {#snippet contents()}
            <span class="direction">{end}{#if r?.locked || (r && reader.held)}<b>Locked</b>{/if}</span>
            {#if r}
                <span class="plate">{r.plate}</span>
                <span class={['speed', { amber: limit > 0 && r.speed > limit }]}>{speedLabel(r.speed, reader.unit)}</span>
                <span class="meta">
                    <span class="truncate">{r.model || 'Unknown model'}</span>
                    {#if r.smog}<b style="color:var(--tone-{r.smog.tone})">Smog {smogLabel(r.smog)}</b>{/if}
                </span>
                {#each r.flags ?? [] as flag}
                    <b class="flag" style="color:var(--tone-{flag.tone})">{flag.text || flag.kind}</b>
                {/each}
                {#if r.stolenUnknown}<span class="flag amber">Stolen status unknown</span>{/if}
            {:else}<span class="muted">{reader.held ? 'On hold, not scanning' : 'No vehicle'}</span><span class="num muted">—</span>{/if}
        {/snippet}
        {const ink = $derived(tone ? 'var(--tone-' + tone + ')' : 'var(--text)')}
        {#if enabled && r && board.me.mdt?.shortcuts !== false}
            <button class="reading" style:--ink={ink} title="Open {r.plate} in MDT"
                onclick={() => act('openMdt', { kind: 'plate', value: r.plate })}>
                {@render contents()}
            </button>
        {:else}
            <div class="reading" style:--ink={ink}>{@render contents()}</div>
        {/if}
    {/each}
</section>

<style>
    .reader { position:absolute; width:min(354px,calc(100vw / var(--reader-scale))); max-height:calc(100vh / var(--reader-scale)); transform:scale(var(--reader-scale)); transform-origin:top left; z-index:10; background:var(--page); color:var(--text); border-radius:var(--radius); box-shadow:var(--frame-sm); pointer-events:none; overflow:hidden; font-size:13px; }
    .enabled { pointer-events:auto; z-index:30; overflow-y:auto; }
    .head { padding:8px 12px; flex-wrap:wrap; background:var(--rail); border-bottom:1px solid var(--line); color:var(--text-muted); font-size:12px; touch-action:none; }
    .head b { color:var(--text); font-size:12px; }
    .head .line { font-size:14px; }
    .enabled .head { cursor:move; position:sticky; top:0; }
    .enabled .head button { cursor:pointer; min-height:28px; }
    .reading { width:100%; display:grid; grid-template-columns:62px minmax(0,1fr) auto; column-gap:8px; row-gap:4px; padding:8px 12px; text-align:left; align-items:center; border-top:1px solid var(--line); min-height:60px; background:var(--page); }
    button.reading:hover { background:var(--card-hover); }
    .direction { font-weight:700; text-transform:uppercase; font-size:12px; color:var(--text-dim); grid-row:1/3; }
    .direction b { display:block; color:var(--tone-amber); text-transform:none; }
    .plate { color:var(--ink); font:700 18px/1.25 var(--font-mono); overflow-wrap:anywhere; }
    .speed { font:700 15px/1 var(--font-mono); }
    .meta,.flag { grid-column:2/-1; font-size:12px; }
    .meta { color:var(--text-muted); display:flex; gap:6px; justify-content:space-between; }
    .meta b { white-space:nowrap; }
    .flag { overflow-wrap:anywhere; }
</style>

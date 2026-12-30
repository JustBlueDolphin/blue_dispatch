<script>
    import { board, preference } from '../lib/store.svelte.js'
    import { appearance } from '../lib/appearance.svelte.js'
    import { speedLabel, smogLabel } from '../lib/format.js'
    import { act } from '../lib/nui.js'
    import Icon from '../lib/Icon.svelte'
    import RadarDigits from './RadarDigits.svelte'

    const reader = $derived(board.reader ?? {})
    const limit = $derived(reader.limit ?? board.prefs.readerLimit)
    const unit = $derived(reader.unit === 'kmh' ? 'km/h' : 'mph')
    const enabled = $derived(board.positionReader)
    const readings = $derived(['front', 'rear'].map(end => {
        const row = reader[end]
        const flags = row?.flags ?? []
        const tone = flags.some(f => f.tone === 'red') ? 'red' : flags.length ? 'amber' : null
        const delta = limit > 0 && Number.isFinite(row?.speed) ? row.speed - limit : null
        return { end, row, tone, delta }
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
        <b class="line">
            {#if enabled}
                <Icon name="move" size={16}/>
            {:else}
                <svg class="gauge" aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none"
                    stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                    <path d="M3.2 18a10 10 0 1 1 17.6 0H3.2ZM12 14l5-6M5 12h1m1.5-4 .8.8M12 6.5v1"/>
                    <circle cx="12" cy="14" r="1.1"/>
                </svg>
            {/if}
            Speed radar
        </b>
        {#if enabled}
            <span>Drag to position</span>
            <button class="inline-action" disabled={saving} onclick={() => board.positionReader = false}>{saving ? 'Saving…' : 'Done'}</button>
        {:else}
            <span>Patrol <b>{speedLabel(reader.own, reader.unit)}</b></span>
            <span class="limit">Limit <b>{limit ? speedLabel(limit, reader.unit) : 'Off'}</b></span>
        {/if}
    </div>
    {#each readings as { end, row: r, tone, delta } (end + ':' + (r?.plate ?? ''))}
        {#snippet contents()}
            <span class="measure">
                <span class="speed"><RadarDigits value={r?.speed}/>{#if r}<span>{unit}</span>{/if}</span>
                {#if delta !== null}
                    <b class={['difference', { over: delta > 0 }]}>
                        {delta === 0 ? 'At limit' : Math.abs(delta) + (delta > 0 ? ' over' : ' under')}
                    </b>
                {/if}
            </span>
            <span class="camera">
                <b class="direction"><span class={end}><Icon name="arrow" size={16}/></span>{end === 'front' ? 'Front' : 'Rear'}</b>
                {#if r?.locked || reader.held}
                    <span class="locked">
                        <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true">
                            <rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3m-4 5v2"/>
                        </svg>
                        {r ? 'Locked' : 'On hold'}
                    </span>
                {/if}
            </span>
            {#if r}
                <span class="target">
                    <span class={['plate', { long: r.plate.length > 8 }]}>{r.plate}</span>
                    {#if r.smog}
                        <b class="smog" style:color={`var(--tone-${r.smog.tone})`}>Smog {smogLabel(r.smog)}</b>
                    {/if}
                </span>
                {#each r.flags ?? [] as flag}
                    <b class="flag" style:color={`var(--tone-${flag.tone})`}><Icon name="panic" size={14}/><span>{flag.text || flag.kind}</span></b>
                {/each}
                {#if r.stolenUnknown}<span class="flag amber"><Icon name="panic" size={14}/>Stolen status unknown</span>{/if}
            {:else}
                <span class="muted">{reader.held ? 'Scan paused' : 'No vehicle'}</span>
            {/if}
        {/snippet}
        {#if enabled && r && board.me.mdt?.shortcuts !== false}
            <button class="reading" data-alert={tone} title="Open {r.plate} in MDT"
                onclick={() => act('openMdt', { kind: 'plate', value: r.plate })}>
                {@render contents()}
            </button>
        {:else}
            <div class="reading" data-alert={tone}>{@render contents()}</div>
        {/if}
    {/each}
</section>

<style>
    .reader {
        position:absolute;
        width:min(354px,calc(100vw / var(--reader-scale)));
        max-height:calc(100vh / var(--reader-scale));
        transform:scale(var(--reader-scale));
        transform-origin:top left;
        z-index:10;
        background:var(--card);
        color:var(--text);
        border-radius:var(--radius);
        box-shadow:var(--frame-sm);
        pointer-events:none;
        overflow:hidden;
        font-size:13px;
        font-variant-numeric:tabular-nums;
    }
    .enabled { pointer-events:auto; z-index:30; overflow-y:auto; }
    .head { padding:8px 12px; min-height:38px; flex-wrap:wrap; background:var(--rail); color:var(--text-muted); font-size:12px; touch-action:none; }
    .head b { color:var(--text); }
    .head .line { font-size:14px; }
    .gauge { color:var(--tone-green); }
    .head .limit { padding-left:10px; border-left:1px solid var(--line); }
    .enabled .head { cursor:move; position:sticky; top:0; z-index:1; }
    .enabled .head button { cursor:pointer; min-height:28px; }
    .reading {
        width:100%;
        display:grid;
        grid-template-columns:106px 1fr minmax(120px, 42%);
        align-items:center;
        gap:6px 10px;
        padding:8px 12px;
        min-height:72px;
        text-align:left;
        border-top:1px solid var(--line);
    }
    .reading[data-alert="red"] { box-shadow:inset 3px 0 var(--tone-red); }
    .reading[data-alert="amber"] { box-shadow:inset 3px 0 var(--tone-amber); }
    button.reading:hover { background:var(--card-hover); }
    .measure, .camera, .target { display:flex; flex-direction:column; justify-content:center; gap:4px; }
    .measure { align-items:center; align-self:stretch; padding-right:9px; border-right:1px solid var(--line); }
    .speed { display:flex; align-items:flex-end; gap:4px; width:100%; font-size:12px; font-weight:600; color:var(--text-muted); }
    .speed span { padding-bottom:1px; }
    .difference, .smog, .locked, .flag { font-size:12px; line-height:16px; }
    .difference { color:var(--tone-green); font-weight:600; }
    .over, .locked { color:var(--tone-amber); }
    .direction, .locked, .flag { display:flex; align-items:center; gap:4px; }
    .direction { font-size:14px; }
    .direction span { color:var(--text-muted); }
    .front { transform:rotate(-90deg); }
    .rear { transform:rotate(90deg); }
    .target, .reading > .muted { text-align:center; }
    .plate {
        position:relative;
        padding:4px 12px;
        border-radius:var(--radius-sm);
        background:#dce5ef;
        color:#10243a;
        box-shadow:inset 0 0 0 2px #edf5ff, inset 0 0 0 3px #8496a9;
        font:700 20px/24px var(--font-mono);
        letter-spacing:.03em;
        overflow-wrap:anywhere;
    }
    .plate::before, .plate::after {
        content:''; position:absolute; top:calc(50% - 2px); left:6px;
        width:4px; height:4px; border-radius:50%; background:#62768c; box-shadow:0 1px #fff;
    }
    .plate::after { left:auto; right:6px; }
    .plate.long { padding-inline:5px; font-size:13px; letter-spacing:0; }
    .plate.long::before, .plate.long::after { display:none; }
    .smog { overflow-wrap:anywhere; }
    .flag { grid-column:1/-1; gap:6px; overflow-wrap:anywhere; }
    .flag :global(svg) { flex-shrink:0; }
</style>

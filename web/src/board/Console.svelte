<script>
    import { untrack } from 'svelte'
    import { HintBar, Panel, Tabs } from '$kit'
    import { board, clock, escape } from '../lib/store.svelte.js'
    import { act } from '../lib/nui.js'
    import { availableCount, time } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'
    import Calls from './Calls.svelte'
    import Side from './Side.svelte'
    import Details from './Details.svelte'
    import NewCall from './NewCall.svelte'
    import LiveMap from './LiveMap.svelte'
    import History from './History.svelte'
    import Numbers from './Numbers.svelte'
    import Wanted from './Wanted.svelte'

    let { alerts } = $props()
    const tabs = $derived([{value:'live',label:'Live'},{value:'history',label:'History'},
        ...(board.me.plate?[{value:'wanted',label:'Wanted'}]:[]),{value:'numbers',label:'Activity'}])
    const selected = $derived(board.calls.find(c=>c.id===board.selected))
    const free = $derived(availableCount(board.units.list))
    // Only a deliberate move into Live should mark the incoming selection.
    let handoff = $state(null)
    $effect(() => {
        if (board.tab !== 'live') return
        handoff = untrack(() => board.selected)
        const timer = setTimeout(() => handoff = null, 850)
        return () => clearTimeout(timer)
    })
</script>

<div class="console">
    <header>
        <h1 class="line"><Icon name="radio" size={23}/>Dispatch</h1>
        <Tabs label="Dispatch views" {tabs} bind:value={board.tab} prevKey={null} nextKey={null}/>
        <div class="line ml-auto">
            <span class={['signal', { amber: !free }]}>{free} available</span>
            <span class="num">{board.me.callsign || board.me.name}</span>
            <span class="num">{time(clock.now)}</span>
        </div>
        {#if board.me.admin}<button class="tool" title="Dispatch settings" aria-label="Dispatch settings" onclick={()=>act('adminOpen')}><Icon name="gear" size={19}/></button>{/if}
        <HintBar hints={[{key:'Esc',label:'Exit console',onclick:escape}]}/>
    </header>
    {@render alerts?.()}
    {#if board.tab==='live'}
        <div class={['grid-live', { handoff: !!handoff && selected?.id === handoff }]}>
            <Calls/>
            <div class="map-column"><LiveMap/></div>
            {#if selected || board.creating}
                <Panel class="w-full">
                    <div class="scroll">
                        {#if board.creating}<NewCall/>{:else}{#key selected.id}<Details call={selected}/>{/key}{/if}
                    </div>
                </Panel>
            {:else}<Side/>{/if}
        </div>
    {:else if board.tab==='history'}<History/>
    {:else if board.tab==='wanted' && board.me.plate}<div class="page"><Wanted/></div>
    {:else}<Numbers/>{/if}
</div>

<style>
    .console { background:var(--rail); display:flex; flex-direction:column; height:100%; }
    header { display:flex; align-items:center; padding:12px 16px; gap:16px; border-bottom:1px solid var(--line); background:var(--page); }
    h1 { font-size:22px; font-weight:700; letter-spacing:-.02em; }
    header > div { gap:20px; }
    .signal { display:flex; align-items:center; gap:8px; font-size:13px; font-weight:600; }
    .signal::before { content:''; width:8px; height:8px; background:var(--tone-green); border-radius:50%; }
    .amber::before { background:currentColor; }
    .grid-live { flex:1; min-height:0; display:grid; grid-template-columns:var(--queue) minmax(0,1fr) var(--side); gap:12px; padding:12px; }
    .grid-live :global(.panel) { box-shadow:var(--inset); }
    .map-column { min-width:0; min-height:0; display:flex; flex-direction:column; }
    .page { flex:1; min-height:0; background:var(--page); }
    .handoff :global(.calls-panel [aria-current="true"]),
    .handoff :global(.map .anchor [aria-current="true"]),
    .handoff :global(.details > .spread:first-child b.num) {
        outline:2px solid var(--tone-blue);
        outline-offset:2px;
        animation:identify 160ms var(--ease);
    }
    @keyframes identify { from { outline-color:transparent; } }
    @media (max-width:1120px) {
        header, header > div { gap:8px; }
        header { padding:8px 12px; }
        header > div .num:last-child { display:none; }
    }
</style>

<script>
    import { HintBar, Panel, Tabs } from '$kit'
    import { board, clock, escape } from '../lib/store.svelte.js'
    import { act } from '../lib/nui.js'
    import { time } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'
    import Calls from './Calls.svelte'
    import Side from './Side.svelte'
    import Details from './Details.svelte'
    import NewCall from './NewCall.svelte'
    import LiveMap from './LiveMap.svelte'
    import History from './History.svelte'
    import Numbers from './Numbers.svelte'
    import Wanted from './Wanted.svelte'

    const tabs = $derived([{value:'live',label:'Live'},{value:'history',label:'History'},
        ...(board.me.plate?[{value:'wanted',label:'Wanted'}]:[]),{value:'numbers',label:'Numbers'}])
    const selected = $derived(board.calls.find(c=>c.id===board.selected))
    const free = $derived(board.units.list.filter(u=>u.status==='available' && u.service!=='dispatch' && !u.calls.length).length)
</script>

<div class="console">
    <header>
        <h1 class="line"><Icon name="radio" size={23}/>Dispatch</h1>
        <Tabs {tabs} bind:value={board.tab} prevKey={null} nextKey={null}/>
        <div class="line ml-auto">
            <span class={['signal', { amber: !free }]}>{free} available</span>
            <span class="num">{board.me.callsign || board.me.name}</span>
            <span class="num">{time(clock.now)}</span>
        </div>
        {#if board.me.admin}<button class="tool" title="Dispatch settings" aria-label="Dispatch settings" onclick={()=>act('adminOpen')}><Icon name="gear" size={19}/></button>{/if}
        <HintBar hints={[{key:'Esc',label:'Exit console',onclick:escape}]}/>
    </header>
    {#if board.tab==='live'}
        <div class="grid-live">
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
    .console { background:var(--dark-9); display:flex; flex-direction:column; height:100%; }
    header { display:flex; align-items:center; padding:12px 20px; gap:24px; border-bottom:1px solid var(--border); background:var(--dark-8); }
    h1 { font-size:19px; font-weight:700; letter-spacing:-.02em; }
    header > div { gap:20px; }
    .signal { display:flex; align-items:center; gap:8px; font-size:13px; font-weight:600; }
    .signal::before { content:''; width:8px; height:8px; background:var(--tone-green); border-radius:50%; }
    .amber::before { background:currentColor; }
    .grid-live { flex:1; min-height:0; display:grid; grid-template-columns:var(--queue) minmax(0,1fr) var(--side); gap:12px; padding:12px; }
    .grid-live :global(.panel) { box-shadow:var(--inset); }
    .map-column { min-width:0; min-height:0; display:flex; flex-direction:column; }
    .page { flex:1; min-height:0; background:var(--dark-8); }
</style>

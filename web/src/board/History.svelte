<script>
    import { onMount } from 'svelte'
    import { Button, Input, Panel, Toggle, isBrowser } from '$kit'
    import { board, choose, list, normCall } from '../lib/store.svelte.js'
    import { request, act } from '../lib/nui.js'
    import { dateTime, duration, services, SERVICE_LABEL, time, locationLabel } from '../lib/format.js'
    import Timeline from './Timeline.svelte'
    import LoadError from './LoadError.svelte'
    import Icon from '../lib/Icon.svelte'

    let text=$state(''), service=$state(''), code=$state(''), days=$state(7), mine=$state(false)
    let rows=$state([]), page=$state(1), more=$state(false), loading=$state(false), error=$state('')
    let call=$state(null), entries=$state([]), reading=$state(false), detailError=$state(''), reopening=$state(false)
    let seq=0, requestedPage=1
    async function search(to=1) {
        const n=++seq
        requestedPage=to
        loading=true
        call=null
        reading=false
        error=''
        const result=await request('history',{page:to,text:text.trim() || undefined,service:service||undefined,code:code||undefined,days:days||undefined,mine})
        if(n!==seq) return
        loading=false
        rows=list(result.rows).map(normCall)
        if(!result.ok){error=result.error || 'Could not load history';return}
        more=!!result.more
        page=to
    }
    async function open(row) {
        const n=++seq
        call=row
        reading=true
        detailError=''
        entries=[]
        const result=await request('callInfo',{id:row.id})
        if(n!==seq) return
        reading=false
        if(!result.ok || !result.call) { detailError=result.error || 'Could not load this call';return }
        call=normCall(result.call)
        entries=list(result.log)
    }
    async function reopen() {
        if(reopening || !call) return
        reopening=true
        const session=board.session
        const result=await act('reopen',{id:call.id},'Call reopened')
        reopening=false
        if(result && board.session===session && board.tab==='history') {
            board.tab='live'
            choose(result.id)
        }
    }
    onMount(async()=>{
        await search()
        if(isBrowser && location.search.includes('state=record') && rows.length) open(rows[0])
    })
</script>

<div class="history">
    <div class="top">
        <h2 class="title">Call history</h2>
        <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
        <div role="search" class="filters" onkeydown={e=>{if(e.key==='Enter' && e.target.tagName==='INPUT') search()}}>
            <Input label="Search history" placeholder="Call number, title, vehicle or result" bind:value={text}/>
            <label><span>Service</span><select bind:value={service}><option value="">All services</option>{#each services as s}<option value={s.value}>{s.label}</option>{/each}</select></label>
            <label><span>Code</span><select bind:value={code}><option value="">All codes</option>{#each Object.keys(board.codes) as c}<option value={c}>{c}</option>{/each}</select></label>
            <label><span>Closed within</span><select bind:value={days}>{#each [1,7,30,90,0] as n}<option value={n}>{n?n+(n===1?' day':' days'):'All time'}</option>{/each}</select></label>
            <div class="line"><Toggle label="My closed calls" checked={mine} onchange={v=>mine=v}/>Mine</div>
            <Button disabled={loading} onclick={()=>search()}>Search</Button>
        </div>
    </div>
    <div class="flex min-h-0 flex-1 gap-4">
        <div class="stack flex-1">
            <div class="scroll">
                {#if loading}<p class="empty" role="status">Searching closed calls…</p>
                {:else if error}<LoadError message={error} retry={()=>search(requestedPage)}/>
                {:else}
                    <table class="data">
                        <thead><tr><th>Call</th><th>Incident</th><th>Service</th><th>Result</th><th>Response</th><th>Closed</th></tr></thead>
                        <tbody>
                            {#each rows as row (row.id)}
                                <tr class={{ current: row.id === call?.id }}>
                                    <td><button class="inline-action num" onclick={()=>open(row)}>#{row.id}</button></td>
                                    <td><button class="text-left" onclick={()=>open(row)}><b>{row.title}</b><p class="sub">{row.code} · {locationLabel(row)}</p></button></td>
                                    <td>{SERVICE_LABEL[row.service]}</td><td class="capitalize">{row.outcome || '—'}</td>
                                    <td class="num">{duration(row.responseSeconds)}</td><td>{dateTime(row.closed)}</td>
                                </tr>
                            {/each}
                        </tbody>
                    </table>
                    {#if !rows.length}<div class="empty"><strong>No closed calls found</strong>Try a longer date range or clear a filter.</div>{/if}
                {/if}
            </div>
            <div class="line">
                <Button size="sm" variant="outline" disabled={loading || page===1} onclick={()=>search(page-1)}>Previous</Button>
                <span class="sub">Page {page}</span>
                <Button size="sm" variant="outline" disabled={loading || !more} onclick={()=>search(page+1)}>Next</Button>
            </div>
        </div>
        {#if call}
            <Panel class="w-[380px] shrink-0">
                <div class="scroll stack text-sm">
                    <div class="spread"><b>Call #{call.id}</b><button class="tool" aria-label="Close record" onclick={()=>{seq++;call=null}}><Icon name="x" size={18}/></button></div>
                    <h3 class="title">{call.title}</h3>
                    {#if reading}<p class="amber">Loading timeline…</p>
                    {:else if detailError}<LoadError message={detailError} retry={()=>open(call)}/>
                    {:else}
                        <p>{call.description || locationLabel(call)}</p>
                        <div class="sheet">
                            <div class="spread"><b class="capitalize">{call.outcome || 'Closed'}</b>{call.closedBy || ''}</div>
                            <p>{call.outcomeNote || 'No closing note'}</p><p class="sub">{dateTime(call.closed)} · Response {duration(call.responseSeconds)}</p>
                        </div>
                        {#if call.vehicle?.plate && board.me.plate && board.me.mdt?.shortcuts !== false}<Button size="sm" variant="outline" onclick={()=>act('openMdt',{kind:'plate',value:call.vehicle.plate})}>Open {call.vehicle.plate} in MDT</Button>{/if}
                        {#if call.canEdit}<Button disabled={reopening} onclick={reopen}>{reopening?'Reopening…':'Reopen call'}</Button>{/if}
                        <b>Units · {call.units.length}</b>
                        {#each call.units as u}
                            <div><b>{u.callsign}</b> {u.name}<p class="sub">Joined {time(u.attached)} · Arrived {time(u.arrived)} · Left {time(u.departed)}</p></div>
                        {/each}
                        <h3 class="section-title sep">Timeline</h3><Timeline {entries}/>
                    {/if}
                </div>
            </Panel>
        {/if}
    </div>
</div>
<style>
    .history { display:flex; flex-direction:column; flex:1; min-height:0; background:var(--page); padding:24px; gap:16px; }
    h2.title { font-size:22px; }
    .filters { display:grid; grid-template-columns:minmax(200px,460px) 160px 120px 132px auto auto; gap:12px; align-items:end; justify-content:start; margin-top:16px; }
    .filters > label { display:grid; gap:6px; }
    .filters > label > span { color:var(--text-muted); font-size:12px; font-weight:600; }
    .filters select,.filters > div { height:38px; }
    .data td:nth-child(2) { width:36%; }
    .history .scroll { overflow-x:auto; }
</style>

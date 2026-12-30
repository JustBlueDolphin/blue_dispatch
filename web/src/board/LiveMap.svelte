<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { board, choose, assign, createAt, statusOf } from '../lib/store.svelte.js'
    import { openMenu } from '../lib/menu.svelte.js'
    import { PRIORITY_TONE, family, range, serviceTone } from '../lib/format.js'
    import { say } from '../lib/toast.svelte.js'
    import Icon from '../lib/Icon.svelte'

    // North is positive world Y. These are the phone atlas bounds, not the limits of the playable area.
    const tileW = 12353 / 4, tileH = 12488 / 4
    const tiles = Array.from({length:16},(_,i)=>{
        const col=i%4, row=Math.floor(i/4)
        return { src:'./map/'+col+'_'+row+'.webp', x:-5660+col*tileW, y:8429-row*tileH }
    })
    let map
    let width = $state(0)
    let height = $state(0)
    let cx = $state(-95), cy = $state(-960), zoom = $state(1)
    let drag = $state(null)
    let over = $state(null)
    let failed = $state(false)
    const base = $derived(Math.max(.1,Math.min(width/2950,height/2350)))
    const scale = $derived(base*zoom)
    const selected = $derived(board.calls.find(c=>c.id===board.selected))
    const moving = $derived(board.edit && board.edit.id === selected?.id && board.me.canAssign &&
        selected?.canEdit && !selected.tracker && !selected.follows)
    const placing = $derived(moving || board.form?.place==='map')
    const sx = x => width/2 + (x-cx)*scale
    const sy = y => height/2 - (y-cy)*scale
    const inside = (x,y,r=75) => Number.isFinite(x) && Number.isFinite(y) && sx(x)>-r && sx(x)<width+r && sy(y)>-r && sy(y)<height+r
    const transform = (x,y) => 'translate('+Math.round(sx(x))+'px,'+Math.round(sy(y))+'px)'
    const step = $derived([1,2,5,10,20,50,100,200,500,1000,2000,5000].find(n=>n*scale>=65) || 5000)
    const activeTiles = $derived(tiles.filter(t=>sx(t.x+tileW)>-4 && sx(t.x)<width+4 && sy(t.y-tileH)>-4 && sy(t.y)<height+4))
    const calls = $derived(board.calls.filter(c=>inside(c.x,c.y,60+(c.radius||0)*scale)))
    const units = $derived.by(()=>{
        const vehicles = new Set()
        const rows = []
        const roster = board.me.service==='hospital'
            ? [...board.units.list,...(board.beds?.incoming || []).map(u=>({...u,service:'ems',status:'transporting',calls:u.callId?[u.callId]:[]}))]
            : board.units.list
        for(const u of roster) {
            const p = board.positions[u.citizenid]
            if(!p || u.status==='out' || u.service==='hospital' || !inside(p[0],p[1])) continue
            if(u.vehicle && vehicles.has(u.vehicle) && board.unit!==u.citizenid) continue
            if(u.vehicle) vehicles.add(u.vehicle)
            rows.push({u,p})
        }
        return rows
    })
    const dense = $derived(calls.length+units.length>32)
    // Group in projected pixels. The current selection leads its group, then
    // calls by urgency. Only an individual call can be a drag target.
    const markers = $derived.by(() => {
        const points = [
            ...calls.map(c => ({ id:'c'+c.id, c, x:sx(c.x), y:sy(c.y), active:c.id===board.selected })),
            ...units.map(({u,p}) => ({ id:'u'+u.citizenid, u, x:sx(p[0]), y:sy(p[1]), active:u.citizenid===board.unit })),
        ]
        points.sort((a,b) => +b.active - +a.active || (a.c?.priority ?? 4) - (b.c?.priority ?? 4))
        const groups = []
        for (const point of points) {
            if (point.x<0 || point.x>width || point.y<0 || point.y>height) continue
            // Keep the whole click area available at the edges. Search radii
            // and new-call placement still use exact world coordinates.
            const x = Math.round(Math.max(18, Math.min(width-18, point.x)))
            const y = Math.round(Math.max(18, Math.min(height-18, point.y)))
            const nearby = groups.find(g => Math.abs(g.x-x)<36 && Math.abs(g.y-y)<36)
            if (nearby) nearby.points.push(point)
            else groups.push({ x, y, first:point, points:[point], transform:'translate('+x+'px,'+y+'px)' })
        }
        return groups
    })
    const singles = $derived(new Map(markers.filter(g=>g.points.length===1).map(g=>[g.first.id,g.transform])))
    const clusters = $derived(markers.filter(g=>g.points.length>1))
    const grouped = $derived(new Set(clusters.flatMap(g=>g.points.map(point=>point.id))))
    function showNearby(event, group) {
        openMenu(event, {
            title:'Nearby calls and units',
            subtitle:'Select a call or unit to focus it',
            items:group.points.map(({c,u,active})=>c ? {
                label:'#'+c.id+' · '+c.title, hint:'P'+c.priority, icon:family(c), active,
                valid:()=>board.calls.some(row=>row.id===c.id),
                action:()=>choose(c.id),
            } : {
                label:(u.callsign || u.dept || '')+' · '+u.name, hint:statusOf(u.service,u.status).label, icon:'user', active,
                valid:()=>units.some(row=>row.u.citizenid===u.citizenid),
                action:()=>choose(null,u.citizenid),
            }),
        })
    }
    // Suppress only crowded captions. A selected marker always wins.
    const labels = $derived.by(()=>{
        const labels=new Map()
        if (dense || zoom<.55) return labels
        const points=[
            ...calls.map(c=>({id:'c'+c.id,x:sx(c.x),y:sy(c.y),w:Math.max(40,(''+c.id).length*8+18)})),
            ...units.map(({u,p})=>({id:'u'+u.citizenid,x:sx(p[0]),y:sy(p[1]),w:Math.max(48,(u.callsign || '').length*8+12)})),
            ...board.hospitals.filter(h=>inside(h.x,h.y)).map(h=>({id:'h'+h.id,x:sx(h.x),y:sy(h.y),w:h.label.length*8+10})),
        ]
        const occupied = points.map(p=>[p.x,p.y,18,19])
        for (const p of points) {
            for (const [side,x,y] of [['below',p.x,p.y+30],['above',p.x,p.y-34],['right',p.x+21+p.w/2,p.y],['left',p.x-21-p.w/2,p.y]]) {
                if (x-p.w/2<3 || x+p.w/2>width-3 || y<12 || y>height-12) continue
                if (occupied.some(([a,b,w,h])=>Math.abs(x-a)<w+p.w/2 && Math.abs(y-b)<h+10)) continue
                labels.set(p.id,side)
                occupied.push([x,y,p.w/2,11])
                break
            }
        }
        return labels
    })
    const atHospital = h => calls.some(c=>Math.abs(c.x-h.x)*scale<28 && Math.abs(c.y-h.y)*scale<28)
    const heading = kind => kind==='foot'?'user':kind || 'car'
    function centre(x,y) {
        cx=Math.max(-6600,Math.min(8600,x))
        cy=Math.max(-6600,Math.min(9600,y))
    }
    function focus() {
        const p = board.positions[board.unit]
        if (p) centre(p[0],p[1])
        else if (Number.isFinite(selected?.x) && Number.isFinite(selected?.y)) centre(selected.x,selected.y)
        else centre(-95,-960)
    }
    $effect(()=>{
        const id=board.selected, unit=board.unit
        if (id || unit) untrack(focus)
    })
    function magnify(factor,x=width/2,y=height/2) {
        const old=scale
        zoom=Math.max(.12,Math.min(12,zoom*factor))
        centre(cx+(x-width/2)*(1/old-1/scale),cy-(y-height/2)*(1/old-1/scale))
    }
    function wheelable(node) {
        function wheel(e) {
            e.preventDefault()
            const r=node.getBoundingClientRect()
            magnify(e.deltaY>0?1/1.25:1.25,(e.clientX-r.left)*width/r.width,(e.clientY-r.top)*height/r.height)
        }
        node.addEventListener('wheel',wheel,{passive:false})
        return ()=>node.removeEventListener('wheel',wheel)
    }
    function down(e) {
        if(e.button!==0 || e.target.closest('button')) return
        const rect = map.getBoundingClientRect()
        drag={x:e.clientX,y:e.clientY,cx,cy,moved:false,ratio:width/rect.width}
        map.setPointerCapture(e.pointerId)
    }
    function dropTarget(e) {
        const hit = document.elementFromPoint(e.clientX, e.clientY)?.closest('[data-call]')
        return hit ? Number(hit.dataset.call) : null
    }
    function pointerMove(e) {
        if(!drag) return
        const dx=e.clientX-drag.x,dy=e.clientY-drag.y
        if(Math.abs(dx)+Math.abs(dy)<5 && !drag.moved) return
        drag.moved=true
        if(drag.cid) {
            drag.dx=dx
            drag.dy=dy
            over=dropTarget(e)
        } else centre(drag.cx-dx*drag.ratio/scale,drag.cy+dy*drag.ratio/scale)
    }
    function up(e) {
        if(!drag) return
        const d=drag
        drag=null
        if(d.cid) {
            if(d.moved && over) {
                const target = dropTarget(e)
                if (target === over && board.me.canAssign && board.calls.some(c => c.id === target)) {
                    assign(target, d.cid)
                } else say('Drop target changed. Drag the unit to #' + over + ' again.', true)
            }
            else if(!d.moved) choose(null,board.unit===d.cid?null:d.cid)
            else if (document.elementFromPoint(e.clientX,e.clientY)?.closest('.cluster')) {
                say('Choose a call from the group before assigning a unit.', true)
            }
            over=null
            return
        }
        if(d.moved || board.form?.pending) return
        const rect=map.getBoundingClientRect()
        const x=Math.round(cx+((e.clientX-rect.left)/rect.width-.5)*width/scale)
        const y=Math.round(cy-((e.clientY-rect.top)/rect.height-.5)*height/scale)
        if (x< -6000 || x>8000 || y< -6000 || y>9000) return say('Choose a point inside the dispatch area',true)
        if (board.edit && !moving) return say('Finish editing the call before placing a new one.', true)
        if (board.creating || moving) {
            board.point={x,y}
            if(board.form) board.form.place='map'
        } else createAt({x,y})
    }
    function grab(e,u) {
        if(e.button!==0) return
        e.stopPropagation()
        if(!board.me.canAssign) return
        drag={cid:u.citizenid,x:e.clientX,y:e.clientY,moved:false,dx:0,dy:0,name:u.callsign || u.name}
        map.setPointerCapture(e.pointerId)
    }
    function drop(e,id) {
        const cid=e.dataTransfer.getData('text/unit')
        if(cid && board.me.canAssign) assign(id,cid)
        over=null
    }
</script>

<div class={['map', { placing, dense, panning: drag?.moved }]}>
    <div class="map-tools">
        <div class="regions">
            <Button size="sm" variant="subtle" onclick={()=>{zoom=1;centre(-95,-960)}}>City</Button>
            <Button size="sm" variant="subtle" onclick={()=>{zoom=Math.min(height/11400,width/9600)/base;centre(0,1750)}}>County</Button>
        </div>
        <div class="toolbar">
            <button onclick={()=>magnify(1.3)} aria-label="Zoom in" title="Zoom in">+</button>
            <button onclick={()=>magnify(1/1.3)} aria-label="Zoom out" title="Zoom out">−</button>
            <button onclick={()=>{zoom=1;focus()}} aria-label="Centre selection" title="Centre selection"><Icon name="shots" size={18}/></button>
        </div>
    </div>
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <div class="canvas" {@attach wheelable} bind:this={map} bind:clientWidth={width} bind:clientHeight={height}
        onpointerdown={down} onpointermove={pointerMove} onpointerup={up} onpointercancel={()=>{drag=null;over=null}}>
        <div class="atlas">
            {#each activeTiles as tile (tile.src)}
                <img src={tile.src} alt="" draggable="false" onerror={()=>failed=true}
                    style:transform={transform(tile.x,tile.y)} style:width={Math.ceil(tileW*scale)+1+'px'} style:height={Math.ceil(tileH*scale)+1+'px'}/>
            {/each}
        </div>
        {#each board.hospitals as h (h.id)}
            {#if inside(h.x,h.y)}
                <div class={['anchor hospital', { offset: atHospital(h) }]} style:transform={transform(h.x,h.y)}><span><Icon name="medical" size={17}/></span>
                    {#if !atHospital(h) && labels.has('h'+h.id)}<b class={labels.get('h'+h.id)}>{h.label}</b>{/if}
                </div>
            {/if}
        {/each}
        {#each calls as c (c.id)}
            {const active = $derived(board.selected===c.id || over===c.id)}
            {#if c.radius && (active || (!dense && !grouped.has('c'+c.id)))}
                <div class="anchor" style:transform={transform(c.x,c.y)} style="--ink:var(--tone-{PRIORITY_TONE[c.priority]})">
                    <div class="radius" style:width={2*c.radius*scale+'px'} style:height={2*c.radius*scale+'px'}></div>
                </div>
            {/if}
            {#if singles.has('c'+c.id)}
                <div class={['anchor incident', { active }]} style:transform={singles.get('c'+c.id)} style="--ink:var(--tone-{PRIORITY_TONE[c.priority]})">
                    <button data-call={c.id} aria-current={board.selected===c.id} aria-label="Call #{c.id} {c.title}" title="#{c.id} · {c.title}" onclick={()=>choose(c.id)}
                        ondragover={e=>{if(board.me.canAssign){e.preventDefault();over=c.id}}} ondragleave={()=>over=null} ondrop={e=>drop(e,c.id)}>
                        <Icon name={family(c)} size={dense && !active?14:18}/>
                    </button>
                    {#if active || labels.has('c'+c.id)}<b class={labels.get('c'+c.id) || 'below'}>#{c.id}</b>{/if}
                </div>
            {/if}
        {/each}
        {#each units as row (row.u.citizenid)}
            {const u = $derived(row.u)}
            {const p = $derived(row.p)}
            {const active = $derived(board.unit===u.citizenid)}
            {const label = $derived((u.callsign || u.dept || '')+' '+u.name+' · '+statusOf(u.service,u.status).label+(u.calls[0]?' #'+u.calls[0]:''))}
            {#if singles.has('u'+u.citizenid)}
                <div class={['anchor unit', { active, flash: !!p[4], dragging: drag?.cid && drag.moved }]}
                    style:transform={singles.get('u'+u.citizenid)} style="--ink:var(--tone-{serviceTone[u.service] || 'grey'})">
                    <div class="heading" style:transform="rotate({-(p[2]||0)}deg)"></div>
                    <button aria-label={label} title={label} onpointerdown={e=>grab(e,u)}
                        onclick={e=>{if(!board.me.canAssign || !e.detail) choose(null,active?null:u.citizenid)}}>
                        <Icon name={heading(p[3])} size={dense?13:16}/>
                    </button>
                    {#if active || labels.has('u'+u.citizenid)}<b class={labels.get('u'+u.citizenid) || 'below'}>{u.callsign || u.dept}</b>{/if}
                </div>
            {/if}
        {/each}
        {#each clusters as group (group.first.id)}
            {const first = $derived(group.first)}
            {const tone = $derived(first.c ? PRIORITY_TONE[first.c.priority] : serviceTone[first.u.service] || 'grey')}
            <div class={['anchor cluster', { active:first.active }]} style:transform={group.transform} style="--ink:var(--tone-{tone})">
                <button aria-haspopup="menu" aria-current={first.active} aria-label="Show {group.points.length} nearby markers"
                    title="View {group.points.length} nearby calls and units" onclick={event=>showNearby(event,group)}
                    ondragover={event=>{event.preventDefault();over=null;event.dataTransfer.dropEffect='none'}}>
                    {group.points.length}
                </button>
                {#if first.active}<b class="below">{first.c ? '#'+first.c.id : first.u.callsign || first.u.dept}</b>{/if}
            </div>
        {/each}
        {#if board.point && placing}
            <div class="anchor pin" style:transform={transform(board.point.x,board.point.y)}><Icon name="pin" size={34}/></div>
        {/if}
        {#if drag?.cid && drag.moved}
            <div class="ghost" style:left={drag.x+drag.dx+10+'px'} style:top={drag.y+drag.dy+8+'px'}>{drag.name} {over?' → #'+over:'· Drop on a call'}</div>
        {/if}
    </div>
    {#if failed || placing}
        <div class="instruction">{failed?'Map images unavailable':moving?'Click to move call #'+board.selected:'Click to place the new call'}</div>
    {/if}
    <div class="key">
        <div class="scale" style:width={step*scale+'px'}>{range(step)}</div>
        <div class="legend"><span style="color:var(--tone-blue)">●</span> Police <span style="color:var(--tone-green)">●</span> EMS <Icon name="medical" size={14}/> Hospital</div>
    </div>
</div>
<div class="strip sub">
    <span>Drag to pan · Scroll to zoom · Click to place</span>
    {#if clusters.length}<span>Select a number to see nearby calls and units</span>
    {:else if board.me.canAssign}<span>Drag a unit onto a call</span>{/if}
</div>

<style>
    .map { flex:1; min-height:0; display:flex; flex-direction:column; background:var(--page); border-radius:var(--radius); box-shadow:var(--inset); isolation:isolate; }
    .canvas { flex:1; min-height:0; position:relative; overflow:hidden; cursor:grab; touch-action:none; background:var(--well); }
    .map.placing .canvas { cursor:crosshair; }
    /* While placing, a point under an existing symbol must be selectable too. */
    .map.placing .anchor button { pointer-events:none; }
    .map.panning .canvas { cursor:grabbing; }
    .atlas { position:absolute; inset:0; overflow:hidden; pointer-events:none; opacity:.50; }
    img { position:absolute; left:0; top:0; max-width:none; }
    .anchor { position:absolute; left:0; top:0; width:0; height:0; pointer-events:none; }
    .anchor button,.hospital span { position:absolute; top:0; left:0; transform:translate(-50%,-50%); display:grid; place-items:center; width:30px; height:30px; border-radius:var(--radius-sm); background:var(--ink); color:var(--dark-9); box-shadow:0 0 0 2px var(--dark-9),0 2px 6px var(--frame-dark); pointer-events:auto; }
    .anchor button:focus-visible { outline:3px solid var(--text); outline-offset:2px; }
    .anchor b { background:var(--window-flat); color:var(--text); font:600 12px/18px var(--font-mono); position:absolute; top:18px; left:0; transform:translateX(-50%); padding:0 4px; white-space:nowrap; border-radius:4px; }
    .hospital span { background:var(--text); color:var(--dark-9); width:24px; height:24px; pointer-events:none; }
    .hospital b { font-family:var(--font); }
    .hospital.offset span { left:-29px; }
    .anchor b.above { top:-43px; }
    .anchor b.left { top:-9px; left:-21px; transform:translateX(-100%); }
    .anchor b.right { top:-9px; left:21px; transform:none; }
    .incident { z-index:3; }
    .unit { z-index:2; }
    .unit button { width:28px; height:28px; border:2px solid var(--ink); border-radius:50%; color:var(--ink); background:var(--dark-9); }
    .unit b { color:var(--ink); top:16px; }
    .heading { position:absolute; width:0; height:0; }
    .heading::before { content:''; position:absolute; left:-5px; top:-23px; border-left:5px solid transparent; border-right:5px solid transparent; border-bottom:8px solid var(--ink); }
    .unit.dragging button { pointer-events:none; }
    .unit.flash button { animation:siren 1.2s steps(2,end) infinite; }
    @keyframes siren { 50% { box-shadow:0 0 0 3px var(--text); } }
    .radius { position:absolute; transform:translate(-50%,-50%); border:2px dashed var(--ink); border-radius:50%; min-width:46px; min-height:46px; }
    .radius::after { content:''; position:absolute; inset:0; border-radius:50%; background:var(--ink); opacity:.2; }
    .cluster { z-index:3; }
    .cluster button { font:700 13px var(--font-mono); border:2px solid var(--rail); box-shadow:0 0 0 2px var(--ink); border-radius:50%; }
    .dense .anchor:not(.active) .heading { display:none; }
    .anchor:hover,.anchor:focus-within,.anchor.active { z-index:5; }
    .active button,.anchor button:hover { outline:2px solid var(--text); outline-offset:3px; }
    .anchor.active b.below { top:21px; font-size:13px; }
    .pin { z-index:6; color:var(--text); }
    .pin :global(svg) { transform:translate(-50%,-100%); background:var(--accent); border-radius:50%; }
    .map-tools, .key { display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:8px; padding:8px; }
    .toolbar,.regions { display:flex; gap:4px; }
    .toolbar button { display:grid; place-items:center; width:30px; height:30px; font-size:21px; border-radius:var(--radius-sm); }
    .toolbar button:hover { background:var(--surface-active); }
    .regions :global(button.btn) { color:var(--text); padding:0 10px; }
    .ghost { position:fixed; pointer-events:none; z-index:40; background:var(--page); padding:8px; box-shadow:var(--frame-sm); border-radius:var(--radius-sm); }
    .scale { font:600 12px var(--font-mono); text-align:center; border-bottom:2px solid var(--text); }
    .legend { display:flex; gap:6px; align-items:center; font-size:12px; }
    .legend span:nth-child(2),.legend :global(svg) { margin-left:8px; }
    .instruction { padding:8px 12px; color:var(--tone-amber); font-weight:600; text-align:center; font-size:13px; }
    .strip { display:flex; justify-content:space-between; flex-wrap:wrap; padding:8px 4px 0; gap:4px; }
</style>

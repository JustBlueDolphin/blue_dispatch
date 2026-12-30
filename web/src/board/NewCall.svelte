<script>
    import { Button, Segmented, Input } from '$kit'
    import { board, choose } from '../lib/store.svelte.js'
    import { services, priorities } from '../lib/format.js'
    import { act } from '../lib/nui.js'

    const form = board.form
    const codes = $derived(Object.entries(board.codes).filter(([,c])=>c.service===form.service || c.service==='both'))
    const places = [{value:'here',label:'Here'},{value:'waypoint',label:'Waypoint'},{value:'map',label:'Map'}]
    $effect(()=>{ if (!codes.some(([k])=>k===form.code)) form.code='' })
    function pick(event) {
        const value=event.currentTarget.value
        if (!form.title || Object.values(board.codes).some(c=>c.label===form.title)) form.title=board.codes[value]?.label || ''
    }
    async function create() {
        if (form.pending || !form.title.trim() || !form.code || (form.place==='map' && !board.point)) return
        const { code, title, description, priority, place, service } = form
        form.pending=true
        const result = await act('create',{code,title:title.trim(),description:description.trim(),priority,place,service,...(place==='map'?board.point:{})},'Call created')
        form.pending=false
        if (result && form===board.form) choose(board.calls.some(c=>c.id===result.id) ? result.id : null)
    }
</script>

<fieldset class="stack text-sm" disabled={form.pending}>
    <h2 class="title">New call</h2>
    {#if board.me.service==='dispatch'}<Segmented label="Service" options={services} bind:value={form.service}/>{/if}
    <label class="stack gap-1"><span class="caption">Code</span>
        <select bind:value={form.code} onchange={pick}><option value="" disabled>Choose a code</option>
            {#each codes as [code,c]}<option value={code}>{code} · {c.label}</option>{/each}
        </select>
    </label>
    <Input label="Title" placeholder="What happened" bind:value={form.title}/>
    <label class="stack gap-1"><span class="caption">Description</span><textarea rows="3" maxlength="500" placeholder="Details for responding units" bind:value={form.description}></textarea></label>
    <span class="caption">Priority</span><Segmented label="Priority" options={priorities} bind:value={form.priority}/>
    <span class="caption">Place</span><Segmented label="Place" options={places} bind:value={form.place}/>
    {#if form.place === 'map'}
        {#if !board.console}<Button variant="outline" onclick={()=>act('openConsole')}>Choose on live map</Button>
        {:else}<p class="sub">{board.point ? 'Map pin · '+board.point.x+', '+board.point.y : 'Click the map to place the call.'}</p>{/if}
    {/if}
    {#if form.title.length>80}<p class="error">Keep the title under 81 characters.</p>{/if}
    <div class="pairs">
        <Button variant="outline" onclick={()=>choose()}>Cancel</Button>
        <Button disabled={!form.code || !form.title.trim() || form.title.length>80 || (form.place==='map' && !board.point)} onclick={create}>{form.pending?'Creating…':'Create call'}</Button>
    </div>
</fieldset>

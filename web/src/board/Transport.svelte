<script>
    import { untrack } from 'svelte'
    import { Button, Segmented } from '$kit'
    import { board } from '../lib/store.svelte.js'
    import { act } from '../lib/nui.js'
    let { call = null, done } = $props()
    const start = untrack(()=>call?.handover)
    let hospital = $state(start?.hospital || board.hospitals[0]?.id || '')
    let condition = $state(start?.condition || 'stable')
    let note = $state(start?.note || '')
    let saving = $state(false)
    async function send(cancel) {
        if (saving) return
        saving=true
        const result = await act('transport', cancel ? {cancel:true} : {id:call?.id,hospital,condition,note:note.trim()}, cancel ? 'Transport cancelled' : 'Hospital notified')
        saving=false
        if (result) done()
    }
</script>
<fieldset class="sheet" disabled={saving}>
    <div class="spread"><b>Announce patient</b><button class="inline-action" onclick={done}>Back</button></div>
    <label><span class="caption">Destination</span>
        <select bind:value={hospital}>{#each board.hospitals as h}<option value={h.id}>{h.label}</option>{/each}</select>
    </label>
    <span class="caption">Condition</span>
    <Segmented options={[{value:'stable',label:'Stable'},{value:'serious',label:'Serious'},{value:'critical',label:'Critical'}]} bind:value={condition} />
    <label><span class="caption">Handover note</span><textarea rows="2" maxlength="200" bind:value={note} placeholder="What should the team prepare?"></textarea></label>
    <Button disabled={!hospital} onclick={()=>send(false)}>Notify hospital</Button>
    {#if board.me.status==='transporting' || start}
        <Button size="sm" variant="danger" onclick={()=>send(true)}>Cancel my transport</Button>
    {/if}
</fieldset>

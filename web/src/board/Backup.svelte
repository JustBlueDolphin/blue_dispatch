<script>
    import { Button } from '$kit'
    import { act } from '../lib/nui.js'
    let { call = null, done } = $props()
    const levels = [['code2','Code 2'],['code3','Code 3'],['ems','Medic needed'],['police','Police needed']]
    async function send(level) {
        if (await act('backup',{level,id:call?.id},level==='clear'?'Code 4 sent':'Backup requested')) done()
    }
</script>
<div class="sheet">
    <div class="spread"><b>Backup {call ? '· #'+call.id : ''}</b><button class="inline-action" onclick={done}>Cancel</button></div>
    <div class="pairs">
        {#each levels as [level,label]}
            {#if call?.service!=='hospital' || level.startsWith('code')}
                <Button size="sm" variant={level==='code3'?'danger':'outline'} onclick={()=>send(level)}>{label}</Button>
            {/if}
        {/each}
    </div>
    <Button size="sm" variant="outline" onclick={()=>send('clear')}>Code 4 · Enough units</Button>
</div>

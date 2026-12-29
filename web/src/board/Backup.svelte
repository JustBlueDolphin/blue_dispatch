<script module>
    import { act } from '../lib/nui.js'
    import { say } from '../lib/toast.svelte.js'

    export async function sendBackup(level, id, revision) {
        const result = await act('backup', { level, id, revision })
        if (!result) return false
        const labels = { code2: 'Code 2 backup requested', code3: 'Code 3 backup requested', clear: 'Code 4 sent',
            ems: 'Medic requested', police: 'Police requested' }
        const message = labels[result.level ?? result.backup ?? level] || 'Backup updated'
        say(result.id ? message + ' · #' + result.id : message)
        return true
    }
</script>

<script>
    import { untrack } from 'svelte'
    import { Button } from '$kit'
    import { board } from '../lib/store.svelte.js'

    let { call = null, done } = $props()
    const options = $derived(board.calls.filter(c => c.mine || c.ownDistress || c.follows === board.me.citizenid))
    const primary = $derived(board.units.list.find(u => u.citizenid === board.me.citizenid)?.calls[0])
    const preferred = $derived(options.find(c => c.ownDistress || c.follows === board.me.citizenid) ||
        options.find(c => c.id === primary) || options[0])
    let id = $state(untrack(() => call?.id ?? preferred?.id))
    const target = $derived(call || options.find(c => c.id === id))
    const emergency = $derived(target?.backup === 'code3' || target?.origin === 'panic')
    const canClear = $derived(target && !target.cleared && (!['panic', 'backup'].includes(target.origin) ||
        target.ownDistress || target.follows === board.me.citizenid || target.canEdit))
    const levels = [['code2','Code 2'],['code3','Code 3'],['ems','Medic needed'],['police','Police needed']]
    let sending = $state(false)
    function available(level) {
        if (level === 'code2') return !emergency && !target?.backup
        if (level === 'code3') return !emergency
        return target?.service !== 'hospital' && (!target || target.service === level || target.shared || target.canEdit)
    }
    async function send(level) {
        if (sending || (id && !target)) return
        sending = true
        if (await sendBackup(level, target?.id, target?.revision)) done()
        sending = false
    }
</script>
<fieldset class="sheet" disabled={sending}>
    <div class="spread"><b>Backup {target ? '· #'+target.id : ''}</b><button class="inline-action" onclick={done}>Cancel</button></div>
    {#if !call && options.length}
        <label><span class="caption">Incident</span>
            <select bind:value={id}>
                {#if !target}<option value={id} disabled>Choose a call</option>{/if}
                {#each options as c (c.id)}<option value={c.id}>#{c.id} · {c.title}</option>{/each}
            </select>
        </label>
    {/if}
    {#if !target && (id || options.length)}
        <p class="amber">Assignments changed. Select the incident again.</p>
    {:else}
        <div class="pairs">
            {#each levels as [level,label]}
                {#if available(level)}
                    <Button size="sm" variant={level==='code3'?'danger':'outline'} onclick={()=>send(level)}>{label}</Button>
                {/if}
            {/each}
        </div>
        {#if canClear || (!target && board.me.service === 'hospital')}
            <Button size="sm" variant="outline" onclick={()=>send('clear')}>Code 4 · Enough units</Button>
        {/if}
    {/if}
</fieldset>

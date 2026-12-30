<script>
    import { onMount, tick } from 'svelte'
    import { applyTheme, Button, Segmented, Toggle } from '$kit'
    import { post, isBrowser } from './nui.js'
    import { dateTime } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'

    const view = isBrowser && new URLSearchParams(location.search).get('view')
    const states = { received:'Received', enroute:'Unit on the way', onscene:'Unit on scene', closed:'Closed' }
    const tones = { received:'amber', enroute:'blue', onscene:'green', closed:'grey' }
    let width=$state(286), visible=$state(false), awake=$state(!document.hidden)
    let shell
    let service=$state('police'), emergency=$state(true), message=$state(''), anonymous=$state(false)
    let sending=$state(false), sent=$state(null)
    let sendError=$state(''), remaining=$state(0), countdown
    let tab=$state(['calls','update','empty','cancel','error','slow'].includes(view)?'calls':'new')
    let rows=$state([]), loading=$state(false), loaded=$state(false), error=$state('')
    let selected=$state(null), mode=$state(''), update=$state(''), pending=$state(false)
    let feedback=$state(''), failed=$state(false), receiptId=$state(null), missing=$state('')
    const wide=$derived(width>=450)
    const current=$derived(rows.find(r=>r.id===selected))
    const active=$derived(awake && visible && (wide || tab==='calls'))
    let sequence=0
    function canCancel(row) {
        return row?.canCancel === true && row.state !== 'closed' && row.state !== 'onscene'
    }
    function feedbackForSelection(text, bad = false) {
        feedback=text
        failed=bad
    }
    function checkStatus() {
        receiptId=sent.id
        missing=''
        tab='calls'
        if (wide) refresh()
    }
    async function refresh() {
        const n=++sequence
        loading=true
        const response=await post('emergencyStatus')
        if(n!==sequence) return
        loading=false
        error=response.ok ? '' : response.error || 'Could not check your calls'
        if(!response.ok) return
        rows=Object.values(response.calls ?? {}).filter(r=>r?.id!=null).slice(0,5)
        if (missing && rows.some(row => row.id===sent?.id)) missing=''
        if(!loaded && rows.length && ['update','cancel'].includes(view)) open(rows[0],view)
        loaded=true
        if (!current || current.state==='closed') mode=''
        else if (mode==='cancel' && !canCancel(current)) {
            mode=''
            feedbackForSelection(current.state==='onscene' ? 'A unit has arrived. Send an update instead.' : 'You can no longer cancel this call. Send an update instead.')
        }
        // Only an explicit receipt action should move focus. Never guess by title or recency.
        if (receiptId != null) {
            await tick()
            if (n!==sequence || !active || receiptId==null) return
            const row=shell.querySelector('[data-call-id="'+receiptId+'"]')
            if (row) {
                row.focus({preventScroll:true})
                row.scrollIntoView({block:'nearest'})
                missing=''
            } else missing='Call #'+receiptId+' is not in the list yet. Try Refresh.'
            receiptId=null
        }
    }
    $effect(()=>{
        if(!active) return
        refresh()
        const timer=setInterval(()=>{if(!loading && !pending && !sending) refresh()},15000)
        return ()=>clearInterval(timer)
    })
    function open(row,action) {
        if(row.id!==selected) update=''
        selected=row.id
        mode=action
        feedbackForSelection('')
    }
    function waitToRetry(seconds) {
        const end=Date.now()+seconds*1000
        remaining=seconds
        countdown=setInterval(()=>{
            remaining=Math.max(0,Math.ceil((end-Date.now())/1000))
            if (!remaining) clearInterval(countdown)
        },1000)
    }
    async function send() {
        if (!message.trim() || sending || remaining) return
        sending=true
        sendError=''
        const result=await post('emergency',{service,emergency,message:message.trim(),anonymous})
        sending=false
        if(!result.ok) {
            if(Number.isFinite(result.wait) && result.wait>0) waitToRetry(Math.ceil(result.wait))
            else sendError=result.error || 'Call failed. Please try again.'
            return
        }
        const id=Number.isSafeInteger(result.id) && result.id>0 ? result.id : null
        sent={ who:service==='both'?'Police and EMS':service==='ems'?'EMS':'Police', anonymous, id }
        missing=''
        message=''
        if(wide) refresh()
    }
    async function change(cancel) {
        if(pending || !current || current.state==='closed' || (cancel ? mode!=='cancel' || loading || !canCancel(current) : mode!=='update' || !update.trim())) return
        const id=current.id
        pending=true
        feedbackForSelection('')
        const result=await post(cancel?'emergencyCancel':'emergencyUpdate',cancel?{id,ifEligible:true}:{id,message:update.trim()})
        if(result.ok) {
            mode=''
            update=''
            feedbackForSelection(cancel?'Cancellation sent':'Update sent')
            await refresh()
        } else {
            feedbackForSelection(result.error || 'Please try again',true)
            if(cancel) await refresh()
        }
        pending=false
    }
    onMount(()=>{
        post('getConfig').then(c=>{if(c?.primaryColor) applyTheme(c.primaryColor,c.primaryShade)})
        const observer=new IntersectionObserver(([entry])=>visible=entry.isIntersecting)
        observer.observe(shell)
        return ()=>{observer.disconnect();sequence++;clearInterval(countdown)}
    })
</script>
<svelte:document onvisibilitychange={()=>awake=!document.hidden}/>

{#snippet compose()}
    {#if sent}
        <div class="sheet">
            <strong class="line"><Icon name="tick" size={18}/>Call received</strong>
            {#if sent.id}<span class="num">Call #{sent.id}</span>{/if}
            <p>{sent.who} received your message and location. {sent.anonymous?'Your number is hidden.':'Dispatch may text you back.'}</p>
            <Button onclick={checkStatus}>Check status</Button>
            <Button variant="outline" onclick={()=>{sent=null;receiptId=null;missing='';tab='new'}}>New call</Button>
        </div>
    {:else}
        <fieldset disabled={sending} class="compose">
            <div><span class="label">Who do you need?</span>
                <Segmented label="Who do you need?" options={[{value:'police',label:'Police'},{value:'ems',label:'EMS'},{value:'both',label:'Both'}]} bind:value={service}/>
            </div>
            <div><span class="label">How urgent?</span>
                <Segmented label="How urgent?" options={[{value:true,label:'911 · Urgent'},{value:false,label:'311 · Routine'}]} bind:value={emergency}/>
            </div>
            <label class="message"><span class="spread"><span class="label">What’s happening?</span><span class="sub">{message.length}/300</span></span>
                <textarea maxlength="300" placeholder="Describe what you see and who needs help." bind:value={message}></textarea>
            </label>
            <div>
                <label class="spread privacy"><span>Hide my number</span><Toggle label="Hide my number" checked={anonymous} onchange={v=>anonymous=v}/></label>
                <p class="sub">Dispatch receives your current location.{anonymous?' You won’t receive texts.':''}</p>
            </div>
            {#if remaining}
                <p class="amber" role="timer">Wait {remaining} {remaining===1?'second':'seconds'} before calling again</p>
            {:else if sendError}<p class="error" role="alert">{sendError}</p>{/if}
            <Button disabled={!message.trim() || !!remaining} variant={emergency?'danger':'filled'} onclick={send}>{sending?'Sending…':emergency?'Call 911':'Call 311'}</Button>
        </fieldset>
    {/if}
{/snippet}

{#snippet calls()}
    <div class="spread"><b>Last five calls</b><button class="inline-action" disabled={loading || pending} onclick={refresh}>{loading?'Checking…':'Refresh'}</button></div>
    {#if missing}<p class="sub" role="status">{missing}</p>{/if}
    <div class="scroll stack">
        {#if error}<p class="error" role="alert">{error}</p>
        {:else if !loaded}<p class="empty">Checking with dispatch…</p>
        {:else}
            {#each rows as row (row.id)}
                <div class={['sheet', { receipt:sent?.id===row.id }]} tabindex="-1" data-call-id={row.id}>
                    <div class="spread sub"><span class="num">#{row.id}</span>{dateTime(row.created)}</div>
                    <b>{row.title}</b>
                    <div class="spread"><b style="color:var(--tone-{tones[row.state] || 'grey'})">{states[row.state] || 'Received'}</b>
                        {#if row.units>0}<span class="sub">{row.units} {row.units===1?'unit':'units'}</span>{/if}
                    </div>
                    {#if selected===row.id && feedback}
                        <p role="status" class={{ error:failed }}>{feedback}</p>
                    {/if}
                    {#if row.state!=='closed'}
                        {#if selected===row.id && mode}
                            <fieldset class="stack" disabled={pending}>
                                {#if mode==='cancel'}
                                    <p>Cancel this request for help?</p>
                                {:else}
                                    <label><span class="label">Update for dispatch</span><textarea rows="3" bind:value={update} maxlength="300"></textarea></label>
                                {/if}
                                <div class="line">
                                    <Button size="sm" variant="subtle" onclick={()=>mode=''}>Back</Button>
                                    <Button class="flex-1" size="sm" variant={mode==='cancel'?'danger':'filled'} disabled={mode==='cancel' ? loading || !canCancel(row) : !update.trim()} onclick={()=>change(mode==='cancel')}>
                                        {pending?'Sending…':mode==='cancel'?'Confirm cancel':'Send update'}
                                    </Button>
                                </div>
                            </fieldset>
                        {:else}
                            <div class="line">
                                <Button size="sm" class="flex-1" variant="outline" disabled={pending} onclick={()=>open(row,'update')}>Add update</Button>
                                {#if canCancel(row)}<Button size="sm" variant="subtle" disabled={pending || loading} onclick={()=>open(row,'cancel')}>Cancel</Button>{/if}
                            </div>
                        {/if}
                    {/if}
                </div>
            {:else}<div class="empty"><strong>No recent calls</strong>Your requests and their status will appear here.</div>{/each}
        {/if}
    </div>
{/snippet}

<main bind:this={shell} class="phone" bind:clientWidth={width}>
    <h1 class="line"><span class="text-danger"><Icon name="phone" size={22}/></span>Emergency</h1>
    {#if !wide}<Segmented label="Emergency" options={[{value:'new',label:'New call'},{value:'calls',label:'My calls'}]} bind:value={tab}/>{/if}
    <div class="columns">
        {#if wide || tab==='new'}<section>{@render compose()}</section>{/if}
        {#if wide || tab==='calls'}<section>{@render calls()}</section>{/if}
    </div>
</main>
<style>
    .phone { height:100%; padding:12px; display:flex; flex-direction:column; gap:12px; background:var(--page); color:var(--text); font-size:14px; line-height:1.4; }
    h1 { font-size:18px; font-weight:700; }
    .columns { flex:1; min-height:0; display:flex; gap:16px; }
    section,.compose { display:flex; flex-direction:column; gap:8px; flex:1; min-height:0; overflow-y:auto; }
    .label { display:block; color:var(--text-muted); margin-bottom:4px; font-size:12px; font-weight:600; }
    .message { flex:1; min-height:78px; display:flex; flex-direction:column; }
    .message textarea { flex:1; min-height:56px; }
    .sheet { gap:8px; padding:12px; }
    .receipt,.sheet:focus { box-shadow:inset 0 0 0 2px var(--accent-light); }
    .privacy { min-height:40px; cursor:pointer; }
    .phone :global(.segmented button), .inline-action { min-height:36px; }
    .phone :global(.btn) { min-height:42px; padding-inline:8px; }
    .phone :global(.btn.sm) { min-height:40px; }
    .phone :global(.btn:focus-visible), .phone :global(.segmented button:focus-visible) { outline-offset:-3px; }
    .compose .amber { font-size:13px; }
    .sheet b { overflow-wrap:anywhere; }
    section + section { padding-left:15px; border-left:1px solid var(--border); }
    @media (max-height:600px) {
        .phone { gap:8px; }
    }
</style>

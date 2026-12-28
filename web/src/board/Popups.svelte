<script>
    import { Key } from '$kit'
    import { board } from '../lib/store.svelte.js'
    import { family, PRIORITY_TONE, locationLabel, time, range, hitLabel } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'

    const reason = { new:'New call', assigned:'Assigned to you', panic:'Panic alarm', waiting:'Still nobody on this', handover:'Patient incoming' }
    $effect(() => {
        const times = [...board.popups, board.hit, board.broadcast].filter(Boolean).map(p => p.expires)
        if (!times.length) return
        const timer = setTimeout(() => {
            const now = Date.now()
            board.popups = board.popups.filter(p => p.expires > now)
            if (board.hit?.expires <= now) board.hit = null
            if (board.broadcast?.expires <= now) board.broadcast = null
        }, Math.max(0, Math.min(...times) - Date.now()))
        return () => clearTimeout(timer)
    })
</script>

<div class="alerts" class:center={board.shown || board.console || !!board.admin} aria-live="polite">
    {#each board.popups as call, i (call.id)}
        <div class="popup" class:urgent={call.reason==='panic'} style="--tone:var(--tone-{PRIORITY_TONE[call.priority]})">
            <div class="spread">
                <strong class="line tone"><Icon name={family(call)} size={20} />
                    {call.reason === 'backup' ? 'Backup Code ' + (call.backup === 'code3' ? 3 : 2) : reason[call.reason] || 'New call'}
                </strong>
                <span class="num muted">#{call.id}</span>
            </div>
            <div class="line"><span class="badge">{call.code}</span><b class="title truncate">{call.title}</b></div>
            <p class="truncate text-dark-2">{locationLabel(call)}{call.radius ? ' · ±' + range(call.radius) : ''}</p>
            {#if call.handover}
                <p class="tone">{call.handover.label} · {call.handover.condition} {Number.isFinite(call.distance) ? ' · '+range(call.distance) : ''}</p>
                {#if call.handover.note}<p class="truncate">{call.handover.note}</p>{/if}
            {/if}
            {#if i === 0 && !board.hit}
                <div class="line mt-1 text-xs font-semibold"><Key>G</Key> GPS
                    {#if call.hold}<span class="ml-3">Hold</span><Key>J</Key>{call.hold === 'decline' ? 'Decline' : 'Attach'}{/if}
                    <span class="ml-auto font-normal text-muted">Default keys</span>
                </div>
            {/if}
        </div>
    {/each}
    {#if board.hit}
        {@const h = board.hit}
        <div class="popup" style="--tone:var(--tone-amber)">
            <div class="spread"><b class="line tone"><Icon name="car" />{hitLabel[h.kind] || 'Plate alert'}</b><span>{h.ahead ? 'Ahead' : 'Behind'}</span></div>
            <div class="line"><span class="badge">{h.plate}</span><b>{h.model}</b></div>
            <p>{h.street} · {h.text}</p>
            <p class="sub">Hold <Key>J</Key> Create call · Default key</p>
        </div>
    {/if}
    {#if board.broadcast}
        <div class="popup" style="--tone:var(--tone-blue)">
            <div class="spread"><strong class="line tone"><Icon name="radio"/>Broadcast · {board.broadcast.from}</strong><span class="num">{time(board.broadcast.at)}</span></div>
            <p>{board.broadcast.text}</p>
        </div>
    {/if}
</div>

<style>
    .alerts { position:absolute; z-index:20; left:18px; top:18px; display:grid; gap:8px; width:374px; pointer-events:none; }
    .alerts.center { left:50%; transform:translateX(-50%); top: 72px; }
    .popup { border-left:4px solid var(--tone); background:var(--window-flat); border-radius:var(--radius); box-shadow:var(--frame-sm); display:grid; grid-template-columns:minmax(0,1fr); gap:5px; padding:12px 15px; animation:arrive .16s var(--ease); }
    .urgent { box-shadow:inset 0 0 0 1px var(--tone-red),var(--frame-sm); }
    @keyframes arrive { from { transform:translateY(-6px); opacity:0 } }
</style>

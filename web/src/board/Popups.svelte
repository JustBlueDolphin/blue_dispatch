<script>
    import { Key } from '$kit'
    import { board } from '../lib/store.svelte.js'
    import { expireNotifications, popupTargets } from '../lib/messages.js'
    import { family, PRIORITY_TONE, locationLabel, time, range, hitLabel } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'

    let { strip = false } = $props()
    const reason = { new:'New call', assigned:'Assigned to you', panic:'Panic alarm', waiting:'Still nobody on this', handover:'Patient incoming' }
    const targets = $derived(popupTargets(board))
    $effect(() => {
        const times = [...board.popups, board.hit, board.broadcast].filter(Boolean).map(p => p.expires)
        if (!times.length) return
        const timer = setTimeout(() => expireNotifications(board, Date.now()), Math.max(0, Math.min(...times) - Date.now()))
        return () => clearTimeout(timer)
    })
</script>

<div class={['alerts', { strip, center: !strip && (board.shown || board.console || !!board.admin) }]} aria-live="polite">
    {#each board.popups.slice(0, 1) as call (call.id)}
        <div class={['popup', { urgent: call.reason === 'panic' }]} style="--tone:var(--tone-{PRIORITY_TONE[call.priority]})">
            <div class="spread">
                <strong class="line tone"><Icon name={family(call)} size={20} />
                    {call.reason === 'backup' ? 'Backup Code ' + (call.backup === 'code3' ? 3 : 2) : reason[call.reason] || 'New call'}
                </strong>
                <span class="num muted">#{call.id}</span>
            </div>
            <div class="line"><span class="badge">{call.code}</span><b class="title truncate">{call.title}</b></div>
            {#if !strip}
            <p class="truncate text-dark-2">{locationLabel(call)}{call.radius ? ' · ±' + range(call.radius) : ''}</p>
            {#if call.handover}
                <p class="tone truncate">{call.handover.label}{call.handover.condition ? ' · ' + call.handover.condition : ''}{Number.isFinite(call.distance) ? ' · '+range(call.distance) : ''}</p>
                {#if call.handover.note}<p class="truncate">{call.handover.note}</p>{/if}
            {/if}
            {/if}
            {#if call === targets.gps}
                <div class="line mt-1 text-xs font-semibold"><Key>G</Key> GPS
                    {#if call === targets.hold}
                        <span class="ml-3">Hold</span><Key>J</Key>
                        {call.hold === 'decline' ? 'Decline for me' : board.me?.group ? 'Attach group' : 'Attach'}
                    {/if}
                    {#if !strip}<span class="ml-auto font-normal text-muted">Default keys</span>{/if}
                </div>
            {/if}
        </div>
    {/each}
    {#if board.hit}
        {const h = $derived(board.hit)}
        <div class="popup plate-hit" style="--tone:var(--tone-amber)">
            <div class="spread"><b class="line tone"><Icon name="car" />{hitLabel[h.kind] || 'Plate alert'}</b><span>{h.ahead ? 'Ahead' : 'Behind'}</span></div>
            <div class="line"><span class="badge">{h.plate}</span><b>{h.model}</b></div>
            {#if !strip}<p class="preview">{h.street} · {h.text}</p>{/if}
            <p class="sub">Hold <Key>J</Key> Create call · Default key</p>
        </div>
    {/if}
    {#if board.broadcast}
        <div class="popup" style="--tone:var(--tone-blue)">
            <div class="spread"><strong class="line tone truncate"><Icon name="radio"/>Broadcast · {board.broadcast.from}</strong><span class="num">{time(board.broadcast.at)}</span></div>
            <p class="preview">{board.broadcast.text}</p>
        </div>
    {/if}
    {#if (board.focus || board.console) && !board.admin && !board.positionReader}
        <button class="history" onclick={() => board.viewNotices = true}>
            <Icon name="clock" size={15} />
            <span>{#if board.popups.length > 1}{board.popups.length - 1} earlier · {/if}{strip ? 'History' : 'Notification history'}</span>
        </button>
    {:else if board.popups.length > 1 || board.broadcast}
        <span class="history">{#if board.popups.length > 1}{board.popups.length - 1} earlier · {/if}Dispatch menu · Notification history</span>
    {/if}
</div>

<style>
    .alerts {
        position: absolute;
        z-index: 20;
        left: 12px;
        top: 12px;
        display: grid;
        gap: 8px;
        grid-template-columns: minmax(0, 1fr);
        width: min(374px, 100% - 24px);
        max-height: calc(100% - 24px);
        pointer-events: none;
        zoom: var(--hud-scale);
    }
    /* The gap is asymmetric. Keep incoming alerts off both field docks at 1024px. */
    .alerts.center {
        left: calc(50% + (var(--queue) - var(--side)) / 2);
        transform: translateX(-50%);
        width: clamp(260px, 100% - var(--queue) - var(--side) - 48px, 374px);
    }
    .popup, .history {
        background: var(--window-flat);
        border-radius: var(--radius);
        box-shadow: var(--frame-sm);
    }
    .popup {
        border-left: 3px solid var(--tone);
        display: grid;
        grid-template-columns: minmax(0, 1fr);
        gap: 4px;
        padding: 12px;
        animation: arrive .16s var(--ease);
    }
    .plate-hit { order: -1; }
    .preview { display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 3; overflow: hidden; }
    .history { display: flex; gap: 8px; align-items: center; justify-content: center; padding: 8px; font-size: 13px; color: var(--text-muted); }
    button.history { pointer-events: auto; }
    button.history:hover { background: var(--card-hover); color: var(--text); }
    .urgent { box-shadow: inset 0 0 0 1px var(--tone-red),var(--frame-sm); }
    .alerts.strip {
        position: static;
        display: flex;
        flex: none;
        width: auto;
        padding: 8px 12px 0;
        zoom: 1;
        max-height: none;
    }
    .strip .popup { flex: 1; padding: 4px 12px; font-size: 12px; gap: 0; }
    .strip .title { font-size: 14px; }
    .strip .preview { -webkit-line-clamp: 2; }
    .strip .history { max-width: 156px; }
    .history :global(svg) { flex: none; }
    .alerts:not(.strip) .popup :global(.line) { flex-wrap: wrap; white-space: normal; }
    .popup :global(.line) { overflow: hidden; white-space: nowrap; }
    @media (max-height: 640px) {
        .popup { gap: 0; padding-block: 4px; }
        .preview { -webkit-line-clamp: 1; }
    }
    @keyframes arrive { from { transform:translateY(-6px); opacity:0 } }
</style>

<script>
    import { HintBar, Input } from '$kit'
    import { tick } from 'svelte'
    import { board, escape, preference, choose, createAt } from '../lib/store.svelte.js'
    import { menu, openMenu } from '../lib/menu.svelte.js'
    import { act } from '../lib/nui.js'
    import { services } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'
    import CallCard from './CallCard.svelte'
    import Details from './Details.svelte'
    import NewCall from './NewCall.svelte'

    let scope = $state('new')
    let collapsed = $state(false)
    let closeToMe = $state(false)
    let service = $state('all')
    let query = $state('')
    let queue = $state()

    const dispatcher = $derived(board.me?.service === 'dispatch')
    const driving = $derived(!board.focus && !board.console)
    const hospital = $derived(board.me?.service === 'hospital')
    const myPos = $derived(board.positions[board.me?.citizenid])

    function distSq(c) {
        if (!myPos || !Number.isFinite(c.x) || !Number.isFinite(c.y)) return Number.MAX_SAFE_INTEGER
        const dx = c.x - myPos[0], dy = c.y - myPos[1]
        return dx * dx + dy * dy
    }

    const matches = $derived(board.calls
        .filter(c => !dispatcher || service === 'all' || c.service === service || (service === 'hospital' ? c.handover : c.shared))
        .filter(c => !board.console || !query.trim() || [c.title, c.street, c.area, c.code, c.id, c.vehicle?.plate, ...c.units.map(u => u.callsign)].join(' ').toLowerCase().includes(query.trim().toLowerCase().replace(/^#/, ''))))
    const rows = $derived(matches
        .filter(c => scope !== 'waiting' || !c.units.length)
        .sort((a, b) => {
            if (closeToMe && myPos) return distSq(a) - distSq(b)
            return (hospital ? +!!b.handover - +!!a.handover : 0) || a.priority - b.priority || b.created - a.created
        }))

    const waiting = $derived(matches.filter(c => !c.units.length).length)

    function openHeaderMenu(e) {
        const muted = !board.prefs.muted
        openMenu(e, {
            title: hospital ? 'Hospital' : 'Dispatch',
            items: [
                { icon: 'plus', label: 'New call', disabled: board.creating, action: () => createAt() },
                { icon: 'clock', label: 'Notification history', action: () => board.viewNotices = true },
                !board.console && {
                    icon: board.prefs.muted ? 'bell' : 'bellOff',
                    label: board.prefs.muted ? 'Unmute call popups' : 'Mute call popups',
                    action: () => preference({ muted }),
                },
                !board.console && {
                    icon: 'console',
                    label: 'Open full console',
                    action: () => act('openConsole'),
                },
                !board.console && board.me.admin && {
                    icon: 'gear',
                    label: 'Dispatch settings',
                    action: () => act('adminOpen'),
                },
                !board.console && board.focus && { divider: true },
                !board.console && board.focus && {
                    icon: 'x',
                    label: 'Release mouse',
                    hint: 'Esc',
                    action: escape,
                },
            ],
        })
    }

    function keys(e) {
        if (menu.open || e.defaultPrevented || (!board.focus && !board.console) || board.creating || board.edit || board.personal || board.positionReader || e.altKey || e.ctrlKey || e.metaKey ||
            board.viewNotices || (e.target !== document.body && !e.target.closest?.('.call-card'))) return
        if (!rows.length || !['ArrowDown', 'ArrowUp'].includes(e.key)) return
        e.preventDefault()
        const i = rows.findIndex(c => c.id === board.selected)
        const next = i < 0 ? 0 : Math.max(0, Math.min(rows.length - 1, i + (e.key === 'ArrowDown' ? 1 : -1)))
        if (rows[next].id !== board.selected) choose(rows[next].id)
    }

    // Reveal linked calls and keep an editor mounted if a live update moves its call
    // out of the filter. A manual filter change must still clear a hidden target.
    let previous = {}
    $effect.pre(() => {
        const id = board.selected
        const linked = id !== previous.id
        const filterChanged = scope !== previous.scope || service !== previous.service || query !== previous.query
        previous = { id, scope, service, query }
        if (!id || !board.calls.some(c => c.id === id)) return
        if (!rows.some(c => c.id === id)) {
            if (!linked && (filterChanged || board.edit?.id !== id)) return choose()
            if (!matches.some(c => c.id === id)) { service = 'all'; query = '' }
            scope = 'new'
        }
        if (linked) tick().then(() => {
            if (id === board.selected) queue?.querySelector('[aria-current="true"]')?.scrollIntoView({ block: 'nearest' })
        })
    })
</script>
<svelte:window onkeydown={keys} />

<section class="mdt-panel calls-panel" aria-label="Dispatch calls">
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <header class="mdt-head" oncontextmenu={openHeaderMenu}>
        <span class="head-icon"><Icon name="bell" size={16} /></span>
        <span class="mdt-head-title">{board.console ? 'Calls' : hospital ? 'Hospital' : 'Dispatch'}</span>

        {#if driving}
            <span class="num muted ml-auto">{rows.length} active</span>
            {#if dispatcher && service !== 'all'}<span class="sub">{services.find(s => s.value === service)?.label}</span>{/if}
            {#if scope === 'waiting'}<span class="sub">Unassigned</span>{/if}
            {#if closeToMe}<span class="sub">Nearest first</span>{/if}
        {:else}
            <div class="head-tools">
                <button class="tool" title="New call" aria-label="New call" disabled={board.creating} onclick={() => createAt()}>
                    <Icon name="plus" size={15} />
                </button>
                {#if !board.console && board.prefs.muted}
                    <button class="tool muted-on" title="Popups muted — click to unmute" aria-label="Unmute popups" onclick={() => preference({ muted: false })}>
                        <Icon name="bellOff" size={14} />
                    </button>
                {/if}
            </div>

            {#if !hospital}
                <label class="close-me" title="Sort active calls by distance to you">
                    <input type="checkbox" disabled={!myPos} bind:checked={closeToMe} />
                    <span>Nearest first</span>
                </label>
            {/if}

            <button class="tool" title="Dispatch menu (or right-click header)" aria-label="Dispatch menu" aria-haspopup="menu" onclick={openHeaderMenu}>
                <Icon name="more" size={15} />
            </button>
        {/if}
    </header>

    {#if !board.console && board.creating}
        <div class="detail-bar">
            <button class="back-btn" onclick={() => choose()}>
                <Icon name="arrowLeft" size={15} />
                <span>All calls</span>
            </button>
            <span class="caption">New call</span>
        </div>
        <div class="scroll detail-body">
            <NewCall />
        </div>
    {:else}
        {#if board.console}
            <div class="console-search">
                <Input label="Filter list · {rows.length} of {board.calls.length}" placeholder="Call, street, plate or unit…" bind:value={query} />
                {#if query.trim() || service !== 'all' || scope === 'waiting'}
                    <p class="sub">The map still shows all calls.</p>
                {/if}
            </div>
        {:else if !driving}
            <div class="mdt-divider">Active calls · {rows.length === board.calls.length ? rows.length : rows.length + ' of ' + board.calls.length}</div>
        {/if}

        {#if dispatcher && !driving}
            <div class="svc-strip" role="group" aria-label="Service">
                {#each [{ value: 'all', label: 'All' }, ...services] as s}
                    <button aria-pressed={service === s.value} class={{ on: service === s.value }} onclick={() => service = s.value}>{s.label}</button>
                {/each}
            </div>
        {/if}

        <div class="scroll call-list" bind:this={queue}>
            {#each rows as call (call.id)}
                {const open = $derived(!board.console && board.selected === call.id)}
                <div class={['call-item', { open }]}>
                    <CallCard {call} {collapsed} {driving} expanded={open} />
                    {#if open}
                        <div class="call-drawer">
                            {#key call.id}<Details {call} inline />{/key}
                        </div>
                    {/if}
                </div>
            {:else}
                <div class="empty">
                    <strong>{scope === 'waiting' ? 'No calls waiting' : board.calls.length ? 'No matching calls' : hospital ? 'No patients expected' : 'No active calls'}</strong>
                    {#if board.calls.length}
                        <button class="inline-action" onclick={() => { scope = 'new'; service = 'all'; query = '' }}>Show all calls</button>
                    {:else}
                        New calls will appear here.
                    {/if}
                </div>
            {/each}
        </div>

        <footer class="calls-foot">
            {#if !driving}
                <div class="filter-tabs">
                    <div role="group" aria-label="Call assignment">
                        <button aria-pressed={scope === 'new'} class={{ on: scope === 'new' }} onclick={() => scope = 'new'}>All</button>
                        <button aria-pressed={scope === 'waiting'} class={{ on: scope === 'waiting' }} onclick={() => scope = 'waiting'}>
                            Unassigned ({waiting})
                        </button>
                    </div>
                    <button
                        class={{ on: collapsed }}
                        aria-pressed={collapsed}
                        onclick={() => collapsed = !collapsed}
                    >
                        Compact
                    </button>
                </div>
            {/if}
            {#if !board.console}
                <div class="hint-row">
                    <HintBar hints={board.focus
                        ? [{ key: '↑ ↓', label: 'Calls' }, { key: 'Esc', label: 'Release', onclick: escape, align: 'right' }]
                        : [{ key: 'F9', label: 'Hide' }, { key: 'F10', label: 'Mouse', align: 'right' }]} />
                </div>
            {/if}
        </footer>
    {/if}
</section>

<style>
    .calls-panel { width: 100%; height: 100%; }
    .head-icon { color: var(--tone-blue); display: inline-flex; }
    .head-tools { display: flex; align-items: center; gap: 2px; margin: 0 auto 0 2px; }
    .muted-on { color: var(--tone-amber); }

    .close-me {
        margin-left: auto;
        display: inline-flex;
        align-items: center;
        gap: 5px;
        font-size: 12px;
        font-weight: 600;
        color: var(--text-muted);
        cursor: pointer;
        white-space: nowrap;
    }
    .close-me:hover { color: var(--text); }
    .close-me input { width: 13px; height: 13px; margin: 0; }

    .detail-bar {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 8px var(--inset-x);
        background: var(--card);
        border-bottom: 1px solid var(--line);
    }
    .back-btn {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        font-size: 13px;
        font-weight: 600;
        color: var(--text-muted);
    }
    .back-btn:hover { color: var(--text); }
    .detail-body { padding: var(--inset-x); }

    .console-search { padding: 8px var(--inset-x); }

    .svc-strip {
        display: flex;
        gap: 3px;
        padding: 0 var(--inset-x) 8px;
    }
    .svc-strip button {
        flex: 1;
        min-height: 28px;
        padding: 4px;
        border-radius: var(--radius-sm);
        font-size: 12px;
        font-weight: 600;
        color: var(--text-muted);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .svc-strip button.on { background: var(--chosen); color: var(--text); }

    .call-list {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 4px var(--inset-x) var(--inset-x);
    }
    .call-item {
        display: flex;
        flex-direction: column;
    }
    .call-drawer {
        padding: var(--inset-x);
        background: var(--well);
        border-radius: 0 0 var(--radius-sm) var(--radius-sm);
        box-shadow: inset 1px 0 0 var(--line), inset -1px 0 0 var(--line), inset 0 -1px 0 var(--line);
    }

    .calls-foot {
        flex: none;
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 8px var(--inset-x);
        background: var(--rail);
        border-top: 1px solid var(--line);
    }
    .filter-tabs {
        display: flex;
        justify-content: space-between;
        gap: 4px;
    }
    .filter-tabs [role="group"] { display: flex; gap: 4px; }
    .filter-tabs button {
        min-height: 30px;
        padding: 4px 8px;
        border-radius: var(--radius-sm);
        font-size: 12px;
        font-weight: 600;
        color: var(--text-muted);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
    }
    .filter-tabs button:hover:not(.on) { background: var(--card-hover); color: var(--text); }
    .filter-tabs button.on { background: var(--chosen); color: var(--text); box-shadow: inset 0 0 0 1px var(--border-strong); }

    .console-search .sub { margin-top: 4px; }
    .filter-tabs [role="group"] button.on { color: var(--action-ink); background: var(--accent); box-shadow: none; }
    .filter-tabs [role="group"] button.on:focus-visible { outline-color: var(--action-ink); }
    .hint-row { color: var(--text-muted); }
</style>

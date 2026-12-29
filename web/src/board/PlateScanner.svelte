<script>
    import { Button } from '$kit'
    import { board } from '../lib/store.svelte.js'
    import { openMenu } from '../lib/menu.svelte.js'
    import { act } from '../lib/nui.js'
    import { dateTime, time, hitLabel } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'

    let side = $state('front')
    let mode = $state('scanner') // 'scanner' | 'run' | 'history'
    let query = $state('')
    let busy = $state(false)
    let lookup = $state.raw(null)

    const reader = $derived(board.reader)
    const unit = $derived(reader?.unit === 'kmh' ? 'km/h' : 'mph')
    const limit = $derived(reader?.limit ?? board.prefs.readerLimit ?? 0)

    // A lookup owns the entire display until the officer returns to the current live read.
    const activeSide = $derived(reader?.[side] ? side : (reader?.front ? 'front' : reader?.rear ? 'rear' : side))
    const active = $derived(lookup ?? reader?.[activeSide])
    const shownPlate = $derived(active?.plate || '')
    const shownModel = $derived(active?.model || '—')
    const shownColor = $derived(active?.color || '—')
    const shownOwner = $derived(lookup ? lookup.owner || 'Unknown' : '—')
    const queryResult = $derived(!busy && lookup?.plate === query.trim().toUpperCase() ? lookup : null)
    const shownSpeed = $derived(active?.speed != null ? `${active.speed}${unit}` : '—')
    const shownSmog = $derived(active?.smog)
    const shownAt = $derived(active?.at)
    const flags = $derived(active?.flags ?? [])
    const flagText = $derived(flags.map(f => f.text || f.kind).join(' · '))
    const flagTone = $derived(flags.some(f => f.tone === 'red') ? 'red' : flags.length ? 'amber' : null)

    async function runPlate(plate) {
        if (busy || plate === '') return
        busy = true
        const session = board.session
        try {
            const res = await act('plate', plate ? { plate } : {})
            if (res?.plate && board.session === session) {
                const alerts = []
                if (res.stolen === true) alerts.push({ kind: 'stolen', text: 'Reported stolen', tone: 'red' })
                const bolo = board.wanted.find(w => w.kind === 'bolo' && w.plate === res.plate)
                if (bolo) alerts.push({ kind: 'bolo', text: `${bolo.stale ? 'Cached BOLO' : 'BOLO'}: ${bolo.text}`, tone: 'red' })
                lookup = Object.freeze({ ...res, flags: alerts, at: Math.floor(Date.now() / 1000 + board.skew) })
                query = res.plate
                mode = 'scanner'
            }
        } finally {
            busy = false
        }
    }

    function live() {
        lookup = null
        mode = 'scanner'
    }

    function openScannerMenu(e, record = mode === 'scanner' ? active : mode === 'run' ? queryResult : null) {
        const { plate, model, ownerCitizenid } = record ?? {}
        const nextSide = activeSide === 'front' ? 'rear' : 'front'
        const history = mode === 'history'
        openMenu(e, {
            title: plate ? `Plate · ${plate}` : 'Plate Scanner',
            subtitle: model,
            items: [
                { icon: 'search', label: 'Run plate manually…', disabled: busy, action: () => { mode = 'run' } },
                { icon: 'car', label: 'Scan vehicle ahead', disabled: busy, action: () => runPlate() },
                plate && { divider: true },
                plate && {
                    icon: 'doc',
                    label: `Open ${plate} in MDT`,
                    action: () => act('openMdt', { kind: 'plate', value: plate }),
                },
                ownerCitizenid && {
                    icon: 'user',
                    label: 'Open owner in MDT',
                    action: () => act('openMdt', { kind: 'person', value: ownerCitizenid }),
                },
                { divider: true },
                lookup ? { icon: 'arrow', label: 'Return to live', disabled: busy, action: live } : {
                    icon: 'arrow', disabled: busy,
                    label: nextSide === 'rear' ? 'Switch to Rear Plate' : 'Switch to Front Plate',
                    action: () => { side = nextSide; mode = 'scanner' },
                },
                {
                    icon: 'clock', disabled: busy,
                    label: history ? 'Back to Scanner' : `Scan Log (${board.reads.length})`,
                    action: () => { mode = history ? 'scanner' : 'history' },
                },
            ],
        })
    }
</script>

<!-- svelte-ignore a11y_no_static_element_interactions -->
<section class="mdt-panel scanner" aria-label="Plate scanner" oncontextmenu={openScannerMenu}>
    <header class="mdt-head">
        <span class="mdt-head-title flex-1">{lookup && mode === 'scanner' ? 'Plate lookup' : 'Plate Scanner'}</span>
        <button class={['run-btn', { on: mode === 'run' }]} disabled={busy} onclick={() => mode = mode === 'run' ? 'scanner' : 'run'}>
            <span>Run Plate</span>
            <Icon name="search" size={13} />
        </button>
    </header>

    {#if mode === 'run'}
        <div class="run-body">
            <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
            <div class="line" role="search" onkeydown={(e) => e.key === 'Enter' && runPlate(query.trim())}>
                <input class="plate-input" type="text" aria-label="Plate" placeholder="Enter plate (e.g. BNZTA523)" disabled={busy} bind:value={query} maxlength={16} />
                <Button size="sm" disabled={busy || !query.trim()} onclick={() => runPlate(query.trim())}>{busy ? '…' : 'Run'}</Button>
            </div>
            <div class="spread">
                <button class="inline-action" disabled={busy} onclick={() => runPlate()}>Scan vehicle ahead</button>
                {#if queryResult}
                    {#if queryResult.ownerCitizenid}
                        <button class="inline-action" onclick={() => act('openMdt', { kind: 'person', value: queryResult.ownerCitizenid })}>Owner in MDT</button>
                    {/if}
                    <button class="inline-action" onclick={() => act('openMdt', { kind: 'plate', value: queryResult.plate })}>Open in MDT</button>
                {/if}
            </div>
        </div>
    {:else if mode === 'history'}
        <div class="history-body scroll">
            <div class="spread px-1 pb-1">
                <span class="caption">Recent Scans ({board.reads.length})</span>
                <button class="inline-action" disabled={busy} onclick={() => mode = 'scanner'}>Back</button>
            </div>
            {#if board.hits.length}
                <div class="caption px-1 pb-1">Matches</div>
                {#each board.hits.slice(0, 4) as h (h)}
                    <!-- svelte-ignore a11y_no_static_element_interactions -->
                    <div class="hit-row" oncontextmenu={e => openScannerMenu(e, h)}>
                        <div class="spread">
                            <span class="num" style="color:var(--tone-red)">{h.plate}</span>
                            <span class="code-pill" style="--tone:var(--tone-amber)">{hitLabel[h.kind] || 'Alert'}</span>
                        </div>
                        <div class="sub truncate">{h.model || 'Unknown'} · {h.street || (h.ahead ? 'Ahead' : 'Behind')}</div>
                        <div class="line mt-1">
                            <button class="inline-action" onclick={() => act('openMdt', { kind: 'plate', value: h.plate })}>MDT</button>
                            <button class="inline-action" onclick={() => act('hitCall', { plate: h.plate }, 'Call created')}>Create call</button>
                        </div>
                    </div>
                {/each}
            {/if}
            <div class="caption px-1 pt-1 pb-1">Last plates</div>
            {#each board.reads.slice(0, 10) as r (r)}
                <button class="read-row" disabled={busy} onclick={() => runPlate(r.plate)} oncontextmenu={e => openScannerMenu(e, r)}>
                    <span class="num" style="color:{r.tone ? 'var(--tone-' + r.tone + ')' : 'var(--text)'}">{r.plate}</span>
                    <span class="truncate flex-1 text-left sub">{r.model || '—'}</span>
                    <span class="sub">{r.ahead ? 'F' : 'R'}</span>
                    <span class="num muted">{time(r.at)}</span>
                </button>
            {:else}
                <p class="sub py-3 text-center">No vehicles scanned yet.</p>
            {/each}
        </div>
    {:else}
        <div class="scanner-grid">
            <dl class="meta-col">
                <div><dt>Owner</dt><dd class="truncate" title={shownOwner}>
                    {#key lookup?.ownerCitizenid}
                        {#if lookup?.ownerCitizenid}
                            <button class="inline-action truncate" title="Open owner in MDT" onclick={() => act('openMdt', { kind: 'person', value: lookup.ownerCitizenid })}>{shownOwner}</button>
                        {:else}{shownOwner}{/if}
                    {/key}
                </dd></div>
                <div><dt>Vehicle Color</dt><dd class="truncate">{shownColor}</dd></div>
                <div><dt>Vehicle Model</dt><dd class="truncate" title={shownModel}>{shownModel}</dd></div>
                <div>
                    <dt>Speed</dt>
                    <dd class={['num', { over: limit > 0 && active?.speed > limit }]}>{shownSpeed}</dd>
                </div>
                <div>
                    <dt>Rating</dt>
                    <dd style:color={shownSmog ? `var(--tone-${shownSmog.tone})` : undefined}>
                        {shownSmog ? `${shownSmog.value} · ${shownSmog.band}` : '—'}
                    </dd>
                </div>
            </dl>

            <div class="plate-col">
                {#if lookup}
                    <button class="run-btn on justify-center" disabled={busy} onclick={live}>Return to live</button>
                {:else}
                    <div class="side-toggle">
                        <button class={{ on: activeSide === 'front' }} onclick={() => side = 'front'}>Front Plate</button>
                        <button class={{ on: activeSide === 'rear' }} onclick={() => side = 'rear'}>Rear Plate</button>
                    </div>
                {/if}
                {#key shownPlate}
                    <button
                        class={['plate-graphic', { flagged: flagTone === 'red', empty: !shownPlate }]}
                        disabled={!shownPlate}
                        title={shownPlate ? `Open ${shownPlate} in MDT` : 'No plate scanned'}
                        onclick={() => act('openMdt', { kind: 'plate', value: shownPlate })}
                    >
                        <span class="plate-state">San Andreas</span>
                        <span class="plate-num" style:font-size={shownPlate.length > 10 ? Math.floor(182 / shownPlate.length) + 'px' : undefined}>{shownPlate || '— — —'}</span>
                        {#if !lookup && (active?.locked || reader?.held)}
                            <span class="plate-lock">LOCKED</span>
                        {/if}
                    </button>
                {/key}

                <div class="plate-time">
                    {#if shownAt}
                        {dateTime(shownAt)}
                    {:else if reader?.held}
                        Reader on hold
                    {:else if !reader?.shown}
                        Reader standby
                    {:else}
                        Scanning {activeSide}…
                    {/if}
                </div>
            </div>

            {#if active?.stolenUnknown || (lookup && lookup.stolen == null)}
                <p class="unknown" role="status">{lookup?.unavailable ? 'Registry unavailable. ' : ''}Stolen status unknown.</p>
            {/if}
            {#if flags.length}
                <div class="flag-bar" style="--tone:var(--tone-{flagTone})">
                    <span class="flag-tag">Flagged</span>
                    <span class="flag-text" title={flagText}>{flagText}</span>
                </div>
            {/if}
        </div>
    {/if}
</section>

<style>
    .scanner { flex: none; }
    .unknown { grid-column: 1 / -1; font-size: 12px; color: var(--tone-amber); }
    .meta-col button { max-width: 100%; }
    .run-btn {
        display: inline-flex;
        align-items: center;
        gap: 5px;
        padding: 3px 8px;
        border-radius: var(--radius-sm);
        font-size: 11.5px;
        font-weight: 600;
        color: var(--text-muted);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .run-btn:hover, .run-btn.on { background: var(--chosen); color: var(--text); }

    .run-body {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 10px 11px;
    }
    .plate-input {
        flex: 1;
        height: 30px;
        padding: 0 9px;
        font: 600 12.5px var(--font-mono);
        text-transform: uppercase;
    }

    .history-body {
        max-height: 164px;
        padding: 8px 10px;
        display: flex;
        flex-direction: column;
        gap: 4px;
    }
    .hit-row {
        padding: 6px 8px;
        border-radius: var(--radius-sm);
        background: var(--card);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .read-row {
        display: flex;
        align-items: center;
        gap: 8px;
        width: 100%;
        padding: 5px 6px;
        border-radius: var(--radius-sm);
        border-bottom: 1px solid var(--line);
    }
    .read-row:hover { background: var(--card-hover); }

    .scanner-grid {
        display: grid;
        grid-template-columns: minmax(0, 1fr) 136px;
        gap: 8px 10px;
        padding: 9px 11px;
        align-items: start;
    }

    .meta-col {
        display: flex;
        flex-direction: column;
        gap: 4px;
        min-width: 0;
    }
    .meta-col > div {
        display: grid;
        grid-template-columns: 78px minmax(0, 1fr);
        align-items: baseline;
        gap: 6px;
    }
    .meta-col dt {
        font-size: 11px;
        font-weight: 600;
        color: var(--text-dim);
        white-space: nowrap;
    }
    .meta-col dd {
        font-size: 12.5px;
        font-weight: 600;
        color: var(--text);
        min-width: 0;
    }
    .meta-col dd.over { color: var(--tone-amber); }

    .plate-col {
        display: flex;
        flex-direction: column;
        gap: 5px;
        align-items: stretch;
    }
    .side-toggle {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: 2px;
        padding: 2px;
        border-radius: var(--radius-sm);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .side-toggle button {
        padding: 3px 2px;
        border-radius: 3px;
        font-size: 10.5px;
        font-weight: 600;
        color: var(--text-muted);
        white-space: nowrap;
    }
    .side-toggle button:hover:not(.on) { color: var(--text); background: var(--card); }
    .side-toggle button.on { background: var(--chosen); color: var(--text); }

    .plate-graphic {
        position: relative;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        height: 62px;
        padding: 4px 6px;
        border-radius: var(--radius-sm);
        background: #dce5ef;
        color: #10243a;
        box-shadow: inset 0 0 0 2px #294964, inset 0 0 0 3px #dce5ef;
        transition: filter 120ms var(--ease);
    }
    .plate-graphic:not(:disabled):hover { filter: brightness(1.06); }
    .plate-graphic.flagged {
        box-shadow: inset 0 0 0 2px var(--red-dark), inset 0 0 0 3px #dce5ef;
    }
    .plate-graphic.empty {
        background: var(--well);
        color: var(--text-dim);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .plate-state {
        font-size: 9px;
        font-weight: 700;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: #8f3e49;
        line-height: 1;
        margin-bottom: 2px;
    }
    .plate-graphic.empty .plate-state { color: var(--text-dim); }
    .plate-num {
        font: 800 18px/1.1 var(--font-mono);
        letter-spacing: 0.04em;
    }
    .plate-lock {
        position: absolute;
        bottom: 2px;
        right: 4px;
        font: 700 8px/1 var(--font-mono);
        padding: 1px 3px;
        border-radius: 2px;
        background: var(--rail);
        color: var(--tone-amber);
    }
    .plate-time {
        text-align: center;
        font: 600 10.5px/1.2 var(--font-mono);
        color: var(--text-dim);
    }

    .flag-bar {
        grid-column: 1 / -1;
        display: flex;
        align-items: center;
        gap: 8px;
        padding: 5px 8px;
        border-radius: var(--radius-sm);
        background: color-mix(in srgb, var(--tone) 16%, var(--well));
        box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--tone) 40%, transparent);
    }
    .flag-tag {
        flex: none;
        padding: 1px 6px;
        border-radius: 3px;
        font-size: 10.5px;
        font-weight: 700;
        text-transform: uppercase;
        background: var(--tone);
        color: var(--rail);
    }
    .flag-text {
        font-size: 12px;
        font-weight: 600;
        color: var(--text);
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
    }
</style>

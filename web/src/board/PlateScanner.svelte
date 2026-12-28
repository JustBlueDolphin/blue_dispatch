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
    let lookup = $state(null)

    const reader = $derived(board.reader)
    const unit = $derived(reader?.unit === 'kmh' ? 'km/h' : 'mph')
    const limit = $derived(reader?.limit ?? board.prefs.readerLimit ?? 0)

    // Auto-select rear if front is empty and rear has a scan
    const active = $derived.by(() => {
        if (!reader) return null
        return reader[side] || (side === 'front' ? reader.rear : reader.front) || null
    })
    const activeSide = $derived(reader?.[side] ? side : (reader?.front ? 'front' : reader?.rear ? 'rear' : side))

    // Merge manual lookup owner/stolen if plate matches current scan (or if no live reader scan)
    const shownPlate = $derived(active?.plate || lookup?.plate || '')
    const shownModel = $derived(active?.model || lookup?.model || '—')
    const shownColor = $derived(active?.color || '—')
    const shownOwner = $derived(lookup && (!active || lookup.plate === active.plate) ? (lookup.owner || 'Unregistered') : '—')
    const shownSpeed = $derived(active?.speed != null ? `${active.speed}${unit}` : '—')
    const shownSmog = $derived(active?.smog)
    const shownAt = $derived(active?.at || lookup?.at || null)

    const flags = $derived.by(() => {
        const list = [...(active?.flags ?? [])]
        if (lookup?.stolen && (!active || lookup.plate === active.plate) && !list.some(f => f.kind === 'stolen')) {
            list.unshift({ kind: 'stolen', text: 'Reported stolen', tone: 'red' })
        }
        return list
    })
    const flagTone = $derived(flags.some(f => f.tone === 'red') ? 'red' : flags.length ? 'amber' : null)

    async function runPlate(typed) {
        if (busy || (typed && !query.trim())) return
        busy = true
        try {
            const res = await act('plate', typed ? { plate: query.trim() } : {})
            if (res) {
                lookup = { ...res, at: Math.floor(Date.now() / 1000) }
                query = res.plate ?? query
                mode = 'scanner'
            }
        } finally {
            busy = false
        }
    }

    function openScannerMenu(e) {
        openMenu(e, {
            title: shownPlate ? `Plate · ${shownPlate}` : 'Plate Scanner',
            subtitle: shownModel !== '—' ? shownModel : undefined,
            items: [
                { icon: 'search', label: 'Run plate manually…', action: () => { mode = 'run' } },
                { icon: 'car', label: 'Scan vehicle ahead', disabled: busy, action: () => runPlate(false) },
                shownPlate && { divider: true },
                shownPlate && {
                    icon: 'doc',
                    label: `Open ${shownPlate} in MDT`,
                    action: () => act('openMdt', { kind: 'plate', value: shownPlate }),
                },
                lookup?.ownerCitizenid && (!active || lookup.plate === active.plate) && {
                    icon: 'user',
                    label: 'Open owner in MDT',
                    action: () => act('openMdt', { kind: 'person', value: lookup.ownerCitizenid }),
                },
                { divider: true },
                {
                    icon: 'arrow',
                    label: activeSide === 'front' ? 'Switch to Rear Plate' : 'Switch to Front Plate',
                    action: () => { side = activeSide === 'front' ? 'rear' : 'front'; mode = 'scanner' },
                },
                {
                    icon: 'clock',
                    label: mode === 'history' ? 'Back to Scanner' : `Scan Log (${board.reads.length})`,
                    action: () => { mode = mode === 'history' ? 'scanner' : 'history' },
                },
            ],
        })
    }
</script>

<!-- svelte-ignore a11y_no_static_element_interactions -->
<section class="mdt-panel scanner" aria-label="Plate scanner" oncontextmenu={openScannerMenu}>
    <header class="mdt-head">
        <span class="mdt-head-title flex-1">Plate Scanner</span>
        <button class="run-btn" class:on={mode === 'run'} onclick={() => mode = mode === 'run' ? 'scanner' : 'run'}>
            <span>Run Plate</span>
            <Icon name="search" size={13} />
        </button>
    </header>

    {#if mode === 'run'}
        <div class="run-body">
            <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
            <div class="line" role="search" onkeydown={(e) => e.key === 'Enter' && runPlate(true)}>
                <input class="plate-input" type="text" placeholder="Enter plate (e.g. BNZTA523)" bind:value={query} maxlength={16} />
                <Button size="sm" disabled={busy || !query.trim()} onclick={() => runPlate(true)}>{busy ? '…' : 'Run'}</Button>
            </div>
            <div class="spread">
                <button class="inline-action" disabled={busy} onclick={() => runPlate(false)}>Scan vehicle ahead</button>
                {#if lookup?.ownerCitizenid}
                    <button class="inline-action" onclick={() => act('openMdt', { kind: 'person', value: lookup.ownerCitizenid })}>Owner in MDT</button>
                {/if}
                {#if shownPlate}
                    <button class="inline-action" onclick={() => act('openMdt', { kind: 'plate', value: shownPlate })}>Open in MDT</button>
                {/if}
            </div>
        </div>
    {:else if mode === 'history'}
        <div class="history-body scroll">
            <div class="spread px-1 pb-1">
                <span class="caption">Recent Scans ({board.reads.length})</span>
                <button class="inline-action" onclick={() => mode = 'scanner'}>Back</button>
            </div>
            {#if board.hits.length}
                <div class="caption px-1 pb-1">Matches</div>
                {#each board.hits.slice(0, 4) as h}
                    <div class="hit-row">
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
            {#each board.reads.slice(0, 10) as r}
                <button class="read-row" onclick={() => { query = r.plate; runPlate(true) }}>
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
                <div><dt>Owner</dt><dd class="truncate" title={shownOwner}>{shownOwner}</dd></div>
                <div><dt>Vehicle Color</dt><dd class="truncate">{shownColor}</dd></div>
                <div><dt>Vehicle Model</dt><dd class="truncate" title={shownModel}>{shownModel}</dd></div>
                <div>
                    <dt>Speed</dt>
                    <dd class="num" class:over={limit > 0 && active?.speed > limit}>{shownSpeed}</dd>
                </div>
                <div>
                    <dt>Rating</dt>
                    <dd style:color={shownSmog ? `var(--tone-${shownSmog.tone})` : undefined}>
                        {shownSmog ? `${shownSmog.value} · ${shownSmog.band}` : '—'}
                    </dd>
                </div>
            </dl>

            <div class="plate-col">
                <div class="side-toggle">
                    <button class:on={activeSide === 'front'} onclick={() => side = 'front'}>
                        Front Plate
                    </button>
                    <button class:on={activeSide === 'rear'} onclick={() => side = 'rear'}>
                        Rear Plate
                    </button>
                </div>

                <button
                    class="plate-graphic"
                    class:flagged={flagTone === 'red'}
                    class:empty={!shownPlate}
                    disabled={!shownPlate}
                    title={shownPlate ? `Open ${shownPlate} in MDT` : 'No plate scanned'}
                    onclick={() => shownPlate && act('openMdt', { kind: 'plate', value: shownPlate })}
                >
                    <span class="plate-state">San Andreas</span>
                    <span class="plate-num">{shownPlate || '— — —'}</span>
                    {#if active?.locked || reader?.held}
                        <span class="plate-lock">LOCKED</span>
                    {/if}
                </button>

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

            {#if flags.length}
                <div class="flag-bar" style="--tone:var(--tone-{flagTone})">
                    <span class="flag-tag">Flagged</span>
                    <span class="flag-text">{flags.map(f => f.text || f.kind).join(' · ')}</span>
                </div>
            {/if}
        </div>
    {/if}
</section>

<style>
    .scanner { flex: none; }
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

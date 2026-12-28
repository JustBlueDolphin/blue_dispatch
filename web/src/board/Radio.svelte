<script>
    import { board, choose } from '../lib/store.svelte.js'
    import { openMenu } from '../lib/menu.svelte.js'
    import { act } from '../lib/nui.js'
    import { PRIORITY_TONE } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'

    const slots = $derived([board.me.channel || 0, board.me.channel2 || 0])
    let busy = $state(false)

    // Map each radio channel to the highest-priority active call whose attached units are on it
    const callByChannel = $derived.by(() => {
        const map = new Map()
        const unitMap = new Map(board.units.list.map(u => [u.citizenid, u]))
        for (const call of board.calls) {
            for (const assigned of call.units) {
                const u = unitMap.get(assigned.citizenid)
                for (const ch of [u?.channel, u?.channel2]) {
                    if (!ch) continue
                    const prev = map.get(ch)
                    if (!prev || call.priority < prev.priority) map.set(ch, call)
                }
            }
        }
        return map
    })

    async function change(channel, slot) {
        if (busy) return
        busy = true
        await act('joinRadio', { channel, slot }, channel ? `Joined CH ${channel}` : `Left radio ${slot}`)
        busy = false
    }

    function toggleChannel(channel, slot = 1) {
        const idx = slots.indexOf(channel)
        if (idx >= 0) return change(0, idx + 1)
        return change(channel, slot)
    }

    function openChannelMenu(e, ch, linked) {
        openMenu(e, {
            title: `Channel ${ch.channel}`,
            subtitle: `${ch.name || 'Radio channel'} · ${ch.count} ${ch.count === 1 ? 'unit' : 'units'}`,
            items: [
                {
                    icon: 'tower',
                    label: slots[0] === ch.channel ? 'Leave Radio 1' : 'Join on Radio 1',
                    hint: 'R1',
                    active: slots[0] === ch.channel,
                    disabled: busy || slots[1] === ch.channel,
                    action: () => change(slots[0] === ch.channel ? 0 : ch.channel, 1),
                },
                {
                    icon: 'tower',
                    label: slots[1] === ch.channel ? 'Leave Radio 2' : 'Join on Radio 2',
                    hint: 'R2',
                    active: slots[1] === ch.channel,
                    disabled: busy || slots[0] === ch.channel,
                    action: () => change(slots[1] === ch.channel ? 0 : ch.channel, 2),
                },
                linked && { divider: true },
                linked && {
                    icon: 'bell',
                    label: `View linked call (${linked.code} · #${linked.id})`,
                    action: () => choose(linked.id),
                },
            ],
        })
    }
</script>

<section class="mdt-panel radio-panel" aria-label="Radio channels">
    <header class="mdt-head">
        <span class="head-icon"><Icon name="tower" size={16} /></span>
        <span class="mdt-head-title flex-1">Radio Channels</span>
        <div class="my-slots">
            {#each slots as ch, i}
                {#if ch}
                    <button class="slot-pill" disabled={busy} title="Click to leave Radio {i + 1}" onclick={() => change(0, i + 1)}>
                        R{i + 1}: CH{ch} ×
                    </button>
                {/if}
            {/each}
        </div>
    </header>

    <div class="scroll ch-list">
        {#each board.radio as ch (ch.channel)}
            {@const linked = callByChannel.get(ch.channel)}
            {@const slotIdx = slots.indexOf(ch.channel)}
            {@const tone = linked ? PRIORITY_TONE[linked.priority] : slotIdx >= 0 ? 'blue' : 'grey'}
            <!-- svelte-ignore a11y_no_static_element_interactions -->
            <div class="ch-row" class:joined={slotIdx >= 0} style="--tone:var(--tone-{tone})" oncontextmenu={(e) => openChannelMenu(e, ch, linked)}>
                <span class="ch-rail"></span>
                <span class="ch-num">{ch.channel}</span>
                <div class="ch-main">
                    {#if linked}
                        <span class="code-pill">{linked.code}</span>
                    {/if}
                    <span class="ch-name truncate">{ch.name || `Channel ${ch.channel}`}</span>
                </div>
                <span class="unit-count">{ch.count} {ch.count === 1 ? 'UNIT' : 'UNITS'}</span>
                <button
                    class="ch-action"
                    disabled={busy}
                    title={slotIdx >= 0 ? `Leave Radio ${slotIdx + 1}` : 'Click: Radio 1 · Right-click row for options'}
                    onclick={() => toggleChannel(ch.channel, 1)}
                >
                    <span>{slotIdx >= 0 ? `R${slotIdx + 1}` : 'JOIN'}</span>
                </button>
            </div>
        {:else}
            <div class="empty py-4">No active radio channels.</div>
        {/each}
    </div>
</section>

<style>
    .radio-panel {
        flex: 0 1 auto;
        max-height: 225px;
    }
    .head-icon { color: var(--tone-blue); display: inline-flex; }
    .my-slots { display: flex; align-items: center; gap: 4px; }
    .slot-pill {
        padding: 1px 6px;
        border-radius: var(--radius-sm);
        font: 700 10.5px/16px var(--font-mono);
        background: var(--chosen);
        color: var(--text);
        box-shadow: inset 0 0 0 1px var(--border-strong);
    }
    .slot-pill:hover { background: var(--red-dark); }

    .ch-list {
        display: flex;
        flex-direction: column;
        gap: 4px;
        padding: 6px 8px;
    }

    .ch-row {
        display: flex;
        align-items: stretch;
        min-height: 36px;
        border-radius: var(--radius-sm);
        background: var(--card);
        box-shadow: inset 0 0 0 1px var(--line);
        overflow: hidden;
    }
    .ch-row:hover { background: var(--card-hover); }
    .ch-row.joined {
        background: color-mix(in srgb, var(--chosen) 55%, var(--card));
        box-shadow: inset 0 0 0 1px var(--border-strong);
    }

    .ch-rail {
        flex: none;
        width: 4px;
        background: var(--tone);
    }
    .ch-num {
        flex: none;
        min-width: 34px;
        display: grid;
        place-items: center;
        padding: 0 6px;
        font: 800 17px/1 var(--font-mono);
        color: var(--text);
    }
    .ch-main {
        flex: 1;
        min-width: 0;
        display: flex;
        align-items: center;
        gap: 6px;
        padding: 4px 4px 4px 2px;
    }
    .ch-name {
        font-size: 12.5px;
        font-weight: 600;
        color: var(--text);
    }
    .unit-count {
        flex: none;
        align-self: center;
        margin-right: 6px;
        padding: 2px 6px;
        border-radius: 3px;
        font: 700 10px/14px var(--font-mono);
        color: var(--text-muted);
        background: var(--well);
        box-shadow: inset 0 0 0 1px var(--line);
    }
    .ch-action {
        flex: none;
        width: 22px;
        display: flex;
        align-items: center;
        justify-content: center;
        background: color-mix(in srgb, var(--tone) 24%, var(--well));
        border-left: 1px solid var(--line);
        color: var(--tone);
    }
    .ch-action:hover {
        background: var(--tone);
        color: var(--rail);
    }
    .ch-action > span {
        writing-mode: vertical-rl;
        transform: rotate(180deg);
        font: 800 9px/1 var(--font-mono);
        letter-spacing: 0.08em;
    }
</style>

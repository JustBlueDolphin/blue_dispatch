<script>
    import { board, choose } from '../lib/store.svelte.js'
    import { openMenu } from '../lib/menu.svelte.js'
    import { act } from '../lib/nui.js'
    import { PRIORITY_TONE } from '../lib/format.js'
    import Icon from '../lib/Icon.svelte'

    let { condensed = false } = $props()
    const slots = $derived([board.me.channel || 0, board.me.channel2 || 0])
    let busy = $state(false)

    // A shared channel can have several incidents, even for a single crew.
    const callsByChannel = $derived.by(() => {
        const map = new Map()
        const unitMap = new Map(board.units.list.map(u => [u.citizenid, u]))
        for (const call of board.calls) {
            const channels = new Set()
            for (const assigned of call.units) {
                const u = unitMap.get(assigned.citizenid)
                if (u?.channel) channels.add(u.channel)
                if (u?.channel2) channels.add(u.channel2)
            }
            for (const channel of channels) {
                if (!map.has(channel)) map.set(channel, [])
                map.get(channel).push(call)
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
        const { channel } = ch
        const before = [...slots]
        const radioItems = before.map((current, i) => {
            const active = current === channel
            const slot = i + 1
            return {
                icon: 'tower',
                label: active ? 'Leave radio ' + slot : 'Join on radio ' + slot,
                hint: 'R' + slot,
                active,
                disabled: busy || before[1 - i] === channel,
                valid: () => !busy && board.radio.some(row => row.channel === channel) &&
                    before.every((value, index) => slots[index] === value),
                action: () => change(active ? 0 : channel, slot),
            }
        })
        openMenu(e, {
            title: `Channel ${channel}`,
            subtitle: `${ch.name || 'Radio channel'} · ${ch.count} ${ch.count === 1 ? 'unit' : 'units'}`,
            items: [
                ...radioItems,
                linked.length && { divider: true, label: 'Linked calls' },
                ...linked.map(({ id, code }) => ({
                    icon: 'bell',
                    label: `View linked call #${id} · ${code}`,
                    valid: () => board.radio.some(row => row.channel === channel) &&
                        callsByChannel.get(channel)?.some(call => call.id === id),
                    action: () => choose(id),
                })),
            ],
        })
    }
</script>

<section class={['mdt-panel radio-panel', { condensed }]} aria-label="Radio channels">
    <header class="mdt-head">
        <span class="head-icon"><Icon name="tower" size={16} /></span>
        <span class="mdt-head-title flex-1">Radio channels</span>
        <div class="my-slots">
            {#each slots as ch, i}
                {#if ch}
                    {#if condensed}
                        <span class="num">R{i + 1} · CH{ch}</span>
                    {:else}
                        <button class="slot-pill" disabled={busy} title="Leave radio {i + 1}" aria-label="Leave radio {i + 1}, channel {ch}" onclick={() => change(0, i + 1)}>
                            R{i + 1} · {ch} ×
                        </button>
                    {/if}
                {/if}
            {/each}
            {#if !slots.some(Boolean)}<span class="sub">Disconnected</span>{/if}
        </div>
    </header>

    {#if !condensed}
        <div class="scroll ch-list">
            {#each board.radio as ch (ch.channel)}
                {const linked = $derived(callsByChannel.get(ch.channel) ?? [])}
                {const slotIdx = $derived(slots.indexOf(ch.channel))}
                {const tone = $derived(linked.length === 1 ? PRIORITY_TONE[linked[0].priority] : slotIdx >= 0 ? 'blue' : 'grey')}
                <!-- svelte-ignore a11y_no_static_element_interactions -->
                <div class={['ch-row', { joined: slotIdx >= 0 }]} style="--tone:var(--tone-{tone})" oncontextmenu={(e) => openChannelMenu(e, ch, linked)}>
                    <button class="ch-main" aria-haspopup="menu" title="{ch.name || 'Radio options'} · {linked.length} linked calls" onclick={(e) => openChannelMenu(e, ch, linked)}>
                        <span class="ch-num">{ch.channel}</span>
                        <span class="ch-name truncate">{ch.name || `Channel ${ch.channel}`}</span>
                        {#if linked.length}
                            <span class="linked">{linked.length === 1 ? linked[0].code : linked.length + ' calls'}</span>
                        {/if}
                        <span class="unit-count">{ch.count} {ch.count === 1 ? 'unit' : 'units'}</span>
                    </button>
                    <button
                        class="ch-action"
                        disabled={busy}
                        aria-label={slotIdx >= 0 ? `Leave radio ${slotIdx + 1}, channel ${ch.channel}` : `Join channel ${ch.channel} on radio 1`}
                        title={slotIdx >= 0 ? `Leave radio ${slotIdx + 1}` : 'Join on radio 1 · Right-click for options'}
                        onclick={() => toggleChannel(ch.channel, 1)}
                    >
                        {slotIdx >= 0 ? `R${slotIdx + 1}` : 'Join'}
                    </button>
                </div>
            {:else}
                <div class="empty">No radio channels available.</div>
            {/each}
        </div>
    {/if}
</section>

<style>
    .radio-panel { flex: 0 1 auto; max-height: 180px; }
    .radio-panel.condensed { flex: none; }
    .head-icon { color: var(--tone-blue); display: inline-flex; }
    .my-slots { display: flex; align-items: center; gap: 8px; color: var(--text-muted); }
    .slot-pill {
        min-height: 28px;
        padding: 4px 8px;
        border-radius: var(--radius-sm);
        font: 600 12px/16px var(--font-mono);
        background: var(--chosen);
        color: var(--text);
    }
    .slot-pill:hover { background: var(--red-dark); color: #fff; }
    .ch-list { padding: 4px 12px; }
    .ch-row { display: flex; align-items: center; gap: 8px; padding: 4px 0; }
    .ch-row + .ch-row { border-top: 1px solid var(--line); }
    .ch-main {
        flex: 1;
        display: flex;
        align-items: center;
        gap: 8px;
        text-align: left;
        border-radius: var(--radius-sm);
    }
    .ch-main:hover { background: var(--card-hover); }
    .ch-num {
        flex: none;
        min-width: 28px;
        text-align: center;
        padding: 0 4px;
        border-radius: var(--radius-sm);
        font: 600 13px/28px var(--font-mono);
        background: var(--card);
    }
    .ch-name { flex: 1; font-size: 13px; font-weight: 600; }
    .linked, .unit-count { flex: none; font-size: 12px; color: var(--text-muted); }
    .linked { color: var(--tone); font-weight: 600; }
    .ch-action {
        flex: none;
        width: 44px;
        min-height: 28px;
        border-radius: var(--radius-sm);
        background: var(--card);
        color: var(--text);
        font-size: 13px;
        font-weight: 600;
    }
    .joined .ch-action { background: var(--chosen); color: var(--text); }
    .ch-action:hover { background: var(--card-hover); }
    @media (max-height: 850px) {
        .radio-panel { max-height: 166px; }
    }
</style>

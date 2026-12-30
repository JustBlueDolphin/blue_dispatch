<script>
    import Key from './Key.svelte'
    import { cycleKeys } from '../keys.js'

    let { tabs, label = "Sections", value = $bindable(), prevKey = 'Q', nextKey = 'E' } = $props()

    let list = $state()

    const onkeydown = (event) => cycleKeys(event, { options: tabs, value, prevKey, nextKey, set: (v) => (value = v) })

    function move(event) {
        const step = { ArrowLeft: -1, ArrowRight: 1, Home: 0, End: 0 }[event.key]
        if (step == null || event.altKey || event.ctrlKey || event.metaKey) return
        event.preventDefault()
        const buttons = Array.from(list.querySelectorAll('button'))
        const next = event.key === 'Home' ? 0 : event.key === 'End' ? tabs.length - 1 :
            (buttons.indexOf(event.currentTarget) + step + tabs.length) % tabs.length
        value = tabs[next].value
        buttons[next].focus()
    }

    // Keep the active tab visible when the list overflows.
    $effect(() => {
        value
        list?.querySelector('.active')?.scrollIntoView({ block: 'nearest', inline: 'nearest' })
    })
</script>

<svelte:window {onkeydown} />

<nav class="tabs" aria-label={label}>
    {#if prevKey}<Key>{prevKey}</Key>{/if}
    <div class="list" bind:this={list}>
        {#each tabs as tab (tab.value)}
            <button type="button" aria-current={tab.value === value ? "page" : undefined} onkeydown={move} class={{ active: tab.value === value }} onclick={() => (value = tab.value)}>{tab.label}</button>
        {/each}
    </div>
    {#if nextKey}<Key>{nextKey}</Key>{/if}
</nav>

<style>
    .tabs {
        display: flex;
        align-items: center;
        gap: 8px;
    }

    .list {
        flex: 1;
        min-width: 0;
        display: flex;
        gap: 4px;
        padding: 3px;
        border-radius: var(--radius-sm);
        background: var(--well);
        box-shadow: var(--inset);
        overflow-x: auto;
        scrollbar-width: none;
    }

    .list::-webkit-scrollbar {
        display: none;
    }

    button {
        flex: none;
        height: 28px;
        padding: 0 11px;
        border-radius: var(--radius-sm);
        font-size: 13px;
        font-weight: 600;
        color: var(--text-muted);
        transition: background 140ms var(--ease), color 140ms var(--ease);
    }

    button:hover:not(.active) {
        color: var(--text);
        background: var(--surface);
    }

    button.active {
        background: var(--select-bar);
        color: var(--text);
        box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.14);
    }
</style>

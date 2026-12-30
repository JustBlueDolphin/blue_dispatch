<script>
    import Key from './Key.svelte'
    import { cycleKeys } from '../keys.js'

    let { options, label, value = $bindable(), prevKey = null, nextKey = null } = $props()

    const onkeydown = (event) => cycleKeys(event, { options, value, prevKey, nextKey, set: (v) => (value = v) })
</script>

<svelte:window {onkeydown} />

<div class="segmented" role="group" aria-label={label}>
    {#if prevKey}<Key>{prevKey}</Key>{/if}
    <div class="list" style="--count: {options.length}">
        {#each options as option (option.value)}
            <button type="button" aria-pressed={option.value === value} class={{ active: option.value === value }} onclick={() => (value = option.value)}>{option.label}</button>
        {/each}
    </div>
    {#if nextKey}<Key>{nextKey}</Key>{/if}
</div>

<style>
    .segmented {
        display: flex;
        align-items: center;
        gap: 8px;
    }

    .list {
        flex: 1;
        display: grid;
        grid-template-columns: repeat(var(--count), 1fr);
        gap: 4px;
        padding: 3px;
        border-radius: var(--radius-sm);
        background: var(--well);
        box-shadow: var(--inset);
    }

    button {
        height: 30px;
        border-radius: var(--radius-sm);
        font-size: 13px;
        font-weight: 600;
        color: var(--text-muted);
        transition: background 140ms var(--ease), color 140ms var(--ease);
    }

    button:hover:not(.active) {
        background: var(--surface);
        color: var(--text);
    }

    button.active {
        background: var(--select-bar);
        color: var(--text);
        box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.14);
    }
</style>

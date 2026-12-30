<script>
    import Key from './Key.svelte'

    // hints: [{ key: 'Enter', label: 'Select', align?: 'right' }]
    let { hints } = $props()

    const left = $derived(hints.filter((h) => h.align !== 'right'))
    const right = $derived(hints.filter((h) => h.align === 'right'))
</script>

{#snippet hint(h)}
    {#if h.onclick}
        <button class="hint clickable" onclick={h.onclick}><Key>{h.key}</Key>{h.label}</button>
    {:else}
        <span class="hint"><Key>{h.key}</Key>{h.label}</span>
    {/if}
{/snippet}

<div class="bar">
    <div class="group">
        {#each left as h (h.label)}{@render hint(h)}{/each}
    </div>
    <div class="group">
        {#each right as h (h.label)}{@render hint(h)}{/each}
    </div>
</div>

<style>
    .bar {
        display: flex;
        justify-content: space-between;
        gap: 16px;
    }

    .group {
        display: flex;
        gap: 18px;
    }

    .hint {
        display: flex;
        align-items: center;
        gap: 7px;
        font-size: 13px;
        font-weight: 500;
        color: var(--text-muted);
        cursor: default;
        transition: color 140ms var(--ease);
    }

    .hint.clickable {
        cursor: pointer;
    }

    .hint.clickable:hover {
        color: var(--text);
    }
</style>

<script>
    import { tick } from 'svelte'
    import { menu, closeMenu } from './menu.svelte.js'
    import Icon from './Icon.svelte'

    let el = $state()
    let pos = $state({ x: 0, y: 0 })

    $effect(() => {
        if (!menu.open) return
        pos = { x: menu.x, y: menu.y }
        tick().then(() => {
            if (!el) return
            const rect = el.getBoundingClientRect()
            const pad = 10
            const maxX = window.innerWidth - rect.width - pad
            const maxY = window.innerHeight - rect.height - pad
            pos = {
                x: Math.max(pad, Math.min(menu.x, maxX)),
                y: Math.max(pad, Math.min(menu.y, maxY)),
            }
        })
    })

    function onWindowDown(e) {
        if (menu.open && el && !el.contains(e.target)) closeMenu()
    }

    function onKey(e) {
        if (menu.open && e.key === 'Escape') {
            e.preventDefault()
            e.stopPropagation()
            closeMenu()
        }
    }

    function run(item) {
        if (item.disabled) return
        closeMenu()
        item.action?.()
    }
</script>

<svelte:window
    onpointerdown={onWindowDown}
    onkeydown={onKey}
    onscroll={() => menu.open && closeMenu()}
    onresize={() => menu.open && closeMenu()}
/>

{#if menu.open}
    <div
        bind:this={el}
        class="ctx-menu"
        role="menu"
        tabindex="-1"
        style:left="{pos.x}px"
        style:top="{pos.y}px"
        oncontextmenu={(e) => e.preventDefault()}
    >
        {#if menu.title || menu.subtitle}
            <div class="ctx-head">
                {#if menu.title}<span class="ctx-title truncate">{menu.title}</span>{/if}
                {#if menu.subtitle}<span class="ctx-sub truncate">{menu.subtitle}</span>{/if}
            </div>
        {/if}

        <div class="ctx-items">
            {#each menu.items as item, i (i)}
                {#if item.divider}
                    <div class="ctx-sep" role="separator"></div>
                {:else}
                    <button
                        class="ctx-item"
                        class:danger={item.danger}
                        class:active={item.active}
                        role="menuitem"
                        disabled={item.disabled}
                        onclick={() => run(item)}
                    >
                        {#if item.icon}
                            <span class="ctx-icon"><Icon name={item.icon} size={14} /></span>
                        {/if}
                        <span class="ctx-label truncate">{item.label}</span>
                        {#if item.hint}
                            <span class="ctx-hint">{item.hint}</span>
                        {/if}
                    </button>
                {/if}
            {/each}
        </div>
    </div>
{/if}

<style>
    .ctx-menu {
        position: fixed;
        z-index: 60;
        min-width: 196px;
        max-width: 260px;
        background: var(--pop);
        border-radius: var(--radius);
        box-shadow: 0 12px 30px rgb(0 0 0 / 0.55), inset 0 0 0 1px var(--border-strong);
        overflow: hidden;
        color: var(--text);
        animation: ctx-in 90ms var(--ease);
    }

    @keyframes ctx-in {
        from { opacity: 0; transform: scale(0.97); }
    }

    .ctx-head {
        display: flex;
        flex-direction: column;
        gap: 1px;
        padding: 7px 10px;
        background: var(--rail);
        border-bottom: 1px solid var(--line);
    }
    .ctx-title {
        font-size: 12px;
        font-weight: 700;
        color: var(--text);
    }
    .ctx-sub {
        font-size: 11px;
        color: var(--text-dim);
    }

    .ctx-items {
        display: flex;
        flex-direction: column;
        padding: 4px;
        gap: 1px;
    }

    .ctx-sep {
        height: 1px;
        margin: 4px 6px;
        background: var(--line);
    }

    .ctx-item {
        display: flex;
        align-items: center;
        gap: 8px;
        width: 100%;
        padding: 6px 8px;
        border-radius: var(--radius-sm);
        text-align: left;
        font-size: 12.5px;
        font-weight: 600;
        color: var(--text);
    }
    .ctx-item:hover:not(:disabled) {
        background: var(--chosen);
    }
    .ctx-item.active {
        color: var(--tone-blue);
    }
    .ctx-item.danger {
        color: var(--tone-red);
    }
    .ctx-item.danger:hover:not(:disabled) {
        background: var(--red-dark);
        color: #fff;
    }
    .ctx-item:disabled {
        opacity: 0.45;
    }

    .ctx-icon {
        flex: none;
        display: inline-flex;
        color: var(--text-muted);
    }
    .ctx-item:hover:not(:disabled) .ctx-icon,
    .ctx-item.active .ctx-icon { color: inherit; }
    .ctx-item.danger .ctx-icon { color: inherit; }

    .ctx-label {
        flex: 1;
        min-width: 0;
    }
    .ctx-hint {
        flex: none;
        font: 600 10.5px/1 var(--font-mono);
        color: var(--text-dim);
    }
    .ctx-item:hover:not(:disabled) .ctx-hint { color: var(--text-muted); }
</style>

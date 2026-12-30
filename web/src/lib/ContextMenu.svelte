<script>
    import { menu, closeMenu } from './menu.svelte.js'
    import { say } from './toast.svelte.js'
    import Icon from './Icon.svelte'

    let el = $state()
    let pos = $state({ x: 0, y: 0 })

    $effect(() => {
        if (!menu.open || !el) return
        // Measure the final box, even while the entry animation scales it.
        const pad = 10
        pos = {
            x: Math.max(pad, Math.min(menu.x, window.innerWidth - el.offsetWidth - pad)),
            y: Math.max(pad, Math.min(menu.y, window.innerHeight - el.offsetHeight - pad)),
        }
        el.scrollTop = 0
        const first = el.querySelector('button:enabled') ?? el
        first.focus({ preventScroll: true })
        window.addEventListener('keydown', onKey, true)
        return () => window.removeEventListener('keydown', onKey, true)
    })

    function onWindowDown(e) {
        if (menu.open && el && !el.contains(e.target)) closeMenu()
    }

    function onKey(e) {
        if (!menu.open || !el) return
        if (e.key === 'Escape') {
            e.preventDefault()
            e.stopImmediatePropagation()
            closeMenu()
            return
        }
        const items = [...el.querySelectorAll('button:enabled')]
        const i = items.indexOf(document.activeElement)
        let next
        switch (e.key) {
            case 'Home': next = 0; break
            case 'End': next = items.length - 1; break
            case 'ArrowDown': next = i + 1; break
            case 'ArrowUp': next = i - 1; break
            case 'Tab': next = i + (e.shiftKey ? -1 : 1); break
            default: {
                if (e.key.length !== 1 || !e.key.trim() || e.altKey || e.ctrlKey || e.metaKey) return
                const order = items.slice(i + 1).concat(items.slice(0, i + 1))
                const match = order.find(item => item.innerText.trim().toLowerCase().startsWith(e.key.toLowerCase()))
                if (!match) return
                next = items.indexOf(match)
            }
        }
        e.preventDefault()
        e.stopImmediatePropagation()
        if (!items.length) return
        const target = items[(next + items.length) % items.length]
        target.focus({ preventScroll: true })
        target.scrollIntoView({ block: 'nearest' })
    }

    function run(item) {
        if (!menu.open || item.disabled || !menu.items.includes(item)) return
        closeMenu()
        if (item.valid && !item.valid()) {
            say('Dispatch details changed. Reopen the menu to try again.', true)
            return
        }
        item.action?.()
    }
</script>

<svelte:window
    onpointerdown={onWindowDown}
    onscroll={() => menu.open && closeMenu()}
    onresize={() => menu.open && closeMenu()}
/>

{#if menu.open}
    <div
        bind:this={el}
        class="ctx-menu"
        role="menu"
        aria-label={menu.title || 'Actions'}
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
                    <div class="ctx-sep" role="separator" aria-label={item.label}>{item.label || ''}</div>
                {:else}
                    <button
                        class={['ctx-item', { danger: item.danger, active: item.active }]}
                        role="menuitem"
                        tabindex="-1"
                        disabled={item.disabled}
                        onclick={() => run(item)}
                    >
                        {#if item.icon}
                            <span class="ctx-icon"><Icon name={item.icon} size={14} /></span>
                        {/if}
                        <span class="ctx-label">{item.label}</span>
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
        min-width: min(196px, 100vw - 20px);
        max-width: min(280px, 100vw - 20px);
        max-height: calc(100vh - 20px);
        background: var(--pop);
        border-radius: var(--radius);
        box-shadow: 0 12px 30px rgb(0 0 0 / 0.55), inset 0 0 0 1px var(--border-strong);
        overflow-x: hidden;
        overflow-y: auto;
        scroll-padding-top: 60px;
        overscroll-behavior: contain;
        color: var(--text);
        animation: ctx-in 90ms var(--ease);
    }

    @keyframes ctx-in {
        from { opacity: 0; transform: scale(0.97); }
    }

    .ctx-head {
        position: sticky;
        top: 0;
        z-index: 1;
        display: flex;
        flex-direction: column;
        gap: 1px;
        padding: 8px 12px;
        background: var(--rail);
        border-bottom: 1px solid var(--line);
    }
    .ctx-title {
        font-size: 12px;
        font-weight: 700;
        color: var(--text);
    }
    .ctx-sub {
        font-size: 12px;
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

    .ctx-sep:not(:empty) {
        height: auto;
        padding-top: 8px;
        border-top: 1px solid var(--line);
        background: transparent;
        color: var(--text-muted);
        font-size: 12px;
    }

    .ctx-item {
        display: flex;
        align-items: center;
        gap: 8px;
        width: 100%;
        padding: 6px 8px;
        border-radius: var(--radius-sm);
        text-align: left;
        font-size: 13px;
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
        overflow-wrap: anywhere;
    }
    .ctx-hint {
        flex: none;
        font: 600 12px/1 var(--font-mono);
        color: var(--text-dim);
    }
    .ctx-item:hover:not(:disabled) .ctx-hint { color: var(--text-muted); }
</style>

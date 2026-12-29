<script>
    import { onMount, tick } from 'svelte'
    import { applyTheme, isBrowser } from '$kit'
    import { board, escape, tickClock } from '../lib/store.svelte.js'
    import { menu, closeMenu, discardIntents } from '../lib/menu.svelte.js'
    import { request } from '../lib/nui.js'
    import { say } from '../lib/toast.svelte.js'
    import Reader from './Reader.svelte'
    import Toast from '../lib/Toast.svelte'
    import ContextMenu from '../lib/ContextMenu.svelte'
    import Calls from './Calls.svelte'
    import Side from './Side.svelte'
    import Popups from './Popups.svelte'
    import Admin from './Admin.svelte'
    import Console from './Console.svelte'
    import DevBar from './DevBar.svelte'

    let awake = $state(!document.hidden)
    const active = $derived(awake && board.me && (board.shown || board.console))
    const interactive = $derived(active && !board.admin && (board.focus || board.console))
    const positioning = $derived(!!(interactive && board.reader && board.positionReader))
    let placement = $state()
    $effect(() => {
        if (!active || board.admin) return
        tickClock()
        const timer = setInterval(tickClock, board.console ? 1000 : 15000)
        return () => clearInterval(timer)
    })

    $effect.pre(() => {
        if (!positioning) return
        const trigger = document.activeElement
        tick().then(() => placement?.querySelector('button:enabled')?.focus({ preventScroll: true }))
        return () => {
            tick().then(() => {
                if (interactive && trigger?.isConnected) trigger.focus({ preventScroll: true })
            })
        }
    })

    function visibilityChanged() {
        awake = !document.hidden
        if (!awake) {
            discardIntents()
            board.positionReader = false
        }
    }

    function onkeydown(event) {
        if (event.key === 'Escape' && !event.repeat) {
            event.preventDefault()
            if (menu.open) { closeMenu(); return }
            escape()
        }
    }
    async function ready() {
        const result = await request('ready')
        if (!result.ok) {
            if (board.shown || board.console) say('Dispatch is still connecting…', true)
            setTimeout(ready, 5000)
        }
    }
    onMount(async () => {
        if (isBrowser) (await import('../dev.js')).load()
        ready()
        const config = await request('getConfig')
        if (config.primaryColor) applyTheme(config.primaryColor, config.primaryShade)
    })
</script>

<svelte:window {onkeydown} />
<svelte:document onvisibilitychange={visibilityChanged} />

<main class={['relative h-full', { dev: isBrowser }]}>
    {#if active && !board.admin}
        <!-- Keep filters, drafts and the preferences trigger mounted during placement. -->
        <div class="h-full" hidden={positioning}>
            {#if board.console}
                <Console />
            {:else}
                <div class={['dock left', { clear: !board.focus }]}><Calls /></div>
                <div class={['dock right', { clear: !board.focus }]}><Side /></div>
            {/if}
        </div>
    {/if}
    {#if board.admin}
        <div class="absolute inset-0 flex items-center justify-center p-6"><Admin /></div>
    {/if}
    {#if positioning}
        <div bind:this={placement}><Reader /></div>
    {:else if board.reader && !board.shown && !board.console && !board.admin}
        <Reader />
    {/if}
    {#if board.popups.length || board.hit || board.broadcast}<Popups />{/if}
</main>
<Toast />
{#if interactive && !positioning}<ContextMenu />{/if}
{#if isBrowser && location.search.includes('tools=1')}<DevBar />{/if}

<style>
    .dock { position:absolute; top: 14px; bottom: 14px; display:flex; }
    .left { left: 14px; width:var(--queue); }
    .right { right: 14px; width:var(--side); }
    /* Without the mouse the officer drives: keep bottom corners clear for minimap/speedometer. */
    .left.clear { bottom: 30vh; }
    .right.clear { bottom: 22vh; }
    .dev { background: linear-gradient(160deg, #1b2430 0%, #0f1620 55%, #16202b 100%); }
</style>

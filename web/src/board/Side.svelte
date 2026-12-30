<script>
    import { board } from '../lib/store.svelte.js'
    import PlateScanner from './PlateScanner.svelte'
    import Radio from './Radio.svelte'
    import Units from './Units.svelte'

    const me = $derived(board.me)
    let drawer = $state('')
    const driving = $derived(!board.console && !board.focus)
    const condensed = $derived(!driving && (!!drawer || board.personal))
</script>

<div class="right-stack">
    {#if me.plate}
        {#key board.session}
            <PlateScanner {condensed} {driving} />
        {/key}
    {/if}
    <Radio condensed={condensed || driving} />
    <Units bind:drawer {driving} />
</div>

<style>
    .right-stack {
        display: flex;
        flex-direction: column;
        gap: 12px;
        width: 100%;
        height: 100%;
        min-height: 0;
        min-width: 0;
    }
</style>

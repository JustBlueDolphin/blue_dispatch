<script>
    import { board } from '../lib/store.svelte.js'
    import PlateScanner from './PlateScanner.svelte'
    import Radio from './Radio.svelte'
    import Units from './Units.svelte'

    const me = $derived(board.me)
</script>

<div class="right-stack">
    {#if me.plate}
        <PlateScanner />
    {/if}
    <Radio />
    <Units />
</div>

<style>
    .right-stack {
        display: flex;
        flex-direction: column;
        gap: 10px;
        width: 100%;
        height: 100%;
        min-height: 0;
        min-width: 0;
    }
</style>

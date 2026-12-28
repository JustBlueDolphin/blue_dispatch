<script>
    // A tone dot with its label, written like blue_mdt's StatusPill.
    let { tone = 'grey', label = null } = $props()
</script>

<span class="inline-flex items-center gap-1.5 font-display text-[13px] font-semibold uppercase tracking-wide" style="color: var(--tone-{tone})">
    <span class="size-2 flex-none" style="background: var(--tone-{tone})"></span>
    {#if label}{label}{/if}
</span>

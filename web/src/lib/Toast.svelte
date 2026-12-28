<script>
    import { toast } from './toast.svelte.js'
</script>

{#if toast.text}
    <div
        class="fixed bottom-3 left-1/2 z-50 max-w-[90%] rounded-box-sm px-3 py-2 text-sm shadow-frame-sm"
        class:bg-danger-dark={toast.bad}
        class:bg-dark-6={!toast.bad}
        style="transform: translateX(-50%)"
        role="status"
    >
        {toast.text}
    </div>
{/if}

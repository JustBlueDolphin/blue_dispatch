<script>
    import { toast } from './toast.svelte.js'
</script>

{#if toast.text}
    <div
        class={['fixed bottom-3 left-1/2 z-50 max-w-[90%] rounded-box-sm px-3 py-2 text-sm shadow-frame-sm',
            toast.bad ? 'bg-danger-dark' : 'bg-dark-6']}
        style="transform: translateX(-50%)"
        role="status"
    >
        {toast.text}
    </div>
{/if}

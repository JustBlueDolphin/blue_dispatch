<script>
    // Dev only: the phone (286 x 556) and tablet (586 x 556) app areas side by side.
    import App from './App.svelte'
</script>

<div class="flex min-h-screen items-start gap-8 bg-dark-5 p-8">
    {#each [286, 586] as width (width)}
        <div class="shrink-0 overflow-hidden rounded-[24px] ring-8 ring-dark-9" style="width: {width}px; height: 556px">
            <App />
        </div>
    {/each}
</div>

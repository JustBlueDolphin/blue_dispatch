<script>
    import { onMount } from 'svelte'
    import { board } from '../lib/store.svelte.js'
    import { time } from '../lib/format.js'

    let dialog
    onMount(() => {
        dialog.showModal()
        return () => dialog.close()
    })
</script>

<dialog bind:this={dialog} aria-labelledby="notice-title" oncancel={() => board.viewNotices = false}>
    <div class="mdt-panel">
        <header class="mdt-head">
            <h2 id="notice-title" class="mdt-head-title">Notification history</h2>
            <button class="inline-action ml-auto" onclick={() => board.viewNotices = false}>Close</button>
        </header>
        <p class="sub">Last 50 notifications this shift · Original messages</p>
        <!-- svelte-ignore a11y_no_noninteractive_tabindex (keyboard scrolling) -->
        <section class="scroll" aria-label="Recent notifications" tabindex="0">
            {#each board.notices as notice}
                <article>
                    <div class="spread"><strong>{notice.title}</strong><span class="num muted">{time(notice.at)}</span></div>
                    {#if notice.body}<p>{notice.body}</p>{/if}
                </article>
            {:else}
                <p class="empty">No notifications yet.</p>
            {/each}
        </section>
    </div>
</dialog>

<style>
    dialog { width: min(480px, 90vw); margin: auto; border: 0; border-radius: var(--radius); background: var(--page); box-shadow: var(--frame); }
    dialog::backdrop { background: rgb(0 0 0 / .45); }
    .mdt-panel { max-height: 75vh; }
    .sub, article { padding: var(--inset-x); border-bottom: 1px solid var(--line); }
    article p { color: var(--text-muted); white-space: pre-wrap; margin-top: 4px; }
    .scroll:focus-visible { outline: 2px solid var(--accent-light); outline-offset: -2px; }
</style>

<script>
    // One bed's note. The draft lives in the store (board.bedDrafts), keyed by hospital, bed and patient, so it
    // survives tab switches and the board hiding. No draft means the field shows the saved note.
    import { Input } from '$kit'
    import { board, draftKey } from '../lib/store.svelte.js'
    import { request } from '../lib/nui.js'

    let { hospital, bed } = $props()

    const key = $derived(draftKey(hospital, bed))
    const draft = $derived(board.bedDrafts[key])

    function edit(text) {
        const old = board.bedDrafts[key]
        board.bedDrafts[key] = { text, rev: (old?.rev ?? 0) + 1, saving: old?.saving ?? false, saved: false, error: null, acked: old?.acked }
    }

    async function save() {
        const d = board.bedDrafts[key]
        // Nothing typed, or a save is already in flight (it saves again itself if the text changed meanwhile).
        if (!d || d.saving || d.saved) return
        const text = d.text.trim()
        // Compare with what the server last accepted, not the (possibly older) beds push: typing a save back to the
        // pushed note while it was in flight is a real change.
        if (d.acked !== undefined ? text === d.acked : text === (bed.note ?? '')) {
            if (d.acked !== undefined) d.saved = true
            else delete board.bedDrafts[key]
            return
        }
        if (text.length > 80) return void (d.error = 'Up to 80 letters')
        const rev = d.rev
        const entryKey = key
        d.saving = true
        d.error = null
        const result = await request('bedNote', { hospital, index: bed.index, patient: bed.patient.citizenid, note: text })
        const now = board.bedDrafts[entryKey]
        if (!now) return
        now.saving = false
        if (!result.ok) return void (now.error = result.error || 'Not saved')
        now.acked = text
        // Saved, and nothing typed since: keep showing it until the beds push carries it (normBeds drops it then).
        // Typed since: save the newer text too.
        if (now.rev === rev) now.saved = true
        else save()
    }
</script>

<!-- Blur and Enter of the kit Input (which forwards no events) bubble here. -->
<!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
<div class="note flex flex-col gap-1" role="group" onfocusout={save} onkeydown={(e) => e.key === 'Enter' && save()}>
    <Input
        label="Note for bed {bed.index}"
        placeholder="e.g. GSW, stable"
        bind:value={() => draft?.text ?? bed.note ?? '', edit}
        hint={draft?.saving ? 'Saving' : draft && !draft.saved ? 'Not saved yet' : null}
    />
    {#if draft?.error}<p class="text-xs text-danger">{draft.error}. Your note is kept, press Enter to try again.</p>{/if}
</div>

<style>
    /* The kit Input is surface-coloured, like the bed row it sits in: darken it so the field shows. */
    .note :global(input) {
        background: var(--dark-7);
    }
</style>

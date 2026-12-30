<script>
    import { Button } from '$kit'
    let { message, retry } = $props()
</script>

<div class="load-error">
    <p role="alert">{message}</p>
    <Button variant="outline" size="sm" onclick={retry}>Try again</Button>
</div>

<style>
    .load-error {
        display:flex;
        align-items:center;
        flex-wrap:wrap;
        gap:12px;
        padding:12px;
        background:var(--card);
        border-radius:var(--radius);
        color:var(--tone-red);
        font-size:14px;
    }
</style>

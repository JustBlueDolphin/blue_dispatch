<script>
    import { time } from '../lib/format.js'
    let { entries } = $props()
</script>

<ol>
    {#each entries.slice().reverse() as e}
        <li class={{ note: ['note', 'caller'].includes(e.kind), urgent: e.kind === 'backup' }}>
            <div class="line"><time class="num muted">{time(e.at)}</time><b>{e.who || e.kind}</b></div>
            <p class="select-text text-dark-2">{e.text}</p>
        </li>
    {:else}<li class="sub">No updates yet.</li>{/each}
</ol>

<style>
    ol { border-left:1px solid var(--border-strong); margin-left:5px; font-size:13px; }
    li { padding:0 0 16px 17px; position:relative; }
    li:last-child { padding-bottom:0; }
    li::before { content:''; width:9px; height:9px; background:var(--dark-3); position:absolute; top:5px; left:-5px; border-radius:50%; box-shadow:0 0 0 3px var(--dark-8); }
    li.note::before { background:var(--tone-blue); }
    li.urgent::before { background:var(--tone-red); }
    p { margin-top:3px; line-height:1.5; }
</style>

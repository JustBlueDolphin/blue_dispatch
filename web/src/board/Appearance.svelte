<script>
    import { appearance, changeDisplay } from '../lib/appearance.svelte.js'
</script>

<div class="pairs">
    <label>Appearance
        <select value={appearance.scheme} onchange={e => changeDisplay(e.currentTarget.value, appearance.size)}>
            <option value="charcoal">MDT charcoal</option>
            <option value="server">Server colours</option>
        </select>
    </label>
    <label>HUD scale
        <select value={appearance.size} onchange={e => changeDisplay(appearance.scheme, e.currentTarget.value)}>
            <option value="auto">Auto</option>
            {#each ['1','1.15','1.3','1.5','2'] as size}
                <option value={size}>{Math.round(Number(size) * 100)}%</option>
            {/each}
        </select>
    </label>
</div>
<p class="sub">HUD at {Math.round(appearance.scale * 100)}% to fit this screen. Appearance also applies to the 911 app.</p>

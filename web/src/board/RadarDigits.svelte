<script module>
    // Seven beveled segments, clockwise from the top followed by the middle bar.
    const bars = [
        'M2 1H20L16.5 4.5H5.5Z', 'M21 2V18L19 20L17.5 18.5V5.5Z',
        'M21 40V24L19 22L17.5 23.5V36.5Z', 'M2 41H20L16.5 37.5H5.5Z',
        'M1 40V24L3 22L4.5 23.5V36.5Z', 'M1 2V18L3 20L4.5 18.5V5.5Z',
        'M3.5 21L5.5 19.25H16.5L18.5 21L16.5 22.75H5.5Z',
    ]
    const glyphs = ['abcdef', 'bc', 'abdeg', 'abcdg', 'bcfg', 'acdfg', 'acdefg', 'abc', 'abcdefg', 'abcdfg']
        .map(segments => bars.filter((_, i) => segments.includes('abcdefg'[i])).join(''))
</script>

<script>
    let { value } = $props()
    const text = $derived(Number.isFinite(value) ? String(Math.round(value)) : '—')
    const digits = $derived(text === '—' ? '---' : text.padStart(3, ' '))
</script>

<span class="sr-only">{text}</span>
<svg aria-hidden="true" viewBox="0 0 {digits.length * 26 + 2} 42" preserveAspectRatio="xMaxYMid meet">
    {#each digits as digit, i}
        <g transform="translate({4 + i * 26} 0) skewX(-5)">
            <path d={glyphs[8]} opacity=".065" />
            {#if digit !== ' '}
                <path class="lit" d={glyphs[digit] ?? bars[6]} />
            {/if}
        </g>
    {/each}
</svg>

<style>
    svg { width: 60px; height: 32px; fill: currentColor; color: #ff6255; overflow: visible; }
    .lit { stroke: #ff322c; stroke-width: .7; filter: drop-shadow(0 0 1.7px #ff291d); }
</style>

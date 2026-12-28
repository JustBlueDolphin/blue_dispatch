<nav class="fixed bottom-3 left-1/2 z-50 flex -translate-x-1/2 gap-2 rounded-box bg-dark-9 p-2 text-xs">
    {#each ['police','ems','hospital','dispatch','supervisor','console','stress','popup','admin'] as view}
        <a href="?view={view}&tools=1">{view}</a>
    {/each}
</nav>

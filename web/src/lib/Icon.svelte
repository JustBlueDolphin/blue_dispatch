<script>
    // Line icons per call family; 24 x 24, stroke follows the text colour.
    let { name, size = 22 } = $props()

    const PATHS = {
        panic: 'M12 4l10 17H2L12 4zM12 10v4m0 3v.5',
        backup: 'M5 17H3v4h18v-4h-2M5 17v-5a7 7 0 0114 0v5H5M12 2v1M3 4l2 2M21 4l-2 2M9 12a3 3 0 013-3',
        shots: 'M12 2v5m0 10v5M2 12h5m10 0h5M4 12a8 8 0 1016 0 8 8 0 10-16 0M11 12a1 1 0 102 0 1 1 0 10-2 0',
        traffic: 'M4 20L8 4h8l4 16M12 5v3m0 4v2m0 4v2',
        fire: 'M12 2c4 5 1 6 4 9l2-4c6 10-1 15-6 15S1 16 7 9l2 3c2-3 0-6 3-10z',
        robbery: 'M3 9l2-5h14l2 5v2c-1 2-4 2-6 0-1 2-5 2-6 0-2 2-5 2-6 0V9zM5 13v7h14v-7M10 20v-5h4v5',
        radio: 'M7 7h10v14H7zM9 7V2m4 9h2m-6 5h6M18 3a5 5 0 012 4M15 5l1 1',
        console: 'M3 4h18v13H3zM8 21h8m-4-4v4M7 8h3m-3 4h3m4-4h3v4h-3z',
        bell: 'M5 16V9a7 7 0 0114 0v7l2 2H3l2-2zm5 5h4',
        arrow: 'M4 12h16m-6-6 6 6-6 6',
        arrowLeft: 'M20 12H4m6-6-6 6 6 6',
        tick: 'M4 12l5 5L20 6',
        clock: 'M3 12a9 9 0 1018 0 9 9 0 10-18 0M12 6v6l4 2',
        user: 'M8 7a4 4 0 108 0 4 4 0 10-8 0M4 21v-2a6 6 0 016-6h4a6 6 0 016 6v2',
        move: 'M12 2v20M2 12h20M9 5l3-3 3 3m-6 14 3 3 3-3M5 9l-3 3 3 3m14-6 3 3-3 3',
        bike: 'M2 16a4 4 0 108 0 4 4 0 10-8 0m12 0a4 4 0 108 0 4 4 0 10-8 0M6 16l3-7h6l3 7m-3-7-1-4h-3M5 9h4',
        heli: 'M3 4h14m-7 0v4M3 16h10a4 4 0 000-8H8a5 5 0 00-5 5v3zm4 0v4m6-4v4m-8 0h12m-1-9 5-3V5',
        plane: 'M12 2l2 2v5l8 5v2l-8-2v4l2 3h-8l2-3v-4l-8 2v-2l8-5V4z',
        boat: 'M4 18l-2-6 10-3 10 3-2 6M6 10V5h12v5M12 5V2M2 21l5-2 5 2 5-2 5 2',
        car: 'M5 16h14M6.5 16v2.5M17.5 16v2.5M4 12l1.8-5.2A2 2 0 0 1 7.7 5.5h8.6a2 2 0 0 1 1.9 1.3L20 12M4 12h16v4H4z M7.5 14h.01M16.5 14h.01',
        medical: 'M10 4h4v6h6v4h-6v6h-4v-6H4v-4h6z',
        officer: 'M12 3l7 3v5c0 4.5-3 8.2-7 10-4-1.8-7-5.5-7-10V6z M9.5 11.5l1.8 1.8 3.4-3.6',
        phone: 'M6.6 3.5h2.8l1.4 4-2 1.5a11 11 0 0 0 6.2 6.2l1.5-2 4 1.4v2.8a2 2 0 0 1-2.1 2A16 16 0 0 1 4.6 5.6a2 2 0 0 1 2-2.1z',
        prison: 'M4 4h16v16H4z M9 4v16 M15 4v16',
        gear: 'M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6z M19.4 13a7.6 7.6 0 0 0 0-2l2-1.6-2-3.4-2.4 1a7.4 7.4 0 0 0-1.7-1L15 3.4h-4L10.7 6a7.4 7.4 0 0 0-1.7 1l-2.4-1-2 3.4L6.6 11a7.6 7.6 0 0 0 0 2l-2 1.6 2 3.4 2.4-1a7.4 7.4 0 0 0 1.7 1l.3 2.6h4l.3-2.6a7.4 7.4 0 0 0 1.7-1l2.4 1 2-3.4z',
        plus: 'M12 5v14M5 12h14',
        x: 'M6 6l12 12M18 6L6 18',
        pin: 'M12 21s-6-5.6-6-11a6 6 0 0 1 12 0c0 5.4-6 11-6 11z M12 8a2 2 0 1 0 0 4 2 2 0 0 0 0-4z',
        search: 'M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM20 20l-4.2-4.2',
        bellOff: 'M13.7 21a2 2 0 0 1-3.4 0M18.6 13A7 7 0 0 0 8.5 5.4M5 10v6l-2 2h15M3 3l18 18',
        doc: 'M6 3h9l4 4v14H6zM15 3v4h4M9 12h6M9 16h4',
        tower: 'M12 12a1.5 1.5 0 1 0 0-3 1.5 1.5 0 0 0 0 3zM9 21l3-9 3 9M10 18h4M7.8 14.2a6 6 0 0 1 0-7.4M16.2 6.8a6 6 0 0 1 0 7.4M4.9 17a10 10 0 0 1 0-13M19.1 4a10 10 0 0 1 0 13',
        shield: 'M12 3l7 3v5c0 4.5-3 8.2-7 10-4-1.8-7-5.5-7-10V6z',
        beds: 'M3 7v11M21 18v-5a2 2 0 0 0-2-2H8v7M3 15h18M7 11a2 2 0 1 0 0-4 2 2 0 0 0 0 4z',
        megaphone: 'M3 11v2a1 1 0 0 0 1 1h2l4 5h2l-2-5h3l6 3V7l-6 3H4a1 1 0 0 0-1 1z',
        wanted: 'M12 3l9 16H3zM12 9v4M12 16h.01',
        more: 'M12 5h.01M12 12h.01M12 19h.01',
        edit: 'M4 20h4l10.5-10.5a2 2 0 0 0-4-4L4 16v4z',
        share: 'M18 8a3 3 0 1 0-2.8-4M6 15a3 3 0 1 0 2.8-4M18 20a3 3 0 1 0-2.8-4M8.6 13.5l6.8 3.9M15.4 6.5l-6.8 3.9',
    }
</script>

<svg viewBox="0 0 24 24" width={size} height={size} fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
    <path d={PATHS[name] ?? PATHS.officer} />
</svg>

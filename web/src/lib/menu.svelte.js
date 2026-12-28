// Lightweight global context menu + inline call-form trigger for right-click actions.
export const menu = $state({
    open: false,
    x: 0,
    y: 0,
    title: '',
    subtitle: '',
    items: [],
})

// Triggered by a call's right-click menu to open a specific inline form ('edit' | 'close' | 'merge' | 'reply' | 'backup' | 'transport').
export const callIntent = $state({ id: null, mode: '', seq: 0 })

export function requestCallMode(id, mode) {
    callIntent.id = id
    callIntent.mode = mode
    callIntent.seq++
}

export function openMenu(event, { title = '', subtitle = '', items = [] }) {
    const visible = items.filter(Boolean)
    if (!visible.length) return
    if (event) {
        event.preventDefault()
        event.stopPropagation()
    }
    menu.x = event?.clientX ?? window.innerWidth / 2
    menu.y = event?.clientY ?? window.innerHeight / 2
    menu.title = title
    menu.subtitle = subtitle
    menu.items = visible
    menu.open = true
}

export function closeMenu() {
    if (!menu.open) return
    menu.open = false
    menu.items = []
}

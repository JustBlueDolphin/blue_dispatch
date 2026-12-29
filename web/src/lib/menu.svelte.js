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
let trigger

export function requestCallMode(id, mode) {
    callIntent.id = id
    callIntent.mode = mode
    callIntent.seq++
}

export function openMenu(event, { title = '', subtitle = '', items = [] }) {
    const visible = items.filter(Boolean).filter((item, i, rows) =>
        !item.divider || (i > 0 && i < rows.length - 1 && !rows[i - 1].divider))
    if (!visible.length) return
    if (event) {
        event.preventDefault()
        event.stopPropagation()
    }
    const selector = 'button:not(:disabled), input, select, [tabindex="0"]'
    trigger = event?.target?.closest?.(selector) ?? event?.currentTarget?.querySelector?.('[aria-haspopup="menu"]') ??
        event?.currentTarget?.querySelector?.(selector) ?? document.activeElement
    const anchor = event && !event.clientX && !event.clientY && trigger?.getBoundingClientRect()
    menu.x = anchor ? anchor.left : event?.clientX ?? window.innerWidth / 2
    menu.y = anchor ? anchor.bottom : event?.clientY ?? window.innerHeight / 2
    menu.title = title
    menu.subtitle = subtitle
    menu.items = visible
    menu.open = true
}

export function closeMenu(restoreFocus = true) {
    if (!menu.open) return
    menu.open = false
    menu.items = []
    menu.title = menu.subtitle = ''
    if (restoreFocus && trigger?.isConnected) trigger.focus({ preventScroll: true })
    trigger = null
}

export function discardIntents() {
    closeMenu(false)
    callIntent.id = null
    callIntent.mode = ''
}

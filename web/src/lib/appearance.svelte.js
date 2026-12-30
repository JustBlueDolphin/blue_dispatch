import { setAppearance } from '$kit/accent.js'

// The board and the embedded phone share this resource's origin, never MDT's storage.
const key = 'blue_dispatch.display'
const presets = ['auto', '1', '1.15', '1.3', '1.5', '2']
export const appearance = $state({ scheme: 'charcoal', size: 'auto', scale: 1 })

function resize() {
    const limit = Math.min(innerWidth / 1200, innerHeight / 640, 2.4)
    const target = appearance.size === 'auto' ? Math.min(innerWidth / 1680, innerHeight / 960) : Number(appearance.size)
    appearance.scale = Math.max(1, Math.min(target, limit))
}

function load() {
    let data
    try { data = JSON.parse(localStorage.getItem(key)) } catch { /* Storage can be unavailable in a phone frame. */ }
    appearance.scheme = data?.scheme === 'server' ? 'server' : 'charcoal'
    appearance.size = presets.includes(data?.size) ? data.size : 'auto'
    setAppearance(appearance.scheme)
    resize()
}

export function changeDisplay(scheme, size) {
    appearance.scheme = scheme
    appearance.size = size
    setAppearance(scheme)
    resize()
    try { localStorage.setItem(key, JSON.stringify({ scheme, size })) } catch { /* Apply for this session. */ }
}

load()
window.addEventListener('resize', resize)
window.addEventListener('storage', e => { if (!e.key || e.key === key) load() })

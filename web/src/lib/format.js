export const PRIORITY_TONE = { 1: 'red', 2: 'amber', 3: 'blue' }

export function ago(seconds, now) {
    if (!Number.isFinite(seconds)) return '—'
    const s = Math.max(0, Math.floor(now - seconds))
    if (s < 60) return 'just now'
    if (s < 3600) return `${Math.floor(s / 60)} min ago`
    if (s < 86400) return `${Math.floor(s / 3600)} h ago`
    return `${Math.floor(s / 86400)} d ago`
}

export const SERVICE_LABEL = { police: 'Police', ems: 'EMS', dispatch: 'Dispatch', hospital: 'Hospital' }

export const availableCount = units => units.filter(u => u.status === 'available' && u.service !== 'dispatch' && !u.calls.length).length
export const speedLabel = (value, unit) => Number.isFinite(value) ? `${value}\u00a0${unit === 'kmh' ? 'km/h' : 'mph'}` : '—'
export const smogLabel = smog => smog?.value != null ? [smog.value, smog.band].filter(v => v != null).join(' · ') : '—'

/** The icon family a call is drawn with. */
export function family(call) {
    const code = String(call.code ?? '').toLowerCase()
    const text = `${code} ${call.title ?? ''} ${call.origin ?? ''}`.toLowerCase()
    if (code === '10-99' || text.includes('panic')) return 'panic'
    if (call.backup || code === '10-78') return 'backup'
    if (code === '10-71' || text.includes('shots')) return 'shots'
    if (code === '10-70' || text.includes('fire')) return 'fire'
    if (code === '10-50' || code === '10-55') return 'traffic'
    if (code === '10-31' || text.includes('robbery')) return 'robbery'
    if (call.service === 'hospital' || call.handover) return 'medical'
    if (code === '911' || code === '311' || call.callerNumber) return 'phone'
    if (text.includes('prison')) return 'prison'
    if (code === '10-99' || text.includes('officer')) return 'officer'
    if (call.service === 'ems') return 'medical'
    if (call.vehicle || text.includes('vehicle')) return 'car'
    return 'officer'
}

/** Street plus area, as the client Lua fills them in. */
export const place = (call) => [call.street, call.area].filter(Boolean).join(', ')

export const time = at => at ? new Date(at * 1000).toTimeString().slice(0, 8) : '—'
export const dateTime = at => at ? new Date(at * 1000).toLocaleString('en-GB', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) : '—'
export const duration = s => !Number.isFinite(s) ? '—' : Math.floor(s / 60) + 'm ' + Math.floor(s % 60) + 's'
export const range = m => !Number.isFinite(m) ? '—' : m >= 1000 ? (m / 1000).toFixed(1) + ' km' : Math.round(m) + ' m'
export const conditionTone = { stable: 'green', serious: 'amber', critical: 'red' }
export const serviceTone = { police: 'blue', ems: 'green', hospital: 'green', dispatch: 'grey' }
export const services = ['police', 'ems', 'hospital'].map(value => ({ value, label: SERVICE_LABEL[value] }))
export const priorities = [1, 2, 3].map(value => ({ value, label: 'P' + value }))
export const locationLabel = call => (call.radius ? 'Near ' : '') + (place(call) || (Number.isFinite(call.x) ? Math.round(call.x) + ', ' + Math.round(call.y) : 'Location pending'))

export const hitLabel = { stolen:'Stolen vehicle', bolo:'BOLO match', warrant:'Warrant', licence:'Licence' }

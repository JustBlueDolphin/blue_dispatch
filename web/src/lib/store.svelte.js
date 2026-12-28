import { onMessage } from '$kit'
import { request, act } from './nui.js'
import { say } from './toast.svelte.js'
import { actions, initial, receive, select, watch, finishLog } from './messages.js'
import { tone } from './tone.js'
export { list, draftKey, normCall } from './messages.js'

export const board = $state(initial())
export const clock = $state({ now: Date.now() / 1000 })
export const tickClock = () => clock.now = Date.now() / 1000 + board.skew

for (const name of actions) {
    onMessage(name, data => {
        if (name === 'tone') return tone(data?.name, board.prefs.volume)
        receive(board, name, data)
        if (name === 'init' || name === 'visible' || name === 'console') tickClock()
    })
}

export function choose(id = null, unit = null) {
    select(board, id, unit)
}

export function createAt(point = null) {
    choose()
    board.creating = true
    board.point = point
    board.form = { service: board.me.service === 'dispatch' ? 'police' : board.me.service, code: '', title: '',
        priority: 2, description: '', place: point ? 'map' : 'here', pending: false }
}

export async function loadLog(id) {
    const token = watch(board, id)
    finishLog(board, token, await request('callLog', { id }))
}

export function statusList(me) {
    return board.statuses[me?.service === 'dispatch' ? 'police' : me?.service] ?? []
}
export function statusOf(service, value) {
    return statusList({ service }).find(s => s.value === value) ?? { value, label: value ?? 'Unknown', tone: 'grey' }
}

let escaping = false
export async function escape() {
    if (escaping) return
    escaping = true
    const admin = !!board.admin
    const consoleOpen = board.console
    const closed = admin && await request('adminClose')
    const exited = consoleOpen && await request('closeConsole')
    const released = await request('focus', { on: false })
    escaping = false
    if (released.ok) board.focus = false
    if (exited?.ok) board.console = false
    if (admin && (closed?.ok || released.ok)) board.admin = null
    if (!released.ok) say(released.error || 'Press Esc again to release the mouse', true)
    else if (consoleOpen && !exited.ok) say(exited.error || 'Could not close the console', true)
}

export async function preference(change) {
    const session = board.session
    if (await act('prefs', change) && board.session === session) Object.assign(board.prefs, change)
}
export async function assign(id, citizenid, detach = false) {
    return act('attach', { id, citizenid, detach }, detach ? 'Unit removed' : 'Unit assigned to #' + id)
}

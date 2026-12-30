import { fetchNui } from '$kit'
import { check, say } from './toast.svelte.js'

// Reads and UI-only calls give up after 8 s. Mutations wait for Lua's answer (its act() always answers):
// a timeout there would let the player retry while the first write may still commit.
const TIMED = new Set(['ready', 'getConfig', 'plate', 'gps', 'openMdt', 'focus', 'adminOpen', 'adminClose', 'callLog', 'history', 'callInfo', 'stats', 'quietHere', 'locate', 'openConsole', 'closeConsole'])
const TIMEOUT = 8000

/** A board callback that never throws: a failed fetch or bad JSON (or a timed-out read) becomes { ok: false, error }. */
export async function request(name, data = {}) {
    let timer
    try {
        const calls = [fetchNui(name, data)]
        if (TIMED.has(name)) {
            calls.push(new Promise((resolve) => (timer = setTimeout(() => resolve({ ok: false, error: 'Dispatch did not answer in time' }), TIMEOUT))))
        }
        const result = await Promise.race(calls)
        return result && typeof result === 'object' ? result : { ok: false, error: 'No answer from dispatch' }
    } catch {
        return { ok: false, error: 'No answer from dispatch' }
    } finally {
        clearTimeout(timer)
    }
}

/** A board callback that shows its error (or `success`). Returns the answer, or null when it failed. */
const inFlight = new Set()
export async function act(name, data = {}, success, onError) {
    const key = JSON.stringify([name, data])
    if (inFlight.has(key)) return null
    inFlight.add(key)
    let dismiss
    const slow = setTimeout(() => { dismiss = say('Waiting for dispatch…') }, 1200)
    try {
        const result = await request(name, data)
        if (!result.ok && onError) {
            onError(result.error || 'Something went wrong')
            return null
        }
        return check(result, success) ? result : null
    } finally {
        clearTimeout(slow)
        dismiss?.()
        inFlight.delete(key)
    }
}

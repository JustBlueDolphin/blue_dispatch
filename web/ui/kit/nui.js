export const isBrowser = !window.invokeNative

const resourceName = window.GetParentResourceName ? window.GetParentResourceName() : 'bb_template'

const mocks = new Map()

export function mockNui(name, fn) {
    mocks.set(name, fn)
}

export async function fetchNui(name, data = {}) {
    if (isBrowser) {
        const mock = mocks.get(name)
        return mock ? mock(data) : null
    }
    const response = await fetch(`https://${resourceName}/${name}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json; charset=UTF-8' },
        body: JSON.stringify(data),
    })
    return response.json()
}

const handlers = new Map()

export function onMessage(action, handler) {
    handlers.set(action, handler)
}

export function dispatch(action, data) {
    const handler = handlers.get(action)
    if (handler) handler(data)
}

window.addEventListener('message', (event) => {
    const { action, data } = event.data ?? {}
    dispatch(action, data)
})

// The 911 app runs inside qbx_phone's iframe, where GetParentResourceName is not reliable: post by name.
const RESOURCE = 'blue_dispatch'

// In game the page is served from https://cfx-nui-<resource>/; anything else is the Vite dev server.
export const isBrowser = !location.hostname.startsWith('cfx-nui-')

const state = isBrowser && new URLSearchParams(location.search).get('view')
const calls = !isBrowser || state === 'empty' ? [] : ['enroute','received','onscene','closed','closed'].map((status,i)=>({
    id:848-i, title:['Collision on Alta Street','Fire near the park','Person injured','Noise complaint','Missing bicycle'][i],
    created:Math.floor(Date.now()/1000)-90-3600*i, state:status, units:[2,0,1,0,0][i], canCancel:i<2,
}))

/** A NUI callback of blue_dispatch. Always resolves to { ok, id?, error?, wait? }. */
export async function post(name, data = {}) {
    if (isBrowser) {
        await new Promise((resolve) => setTimeout(resolve, 150))
        if (name === 'getConfig') return { primaryColor: 'blue', primaryShade: 8 }
        if (name === 'emergencyStatus') {
            if (state==='slow') await new Promise(resolve=>setTimeout(resolve,4000))
            return state==='error'?{ok:false,error:'Dispatch did not answer. Try again.'}:{ok:true,calls:structuredClone(calls)}
        }
        if (name==='emergencyCancel') {
            const call = calls.find(c=>c.id===data.id)
            if (call) Object.assign(call,{state:'closed',units:0,canCancel:false})
        }
        if (name==='emergency' && !data.message.includes('spam')) {
            const id = 849 + calls.length
            calls.unshift({id,title:data.message,state:'received',created:Date.now()/1000,units:0,canCancel:true})
            return { ok: true, id }
        }
        return data.message?.includes('spam') ? { ok: false, error: 'Wait before calling again', wait: 42 } : { ok: true }
    }
    // getConfig gives up after 8 s. The 911 call itself waits for Lua's answer (which always comes): aborting it
    // would not undo a call the server already made, and would invite a duplicate.
    const timeout = new AbortController()
    const timer = !['emergencyStatus','getConfig'].includes(name) ? null : setTimeout(() => timeout.abort(), 8000)
    try {
        const response = await fetch(`https://${RESOURCE}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(data),
            signal: timeout.signal,
        })
        const result = await response.json()
        return result && typeof result === 'object' ? result : { ok: false, error: 'No answer from dispatch' }
    } catch {
        return { ok: false, error: 'No answer from dispatch' }
    } finally {
        clearTimeout(timer)
    }
}

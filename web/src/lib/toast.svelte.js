// One message line shared by every screen of a page.
export const toast = $state({ text: '', bad: false })

let timer

export function say(text, bad = false) {
    toast.text = text
    toast.bad = bad
    clearTimeout(timer)
    timer = setTimeout(() => (toast.text = ''), 4000)
    const current = timer
    return () => {
        if (timer !== current) return
        clearTimeout(timer)
        toast.text = ''
    }
}

/** Shows a failed result's error. Returns true when the call worked. */
export function check(result, success) {
    if (!result.ok) {
        say(result.error || 'Something went wrong', true)
        return false
    }
    if (success) say(success)
    return true
}

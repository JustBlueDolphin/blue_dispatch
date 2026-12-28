// Short radio cues. Audio is created on demand, with no player, assets or polling loop.
const patterns = {
    p1: [[960, 0, 100], [960, 145, 100], [1270, 300, 140]],
    p2: [[740, 0, 90], [930, 120, 140]],
    p3: [[620, 0, 130]],
    assigned: [[520, 0, 90], [780, 115, 90], [1040, 230, 190]],
    panic: [[1300, 0, 130, 710], [1300, 160, 130, 710], [1300, 320, 130, 710], [1300, 575, 240, 710]],
    backup: [[880, 0, 125], [650, 145, 125], [880, 290, 170]],
    clear: [[780, 0, 105], [490, 110, 160]],
    speed: [[830, 0, 75, 590]],
    plate: [[1120, 0, 65], [1120, 95, 65], [560, 195, 120]],
    message: [[560, 0, 150, 805]],
    handover: [[660, 0, 200], [990, 235, 200]],
}
let context
export function tone(name, volume) {
    if (!Object.hasOwn(patterns, name) || !volume || !window.AudioContext) return
    try {
        context ??= new AudioContext()
        if (context.state === 'suspended') context.resume().catch(() => {})
        const start = context.currentTime + 0.01
        for (const [hz, delay, duration, end] of patterns[name]) {
            const t = start + delay / 1000
            const stop = t + duration / 1000
            const oscillator = context.createOscillator()
            const gain = context.createGain()
            oscillator.type = name === 'panic' ? 'triangle' : 'sine'
            oscillator.frequency.setValueAtTime(hz, t)
            if (end) oscillator.frequency.linearRampToValueAtTime(end, stop)
            gain.gain.setValueAtTime(0, t)
            gain.gain.linearRampToValueAtTime(Math.min(100, volume) * 0.0015, t + 0.008)
            gain.gain.exponentialRampToValueAtTime(0.0001, stop)
            oscillator.connect(gain).connect(context.destination)
            oscillator.start(t)
            oscillator.stop(stop)
            oscillator.onended = () => { oscillator.disconnect(); gain.disconnect() }
        }
    } catch { /* A disabled output must never suppress the visible call. */ }
}

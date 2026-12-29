<script>
    import { Button, HintBar, Input, Panel, Toggle, Tabs, Row, isBrowser } from '$kit'
    import { board, escape as close, list } from '../lib/store.svelte.js'
    import { act, request } from '../lib/nui.js'
    import { check } from '../lib/toast.svelte.js'
    import { settings as normalise } from '../lib/messages.js'

    const start = board.admin
    let baseline = $state.snapshot(start)
    let revision = $state(start.revision ?? 0)
    let needsRepair = $state(!!start.needsRepair)
    let repair = $state(false)
    let conflict = $state(null)
    const labels = {
        dispatcherJobs: 'Dispatcher jobs', producers: 'Alert producers', autoCloseMinutes: 'Auto-close',
        cooldown: '911 cooldown', channels: 'Radio channels', popups: 'Popups', autoOnScene: 'Automatic arrival',
        plateReader: 'Plate reader', unitsOnMap: 'Map units', supervisorGrade: 'Supervisor grade',
        remindSeconds: 'Reminders', smogLimit: 'Smog limit', quietZones: 'Quiet zones', alerts: 'Witness reports',
    }
    function comparable(value) {
        if (value === null || typeof value !== 'object') return value
        return Object.keys(value).sort().map(key => [key, comparable(value[key])])
    }
    function changedFields(latest) {
        return Object.keys(labels).filter(key =>
            JSON.stringify(comparable(baseline[key])) !== JSON.stringify(comparable(latest[key]))
        ).map(key => labels[key])
    }
    const sections = ['Operations','Alerts','Quiet zones','Access','Radio'].map(label=>({value:label,label}))
    const preview = isBrowser && new URLSearchParams(location.search).get('tab')
    let tab = $state(sections.some(s=>s.value===preview)?preview:'Operations')
    let supervisorGrade = $state(start.supervisorGrade)
    let remindSeconds = $state(start.remindSeconds)
    let smogLimit = $state(start.smogLimit ?? 599)
    let autoOnScene = $state(start.autoOnScene)
    let plateReader = $state(start.plateReader)
    let unitsOnMap = $state(start.unitsOnMap)
    const kinds = board.alertKinds.length ? board.alertKinds : Object.keys(start.alerts).map(kind=>({kind,label:kind}))
    let alerts = $state($state.snapshot(start.alerts))
    let zones = $state($state.snapshot(start.quietZones))
    let locating = $state(false)
    async function addHere() {
        if (locating) return
        locating = true
        const point = await act('quietHere')
        locating = false
        if (point) zones.push({label:'', x:point.x, y:point.y, radius:100})
    }
    let jobs = $state([...list(start.dispatcherJobs)])
    let job = $state('')
    const producerRows = items => Object.entries(items ?? {}).map(([resource, services]) => ({
        resource,
        police: list(services).includes('police'),
        ems: list(services).includes('ems'),
        hospital: list(services).includes('hospital'),
    }))
    const channelRows = items => Object.entries(items ?? {}).map(([channel, name]) => ({ channel, name }))
    let producers = $state(producerRows(start.producers))
    let autoClose = $state(String(start.autoCloseMinutes ?? 30))
    let cooldown = $state(String(start.cooldown ?? 60))
    let channels = $state(channelRows(start.channels))
    let popups = $state(start.popups !== false)
    // Errors show once a field has been left (blur first), or after a save attempt.
    let touched = $state({})
    let tried = $state(false)
    let saving = $state(false)

    const int = (v, min, max) => /^\d+$/.test(String(v).trim()) && +v >= min && +v <= max
    const jobError = $derived(job.trim() && !/^[a-z0-9_]{1,50}$/.test(job.trim()) ? 'Job names are lower case letters, numbers and _' : jobs.includes(job.trim()) ? 'Already in the list' : null)
    const errors = $derived({
        autoClose: int(autoClose, 5, 1440) ? null : 'A whole number from 5 to 1440',
        cooldown: int(cooldown, 10, 3600) ? null : 'A whole number from 10 to 3600',
        producers: producers.map((p) =>
            !/^[\w-]{1,64}$/.test(p.resource.trim()) ? 'Type the resource name' : !p.police && !p.ems && !p.hospital
                  ? 'Choose at least one service'
                  : producers.filter((o) => o.resource.trim() === p.resource.trim()).length > 1
                    ? 'This script is listed twice'
                    : null,
        ),
        channels: channels.map((c) =>
            !/^\d+(\.\d+)?$/.test(String(c.channel).trim()) || +c.channel <= 0 || +c.channel > 10000
                ? 'A channel number, like 1 or 1.5'
                : !c.name.trim() || c.name.trim().length > 32
                  ? 'A name up to 32 letters'
                  : channels.filter((o) => +o.channel === +c.channel).length > 1
                    ? 'This channel is listed twice'
                    : null,
        ),
    })
    const badZone = z => !z.label?.trim() || z.label.trim().length>60 || !int(z.radius,10,1000)
    const opsValid = $derived(int(supervisorGrade,0,10) && int(remindSeconds,0,600) && int(smogLimit,0,1500) && !errors.autoClose && !errors.cooldown)
    const invalidTab = $derived(!opsValid ? 'Operations' :
        kinds.some(k=>!int(alerts[k.kind]?.cooldown,10,3600)) ? 'Alerts' :
        zones.some(badZone) ? 'Quiet zones' : errors.producers.some(Boolean) || job.trim() ? 'Access' : errors.channels.some(Boolean) ? 'Radio' : '')
    const valid = $derived(!invalidTab && !errors.autoClose && !errors.cooldown && errors.producers.every((e) => !e) && errors.channels.every((e) => !e))
    const show = (key) => tried || touched[key]

    function addJob() {
        const name = job.trim()
        if (!name || jobError) return
        jobs.push(name)
        job = ''
    }

    function loadLatest() {
        const latest = $state.snapshot(conflict.latest)
        baseline = latest
        board.admin = latest
        revision = latest.revision
        needsRepair = !!latest.needsRepair
        repair = false
        jobs = [...list(latest.dispatcherJobs)]
        job = ''
        producers = producerRows(latest.producers)
        channels = channelRows(latest.channels)
        alerts = $state.snapshot(latest.alerts)
        zones = $state.snapshot(latest.quietZones)
        autoClose = String(latest.autoCloseMinutes)
        cooldown = String(latest.cooldown)
        supervisorGrade = latest.supervisorGrade
        remindSeconds = latest.remindSeconds
        smogLimit = latest.smogLimit
        autoOnScene = latest.autoOnScene
        plateReader = latest.plateReader
        unitsOnMap = latest.unitsOnMap
        popups = latest.popups
        conflict = null
        tried = false
        touched = {}
    }

    async function save() {
        tried = true
        if (!valid) { tab = invalidTab; return }
        if (saving || locating || conflict || (needsRepair && !repair)) return
        const settings = {
            revision, repair,
            dispatcherJobs: jobs,
            producers: Object.fromEntries(
                producers.map((p) => [p.resource.trim(), [...(p.police ? ['police'] : []), ...(p.ems ? ['ems'] : []), ...(p.hospital ? ['hospital'] : [])]]),
            ),
            autoCloseMinutes: +autoClose,
            cooldown: +cooldown,
            channels: Object.fromEntries(channels.map((c) => [String(+c.channel), c.name.trim()])),
            popups, autoOnScene, plateReader, unitsOnMap, supervisorGrade:+supervisorGrade, remindSeconds:+remindSeconds, smogLimit:+smogLimit,
            quietZones: zones.map(z=>({...z,label:z.label.trim(),radius:+z.radius})),
            alerts: Object.fromEntries(Object.entries(alerts).map(([k,a])=>[k,{on:!!a.on,cooldown:+a.cooldown}])),
        }
        saving = true
        const session = board.admin
        const result = await request('adminSave', settings)
        saving = false
        if (board.admin !== session) return
        if (result.conflict && result.current) {
            const latest = normalise(result.current, board.alertKinds)
            conflict = { latest, fields: changedFields(latest) }
            return
        }
        if (check(result, 'Dispatch settings saved')) {
            revision = result.revision ?? revision
            repair = needsRepair = false
            baseline = $state.snapshot({ ...settings, revision, needsRepair, repair })
            board.admin = baseline
        }
    }
</script>

{#snippet footer()}
    <div class="flex w-full items-center gap-2">
        <div class="flex-1"><HintBar hints={[{ key: 'Esc', label: 'Close', onclick: close }]} /></div>
        {#if tried && invalidTab}<span class="error">Check {invalidTab}{job.trim() && invalidTab==='Access'?' · add or clear the job':''}</span>{/if}
        <Button disabled={saving || locating || !!conflict || (needsRepair && !repair)} onclick={save}>{saving ? 'Saving' : 'Save settings'}</Button>
    </div>
{/snippet}

<Panel title="Dispatch settings" subtitle="Saved for the whole server" {footer} class="h-[740px] max-h-full w-[810px] max-w-full">
    {#if conflict}
        <section class="sheet stack text-sm" role="alert">
            <b>Settings changed since you opened this page. Your changes are still here.</b>
            {#if conflict.fields.length}<p>Changed fields include {conflict.fields.join(', ')}.</p>{/if}
            <Button variant="outline" size="sm" class="self-start" onclick={loadLatest}>Discard my edits and load saved settings</Button>
        </section>
    {:else if needsRepair}
        <section class="sheet stack text-sm" role="alert">
            <b>Dispatch could not read the saved settings.</b>
            <p>Temporary defaults are active. Review dispatcher jobs and alert producers before saving.</p>
            <label class="line"><input type="checkbox" bind:checked={repair} disabled={saving} />Replace the unreadable settings when I save</label>
        </section>
    {/if}
    <Tabs tabs={sections} bind:value={tab} prevKey={null} nextKey={null}/>
    <div class="scroll">
    <fieldset disabled={saving} class="stack text-sm">
        {#if tab==='Access'}
        <section class="flex flex-col gap-2">
            <h2 class="heading">Dispatcher jobs</h2>
            <p class="text-xs text-muted">Players in these jobs see police and EMS calls and can attach any unit.</p>
            <div class="flex flex-wrap gap-1.5">
                {#each jobs as name (name)}
                    <span class="flex items-center gap-1.5 rounded-box bg-surface py-1 pr-1 pl-2.5">
                        {name}
                        <button class="remove" aria-label="Remove {name}" onclick={() => jobs.splice(jobs.indexOf(name), 1)}>×</button>
                    </span>
                {:else}
                    <span class="text-muted">No dispatcher jobs</span>
                {/each}
            </div>
            <!-- Enter in the kit Input (which forwards no events) bubbles here. -->
            <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
            <div class="flex items-end gap-1.5" onkeydown={(e) => e.key === 'Enter' && addJob()} role="group">
                <Input label="Add a job" placeholder="dispatch" bind:value={job} class="w-64" />
                <Button variant="outline" disabled={!job.trim() || !!jobError} onclick={addJob}>Add</Button>
            </div>
            {#if jobError}<p class="text-xs text-danger">{jobError}</p>{/if}
        </section>

        <section class="flex flex-col gap-2">
            <h2 class="heading">Scripts allowed to send alerts</h2>
            <p class="text-xs text-muted">Resources that call the Alert export, and which service each may alert.</p>
            {#each producers as p, i (i)}
                <div class="flex flex-col gap-1" onfocusout={() => (touched[`p${i}`] = true)}>
                    <div class="flex items-end gap-3">
                        <Input label="Resource" placeholder="resource_name" bind:value={p.resource} class="w-64" />
                        <span class="flex h-9 items-center gap-2"><Toggle checked={p.police} onchange={(v) => (p.police = v)} /> Police</span>
                        <span class="flex h-9 items-center gap-2"><Toggle checked={p.ems} onchange={(v) => (p.ems = v)} /> EMS</span>
                        <span class="flex h-9 items-center gap-2"><Toggle checked={p.hospital} onchange={(v) => (p.hospital = v)} /> Hospital</span>
                        <button class="remove mb-1.5 ml-auto" aria-label="Remove {p.resource || 'row'}" onclick={() => producers.splice(i, 1)}>×</button>
                    </div>
                    {#if show(`p${i}`) && errors.producers[i]}<p class="text-xs text-danger">{errors.producers[i]}</p>{/if}
                </div>
            {:else}
                <p class="text-dim">No scripts allowed</p>
            {/each}
            <Button variant="outline" size="sm" class="self-start" onclick={() => producers.push({ resource: '', police: true, ems: false, hospital: false })}>Add a script</Button>
        </section>

        {:else if tab==='Operations'}
        <h2 class="heading">Response rules</h2>
        <section class="grid grid-cols-2 gap-4">
            <div onfocusout={() => (touched.autoClose = true)}>
                <Input label="Close calls with no units after (minutes)" type="number" bind:value={autoClose} hint="5 to 1440" />
                {#if show('autoClose') && errors.autoClose}<p class="mt-1 text-xs text-danger">{errors.autoClose}</p>{/if}
            </div>
            <div onfocusout={() => (touched.cooldown = true)}>
                <Input label="911 and 311 cooldown (seconds)" type="number" bind:value={cooldown} hint="10 to 3600" />
                {#if show('cooldown') && errors.cooldown}<p class="mt-1 text-xs text-danger">{errors.cooldown}</p>{/if}
            </div>
            <Input label="Supervisor grade" type="number" bind:value={supervisorGrade} hint="0 to 10 · Assign, move, merge and broadcast"/>
            <Input label="Unassigned P1 reminder (seconds)" type="number" bind:value={remindSeconds} hint="0 to 600 · 0 turns reminders off"/>
            <Input label="Smog limit" type="number" bind:value={smogLimit} hint="0 to 1500 · 0 turns off the advisory flag"/>
            <Row label="Plate reader" description="Allow on-duty police to scan vehicles."><Toggle checked={plateReader} onchange={v=>plateReader=v}/></Row>
        </section>
        {#if !opsValid}<p class="error">Check the number ranges. Use whole numbers only.</p>{/if}
        <Row label="Automatic arrival" description="Mark units on scene within 60 metres."><Toggle checked={autoOnScene} onchange={v=>autoOnScene=v}/></Row>
        <Row label="Show units on the game map"><Toggle checked={unitsOnMap} onchange={v=>unitsOnMap=v}/></Row>
        <Row label="New-call popups" description="Urgent alerts still appear when popups are off."><Toggle checked={popups} onchange={v=>popups=v}/></Row>
        {:else if tab==='Alerts'}
        <h2 class="heading">Witness reports</h2>
        <p class="sub">Set the pause between reports of the same kind. Use 10 to 3600 seconds.</p>
        {#each kinds as k (k.kind)}
            {const a = $derived(alerts[k.kind])}
            <div class="spread sep">
                <div class="line"><Toggle checked={a.on} onchange={v=>a.on=v}/><b>{k.label}</b></div>
                {#if !int(a.cooldown,10,3600)}<p class="error">10 to 3600 seconds</p>{/if}
                <Input class="w-48" type="number" label="Pause (seconds)" bind:value={a.cooldown}/>
            </div>
        {:else}<p class="empty">No alert types configured.</p>{/each}
        {:else if tab==='Quiet zones'}
        <div class="spread">
            <h2 class="heading">Quiet zones · {zones.length}</h2>
            <Button disabled={locating || zones.length>=64} onclick={addHere}>{locating?'Locating…':'Add my location'}</Button>
        </div>
        <p class="sub">Suppress automatic witness reports inside these areas. Calls from people still go through.</p>
        {#each zones as z,i}
            <div class="line sep">
                <Input class="flex-1" label="Zone name" placeholder="Shooting range" bind:value={z.label}/>
                <span class="num muted">{Math.round(z.x)}, {Math.round(z.y)}</span>
                <Input class="w-40" label="Radius (metres)" type="number" bind:value={z.radius}/>
                <Button size="sm" variant="danger" onclick={()=>zones.splice(i,1)}>Remove</Button>
            </div>
            {#if badZone(z)}<p class="error">Give the zone a name up to 60 characters and a radius of 10 to 1000 metres.</p>{/if}
        {:else}<p class="empty">No quiet zones. Stand at the centre of a zone to add it.</p>{/each}
        {:else}
        <section class="flex flex-col gap-2">
            <h2 class="heading">Radio channel names</h2>
            {#each channels as c, i (i)}
                <div class="flex flex-col gap-1" onfocusout={() => (touched[`c${i}`] = true)}>
                    <div class="flex items-end gap-2">
                        <Input label="Channel" placeholder="1" bind:value={c.channel} class="w-24" />
                        <Input label="Name" placeholder="Main patrol" bind:value={c.name} class="w-64" />
                        <button class="remove mb-1.5" aria-label="Remove channel {c.channel}" onclick={() => channels.splice(i, 1)}>×</button>
                    </div>
                    {#if show(`c${i}`) && errors.channels[i]}<p class="text-xs text-danger">{errors.channels[i]}</p>{/if}
                </div>
            {:else}
                <p class="text-dim">No channel names</p>
            {/each}
            <Button variant="outline" size="sm" class="self-start" onclick={() => channels.push({ channel: '', name: '' })}>Add a channel</Button>
        </section>

        {/if}
    </fieldset>
    </div>
</Panel>

<style>
    .heading {
        font-family: var(--font-display);
        font-size: 17px;
        font-weight: 700;
        text-transform: uppercase;
        color: var(--text);
    }

    .remove {
        display: grid;
        place-items: center;
        width: 24px;
        height: 24px;
        border-radius: var(--radius-sm);
        color: var(--text-muted);
        font-size: 16px;
    }

    .remove:hover {
        background: var(--surface-hover);
        color: var(--text);
    }
</style>

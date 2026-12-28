import { mount } from 'svelte'
import './app.css'
import { isBrowser } from './phone/nui.js'
import App from './phone/App.svelte'
import Frame from './phone/Frame.svelte'

export default mount(isBrowser && location.search.includes('frames=1') ? Frame : App, { target: document.getElementById('app') })

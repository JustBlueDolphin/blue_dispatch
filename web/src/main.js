import { mount } from 'svelte'
import './app.css'
import App from './board/App.svelte'

export default mount(App, { target: document.getElementById('app') })

import { defineConfig } from 'vite'
import { svelte } from '@sveltejs/vite-plugin-svelte'
import tailwindcss from '@tailwindcss/vite'
import { existsSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

// The shared kit lives in <server-data>/ui/kit; walk up so this works at any folder depth.
function findKit(dir) {
    const kit = join(dir, 'ui', 'kit')
    if (existsSync(join(kit, 'theme.css'))) return kit
    const parent = dirname(dir)
    if (parent === dir) throw new Error('Could not find ui/kit above ' + fileURLToPath(import.meta.url))
    return findKit(parent)
}

const kit = findKit(dirname(fileURLToPath(import.meta.url)))

export default defineConfig({
    plugins: [svelte(), tailwindcss()],
    base: './',
    resolve: {
        alias: { $kit: kit },
        dedupe: ['svelte'],
    },
    server: { port: 5210, fs: { allow: ['.', kit] } },
    build: {
        target: 'chrome103',
        cssTarget: 'chrome103',
        outDir: 'build',
        emptyOutDir: true,
        rollupOptions: {
            // index.html: the board and the admin settings. phone.html: the 911 app in qbx_phone.
            input: { index: 'index.html', phone: 'phone.html' },
            output: {
                entryFileNames: 'assets/[name].js',
                chunkFileNames: 'assets/[name].js',
                assetFileNames: 'assets/[name].[ext]',
            },
        },
    },
})

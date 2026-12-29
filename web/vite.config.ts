import react from '@vitejs/plugin-react'
import { loadEnv } from 'vite'
import { defineConfig } from 'vitest/config'
import { SMART_BANNER_SCRIPT, smartBannerSource } from './vite.smartBanner.ts'

// Default API is the prod Azure host; override with VITE_API_BASE_URL.
export default defineConfig(({ mode }) => {
  const banner = smartBannerSource(loadEnv(mode, process.cwd(), 'VITE_').VITE_APP_STORE_ID)
  return {
    plugins: [
      react(),
      {
        name: 'smart-app-banner',
        apply: 'build',
        generateBundle() {
          if (banner) this.emitFile({ type: 'asset', fileName: SMART_BANNER_SCRIPT, source: banner })
        },
        transformIndexHtml() {
          // Same-origin classic script: the CSP forbids inline scripts.
          return banner
            ? [{ tag: 'script', attrs: { src: `/${SMART_BANNER_SCRIPT}` }, injectTo: 'head' }]
            : []
        },
      },
    ],
    test: {
      environment: 'jsdom',
      globals: true,
      setupFiles: ['./src/test/setup.ts'],
    },
  }
})

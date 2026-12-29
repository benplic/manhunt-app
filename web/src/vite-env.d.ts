/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_API_BASE_URL?: string
  /** Build label sent in the socket hello so disconnects can be grouped by release. */
  readonly VITE_APP_VERSION?: string
  /** Apple Services ID for Sign in with Apple JS on the public web client. */
  readonly VITE_APPLE_CLIENT_ID?: string
  /** Numeric App Store ID ("Apple ID" under App Information in App Store Connect). */
  readonly VITE_APP_STORE_ID?: string
  /** "true" re-enables the fake arena-center position in a hosted playtest build. */
  readonly VITE_DESK_SEED?: string
}

interface ImportMeta {
  readonly env: ImportMetaEnv
}

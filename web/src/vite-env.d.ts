/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_API_BASE_URL?: string
  /** Build label sent in the socket hello so disconnects can be grouped by release. */
  readonly VITE_APP_VERSION?: string
  /** Apple Services ID for Sign in with Apple JS on the public web client. */
  readonly VITE_APPLE_CLIENT_ID?: string
}

interface ImportMeta {
  readonly env: ImportMetaEnv
}

/** Links and browser detection for handing a player to the iPhone app. */

import { sanitizeJoinCode } from './joinCode'

/** Numeric App Store ID. Empty until `VITE_APP_STORE_ID` is configured. */
export function appStoreId(): string {
  const id = import.meta.env.VITE_APP_STORE_ID?.trim() ?? ''
  return /^\d+$/.test(id) ? id : ''
}

export function appStoreUrl(id: string): string {
  return `https://apps.apple.com/app/id${id}`
}

/**
 * Custom scheme on purpose: iOS keeps a tap on a same-site universal link
 * inside Safari. `InviteLink` in the iOS app understands both forms.
 */
export function appOpenUrl(inviteCode: string): string {
  const code = sanitizeJoinCode(inviteCode)
  return code.length === 6 ? `manhunt://join/${code}` : 'manhunt://open'
}

function isIos(userAgent: string, touchPoints: number): boolean {
  // iPadOS reports itself as a Mac.
  return /iPhone|iPad|iPod/.test(userAgent) || (/Macintosh/.test(userAgent) && touchPoints > 1)
}

export type AppBannerMode = 'none' | 'native' | 'custom'

/** Only real Safari draws Apple's Smart App Banner; other iOS browsers get ours. */
export function appBannerMode(userAgent: string, touchPoints: number, storeId: string): AppBannerMode {
  if (!isIos(userAgent, touchPoints)) return 'none'
  const safari =
    /Version\/[\d.]+.*Safari\//.test(userAgent) &&
    !/CriOS|FxiOS|EdgiOS|OPiOS|GSA\/|FBAN|FBAV|Instagram|musical_ly|Snapchat/.test(userAgent)
  return storeId && safari ? 'native' : 'custom'
}

export function canOpenApp(): boolean {
  return isIos(navigator.userAgent, navigator.maxTouchPoints)
}

/** Apple Services ID for browser sign-in. Empty keeps public web sign-in off. */
export function appleClientId(): string {
  return import.meta.env.VITE_APPLE_CLIENT_ID?.trim() ?? ''
}

export function webSignInAvailable(): boolean {
  return import.meta.env.DEV || appleClientId() !== ''
}

/**
 * Keep an invite code across sign-in. localStorage (not React state) covers a
 * reload or an Apple sign-in tab; the expiry stops a stale code resurfacing.
 */

import { JOIN_CODE_ALPHABET, normalizeJoinCode, parseJoinPayload } from '../api/joinCode'

const KEY = 'manhunt.pendingInvite'
export const PENDING_INVITE_TTL_MS = 2 * 60 * 60 * 1000

/** Fallback when the browser blocks storage (private mode, embedded webviews). */
let memory: string | null = null

function validCode(raw: unknown): string {
  if (typeof raw !== 'string') return ''
  const code = normalizeJoinCode(raw)
  return code.length === 6 && [...code].every((ch) => JOIN_CODE_ALPHABET.includes(ch)) ? code : ''
}

export function rememberPendingInvite(code: string, now: number = Date.now()): void {
  const valid = validCode(code)
  if (!valid) return
  const value = JSON.stringify({ code: valid, at: now })
  try {
    localStorage.setItem(KEY, value)
    memory = null
  } catch {
    // Storage unavailable: the in-memory copy still lasts for this page.
    memory = value
  }
}

export function clearPendingInvite(): void {
  memory = null
  try {
    localStorage.removeItem(KEY)
  } catch {
    // Nothing persisted when storage is unavailable.
  }
}

export function loadPendingInvite(now: number = Date.now()): string {
  try {
    const raw = memory ?? localStorage.getItem(KEY)
    if (!raw) return ''
    const stored = JSON.parse(raw) as { code?: unknown; at?: unknown }
    if (typeof stored.at !== 'number' || now - stored.at > PENDING_INVITE_TTL_MS) return ''
    return validCode(stored.code)
  } catch {
    // Corrupt or unreadable storage just means there is no invite to restore.
    return ''
  }
}

export function inviteFromLocation(): string {
  return parseJoinPayload(window.location.href)
}

/** Save any invite in the URL, strip it from the address bar, and return the pending one. */
export function capturePendingInvite(): string {
  const fromUrl = inviteFromLocation()
  if (!fromUrl) return loadPendingInvite()
  rememberPendingInvite(fromUrl)
  // Strip it so a refresh after joining does not look like a new join.
  const url = new URL(window.location.href)
  url.searchParams.delete('join')
  if (/^\/join\/[^/]+\/?$/i.test(url.pathname)) url.pathname = '/'
  window.history.replaceState({}, '', `${url.pathname}${url.search}${url.hash}`)
  return fromUrl
}

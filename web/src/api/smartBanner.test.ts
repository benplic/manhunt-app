import { beforeEach, describe, expect, it } from 'vitest'
import { smartBannerSource } from '../../vite.smartBanner'
import { rememberPendingInvite } from '../game/pendingInvite'

function run(path: string): string | null {
  window.history.replaceState({}, '', path)
  new Function(smartBannerSource('1234567890')!)()
  return document.head.querySelector('meta[name="apple-itunes-app"]')?.getAttribute('content') ?? null
}

beforeEach(() => {
  document.head.innerHTML = ''
  localStorage.clear()
})

describe('Smart App Banner script', () => {
  it('needs a numeric id', () => {
    expect(smartBannerSource(undefined)).toBeNull()
    expect(smartBannerSource("1'; alert(1)")).toBeNull()
  })

  it('passes the invite code', () => {
    expect(run('/join/park42')).toBe('app-id=1234567890, app-argument=manhunt://join/PARK42')
  })

  it('reuses a remembered invite and drops invalid input', () => {
    expect(run('/join/x,app-id=1')).toBe('app-id=1234567890')
    document.head.innerHTML = ''
    rememberPendingInvite('C2TX8B')
    expect(run('/')).toBe('app-id=1234567890, app-argument=manhunt://join/C2TX8B')
  })
})

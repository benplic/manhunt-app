import { beforeEach, describe, expect, it } from 'vitest'
import {
  capturePendingInvite,
  clearPendingInvite,
  loadPendingInvite,
  PENDING_INVITE_TTL_MS,
  rememberPendingInvite,
} from './pendingInvite'

beforeEach(() => {
  localStorage.clear()
  window.history.replaceState({}, '', '/')
})

describe('pending invite', () => {
  it('captures a path invite and removes it from the address bar', () => {
    window.history.replaceState({}, '', '/join/c2tx8b')
    expect(capturePendingInvite()).toBe('C2TX8B')
    expect(window.location.pathname).toBe('/')
    expect(capturePendingInvite()).toBe('C2TX8B')
  })

  it('captures a query invite and keeps unrelated params', () => {
    window.history.replaceState({}, '', '/?join=PARK42&x=1#top')
    expect(capturePendingInvite()).toBe('PARK42')
    expect(window.location.search).toBe('?x=1')
    expect(window.location.hash).toBe('#top')
  })

  it('ignores invalid invites', () => {
    window.history.replaceState({}, '', '/join/0O')
    expect(capturePendingInvite()).toBe('')
    rememberPendingInvite('nope')
    expect(loadPendingInvite()).toBe('')
  })

  it('expires and clears', () => {
    rememberPendingInvite('PARK42', 1_000)
    expect(loadPendingInvite(1_000 + PENDING_INVITE_TTL_MS)).toBe('PARK42')
    expect(loadPendingInvite(1_001 + PENDING_INVITE_TTL_MS)).toBe('')
    rememberPendingInvite('PARK42')
    clearPendingInvite()
    expect(loadPendingInvite()).toBe('')
  })

  it('survives corrupt storage', () => {
    rememberPendingInvite('PARK42')
    localStorage.setItem(localStorage.key(0)!, '{oops')
    expect(loadPendingInvite()).toBe('')
  })
})

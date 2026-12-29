import { StrictMode } from 'react'
import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import App from './App'
import { loadPendingInvite } from './game/pendingInvite'

vi.mock('./screens/Lobby', () => ({ Lobby: () => <p>In the lobby</p> }))
vi.mock('./api/ws', () => ({ GameSocket: class { connect() {} disconnect() {} }, wsUrlForGame: () => 'ws://x' }))

const joined: string[] = []

beforeEach(() => {
  localStorage.clear()
  sessionStorage.clear()
  joined.length = 0
  vi.stubEnv('DEV', false)
  vi.stubEnv('VITE_APPLE_CLIENT_ID', 'app.tagup.web')
  window.AppleID = { auth: { init: () => undefined, signIn: async () => ({ authorization: { id_token: 'idtok' } }) } }
  vi.stubGlobal('fetch', async (input: string, init?: RequestInit) => {
    const path = new URL(String(input)).pathname
    let body: unknown = {}
    if (path === '/v1/auth/apple') {
      body = { access_token: 'tok', refresh_token: 'ref', expires_at: '2099-01-01', user: { id: 'u1', display_name: 'Casey' } }
    } else if (path === '/v1/games/join') {
      joined.push(JSON.parse(String(init?.body)).join_code)
      body = { id: 'g1' }
    } else if (path === '/v1/games/g1') {
      body = { game_id: 'g1', join_code: 'PARK42', phase: 'lobby', players: [] }
    }
    return new Response(JSON.stringify(body), { status: 200, headers: { 'Content-Type': 'application/json' } })
  })
  window.history.replaceState({}, '', '/join/PARK42')
})

afterEach(() => {
  vi.unstubAllEnvs()
  vi.unstubAllGlobals()
  delete window.AppleID
})

async function signIn() {
  await userEvent.type(screen.getByLabelText(/display name/i), 'Casey')
  await userEvent.type(screen.getByLabelText(/^age$/i), '18')
  await userEvent.click(screen.getByRole('button', { name: /sign in with apple/i }))
}

it('carries an invite through a reload and Apple sign-in into the lobby', async () => {
  render(<StrictMode><App /></StrictMode>).unmount()
  render(<StrictMode><App /></StrictMode>)
  await signIn()
  expect(await screen.findByLabelText(/join code/i)).toHaveValue('PARK42')
  await userEvent.click(screen.getByRole('button', { name: /^join$/i }))
  expect(await screen.findByText('In the lobby')).toBeInTheDocument()
  expect(joined).toEqual(['PARK42'])
  expect(loadPendingInvite()).toBe('')
})

it('forgets the invite on sign-out', async () => {
  render(<App />)
  await signIn()
  await userEvent.click(await screen.findByRole('button', { name: /sign out/i }))
  expect(await screen.findByRole('button', { name: /sign in with apple/i })).toBeInTheDocument()
  expect(screen.queryByText('PARK42')).not.toBeInTheDocument()
  expect(loadPendingInvite()).toBe('')
})

import { render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { SignIn } from './SignIn'

const signInDev = vi.fn()
const signInApple = vi.fn()

vi.mock('../api/auth', () => ({
  signInDev: (...args: unknown[]) => signInDev(...args),
  signInApple: (...args: unknown[]) => signInApple(...args),
  TooYoungError: class TooYoungError extends Error {
    constructor() {
      super('TagSprint is not available for people under 13.')
      this.name = 'TooYoungError'
    }
  },
}))

describe('SignIn screen', () => {
  beforeEach(() => {
    signInDev.mockReset()
    localStorage.clear()
  })

  it('shows privacy and support links', () => {
    render(<SignIn onSignedIn={() => undefined} />)
    const privacy = screen.getByRole('link', { name: /privacy/i })
    expect(privacy).toHaveAttribute('href', 'https://benplic.github.io/manhunt-app/')
    const terms = screen.getByRole('link', { name: /terms/i })
    expect(terms).toHaveAttribute('href', 'https://benplic.github.io/manhunt-app/terms/')
    const support = screen.getByRole('link', { name: /support/i })
    expect(support).toHaveAttribute('href', 'mailto:support@manhunt.pivotlattice.app')
  })

  it('calls signInDev and onSignedIn on Play', async () => {
    const user = userEvent.setup()
    const onSignedIn = vi.fn()
    signInDev.mockResolvedValue({
      access_token: 'tok',
      expires_at: '2099-01-01T00:00:00+00:00',
      user: { id: 'u1', display_name: 'Casey', avatar_url: null },
      refresh_token: 'ref',
    })

    render(<SignIn onSignedIn={onSignedIn} />)
    await user.type(screen.getByLabelText(/display name/i), 'Casey')
    await user.type(screen.getByLabelText(/^age$/i), '18')
    await user.type(screen.getByLabelText(/home key/i), 'party-secret')
    await user.click(screen.getByRole('button', { name: /play/i }))

    await waitFor(() => {
      expect(signInDev).toHaveBeenCalledWith({
        displayName: 'Casey',
        age: 18,
        homeKey: 'party-secret',
      })
      expect(onSignedIn).toHaveBeenCalled()
    })
  })

  it('shows an error when age is under 13', async () => {
    const user = userEvent.setup()
    render(<SignIn onSignedIn={() => undefined} />)
    await user.type(screen.getByLabelText(/display name/i), 'Kid')
    await user.type(screen.getByLabelText(/^age$/i), '12')
    await user.type(screen.getByLabelText(/home key/i), 'party-secret')
    await user.click(screen.getByRole('button', { name: /play/i }))

    expect(await screen.findByText(/under 13/i)).toBeInTheDocument()
    expect(signInDev).not.toHaveBeenCalled()
  })
})

describe('SignIn screen in production', () => {
  const init = vi.fn()
  const appleSignIn = vi.fn()

  beforeEach(() => {
    vi.stubEnv('DEV', false)
    vi.stubEnv('VITE_APPLE_CLIENT_ID', 'app.tagup.web')
    vi.stubEnv('VITE_APP_STORE_ID', '')
    init.mockReset()
    appleSignIn.mockReset()
    signInApple.mockReset()
    window.AppleID = { auth: { init, signIn: appleSignIn } }
  })

  afterEach(() => {
    vi.unstubAllEnvs()
    vi.restoreAllMocks()
    delete window.AppleID
  })

  async function fillAndSubmit(user: ReturnType<typeof userEvent.setup>) {
    await user.type(screen.getByLabelText(/display name/i), 'Casey')
    await user.type(screen.getByLabelText(/^age$/i), '18')
    await user.click(screen.getByRole('button', { name: /sign in with apple/i }))
  }

  it('signs in with Apple only and shows the waiting invite', async () => {
    const user = userEvent.setup()
    const onSignedIn = vi.fn()
    appleSignIn.mockResolvedValue({ authorization: { id_token: 'idtok' } })
    signInApple.mockResolvedValue({})
    render(<SignIn inviteCode="PARK42" onSignedIn={onSignedIn} />)
    expect(screen.queryByLabelText(/home key/i)).not.toBeInTheDocument()
    expect(screen.getByText('PARK42')).toBeInTheDocument()
    await fillAndSubmit(user)
    await waitFor(() => expect(onSignedIn).toHaveBeenCalled())
    expect(init).toHaveBeenCalledWith(
      expect.objectContaining({
        clientId: 'app.tagup.web',
        redirectURI: `${window.location.origin}/auth/callback`,
        usePopup: true,
      }),
    )
    const sent = signInApple.mock.calls[0][0]
    expect(sent).toMatchObject({ identityToken: 'idtok', displayName: 'Casey', age: 18 })
    expect(sent.nonce).not.toBe(init.mock.calls[0][0].nonce)
  })

  it('stays quiet when the popup is closed and uses a fresh nonce next time', async () => {
    const user = userEvent.setup()
    appleSignIn.mockRejectedValue({ error: 'popup_closed_by_user' })
    render(<SignIn onSignedIn={() => undefined} />)
    await fillAndSubmit(user)
    await user.click(await screen.findByRole('button', { name: /sign in with apple/i }))
    await waitFor(() => expect(init).toHaveBeenCalledTimes(2))
    expect(screen.queryByRole('alert')).not.toBeInTheDocument()
    expect(init.mock.calls[1][0].nonce).not.toBe(init.mock.calls[0][0].nonce)
  })

  it('reports other Apple failures', async () => {
    const user = userEvent.setup()
    appleSignIn.mockRejectedValue({ error: 'popup_blocked_by_browser' })
    render(<SignIn onSignedIn={() => undefined} />)
    await fillAndSubmit(user)
    expect(await screen.findByRole('alert')).toHaveTextContent(/pop-ups/i)
  })

  it('explains the app handoff off iOS', () => {
    vi.stubEnv('VITE_APPLE_CLIENT_ID', '')
    render(<SignIn inviteCode="PARK42" onSignedIn={() => undefined} />)
    expect(screen.queryByRole('link', { name: /open in tagsprint/i })).not.toBeInTheDocument()
    expect(screen.getByText(/enter this code/i)).toBeInTheDocument()
  })

  it('hands players to the app until web sign-in is configured', () => {
    vi.stubEnv('VITE_APPLE_CLIENT_ID', '')
    vi.stubEnv('VITE_APP_STORE_ID', '1234567890')
    vi.spyOn(navigator, 'userAgent', 'get').mockReturnValue('Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X)')
    render(<SignIn inviteCode="PARK42" onSignedIn={() => undefined} />)
    expect(screen.queryByRole('button', { name: /sign in with apple/i })).not.toBeInTheDocument()
    expect(screen.getByText('PARK42')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: /open in tagsprint/i })).toHaveAttribute('href', 'manhunt://join/PARK42')
    expect(screen.getByRole('link', { name: /app store/i })).toHaveAttribute('href', 'https://apps.apple.com/app/id1234567890')
  })
})

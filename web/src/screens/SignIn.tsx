import { useEffect, useRef, useState } from 'react'
import type { FormEvent } from 'react'
import { makeAppleNoncePair } from '../api/appleNonce'
import { signInApple, signInDev, TooYoungError } from '../api/auth'
import { appOpenUrl, appleClientId, appStoreId, appStoreUrl, canOpenApp, webSignInAvailable } from '../api/appInstall'
import { ApiError } from '../api/client'
import { PRIVACY_URL, SUPPORT_EMAIL, TERMS_URL } from '../api/legal'
import { isUserLabelAllowed } from '../api/userLabelRules'
import { loadHomeKey } from '../auth/storage'
import './SignIn.css'

type Props = {
  onSignedIn: () => void
  /** Code from an invite link, restored on Home after sign-in. */
  inviteCode?: string
}

type NoncePair = { raw: string; hashed: string }

type AppleAuthResponse = {
  authorization?: { id_token?: string }
}

declare global {
  interface Window {
    AppleID?: {
      auth: {
        init: (config: {
          clientId: string
          scope?: string
          redirectURI: string
          usePopup: boolean
          nonce?: string
        }) => void
        signIn: () => Promise<AppleAuthResponse>
      }
    }
  }
}

/**
 * Must match the Return URL on the Apple Services ID exactly. An explicit path
 * avoids the trailing-slash mismatch a bare origin invites. The popup flow
 * answers through postMessage, so nothing handles this path server-side.
 */
const APPLE_CALLBACK_PATH = '/auth/callback'

/** Apple JS rejects with a plain `{ error: 'popup_closed_by_user' }` object. */
function appleErrorCode(err: unknown): string {
  if (err && typeof err === 'object' && 'error' in err) return String(err.error)
  return ''
}

export function SignIn({ onSignedIn, inviteCode = '' }: Props) {
  const [displayName, setDisplayName] = useState('')
  const [age, setAge] = useState('')
  const [homeKey, setHomeKey] = useState(() => loadHomeKey() ?? '')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const showHomeKey = import.meta.env.DEV
  const clientId = appleClientId()
  const nonceRef = useRef<NoncePair | null>(null)

  // Prepared ahead of the tap: awaiting before signIn() lets Safari block the popup.
  function prepareNonce() {
    nonceRef.current = null
    makeAppleNoncePair().then(
      (pair) => {
        nonceRef.current = pair
      },
      (err: unknown) => console.warn('Could not prepare the sign-in nonce', err),
    )
  }

  useEffect(() => {
    if (clientId && !showHomeKey) prepareNonce()
  }, [clientId, showHomeKey])

  function parsedAge(): number | null {
    const ageYears = Number.parseInt(age, 10)
    if (!Number.isFinite(ageYears)) {
      setError('Enter your age as a number.')
      return null
    }
    if (ageYears < 13) {
      setError('TagSprint is not available for people under 13.')
      return null
    }
    if (ageYears > 120) {
      setError('Enter your age as a number.')
      return null
    }
    if (!displayName.trim()) {
      setError('Enter a display name.')
      return null
    }
    if (!isUserLabelAllowed(displayName)) {
      setError('That display name is not allowed.')
      return null
    }
    return ageYears
  }

  async function onSubmit(event: FormEvent) {
    event.preventDefault()
    if (!showHomeKey) {
      // Pressing Enter submits the form; production has no home-key sign-in.
      if (!busy) void onApple()
      return
    }
    setError(null)
    const ageYears = parsedAge()
    if (ageYears === null) return
    if (!homeKey.trim()) {
      setError('Enter the home key.')
      return
    }

    setBusy(true)
    try {
      await signInDev({
        displayName: displayName.trim(),
        age: ageYears,
        homeKey: homeKey.trim(),
      })
      onSignedIn()
    } catch (err) {
      if (err instanceof TooYoungError) {
        setError(err.message)
      } else if (err instanceof ApiError) {
        setError(err.message)
      } else {
        setError('Could not reach the hunt server.')
      }
    } finally {
      setBusy(false)
    }
  }

  async function onApple() {
    setError(null)
    const ageYears = parsedAge()
    if (ageYears === null) return
    const appleAuth = window.AppleID?.auth
    if (!appleAuth) {
      setError('Sign in with Apple could not load. Check your connection and reload.')
      return
    }
    setBusy(true)
    try {
      const { raw: rawNonce, hashed: hashedNonce } = nonceRef.current ?? (await makeAppleNoncePair())
      // Each nonce is used once. No scope: the player typed a name here and
      // the server needs neither their Apple name nor email.
      prepareNonce()
      appleAuth.init({
        clientId,
        redirectURI: `${window.location.origin}${APPLE_CALLBACK_PATH}`,
        usePopup: true,
        nonce: hashedNonce,
      })
      const result = await appleAuth.signIn()
      const token = result.authorization?.id_token
      if (!token) {
        setError('Sign in with Apple did not return a token.')
        return
      }
      await signInApple({
        identityToken: token,
        displayName: displayName.trim(),
        age: ageYears,
        nonce: rawNonce,
      })
      onSignedIn()
    } catch (err) {
      if (err instanceof TooYoungError) {
        setError(err.message)
      } else if (err instanceof ApiError) {
        setError(err.message)
      } else if (appleErrorCode(err) === 'popup_blocked_by_browser') {
        setError('Allow pop-ups for this site, then try again.')
      } else if (!['popup_closed_by_user', 'user_cancelled_authorize'].includes(appleErrorCode(err))) {
        console.warn('Sign in with Apple failed', err)
        setError('Sign in with Apple failed. Try again.')
      } // Closing or cancelling the popup is not an error.
    } finally {
      setBusy(false)
    }
  }

  const footer = (
    <p className="footer-links">
      <a href={PRIVACY_URL} target="_blank" rel="noreferrer">
        Privacy policy
      </a>
      {' · '}
      <a href={TERMS_URL} target="_blank" rel="noreferrer">
        Terms of use
      </a>
      {' · '}
      <a href={`mailto:${SUPPORT_EMAIL}`}>Support</a>
    </p>
  )

  if (!webSignInAvailable()) {
    // Public web sign-in stays off until a Services ID is configured.
    const storeId = appStoreId()
    return (
      <main className="sign-in">
        <h1>TagSprint</h1>
        <p className="lede">
          {inviteCode
            ? 'You have an invite. Open the TagSprint iPhone app and enter this code to join.'
            : 'Play TagSprint in the iPhone app. Browser play is not available yet.'}
        </p>
        {inviteCode ? <p className="invite-code">{inviteCode}</p> : null}
        <div className="app-links">
          {canOpenApp() ? <a href={appOpenUrl(inviteCode)}>Open in TagSprint</a> : null}
          {storeId ? (
            <a className="secondary" href={appStoreUrl(storeId)}>
              Get it on the App Store
            </a>
          ) : null}
        </div>
        {footer}
      </main>
    )
  }

  return (
    <main className="sign-in">
      <h1>TagSprint</h1>
      <p className="lede">
        {showHomeKey
          ? 'Play with friends in the browser. Home-key sign-in is for development hosts only.'
          : 'Play with friends in the browser. Sign in with Apple.'}
      </p>
      {inviteCode ? (
        <p className="invite-note">
          Sign in to join game <strong>{inviteCode}</strong>.
        </p>
      ) : null}
      <form onSubmit={onSubmit}>
        <label>
          Display name
          <input
            name="displayName"
            autoComplete="nickname"
            value={displayName}
            onChange={(e) => setDisplayName(e.target.value)}
            maxLength={40}
            required
          />
        </label>
        <label>
          Age
          <input
            name="age"
            inputMode="numeric"
            value={age}
            onChange={(e) => setAge(e.target.value)}
            required
          />
        </label>
        {showHomeKey ? (
          <label>
            Home key
            <input
              name="homeKey"
              type="password"
              autoComplete="off"
              value={homeKey}
              onChange={(e) => setHomeKey(e.target.value)}
              required
            />
          </label>
        ) : null}
        {error ? <p className="error" role="alert">{error}</p> : null}
        {showHomeKey ? (
          <button type="submit" disabled={busy}>
            {busy ? 'Signing in…' : 'Play'}
          </button>
        ) : (
          <button type="button" disabled={busy} onClick={() => void onApple()}>
            {busy ? 'Signing in…' : 'Sign in with Apple'}
          </button>
        )}
      </form>
      {footer}
    </main>
  )
}

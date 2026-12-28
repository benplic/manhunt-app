import { useState } from 'react'
import type { FormEvent } from 'react'
import { makeAppleNoncePair } from '../api/appleNonce'
import { signInApple, signInDev, TooYoungError } from '../api/auth'
import { ApiError } from '../api/client'
import { PRIVACY_URL, SUPPORT_EMAIL, TERMS_URL } from '../api/legal'
import { isUserLabelAllowed } from '../api/userLabelRules'
import { loadHomeKey } from '../auth/storage'
import './SignIn.css'

type Props = {
  onSignedIn: () => void
}

type AppleAuthResponse = {
  authorization?: { id_token?: string }
}

declare global {
  interface Window {
    AppleID?: {
      auth: {
        init: (config: {
          clientId: string
          scope: string
          redirectURI: string
          usePopup: boolean
          nonce?: string
        }) => void
        signIn: () => Promise<AppleAuthResponse>
      }
    }
  }
}

function appleClientId(): string {
  return (import.meta.env.VITE_APPLE_CLIENT_ID as string | undefined)?.trim() ?? ''
}

export function SignIn({ onSignedIn }: Props) {
  const [displayName, setDisplayName] = useState('')
  const [age, setAge] = useState('')
  const [homeKey, setHomeKey] = useState(() => loadHomeKey() ?? '')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const showHomeKey = import.meta.env.DEV
  const clientId = appleClientId()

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
    if (!clientId) {
      setError('Sign in with Apple is not configured for this web build.')
      return
    }
    if (!window.AppleID?.auth) {
      setError('Sign in with Apple could not load.')
      return
    }
    setBusy(true)
    try {
      const { raw: rawNonce, hashed: hashedNonce } = await makeAppleNoncePair()
      window.AppleID.auth.init({
        clientId,
        scope: 'name',
        redirectURI: window.location.origin,
        usePopup: true,
        nonce: hashedNonce,
      })
      const result = await window.AppleID.auth.signIn()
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
      } else {
        setError('Sign in with Apple failed.')
      }
    } finally {
      setBusy(false)
    }
  }

  return (
    <main className="sign-in">
      <h1>TagSprint</h1>
      <p className="lede">
        {showHomeKey
          ? 'Play with friends in the browser. Home-key sign-in is for development hosts only.'
          : 'Play with friends in the browser. Sign in with Apple.'}
      </p>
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
    </main>
  )
}

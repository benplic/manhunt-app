import { useEffect, useState } from 'react'
import type { FormEvent } from 'react'
import { ApiError } from '../api/client'
import { createGame, DEFAULT_ARENA_RADIUS_M, joinGame } from '../api/games'
import { sanitizeJoinCode } from '../api/joinCode'
import { SessionExpiredError, withAuthRetry } from '../api/session'
import type { PlayerView } from '../api/types'
import { clearSession, loadSession } from '../auth/storage'
import { arenaRadiusError, MAX_ARENA_RADIUS_M, MIN_ARENA_RADIUS_M } from '../geo/arenaRadius'
import {
  CLASSIC_BLURB,
  CLASSIC_TITLE,
  INCOGNITO_BLURB,
  INCOGNITO_IPHONE_REQUIRED,
  INCOGNITO_TITLE,
  SHORT_TERM_TITLE,
} from '../game/homeCopy'
import { capturePendingInvite, inviteFromLocation, loadPendingInvite } from '../game/pendingInvite'
import { Account } from './Account'
import { JoinScan } from './JoinScan'
import './Home.css'

type Props = {
  onSignedOut: () => void
  onEnteredGame: (view: PlayerView) => void
  /** Shown after a failed or cancelled rejoin (closed hunt, etc.). */
  bannerNote?: string | null
  onClearBanner?: () => void
  /** Sign out and keep this code for after sign-in. Falls back to `onSignedOut`. */
  onReauthenticate?: (joinCode: string) => void
}

function readGps(): Promise<{ lat: number; lon: number }> {
  return new Promise((resolve, reject) => {
    if (!navigator.geolocation) {
      reject(new Error('Geolocation is not available in this browser.'))
      return
    }
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        resolve({ lat: pos.coords.latitude, lon: pos.coords.longitude })
      },
      () => {
        reject(new Error('Location permission is required to create a game.'))
      },
      // maximumAge: 0 forces a fresh fix so the circle lands on the host now.
      { enableHighAccuracy: true, timeout: 15000, maximumAge: 0 },
    )
  })
}

export function Home({ onSignedOut, onEnteredGame, bannerNote = null, onClearBanner, onReauthenticate }: Props) {
  const session = loadSession()
  const [invite] = useState(() => inviteFromLocation() || loadPendingInvite())
  const [joinCode, setJoinCode] = useState(invite)
  const [radiusM, setRadiusM] = useState(DEFAULT_ARENA_RADIUS_M)
  const radiusError = arenaRadiusError(radiusM)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [scanning, setScanning] = useState(false)
  const [accountOpen, setAccountOpen] = useState(false)
  const alert = error ?? bannerNote

  useEffect(() => {
    capturePendingInvite()
  }, [])

  function leaveForSignIn(retryCode: string) {
    if (onReauthenticate && retryCode.length === 6) {
      onReauthenticate(retryCode)
    } else {
      onSignedOut()
    }
  }

  function handleAuthFailure(err: unknown, retryCode = ''): boolean {
    if (err instanceof SessionExpiredError) {
      leaveForSignIn(retryCode)
      return true
    }
    return false
  }

  async function onCreate() {
    setError(null)
    if (!session) {
      onSignedOut()
      return
    }
    setBusy(true)
    try {
      const { lat, lon } = await readGps()
      const view = await withAuthRetry((token) =>
        createGame({ token, lat, lon, radiusM }),
      )
      onEnteredGame(view)
    } catch (err) {
      if (handleAuthFailure(err)) {
        return
      }
      setError(err instanceof ApiError ? err.message : (err as Error).message)
    } finally {
      setBusy(false)
    }
  }

  async function joinWithCode(codeRaw: string) {
    setError(null)
    const code = sanitizeJoinCode(codeRaw)
    if (!session) {
      leaveForSignIn(code)
      return
    }
    if (code.length !== 6) {
      setError('Join codes are 6 characters.')
      return
    }
    setBusy(true)
    try {
      const view = await withAuthRetry((token) => joinGame({ token, joinCode: code }))
      onEnteredGame(view)
    } catch (err) {
      if (handleAuthFailure(err, code)) {
        return
      }
      setError(err instanceof ApiError ? err.message : (err as Error).message)
    } finally {
      setBusy(false)
    }
  }

  async function onJoin(event: FormEvent) {
    event.preventDefault()
    await joinWithCode(joinCode)
  }

  function signOut() {
    clearSession()
    onSignedOut()
  }

  if (accountOpen) {
    return (
      <Account onClose={() => setAccountOpen(false)} onSignedOut={onSignedOut} />
    )
  }

  if (scanning) {
    return (
      <JoinScan
        onClose={() => setScanning(false)}
        onCode={(code) => {
          setScanning(false)
          setJoinCode(code)
          void joinWithCode(code)
        }}
      />
    )
  }

  const joinAndAlert = (
    <>
      <section>
        <h2>Join</h2>
        <form onSubmit={(e) => void onJoin(e)}>
          <label>
            Join code
            <input
              name="joinCode"
              value={joinCode}
              onChange={(e) => setJoinCode(sanitizeJoinCode(e.target.value))}
              autoCapitalize="characters"
              maxLength={6}
              required
            />
          </label>
          <button type="submit" disabled={busy}>
            Join
          </button>
        </form>
        <button type="button" className="secondary" disabled={busy} onClick={() => setScanning(true)}>
          Scan join QR
        </button>
      </section>

      {alert ? (
        <p className="error" role="alert">
          {alert}
          {bannerNote && !error && onClearBanner ? (
            <>
              {' '}
              <button type="button" className="linkish" onClick={onClearBanner}>
                Dismiss
              </button>
            </>
          ) : null}
        </p>
      ) : null}
    </>
  )

  return (
    <main className="home">
      <header>
        <h1>TagSprint</h1>
        <p>Signed in as {session?.displayName ?? 'player'}</p>
        <div className="home-actions">
          <button type="button" className="secondary" onClick={() => setAccountOpen(true)}>
            Account
          </button>
        </div>
      </header>

      {/* An opened invite puts the filled join form, and its errors, first. */}
      {invite ? joinAndAlert : null}

      <section>
        <h2>Create</h2>
        <p className="hint">
          {CLASSIC_TITLE} — {CLASSIC_BLURB} QR tag on this browser; create always uses the classic
          preset.
        </p>
        <label>
          Play circle radius (m)
          <input
            type="number"
            min={MIN_ARENA_RADIUS_M}
            max={MAX_ARENA_RADIUS_M}
            step={50}
            value={radiusM}
            onChange={(e) => setRadiusM(Number(e.target.value))}
            aria-invalid={radiusError !== null}
          />
        </label>
        <p className="hint">
          Centers a {radiusM} m circle on your GPS. You can change it again in the lobby.
        </p>
        {radiusError ? (
          <p className="error" role="alert">
            {radiusError}
          </p>
        ) : null}
        <button
          type="button"
          onClick={() => void onCreate()}
          disabled={busy || radiusError !== null}
        >
          Create Classic game
        </button>
      </section>

      <section aria-label={SHORT_TERM_TITLE}>
        <h2>{SHORT_TERM_TITLE}</h2>
        <article className="mode-card mode-card--gate">
          <h3>{INCOGNITO_TITLE}</h3>
          <p className="hint">{INCOGNITO_BLURB}</p>
          <p className="mode-gate" role="note">
            {INCOGNITO_IPHONE_REQUIRED}
          </p>
        </article>
      </section>

      {invite ? null : joinAndAlert}

      <button type="button" className="linkish" onClick={signOut}>
        Sign out
      </button>
    </main>
  )
}

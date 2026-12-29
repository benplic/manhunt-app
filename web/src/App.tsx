import { useEffect, useReducer, useRef, useState } from 'react'
import { apiBaseUrl } from './api/config'
import { fetchGameView, leaveGame } from './api/games'
import { SessionExpiredError, withAuthRetry } from './api/session'
import type { PlayerView } from './api/types'
import { webSignInAvailable } from './api/appInstall'
import { GameSocket, wsUrlForGame } from './api/ws'
import { logoutRemote } from './api/auth'
import { clearSession, loadSession } from './auth/storage'
import { AppBanner } from './components/AppBanner'
import { capturePendingInvite, clearPendingInvite, loadPendingInvite, rememberPendingInvite } from './game/pendingInvite'
import { HuntErrorBoundary } from './game/HuntErrorBoundary'
import { TagAnnouncementOverlay } from './game/TagAnnouncementOverlay'
import { closedGameMessage, isClosedGameError } from './game/rejoin'
import { clearActiveGame, loadActiveGameId, rememberActiveGame } from './game/resume'
import {
  initialTagAnnouncementQueue,
  tagAnnouncementQueueReducer,
} from './game/tagAnnouncements'
import {
  ackSafetyDisclaimer,
  needsSafetyDisclaimer,
  SAFETY_DISCLAIMER_COPY,
} from './game/safetyDisclaimer'
import { Home } from './screens/Home'
import { LiveMap } from './screens/LiveMap'
import { Lobby } from './screens/Lobby'
import { Result } from './screens/Result'
import { SignIn } from './screens/SignIn'
import './App.css'

function isLobby(phase: string): boolean {
  return phase === 'lobby'
}

function isLive(phase: string): boolean {
  return phase === 'head_start' || phase === 'active' || phase === 'paused'
}

function App() {
  const [signedIn, setSignedIn] = useState(() => loadSession() !== null)
  // Captured on the first render so the invite outlives the sign-in screen.
  // Idempotent, so StrictMode's double call is safe.
  const [inviteCode, setInviteCode] = useState(capturePendingInvite)
  const [gameView, setGameView] = useState<PlayerView | null>(null)
  const [qrToken, setQrToken] = useState<string | null>(null)
  const [socketNote, setSocketNote] = useState<string | null>(null)
  const [homeNote, setHomeNote] = useState<string | null>(null)
  const [socketReady, setSocketReady] = useState(false)
  const [resuming, setResuming] = useState(false)
  const [tagAnnouncements, dispatchTagAnnouncement] = useReducer(
    tagAnnouncementQueueReducer,
    initialTagAnnouncementQueue,
  )
  const socketRef = useRef<GameSocket | null>(null)
  const gameViewRef = useRef<PlayerView | null>(null)
  /** Bumps when the player cancels rejoin so an in-flight fetch cannot land. */
  const rejoinEpochRef = useRef(0)
  const [safetyGateOpen, setSafetyGateOpen] = useState(false)

  function tearDownSocket() {
    socketRef.current?.disconnect()
    socketRef.current = null
    setSocketReady(false)
    setQrToken(null)
  }

  useEffect(() => {
    if (gameView && isLive(gameView.phase) && needsSafetyDisclaimer()) {
      setSafetyGateOpen(true)
    }
  }, [gameView?.game_id, gameView?.phase])

  function applyView(next: PlayerView) {
    rememberActiveGame(next.game_id)
    // A resumed game with another code leaves the invite waiting on Home.
    if (loadPendingInvite() === next.join_code) forgetInvite()
    setHomeNote(null)
    // Result only needs the last view; stop the socket as soon as the hunt ends.
    if (next.phase === 'ended') {
      tearDownSocket()
    }
    gameViewRef.current = next
    setGameView(next)
  }

  function forgetInvite() {
    clearPendingInvite()
    setInviteCode('')
  }

  function clearGame() {
    tearDownSocket()
    clearActiveGame()
    dispatchTagAnnouncement({ type: 'clear' })
    gameViewRef.current = null
    setGameView(null)
  }

  /** Explicit sign-out drops the invite; an expired session keeps it. */
  function signOut() {
    forgetInvite()
    endSession()
  }

  function reauthenticate(code: string) {
    rememberPendingInvite(code)
    endSession()
  }

  function endSession() {
    setInviteCode(loadPendingInvite())
    rejoinEpochRef.current += 1
    tearDownSocket()
    clearActiveGame()
    const current = loadSession()
    if (current) {
      void logoutRemote(current.accessToken, current.refreshToken)
    }
    clearSession()
    setSocketNote(null)
    setHomeNote(null)
    setResuming(false)
    dispatchTagAnnouncement({ type: 'clear' })
    gameViewRef.current = null
    setGameView(null)
    setSignedIn(false)
  }

  function cancelRejoin() {
    rejoinEpochRef.current += 1
    clearActiveGame()
    setResuming(false)
    setHomeNote('Rejoin cancelled.')
  }

  // Rejoin the open game after a refresh. Do not put `resuming` in the deps —
  // that cancelled the in-flight fetch and left a blank "Rejoining…" screen.
  useEffect(() => {
    if (!signedIn || gameView) {
      return
    }
    const gameId = loadActiveGameId()
    if (!gameId) {
      return
    }
    const epoch = rejoinEpochRef.current
    setResuming(true)
    setHomeNote(null)
    void withAuthRetry((token) => fetchGameView({ token, gameId }))
      .then((view) => {
        if (epoch !== rejoinEpochRef.current) {
          return
        }
        applyView(view)
      })
      .catch((err) => {
        if (epoch !== rejoinEpochRef.current) {
          return
        }
        clearActiveGame()
        if (err instanceof SessionExpiredError) {
          endSession()
          return
        }
        if (isClosedGameError(err)) {
          setHomeNote(closedGameMessage(err))
          return
        }
        setHomeNote(closedGameMessage(err))
      })
      .finally(() => {
        if (epoch === rejoinEpochRef.current) {
          setResuming(false)
        }
      })
  }, [signedIn, gameView])

  // One long-lived socket per game id. Phase changes (head_start → active) must
  // not tear down or flash the "Connecting…" shell — that looked like a black page.
  useEffect(() => {
    if (!gameView) {
      tearDownSocket()
      setSocketNote(null)
      return
    }
    if (gameView.phase === 'ended') {
      return
    }
    if (socketRef.current) {
      return
    }

    const socket = new GameSocket()
    socketRef.current = socket
    socket.onView = (next) => applyView(next)
    socket.onQr = (token) => setQrToken(token)
    socket.onEvent = (event) => {
      const current = gameViewRef.current
      if (!current || current.game_id !== gameView.game_id || !isLive(current.phase)) {
        return
      }
      dispatchTagAnnouncement({
        type: 'event',
        gameId: current.game_id,
        event,
      })
    }
    socket.onError = (err) => {
      // Too-fast GPS jumps are expected on the web; do not spam the banner.
      if (err.message.toLowerCase().includes('too fast')) {
        return
      }
      setSocketNote(err.message)
    }
    socket.onRemoved = () => {
      tearDownSocket()
      clearActiveGame()
      dispatchTagAnnouncement({ type: 'clear' })
      gameViewRef.current = null
      setGameView(null)
      setHomeNote('You were removed from this hunt.')
    }
    socket.connect({
      url: wsUrlForGame(apiBaseUrl(), gameView.game_id),
      getToken: () => loadSession()?.accessToken,
      lastSeq: socket.lastSeq,
    })
    setSocketReady(true)
  }, [gameView?.game_id])

  useEffect(() => {
    if (gameView) {
      gameViewRef.current = gameView
      dispatchTagAnnouncement({ type: 'switchGame', gameId: gameView.game_id })
    }
  }, [gameView?.game_id])

  const currentTagAnnouncement = tagAnnouncements.items[0] ?? null
  const currentTagAnnouncementSeq = currentTagAnnouncement?.seq
  const currentGameId = gameView?.game_id
  useEffect(() => {
    if (currentTagAnnouncementSeq === undefined) {
      return
    }
    const timer = window.setTimeout(() => {
      dispatchTagAnnouncement({ type: 'expire', seq: currentTagAnnouncementSeq })
    }, 2_000)
    return () => window.clearTimeout(timer)
  }, [currentTagAnnouncementSeq, currentGameId])

  async function leaveCurrentGame() {
    if (!gameView) {
      return
    }
    const gameId = gameView.game_id
    tearDownSocket()
    clearActiveGame()
    dispatchTagAnnouncement({ type: 'clear' })
    gameViewRef.current = null
    try {
      await withAuthRetry((token) => leaveGame({ token, gameId }))
    } catch (err) {
      if (err instanceof SessionExpiredError) {
        endSession()
        return
      }
      // Still leave the local UI if the server already closed the seat.
    }
    setGameView(null)
  }

  if (!signedIn) {
    return (
      <>
        {/* Without web sign-in the page below already offers the app. */}
        {webSignInAvailable() ? <AppBanner inviteCode={inviteCode} /> : null}
        <SignIn inviteCode={inviteCode} onSignedIn={() => setSignedIn(true)} />
      </>
    )
  }

  if (resuming && !gameView) {
    return (
      <main className="home">
        <p>Rejoining the hunt…</p>
        <button type="button" className="secondary" onClick={cancelRejoin}>
          Cancel rejoin
        </button>
      </main>
    )
  }

  if (gameView && isLobby(gameView.phase)) {
    return (
      <Lobby
        view={gameView}
        onView={applyView}
        onLeave={() => void leaveCurrentGame()}
        onSignedOut={signOut}
        socketNote={socketNote}
      />
    )
  }

  if (gameView && gameView.phase === 'ended') {
    return (
      <>
        <Result
          view={gameView}
          onDone={() => {
            clearGame()
          }}
          onRematch={(next) => {
            tearDownSocket()
            dispatchTagAnnouncement({ type: 'clear' })
            applyView(next)
          }}
          onSignedOut={signOut}
        />
        <TagAnnouncementOverlay announcement={currentTagAnnouncement} />
      </>
    )
  }

  if (gameView && isLive(gameView.phase)) {
    if (!socketReady || !socketRef.current) {
      return (
        <main className="home">
          <p>Connecting to the hunt…</p>
        </main>
      )
    }
    // Keep LiveMap mounted under the safety gate. Replacing it with a full-page
    // gate then remounting Leaflet after Continue left a black map on phones.
    return (
      <>
        <HuntErrorBoundary key={gameView.game_id} onLeave={() => void leaveCurrentGame()}>
          <LiveMap
            view={gameView}
            socket={socketRef.current}
            qrToken={qrToken}
            note={socketNote}
            onView={applyView}
            onLeave={() => void leaveCurrentGame()}
            onSignedOut={signOut}
            holdPresence={safetyGateOpen}
          />
          {safetyGateOpen ? (
            <div className="safety-gate" role="dialog" aria-modal="true" aria-labelledby="safety-gate-title">
              <div className="safety-gate__card">
                <h1 id="safety-gate-title">Play safely</h1>
                <p>{SAFETY_DISCLAIMER_COPY}</p>
                <button
                  type="button"
                  onClick={() => {
                    ackSafetyDisclaimer()
                    setSafetyGateOpen(false)
                    // Leaflet may have initialized under a covered frame; refresh size.
                    window.setTimeout(() => window.dispatchEvent(new Event('resize')), 0)
                  }}
                >
                  Continue
                </button>
              </div>
            </div>
          ) : null}
        </HuntErrorBoundary>
        <TagAnnouncementOverlay announcement={currentTagAnnouncement} />
      </>
    )
  }

  return (
    <>
      <AppBanner inviteCode={inviteCode} />
      <Home
        onSignedOut={signOut}
        onReauthenticate={reauthenticate}
        onEnteredGame={(view) => {
          forgetInvite()
          applyView(view)
        }}
        bannerNote={homeNote}
        onClearBanner={() => setHomeNote(null)}
      />
    </>
  )
}

export default App

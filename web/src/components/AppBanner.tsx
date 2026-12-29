import { useState } from 'react'
import { appBannerMode, appOpenUrl, appStoreId as configuredStoreId, appStoreUrl } from '../api/appInstall'
import './AppBanner.css'

const DISMISS_KEY = 'manhunt.appBannerDismissed'

type Props = {
  inviteCode: string
  /** Overrides for tests; the app uses the real browser and build config. */
  userAgent?: string
  appStoreId?: string
}

function wasDismissed(): boolean {
  try {
    return sessionStorage.getItem(DISMISS_KEY) === '1'
  } catch {
    return false // Storage blocked: just show the banner again.
  }
}

export function AppBanner({
  inviteCode,
  userAgent = navigator.userAgent,
  appStoreId = configuredStoreId(),
}: Props) {
  const [dismissed, setDismissed] = useState(wasDismissed)
  if (dismissed || appBannerMode(userAgent, navigator.maxTouchPoints, appStoreId) !== 'custom') {
    return null
  }

  function dismiss() {
    setDismissed(true)
    try {
      sessionStorage.setItem(DISMISS_KEY, '1')
    } catch {
      // Storage blocked: dismissal lasts until reload.
    }
  }

  return (
    <aside className="app-banner" aria-label="TagSprint iPhone app">
      <button type="button" className="app-banner__close" aria-label="Dismiss app banner" onClick={dismiss}>
        ×
      </button>
      <div className="app-banner__text">
        <strong>TagSprint</strong>
        <span>{appStoreId ? 'Play in the iPhone app' : 'Already have the iPhone app?'}</span>
      </div>
      {appStoreId ? (
        <a className="app-banner__action app-banner__action--secondary" href={appStoreUrl(appStoreId)}>
          Get
        </a>
      ) : null}
      <a className="app-banner__action" href={appOpenUrl(inviteCode)}>
        Open
      </a>
    </aside>
  )
}

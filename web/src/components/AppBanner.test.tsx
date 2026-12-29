import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, describe, expect, it } from 'vitest'
import { AppBanner } from './AppBanner'

const SAFARI =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1'
const CHROME_IOS =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/130.0 Mobile/15E148 Safari/604.1'
const ANDROID =
  'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Mobile Safari/537.36'
const DESKTOP_MAC = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/18.4 Safari/605.1.15'

beforeEach(() => sessionStorage.clear())

describe('AppBanner', () => {
  it('opens the app with the invite code', () => {
    render(<AppBanner inviteCode="PARK42" userAgent={SAFARI} appStoreId="" />)
    expect(screen.getByRole('link', { name: 'Open' })).toHaveAttribute('href', 'manhunt://join/PARK42')
    expect(screen.queryByRole('link', { name: 'Get' })).not.toBeInTheDocument()
  })

  it('offers Get and Open in iOS browsers without the native banner', () => {
    render(<AppBanner inviteCode="" userAgent={CHROME_IOS} appStoreId="1234567890" />)
    expect(screen.getByRole('link', { name: 'Open' })).toHaveAttribute('href', 'manhunt://open')
    expect(screen.getByRole('link', { name: 'Get' })).toHaveAttribute(
      'href',
      'https://apps.apple.com/app/id1234567890',
    )
  })

  it('defers to the native Smart App Banner in Safari when an id is set', () => {
    const { container } = render(<AppBanner inviteCode="" userAgent={SAFARI} appStoreId="1234567890" />)
    expect(container).toBeEmptyDOMElement()
  })

  it('stays hidden off iOS', () => {
    expect(render(<AppBanner inviteCode="" userAgent={ANDROID} appStoreId="" />).container).toBeEmptyDOMElement()
    expect(render(<AppBanner inviteCode="" userAgent={DESKTOP_MAC} appStoreId="" />).container).toBeEmptyDOMElement()
  })

  it('remembers dismissal for the session', async () => {
    const first = render(<AppBanner inviteCode="" userAgent={SAFARI} appStoreId="" />)
    await userEvent.click(screen.getByRole('button', { name: /dismiss/i }))
    expect(first.container).toBeEmptyDOMElement()
    first.unmount()
    expect(render(<AppBanner inviteCode="" userAgent={SAFARI} appStoreId="" />).container).toBeEmptyDOMElement()
  })
})

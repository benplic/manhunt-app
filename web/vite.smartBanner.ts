/**
 * Builds the blocking <head> script that adds Apple's Smart App Banner.
 * Safari reads the tag before load, so it cannot be deferred to React.
 * The app-argument carries only a validated code, never the raw URL.
 */
export const SMART_BANNER_SCRIPT = 'smart-banner.js'

export function smartBannerSource(rawId: string | undefined): string | null {
  const id = rawId?.trim() ?? ''
  if (!/^\d+$/.test(id)) return null
  return `(function () {
  var valid = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$/
  var url = new URL(location.href)
  var path = /^\\/join\\/([^/]+)\\/?$/i.exec(url.pathname)
  var code = (url.searchParams.get('join') || (path ? path[1] : '')).toUpperCase()
  if (!valid.test(code)) {
    try {
      var stored = JSON.parse(localStorage.getItem('manhunt.pendingInvite') || 'null')
      if (stored && Date.now() - stored.at <= 7200000) code = String(stored.code)
    } catch (e) {
      // Blocked or corrupt storage: show the banner without a code.
    }
  }
  var meta = document.createElement('meta')
  meta.name = 'apple-itunes-app'
  meta.content = 'app-id=${id}' + (valid.test(code) ? ', app-argument=manhunt://join/' + code : '')
  document.head.appendChild(meta)
})()
`
}

# TagSprint Privacy Policy

*Effective date: 2026-12-27. Last updated: 2026-12-27.*

## Who we are

**TagSprint** is a location-based outdoor game published by **PivotLattice LLC**. This policy describes what we collect, how we use it, and your choices. Questions: **support@manhunt.pivotlattice.app**. Support page: https://benplic.github.io/manhunt-app/support/.

## Data we collect

- **Display name** — stored on your account and shown to other players in your games. You can change it when you sign in again (subject to our name rules).
- **Age** — self-reported at sign-in to enforce a minimum age of **13**. On iOS, when the App Store shares an age category through Declared Age Range, we use that category to refuse under-13 play. We do not keep the store age category after that check. Typed age is stored on your device for session convenience; not persisted as a separate server field for Apple accounts after creation.
- **Sign in with Apple** — when you use it, we receive an Apple identity token; we store Apple’s subject identifier to recognize your account. We do not receive your Apple password. We do not request your Apple email address.
- **Precise location** — while a hunt is open, to enforce the play area, safe zones, tags, and safety features. Sent to our API and shared with other players in that game under the rules. Location stays active for that hunt on iOS, including when the phone is locked (When In Use only; we do not request Always).
- **Device battery level (optional)** — may be sent with location updates on iOS to help detect low-power conditions during outdoor play.
- **Installation identifier** — stable per-install id for dev/home sign-in sessions.
- **Ultra Wideband session data (Incognito)** — on supported hardware, a short-lived proximity handshake token for pulse tags; not stored long-term beyond normal gameplay logs.
- **Account metadata** — user id, display name, auth subject, refresh tokens, optional push device token, arenas, rule presets, and game membership.
- **Map tiles** — the web client loads **OpenStreetMap** raster tiles from `tile.openstreetmap.org` when you view the live map (standard HTTP requests to OSM’s tile servers; see OSM’s privacy policy for those requests).
- **App / OS version** — the iOS client may send platform, app version, and OS version on the live-game connection. Those values may also appear in server logs or support correspondence when you contact us.

We do not use advertising SDKs, cross-app tracking, or third-party analytics SDKs in the shipped clients.

## Age 13+

TagSprint is intended for users **13 and older**. Sign-in is blocked when age is under 13. The App Store listing is offered in the United States, including Texas. Contact **support@manhunt.pivotlattice.app** if you believe a child under 13 created an account.

## How location is shared

During an open hunt, players in the same game see positions and gameplay state per that hunt’s rules. Leaving or ending a hunt stops live coordinate broadcast. Outdoor play is at your own risk; safety alerts depend on connectivity and GPS.

You can **report** players by email, **block** players on your device, and **delete your account** from the app.

## Retention

- Encrypted location trail inputs default to a **7-day** rolling maximum (`MANHUNT_TRAIL_RETENTION_DAYS`).
- Account data remains until you delete your account or we no longer need it to operate the service.
- Support emails may be kept longer to investigate abuse.

## Your controls

- **Delete account** — Home → Account → Delete account (`DELETE /v1/me`), or email support.
- **Push** — iOS Settings → Notifications → TagSprint.
- **Block / report** — lobby or live menus; unblock under Account.

## Infrastructure

Public production API runs on **Microsoft Azure** (Container Apps and PostgreSQL Flexible Server). Static web client may be hosted on **Cloudflare Pages**. This policy may be published via **GitHub Pages**. Optional push uses **Apple Push Notification service (APNs)**.

We do not sell your personal data.

## Security

HTTPS in production. Session and gameplay secrets are stored in Azure Key Vault for cloud deploys. You are responsible for keeping your device secure.

## Changes

We may update this policy; the effective date above will change when we do.

## Contact

**support@manhunt.pivotlattice.app**

Support page: https://benplic.github.io/manhunt-app/support/

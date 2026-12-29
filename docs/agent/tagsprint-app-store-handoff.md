# TagSprint App Store MVP — human checklist

Repo work for the MVP plan is done when server/web/iOS tests pass locally. You still need to:

1. **Apple Developer (PivotLattice LLC, team `4WD39F62FH`)** — Register App ID **`app.tagup.ios`**, enable **Sign in with Apple** (primary) and **Declared Age Range**, refresh provisioning profiles in Xcode. Also enable **Associated Domains** for universal links. Browser sign-in and App Store banner setup is in [`web/README.md`](../../web/README.md).
2. **App Store Connect** — Create app **TagSprint** / bundle **`app.tagup.ios`**. Availability: **United States, including Texas**; not other countries yet. Set privacy URL (`https://benplic.github.io/manhunt-app/`), Support URL (`https://benplic.github.io/manhunt-app/support/`), Marketing URL (`https://benplic.github.io/manhunt-app/about/`), description and keywords from [`tagsprint-app-store-listing.md`](./tagsprint-app-store-listing.md), nutrition labels, age rating 13+. Choose **Manually release this version**. Configure App Store Server Notifications if you want `RESCIND_CONSENT` on your API (not wired in this repo yet).
3. **Azure** — Create subscription resources, GitHub `prod` secrets (see **GitHub prod secrets** below), run **Deploy** workflow. Confirm `GET https://<fqdn>/v1/healthz`.
4. **Origins** — Set Release `MANHUNT_API_BASE_URL` and Cloudflare `VITE_API_BASE_URL` per [`infra/AZURE_ORIGIN.md`](../../infra/AZURE_ORIGIN.md). Update web CSP in `web/index.html` and `web/public/_headers` `connect-src` to the same FQDN. Do not ship `https://manhunt.pivotlattice.app` as the App Store API.
5. **Device** — On a physical iPhone on the team, complete Sign in with Apple against the live API. On iOS 26+, confirm Declared Age Range. Texas automatic age categories need iOS 27.4+ per Apple.
6. **Review notes** — Use [`app-store-review-notes.md`](./app-store-review-notes.md).
7. **Uptime** — Keep the Azure API up through review and the 1–3 month listing (`minReplicas = 1` on prod).
8. **Pages** — Push `main` so GitHub Pages publishes the privacy HTML, `/terms/`, `/support/`, and `/about/`. Confirm the live privacy page says TagSprint, not TagUp.
9. **Park playtest, trademark** on residual lowercase **manhunt** game-mode naming.
10. **TestFlight / App Store archive** — Build with Xcode 26.2 or later so Declared Age Range is in the binary. CI on macos-15 may still compile with an older SDK; that CI build is not the store binary.

## GitHub `prod` secrets (Deploy workflow)

In addition to existing signing keys for TestFlight:

- `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`
- `MANHUNT_SESSION_SIGNING_KEY`, `MANHUNT_QR_SIGNING_KEY`, `MANHUNT_TRAIL_KEY`, `MANHUNT_POSTGRES_ADMIN_PASSWORD`
- Optional: `MANHUNT_APNS_KEY`, `MANHUNT_APNS_KEY_ID`, `MANHUNT_APNS_TEAM_ID`
- `MANHUNT_TRAIL_KEY` must be 64 hex characters (`openssl rand -hex 32`).
- **`GHCR_PULL_TOKEN`** — classic GitHub PAT with `read:packages` so Container Apps can pull `ghcr.io/<repo>/manhunt-server` (stored in Key Vault as `ghcr-pull-token`). Required only while that package is private.

## Home dev auth (not App Store)

Friends on a home tunnel still use **Play (dev)** with the party secret and a server-issued **device secret** per install. A stranger who only steals the party secret cannot take over an existing roster name; they can still mint a **new** account on first sign-in. That is acceptable for home play, not for a public listing.

Local WIP list (hidden modes, voice, etc.): create `docs/local/wip.md` (gitignored).

Texas leftovers that still need a person or a later pass: Significant Change / PermissionKit for later privacy or rating changes, and an App Store server notification endpoint for consent revocation. Apple says a revoked child app will not launch.

Supersedes [`tagup-app-store-handoff.md`](./tagup-app-store-handoff.md) (historical TagUp title).
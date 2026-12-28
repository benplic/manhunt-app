# TagUp App Store MVP — human checklist (superseded)

Use [`tagsprint-app-store-handoff.md`](./tagsprint-app-store-handoff.md). This file is kept for history.

Repo work for the MVP plan is done when server/web/iOS tests pass locally. You still need to:

1. **Apple Developer (PivotLattice LLC, team `4WD39F62FH`)** — Register App ID **`app.tagup.ios`**, enable **Sign in with Apple** (primary) and **Declared Age Range**, refresh provisioning profiles in Xcode. For the web client, create a Services ID and set Cloudflare `VITE_APPLE_CLIENT_ID`.
2. **App Store Connect** — Create app **TagUp** / bundle **`app.tagup.ios`**. Availability: **United States, including Texas**; not other countries yet. Set privacy URL (`https://benplic.github.io/manhunt-app/`), terms/support URL, nutrition labels, age rating 13+. Choose **Manually release this version**. Configure App Store Server Notifications if you want `RESCIND_CONSENT` on your API (not wired in this repo yet).
3. **Azure** — Create subscription resources, GitHub `prod` secrets, run **Deploy** workflow. Confirm `GET https://<fqdn>/v1/healthz`.
4. **Origins** — Set Release `MANHUNT_API_BASE_URL` and Cloudflare `VITE_API_BASE_URL` per [`infra/AZURE_ORIGIN.md`](../../infra/AZURE_ORIGIN.md). Do not ship `https://manhunt.pivotlattice.app` as the App Store API.
5. **Device** — On a physical iPhone on the team, complete Sign in with Apple against the live API. On iOS 26+, confirm Declared Age Range. Texas automatic age categories need iOS 27.4+ per Apple.
6. **Review notes** — Use [`app-store-review-notes.md`](./app-store-review-notes.md).
7. **Uptime** — Keep the Azure API up through review and the 1–3 month listing (`minReplicas = 1` on prod).
8. **Pages** — Push `main` so GitHub Pages publishes the full privacy HTML and `/terms/`.
9. **Park playtest, trademark** on residual lowercase **manhunt** game-mode naming.
10. **TestFlight / App Store archive** — Build with Xcode 26.2 or later so Declared Age Range is in the binary. CI on macos-15 may still compile with an older SDK; that CI build is not the store binary.

Local WIP list (hidden modes, voice, etc.): create `docs/local/wip.md` (gitignored).

Texas leftovers that still need a person or a later pass: Significant Change / PermissionKit for later privacy or rating changes, and an App Store server notification endpoint for consent revocation. Apple says a revoked child app will not launch.

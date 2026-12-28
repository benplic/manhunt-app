# App Store review notes (TagSprint — bundle id app.tagup.ios)

Paste into App Store Connect **Notes** when submitting.

- **Sign in:** Use **Sign in with Apple** on the sign-in screen. Enter a display name and age (13+). If iOS asks to share an age range, allow it. No home key in Release builds.
- **Storefront:** United States, including Texas.
- **Sample lobbies:** On Home, join code **PARK42** or **MERC42** to open demo/sample lobbies.
- **Location:** Precise location is required during an active hunt (When In Use). Purpose: play area, tags, and safety alerts.
- **Account deletion:** Home → Account → Delete account.
- **Live API:** Release build points at the Azure Container App origin configured in Xcode `MANHUNT_API_BASE_URL` (update after first Azure deploy per `infra/AZURE_ORIGIN.md`).
- **Privacy / support:** Privacy policy URL from the app link; terms at `/terms/`; support page `https://benplic.github.io/manhunt-app/support/` (mailto **support@manhunt.pivotlattice.app**); marketing page `https://benplic.github.io/manhunt-app/about/`.

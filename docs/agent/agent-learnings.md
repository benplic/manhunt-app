# Agent learnings

Restraints and lessons about how to test and change Manhunt. Read `docs/agent/project-context.md` first for what the product is. Read this file for how to work on it.

Product decisions Scott states in chat go in the project context file, under Heard in conversation. A testing, tooling, or implementation lesson goes here.

## How to update this file

Append a lesson when all of these are true:

1. You verified it (a failing command, a test name, a line in the tree). An unverified hunch stays out.
2. The next agent would hit the same bug or the same wrong command.
3. It is not already a standing restraint below, or in `AGENTS.md`.

Format:

```
### YYYY-MM-DD — short title
What happened. What to do instead. The command or test that showed it.
```

Use America/New_York dates. Do not delete an older lesson. If a lesson becomes wrong, add a new one that says so and point at the old heading.

Do not store secrets, coordinates, tokens, or a person's private contact data here.

## Read order

Before any plan, edit, review, or question to Scott:

1. `AGENTS.md`
2. `docs/agent/project-context.md`
3. This file
4. The one open benchmark in `docs/superpowers/plans/2026-11-09-remaining-benchmarks.md`, and the matching roadmap bullet, when the task is implementation

Ask Scott only what those sources do not answer. One question, not a list of questions the design spec already settled.

## Standing restraints

### Scope

- One open benchmark at a time. Read its acceptance line. Write the failing test. Then implement.
- A bullet is done only when that acceptance line is true in this repo. A stub is not done. Say what is missing.
- Human gates stay open until a person does them: park playtest, cellular tunnel check, Azure deploy, TestFlight upload, a phone receiving a push.
- Do not mark a parent phase complete while any of its bullets are open.
- After finishing an item, record the commit hash and the test name under Closed in the remaining-benchmarks file. Leave the acceptance line in place.
- If you did not run the test, say so. Do not report a pass you did not see.
- Do not rebuild Phase 0 or the Phase 1 engine.
- Do not edit the Cursor plan file under the agent store. Update the copies in `docs/superpowers/plans/`.
- Do not start a feature, a horizon mode, or an iOS/web parity project unless Scott names that task. On 2026-11-23 he said to leave features alone. Human gates stay his.

### Code

- English in code, comments, and docs.
- Comment non-obvious rules, trade-offs, and intent. Do not comment the obvious.
- Unfinished behavior gets a `TODO:` comment that says what is left.
- Catch specific exception types. If the handling is unclear, leave the handler and a `TODO:`. Do not swallow an exception.
- No secrets in the repo. No coordinates or tokens in logs.
- Server style: ruff line length 100, lint select `E`, `F`, `I`, `UP`, target Python 3.12. `requires-python` is `>=3.12`. The Docker image is `python:3.13-slim`. If a wheel fails on a local 3.14 interpreter, run `docker compose --profile test run --rm server-test`.

### Engine and clients (bugs these prevent)

- Engine time: `Clock`. Engine randomness: `random.Random(seed)`. No `datetime.now()` and no global `random` under `server/app/engine/`.
- Distances: 111,320 m per degree. Not haversine.
- Outbound state: `build_view` only. `is_decoy` stays off the wire.
- `ArenaEditorModel` is not `@MainActor`. `AppStore` is.
- iOS files are picked up from the synchronized folders. Do not add file references to `project.pbxproj`.
- New `ErrorCode` values land in `server/app/errors.py` and `ios/Manhunt/Domain/ErrorCode.swift` together.
- Display-name blocklist tokens stay identical in `server/app/auth/names.py` and `ios/Manhunt/Domain/DisplayNameRules.swift`.
- Join-code alphabet stays identical in the server, Swift, and `web/src/api/joinCode.ts`.

### Git

- Only the **benplic** GitHub account may author or push. Remote host alias: `github.com-benplic`.
- Forbidden author, committer, or push identities: `splichta`, `cursoragent`, `bplichta01`, and any other non-`benplic` account.
- Before every commit or push, check `git config --get user.name`, `git config --get user.email`, and `git remote -v`. This repo's local identity is the one that matches existing commits. The machine global identity is a forbidden account. If the effective identity is not the local benplic identity, stop. Do not pass `--author` to impersonate anyone.
- Standing branch name in `AGENTS.md`: `cursor/<descriptive-name>-2a9d`, lowercase. A cloud-agent run may require a different suffix for that run. Use the suffix that run requires. Do not rewrite the standing `-2a9d` rule unless Scott changes it.
- Do not merge or deploy unless Scott asks. Do not open a pull request from an IDE session unless he asks. A cloud-agent run whose own instructions require a pull request may open one for that run only.

### Security

- Dev auth cannot be on when `MANHUNT_ENV` is `azure` or `prod`.
- `home`, `azure`, and `prod` must not boot on a known default signing key, trail key, or database password.
- Location trails are encrypted. Reads are audited. Retention default is 7 days.
- The web client stores the home key in `sessionStorage`. Do not copy that storage choice into iOS. iOS uses the Keychain.
- Dev sign-in identity is the install id plus a server-issued `device_secret`. `MANHUNT_NAME_SIGN_IN` is ignored. A second Play tap without the secret is 403.
- Do not suggest skipping a deploy approval, a reviewer environment, or any other control.

## Checks

Server, from `server/` with the venv active:

```bash
pytest -q && ruff check .
```

Web, from `web/`:

```bash
npm test && npm run build
```

iOS, on a machine that has the 18.4 simulator:

```bash
xcodebuild test -project ios/Manhunt.xcodeproj -scheme Manhunt -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.4'
```

GitHub Actions uses that scheme and device, and selects an installed runtime. The macos-15 image's default Xcode is 16.4, whose simulator is iOS 18.5. Pinning 18.4 there makes `xcodebuild` exit 70 before tests start. A cancelled iOS job with no steps is usually a runner queue, not a test failure.

Run the suite for the side you changed. Say which commands you did not run.

## Why these two files

Scott asked on 2026-11-23 for a split that survives across agents.

- Project facts, including something he says in chat that is not in the repo, go in `docs/agent/project-context.md`.
- Testing and programming lessons go in this file.
- Both are read first, every time. The short pointer is the top of `AGENTS.md` and `.cursor/rules/read-agent-context.mdc`.

Rejected alternatives: pasting the whole architecture into `AGENTS.md` (that file is the short law; a long paste hides the restraints), and putting the full context only in a Cursor rule (other agents read `AGENTS.md`, and a rule that restates the architecture goes stale in two places).

## Lessons

### 2026-11-23 — Do not re-interview the repo

Scott asked for a brainstorm and also said not to ask questions the repo already answers. The design spec, roadmap, remaining-benchmarks file, and `docs/agent/project-context.md` already settle the game, the clients, the visibility rules, and the open human gates. Ask only a gap those sources leave open. One question.

### 2026-11-23 — Next product goal is hold

He answered the one open product question: leave features alone, take only bugs or tasks he names, and leave the human gates to him. The decision is in `docs/agent/project-context.md` under Heard in conversation. Do not ask it again.

### 2026-11-23 — Preserve WebSocket callback order across the main-actor hop

Separate `Task { @MainActor }` blocks do not guarantee that sequential socket
callbacks reach `AppStore` in receive order. Route all live-service callbacks
through one main-queue FIFO instead. The regression is
`testLiveCallbacksKeepFinalTagBeforeImmediatelyFollowingEndedView`.

### 2026-11-25 — iOS suite: a mid-run "TEST FAILED" with 0 failures is a crash
`xcodebuild test` printed `Executed N tests, with 0 failures` and still ended `** TEST FAILED **`, with `Restarting after unexpected exit, crash, or test timeout` in the log. The host process had segfaulted in `APIClient.once` (`URL(string:relativeTo:)`, `0xdeadbeef`) while `AppStoreTests.testSignInWithAppleHitsTheFake` ran. Thread Sanitizer (`-enableThreadSanitizer YES`) showed the cause: `FakeGameService` was a plain class whose dictionaries and counters were mutated from fire-and-forget `Task`s on several pool threads, so the heap was corrupted and a later, unrelated read crashed. `FakeGameService` is now `@MainActor`; a test that calls it directly must be `@MainActor` too. To find the crash, run `python3` over the newest `~/Library/Logs/DiagnosticReports/Manhunt-*.ips`, or diff `started` against `passed` test names in the log. Do not just rerun until green.

### 2026-11-25 — An empty plan checklist does not mean the work is unbuilt
`docs/superpowers/plans/2026-11-24-alert-noise.md` had every box empty, yet `AlertPresenter.swift`, `alertQueue.ts`, `useAlert.ts`, `test_final_ping.py`, and the warmth-line removal were already in `0450362`. "Build the plan" meant audit first: `git log --oneline -- <file>` for each file the plan names, `rg` for the string it removes, then run the suites. Only the gap (a `sendFinalPing` regression test) needed code. Do not rewrite finished work from a stale checklist.

### 2026-11-25 — jsdom cannot show that a banner does not resize the map
Vitest has no layout engine, so `LiveMapCss.test.ts` can only pin the CSS text (`position: absolute`, a zero-height `.alert-anchor`). To measure it, serve a small HTML page that inlines the real `web/src/screens/LiveMap.css` around the same chrome as `LiveMap.tsx`, then read `getBoundingClientRect()` on `.map-frame` with and without a banner at 375x667 and 667x375 (CDP `Emulation.setDeviceMetricsOverride`, cleared afterward). That is a harness, not the live app. Say so when you report it.

### 2026-11-25 — A view `body` with `return` silently drops later siblings
`LiveGameView.body` began with `let` statements and `return ZStack { ... }`, and `PingFlashOverlay(...)` was written after it. Once `return` is present the result builder is off, so the overlay never mounted, and the ping flash and haptic never ran, since `c19e3dd`. The only signal was a compiler warning, `code after 'return' will never be executed`, which is easy to miss in a test log. Attach extra layers with `.overlay { }` on the returned view. After touching a SwiftUI body, `touch` the file, run `xcodebuild build`, and `rg "LiveGameView.swift:[0-9]+:[0-9]+: warning"` the log.

### 2026-11-25 — `test_thirty_player_stress` fails only inside the Cursor sandbox
`tests/load/test_thirty_player_stress.py::test_full_lobby_ws_stress_passes` failed with `PermissionError: Operation not permitted: 'ps'` (`join_not_clean`, `sockets_open=0<40`). The harness shells out to `ps`, which the agent sandbox blocks. It passed when the same suite ran unsandboxed, so it is not a code or timing flake. It only looked random because a `pytest`-only command ran unsandboxed while a command chained after `npm` ran sandboxed. Run the server suite on its own, or request `all` permissions, before treating that failure as a regression.

### 2026-11-25 — Fixed `settle()` sleeps fail on the CI runner
`GameSocketHealthTests.testFailuresAccumulateWhileFlappingAndResetAfterAStableConnection` slept 0.4 s and expected one refused connect to have been counted. It passed on a Mac and on one CI run, then failed on the next (`XCTAssertGreaterThanOrEqual failed: ("0") is less than ("1")`, iOS job on `afeadf7`). Poll for the condition with a timeout (`waitUntil` in that file) instead of sleeping a fixed time. Other tests in that file still use `settle()` for "nothing should happen" checks, which is fine; only waits for something to happen need polling.

### 2026-12-13 — NaN passes a `peer < 0 or peer > radius` check
`float('nan')` is not less than 0 and not greater than the radius, so a NaN `peer_range_m` entered the pulse bubble and sorted ahead of a real range. Reject with `math.isfinite` before the comparison. `tests/engine/test_pulse_tag.py::test_pulse_ignores_non_finite_peer_range` failed until that guard. The same comparison in `_check_pulse` needs it, or a direct `claim_tag` with NaN is treated as in range.

### 2026-12-27 — Pulse replay has no UWB tokens
Nearby Interaction tokens are not written to the input log. After the pulse path started requiring those tokens, `test_pulse_replay_restores_a_miss_cooldown_and_a_hit` failed with `NOT_IN_RANGE` during `rebuild_session`. Skip the token check while `session.replaying` is true. Live claims still need both tokens.

### 2026-12-13 — Incognito SDD: composer + robust briefs
Incognito P1–P3 ran on worktree `.worktrees/incognito-mode-p1` / branch `cursor/incognito-mode-p1-2a9d`. Implementers on `composer-2.5` need a `composer-contract.md` plus expanded task briefs (acceptance tests, exact interfaces from prior tasks, do-not list). Thin plan excerpts alone under-specify HTTP wiring (e.g. cone `heading_deg` on `PulseIn`). HTTP pulse must call `claim_pulse`, not client-chosen `claim_tag`.

### 2026-12-15 — Incognito `players[].role: null` must decode on iOS
When `show_roles_globally` is false, `build_view` sends JSON `null` for other players' roles. `PlayerDTO.role` was non-optional, so join/create/MERC42 failed with APIClient "The server sent a body this build cannot read." Make `role` optional. Regression: `testIncognitoDecodesHiddenPlayerRoleAsNil`.

### 2026-12-15 — Stale Docker image breaks Incognito create and MERC42
`curl http://127.0.0.1:8000/v1/presets` listed only `classic` while the tree ships Incognito. `docker compose up -d` without `--build` kept a pre-Incognito image (`POST /v1/games` → `PRESET_NOT_FOUND` 404; MERC42 join fails). Rebuild with `scripts/home-server.sh up` or `docker compose up -d --build server`.

### 2026-12-15 — Classic + Incognito both own `shield`; do not uniqueKeysWithValues the concat
`AppStore.dockPowerChips` crashed with `Fatal error: Duplicate values for key: 'shield'` whenever `snapshot.powerUps` was non-nil. `SamplePark.powerUps` and `SamplePark.incognitoKit` both define `id: "shield"`. Build two dictionaries and pick chrome by whether the server list includes an Incognito-only id. Regression: `testDockPowerChipsMergesSharedShieldWithoutCrashing` and `testClassicDockKeepsTimedShieldDetailWhenServerListsPowerUps`.

### 2026-12-16 — Stale xcodebuild cache hides a new file; `.venv/bin/activate` can resolve the wrong python
A new `ios/Manhunt/Domain/BuildInfo.swift` compiled in the app target, yet `ManhuntTests` failed twice with `cannot find 'BuildInfo' in scope`. `xcodebuild clean` then a rerun passed, so clean before trusting that error for a brand-new synchronized-folder file. Also, `. .venv/bin/activate && pytest` hit `No module named 'sqlalchemy'` on a machine whose PATH python is 3.14 outside the venv; `server/.venv/bin/pytest` and `server/.venv/bin/ruff` work directly. A local `xcodebuild` may rewrite unrelated parts of `project.pbxproj`; check `git diff` on it and revert noise.

### 2026-12-16 — Build number comes from `git rev-list --count`, so CI needs full history
`ios/scripts/set-build-number.sh` sets `CFBundleVersion` in the built Info.plist. `actions/checkout@v4` is shallow by default and reports a count of 1; the script detects that (`git rev-parse --is-shallow-repository`) and keeps `CURRENT_PROJECT_VERSION`, and `testflight.yml` uses `fetch-depth: 0`. Verified: a Debug simulator build printed `CFBundleVersion set to 361` and the built `Info.plist` read 361; a `--depth 1` clone kept `2`. Do not turn on `ENABLE_USER_SCRIPT_SANDBOXING` without allowing the script to read `.git`.

### 2026-12-28 — CI Postgres pull from ECR Public hits Data limit exceeded
The server job failed before tests: `docker pull public.ecr.aws/docker/library/postgres:16` returned `Data limit exceeded` three times. GitHub-hosted runners share IPs, and ECR Public caps anonymous pulls. `mirror.gcr.io/library/postgres:16` returned a manifest (`200`) from this machine. Point the CI service image at that mirror, not `public.ecr.aws`.

### 2026-12-28 — Container App Bicep cannot read its own ingress FQDN
Deploy failed with BCP079 on `infra/main.bicep`: `MANHUNT_SELF_PING_URL` used `app.properties.configuration.ingress.fqdn` inside the `app` resource. Build the host from the environment instead: `https://ca-manhunt-${envName}.${env.properties.defaultDomain}/v1/healthz`. Outputs may still read `app.properties.configuration.ingress.fqdn` after the resource exists. The same file also failed `bicep build` on `dependsOn: concat(...)` (BCP036) and warned that `cooldownPeriod` is not on API `2024-03-01`. Use a plain `dependsOn` list, and leave cooldown at the platform default of 300 seconds.

### 2026-12-28 — A space after `\` breaks the Deploy docker build line
Deploy run `52408598858` logged in to GHCR, then failed with `docker buildx build requires 1 argument`. The workflow line was `docker build --provenance=false --sbom=false \ -t ... ./server`. Bash treated `\ ` as a literal space, so `-t` became the argument ` -t` and buildx never saw a real tag/context pair. Keep the build on one line with no backslash: `docker build --provenance=false --sbom=false -t "ghcr.io/${{ github.repository }}/manhunt-server:${{ github.sha }}" ./server`. The earlier run `52405771222` built the image, then GHCR returned `denied` after exporting an attestation manifest; `--provenance=false --sbom=false` is what avoids that first-push denial.

### 2026-12-28 — Playtest JSONL drops display names; update log assertions
Compliance scrubbing removed `display_name` / `host_name` from playtest events. `tests/test_playtest_log.py` and `tests/api/test_unicode_names.py` failed until they asserted ids only (`"display_name" not in record`). Unicode names still round-trip on API roster; do not require names in JSONL. `tests/load/test_thirty_player_stress.py::test_full_lobby_ws_stress_passes` failed once in a full `pytest -q` run and passed alone — treat as timing-sensitive if it flakes again.

### 2026-12-28 — Gold kicker on a yellow splash disappears
The first 1179×2556 marked App Store frames drew a gold `LIVE HUNT` kicker over a yellow corner splash, so the label vanished. Keep corner splashes off the type block, and keep callout pills off the control they name. Rebuild with `swiftc -O docs/app-store-assets/mark_screenshots.swift`. `sips -g pixelWidth -g pixelHeight -g hasAlpha` should report 1179×2556 and `hasAlpha: no`.

### 2026-12-29 — Incognito create posts tag_policy.method uwb_pulse
iOS `AppStore.createOverrides` overlays BuiltInPreset, which ships `tag_policy.method: uwb_pulse`. Server create tests that POST `overrides: {}` never hit schema validation. `GET /v1/modules` used to list method values `["qr"]` only, so a real Incognito create returned 422 `tag_policy.method has an invalid value`. Cover the iOS payload: `tests/presets/test_filter_overrides.py::test_create_incognito_accepts_ios_uwb_pulse_method` and `PresetPackFilterTests.testIncognitoCreateOverridesKeepUWBPulseMethod`. Classic must still reject `uwb_pulse`.

### 2026-12-28 — Demo controls were off on Azure by default
`Settings.demo_controls_enabled` used to be false for `azure`/`prod`, so `POST /v1/games/{id}/demo` returned 404 and iOS showed only Walk. Default is now on everywhere; set `MANHUNT_DEMO_CONTROLS=false` to opt out. `move_me` still works for sample-lobby members when opt-out is on. `tests/demo/test_demo_controls.py` covers the gate.

### 2026-12-28 — MERC42 floor PNG was truncated
`server/assets/demo/hide42_l1.png` declared 64×48 but held partial PNG data; the overlay read as a gray block. `_sample_mall_arena()` no longer attaches floors until the asset is replaced. `tests/engine/test_arena_floors.py` asserts an empty floor list on the sample mall.

### 2026-12-28 — Prod ACA TLS without HTTP body means fix Azure, not iOS retries
`curl -fsS --max-time 90 https://ca-manhunt-prod.ambitiouswave-0ac2b7a7.canadacentral.azurecontainerapps.io/v1/healthz` completed TLS and sent the request but received **0 bytes** for 90s. That is not the normal 10–40s cold start inside the client’s 60s wake window—it is an unhealthy or missing replica. Check Container App revision health, Log stream, and `minReplicas` in the portal; rerun the Deploy workflow if the latest revision is not `Running`. `https://manhunt.pivotlattice.app/v1/healthz` returned Cloudflare **1033** (tunnel/origin down)—do not point Release at that host. Release builds now ignore a Debug `manhunt.serverURL` in `UserDefaults`. `/v1/healthz` answers before Postgres recovery finishes so ingress probes can succeed during startup.

### 2026-12-28 — Azure deploy: soft-deleted vaults, missing assets, immortal lobbies
After `rg-manhunt-prod` was deleted and recreated, Deploy failed with `VaultAlreadyExists` for `kv-manhunt-prod`. Tell whoever deletes the group to purge the soft-deleted vault too. A review of the rest of the path found that `server/Dockerfile` never copied `assets/`, so the demo floor plan would 404 in the image, and that an abandoned lobby kept `/v1/readyz` above zero forever, which would block every later deploy. `SessionManager.active_game_count()` now ignores idle lobbies. Key Vault access is granted to a user-assigned identity before the app is created. Coverage: `tests/test_deploy_readiness.py`.

### 2026-12-29 — `.ignoresSafeArea()` on the live map hides the Apple Maps Legal link
`.ignoresSafeArea()` on `HuntMap` in `LiveGameView` put the Apple Maps logo and Legal link in the rounded screen corner, where the link could not be tapped. Apple's developer agreement (Attachment 6, section 2.1) forbids obscuring them. Leave the map inside the safe area: SwiftUI `Map` still draws edge to edge and moves the attribution above a dock attached with `.safeAreaInset(edge: .bottom)`. Give floating bottom controls `HuntMap.attributionClearance` of bottom padding. Check it by launching a Debug build with `SIMCTL_CHILD_MANHUNT_SCREEN=live xcrun simctl launch <udid> app.tagup.ios` and tapping Legal.
